extends RefCounted

# Persistent student records stored as separate JSON files under user_dir (COACH-006).
# Never calls Time directly, never calls push_error on expected corruption or write
# failures, and never touches any path outside user_dir.

const SCHEMA_VERSION := 1
const MAX_BATCH_SIZE := 20

const LIST_STORES := ["profile", "decisions", "answers", "judgements", "tasks"]
const MAP_STORES := ["lessons", "map_items"]
const ALL_STORES := ["profile", "decisions", "lessons", "answers", "judgements", "map_items", "tasks"]

const KIND_TO_STORE := {
	"profile": "profile",
	"decision": "decisions",
	"judgement": "judgements",
	"task": "tasks",
}

const ID_PREFIXES := {
	"profile": "profile",
	"decisions": "decision",
	"answers": "answer",
	"judgements": "judgement",
	"tasks": "task",
}

const ALLOWED_FIELDS := {
	"profile": ["kind", "id", "replaces", "key", "value", "source", "note"],
	"decision": ["kind", "id", "replaces", "choice", "reasons", "certainty", "what_would_change", "review_date", "cause_type", "notes"],
	"judgement": ["kind", "id", "replaces", "answer_id", "verdict", "assessment", "notes", "explanation_right"],
	"task": ["kind", "id", "replaces", "what", "when", "minutes", "done", "verified_by", "why", "note"],
	"answer": ["id", "replaces", "lesson_id", "step_id", "position_id", "fen", "line", "sentence", "time_ms", "engine_facts"],
}

var user_dir: String = "user://coach"
var damaged_files: Array = []

var _clock
var _tmp_writer: Callable = Callable()
var _renamer: Callable = Callable()
var _remover: Callable = Callable()
var _stores: Dictionary = {}
var _damaged_by_store: Dictionary = {}


func _init(dir: String = "user://coach", clock = null, writer: Callable = Callable(), renamer: Callable = Callable(), remover: Callable = Callable()) -> void:
	user_dir = dir
	_clock = clock
	_tmp_writer = writer
	_renamer = renamer
	_remover = remover
	reload()


# Optional fine-grained hook for writing raw UTF-8 bytes to <path>.tmp.
# Read-back verification and rename always run through the real path afterward.
func set_writer(writer: Callable) -> void:
	_tmp_writer = writer


# Optional fine-grained hook for renaming <path>.tmp -> <path>.
# Cleanup guards always run through the real path afterward.
func set_renamer(renamer: Callable) -> void:
	_renamer = renamer


# Optional fine-grained hook for removing a file during delete_all().
func set_remover(remover: Callable) -> void:
	_remover = remover


func reload() -> void:
	damaged_files = []
	_damaged_by_store = {}
	_stores = {}
	for store in LIST_STORES:
		_stores[store] = []
	for store in MAP_STORES:
		_stores[store] = {}
	for store in ALL_STORES:
		var loaded := _load_store_from_disk(store)
		if not loaded["ok"]:
			_mark_damaged(store, str(loaded["reason"]), bool(loaded.get("transient", false)), str(loaded.get("file", _store_filename(store))), str(loaded.get("path", _store_path(store))))
		elif loaded["exists"]:
			_stores[store] = loaded["data"]


func is_damaged(store: String) -> bool:
	return _damaged_by_store.has(store)


func damaged_summary() -> Array:
	return damaged_files.duplicate(true)


func get_profile() -> Array:
	_refresh_if_transient("profile")
	return _stores["profile"].duplicate(true)


func get_decisions() -> Array:
	_refresh_if_transient("decisions")
	return _stores["decisions"].duplicate(true)


func get_answers() -> Array:
	_refresh_if_transient("answers")
	return _stores["answers"].duplicate(true)


func get_judgements() -> Array:
	_refresh_if_transient("judgements")
	return _stores["judgements"].duplicate(true)


func get_tasks() -> Array:
	_refresh_if_transient("tasks")
	return _stores["tasks"].duplicate(true)


func get_lessons() -> Dictionary:
	_refresh_if_transient("lessons")
	return _stores["lessons"].duplicate(true)


func get_lesson(lesson_id: String) -> Dictionary:
	_refresh_if_transient("lessons")
	var lessons: Dictionary = _stores["lessons"]
	return lessons[lesson_id].duplicate(true) if lessons.has(lesson_id) else {}


func get_map_items() -> Dictionary:
	_refresh_if_transient("map_items")
	return _stores["map_items"].duplicate(true)


func get_map_item(item_id: String) -> Dictionary:
	_refresh_if_transient("map_items")
	var items: Dictionary = _stores["map_items"]
	return items[item_id].duplicate(true) if items.has(item_id) else {}


func get_all() -> Dictionary:
	return {
		"profile": get_profile(),
		"decisions": get_decisions(),
		"lessons": get_lessons(),
		"answers": get_answers(),
		"judgements": get_judgements(),
		"map_items": get_map_items(),
		"tasks": get_tasks(),
		"damaged_files": damaged_summary(),
	}


