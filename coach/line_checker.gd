extends RefCounted

# Stockfish line checker for the check_line MCP tool (COACH-007, spec §C10).
# Returns numerical facts, best moves, engine lines, and open legal tactics —
# never a verdict on the student's reasoning.

const Analyser = preload("res://engine/analyser.gd")
const Board = preload("res://core/board.gd")
const Classification = preload("res://core/classification.gd")
const Tunables = preload("res://core/tunables.gd")

const MAX_POS_CACHE := 1024
const MAIA_GAME_REFUSAL := "Engine checks are paused while a game against Maia is running."
const DEFAULT_NEXT_STEP := "Review the engine facts, losses, best lines, and open tactics before giving feedback on the student's reasoning."

var _engine
var _is_game_running: Callable
var _pos_cache: Dictionary = {}
var _pos_cache_order: Array = []

var _active_job: Dictionary = {}
var _queue: Array = []
var _setup_sent: bool = false
var _search_id: int = 0
var _active_search_id: int = -1
var _in_flight_engine_sid: int = -1
var _engine_busy: bool = false
var _active_search_fen: String = ""
var _active_search_budget: int = 0
var _only_legal_move: bool = false
var _stop_sent: bool = false
var _lines: Dictionary = {}
var _depths: Dictionary = {}
var _completed: Dictionary = {}
var _stopped_connected: bool = false


func _init(engine = null, is_game_running: Callable = Callable()) -> void:
	_engine = engine
	_is_game_running = is_game_running
	_connect_engine_stopped()


func tool_spec() -> Dictionary:
	return {
		"name": "check_line",
		"description": "Check one or more chess positions and lines with Stockfish. Returns expected-point loss for each student move, whether each predicted opponent reply counts as best (<= 0.02 loss), best moves and PV lines, mate scores from each mover's side, and legal captures/checks still open at the end of the line. Facts only.",
		"inputSchema": {
			"type": "object",
			"required": ["lines"],
			"properties": {
				"lines": {
					"type": "array",
					"minItems": 1,
					"items": {
						"type": "object",
						"required": ["fen"],
						"properties": {
							"fen": {"type": "string", "minLength": 1},
							"moves": {
								"type": "array",
								"maxItems": 64,
								"items": {"type": "string", "minLength": 1},
							},
							"student_side": {"type": "string", "enum": ["w", "b"]},
							"budget": {"type": "integer", "minimum": 1, "maximum": Tunables.ANALYSIS_NODES},
						},
						"additionalProperties": false,
					},
				},
				"wait_seconds": {"type": "integer", "minimum": 1},
			},
			"additionalProperties": false,
		},
		"next_step": DEFAULT_NEXT_STEP,
		"handler": Callable(self, "handle_check_line"),
	}


func poll() -> void:
	if _abort_if_game_running():
		return
	_prune_cancelled_jobs()
	_pump_queue()


func cancel() -> void:
	_disconnect_engine_stopped()
	if _engine_busy and _engine != null and _engine.has_method("stop_search") and not _stop_sent:
		_stop_sent = true
		_engine.stop_search()
	var jobs_to_abort: Array = []
	if not _active_job.is_empty():
		jobs_to_abort.append(_active_job)
	for job in _queue:
		jobs_to_abort.append(job)
	_active_job = {}
	_queue.clear()
	_reset_active_search_state()
	_engine_busy = false
	_in_flight_engine_sid = -1
	_stop_sent = false
	_is_game_running = Callable()
	for job in jobs_to_abort:
		var ctx = job.get("ctx")
		if ctx != null:
			ctx.refuse("Line checker cancelled.")


func handle_check_line(args: Dictionary, ctx) -> void:
	if _abort_if_game_running():
		ctx.refuse(MAIA_GAME_REFUSAL, {"game_running": true})
		return
	_prune_cancelled_jobs()
	if _is_game_running.is_valid() and bool(_is_game_running.call()):
		ctx.refuse(MAIA_GAME_REFUSAL, {"game_running": true})
		return

	var raw_lines: Array = args.get("lines", [])
	var specs: Array = []
	for line_idx in raw_lines.size():
		var item: Dictionary = raw_lines[line_idx]
		var validated := _validate_line(item, line_idx)
		if not validated["ok"]:
			ctx.refuse(str(validated["reason"]), validated["details"])
			return
		specs.append(validated["spec"])

	ctx.run_items(
		specs,
		Callable(self, "_line_cache_key"),
		Callable(self, "_start_line_item").bind(ctx),
		{
			"list_key": "lines",
			"next_step": DEFAULT_NEXT_STEP,
		}
	)


