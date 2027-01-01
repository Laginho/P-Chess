extends "res://tests/run.gd".Test

# Student records and save_record tool (COACH-006), tested through the dispatcher
# with a temporary folder and an injected fake clock.

const Coach = preload("res://coach/coach.gd")


class FakeClock extends RefCounted:
	var msec: int = 0
	var unix: int = 1878796800
	var date_str: String = "2029-07-10"
	var iso_str: String = "2029-07-10T08:00:00Z"

	func set_time(date: String, iso: String, unix_ts: int) -> void:
		date_str = date
		iso_str = iso
		unix = unix_ts

	func now_msec() -> int:
		return msec

	func now_unix() -> int:
		return unix

	func today_iso() -> String:
		return date_str

	func now_iso() -> String:
		return iso_str


class FakeEngine extends RefCounted:
	var available: bool = false


func _make_temp_dir(label: String) -> String:
	var dir := OS.get_user_data_dir().path_join("pchess_coach_records_%s_%d_%d" % [label, OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(dir)
	return dir


func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var da := DirAccess.open(path)
	if da == null:
		return
	da.list_dir_begin()
	var entry := da.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var full := path.path_join(entry)
			if da.current_is_dir():
				_remove_tree(full)
			else:
				DirAccess.remove_absolute(full)
		entry = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(path)


func _write_bytes(path: String, content: String) -> void:
	var slash := path.rfind("/")
	if slash > 0:
		DirAccess.make_dir_recursive_absolute(path.substr(0, slash))
	var f := FileAccess.open(path, FileAccess.WRITE)
	assert_true(f != null, "test setup could not open " + path)
	f.store_buffer(content.to_utf8_buffer())
	f.flush()
	f.close()


func _read_bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


func _new_coach(user_dir: String, clock: FakeClock, writer: Callable = Callable()):
	var deps := {
		"user_dir": user_dir,
		"engine": FakeEngine.new(),
		"clock": clock,
	}
	if writer.is_valid():
		deps["record_writer"] = writer
	return Coach.new(deps)


func _parse(text: String) -> Dictionary:
	var parser := JSON.new()
	assert_eq(parser.parse(text), OK, "response must be valid JSON: " + text)
	assert_true(parser.data is Dictionary, "response root must be a JSON object")
	return parser.data if parser.data is Dictionary else {}


func _send_sync(coach, raw_json: String) -> Dictionary:
	var handle = coach.dispatch(raw_json)
	assert_true(handle.done, "expected synchronous completion for: " + raw_json)
	return _parse(handle.response)


func _tool_call(coach, name: String, arguments: Dictionary, id := 1) -> Dictionary:
	var req := JSON.stringify({
		"jsonrpc": "2.0",
		"id": id,
		"method": "tools/call",
		"params": {"name": name, "arguments": arguments},
	})
	return _send_sync(coach, req)


func _tool_payload(resp: Dictionary) -> Dictionary:
	var result: Dictionary = resp.get("result", {})
	var content: Array = result.get("content", [])
	assert_eq(content.size(), 1, "tool response must have one content item")
	assert_eq(content[0].get("type", ""), "text", "tool content item must be text")
	return _parse(str(content[0].get("text", "")))


func _refused_by_index(refused: Array) -> Dictionary:
	var out := {}
	for entry in refused:
		if entry is Dictionary and entry.has("index"):
			out[int(entry["index"])] = entry
	return out


func _saved_indices(saved: Array) -> Array:
	var out := []
	for entry in saved:
		if entry is Dictionary and entry.has("index"):
			out.append(int(entry["index"]))
	return out


func _records_of(coach):
	return coach.get("records")


func test_tools_list_includes_save_record():
	var dir := _make_temp_dir("list")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var listed := _send_sync(coach, '{"jsonrpc":"2.0","id":1,"method":"tools/list"}')
	var found := {}
	for tool in listed.result.get("tools", []):
		if tool is Dictionary and tool.get("name", "") == "save_record":
			found = tool
			break
	assert_true(not found.is_empty(), "tools/list must include save_record")
	assert_true(str(found.get("description", "")).strip_edges() != "", "save_record must have a description")
	var schema: Dictionary = found.get("inputSchema", {})
	assert_eq(schema.get("type", ""), "object")
	assert_true("items" in schema.get("required", []), "save_record schema must require items")
	coach.free()
	_remove_tree(dir)


func test_save_restart_and_read_each_kind_with_injected_clock():
	var dir := _make_temp_dir("restart")
	var clock := FakeClock.new()
	clock.set_time("2029-07-10", "2029-07-10T08:00:00Z", 1878364800)
	var coach = _new_coach(dir, clock)
	var records = _records_of(coach)
	assert_true(records != null, "Coach must expose records")
	if records == null:
		coach.free()
		_remove_tree(dir)
		return

	# Save profile, decision, and task via save_record.
	var r1 := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "profile", "id": "p1", "key": "rating_rapid", "value": 1240, "source": "student"},
			{
				"kind": "decision",
				"id": "d1",
				"choice": "focus on loose pieces",
				"reasons": ["missed undefended pieces in 4 games"],
				"certainty": "medium",
				"what_would_change": "clean scan on 10 new games",
				"review_date": "2029-07-24",
			},
			{
				"kind": "task",
				"id": "t1",
				"what": "Play 2 rapid games and review blunders",
				"when": "2029-07-11",
				"minutes": 30,
				"done": false,
				"verified_by": "",
			},
		]
	}, 1)
	assert_eq(r1.result.isError, false)
	var p1 := _tool_payload(r1)
	assert_eq(p1.saved.size(), 3)
	assert_eq(p1.refused.size(), 0)
	assert_true(str(p1.get("next_step", "")).strip_edges() != "")

	# Record an answer at a later injected timestamp, then judge it.
	clock.set_time("2029-07-12", "2029-07-12T14:30:00Z", 1878561000)
	var ans_res: Dictionary = records.record_answer({
		"id": "a1",
		"lesson_id": "lesson_0",
		"step_id": "step_1",
		"line": ["e2e4", "e7e5"],
		"sentence": "Looking for threats before developing",
		"time_ms": 18400,
		"engine_facts": {"loss": 0.04, "tactics_open": false},
	})
	assert_eq(ans_res.get("ok", false), true)

	clock.set_time("2029-07-13", "2029-07-13T09:15:00Z", 1878628500)
	var r2 := _tool_call(coach, "save_record", {
		"items": [
			{
				"kind": "judgement",
				"id": "j1",
				"answer_id": "a1",
				"verdict": "right",
				"notes": "Named the real threat clearly",
			},
		]
	}, 2)
	assert_eq(r2.result.isError, false)
	assert_eq(_tool_payload(r2).saved.size(), 1)

	# Save a lesson and map item directly through Records API.
	assert_eq(records.save_lesson("lesson_0", {"goal": "Check forcing moves"}).get("ok", false), true)
	assert_eq(records.save_map_item("A1", {"state": "practicing", "right": 3, "total": 5}).get("ok", false), true)
	coach.free()

	# Restart with a fresh Coach pointing at the same folder and a different clock.
	var restart_clock := FakeClock.new()
	restart_clock.set_time("2030-01-01", "2030-01-01T00:00:00Z", 1893456000)
	var restarted = _new_coach(dir, restart_clock)
	var all: Dictionary = restarted.records.get_all()

	assert_eq(all.profile.size(), 1)
	assert_eq(all.profile[0].id, "p1")
	assert_eq(all.profile[0].key, "rating_rapid")
	assert_eq(int(all.profile[0].value), 1240)
	assert_eq(all.profile[0].date, "2029-07-10")
	assert_eq(all.profile[0].created_at, "2029-07-10T08:00:00Z")
	assert_eq(int(all.profile[0].created_unix), 1878364800)

	assert_eq(all.decisions.size(), 1)
	assert_eq(all.decisions[0].id, "d1")
	assert_eq(all.decisions[0].choice, "focus on loose pieces")
	assert_eq(all.decisions[0].date, "2029-07-10")
	assert_eq(all.decisions[0].review_date, "2029-07-24")

	assert_eq(all.tasks.size(), 1)
	assert_eq(all.tasks[0].id, "t1")
	assert_eq(all.tasks[0].what, "Play 2 rapid games and review blunders")
	assert_eq(all.tasks[0].when, "2029-07-11")
	assert_eq(float(all.tasks[0].minutes), 30.0)
	assert_eq(all.tasks[0].done, false)
	assert_eq(all.tasks[0].verified_by, "")
	assert_eq(all.tasks[0].date, "2029-07-10")

	assert_eq(all.answers.size(), 1)
	assert_eq(all.answers[0].id, "a1")
	assert_eq(all.answers[0].date, "2029-07-12")
	assert_eq(all.answers[0].created_at, "2029-07-12T14:30:00Z")

	assert_eq(all.judgements.size(), 1)
	assert_eq(all.judgements[0].id, "j1")
	assert_eq(all.judgements[0].answer_id, "a1")
	assert_eq(all.judgements[0].verdict, "right")
	assert_eq(all.judgements[0].date, "2029-07-13")
	assert_eq(all.judgements[0].created_at, "2029-07-13T09:15:00Z")

	assert_eq(all.lessons["lesson_0"].goal, "Check forcing moves")
	assert_eq(all.lessons["lesson_0"].date, "2029-07-13")
	assert_eq(all.map_items["A1"].state, "practicing")
	assert_eq(all.damaged_files.size(), 0)

	restarted.free()
	_remove_tree(dir)


