extends "res://tests/run.gd".Test

const Survival = preload("res://core/survival.gd")
const Game = preload("res://core/game.gd")
const MainScene = preload("res://ui/main.tscn")
const Session = preload("res://tests/test_session.gd")


func _path() -> String:
	return "user://test_survival_%d.cfg" % Time.get_ticks_usec()


func _clean(path: String) -> void:
	for file in [path, path.get_basename() + "-results.txt"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)


func _tally(fen: String, moves: Array, human: String) -> Dictionary:
	var game = Game.new(fen)
	for move in moves:
		assert_true(game.play(move), "legal: " + move)
	return Survival.tally(fen, game.moves, human)


func test_start_positions_follow_the_ladder_the_colour_and_the_losses():
	var path := _path()
	var run = Survival.new(path)
	run.start(1)
	assert_eq(run.start_fen(), "rnb1kbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
	run.passed = 1
	run.lost = [7, 8, 3]
	assert_eq(run.start_fen(), "rnb1kbn1/1ppppppp/8/8/8/8/PPPPPPPP/1NBQKBNR w Kq - 0 1", "you are Black, down a queen, rook and pawn")
	run.passed = Survival.LADDER.size() + 2
	assert_eq(run.opponent().nodes, Survival.FIRST_NODES * 4)
	_clean(path)


func test_even_trades_and_en_passant_are_counted():
	var result := _tally(Game.START, ["e2e4", "d7d5", "e4d5", "d8d5", "b1c3", "d5e5"], "w")
	assert_eq(result, {"lost": [12], "captured": 1})
	result = _tally(Game.START, ["e2e4", "a7a6", "e4e5", "d7d5", "e5d6"], "w")
	assert_eq(result, {"lost": [], "captured": 1})
	result = _tally(Game.START, ["e2e4", "a7a6", "e4e5", "d7d5", "e5d6"], "b")
	assert_eq(result, {"lost": [11], "captured": 0})


func test_a_castled_rook_keeps_its_id():
	var result := _tally("r7/2k5/8/8/8/8/8/4K2R w K - 0 1", ["e1g1", "a8f8", "g1h2", "f8f1"], "w")
	assert_eq(result, {"lost": [7], "captured": 0})


func test_a_captured_promoted_piece_costs_a_pawn():
	var result := _tally("rn2k3/8/8/8/8/8/P7/4K3 w - - 0 1", ["a2a4", "e8e7", "a4a5", "e7e8", "a5a6", "e8e7",
			"a6a7", "e7e8", "a7b8q", "a8b8"], "w")
	assert_eq(result, {"lost": [8], "captured": 3})


func test_a_run_pays_for_wins_only_ends_on_a_loss_and_survives_a_restart():
	var path := _path()
	var run = Survival.new(path)
	run.start(2)
	var moves := PackedStringArray(["e2e4", "d7d5", "e4d5", "c7c6", "d5c6", "b7c6"])
	run.record(moves)
	run = Survival.new(path)
	assert_eq(run.moves, moves, "the game in progress is still there")
	run.finish(moves, "won")
	assert_eq([run.passed, run.points, run.lost], [1, 2, [12]])
	assert_true(run.buy(12), "a pawn costs 2 at double price")
	assert_true(not run.buy(12), "only a lost piece can be bought")
	assert_eq([run.points, run.lost], [0, []])
	run.finish(PackedStringArray(["e2e4", "d7d5", "e4d5"]), "drawn")
	assert_eq([run.passed, run.points, run.lost], [2, 0, [11]], "a draw passes without points")
	assert_true(not run.buy(11), "no points left")
	run.finish(PackedStringArray(), "lost")
	run = Survival.new(path)
	assert_eq([run.active, run.best], [false, 2])
	_clean(path)


func test_home_opens_the_hub_and_a_run_plays_on_the_game_screen():
	var path := _path()
	var folder := "user://test_survival_main_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder)
	var main = MainScene.instantiate()
	main.history = load("res://core/history.gd").new(folder)
	main.uci.free()
	main.uci = Session.HeldBridge.new()
	main.maia = main.MaiaPlayer.new(main.uci)
	main.preferences = main.Settings.new(folder.path_join("settings.cfg"))
	main.preferences.set_value("player_name", "You")
	main.survival_run = Survival.new(path)
	Engine.get_main_loop().root.add_child(main)
	main.get_node("Home/Center/Form/SideGames").pressed.emit()
	assert_true(main.side_games.visible and not main.get_node("Home").visible)
	main.side_games.survival_requested.emit()
	assert_true(main.survival.visible and not main.side_games.visible)
	main.survival.start_requested.emit(1)
	main.survival.play_requested.emit()
	while main._starting:
		await Engine.get_main_loop().process_frame
	assert_eq(main.board_view.game.start_fen, main.survival_run.start_fen())
	assert_true(main.board_view.play("e2e4"))
	assert_eq(main.survival_run.moves, PackedStringArray(["e2e4"]))
	# Leaving keeps the game; coming back replays it.
	main._show_survival()
	main.survival.play_requested.emit()
	while main._starting:
		await Engine.get_main_loop().process_frame
	assert_eq(main.board_view.game.moves, PackedStringArray(["e2e4"]))
	main.board_view.game.resign("w")
	main._show_result()
	assert_true(not main.survival_run.active, "a loss ends the run")
	assert_eq(main.history.games().size(), 0, "a run stays out of the history")
	main.free()
	Session.HistoryStorage.clean(folder)
	_clean(path)
