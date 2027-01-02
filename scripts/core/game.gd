## Autoloaded as `Game`. Owns the running Sim, the save file and player settings.
## One save slot at user://save.json (GDD 5.7), written at pipeline step 9 and after reviews.
## Writes are atomic: save.json.tmp is written and read back first, then the previous save is
## kept as save.json.bak and the tmp file is renamed over save.json. Loading falls back to the
## .bak. A full phone can't damage either copy, and a damaged save.json never replaces the .bak
## (OIN-162). ARCHITECTURE.md section 7.
extends Node

signal sim_changed
signal toast(text: String)
signal game_started
signal task_completed

const SAVE_PATH := "user://save.json"
const TMP_PATH := "user://save.json.tmp"
const BAK_PATH := "user://save.json.bak"
const SETTINGS_PATH := "user://settings.json"
const TUTORIAL_PATH := "user://tutorial.json"  # which tips the player has seen (OIN-180), apart from the save

var sim: Sim
var settings_path := SETTINGS_PATH  # tests point this at a scratch file
var tutorial_path := TUTORIAL_PATH  # the same
var saving_enabled := true  # off for dev autoplay so it never touches the player's save
## Tests only: stop each write after this many bytes, as a full phone does. -1 is off.
var simulate_full_disk_at := -1
var _save_warned := false  # the player was told a save failed; cleared by the next good save
var settings := {"auto_dismiss_standup": false, "reduce_motion": false, "music": 0.8, "sfx": 0.8, "text_speed": 1}
## OIN-33 N4: settings.json stores only the keys that differ from these defaults, so a new
## default in a later version reaches players who never changed that setting.
const SETTINGS_VERSION := 2
var settings_defaults := {}
## Opens and errors for feedback reports (OIN-164). Opens are recorded only when the game itself
## runs, not in test scenes.
var play_log: PlayLog


func _ready() -> void:
	settings.auto_dismiss_standup = bool(Data.b("pacing.standup_auto_dismiss_default", false))  # OIN-27 5a
	settings_defaults = settings.duplicate()
	_load_settings()
	play_log = PlayLog.new(Data.feedback)
	OS.add_logger(play_log)
	play_log.listening = true
	play_log.load_file()
	get_tree().process_frame.connect(func():
		var scene := get_tree().current_scene
		if scene != null and scene.scene_file_path == ProjectSettings.get_setting("application/run/main_scene"):
			play_log.record_open(), CONNECT_ONE_SHOT)


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH) or FileAccess.file_exists(BAK_PATH)


func new_game(player_name: String, avatar: Dictionary, seed_value := -1) -> void:
	_install(_make_sim())
	sim.new_game(player_name, avatar, seed_value)
	save_game()
	game_started.emit()


## Loads into a fresh Sim and only installs it on success, so a failed load can never
## leave an empty Sim that a later autosave would write over the player's file.
func continue_game() -> bool:
	for path in [SAVE_PATH, BAK_PATH]:
		var s := _load_from(path)
		if s != null:
			_install(s)
			sim.advance()
			game_started.emit()
			return true
	return false


func _load_from(path: String) -> Sim:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var d = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary):
		return null
	var s := _make_sim()
	return s if s.load_save(d) else null


## True when the game on disk is now the game in memory (OIN-247: the quit question says
## "saved" only then). False when saving failed, is off (tests, dev runs) or there is no game.
func save_game() -> bool:
	if not saving_enabled or sim == null or sim.st.is_empty():
		return false
	var text := Sim.save_json(sim.to_save())
	var on_disk := FileAccess.get_file_as_bytes(SAVE_PATH) if FileAccess.file_exists(SAVE_PATH) else PackedByteArray()
	if on_disk == text.to_utf8_buffer():
		return true  # nothing changed (pause then shutdown): keep the older .bak (OIN-133 point 1)
	if _replace_save(text):
		_save_warned = false
		return true
	elif not _save_warned and not toast.get_connections().is_empty():
		_save_warned = true  # once per run of failures, and only when someone shows it
		toast.emit(Data.s("system.save_failed"))
	return false


