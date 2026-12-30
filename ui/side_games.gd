extends Control

# PROOF OF CONCEPT. The hub of side games, one card each.

signal back_requested
signal survival_requested

var _status: Label


func _init() -> void:
	name = "SideGames"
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
		margin.add_theme_constant_override("margin_" + edge, 40)
	add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 24)
	margin.add_child(content)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	content.add_child(header)
	var back := Button.new()
	back.text = "‹"
	back.tooltip_text = "Back to Home"
	back.custom_minimum_size = Vector2(44, 44)
	back.pressed.connect(func(): back_requested.emit())
	header.add_child(back)
	var title := Label.new()
	title.text = "Side games"
	title.theme_type_variation = "ExtraBoldText"
	title.add_theme_font_size_override("font_size", 30)
	header.add_child(title)

	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	content.add_child(card)
	var padding := MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		padding.add_theme_constant_override("margin_" + edge, 12)
	card.add_child(padding)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	padding.add_child(row)
	var labels := VBoxContainer.new()
	labels.size_flags_horizontal = SIZE_EXPAND_FILL
	labels.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(labels)
	var survival := Label.new()
	survival.text = "Survival"
	survival.theme_type_variation = "ExtraBoldText"
	survival.add_theme_font_size_override("font_size", 22)
	labels.add_child(survival)
	var description := Label.new()
	description.text = "Opponents get stronger and the pieces you lose stay lost. How far can you go?"
	description.theme_type_variation = "MutedText"
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	labels.add_child(description)
	_status = Label.new()
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_status)
	var play := Button.new()
	play.text = "Open"
	play.theme_type_variation = "PrimaryButton"
	play.custom_minimum_size = Vector2(120, 44)
	play.size_flags_vertical = SIZE_SHRINK_CENTER
	play.pressed.connect(func(): survival_requested.emit())
	row.add_child(play)


func present(run) -> void:
	_status.text = "On game %d" % (run.passed + 1) if run.active else ("Best: %d" % run.best if run.best else "")
	show()