# Saves a batch of {kind: "profile"|"decision"|"judgement"|"task", ...} items.
# Good items are saved even when other items in the same call are refused.
func save_batch(items: Array) -> Dictionary:
	if items.size() > MAX_BATCH_SIZE:
		return {
			"ok": false,
			"reason": "Too many items for 'items': received %d, max batch size is %d. Split into smaller calls." % [items.size(), MAX_BATCH_SIZE],
			"argument": "items",
			"saved": [],
			"refused": [],
			"damaged_files": damaged_summary(),
		}

	var saved: Array = []
	var refused: Array = []
	var staged_by_store: Dictionary = {}
	var staged_ids_by_store: Dictionary = {}
	var checked_stores: Dictionary = {}

	for i in range(items.size()):
		var raw_item = items[i]
		if not (raw_item is Dictionary):
			refused.append({
				"index": i,
				"reason": "item must be an object",
			})
			continue
		var item: Dictionary = raw_item
		var kind_val = item.get("kind")
		if typeof(kind_val) != TYPE_STRING or str(kind_val).strip_edges() == "":
			refused.append({
				"index": i,
				"reason": "missing or invalid 'kind' (expected profile, decision, judgement, or task)",
			})
			continue
		var kind: String = str(kind_val).strip_edges()
		if not KIND_TO_STORE.has(kind):
			refused.append({
				"index": i,
				"kind": kind,
				"reason": "unsupported kind '%s' (expected profile, decision, judgement, or task)" % kind,
			})
			continue

		var store: String = KIND_TO_STORE[kind]
		if not checked_stores.has(store):
			checked_stores[store] = _ensure_writable_and_fresh(store)
		var store_check: Dictionary = checked_stores[store]
		if not store_check["ok"]:
			refused.append({
				"index": i,
				"kind": kind,
				"reason": str(store_check["reason"]),
			})
			continue

		if kind == "judgement" and not checked_stores.has("answers"):
			checked_stores["answers"] = _ensure_writable_and_fresh("answers")

		if not staged_by_store.has(store):
			staged_by_store[store] = []
			staged_ids_by_store[store] = _collect_ids(_stores[store])

		var known_ids: Dictionary = staged_ids_by_store[store]
		var check := _validate_record(kind, store, item, known_ids)
		if not check["ok"]:
			refused.append({
				"index": i,
				"kind": kind,
				"reason": str(check["reason"]),
			})
			continue

		var entry: Dictionary = _sanitize_strings(check["entry"])
		known_ids[entry["id"]] = true
		staged_by_store[store].append({"index": i, "kind": kind, "entry": entry})

	for store in staged_by_store:
		var staged: Array = staged_by_store[store]
		if staged.is_empty():
			continue

		var candidate: Array = _stores[store].duplicate(true)
		for s in staged:
			candidate.append(s["entry"])

		var write_res := _atomic_write_json(store, {"version": SCHEMA_VERSION, "entries": candidate})
		if not write_res["ok"]:
			for s in staged:
				refused.append({
					"index": s["index"],
					"kind": s["kind"],
					"reason": str(write_res["reason"]),
				})
			continue

		_stores[store] = candidate
		for s in staged:
			var saved_entry: Dictionary = s["entry"]
			saved.append({
				"index": s["index"],
				"kind": s["kind"],
				"id": saved_entry["id"],
				"date": saved_entry["date"],
			})

	saved.sort_custom(func(a, b): return int(a["index"]) < int(b["index"]))
	refused.sort_custom(func(a, b): return int(a["index"]) < int(b["index"]))

	var damaged := damaged_summary()
	if saved.is_empty():
		var first_reason := str(refused[0]["reason"]) if not refused.is_empty() else "no items were saved"
		return {
			"ok": false,
			"reason": first_reason if refused.size() == 1 else "%d item(s) refused; nothing was saved" % refused.size(),
			"saved": [],
			"refused": refused,
			"damaged_files": damaged,
		}

	var next_step := "Continue coaching with the saved records."
	if not refused.is_empty():
		next_step = "Saved %d item(s) and refused %d item(s). Fix the refused indices and retry if needed." % [saved.size(), refused.size()]
	elif not damaged.is_empty():
		next_step = "Saved %d item(s), but %d record file(s) are damaged and were kept untouched. Tell the student." % [saved.size(), damaged.size()]

	return {
		"ok": true,
		"saved": saved,
		"refused": refused,
		"damaged_files": damaged,
		"next_step": next_step,
	}


func record_answer(item: Dictionary) -> Dictionary:
	var store := "answers"
	var writable := _ensure_writable_and_fresh(store)
	if not writable["ok"]:
		return writable

	var known_ids := _collect_ids(_stores[store])
	var check := _validate_answer(item, known_ids)
	if not check["ok"]:
		return check

	var sanitized_entry: Dictionary = _sanitize_strings(check["entry"])
	var candidate: Array = _stores[store].duplicate(true)
	candidate.append(sanitized_entry)
	var write_res := _atomic_write_json(store, {"version": SCHEMA_VERSION, "entries": candidate})
	if not write_res["ok"]:
		return write_res

	_stores[store] = candidate
	return {"ok": true, "entry": sanitized_entry.duplicate(true)}