func test_append_only_corrections_and_invalid_replaces_or_duplicate_id():
	var dir := _make_temp_dir("append_only")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var records = _records_of(coach)
	if records == null:
		assert_true(false, "Coach must expose records")
		coach.free()
		_remove_tree(dir)
		return

	assert_eq(records.record_answer({
		"id": "a1",
		"line": ["d2d4", "d7d5"],
		"sentence": "Initial idea",
	}).get("ok", false), true)
	assert_eq(records.record_answer({
		"id": "a2",
		"replaces": "a1",
		"line": ["d2d4", "g8f6"],
		"sentence": "Corrected line",
	}).get("ok", false), true)
	assert_eq(records.record_answer({
		"id": "a_bad",
		"replaces": "a_missing",
		"line": ["c2c4"],
		"sentence": "Should fail",
	}).get("ok", false), false)

	var first := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "profile", "id": "p1", "key": "goal", "value": "1500"},
			{"kind": "decision", "id": "d1", "choice": "opening checks"},
			{"kind": "judgement", "id": "j1", "answer_id": "a1", "verdict": "partial"},
		]
	}, 1)
	assert_eq(first.result.isError, false)

	clock.set_time("2029-07-11", "2029-07-11T10:00:00Z", 1878458400)
	var second := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "profile", "id": "p2", "replaces": "p1", "key": "goal", "value": "1600"},
			{"kind": "decision", "id": "d2", "replaces": "d1", "choice": "tactical safety"},
			{"kind": "judgement", "id": "j2", "replaces": "j1", "answer_id": "a2", "verdict": "right"},
			{"kind": "decision", "id": "d_bad", "replaces": "no_such_decision", "choice": "bad replace"},
			{"kind": "decision", "id": "d1", "choice": "duplicate id"},
		]
	}, 2)
	assert_eq(second.result.isError, false)
	var payload := _tool_payload(second)
	assert_eq(_saved_indices(payload.saved), [0, 1, 2])
	var refused := _refused_by_index(payload.refused)
	assert_eq(refused.size(), 2)
	assert_true(refused.has(3) and str(refused[3].reason).contains("no_such_decision"))
	assert_true(refused.has(4) and str(refused[4].reason).to_lower().contains("duplicate"))

	# Original entries stay intact alongside replacements (append-only).
	var decisions: Array = records.get_decisions()
	assert_eq(decisions.size(), 2)
	assert_eq(decisions[0].id, "d1")
	assert_eq(decisions[0].choice, "opening checks")
	assert_eq(decisions[1].id, "d2")
	assert_eq(decisions[1].replaces, "d1")
	assert_eq(decisions[1].choice, "tactical safety")

	var answers: Array = records.get_answers()
	assert_eq(answers.size(), 2)
	assert_eq(answers[0].id, "a1")
	assert_eq(answers[1].id, "a2")
	assert_eq(answers[1].replaces, "a1")

	var judgements: Array = records.get_judgements()
	assert_eq(judgements.size(), 2)
	assert_eq(judgements[0].id, "j1")
	assert_eq(judgements[1].id, "j2")
	assert_eq(judgements[1].replaces, "j1")

	coach.free()
	_remove_tree(dir)


