extends RefCounted

# Local Streamable HTTP server for the coach MCP dispatcher (COACH-005).
# Binds strictly to 127.0.0.1, validates Origin and Bearer token before reaching
# the dispatcher, handles framing on background threads, and marshals dispatch()
# strictly onto the main thread inside poll().

const DEFAULT_HOST := "127.0.0.1"
const DEFAULT_PORT := 47391
const MCP_PATH := "/mcp"
const TOKEN_FILE := "token"
const MAX_HEADER_BYTES := 64 * 1024
const MAX_BODY_BYTES := 2 * 1024 * 1024
const MAX_CONNECTIONS := 32
const ACCEPT_SLEEP_MS := 5
const READ_SLEEP_MS := 2
const WAIT_FAST_MS := 2
const WAIT_IDLE_MS := 10
const WAIT_FAST_WINDOW_MS := 50
const IDLE_TIMEOUT_MS := 120000
const WRITE_TIMEOUT_MS := 15000

const _HEADER_SEP := [13, 10, 13, 10]
const _CRLF := [13, 10]

var host: String = DEFAULT_HOST
var port: int = DEFAULT_PORT
var running: bool = false
var port_in_use: bool = false
var error: String = ""
var user_dir: String = "user://coach"
var token_path: String = ""
var last_request_msec: int = -1
var last_request_unix: int = -1

var _dispatcher = null
var _clock = null
var _token: String = ""
var _tcp := TCPServer.new()
var _accept_thread: Thread = null
var _state_mutex := Mutex.new()
var _workers_mutex := Mutex.new()
var _queue_mutex := Mutex.new()
var _stopping: bool = false
var _workers: Array = []
var _incoming_jobs: Array = []
var _active_jobs: Array = []


class WorkerEntry extends RefCounted:
	var thread: Thread = null
	var done: bool = false


class DispatchJob extends RefCounted:
	var raw_json: String = ""
	var response: String = ""
	var done: bool = false
	var cancelled: bool = false
	var lock := Mutex.new()
	var sem := Semaphore.new()
	# Strictly main-thread only: never read or written by worker threads.
	var handle = null


func _init(dispatcher, p_user_dir: String = "user://coach", clock = null) -> void:
	_dispatcher = dispatcher
	user_dir = p_user_dir if p_user_dir != "" else "user://coach"
	_clock = clock
	token_path = user_dir.path_join(TOKEN_FILE)


func ensure_token() -> bool:
	var abs_dir := ProjectSettings.globalize_path(user_dir)
	var abs_token := abs_dir.path_join(TOKEN_FILE)
	token_path = abs_token
	if DirAccess.dir_exists_absolute(abs_token):
		error = "Could not read coach token path because it is a directory."
		return false
	if FileAccess.file_exists(abs_token):
		var rf := FileAccess.open(abs_token, FileAccess.READ)
		if rf == null:
			error = "Could not read coach token file (error %d)." % FileAccess.get_open_error()
			return false
		var raw := rf.get_as_text()
		var read_err := rf.get_error()
		rf.close()
		if read_err != OK and read_err != ERR_FILE_EOF:
			error = "Could not read coach token file (error %d)." % read_err
			return false
		var existing := _strip_trailing_eol(raw)
		if existing.length() == 64 and _is_hex_digits(existing):
			_token = existing
			return true
		# Corrupt/invalid content (e.g. truncated or multiline): regenerate a fresh 64-hex token.
	var mk_err := DirAccess.make_dir_recursive_absolute(abs_dir)
	if mk_err != OK and not DirAccess.dir_exists_absolute(abs_dir):
		error = "Could not create coach user directory (error %d)." % mk_err
		return false
	var generated := Crypto.new().generate_random_bytes(32).hex_encode()
	var f := FileAccess.open(abs_token, FileAccess.WRITE)
	if f == null:
		error = "Could not write coach token file (error %d)." % FileAccess.get_open_error()
		return false
	f.store_string(generated)
	var write_err := f.get_error()
	f.close()
	if write_err != OK:
		error = "Could not save coach token file (error %d)." % write_err
		return false
	_token = generated
	return true