func save_lesson(lesson_id: String, lesson_data: Dictionary) -> Dictionary:
	return _save_map_entry("lessons", lesson_id, lesson_data)


func save_map_item(item_id: String, state_data: Dictionary) -> Dictionary:
	return _save_map_entry("map_items", item_id, state_data)


# Removes only the coach's record files (and .tmp leftovers) strictly inside user_dir.
# Clears each deleted store from memory immediately so a partial failure never resurrects it.
func delete_all() -> Dictionary:
	var errors: Array[String] = []
	for store in ALL_STORES:
		var target_path := _store_path(store)
		var tmp_path := target_path + ".tmp"
		var target_ok := true
		var tmp_ok := true

		if FileAccess.file_exists(target_path):
			var err := _remove_file(target_path)
			if err != OK:
				target_ok = false
				errors.append("%s (%s)" % [_store_filename(store), error_string(err)])

		if FileAccess.file_exists(tmp_path):
			var tmp_err := _remove_file(tmp_path)
			if tmp_err != OK:
				tmp_ok = false
				errors.append("%s.tmp (%s)" % [_store_filename(store), error_string(tmp_err)])

		if target_ok:
			_stores[store] = [] if store in LIST_STORES else {}
		if target_ok and tmp_ok:
			_clear_damaged(store)
		elif target_ok and not tmp_ok:
			_mark_damaged(store, "leftover temporary file could not be deleted", true, _store_filename(store) + ".tmp", tmp_path)

	if not errors.is_empty():
		return {"ok": false, "reason": "Could not delete record file(s): " + ", ".join(errors)}
	return {"ok": true}


func _save_map_entry(store: String, key: String, data: Dictionary) -> Dictionary:
	if key.strip_edges() == "":
		return {"ok": false, "reason": "id must be a non-empty string"}
	var writable := _ensure_writable_and_fresh(store)
	if not writable["ok"]:
		return writable

	var candidate: Dictionary = _stores[store].duplicate(true)
	var entry: Dictionary = _sanitize_strings(data.duplicate(true))
	var existing_date := ""
	var existing_created := ""
	var existing_unix := 0
	if candidate.has(key) and candidate[key] is Dictionary:
		existing_date = str(candidate[key].get("date", ""))
		existing_created = str(candidate[key].get("created_at", ""))
		existing_unix = int(candidate[key].get("created_unix", 0))
	entry["id"] = key
	entry["date"] = existing_date if existing_date != "" else _today_iso()
	entry["created_at"] = existing_created if existing_created != "" else _now_iso()
	entry["created_unix"] = existing_unix if existing_created != "" else _now_unix()
	entry["updated_at"] = _now_iso()
	candidate[key] = entry

	var write_res := _atomic_write_json(store, {"version": SCHEMA_VERSION, "items": candidate})
	if not write_res["ok"]:
		return write_res

	_stores[store] = candidate
	return {"ok": true, "entry": entry.duplicate(true)}


func _validate_record(kind: String, _store: String, item: Dictionary, known_ids: Dictionary) -> Dictionary:
	var unknown := _check_allowed_fields(kind, item)
	if unknown != "":
		return {"ok": false, "reason": unknown}
	match kind:
		"profile":
			return _validate_profile(item, known_ids)
		"decision":
			return _validate_decision(item, known_ids)
		"judgement":
			return _validate_judgement(item, known_ids)
		"task":
			return _validate_task(item, known_ids)
	return {"ok": false, "reason": "unsupported kind '%s'" % kind}


func _check_allowed_fields(kind: String, item: Dictionary) -> String:
	var allowed: Array = ALLOWED_FIELDS.get(kind, [])
	for key in item:
		var key_str := str(key)
		if key_str not in allowed:
			return "unknown field '%s' for %s" % [key_str, kind]
	return ""


func _validate_optional_string(item: Dictionary, field: String, kind: String) -> Dictionary:
	if not item.has(field) or item[field] == null:
		return {"ok": true, "present": false, "value": ""}
	if typeof(item[field]) != TYPE_STRING:
		return {"ok": false, "reason": "%s '%s' must be a string" % [kind, field]}
	return {"ok": true, "present": true, "value": str(item[field])}


