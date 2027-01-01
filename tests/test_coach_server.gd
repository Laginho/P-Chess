extends "res://tests/run.gd".Test

# Local Streamable HTTP server for the coach (COACH-005).
# Red commit before coach/server.gd exists.

const Server = preload("res://coach/server.gd")
const Coach = preload("res://coach/coach.gd")
const Dispatcher = preload("res://coach/dispatcher.gd")
const MainScene = preload("res://ui/main.tscn")
const Main = preload("res://ui/main.gd")
const History = preload("res://core/history.gd")
const HistoryStorage = preload("res://tests/history_storage.gd")


class FakeUci extends "res://engine/uci.gd":
	var hold_level := false

	func start(_dirs := PackedStringArray()) -> bool:
		return true

	func set_level(_net_path: String) -> void:
		if not hold_level and has_signal("level_ready"):
			emit_signal("level_ready")

	func request_policy(_start_fen: String, _moves: PackedStringArray) -> void:
		pass


class TestClock extends RefCounted:
	var offset_ms := 0
	var fixed_unix := 1735689600

	func now_msec() -> int:
		return Time.get_ticks_msec() + offset_ms

	func now_unix() -> int:
		return fixed_unix


class FakeEngine extends RefCounted:
	var available := false


func _make_temp_dir(label: String) -> String:
	var path := OS.get_temp_dir().path_join("p-chess-coach-005-%s-%d-%d" % [label, OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(path)
	return path


func _cleanup_dir(path: String) -> void:
	if path == "" or not DirAccess.dir_exists_absolute(path):
		return
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	for sub in DirAccess.get_directories_at(path):
		_cleanup_dir(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _connect_tcp(port: int) -> StreamPeerTCP:
	var peer := StreamPeerTCP.new()
	var err := peer.connect_to_host("127.0.0.1", port)
	if err != OK:
		return null
	var deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < deadline:
		peer.poll()
		var st := peer.get_status()
		if st == StreamPeerTCP.STATUS_CONNECTED:
			return peer
		if st == StreamPeerTCP.STATUS_ERROR:
			return null
		OS.delay_msec(2)
	return null


func _send_raw(peer: StreamPeerTCP, bytes: PackedByteArray) -> bool:
	var sent := 0
	var deadline := Time.get_ticks_msec() + 3000
	while sent < bytes.size() and Time.get_ticks_msec() < deadline:
		var res := peer.put_partial_data(bytes.slice(sent))
		var err := int(res[0])
		var written := int(res[1])
		sent += written
		if err != OK and err != ERR_BUSY:
			return false
		if sent < bytes.size():
			peer.poll()
			OS.delay_msec(1)
	return sent == bytes.size()


func _read_http_response(peer: StreamPeerTCP, pump_fn: Callable, timeout_ms: int = 3000) -> Dictionary:
	var buf := PackedByteArray()
	var deadline := Time.get_ticks_msec() + timeout_ms
	var header_end := -1
	var status_code := 0
	var status_line := ""
	var headers := {}
	var content_length := -1

	while Time.get_ticks_msec() < deadline:
		if pump_fn.is_valid():
			pump_fn.call()
		peer.poll()
		var st := peer.get_status()
		if st == StreamPeerTCP.STATUS_CONNECTED:
			var avail := peer.get_available_bytes()
			if avail > 0:
				var res := peer.get_partial_data(avail)
				if int(res[0]) == OK:
					var chunk: PackedByteArray = res[1]
					if not chunk.is_empty():
						buf.append_array(chunk)
		if header_end == -1:
			var sep := "\r\n\r\n".to_ascii_buffer()
			header_end = _find_bytes(buf, sep)
			if header_end != -1:
				var header_text := buf.slice(0, header_end).get_string_from_utf8()
				var lines := header_text.split("\r\n")
				status_line = lines[0]
				var parts := status_line.split(" ")
				if parts.size() >= 2:
					status_code = parts[1].to_int()
				for i in range(1, lines.size()):
					var colon := lines[i].find(":")
					if colon > 0:
						var k := lines[i].substr(0, colon).strip_edges().to_lower()
						var v := lines[i].substr(colon + 1).strip_edges()
						headers[k] = v
				if headers.has("content-length"):
					content_length = headers["content-length"].to_int()
		if header_end != -1:
			var body_start := header_end + 4
			var have_body := buf.size() - body_start
			if content_length >= 0 and have_body >= content_length:
				var body_bytes := buf.slice(body_start, body_start + content_length)
				return {
					"ok": true,
					"status": status_code,
					"status_line": status_line,
					"headers": headers,
					"body": body_bytes.get_string_from_utf8(),
				}
			if content_length < 0 and st != StreamPeerTCP.STATUS_CONNECTED:
				return {
					"ok": true,
					"status": status_code,
					"status_line": status_line,
					"headers": headers,
					"body": buf.slice(body_start).get_string_from_utf8(),
				}
		if st != StreamPeerTCP.STATUS_CONNECTED and header_end == -1:
			return {"ok": false, "error": "connection closed before headers"}
		OS.delay_msec(2)
	return {"ok": false, "error": "timed out waiting for HTTP response"}


func _find_bytes(haystack: PackedByteArray, needle: PackedByteArray) -> int:
	var h := haystack.size()
	var n := needle.size()
	if n == 0 or h < n:
		return -1
	for i in range(h - n + 1):
		var matched := true
		for j in range(n):
			if haystack[i + j] != needle[j]:
				matched = false
				break
		if matched:
			return i
	return -1


func _build_request(method: String, path: String, headers: Dictionary, body: String = "") -> PackedByteArray:
	var body_bytes := body.to_utf8_buffer()
	var req := "%s %s HTTP/1.1\r\n" % [method, path]
	if not headers.has("Host") and not headers.has("host"):
		req += "Host: 127.0.0.1\r\n"
	for k in headers:
		req += "%s: %s\r\n" % [k, headers[k]]
	if not headers.has("Content-Length") and not headers.has("Transfer-Encoding") and body_bytes.size() > 0:
		req += "Content-Length: %d\r\n" % body_bytes.size()
	req += "\r\n"
	var out := req.to_ascii_buffer()
	out.append_array(body_bytes)
	return out


func _http_once(port: int, raw: PackedByteArray, pump_fn: Callable, timeout_ms: int = 3000) -> Dictionary:
	var peer := _connect_tcp(port)
	if peer == null:
		return {"ok": false, "error": "failed to connect"}
	if not _send_raw(peer, raw):
		peer.disconnect_from_host()
		return {"ok": false, "error": "failed to send"}
	var resp := _read_http_response(peer, pump_fn, timeout_ms)
	peer.disconnect_from_host()
	return resp


func _parse_json(text: String) -> Dictionary:
	var p := JSON.new()
	assert_eq(p.parse(text), OK, "expected valid JSON: " + text)
	return p.data if p.data is Dictionary else {}


func test_loopback_only_and_token_persistence_and_401():
	var tmp := _make_temp_dir("auth")
	var clock := TestClock.new()
	var calls := [0]
	var dispatcher = Dispatcher.new(clock)
	dispatcher.register_tool({
		"name": "count_ping",
		"description": "Counts invocations",
		"inputSchema": {"type": "object", "properties": {}},
		"handler": func(_args, ctx):
			calls[0] += 1
			ctx.succeed({"calls": calls[0]}),
	})
	var server = Server.new(dispatcher, tmp, clock)
	var err: int = server.start(0)
	assert_eq(err, OK, "server should start on free loopback port")
	assert_eq(server.host, "127.0.0.1", "server must bind strictly to 127.0.0.1")
	assert_true(server.port > 0, "OS-assigned port must be > 0")
	assert_true(server.running)

	var token_path := tmp.path_join("token")
	assert_true(FileAccess.file_exists(token_path), "first run must persist random token in user_dir")
	var token := FileAccess.get_file_as_string(token_path).strip_edges()
	assert_true(token.length() >= 64, "32 random bytes hex-encoded must be >= 64 chars")
	assert_true(not server.error.contains(token), "token must never appear in error text")

	var body := '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"count_ping","arguments":{}}}'
	var pump := func(): server.poll()

	# Missing Authorization -> 401 + WWW-Authenticate: Bearer, never reaches dispatcher
	var r_missing := _http_once(server.port, _build_request("POST", "/mcp", {"Content-Type": "application/json", "Connection": "close"}, body), pump)
	assert_true(r_missing.ok)
	assert_eq(r_missing.status, 401)
	assert_true(str(r_missing.headers.get("www-authenticate", "")).to_lower().contains("bearer"))
	assert_eq(calls[0], 0, "missing token must not reach dispatcher")

	# Wrong token -> 401, never reaches dispatcher
	var r_wrong := _http_once(server.port, _build_request("POST", "/mcp", {"Content-Type": "application/json", "Authorization": "Bearer deadbeef", "Connection": "close"}, body), pump)
	assert_true(r_wrong.ok)
	assert_eq(r_wrong.status, 401)
	assert_eq(calls[0], 0, "wrong token must not reach dispatcher")

	# Valid token -> 200 OK
	var r_ok := _http_once(server.port, _build_request("POST", "/mcp", {"Content-Type": "application/json", "Authorization": "Bearer " + token, "Connection": "close"}, body), pump)
	assert_true(r_ok.ok)
	assert_eq(r_ok.status, 200)
	assert_eq(calls[0], 1, "valid token must reach dispatcher")

	server.stop()
	assert_true(not server.running)

	# Restarting on same user_dir must reuse the exact same token
	var server2 = Server.new(dispatcher, tmp, clock)
	assert_eq(server2.start(0), OK)
	var r_reused := _http_once(server2.port, _build_request("POST", "/mcp", {"Content-Type": "application/json", "Authorization": "Bearer " + token, "Connection": "close"}, body), func(): server2.poll())
	assert_true(r_reused.ok)
	assert_eq(r_reused.status, 200, "restarted server must reuse persisted token")
	assert_eq(calls[0], 2)
	server2.stop()
	_cleanup_dir(tmp)


func test_origin_validation_allows_local_and_rejects_non_local():
	var tmp := _make_temp_dir("origin")
	var clock := TestClock.new()
	var calls := [0]
	var dispatcher = Dispatcher.new(clock)
	dispatcher.register_tool({
		"name": "hit",
		"description": "Tracks dispatcher hits",
		"inputSchema": {"type": "object", "properties": {}},
		"handler": func(_args, ctx):
			calls[0] += 1
			ctx.succeed({"ok": true}),
	})
	var server = Server.new(dispatcher, tmp, clock)
	assert_eq(server.start(0), OK)
	var token := FileAccess.get_file_as_string(tmp.path_join("token")).strip_edges()
	var body := '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"hit","arguments":{}}}'
	var pump := func(): server.poll()

	var rejected := [
		"http://localhost.evil.example",
		"http://127.0.0.1.evil.example",
		"http://localhost@evil.example",
		"https://evil.example",
		"https://localhost",
		"http://localhost:99999",
		"http://localhost:abc",
		"http://localhost/path",
		"null",
		"",
	]
	for origin in rejected:
		var r := _http_once(server.port, _build_request("POST", "/mcp", {
			"Content-Type": "application/json",
			"Authorization": "Bearer " + token,
			"Origin": origin,
			"Connection": "close",
		}, body), pump)
		assert_true(r.ok, "expected HTTP response for rejected Origin '%s'" % origin)
		assert_eq(r.status, 403, "Origin '%s' must be rejected with 403" % origin)
	assert_eq(calls[0], 0, "rejected Origin must never reach dispatcher")

	var allowed := [
		null,
		"http://127.0.0.1",
		"http://127.0.0.1:47391",
		"http://localhost",
		"http://localhost:3000",
		"http://[::1]",
		"http://[::1]:8080",
		"HTTP://LOCALHOST:8080",
	]
	for origin in allowed:
		var hdrs := {
			"Content-Type": "application/json",
			"Authorization": "Bearer " + token,
			"Connection": "close",
		}
		if origin != null:
			hdrs["Origin"] = origin
		var r := _http_once(server.port, _build_request("POST", "/mcp", hdrs, body), pump)
		assert_true(r.ok, "expected HTTP response for allowed Origin '%s'" % str(origin))
		assert_eq(r.status, 200, "Origin '%s' must be allowed" % str(origin))
	assert_eq(calls[0], allowed.size())

	server.stop()
	_cleanup_dir(tmp)


func test_streamable_http_methods_paths_notifications_and_raw_id():
	var tmp := _make_temp_dir("http")
	var clock := TestClock.new()
	var dispatcher = Dispatcher.new(clock)
	var server = Server.new(dispatcher, tmp, clock)
	assert_eq(server.start(0), OK)
	var token := FileAccess.get_file_as_string(tmp.path_join("token")).strip_edges()
	var base_headers := {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}
	var pump := func(): server.poll()

	# GET /mcp -> 405 Allow: POST, Content-Length: 0
	var r_get := _http_once(server.port, _build_request("GET", "/mcp", {"Authorization": "Bearer " + token, "Accept": "text/event-stream", "Connection": "close"}), pump)
	assert_true(r_get.ok)
	assert_eq(r_get.status, 405)
	assert_eq(str(r_get.headers.get("allow", "")), "POST")
	assert_eq(r_get.body, "")

	# DELETE /mcp -> 405
	var r_del := _http_once(server.port, _build_request("DELETE", "/mcp", {"Authorization": "Bearer " + token, "Connection": "close"}), pump)
	assert_true(r_del.ok)
	assert_eq(r_del.status, 405)
	assert_eq(str(r_del.headers.get("allow", "")), "POST")

	# Unknown path -> 404
	var r_404 := _http_once(server.port, _build_request("POST", "/unknown", base_headers, '{"jsonrpc":"2.0","id":1,"method":"ping"}'), pump)
	assert_true(r_404.ok)
	assert_eq(r_404.status, 404)

	# Notification -> 202 Accepted, empty body
	var r_notif := _http_once(server.port, _build_request("POST", "/mcp", base_headers, '{"jsonrpc":"2.0","method":"notifications/initialized"}'), pump)
	assert_true(r_notif.ok)
	assert_eq(r_notif.status, 202)
	assert_eq(r_notif.body, "")

	# Unknown method (Claude server/discover probe) -> 200 OK with -32601
	var r_disc := _http_once(server.port, _build_request("POST", "/mcp", base_headers, '{"jsonrpc":"2.0","id":"server-discover-probe-1","method":"server/discover"}'), pump)
	assert_true(r_disc.ok)
	assert_eq(r_disc.status, 200)
	assert_true(str(r_disc.headers.get("content-type", "")).begins_with("application/json"))
	assert_true(r_disc.body.contains('"id":"server-discover-probe-1",'))
	assert_eq(int(_parse_json(r_disc.body).error.code), -32601)

	# Exact raw JSON-RPC id preservation over the wire
	var id_cases := [
		['{"jsonrpc":"2.0","id":0,"method":"ping"}', '"id":0,'],
		['{"jsonrpc":"2.0","id":1,"method":"ping"}', '"id":1,'],
		['{"jsonrpc":"2.0","id":9007199254740993,"method":"ping"}', '"id":9007199254740993,'],
		['{"jsonrpc":"2.0","id":-9007199254740993,"method":"ping"}', '"id":-9007199254740993,'],
		['{"jsonrpc":"2.0","id":"req-1","method":"ping"}', '"id":"req-1",'],
		['{"jsonrpc":"2.0","id":"a\\"b","method":"ping"}', '"id":"a\\"b",'],
		['{"jsonrpc":"2.0","params":{"id":999},"id":42,"method":"ping"}', '"id":42,'],
		['{"jsonrpc":"2.0","id":null,"method":"ping"}', '"id":null,'],
	]
	for pair in id_cases:
		var r := _http_once(server.port, _build_request("POST", "/mcp", base_headers, pair[0]), pump)
		assert_true(r.ok)
		assert_eq(r.status, 200)
		assert_true(str(r.headers.get("content-type", "")).begins_with("application/json"))
		assert_true(r.body.contains(pair[1]), "expected %s in wire body %s" % [pair[1], r.body])
		assert_true(not r.body.contains("9007199254740992"), "large int id must never be rounded: " + r.body)

	server.stop()
	_cleanup_dir(tmp)


func test_split_packets_chunked_post_and_keep_alive():
	var tmp := _make_temp_dir("framing")
	var clock := TestClock.new()
	var dispatcher = Dispatcher.new(clock)
	var server = Server.new(dispatcher, tmp, clock)
	assert_eq(server.start(0), OK)
	var token := FileAccess.get_file_as_string(tmp.path_join("token")).strip_edges()
	var pump := func(): server.poll()

	# 1. Split packet across multiple tiny writes
	var peer := _connect_tcp(server.port)
	assert_true(peer != null)
	var body1 := '{"jsonrpc":"2.0","id":101,"method":"ping"}'
	var req1 := _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json"}, body1)
	var parts := [0, 11, 37, 80, req1.size()]
	for i in range(parts.size() - 1):
		var slice := req1.slice(parts[i], parts[i + 1])
		assert_true(_send_raw(peer, slice))
		OS.delay_msec(8)
		server.poll()
	var r1 := _read_http_response(peer, pump)
	assert_true(r1.ok)
	assert_eq(r1.status, 200)
	assert_true(r1.body.contains('"id":101,'))

	# 2. Keep-alive second request on the SAME socket, using Transfer-Encoding: chunked
	var chunk_a := '{"jsonrpc":"2.0",'
	var chunk_b := '"id":"chunk-1","method":"ping"}'
	var chunked_wire := (
		"POST /mcp HTTP/1.1\r\n" +
		"Host: 127.0.0.1\r\n" +
		"Authorization: Bearer %s\r\n" % token +
		"Content-Type: application/json\r\n" +
		"Transfer-Encoding: chunked\r\n" +
		"Connection: close\r\n" +
		"\r\n"
	).to_ascii_buffer()
	var c1 := ("%x;ext=1\r\n%s\r\n" % [chunk_a.to_utf8_buffer().size(), chunk_a]).to_ascii_buffer()
	var c2 := ("%x\r\n%s\r\n0\r\n\r\n" % [chunk_b.to_utf8_buffer().size(), chunk_b]).to_ascii_buffer()
	assert_true(_send_raw(peer, chunked_wire))
	OS.delay_msec(5)
	assert_true(_send_raw(peer, c1))
	OS.delay_msec(5)
	assert_true(_send_raw(peer, c2))
	var r2 := _read_http_response(peer, pump)
	peer.disconnect_from_host()
	assert_true(r2.ok)
	assert_eq(r2.status, 200)
	assert_true(r2.body.contains('"id":"chunk-1",'))

	server.stop()
	_cleanup_dir(tmp)


func test_malformed_http_oversized_body_and_server_keeps_serving():
	var tmp := _make_temp_dir("errors")
	var clock := TestClock.new()
	var dispatcher = Dispatcher.new(clock)
	var server = Server.new(dispatcher, tmp, clock)
	assert_eq(server.start(0), OK)
	var token := FileAccess.get_file_as_string(tmp.path_join("token")).strip_edges()
	var pump := func(): server.poll()

	# Malformed request line
	var r_bad_line := _http_once(server.port, "NOTHTTP\r\n\r\n".to_ascii_buffer(), pump)
	assert_true(r_bad_line.ok)
	assert_eq(r_bad_line.status, 400)

	# Invalid Content-Length
	var r_bad_cl := _http_once(server.port, "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: nope\r\nConnection: close\r\n\r\n".to_ascii_buffer(), pump)
	assert_true(r_bad_cl.ok)
	assert_eq(r_bad_cl.status, 400)

	# Both Content-Length and Transfer-Encoding -> 400
	var r_both := _http_once(server.port, "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 2\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n{}\r\n".to_ascii_buffer(), pump)
	assert_true(r_both.ok)
	assert_eq(r_both.status, 400)

	# Malformed chunked encoding
	var r_bad_chunk := _http_once(server.port, ("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer %s\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\nZZZ\r\n" % token).to_ascii_buffer(), pump)
	assert_true(r_bad_chunk.ok)
	assert_eq(r_bad_chunk.status, 400)

	# Broken JSON -> 400 with JSON-RPC -32700 and id: null
	var r_bad_json := _http_once(server.port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":1'), pump)
	assert_true(r_bad_json.ok)
	assert_eq(r_bad_json.status, 400)
	assert_true(r_bad_json.body.contains('"id":null,'))
	assert_eq(int(_parse_json(r_bad_json.body).error.code), -32700)

	# Oversized Content-Length (> 2 MB) WITHOUT auth must return 401 (checked before body read)
	var r_unauth_big := _http_once(server.port, "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 3000000\r\nConnection: close\r\n\r\n".to_ascii_buffer(), pump)
	assert_true(r_unauth_big.ok)
	assert_eq(r_unauth_big.status, 401, "unauthenticated oversized POST must get 401 before buffering body")

	# Oversized Content-Length (> 2 MB) with valid auth -> 413
	var r_big := _http_once(server.port, ("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer %s\r\nContent-Length: 3000000\r\nConnection: close\r\n\r\n" % token).to_ascii_buffer(), pump)
	assert_true(r_big.ok)
	assert_eq(r_big.status, 413)

	# Oversized chunked body (> 2 MB declared chunk) -> 413
	var r_big_chunk := _http_once(server.port, ("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer %s\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n2dc6c0\r\n" % token).to_ascii_buffer(), pump)
	assert_true(r_big_chunk.ok)
	assert_eq(r_big_chunk.status, 413)

	# Server must keep serving normal requests after every error
	var r_after := _http_once(server.port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":77,"method":"ping"}'), pump)
	assert_true(r_after.ok)
	assert_eq(r_after.status, 200)
	assert_true(r_after.body.contains('"id":77,'))

	# Large response (~400 KB) must stream completely via put_partial_data() loop
	dispatcher.register_tool({
		"name": "big_reply",
		"description": "Returns ~400 KB payload",
		"inputSchema": {"type": "object", "properties": {}},
		"handler": func(_args, ctx): ctx.succeed({"blob": "x".repeat(400000)}),
	})
	var r_large := _http_once(server.port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":78,"method":"tools/call","params":{"name":"big_reply","arguments":{}}}'), pump, 5000)
	assert_true(r_large.ok)
	assert_eq(r_large.status, 200)
	assert_true(r_large.body.length() > 400000, "large response must arrive intact (%d bytes)" % r_large.body.length())

	server.stop()
	_cleanup_dir(tmp)


func test_held_wait_concurrent_request_dropped_connection_and_status():
	var tmp := _make_temp_dir("wait")
	var clock := TestClock.new()
	var dispatcher = Dispatcher.new(clock)
	dispatcher.default_wait_ms = 600
	var wait_started := [0]
	var wait_timed_out := [0]
	var wait_ctx_holder := []
	dispatcher.register_tool({
		"name": "wait_short",
		"description": "Waits up to default_wait_ms",
		"is_wait": true,
		"inputSchema": {"type": "object", "properties": {}},
		"handler": func(_args, ctx):
			wait_started[0] += 1
			wait_ctx_holder.append(ctx)
			ctx.on_timeout(func():
				wait_timed_out[0] += 1
				ctx.succeed({"status": "nothing yet"})),
	})
	var server = Server.new(dispatcher, tmp, clock)
	assert_eq(server.start(0), OK)
	var token := FileAccess.get_file_as_string(tmp.path_join("token")).strip_edges()
	var pump := func(): server.poll()

	# Initial status: not connected
	assert_eq(server.status(), "not connected")
	assert_eq(server.last_request_msec, -1)

	# Failed auth / origin must NOT flip status to connected
	var r_401 := _http_once(server.port, _build_request("POST", "/mcp", {"Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":1,"method":"ping"}'), pump)
	assert_eq(r_401.status, 401)
	assert_eq(server.status(), "not connected")
	assert_eq(server.last_request_msec, -1)

	# Authenticated ping -> connected + last_request timestamps
	var r_ping := _http_once(server.port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":2,"method":"ping"}'), pump)
	assert_eq(r_ping.status, 200)
	assert_eq(server.status(), "connected")
	assert_true(server.last_request_msec >= 0)
	assert_eq(server.last_request_unix, clock.fixed_unix)

	# Start a held wait on peer_a
	var peer_a := _connect_tcp(server.port)
	assert_true(peer_a != null)
	assert_true(_send_raw(peer_a, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"wait_short","arguments":{}}}')))
	var wait_deadline := Time.get_ticks_msec() + 1000
	while not dispatcher.has_active_wait() and Time.get_ticks_msec() < wait_deadline:
		server.poll()
		OS.delay_msec(2)
	assert_true(dispatcher.has_active_wait(), "held wait must become active")
	assert_eq(server.status(), "listening", "status must be listening while a wait is open")

	# Concurrent ping on peer_b must finish promptly without waiting for peer_a
	var t0 := Time.get_ticks_msec()
	var r_fast := _http_once(server.port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":4,"method":"ping"}'), pump, 1000)
	var fast_ms := Time.get_ticks_msec() - t0
	assert_true(r_fast.ok)
	assert_eq(r_fast.status, 200)
	assert_true(r_fast.body.contains('"id":4,'))
	assert_true(fast_ms < 450, "concurrent request must not wait for held call (took %d ms)" % fast_ms)

	# Finish peer_a cleanly via timeout
	var r_wait := _read_http_response(peer_a, pump, 2000)
	peer_a.disconnect_from_host()
	assert_true(r_wait.ok)
	assert_eq(r_wait.status, 200)
	assert_true(r_wait.body.contains("nothing yet"))
	assert_eq(server.status(), "connected", "status must return to connected after wait closes")

	# Dropped connection during a held wait must cancel the pending wait BEFORE timeout
	dispatcher.default_wait_ms = 3000
	var timeouts_before: int = wait_timed_out[0]
	var peer_drop := _connect_tcp(server.port)
	assert_true(peer_drop != null)
	assert_true(_send_raw(peer_drop, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"wait_short","arguments":{}}}')))
	var wait_deadline2 := Time.get_ticks_msec() + 1000
	while not dispatcher.has_active_wait() and Time.get_ticks_msec() < wait_deadline2:
		server.poll()
		OS.delay_msec(2)
	assert_true(dispatcher.has_active_wait())
	peer_drop.disconnect_from_host()
	var cancel_deadline := Time.get_ticks_msec() + 1000
	while dispatcher.has_active_wait() and Time.get_ticks_msec() < cancel_deadline:
		server.poll()
		OS.delay_msec(5)
	assert_true(not dispatcher.has_active_wait(), "dropped connection must cancel active wait before timeout")
	assert_eq(wait_timed_out[0], timeouts_before, "dropped connection must cancel rather than time out")

	# Server still serves subsequent requests
	var r_after := _http_once(server.port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":6,"method":"ping"}'), pump)
	assert_true(r_after.ok)
	assert_eq(r_after.status, 200)

	# Stopping the server while a held wait is open must exit promptly and free the port
	dispatcher.default_wait_ms = 5000
	var peer_stop := _connect_tcp(server.port)
	assert_true(peer_stop != null)
	assert_true(_send_raw(peer_stop, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"wait_short","arguments":{}}}')))
	var wait_deadline3 := Time.get_ticks_msec() + 1000
	while not dispatcher.has_active_wait() and Time.get_ticks_msec() < wait_deadline3:
		server.poll()
		OS.delay_msec(2)
	assert_true(dispatcher.has_active_wait(), "wait must be open before stop()")
	var stop_port: int = server.port
	var stop_t0 := Time.get_ticks_msec()
	server.stop()
	var stop_ms := Time.get_ticks_msec() - stop_t0
	peer_stop.disconnect_from_host()
	assert_true(stop_ms < 1000, "stop() during held wait must return promptly (took %d ms)" % stop_ms)
	assert_true(not server.running)
	assert_true(not dispatcher.has_active_wait(), "stop() must cancel open waits")
	var reprobe := TCPServer.new()
	assert_eq(reprobe.listen(stop_port, "127.0.0.1"), OK, "port must be free after stop() during held wait")
	reprobe.stop()
	_cleanup_dir(tmp)


func test_idle_keepalive_and_mid_header_disconnect_no_errors():
	var tmp := _make_temp_dir("disconnect")
	var clock := TestClock.new()
	var dispatcher = Dispatcher.new(clock)
	var server = Server.new(dispatcher, tmp, clock)
	assert_eq(server.start(0), OK)
	var token := FileAccess.get_file_as_string(tmp.path_join("token")).strip_edges()
	var pump := func(): server.poll()

	# (a) Close an idle keep-alive connection after receiving a 200 OK response
	var peer_idle := _connect_tcp(server.port)
	assert_true(peer_idle != null)
	assert_true(_send_raw(peer_idle, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json"}, '{"jsonrpc":"2.0","id":1,"method":"ping"}')))
	var r1 := _read_http_response(peer_idle, pump)
	assert_true(r1.ok and r1.status == 200)
	peer_idle.disconnect_from_host()
	OS.delay_msec(30)
	server.poll()

	# (b) Drop connection mid-request headers
	var peer_half := _connect_tcp(server.port)
	assert_true(peer_half != null)
	assert_true(_send_raw(peer_half, "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\n".to_ascii_buffer()))
	OS.delay_msec(10)
	peer_half.disconnect_from_host()
	OS.delay_msec(30)
	server.poll()

	# Server must keep serving cleanly (ErrorLog fails the test if any !is_open() error logged)
	var r_ok := _http_once(server.port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":2,"method":"ping"}'), pump)
	assert_true(r_ok.ok and r_ok.status == 200)
	assert_true(r_ok.body.contains('"id":2,'))

	server.stop()
	_cleanup_dir(tmp)


func test_corrupt_and_unreadable_token_file():
	var clock := TestClock.new()
	var dispatcher = Dispatcher.new(clock)

	# 1. Corrupt short token ("x") must be replaced with a valid 64-hex token
	var tmp_short := _make_temp_dir("tok-short")
	var tok_path_short := tmp_short.path_join("token")
	var f1 := FileAccess.open(tok_path_short, FileAccess.WRITE)
	f1.store_string("x")
	f1.close()
	var s1 = Server.new(dispatcher, tmp_short, clock)
	assert_eq(s1.start(0), OK)
	var new_tok1 := FileAccess.get_file_as_string(tok_path_short).strip_edges()
	assert_eq(new_tok1.length(), 64, "corrupt short token must be regenerated to 64 hex chars")
	assert_true(new_tok1 != "x")
	var r_old := _http_once(s1.port, _build_request("POST", "/mcp", {"Authorization": "Bearer x", "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":1,"method":"ping"}'), func(): s1.poll())
	assert_eq(r_old.status, 401, "old corrupt token must be rejected")
	var r_new := _http_once(s1.port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + new_tok1, "Content-Type": "application/json", "Connection": "close"}, '{"jsonrpc":"2.0","id":2,"method":"ping"}'), func(): s1.poll())
	assert_eq(r_new.status, 200, "regenerated 64-hex token must work")
	s1.stop()
	_cleanup_dir(tmp_short)

	# 2. Multiline token must be replaced with a valid 64-hex token
	var tmp_multi := _make_temp_dir("tok-multi")
	var tok_path_multi := tmp_multi.path_join("token")
	var f2 := FileAccess.open(tok_path_multi, FileAccess.WRITE)
	f2.store_string("a".repeat(64) + "\nextra")
	f2.close()
	var s2 = Server.new(dispatcher, tmp_multi, clock)
	assert_eq(s2.start(0), OK)
	var new_tok2 := FileAccess.get_file_as_string(tok_path_multi).strip_edges()
	assert_eq(new_tok2.length(), 64, "multiline token must be regenerated to 64 hex chars")
	assert_true(new_tok2 != "a".repeat(64))
	s2.stop()
	_cleanup_dir(tmp_multi)

	# 3. Unreadable token path (directory at token path) must fail start() cleanly without overwriting
	var tmp_dir_tok := _make_temp_dir("tok-unreadable")
	var tok_dir := tmp_dir_tok.path_join("token")
	DirAccess.make_dir_recursive_absolute(tok_dir)
	var s3 = Server.new(dispatcher, tmp_dir_tok, clock)
	var err3: int = s3.start(0)
	assert_true(err3 != OK, "unreadable token path must fail start()")
	assert_true(not s3.running)
	assert_true(s3.error != "", "unreadable token path must set error message")
	assert_true(DirAccess.dir_exists_absolute(tok_dir), "unreadable token path must be left untouched")
	s3.stop()
	_cleanup_dir(tmp_dir_tok)


func test_taken_port_reports_error_without_moving():
	var blocker := TCPServer.new()
	assert_eq(blocker.listen(0, "127.0.0.1"), OK)
	var taken_port := blocker.get_local_port()

	var tmp := _make_temp_dir("taken")
	var clock := TestClock.new()
	var dispatcher = Dispatcher.new(clock)
	var server = Server.new(dispatcher, tmp, clock)
	var err: int = server.start(taken_port)
	assert_eq(err, ERR_ALREADY_IN_USE, "taken port must return ERR_ALREADY_IN_USE (22)")
	assert_true(not server.running)
	assert_true(server.port_in_use)
	assert_eq(server.port, taken_port, "server must not silently move to another port")
	assert_true(server.error.contains(str(taken_port)), "error message must name taken port")
	var token := FileAccess.get_file_as_string(tmp.path_join("token")).strip_edges()
	assert_true(not server.error.contains(token), "error message must never contain token")

	blocker.stop()
	server.stop()
	_cleanup_dir(tmp)


func test_coach_and_main_scene_integration():
	# Coach.new() must NOT bind a port until start_server() is called
	var tmp := _make_temp_dir("coach")
	var coach = Coach.new({
		"user_dir": tmp,
		"engine": FakeEngine.new(),
		"clock": TestClock.new(),
	})
	assert_true(coach.server == null, "Coach.new() must not start server automatically")
	assert_eq(coach.server_status(), "not connected")
	assert_eq(coach.game_running, false)
	coach.set_game_running(true)
	assert_eq(coach.game_running, true)
	coach.set_game_running(false)
	assert_eq(coach.game_running, false)

	coach.dispatcher.register_tool({
		"name": "hello_coach",
		"description": "Integration tool",
		"inputSchema": {"type": "object", "properties": {}},
		"handler": func(_args, ctx): ctx.succeed({"greeting": "ready"}),
	})
	assert_eq(coach.start_server(0), OK)
	var bound_port: int = coach.server.port
	var token := FileAccess.get_file_as_string(tmp.path_join("token")).strip_edges()
	var call_body := '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"hello_coach","arguments":{}}}'
	var r := _http_once(bound_port, _build_request("POST", "/mcp", {"Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close"}, call_body), func(): coach.poll())
	assert_true(r.ok)
	assert_eq(r.status, 200)
	assert_true(r.body.contains("ready"))

	# Freeing Coach must immediately release the port and dispatcher
	var weak_disp: WeakRef = weakref(coach.dispatcher)
	coach.free()
	assert_true(weak_disp.get_ref() == null, "freeing Coach must release Dispatcher")
	var probe := TCPServer.new()
	assert_eq(probe.listen(bound_port, "127.0.0.1"), OK, "port must be free immediately after Coach is freed")
	probe.stop()
	_cleanup_dir(tmp)

	# MainScene creates Coach on isolated dir/port, tracks game_running, and releases port on exit
	var tmp_main := _make_temp_dir("main")
	var tmp_hist := _make_temp_dir("main-hist")
	var main = MainScene.instantiate()
	main.coach_user_dir = tmp_main
	main.coach_port = 0
	main.uci.free()
	main.uci = FakeUci.new()
	main.maia = Main.MaiaPlayer.new(main.uci)
	main.analysis_queue = Main.AnalysisQueue.new(null, tmp_hist.path_join("queue.json"))
	main.history = History.new(tmp_hist)
	main.preferences = Main.Settings.new(tmp_hist.path_join("settings.cfg"))
	main.preferences.set_value("player_name", "You")
	var root: Window = Engine.get_main_loop().root
	root.add_child(main)
	main.board_view.slide_seconds = 0
	main.sound_player.select_theme("__coach005_silent__")
	await Engine.get_main_loop().process_frame
	assert_true(main.coach != null, "MainScene must create Coach node")
	assert_true(main.coach.server != null, "MainScene must initialize coach server")
	assert_true(main.coach.server.running, "isolated MainScene server must actually start listening")
	assert_eq(main.coach.game_running, false, "game_running must start false")
	var main_port: int = main.coach.server.port

	# Start a game against Maia -> game_running becomes true
	var start_settings := {"colour": "w", "level": "maia-1500", "control": "3+2", "opening": "Free"}
	await main._start(start_settings)
	assert_eq(main.coach.game_running, true, "starting a game must set game_running to true")

	# Finishing/resigning resets game_running to false
	main.board_view.game.resign("w")
	main._show_result()
	assert_eq(main.coach.game_running, false, "finishing a game must reset game_running to false")

	# Starting again and leaving to Home resets game_running to false
	await main._start(start_settings)
	assert_eq(main.coach.game_running, true)
	main._show_home()
	assert_eq(main.coach.game_running, false, "leaving a game via Home must reset game_running to false")

	# Failed start after pausing analysis resets game_running to false
	main.uci.hold_level = true
	var start_task := func(): await main._start(start_settings)
	start_task.call()
	for _i in range(4):
		await Engine.get_main_loop().process_frame
		if main.coach.game_running:
			break
	assert_eq(main.coach.game_running, true, "game_running must be true while game start paused analysis")
	main.uci.error = "simulated engine failure"
	for _i in range(6):
		await Engine.get_main_loop().process_frame
		if not main._starting:
			break
	assert_eq(main.coach.game_running, false, "failed game start must reset game_running to false")

	root.remove_child(main)
	main.free()
	var probe2 := TCPServer.new()
	assert_eq(probe2.listen(main_port, "127.0.0.1"), OK, "closing MainScene must free its port immediately")
	probe2.stop()
	HistoryStorage.clean(tmp_hist)
	_cleanup_dir(tmp_main)
