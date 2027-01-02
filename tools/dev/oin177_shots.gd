## Dev helper (OIN-177): the next-step strip at phone, tablet and Fold sizes, in every kind of
## state, and the Profile sheet a tap opens. Saves the viewport, one pixel per art pixel.
## Never writes the player's save. Runs as a scene so the real autoloads are used:
##   godot --path . res://tools/dev/oin177_shots.tscn -- <out_dir>
extends Node

## Device pixels. The window gets the viewport each one would have, at one pixel per art pixel,
## because a desktop cuts a window taller than its screen.
const SIZES := {"small": Vector2i(270, 480), "phone": Vector2i(1080, 2400), "tablet": Vector2i(1600, 2560),
	"fold": Vector2i(2208, 1840), "fold_cover": Vector2i(1080, 2092)}

var hub: Hub
var sim: Sim
var out := "/tmp/oin177"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Game.saving_enabled = false
	get_tree().root.size = SIZES.small
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(2)
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	await _frames(6)
	hub = main.hub
	sim = Game.sim
	_play_to(1)
	for size: String in SIZES:
		get_tree().root.size = ScreenFit.compute(SIZES[size]).viewport
		await _frames(4)
		await _shot(size + "_day_two")
		sim.st.stats.money = -100.0
		sim.st.job.oncall_this_week = true
		await _shot(size + "_banners")
		sim.st.stats.money = 3000.0
		sim.st.job.oncall_this_week = false
	get_tree().root.size = SIZES.small
	hub._tap_next_step()
	await _shot("tap_profile")
	hub.modals.close_sheet()
	sim.st.skills.dbg.lvl = 2
	await _shot("done_toast", false)
	sim.st.skills.cod.lvl = 3
	sim.st.job.rep = 45.0
	sim.st.job.rating_history = ["meets"]
	sim.st.job.quarters_at_level = 1
	await _shot("all_set")
	sim.st.job.pip.active = true
	await _shot("plan_soon")
	sim.st.sprint.pip_sprint = true
	await _shot("plan_now")
	sim.st.job.pip.active = false
	sim.st.sprint.pip_sprint = false
	sim.debug_unemployed()
	_play_to(2)
	await _shot("unemployed")
	get_tree().quit()


func _play_to(day: int) -> void:
	var bot := BalancedBot.new(sim, "balanced", 4242)
	bot.play_until_day(day)
	while not sim.st.modals.is_empty():
		sim.resolve_modal({})


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String, hide_toast := true) -> void:
	if hide_toast:
		hub._toasts.clear()
		hub._next_toast()
	sim.changed.emit()
	await _frames(8)
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(shot_name + ".png"))
	print("%s %s: %s" % [shot_name, get_viewport().get_visible_rect().size, sim.next_promotion_step().text])
