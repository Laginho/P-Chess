extends "res://tests/run.gd".Test

# The board's pixel <-> square mapping, both orientations, at two board sizes (UI-001).
# Points are measured from the board's top-left corner; `flipped` puts black at the bottom.

const BoardView = preload("res://ui/board_view.gd")


func test_entry_moves_use_a_virtual_position_and_accumulate_marks():
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new()
	Engine.get_main_loop().root.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(800, 800)
	assert_true(board.has_method("start_entry"), "board supports line entry")
	if board.has_method("start_entry"):
		board.start_entry(2)
		for square in ["e2", "e4", "e7", "e5", "e4", "e5", "g1", "f3"]:
			var at: Vector2 = BoardView.square_position(square, 800, false) + Vector2(50, 50)
			board._gui_input(_mouse(true, at))
			board._gui_input(_mouse(false, at))
		assert_eq(board.entry_moves, PackedStringArray(["e2e4", "e7e5", "g1f3"]))
		assert_eq(board.game.board.to_fen(), preload("res://core/game.gd").START)
		assert_eq(board.entry_mark_count("e2"), 1)
		assert_eq(board.entry_mark_count("e5"), 1, "illegal move adds no mark")
		board.undo_entry()
		board.undo_entry()
		for square in ["d7", "d5", "e4", "d5"]:
			var at: Vector2 = BoardView.square_position(square, 800, false) + Vector2(50, 50)
			board._gui_input(_mouse(true, at))
			board._gui_input(_mouse(false, at))
		assert_eq(board.entry_mark_count("d5"), 2, "a reused square accumulates marks")
	board.free()


func test_entry_promotion_picker_and_auto_queen_keep_displayed_position():
	for auto in ["off", "on"]:
		var board = preload("res://ui/board_view.tscn").instantiate()
		board.game = preload("res://core/game.gd").new("4k3/P7/8/8/8/8/8/4K3 w - - 0 1")
		board.auto_queen = auto
		Engine.get_main_loop().root.add_child(board)
		board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		board.size = Vector2(800, 800)
		board.start_entry(1)
		board._gui_input(_mouse(true, Vector2(50, 150)))
		board._gui_input(_mouse(false, Vector2(50, 50)))
		var picker = board.get_node("PromotionPicker")
		assert_eq(picker.visible, auto == "off")
		if auto == "off":
			picker.get_child(3).pressed.emit()
		assert_eq(board.entry_moves, PackedStringArray(["a7a8n" if auto == "off" else "a7a8q"]))
		assert_eq(board.game.board.piece_at("a7"), "P")
		assert_eq(board.game.board.piece_at("a8"), "")
		board.clear_entry()
		assert_eq(board.entry_moves.size(), 0)
		assert_eq(board.entry_mark_count("a7"), 0)
		board.free()


func test_entry_drag_can_start_with_black_and_accepts_white_reply():
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new("4k3/3p4/8/8/8/8/4P3/4K3 b - - 0 1")
	Engine.get_main_loop().root.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(800, 800)
	board.start_entry(2)
	for move in [["d7", "d5"], ["e2", "e4"]]:
		var from: Vector2 = BoardView.square_position(move[0], 800, false) + Vector2(50, 50)
		var to: Vector2 = BoardView.square_position(move[1], 800, false) + Vector2(50, 50)
		board._gui_input(_mouse(true, from))
		board._gui_input(_mouse(false, to))
	assert_eq(board.entry_moves, PackedStringArray(["d7d5", "e2e4"]))
	assert_eq(board.entry_san, PackedStringArray(["d5", "e4"]))
	board.free()


func test_lucena_line_can_be_entered_undone_and_cleared():
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new("1K1k4/1P6/8/8/8/8/r7/2R5 w - - 0 1")
	Engine.get_main_loop().root.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(800, 800)
	board.start_entry(3)
	for move in ["c1d1", "d8e7", "d1d4", "a2a1", "b8c7"]:
		for square in [move.substr(0, 2), move.substr(2, 2)]:
			var at: Vector2 = BoardView.square_position(square, 800, false) + Vector2(50, 50)
			board._gui_input(_mouse(true, at))
			board._gui_input(_mouse(false, at))
	assert_eq(board.entry_san, PackedStringArray(["Rd1+", "Ke7", "Rd4", "Ra1", "Kc7"]))
	assert_eq(board.entry_mark_count("d1"), 2)
	board.undo_entry()
	board.undo_entry()
	assert_eq(board.entry_moves.size(), 3)
	assert_eq(board.entry_mark_count("a1"), 0)
	board.clear_entry()
	assert_eq(board.entry_moves.size(), 0)
	assert_eq(board.entry_mark_count("d1"), 0)
	board.free()


