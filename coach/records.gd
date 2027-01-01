extends RefCounted

# Persistent student records stored as separate JSON files under user_dir (COACH-006).
# Never calls Time directly, never calls push_error on expected corruption or write
# failures, and never touches any path outside user_dir.

const SCHEMA_VERSION := 1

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

var user_dir: String = "user://coach"
var damaged_files: Array = []

var _clock
var _writer: Callable = Callable()
var _stores: Dictionary = {}
var _damaged_by_store: Dictionary = {}


func _init(dir: String = "user://coach", clock = null, writer: Callable = Callable()) -> void:
	user_dir = dir
	_clock = clock
	_writer = writer
	reload()


func set_writer(writer: Callable) -> void:
	_writer = writer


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
			_mark_damaged(store, str(loaded["reason"]))
		elif loaded["exists"]:
			_stores[store] = loaded["data"]


func is_damaged(store: String) -> bool:
	return _damaged_by_store.has(store)


func damaged_summary() -> Array:
	return damaged_files.duplicate(true)


func get_profile() -> Array:
	return _stores["profile"].duplicate(true)


func get_decisions() -> Array:
	return _stores["decisions"].duplicate(true)


func get_answers() -> Array:
	return _stores["answers"].duplicate(true)


func get_judgements() -> Array:
	return _stores["judgements"].duplicate(true)


func get_tasks() -> Array:
	return _stores["tasks"].duplicate(true)


func get_lessons() -> Dictionary:
	return _stores["lessons"].duplicate(true)


func get_lesson(lesson_id: String) -> Dictionary:
	var lessons: Dictionary = _stores["lessons"]
	return lessons[lesson_id].duplicate(true) if lessons.has(lesson_id) else {}


func get_map_items() -> Dictionary:
	return _stores["map_items"].duplicate(true)


func get_map_item(item_id: String) -> Dictionary:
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
	var saved: Array = []
	var refused: Array = []
	var staged_by_store: Dictionary = {}
	var staged_ids_by_store: Dictionary = {}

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
		if _damaged_by_store.has(store):
			refused.append({
				"index": i,
				"kind": kind,
				"reason": _damaged_refusal_reason(store),
			})
			continue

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

		var entry: Dictionary = check["entry"]
		known_ids[entry["id"]] = true
		staged_by_store[store].append({"index": i, "kind": kind, "entry": entry})

	for store in staged_by_store:
		var staged: Array = staged_by_store[store]
		if staged.is_empty():
			continue
		var writable := _ensure_writable(store)
		if not writable["ok"]:
			for s in staged:
				refused.append({
					"index": s["index"],
					"kind": s["kind"],
					"reason": str(writable["reason"]),
				})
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
	if _damaged_by_store.has(store):
		return {"ok": false, "reason": _damaged_refusal_reason(store)}
	var writable := _ensure_writable(store)
	if not writable["ok"]:
		return writable

	var known_ids := _collect_ids(_stores[store])
	var check := _validate_answer(item, known_ids)
	if not check["ok"]:
		return check

	var candidate: Array = _stores[store].duplicate(true)
	candidate.append(check["entry"])
	var write_res := _atomic_write_json(store, {"version": SCHEMA_VERSION, "entries": candidate})
	if not write_res["ok"]:
		return write_res

	_stores[store] = candidate
	return {"ok": true, "entry": check["entry"].duplicate(true)}


func save_lesson(lesson_id: String, lesson_data: Dictionary) -> Dictionary:
	return _save_map_entry("lessons", lesson_id, lesson_data)


func save_map_item(item_id: String, state_data: Dictionary) -> Dictionary:
	return _save_map_entry("map_items", item_id, state_data)


# Removes only the coach's record files (and .tmp leftovers) strictly inside user_dir.
func delete_all() -> Dictionary:
	var errors: Array[String] = []
	for store in ALL_STORES:
		for path in [_store_path(store), _store_path(store) + ".tmp"]:
			if FileAccess.file_exists(path):
				var err := DirAccess.remove_absolute(_global_path(path))
				if err != OK:
					errors.append("%s (%s)" % [_store_filename(store), error_string(err)])
	if not errors.is_empty():
		return {"ok": false, "reason": "Could not delete record file(s): " + ", ".join(errors)}
	damaged_files = []
	_damaged_by_store = {}
	for store in LIST_STORES:
		_stores[store] = []
	for store in MAP_STORES:
		_stores[store] = {}
	return {"ok": true}


