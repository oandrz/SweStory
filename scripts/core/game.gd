## Autoloaded as `Game`. Owns the running Sim, the save file and player settings.
## One save slot at user://save.json (GDD 5.7), written at pipeline step 9 and after reviews.
extends Node

signal sim_changed
signal toast(text: String)
signal game_started

const SAVE_PATH := "user://save.json"
const SETTINGS_PATH := "user://settings.json"

var sim: Sim
var settings := {"auto_dismiss_standup": false, "reduce_motion": false, "music": 0.8, "sfx": 0.8, "text_speed": 1}


func _ready() -> void:
	_load_settings()


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func new_game(player_name: String, avatar: Dictionary, seed_value := -1) -> void:
	_make_sim()
	sim.new_game(player_name, avatar, seed_value)
	save_game()
	game_started.emit()


func continue_game() -> bool:
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var d = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary):
		return false
	_make_sim()
	if not sim.load_save(d):
		return false
	sim.advance()
	game_started.emit()
	return true


func save_game() -> void:
	if sim == null:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(Sim.save_json(sim.to_save()))


func export_save() -> String:
	return Sim.save_json(sim.to_save()) if sim else ""


func import_save(text: String) -> bool:
	var d = JSON.parse_string(text)
	if not (d is Dictionary):
		return false
	_make_sim()
	if not sim.load_save(d):
		return false
	sim.advance()
	save_game()
	game_started.emit()
	return true


func _make_sim() -> void:
	sim = Sim.new(Data)
	sim.changed.connect(func(): sim_changed.emit())
	sim.toast.connect(func(t): toast.emit(t))
	sim.autosave_requested.connect(save_game)


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))


func _load_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		for k in d:
			settings[k] = d[k]


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