func test_reused_entry_square_is_visibly_darker():
	if DisplayServer.get_name() == "headless":
		print("SKIP entry mark pixels: graphical display required")
		return
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new()
	Engine.get_main_loop().root.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(400, 400)
	board.start_entry(2)
	board._commit("e2e4", false)
	board._commit("d7d5", false)
	await Engine.get_main_loop().process_frame
	await RenderingServer.frame_post_draw
	var once = board.get_viewport().get_texture().get_image().get_pixel(155, 155)
	board._commit("e4d5", false)
	await Engine.get_main_loop().process_frame
	await RenderingServer.frame_post_draw
	var twice = board.get_viewport().get_texture().get_image().get_pixel(155, 155)
	assert_true(twice.g < once.g, "a second mark deepens the red tint")
	board.free()


func test_board_size_clamps_and_fit_follows_layout():
	var main = preload("res://ui/main.tscn").instantiate()
	var path := "user://test_ui015_size_%d.cfg" % Time.get_ticks_usec()
	main.preferences = preload("res://core/settings.gd").new(path)
	# Isolated history root, so Main's analysis queue file stays out of the player's (nothing is saved).
	main.history = preload("res://core/history.gd").new(path.get_basename())
	main.preferences.set_value("board_size", 0)
	Engine.get_main_loop().root.add_child(main)
	var layout = main.get_node("Layout")
	layout.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	layout.size = Vector2(1000, 700)
	main._fit_board()
	assert_eq(main.board_view.custom_minimum_size.x, 700)
	main.preferences.set_value("board_size", 1)
	assert_eq(main.board_view.custom_minimum_size.x, 320)
	main.preferences.set_value("board_size", 900)
	assert_eq(main.board_view.custom_minimum_size.x, 700)
	main.preferences.set_value("board_size", 0)
	layout.size = Vector2(900, 500)
	main._fit_board()
	assert_eq(main.board_view.custom_minimum_size.x, 500)
	main.free()
	DirAccess.remove_absolute(path)


func test_grip_drag_saves_size_and_double_click_restores_fit():
	var main = preload("res://ui/main.tscn").instantiate()
	var path := "user://test_ui015_grip_%d.cfg" % Time.get_ticks_usec()
	DirAccess.remove_absolute(path)
	main.preferences = preload("res://core/settings.gd").new(path)
	# Isolated history root, so Main's analysis queue file stays out of the player's (nothing is saved).
	main.history = preload("res://core/history.gd").new(path.get_basename())
	Engine.get_main_loop().root.add_child(main)
	var grip = main.get_node("Layout/BoardView/ResizeGrip")
	var board: Control = main.board_view
	var corner := (board.size + Vector2.ONE * minf(board.size.x, board.size.y)) / 2.0
	# The icon (drawn from 5,5) sits off the board on the dark background, where it stays readable.
	assert_true(grip.position.x + 5 >= corner.x and grip.position.y + 5 >= corner.y, "grip icon is outside the board square")
	var press := _mouse(true, Vector2(10, 10))
	grip._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(-100, -100)
	grip._gui_input(motion)
	var saved: int = main.preferences.get_value("board_size")
	assert_true(saved > 0, "drag selects a fixed size")
	assert_eq(preload("res://core/settings.gd").new(path).get_value("board_size"), saved)
	grip._gui_input(_mouse(false, Vector2(10, 10)))
	press.double_click = true
	grip._gui_input(press)
	assert_eq(main.preferences.get_value("board_size"), 0, "double-click resets fit")
	assert_eq(preload("res://core/settings.gd").new(path).get_value("board_size"), 0)
	main.free()
	DirAccess.remove_absolute(path)