func test_validation_for_judgement_task_and_all_bad_batch():
	var dir := _make_temp_dir("validation")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var records = _records_of(coach)
	if records == null:
		assert_true(false, "Coach must expose records")
		coach.free()
		_remove_tree(dir)
		return

	# Empty items rejected by schema.
	var empty_resp := _tool_call(coach, "save_record", {"items": []}, 1)
	assert_eq(empty_resp.result.isError, true)

	# All-bad batch returns isError: true with every index and reason.
	var bad_resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "judgement", "verdict": "right"},
			{"kind": "judgement", "answer_id": "missing_answer", "verdict": "right"},
			{"kind": "task", "what": "Study", "when": "today", "minutes": 0, "done": false, "verified_by": ""},
			{"kind": "task", "what": "Study", "when": "today", "minutes": 15},
			{"kind": "task", "what": "Study", "when": "today", "minutes": 15, "done": true, "verified_by": ""},
			{"kind": "answer", "line": ["e2e4"], "sentence": "not allowed in save_record"},
			"not-an-object",
		]
	}, 2)
	assert_eq(bad_resp.result.isError, true, "all-invalid batch must return isError:true")
	var payload := _tool_payload(bad_resp)
	var refused := _refused_by_index(payload.refused)
	assert_eq(refused.size(), 7, "every bad item must be refused with its index")
	for i in range(7):
		assert_true(refused.has(i), "missing refusal for index %d" % i)
		assert_true(str(refused[i].get("reason", "")).strip_edges() != "", "missing reason for index %d" % i)
	assert_true(str(refused[1].reason).contains("missing_answer"))

	# Nothing was written.
	assert_eq(records.get_judgements().size(), 0)
	assert_eq(records.get_tasks().size(), 0)
	coach.free()
	_remove_tree(dir)


