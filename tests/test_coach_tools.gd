extends "res://tests/run.gd".Test

# Tool dispatcher and Coach node (COACH-004): JSON-RPC 2.0 text in, text out, no HTTP.
# Red commit before coach/dispatcher.gd and coach/coach.gd exist.

const Dispatcher = preload("res://coach/dispatcher.gd")
const Coach = preload("res://coach/coach.gd")


class FakeClock:
	var now := 0

	func now_msec() -> int:
		return now


class FakeEngine extends RefCounted:
	var started := false


class FakeNetwork extends RefCounted:
	var calls := 0


func _parse(text: String) -> Dictionary:
	var parser := JSON.new()
	assert_eq(parser.parse(text), OK, "response must be valid JSON: " + text)
	assert_true(parser.data is Dictionary, "response root must be a JSON object")
	return parser.data if parser.data is Dictionary else {}


func _tool_payload(resp: Dictionary) -> Dictionary:
	var result: Dictionary = resp.get("result", {})
	var content: Array = result.get("content", [])
	assert_eq(content.size(), 1, "tool response must have one content item")
	assert_eq(content[0].get("type", ""), "text", "tool content item must be text")
	return _parse(str(content[0].get("text", "")))


func _send_sync(dispatcher, raw_json: String) -> String:
	var handle = dispatcher.dispatch(raw_json)
	assert_true(handle.done, "expected synchronous completion for: " + raw_json)
	return handle.response


func _new_dispatcher(clock = null):
	return Dispatcher.new(clock if clock != null else FakeClock.new())


func test_initialize_negotiates_supported_protocol_versions():
	var d = _new_dispatcher()
	var r1 := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"test","version":"1.0"}}}'))
	assert_eq(r1.result.protocolVersion, "2025-11-25")
	assert_eq(r1.result.serverInfo.name, "p-chess-coach")
	assert_true(r1.result.capabilities.has("tools"))
	assert_eq(r1.result.capabilities.tools.listChanged, false)
	assert_true(r1.result.instructions is String and r1.result.instructions.strip_edges() != "")

	var r2 := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}'))
	assert_eq(r2.result.protocolVersion, "2025-06-18")

	var r3 := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":3,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}'))
	assert_eq(r3.result.protocolVersion, "2025-11-25", "unsupported 2025-03-26 must fall back to 2025-11-25")

	var r4 := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":4,"method":"initialize","params":{"protocolVersion":"2099-01-01"}}'))
	assert_eq(r4.result.protocolVersion, "2025-11-25", "unknown version must fall back to 2025-11-25")


func test_initialize_rejects_bad_params():
	var d = _new_dispatcher()
	var r1 := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":1,"method":"initialize","params":[]}'))
	assert_eq(int(r1.error.code), -32602)
	var r2 := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":123}}'))
	assert_eq(int(r2.error.code), -32602)


func test_notifications_ping_tools_list_and_call_with_meta():
	var d = _new_dispatcher()
	d.register_tool({
		"name": "z_last",
		"description": "Last alphabetically",
		"inputSchema": {"type": "object", "properties": {}},
		"handler": func(_args, ctx): ctx.succeed({"ok": true}),
	})
	d.register_tool({
		"name": "a_echo",
		"description": "Echoes a message",
		"inputSchema": {
			"type": "object",
			"required": ["msg"],
			"properties": {"msg": {"type": "string"}},
			"additionalProperties": false,
		},
		"handler": func(args, ctx): ctx.succeed({"echo": args.msg}),
	})

	# Stateless: notifications and tools/* work without prior initialize.
	assert_eq(_send_sync(d, '{"jsonrpc":"2.0","method":"notifications/initialized"}'), "")
	assert_eq(_send_sync(d, '{"jsonrpc":"2.0","method":"notifications/custom","params":{"a":1}}'), "")

	var ping := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":7,"method":"ping"}'))
	assert_eq(ping.result, {})
	var bad_ping := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":8,"method":"ping","params":"bad"}'))
	assert_eq(int(bad_ping.error.code), -32602)

	var listed := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{"progressToken":0}}}'))
	var tools: Array = listed.result.tools
	assert_eq(tools.size(), 2)
	assert_eq(tools[0].name, "a_echo", "tools/list must be sorted deterministically by name")
	assert_eq(tools[1].name, "z_last")

	var bad_list := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":9,"method":"tools/list","params":42}'))
	assert_eq(int(bad_list.error.code), -32602)

	var call_raw := '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"a_echo","arguments":{"msg":"hi"},"_meta":{"claudecode/toolUseId":"t1","progressToken":2}}}'
	var called := _parse(_send_sync(d, call_raw))
	assert_eq(called.result.isError, false)
	var payload := _tool_payload(called)
	assert_eq(payload.echo, "hi")


