## Autoloaded as `Game`. Owns the running Sim, the save file and player settings.
## One save slot at user://save.json (GDD 5.7), written at pipeline step 9 and after reviews.
## Writes are atomic: save.json.tmp is written first, the previous save is kept as
## save.json.bak, then the tmp file is renamed over save.json. Loading falls back to the .bak.
extends Node

signal sim_changed
signal toast(text: String)
signal game_started
signal task_completed

const SAVE_PATH := "user://save.json"
const TMP_PATH := "user://save.json.tmp"
const BAK_PATH := "user://save.json.bak"
const SETTINGS_PATH := "user://settings.json"

var sim: Sim
var settings_path := SETTINGS_PATH  # tests point this at a scratch file
var saving_enabled := true  # off for dev autoplay so it never touches the player's save
var settings := {"auto_dismiss_standup": false, "reduce_motion": false, "music": 0.8, "sfx": 0.8, "text_speed": 1}
## OIN-33 N4: settings.json stores only the keys that differ from these defaults, so a new
## default in a later version reaches players who never changed that setting.
const SETTINGS_VERSION := 2
var settings_defaults := {}


func _ready() -> void:
	settings.auto_dismiss_standup = bool(Data.b("pacing.standup_auto_dismiss_default", false))  # OIN-27 5a
	settings_defaults = settings.duplicate()
	_load_settings()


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


func save_game() -> void:
	if not saving_enabled or sim == null or sim.st.is_empty():
		return
	var f := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(Sim.save_json(sim.to_save()))
	f.close()
	var tmp := ProjectSettings.globalize_path(TMP_PATH)
	var main := ProjectSettings.globalize_path(SAVE_PATH)
	var bak := ProjectSettings.globalize_path(BAK_PATH)
	if FileAccess.file_exists(SAVE_PATH):
		if FileAccess.file_exists(BAK_PATH):
			DirAccess.remove_absolute(bak)
		DirAccess.rename_absolute(main, bak)
	DirAccess.rename_absolute(tmp, main)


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
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(out))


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