func _line_cache_key(spec: Dictionary) -> String:
	var ucis: Array = []
	for mv: Dictionary in spec["moves"]:
		ucis.append(str(mv["uci"]))
	return "%s|%s|%d|%s" % [spec["fen"], spec["student_side"], int(spec["budget"]), " ".join(ucis)]


func _validate_line(item: Dictionary, line_idx: int) -> Dictionary:
	var fen := str(item.get("fen", "")).strip_edges()
	if not Analyser._valid_position(fen):
		var reason := "Invalid FEN at line %d: %s" % [line_idx, fen]
		return {
			"ok": false,
			"reason": reason,
			"details": {"line_index": line_idx, "fen": fen},
		}

	var board = Board.from_fen(fen)
	var start_fen: String = board.to_fen()
	var student_side: String = str(item.get("student_side", board.side_to_move))
	var budget: int = int(item.get("budget", Tunables.ANALYSIS_NODES))
	var raw_moves: Array = item.get("moves", [])
	var parsed_moves: Array = []

	for move_idx in raw_moves.size():
		var raw_move := str(raw_moves[move_idx]).strip_edges()
		var term := _terminal_state(board)
		if term != "":
			var state_label := "finished (checkmate)" if term == "checkmate" else ("drawn (stalemate)" if term == "stalemate" else "already drawn")
			var reason := "Position at line %d, move %d is %s; cannot play '%s'." % [line_idx, move_idx, state_label, raw_move]
			return {
				"ok": false,
				"reason": reason,
				"details": {
					"line_index": line_idx,
					"move_index": move_idx,
					"move": raw_move,
					"fen": board.to_fen(),
					"terminal": term,
				},
			}
		var uci := _resolve_move(board, raw_move)
		if uci == "":
			var reason := "Illegal move '%s' at line %d, move %d." % [raw_move, line_idx, move_idx]
			return {
				"ok": false,
				"reason": reason,
				"details": {
					"line_index": line_idx,
					"move_index": move_idx,
					"move": raw_move,
					"fen": board.to_fen(),
				},
			}
		var fen_before: String = board.to_fen()
		var san_text: String = board.san(uci)
		var mover: String = board.side_to_move
		board.make_move(uci)
		var fen_after: String = board.to_fen()
		var after_term := _terminal_state(board)
		parsed_moves.append({
			"move_index": move_idx,
			"uci": uci,
			"san": san_text,
			"mover": mover,
			"is_student": mover == student_side,
			"fen_before": fen_before,
			"fen_after": fen_after,
			"after_terminal": after_term,
		})

	var final_fen: String = board.to_fen()
	var final_terminal := _terminal_state(board)
	return {
		"ok": true,
		"spec": {
			"line_index": line_idx,
			"fen": start_fen,
			"final_fen": final_fen,
			"student_side": student_side,
			"budget": budget,
			"terminal": final_terminal,
			"moves": parsed_moves,
		},
	}


func _start_line_item(spec: Dictionary, finish_cb: Callable, ctx) -> void:
	var job := {
		"spec": spec,
		"finish_cb": finish_cb,
		"ctx": ctx,
		"timed_out": false,
	}
	var job_ref := [job]
	ctx.on_timeout(func() -> void:
		job_ref[0]["timed_out"] = true
	)
	_queue.append(job)
	_pump_queue()


func _abort_if_game_running() -> bool:
	if not (_is_game_running.is_valid() and bool(_is_game_running.call())):
		return false
	if _engine_busy and _engine != null and _engine.has_method("stop_search") and not _stop_sent:
		_stop_sent = true
		_engine.stop_search()
	_reset_active_search_state()
	var jobs_to_abort: Array = []
	if not _active_job.is_empty():
		jobs_to_abort.append(_active_job)
	for job in _queue:
		jobs_to_abort.append(job)
	_active_job = {}
	_queue.clear()
	for job in jobs_to_abort:
		var ctx = job.get("ctx")
		if ctx != null:
			ctx.refuse(MAIA_GAME_REFUSAL, {"game_running": true})
	return true


