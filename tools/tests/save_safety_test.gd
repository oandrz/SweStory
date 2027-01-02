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
	# Nothing changed, so closing leaves the file as it was (OIN-162).
	check(_read(Game.SAVE_PATH) == saved, "failed import broke the save")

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

	# 6. OIN-162: a write that fails partway (full phone) touches neither copy, tells the player
	# once, and the next save after space is freed works. tools/dev/full_disk_repro.sh shows
	# the same on a real full disk.
	Game.new_game("Test", {}, 9)
	Game.sim.add_money(1)
	Game.save_game()
	var good_main := _read(Game.SAVE_PATH)
	var good_bak := _read(Game.BAK_PATH)
	var told: Array = []
	var listen := func(t: String) -> void: told.append(t)
	Game.toast.connect(listen)
	Game.set("simulate_full_disk_at", 100)
	for i in 3:
		Game.sim.add_money(10)
		Game.save_game()
	check(_read(Game.SAVE_PATH) == good_main and _read(Game.BAK_PATH) == good_bak, "a failed write damaged save.json or the .bak")
	check(not FileAccess.file_exists(Game.TMP_PATH), "a failed write left its tmp file")
	var notice := Data.s("system.save_failed")
	check(told.count(notice) == 1, "player not told exactly once that saving failed: %s" % str(told))
	Game.set("simulate_full_disk_at", -1)
	Game.save_game()
	check(_read(Game.SAVE_PATH) == Sim.save_json(Game.sim.to_save()) and _read(Game.BAK_PATH) == good_main,
		"saving did not recover once space was free")
	Game.set("simulate_full_disk_at", 100)
	Game.sim.add_money(10)
	Game.save_game()
	check(told.count(notice) == 2, "a new failure after a good save was not reported")
	Game.set("simulate_full_disk_at", -1)
	Game.toast.disconnect(listen)

	# 7. OIN-162: after Continue falls back to the .bak, the next save replaces the damaged
	# save.json and keeps the good .bak.
	Game.new_game("Test", {}, 10)
	var older := _read(Game.SAVE_PATH)
	Game.sim.add_money(50)
	Game.save_game()
	var newer := _read(Game.SAVE_PATH)
	_write(Game.SAVE_PATH, newer.left(newer.length() / 2))
	check(Game.continue_game(), "continue did not fall back to .bak")
	Game.sim.add_money(5)
	Game.save_game()
	check(_read(Game.BAK_PATH) == older, "a damaged save.json replaced the good .bak")
	check(Game._load_from(Game.SAVE_PATH) != null, "save after a fallback did not write a good save.json")

	# 8. OIN-133 point 1: pause then shutdown with no change between keeps the older .bak.
	Game.new_game("Test", {}, 11)
	Game.sim.add_money(1)
	Game.save_game()
	var before_pause := _read(Game.SAVE_PATH)
	Game.sim.add_money(7)
	Game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	Game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(_read(Game.BAK_PATH) == before_pause and _read(Game.SAVE_PATH) != before_pause,
		"pause then shutdown left .bak the same as save.json")

	# 8b. Skipping unchanged saves compares with the file, so a deleted or replaced file and an
	# import are still written.
	var current := Sim.save_json(Game.sim.to_save())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Game.SAVE_PATH))
	Game.save_game()
	check(_read(Game.SAVE_PATH) == current, "a deleted save.json was not written again")
	_write(Game.SAVE_PATH, "{}")
	Game.save_game()
	check(_read(Game.SAVE_PATH) == current, "a replaced save.json was not written again")
	var other := current
	Game.new_game("Test", {}, 12)
	check(Game.import_save(other), "import of a good save failed")
	check(_read(Game.SAVE_PATH) == Sim.save_json(Game.sim.to_save()), "import did not save")

	# 4. Saving disabled (dev autoplay) never writes.
	Game.new_game("Test", {}, 6)
	var before := _read(Game.SAVE_PATH)
	Game.saving_enabled = false
	Game.sim.add_money(999)
	Game.save_game()
	check(_read(Game.SAVE_PATH) == before, "save written while saving is disabled")
	# OIN-180: with saving off, only a test's own tutorial file may be used, never the player's.
	check(not Game.tutorial_allowed(), "saving is off, but the player's tutorial file may still be used")
	Game.tutorial_path = "user://save_safety_tutorial.json"
	check(Game.tutorial_allowed(), "a test's own tutorial file is refused")
	Game.tutorial_path = Game.TUTORIAL_PATH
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
	# 5b. OIN-162: a failed settings write keeps the old file.
	var kept := _read(Game.settings_path)
	Game.set("simulate_full_disk_at", 5)
	Game.settings.music = 0.1
	Game.save_settings()
	Game.set("simulate_full_disk_at", -1)
	check(_read(Game.settings_path) == kept, "a failed write damaged settings.json")
	check(not FileAccess.file_exists(Game.settings_path + ".tmp"), "a settings write left its tmp file")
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
