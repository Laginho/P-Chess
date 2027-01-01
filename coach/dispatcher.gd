extends RefCounted

# MCP JSON-RPC 2.0 tool dispatcher (COACH-004): text in, text out, with no HTTP.
# Preserves raw JSON-RPC ids verbatim, validates tool arguments safely, enforces
# list limits and next_step on every success, and supports non-blocking async
# calls with partial-result timeouts and bounded per-tool caching.

const SUPPORTED_PROTOCOL_VERSIONS := ["2025-11-25", "2025-06-18"]
const DEFAULT_PROTOCOL_VERSION := "2025-11-25"
const DEFAULT_WAIT_SECONDS := 45
const RAISED_WAIT_SECONDS := 100
const MAX_WAIT_SECONDS := 110
const DEFAULT_LIST_LIMIT := 20
const MAX_CACHE_ENTRIES_PER_TOOL := 512
const MAX_SAFE_JSON_INT := 9007199254740991.0
const DEFAULT_INSTRUCTIONS := "You are P-Chess Coach. Start every session by calling start_session, and verify every chess claim with check_line before stating it."

const ERR_PARSE := -32700
const ERR_INVALID_REQUEST := -32600
const ERR_METHOD_NOT_FOUND := -32601
const ERR_INVALID_PARAMS := -32602

var instructions: String = DEFAULT_INSTRUCTIONS
var raised_wait_limit: bool = false
var default_wait_ms: int = 0
var default_list_limit: int = DEFAULT_LIST_LIMIT

var _clock_ref = null
var _clock_fn: Callable
var _tools: Dictionary = {}
var _pending: Array = []
var _item_cache: Dictionary = {}
var _in_flight: Dictionary = {}


class CallHandle extends RefCounted:
	signal completed(response_text: String)

	var done: bool = false
	var response: String = ""
	var is_wait: bool = false

	var _on_done: Callable = Callable()
	var _on_cancel: Callable = Callable()

	func _init(wait_flag: bool, on_done: Callable, on_cancel: Callable) -> void:
		is_wait = wait_flag
		_on_done = on_done
		_on_cancel = on_cancel

	func cancel() -> void:
		if done:
			return
		done = true
		_on_done = Callable()
		var cb := _on_cancel
		_on_cancel = Callable()
		if cb.is_valid():
			cb.call()

	func _complete(text: String) -> void:
		if done:
			return
		done = true
		response = text
		var cb := _on_done
		_on_done = Callable()
		_on_cancel = Callable()
		if cb.is_valid():
			cb.call(text)
		completed.emit(text)


