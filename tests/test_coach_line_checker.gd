extends "res://tests/run.gd".Test

# Line checker and check_line tool (COACH-007): tested through the dispatcher
# with a fake UCI engine and a fake clock.
# Red commit before coach/line_checker.gd exists and before check_line is registered.

const Coach = preload("res://coach/coach.gd")
const Classification = preload("res://core/classification.gd")

const START := "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
const AFTER_E4 := "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"
const AFTER_E4_E5 := "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"
const EN_PASSANT_FEN := "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1"
const QUIET_FEN := "4k3/8/8/8/8/8/P7/4K3 w - - 0 1"
const FOOLS_MATE_FEN := "rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3"
const STALEMATE_FEN := "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1"
const WHITE_MATE_IN_2_FEN := "7k/8/5K2/8/5Q2/8/8/8 w - - 0 1"
const BLACK_MATE_IN_2_FEN := "8/8/8/5q2/8/5k2/8/7K b - - 0 1"
const FIFTY_MOVE_BEFORE_FEN := "4k3/8/8/8/8/8/3R4/4K3 w - - 99 50"
const INSUFFICIENT_BEFORE_FEN := "4k3/8/8/8/8/3r4/4K3/8 w - - 0 1"


class FakeClock:
	var now := 0

	func now_msec() -> int:
		return now

	func now_unix() -> int:
		return now / 1000

	func today_iso() -> String:
		return "2026-12-31"

	func now_iso() -> String:
		return "2026-12-31T00:00:00Z"


class FakeUCI extends RefCounted:
	signal stopped

	var available := true
	var error := ""
	var engine_id := "Stockfish Test"
	var start_should_succeed := true
	var start_calls := 0
	var stop_calls := 0
	var searches: Array = []
	var responses: Dictionary = {}
	var auto_respond := true
	var queue_mode := false
	var _queued_searches: Array = []
	var _active_search: Dictionary = {}
	var pending_callback := Callable()
	var pending_fen := ""
	var pending_commands: Array = []

	func start(_dirs := PackedStringArray()) -> bool:
		start_calls += 1
		if start_should_succeed:
			available = true
			error = ""
			engine_id = "Stockfish Test"
			return true
		available = false
		error = "Stockfish is missing (engine/stockfish/stockfish.exe)."
		return false

	func new_game() -> void:
		pass

	func stop_search() -> void:
		if queue_mode and _active_search.is_empty():
			return
		stop_calls += 1

	func request_search(commands: PackedStringArray, callback: Callable) -> void:
		var cmds := Array(commands)
		var fen := ""
		for cmd in cmds:
			if str(cmd).begins_with("position fen "):
				fen = str(cmd).trim_prefix("position fen ")
		var entry := {"fen": fen, "commands": cmds, "callback": callback}
		searches.append({"fen": fen, "commands": cmds})
		if queue_mode:
			_queued_searches.append(entry)
			_dispatch_next_queued()
			return
		pending_callback = callback
		pending_fen = fen
		pending_commands = cmds
		if auto_respond and responses.has(fen):
			_emit_lines(responses[fen], callback)

	func _dispatch_next_queued() -> void:
		if not _active_search.is_empty() or _queued_searches.is_empty():
			return
		_active_search = _queued_searches.pop_front()
		pending_callback = _active_search["callback"]
		pending_fen = _active_search["fen"]
		pending_commands = _active_search["commands"]
		if auto_respond and responses.has(pending_fen):
			var lines: Array = responses[pending_fen]
			finish_pending(lines)

	func finish_pending(lines_override = null) -> void:
		var cb := pending_callback
		var fen := pending_fen
		pending_callback = Callable()
		pending_fen = ""
		_active_search = {}
		if cb.is_valid():
			var lines: Array = lines_override if lines_override != null else responses.get(fen, [])
			_emit_lines(lines, cb)
		if queue_mode:
			_dispatch_next_queued()

	func crash(msg := "Stockfish stopped unexpectedly.") -> void:
		available = false
		error = msg
		pending_callback = Callable()
		pending_fen = ""
		_active_search = {}
		_queued_searches.clear()
		stopped.emit()

	func _emit_lines(lines: Array, cb: Callable) -> void:
		for line in lines:
			cb.call(str(line))


func _parse(text: String) -> Dictionary:
	var parser := JSON.new()
	assert_eq(parser.parse(text), OK, "response must be valid JSON: " + text)
	assert_true(parser.data is Dictionary, "response root must be a JSON object")
	return parser.data if parser.data is Dictionary else {}


func _payload(resp: Dictionary) -> Dictionary:
	var content: Array = resp.get("result", {}).get("content", [])
	assert_eq(content.size(), 1, "tool response must have one content item")
	return _parse(str(content[0].get("text", "")))