func test_mixed_batch_saves_good_and_refuses_bad_with_index():
	var dir := _make_temp_dir("mixed")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	if _records_of(coach) == null:
		assert_true(false, "Coach must expose records")
		coach.free()
		_remove_tree(dir)
		return

	var resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "profile", "key": "time_per_week", "value": "3 hours"},
			{"kind": "judgement", "answer_id": "unknown_ans", "verdict": "wrong"},
			{
				"kind": "task",
				"what": "Complete lesson zero",
				"when": "2029-07-10",
				"minutes": 20,
				"done": true,
				"verified_by": "lesson_0 answers saved",
			},
			{"kind": "decision"},
			{"kind": "decision", "choice": "scan opponent threats first"},
		]
	}, 1)
	assert_eq(resp.result.isError, false, "mixed batch with valid items must save the good ones")
	var payload := _tool_payload(resp)
	assert_eq(_saved_indices(payload.saved), [0, 2, 4])
	var refused := _refused_by_index(payload.refused)
	assert_eq(refused.size(), 2)
	assert_true(refused.has(1) and str(refused[1].reason).contains("unknown_ans"))
	assert_true(refused.has(3) and str(refused[3].reason).to_lower().contains("choice"))
	assert_true(str(payload.get("next_step", "")).strip_edges() != "")
	coach.free()

	# Restart and verify only the 3 good items persisted.
	var reloaded = _new_coach(dir, clock)
	assert_eq(reloaded.records.get_profile().size(), 1)
	assert_eq(reloaded.records.get_tasks().size(), 1)
	assert_eq(reloaded.records.get_decisions().size(), 1)
	assert_eq(reloaded.records.get_judgements().size(), 0)
	reloaded.free()
	_remove_tree(dir)


func test_damaged_file_reported_kept_untouched_and_other_files_work():
	var dir := _make_temp_dir("damaged")
	var bad_json_content := "{not valid json at all!!!"
	var bad_shape_content := "[\"wrong\", \"top\", \"shape\"]"
	var decisions_path := dir.path_join("decisions.json")
	var map_items_path := dir.path_join("map_items.json")
	_write_bytes(decisions_path, bad_json_content)
	_write_bytes(map_items_path, bad_shape_content)

	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var records = _records_of(coach)
	if records == null:
		assert_true(false, "Coach must expose records")
		coach.free()
		_remove_tree(dir)
		return

	var damaged_names := []
	for d in records.damaged_files:
		damaged_names.append(str(d.get("file", "")))
	assert_true("decisions.json" in damaged_names, "damaged_files must report decisions.json")
	assert_true("map_items.json" in damaged_names, "damaged_files must report map_items.json")

	# Mixed batch: decision must be refused without overwriting decisions.json, while profile & task succeed.
	var resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "decision", "choice": "should be refused"},
			{"kind": "profile", "key": "site", "value": "lichess"},
			{"kind": "task", "what": "Check inbox", "when": "today", "minutes": 10, "done": false, "verified_by": ""},
		]
	}, 1)
	assert_eq(resp.result.isError, false)
	var payload := _tool_payload(resp)
	assert_eq(_saved_indices(payload.saved), [1, 2])
	var refused := _refused_by_index(payload.refused)
	assert_true(refused.has(0) and str(refused[0].reason).to_lower().contains("damaged"))
	assert_true(payload.get("damaged_files", []).size() >= 2)

	# Damaged files MUST remain byte-for-byte identical.
	assert_eq(_read_bytes(decisions_path), bad_json_content.to_utf8_buffer(), "decisions.json must remain byte-for-byte intact")
	assert_eq(_read_bytes(map_items_path), bad_shape_content.to_utf8_buffer(), "map_items.json must remain byte-for-byte intact")

	# External corruption AFTER load must also be detected before writing.
	var tasks_path := dir.path_join("tasks.json")
	var external_corrupt := "{\"version\":1,\"entries\":\"not-an-array\"}"
	_write_bytes(tasks_path, external_corrupt)
	var resp2 := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "what": "Should not overwrite", "when": "today", "minutes": 5, "done": false, "verified_by": ""},
		]
	}, 2)
	assert_eq(resp2.result.isError, true, "writing to externally corrupted file must be refused")
	assert_eq(_read_bytes(tasks_path), external_corrupt.to_utf8_buffer(), "externally corrupted tasks.json must stay byte-for-byte intact")
	coach.free()
	_remove_tree(dir)