func _prune_cancelled_jobs() -> void:
	var cancelled_jobs: Array = []
	var kept_queue: Array = []
	for job in _queue:
		var ctx = job.get("ctx")
		if ctx != null and ctx.is_done() and not bool(job.get("timed_out", false)):
			cancelled_jobs.append(job)
		else:
			kept_queue.append(job)
	_queue = kept_queue

	if not _active_job.is_empty():
		var active_ctx = _active_job.get("ctx")
		if active_ctx != null and active_ctx.is_done() and not bool(_active_job.get("timed_out", false)):
			if _engine_busy and _active_search_id != -1 and _engine != null and _engine.has_method("stop_search") and not _stop_sent:
				_stop_sent = true
				_engine.stop_search()
			cancelled_jobs.append(_active_job)
			_active_job = {}
			_reset_active_search_state()

	for job in cancelled_jobs:
		var ctx = job.get("ctx")
		if ctx != null:
			if ctx.has_method("abandon_in_flight"):
				ctx.abandon_in_flight()
			else:
				ctx.refuse("cancelled")


func _pump_queue() -> void:
	while true:
		if _abort_if_game_running():
			return
		if _active_job.is_empty():
			if _queue.is_empty():
				return
			_active_job = _queue.pop_front()

		var job := _active_job
		var spec: Dictionary = job["spec"]
		var ctx = job["ctx"]
		var budget: int = int(spec["budget"])
		var needed_fen := _next_needed_fen(spec)

		if needed_fen == "":
			_active_job = {}
			var result := _build_line_result(spec)
			var cb: Callable = job["finish_cb"]
			if cb.is_valid():
				cb.call(result, true)
			continue

		var board = Board.from_fen(needed_fen)
		var ready := _ensure_engine_ready()
		if not ready["ok"]:
			_active_job = {}
			_reset_active_search_state()
			_setup_sent = false
			if ctx != null:
				ctx.refuse(str(ready["reason"]), {"engine_unavailable": true})
			continue

		if _engine_busy:
			return

		_start_search(needed_fen, budget, board.legal_moves().size() == 1)
		return


func _ensure_engine_ready() -> Dictionary:
	if _engine == null:
		return {"ok": false, "reason": "Stockfish engine is missing or unavailable."}
	_connect_engine_stopped()
	if "available" in _engine and not bool(_engine.available):
		if _engine.has_method("start"):
			var ok: bool = _engine.start()
			if not ok:
				var msg := str(_engine.error) if "error" in _engine and str(_engine.error).strip_edges() != "" else "Stockfish is missing or could not be started."
				return {"ok": false, "reason": msg}
			_setup_sent = false
		else:
			return {"ok": false, "reason": "Stockfish engine is not available."}
	if not _engine.has_method("request_search"):
		return {"ok": false, "reason": "Stockfish engine does not support searching."}
	return {"ok": true, "reason": ""}


func _start_search(fen: String, budget: int, only_legal_move: bool) -> void:
	_search_id += 1
	var sid := _search_id
	_active_search_id = sid
	_in_flight_engine_sid = sid
	_engine_busy = true
	_active_search_fen = fen
	_active_search_budget = budget
	_only_legal_move = only_legal_move
	_stop_sent = false
	_lines = {}
	_depths = {}
	_completed = {}

	var commands := PackedStringArray()
	if not _setup_sent:
		commands.append("setoption name Threads value 1")
		commands.append("setoption name MultiPV value 2")
		_setup_sent = true
	commands.append("position fen " + fen)
	commands.append("go nodes %d" % budget)
	_engine.request_search(commands, Callable(self, "_on_engine_line").bind(sid))