class BatchRunner extends RefCounted:
	var _ctx_ref: WeakRef
	var _dispatcher_ref: WeakRef
	var _tool_name: String = ""
	var _items: Array = []
	var _key_fn: Callable
	var _worker_fn: Callable
	var _list_key: String = "items"
	var _extra: Dictionary = {}
	var _custom_next: String = ""
	var _index: int = 0
	var _done: Array = []
	var _waiting: bool = false
	var _pumping: bool = false
	var _needs_pump: bool = false

	func _init(ctx, dispatcher, items: Array, key_fn: Callable, worker_fn: Callable, options: Dictionary) -> void:
		_ctx_ref = weakref(ctx)
		_dispatcher_ref = weakref(dispatcher)
		_tool_name = ctx.tool_name
		_items = items
		_key_fn = key_fn
		_worker_fn = worker_fn
		_list_key = str(options.get("list_key", "items"))
		_extra = options.get("extra", {}).duplicate(true) if options.get("extra") is Dictionary else {}
		_custom_next = str(options.get("next_step", ""))

	func pump() -> void:
		if _pumping:
			_needs_pump = true
			return
		_pumping = true
		while true:
			_needs_pump = false
			var ctx = _ctx_ref.get_ref()
			var dispatcher = _dispatcher_ref.get_ref()
			if ctx == null or dispatcher == null or ctx.is_done() or _waiting:
				break
			var total := _items.size()
			if _index >= total:
				var out: Dictionary = _extra.duplicate(true)
				out["partial"] = false
				out[_list_key] = _done.duplicate(true)
				out["completed"] = _done.size()
				out["pending"] = 0
				if _custom_next != "":
					out["next_step"] = _custom_next
				_cleanup()
				ctx.succeed(out)
				break
			var item = _items[_index]
			var key := str(_key_fn.call(item))
			var cached: Dictionary = dispatcher._cache_get(_tool_name, key)
			if cached["hit"]:
				_done.append(cached["value"])
				_index += 1
				_needs_pump = true
				continue
			if ctx.now_msec() >= ctx.deadline_ms:
				var partial_data := snapshot()
				_cleanup()
				ctx.succeed(partial_data)
				break
			if dispatcher._has_in_flight(_tool_name, key):
				_waiting = true
				dispatcher._add_in_flight_waiter(_tool_name, key, _on_shared_result)
				break
			dispatcher._start_in_flight(_tool_name, key)
			_waiting = true
			var settled := [false]
			ctx._in_flight_key = key
			ctx._in_flight_settled = settled
			var runner_ref: WeakRef = weakref(self)
			var dispatcher_ref := _dispatcher_ref
			var ctx_ref := _ctx_ref
			var tool_name := _tool_name
			var finish_cb := func(result, cacheable: bool = true) -> void:
				if settled[0]:
					return
				settled[0] = true
				var live_ctx = ctx_ref.get_ref()
				if live_ctx != null and live_ctx._in_flight_key == key:
					live_ctx._in_flight_key = ""
				var live_dispatcher = dispatcher_ref.get_ref()
				if live_dispatcher != null:
					if cacheable:
						live_dispatcher._cache_put(tool_name, key, result)
					live_dispatcher._finish_in_flight(tool_name, key, result)
				var live_runner = runner_ref.get_ref()
				if live_runner != null:
					live_runner._on_item_finished(result)
			_worker_fn.call(item, finish_cb)
			var after_ctx = _ctx_ref.get_ref()
			if after_ctx == null or after_ctx.is_done():
				_cleanup()
				break
			if not _needs_pump:
				break
		_pumping = false

	func _on_shared_result(result, ok: bool, err_reason: String, err_details: Dictionary) -> void:
		var ctx = _ctx_ref.get_ref()
		if ctx == null or ctx.is_done():
			_cleanup()
			return
		_waiting = false
		if not ok:
			if err_details.get("_coach_abandon", false) == true:
				pump()
				return
			_cleanup()
			ctx.refuse(err_reason, err_details)
			return
		_done.append(result)
		_index += 1
		pump()

	func _on_item_finished(result) -> void:
		var ctx = _ctx_ref.get_ref()
		if ctx == null or ctx.is_done():
			_cleanup()
			return
		_waiting = false
		_done.append(result)
		_index += 1
		pump()

	func snapshot() -> Dictionary:
		var data: Dictionary = _extra.duplicate(true)
		var remaining: int = _items.size() - _index
		data["partial"] = true
		data[_list_key] = _done.duplicate(true)
		data["completed"] = _done.size()
		data["pending"] = remaining
		if not data.has("next_step") or not (data["next_step"] is String and str(data["next_step"]).strip_edges() != ""):
			data["next_step"] = "Partial result: %d item(s) still pending. Call %s again to get the remaining results." % [remaining, _tool_name]
		return data

	func _cleanup() -> void:
		_worker_fn = Callable()
		_key_fn = Callable()
		_items = []
		_done = []
		_extra = {}


