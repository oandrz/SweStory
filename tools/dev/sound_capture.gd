## Dev helper (OIN-115): plays the real game through a fixed script while Godot's movie writer
## records it, and prints when each part starts, so tools/dev/sound_capture_check.py can
## measure the sound that came out. README, Tests and tools, has the commands.
## Parts: music alone from the title, the dip for a bad-news card over bars also recorded
## without it, the end of the first piece with its fade-out, the silence and the next piece
## (OIN-179), each effect alone, both together, volume 0, and an app pause. Never writes the
## player's save or settings.
extends Node

const FPS := 30  # must match --fixed-fps
const SOUNDS := ["tap", "card", "work", "people", "break", "go_home", "task_done", "payday", "promotion"]
const DIP_AT := 10.0  # where in the first piece the dip bars start, in seconds

var main: Control


func _ready() -> void:
	Game.saving_enabled = false
	Game.settings_path = "user://sound_capture_settings.json"
	Sound.clock = func() -> int: return Engine.get_process_frames() * 1000 / FPS  # movie time
	Sound.played.connect(func(id: String, _file: String): _log("PLAYED", id))
	Sound.piece_started.connect(func(file: String): _log("PIECE", file))
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_volume(1.0, 0.0)
	get_tree().root.add_child.call_deferred(main)
	await _part("music", 3.0)  # the title
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	await _part("music office", 3.0)
	var length: float = Sound._music.stream.get_length()
	var conf: Dictionary = Data.audio.music
	print("MUSIC fade_out %.3f silence %.3f" % [conf.fade_out_seconds, conf.silence_seconds])

	# The same bars twice: as they are, then under a bad-news card. MUSIC lines say where in
	# the piece a part starts, so the check can line them up.
	Sound.seek_music(DIP_AT - 1.0)
	await _wait(1.0)
	_at("dip reference", DIP_AT)
	await _wait(5.8)
	Sound.seek_music(DIP_AT - 1.0)
	var bot := BalancedBot.new(Game.sim, "balanced", 1)
	Game.sim.debug_let_go()
	while Game.sim.current_modal().get("title", "") != "Let Go":
		bot.step()
	await _wait(1.0)
	_at("dip Let Go", DIP_AT)
	await _wait(2.0)
	_mark("music comes back")
	while not Game.sim.current_modal().is_empty():
		bot.step()
	await _wait(1.8)
	_at("dip over", DIP_AT + 3.8)
	await _wait(2.0)

	# The end of the first piece, the silence and the next piece, on Sound's own timer.
	Sound.seek_music(length - float(conf.fade_out_seconds) - 1.5)
	await _part("music end", 1.5)
	await _part("fade out", float(conf.fade_out_seconds))
	await _part("silent between pieces", float(conf.silence_seconds))
	await _part("next piece", 3.0)

	_volume(0.0, 1.0)
	await _part("silent both stopped", 0.5)
	for id in SOUNDS:
		_mark("effect " + id)
		Sound.request(id)
		await _wait(3.2 if id == "promotion" else 2.0)

	# The real tray: Code plays the work sound over the music at the default volumes.
	_volume(0.8, 0.8)
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	bot = BalancedBot.new(Game.sim, "balanced", 1)
	while not Game.sim.current_modal().is_empty():
		bot.step()
	await _wait(0.5)
	_mark("play")
	for i in 4:
		for b in main.hub.tray_grid.get_children():
			if b is Button and not b.is_queued_for_deletion() and b.modulate.a == 1.0:
				_tap(b)
				break
		await _wait(1.5)
		while not Game.sim.current_modal().is_empty():
			bot.step()
	# A real promotion card, opened by the career code: its own sound, not the paper slide.
	_mark("promotion card")
	Game.sim.career_model._promote()
	Game.sim.changed.emit()
	await _wait(3.2)
	Game.sim.resolve_modal({})

	_volume(0.0, 0.0)
	await _wait(0.5)
	_mark("silent volume 0")
	_tap(main.hub.menu_btn)
	await _wait(1.0)
	_volume(0.8, 0.0)
	await _part("music back", 1.0)
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	await _wait(0.3)
	await _part("silent in background", 1.0)
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	await _part("music resumed", 1.0)
	_mark("end")
	get_tree().quit()


func _volume(music: float, sfx: float) -> void:
	Game.settings.merge({"music": music, "sfx": sfx}, true)
	Sound.apply_volume()


func _part(what: String, seconds: float) -> void:
	_mark(what)
	await _wait(seconds)


func _mark(what: String) -> void:
	_log("PART", what)


## A part that starts `pos` seconds into the piece playing.
func _at(what: String, pos: float) -> void:
	_mark(what)
	print("MUSIC %s@%.3f" % [what, pos])


func _log(kind: String, what: String) -> void:
	print("%s %.4f %s" % [kind, float(Engine.get_process_frames()) / FPS, what])


func _wait(seconds: float) -> void:
	for i in ceili(seconds * FPS):
		await get_tree().process_frame


func _tap(b: Button) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = get_tree().root.get_final_transform() * b.get_global_rect().get_center()
		ev.global_position = ev.position
		get_tree().root.push_input(ev)
