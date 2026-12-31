extends Control

# PROOF OF CONCEPT. Survival between games: the next position on the board, the shop and the start
# of a run. The games themselves use the normal game screen (ui/main.gd).

signal back_requested
signal start_requested(price: int)
signal play_requested

const BoardView = preload("res://ui/board_view.tscn")
const Game = preload("res://core/game.gd")
const Survival = preload("res://core/survival.gd")
const RULES := "Pieces you lose stay lost. Win, and what you captured becomes points to buy them back. A draw lets you through without points. A loss ends the run."

var run
var board
var heading: Label
var details: Label
var message: Label
var points: Label
var shop: HFlowContainer
var play_button: Button
var start_button: Button
var _price_row: HBoxContainer
var _double: Button


func _init() -> void:
	name = "Survival"
	hide()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("#1f1e1c")
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 32)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	margin.add_child(row)
	board = BoardView.instantiate()
	board.custom_minimum_size = Vector2(320, 320)
	board.size_flags_stretch_ratio = 1.6
	board.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(board)
	var content := VBoxContainer.new()
	content.custom_minimum_size.x = 320
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	row.add_child(content)
	heading = _label(content, "ExtraBoldText", 28)
	details = _label(content, "BoldText", 18)
	message = _label(content, "", 15)
	points = _label(content, "SectionLabel", 15)
	shop = HFlowContainer.new()
	shop.add_theme_constant_override("h_separation", 8)
	shop.add_theme_constant_override("v_separation", 8)
	content.add_child(shop)
	var spacer := Control.new()
	spacer.size_flags_vertical = SIZE_EXPAND_FILL
	content.add_child(spacer)
	_price_row = HBoxContainer.new()
	content.add_child(_price_row)
	var price_label := Label.new()
	price_label.text = "Buy-back price"
	price_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_price_row.add_child(price_label)
	var group := ButtonGroup.new()
	for text in ["×1", "×2"]:
		var button := Button.new()
		button.text = text
		button.toggle_mode = true
		button.toggled.connect(func(on: bool): button.theme_type_variation = "PrimaryButton" if on else "Button")
		button.button_group = group
		button.button_pressed = text == "×1"
		button.custom_minimum_size = Vector2(64, 40)
		_price_row.add_child(button)
		_double = button
	start_button = _button(content, "Start a run", "PrimaryButton")
	start_button.pressed.connect(func(): start_requested.emit(2 if _double.button_pressed else 1))
	play_button = _button(content, "Play", "PrimaryButton")
	play_button.pressed.connect(func(): play_requested.emit())
	_button(content, "Back to side games", "Button").pressed.connect(func(): back_requested.emit())


func _label(parent: Node, variation: String, font_size: int) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	label.add_theme_font_size_override("font_size", font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


func _button(parent: Node, text: String, variation: String) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = variation
	button.custom_minimum_size.y = 44
	parent.add_child(button)
	return button


func present(state, preferences, text := "") -> void:
	run = state
	if board.board_theme != preferences.get_value("board_theme"):
		board.set_board_theme(preferences.get_value("board_theme"))
	if board.piece_theme != preferences.get_value("piece_theme"):
		board.set_piece_theme(preferences.get_value("piece_theme"))
	message.text = text
	_refresh()
	show()


func _refresh() -> void:
	for child in shop.get_children():
		shop.remove_child(child)
		child.queue_free()
	_price_row.visible = not run.active
	start_button.visible = not run.active
	play_button.visible = run.active
	points.visible = run.active
	message.visible = message.text != ""
	if not run.active:
		board.game = Game.new()
		board.flipped = false
		board.queue_redraw()
		heading.text = "Survival"
		details.text = "Best run: %d survived" % run.best if run.best else ""
		details.visible = run.best > 0
		if message.text == "":
			message.text = RULES
			message.show()
		return
	var game = Game.new(run.start_fen())
	for move in run.moves:
		game.play(move)
	board.game = game
	board.flipped = run.colour() == "b"
	board.queue_redraw()
	var opponent: Dictionary = run.opponent()
	heading.text = "Game %d" % (run.passed + 1)
	details.show()
	details.text = "%s%s\nYou play %s" % [opponent.name, opponent.odds, "White" if run.colour() == "w" else "Black"]
	play_button.text = "Play" if run.moves.is_empty() else "Resume the game"
	points.text = "%d POINTS  ·  %s" % [run.points, "BUY BACK" if run.lost else "YOUR ARMY IS COMPLETE"]
	var ids: Array = run.lost.duplicate()
	ids.sort_custom(func(a, b): return run.cost(a) > run.cost(b) or (run.cost(a) == run.cost(b) and a < b))
	for id in ids:
		var button := Button.new()
		button.icon = board._textures[Survival.letter(id, run.colour())]
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 32)
		button.text = str(run.cost(id))
		button.tooltip_text = "Buy back the %s-file %s" % ["abcdefgh"[id % 8],
				{"p": "pawn", "n": "knight", "b": "bishop", "r": "rook", "q": "queen"}[Survival.kind(id)]]
		button.custom_minimum_size = Vector2(76, 48)
		button.disabled = not run.can_buy(id)
		button.pressed.connect(func():
			run.buy(id)
			_refresh())
		shop.add_child(button)