func _validate_common_id_and_replaces(store: String, item: Dictionary, known_ids: Dictionary) -> Dictionary:
	var entry_id := ""
	if item.has("id") and item["id"] != null:
		if typeof(item["id"]) != TYPE_STRING or str(item["id"]).strip_edges() == "":
			return {"ok": false, "reason": "id must be a non-empty string"}
		entry_id = str(item["id"]).strip_edges()
		if known_ids.has(entry_id):
			return {"ok": false, "reason": "duplicate id '%s' in %s" % [entry_id, store]}
	else:
		entry_id = _next_id(store, known_ids)

	var replaces := ""
	if item.has("replaces") and item["replaces"] != null:
		if typeof(item["replaces"]) != TYPE_STRING:
			return {"ok": false, "reason": "replaces must be a string"}
		replaces = str(item["replaces"]).strip_edges()
		if replaces != "" and not known_ids.has(replaces):
			return {"ok": false, "reason": "replaces id '%s' does not exist in %s" % [replaces, store]}

	return {"ok": true, "id": entry_id, "replaces": replaces}


func _stamp(entry: Dictionary, id: String, replaces: String) -> void:
	entry["id"] = id
	entry["date"] = _today_iso()
	entry["created_at"] = _now_iso()
	entry["created_unix"] = _now_unix()
	if replaces != "":
		entry["replaces"] = replaces


func _validate_profile(item: Dictionary, known_ids: Dictionary) -> Dictionary:
	var common := _validate_common_id_and_replaces("profile", item, known_ids)
	if not common["ok"]:
		return common
	var key_val = item.get("key")
	if typeof(key_val) != TYPE_STRING or str(key_val).strip_edges() == "":
		return {"ok": false, "reason": "profile requires a non-empty string 'key'"}
	if not item.has("value") or item["value"] == null:
		return {"ok": false, "reason": "profile requires a non-null 'value'"}

	var source_chk := _validate_optional_string(item, "source", "profile")
	if not source_chk["ok"]:
		return source_chk
	var note_chk := _validate_optional_string(item, "note", "profile")
	if not note_chk["ok"]:
		return note_chk

	var entry := {
		"key": str(key_val).strip_edges(),
		"value": _deep_copy_value(item["value"]),
	}
	if source_chk["present"]:
		entry["source"] = source_chk["value"]
	if note_chk["present"]:
		entry["note"] = note_chk["value"]
	_stamp(entry, common["id"], common["replaces"])
	return {"ok": true, "entry": entry}


func _validate_decision(item: Dictionary, known_ids: Dictionary) -> Dictionary:
	var common := _validate_common_id_and_replaces("decisions", item, known_ids)
	if not common["ok"]:
		return common
	var choice_val = item.get("choice")
	if typeof(choice_val) != TYPE_STRING or str(choice_val).strip_edges() == "":
		return {"ok": false, "reason": "decision requires a non-empty string 'choice'"}

	var reasons_out: Array = []
	if item.has("reasons") and item["reasons"] != null:
		if not (item["reasons"] is Array):
			return {"ok": false, "reason": "decision 'reasons' must be an array of strings"}
		for idx in range(item["reasons"].size()):
			if typeof(item["reasons"][idx]) != TYPE_STRING:
				return {"ok": false, "reason": "decision 'reasons[%d]' must be a string" % idx}
			reasons_out.append(str(item["reasons"][idx]))

	var certainty_out = ""
	if item.has("certainty") and item["certainty"] != null:
		var ct := typeof(item["certainty"])
		if ct != TYPE_STRING and not _is_valid_number(item["certainty"]):
			return {"ok": false, "reason": "decision 'certainty' must be a string or number"}
		certainty_out = item["certainty"]

	var wwc_chk := _validate_optional_string(item, "what_would_change", "decision")
	if not wwc_chk["ok"]:
		return wwc_chk
	var rev_chk := _validate_optional_string(item, "review_date", "decision")
	if not rev_chk["ok"]:
		return rev_chk
	var cause_chk := _validate_optional_string(item, "cause_type", "decision")
	if not cause_chk["ok"]:
		return cause_chk
	var notes_chk := _validate_optional_string(item, "notes", "decision")
	if not notes_chk["ok"]:
		return notes_chk

	var entry := {
		"choice": str(choice_val).strip_edges(),
		"reasons": reasons_out,
		"certainty": certainty_out,
		"what_would_change": wwc_chk["value"],
		"review_date": rev_chk["value"],
	}
	if cause_chk["present"]:
		entry["cause_type"] = cause_chk["value"]
	if notes_chk["present"]:
		entry["notes"] = notes_chk["value"]
	_stamp(entry, common["id"], common["replaces"])
	return {"ok": true, "entry": entry}