func _call_check(coach, lines: Array, id_val = 1, extra_args: Dictionary = {}):
	var args := {"lines": lines}
	for k in extra_args:
		args[k] = extra_args[k]
	var raw := JSON.stringify({
		"jsonrpc": "2.0",
		"id": id_val,
		"method": "tools/call",
		"params": {"name": "check_line", "arguments": args},
	})
	return coach.dispatch(raw)


func _pv_response(pv1_move: String, pv1_score: String, pv2_move := "", pv2_score := "") -> Array:
	var out := ["info depth 12 multipv 1 score %s nodes 1000 pv %s" % [pv1_score, pv1_move]]
	if pv2_move != "":
		out.append("info depth 12 multipv 2 score %s nodes 1000 pv %s" % [pv2_score, pv2_move])
	out.append("bestmove " + pv1_move.split(" ")[0])
	return out


func test_tools_list_includes_check_line():
	var engine := FakeUCI.new()
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})
	var h = coach.dispatch('{"jsonrpc":"2.0","id":1,"method":"tools/list"}')
	assert_true(h.done)
	var names: Array = []
	for tool in _parse(h.response).result.tools:
		names.append(tool.name)
	assert_true("check_line" in names, "tools/list must include check_line, got: " + str(names))
	coach.free()


func test_student_loss_and_reply_best_vs_non_best():
	var engine := FakeUCI.new()
	# White plays e2e4 (cp +20 vs best +20 -> 0 loss), Black plays c7c5 (cp -20 -> loss <= 0.02 vs best e7e5 cp -15)
	# Wait: exact ep difference between cp 15 and cp 20 is ~0.0046 <= 0.02 (is_best: true).
	engine.responses[START] = _pv_response("e2e4 e7e5", "cp 20", "d2d4 d7d5", "cp 15")
	engine.responses[AFTER_E4] = _pv_response("e7e5 g1f3", "cp -15", "c7c5 g1f3", "cp -20")
	# Position after 1. e4 c5: White plays h2h3 (bad), Black plays a7a6 (bad, loses > 0.02)
	var after_c5 := "rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"
	var after_h3 := "rnbqkbnr/pp1ppppp/8/2p5/4P3/7P/PPPP1PP1/RNBQKBNR b KQkq - 0 2"
	var after_a6 := "rnbqkbnr/1p1ppppp/p7/2p5/4P3/7P/PPPP1PP1/RNBQKBNR w KQkq - 0 3"
	engine.responses[after_c5] = _pv_response("g1f3 d7d6", "cp 30", "d2d4 c5d4", "cp 20")
	engine.responses[after_h3] = _pv_response("b8c6 g1f3", "cp 80", "e7e6 g1f3", "cp 70")
	engine.responses[after_a6] = _pv_response("g1f3 b8c6", "cp -40", "d2d4 c5d4", "cp -50")

	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})
	var h = _call_check(coach, [{"fen": START, "moves": ["e2e4", "c5", "h3", "a6"], "student_side": "w"}])
	assert_true(h.done)
	var resp := _parse(h.response)
	assert_eq(resp.result.isError, false, "check_line should succeed: " + h.response)
	var data := _payload(resp)
	assert_eq(data.partial, false)
	var line: Dictionary = data.lines[0]
	assert_eq(line.moves.size(), 4)

	# Move 0: student plays best move e2e4 -> loss 0
	var m0: Dictionary = line.moves[0]
	assert_eq(m0.role, "student")
	assert_eq(m0.move, "e2e4")
	assert_eq(m0.san, "e4")
	assert_eq(m0.best_move, "e2e4")
	assert_true(absf(float(m0.loss)) < 0.0001, "best move loss must be ~0")

	# Move 1: reply c5 (PV2, loses ~0.0046 <= 0.02) -> is_best true, best_move e7e5
	var m1: Dictionary = line.moves[1]
	assert_eq(m1.role, "reply")
	assert_eq(m1.move, "c7c5")
	assert_eq(m1.best_move, "e7e5")
	var expected_m1_loss := Classification._ep(-15) - Classification._ep(-20)
	assert_true(absf(float(m1.loss) - expected_m1_loss) < 0.0001)
	assert_eq(m1.is_best, true, "reply losing <= 0.02 must count as best")

	# Move 2: student plays h3 (not in PV) -> after_h3 opp cp +80 => mover cp -80 vs best cp +30
	var m2: Dictionary = line.moves[2]
	assert_eq(m2.role, "student")
	assert_eq(m2.best_move, "g1f3")
	var expected_m2_loss := Classification._ep(30) - Classification._ep(-80)
	assert_true(absf(float(m2.loss) - expected_m2_loss) < 0.0001, "student loss must match Classification._ep")
	assert_true(m2.best_line is Array and m2.best_line.size() >= 1)

	# Move 3: reply a6 (not in PV) -> after_a6 opp cp -40 => mover cp +40 vs best cp +80
	var m3: Dictionary = line.moves[3]
	assert_eq(m3.role, "reply")
	assert_eq(m3.best_move, "b8c6")
	var expected_m3_loss := Classification._ep(80) - Classification._ep(40)
	assert_true(absf(float(m3.loss) - expected_m3_loss) < 0.0001)
	assert_eq(m3.is_best, false, "reply losing > 0.02 must not be marked best")
	assert_true(expected_m3_loss > 0.02)

	# Facts only: no verdict on student reasoning.
	assert_true(not line.has("verdict"))
	assert_true(not m2.has("verdict"))
	coach.free()


