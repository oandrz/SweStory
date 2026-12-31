## Dev helper (OIN-75): saves the real game with an event card up, changes that event's data the
## way a later release might, loads the save and taps the first button. Never writes the
## player's save: it goes through Game.export_save() and import_save() with saving off.
##   godot --path . --resolution 270x480 --script res://tools/dev/oin75_shots.gd -- <out_dir>
extends SceneTree

const EVENT := "EV_CR_47_COMMENTS"

var game: Node


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "/tmp/oin75"
	DirAccess.make_dir_recursive_absolute(out)
	game = root.get_node("Game")
	var data: Node = root.get_node("Data")
	game.saving_enabled = false
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())
	await process_frame
	game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	await _frames(6)
	BalancedBot.new(game.sim, "balanced", 4242).play_until_day(12)
	# Answer the cards that are already up, so the player is free to act.
	while not game.sim.st.modals.is_empty():
		game.sim.resolve_modal({})
	game.sim.debug_force_event(EVENT)
	var save_text: String = game.export_save()

	# 1. Choices reversed since the save: the card, then the outcome of its first button.
	data.events[EVENT].choices.reverse()
	game.import_save(save_text)
	await _shot(out.path_join("1_card.png"))
	await _tap_first_button("body")
	await _shot(out.path_join("2_outcome.png"))
	await _tap_first_button("footer")
	await _shot(out.path_join("3_continued.png"))
	data.events[EVENT].choices.reverse()

	# 2. Event deleted since the save: the card is dropped and the day carries on.
	var e: Dictionary = data.events[EVENT]
	data.events.erase(EVENT)
	game.import_save(save_text)
	await _shot(out.path_join("4_deleted.png"))
	data.events[EVENT] = e
	quit()


## Presses the first button in the card's "body" or "footer" through its own signal, as a tap
## would. ModalLayer stays untyped: naming it here compiles it before the autoloads exist.
func _tap_first_button(part: String) -> void:
	var layer: Node = root.find_children("*", "ModalLayer", true, false)[0]
	var b: Button = layer.get(part).find_children("*", "Button", true, false)[0]
	b.pressed.emit()
	await _frames(4)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(path: String) -> void:
	game.sim_changed.emit()
	await _frames(20)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path, " queue: ", game.sim.st.modals.map(func(m): return m.type))