func test_failed_and_interrupted_write_keeps_previous_file_intact():
	var dir := _make_temp_dir("failed_write")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var records = _records_of(coach)
	if records == null:
		assert_true(false, "Coach must expose records")
		coach.free()
		_remove_tree(dir)
		return

	# Write an initial valid tasks.json and snapshot its exact bytes.
	var ok_resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "id": "t1", "what": "Initial task", "when": "today", "minutes": 15, "done": false, "verified_by": ""},
		]
	}, 1)
	assert_eq(ok_resp.result.isError, false)
	var tasks_path := dir.path_join("tasks.json")
	var before_bytes := _read_bytes(tasks_path)
	assert_true(before_bytes.size() > 0)

	# Simulate a failed write to .tmp during tasks.json persistence.
	records.set_writer(func(tmp_path: String, _bytes: PackedByteArray) -> Error:
		if tmp_path.ends_with("tasks.json.tmp"):
			return ERR_FILE_CANT_WRITE
		return OK
	)
	var fail_resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "id": "t2", "what": "Failed task", "when": "tomorrow", "minutes": 10, "done": false, "verified_by": ""},
		]
	}, 2)
	assert_eq(fail_resp.result.isError, true, "failed write must be reported to the agent")
	var fail_payload := _tool_payload(fail_resp)
	assert_eq(_refused_by_index(fail_payload.refused).size(), 1)
	assert_eq(_read_bytes(tasks_path), before_bytes, "previous tasks.json must stay byte-for-byte intact after failed write")
	assert_eq(records.get_tasks().size(), 1, "in-memory store must not keep an entry whose write failed")

	# Simulate a silent short write returning OK — read-back verification must catch it before rename.
	var tmp_path := tasks_path + ".tmp"
	records.set_writer(func(p: String, bytes: PackedByteArray) -> Error:
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f != null:
			if p.ends_with("tasks.json.tmp"):
				f.store_buffer(bytes.slice(0, 10))
			else:
				f.store_buffer(bytes)
			f.flush()
			f.close()
		return OK
	)
	var short_resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "id": "t3", "what": "Short write task", "when": "tomorrow", "minutes": 10, "done": false, "verified_by": ""},
		]
	}, 3)
	assert_eq(short_resp.result.isError, true, "short write returning OK must be caught by read-back verification")
	assert_true(str(_tool_payload(short_resp).refused[0].reason).to_lower().contains("verif"), "refusal should mention verification failure")
	assert_eq(_read_bytes(tasks_path), before_bytes, "previous tasks.json must stay byte-for-byte intact after short write")
	assert_true(not FileAccess.file_exists(tmp_path), "bad .tmp should be cleaned up when target still exists")
	assert_eq(records.get_tasks().size(), 1)

	# Simulate a failed rename when target already exists -> keeps target and cleans up .tmp.
	records.set_writer(Callable())
	records.set_renamer(func(p: String, _target: String) -> Error:
		if p.ends_with("tasks.json.tmp"):
			return ERR_FILE_ALREADY_IN_USE
		return OK
	)
	var rename_fail := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "id": "t3b", "what": "Rename fail", "when": "tomorrow", "minutes": 10, "done": false, "verified_by": ""},
		]
	}, 4)
	assert_eq(rename_fail.result.isError, true)
	assert_eq(_read_bytes(tasks_path), before_bytes, "previous tasks.json must stay byte-for-byte intact after failed rename")
	assert_true(not FileAccess.file_exists(tmp_path), "bad .tmp should be cleaned up when target still exists")

	# Clear hooks and verify saving works again normally.
	records.set_renamer(Callable())
	var recover_resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "id": "t4", "what": "Recovered task", "when": "tomorrow", "minutes": 25, "done": false, "verified_by": ""},
		]
	}, 5)
	assert_eq(recover_resp.result.isError, false)
	assert_eq(records.get_tasks().size(), 2)
	coach.free()
	_remove_tree(dir)


func test_isolation_never_writes_outside_coach_folder():
	var root := _make_temp_dir("isolation")
	var coach_dir := root.path_join("coach")
	var siblings := {
		root.path_join("games/sample.pgn"): "[Event \"Test\"]\n\n1. e4 e5 *\n",
		root.path_join("stats.cfg"): "[Maia 1500]\n3+2={\"wins\":1}\n",
		root.path_join("settings.cfg"): "[settings]\nplayer_name=\"TestStudent\"\n",
		root.path_join("course.json"): "{\"stage\":1,\"solved\":[]}\n",
	}
	var expected := {}
	for path in siblings:
		_write_bytes(path, siblings[path])
		expected[path] = _read_bytes(path)

	var clock := FakeClock.new()
	var coach = _new_coach(coach_dir, clock)
	var records = _records_of(coach)
	if records == null:
		assert_true(false, "Coach must expose records")
		coach.free()
		_remove_tree(root)
		return

	_tool_call(coach, "save_record", {
		"items": [
			{"kind": "profile", "key": "rating_rapid", "value": 1200},
			{"kind": "decision", "choice": "checks first"},
			{"kind": "task", "what": "Review 1 game", "when": "today", "minutes": 15, "done": false, "verified_by": ""},
		]
	}, 1)
	records.record_answer({"id": "a1", "line": ["e2e4"], "sentence": "Control center"})
	_tool_call(coach, "save_record", {
		"items": [{"kind": "judgement", "answer_id": "a1", "verdict": "right"}]
	}, 2)
	records.save_lesson("l1", {"goal": "Checks"})
	records.save_map_item("A1", {"state": "new"})

	for path in expected:
		assert_eq(_read_bytes(path), expected[path], "sibling file must be byte-for-byte unchanged after saves: " + path)

	var del: Dictionary = records.delete_all()
	assert_eq(del.get("ok", false), true)
	assert_eq(records.get_profile().size(), 0)
	assert_eq(records.get_decisions().size(), 0)
	assert_eq(records.get_answers().size(), 0)
	assert_eq(records.get_judgements().size(), 0)
	assert_eq(records.get_tasks().size(), 0)
	assert_eq(records.get_lessons().size(), 0)
	assert_eq(records.get_map_items().size(), 0)
	for path in expected:
		assert_eq(_read_bytes(path), expected[path], "sibling file must be byte-for-byte unchanged after delete_all: " + path)

	coach.free()
	_remove_tree(root)