class ToolContext extends RefCounted:
	var tool_name: String = ""
	var wait_ms: int = 0
	var deadline_ms: int = 0

	var _dispatcher_ref: WeakRef
	var _spec: Dictionary = {}
	var _raw_id: String = "null"
	var _handle: CallHandle
	var _done: bool = false
	var _timeout_cb: Callable = Callable()
	var _progress_items: Array = []
	var _progress_pending: int = 0
	var _progress_list_key: String = "items"
	var _progress_extra: Dictionary = {}
	var _in_flight_key: String = ""
	var _in_flight_settled: Array = [false]
	var _active_runner = null

	func _init(dispatcher, spec: Dictionary, raw_id: String, handle: CallHandle, effective_wait_ms: int, start_ms: int) -> void:
		_dispatcher_ref = weakref(dispatcher)
		_spec = spec
		tool_name = str(spec.get("name", ""))
		_raw_id = raw_id
		_handle = handle
		wait_ms = effective_wait_ms
		deadline_ms = start_ms + effective_wait_ms

	func now_msec() -> int:
		var dispatcher = _dispatcher_ref.get_ref() if _dispatcher_ref != null else null
		return dispatcher.now_msec() if dispatcher != null else Time.get_ticks_msec()

	func time_remaining_ms() -> int:
		return maxi(0, deadline_ms - now_msec())

	func is_done() -> bool:
		return _done or (_handle != null and _handle.done)

	func on_timeout(cb: Callable) -> void:
		_timeout_cb = cb

	func set_progress(done_items: Array, pending: int, list_key: String = "items", extra: Dictionary = {}) -> void:
		_progress_items = done_items.duplicate(true)
		_progress_pending = pending
		_progress_list_key = list_key
		_progress_extra = extra.duplicate(true)

	func succeed(data: Dictionary) -> void:
		if is_done():
			return
		var dispatcher = _dispatcher_ref.get_ref() if _dispatcher_ref != null else null
		var handle := _handle
		var raw_id := _raw_id
		var spec := _spec
		_cleanup()
		if dispatcher != null:
			var result: Dictionary = dispatcher._finalize_success(spec, data)
			var text: String = dispatcher._format_result(raw_id, result)
			dispatcher._remove_pending(self)
			if handle != null:
				handle._complete(text)

	func refuse(reason: String, details: Dictionary = {}) -> void:
		var dispatcher = _dispatcher_ref.get_ref() if _dispatcher_ref != null else null
		# Clean up any active in-flight item even if this context already timed out or was cancelled,
		# so retries and joined callers never hang on an abandoned in-flight entry.
		if _in_flight_key != "" and not _in_flight_settled[0]:
			_in_flight_settled[0] = true
			var key := _in_flight_key
			_in_flight_key = ""
			if dispatcher != null:
				dispatcher._fail_in_flight(tool_name, key, reason, details)
		if is_done():
			return
		var handle := _handle
		var raw_id := _raw_id
		_cleanup()
		if dispatcher != null:
			var refusal: Dictionary = dispatcher._build_refusal(reason, details)
			var result: Dictionary = dispatcher._finalize_tool_error(refusal)
			var text: String = dispatcher._format_result(raw_id, result)
			dispatcher._remove_pending(self)
			if handle != null:
				handle._complete(text)

	func abandon_in_flight() -> void:
		var dispatcher = _dispatcher_ref.get_ref() if _dispatcher_ref != null else null
		if _in_flight_key != "" and not _in_flight_settled[0]:
			_in_flight_settled[0] = true
			var key := _in_flight_key
			_in_flight_key = ""
			if dispatcher != null:
				dispatcher._abandon_in_flight(tool_name, key)


	# Async workers must always invoke either finish_cb, ctx.abandon_in_flight(), or
	# ctx.refuse(...), even when ctx.is_done() is true (after timeout or cancel), so
	# _in_flight entries are released.
	func run_items(items: Array, key_fn: Callable, worker_fn: Callable, options: Dictionary = {}) -> void:
		var dispatcher = _dispatcher_ref.get_ref() if _dispatcher_ref != null else null
		if is_done() or dispatcher == null:
			return
		var list_key: String = str(options.get("list_key", "items"))
		var effective_limit: int = dispatcher._effective_list_limit(_spec, list_key)
		var max_batch: int = mini(effective_limit, MAX_CACHE_ENTRIES_PER_TOOL) if effective_limit > 0 else MAX_CACHE_ENTRIES_PER_TOOL
		if items.size() > max_batch:
			refuse(
				"Too many items for '%s': received %d, max batch size is %d. Split into smaller calls." % [list_key, items.size(), max_batch],
				{
					"argument": list_key,
					"field": list_key,
					"received": items.size(),
					"max_batch": max_batch,
				}
			)
			return
		var runner := BatchRunner.new(self, dispatcher, items, key_fn, worker_fn, options)
		_active_runner = runner
		runner.pump()

	func _trigger_timeout() -> void:
		if is_done():
			return
		var cb := _timeout_cb
		_timeout_cb = Callable()
		if cb.is_valid():
			cb.call()
		if not is_done():
			if _active_runner != null:
				succeed(_active_runner.snapshot())
			else:
				_resolve_partial(_progress_items, _progress_pending, _progress_list_key, _progress_extra)

	func _resolve_partial(done_items: Array, remaining: int, list_key: String, extra: Dictionary) -> void:
		if is_done():
			return
		var data: Dictionary = extra.duplicate(true)
		data["partial"] = true
		data[list_key] = done_items.duplicate(true)
		data["completed"] = done_items.size()
		data["pending"] = remaining
		if not data.has("next_step") or not (data["next_step"] is String and str(data["next_step"]).strip_edges() != ""):
			data["next_step"] = "Partial result: %d item(s) still pending. Call %s again to get the remaining results." % [remaining, tool_name]
		succeed(data)

	func _cleanup() -> void:
		_done = true
		_spec = {}
		_timeout_cb = Callable()
		_handle = null
		if _active_runner != null:
			_active_runner._cleanup()
			_active_runner = null


func _init(clock = null) -> void:
	if clock == null:
		_clock_fn = Time.get_ticks_msec
	elif clock is Callable:
		_clock_fn = clock
	elif clock is Object and clock.has_method("now_msec"):
		_clock_ref = clock
		_clock_fn = Callable(clock, "now_msec")
	else:
		_clock_fn = Time.get_ticks_msec


func now_msec() -> int:
	return int(_clock_fn.call())


func register_tool(spec: Dictionary) -> void:
	var name: String = str(spec.get("name", ""))
	if name == "":
		return
	var stored: Dictionary = spec.duplicate(false)
	var limits: Dictionary = {}
	if spec.has("list_limits") and spec["list_limits"] is Dictionary:
		limits = spec["list_limits"].duplicate(false)
	if spec.has("list_limit"):
		var legacy_field: String = str(spec.get("list_field", "items"))
		if not limits.has(legacy_field):
			var raw_limit = spec["list_limit"]
			if typeof(raw_limit) == TYPE_INT or (typeof(raw_limit) == TYPE_FLOAT and is_finite(raw_limit)):
				limits[legacy_field] = int(raw_limit)
	stored["list_limits"] = limits
	_tools[name] = stored


func has_tool(name: String) -> bool:
	return _tools.has(name)