# Keyboard users set the size through Settings; the row follows the grip.
func test_settings_row_sets_board_size_and_follows_the_grip():
	var main = preload("res://ui/main.tscn").instantiate()
	var path := "user://test_ui015_row_%d.cfg" % Time.get_ticks_usec()
	DirAccess.remove_absolute(path)
	main.preferences = preload("res://core/settings.gd").new(path)
	# Isolated history root, so Main's analysis queue file stays out of the player's (nothing is saved).
	main.history = preload("res://core/history.gd").new(path.get_basename())
	Engine.get_main_loop().root.add_child(main)
	var form = main.settings_screen.get_node("Panel/Center/Box/Form")
	var spin: SpinBox
	for i in form.get_child_count():
		if form.get_child(i) is Label and form.get_child(i).text == "Board size (px, 0 = fit)":
			spin = form.get_child(i + 1)
	assert_true(spin != null, "Settings has a board size row")
	if spin != null:
		assert_true(spin.get_line_edit().focus_mode != Control.FOCUS_NONE, "the row takes keyboard focus")
		spin.value = 400
		assert_eq(main.preferences.get_value("board_size"), 400)
		main._resize_board(0)
		assert_eq(spin.value, 0.0, "the row follows a grip reset")
	var box: Control = main.settings_screen.get_node("Panel/Center/Box")
	assert_true(box.get_combined_minimum_size().y <= 600, "the form fits the 800x600 minimum window")
	main.free()
	DirAccess.remove_absolute(path)


func test_point_to_square_with_white_at_the_bottom():
	assert_eq(BoardView.square_at(Vector2(0, 0), 800, false), "a8")
	assert_eq(BoardView.square_at(Vector2(799, 799), 800, false), "h1")
	assert_eq(BoardView.square_at(Vector2(350, 450), 800, false), "d4")
	assert_eq(BoardView.square_at(Vector2(130, 70), 480, false), "c7")
	assert_eq(BoardView.square_at(Vector2(479.5, 0), 480, false), "h8")


func test_point_to_square_with_black_at_the_bottom():
	assert_eq(BoardView.square_at(Vector2(0, 0), 800, true), "h1")
	assert_eq(BoardView.square_at(Vector2(799, 799), 800, true), "a8")
	assert_eq(BoardView.square_at(Vector2(350, 450), 800, true), "e5")
	assert_eq(BoardView.square_at(Vector2(130, 70), 480, true), "f2")


func test_points_off_the_board_name_no_square():
	for flipped in [false, true]:
		assert_eq(BoardView.square_at(Vector2(800, 10), 800, flipped), "", "right edge")
		assert_eq(BoardView.square_at(Vector2(10, 800), 800, flipped), "", "bottom edge")
		assert_eq(BoardView.square_at(Vector2(-1, 10), 800, flipped), "", "left of the board")
		assert_eq(BoardView.square_at(Vector2(10, -0.5), 800, flipped), "", "above the board")


func test_square_to_top_left_corner():
	assert_eq(BoardView.square_position("a1", 800, false), Vector2(0, 700))
	assert_eq(BoardView.square_position("h8", 800, false), Vector2(700, 0))
	assert_eq(BoardView.square_position("e2", 480, false), Vector2(240, 360))
	assert_eq(BoardView.square_position("a1", 800, true), Vector2(700, 0))
	assert_eq(BoardView.square_position("h8", 800, true), Vector2(0, 700))
	assert_eq(BoardView.square_position("e2", 480, true), Vector2(180, 60))