func start(p_port: int = DEFAULT_PORT) -> int:
	if running:
		stop()
	error = ""
	port_in_use = false
	host = DEFAULT_HOST
	port = p_port
	if not ensure_token():
		running = false
		return ERR_CANT_CREATE

	_tcp = TCPServer.new()
	var err := _tcp.listen(p_port, DEFAULT_HOST)
	if err != OK:
		running = false
		if err == ERR_ALREADY_IN_USE:
			port_in_use = true
			error = "Port %d is already in use on %s. Close the other P-Chess window or free port %d to connect your coach." % [p_port, DEFAULT_HOST, p_port]
		else:
			error = "Could not listen on %s:%d (error %d)." % [DEFAULT_HOST, p_port, err]
		return err

	var local_port := _tcp.get_local_port()
	if local_port > 0:
		port = local_port

	_state_mutex.lock()
	_stopping = false
	_state_mutex.unlock()
	running = true
	_accept_thread = Thread.new()
	var t_err := _accept_thread.start(Callable(self, "_accept_loop"))
	if t_err != OK:
		_accept_thread = null
		_tcp.stop()
		running = false
		error = "Could not start coach server thread (error %d)." % t_err
		return t_err
	return OK


func stop() -> void:
	_state_mutex.lock()
	_stopping = true
	_state_mutex.unlock()

	# Join the accept thread before stopping _tcp so the two never race on _tcp.
	if _accept_thread != null:
		_accept_thread.wait_to_finish()
		_accept_thread = null

	_tcp.stop()

	var to_join: Array = []
	_workers_mutex.lock()
	to_join = _workers.duplicate()
	_workers.clear()
	_workers_mutex.unlock()
	for entry in to_join:
		if entry.thread != null:
			entry.thread.wait_to_finish()
			entry.thread = null

	var dropped_incoming: Array = []
	_queue_mutex.lock()
	dropped_incoming = _incoming_jobs.duplicate()
	_incoming_jobs.clear()
	_queue_mutex.unlock()
	for job in dropped_incoming:
		job.lock.lock()
		job.cancelled = true
		job.done = true
		job.lock.unlock()
		job.sem.post()

	var dropped_active := _active_jobs.duplicate()
	_active_jobs.clear()
	for job in dropped_active:
		var h = job.handle
		job.handle = null
		job.lock.lock()
		job.cancelled = true
		job.done = true
		job.lock.unlock()
		job.sem.post()
		if h != null:
			h.cancel()

	running = false


func status() -> String:
	if _dispatcher != null and _dispatcher.has_active_wait():
		return "listening"
	if last_request_msec >= 0:
		return "connected"
	return "not connected"


func poll() -> void:
	var incoming: Array = []
	_queue_mutex.lock()
	if not _incoming_jobs.is_empty():
		incoming = _incoming_jobs.duplicate()
		_incoming_jobs.clear()
	_queue_mutex.unlock()

	for job in incoming:
		job.lock.lock()
		var was_cancelled: bool = job.cancelled
		job.lock.unlock()
		if was_cancelled or _dispatcher == null:
			_finish_job(job, "")
			continue
		last_request_msec = _now_msec()
		last_request_unix = _now_unix()
		var job_ref: DispatchJob = job
		var handle = _dispatcher.dispatch(job.raw_json, func(text: String) -> void:
			_finish_job(job_ref, text))
		job.handle = handle
		if handle == null or handle.done:
			job.handle = null
		else:
			_active_jobs.append(job)

	if _dispatcher != null:
		_dispatcher.poll()

	var still_active: Array = []
	for job in _active_jobs:
		job.lock.lock()
		var cancelled: bool = job.cancelled
		var done: bool = job.done
		job.lock.unlock()
		if done:
			job.handle = null
			continue
		if cancelled:
			var h = job.handle
			job.handle = null
			if h != null:
				h.cancel()
			continue
		still_active.append(job)
	_active_jobs = still_active


func _finish_job(job: DispatchJob, text: String) -> void:
	job.lock.lock()
	if job.done:
		job.lock.unlock()
		return
	job.response = text
	job.done = true
	job.lock.unlock()
	job.sem.post()