func clear_cache(tool_name: String = "") -> void:
	if tool_name == "":
		_item_cache.clear()
	else:
		_item_cache.erase(tool_name)


func cancel_all() -> void:
	var to_cancel := _pending.duplicate()
	_pending.clear()
	_in_flight.clear()
	for ctx in to_cancel:
		var handle = ctx._handle
		ctx._cleanup()
		if handle != null:
			handle.cancel()


func has_active_wait() -> bool:
	for ctx in _pending:
		if not ctx.is_done() and ctx._handle != null and ctx._handle.is_wait:
			return true
	return false


func poll() -> void:
	var current := now_msec()
	var timed_out: Array = []
	for ctx in _pending:
		if not ctx.is_done() and current >= ctx.deadline_ms:
			timed_out.append(ctx)
	for ctx in timed_out:
		if not ctx.is_done():
			ctx._trigger_timeout()


static func refusal(reason: String, details: Dictionary = {}) -> Dictionary:
	return {
		"_coach_refusal": true,
		"reason": reason,
		"details": details.duplicate(true),
	}


static func extract_raw_id(raw_json: String) -> Dictionary:
	var n := raw_json.length()
	var pos := _skip_ws(raw_json, 0)
	if pos >= n or raw_json[pos] != "{":
		return {"found": false, "raw": "", "valid": true, "error": ""}
	pos = _skip_ws(raw_json, pos + 1)
	while pos < n:
		if raw_json[pos] == "}":
			break
		if raw_json[pos] != "\"":
			break
		var key_end := _scan_string(raw_json, pos)
		if key_end == -1:
			break
		var key_raw := raw_json.substr(pos, key_end - pos)
		var decoded_key = JSON.parse_string(key_raw)
		pos = _skip_ws(raw_json, key_end)
		if pos >= n or raw_json[pos] != ":":
			break
		pos = _skip_ws(raw_json, pos + 1)
		var val_end := _scan_value(raw_json, pos)
		if val_end == -1:
			break
		var val_raw := raw_json.substr(pos, val_end - pos)
		if typeof(decoded_key) == TYPE_STRING and decoded_key == "id":
			if val_raw.length() >= 2 and val_raw.begins_with("\"") and val_raw.ends_with("\"") and _has_unescaped_control_char(val_raw):
				return {"found": true, "raw": "", "valid": false, "code": ERR_PARSE, "error": "Parse error"}
			if _is_valid_raw_id_token(val_raw):
				return {"found": true, "raw": val_raw, "valid": true, "code": 0, "error": ""}
			return {"found": true, "raw": val_raw, "valid": false, "code": ERR_INVALID_REQUEST, "error": "id must be a JSON string, number, or null"}
		pos = _skip_ws(raw_json, val_end)
		if pos >= n:
			break
		if raw_json[pos] == ",":
			pos = _skip_ws(raw_json, pos + 1)
			continue
		if raw_json[pos] == "}":
			break
		break
	return {"found": false, "raw": "", "valid": true, "error": ""}


