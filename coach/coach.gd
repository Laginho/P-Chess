extends Node

# Owns the coach's dispatcher, engine, network, clock, and user folder (COACH-004).
# This is the single place where real coach tools are registered.

const Dispatcher = preload("res://coach/dispatcher.gd")
const LineChecker = preload("res://coach/line_checker.gd")
const Records = preload("res://coach/records.gd")
const Server = preload("res://coach/server.gd")
const UCI = preload("res://engine/uci.gd")

const DEFAULT_USER_DIR := "user://coach"
const DEFAULT_ENGINE_PATH := "engine/stockfish/stockfish.exe"
const DEFAULT_ENGINE_NAME := "Stockfish"


class SystemClock extends RefCounted:
	func now_msec() -> int:
		return Time.get_ticks_msec()

	func now_unix() -> int:
		return int(Time.get_unix_time_from_system())

	func today_iso() -> String:
		return Time.get_date_string_from_system(false)

	func now_iso() -> String:
		return Time.get_datetime_string_from_system(true, false) + "Z"


var user_dir: String = DEFAULT_USER_DIR
var engine
var network
var clock
var records
var dispatcher
var server = null
var game_running: bool = false
var line_checker

var _owns_engine: bool = false


func _init(deps: Dictionary = {}) -> void:
	user_dir = str(deps.get("user_dir", DEFAULT_USER_DIR))
	if deps.has("engine") and deps["engine"] != null:
		engine = deps["engine"]
		_owns_engine = false
	else:
		engine = UCI.new(DEFAULT_ENGINE_PATH, DEFAULT_ENGINE_NAME)
		_owns_engine = true
	network = deps.get("network", null)
	if deps.has("clock") and deps["clock"] != null:
		clock = deps["clock"]
	else:
		clock = SystemClock.new()
	var record_writer: Callable = deps["record_writer"] if deps.has("record_writer") and deps["record_writer"] is Callable else Callable()
	var record_renamer: Callable = deps["record_renamer"] if deps.has("record_renamer") and deps["record_renamer"] is Callable else Callable()
	records = Records.new(user_dir, clock, record_writer, record_renamer)

	dispatcher = Dispatcher.new(clock)
	var self_ref: WeakRef = weakref(self)
	line_checker = LineChecker.new(engine, func() -> bool:
		var live = self_ref.get_ref()
		return bool(live.game_running) if live != null else false
	)
	if deps.has("raised_wait_limit"):
		dispatcher.raised_wait_limit = bool(deps["raised_wait_limit"])
	if deps.has("default_wait_ms"):
		dispatcher.default_wait_ms = int(deps["default_wait_ms"])
	if deps.has("default_list_limit"):
		dispatcher.default_list_limit = int(deps["default_list_limit"])
	_register_tools()


func _ready() -> void:
	if _owns_engine and is_instance_valid(engine) and engine is Node and engine.get_parent() == null:
		add_child(engine)


func _process(_delta: float) -> void:
	poll()


func _exit_tree() -> void:
	stop_server()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if server != null:
			server.stop()
			server = null
		if line_checker != null:
			line_checker.cancel()
		if dispatcher != null:
			dispatcher.cancel_all()
		if _owns_engine and is_instance_valid(engine) and engine is Node and engine.get_parent() == null:
			engine.free()


func set_game_running(running: bool) -> void:
	game_running = running


func start_server(port: int = Server.DEFAULT_PORT) -> int:
	if server == null:
		server = Server.new(dispatcher, user_dir, clock)
	return server.start(port)


func stop_server() -> void:
	if server != null:
		server.stop()


func server_status() -> String:
	return server.status() if server != null else "not connected"


func poll() -> void:
	if line_checker != null:
		line_checker.poll()
	if server != null:
		server.poll()
	else:
		dispatcher.poll()


func dispatch(raw_json: String, on_done: Callable = Callable()):
	return dispatcher.dispatch(raw_json, on_done)


# Single place where real coach tools are registered by later tickets.
func _register_tools() -> void:
	dispatcher.register_tool({
		"name": "save_record",
		"description": "Save 1 to 20 student record items in one call. Valid items save even when other items in the batch are refused with their index and reason. Unknown fields and wrong optional field types are refused. Kinds and fields: profile (required: key, value; optional: id, replaces, source, note); decision (required: choice; optional: id, replaces, reasons [string array], certainty [string|number], what_would_change, review_date, cause_type, notes); judgement (required: answer_id referencing an existing answer, plus non-empty verdict or assessment; optional: id, replaces, notes, explanation_right [bool]); task (required: what, when, minutes [>0], done [bool], verified_by [non-empty when done=true]; optional: id, replaces, why, note).",
		"inputSchema": {
			"type": "object",
			"required": ["items"],
			"additionalProperties": false,
			"properties": {
				"items": {
					"type": "array",
					"minItems": 1,
					"maxItems": 20,
				},
			},
		},
		"list_limits": {
			"damaged_files": -1,
		},
		"handler": func(args, ctx):
			var res: Dictionary = records.save_batch(args["items"])
			if not res["ok"]:
				ctx.refuse(str(res["reason"]), {
					"saved": res["saved"],
					"refused": res["refused"],
					"damaged_files": res["damaged_files"],
				})
				return
			ctx.succeed({
				"saved": res["saved"],
				"refused": res["refused"],
				"damaged_files": res["damaged_files"],
				"next_step": res["next_step"],
			}),
	})
	if line_checker != null:
		dispatcher.register_tool(line_checker.tool_spec())
