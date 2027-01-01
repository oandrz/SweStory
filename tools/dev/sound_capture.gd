## Dev helper (OIN-115): plays the real game through a fixed script while Godot's movie writer
## records it, and prints when each part starts, so tools/dev/sound_capture_check.py can
## measure the sound that came out. README, Tests and tools, has the commands.
## Parts: music alone from the title past its loop, the dip for a bad-news card, each effect
## alone, both together, volume 0, and an app pause. Never writes the player's save or settings.
extends Node

const FPS := 30  # must match --fixed-fps
const SOUNDS := ["tap", "card", "work", "people", "break", "go_home", "task_done", "payday"]

var main: Control


func _ready() -> void:
	Game.saving_enabled = false
	Game.settings_path = "user://sound_capture_settings.json"
	Sound.clock = func() -> int: return Engine.get_process_frames() * 1000 / FPS  # movie time
	Sound.played.connect(func(id: String, _file: String): _log("PLAYED", id))
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_volume(1.0, 0.0)
	get_tree().root.add_child.call_deferred(main)
	var length: float = Sound._music.stream.get_length()
	print("LOOP %.6f" % length)
	await _part("music", 3.0)  # the title
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	_mark("music office")
	await _wait(length + 6.0)

	var bot := BalancedBot.new(Game.sim, "balanced", 1)
	Game.sim.debug_let_go()
	while Game.sim.current_modal().get("title", "") != "Let Go":
		bot.step()
	await _wait(1.0)
	await _part("dip Let Go", 2.0)
	_mark("music comes back")
	while not Game.sim.current_modal().is_empty():
		bot.step()
	await _wait(1.8)
	await _part("dip over", 2.0)

	_volume(0.0, 1.0)
	await _part("silent both stopped", 0.5)
	for id in SOUNDS:
		_mark("effect " + id)
		Sound.request(id)
		await _wait(2.0)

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