func _mouse(pressed: bool, at: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	return event


# CLOCK-001: a flag is the first way a game ends while a piece is held.
func test_a_piece_held_when_the_game_ends_snaps_back_without_a_move():
	var board = BoardView.new()
	board.size = Vector2(800, 800)
	board.game = preload("res://core/game.gd").new()
	var emitted := []
	board.move_played.connect(func(san): emitted.append(san))
	board.sound_requested.connect(func(event): emitted.append(event))
	board._gui_input(_mouse(true, Vector2(450, 650)))
	board.game.flag("w")
	board._gui_input(_mouse(false, Vector2(450, 450)))
	assert_eq(emitted, [], "no move, no sound")
	assert_eq(board.game.moves, PackedStringArray())
	assert_eq(board._drag_from, "", "the piece is no longer held")
	board.free()


func test_every_square_centre_maps_back_to_its_square():
	for side in [800.0, 480.0]:
		for flipped in [false, true]:
			for i in 64:
				var square: String = "abcdefgh"[i % 8] + str(i / 8 + 1)
				var centre: Vector2 = BoardView.square_position(square, side, flipped) + Vector2.ONE * side / 16
				assert_eq(BoardView.square_at(centre, side, flipped), square, "%s %d %s" % [square, side, flipped])


# CLEAN-002: an open promotion picker follows the board through a flip and a resize.
func _open_promotion_picker(premove: bool):
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new("4k3/P7/8/8/8/8/7P/4K3 %s - - 0 1" % ("b" if premove else "w"))
	if premove:
		board.human_side = "w"
	board.slide_seconds = 0
	Engine.get_main_loop().root.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(800, 800)
	board._gui_input(_mouse(true, Vector2(50, 150)))
	board._gui_input(_mouse(false, Vector2(50, 50)))
	return board


# Expected button rectangles: queen on `at` (the promotion square), the rest one cell apart.
func _assert_picker_buttons(board, at: Vector2, cell: float, down: bool, when: String) -> void:
	var picker = board.get_node("PromotionPicker")
	assert_true(picker.visible, when)
	for i in 4:
		var expected := Rect2(at + Vector2(0, i * cell * (1 if down else -1)), Vector2.ONE * cell)
		assert_eq(picker.get_child(i).get_rect(), expected, "%s, button %d" % [when, i])


func test_an_open_promotion_picker_follows_flip_and_resize():
	for premove in [false, true]:
		for choose in [true, false]:
			var board = _open_promotion_picker(premove)
			var played := []
			board.move_played.connect(func(san): played.append(san))
			_assert_picker_buttons(board, Vector2(0, 0), 100, true, "opened")
			board.flipped = true
			_assert_picker_buttons(board, Vector2(700, 700), 100, false, "flipped")
			# 480 wide, 600 high: a 480 board centred vertically, 60 px squares.
			board.size = Vector2(480, 600)
			_assert_picker_buttons(board, Vector2(420, 480), 60, false, "resized")
			var picker = board.get_node("PromotionPicker")
			if choose:
				picker.get_child(3).pressed.emit()
			else:
				picker._gui_input(_mouse(true, Vector2(10, 10)))
			var moved := PackedStringArray(["a7a8n"]) if choose else PackedStringArray()
			var label := "premove=%s choose=%s" % [premove, choose]
			assert_true(not picker.visible, label)
			assert_eq(board.premoves.moves if premove else board.game.moves, moved, label)
			assert_eq(board.game.moves if premove else board.premoves.moves, PackedStringArray(), label)
			assert_eq(played.size(), 1 if choose and not premove else 0, label)
			board.free()


func _held_board(fen: String, human: String, square: String, selected: bool):
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new(fen)
	board.human_side = human
	board.flipped = human == "b"
	board.click_click = selected
	board.slide_seconds = 0
	Engine.get_main_loop().root.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(800, 800)
	var at: Vector2 = board.square_position(square, 800, board.flipped) + Vector2(50, 50)
	board._gui_input(_mouse(true, at))
	if selected:
		board._gui_input(_mouse(false, at))
	return board


func test_held_targets_update_to_legal_moves_including_new_en_passant():
	for selected in [false, true]:
		for case in [
			["4k3/3p4/8/4P3/8/8/8/4K3 b - - 0 1", "w", "e5", "d7d5", "d6", "e6"],
			["4k3/8/8/8/4p3/8/3P4/4K3 w - - 0 1", "b", "e4", "d2d4", "d3", "e3"],
		]:
			var board = _held_board(case[0], case[1], case[2], selected)
			assert_true(board._held_moves.size() > 2, "premove dots include geometric captures")
			assert_true(board.play(case[3]))
			assert_eq(board._held_moves.size(), 2, "only the advance and en passant are now legal")
			assert_true(case[2] + case[4] in board._held_moves, "the newly available en passant target")
			assert_true(case[2] + case[5] in board._held_moves, "the ordinary pawn advance")
			var to: Vector2 = board.square_position(case[4], 800, board.flipped) + Vector2(50, 50)
			if selected:
				board._gui_input(_mouse(true, to))
			board._gui_input(_mouse(false, to))
			assert_eq(board.game.moves, PackedStringArray([case[3], case[2] + case[4]]))
			assert_eq(board._drag_from, "", "playing the held piece ends its hold")
			assert_eq(board._selected, "")
			board.free()


func test_capturing_a_held_piece_clears_drag_selection_and_targets():
	for selected in [false, true]:
		for case in [
			["4k3/8/3p4/4P3/8/8/P7/4K3 b - - 0 1", "w", "e5", "d6e5", "e6"],
			["4k3/p7/8/8/4p3/3P4/8/4K3 w - - 0 1", "b", "e4", "d3e4", "e3"],
		]:
			var board = _held_board(case[0], case[1], case[2], selected)
			assert_true(board.play(case[3]))
			assert_eq(board._drag_from, "")
			assert_eq(board._selected, "")
			assert_eq(board._held_moves, PackedStringArray())
			var to: Vector2 = board.square_position(case[4], 800, board.flipped) + Vector2(50, 50)
			if selected:
				board._gui_input(_mouse(true, to))
			board._gui_input(_mouse(false, to))
			assert_eq(board.game.moves, PackedStringArray([case[3]]), "stale input cannot play the captured piece")
			board.free()


func test_a_hold_survives_even_when_the_reply_leaves_no_legal_targets():
	for selected in [false, true]:
		var board = _held_board("4k3/4p3/8/8/4P3/8/8/4K3 b - - 0 1", "w", "e4", selected)
		assert_true(board.play("e7e5"))
		assert_eq(board._selected if selected else board._drag_from, "e4")
		assert_eq(board._held_moves, PackedStringArray(), "the blocked pawn has no legal move")
		if selected:
			board._gui_input(_mouse(true, Vector2(450, 350)))
		board._gui_input(_mouse(false, Vector2(450, 350)))
		assert_eq(board.game.moves, PackedStringArray(["e7e5"]), "an illegal drop cannot play a stale geometric target")
		board.free()


func test_last_move_uses_the_two_design_colours():
	if DisplayServer.get_name() == "headless":
		print("SKIP last-move pixels: graphical display required")
		return
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new()
	board.game.play("e2e3")
	Engine.get_main_loop().root.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(400, 400)
	await Engine.get_main_loop().process_frame
	await RenderingServer.frame_post_draw
	var image = board.get_viewport().get_texture().get_image()
	assert_eq(image.get_pixel(205, 305).to_html(false), "cdd26a", "light e2")
	assert_eq(image.get_pixel(205, 255).to_html(false), "aaa23a", "dark e3")
	board.free()


func test_best_move_arrow_is_drawn_only_when_set():
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new()
	Engine.get_main_loop().root.add_child(board)
	assert_eq(board.get("best_move_arrow"), "", "no arrow by default")
	if DisplayServer.get_name() != "headless":
		board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		board.size = Vector2(400, 400)
		await Engine.get_main_loop().process_frame
		await RenderingServer.frame_post_draw
		var before = board.get_viewport().get_texture().get_image().get_pixel(225, 275)
		board.set("best_move_arrow", "e2e4")
		board.queue_redraw()
		await Engine.get_main_loop().process_frame
		await RenderingServer.frame_post_draw
		var with_arrow = board.get_viewport().get_texture().get_image().get_pixel(225, 275)
		assert_true(with_arrow != before and with_arrow.b > before.b, "blue arrow covers e3")
		board.set("best_move_arrow", "")
		board.queue_redraw()
		await Engine.get_main_loop().process_frame
		await RenderingServer.frame_post_draw
		assert_eq(board.get_viewport().get_texture().get_image().get_pixel(225, 275), before)
	board.free()


# COACH-008: free-length line entry (0..12 plies, either side to stop, virtual position).
func _new_entry_board(fen := ""):
	var board = preload("res://ui/board_view.tscn").instantiate()
	board.game = preload("res://core/game.gd").new() if fen.is_empty() else preload("res://core/game.gd").new(fen)
	Engine.get_main_loop().root.add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(800, 800)
	return board


func _entry_click(board, uci: String) -> void:
	for square in [uci.substr(0, 2), uci.substr(2, 2)]:
		var at: Vector2 = BoardView.square_position(square, 800, board.flipped) + Vector2(50, 50)
		board._gui_input(_mouse(true, at))
		board._gui_input(_mouse(false, at))


func _entry_drag(board, uci: String) -> void:
	var from: Vector2 = BoardView.square_position(uci.substr(0, 2), 800, board.flipped) + Vector2(50, 50)
	var to: Vector2 = BoardView.square_position(uci.substr(2, 2), 800, board.flipped) + Vector2(50, 50)
	board._gui_input(_mouse(true, from))
	board._gui_input(_mouse(false, to))


func test_free_entry_accepts_zero_one_two_and_twelve_plies_and_ignores_thirteenth():
	var start_fen: String = preload("res://core/game.gd").START
	var line := [
		"e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6",
		"b5a4", "g8f6", "e1g1", "f8e7", "f1e1", "b7b5",
	]
	var san := ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "Ba4", "Nf6", "O-O", "Be7", "Re1", "b5"]
	for length in [0, 1, 2, 12]:
		var board = _new_entry_board()
		assert_true(board.has_method("start_free_entry"), "board supports free-length line entry")
		if not board.has_method("start_free_entry"):
			board.free()
			return
		var changes := [0]
		board.entry_changed.connect(func(): changes[0] += 1)
		board.start_free_entry()
		assert_eq(board.entry_limit, 12, "default free entry limit is 12 plies")
		for i in length:
			_entry_click(board, line[i])
		assert_eq(board.entry_moves, PackedStringArray(line.slice(0, length)), "length %d moves" % length)
		assert_eq(board.entry_san, PackedStringArray(san.slice(0, length)), "length %d san" % length)
		assert_eq(board.game.board.to_fen(), start_fen, "displayed position stays unchanged at %d" % length)
		assert_eq(changes[0], length, "entry_changed count matches added plies at %d" % length)
		if length == 0:
			assert_eq(board.entry_mark_count("e2"), 0)
		elif length == 1:
			assert_eq(board.entry_mark_count("e2"), 1)
			assert_eq(board.entry_mark_count("e4"), 1)
		elif length == 2:
			assert_eq(board.entry_mark_count("e7"), 1)
			assert_eq(board.entry_mark_count("e5"), 1)
		elif length == 12:
			assert_eq(board.entry_mark_count("b5"), 3, "b5 visited twice by bishop and once by pawn")
			assert_eq(board.entry_mark_count("f1"), 2, "f1 visited by bishop and rook")
			# Attempt a 13th legal move via input and directly via _commit.
			_entry_click(board, "a4b3")
			_entry_drag(board, "a4b3")
			board._commit("a4b3", false)
			assert_eq(board.entry_moves.size(), 12, "13th move is ignored")
			assert_eq(board.entry_mark_count("a4"), 1, "13th move adds no mark on a4")
			assert_eq(board.entry_mark_count("b3"), 0, "13th move adds no mark on b3")
			assert_eq(changes[0], 12, "13th move emits no entry_changed")
		board.free()