func test_open_captures_en_passant_checks_and_quiet_end():
	var engine := FakeUCI.new()
	engine.responses[EN_PASSANT_FEN] = _pv_response("e5d6", "cp 100", "e1e2", "cp 0")
	engine.responses[QUIET_FEN] = _pv_response("a2a4", "cp 100", "e1e2", "cp 50")
	var check_fen := "4k3/8/8/8/8/8/3R4/4K3 w - - 0 1"
	engine.responses[check_fen] = _pv_response("d2d8", "cp 500", "d2e2", "cp 400")

	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})
	var h1 = _call_check(coach, [{"fen": EN_PASSANT_FEN, "moves": []}])
	var l1: Dictionary = _payload(_parse(h1.response)).lines[0]
	assert_eq(l1.tactics_open, true, "en passant capture must count as open tactic")
	var cap_moves: Array = l1.open_captures.map(func(x): return x.move)
	assert_true("e5d6" in cap_moves, "open_captures must include en passant e5d6, got: " + str(cap_moves))

	var h2 = _call_check(coach, [{"fen": check_fen, "moves": []}], 2)
	var l2: Dictionary = _payload(_parse(h2.response)).lines[0]
	assert_eq(l2.tactics_open, true, "available checks must mark tactics_open true")
	assert_true(l2.open_checks.size() > 0, "open_checks must list legal checking moves")
	var chk_moves: Array = l2.open_checks.map(func(x): return x.move)
	assert_true("d2d8" in chk_moves, "rook check d2d8 must be listed")

	var h3 = _call_check(coach, [{"fen": QUIET_FEN, "moves": []}], 3)
	var l3: Dictionary = _payload(_parse(h3.response)).lines[0]
	assert_eq(l3.tactics_open, false, "quiet endgame position must have tactics_open false")
	assert_eq(l3.open_captures.size(), 0)
	assert_eq(l3.open_checks.size(), 0)
	coach.free()


func test_mate_scores_for_both_colours():
	var engine := FakeUCI.new()
	# Real forced mate-in-2 positions (no mate in 1):
	# White: 7k/8/5K2/8/5Q2/8/8/8 w - - 0 1 -> 1. Qh6+ Kg8 (forced) 2. Qg7#
	# Black: 8/8/8/5q2/8/5k2/8/7K b - - 0 1 -> 1... Qh3+ Kg1 (forced) 2... Qg2#
	var after_qh6 := "7k/8/5K1Q/8/8/8/8/8 b - - 1 1"
	var after_qh3 := "8/8/8/8/8/5k1q/8/7K w - - 1 2"
	# Omit played moves from before.pv so the checker MUST invert the opponent's mate score.
	engine.responses[WHITE_MATE_IN_2_FEN] = _pv_response("f4h4", "mate 2")
	engine.responses[after_qh6] = _pv_response("h8g8", "mate -1")
	engine.responses[BLACK_MATE_IN_2_FEN] = _pv_response("f5h5", "mate 2")
	engine.responses[after_qh3] = _pv_response("h1g1", "mate -1")
	# White blunders into getting mated in 2 -> Black has mate +2 => White played_score mate -2.
	var blunder_w_before := "6k1/8/8/8/8/8/5q2/6K1 w - - 0 1"
	var blunder_w_after := "6k1/8/8/8/8/8/5q2/7K b - - 1 1"
	engine.responses[blunder_w_before] = _pv_response("g1f2", "cp 0")
	engine.responses[blunder_w_after] = _pv_response("f2f1", "mate 2")
	# Immediate checkmate delivered by Black (mate in 1).
	var mate1_b_before := "rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2"
	engine.responses[mate1_b_before] = _pv_response("d8h4", "mate 1")

	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})
	var h = _call_check(coach, [
		{"fen": WHITE_MATE_IN_2_FEN, "moves": ["Qh6+"]},
		{"fen": BLACK_MATE_IN_2_FEN, "moves": ["Qh3+"]},
		{"fen": blunder_w_before, "moves": ["g1h1"]},
		{"fen": mate1_b_before, "moves": ["d8h4"]},
	])
	assert_true(h.done)
	var resp := _parse(h.response)
	assert_eq(resp.result.isError, false, "mate checks should succeed: " + h.response)
	var lines: Array = _payload(resp).lines

	var wm: Dictionary = lines[0].moves[0]
	assert_eq(int(wm.played_score.mate), 2, "White mate-in-2 must preserve +2")
	assert_eq(int(wm.best_score.mate), 2)
	assert_true(absf(float(wm.loss)) < 0.0001)

	var bm: Dictionary = lines[1].moves[0]
	assert_eq(int(bm.played_score.mate), 2, "Black mate-in-2 must preserve +2")
	assert_eq(int(bm.best_score.mate), 2)
	assert_true(absf(float(bm.loss)) < 0.0001)

	var wb: Dictionary = lines[2].moves[0]
	assert_eq(int(wb.played_score.mate), -2, "White getting mated in 2 must invert to -2")
	assert_true(float(wb.loss) > 0.4, "blundering into mate must show large loss")

	var m1: Dictionary = lines[3].moves[0]
	assert_eq(int(m1.played_score.mate), 1, "Immediate checkmate must report mate +1")
	assert_eq(lines[3].terminal, "checkmate")
	coach.free()