func _save_map_entry(store: String, key: String, data: Dictionary) -> Dictionary:
	if key.strip_edges() == "":
		return {"ok": false, "reason": "id must be a non-empty string"}
	if _damaged_by_store.has(store):
		return {"ok": false, "reason": _damaged_refusal_reason(store)}
	var writable := _ensure_writable(store)
	if not writable["ok"]:
		return writable

	var candidate: Dictionary = _stores[store].duplicate(true)
	var entry: Dictionary = data.duplicate(true)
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


func _validate_record(kind: String, store: String, item: Dictionary, known_ids: Dictionary) -> Dictionary:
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

	var entry := {
		"key": str(key_val).strip_edges(),
		"value": _deep_copy_value(item["value"]),
	}
	if item.has("source") and item["source"] != null:
		entry["source"] = str(item["source"])
	if item.has("note") and item["note"] != null:
		entry["note"] = str(item["note"])
	_stamp(entry, common["id"], common["replaces"])
	return {"ok": true, "entry": entry}


func _validate_decision(item: Dictionary, known_ids: Dictionary) -> Dictionary:
	var common := _validate_common_id_and_replaces("decisions", item, known_ids)
	if not common["ok"]:
		return common
	var choice_val = item.get("choice")
	if typeof(choice_val) != TYPE_STRING or str(choice_val).strip_edges() == "":
		return {"ok": false, "reason": "decision requires a non-empty string 'choice'"}

	var entry := {
		"choice": str(choice_val).strip_edges(),
		"reasons": _deep_copy_value(item["reasons"]) if item.has("reasons") and item["reasons"] != null else [],
		"certainty": _deep_copy_value(item["certainty"]) if item.has("certainty") and item["certainty"] != null else "",
		"what_would_change": str(item["what_would_change"]) if item.has("what_would_change") and item["what_would_change"] != null else "",
		"review_date": str(item["review_date"]) if item.has("review_date") and item["review_date"] != null else "",
	}
	if item.has("cause_type") and item["cause_type"] != null:
		entry["cause_type"] = str(item["cause_type"])
	if item.has("notes") and item["notes"] != null:
		entry["notes"] = str(item["notes"])
	_stamp(entry, common["id"], common["replaces"])
	return {"ok": true, "entry": entry}