func test_free_entry_with_explicit_zero_limit_ignores_moves_and_signals():
	var board = _new_entry_board()
	if not board.has_method("start_free_entry"):
		assert_true(false, "board supports free-length line entry")
		board.free()
		return
	var changes := [0]
	board.entry_changed.connect(func(): changes[0] += 1)
	board.start_free_entry(0)
	_entry_click(board, "e2e4")
	board._commit("e2e4", false)
	assert_eq(board.entry_moves.size(), 0)
	assert_eq(board.entry_mark_count("e2"), 0)
	assert_eq(changes[0], 0)
	board.free()


func test_free_entry_starting_with_black_odd_and_even_drag_and_click():
	var fen := "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"
	for case in [
		{"mode": "drag", "moves": ["e7e5"], "san": ["e5"]},
		{"mode": "drag", "moves": ["e7e5", "g1f3"], "san": ["e5", "Nf3"]},
		{"mode": "click", "moves": ["e7e5", "g1f3"], "san": ["e5", "Nf3"]},
		{"mode": "click", "moves": ["e7e5", "g1f3", "b8c6"], "san": ["e5", "Nf3", "Nc6"]},
	]:
		var board = _new_entry_board(fen)
		if not board.has_method("start_free_entry"):
			assert_true(false, "board supports free-length line entry")
			board.free()
			return
		var changes := [0]
		board.entry_changed.connect(func(): changes[0] += 1)
		board.start_free_entry()
		for move in case.moves:
			if case.mode == "drag":
				_entry_drag(board, move)
			else:
				_entry_click(board, move)
		assert_eq(board.entry_moves, PackedStringArray(case.moves))
		assert_eq(board.entry_san, PackedStringArray(case.san))
		assert_eq(changes[0], case.moves.size())
		assert_eq(board.game.board.to_fen(), fen)
		board.free()


