## Dev helper (OIN-229): the stat strip and every screen that shows the pager, at phone size, reached
## through the real day loop: an on-call week's standup, the office with the on-call banner, both
## on-call events and the weekend card. Then the weekend card old saves can still hold. Never writes the player's save. Runs as a scene so the real
## autoloads are used:
##   godot --path . res://tools/dev/oin229_shots.tscn -- <out_dir>
extends Node

const MAX_STEPS := 20000

var hub: Hub
var sim: Sim
var out := "/tmp/oin229"
## Shot name -> what must be true for it. Each is taken once, the first time it comes up.
var wanted := {
	"standup": func(m: Dictionary) -> bool: return sim.on_call() and m.get("type", "") == "standup",
	"office": func(m: Dictionary) -> bool: return sim.on_call() and m.is_empty() and String(sim.st.stage) == "block_action",
	"page_3am": func(m: Dictionary) -> bool: return m.get("type", "") == "event" and m.id == "EV_ONCALL_PAGE_3AM",
	"page_minor": func(m: Dictionary) -> bool: return m.get("type", "") == "event" and m.id == "EV_ONCALL_MINOR",
	"weekend": func(m: Dictionary) -> bool: return sim.on_call() and m.get("type", "") == "weekend",
}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Game.saving_enabled = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)  # macOS slows a covered window to 1 fps
	get_tree().root.size = Vector2i(270, 480)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(2)
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	await _frames(6)
	hub = main.hub
	sim = Game.sim
	var bot := BalancedBot.new(sim, "balanced", 4242)
	for i in MAX_STEPS:
		var m := sim.current_modal()
		for shot: String in wanted.keys():
			if wanted[shot].call(m):
				wanted.erase(shot)
				await _shot(shot)
		if wanted.is_empty() or not bot.step():
			break
		if i % 20 == 0:
			await get_tree().process_frame  # each step redraws the hub; without a frame the queue fills up
	if not wanted.is_empty():
		print("never came up: ", ", ".join(wanted.keys()))
	# The old weekend card, which only a save from before OIN-27 can still have queued.
	sim.st.modals = [{"type": "weekend_intro", "blocks": 2}]
	await _shot("weekend_old_save")
	get_tree().quit()


func _frames(k: int) -> void:
	for i in k:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	hub._toasts.clear()
	hub._next_toast()
	sim.changed.emit()
	await _frames(8)
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(shot_name + ".png"))
	print("%s: day %d, rep %d, stress %d, on call %s" % [shot_name, int(sim.st.day), int(sim.rep()), roundi(sim.stress()), sim.on_call()])