func test_budget_override_and_convergence_stop_and_only_legal_move():
	var engine := FakeUCI.new()
	engine.auto_respond = false
	var forced_fen := "7k/8/6K1/8/8/8/8/7R b - - 0 1"
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})

	# Custom budget is passed to Stockfish and separates cache entries.
	var h1 = _call_check(coach, [{"fen": START, "moves": [], "budget": 100000}], 1)
	assert_true(not h1.done)
	assert_true("go nodes 100000" in engine.pending_commands, "custom budget must be sent via go nodes")
	# Stable 3 depths >= 12 triggers Analyser.converged -> stop_search once.
	for depth in [10, 11, 12]:
		engine.pending_callback.call("info depth %d multipv 1 score cp 20 pv e2e4" % depth)
		engine.pending_callback.call("info depth %d multipv 2 score cp 10 pv d2d4" % depth)
	assert_eq(engine.stop_calls, 1, "convergence must trigger stop_search once")
	engine.pending_callback.call("bestmove e2e4")
	assert_true(h1.done)

	# Different budget on the same FEN must NOT reuse the 100000-node cache entry.
	var h2 = _call_check(coach, [{"fen": START, "moves": [], "budget": 200000}], 2)
	assert_true(not h2.done)
	assert_true("go nodes 200000" in engine.pending_commands)
	engine.finish_pending(_pv_response("e2e4", "cp 25", "d2d4", "cp 18"))
	assert_true(h2.done)

	# Single-legal-move position converges on PV1 alone without waiting for PV2.
	var h3 = _call_check(coach, [{"fen": forced_fen, "moves": []}], 3)
	assert_true(not h3.done)
	for depth in [10, 11, 12]:
		engine.pending_callback.call("info depth %d multipv 1 score cp -900 pv h8g8" % depth)
	assert_eq(engine.stop_calls, 2, "only legal move must converge on PV1 alone")
	engine.pending_callback.call("bestmove h8g8")
	assert_true(h3.done)
	coach.free()