func _on_engine_line(line: String, sid: int) -> void:
	if line.begins_with("bestmove"):
		if sid == _in_flight_engine_sid:
			_engine_busy = false
			_in_flight_engine_sid = -1
			_stop_sent = false
		if sid != _active_search_id or _active_job.is_empty():
			_prune_cancelled_jobs()
			_pump_queue()
			return
		var parts := line.split(" ", false)
		var best_move: String = parts[1] if parts.size() >= 2 else ""
		var pv: Array = []
		for number in [1, 2]:
			if _lines.has(number):
				pv.append(_lines[number])
		if _only_legal_move and pv.size() > 1:
			pv.resize(1)
		if best_move == "" and not pv.is_empty() and not pv[0].get("moves", []).is_empty():
			best_move = str(pv[0].moves[0])
		var fen := _active_search_fen
		var budget := _active_search_budget
		_reset_active_search_state()
		_pos_cache_put(fen, budget, {
			"fen": fen,
			"pv": pv,
			"best_move": best_move,
			"terminal": "",
			"terminal_score": 0,
		})
		_prune_cancelled_jobs()
		_pump_queue()
		return

	if sid != _active_search_id or _active_job.is_empty():
		return

	if line.begins_with("info "):
		var parsed: Dictionary = Analyser._parse_info(line)
		if parsed.is_empty():
			return
		var number: int = int(parsed["multipv"])
		parsed.erase("multipv")
		if not _lines.has(number) or int(parsed["depth"]) >= int(_lines[number]["depth"]):
			_lines[number] = parsed
		if number == 1:
			var sample := {"depth": int(parsed["depth"]), "move": str(parsed["moves"][0])}
			if parsed.has("cp"):
				sample["cp"] = int(parsed["cp"])
			else:
				sample["mate"] = int(parsed["mate"])
			_depths[int(parsed["depth"])] = sample
		var completed_depth: bool = number == 2 or _only_legal_move
		if completed_depth and _depths.has(int(parsed["depth"])):
			_completed[int(parsed["depth"])] = _depths[int(parsed["depth"])]
			var depths := _completed.keys()
			depths.sort()
			var samples: Array = []
			for depth in depths:
				samples.append(_completed[depth])
			if not _stop_sent and Analyser.converged(samples) and _engine != null and _engine.has_method("stop_search"):
				_stop_sent = true
				_engine.stop_search()


func _on_engine_stopped() -> void:
	var msg := "Stockfish stopped unexpectedly during analysis. Try calling check_line again."
	if _engine != null and "error" in _engine:
		var raw_err := str(_engine.error).strip_edges()
		if raw_err != "" and not raw_err.contains("Restart the app"):
			msg = "Stockfish stopped unexpectedly during analysis: %s Try calling check_line again." % raw_err
	var failed_jobs: Array = []
	if not _active_job.is_empty():
		failed_jobs.append(_active_job)
	for job in _queue:
		failed_jobs.append(job)
	_active_job = {}
	_queue.clear()
	_reset_active_search_state()
	_engine_busy = false
	_in_flight_engine_sid = -1
	_stop_sent = false
	_setup_sent = false
	for job in failed_jobs:
		var ctx = job.get("ctx")
		if ctx != null:
			ctx.refuse(msg, {"engine_stopped": true})


func _reset_active_search_state() -> void:
	_active_search_id = -1
	_active_search_fen = ""
	_active_search_budget = 0
	_only_legal_move = false
	_lines = {}
	_depths = {}
	_completed = {}


func _connect_engine_stopped() -> void:
	if _stopped_connected or _engine == null or not _engine.has_signal("stopped"):
		return
	var cb := Callable(self, "_on_engine_stopped")
	if not _engine.stopped.is_connected(cb):
		_engine.stopped.connect(cb)
	_stopped_connected = true


func _disconnect_engine_stopped() -> void:
	if not _stopped_connected or _engine == null or not _engine.has_signal("stopped"):
		_stopped_connected = false
		return
	var cb := Callable(self, "_on_engine_stopped")
	if _engine.stopped.is_connected(cb):
		_engine.stopped.disconnect(cb)
	_stopped_connected = false