func _validate_answer(item: Dictionary, known_ids: Dictionary) -> Dictionary:
	var unknown := _check_allowed_fields("answer", item)
	if unknown != "":
		return {"ok": false, "reason": unknown}
	var common := _validate_common_id_and_replaces("answers", item, known_ids)
	if not common["ok"]:
		return common
	if not item.has("line") or not (item["line"] is Array):
		return {"ok": false, "reason": "answer requires an array 'line'"}
	if not item.has("sentence") or typeof(item["sentence"]) != TYPE_STRING:
		return {"ok": false, "reason": "answer requires a string 'sentence'"}

	var lesson_chk := _validate_optional_string(item, "lesson_id", "answer")
	if not lesson_chk["ok"]:
		return lesson_chk
	var step_chk := _validate_optional_string(item, "step_id", "answer")
	if not step_chk["ok"]:
		return step_chk
	var pos_chk := _validate_optional_string(item, "position_id", "answer")
	if not pos_chk["ok"]:
		return pos_chk
	var fen_chk := _validate_optional_string(item, "fen", "answer")
	if not fen_chk["ok"]:
		return fen_chk

	var time_val = 0
	if item.has("time_ms") and item["time_ms"] != null:
		if not _is_valid_number(item["time_ms"]) or float(item["time_ms"]) < 0.0:
			return {"ok": false, "reason": "answer 'time_ms' must be a non-negative number"}
		time_val = item["time_ms"]

	var engine_facts: Dictionary = {}
	if item.has("engine_facts") and item["engine_facts"] != null:
		if not (item["engine_facts"] is Dictionary):
			return {"ok": false, "reason": "answer 'engine_facts' must be an object"}
		engine_facts = item["engine_facts"].duplicate(true)

	var entry := {
		"lesson_id": lesson_chk["value"],
		"step_id": step_chk["value"],
		"position_id": pos_chk["value"],
		"fen": fen_chk["value"],
		"line": item["line"].duplicate(true),
		"sentence": str(item["sentence"]),
		"time_ms": time_val,
		"engine_facts": engine_facts,
	}
	_stamp(entry, common["id"], common["replaces"])
	return {"ok": true, "entry": entry}


func _validate_judgement(item: Dictionary, known_ids: Dictionary) -> Dictionary:
	if _damaged_by_store.has("answers"):
		return {"ok": false, "reason": "cannot verify answer_id: " + _damaged_refusal_reason("answers")}
	var common := _validate_common_id_and_replaces("judgements", item, known_ids)
	if not common["ok"]:
		return common

	var answer_id_val = item.get("answer_id")
	if typeof(answer_id_val) != TYPE_STRING or str(answer_id_val).strip_edges() == "":
		return {"ok": false, "reason": "judgement requires a non-empty string 'answer_id'"}
	var answer_id: String = str(answer_id_val).strip_edges()
	var answer_ids := _collect_ids(_stores["answers"])
	if not answer_ids.has(answer_id):
		return {"ok": false, "reason": "judgement answer_id '%s' does not refer to an existing answer" % answer_id}

	var verdict_chk := _validate_optional_string(item, "verdict", "judgement")
	if not verdict_chk["ok"]:
		return verdict_chk
	var assessment_chk := _validate_optional_string(item, "assessment", "judgement")
	if not assessment_chk["ok"]:
		return assessment_chk
	var notes_chk := _validate_optional_string(item, "notes", "judgement")
	if not notes_chk["ok"]:
		return notes_chk

	var verdict_str: String = str(verdict_chk["value"]).strip_edges()
	var assessment_str: String = str(assessment_chk["value"]).strip_edges()
	if verdict_str == "" and assessment_str == "":
		return {"ok": false, "reason": "judgement requires a non-empty 'verdict' or 'assessment'"}

	var has_expl := item.has("explanation_right") and item["explanation_right"] != null
	if has_expl and typeof(item["explanation_right"]) != TYPE_BOOL:
		return {"ok": false, "reason": "judgement 'explanation_right' must be a boolean"}

	var entry := {
		"answer_id": answer_id,
		"verdict": verdict_str,
		"assessment": assessment_str,
		"notes": notes_chk["value"],
	}
	if has_expl:
		entry["explanation_right"] = item["explanation_right"]
	_stamp(entry, common["id"], common["replaces"])
	return {"ok": true, "entry": entry}


func _validate_task(item: Dictionary, known_ids: Dictionary) -> Dictionary:
	var common := _validate_common_id_and_replaces("tasks", item, known_ids)
	if not common["ok"]:
		return common

	var what_val = item.get("what")
	if typeof(what_val) != TYPE_STRING or str(what_val).strip_edges() == "":
		return {"ok": false, "reason": "task requires a non-empty string 'what'"}
	var when_val = item.get("when")
	if typeof(when_val) != TYPE_STRING or str(when_val).strip_edges() == "":
		return {"ok": false, "reason": "task requires a non-empty string 'when'"}
	if not item.has("minutes") or not _is_valid_number(item["minutes"]) or float(item["minutes"]) <= 0.0:
		return {"ok": false, "reason": "task requires a positive number 'minutes'"}
	if not item.has("done") or typeof(item["done"]) != TYPE_BOOL:
		return {"ok": false, "reason": "task requires a boolean 'done'"}
	if not item.has("verified_by") or typeof(item["verified_by"]) != TYPE_STRING:
		return {"ok": false, "reason": "task requires a string 'verified_by'"}
	var done_flag: bool = item["done"]
	var verified_by: String = str(item["verified_by"])
	if done_flag and verified_by.strip_edges() == "":
		return {"ok": false, "reason": "task 'verified_by' must be non-empty when done is true"}

	var why_chk := _validate_optional_string(item, "why", "task")
	if not why_chk["ok"]:
		return why_chk
	var note_chk := _validate_optional_string(item, "note", "task")
	if not note_chk["ok"]:
		return note_chk

	var entry := {
		"what": str(what_val).strip_edges(),
		"when": str(when_val).strip_edges(),
		"minutes": item["minutes"],
		"done": done_flag,
		"verified_by": verified_by,
	}
	if why_chk["present"]:
		entry["why"] = why_chk["value"]
	if note_chk["present"]:
		entry["note"] = note_chk["value"]
	_stamp(entry, common["id"], common["replaces"])
	return {"ok": true, "entry": entry}