func test_invalid_fen_illegal_move_and_terminal_positions():
	var engine := FakeUCI.new()
	engine.responses[START] = _pv_response("e2e4", "cp 20", "d2d4", "cp 15")
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})

	# Invalid FEN must never reach Stockfish.
	var h_bad_fen = _call_check(coach, [{"fen": START}, {"fen": "not-a-fen"}], 1)
	var r_bad_fen := _parse(h_bad_fen.response)
	assert_eq(r_bad_fen.result.isError, true)
	var p_bad_fen := _payload(r_bad_fen)
	assert_eq(int(p_bad_fen.line_index), 1)
	assert_eq(engine.searches.size(), 0, "invalid FEN must never be sent to Stockfish")

	# Illegal move names its line_index and move_index.
	var h_illegal = _call_check(coach, [{"fen": START, "moves": ["e2e4", "e7e4"]}], 2)
	var r_illegal := _parse(h_illegal.response)
	assert_eq(r_illegal.result.isError, true)
	var p_illegal := _payload(r_illegal)
	assert_eq(int(p_illegal.line_index), 0)
	assert_eq(int(p_illegal.move_index), 1)
	assert_eq(str(p_illegal.move), "e7e4")

	# Move after checkmate reports finished position (not generic illegal move).
	var h_after_mate = _call_check(coach, [{"fen": FOOLS_MATE_FEN, "moves": ["e2e4"]}], 3)
	var r_after_mate := _parse(h_after_mate.response)
	assert_eq(r_after_mate.result.isError, true)
	var p_after_mate := _payload(r_after_mate)
	assert_eq(int(p_after_mate.move_index), 0)
	assert_true(str(p_after_mate.reason).to_lower().contains("finished"), "expected finished wording, got: " + str(p_after_mate.reason))

	# Move after 50-move draw reports drawn position.
	var fifty_draw_fen := "4k3/8/8/8/8/8/3R4/4K3 w - - 100 50"
	var h_after_draw = _call_check(coach, [{"fen": fifty_draw_fen, "moves": ["d2d3"]}], 4)
	var r_after_draw := _parse(h_after_draw.response)
	assert_eq(r_after_draw.result.isError, true)
	var p_after_draw := _payload(r_after_draw)
	assert_eq(int(p_after_draw.move_index), 0)
	assert_true(str(p_after_draw.reason).to_lower().contains("drawn"), "expected drawn wording, got: " + str(p_after_draw.reason))

	# Terminal checkmate, stalemate, 50-move draw & insufficient-material draw are valid results.
	var insuff_fen := "4k3/8/8/8/8/8/4N3/4K3 w - - 0 1"
	var h_term = _call_check(coach, [
		{"fen": FOOLS_MATE_FEN, "moves": []},
		{"fen": STALEMATE_FEN, "moves": []},
		{"fen": fifty_draw_fen, "moves": []},
		{"fen": insuff_fen, "moves": []},
	], 5)
	var r_term := _parse(h_term.response)
	assert_eq(r_term.result.isError, false, "terminal positions must succeed")
	var term_lines: Array = _payload(r_term).lines
	assert_eq(term_lines[0].terminal, "checkmate")
	assert_eq(term_lines[1].terminal, "stalemate")
	assert_eq(term_lines[2].terminal, "draw")
	assert_eq(term_lines[3].terminal, "draw")
	assert_eq(engine.searches.size(), 0, "terminal positions must not search Stockfish")
	coach.free()


func test_slow_engine_partial_result_and_cache_reuse():
	var clock := FakeClock.new()
	var engine := FakeUCI.new()
	engine.auto_respond = false
	engine.responses[START] = _pv_response("e2e4", "cp 20", "d2d4", "cp 15")
	engine.responses[AFTER_E4] = _pv_response("e7e5", "cp -20", "c7c5", "cp -25")
	var coach = Coach.new({"engine": engine, "clock": clock})

	var h1 = _call_check(coach, [
		{"fen": START, "moves": ["e2e4"]},
		{"fen": AFTER_E4, "moves": ["e7e5"]},
	], 1)
	assert_true(not h1.done, "slow engine must not block dispatch")
	assert_eq(engine.searches.size(), 1)
	engine.finish_pending()
	assert_true(not h1.done, "still waiting on second line")
	assert_eq(engine.searches.size(), 2)

	# Timeout hits before line 2 completes.
	clock.now = 45000
	coach.poll()
	assert_true(h1.done, "must return partial result at deadline")
	var p1 := _payload(_parse(h1.response))
	assert_eq(p1.partial, true)
	assert_eq(p1.completed, 1)
	assert_eq(p1.pending, 1)
	assert_true(str(p1.next_step).to_lower().contains("call check_line again"))

	# Line 2 finishes in background after timeout.
	engine.finish_pending()

	# Repeating the call reuses cached results with ZERO extra engine searches.
	clock.now = 46000
	var h2 = _call_check(coach, [
		{"fen": START, "moves": ["e2e4"]},
		{"fen": AFTER_E4, "moves": ["e7e5"]},
	], 2)
	assert_true(h2.done)
	var p2 := _payload(_parse(h2.response))
	assert_eq(p2.partial, false)
	assert_eq(p2.completed, 2)
	assert_eq(engine.searches.size(), 2, "cached positions and lines must never re-search")

	# Different line sharing START reuses START position cache (0 new searches for START).
	engine.responses[AFTER_E4_E5] = _pv_response("g1f3", "cp 25", "b1c3", "cp 20")
	var h3 = _call_check(coach, [{"fen": START, "moves": ["e2e4", "e7e5"]}], 3)
	assert_true(h3.done, "e2e4 and e7e5 are both in PV1 and cached by position")
	assert_eq(engine.searches.size(), 2, "shared position cache must avoid re-searching START and AFTER_E4")
	coach.free()


