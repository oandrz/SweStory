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

	# 5. OIN-33 N4: settings.json keeps only changed keys, and a v0.1.1 file's incidental
	# auto_dismiss_standup: false is dropped so the new default applies.
	var real_path := Game.settings_path
	var real_settings: Dictionary = Game.settings.duplicate()
	Game.settings_path = "user://save_safety_settings.json"
	Game.settings = Game.settings_defaults.duplicate()
	Game.settings.reduce_motion = not bool(Game.settings_defaults.reduce_motion)
	Game.save_settings()
	var stored = JSON.parse_string(_read(Game.settings_path))
	check(stored is Dictionary and stored.size() == 2 and stored.has("reduce_motion") and int(stored.get("version", 0)) == Game.SETTINGS_VERSION,
		"settings saved more than the changed key: %s" % str(stored))
	_write(Game.settings_path, JSON.stringify({"auto_dismiss_standup": false, "reduce_motion": true, "music": 0.8, "sfx": 0.8, "text_speed": 1}))
	Game.settings = Game.settings_defaults.duplicate()
	Game._load_settings()
	check(Game.settings.auto_dismiss_standup == Game.settings_defaults.auto_dismiss_standup and Game.settings.reduce_motion == true,
		"legacy settings migration wrong: %s" % str(Game.settings))
	_write(Game.settings_path, JSON.stringify({"version": 2, "auto_dismiss_standup": false}))
	Game.settings = Game.settings_defaults.duplicate()
	Game._load_settings()
	check(Game.settings.auto_dismiss_standup == false, "a v2 user choice of auto_dismiss_standup off was dropped")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Game.settings_path))
	Game.settings_path = real_path
	Game.settings = real_settings

	for path in [Game.SAVE_PATH, Game.BAK_PATH, Game.TMP_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for path in backup:
		_write(path, backup[path])
	for f in failures:
		printerr("FAIL: ", f)
	print("save safety: %d checks passed, %d failed" % [passed, failures.size()])
	get_tree().quit(1 if failures.size() > 0 else 0)