func test_exact_json_rpc_id_echo():
	var d = _new_dispatcher()
	var cases := [
		['{"jsonrpc":"2.0","id":0,"method":"ping"}', '"id":0,'],
		['{"jsonrpc":"2.0","id":1,"method":"ping"}', '"id":1,'],
		['{"jsonrpc":"2.0","id":9007199254740993,"method":"ping"}', '"id":9007199254740993,'],
		['{"jsonrpc":"2.0","id":-9007199254740993,"method":"ping"}', '"id":-9007199254740993,'],
		['{"jsonrpc":"2.0","id":"req-1","method":"ping"}', '"id":"req-1",'],
		['{"jsonrpc":"2.0","id":"a\\"b","method":"ping"}', '"id":"a\\"b",'],
		['{"jsonrpc":"2.0","params":{"id":999},"id":42,"method":"ping"}', '"id":42,'],
		['{"jsonrpc":"2.0","\\u0069d":"esc-key","method":"ping"}', '"id":"esc-key",'],
		['{"jsonrpc":"2.0","id":1,"id":2,"method":"ping"}', '"id":1,'],
		['{"jsonrpc":"2.0","id":null,"method":"ping"}', '"id":null,'],
	]
	for pair in cases:
		var text := _send_sync(d, pair[0])
		assert_true(text.contains(pair[1]), "expected %s in %s" % [pair[1], text])
		assert_true(not text.contains("1.0"), "id must never become float 1.0: " + text)
		assert_true(not text.contains("9007199254740992"), "large int id must never be rounded: " + text)


func test_json_rpc_parse_invalid_method_and_param_errors():
	var d = _new_dispatcher()
	# -32700 Parse error, always id: null
	var parse_cases := [
		"",
		"   ",
		'{"jsonrpc":"2.0","id":1,"method":"ping"',
		'{"jsonrpc":"2.0","method":"notifications/initialized"',
		'{"jsonrpc":"2.0","id":"a\\q","method":"ping"}',
		'[{"jsonrpc":"2.0","id":1}',
	]
	for raw in parse_cases:
		var text := _send_sync(d, raw)
		assert_true(text.contains('"id":null,'), "parse error must use id:null for " + raw)
		var resp := _parse(text)
		assert_eq(int(resp.error.code), -32700, "expected -32700 for " + raw)

	# -32600 Invalid Request
	var invalid_cases := [
		'[{"jsonrpc":"2.0","id":1,"method":"ping"}]',
		'123',
		'"hello"',
		'true',
		'null',
		'{"jsonrpc":"2.0","id":{},"method":"ping"}',
		'{"jsonrpc":"2.0","id":[],"method":"ping"}',
		'{"jsonrpc":"2.0","id":true,"method":"ping"}',
		'{"jsonrpc":"2.0","id":false,"method":"ping"}',
		'{"jsonrpc":"1.0","id":5,"method":"ping"}',
		'{"id":6,"method":"ping"}',
		'{"jsonrpc":"2.0","id":7}',
		'{"jsonrpc":"2.0","id":8,"method":""}',
		'{"jsonrpc":"2.0","id":9,"method":42}',
	]
	for raw in invalid_cases:
		var resp := _parse(_send_sync(d, raw))
		assert_eq(int(resp.error.code), -32600, "expected -32600 for " + raw)

	# -32600 with valid raw id preserved
	var bad_ver := _send_sync(d, '{"jsonrpc":"1.0","id":9007199254740993,"method":"ping"}')
	assert_true(bad_ver.contains('"id":9007199254740993,'), "valid raw id preserved on -32600")

	# -32601 Unknown method (e.g. Claude server/discover probe)
	var disc := _send_sync(d, '{"jsonrpc":"2.0","id":"server-discover-probe-1","method":"server/discover"}')
	assert_true(disc.contains('"id":"server-discover-probe-1",'))
	assert_eq(int(_parse(disc).error.code), -32601)

	# -32602 Malformed tools/call params and unknown tool
	var bad_params := [
		'{"jsonrpc":"2.0","id":1,"method":"tools/call"}',
		'{"jsonrpc":"2.0","id":2,"method":"tools/call","params":[]}',
		'{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":""}}',
		'{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":123}}',
		'{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"nope","arguments":"bad"}}',
		'{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"does_not_exist","arguments":{}}}',
	]
	for raw in bad_params:
		var resp := _parse(_send_sync(d, raw))
		assert_eq(int(resp.error.code), -32602, "expected -32602 for " + raw)