func _refresh_if_transient(store: String) -> void:
	if not _damaged_by_store.has(store):
		return
	var info: Dictionary = _damaged_by_store[store]
	if not bool(info.get("transient", false)):
		return
	var check := _load_store_from_disk(store)
	if check["ok"]:
		_clear_damaged(store)
		_stores[store] = check["data"] if check["exists"] else ([] if store in LIST_STORES else {})
	else:
		_mark_damaged(store, str(check["reason"]), bool(check.get("transient", false)), str(check.get("file", _store_filename(store))), str(check.get("path", _store_path(store))))


# Re-reads healthy or transiently-locked stores from disk so external corruption is
# caught and another instance's saved entries are merged before validating/writing.
func _ensure_writable_and_fresh(store: String) -> Dictionary:
	if _damaged_by_store.has(store) and not bool(_damaged_by_store[store].get("transient", false)):
		return {"ok": false, "reason": _damaged_refusal_reason(store)}
	var check := _load_store_from_disk(store)
	if not check["ok"]:
		_mark_damaged(store, str(check["reason"]), bool(check.get("transient", false)), str(check.get("file", _store_filename(store))), str(check.get("path", _store_path(store))))
		return {"ok": false, "reason": _damaged_refusal_reason(store)}
	_clear_damaged(store)
	_stores[store] = check["data"]
	return {"ok": true}


func _load_store_from_disk(store: String) -> Dictionary:
	var path := _store_path(store)
	var tmp_path := path + ".tmp"
	var filename := _store_filename(store)

	if not FileAccess.file_exists(path):
		if FileAccess.file_exists(tmp_path):
			return _recover_from_tmp(store, tmp_path, path)
		return {"ok": true, "exists": false, "data": [] if store in LIST_STORES else {}, "reason": ""}

	return _read_and_validate_file(store, path, filename)


func _recover_from_tmp(store: String, tmp_path: String, target_path: String) -> Dictionary:
	var tmp_filename := _store_filename(store) + ".tmp"
	var check := _read_and_validate_file(store, tmp_path, tmp_filename)
	if not check["ok"]:
		return {
			"ok": false,
			"exists": false,
			"data": null,
			"transient": bool(check.get("transient", false)),
			"file": tmp_filename,
			"path": tmp_path,
			"reason": "missing %s and leftover %s is unusable: %s" % [_store_filename(store), tmp_filename, str(check["reason"])],
		}
	var rename_err: Error = int(_renamer.call(tmp_path, target_path)) if _renamer.is_valid() else DirAccess.rename_absolute(_global_path(tmp_path), _global_path(target_path))
	if rename_err != OK:
		return {
			"ok": false,
			"exists": false,
			"data": null,
			"transient": true,
			"file": tmp_filename,
			"path": tmp_path,
			"reason": "could not recover %s to %s (%s)" % [tmp_filename, _store_filename(store), error_string(rename_err)],
		}
	return {"ok": true, "exists": true, "data": check["data"], "reason": ""}


