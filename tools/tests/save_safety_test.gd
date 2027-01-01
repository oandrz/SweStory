## Save-file safety test (architect review B2, QA B1). Runs as a scene so the real
## `Data` and `Game` autoloads are used:
##   godot --headless --path . res://tools/tests/save_safety_test.tscn
## Uses a scratch user:// file set; restores any existing player save afterwards.
extends Node

var failures: Array = []
var passed := 0
var backup := {}


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f else ""


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)


func _ready() -> void:
	for path in [Game.SAVE_PATH, Game.BAK_PATH, Game.TMP_PATH]:
		if FileAccess.file_exists(path):
			backup[path] = _read(path)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# 1. Atomic write: save.json is complete JSON, no tmp file left, previous save kept as .bak.
	Game.new_game("Test", {}, 5)
	var first := _read(Game.SAVE_PATH)
	check(JSON.parse_string(first) is Dictionary, "save.json is not valid JSON")
	Game.sim.add_money(123)
	Game.save_game()
	check(not FileAccess.file_exists(Game.TMP_PATH), "tmp file left behind")
	check(_read(Game.BAK_PATH) == first, ".bak is not the previous save")
	var second := _read(Game.SAVE_PATH)

	# 2. Corrupt main file (killed mid-write): Continue falls back to the .bak.
	_write(Game.SAVE_PATH, second.left(second.length() / 2))
	check(Game.continue_game(), "continue did not fall back to .bak")
	check(Sim.save_json(Game.sim.to_save()) == first, "fallback did not load the .bak contents")

	# 3. QA B1: a failed Continue followed by close/background must not touch the file.
	var future := "{\"version\": 999}"
	_write(Game.SAVE_PATH, future)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Game.BAK_PATH))
	Game.sim = null
	check(not Game.continue_game(), "continue accepted an unloadable save")
	Game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	Game.save_game()
	check(_read(Game.SAVE_PATH) == future, "failed continue + close overwrote the save")

	# 3b. A save with the right version but missing core keys is rejected cleanly too.
	var partial := "{\"version\": %d}" % Sim.SAVE_VERSION
	_write(Game.SAVE_PATH, partial)
	check(not Game.continue_game(), "continue accepted a save with no state")
	check(Game.sim == null, "failed continue installed a Sim")
	Game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(_read(Game.SAVE_PATH) == partial, "partial save overwritten on pause")

	# 3c. A failed import keeps the running game and its save file.
	Game.new_game("Test", {}, 7)
	var running = Game.sim
	var saved := _read(Game.SAVE_PATH)
	check(not Game.import_save(future), "import accepted an unloadable save")
	check(not Game.import_save(partial), "import accepted a save with no state")
	check(Game.sim == running, "failed import replaced the running game")
	Game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(JSON.parse_string(_read(Game.SAVE_PATH)) is Dictionary and _read(Game.BAK_PATH) == saved, "failed import broke the save")

	# 3d. OIN-123: Android can destroy the activity without ever delivering the pause event.
	# Shutting the engine down takes the autoloads out of the tree, and that saves too.
	await get_tree().process_frame  # the root can't drop a child while this scene is being added
	Game.new_game("Test", {}, 8)
	Game.sim.add_money(321)
	var unsaved := Sim.save_json(Game.sim.to_save())
	check(_read(Game.SAVE_PATH) != unsaved, "nothing was unsaved, so the shutdown check proves nothing")
	var root := get_tree().root
	var place := Game.get_index()
	root.remove_child(Game)
	check(_read(Game.SAVE_PATH) == unsaved, "progress lost when the engine shuts down without a pause")
	root.add_child(Game)
	root.move_child(Game, place)

	# 4. Saving disabled (dev autoplay) never writes.
	Game.new_game("Test", {}, 6)
	var before := _read(Game.SAVE_PATH)
	Game.saving_enabled = false
	Game.sim.add_money(999)
	Game.save_game()
	check(_read(Game.SAVE_PATH) == before, "save written while saving is disabled")
	# Stays off: quitting below would otherwise save this test's game over the restored files.

	for path in [Game.SAVE_PATH, Game.BAK_PATH, Game.TMP_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for path in backup:
		_write(path, backup[path])
	for f in failures:
		printerr("FAIL: ", f)
	print("save safety: %d checks passed, %d failed" % [passed, failures.size()])
	get_tree().quit(1 if failures.size() > 0 else 0)