func test_schema_validation_refusals_and_integer_coercion():
	var d = _new_dispatcher()
	var seen := {}
	d.register_tool({
		"name": "check_args",
		"description": "Tests schema validation",
		"inputSchema": {
			"type": "object",
			"required": ["limit", "mode"],
			"additionalProperties": false,
			"properties": {
				"limit": {"type": "integer", "minimum": 1, "maximum": 10},
				"ratio": {"type": "number", "minimum": 0.0, "maximum": 1.0},
				"mode": {"type": "string", "enum": ["fast", "full"]},
				"tag": {"type": "string", "minLength": 2, "maxLength": 5},
				"flag": {"type": "boolean"},
				"lines": {
					"type": "array",
					"minItems": 1,
					"maxItems": 3,
					"items": {
						"type": "object",
						"required": ["fen"],
						"properties": {"fen": {"type": "string"}},
					},
				},
			},
		},
		"handler": func(args, ctx):
			seen["limit"] = args.limit
			seen["limit_type"] = typeof(args.limit)
			ctx.succeed({"limit": args.limit}),
	})

	var bad_cases := [
		['{"mode":"fast"}', "limit"],
		['{"limit":"5","mode":"fast"}', "limit"],
		['{"limit":1.5,"mode":"fast"}', "limit"],
		['{"limit":true,"mode":"fast"}', "limit"],
		['{"limit":0,"mode":"fast"}', "limit"],
		['{"limit":11,"mode":"fast"}', "limit"],
		['{"limit":5,"mode":"fast","ratio":true}', "ratio"],
		['{"limit":5,"mode":"turbo"}', "mode"],
		['{"limit":5,"mode":"fast","tag":"a"}', "tag"],
		['{"limit":5,"mode":"fast","tag":"abcdef"}', "tag"],
		['{"limit":5,"mode":"fast","flag":"yes"}', "flag"],
		['{"limit":5,"mode":"fast","extra":1}', "extra"],
		['{"limit":5,"mode":"fast","lines":[]}', "lines"],
		['{"limit":5,"mode":"fast","lines":[{"fen":"ok"},{}]}', "lines[1].fen"],
	]
	for pair in bad_cases:
		var raw: String = '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"check_args","arguments":' + str(pair[0]) + '}}'
		var resp := _parse(_send_sync(d, raw))
		assert_eq(resp.result.isError, true, "expected isError:true for " + pair[0])
		var refusal := _tool_payload(resp)
		assert_eq(refusal.get("argument", ""), pair[1], "refusal must name argument for " + pair[0])
		assert_true(refusal.get("reason", "") != "", "refusal must state reason for " + pair[0])

	# Whole-number float from JSON must coerce to GDScript int for handler.
	var ok_raw := '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"check_args","arguments":{"limit":5.0,"mode":"fast"}}}'
	var ok_resp := _parse(_send_sync(d, ok_raw))
	assert_eq(ok_resp.result.isError, false)
	assert_eq(seen.get("limit"), 5)
	assert_eq(seen.get("limit_type"), TYPE_INT, "JSON whole float must be coerced to TYPE_INT")


