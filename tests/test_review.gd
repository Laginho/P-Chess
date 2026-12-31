extends "res://tests/run.gd".Test

const Review = preload("res://ui/review.gd")
const Game = preload("res://core/game.gd")
const MainScene = preload("res://ui/main.tscn")
const History = preload("res://core/history.gd")
const HistoryStorage = preload("res://tests/history_storage.gd")
const Clock = preload("res://core/clock.gd")
const Pgn = preload("res://core/pgn.gd")
const Tunables = preload("res://core/tunables.gd")
const SETTINGS := {"colour": "w", "level": "maia-1500", "control": "3+2", "opening": "Free"}


func test_unanalysed_history_explains_state_and_hides_analysis_summary():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var game = Game.new()
	game.play("e2e4")
	review.present(game, [180000], SETTINGS, "")
	review.present_history("user://ui026-missing-game.pgn", "user://ui026-missing-analysis.json", false)
	var side = review.get_node("Margin/Content/ReviewBody/Side")
	var notice = side.get_node_or_null("UnanalysedNotice")
	assert_true(notice != null and notice.visible and notice.text.contains("hasn’t been analysed yet"), "unanalysed explanation is visible")
	assert_true(side.get_node("Analyze").visible, "analysis can be started")
	var description = notice.get_node_or_null("AnalysisDescription") if notice != null else null
	assert_true(description != null and description.text.contains("Stockfish"), "the card explains what analysis adds")
	assert_true(not side.get_node("Counts").visible and not side.get_node("EvalGraph").visible, "empty analysis summary is hidden")
	main.free()


func test_eval_bar_shows_white_perspective_score_for_current_position():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var game = Game.new()
	game.play("e2e4")
	review.present(game, [180000], SETTINGS, "")
	var bar = review.get_node("Margin/Content/ReviewBody/EvalBar")
	var score = bar.get_node_or_null("Score")
	assert_true(score != null, "evaluation score is visible on the bar")
	if score != null:
		assert_eq(score.text, "", "unknown position has no score")
		review.receive_position(1, {"pv": [{"cp": -120, "moves": ["e7e5"]}]})
		assert_eq(score.text, "+1.2", "black-to-move evaluation is converted to white's perspective")
		review.get_node("Margin/Content/ReviewBody/Side/Navigation/First").pressed.emit()
		assert_eq(score.text, "", "navigating to an unknown position clears the score")
	main.free()


func test_summary_waits_for_analysis_and_shows_accuracy_and_counts():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var game = Game.new()
	game.play("e2e4")
	review.present(game, [180000, 180000, 180000], SETTINGS, "")
	var summary = review.get_node_or_null("Margin/Content/ReviewBody/Side/Summary")
	assert_true(summary != null, "summary exists")
	if summary != null:
		assert_true(not summary.visible, "accuracy waits for complete analysis")
		review.receive_position(1, {"pv": [{"cp": 0, "moves": ["e7e5"]}]})
		review.receive_position(0, {"pv": [{"cp": 0, "moves": ["e2e4"]}], "best_move": "e2e4"})
		assert_true(summary.visible)
		assert_true(summary.text.contains("100.0%"), "white accuracy")
		var white_card = summary.get_node_or_null("AccuracyCards/WhiteScore/Value")
		assert_true(white_card != null and white_card.text == "100.0%", "white accuracy appears in its card")
		assert_true(summary.text.contains("–"), "black has no moves")
	var counts = review.get_node_or_null("Margin/Content/ReviewBody/Side/Counts")
	assert_true(counts != null, "class table exists")
	if counts != null:
		assert_eq(counts.get_node("BestWhite").text, "1")
		assert_true(counts.get_node("BestIcon").texture != null, "class icon is shown between the counts")
	main.free()


func test_graph_click_navigates_and_tracks_orientation():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	var graph = review.get_node_or_null("Margin/Content/ReviewBody/Side/EvalGraph")
	assert_true(graph != null, "eval graph exists")
	if graph != null:
		graph.size = Vector2(200, 100)
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = Vector2(100, 50)
		graph._gui_input(click)
		assert_eq(review.get_node("Margin/Content/ReviewBody/BoardView").game.moves.size(), 1)
		assert_eq(graph.current_ply, 1)
		var flip := InputEventKey.new()
		flip.keycode = KEY_F
		flip.pressed = true
		review._input(flip)
		assert_true(graph.flipped)
	main.free()


func test_review_help_explains_accuracy_and_class_thresholds():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var accuracy_help = review.get_node_or_null("Margin/Content/ReviewBody/Side/AccuracyHelp")
	var class_help = review.get_node_or_null("Margin/Content/ReviewBody/Side/ClassHelp")
	assert_true(accuracy_help != null and class_help != null, "both help controls exist")
	if accuracy_help != null and class_help != null:
		assert_true(accuracy_help.tooltip_text.contains("win"))
		class_help.pressed.emit()
		var legend = review.get_node_or_null("ClassLegend")
		assert_true(legend != null and legend.get_node("Content/LegendRows").get_child(3).get_child(1).get_child(1).text.contains("2%") and legend.get_node("Content/LegendRows").get_child(10).get_child(1).get_child(1).text.contains("20%"), "legend gives class thresholds")
		if legend != null:
			var rows = legend.get_node_or_null("Content/LegendRows")
			assert_true(rows != null and rows.get_child_count() == 12, "legend has an icon and description for each class")
	main.free()


func test_fixture_updates_counts_before_final_accuracy():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/analysis/rev003-opening.json"))
	var side = review.get_node("Margin/Content/ReviewBody/Side")
	review.receive_position(2, fixture.positions[2])
	review.receive_position(1, fixture.positions[1])
	assert_true(not side.get_node("Summary").visible, "accuracy waits for complete analysis")
	assert_eq(side.get_node("Counts/BestWhite").text, "0")
	assert_eq(side.get_node("Counts/BestBlack").text, "1", "black's final class appears while analysis runs")
	review.receive_position(0, fixture.positions[0])
	assert_true(side.get_node("Summary").visible)
	assert_true(side.get_node("Summary").text.contains("100.0%"))
	assert_eq(side.get_node("Counts/BestWhite").text, "1")
	assert_eq(side.get_node("Counts/BestBlack").text, "1")
	main.free()


class FakeTime:
	var now := 0

	func ms() -> int:
		return now


class HeldEngine extends "res://engine/uci.gd":
	func start(_dirs := PackedStringArray()) -> bool:
		return true

	func set_level(_net_path: String) -> void:
		level_ready.emit()

	func request_policy(_fen: String, _moves: PackedStringArray) -> void:
		pass


func _session(time: FakeTime):
	var main = MainScene.instantiate()
	main.get_node("Setup").book.load_tsv("eco\tname\tpgn\nA00\tFixture\t1. h3\n")
	var folder := "user://test_review_%d" % Time.get_ticks_usec()
	main.history = History.new(folder)
	main.tree_exiting.connect(func(): HistoryStorage.clean(folder))
	main.uci.free()
	main.uci = HeldEngine.new()
	main.maia = main.MaiaPlayer.new(main.uci)
	main.preferences = main.Settings.new(folder.path_join("settings.cfg"))
	DirAccess.make_dir_recursive_absolute(folder)
	main.preferences.set_value("player_name", "You")
	Engine.get_main_loop().root.add_child(main)
	main.board_view.slide_seconds = 0
	main.sound_player.select_theme("__review_silent__")
	await main._start(SETTINGS.duplicate())
	main.clock = Clock.new(SETTINGS.control, time.ms)
	main.clock.flagged.connect(main._on_flagged)
	main.maia.clock = main.clock
	main.white_clock.clock = main.clock
	main.black_clock.clock = main.clock
	return main