func dispatch(raw_json: String, on_done: Callable = Callable()) -> CallHandle:
	var parser := JSON.new()
	if parser.parse(raw_json) != OK:
		return _immediate(on_done, _format_error("null", ERR_PARSE, "Parse error"))

	if not (parser.data is Dictionary):
		return _immediate(on_done, _format_error("null", ERR_INVALID_REQUEST, "Invalid Request"))

	var msg: Dictionary = parser.data
	var id_info := extract_raw_id(raw_json)
	if id_info["found"] and not id_info["valid"]:
		var err_code: int = int(id_info.get("code", ERR_INVALID_REQUEST))
		return _immediate(on_done, _format_error("null", err_code, str(id_info["error"])))
	if not id_info["found"] and msg.has("id"):
		return _immediate(on_done, _format_error("null", ERR_INVALID_REQUEST, "Invalid Request"))

	var raw_id: String = str(id_info["raw"]) if id_info["found"] else "null"
	var jsonrpc_val = msg.get("jsonrpc")
	if typeof(jsonrpc_val) != TYPE_STRING or jsonrpc_val != "2.0":
		return _immediate(on_done, _format_error(raw_id, ERR_INVALID_REQUEST, "Invalid Request"))

	var method_val = msg.get("method")
	if typeof(method_val) != TYPE_STRING or str(method_val) == "":
		return _immediate(on_done, _format_error(raw_id, ERR_INVALID_REQUEST, "Invalid Request"))

	# Notifications have no top-level "id" key and receive no JSON response.
	if not id_info["found"]:
		return _immediate(on_done, "")

	var method: String = method_val
	var has_params := msg.has("params")
	var params = msg.get("params")

	if method == "initialize":
		if has_params and params != null and not (params is Dictionary):
			return _immediate(on_done, _format_error(raw_id, ERR_INVALID_PARAMS, "Invalid params"))
		var p: Dictionary = params if params is Dictionary else {}
		if p.has("protocolVersion") and typeof(p["protocolVersion"]) != TYPE_STRING:
			return _immediate(on_done, _format_error(raw_id, ERR_INVALID_PARAMS, "protocolVersion must be a string"))
		var requested: String = str(p.get("protocolVersion", DEFAULT_PROTOCOL_VERSION))
		var negotiated: String = requested if requested in SUPPORTED_PROTOCOL_VERSIONS else DEFAULT_PROTOCOL_VERSION
		return _immediate(on_done, _format_result(raw_id, {
			"protocolVersion": negotiated,
			"capabilities": {"tools": {"listChanged": false}},
			"serverInfo": {"name": "p-chess-coach", "version": "0.1.0"},
			"instructions": instructions,
		}))

	if method == "ping":
		if has_params and params != null and not (params is Dictionary):
			return _immediate(on_done, _format_error(raw_id, ERR_INVALID_PARAMS, "Invalid params"))
		return _immediate(on_done, _format_result(raw_id, {}))

	if method == "tools/list":
		if has_params and params != null and not (params is Dictionary):
			return _immediate(on_done, _format_error(raw_id, ERR_INVALID_PARAMS, "Invalid params"))
		var names: Array = _tools.keys()
		names.sort()
		var listed: Array = []
		for name in names:
			var spec: Dictionary = _tools[name]
			listed.append({
				"name": str(spec.get("name", name)),
				"description": str(spec.get("description", "")),
				"inputSchema": spec.get("inputSchema", {"type": "object", "properties": {}}),
			})
		return _immediate(on_done, _format_result(raw_id, {"tools": listed}))

	if method == "tools/call":
		if not (params is Dictionary):
			return _immediate(on_done, _format_error(raw_id, ERR_INVALID_PARAMS, "Invalid params"))
		var p: Dictionary = params
		var tool_name_val = p.get("name")
		if typeof(tool_name_val) != TYPE_STRING or str(tool_name_val) == "":
			return _immediate(on_done, _format_error(raw_id, ERR_INVALID_PARAMS, "Tool name must be a non-empty string"))
		var raw_args = {}
		if p.has("arguments") and p["arguments"] != null:
			if not (p["arguments"] is Dictionary):
				return _immediate(on_done, _format_error(raw_id, ERR_INVALID_PARAMS, "Tool arguments must be an object"))
			raw_args = p["arguments"]
		var tool_name: String = tool_name_val
		if not _tools.has(tool_name):
			return _immediate(on_done, _format_error(raw_id, ERR_INVALID_PARAMS, "Unknown tool: %s" % tool_name))
		var spec: Dictionary = _tools[tool_name]
		var schema: Dictionary = spec.get("inputSchema", {"type": "object", "properties": {}})
		var check := _validate_schema(raw_args, schema, "")
		if not check["ok"]:
			var arg_name: String = str(check["argument"]) if str(check["argument"]) != "" else "arguments"
			var err_reason: String = str(check["reason"])
			var err_obj := {
				"error": "Invalid argument '%s': %s" % [arg_name, err_reason],
				"argument": arg_name,
				"reason": err_reason,
			}
			return _immediate(on_done, _format_result(raw_id, _finalize_tool_error(err_obj)))
		var args: Dictionary = check["value"] if check["value"] is Dictionary else {}
		var wait_ms := _compute_wait_ms(args)
		var is_wait := bool(spec.get("is_wait", false))
		var ctx_holder: Array = [null]
		var dispatcher_ref: WeakRef = weakref(self)
		var handle := CallHandle.new(is_wait, on_done, func() -> void:
			var live_ctx = ctx_holder[0].get_ref() if ctx_holder[0] != null else null
			if live_ctx != null:
				live_ctx._cleanup()
				var live_d = dispatcher_ref.get_ref()
				if live_d != null:
					live_d._remove_pending(live_ctx)
		)
		var ctx := ToolContext.new(self, spec, raw_id, handle, wait_ms, now_msec())
		ctx_holder[0] = weakref(ctx)
		_pending.append(ctx)
		var handler: Callable = spec.get("handler", Callable())
		if handler.is_valid():
			var ret = handler.call(args, ctx)
			if not ctx.is_done() and ret is Dictionary:
				if ret.get("_coach_refusal", false) == true:
					var r_details: Dictionary = ret.get("details", {}) if ret.get("details") is Dictionary else {}
					ctx.refuse(str(ret.get("reason", "refused")), r_details)
				else:
					ctx.succeed(ret)
		else:
			ctx.refuse("tool handler is not callable", {"tool": tool_name})
		return handle

	return _immediate(on_done, _format_error(raw_id, ERR_METHOD_NOT_FOUND, "Method not found: %s" % method))