func _now_msec() -> int:
	if _clock != null and _clock.has_method("now_msec"):
		return int(_clock.now_msec())
	return Time.get_ticks_msec()


func _now_unix() -> int:
	if _clock != null and _clock.has_method("now_unix"):
		return int(_clock.now_unix())
	return int(Time.get_unix_time_from_system())


func _is_stopping() -> bool:
	_state_mutex.lock()
	var s := _stopping
	_state_mutex.unlock()
	return s


func _accept_loop() -> void:
	while not _is_stopping():
		_reap_finished_workers()
		if _tcp.is_connection_available():
			var peer := _tcp.take_connection()
			if peer != null:
				_workers_mutex.lock()
				var active_count := _workers.size()
				_workers_mutex.unlock()
				if active_count >= MAX_CONNECTIONS:
					peer.disconnect_from_host()
					continue
				var entry := WorkerEntry.new()
				var t := Thread.new()
				entry.thread = t
				var err := t.start(Callable(self, "_serve_connection").bind(peer, entry))
				if err == OK:
					_workers_mutex.lock()
					_workers.append(entry)
					_workers_mutex.unlock()
				else:
					peer.disconnect_from_host()
		else:
			OS.delay_msec(ACCEPT_SLEEP_MS)


func _reap_finished_workers() -> void:
	var finished: Array = []
	_workers_mutex.lock()
	var alive: Array = []
	for entry in _workers:
		if entry.done:
			finished.append(entry)
		else:
			alive.append(entry)
	_workers = alive
	_workers_mutex.unlock()
	for entry in finished:
		if entry.thread != null:
			entry.thread.wait_to_finish()
			entry.thread = null