func _read_and_validate_file(store: String, path: String, filename: String) -> Dictionary:
	var raw := _read_file_bytes(path)
	if not raw["ok"]:
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"transient": true,
			"file": filename,
			"path": path,
			"reason": "unreadable (%s)" % str(raw["reason"]),
		}
	var raw_bytes: PackedByteArray = raw["bytes"]
	if not _is_valid_utf8(raw_bytes):
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"transient": false,
			"file": filename,
			"path": path,
			"reason": "invalid UTF-8 bytes",
		}
	var text := raw_bytes.get_string_from_utf8()

	var parser := JSON.new()
	if parser.parse(text) != OK:
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"transient": false,
			"file": filename,
			"path": path,
			"reason": "invalid JSON at line %d: %s" % [parser.get_error_line(), parser.get_error_message()],
		}
	if not (parser.data is Dictionary):
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"transient": false,
			"file": filename,
			"path": path,
			"reason": "top-level JSON value must be an object",
		}
	var root: Dictionary = parser.data
	var version_val = root.get("version")
	if not _is_whole_number(version_val) or int(version_val) != SCHEMA_VERSION:
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"transient": false,
			"file": filename,
			"path": path,
			"reason": "missing or unsupported schema version",
		}

	if store in LIST_STORES:
		if not root.has("entries") or not (root["entries"] is Array):
			return {
				"ok": false,
				"exists": true,
				"data": null,
				"transient": false,
				"file": filename,
				"path": path,
				"reason": "top-level 'entries' must be an array",
			}
		var entries: Array = root["entries"]
		for i in range(entries.size()):
			var entry = entries[i]
			if not (entry is Dictionary) or typeof(entry.get("id")) != TYPE_STRING or str(entry.get("id")).strip_edges() == "":
				return {
					"ok": false,
					"exists": true,
					"data": null,
					"transient": false,
					"file": filename,
					"path": path,
					"reason": "entry %d must be an object with a non-empty string 'id'" % i,
				}
		return {"ok": true, "exists": true, "data": entries.duplicate(true), "reason": ""}

	if not root.has("items") or not (root["items"] is Dictionary):
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"transient": false,
			"file": filename,
			"path": path,
			"reason": "top-level 'items' must be an object",
		}
	var items: Dictionary = root["items"]
	for k in items:
		if not (items[k] is Dictionary):
			return {
				"ok": false,
				"exists": true,
				"data": null,
				"transient": false,
				"file": filename,
				"path": path,
				"reason": "item '%s' must be an object" % str(k),
			}
	return {"ok": true, "exists": true, "data": items.duplicate(true), "reason": ""}


func _atomic_write_json(store: String, payload: Dictionary) -> Dictionary:
	var dir_err := DirAccess.make_dir_recursive_absolute(_global_path(user_dir))
	if dir_err != OK:
		return {
			"ok": false,
			"reason": "Failed to create coach folder (%s)" % error_string(dir_err),
		}

	var path := _store_path(store)
	var filename := _store_filename(store)
	var content := JSON.stringify(payload, "\t") + "\n"
	var expected_bytes := content.to_utf8_buffer()
	var tmp_path := path + ".tmp"

	var write_err: Error = int(_tmp_writer.call(tmp_path, expected_bytes)) if _tmp_writer.is_valid() else _default_write_tmp(tmp_path, expected_bytes)
	if write_err != OK:
		_remove_tmp(tmp_path)
		return {
			"ok": false,
			"reason": "Failed to write %s (%s)" % [filename, error_string(write_err)],
		}

	var verify := _read_file_bytes(tmp_path)
	if not verify["ok"]:
		_remove_tmp(tmp_path)
		return {
			"ok": false,
			"reason": "Failed to verify temporary file for %s (%s)" % [filename, str(verify["reason"])],
		}
	var actual_bytes: PackedByteArray = verify["bytes"]
	if actual_bytes != expected_bytes:
		_remove_tmp(tmp_path)
		return {
			"ok": false,
			"reason": "Temporary file verification failed for %s (wrote %d of %d bytes)" % [filename, actual_bytes.size(), expected_bytes.size()],
		}

	var valid_tmp := _read_and_validate_file(store, tmp_path, filename + ".tmp")
	if not valid_tmp["ok"]:
		_remove_tmp(tmp_path)
		return {
			"ok": false,
			"reason": "Temporary file validation failed for %s (%s)" % [filename, str(valid_tmp["reason"])],
		}

	var rename_err: Error = _do_rename(tmp_path, path)
	if rename_err != OK:
		if not FileAccess.file_exists(path) and FileAccess.file_exists(tmp_path):
			var recovery_err: Error = _do_rename(tmp_path, path)
			if recovery_err == OK:
				return {"ok": true}
			return {
				"ok": false,
				"reason": "Failed to replace %s (%s); pending write remains in %s.tmp for recovery (%s)" % [filename, error_string(rename_err), filename, error_string(recovery_err)],
			}
		_cleanup_tmp_if_target_exists(tmp_path, path)
		return {
			"ok": false,
			"reason": "Failed to replace %s (%s)" % [filename, error_string(rename_err)],
		}

	return {"ok": true}


func _do_rename(tmp_path: String, target_path: String) -> Error:
	return int(_renamer.call(tmp_path, target_path)) if _renamer.is_valid() else DirAccess.rename_absolute(_global_path(tmp_path), _global_path(target_path))


func _remove_file(path: String) -> Error:
	return int(_remover.call(path)) if _remover.is_valid() else DirAccess.remove_absolute(_global_path(path))


func _remove_tmp(tmp_path: String) -> void:
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(_global_path(tmp_path))


func _default_write_tmp(tmp_path: String, expected_bytes: PackedByteArray) -> Error:
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(expected_bytes)
	file.flush()
	var write_err := file.get_error()
	file.close()
	return write_err


