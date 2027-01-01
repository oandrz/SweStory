## Dev helper (OIN-108): the hub's office and home at phone window sizes, by day and in the
## evening, with both warning banners. Saves the viewport (one pixel per art pixel).
## Never writes the player's save.
##   godot --path . --script res://tools/dev/oin108_shots.gd -- <out_dir>
extends SceneTree

const SIZES := [Vector2i(1344, 2992), Vector2i(1008, 2244), Vector2i(1080, 2400), Vector2i(1080, 2160), Vector2i(1080, 1920)]

var game: Node


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "/tmp/oin108"
	DirAccess.make_dir_recursive_absolute(out)
	game = root.get_node("Game")
	game.saving_enabled = false
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())
	await process_frame
	game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	await _frames(6)
	BalancedBot.new(game.sim, "balanced", 4242).play_until_day(3)
	while not game.sim.st.modals.is_empty():
		game.sim.resolve_modal({})
	var sim: Variant = game.sim
	for sz: Vector2i in SIZES:
		root.size = sz
		await _frames(4)
		var tag := "%dx%d" % [sz.x, sz.y]
		var st: Dictionary = sim.st
		var keep := [st.stage, st.block, st.stats.money, st.job.get("oncall_this_week", false)]
		await _shot(out.path_join(tag + "_office_day.png"))
		st.block = 3
		await _shot(out.path_join(tag + "_office_evening.png"))
		st.block = keep[1]
		st.stats.money = -100
		st.job.oncall_this_week = true
		await _shot(out.path_join(tag + "_office_banners.png"))
		st.stats.money = keep[2]
		st.job.oncall_this_week = keep[3]
		st.stage = "weekend_action"
		await _shot(out.path_join(tag + "_home_day.png"))
		st.block = 3
		await _shot(out.path_join(tag + "_home_evening.png"))
		st.stage = keep[0]
		st.block = keep[1]
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(path: String) -> void:
	game.sim_changed.emit()
	await _frames(10)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