func _serve_connection(peer: StreamPeerTCP, entry: WorkerEntry) -> void:
	var buf := PackedByteArray()
	var keep_alive := true
	while keep_alive and not _is_stopping():
		var deadline := Time.get_ticks_msec() + IDLE_TIMEOUT_MS
		var req := _read_headers(peer, buf, deadline)
		if req["eof"]:
			break
		if not req["ok"]:
			var err_status: int = int(req["status"])
			var err_reason: String = str(req["reason"])
			var err_body := JSON.stringify({"error": str(req["message"])})
			_send_response(peer, err_status, err_reason, "application/json", err_body.to_utf8_buffer(), {}, false)
			break

		var method: String = str(req["method"])
		var target: String = str(req["target"])
		var headers: Dictionary = req["headers"]
		var version: String = str(req["version"])
		var has_body: bool = bool(req["has_cl"]) or bool(req["has_te"])
		keep_alive = _wants_keep_alive(version, headers)

		# 1. Origin check BEFORE reading body (strictly absent or exact local loopback http origin).
		var origin_count: int = int(req["origin_count"])
		if origin_count > 1 or (origin_count == 1 and not _is_allowed_origin(str(headers.get("origin", "")))):
			var resp_ka := keep_alive and not has_body
			_send_response(peer, 403, "Forbidden", "application/json", '{"error":"origin rejected"}'.to_utf8_buffer(), {}, resp_ka)
			if not resp_ka:
				break
			buf = req["remainder"]
			continue

		# 2. Constant-time Bearer token check BEFORE reading body.
		var auth_count: int = int(req["auth_count"])
		if auth_count != 1 or not _is_valid_auth(str(headers.get("authorization", "")), _token):
			var resp_ka := keep_alive and not has_body
			_send_response(
				peer,
				401,
				"Unauthorized",
				"application/json",
				'{"error":"unauthorized"}'.to_utf8_buffer(),
				{"WWW-Authenticate": "Bearer"},
				resp_ka
			)
			if not resp_ka:
				break
			buf = req["remainder"]
			continue

		# 3. Path check.
		var path := target
		var q_pos := path.find("?")
		if q_pos != -1:
			path = path.substr(0, q_pos)
		if path != MCP_PATH:
			var resp_ka := keep_alive and not has_body
			_send_response(peer, 404, "Not Found", "text/plain", PackedByteArray(), {}, resp_ka)
			if not resp_ka:
				break
			buf = req["remainder"]
			continue

		# 4. Method check.
		if method != "POST":
			var resp_ka := keep_alive and not has_body
			_send_response(
				peer,
				405,
				"Method Not Allowed",
				"text/plain",
				PackedByteArray(),
				{"Allow": "POST"},
				resp_ka
			)
			if not resp_ka:
				break
			buf = req["remainder"]
			continue

		# 5. Read request body now that Origin, auth, path, and method passed.
		var body_res := _read_body(peer, req, deadline)
		if body_res["eof"]:
			break
		if not body_res["ok"]:
			var b_status: int = int(body_res["status"])
			var b_reason: String = str(body_res["reason"])
			var b_body := JSON.stringify({"error": str(body_res["message"])})
			_send_response(peer, b_status, b_reason, "application/json", b_body.to_utf8_buffer(), {}, false)
			break
		buf = body_res["remainder"]
		var body_bytes: PackedByteArray = body_res["body"]

		# 6. Dispatch on the main thread and wait without blocking frames or ignoring disconnects.
		var job := DispatchJob.new()
		job.raw_json = body_bytes.get_string_from_utf8()
		_queue_mutex.lock()
		_incoming_jobs.append(job)
		_queue_mutex.unlock()

		var wait_start := Time.get_ticks_msec()
		var completed := false
		var disconnected := false
		while not _is_stopping():
			if job.sem.try_wait():
				completed = true
				break
			job.lock.lock()
			var j_done := job.done
			job.lock.unlock()
			if j_done:
				completed = true
				break
			peer.poll()
			var st := peer.get_status()
			if st != StreamPeerTCP.STATUS_CONNECTED:
				disconnected = true
				break
			var elapsed := Time.get_ticks_msec() - wait_start
			OS.delay_msec(WAIT_FAST_MS if elapsed < WAIT_FAST_WINDOW_MS else WAIT_IDLE_MS)

		if not completed:
			job.lock.lock()
			job.cancelled = true
			job.lock.unlock()
			if disconnected:
				break
			break

		job.lock.lock()
		var was_cancelled := job.cancelled
		var resp_text := job.response
		job.lock.unlock()
		if was_cancelled or _is_stopping():
			break

		if resp_text == "":
			if not _send_response(peer, 202, "Accepted", "", PackedByteArray(), {}, keep_alive):
				break
		else:
			var http_status := 200
			var http_reason := "OK"
			if resp_text.contains('"error":{"code":-32700,') or resp_text.contains('"error":{"code":-32600,'):
				http_status = 400
				http_reason = "Bad Request"
			if not _send_response(peer, http_status, http_reason, "application/json", resp_text.to_utf8_buffer(), {}, keep_alive):
				break

	peer.disconnect_from_host()
	entry.done = true


func _read_more(peer: StreamPeerTCP, buf: PackedByteArray, deadline_ms: int) -> Dictionary:
	while not _is_stopping():
		peer.poll()
		var st := peer.get_status()
		if st != StreamPeerTCP.STATUS_CONNECTED:
			return {"ok": false, "eof": true, "buf": buf}
		var avail := peer.get_available_bytes()
		if avail > 0:
			var res := peer.get_partial_data(avail)
			var err := int(res[0])
			var chunk: PackedByteArray = res[1]
			if err == OK and not chunk.is_empty():
				buf.append_array(chunk)
				return {"ok": true, "eof": false, "buf": buf}
			if err != OK and err != ERR_BUSY:
				return {"ok": false, "eof": true, "buf": buf}
		if Time.get_ticks_msec() >= deadline_ms:
			return {"ok": false, "eof": true, "buf": buf}
		OS.delay_msec(READ_SLEEP_MS)
	return {"ok": false, "eof": true, "buf": buf}