func test_free_entry_mid_line_promotion_and_moving_promoted_piece():
	var fen := "7k/P7/8/8/8/8/8/4K3 w - - 0 1"
	for auto in ["off", "on"]:
		var board = _new_entry_board(fen)
		if not board.has_method("start_free_entry"):
			assert_true(false, "board supports free-length line entry")
			board.free()
			return
		board.auto_queen = auto
		var changes := [0]
		board.entry_changed.connect(func(): changes[0] += 1)
		board.start_free_entry()
		_entry_drag(board, "a7a8")
		var picker = board.get_node("PromotionPicker")
		assert_eq(picker.visible, auto == "off", "picker visibility matches auto_queen=%s" % auto)
		if auto == "off":
			# Child 3 is knight ("qrbn").
			picker.get_child(3).pressed.emit()
		_entry_click(board, "h8g7")
		# Move the promoted piece from a8 even though visually a8 is still empty.
		var follow := "a8c7" if auto == "off" else "a8d8"
		_entry_click(board, follow)
		var promo := "a7a8n" if auto == "off" else "a7a8q"
		var expected_san := PackedStringArray(["a8=N", "Kg7", "Nc7"] if auto == "off" else ["a8=Q+", "Kg7", "Qd8"])
		assert_eq(board.entry_moves, PackedStringArray([promo, "h8g7", follow]))
		assert_eq(board.entry_san, expected_san)
		assert_eq(board.entry_mark_count("a8"), 2, "promoted square marked on promotion and departure")
		assert_eq(board.game.board.piece_at("a7"), "P", "displayed pawn stays on a7")
		assert_eq(board.game.board.piece_at("a8"), "", "displayed a8 stays empty")
		assert_eq(changes[0], 3)
		board.free()