func _next_needed_fen(spec: Dictionary) -> String:
	var budget: int = int(spec["budget"])
	var moves: Array = spec["moves"]
	if moves.is_empty():
		if str(spec["terminal"]) != "":
			return ""
		return "" if _pos_cache_has(str(spec["fen"]), budget) else str(spec["fen"])
	for mv: Dictionary in moves:
		var fen_before: String = str(mv["fen_before"])
		if not _pos_cache_has(fen_before, budget):
			return fen_before
		var before := _pos_cache_get(fen_before, budget)
		if not _move_in_pv(before["pv"], str(mv["uci"])):
			if str(mv["after_terminal"]) == "":
				var fen_after: String = str(mv["fen_after"])
				if not _pos_cache_has(fen_after, budget):
					return fen_after
	return ""


func _build_line_result(spec: Dictionary) -> Dictionary:
	var budget: int = int(spec["budget"])
	var start_fen: String = str(spec["fen"])
	var final_fen: String = str(spec["final_fen"])
	var final_terminal: String = str(spec["terminal"])
	var moves: Array = spec["moves"]
	var move_facts: Array = []

	for mv: Dictionary in moves:
		var fen_before: String = str(mv["fen_before"])
		var fen_after: String = str(mv["fen_after"])
		var uci: String = str(mv["uci"])
		var before := _pos_cache_get(fen_before, budget)
		var board_before = Board.from_fen(fen_before)
		var legal_before: PackedStringArray = board_before.legal_moves()
		var before_pv: Array = before["pv"]
		var best_entry: Dictionary = before_pv[0] if not before_pv.is_empty() else {}
		var best_move_uci: String = str(before.get("best_move", ""))
		if best_move_uci == "" and not best_entry.get("moves", []).is_empty():
			best_move_uci = str(best_entry["moves"][0])
		var best_move_san: String = board_before.san(best_move_uci) if best_move_uci in legal_before else best_move_uci
		var best_line_moves: Array = best_entry.get("moves", []).duplicate()
		var best_score_dict := _score_dict(best_entry)

		var after_term: String = str(mv["after_terminal"])
		var after: Dictionary
		if _pos_cache_has(fen_after, budget):
			after = _pos_cache_get(fen_after, budget)
		else:
			after = {
				"fen": fen_after,
				"pv": [],
				"best_move": "",
				"terminal": after_term,
				"terminal_score": -Tunables.CLASSIFICATION_CP_LIMIT if after_term == "checkmate" else 0,
			}
		var played_score_dict := _played_score_dict(after, before_pv, uci, after_term)
		var best_ep: float = Classification._ep(Classification._score(best_score_dict))
		var played_ep: float = Classification._ep(Classification._score(played_score_dict))
		var loss: float = maxf(0.0, best_ep - played_ep)

		var fact := {
			"move_index": int(mv["move_index"]),
			"move": uci,
			"san": str(mv["san"]),
			"color": str(mv["mover"]),
			"role": "student" if bool(mv["is_student"]) else "reply",
			"loss": loss,
			"best_move": best_move_uci,
			"best_move_san": best_move_san,
			"best_line": best_line_moves,
			"best_score": best_score_dict,
			"played_score": played_score_dict,
			"best_ep": best_ep,
			"played_ep": played_ep,
		}
		if not bool(mv["is_student"]):
			fact["is_best"] = loss <= Tunables.CLASSIFICATION_EXCELLENT_LOSS
		move_facts.append(fact)

	var final_board = Board.from_fen(final_fen)
	var tactics := _open_tactics(final_board)
	var out := {
		"fen": start_fen,
		"final_fen": final_fen,
		"student_side": str(spec["student_side"]),
		"budget": budget,
		"terminal": final_terminal,
		"moves": move_facts,
		"open_captures": tactics["open_captures"],
		"open_checks": tactics["open_checks"],
		"tactics_open": tactics["tactics_open"],
	}
	if moves.is_empty():
		if final_terminal == "" and _pos_cache_has(start_fen, budget):
			var pos := _pos_cache_get(start_fen, budget)
			var pv: Array = pos["pv"]
			var best_entry: Dictionary = pv[0] if not pv.is_empty() else {}
			var best_uci: String = str(pos.get("best_move", ""))
			if best_uci == "" and not best_entry.get("moves", []).is_empty():
				best_uci = str(best_entry["moves"][0])
			var legal: PackedStringArray = final_board.legal_moves()
			out["best_move"] = best_uci
			out["best_move_san"] = final_board.san(best_uci) if best_uci in legal else best_uci
			out["best_line"] = best_entry.get("moves", []).duplicate()
			out["best_score"] = _score_dict(best_entry)
		else:
			out["best_move"] = ""
			out["best_move_san"] = ""
			out["best_line"] = []
	return out