func _read_headers(peer: StreamPeerTCP, initial_buf: PackedByteArray, deadline: int) -> Dictionary:
	var buf := initial_buf
	var header_end := _find_seq(buf, _HEADER_SEP, 0)
	while header_end == -1:
		if buf.size() > MAX_HEADER_BYTES:
			return _http_err(400, "Bad Request", "Headers too large")
		var more := _read_more(peer, buf, deadline)
		if not more["ok"]:
			return {"ok": false, "eof": true}
		buf = more["buf"]
		header_end = _find_seq(buf, _HEADER_SEP, 0)

	if header_end > MAX_HEADER_BYTES:
		return _http_err(400, "Bad Request", "Headers too large")

	var header_text := buf.slice(0, header_end).get_string_from_ascii()
	var after_headers := buf.slice(header_end + 4)

	var lines := header_text.split("\r\n")
	if lines.is_empty():
		return _http_err(400, "Bad Request", "Empty request")
	var req_parts := lines[0].split(" ")
	if req_parts.size() != 3:
		return _http_err(400, "Bad Request", "Malformed request line")
	var method := req_parts[0]
	var target := req_parts[1]
	var version := req_parts[2]
	if not _is_http_token(method) or not target.begins_with("/") or (version != "HTTP/1.1" and version != "HTTP/1.0"):
		return _http_err(400, "Bad Request", "Invalid request line")

	var headers := {}
	var origin_count := 0
	var auth_count := 0
	var has_cl := false
	var cl_value := ""
	var has_te := false
	var te_value := ""
	for i in range(1, lines.size()):
		var line := lines[i]
		if line.find("\n") != -1 or line.find("\r") != -1:
			return _http_err(400, "Bad Request", "Malformed header line")
		var colon := line.find(":")
		if colon <= 0:
			return _http_err(400, "Bad Request", "Malformed header")
		var name := line.substr(0, colon)
		if not _is_http_token(name):
			return _http_err(400, "Bad Request", "Invalid header name")
		var lower := name.to_lower()
		var value := line.substr(colon + 1).strip_edges()
		if lower == "origin":
			origin_count += 1
			headers[lower] = value
		elif lower == "authorization":
			auth_count += 1
			headers[lower] = value
		elif lower == "content-length":
			if has_cl and cl_value != value:
				return _http_err(400, "Bad Request", "Conflicting Content-Length headers")
			has_cl = true
			cl_value = value
			headers[lower] = value
		elif lower == "transfer-encoding":
			if has_te:
				te_value += "," + value
			else:
				has_te = true
				te_value = value
			headers[lower] = te_value
		elif lower == "connection":
			if headers.has(lower):
				headers[lower] = str(headers[lower]) + "," + value
			else:
				headers[lower] = value
		else:
			headers[lower] = value

	if has_te and has_cl:
		return _http_err(400, "Bad Request", "Both Transfer-Encoding and Content-Length present")
	if has_te and te_value.strip_edges().to_lower() != "chunked":
		return _http_err(400, "Bad Request", "Unsupported Transfer-Encoding")
	if has_cl and not _is_digits(cl_value):
		return _http_err(400, "Bad Request", "Invalid Content-Length")

	return {
		"ok": true,
		"eof": false,
		"method": method,
		"target": target,
		"version": version,
		"headers": headers,
		"origin_count": origin_count,
		"auth_count": auth_count,
		"has_cl": has_cl,
		"cl_value": cl_value,
		"has_te": has_te,
		"te_value": te_value,
		"remainder": after_headers,
	}


func _read_body(peer: StreamPeerTCP, req: Dictionary, deadline: int) -> Dictionary:
	var body := PackedByteArray()
	var after_headers: PackedByteArray = req["remainder"]
	var remainder := after_headers
	var has_te: bool = bool(req["has_te"])
	var te_value: String = str(req["te_value"])
	var has_cl: bool = bool(req["has_cl"])
	var cl_value: String = str(req["cl_value"])
	if has_te:
		if te_value.strip_edges().to_lower() != "chunked":
			return _http_err(400, "Bad Request", "Unsupported Transfer-Encoding")
		var chunked := _read_chunked_body(peer, after_headers, deadline)
		if not chunked["ok"]:
			return chunked
		body = chunked["body"]
		remainder = chunked["remainder"]
	elif has_cl:
		if not _is_digits(cl_value):
			return _http_err(400, "Bad Request", "Invalid Content-Length")
		if cl_value.length() > 10:
			return _http_err(413, "Payload Too Large", "Request body exceeds maximum size")
		var content_length := cl_value.to_int()
		if content_length > MAX_BODY_BYTES:
			return _http_err(413, "Payload Too Large", "Request body exceeds maximum size")
		var cur := after_headers
		while cur.size() < content_length:
			var more_body := _read_more(peer, cur, deadline)
			if not more_body["ok"]:
				return {"ok": false, "eof": true}
			cur = more_body["buf"]
		body = cur.slice(0, content_length)
		remainder = cur.slice(content_length)

	return {
		"ok": true,
		"eof": false,
		"body": body,
		"remainder": remainder,
	}