func test_tmp_recovery_and_failed_rename_when_target_missing():
	var dir := _make_temp_dir("tmp_recovery")
	var valid_tmp := JSON.stringify({
		"version": 1,
		"entries": [
			{"id": "p_tmp", "key": "rating_rapid", "value": 1350, "date": "2029-07-01", "created_at": "2029-07-01T00:00:00Z", "created_unix": 1877558400}
		]
	})
	var corrupt_tmp := "{broken tmp json"
	var profile_tmp := dir.path_join("profile.json.tmp")
	var decisions_tmp := dir.path_join("decisions.json.tmp")
	_write_bytes(profile_tmp, valid_tmp)
	_write_bytes(decisions_tmp, corrupt_tmp)

	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	assert_eq(coach.records.get_profile().size(), 1, "valid lone .tmp must be recovered on load")
	assert_eq(coach.records.get_profile()[0].id, "p_tmp")
	assert_true(FileAccess.file_exists(dir.path_join("profile.json")), "recovered .tmp must become profile.json")

	assert_true(coach.records.is_damaged("decisions"), "corrupt lone .tmp must be reported as damaged")
	assert_eq(_read_bytes(decisions_tmp), corrupt_tmp.to_utf8_buffer(), "corrupt lone .tmp must stay byte-for-byte untouched")

	# Simulate Windows rename failing after target was removed -> MUST keep .tmp on disk!
	var tasks_path := dir.path_join("tasks.json")
	var tasks_tmp := tasks_path + ".tmp"
	coach.records.set_renamer(func(_tmp: String, target: String) -> Error:
		if target.ends_with("tasks.json"):
			if FileAccess.file_exists(target):
				DirAccess.remove_absolute(target)
			return ERR_FILE_CANT_OPEN
		return OK
	)
	var fail_resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "id": "t_sole", "what": "Survive rename crash", "when": "today", "minutes": 15, "done": false, "verified_by": ""},
		]
	}, 1)
	assert_eq(fail_resp.result.isError, true)
	assert_true(not FileAccess.file_exists(tasks_path))
	assert_true(FileAccess.file_exists(tasks_tmp), "must NEVER delete .tmp when target does not exist")
	coach.free()

	# Restart recovers the sole .tmp cleanly!
	var restarted = _new_coach(dir, clock)
	assert_eq(restarted.records.get_tasks().size(), 1, "restart must recover sole valid tasks.json.tmp")
	assert_eq(restarted.records.get_tasks()[0].id, "t_sole")
	restarted.free()
	_remove_tree(dir)


func test_batch_over_20_items_refused_naming_items():
	var dir := _make_temp_dir("batch_limit")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var items := []
	for i in range(21):
		items.append({"kind": "profile", "key": "k%d" % i, "value": i})
	var resp := _tool_call(coach, "save_record", {"items": items}, 1)
	assert_eq(resp.result.isError, true)
	var payload := _tool_payload(resp)
	assert_eq(payload.get("argument", ""), "items", "oversized batch refusal must name 'items'")
	assert_eq(coach.records.get_profile().size(), 0, "no items should be saved when batch exceeds 20")
	coach.free()
	_remove_tree(dir)