func _compute_wait_ms(args: Dictionary) -> int:
	var default_ms := default_wait_ms if default_wait_ms > 0 else (RAISED_WAIT_SECONDS * 1000 if raised_wait_limit else DEFAULT_WAIT_SECONDS * 1000)
	var cap_ms := default_wait_ms if default_wait_ms > 0 else (MAX_WAIT_SECONDS * 1000 if raised_wait_limit else DEFAULT_WAIT_SECONDS * 1000)
	if args.has("wait_seconds"):
		var ws = args["wait_seconds"]
		if typeof(ws) == TYPE_INT or _is_whole_float(ws):
			var ws_f := float(ws)
			if ws_f > 0.0:
				var max_s := float(cap_ms) / 1000.0
				var min_s := minf(1.0, max_s)
				return int(round(clampf(ws_f, min_s, max_s) * 1000.0))
	return default_ms


func _immediate(on_done: Callable, text: String) -> CallHandle:
	var handle := CallHandle.new(false, on_done, Callable())
	handle._complete(text)
	return handle


func _remove_pending(ctx) -> void:
	_pending.erase(ctx)


func _build_refusal(reason: String, details: Dictionary) -> Dictionary:
	var out: Dictionary = details.duplicate(true)
	out["error"] = str(out.get("error", reason))
	out["reason"] = reason
	return out


func _effective_list_limit(spec: Dictionary, field: String) -> int:
	var limits: Dictionary = spec.get("list_limits", {}) if spec.get("list_limits") is Dictionary else {}
	if limits.has(field):
		var raw = limits[field]
		if typeof(raw) == TYPE_INT or (typeof(raw) == TYPE_FLOAT and is_finite(raw)):
			return int(raw)
		return 0
	return default_list_limit


func _apply_list_limits(spec: Dictionary, final_data: Dictionary) -> void:
	var truncated_fields: Dictionary = {}
	var notices: Array[String] = []
	for key in final_data:
		var field: String = str(key)
		if not (final_data[key] is Array):
			continue
		var limit: int = _effective_list_limit(spec, field)
		if limit <= 0:
			continue
		var arr: Array = final_data[key]
		if arr.size() > limit:
			var original_size := arr.size()
			final_data[key] = arr.slice(0, limit)
			truncated_fields[field] = {"shown": limit, "total": original_size}
			notices.append("List '%s' was cut to %d of %d items." % [field, limit, original_size])

	if not truncated_fields.is_empty():
		final_data["truncated"] = true
		final_data["truncated_fields"] = truncated_fields
		if truncated_fields.size() == 1:
			var only_key: String = str(truncated_fields.keys()[0])
			var info: Dictionary = truncated_fields[only_key]
			final_data["shown"] = info["shown"]
			final_data["total"] = info["total"]
		final_data["cut_notice"] = " ".join(notices)


func _finalize_success(spec: Dictionary, data: Dictionary) -> Dictionary:
	var final_data: Dictionary = data.duplicate(true)
	_apply_list_limits(spec, final_data)

	var ns = final_data.get("next_step", "")
	if not (ns is String and str(ns).strip_edges() != ""):
		var spec_ns: String = str(spec.get("next_step", ""))
		final_data["next_step"] = spec_ns if spec_ns.strip_edges() != "" else "Continue with the next step based on this result."

	return {
		"content": [{"type": "text", "text": JSON.stringify(final_data)}],
		"isError": false,
	}


func _finalize_tool_error(refusal_obj: Dictionary) -> Dictionary:
	return {
		"content": [{"type": "text", "text": JSON.stringify(refusal_obj)}],
		"isError": true,
	}


func _format_result(raw_id: String, result: Dictionary) -> String:
	return "{\"jsonrpc\":\"2.0\",\"id\":" + raw_id + ",\"result\":" + JSON.stringify(result) + "}"


func _format_error(raw_id: String, code: int, message: String) -> String:
	var err := {"code": code, "message": message}
	return "{\"jsonrpc\":\"2.0\",\"id\":" + raw_id + ",\"error\":" + JSON.stringify(err) + "}"


func _cache_get(tool_name: String, key: String) -> Dictionary:
	if not _item_cache.has(tool_name):
		return {"hit": false, "value": null}
	var bucket: Dictionary = _item_cache[tool_name]
	var map: Dictionary = bucket["map"]
	if not map.has(key):
		return {"hit": false, "value": null}
	return {"hit": true, "value": map[key]}


func _cache_put(tool_name: String, key: String, value) -> void:
	if not _item_cache.has(tool_name):
		_item_cache[tool_name] = {"map": {}, "order": []}
	var bucket: Dictionary = _item_cache[tool_name]
	var map: Dictionary = bucket["map"]
	var order: Array = bucket["order"]
	if map.has(key):
		order.erase(key)
	map[key] = value
	order.append(key)
	while order.size() > MAX_CACHE_ENTRIES_PER_TOOL:
		var oldest: String = str(order.pop_front())
		map.erase(oldest)


func _has_in_flight(tool_name: String, key: String) -> bool:
	return _in_flight.has(tool_name) and _in_flight[tool_name].has(key)