func _key(main, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	main._unhandled_key_input(event)


func test_move_times_reconstruct_both_sides_with_increment():
	# White spent 2.466 s, Black 0.999 s, then White 0.100 s.
	var clocks := [180000, 180000, 179534, 181001, 181434]
	assert_eq(Review.move_times(clocks, "3+2"), [0, 0, 2466, 999, 100])
	assert_eq(clocks, [180000, 180000, 179534, 181001, 181434], "input is unchanged")


func test_move_times_preserve_first_premove_cost_and_missing_flag_increment():
	assert_eq(Review.move_times([180000, 179900, 182000, 181800], "3+2"), [0, 100, 0, 100])
	# The clock awards no increment at zero, including a mating move that retains its result.
	assert_eq(Review.move_times([180000, 180000, 0], "3+2"), [0, 0, 180000])
	assert_eq(Review.move_times([180000, 180000, 181750, 0], "3+2"), [0, 0, 250, 180000])


func test_move_times_handle_empty_and_zero_increment_games():
	assert_eq(Review.move_times([], "3+2"), [])
	assert_eq(Review.move_times([60000, 60000, 58750, 55000], "1+0"), [0, 0, 1250, 5000])
	assert_eq(Review.move_times([300000], "5+0"), [0])


func test_lichess_url_encodes_san_moves_and_mate():
	var game = Game.new()
	for move in ["f2f3", "e7e5", "g2g4", "d8h4"]:
		assert_true(game.play(move))
	assert_eq(Review.lichess_url(game),
			"https://lichess.org/analysis/pgn/1.%20f3%20e5%202.%20g4%20Qh4%23%200-1")
	var empty = Game.new()
	empty.resign("w")
	assert_eq(Review.lichess_url(empty), "https://lichess.org/analysis/pgn/0-1")


func test_checkmate_opens_review_with_result_and_both_sides_moves():
	var time := FakeTime.new()
	var main = await _session(time)
	var review = main.get_node_or_null("Review")
	assert_true(review != null, "Main includes the review screen")
	if review == null:
		main.free()
		return
	assert_true(not review.visible, "hidden during play")
	_key(main, KEY_F11)
	main.board_view.play("f2f3")
	main._on_maia_move("e7e5")
	time.now = 250
	main.board_view.play("g2g4")
	time.now = 1250
	main._on_maia_move("d8h4")
	assert_true(not review.visible, "review waits for a request")
	var panel = main.board_view.get_node("GameOver")
	assert_true(panel.visible)
	assert_eq(panel.get_node("Panel/Content/Headline").text, "You lost")
	assert_eq(panel.get_node("Panel/Content/Reason").text, "by checkmate")
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	assert_true(review.visible, "also opens in focus mode")
	var result: String = review.get_node("Margin/Content/Result").text
	assert_true(result.contains("0-1") and result.contains("checkmate") and result.contains("Black wins"))
	var rows = review.get_node("Margin/Content/ReviewBody/Side/Moves").get_root().get_children()
	assert_eq(rows.size(), 2)
	if rows.size() == 2:
		assert_eq(rows[0].get_text(0), "1.")
		assert_eq(rows[0].get_text(1), "f3")
		assert_eq(rows[0].get_text(2), "e5")
		assert_eq(rows[1].get_text(1), "g4")
		assert_eq(rows[1].get_text(2), "Qh4#")
	main.free()


func test_review_opens_for_no_move_resignation_flag_and_claimed_draw():
	for ending in ["resignation", "time", "repetition"]:
		var time := FakeTime.new()
		var main = await _session(time)
		if ending == "resignation":
			_key(main, KEY_ESCAPE)
			_key(main, KEY_ESCAPE)
		elif ending == "time":
			main.board_view.play("e2e4")
			main._on_maia_move("e7e5")
			time.now = 180000
			main._process(0)
		else:
			main.board_view.game.auto_claim = false
			for move in ["g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8"]:
				main.board_view.play(move)
			main.claim_draw.pressed.emit()
		var review = main.get_node_or_null("Review")
		assert_true(review != null, "review for " + ending)
		if review != null:
			assert_true(not review.visible, "review waits for a request")
			var panel = main.board_view.get_node("GameOver")
			assert_true(panel.visible)
			assert_eq(panel.get_node("Panel/Content/Headline").text, "Draw" if ending == "repetition" else "You lost")
			assert_eq(panel.get_node("Panel/Content/Reason").text, "on time" if ending == "time" else "by " + ending)
			main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
			assert_true(review.visible, ending)
			assert_true(review.get_node("Margin/Content/Result").text.contains(ending))
			if ending == "resignation":
				assert_eq(review.get_node("Margin/Content/ReviewBody/Side/Moves").get_root().get_child_count(), 0)
		main.free()


func test_export_buttons_send_finished_pgn_and_lichess_url():
	var time := FakeTime.new()
	var main = await _session(time)
	main.board_view.play("f2f3")
	main._on_maia_move("e7e5")
	time.now = 250
	main.board_view.play("g2g4")
	time.now = 1250
	main._on_maia_move("d8h4")
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var review = main.get_node("Review")
	var copy = review.get_node_or_null("Margin/Content/Actions/CopyPgn")
	var lichess = review.get_node_or_null("Margin/Content/Actions/Lichess")
	assert_true(copy != null and lichess != null, "review provides both export actions")
	if copy == null or lichess == null:
		main.free()
		return
	var sent := {"pgn": "", "url": ""}
	review.copy_text = func(text: String): sent.pgn = text
	review.open_browser = func(url: String): sent.url = url
	copy.pressed.emit()
	lichess.pressed.emit()
	var parsed := Pgn.parse(sent.pgn)
	assert_eq(parsed.error, "")
	assert_eq(parsed.games.size(), 1)
	if parsed.games.size() == 1:
		assert_eq(parsed.games[0].headers, {"White": "You", "Black": "Maia 1500", "TimeControl": "180+2",
				"Result": "0-1", "Termination": "Normal", "Reason": "checkmate", "HumanColor": "w"})
		assert_eq(parsed.games[0].moves.map(func(move): return move.uci), ["f2f3", "e7e5", "g2g4", "d8h4"])
		assert_eq(parsed.games[0].moves.map(func(move): return move.clock_ms), [180000, 180000, 181750, 181000])
		assert_eq(parsed.games[0].result, "0-1")
	assert_eq(sent.url, "https://lichess.org/analysis/pgn/1.%20f3%20e5%202.%20g4%20Qh4%23%200-1")
	main.free()


func test_space_with_review_focused_rematches_and_replaces_the_previous_game():
	var time := FakeTime.new()
	var main = await _session(time)
	main.board_view.play("e2e4")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var review = main.get_node("Review")
	review.get_node("Margin/Content/ReviewBody/Side/Moves").grab_focus()
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.pressed = true
	Engine.get_main_loop().root.push_input(event)
	await _wait_start(main)
	assert_true(not review.visible, "Space works with the move list focused")
	assert_true(not main.setup.visible)
	assert_eq(main.settings, {"colour": "b", "level": "maia-1500", "control": "3+2", "opening": "Free"})
	assert_eq(main.board_view.game.moves, PackedStringArray())
	main._on_maia_move("d2d4")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	assert_true(review.visible)
	var rows = review.get_node("Margin/Content/ReviewBody/Side/Moves").get_root().get_children()
	assert_eq(rows.size(), 1)
	if rows.size() == 1:
		assert_eq(rows[0].get_text(1), "d4", "no moves or times from the previous game")
		assert_eq(rows[0].get_text(2), "")
	var sent := {"pgn": ""}
	review.copy_text = func(text: String): sent.pgn = text
	review.get_node("Margin/Content/Actions/CopyPgn").pressed.emit()
	var parsed := Pgn.parse(sent.pgn)
	assert_eq(parsed.error, "")
	if parsed.games.size() == 1:
		assert_eq(parsed.games[0].headers.White, "Maia 1500")
		assert_eq(parsed.games[0].result, "1-0")
		assert_eq(parsed.games[0].moves.map(func(move): return move.uci), ["d2d4"])
	else:
		assert_eq(parsed.games.size(), 1)
	main.free()


func test_review_returns_to_setup_and_starts_a_fresh_game():
	var time := FakeTime.new()
	var main = await _session(time)
	_key(main, KEY_F11)
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var review = main.get_node("Review")
	var back = review.get_node_or_null("Margin/Content/Actions/Setup")
	assert_true(back != null, "review provides a return to setup")
	if back == null:
		main.free()
		return
	back.pressed.emit()
	assert_true(main.get_node("Home").visible)
	assert_true(not review.visible)
	assert_true(main.clock == null, "setup has no active game")
	_key(main, KEY_SPACE)
	await _wait_start(main)
	assert_true(main.get_node("Home").visible, "Space on Home does not silently start a rematch")
	var next := SETTINGS.duplicate()
	next.control = "1+0"
	main.setup.started.emit(next)
	await _wait_start(main)
	assert_true(not main.setup.visible and not review.visible)
	assert_eq(main.clock.left("w"), 60000)
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	assert_true(review.visible)
	assert_eq(review.get_node("Margin/Content/ReviewBody/Side/Moves").get_root().get_child_count(), 0)
	main.free()

func test_review_steps_through_game_with_arrow_keys():
	var time := FakeTime.new()
	var main = await _session(time)
	main.board_view.play("e2e4")
	main._on_maia_move("e7e5")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var review = main.get_node("Review")
	var board = review.get_node_or_null("Margin/Content/ReviewBody/BoardView")
	assert_true(board != null, "review has its own board")
	if board != null:
		var event := InputEventKey.new()
		event.pressed = true
		event.keycode = KEY_LEFT
		review._input(event)
		assert_eq(board.game.moves, PackedStringArray(["e2e4"]))
		event.keycode = KEY_RIGHT
		review._input(event)
		assert_eq(board.game.moves, PackedStringArray(["e2e4", "e7e5"]))
	main.free()

func test_clicking_a_move_shows_its_position():
	var time := FakeTime.new()
	var main = await _session(time)
	main.board_view.play("e2e4")
	main._on_maia_move("e7e5")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var review = main.get_node("Review")
	var list: Tree = review.get_node("Margin/Content/ReviewBody/Side/Moves")
	var row: TreeItem = list.get_root().get_first_child()
	row.select(1)
	list.item_selected.emit()
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_eq(board.game.moves, PackedStringArray(["e2e4"]))
	main.free()


func test_eval_bar_tracks_current_position_and_board_orientation():
	var main = await _session(FakeTime.new())
	main.board_view.play("e2e4")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var review = main.review
	var bar = review.get_node_or_null("Margin/Content/ReviewBody/EvalBar")
	assert_true(bar != null, "evaluation bar sits beside board")
	if bar != null:
		review.receive_position(1, {"pv": [{"cp": -200, "moves": ["e7e5"]}]})
		assert_true(bar.white_fraction > 0.5, "black-to-move negative score favours white")
		assert_true(not bar.flipped)
		review.get_node("Margin/Content/ReviewBody/BoardView").flipped = true
		review.receive_position(1, {"pv": [{"cp": -200, "moves": ["e7e5"]}]})
		assert_true(bar.flipped, "bar follows the board orientation")
	main.free()


func test_analysis_landing_shows_class_icon_and_best_move_on_board():
	var main = await _session(FakeTime.new())
	main.board_view.play("e2e4")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var review = main.review
	var list: Tree = review.get_node("Margin/Content/ReviewBody/Side/Moves")
	var row: TreeItem = list.get_root().get_first_child()
	assert_true(row.get_icon(1) == null, "unanalysed move has no class")
	review.receive_position(1, {"pv": [{"cp": -20, "moves": ["e7e5"]}], "best_move": "e7e5"})
	assert_true(row.get_icon(1) != null, "unsettled move has a placeholder")
	var pending_icon = row.get_icon(1)
	review.receive_position(0, {"pv": [{"cp": 20, "moves": ["e2e4"]}], "best_move": "e2e4"})
	assert_true(row.get_icon(1) != null and row.get_icon(1) != pending_icon, "settled move replaces its placeholder with a class icon")
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_eq(board.review_square, "e4")
	assert_eq(board.review_arrow, "e2e4")
	assert_true(board.review_icon != null)
	main.free()


class FakeAnalysisBridge extends Node:
	signal stopped
	var engine_id := "Stockfish 19"
	var error := ""
	var starts := true
	func stop() -> void:
		pass
	func start() -> bool:
		return starts


class FakeReviewAnalyser extends Node:
	signal position_ready(index: int, position: Dictionary)
	signal progress(done: int, total: int)
	signal finished(success: bool, error: String)
	var called := false
	var maximum := false
	var fens := []
	func analyse(positions: Array, _path: String, max_threads: bool, _draw: bool) -> bool:
		called = true
		maximum = max_threads
		fens = positions
		return true
	func cancel() -> void:
		pass


func test_open_review_starts_max_analysis_and_tracks_progress():
	var main = await _session(FakeTime.new())
	main.review.analysis_queue = null # Exercise the direct analyser without the history queue.
	var fake = FakeReviewAnalyser.new()
	main.review.analysis_bridge_factory = func(): return FakeAnalysisBridge.new()
	main.review.analyser_factory = func(_bridge): return fake
	main.board_view.play("e2e4")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	assert_true(fake.called and fake.maximum, "review requests Max analysis")
	assert_eq(fake.fens.size(), 2)
	var progress = main.review.get_node_or_null("Margin/Content/Progress")
	assert_true(progress != null and progress.visible)
	if progress != null:
		fake.progress.emit(1, 2)
		assert_eq(progress.value, 50.0)
		fake.finished.emit(true, "")
		assert_true(not progress.visible)
	main.free()


func test_review_places_move_list_beside_board():
	var main = await _session(FakeTime.new())
	main.board_view.play("e2e4")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var body = main.review.get_node("Margin/Content/ReviewBody")
	assert_true(body.has_node("BoardView") and body.has_node("Side/Moves"), "board and list share the review body")
	if body.has_node("Side/Moves"):
		assert_eq(body.get_node("Side/Moves").columns, 3)
	main.free()


func test_review_reuses_current_analysis_and_reanalyses_stale_file():
	for version in ["Stockfish 19", "Stockfish 18"]:
		var main = await _session(FakeTime.new())
		var fake = FakeReviewAnalyser.new()
		# A current cache must show even when the engine cannot start.
		main.review.analysis_bridge_factory = func():
			var bridge := FakeAnalysisBridge.new()
			bridge.starts = version != "Stockfish 19"
			return bridge
		main.review.analyser_factory = func(_bridge): return fake
		main.board_view.play("e2e4")
		_key(main, KEY_ESCAPE)
		_key(main, KEY_ESCAPE)
		var path := "user://rev005-cache-%d.json" % Time.get_ticks_usec()
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify({"engine_version": version, "node_budget": 3000000, "positions": [
			{"fen": Pgn.START, "pv": [{"cp": 20, "moves": ["e2e4"]}], "best_move": "e2e4"},
			{"fen": main.board_view.game.board.to_fen(), "pv": [{"cp": -20, "moves": ["e7e5"]}], "best_move": "e7e5"}]}))
		file.close()
		main.review_analysis_path = path
		main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
		assert_eq(fake.called, version != "Stockfish 19", "only stale analysis is rerun")
		if version == "Stockfish 19":
			var list: Tree = main.review.get_node("Margin/Content/ReviewBody/Side/Moves")
			assert_true(list.get_root().get_first_child().get_icon(1) != null, "cached class is shown")
			var board = main.review.get_node("Margin/Content/ReviewBody/BoardView")
			var bar = main.review.get_node("Margin/Content/ReviewBody/EvalBar")
			list.grab_focus()
			for flipped in [true, false]:
				var event := InputEventKey.new()
				event.keycode = KEY_F
				event.pressed = true
				Engine.get_main_loop().root.push_input(event)
				await _wait_start(main)
				assert_eq(board.flipped, flipped, "F flips the visible review board")
				assert_eq(bar.flipped, flipped, "evaluation bar follows immediately")
				assert_true(not main.board_view.flipped, "hidden game board is unchanged")
			fake.free()
		main.free()
		DirAccess.remove_absolute(path)


func test_saved_game_rejects_incomplete_cache_without_starting_engine():
	for kind in ["valid", "score", "terminal", "pv", "position", "fen", "short"]:
		var main = await _session(FakeTime.new())
		var started := []
		main.review.analysis_bridge_factory = func():
			started.append(true)
			var bridge := FakeAnalysisBridge.new()
			bridge.starts = false
			return bridge
		var game = Game.new()
		game.play("e2e4")
		game.play("e7e5")
		game.resign("w")
		var path: String = main.history.save(game, [180000, 180000], SETTINGS)
		var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/analysis/rev003-opening.json"))
		fixture.engine_version = "Stockfish 19"
		match kind:
			"score": fixture.positions[0].pv[0].erase("cp")
			"terminal": fixture.positions[-1].pv = []
			"pv": fixture.positions[0].pv = []
			"position": fixture.positions[1] = null
			"fen": fixture.positions[1].fen = Pgn.START
			"short": fixture.positions.pop_back()
		var analysis_path: String = main.history.analysis_folder().path_join(path.get_file() + ".json")
		DirAccess.make_dir_recursive_absolute(analysis_path.get_base_dir())
		var file := FileAccess.open(analysis_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(fixture))
		file.close()
		main._show_history()
		main._review_history_game(path, Pgn.parse(FileAccess.get_file_as_string(path)).games[0])
		var side = main.review.get_node("Margin/Content/ReviewBody/Side")
		assert_eq(side.get_node("UnanalysedNotice").visible, kind != "valid", kind)
		assert_eq(side.get_node("Analyze").visible, kind != "valid", kind)
		assert_eq(side.get_node("Summary").visible, kind == "valid", kind)
		assert_eq(started, [], "opening saved " + kind + " cache starts no engine")
		main.free()


func test_review_fits_an_800_by_600_window():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(800, 600)
	var main = await _session(FakeTime.new())
	main.board_view.play("e2e4")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	for path in ["Margin/Content/ReviewBody/BoardView", "Margin/Content/ReviewBody/Side/Moves", "Margin/Content/Actions/Setup"]:
		var rect: Rect2 = main.review.get_node(path).get_global_rect()
		assert_true(root.get_visible_rect().encloses(rect), path + " fits the window")
		assert_true(rect.size.x > 0 and rect.size.y > 0, path + " is visible")
	main.free()
	root.size = old_size


func test_eval_bar_hugs_the_board_at_both_sizes():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	# 1920x1080 is a 1422x800 canvas: the board is height-bound, so its column is wider than the board.
	for window in [Vector2i(1920, 1080), Vector2i(800, 600)]:
		root.size = window
		var main = await _session(FakeTime.new())
		var game = Game.new()
		game.play("e2e4")
		main.review.present(game, [180000, 180000], SETTINGS, "")
		main.review.receive_position(1, {"pv": [{"cp": 0, "moves": ["e7e5"]}]})
		main.review.receive_position(0, {"pv": [{"cp": 0, "moves": ["e2e4"]}], "best_move": "e2e4"})
		await Engine.get_main_loop().process_frame
		await Engine.get_main_loop().process_frame
		var board: Control = main.review.get_node("Margin/Content/ReviewBody/BoardView")
		var bar: Control = main.review.get_node("Margin/Content/ReviewBody/EvalBar")
		var side := minf(board.size.x, board.size.y)
		var board_rect := Rect2(board.global_position + (board.size - Vector2.ONE * side) / 2, Vector2.ONE * side)
		var bar_rect := bar.get_global_rect()
		assert_eq(board_rect.position.x - bar_rect.end.x, 8.0, "%s: the bar sits 8 px left of the board" % window)
		assert_eq(bar_rect.position.y, board_rect.position.y, "%s: the bar starts at the board's top" % window)
		assert_eq(bar_rect.size.y, side, "%s: the bar is as tall as the board" % window)
		main.free()
	root.size = old_size


func test_review_help_popups_fit_minimum_window():
	var tree = Engine.get_main_loop()
	var root = tree.root
	var old_size: Vector2i = root.size
	root.size = Vector2i(800, 600)
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("e2e4")
	main.review.present(game, [180000, 180000], SETTINGS, "")
	main.review.receive_position(1, {"pv": [{"cp": 0, "moves": ["e7e5"]}]})
	main.review.receive_position(0, {"pv": [{"cp": 0, "moves": ["e2e4"]}], "best_move": "e2e4"})
	await tree.process_frame
	await tree.process_frame
	for help_name in ["AccuracyHelp"]:
		var help = main.review.get_node("Margin/Content/ReviewBody/Side/" + help_name)
		var event := InputEventMouseMotion.new()
		event.position = help.get_global_rect().get_center()
		root.push_input(event, true)
		await tree.create_timer(1.0).timeout
		var popup = _visible_tooltip(root)
		assert_true(popup != null, help_name + " opens a tooltip")
		if popup != null:
			assert_true(root.get_visible_rect().encloses(Rect2(popup.position, popup.size)), help_name + " tooltip fits")
			var label = popup.get_child(0)
			assert_true(label is Label and label.text == help.tooltip_text, help_name + " displays the full explanation")
		# Keyboard users reach the same text: focus the "?" and press Enter.
		var dialog: AcceptDialog = main.review.get_node("HelpDialog")
		assert_eq(help.focus_mode, Control.FOCUS_ALL, help_name + " takes keyboard focus")
		help.grab_focus()
		for pressed in [true, false]:
			var enter := InputEventKey.new()
			enter.keycode = KEY_ENTER
			enter.pressed = pressed
			root.push_input(enter)
		await tree.process_frame
		assert_true(dialog.visible and dialog.dialog_text == help.tooltip_text, help_name + " opens its explanation with Enter")
		var rect := Rect2(dialog.position, dialog.size)
		assert_true(root.get_visible_rect().encloses(rect), help_name + " dialog fits")
		dialog.hide()
	main.free()
	root.size = old_size


func _visible_tooltip(node: Node):
	if node is PopupPanel and node.visible:
		return node
	for child in node.get_children(true):
		var found = _visible_tooltip(child)
		if found != null:
			return found
	return null