func test_cancel_mid_search_cleans_up_and_next_call_succeeds():
	var engine := FakeUCI.new()
	engine.auto_respond = false
	engine.queue_mode = true
	engine.responses[START] = _pv_response("e2e4", "cp 20", "d2d4", "cp 15")
	engine.responses[AFTER_E4] = _pv_response("e7e5", "cp -20", "c7c5", "cp -25")
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})

	var h1 = _call_check(coach, [{"fen": START, "moves": ["e2e4"]}], 1)
	assert_true(not h1.done)
	assert_eq(engine.searches.size(), 1)
	var stale_cb := engine.pending_callback
	h1.cancel()
	coach.poll()
	assert_eq(engine.stop_calls, 1, "cancelling active search should send stop_search")

	# Two quick cancels before the first search returns bestmove must NEVER queue an unstoppable search.
	var h2 = _call_check(coach, [{"fen": AFTER_E4, "moves": ["e7e5"]}], 2)
	assert_true(not h2.done)
	assert_eq(engine.searches.size(), 1, "must wait for stopped search bestmove before sending next search")
	h2.cancel()
	coach.poll()
	assert_eq(engine.stop_calls, 1, "second cancel while waiting for stop must not send duplicate stop_search")

	var h3 = _call_check(coach, [{"fen": START, "moves": ["e2e4"]}], 3)
	assert_true(not h3.done)
	assert_eq(engine.searches.size(), 1, "third call must still wait for original stopped bestmove")

	# Original stopped search finally emits bestmove -> ignored (not cached), h3 starts now.
	stale_cb.call("bestmove d2d4")
	engine._active_search = {}
	engine._dispatch_next_queued()
	assert_eq(engine.searches.size(), 2, "next search must start only after stopped bestmove arrives")
	assert_true(not h3.done)
	engine.finish_pending()
	assert_true(h3.done, "third call after two quick cancels must succeed cleanly")
	assert_eq(_parse(h3.response).result.isError, false)
	coach.free()


func test_cancel_one_call_does_not_fail_joined_caller():
	var engine := FakeUCI.new()
	engine.auto_respond = false
	engine.queue_mode = true
	engine.responses[START] = _pv_response("e2e4", "cp 20", "d2d4", "cp 15")
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})

	var h1 = _call_check(coach, [{"fen": START, "moves": ["e2e4"]}], 1)
	var h2 = _call_check(coach, [{"fen": START, "moves": ["e2e4"]}], 2)
	assert_true(not h1.done and not h2.done)
	assert_eq(engine.searches.size(), 1, "overlapping identical line must share one search")

	# Cancel caller 1 -> caller 2 MUST restart cleanly instead of receiving a 'cancelled' refusal.
	h1.cancel()
	coach.poll()
	assert_true(not h2.done, "cancelling call 1 must not fail joined call 2")
	assert_eq(engine.stop_calls, 1)
	# Stopped search returns bestmove -> caller 2's restarted search runs and succeeds.
	engine.finish_pending(["bestmove d2d4"])
	assert_true(not h2.done)
	assert_eq(engine.searches.size(), 2, "joined call 2 must restart search after call 1 abandoned it")
	engine.finish_pending()
	assert_true(h2.done)
	var r2 := _parse(h2.response)
	assert_eq(r2.result.isError, false, "joined call 2 must succeed: " + h2.response)
	coach.free()


func test_game_running_mid_search_stops_engine_and_refuses_all_jobs():
	var clock := FakeClock.new()
	var engine := FakeUCI.new()
	engine.auto_respond = false
	engine.queue_mode = true
	engine.responses[START] = _pv_response("e2e4", "cp 20", "d2d4", "cp 15")
	engine.responses[AFTER_E4] = _pv_response("e7e5", "cp -20", "c7c5", "cp -25")
	var coach = Coach.new({"engine": engine, "clock": clock})

	var h1 = _call_check(coach, [{"fen": START, "moves": ["e2e4"]}], 1)
	var h2 = _call_check(coach, [{"fen": AFTER_E4, "moves": ["e7e5"]}], 2)
	assert_eq(engine.searches.size(), 1)

	# Maia game starts mid-check -> poll must stop engine and refuse both active & queued jobs.
	coach.set_game_running(true)
	coach.poll()
	assert_eq(engine.stop_calls, 1, "starting Maia game must stop active search")
	assert_true(h1.done and h2.done, "active and queued jobs must be refused immediately")
	assert_eq(_parse(h1.response).result.isError, true)
	assert_eq(_parse(h2.response).result.isError, true)
	assert_true(str(_payload(_parse(h1.response)).reason).to_lower().contains("maia"))
	assert_true(str(_payload(_parse(h2.response)).reason).to_lower().contains("maia"))
	assert_eq(engine.searches.size(), 1, "queued search must not start while Maia game is running")

	# Also verify a timed-out job is cleaned up when Maia game starts, and next call works after game ends.
	engine.finish_pending(["bestmove d2d4"])
	coach.set_game_running(false)
	var h3 = _call_check(coach, [{"fen": START, "moves": ["e2e4"]}], 3)
	assert_true(not h3.done)
	clock.now = 45000
	coach.poll()
	assert_true(h3.done, "h3 timed out while search remained in flight")
	coach.set_game_running(true)
	coach.poll()
	assert_eq(engine.stop_calls, 2, "timed-out in-flight search must also stop when Maia game starts")
	engine.finish_pending(["bestmove d2d4"])
	coach.set_game_running(false)
	var h4 = _call_check(coach, [{"fen": START, "moves": ["e2e4"]}], 4)
	assert_true(not h4.done, "next call after Maia game ends must start fresh")
	engine.finish_pending()
	assert_true(h4.done)
	assert_eq(_parse(h4.response).result.isError, false)
	coach.free()