func _start_in_flight(tool_name: String, key: String) -> void:
	if not _in_flight.has(tool_name):
		_in_flight[tool_name] = {}
	_in_flight[tool_name][key] = []


func _add_in_flight_waiter(tool_name: String, key: String, cb: Callable) -> void:
	if _has_in_flight(tool_name, key):
		_in_flight[tool_name][key].append(cb)


func _finish_in_flight(tool_name: String, key: String, result) -> void:
	if not _has_in_flight(tool_name, key):
		return
	var waiters: Array = _in_flight[tool_name][key]
	_in_flight[tool_name].erase(key)
	for waiter in waiters:
		if waiter is Callable and waiter.is_valid():
			waiter.call(result, true, "", {})


func _fail_in_flight(tool_name: String, key: String, reason: String, details: Dictionary) -> void:
	if not _has_in_flight(tool_name, key):
		return
	var waiters: Array = _in_flight[tool_name][key]
	_in_flight[tool_name].erase(key)
	for waiter in waiters:
		if waiter is Callable and waiter.is_valid():
			waiter.call(null, false, reason, details)


func _abandon_in_flight(tool_name: String, key: String) -> void:
	if not _has_in_flight(tool_name, key):
		return
	var waiters: Array = _in_flight[tool_name][key]
	_in_flight[tool_name].erase(key)
	for waiter in waiters:
		if waiter is Callable and waiter.is_valid():
			waiter.call(null, false, "", {"_coach_abandon": true})


static func _skip_ws(text: String, pos: int) -> int:
	var n := text.length()
	while pos < n:
		var ch := text[pos]
		if ch == " " or ch == "\t" or ch == "\r" or ch == "\n":
			pos += 1
		else:
			break
	return pos


static func _scan_string(text: String, start: int) -> int:
	var n := text.length()
	var i := start + 1
	while i < n:
		var ch := text[i]
		if ch == "\\":
			i += 2
			continue
		if ch == "\"":
			return i + 1
		i += 1
	return -1


static func _scan_value(text: String, start: int) -> int:
	var n := text.length()
	if start >= n:
		return -1
	var first := text[start]
	if first == "\"":
		return _scan_string(text, start)
	if first == "{" or first == "[":
		var depth := 0
		var i := start
		while i < n:
			var ch := text[i]
			if ch == "\"":
				var end_str := _scan_string(text, i)
				if end_str == -1:
					return -1
				i = end_str
				continue
			if ch == "{" or ch == "[":
				depth += 1
			elif ch == "}" or ch == "]":
				depth -= 1
				if depth == 0:
					return i + 1
			i += 1
		return -1
	var i := start
	while i < n:
		var ch := text[i]
		if ch == "," or ch == "}" or ch == "]" or ch == " " or ch == "\t" or ch == "\r" or ch == "\n":
			break
		i += 1
	return i if i > start else -1


static func _has_unescaped_control_char(token: String) -> bool:
	var n := token.length()
	var i := 1
	while i < n - 1:
		var ch := token[i]
		if ch == "\\":
			i += 2
			continue
		if ch.unicode_at(0) < 32:
			return true
		i += 1
	return false


static func _is_valid_raw_id_token(token: String) -> bool:
	if token == "null":
		return true
	if token.length() >= 2 and token.begins_with("\"") and token.ends_with("\""):
		return not _has_unescaped_control_char(token)
	var pattern := RegEx.create_from_string("^-?(?:0|[1-9][0-9]*)(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$")
	var found := pattern.search(token)
	return found != null and found.get_start() == 0 and found.get_end() == token.length()


static func _join_path(base: String, key: String) -> String:
	return key if base == "" else base + "." + key


static func _is_whole_float(value) -> bool:
	return typeof(value) == TYPE_FLOAT and is_finite(value) and value == floor(value)


static func _matches_type(value, expected_type: String) -> bool:
	var t := typeof(value)
	match expected_type:
		"null":
			return t == TYPE_NIL
		"boolean":
			return t == TYPE_BOOL
		"integer":
			return t == TYPE_INT or _is_whole_float(value)
		"number":
			return t == TYPE_INT or (t == TYPE_FLOAT and is_finite(value))
		"string":
			return t == TYPE_STRING
		"array":
			return t == TYPE_ARRAY
		"object":
			return t == TYPE_DICTIONARY
	return false


static func _json_equal(a, b) -> bool:
	var ta := typeof(a)
	var tb := typeof(b)
	var is_num_a := ta == TYPE_INT or ta == TYPE_FLOAT
	var is_num_b := tb == TYPE_INT or tb == TYPE_FLOAT
	if is_num_a and is_num_b:
		if ta == TYPE_INT and tb == TYPE_INT:
			return a == b
		return is_finite(float(a)) and is_finite(float(b)) and float(a) == float(b)
	if ta != tb:
		return false
	if ta == TYPE_ARRAY:
		var aa: Array = a
		var bb: Array = b
		if aa.size() != bb.size():
			return false
		for i in range(aa.size()):
			if not _json_equal(aa[i], bb[i]):
				return false
		return true
	if ta == TYPE_DICTIONARY:
		var da: Dictionary = a
		var db: Dictionary = b
		if da.size() != db.size():
			return false
		for k in da:
			if not db.has(k) or not _json_equal(da[k], db[k]):
				return false
		return true
	return a == b


