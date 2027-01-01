extends Node

# Owns the coach's dispatcher, engine, network, clock, and user folder (COACH-004).
# This is the single place where real coach tools are registered.

const Dispatcher = preload("res://coach/dispatcher.gd")
const LineChecker = preload("res://coach/line_checker.gd")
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
var dispatcher
var game_running: bool = false
var line_checker

var _owns_engine: bool = false


func set_game_running(running: bool) -> void:
	game_running = running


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


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if line_checker != null:
			line_checker.cancel()
		if dispatcher != null:
			dispatcher.cancel_all()
		if _owns_engine and is_instance_valid(engine) and engine is Node and engine.get_parent() == null:
			engine.free()


func poll() -> void:
	if line_checker != null:
		line_checker.poll()
	dispatcher.poll()


func dispatch(raw_json: String, on_done: Callable = Callable()):
	return dispatcher.dispatch(raw_json, on_done)


# Single place where real coach tools are registered by later tickets.
func _register_tools() -> void:
	if line_checker != null:
		dispatcher.register_tool(line_checker.tool_spec())