# Starts now cross a real asynchronous searching screen.
func _wait_start(main) -> void:
	while main._starting:
		await Engine.get_main_loop().process_frame

func test_unsettled_move_has_placeholder_while_analysis_arrives():
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("e2e4")
	main.review.present(game, [180000, 180000], SETTINGS, "")
	main.review.receive_position(0, {"pv": [{"cp": 0, "moves": ["e2e4"]}], "best_move": "e2e4"})
	var moves: Tree = main.review.get_node("Margin/Content/ReviewBody/Side/Moves")
	assert_true(moves.get_root().get_first_child().get_icon(1) != null, "unsettled move has a placeholder")
	main.free()

func test_move_classes_help_opens_ordered_legend():
	var main = await _session(FakeTime.new())
	var review = main.review
	review.present(Game.new(), [180000, 180000], SETTINGS, "")
	review.get_node("Margin/Content/ReviewBody/Side/ClassHelp").pressed.emit()
	var legend = review.get_node_or_null("ClassLegend")
	assert_true(legend != null and legend.visible, "move classes opens the legend")
	if legend != null:
		var rows = legend.get_node("Content/LegendRows").get_children()
		var names = ["Brilliant", "Great", "Best", "Excellent", "Good", "Book", "Repertoire", "Inaccuracy", "Mistake", "Miss", "Blunder", "Forced"]
		assert_eq(rows.size(), names.size())
		for i in mini(rows.size(), names.size()):
			assert_eq(rows[i].get_child(1).get_child(0).text, names[i])
	main.free()

func test_move_classes_collapse_in_small_review():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(800, 600)
	var main = await _session(FakeTime.new())
	main.review.present(Game.new(), [180000, 180000], SETTINGS, "")
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	var side = main.review.get_node("Margin/Content/ReviewBody/Side")
	var toggle = side.get_node_or_null("ClassToggle")
	assert_true(toggle != null and toggle.visible, "small review offers a move classes toggle")
	assert_true(not side.get_node("Counts").visible, "class table starts collapsed")
	assert_eq(side.get_node("Summary/AccuracyCards").columns, 2, "accuracy cards stack at the minimum width")
	if toggle != null:
		toggle.pressed.emit()
		assert_true(side.get_node("Counts").visible, "toggle opens class table")
		await Engine.get_main_loop().process_frame
		var actions: Control = main.review.get_node("Margin/Content/Actions")
		assert_true(actions.global_position.y + actions.size.y <= root.get_visible_rect().end.y, "expanded classes leave actions inside the window")
		toggle.pressed.emit()
		assert_true(side.get_node("Moves").visible, "collapsing returns to the moves")
	main.free()
	root.size = old_size

func test_review_navigation_buttons_visit_first_and_last_move():
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	main.review.present(game, [180000, 180000], SETTINGS, "")
	var nav = main.review.get_node_or_null("Margin/Content/ReviewBody/Side/Navigation")
	assert_true(nav != null, "review has navigation buttons")
	if nav != null:
		nav.get_node("First").pressed.emit()
		assert_eq(main.review.get_node("Margin/Content/ReviewBody/BoardView").game.moves.size(), 0)
		nav.get_node("Last").pressed.emit()
		assert_eq(main.review.get_node("Margin/Content/ReviewBody/BoardView").game.moves.size(), 2)
	main.free()


func test_review_navigation_plays_the_shown_moves_sound_once():
	var main = await _session(FakeTime.new())
	var board = main.review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_true(board.sound_requested.is_connected(main.sound_player.play), "review sounds go through the game's sound player")
	var heard := []
	board.sound_requested.connect(func(event): heard.append(event))
	var game = Game.new()
	for move in ["e2e4", "d7d5", "e4d5", "d8d5", "b1c3", "d5e5", "f1e2", "e5e2"]:
		assert_true(game.play(move), move)
	main.review.present(game, [-1, -1, -1, -1, -1, -1, -1, -1], SETTINGS, "")
	assert_eq(heard, [], "opening the review is silent")
	var nav = main.review.get_node("Margin/Content/ReviewBody/Side/Navigation")
	nav.get_node("Next").pressed.emit()
	assert_eq(heard, [], "Next at the last move changes nothing, so no sound")
	nav.get_node("Previous").pressed.emit()
	assert_eq(heard, ["move"], "stepping back plays the now-last move, Be2")
	heard.clear()
	nav.get_node("First").pressed.emit()
	assert_eq(heard, [], "the start position is silent")
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = KEY_RIGHT
	main.review._input(event)
	assert_eq(heard, ["move"], "arrow key: e4")
	heard.clear()
	var list: Tree = main.review.get_node("Margin/Content/ReviewBody/Side/Moves")
	list.get_root().get_child(1).select(1)
	list.item_selected.emit()
	assert_eq(heard, ["capture"], "clicking exd5 plays one capture")
	heard.clear()
	nav.get_node("Last").pressed.emit()
	assert_eq(heard, ["capture", "check"], "Qxe2+ plays capture and check, as in the game")
	main.free()


func test_move_list_shows_each_movers_clock_and_stays_clickable():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	var main = await _session(FakeTime.new())
	var game = Game.new()
	for move in ["e2e4", "e7e5", "g1f3"]:
		game.play(move)
	main.review.present(game, [161000, 9400, -1], SETTINGS, "")
	await root.get_tree().process_frame
	await root.get_tree().process_frame
	var list: Tree = main.review.get_node("Margin/Content/ReviewBody/Side/Moves")
	var first: TreeItem = list.get_root().get_child(0)
	var second: TreeItem = list.get_root().get_child(1)
	assert_eq(main.review._clock_cells, [[first, 1, "2:41"], [first, 2, "0:09.4"]], "each mover's clock, tenths under 10 s; none without clock data")
	assert_eq([first.get_text(2), second.get_text(1)], ["e5", "Nf3"], "the move text stays")
	assert_eq(list.get_node("Clocks").mouse_filter, Control.MOUSE_FILTER_IGNORE, "the clock overlay lets clicks through")
	main.review.get_node("Margin/Content/ReviewBody/Side/Navigation/First").pressed.emit()
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = list.get_global_transform() * list.get_item_area_rect(first, 2).get_center()
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)
	assert_eq(main.review.get_node("Margin/Content/ReviewBody/BoardView").game.moves.size(), 2, "clicking a move with a clock shows it")
	main.free()
	root.size = old_size

func test_unanalysed_history_keeps_book_icon():
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("h2h3")
	var path := "user://ui026-unanalysed.pgn"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("1. h3 *")
	file.close()
	main.review.present(game, [180000, 180000], SETTINGS, "", main.get_node("Setup").book.entries)
	main.review.present_history(path, "user://ui026-missing-analysis.json", false)
	var moves: Tree = main.review.get_node("Margin/Content/ReviewBody/Side/Moves")
	assert_true(moves.get_root().get_first_child().get_icon(1) != null, "book move retains its icon without analysis")
	DirAccess.remove_absolute(path)
	main.free()


func test_review_player_labels_follow_board_orientation():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var settings := SETTINGS.duplicate()
	settings["player_name"] = "Bruno"
	review.present(Game.new(), [180000, 180000], settings, "")
	var body = review.get_node("Margin/Content/ReviewBody")
	var top = body.find_child("TopPlayer", true, false)
	var bottom = body.find_child("BottomPlayer", true, false)
	assert_true(top != null and bottom != null, "both players are labelled by the board")
	if top != null and bottom != null:
		assert_true(top.text.contains("Maia 1500") and bottom.text.contains("Bruno"))
		var flip := InputEventKey.new()
		flip.keycode = KEY_F
		flip.pressed = true
		review._input(flip)
		assert_true(top.text.contains("Bruno") and bottom.text.contains("Maia 1500"), "labels follow the flipped board")
	main.free()


func test_review_header_and_actions_are_in_the_side_card():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	review.present(Game.new(), [180000, 180000], SETTINGS, "")
	await Engine.get_main_loop().process_frame
	var side: Control = review.get_node("Margin/Content/ReviewBody/Side")
	var title: Control = review.get_node("Margin/Content/Title")
	var actions: Control = review.get_node("Margin/Content/Actions")
	assert_true(title.global_position.x >= side.global_position.x, "review header belongs above the side card")
	assert_true(actions.global_position.x >= side.global_position.x, "actions belong below the side card")
	main.free()


func test_navigation_marks_current_move_in_list():
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	var review = main.get_node("Review")
	review.present(game, [180000, 180000], SETTINGS, "")
	var list: Tree = review.get_node("Margin/Content/ReviewBody/Side/Moves")
	review.get_node("Margin/Content/ReviewBody/Side/Navigation/Previous").pressed.emit()
	assert_eq(list.get_selected_column(), 1, "the selected cell follows navigation")
	assert_eq(list.get_selected().get_text(1), "e4")
	main.free()


func test_graph_receives_classifications_as_analysis_arrives():
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	var review = main.get_node("Review")
	review.present(game, [180000, 180000], SETTINGS, "")
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/analysis/rev003-opening.json"))
	for i in 3:
		review.receive_position(i, fixture.positions[i])
	var graph = review.get_node("Margin/Content/ReviewBody/Side/EvalGraph")
	assert_eq(graph.classes.size(), 2)
	assert_eq(graph.classes[0].class, "Best")
	assert_eq(graph.classes[1].class, "Best")
	main.free()


func test_analysis_progress_counts_settled_moves():
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	var review = main.get_node("Review")
	review.present(game, [180000, 180000], SETTINGS, "")
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/analysis/rev003-opening.json"))
	review.receive_position(0, fixture.positions[0])
	review.receive_position(1, fixture.positions[1])
	var summary = review.get_node("Margin/Content/ReviewBody/Side/Summary")
	assert_true(not summary.visible, "partial analysis must not be presented as final accuracy")
	var progress = review.get_node_or_null("Margin/Content/ProgressText")
	assert_true(progress != null, "analysis progress includes a move count")
	if progress != null:
		assert_eq(progress.text, "1 of 2 moves")
	main.free()


func test_review_result_header_includes_time_control_and_move_count():
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	var review = main.get_node("Review")
	review.present(game, [180000, 180000], SETTINGS, "White wins by resignation")
	var result: Label = review.get_node("Margin/Content/Result")
	assert_true(result.text.contains("3+2") and result.text.contains("resignation") and result.text.contains("1 move"))
	main.free()


func test_repertoire_exit_is_a_move_list_row():
	var main = await _session(FakeTime.new())
	var repertoire = preload("res://bot/repertoire.gd").new()
	assert_eq(repertoire.parse("1. e4 e5 2. Nf3 Nc6 *", "w"), "")
	var game = Game.new()
	for move in ["e2e4", "e7e5", "d2d4"]:
		game.play(move)
	var review = main.get_node("Review")
	review.present(game, [180000, 180000, 180000], SETTINGS, "", [], repertoire.lines, true)
	var rows = review.get_node("Margin/Content/ReviewBody/Side/Moves").get_root().get_children()
	var found := false
	for row in rows:
		if row.get_text(1).contains("Left repertoire") and row.get_text(1).contains("Nf3"):
			found = true
			assert_true(row.get_expand_right(1), "expected moves can use both move columns")
	assert_true(found, "the exit and expected move appear inside the move list")
	main.free()


func test_legend_keyboard_does_not_activate_review_shortcuts():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	review.present(Game.new(), [180000, 180000], SETTINGS, "")
	var triggered := [false]
	review.rematch_requested.connect(func(): triggered[0] = true)
	review.get_node("Margin/Content/ReviewBody/Side/ClassHelp").pressed.emit()
	await Engine.get_main_loop().process_frame
	assert_true(review.get_node("ClassLegend").visible, "legend is open before keyboard input")
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.pressed = true
	Engine.get_main_loop().root.push_input(event)
	await Engine.get_main_loop().process_frame
	assert_true(not triggered[0], "Space in the legend must not start a rematch")
	main.free()


func test_compact_analysis_progress_does_not_cover_game_result():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(800, 600)
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	review.present(Game.new(), [180000, 180000], SETTINGS, "White won by resignation")
	var result: Control = review.get_node("Margin/Content/Result")
	var progress: Control = review.get_node("Margin/Content/Progress")
	progress.show()
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	assert_true(result.global_position.y + result.size.y <= progress.global_position.y, "progress starts below the result")
	main.free()
	root.size = old_size

func test_history_review_uses_saved_time_control_and_legacy_fallback():
	var main = await _session(FakeTime.new())
	var game = Game.new()
	game.play("e2e4")
	game.resign("b")
	var saved = Pgn.finished_game(game, [180000], SETTINGS)
	var path: String = main.history.save(game, [180000], SETTINGS)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(Pgn.write(saved))
	file.close()
	main.history_screen.present(main.history, main.preferences)
	main._review_history_game(path, Pgn.parse(FileAccess.get_file_as_string(path)).games[0])
	assert_true(main.review.get_node("Margin/Content/Result").text.begins_with("3+2 ·"), "saved 180+2 displays as 3+2")
	saved.headers.erase("TimeControl")
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(Pgn.write(saved))
	file.close()
	main.history_screen.present(main.history, main.preferences)
	main._review_history_game(path, Pgn.parse(FileAccess.get_file_as_string(path)).games[0])
	assert_true(main.review.get_node("Margin/Content/Result").text.begins_with("1+0 ·"), "legacy game keeps its fallback")
	main.free()

func test_postgame_analysis_progress_follows_real_result():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	var main = await _session(FakeTime.new())
	main.board_view.play("e2e4")
	_key(main, KEY_ESCAPE)
	_key(main, KEY_ESCAPE)
	main.board_view.get_node("GameOver/Panel/Content/Review").pressed.emit()
	var result: Control = main.review.get_node("Margin/Content/Result")
	var progress: Control = main.review.get_node("Margin/Content/Progress")
	progress.show()
	await root.get_tree().process_frame
	await root.get_tree().process_frame
	assert_true(not result.text.contains("Space for a rematch"), "review summary omits game-over shortcuts")
	assert_true(result.global_position.y + result.size.y <= progress.global_position.y, "progress stays below post-game result")
	main.free()
	root.size = old_size

func test_long_review_keeps_selected_move_visible():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	var main = await _session(FakeTime.new())
	var game = Game.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 260026
	for i in 80:
		if game.is_over():
			break
		var legal = game.board.legal_moves()
		game.play(legal[rng.randi_range(0, legal.size() - 1)])
	assert_true(game.moves.size() >= 40, "fixture must exceed the visible move list")
	var clocks := []
	clocks.resize(game.moves.size())
	clocks.fill(180000)
	main.review.present(game, clocks, SETTINGS, "Fixture")
	await root.get_tree().process_frame
	await root.get_tree().process_frame
	var list: Tree = main.review.get_node("Margin/Content/ReviewBody/Side/Moves")
	var rect := list.get_item_area_rect(list.get_selected(), list.get_selected_column())
	assert_true(rect.position.y >= 0 and rect.end.y <= list.size.y, "initial final move is visible")
	main.review.get_node("Margin/Content/ReviewBody/Side/Navigation/First").pressed.emit()
	main.review.get_node("Margin/Content/ReviewBody/Side/Navigation/Next").pressed.emit()
	await root.get_tree().process_frame
	rect = list.get_item_area_rect(list.get_selected(), list.get_selected_column())
	assert_true(rect.position.y >= 0 and rect.end.y <= list.size.y, "first move is visible after navigation")
	main.review.get_node("Margin/Content/ReviewBody/Side/EvalGraph").ply_selected.emit(game.moves.size())
	await root.get_tree().process_frame
	rect = list.get_item_area_rect(list.get_selected(), list.get_selected_column())
	assert_true(rect.position.y >= 0 and rect.end.y <= list.size.y, "graph jump scrolls to last move")
	main.free()
	root.size = old_size