func test_domain_refusal_preserves_details():
	var d = _new_dispatcher()
	d.register_tool({
		"name": "refuse_me",
		"description": "Always refuses",
		"inputSchema": {"type": "object", "properties": {}},
		"handler": func(_args, ctx):
			ctx.refuse("accepted move loses too much", {
				"item": "step-2",
				"engine_line": "e2e4 d7d5",
			}),
	})
	var resp := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"refuse_me","arguments":{}}}'))
	assert_eq(resp.result.isError, true)
	var refusal := _tool_payload(resp)
	assert_eq(refusal.reason, "accepted move loses too much")
	assert_eq(refusal.item, "step-2")
	assert_eq(refusal.engine_line, "e2e4 d7d5")


func test_async_non_blocking_late_answer_and_cancel():
	var clock := FakeClock.new()
	var d = _new_dispatcher(clock)
	var pending_ctx := []
	d.register_tool({
		"name": "slow_echo",
		"description": "Finishes later",
		"is_wait": true,
		"inputSchema": {"type": "object", "properties": {"value": {"type": "string"}}},
		"handler": func(args, ctx):
			pending_ctx.append([ctx, args.get("value", "")]),
	})

	var done_cb_texts := []
	var signal_texts := []
	var handle = d.dispatch('{"jsonrpc":"2.0","id":9007199254740993,"method":"tools/call","params":{"name":"slow_echo","arguments":{"value":"later"}}}', func(text): done_cb_texts.append(text))
	handle.completed.connect(func(text): signal_texts.append(text))

	assert_true(not handle.done, "async tool must not block dispatch")
	assert_true(d.has_active_wait(), "active wait must be tracked")
	assert_eq(done_cb_texts.size(), 0)
	assert_eq(signal_texts.size(), 0)

	pending_ctx[0][0].succeed({"value": pending_ctx[0][1]})
	assert_true(handle.done, "handle must finish when context succeeds")
	assert_true(not d.has_active_wait(), "active wait must clear after completion")
	assert_eq(done_cb_texts.size(), 1)
	assert_eq(signal_texts.size(), 1)
	assert_true(handle.response.contains('"id":9007199254740993,'))
	var payload := _tool_payload(_parse(handle.response))
	assert_eq(payload.value, "later")
	assert_true(payload.next_step is String and payload.next_step != "")

	# Cancel must prevent callback/signal even if late worker finishes afterward.
	var cancelled_fired := [0]
	var h2 = d.dispatch('{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"slow_echo","arguments":{"value":"gone"}}}', func(_t): cancelled_fired[0] += 1)
	h2.completed.connect(func(_t): cancelled_fired[0] += 1)
	assert_true(d.has_active_wait())
	h2.cancel()
	assert_true(not d.has_active_wait(), "cancel must remove active wait")
	pending_ctx[1][0].succeed({"value": "too late"})
	assert_eq(cancelled_fired[0], 0, "cancelled handle must not fire callback or signal")


func test_wait_limit_default_45s_and_raised_100s_to_110s():
	var clock := FakeClock.new()
	var d = _new_dispatcher(clock)
	d.register_tool({
		"name": "wait_never",
		"description": "Holds until timeout",
		"inputSchema": {"type": "object", "properties": {"wait_seconds": {"type": "integer"}}},
		"handler": func(_args, _ctx): pass,
	})

	# Default unconfigured: cuts off at 45 s.
	var h1 = d.dispatch('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"wait_never","arguments":{}}}')
	clock.now = 44999
	d.poll()
	assert_true(not h1.done, "must still wait at 44999 ms")
	clock.now = 45000
	d.poll()
	assert_true(h1.done, "must time out at 45000 ms")

	# Even if caller asks for wait_seconds: 110, unconfigured dispatcher stays capped at 45 s.
	clock.now = 0
	var h2 = d.dispatch('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"wait_never","arguments":{"wait_seconds":110}}}')
	clock.now = 44999
	d.poll()
	assert_true(not h2.done)
	clock.now = 45000
	d.poll()
	assert_true(h2.done, "unconfigured dispatcher must cap wait_seconds at 45 s")

	# Raised limit: 100 s default.
	clock.now = 0
	d.raised_wait_limit = true
	var h3 = d.dispatch('{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"wait_never","arguments":{}}}')
	clock.now = 99999
	d.poll()
	assert_true(not h3.done)
	clock.now = 100000
	d.poll()
	assert_true(h3.done, "raised dispatcher must default to 100 s")

	# Raised limit with wait_seconds: 110 -> 110 s.
	clock.now = 0
	var h4 = d.dispatch('{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"wait_never","arguments":{"wait_seconds":110}}}')
	clock.now = 109999
	d.poll()
	assert_true(not h4.done)
	clock.now = 110000
	d.poll()
	assert_true(h4.done, "raised dispatcher must allow 110 s")

	# Raised limit with wait_seconds: 300 -> clamped at 110 s.
	clock.now = 0
	var h5 = d.dispatch('{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"wait_never","arguments":{"wait_seconds":300}}}')
	clock.now = 109999
	d.poll()
	assert_true(not h5.done)
	clock.now = 110000
	d.poll()
	assert_true(h5.done, "raised dispatcher must clamp wait_seconds at 110 s")