func test_free_entry_mid_line_castling_and_en_passant():
	var castle_fen := "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"
	var castle_board = _new_entry_board(castle_fen)
	if not castle_board.has_method("start_free_entry"):
		assert_true(false, "board supports free-length line entry")
		castle_board.free()
		return
	castle_board.start_free_entry()
	for move in ["e1g1", "e8c8", "f1f3", "d8d6"]:
		_entry_click(castle_board, move)
	assert_eq(castle_board.entry_san, PackedStringArray(["O-O", "O-O-O", "Rf3", "Rd6"]))
	assert_eq(castle_board.game.board.to_fen(), castle_fen)
	castle_board.free()

	var ep_fen := "4k3/3p4/8/4P3/8/8/8/4K3 w - - 0 1"
	var ep_board = _new_entry_board(ep_fen)
	ep_board.start_free_entry()
	for move in ["e1f1", "d7d5", "e5d6", "e8f7"]:
		_entry_click(ep_board, move)
	assert_eq(ep_board.entry_san, PackedStringArray(["Kf1", "d5", "exd6", "Kf7"]))
	assert_eq(ep_board._entry_position.piece_at("d5"), "", "captured en passant pawn removed in virtual position")
	assert_eq(ep_board.game.board.piece_at("d7"), "p")
	assert_eq(ep_board.game.board.piece_at("e5"), "P")
	assert_eq(ep_board.game.board.piece_at("d6"), "")
	ep_board.free()