func test_side_line_navigation_keeps_current_and_exit_rows_visible():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	for window_size in [Vector2i(1280, 800), Vector2i(800, 600)]:
		root.size = window_size
		var main = await _session(FakeTime.new())
		var review = main.review
		# The missing-engine error takes the most room above the list, on every machine.
		review.analysis_bridge_factory = func(): return load("res://engine/uci.gd").new("engine/missing-for-test.exe", "Stockfish")
		var game = Game.new()
		game.play("e2e4")
		var rng := RandomNumberGenerator.new()
		rng.seed = 260026
		while game.moves.size() < 80 and not game.is_over():
			var legal = game.board.legal_moves()
			game.play(legal[rng.randi_range(0, legal.size() - 1)])
		var clocks := []
		clocks.resize(game.moves.size())
		clocks.fill(180000)
		review.present(game, clocks, SETTINGS, "")
		review._show_ply(0)
		for i in 3:
			await root.get_tree().process_frame
		var board = review.get_node("Margin/Content/ReviewBody/BoardView")
		var list: Tree = review.get_node("Margin/Content/ReviewBody/Side/Moves")
		for move in ["d2d4", "d7d5", "c2c4", "e7e6", "b1c3", "g8f6", "c1g5", "f8e7", "e2e3", "e8g8", "g1f3", "h7h6", "g5h4", "b7b6", "c4d5", "e6d5", "f1d3", "c8b7", "e1g1", "b8d7"]:
			assert_true(board.play(move), "legal line move %s" % move)
			await root.get_tree().process_frame
		assert_true(review.get_node("Margin/Content/AnalysisError").visible, "missing engine is reported at %s" % window_size)
		await root.get_tree().process_frame
		for row in [list.get_selected(), review._line_rows[-1]]:
			var rect := list.get_item_area_rect(row, 1)
			assert_true(rect.position.y >= 0 and rect.end.y <= list.size.y, "line end row visible at %s: %s in %s" % [window_size, rect, list.size])
		list.scroll_to_item(review._line_rows[0])
		await root.get_tree().process_frame
		review.get_node("Margin/Content/ReviewBody/Side/Navigation/Previous").pressed.emit()
		await root.get_tree().process_frame
		var rect := list.get_item_area_rect(list.get_selected(), 1)
		assert_true(rect.position.y >= 0 and rect.end.y <= list.size.y, "previous row visible at %s: %s" % [window_size, rect])
		list.scroll_to_item(review._move_rows[-1])
		await root.get_tree().process_frame
		review.get_node("Margin/Content/ReviewBody/Side/Navigation/Next").pressed.emit()
		await root.get_tree().process_frame
		for row in [list.get_selected(), review._line_rows[-1]]:
			rect = list.get_item_area_rect(row, 1)
			assert_true(rect.position.y >= 0 and rect.end.y <= list.size.y, "line end visible after scrolling below at %s: %s" % [window_size, rect])
		list.scroll_to_item(review._line_rows[0])
		await root.get_tree().process_frame
		var offset := list.get_scroll()
		review._refresh_line_classes()
		await root.get_tree().process_frame
		assert_eq(list.get_scroll(), offset, "classification does not scroll")
		list.scroll_to_item(review._line_rows[-1])
		await root.get_tree().process_frame
		offset = list.get_scroll()
		assert_true(offset.y > 0, "index zero check starts away from the top")
		review._show_line(0)
		await root.get_tree().process_frame
		assert_eq(list.get_scroll(), offset, "line index zero does not scroll")
		main.free()
	root.size = old_size


func test_cached_history_keeps_final_move_visible_after_layout():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	for window_size in [Vector2i(1280, 800), Vector2i(800, 600)]:
		root.size = window_size
		var main = await _session(FakeTime.new())
		var game = Game.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 260026
		for i in 80:
			if game.is_over():
				break
			var legal = game.board.legal_moves()
			game.play(legal[rng.randi_range(0, legal.size() - 1)])
		assert_eq(game.moves.size(), 80, "fixture has 80 plies")
		game.resign(game.board.side_to_move)
		var clocks := []
		clocks.resize(game.moves.size())
		clocks.fill(180000)
		var path: String = main.history.save(game, clocks, SETTINGS)
		var positions := []
		var board = load("res://core/board.gd").from_fen(Pgn.START)
		for i in game.moves.size() + 1:
			var best: String = game.moves[i] if i < game.moves.size() else board.legal_moves()[0]
			positions.append({"fen": board.to_fen(), "best_move": best, "pv": [{"cp": 0, "moves": [best]}]})
			if i < game.moves.size():
				board.make_move(best)
		DirAccess.make_dir_recursive_absolute(main.history.analysis_folder())
		var cache := FileAccess.open(main.history.analysis_folder().path_join(path.get_file() + ".json"), FileAccess.WRITE)
		cache.store_string(JSON.stringify({"engine_version": "Stockfish 19", "node_budget": Tunables.ANALYSIS_NODES, "positions": positions}))
		cache.close()
		main._show_history()
		main._review_history_game(path, Pgn.parse(FileAccess.get_file_as_string(path)).games[0])
		for i in 10:
			await root.get_tree().process_frame
		var list: Tree = main.review.get_node("Margin/Content/ReviewBody/Side/Moves")
		assert_true(main.review.get_node("Margin/Content/ReviewBody/Side/Summary").visible, "cached analysis is complete")
		assert_eq(main.review._ply, 80, "last move is selected")
		var rect := list.get_item_area_rect(list.get_selected(), list.get_selected_column())
		assert_true(rect.position.y >= 0 and rect.end.y <= list.size.y, "cached final move visible at %s: %s in %s" % [window_size, rect, list.size])
		main.free()
	root.size = old_size


func test_move_class_legend_is_anchored_and_contained():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	var old_embed: bool = root.gui_embed_subwindows
	root.gui_embed_subwindows = true
	for window_size in [Vector2i(1280, 800), Vector2i(800, 600)]:
		root.size = window_size
		var main = await _session(FakeTime.new())
		var review = main.review
		review.present(Game.new(), [180000, 180000], SETTINGS, "")
		await root.get_tree().process_frame
		await root.get_tree().process_frame
		var help: Button = review.get_node("Margin/Content/ReviewBody/Side/ClassHelp")
		help.pressed.emit()
		await root.get_tree().process_frame
		await root.get_tree().process_frame
		var legend = review.get_node("ClassLegend")
		var rect := Rect2i(legend.position, legend.size)
		assert_true(root.get_visible_rect().encloses(Rect2(rect)), "legend fits inside window")
		assert_true(absf(rect.end.x - help.global_position.x) <= 24, "legend sits beside the Moves help")
		assert_true(legend.get_node("Content/Header/Close").text == "×", "legend offers a close action")
		legend.get_node("Content/Header/Close").pressed.emit()
		assert_true(not legend.visible, "close dismisses legend")
		main.free()
	root.gui_embed_subwindows = old_embed
	root.size = old_size

func test_legend_opens_and_dismisses_with_keyboard_without_review_shortcuts():
	var root = Engine.get_main_loop().root
	var old_embed: bool = root.gui_embed_subwindows
	root.gui_embed_subwindows = true
	var main = await _session(FakeTime.new())
	var review = main.review
	review.present(Game.new(), [180000, 180000], SETTINGS, "")
	await root.get_tree().process_frame
	var triggered := [false]
	review.rematch_requested.connect(func(): triggered[0] = true)
	var help: Button = review.get_node("Margin/Content/ReviewBody/Side/ClassHelp")
	help.grab_focus()
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ENTER
		event.pressed = pressed
		root.push_input(event)
	await root.get_tree().process_frame
	await root.get_tree().process_frame
	var legend = review.get_node("ClassLegend")
	assert_true(legend.visible, "Enter opens the legend")
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.pressed = pressed
		root.push_input(event)
	await root.get_tree().process_frame
	assert_true(not legend.visible, "Escape closes the legend")
	assert_true(not triggered[0], "legend keyboard input does not trigger rematch")
	main.free()
	root.gui_embed_subwindows = old_embed

func test_review_keeps_history_error_clear_of_analysis_progress():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(1280, 800)
	var main = await _session(FakeTime.new())
	var review = main.review
	review.present(Game.new(), [], SETTINGS, "White wins by resignation (1-0)\nSpace for a rematch\nHistory: Could not save game")
	var result: Control = review.get_node("Margin/Content/Result")
	var progress: Control = review.get_node("Margin/Content/Progress")
	progress.show()
	await root.get_tree().process_frame
	await root.get_tree().process_frame
	assert_true(result.text.contains("History: Could not save game"), "save failures remain visible")
	assert_true(not result.text.contains("Space for a rematch"), "shortcut is not part of review summary")
	assert_true(result.global_position.y + result.size.y <= progress.global_position.y, "progress stays below the whole warning")
	main.free()
	root.size = old_size


# CLEAN-013: the review's palettes live in the shared theme, not in per-node overrides.
func test_review_cards_use_theme_variations():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var cards = review.get_node("Margin/Content/ReviewBody/Side/Summary/AccuracyCards")
	for side in ["White", "Black"]:
		var card: PanelContainer = cards.get_node(side + "Score")
		var tone := "Light" if side == "White" else "Dark"
		assert_eq(card.theme_type_variation, StringName("AccuracyCard" + tone), side + " card style")
		assert_true(not card.has_theme_stylebox_override("panel"), side + " card has no inline style")
		var value: Label = card.get_node("Value")
		assert_eq(value.theme_type_variation, StringName("AccuracyValue" + tone), side + " value style")
		assert_true(not value.has_theme_color_override("font_color") and not value.has_theme_font_size_override("font_size"), side + " value has no inline palette")
	var empty: Panel = review.get_node("Margin/Content/ReviewBody/Side/UnanalysedNotice/NoticeCard")
	assert_eq(empty.theme_type_variation, &"EmptyAnalysisCard")
	assert_true(not empty.has_theme_stylebox_override("panel"), "empty-analysis card has no inline style")
	main.free()


func test_eval_score_stays_readable_on_either_colour():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var game = Game.new()
	game.play("e2e4")
	var black := SETTINGS.duplicate()
	black.colour = "b"
	review.present(game, [180000], black, "")
	var bar: Control = review.get_node("Margin/Content/ReviewBody/EvalBar")
	bar.size = Vector2(28, 680)
	var score: Label = bar.get_node("Score")
	# Black to move: +820 for black is -8.2 for white; the score sits on black's part at black's end.
	review.receive_position(1, {"pv": [{"cp": 0, "moves": ["e7e5"]}]})
	assert_eq(score.get_theme_color("font_color"), Color("141412"), "flipped, even: the score is at white's end, on white, so it is dark")
	review.receive_position(1, {"pv": [{"cp": 820, "moves": ["e7e5"]}]})
	assert_eq(score.get_theme_color("font_color"), Color("ece9e4"), "flipped, black far ahead: the score is on black's part, so it is light")
	review._board_view.flipped = false
	review._update_eval_bar()
	assert_eq(score.get_theme_color("font_color"), Color("ece9e4"), "unflipped, black far ahead: still on black's part, so it is light")
	main.free()


func test_eval_score_sits_at_the_end_of_the_side_ahead():
	var main = await _session(FakeTime.new())
	var review = main.get_node("Review")
	var game = Game.new()
	game.play("e2e4")
	review.present(game, [180000], SETTINGS, "")
	var bar: Control = review.get_node("Margin/Content/ReviewBody/EvalBar")
	bar.size = Vector2(28, 680)
	var score: Label = bar.get_node("Score")
	# Black to move, so the engine's cp is black's view: -360 is +3.6 for white.
	for case in [[-360, false, true, "white ahead"], [-360, true, false, "white ahead, flipped"],
			[360, false, false, "black ahead"], [360, true, true, "black ahead, flipped"],
			[0, false, true, "level"], [0, true, false, "level, flipped"]]:
		review._board_view.flipped = case[1]
		review.receive_position(1, {"pv": [{"cp": case[0], "moves": ["e7e5"]}]})
		var middle := score.position.y + score.size.y / 2
		assert_eq(middle > bar.size.y / 2, case[2], "%s: score at the %s end" % [case[3], "bottom" if case[2] else "top"])
		var white_ahead: bool = case[0] <= 0
		assert_eq(score.get_theme_color("font_color"), Color("141412") if white_ahead else Color("ece9e4"), case[3] + ": readable on its part")
	review._board_view.flipped = false
	review.receive_position(1, {"pv": [{"mate": -2, "moves": ["e7e5"]}]})
	assert_true(score.text == "+M2" and score.position.y > bar.size.y / 2, "mate for white sits at white's end")
	main.free()