static func _validate_schema(value, schema: Dictionary, path: String) -> Dictionary:
	var matched_type := ""
	if schema.has("type"):
		var declared = schema["type"]
		if typeof(declared) == TYPE_STRING:
			if not _matches_type(value, declared):
				return {"ok": false, "argument": path, "reason": "must be %s" % declared}
			matched_type = declared
		elif declared is Array:
			var allowed: Array[String] = []
			for entry in declared:
				if typeof(entry) == TYPE_STRING:
					allowed.append(entry)
					if matched_type == "" and _matches_type(value, entry):
						matched_type = entry
			if matched_type == "":
				return {"ok": false, "argument": path, "reason": "must be one of: %s" % ", ".join(allowed)}

	if schema.has("enum") and schema["enum"] is Array:
		var enum_ok := false
		for candidate in schema["enum"]:
			if _json_equal(value, candidate):
				enum_ok = true
				break
		if not enum_ok:
			return {"ok": false, "argument": path, "reason": "value is not one of the allowed options"}

	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		var num := float(value)
		if schema.has("minimum") and num < float(schema["minimum"]):
			return {"ok": false, "argument": path, "reason": "must be >= %s" % str(schema["minimum"])}
		if schema.has("maximum") and num > float(schema["maximum"]):
			return {"ok": false, "argument": path, "reason": "must be <= %s" % str(schema["maximum"])}

	var sanitized = value
	if matched_type == "integer":
		if typeof(value) == TYPE_FLOAT:
			if not is_finite(value) or value != floor(value) or absf(value) > MAX_SAFE_JSON_INT:
				return {"ok": false, "argument": path, "reason": "must be an integer within safe JSON range"}
			sanitized = int(value)
		elif typeof(value) == TYPE_INT and (value < -9007199254740991 or value > 9007199254740991):
			return {"ok": false, "argument": path, "reason": "must be an integer within safe JSON range"}

	if typeof(sanitized) == TYPE_STRING:
		var s: String = sanitized
		if schema.has("minLength") and s.length() < int(schema["minLength"]):
			return {"ok": false, "argument": path, "reason": "must be at least %d character(s)" % int(schema["minLength"])}
		if schema.has("maxLength") and s.length() > int(schema["maxLength"]):
			return {"ok": false, "argument": path, "reason": "must be at most %d character(s)" % int(schema["maxLength"])}

	if sanitized is Array:
		var arr: Array = sanitized
		if schema.has("minItems") and arr.size() < int(schema["minItems"]):
			return {"ok": false, "argument": path, "reason": "must contain at least %d item(s)" % int(schema["minItems"])}
		if schema.has("maxItems") and arr.size() > int(schema["maxItems"]):
			return {"ok": false, "argument": path, "reason": "must contain at most %d item(s)" % int(schema["maxItems"])}
		if schema.has("items") and schema["items"] is Dictionary:
			var item_schema: Dictionary = schema["items"]
			var out_arr: Array = []
			for i in range(arr.size()):
				var item_path := "%s[%d]" % [path, i] if path != "" else "[%d]" % i
				var item_check := _validate_schema(arr[i], item_schema, item_path)
				if not item_check["ok"]:
					return item_check
				out_arr.append(item_check["value"])
			sanitized = out_arr

	if sanitized is Dictionary:
		var obj: Dictionary = sanitized
		if schema.has("required") and schema["required"] is Array:
			for req_key in schema["required"]:
				var req_name := str(req_key)
				if not obj.has(req_name):
					return {"ok": false, "argument": _join_path(path, req_name), "reason": "missing required argument"}
		var props: Dictionary = schema["properties"] if (schema.has("properties") and schema["properties"] is Dictionary) else {}
		var has_additional := schema.has("additionalProperties")
		var additional = schema.get("additionalProperties", true)
		var out_obj: Dictionary = {}
		for key in obj:
			var key_str := str(key)
			var child_path := _join_path(path, key_str)
			if props.has(key_str) and props[key_str] is Dictionary:
				var prop_check := _validate_schema(obj[key], props[key_str], child_path)
				if not prop_check["ok"]:
					return prop_check
				out_obj[key_str] = prop_check["value"]
			elif has_additional and typeof(additional) == TYPE_BOOL and not additional:
				return {"ok": false, "argument": child_path, "reason": "unexpected argument"}
			elif has_additional and additional is Dictionary:
				var extra_check := _validate_schema(obj[key], additional, child_path)
				if not extra_check["ok"]:
					return extra_check
				out_obj[key_str] = extra_check["value"]
			else:
				out_obj[key_str] = obj[key]
		sanitized = out_obj

	return {"ok": true, "value": sanitized}