func _validate_answer(item: Dictionary, known_ids: Dictionary) -> Dictionary:
	var common := _validate_common_id_and_replaces("answers", item, known_ids)
	if not common["ok"]:
		return common
	if not item.has("line") or not (item["line"] is Array):
		return {"ok": false, "reason": "answer requires an array 'line'"}
	if not item.has("sentence") or typeof(item["sentence"]) != TYPE_STRING:
		return {"ok": false, "reason": "answer requires a string 'sentence'"}

	var time_val = 0
	if item.has("time_ms") and item["time_ms"] != null:
		if not _is_valid_number(item["time_ms"]) or float(item["time_ms"]) < 0.0:
			return {"ok": false, "reason": "answer 'time_ms' must be a non-negative number"}
		time_val = item["time_ms"]
	elif item.has("time") and item["time"] != null:
		if not _is_valid_number(item["time"]) or float(item["time"]) < 0.0:
			return {"ok": false, "reason": "answer 'time' must be a non-negative number"}
		time_val = item["time"]

	var engine_facts: Dictionary = {}
	if item.has("engine_facts") and item["engine_facts"] != null:
		if not (item["engine_facts"] is Dictionary):
			return {"ok": false, "reason": "answer 'engine_facts' must be an object"}
		engine_facts = item["engine_facts"].duplicate(true)

	var entry := {
		"lesson_id": str(item.get("lesson_id", "")) if item.get("lesson_id") != null else "",
		"step_id": str(item.get("step_id", "")) if item.get("step_id") != null else "",
		"position_id": str(item.get("position_id", "")) if item.get("position_id") != null else "",
		"fen": str(item.get("fen", "")) if item.get("fen") != null else "",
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

	var verdict_str := ""
	if item.has("verdict") and item["verdict"] != null:
		if typeof(item["verdict"]) != TYPE_STRING:
			return {"ok": false, "reason": "judgement 'verdict' must be a string"}
		verdict_str = str(item["verdict"]).strip_edges()
	var assessment_str := ""
	if item.has("assessment") and item["assessment"] != null:
		if typeof(item["assessment"]) != TYPE_STRING:
			return {"ok": false, "reason": "judgement 'assessment' must be a string"}
		assessment_str = str(item["assessment"]).strip_edges()
	if verdict_str == "" and assessment_str == "":
		return {"ok": false, "reason": "judgement requires a non-empty 'verdict' or 'assessment'"}

	var entry := {
		"answer_id": answer_id,
		"verdict": verdict_str,
		"assessment": assessment_str,
		"notes": str(item["notes"]) if item.has("notes") and item["notes"] != null else "",
	}
	if item.has("explanation_right") and typeof(item["explanation_right"]) == TYPE_BOOL:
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

	var entry := {
		"what": str(what_val).strip_edges(),
		"when": str(when_val).strip_edges(),
		"minutes": item["minutes"],
		"done": done_flag,
		"verified_by": verified_by,
	}
	if item.has("why") and item["why"] != null:
		entry["why"] = str(item["why"])
	if item.has("note") and item["note"] != null:
		entry["note"] = str(item["note"])
	_stamp(entry, common["id"], common["replaces"])
	return {"ok": true, "entry": entry}


func _ensure_writable(store: String) -> Dictionary:
	if _damaged_by_store.has(store):
		return {"ok": false, "reason": _damaged_refusal_reason(store)}
	var path := _store_path(store)
	if FileAccess.file_exists(path):
		var check := _load_store_from_disk(store)
		if not check["ok"]:
			_mark_damaged(store, str(check["reason"]))
			return {"ok": false, "reason": _damaged_refusal_reason(store)}
	return {"ok": true}


func _load_store_from_disk(store: String) -> Dictionary:
	var path := _store_path(store)
	if not FileAccess.file_exists(path):
		return {"ok": true, "exists": false, "data": [] if store in LIST_STORES else {}, "reason": ""}

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"reason": "unreadable (%s)" % error_string(FileAccess.get_open_error()),
		}
	var text := file.get_as_text()
	file.close()

	var parser := JSON.new()
	if parser.parse(text) != OK:
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"reason": "invalid JSON at line %d: %s" % [parser.get_error_line(), parser.get_error_message()],
		}
	if not (parser.data is Dictionary):
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"reason": "top-level JSON value must be an object",
		}
	var root: Dictionary = parser.data
	var version_val = root.get("version")
	if not _is_whole_number(version_val) or int(version_val) != SCHEMA_VERSION:
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"reason": "missing or unsupported schema version",
		}

	if store in LIST_STORES:
		if not root.has("entries") or not (root["entries"] is Array):
			return {
				"ok": false,
				"exists": true,
				"data": null,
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
					"reason": "entry %d must be an object with a non-empty string 'id'" % i,
				}
		return {"ok": true, "exists": true, "data": entries.duplicate(true), "reason": ""}

	if not root.has("items") or not (root["items"] is Dictionary):
		return {
			"ok": false,
			"exists": true,
			"data": null,
			"reason": "top-level 'items' must be an object",
		}
	var items: Dictionary = root["items"]
	for k in items:
		if not (items[k] is Dictionary):
			return {
				"ok": false,
				"exists": true,
				"data": null,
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

	if _writer.is_valid():
		var hook_err := int(_writer.call(path, content))
		if hook_err != OK:
			return {
				"ok": false,
				"reason": "Failed to write %s (%s)" % [filename, error_string(hook_err)],
			}

	var tmp_path := path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return {
			"ok": false,
			"reason": "Failed to write %s (%s)" % [filename, error_string(FileAccess.get_open_error())],
		}
	file.store_string(content)
	file.flush()
	var write_err := file.get_error()
	file.close()
	if write_err != OK:
		_remove_tmp_quietly(tmp_path)
		return {
			"ok": false,
			"reason": "Failed to write %s (%s)" % [filename, error_string(write_err)],
		}

	var rename_err := DirAccess.rename_absolute(_global_path(tmp_path), _global_path(path))
	if rename_err != OK:
		_remove_tmp_quietly(tmp_path)
		return {
			"ok": false,
			"reason": "Failed to replace %s (%s)" % [filename, error_string(rename_err)],
		}

	return {"ok": true}


func _remove_tmp_quietly(tmp_path: String) -> void:
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(_global_path(tmp_path))


func _mark_damaged(store: String, reason: String) -> void:
	if _damaged_by_store.has(store):
		return
	var entry := {
		"store": store,
		"file": _store_filename(store),
		"path": _store_path(store),
		"reason": reason,
	}
	_damaged_by_store[store] = entry
	damaged_files.append(entry)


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


static func _deep_copy_value(value):
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value