func test_unknown_fields_and_wrong_optional_types_refused_per_item():
	var dir := _make_temp_dir("strict_fields")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	assert_eq(coach.records.record_answer({
		"id": "a1",
		"line": ["e2e4"],
		"sentence": "Center control",
		"time": 1000,
	}).get("ok", false), false, "answer must reject 'time' alias instead of silently mapping it")
	assert_eq(coach.records.record_answer({
		"id": "a1",
		"line": ["e2e4"],
		"sentence": "Center control",
		"time_ms": 1000,
	}).get("ok", false), true)

	var resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "decision", "id": "d_good", "choice": "scan checks", "reasons": ["missed checkmate"]},
			{"kind": "decision", "id": "d_typo", "choice": "bad typo", "reason": ["wrong key name"]},
			{"kind": "judgement", "id": "j_bad_type", "answer_id": "a1", "verdict": "right", "explanation_right": "yes"},
			{"kind": "judgement", "id": "j_good", "answer_id": "a1", "verdict": "right", "explanation_right": true},
		]
	}, 1)
	assert_eq(resp.result.isError, false)
	var payload := _tool_payload(resp)
	assert_eq(_saved_indices(payload.saved), [0, 3])
	var refused := _refused_by_index(payload.refused)
	assert_eq(refused.size(), 2)
	assert_true(refused.has(1) and str(refused[1].reason).contains("reason"))
	assert_true(refused.has(2) and str(refused[2].reason).contains("explanation_right"))
	coach.free()
	_remove_tree(dir)


func test_invalid_utf8_reported_as_damaged_and_kept_untouched():
	var dir := _make_temp_dir("bad_utf8")
	var bad_bytes := PackedByteArray([0x7b, 0x22, 0xff, 0xfe, 0x22, 0x7d])
	var profile_path := dir.path_join("profile.json")
	var f := FileAccess.open(profile_path, FileAccess.WRITE)
	assert_true(f != null)
	f.store_buffer(bad_bytes)
	f.flush()
	f.close()

	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	assert_true(coach.records.is_damaged("profile"), "invalid UTF-8 must mark profile as damaged")
	var resp := _tool_call(coach, "save_record", {
		"items": [{"kind": "profile", "key": "site", "value": "lichess"}]
	}, 1)
	assert_eq(resp.result.isError, true)
	assert_eq(_read_bytes(profile_path), bad_bytes, "invalid UTF-8 file must stay byte-for-byte untouched")
	coach.free()
	_remove_tree(dir)


func test_partial_delete_all_does_not_resurrect_deleted_stores():
	var dir := _make_temp_dir("partial_delete")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	_tool_call(coach, "save_record", {
		"items": [
			{"kind": "profile", "id": "p1", "key": "goal", "value": "1500"},
			{"kind": "task", "id": "t1", "what": "Play rapid", "when": "today", "minutes": 20, "done": false, "verified_by": ""},
		]
	}, 1)
	var tasks_path := dir.path_join("tasks.json")
	coach.records.set_remover(func(path: String) -> Error:
		if path.ends_with("tasks.json"):
			return ERR_FILE_CANT_WRITE
		return DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	)

	var del: Dictionary = coach.records.delete_all()
	coach.records.set_remover(Callable())
	# Profile must always be cleared in memory immediately even when tasks.json could not be deleted.
	assert_eq(del.get("ok", false), false, "remover hook failing tasks.json should make delete_all partially fail")
	assert_eq(coach.records.get_profile().size(), 0, "deleted profile store must not stay in memory after partial delete_all")
	assert_eq(coach.records.get_tasks().size(), 1, "undeleted tasks store must remain in memory")
	assert_true(FileAccess.file_exists(tasks_path), "tasks.json should still exist after failed delete")
	_tool_call(coach, "save_record", {
		"items": [{"kind": "profile", "id": "p2", "key": "goal", "value": "1600"}]
	}, 2)
	assert_eq(coach.records.get_profile().size(), 1, "saving after partial delete_all must not resurrect deleted p1")
	assert_eq(coach.records.get_profile()[0].id, "p2")
	coach.free()
	_remove_tree(dir)


func test_two_instances_do_not_clobber_each_other():
	var dir := _make_temp_dir("two_instances")
	var clock := FakeClock.new()
	var c1 = _new_coach(dir, clock)
	var c2 = _new_coach(dir, clock)
	_tool_call(c1, "save_record", {
		"items": [{"kind": "decision", "id": "d1", "choice": "first"}]
	}, 1)
	_tool_call(c2, "save_record", {
		"items": [{"kind": "decision", "id": "d2", "choice": "second"}]
	}, 2)
	c1.free()
	c2.free()

	var c3 = _new_coach(dir, clock)
	assert_eq(c3.records.get_decisions().size(), 2, "second instance must refresh from disk before writing")
	assert_eq(c3.records.get_decisions()[0].id, "d1")
	assert_eq(c3.records.get_decisions()[1].id, "d2")
	c3.free()
	_remove_tree(dir)