func _read_file_bytes(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "bytes": PackedByteArray(), "reason": error_string(FileAccess.get_open_error())}
	var length := file.get_length()
	var bytes := file.get_buffer(length) if length > 0 else PackedByteArray()
	var read_err := file.get_error()
	file.close()
	if read_err != OK:
		return {"ok": false, "bytes": PackedByteArray(), "reason": error_string(read_err)}
	return {"ok": true, "bytes": bytes, "reason": ""}


# Never remove .tmp when target is missing, so a crashed/failed rename keeps the sole copy for recovery.
func _cleanup_tmp_if_target_exists(tmp_path: String, target_path: String) -> void:
	if FileAccess.file_exists(target_path) and FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(_global_path(tmp_path))


func _mark_damaged(store: String, reason: String, transient: bool, filename: String, path: String) -> void:
	var entry := {
		"store": store,
		"file": filename,
		"path": path,
		"reason": reason,
		"transient": transient,
	}
	if _damaged_by_store.has(store):
		_damaged_by_store[store] = entry
		for i in range(damaged_files.size()):
			if damaged_files[i].get("store", "") == store:
				damaged_files[i] = entry
				return
	_damaged_by_store[store] = entry
	damaged_files.append(entry)


func _clear_damaged(store: String) -> void:
	if not _damaged_by_store.has(store):
		return
	_damaged_by_store.erase(store)
	for i in range(damaged_files.size() - 1, -1, -1):
		if damaged_files[i].get("store", "") == store:
			damaged_files.remove_at(i)


func _damaged_refusal_reason(store: String) -> String:
	var info: Dictionary = _damaged_by_store.get(store, {})
	var filename := str(info.get("file", _store_filename(store)))
	var reason := str(info.get("reason", "unreadable or invalid"))
	return "File '%s' is damaged and was kept untouched so it is not overwritten: %s" % [filename, reason]


func _collect_ids(entries: Array) -> Dictionary:
	var ids := {}
	for entry in entries:
		if entry is Dictionary and entry.has("id"):
			ids[str(entry["id"])] = true
	return ids


func _next_id(store: String, known_ids: Dictionary) -> String:
	var prefix: String = ID_PREFIXES.get(store, store)
	var n := known_ids.size() + 1
	var candidate := "%s_%d" % [prefix, n]
	while known_ids.has(candidate):
		n += 1
		candidate = "%s_%d" % [prefix, n]
	return candidate


func _store_filename(store: String) -> String:
	return store + ".json"


func _store_path(store: String) -> String:
	return user_dir.path_join(_store_filename(store))


static func _global_path(path: String) -> String:
	return ProjectSettings.globalize_path(path)


func _today_iso() -> String:
	return str(_clock.today_iso())


func _now_iso() -> String:
	return str(_clock.now_iso())


func _now_unix() -> int:
	return int(_clock.now_unix())


static func _is_valid_number(value) -> bool:
	var t := typeof(value)
	return t == TYPE_INT or (t == TYPE_FLOAT and is_finite(value))


static func _is_whole_number(value) -> bool:
	var t := typeof(value)
	return t == TYPE_INT or (t == TYPE_FLOAT and is_finite(value) and value == floor(value))


static func _is_valid_utf8(bytes: PackedByteArray) -> bool:
	var n := bytes.size()
	var i := 0
	while i < n:
		var b := bytes[i]
		if b < 0x80:
			i += 1
		elif b >= 0xC2 and b <= 0xDF:
			if i + 1 >= n or (bytes[i + 1] & 0xC0) != 0x80:
				return false
			i += 2
		elif b >= 0xE0 and b <= 0xEF:
			if i + 2 >= n:
				return false
			var b1 := bytes[i + 1]
			var b2 := bytes[i + 2]
			if (b1 & 0xC0) != 0x80 or (b2 & 0xC0) != 0x80:
				return false
			if (b == 0xE0 and b1 < 0xA0) or (b == 0xED and b1 > 0x9F):
				return false
			i += 3
		elif b >= 0xF0 and b <= 0xF4:
			if i + 3 >= n:
				return false
			var b1 := bytes[i + 1]
			var b2 := bytes[i + 2]
			var b3 := bytes[i + 3]
			if (b1 & 0xC0) != 0x80 or (b2 & 0xC0) != 0x80 or (b3 & 0xC0) != 0x80:
				return false
			if (b == 0xF0 and b1 < 0x90) or (b == 0xF4 and b1 > 0x8F):
				return false
			i += 4
		else:
			return false
	return true


# Replace U+000B (vertical tab) with newline because Godot's JSON.stringify emits \v
# which Godot's own JSON.parse rejects. Literal "\v" sequences (like C:\videos) stay intact.
static func _sanitize_strings(value):
	if typeof(value) == TYPE_STRING:
		return str(value).replace(String.chr(11), "\n")
	if value is Array:
		var out: Array = []
		for item in value:
			out.append(_sanitize_strings(item))
		return out
	if value is Dictionary:
		var out := {}
		for k in value:
			out[_sanitize_strings(k)] = _sanitize_strings(value[k])
		return out
	return value


static func _deep_copy_value(value):
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value