func test_drawn_endings_report_zero_cp_even_with_nonzero_pv():
	var engine := FakeUCI.new()
	# Before the draw move, engine PV claims huge advantage, but the move ends in 50-move / insufficient / stalemate.
	var stale_before := "7k/5Q2/8/6K1/8/8/8/8 w - - 0 1"
	engine.responses[FIFTY_MOVE_BEFORE_FEN] = _pv_response("d2d3", "cp 500", "d2d8", "cp 400")
	engine.responses[INSUFFICIENT_BEFORE_FEN] = _pv_response("e2d3", "cp 450", "e2d2", "cp 300")
	engine.responses[stale_before] = _pv_response("g5g6", "cp 900", "f7g7", "mate 1")
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})

	var h = _call_check(coach, [
		{"fen": FIFTY_MOVE_BEFORE_FEN, "moves": ["d2d3"]},
		{"fen": INSUFFICIENT_BEFORE_FEN, "moves": ["e2d3"]},
		{"fen": stale_before, "moves": ["g5g6"]},
	], 1)
	assert_true(h.done)
	var resp := _parse(h.response)
	assert_eq(resp.result.isError, false, "draw endings should succeed: " + h.response)
	var lines: Array = _payload(resp).lines
	assert_eq(lines[0].terminal, "draw")
	assert_eq(int(lines[0].moves[0].played_score.cp), 0, "50-move draw must score cp 0 even when PV had cp 500")
	assert_eq(lines[1].terminal, "draw")
	assert_eq(int(lines[1].moves[0].played_score.cp), 0, "insufficient-material draw must score cp 0 even when PV had cp 450")
	assert_eq(lines[2].terminal, "stalemate")
	assert_eq(int(lines[2].moves[0].played_score.cp), 0, "stalemate must score cp 0 even when PV had cp 900")
	coach.free()


func test_cached_lines_have_no_wrong_line_index_and_schema_bounds():
	var engine := FakeUCI.new()
	engine.responses[START] = _pv_response("e2e4", "cp 20", "d2d4", "cp 15")
	engine.responses[AFTER_E4] = _pv_response("e7e5", "cp -20", "c7c5", "cp -25")
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})

	var h1 = _call_check(coach, [
		{"fen": START, "moves": ["e2e4"]},
		{"fen": AFTER_E4, "moves": ["e7e5"]},
	], 1)
	var h2 = _call_check(coach, [{"fen": AFTER_E4, "moves": ["e7e5"]}], 2)
	var h3 = _call_check(coach, [
		{"fen": START, "moves": ["e2e4"]},
		{"fen": START, "moves": ["e2e4"]},
	], 3)
	for h in [h1, h2, h3]:
		var lines: Array = _payload(_parse(h.response)).lines
		for entry: Dictionary in lines:
			assert_true(not entry.has("line_index"), "cached line outputs must not carry stale line_index")

	# budget > ANALYSIS_NODES (3,000,000) must be refused by schema.
	var h_over_budget = _call_check(coach, [{"fen": START, "moves": [], "budget": 3000001}], 4)
	var r_over_budget := _parse(h_over_budget.response)
	assert_eq(r_over_budget.result.isError, true)
	assert_true(str(_payload(r_over_budget).argument).contains("budget"))
	coach.free()