func test_partial_result_and_no_repeated_work():
	var clock := FakeClock.new()
	var d = _new_dispatcher(clock)
	var runs := {}
	var callbacks := {}
	d.register_tool({
		"name": "batch_check",
		"description": "Checks several items slowly",
		"inputSchema": {"type": "object", "required": ["items"], "properties": {"items": {"type": "array", "items": {"type": "string"}}}},
		"handler": func(args, ctx):
			ctx.run_items(
				args.items,
				func(item): return item,
				func(item, finish_cb):
					runs[item] = runs.get(item, 0) + 1
					callbacks[item] = finish_cb,
				{"list_key": "items"}
			),
	})

	var req := '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"batch_check","arguments":{"items":["a","b","c","d","e"]}}}'
	var h1 = d.dispatch(req)
	assert_true(not h1.done)
	assert_eq(runs.get("a", 0), 1)

	callbacks["a"].call({"id": "a", "score": 1})
	assert_eq(runs.get("b", 0), 1)
	callbacks["b"].call({"id": "b", "score": 2})
	assert_eq(runs.get("c", 0), 1, "item c started in flight before timeout")

	# Deadline hits while c is in flight.
	clock.now = 45000
	d.poll()
	assert_true(h1.done, "must return partial result at 45 s")
	var p1 := _tool_payload(_parse(h1.response))
	assert_eq(p1.partial, true)
	assert_eq(p1.items.size(), 2)
	assert_eq(p1.completed, 2)
	assert_eq(p1.pending, 3)
	assert_true(str(p1.next_step).to_lower().contains("call batch_check again"), "next_step must instruct caller to call again: " + str(p1.next_step))

	# Item c finishes AFTER timeout — must still be cached!
	callbacks["c"].call({"id": "c", "score": 3})

	# Second call must reuse cached a, b, c and only execute d and e.
	clock.now = 46000
	var h2 = d.dispatch(req.replace('"id":11', '"id":12'))
	assert_true(not h2.done)
	assert_eq(runs.get("a", 0), 1, "a must not repeat")
	assert_eq(runs.get("b", 0), 1, "b must not repeat")
	assert_eq(runs.get("c", 0), 1, "in-flight c finished after timeout must not repeat")
	assert_eq(runs.get("d", 0), 1)
	callbacks["d"].call({"id": "d", "score": 4})
	assert_eq(runs.get("e", 0), 1)
	callbacks["e"].call({"id": "e", "score": 5})

	assert_true(h2.done)
	var p2 := _tool_payload(_parse(h2.response))
	assert_eq(p2.partial, false)
	assert_eq(p2.completed, 5)
	assert_eq(p2.pending, 0)
	assert_eq(p2.items.size(), 5)