func test_compact_review_keeps_unanalysed_card_and_exit_readable():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(800, 600)
	var main = await _session(FakeTime.new())
	var repertoire = preload("res://bot/repertoire.gd").new()
	assert_eq(repertoire.parse("1. e4 e5 2. Nf3 Nc6 *", "w"), "")
	var game = Game.new()
	for move in ["e2e4", "e7e5", "d2d4"]:
		game.play(move)
	main.review.present(game, [180000, 180000, 180000], SETTINGS, "", [], repertoire.lines, true)
	main.review.present_history("user://pr35-missing-game.pgn", "user://pr35-missing-analysis.json", false)
	for i in 3:
		await Engine.get_main_loop().process_frame
	var side = main.review.get_node("Margin/Content/ReviewBody/Side")
	var notice: Label = side.get_node("UnanalysedNotice")
	var description: Label = notice.get_node("AnalysisDescription")
	var title_bottom: float = notice.global_position.y + notice.get_theme_stylebox("normal").content_margin_top + notice.get_line_count() * notice.get_line_height()
	assert_true(description.global_position.y >= title_bottom, "the description starts below the wrapped title")
	assert_true(description.get_global_rect().end.y <= side.get_node("Analyze").global_position.y, "the description ends above Analyze")
	var tree: Tree = side.get_node("Moves")
	var rows: Array = tree.get_root().get_children()
	var exit_row: TreeItem = rows[2]
	assert_true(exit_row.get_text(1).begins_with("Left repertoire"), "fixture has an exit row")
	var text_width := tree.get_theme_font("font").get_string_size(exit_row.get_text(1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 30
	var fits := text_width <= tree.get_column_width(1) + tree.get_column_width(2)
	assert_true(fits or tree.get_item_area_rect(exit_row, 1).size.y > tree.get_item_area_rect(rows[0], 1).size.y, "the exit callout fits or wraps without eliding the expected move")
	main.free()
	root.size = old_size


func test_compact_analysis_progress_keeps_title_and_count_apart():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	root.size = Vector2i(800, 600)
	var main = await _session(FakeTime.new())
	var game = Game.new()
	for move in ["e2e4", "e7e5", "g1f3", "b8c6"]:
		game.play(move)
	main.review.present(game, [180000, 180000, 180000, 180000], SETTINGS, "")
	main.review.get_node("Margin/Content/Progress").show()
	for i in 3:
		await Engine.get_main_loop().process_frame
	var title: Label = main.review.get_node("Margin/Content/ProgressTitle")
	var count: Label = main.review.get_node("Margin/Content/ProgressText")
	var title_end: float = title.global_position.x + title.get_theme_font("font").get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x
	var count_start: float = count.global_position.x + count.size.x - count.get_theme_font("font").get_string_size(count.text, HORIZONTAL_ALIGNMENT_LEFT, -1, count.get_theme_font_size("font_size")).x
	assert_true(count.global_position.y >= title.global_position.y + title.size.y or count_start >= title_end + 8, "the move count does not run into the title")
	main.free()
	root.size = old_size


func test_late_analysis_error_is_laid_out_in_the_card():
	var root = Engine.get_main_loop().root
	var old_size: Vector2i = root.size
	for window_size in [Vector2i(1280, 800), Vector2i(800, 600)]:
		root.size = window_size
		var main = await _session(FakeTime.new())
		var game = Game.new()
		game.play("e2e4")
		main.review.present(game, [180000], SETTINGS, "")
		main.review.get_node("Margin/Content/Progress").show()
		for i in 3:
			await Engine.get_main_loop().process_frame
		main.review._analysis_error("Stockfish stopped")
		await Engine.get_main_loop().process_frame
		var error: Label = main.review.get_node("Margin/Content/AnalysisError")
		var side: Control = main.review.get_node("Margin/Content/ReviewBody/Side")
		assert_true(error.visible and absf(error.size.x - side.size.x) < 1, "the error spans the side column at %s" % window_size)
		assert_true(absf(error.global_position.x - side.global_position.x) < 1, "the error starts at the column's edge at %s" % window_size)
		main.free()
	root.size = old_size


func test_playing_a_different_move_starts_a_side_line_under_the_branch():
	var main = await _session(FakeTime.new())
	var review = main.review
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	review._show_ply(1)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_true(board.play("c7c5"))
	assert_eq(review._ply, 1)
	assert_eq(review._line_moves, PackedStringArray(["c7c5"]))
	assert_true(review._move_rows[0].get_next() == review._line_rows[0], "line follows branch")
	main.free()
func test_side_line_navigation_replacement_and_game_invariants():
	var main = await _session(FakeTime.new())
	var review = main.review
	var game = Game.new()
	for move in ["e2e4", "e7e5", "g1f3", "b8c6"]:
		game.play(move)
	review.present(game, [180000, 180000, 180000, 180000], SETTINGS, "")
	review.size = Vector2(1280, 800)
	review._resize_classes()
	review.receive_position(1, {"pv": [{"cp": 20, "moves": ["e7e5"]}], "best_move": "e7e5"})
	review._show_ply(1)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	var side = review.get_node("Margin/Content/ReviewBody/Side")
	var summary: String = side.get_node("Summary").text
	var pgn: String = review._pgn
	var graph = side.get_node("EvalGraph")
	assert_eq(board.best_move_arrow, "e7e5")
	assert_true(board.play("e7e5"))
	assert_eq(review._ply, 2, "playing the game move advances without branching")
	assert_true(not review._line_active)
	review._show_ply(1)
	assert_true(board.play("c7c5"))
	assert_eq(review._ply, 1)
	assert_eq(review._line_moves, PackedStringArray(["c7c5"]))
	assert_true(review._move_rows[0].get_next() == review._line_rows[0], "line follows its branch row")
	assert_true(side.get_node("ClassToggle").visible and not side.get_node("Counts").visible)
	assert_eq(board.best_move_arrow, "")
	assert_eq(board.review_arrow, "e7e5", "stored before-position is already settled")
	assert_true(board.review_icon == null)
	assert_eq(review.get_node("Margin/Content/ReviewBody/EvalBar/Score").text, "")
	assert_eq(graph.current_ply, 1)
	assert_eq(side.get_node("Summary").text, summary)
	assert_eq(review._pgn, pgn)
	assert_true(board.play("g1f3"))
	review._step(-1)
	assert_eq(review._line_index, 1)
	assert_true(board.play("b1c3"))
	assert_eq(review._line_moves, PackedStringArray(["c7c5", "b1c3"]))
	review._step(-1)
	review._step(-1)
	review._step(-1)
	assert_eq(review._line_index, 0)
	review._step(1)
	assert_true(board.play("b1c3"), "replaying the next line move advances")
	review._step(1)
	assert_eq(review._line_index, 2)
	review._back_to_game()
	assert_true(not review._line_active and side.get_node("Counts").visible)
	assert_eq(board.game.moves, PackedStringArray(["e2e4"]))
	assert_eq(board.best_move_arrow, "e7e5")
	assert_eq(game.moves, PackedStringArray(["e2e4", "e7e5", "g1f3", "b8c6"]))
	main.free()


func test_side_line_exit_paths_and_live_settings():
	var main = await _session(FakeTime.new())
	var review = main.review
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	var side = review.get_node("Margin/Content/ReviewBody/Side")
	review.receive_position(0, {"best_move": "e2e4"})
	review._show_ply(0)
	main.preferences.set_value("best_move_arrow", false)
	assert_eq(board.best_move_arrow, "")
	main.preferences.set_value("best_move_arrow", true)
	assert_eq(board.best_move_arrow, "e2e4")
	main.preferences.set_value("click_click", true)
	main.preferences.set_value("auto_queen", "on")
	main.preferences.set_value("legal_dots", false)
	main.preferences.set_value("animation_ms", 200)
	assert_true(board.click_click and board.auto_queen == "on" and not board.show_targets)
	assert_eq(board.slide_seconds, 0.2)
	assert_true(board.play("d2d4"))
	var flip := InputEventKey.new()
	flip.pressed = true
	flip.keycode = KEY_F
	var old_flip: bool = board.flipped
	review._input(flip)
	assert_true(board.flipped != old_flip)
	review._line_rows[-1].select(1)
	side.get_node("Moves").item_selected.emit()
	await Engine.get_main_loop().process_frame
	assert_true(not review._line_active and review._ply == 0, "Back to game row")
	assert_true(board.play("d2d4"))
	side.get_node("EvalGraph").ply_selected.emit(2)
	assert_true(not review._line_active and review._ply == 2)
	review._show_ply(0)
	assert_true(board.play("d2d4"))
	side.get_node("Navigation/Last").pressed.emit()
	assert_true(not review._line_active and review._ply == 2)
	review._show_ply(0)
	assert_true(board.play("d2d4"))
	side.get_node("Navigation/First").pressed.emit()
	assert_true(not review._line_active and review._ply == 0)
	assert_true(board.play("d2d4"))
	review._move_rows[0].select(1)
	side.get_node("Moves").item_selected.emit()
	await Engine.get_main_loop().process_frame
	assert_true(not review._line_active and review._ply == 1, "clicking a game move")
	review._show_ply(0)
	assert_true(board.play("d2d4"))
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	review._from_history = true
	var returned := [false]
	review.back_history_requested.connect(func(): returned[0] = true)
	review._input(escape)
	assert_true(not review._line_active and review._ply == 0 and not returned[0])
	review._input(escape)
	assert_true(returned[0])
	main.free()


func test_played_review_moves_keep_their_animation_until_finished():
	var main = await _session(FakeTime.new())
	var review = main.review
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	main.preferences.set_value("animation_ms", 500)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	review._show_ply(0)
	assert_true(board.play("e2e4"))
	assert_eq(board._slide_to, "e4", "game continuation is animating")
	review._show_ply(0)
	assert_true(board.play("d2d4"))
	assert_eq(board._slide_to, "d4", "first side-line move is animating")
	assert_true(board.play("d7d5"))
	assert_eq(board._slide_to, "d5", "side-line continuation is animating")
	await Engine.get_main_loop().create_timer(0.65).timeout
	assert_eq(board._slide_to, "", "animation eventually finishes")
	main.free()


func _review_mouse_button(root: Window, at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.pressed = down
	event.position = at
	root.push_input(event)
	await Engine.get_main_loop().process_frame


func _review_mouse_motion(root: Window, at: Vector2, held := false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	root.push_input(event)
	await Engine.get_main_loop().process_frame


func test_review_board_accepts_viewport_drag_and_click_click():
	var root: Window = Engine.get_main_loop().root
	var old_size := root.size
	root.size = Vector2i(1280, 800)
	var main = await _session(FakeTime.new())
	var review = main.review
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	for click_click in [false, true]:
		main.preferences.set_value("click_click", click_click)
		for move in ["d2d4", "e2e4"]:
			review._show_ply(0)
			await Engine.get_main_loop().process_frame
			await Engine.get_main_loop().process_frame
			var start: Vector2 = board.global_position + board._centre(move.substr(0, 2))
			var finish: Vector2 = board.global_position + board._centre(move.substr(2, 2))
			await _review_mouse_motion(root, start)
			await _review_mouse_button(root, start, true)
			if click_click:
				await _review_mouse_button(root, start, false)
				await _review_mouse_motion(root, finish)
				await _review_mouse_button(root, finish, true)
			else:
				await _review_mouse_motion(root, finish, true)
			await _review_mouse_button(root, finish, false)
			assert_eq(board.game.moves, PackedStringArray([move]), "%s via click-click=%s" % [move, click_click])
			assert_eq(review._line_active, move == "d2d4", "only the alternative starts a line")
			assert_eq(review._ply, 0 if move == "d2d4" else 1, "game continuation advances")
	main.free()
	root.size = old_size


func _review_key(root: Window, key: Key, ctrl := false) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.ctrl_pressed = ctrl
	event.pressed = true
	root.push_input(event)
	await Engine.get_main_loop().process_frame


func test_settings_over_review_controls_arrow_and_owns_keyboard():
	var root: Window = Engine.get_main_loop().root
	var old_size := root.size
	root.size = Vector2i(1280, 800)
	var main = await _session(FakeTime.new())
	var review = main.review
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	review.receive_position(0, {"best_move": "e2e4"})
	review._show_ply(0)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	var panel = main.settings_screen.get_node("Panel")
	var form = panel.get_node("Center/Box/Form")
	var arrow_box: CheckBox
	for i in range(0, form.get_child_count(), 2):
		if form.get_child(i).text == "Best move arrow":
			arrow_box = form.get_child(i + 1)
	assert_true(arrow_box != null, "arrow row exists")
	# Observe rematch requests without starting a new game during the keyboard test.
	for connection in review.rematch_requested.get_connections():
		review.rematch_requested.disconnect(connection.callable)
	for in_line in [false, true]:
		if in_line:
			assert_true(board.play("d2d4"))
		await _review_key(root, KEY_COMMA, true)
		assert_true(panel.visible, "Ctrl+, opens Settings over Review, line=%s" % in_line)
		# Continue testing keyboard ownership even if opening failed.
		if not panel.visible:
			panel.show()
		await Engine.get_main_loop().process_frame
		await Engine.get_main_loop().process_frame
		var at: Vector2 = arrow_box.global_position + arrow_box.size / 2
		await _review_mouse_motion(root, at)
		await _review_mouse_button(root, at, true)
		await _review_mouse_button(root, at, false)
		assert_eq(main.preferences.get_value("best_move_arrow"), in_line, "real row toggles setting")
		assert_eq(board.best_move_arrow, "", "arrow clears in the game or remains absent in a line")
		var flipped: bool = board.flipped
		var ply: int = review._ply
		var line_index: int = review._line_index
		var rematches := [0]
		var on_rematch := func(): rematches[0] += 1
		review.rematch_requested.connect(on_rematch)
		for key in [KEY_F, KEY_LEFT, KEY_RIGHT, KEY_SPACE]:
			await _review_key(root, key)
		assert_eq(board.flipped, flipped, "F stays with Settings")
		assert_eq(review._ply, ply, "arrows stay with Settings")
		assert_eq(review._line_index, line_index, "line cursor stays with Settings")
		assert_eq(rematches[0], 0, "Space stays with Settings")
		review.rematch_requested.disconnect(on_rematch)
		await _review_key(root, KEY_ESCAPE)
		assert_true(not panel.visible, "first Esc closes Settings")
		assert_eq(review._line_active, in_line, "first Esc preserves the line")
		if in_line:
			await _review_key(root, KEY_ESCAPE)
			assert_true(not review._line_active, "second Esc exits the line")
			assert_eq(board.best_move_arrow, "e2e4", "updated setting appears on returning to game")
	main.free()
	root.size = old_size


func test_settings_remain_available_in_review_after_focused_game():
	var root: Window = Engine.get_main_loop().root
	var old_size := root.size
	root.size = Vector2i(1280, 800)
	var time := FakeTime.new()
	var main = await _session(time)
	var panel = main.settings_screen.get_node("Panel")
	await _review_key(root, KEY_F11)
	assert_true(main.focus, "game enters focus mode")
	await _review_key(root, KEY_COMMA, true)
	assert_true(not panel.is_visible_in_tree(), "Settings stays unavailable during focused play")
	main.board_view.play("f2f3")
	main._on_maia_move("e7e5")
	main.board_view.play("g2g4")
	main._on_maia_move("d8h4")
	await Engine.get_main_loop().process_frame
	var open_review = main.board_view.get_node("GameOver/Panel/Content/Review")
	var at: Vector2 = open_review.get_global_rect().get_center()
	await _review_mouse_motion(root, at)
	await _review_mouse_button(root, at, true)
	await _review_mouse_button(root, at, false)
	var review = main.review
	assert_true(review.visible and main.focus, "result card opens Review without clearing focus")
	review.receive_position(0, {"best_move": "e2e4"})
	review.get_node("Margin/Content/ReviewBody/Side/Navigation/First").pressed.emit()
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_eq(board.best_move_arrow, "e2e4", "stored arrow is present before opening Settings")
	var form = panel.get_node("Center/Box/Form")
	var arrow_box: CheckBox
	for i in range(0, form.get_child_count(), 2):
		if form.get_child(i).text == "Best move arrow":
			arrow_box = form.get_child(i + 1)
	assert_true(arrow_box != null, "arrow row exists")
	var played_game = main.board_view.game
	for in_line in [false, true]:
		if in_line:
			assert_true(board.play("d2d4"))
		await _review_key(root, KEY_COMMA, true)
		assert_true(panel.is_visible_in_tree(), "Ctrl+, opens Settings after focused play, line=%s" % in_line)
		if not panel.is_visible_in_tree() or arrow_box == null:
			continue
		await Engine.get_main_loop().process_frame
		at = arrow_box.get_global_rect().get_center()
		await _review_mouse_motion(root, at)
		await _review_mouse_button(root, at, true)
		await _review_mouse_button(root, at, false)
		assert_eq(main.preferences.get_value("best_move_arrow"), false, "real checkbox turns the arrow off")
		assert_eq(board.best_move_arrow, "", "arrow clears immediately")
		var flipped: bool = board.flipped
		var moves: PackedStringArray = board.game.moves.duplicate()
		for key in [KEY_F, KEY_LEFT, KEY_RIGHT]:
			await _review_key(root, key)
		# Direction keys can move Settings focus to another row.
		arrow_box.grab_focus()
		await _review_key(root, KEY_SPACE)
		var release := InputEventKey.new()
		release.keycode = KEY_SPACE
		root.push_input(release)
		await Engine.get_main_loop().process_frame
		assert_true(review.visible and main.board_view.game == played_game, "Space stays with Settings")
		assert_eq(board.flipped, flipped, "F stays with Settings")
		assert_eq(board.game.moves, moves, "arrows stay with Settings")
		assert_eq(main.preferences.get_value("best_move_arrow"), true, "Space turns the focused checkbox back on")
		assert_eq(board.best_move_arrow, "" if in_line else "e2e4", "arrow follows the checkbox immediately")
		await _review_key(root, KEY_ESCAPE)
		assert_true(not panel.visible, "first Esc closes Settings")
		assert_eq(review._line_active, in_line, "first Esc preserves the side line")
		if in_line:
			await _review_key(root, KEY_ESCAPE)
			assert_true(not review._line_active, "second Esc returns to the game")
			assert_eq(board.best_move_arrow, "e2e4")
	# Both focus transitions must retain Settings access while Review is visible.
	for focused in [false, true]:
		await _review_key(root, KEY_F11)
		assert_eq(main.focus, focused)
		await _review_key(root, KEY_COMMA, true)
		assert_true(panel.is_visible_in_tree(), "Settings opens in Review with focus=%s" % focused)
		if panel.is_visible_in_tree():
			await _review_key(root, KEY_ESCAPE)
	# Rematching must reinstate the focused game's shortcut restriction.
	await _review_key(root, KEY_SPACE)
	await _wait_start(main)
	assert_true(main.focus and not review.visible, "rematch keeps focused gameplay")
	assert_true(main.board_view.game != played_game)
	await _review_key(root, KEY_COMMA, true)
	assert_true(not panel.is_visible_in_tree(), "Settings stays unavailable after a focused rematch")
	main.free()
	root.size = old_size


func test_settings_open_in_review_while_focused_draw_notice_is_visible():
	var root: Window = Engine.get_main_loop().root
	var old_size := root.size
	root.size = Vector2i(1280, 800)
	var time := FakeTime.new()
	var main = await _session(time)
	await _review_key(root, KEY_F11)
	assert_true(main.focus, "game enters focus mode")
	assert_true(main.board_view.play("e2e4"))
	var at: Vector2 = main.draw_button.get_global_rect().get_center()
	await _review_mouse_motion(root, at)
	await _review_mouse_button(root, at, true)
	await _review_mouse_button(root, at, false)
	assert_true(main._draw_offered, "real Offer draw button sends the offer")
	main.maia.evaluation = -2.0
	main._on_maia_move("e7e5")
	assert_eq(main.board_view.game.reason, "agreement")
	assert_true(main.draw_notice.is_visible_in_tree(), "agreement notice appears in focus")
	await Engine.get_main_loop().process_frame
	var open_review = main.board_view.get_node("GameOver/Panel/Content/Review")
	at = open_review.get_global_rect().get_center()
	await _review_mouse_motion(root, at)
	await _review_mouse_button(root, at, true)
	await _review_mouse_button(root, at, false)
	var review = main.review
	assert_true(review.visible and main.focus, "result card opens Review in focus mode")
	review.receive_position(0, {"best_move": "e2e4"})
	review.get_node("Margin/Content/ReviewBody/Side/Navigation/First").pressed.emit()
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_eq(board.best_move_arrow, "e2e4", "stored arrow is present")
	var panel = main.settings_screen.get_node("Panel")
	var form = panel.get_node("Center/Box/Form")
	var arrow_box: CheckBox
	for i in range(0, form.get_child_count(), 2):
		if form.get_child(i).text == "Best move arrow":
			arrow_box = form.get_child(i + 1)
	assert_true(arrow_box != null, "arrow row exists")
	for in_line in [false, true]:
		if in_line:
			assert_true(board.play("d2d4"))
		assert_true(main.draw_notice.is_visible_in_tree() and main.draw_notice_timer.time_left > 0,
				"shortcut is tested before the notice expires, line=%s" % in_line)
		await _review_key(root, KEY_COMMA, true)
		assert_true(panel.is_visible_in_tree(), "Ctrl+, opens Settings during the draw notice, line=%s" % in_line)
		if not panel.is_visible_in_tree() or arrow_box == null:
			continue
		await Engine.get_main_loop().process_frame
		for enabled in [false, true]:
			at = arrow_box.get_global_rect().get_center()
			await _review_mouse_motion(root, at)
			await _review_mouse_button(root, at, true)
			await _review_mouse_button(root, at, false)
			assert_eq(main.preferences.get_value("best_move_arrow"), enabled, "real checkbox toggles setting")
			assert_eq(board.best_move_arrow, "e2e4" if enabled and not in_line else "",
					"arrow follows the checkbox immediately and stays absent in a line")
		await _review_key(root, KEY_ESCAPE)
		assert_true(not panel.visible, "Esc closes Settings")
		assert_eq(review._line_active, in_line, "closing Settings preserves the line")
		if in_line:
			await _review_key(root, KEY_ESCAPE)
			assert_true(not review._line_active, "second Esc returns to the game")
			assert_eq(board.best_move_arrow, "e2e4")
		assert_true(main.draw_notice.is_visible_in_tree() and main.draw_notice_timer.time_left > 0,
				"Settings leaves the live draw notice intact, line=%s" % in_line)
	main.free()
	root.size = old_size


func test_engine_lines_show_stored_white_scores_san_depth_and_compact_toggle():
	var root: Window = Engine.get_main_loop().root
	var old_size := root.size
	root.size = Vector2i(800, 600)
	var main = await _session(FakeTime.new())
	var review = main.review
	var game = Game.new()
	game.play("e2e4")
	review.present(game, [180000], SETTINGS, "")
	var side = review.get_node("Margin/Content/ReviewBody/Side")
	var block = side.get_node_or_null("EngineLines")
	assert_true(block != null, "engine block exists between graph and move list")
	if block == null:
		main.free()
		root.size = old_size
		return
	assert_true(not block.visible, "unknown game position hides the block")
	review.receive_position(1, {"best_move": "e7e5", "pv": [
		{"depth": 18, "cp": -80, "moves": ["e7e5", "g1f3", "b8c6"]},
		{"depth": 18, "cp": 120, "moves": ["c7c5", "g1f3"]}]})
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	assert_true(block.visible)
	assert_eq(block.get_child_count(), 2, "two rows also in compact")
	assert_true(side.get_node("EvalGraph").get_index() < block.get_index() and block.get_index() < side.get_node("Moves").get_index())
	assert_eq(block.get_node("Row1/Score").text, "+0.8")
	assert_eq(block.get_node("Row2/Score").text, "-1.2")
	assert_true(block.get_node("Row1/Score").get_theme_stylebox("normal").bg_color.get_luminance() > 0.5)
	assert_true(block.get_node("Row2/Score").get_theme_stylebox("normal").bg_color.get_luminance() < 0.3)
	assert_eq(block.get_node("Row1/Depth").text, "depth 18")
	assert_true(block.get_node("Row1/PV").get_parsed_text().contains("e5"), "PV uses SAN")
	side.get_node("ClassToggle").pressed.emit()
	assert_true(not block.visible, "class table hides the whole block")
	side.get_node("ClassToggle").pressed.emit()
	assert_true(block.visible)
	review.receive_position(1, {"pv": [{"depth": 20, "mate": -3, "moves": ["e7e5"]}]})
	assert_eq(block.get_node("Row1/Score").text, "M3")
	review._show_ply(0)
	assert_true(not block.visible, "navigating to unknown position clears stored lines")
	main.free()
	root.size = old_size


func test_live_engine_updates_only_shown_position_pauses_queue_and_restores_errors():
	var main = await _session(FakeTime.new())
	var review = main.review
	var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
	review.analysis_bridge_factory = func(): return bridge
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000, 180000], SETTINGS, "")
	main.analysis_queue.resume()
	review._analysis_error("earlier game error")
	review.receive_position(0, {"best_move": "e2e4", "pv": [{"cp": 0, "moves": ["e2e4"]}]})
	review._show_ply(0)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_true(board.play("d2d4"))
	var block = review.get_node("Margin/Content/ReviewBody/Side/EngineLines")
	assert_true(main.analysis_queue._paused, "exploring pauses the real queue")
	assert_eq(bridge.callbacks.size(), 1, "Review creates its own live search")
	assert_true(block.visible)
	assert_eq(block.get_node("Row1/PV").get_parsed_text(), "Stockfish is thinking…")
	assert_eq(block.get_node("Row2/PV").get_parsed_text(), "Stockfish is thinking…")
	if bridge.callbacks.is_empty():
		main.free()
		return
	bridge.callbacks[0].call("info depth 16 multipv 1 score cp -120 pv d7d5 c2c4")
	bridge.callbacks[0].call("info depth 16 multipv 2 score cp -80 pv g8f6 c2c4")
	assert_eq(block.get_node("Row1/Score").text, "+1.2")
	assert_eq(block.get_node("Row1/Depth").text, "depth 16")
	assert_eq(review.get_node("Margin/Content/ReviewBody/EvalBar/Score").text, "+1.2")
	assert_eq(board.best_move_arrow, "d7d5")
	main.preferences.set_value("best_move_arrow", false)
	assert_eq(board.best_move_arrow, "")
	main.preferences.set_value("best_move_arrow", true)
	assert_eq(board.best_move_arrow, "d7d5")
	_rev009_settle(bridge, "d7d5", -120, "g8f6", -80)
	assert_true(board.play("d7d5"))
	assert_eq(board.best_move_arrow, "", "position change clears old arrow at once")
	assert_eq(review.get_node("Margin/Content/ReviewBody/EvalBar/Score").text, "")
	bridge.callbacks[0].call("info depth 22 score cp 500 pv g8f6")
	assert_eq(block.get_node("Row1/PV").get_parsed_text(), "Stockfish is thinking…")
	bridge.callbacks[0].call("bestmove d7d5")
	bridge.callbacks[1].call("info depth 8 score cp 20 pv c2c4")
	assert_eq(board.best_move_arrow, "c2c4")
	bridge.error = "Stockfish stopped"
	bridge.stopped.emit()
	assert_eq(review.get_node("Margin/Content/AnalysisError").text, "Analysis: Stockfish stopped")
	assert_true(board.play("c2c4"), "engine failure leaves the side line usable")
	review._back_to_game()
	assert_true(not main.analysis_queue._paused, "Back to game resumes the queue")
	assert_eq(review.get_node("Margin/Content/AnalysisError").text, "Analysis: earlier game error")
	main.free()


func test_engine_line_click_plays_matching_game_prefix_and_replaces_side_continuation():
	var main = await _session(FakeTime.new())
	var review = main.review
	var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
	review.analysis_bridge_factory = func(): return bridge
	var game = Game.new()
	for move in ["e2e4", "e7e5", "g1f3"]:
		game.play(move)
	review.present(game, [180000, 180000, 180000], SETTINGS, "")
	review.receive_position(0, {"best_move": "e2e4", "pv": [{"depth": 12, "cp": 30, "moves": ["e2e4", "e7e5", "b1c3", "b8c6"]}]})
	review.receive_position(1, {"best_move": "e7e5", "pv": [{"cp": 0, "moves": ["e7e5"]}]})
	review.receive_position(2, {"best_move": "g1f3", "pv": [{"cp": 0, "moves": ["g1f3"]}]})
	review._show_ply(0)
	var block = review.get_node("Margin/Content/ReviewBody/Side/EngineLines")
	block.get_node("Row1/Score").pressed.emit()
	assert_eq(review._ply, 1, "chip plays only the first move")
	assert_true(not review._line_active)
	review._show_ply(0)
	block.get_node("Row1/PV").meta_clicked.emit("2")
	assert_eq(review._ply, 2, "matching prefix advances the game")
	assert_true(review._line_active)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_eq(Array(board.game.moves), ["e2e4", "e7e5", "b1c3"])
	assert_true(board.play("b8c6"))
	review._step(-1)
	# Finish the old search; only the last requested FEN starts next.
	bridge.callbacks[0].call("bestmove b8c6")
	bridge.callbacks.back().call("info depth 12 score cp -10 pv g8f6 d2d4")
	block.get_node("Row1/PV").meta_clicked.emit("1")
	assert_eq(Array(review._line_moves), ["b1c3", "g8f6", "d2d4"], "click replaces moves after the cursor")
	assert_eq(review._line_index, 3)
	main.free()


func test_terminal_engine_lines_have_one_message_and_never_search():
	var main = await _session(FakeTime.new())
	var review = main.review
	var bridges := []
	review.analysis_bridge_factory = func():
		var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
		bridges.append(bridge)
		return bridge
	review.present(Game.new(), [], SETTINGS, "")
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	for move in ["f2f3", "e7e5", "g2g4", "d8h4"]:
		assert_true(board.play(move))
	var block = review.get_node("Margin/Content/ReviewBody/Side/EngineLines")
	assert_eq(block.get_node("Row1/PV").get_parsed_text(), "Checkmate")
	assert_true(not block.get_node("Row1/Score").visible and not block.get_node("Row2").visible)
	assert_eq(bridges[0].stops, 0, "terminal move still needs the running prerequisite search")
	assert_true(not "position fen " + board.game.board.to_fen() in bridges[0].commands, "terminal position itself is never searched")
	review._back_to_game()
	# The scene's public board accepts explicit terminal FENs, as the core rules fixtures do.
	for case in [["7k/5Q2/6K1/8/8/8/8/8 b - - 0 1", "Stalemate"],
		["7k/8/8/8/8/8/8/K7 w - - 0 1", "Draw"],
		["7k/8/8/8/8/8/R7/K7 w - - 100 1", "Draw"]]:
		board.game = Game.new(case[0])
		review.receive_position(0, {"fen": case[0], "pv": []})
		assert_true(block.visible)
		assert_eq(block.get_node("Row1/PV").get_parsed_text(), case[1])
		assert_true(not block.get_node("Row1/Score").visible and not block.get_node("Row2").visible)
	assert_eq(bridges.size(), 1, "terminal positions never create another bridge")
	main.free()


func test_side_line_freezes_queued_game_progress_stop_works_and_rematch_keeps_pause():
	var queue_script = load("res://core/analysis_queue.gd")
	var runner = load("res://tests/test_analysis_queue.gd").FakeAnalyser.new()
	var path := "user://rev008-queue-%d.cfg" % Time.get_ticks_usec()
	var queue = queue_script.new(runner, path)
	var review = load("res://ui/review.tscn").instantiate()
	review.analysis_queue = queue
	review.analysis_bridge_factory = func(): return load("res://tests/test_live_analysis.gd").FakeBridge.new()
	Engine.get_main_loop().root.add_child(review)
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	review._queue_path = "fixture.pgn"
	queue.enqueue("fixture.pgn")
	runner.progress.emit(1, 2)
	var progress = review.get_node("Margin/Content/Progress")
	assert_true(progress.visible)
	assert_eq(progress.value, 50.0)
	review._show_ply(0)
	assert_true(review.get_node("Margin/Content/ReviewBody/BoardView").play("d2d4"))
	assert_true(progress.visible, "paused game's progress remains visible")
	assert_eq(progress.value, 50.0)
	assert_eq(queue.current(), "", "queue's real runner is cancelled")
	assert_eq(runner.starts.size(), 1, "no background restart during exploration")
	review._back_to_game()
	assert_eq(runner.starts.size(), 2, "leaving resumes the queued game")
	runner.progress.emit(1, 2)
	assert_true(review.get_node("Margin/Content/ReviewBody/BoardView").play("d2d4"))
	review.get_node("Margin/Content/StopAnalysis").pressed.emit()
	assert_eq(queue.pending(), [])
	assert_true(not progress.visible, "Stop still removes the paused game")
	review._back_to_game()
	review.free()
	queue.free()
	DirAccess.remove_absolute(path)
	var main = await _session(FakeTime.new())
	var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
	var stop_events: Array = bridge.stop_events
	main.review.analysis_bridge_factory = func(): return bridge
	main.review.present(game, [180000, 180000], SETTINGS, "")
	main.analysis_queue.resume()
	main.review._show_ply(0)
	assert_true(main.review.get_node("Margin/Content/ReviewBody/BoardView").play("d2d4"))
	main.review.get_node("Margin/Content/Actions/Rematch").pressed.emit()
	await _wait_start(main)
	assert_true(not main.review.visible)
	assert_eq(stop_events.size(), 1, "rematch releases the live engine")
	assert_true(main.analysis_queue._paused, "Review hide must preserve main's gameplay pause")
	main.free()


func test_stopping_direct_game_analysis_in_a_line_does_not_restart_it_on_exit():
	var main = await _session(FakeTime.new())
	var review = main.review
	review.analysis_queue = null
	var bridges := []
	review.analysis_bridge_factory = func():
		var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
		bridges.append(bridge)
		return bridge
	var game = Game.new()
	game.play("e2e4")
	review.present(game, [180000], SETTINGS, "")
	var path := "user://rev008-direct-%d.json" % Time.get_ticks_usec()
	review.open_analysis(path, false)
	bridges[0].callbacks[0].call("info depth 12 score cp -20 pv e7e5")
	bridges[0].callbacks[0].call("bestmove e7e5")
	var progress = review.get_node("Margin/Content/Progress")
	assert_eq(progress.value, 50.0)
	review._show_ply(0)
	assert_true(review.get_node("Margin/Content/ReviewBody/BoardView").play("d2d4"))
	assert_eq(progress.value, 50.0)
	assert_true(progress.visible)
	review.get_node("Margin/Content/StopAnalysis").pressed.emit()
	assert_true(not progress.visible)
	review._back_to_game()
	assert_eq(bridges.size(), 2, "Stop cancels resuming the game's direct analyser")
	assert_true(not progress.visible)
	main.free()
	DirAccess.remove_absolute(path)


func test_engine_pv_and_chip_accept_real_viewport_clicks_in_compact_layout():
	var root: Window = Engine.get_main_loop().root
	var old_size := root.size
	root.size = Vector2i(800, 600)
	var main = await _session(FakeTime.new())
	var review = main.review
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.analysis_bridge_factory = func(): return load("res://tests/test_live_analysis.gd").FakeBridge.new()
	review.present(game, [180000, 180000], SETTINGS, "")
	review.receive_position(0, {"pv": [{"depth": 20, "cp": 80, "moves": ["e2e4", "e7e5", "b1c3", "b8c6", "d2d4", "e5d4", "d1d4", "d7d6", "g1f3", "g8f6", "f1b5", "c8d7", "b5c6", "d7c6"]},
		{"depth": 20, "cp": 20, "moves": ["d2d4", "d7d5", "c2c4"]}]})
	for use_chip in [true, false]:
		review._show_ply(0)
		await Engine.get_main_loop().process_frame
		await Engine.get_main_loop().process_frame
		var block = review.get_node("Margin/Content/ReviewBody/Side/EngineLines")
		var pv: RichTextLabel = block.get_node("Row1/PV")
		assert_true(pv.get_parsed_text().ends_with("…"), "long PV is ellipsized")
		assert_true(block.get_global_rect().end.y <= review.get_node("Margin/Content/ReviewBody/Side/Moves").global_position.y)
		assert_true(block.get_node("Row2").is_visible_in_tree())
		var chip: Button = block.get_node("Row1/Score")
		var at: Vector2 = root.get_final_transform() * (chip.global_position + chip.size / 2) if use_chip else root.get_final_transform() * (pv.global_position + Vector2(5, 7))
		await _review_mouse_motion(root, at)
		await _review_mouse_button(root, at, true)
		await _review_mouse_button(root, at, false)
		assert_eq(review._ply, 1, "real click plays first engine move, chip=%s" % use_chip)
		assert_true(not review._line_active, "matching move stays in the game")
	main.free()
	root.size = old_size


func test_missing_live_engine_error_survives_stopping_the_queued_game():
	var runner = load("res://tests/test_analysis_queue.gd").FakeAnalyser.new()
	var queue_file := "user://rev008-error-queue-%d.cfg" % Time.get_ticks_usec()
	var queue = load("res://core/analysis_queue.gd").new(runner, queue_file)
	var review = load("res://ui/review.tscn").instantiate()
	review.analysis_queue = queue
	review.analysis_bridge_factory = func():
		var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
		bridge.starts = false
		bridge.error = "Stockfish is missing"
		return bridge
	Engine.get_main_loop().root.add_child(review)
	var game = Game.new()
	game.play("e2e4")
	review.present(game, [180000], SETTINGS, "")
	review._queue_path = "fixture.pgn"
	queue.enqueue("fixture.pgn")
	runner.progress.emit(1, 2)
	review._show_ply(0)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_true(board.play("d2d4"))
	var error = review.get_node("Margin/Content/AnalysisError")
	assert_true(error.visible)
	assert_eq(error.text, "Analysis: Stockfish is missing")
	assert_true(board.play("d7d5"), "exploration remains available without Stockfish")
	review.get_node("Margin/Content/StopAnalysis").pressed.emit()
	assert_true(error.visible, "stopping the game's analysis preserves the live engine's error")
	review._back_to_game()
	assert_true(not error.visible, "no pre-existing game error is restored")
	assert_true(not queue._paused)
	review.free()
	queue.free()
	DirAccess.remove_absolute(queue_file)


func _rev009_settle(bridge, first: String, cp: int, second: String, second_cp: int) -> void:
	bridge.callbacks.back().call("info depth 16 multipv 1 score cp %d nodes 3000000 pv %s" % [cp, first])
	bridge.callbacks.back().call("info depth 16 multipv 2 score cp %d nodes 3000000 pv %s" % [second_cp, second])


func test_exploration_after_stored_draw_searches_branch_without_changing_game_result():
	var main = await _session(FakeTime.new())
	var review = main.review
	for reason in ["agreement", "repetition"]:
		var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
		review.analysis_bridge_factory = func(): return bridge
		var game = Game.new()
		if reason == "agreement":
			game.play("e2e4")
			game.agree_draw()
		else:
			for move in ["g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8"]:
				assert_true(game.play(move))
			game.claim_draw()
		assert_eq(game.reason, reason)
		var clocks := []
		clocks.resize(game.moves.size())
		clocks.fill(180000)
		review.present(game, clocks, SETTINGS, "Draw")
		for i in game.moves.size():
			review.receive_position(i, {"pv": [{"cp": 0, "moves": [game.moves[i]]}], "best_move": game.moves[i]})
		review.receive_position(game.moves.size(), {"pv": [], "best_move": "", "terminal_score": 0})
		var stored: Array = review._positions.duplicate(true)
		var classes: Array = review._classes.duplicate(true)
		var pgn: String = review._pgn
		var branch: String = game.board.to_fen()
		var move: String = "c7c5" if reason == "agreement" else "e2e4"
		var alternative: String = "e7e5" if reason == "agreement" else "d2d4"
		var reply: String = "g1f3" if reason == "agreement" else "e7e5"
		var other_reply: String = "b1c3" if reason == "agreement" else "c7c5"
		var board = review.get_node("Margin/Content/ReviewBody/BoardView")
		assert_true(board.play(move), "stored draw still permits legal exploration")
		var after: String = board.game.board.to_fen()
		assert_true("position fen " + branch in bridge.commands, "a terminal game score cannot grade a continuation")
		assert_true(not "position fen " + after in bridge.commands, "branch analysis comes first")
		assert_true(board.review_icon == null)
		assert_eq(board.review_arrow, "")
		_rev009_settle(bridge, move, 0, alternative, -10)
		assert_eq(board.review_arrow, move)
		assert_true(board.review_icon == null, "after-position must also settle")
		bridge.callbacks.back().call("bestmove " + move)
		assert_true("position fen " + after in bridge.commands)
		_rev009_settle(bridge, reply, 0, other_reply, -10)
		assert_eq(board.review_icon, review._class_icon("Best"))
		assert_eq(board.review_square, move.substr(2, 2))
		assert_eq(review._line_rows[0].get_icon(1), review._class_icon("Best"))
		assert_eq(review._positions, stored, "live branch data never replaces the game's draw score")
		assert_eq(review._classes, classes)
		assert_eq(review._pgn, pgn)
		review._back_to_game()
		assert_eq(review._positions, stored)
		assert_eq(review._shown_engine_position().terminal_score, 0)
	main.free()


func test_side_class_matches_stored_game_class_and_stays_frozen():
	var main = await _session(FakeTime.new())
	var review = main.review
	var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
	review.analysis_bridge_factory = func(): return bridge
	var reference = Game.new()
	reference.play("e2e4")
	reference.play("c7c5")
	review.present(reference, [180000, 180000], SETTINGS, "")
	var data := [
		{"pv": [{"cp": 0, "moves": ["e2e4"]}, {"cp": -10, "moves": ["d2d4"]}], "best_move": "e2e4"},
		{"pv": [{"cp": 0, "moves": ["c7c5"]}, {"cp": -10, "moves": ["e7e5"]}], "best_move": "c7c5"},
		{"pv": [{"cp": 0, "moves": ["g1f3"]}, {"cp": -10, "moves": ["b1c3"]}], "best_move": "g1f3"}]
	review.receive_positions(data)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	var expected_icon: Texture2D = board.review_icon
	assert_eq(review._classes[1].class, "Best", "independent scripted reference")
	var game = Game.new()
	game.play("e2e4")
	game.play("e7e5")
	review.present(game, [180000, 180000], SETTINGS, "")
	review.receive_position(0, data[0])
	review.receive_position(1, data[1])
	review._show_ply(1)
	assert_true(board.play("c7c5"))
	assert_true(board.review_icon == null and review._line_rows[0].get_icon(1) == null, "pending class has no icon")
	_rev009_settle(bridge, "g1f3", 0, "b1c3", -10)
	assert_eq(board.review_icon, expected_icon, "same data gives the game's class")
	assert_eq(board.review_square, "c5")
	assert_eq(review._line_rows[0].get_icon(1), expected_icon, "class appears beside the line move")
	assert_eq(board.review_arrow, "c7c5", "green arrow uses settled before-position")
	bridge.callbacks.back().call("info depth 20 multipv 1 score cp 950 nodes 4000000 pv b1c3")
	assert_eq(board.review_icon, expected_icon, "later live score cannot change the class")
	var block = review.get_node("Margin/Content/ReviewBody/Side/EngineLines")
	var count: int = bridge.callbacks.size()
	review._step(-1)
	bridge.callbacks.back().call("bestmove b1c3")
	review._step(1)
	assert_eq(block.get_node("Row1/Depth").text, "depth 20", "return uses the latest live PV")
	assert_eq(board.best_move_arrow, "b1c3")
	bridge.callbacks.back().call("bestmove c7c5")
	assert_eq(bridge.callbacks.size(), count + 2, "navigation resumes live searches without redoing class prerequisites")
	bridge.callbacks.back().call("info depth 21 multipv 1 score cp -100 nodes 5000000 pv g1f3")
	assert_eq(block.get_node("Row1/Depth").text, "depth 21")
	assert_eq(board.best_move_arrow, "g1f3")
	assert_eq(board.review_icon, expected_icon, "class survives renewed live scores")
	assert_eq(review._line_rows[0].get_icon(1), expected_icon)
	assert_eq(board.review_arrow, "c7c5")
	main.free()


func test_unanalysed_side_line_settles_history_for_miss_and_prunes_replacements():
	var main = await _session(FakeTime.new())
	var review = main.review
	var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
	review.analysis_bridge_factory = func(): return bridge
	var game = Game.new()
	game.play("e2e4")
	game.play("g8f6")
	review.present(game, [180000, 180000], SETTINGS, "")
	review._show_ply(1)
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_true(board.play("e7e5"))
	var after: String = board.game.board.to_fen()
	var block = review.get_node("Margin/Content/ReviewBody/Side/EngineLines")
	assert_eq(board.review_arrow, "", "green arrow waits for its before-position")
	assert_true("position fen " + Pgn.START in bridge.commands, "missing predecessor is searched for Miss")
	assert_true(not "position fen " + after in bridge.commands, "prerequisites finish before shown position")
	_rev009_settle(bridge, "d2d4", 0, "g1f3", -10)
	bridge.callbacks.back().call("bestmove d2d4")
	assert_true("position fen " + review._positions[1].fen in bridge.commands, "unanalysed branch is searched")
	_rev009_settle(bridge, "d7d5", 700, "c7c5", 0)
	assert_eq(board.review_arrow, "d7d5")
	assert_true(board.review_icon == null, "after-position is still pending")
	assert_eq(block.get_node("Row1/PV").get_parsed_text(), "Stockfish is thinking…")
	bridge.callbacks.back().call("bestmove d7d5")
	assert_true("position fen " + after in bridge.commands)
	_rev009_settle(bridge, "g1f3", 300, "b1c3", 290)
	assert_eq(board.review_icon, review._class_icon("Miss"), "previous Blunder makes the missed win a Miss")
	assert_eq(review._line_rows[0].get_icon(1), review._class_icon("Miss"))
	assert_true(not review._positions[0].has("pv"), "temporary analysis never changes the game's stored data")
	var count: int = bridge.callbacks.size()
	review._step(-1)
	bridge.callbacks.back().call("bestmove g1f3")
	review._step(1)
	bridge.callbacks.back().call("bestmove d7d5")
	assert_eq(bridge.callbacks.size(), count + 2, "only shown positions restart; settled class prerequisites are reused")
	assert_eq(board.review_icon, review._class_icon("Miss"))
	review._step(-1)
	assert_true(board.play("c7c5"))
	assert_true(board.review_icon == null and review._line_rows[0].get_icon(1) == null, "overwriting removes the old class")
	assert_true(review._live_analysis.result(after).is_empty(), "overwritten FEN is discarded")
	bridge.callbacks.back().call("bestmove g1f3")
	_rev009_settle(bridge, "g1f3", 0, "b1c3", -10)
	assert_true(board.review_icon != null)
	review._back_to_game()
	assert_true(not review._line_active)
	main.free()


func test_terminal_side_move_settles_its_before_position_without_searching_mate():
	var main = await _session(FakeTime.new())
	var review = main.review
	var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
	review.analysis_bridge_factory = func(): return bridge
	var game = Game.new()
	for move in ["f2f3", "e7e5", "g2g4"]:
		game.play(move)
	review.present(game, [180000, 180000, 180000], SETTINGS, "")
	for i in 3:
		var best: String = ["f2f3", "e7e5", "g2g4"][i]
		review.receive_position(i, {"best_move": best, "pv": [{"cp": 0, "moves": [best]}]})
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	assert_true(board.play("d8h4"))
	var block = review.get_node("Margin/Content/ReviewBody/Side/EngineLines")
	assert_eq(block.get_node("Row1/PV").get_parsed_text(), "Checkmate")
	assert_true(not "position fen " + board.game.board.to_fen() in bridge.commands, "terminal after-position needs no engine search")
	assert_true("position fen " + review._positions[3].fen in bridge.commands, "mate still needs its unsettled before-position")
	if not bridge.callbacks.is_empty():
		_rev009_settle(bridge, "d8h4", 1000, "g8f6", 900)
		assert_eq(board.review_icon, review._class_icon("Best"))
		assert_eq(board.review_square, "h4")
		assert_eq(board.review_arrow, "d8h4")
		assert_eq(bridge.stops, 1, "release the process after terminal prerequisites finish")
	main.free()


func test_fast_side_line_waits_for_required_positions_and_classes_arrive_in_order():
	var main = await _session(FakeTime.new())
	var review = main.review
	var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
	review.analysis_bridge_factory = func(): return bridge
	review.present(Game.new(), [], SETTINGS, "")
	var board = review.get_node("Margin/Content/ReviewBody/BoardView")
	for move in ["d2d4", "d7d5", "c2c4"]:
		assert_true(board.play(move))
	var block = review.get_node("Margin/Content/ReviewBody/Side/EngineLines")
	assert_eq(bridge.callbacks.size(), 1, "keep finishing the first required position across rapid moves")
	assert_true(board.review_icon == null and board.review_arrow.is_empty())
	_rev009_settle(bridge, "d2d4", 0, "e2e4", -10)
	assert_true(board.review_icon == null and board.review_arrow.is_empty())
	assert_eq(block.get_node("Row1/PV").get_parsed_text(), "Stockfish is thinking…")
	bridge.callbacks.back().call("bestmove d2d4")
	_rev009_settle(bridge, "d7d5", 0, "g8f6", -10)
	assert_eq(review._line_rows[0].get_icon(1), review._class_icon("Best"))
	assert_true(review._line_rows[1].get_icon(1) == null and board.review_icon == null)
	bridge.callbacks.back().call("bestmove d7d5")
	_rev009_settle(bridge, "c2c4", 0, "g1f3", -10)
	assert_eq(review._line_rows[1].get_icon(1), review._class_icon("Best"))
	assert_eq(board.review_arrow, "c2c4")
	assert_true(board.review_icon == null, "shown after-position still needs settlement")
	bridge.callbacks.back().call("bestmove c2c4")
	_rev009_settle(bridge, "e7e6", 0, "g8f6", -10)
	assert_eq(board.review_icon, review._class_icon("Best"))
	assert_eq(board.review_square, "c4")
	assert_eq(review._line_rows[2].get_icon(1), review._class_icon("Best"))
	main.free()


func test_side_line_preserves_book_and_repertoire_context_from_game_prefix():
	var main = await _session(FakeTime.new())
	var review = main.review
	var book = load("res://bot/book.gd").new()
	book.load_tsv("eco\tname\tpgn\nB20\tFixture\t1. e4 c5\n")
	assert_eq(book.entries.size(), 1)
	var settings := SETTINGS.duplicate()
	settings.colour = "b"
	for label in ["Book", "Repertoire"]:
		var bridge = load("res://tests/test_live_analysis.gd").FakeBridge.new()
		review.analysis_bridge_factory = func(): return bridge
		var game = Game.new()
		game.play("e2e4")
		game.play("e7e5")
		review.present(game, [180000, 180000], settings, "", book.entries,
				book.entries if label == "Repertoire" else [], label == "Repertoire")
		review.receive_position(0, {"best_move": "e2e4", "pv": [{"cp": 0, "moves": ["e2e4"]}]})
		review.receive_position(1, {"best_move": "d7d5", "pv": [
			{"cp": 0, "moves": ["d7d5"]}, {"cp": -10, "moves": ["g8f6"]}]})
		review._show_ply(1)
		var board = review.get_node("Margin/Content/ReviewBody/BoardView")
		assert_true(board.play("c7c5"))
		_rev009_settle(bridge, "g1f3", 400, "b1c3", 390)
		assert_eq(board.review_icon, review._class_icon(label), "opening mark overrides the scripted Blunder")
		assert_eq(review._line_rows[0].get_icon(1), review._class_icon(label))
		review._back_to_game()
	main.free()

func test_result_change_shows_link_and_adds_position_to_course():
	var main = await _session(FakeTime.new())
	var review = main.review
	var fen := "4k3/8/8/8/4p3/R7/7r/4K3 w - - 0 1"
	var game := Game.new(fen)
	assert_true(game.play("a3a4"))
	var probe = preload("res://tests/test_grader.gd").FakeProbe.new()
	probe.answers[fen] = {"ok": true, "result": "draw"}
	probe.answers[game.board.to_fen()] = {"ok": true, "result": "win"}
	var path := "user://review_from_game_%d.json" % Time.get_ticks_usec()
	var course = load("res://core/course.gd").new(path)
	var unit := {"id": "rook-endgames", "title": "Rook endgames", "default_line_length": 3, "positions": []}
	assert_true(review.get("own_game_probe") != null or "own_game_probe" in review, "review accepts a probe")
	if "own_game_probe" in review:
		review.own_game_probe = probe
		review.own_game_course = course
		review.own_game_unit = unit
		var opened := []
		review.unit_requested.connect(func(request): opened.append(request))
		review.present(game, [180000], SETTINGS, "")
		await Engine.get_main_loop().process_frame
		var list: Tree = review.get_node("Margin/Content/ReviewBody/Side/Moves")
		var rows := list.get_root().get_children()
		assert_eq(rows.size(), 2)
		if rows.size() == 2:
			var marker: TreeItem = rows[1]
			assert_true(marker.get_text(1).contains("this move turned draw into loss"))
			assert_true(marker.get_text(1).contains("Practise in Rook endgames"))
			assert_true(marker.get_expand_right(1))
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = true
			click.position = list.get_item_area_rect(marker, 1).get_center()
			list.gui_input.emit(click)
			assert_eq(opened, [unit])
		var saved: Array = course.practice_positions(unit)
		assert_eq(saved.size(), 1)
		if saved.size() == 1:
			assert_eq(saved[0].fen, fen)
			assert_eq(saved[0].goal, "hold")
			assert_eq(saved[0].side, "w")
			assert_eq(saved[0].line_length, 3)
	DirAccess.remove_absolute(path)
	main.free()

func test_practice_marker_is_reachable_and_activates_by_keyboard():
	var root: Window = Engine.get_main_loop().root
	var old_size := root.size
	root.size = Vector2i(1280, 800)
	var main = await _session(FakeTime.new())
	var review = main.review
	var fen := "4k3/8/8/8/4p3/R7/7r/4K3 w - - 0 1"
	var game := Game.new(fen)
	game.play("a3a4")
	var probe = preload("res://tests/test_grader.gd").FakeProbe.new()
	probe.answers[fen] = {"ok": true, "result": "draw"}
	probe.answers[game.board.to_fen()] = {"ok": true, "result": "win"}
	var path := "user://review_keyboard_%d.json" % Time.get_ticks_usec()
	var course = load("res://core/course.gd").new(path)
	var unit := {"id": "rook-endgames", "title": "Rook endgames", "default_line_length": 3, "positions": []}
	review.own_game_probe = probe
	review.own_game_course = course
	review.own_game_unit = unit
	var opened := []
	review.unit_requested.connect(func(request): opened.append(request))
	review.present(game, [180000], SETTINGS, "")
	await Engine.get_main_loop().process_frame
	var list: Tree = review.get_node("Margin/Content/ReviewBody/Side/Moves")
	var rows := list.get_root().get_children()
	assert_eq(rows.size(), 2)
	if rows.size() == 2:
		var marker: TreeItem = rows[1]
		assert_true(marker.get_text(1).contains("Practise in Rook endgames"), "the link has a name")
		list.grab_focus()
		for key in [KEY_ENTER, KEY_SPACE]:
			review.get_node("Margin/Content/ReviewBody/Side/Navigation/First").pressed.emit()
			list.set_block_signals(true)
			rows[0].select(1)
			list.set_block_signals(false)
			await _review_key(Engine.get_main_loop().root, KEY_DOWN)
			assert_true(list.get_selected() == marker, "Down reaches the marker")
			assert_eq(review._ply, 0, "the marker is not a chess move")
			await _review_key(Engine.get_main_loop().root, key)
			assert_eq(opened.size(), 1, "Enter and Space open the unit")
			if not opened.is_empty():
				assert_eq(opened[0], unit)
			opened.clear()
			main.unit_page.hide()
			review.show()
			list.grab_focus()
			await _review_key(Engine.get_main_loop().root, KEY_UP)
			assert_true(list.get_selected() == rows[0], "Up returns to the move")
			assert_eq(review._ply, 1)
		await Engine.get_main_loop().process_frame
		var at: Vector2 = list.global_position + list.get_item_area_rect(marker, 1).get_center()
		await _review_mouse_motion(root, at)
		await _review_mouse_button(root, at, true)
		await _review_mouse_button(root, at, false)
		assert_eq(opened, [unit], "a real click opens the unit")
	assert_eq(course.practice_positions(unit)[0].fen, fen, "the unit contains the position from the game")
	DirAccess.remove_absolute(path)
	main.free()
	root.size = old_size

func test_review_unit_request_opens_unit_page():
	var main = await _session(FakeTime.new())
	var unit: Dictionary = main.course._read_data("res://data/course/rook-endgames.json")
	main.review.show()
	main.review.unit_requested.emit(unit)
	assert_true(main.unit_page.visible)
	assert_true(not main.review.visible)
	main.free()

func test_stale_game_probe_does_not_add_positions_to_a_new_review():
	var main = await _session(FakeTime.new())
	var fen := "4k3/8/8/8/4p3/R7/7r/4K3 w - - 0 1"
	var game := Game.new(fen)
	game.play("a3a4")
	var probe = preload("res://tests/test_grader.gd").FakeProbe.new()
	probe.held = true
	probe.answers[fen] = {"ok": true, "result": "draw"}
	probe.answers[game.board.to_fen()] = {"ok": true, "result": "win"}
	var path := "user://review_stale_%d.json" % Time.get_ticks_usec()
	var course = load("res://core/course.gd").new(path)
	var unit := {"id": "rook-endgames", "default_line_length": 3, "positions": []}
	main.review.own_game_probe = probe
	main.review.own_game_course = course
	main.review.own_game_unit = unit
	main.review.present(game, [180000], SETTINGS, "")
	main.review.present(Game.new(), [], SETTINGS, "")
	while not probe.pending.is_empty():
		probe.reply()
	assert_true(course.practice_positions(unit).is_empty())
	assert_true(main.review.get_node("Margin/Content/ReviewBody/Side/Moves").get_root().get_children().is_empty())
	DirAccess.remove_absolute(path)
	main.free()

func test_probe_failure_leaves_review_without_markers_or_saved_positions():
	var main = await _session(FakeTime.new())
	var game := Game.new("4k3/8/8/8/4p3/R7/7r/4K3 w - - 0 1")
	game.play("a3a4")
	var probe = preload("res://tests/test_grader.gd").FakeProbe.new()
	var path := "user://review_unavailable_%d.json" % Time.get_ticks_usec()
	var course = load("res://core/course.gd").new(path)
	var unit := {"id": "rook-endgames", "default_line_length": 3, "positions": []}
	main.review.own_game_probe = probe
	main.review.own_game_course = course
	main.review.own_game_unit = unit
	main.review.present(game, [180000], SETTINGS, "")
	var rows: Array = main.review.get_node("Margin/Content/ReviewBody/Side/Moves").get_root().get_children()
	assert_eq(rows.size(), 1)
	assert_true(course.practice_positions(unit).is_empty())
	assert_true(not main.review.get_node("Margin/Content/AnalysisError").visible)
	DirAccess.remove_absolute(path)
	main.free()

func test_winning_game_position_uses_unit_default_and_continue():
	var main = await _session(FakeTime.new())
	var fen := "4k3/8/8/8/4p3/R7/7r/4K3 w - - 0 1"
	var game := Game.new(fen)
	game.play("a3a4")
	var probe = preload("res://tests/test_grader.gd").FakeProbe.new()
	probe.answers[fen] = {"ok": true, "result": "win"}
	probe.answers[game.board.to_fen()] = {"ok": true, "result": "draw"}
	var path := "user://review_continue_%d.json" % Time.get_ticks_usec()
	var course = load("res://core/course.gd").new(path)
	course.save_rating(1200, "chess.com")
	var unit: Dictionary = course.units()[0]
	main.review.own_game_probe = probe
	main.review.own_game_course = course
	main.review.own_game_unit = unit
	main.review.present(game, [180000], SETTINGS, "")
	var target: Dictionary = course.continue_target(int(Time.get_unix_time_from_system()))
	assert_eq(target.kind, "from_game")
	if target.kind == "from_game":
		assert_eq(target.position.fen, fen)
		assert_eq(target.position.goal, "win")
		assert_eq(target.position.line_length, unit.default_line_length)
	DirAccess.remove_absolute(path)
	main.free()
