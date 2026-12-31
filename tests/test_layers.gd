extends "res://tests/run.gd".Test

# Game rules and engines must work without the screens: core/, bot/ and engine/ never load ui/.

const LAYERS := ["res://core", "res://bot", "res://engine"]
# Known exception, do not add more: settings reads the list of themes.
const ALLOWED := {"res://core/settings.gd": ["res://ui/theme_loader.gd"]}


func test_game_logic_does_not_depend_on_screens():
	var ui_path := RegEx.create_from_string("res://ui/[^\"']*")
	var scanned := 0
	for layer in LAYERS:
		for file in DirAccess.get_files_at(layer):
			if not file.ends_with(".gd"):
				continue
			scanned += 1
			var path: String = layer.path_join(file)
			for found in ui_path.search_all(FileAccess.get_file_as_string(path)):
				assert_true(found.get_string() in ALLOWED.get(path, []), "%s uses %s" % [path, found.get_string()])
	assert_true(scanned > 0, "no scripts scanned")