func _read_chunked_body(peer: StreamPeerTCP, initial_buf: PackedByteArray, deadline_ms: int) -> Dictionary:
	var buf := initial_buf
	var out := PackedByteArray()
	while true:
		var line_end := _find_seq(buf, _CRLF, 0)
		while line_end == -1:
			if buf.size() > MAX_HEADER_BYTES:
				return _http_err(400, "Bad Request", "Chunk header too large")
			var more := _read_more(peer, buf, deadline_ms)
			if not more["ok"]:
				return {"ok": false, "eof": true}
			buf = more["buf"]
			line_end = _find_seq(buf, _CRLF, 0)

		var size_line := buf.slice(0, line_end).get_string_from_ascii()
		buf = buf.slice(line_end + 2)
		var semi := size_line.find(";")
		if semi != -1:
			size_line = size_line.substr(0, semi)
		size_line = size_line.strip_edges()
		if not _is_hex_digits(size_line):
			return _http_err(400, "Bad Request", "Invalid chunk size")
		if size_line.length() > 8:
			return _http_err(413, "Payload Too Large", "Request body exceeds maximum size")
		var chunk_size := ("0x" + size_line).hex_to_int()
		if chunk_size < 0:
			return _http_err(400, "Bad Request", "Invalid chunk size")
		if chunk_size == 0:
			# Consume optional trailer lines ending with an empty CRLF line.
			while true:
				var tr_end := _find_seq(buf, _CRLF, 0)
				while tr_end == -1:
					if buf.size() > MAX_HEADER_BYTES:
						return _http_err(400, "Bad Request", "Chunk trailers too large")
					var more_tr := _read_more(peer, buf, deadline_ms)
					if not more_tr["ok"]:
						return {"ok": false, "eof": true}
					buf = more_tr["buf"]
					tr_end = _find_seq(buf, _CRLF, 0)
				var is_empty_line := (tr_end == 0)
				buf = buf.slice(tr_end + 2)
				if is_empty_line:
					break
			return {"ok": true, "eof": false, "body": out, "remainder": buf}

		if out.size() + chunk_size > MAX_BODY_BYTES:
			return _http_err(413, "Payload Too Large", "Request body exceeds maximum size")

		while buf.size() < chunk_size + 2:
			var more_data := _read_more(peer, buf, deadline_ms)
			if not more_data["ok"]:
				return {"ok": false, "eof": true}
			buf = more_data["buf"]

		if buf[chunk_size] != 13 or buf[chunk_size + 1] != 10:
			return _http_err(400, "Bad Request", "Malformed chunk terminator")
		out.append_array(buf.slice(0, chunk_size))
		buf = buf.slice(chunk_size + 2)
	return _http_err(400, "Bad Request", "Unexpected end of chunked body")


func _send_response(peer: StreamPeerTCP, code: int, reason: String, content_type: String, body: PackedByteArray, extra_headers: Dictionary, keep_alive: bool) -> bool:
	var head := "HTTP/1.1 %d %s\r\n" % [code, reason]
	if content_type != "":
		head += "Content-Type: %s\r\n" % content_type
	head += "Content-Length: %d\r\n" % body.size()
	for k in extra_headers:
		head += "%s: %s\r\n" % [k, extra_headers[k]]
	head += "Connection: %s\r\n\r\n" % ("keep-alive" if keep_alive else "close")
	var data := head.to_ascii_buffer()
	if not body.is_empty():
		data.append_array(body)
	return _write_all(peer, data)