## OIN-162: nothing existing is touched until the new file is written and read back. Then each
## step is one rename, so at every moment a good save.json or a good .bak is on disk.
func _replace_save(text: String) -> bool:
	if not _write_checked(TMP_PATH, text):
		return false
	var tmp := ProjectSettings.globalize_path(TMP_PATH)
	var main := ProjectSettings.globalize_path(SAVE_PATH)
	var bak := ProjectSettings.globalize_path(BAK_PATH)
	# Only a save that loads may become the .bak. A damaged one (cut off by an older build on a
	# full phone, say) is replaced and the good .bak stays.
	if _load_from(SAVE_PATH) != null and not _rename(main, bak):
		DirAccess.remove_absolute(tmp)
		return false
	if not _rename(tmp, main):
		DirAccess.remove_absolute(tmp)  # save.json may be gone now, but the .bak is good
		return false
	return true


## Writes `text` to `path` and reads it back. On any failure the partial file is deleted.
func _write_checked(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var ok := f.store_string(text if simulate_full_disk_at < 0 else text.left(simulate_full_disk_at))
	f.close()
	if ok and FileAccess.get_file_as_bytes(path) == text.to_utf8_buffer():
		return true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return false


## rename() replaces the target in one step on macOS, iOS, Android and Linux. If a platform
## refuses to replace it, delete the target first: the file being moved is still good meanwhile.
func _rename(from: String, to: String) -> bool:
	if DirAccess.rename_absolute(from, to) == OK:
		return true
	return FileAccess.file_exists(to) and DirAccess.remove_absolute(to) == OK and DirAccess.rename_absolute(from, to) == OK


## Replaces a small file that isn't the save, such as the settings. Same rule as the save: a failed
## write never damages what is already on disk.
func write_file(path: String, text: String) -> bool:
	var tmp := path + ".tmp"
	return _write_checked(tmp, text) and _rename(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))


## Dev runs (--autoplay, --shots) and tests turn saving off. They must not read or write the
## player's tutorial file either, unless a test has its own.
func tutorial_allowed() -> bool:
	return saving_enabled or tutorial_path != TUTORIAL_PATH


func export_save() -> String:
	return Sim.save_json(sim.to_save()) if sim and not sim.st.is_empty() else ""


func import_save(text: String) -> bool:
	var d = JSON.parse_string(text)
	if not (d is Dictionary):
		return false
	var s := _make_sim()
	if not s.load_save(d):
		return false
	_install(s)
	sim.advance()
	save_game()
	game_started.emit()
	return true


func _make_sim() -> Sim:
	return Sim.new(Data)


func _install(s: Sim) -> void:
	sim = s
	sim.changed.connect(func(): sim_changed.emit())
	sim.toast.connect(func(t): toast.emit(t))
	sim.autosave_requested.connect(save_game)
	sim.task_completed.connect(func(): task_completed.emit())


func save_settings() -> void:
	var out := {"version": SETTINGS_VERSION}
	for k in settings:
		if not settings_defaults.has(k) or settings[k] != settings_defaults[k]:
			out[k] = settings[k]
	write_file(settings_path, JSON.stringify(out))


func _load_settings() -> void:
	var f := FileAccess.open(settings_path, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		var defaults := settings.duplicate()
		if int(d.get("version", 1)) < 2 and d.get("auto_dismiss_standup") == false:
			# v0.1.1 wrote the whole dict on any toggle, so false there was the old default,
			# not a choice. Drop it once so the new default applies.
			d.erase("auto_dismiss_standup")
		d.erase("version")
		for k in d:
			settings[k] = d[k]
		for k in ["music", "sfx"]:  # volumes: 0 is silent, 1 is full
			settings[k] = clampf(float(settings[k]), 0.0, 1.0) if settings[k] is float or settings[k] is int else defaults[k]


## EXIT_TREE is the engine shutting down. When Android recreates the activity (font size, bold
## text, wallpaper colours) it can destroy the engine before the queued pause event runs, so
## without it progress since the last autosave was sometimes lost (OIN-123).
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_EXIT_TREE]:
		save_game()
	if play_log != null:
		match what:
			NOTIFICATION_APPLICATION_PAUSED: play_log.mark_active()
			NOTIFICATION_APPLICATION_RESUMED: play_log.record_resume()
			NOTIFICATION_EXIT_TREE:
				if play_log.listening:  # tests send this notification by hand too
					play_log.listening = false
					OS.remove_logger(play_log)