func test_san_and_special_checks_castling_promotion_discovered():
	var engine := FakeUCI.new()
	var castle_check_fen := "3k4/8/8/8/8/8/8/R3K2R w KQ - 0 1"
	var promo_fen := "4k3/P7/8/8/8/8/8/4K3 w - - 0 1"
	var disc_fen := "4k3/8/8/8/4N3/8/4R3/4K3 w - - 0 1"
	var san_start_fen := "r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4"
	engine.responses[castle_check_fen] = _pv_response("e1c1", "cp 50")
	engine.responses[promo_fen] = _pv_response("a7a8q", "cp 900")
	engine.responses[disc_fen] = _pv_response("e4f6", "cp 500")
	engine.responses[san_start_fen] = _pv_response("e1g1", "cp 30")
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})

	var h = _call_check(coach, [
		{"fen": castle_check_fen, "moves": []},
		{"fen": promo_fen, "moves": []},
		{"fen": disc_fen, "moves": []},
		{"fen": san_start_fen, "moves": ["O-O"]},
		{"fen": promo_fen, "moves": ["a8=Q+"]},
	], 1)
	assert_true(h.done)
	var lines: Array = _payload(_parse(h.response)).lines
	var castle_checks: Array = lines[0].open_checks.map(func(x): return x.move)
	assert_true("e1c1" in castle_checks, "queenside castling check e1c1 must be listed: " + str(castle_checks))
	var promo_checks: Array = lines[1].open_checks.map(func(x): return x.move)
	assert_true("a7a8q" in promo_checks and "a7a8r" in promo_checks, "promotion checks must be listed: " + str(promo_checks))
	var disc_checks: Array = lines[2].open_checks.map(func(x): return x.move)
	assert_true("e4d6" in disc_checks and "e4f6" in disc_checks, "discovered checks must be listed: " + str(disc_checks))
	assert_eq(lines[3].moves[0].san, "O-O")
	assert_eq(lines[3].moves[0].move, "e1g1")
	assert_eq(lines[4].moves[0].move, "a7a8q")
	coach.free()


func test_missing_engine_and_engine_stop_then_recovery():
	var engine := FakeUCI.new()
	engine.available = false
	engine.start_should_succeed = false
	engine.responses[START] = _pv_response("e2e4", "cp 20", "d2d4", "cp 15")
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})

	# Missing Stockfish -> clear refusal, not cached.
	var h_missing = _call_check(coach, [{"fen": START, "moves": []}], 1)
	assert_true(h_missing.done)
	var r_missing := _parse(h_missing.response)
	assert_eq(r_missing.result.isError, true)
	assert_true(str(_payload(r_missing).reason).to_lower().contains("stockfish"))

	# Stockfish returns, then stops mid-search.
	engine.start_should_succeed = true
	engine.auto_respond = false
	var h_crash = _call_check(coach, [{"fen": START, "moves": []}], 2)
	assert_true(not h_crash.done)
	engine.crash("Stockfish exited with code 1.")
	assert_true(h_crash.done, "mid-search engine stop must refuse immediately")
	var r_crash := _parse(h_crash.response)
	assert_eq(r_crash.result.isError, true)
	var crash_reason := str(_payload(r_crash).reason)
	assert_true(crash_reason.to_lower().contains("stockfish"))
	assert_true(not crash_reason.contains("Restart the app"), "crash wording must be checker-specific, got: " + crash_reason)

	# Stockfish's UCI default error wording must also be rewritten cleanly for the checker.
	engine.auto_respond = false
	var h_crash2 = _call_check(coach, [{"fen": START, "moves": []}], 3)
	assert_true(not h_crash2.done)
	engine.crash("Stockfish stopped. Restart the app to play again. Run scripts/fetch-engine.ps1 if needed.")
	assert_true(h_crash2.done)
	var crash2_reason := str(_payload(_parse(h_crash2.response)).reason)
	assert_true(crash2_reason.to_lower().contains("analysis"))
	assert_true(not crash2_reason.contains("Restart the app"))

	# Once Stockfish is back, next call succeeds (failed position was NOT cached).
	engine.auto_respond = true
	var h_ok = _call_check(coach, [{"fen": START, "moves": []}], 4)
	assert_true(h_ok.done)
	assert_eq(_parse(h_ok.response).result.isError, false)
	assert_eq(_payload(_parse(h_ok.response)).lines[0].best_move, "e2e4")
	coach.free()


func test_refused_while_game_against_maia_is_running():
	var engine := FakeUCI.new()
	engine.responses[START] = _pv_response("e2e4", "cp 20", "d2d4", "cp 15")
	var coach = Coach.new({"engine": engine, "clock": FakeClock.new()})
	assert_eq(coach.game_running, false)

	coach.set_game_running(true)
	assert_eq(coach.game_running, true)
	var h_refused = _call_check(coach, [{"fen": START, "moves": []}], 1)
	assert_true(h_refused.done)
	var r_refused := _parse(h_refused.response)
	assert_eq(r_refused.result.isError, true)
	assert_true(str(_payload(r_refused).reason).to_lower().contains("maia"))
	assert_eq(engine.searches.size(), 0, "must not search while game against Maia is running")

	coach.set_game_running(false)
	var h_ok = _call_check(coach, [{"fen": START, "moves": []}], 2)
	assert_true(h_ok.done)
	assert_eq(_parse(h_ok.response).result.isError, false)
	coach.free()