func _write_all(peer: StreamPeerTCP, data: PackedByteArray) -> bool:
	var total := data.size()
	var sent := 0
	var deadline := Time.get_ticks_msec() + WRITE_TIMEOUT_MS
	while sent < total and not _is_stopping():
		if Time.get_ticks_msec() >= deadline:
			return false
		var res := peer.put_partial_data(data.slice(sent))
		var err := int(res[0])
		var written := int(res[1])
		if written > 0:
			sent += written
		if err != OK:
			if err == ERR_BUSY or written > 0:
				peer.poll()
				if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
					return false
				OS.delay_msec(1)
				continue
			return false
		if sent < total:
			peer.poll()
			if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				return false
			OS.delay_msec(1)
	return sent == total


static func _http_err(code: int, reason: String, message: String) -> Dictionary:
	return {"ok": false, "eof": false, "status": code, "reason": reason, "message": message}


static func _find_seq(buf: PackedByteArray, seq: Array, start: int) -> int:
	var n := buf.size()
	var m := seq.size()
	if m == 0 or n - start < m:
		return -1
	var last := n - m
	var i := start
	while i <= last:
		if buf[i] == seq[0]:
			var ok := true
			for j in range(1, m):
				if buf[i + j] != seq[j]:
					ok = false
					break
			if ok:
				return i
		i += 1
	return -1


static func _is_http_token(s: String) -> bool:
	if s.is_empty():
		return false
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if c <= 32 or c >= 127:
			return false
		if c in [34, 40, 41, 44, 47, 58, 59, 60, 61, 62, 63, 64, 91, 92, 93, 123, 125]:
			return false
	return true


static func _is_digits(s: String) -> bool:
	if s.is_empty():
		return false
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if c < 48 or c > 57:
			return false
	return true


static func _strip_trailing_eol(s: String) -> String:
	var end := s.length()
	while end > 0:
		var c := s.unicode_at(end - 1)
		if c == 10 or c == 13:
			end -= 1
		else:
			break
	return s.substr(0, end)


static func _is_hex_digits(s: String) -> bool:
	if s.is_empty():
		return false
	for i in range(s.length()):
		var c := s.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)
		if not ok:
			return false
	return true


static func _wants_keep_alive(version: String, headers: Dictionary) -> bool:
	var conn_raw := str(headers.get("connection", "")).to_lower()
	if conn_raw != "":
		for part in conn_raw.split(","):
			var tok := part.strip_edges()
			if tok == "close":
				return false
			if tok == "keep-alive":
				return true
	return version == "HTTP/1.1"


static func _is_allowed_origin(origin: String) -> bool:
	if origin.is_empty():
		return false
	var lower := origin.to_lower()
	if not lower.begins_with("http://"):
		return false
	var authority := lower.substr(7)
	if authority.is_empty():
		return false
	for bad in ["/", "?", "#", "@", "\\", " ", "\t", "\r", "\n"]:
		if authority.find(bad) != -1:
			return false

	var port_str := ""
	if authority.begins_with("["):
		if not authority.begins_with("[::1]"):
			return false
		var rest := authority.substr(5)
		if rest == "":
			return true
		if not rest.begins_with(":"):
			return false
		port_str = rest.substr(1)
	else:
		var colon := authority.find(":")
		var host_part := authority if colon == -1 else authority.substr(0, colon)
		if host_part != "127.0.0.1" and host_part != "localhost":
			return false
		if colon == -1:
			return true
		port_str = authority.substr(colon + 1)

	if not _is_digits(port_str) or port_str.length() > 5:
		return false
	var port_num := port_str.to_int()
	return port_num >= 1 and port_num <= 65535


static func _is_valid_auth(auth_header: String, expected_token: String) -> bool:
	if expected_token.is_empty():
		return false
	if auth_header.length() < 8:
		return false
	if auth_header.substr(0, 7).to_lower() != "bearer ":
		return false
	var candidate := auth_header.substr(7)
	return _constant_time_equals(candidate, expected_token)


static func _constant_time_equals(a: String, b: String) -> bool:
	var ab := a.to_utf8_buffer()
	var bb := b.to_utf8_buffer()
	var max_len := maxi(ab.size(), bb.size())
	var diff := ab.size() ^ bb.size()
	for i in range(max_len):
		var ca := ab[i] if i < ab.size() else 0
		var cb := bb[i] if i < bb.size() else 0
		diff |= ca ^ cb
	return diff == 0