func test_free_entry_undo_and_clear_at_zero_one_two_and_twelve_plies():
	var line := [
		"e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6",
		"b5a4", "g8f6", "e1g1", "f8e7", "f1e1", "b7b5",
	]
	for length in [0, 1, 2, 12]:
		var board = _new_entry_board()
		if not board.has_method("start_free_entry"):
			assert_true(false, "board supports free-length line entry")
			board.free()
			return
		var changes := [0]
		board.entry_changed.connect(func(): changes[0] += 1)
		board.start_free_entry()
		for i in length:
			_entry_click(board, line[i])
		changes[0] = 0
		if length == 0:
			board.undo_entry()
			assert_eq(changes[0], 0, "undo on empty emits nothing")
			board.clear_entry()
			assert_eq(changes[0], 0, "clear on empty emits nothing")
		else:
			board.undo_entry()
			assert_eq(board.entry_moves.size(), length - 1)
			assert_eq(changes[0], 1, "undo emits once at length %d" % length)
			if length == 1:
				assert_eq(board.entry_mark_count("e2"), 0)
				assert_eq(board.entry_mark_count("e4"), 0)
			elif length == 2:
				assert_eq(board.entry_mark_count("e7"), 0)
				assert_eq(board.entry_mark_count("e5"), 0)
				assert_eq(board.entry_mark_count("e4"), 1)
			elif length == 12:
				assert_eq(board.entry_mark_count("b5"), 2, "undoing 12th move restores b5 mark")
				assert_eq(board.entry_mark_count("b7"), 0)
				# A new 12th move is now allowed again.
				_entry_click(board, "d7d6")
				assert_eq(board.entry_moves.size(), 12)
				assert_eq(changes[0], 2)
			var remaining: int = board.entry_moves.size()
			var before_clear: int = changes[0]
			board.clear_entry()
			assert_eq(board.entry_moves.size(), 0)
			assert_eq(board.entry_san.size(), 0)
			assert_eq(board.entry_mark_count("e2"), 0)
			assert_eq(board.entry_mark_count("e4"), 0)
			assert_eq(changes[0] - before_clear, remaining, "clear emits for each removed ply at length %d" % length)
			board.clear_entry()
			assert_eq(changes[0] - before_clear, remaining, "clearing again emits nothing")
		board.free()


func test_free_entry_stops_at_checkmate_and_stalemate():
	# Fool's Mate: checkmate in 4 plies.
	var mate_board = _new_entry_board()
	if not mate_board.has_method("start_free_entry"):
		assert_true(false, "board supports free-length line entry")
		mate_board.free()
		return
	var mate_changes := [0]
	mate_board.entry_changed.connect(func(): mate_changes[0] += 1)
	mate_board.start_free_entry()
	for move in ["f2f3", "e7e5", "g2g4", "d8h4"]:
		_entry_click(mate_board, move)
	assert_eq(mate_board.entry_san, PackedStringArray(["f3", "e5", "g4", "Qh4#"]))
	assert_true(mate_board._entry_position.in_check())
	assert_true(mate_board._entry_position.legal_moves().is_empty())
	assert_eq(mate_changes[0], 4)
	# Clicking/dragging after checkmate must not pick up a piece or emit a signal.
	_entry_click(mate_board, "e1e2")
	assert_eq(mate_board._drag_from, "")
	assert_eq(mate_board._selected, "")
	_entry_drag(mate_board, "a2a3")
	mate_board._commit("a2a3", false)
	assert_eq(mate_board.entry_moves.size(), 4)
	assert_eq(mate_changes[0], 4)
	mate_board.free()

	# Stalemate mid-line: Black g8h8 (only legal move), White f2f7 (stalemate).
	var stale_board = _new_entry_board("6k1/8/6K1/8/8/8/5Q2/8 b - - 0 1")
	var stale_changes := [0]
	stale_board.entry_changed.connect(func(): stale_changes[0] += 1)
	stale_board.start_free_entry()
	for move in ["g8h8", "f2f7"]:
		_entry_click(stale_board, move)
	assert_eq(stale_board.entry_moves, PackedStringArray(["g8h8", "f2f7"]))
	assert_true(not stale_board._entry_position.in_check())
	assert_true(stale_board._entry_position.legal_moves().is_empty())
	assert_eq(stale_changes[0], 2)
	_entry_click(stale_board, "h8g8")
	assert_eq(stale_board._drag_from, "")
	assert_eq(stale_board._selected, "")
	_entry_drag(stale_board, "h8g8")
	stale_board._commit("h8g8", false)
	assert_eq(stale_board.entry_moves.size(), 2)
	assert_eq(stale_changes[0], 2)
	stale_board.free()