func test_vertical_tab_normalized_and_backslash_v_preserved():
	var dir := _make_temp_dir("vtab")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var path_notes := "See C:\\videos\\demo"
	# Send valid RFC 8259 \u000b escape directly (Godot's JSON.stringify emits invalid \v).
	var raw_req := '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"save_record","arguments":{"items":[{"kind":"decision","id":"d1","choice":"first","notes":"clean"},{"kind":"decision","id":"d2","choice":"second","notes":"line1\\u000bline2"},{"kind":"decision","id":"d3","choice":"third","notes":"See C:\\\\videos\\\\demo"}]}}}'
	var resp := _send_sync(coach, raw_req)
	assert_eq(resp.result.isError, false)
	assert_eq(coach.records.get_decisions()[1].notes, "line1\nline2")
	assert_eq(coach.records.get_decisions()[2].notes, path_notes)
	coach.free()

	var restarted = _new_coach(dir, clock)
	assert_eq(restarted.records.damaged_files.size(), 0, "store with U+000B input must reload cleanly")
	assert_eq(restarted.records.get_decisions().size(), 3)
	assert_eq(restarted.records.get_decisions()[1].notes, "line1\nline2")
	assert_eq(restarted.records.get_decisions()[2].notes, path_notes, "literal backslash-v path must stay intact")
	restarted.free()
	_remove_tree(dir)


func test_failed_first_write_cleans_tmp_and_does_not_block_store():
	var dir := _make_temp_dir("first_write_fail")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var tasks_tmp := dir.path_join("tasks.json.tmp")
	coach.records.set_writer(func(p: String, bytes: PackedByteArray) -> Error:
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f != null:
			f.store_buffer(bytes.slice(0, 10))
			f.flush()
			f.close()
		return ERR_FILE_CANT_WRITE
	)
	var fail_resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "id": "t1", "what": "First fail", "when": "today", "minutes": 10, "done": false, "verified_by": ""},
		]
	}, 1)
	assert_eq(fail_resp.result.isError, true)
	assert_true(not FileAccess.file_exists(tasks_tmp), "failed first write must remove its partial .tmp unconditionally")

	coach.records.set_writer(Callable())
	var ok_resp := _tool_call(coach, "save_record", {
		"items": [
			{"kind": "task", "id": "t2", "what": "Next succeeds", "when": "today", "minutes": 10, "done": false, "verified_by": ""},
		]
	}, 2)
	assert_eq(ok_resp.result.isError, false, "store must not be blocked after a failed first write")
	assert_eq(coach.records.get_tasks().size(), 1)
	assert_eq(coach.records.get_tasks()[0].id, "t2")
	coach.free()
	_remove_tree(dir)


func test_two_instances_respect_delete_all():
	var dir := _make_temp_dir("two_inst_delete")
	var clock := FakeClock.new()
	var c1 = _new_coach(dir, clock)
	_tool_call(c1, "save_record", {
		"items": [{"kind": "task", "id": "t1", "what": "Old task", "when": "today", "minutes": 10, "done": false, "verified_by": ""}]
	}, 1)
	var c2 = _new_coach(dir, clock)
	assert_eq(c2.records.delete_all().get("ok", false), true)
	_tool_call(c1, "save_record", {
		"items": [{"kind": "task", "id": "t2", "what": "New task", "when": "today", "minutes": 15, "done": false, "verified_by": ""}]
	}, 2)
	c1.free()
	c2.free()

	var c3 = _new_coach(dir, clock)
	assert_eq(c3.records.get_tasks().size(), 1, "delete_all by instance B must not be undone when instance A saves")
	assert_eq(c3.records.get_tasks()[0].id, "t2")
	c3.free()
	_remove_tree(dir)


func test_rename_failure_immediate_recovery_and_note():
	var dir := _make_temp_dir("rename_recover")
	var clock := FakeClock.new()
	var coach = _new_coach(dir, clock)
	var calls := [0]
	coach.records.set_renamer(func(tmp: String, target: String) -> Error:
		calls[0] += 1
		if calls[0] == 1:
			if FileAccess.file_exists(target):
				DirAccess.remove_absolute(target)
			return ERR_FILE_ALREADY_IN_USE
		return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(target))
	)
	var ok_resp := _tool_call(coach, "save_record", {
		"items": [{"kind": "task", "id": "t_rec", "what": "Recover rename", "when": "today", "minutes": 10, "done": false, "verified_by": ""}]
	}, 1)
	assert_eq(ok_resp.result.isError, false, "immediate recovery rename should succeed when second rename works")
	assert_eq(calls[0], 2)
	assert_eq(coach.records.get_tasks().size(), 1)
	coach.free()

	var coach2 = _new_coach(dir, clock)
	coach2.records.set_renamer(func(_tmp: String, target: String) -> Error:
		if FileAccess.file_exists(target):
			DirAccess.remove_absolute(target)
		return ERR_FILE_CANT_OPEN
	)
	var fail_resp := _tool_call(coach2, "save_record", {
		"items": [{"kind": "task", "id": "t_keep", "what": "Keep tmp", "when": "today", "minutes": 10, "done": false, "verified_by": ""}]
	}, 2)
	assert_eq(fail_resp.result.isError, true)
	assert_true(str(_tool_payload(fail_resp).refused[0].reason).contains(".tmp"), "refusal must tell caller pending write remains in .tmp")
	assert_true(FileAccess.file_exists(dir.path_join("tasks.json.tmp")))
	coach2.free()
	_remove_tree(dir)