func _pos_cache_key(fen: String, budget: int) -> String:
	return "%s|%d" % [fen, budget]


func _pos_cache_has(fen: String, budget: int) -> bool:
	return _pos_cache.has(_pos_cache_key(fen, budget))


func _pos_cache_get(fen: String, budget: int) -> Dictionary:
	return _pos_cache.get(_pos_cache_key(fen, budget), {})


func _pos_cache_put(fen: String, budget: int, value: Dictionary) -> void:
	var key := _pos_cache_key(fen, budget)
	if _pos_cache.has(key):
		_pos_cache_order.erase(key)
	_pos_cache[key] = value.duplicate(true)
	_pos_cache_order.append(key)
	while _pos_cache_order.size() > MAX_POS_CACHE:
		var oldest: String = str(_pos_cache_order.pop_front())
		_pos_cache.erase(oldest)


static func _terminal_state(board) -> String:
	var legal: PackedStringArray = board.legal_moves()
	if legal.is_empty():
		return "checkmate" if board.in_check() else "stalemate"
	if board.halfmove_clock >= 100 or (board.cannot_mate("w") and board.cannot_mate("b")):
		return "draw"
	return ""


static func _resolve_move(board, raw_move: String) -> String:
	if raw_move == "":
		return ""
	var legal: PackedStringArray = board.legal_moves()
	if raw_move in legal:
		return raw_move
	var lower := raw_move.to_lower()
	if lower in legal:
		return lower
	return board.parse_san(raw_move)


static func _move_in_pv(pv: Array, uci: String) -> bool:
	for line: Dictionary in pv:
		var moves: Array = line.get("moves", [])
		if not moves.is_empty() and str(moves[0]) == uci:
			return true
	return false


static func _score_dict(line: Dictionary) -> Dictionary:
	if line.has("mate"):
		return {"mate": int(line["mate"])}
	return {"cp": int(line.get("cp", 0))}


static func _played_score_dict(after: Dictionary, before_pv: Array, uci: String, after_terminal: String = "") -> Dictionary:
	if after_terminal == "checkmate":
		return {"mate": 1}
	if after_terminal == "stalemate" or after_terminal == "draw":
		return {"cp": 0}
	for line: Dictionary in before_pv:
		var moves: Array = line.get("moves", [])
		if not moves.is_empty() and str(moves[0]) == uci:
			return _score_dict(line)
	var after_pv: Array = after.get("pv", [])
	if after_pv.is_empty():
		var end_board = Board.from_fen(str(after.get("fen", "")))
		var term_score: int = int(after.get("terminal_score", 0))
		if term_score == -Tunables.CLASSIFICATION_CP_LIMIT and end_board != null and end_board.in_check() and end_board.legal_moves().is_empty():
			return {"mate": 1}
		return {"cp": -term_score}
	var opp: Dictionary = after_pv[0]
	if opp.has("mate"):
		var m := int(opp["mate"])
		# Mating opponent in N after this move is mate in N + 1 before it; being mated keeps -N.
		return {"mate": 1 - m if m < 0 else -m}
	return {"cp": -int(opp.get("cp", 0))}


static func _open_tactics(board) -> Dictionary:
	var captures: Array = []
	var checks: Array = []
	var legal: PackedStringArray = board.legal_moves()
	for uci in legal:
		var from_sq := uci.substr(0, 2)
		var to_sq := uci.substr(2, 2)
		var piece: String = board.piece_at(from_sq)
		var is_capture: bool = board.piece_at(to_sq) != "" or (piece.to_lower() == "p" and to_sq == board.en_passant)
		var after = board.copy()
		after.make_move(uci)
		var is_check: bool = after.in_check()
		if is_capture or is_check:
			var entry := {"move": uci, "san": board.san(uci)}
			if is_capture:
				captures.append(entry)
			if is_check:
				checks.append(entry)
	return {
		"open_captures": captures,
		"open_checks": checks,
		"tactics_open": not captures.is_empty() or not checks.is_empty(),
	}
