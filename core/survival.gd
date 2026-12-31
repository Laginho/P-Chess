extends RefCounted

# PROOF OF CONCEPT. A Survival run: opponents one after another, and the pieces you lose stay lost
# until you buy them back with what you captured. Rules and saved state only; ui/main.gd plays the games.
# Your 16 pieces are ids: 0-7 the back rank from the a-file, 8-15 the pawns. An id outlives its
# square, so a promoted pawn is a pawn again in the next game.

const Board = preload("res://core/board.gd")

const BACK := "rnbqkbnr"
const VALUES := {"p": 1, "n": 3, "b": 3, "r": 5, "q": 9}
# [Maia level, back-rank id the opponent starts without (-1 none)].
const LADDER := [[1100, 3], [1100, 0], [1100, 1], [1100, -1], [1200, -1], [1300, -1], [1400, -1],
		[1500, -1], [1600, -1], [1700, -1], [1800, -1], [1900, -1]]
# Past the ladder: Stockfish at full strength, held back by nodes that double every game.
# shortcut: 800 is a guess, tune it once somebody gets there.
const FIRST_NODES := 800

var path: String
var active := false
# Games passed in this run, so also the index of the game to play.
var passed := 0
var best := 0
var points := 0
# What a piece costs, as a multiple of its value.
var price := 1
var lost := []
# The moves of a game in progress, so that closing the app neither loses nor restarts it.
var moves := PackedStringArray()


func _init(file := "user://survival.cfg") -> void:
	path = file
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return
	for key in ["active", "passed", "best", "points", "price", "lost", "moves"]:
		var value = config.get_value("run", key, get(key))
		if typeof(value) == typeof(get(key)):
			set(key, value)


func start(price_multiple: int) -> void:
	active = true
	passed = 0
	points = 0
	price = price_multiple
	lost = []
	moves.clear()
	_save()


func colour() -> String:
	return "w" if passed % 2 == 0 else "b"


# name, Maia level (0 for Stockfish), Stockfish nodes and the id of the missing piece.
func opponent() -> Dictionary:
	if passed < LADDER.size():
		var rung: Array = LADDER[passed]
		var odds: String = "" if rung[1] < 0 else " without a " + {"q": "queen", "r": "rook", "n": "knight"}[BACK[rung[1]]]
		return {"name": "Maia %d" % rung[0], "odds": odds, "level": rung[0], "nodes": 0, "missing": rung[1]}
	var nodes := FIRST_NODES << mini(passed - LADDER.size(), 20)
	return {"name": "Stockfish (%d nodes)" % nodes, "odds": "", "level": 0, "nodes": nodes, "missing": -1}


func start_fen() -> String:
	var board = Board.new()
	var missing: int = opponent().missing
	var human := colour()
	for id in 16:
		if id not in lost:
			board.squares[square_index(id, human)] = letter(id, human)
		if id != missing:
			var other := "b" if human == "w" else "w"
			board.squares[square_index(id, other)] = letter(id, other)
	# The kings always start at home, so a right only needs its rook.
	var rights := ""
	for right in ["K", "Q", "k", "q"]:
		if board.squares[Board.CASTLING_SQUARES[right][1]].to_lower() == "r":
			rights += right
	board.castling = rights if rights else "-"
	return board.to_fen()


static func square_index(id: int, side: String) -> int:
	return id if side == "w" else (56 + id if id < 8 else 40 + id)


static func kind(id: int) -> String:
	return BACK[id] if id < 8 else "p"


static func letter(id: int, side: String) -> String:
	return kind(id).to_upper() if side == "w" else kind(id)


# What a game cost and earned you: the ids you lost and the value of what you captured.
static func tally(fen: String, played: PackedStringArray, human: String) -> Dictionary:
	var board = Board.from_fen(fen)
	var ids := {}
	for id in 16:
		if board.squares[square_index(id, human)] == letter(id, human):
			ids[square_index(id, human)] = id
	var gone := []
	var captured := 0
	for move in played:
		var before: PackedStringArray = board.squares.duplicate()
		var from := Board._index(move, 0)
		var to := Board._index(move, 2)
		var yours: bool = board.side_to_move == human
		board.make_move(move)
		for square in 64:
			# Emptied without being the piece that moved, or landed on: castling's rook aside, a capture.
			var victim := before[square]
			if victim == "" or square == from or (board.squares[square] != "" and square != to):
				continue
			var victim_is_yours := (victim == victim.to_upper()) == (human == "w")
			if yours and not victim_is_yours:
				captured += VALUES[victim.to_lower()]
			elif not yours and victim_is_yours:
				gone.append(ids[square])
				ids.erase(square)
		if yours:
			var mover: int = ids[from]
			ids.erase(from)
			ids[to] = mover
			if mover == BACK.find("k") and absi(to - from) == 2:
				var rook := from + 3 if to > from else from - 4
				ids[(from + to) / 2] = ids[rook]
				ids.erase(rook)
	return {"lost": gone, "captured": captured}


func record(played: PackedStringArray) -> void:
	moves = played.duplicate()
	_save()


# Ends the current game; outcome is "won", "drawn" or "lost". Returns its tally.
func finish(played: PackedStringArray, outcome: String) -> Dictionary:
	var result := tally(start_fen(), played, colour())
	var line := "%s game=%d opponent=%s%s colour=%s price=x%d outcome=%s captured=%d lost=%d army_before=%d points_before=%d plies=%d" % [
			Time.get_datetime_string_from_system(), passed + 1, opponent().name, opponent().odds, colour(), price,
			outcome, result.captured, _value(result.lost), 39 - _value(lost), points, played.size()]
	lost.append_array(result.lost)
	if outcome == "lost":
		active = false
	else:
		passed += 1
		best = maxi(best, passed)
		if outcome == "won":
			points += result.captured
	moves.clear()
	_save()
	# One line per game: what tells whether the prices are fair.
	var log_path := path.get_basename() + "-results.txt"
	var file := FileAccess.open(log_path, FileAccess.READ_WRITE if FileAccess.file_exists(log_path) else FileAccess.WRITE)
	if file:
		file.seek_end()
		file.store_line(line)
	return result


func cost(id: int) -> int:
	return VALUES[kind(id)] * price


# Not during a game: it would change the position the saved moves start from.
func can_buy(id: int) -> bool:
	return active and moves.is_empty() and id in lost and cost(id) <= points


func buy(id: int) -> bool:
	if not can_buy(id):
		return false
	points -= cost(id)
	lost.erase(id)
	_save()
	return true


static func _value(ids: Array) -> int:
	var total := 0
	for id in ids:
		total += VALUES[kind(id)]
	return total


func _save() -> void:
	var config := ConfigFile.new()
	for key in ["active", "passed", "best", "points", "price", "lost", "moves"]:
		config.set_value("run", key, get(key))
	if config.save(path) != OK:
		push_warning("Could not save the Survival run to " + path)