func test_transient_refusal_not_cached():
	var clock := FakeClock.new()
	var d = _new_dispatcher(clock)
	var attempts := [0]
	d.register_tool({
		"name": "flaky_batch",
		"description": "Fails first attempt transiently",
		"inputSchema": {"type": "object", "properties": {"items": {"type": "array", "items": {"type": "string"}}}},
		"handler": func(args, ctx):
			ctx.run_items(
				args.items,
				func(item): return item,
				func(item, finish_cb):
					attempts[0] += 1
					if attempts[0] == 1:
						ctx.refuse("engine busy", {"item": item})
					else:
						finish_cb.call({"item": item, "ok": true}),
				{"list_key": "items"}
			),
	})

	var r1 := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"flaky_batch","arguments":{"items":["p1"]}}}'))
	assert_eq(r1.result.isError, true)
	var r2 := _parse(_send_sync(d, '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"flaky_batch","arguments":{"items":["p1"]}}}'))
	assert_eq(r2.result.isError, false)
	assert_eq(attempts[0], 2, "transient refusal must not be cached")


func test_next_step_and_cut_list():
	var d = _new_dispatcher()
	d.register_tool({
		"name": "list_tool",
		"description": "Returns a list",
		"list_limit": 3,
		"inputSchema": {"type": "object", "properties": {"n": {"type": "integer"}}},
		"handler": func(args, ctx):
			var out := []
			for i in range(args.n):
				out.append(i)
			ctx.succeed({"items": out}),
	})
	d.register_tool({
		"name": "custom_next",
		"description": "Custom next_step",
		"next_step": "Spec default step",
		"inputSchema": {"type": "object", "properties": {"custom": {"type": "string"}}},
		"handler": func(args, ctx):
			var data := {"ok": true}
			if args.has("custom"):
				data["next_step"] = args.custom
			ctx.succeed(data),
	})

	# Over limit -> cut + notice + fallback next_step.
	var cut := _tool_payload(_parse(_send_sync(d, '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_tool","arguments":{"n":5}}}')))
	assert_eq(cut.items.map(func(x): return int(x)), [0, 1, 2])
	assert_eq(cut.truncated, true)
	assert_eq(cut.shown, 3)
	assert_eq(cut.total, 5)
	assert_true(str(cut.cut_notice).contains("3") and str(cut.cut_notice).contains("5"))
	assert_true(cut.next_step is String and cut.next_step.strip_edges() != "")

	# At limit -> untouched.
	var exact := _tool_payload(_parse(_send_sync(d, '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_tool","arguments":{"n":3}}}')))
	assert_eq(exact.items.map(func(x): return int(x)), [0, 1, 2])
	assert_true(not exact.get("truncated", false), "list at limit must not be marked truncated")

	# Custom next_step vs spec default.
	var c1 := _tool_payload(_parse(_send_sync(d, '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"custom_next","arguments":{}}}')))
	assert_eq(c1.next_step, "Spec default step")
	var c2 := _tool_payload(_parse(_send_sync(d, '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"custom_next","arguments":{"custom":"Handler wins"}}}')))
	assert_eq(c2.next_step, "Handler wins")


func test_coach_node_defaults_and_injected_fakes():
	var coach = Coach.new()
	assert_true(coach.dispatcher != null)
	assert_eq(coach.user_dir, "user://coach")
	assert_true(coach.engine != null)
	assert_true(not coach.engine.available, "Coach.new() must not spawn Stockfish")
	assert_true(coach.network != null)
	assert_true(coach.clock != null)
	var listed := _parse(_send_sync(coach.dispatcher, '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'))
	assert_eq(listed.result.tools, [], "COACH-004 registers no real tools yet")
	coach.free()

	var fake_clock := FakeClock.new()
	var fake_engine := FakeEngine.new()
	var fake_net := FakeNetwork.new()
	var injected = Coach.new({
		"user_dir": "user://test_coach_tmp",
		"engine": fake_engine,
		"network": fake_net,
		"clock": fake_clock,
	})
	assert_eq(injected.user_dir, "user://test_coach_tmp")
	assert_true(injected.engine == fake_engine)
	assert_true(injected.network == fake_net)
	assert_true(injected.clock == fake_clock)

	injected.dispatcher.register_tool({
		"name": "hold",
		"description": "Holds for timeout",
		"inputSchema": {"type": "object", "properties": {}},
		"handler": func(_args, _ctx): pass,
	})
	var h = injected.dispatch('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"hold","arguments":{}}}')
	assert_true(not h.done)
	fake_clock.now = 45000
	injected.poll()
	assert_true(h.done, "coach.poll() must drive dispatcher.poll() using fake clock")
	injected.free()
