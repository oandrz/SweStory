## Dev helper (OIN-248): a new career's first standup and the all-hands after it, a plain day's standup,
## then the duck story after each of its three choices, and the office cat card's hints, at phone size in
## the real hub. Never writes the player's save. Runs as a scene so the real autoloads are used:
##   godot --path . res://tools/dev/oin248_shots.tscn -- <out_dir>
extends Node

var hub: Hub
var sim: Sim
var bot: BalancedBot
var out := "/tmp/oin248"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Game.saving_enabled = false
	Game.settings.auto_dismiss_standup = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)  # macOS slows a covered window to 1 fps
	get_tree().root.size = Vector2i(270, 480)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(2)
	await _start(main)
	await _until("standup")
	await _shot("1_first_standup")
	await _until("event")
	await _shot("2_next_card")
	while int(sim.st.day) < 2 or sim.current_modal().get("type", "") != "standup" or sim.meetings_on_day(int(sim.st.day)) > 0:
		bot.step()
	await _shot("3_later_standup")
	for choice in 3:
		await _start(main)
		bot.play_until_day(12)
		await _force("EV_STY_DUCK_GIFT")
		if choice == 0:
			await _shot("4_duck_gift")
		sim.resolve_modal({"choice": choice})
		sim.st.modals = sim.st.modals.slice(0, 1)
		await _shot("5_duck_choice_%d" % choice)
		while sim.current_modal().get("id", "") != "EV_STY_DUCK_MISSING":
			bot.step()
		await _shot("6_duck_missing_%d" % choice)
	await _force("EV_WB_OFFICE_CAT")
	await _shot("7_office_cat")
	get_tree().quit()


func _start(main: Node) -> void:
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 248)
	await _frames(6)
	hub = main.hub
	sim = Game.sim
	bot = BalancedBot.new(sim, "balanced", 248)
	bot.avoid_leave = true
	bot.apply_jobs = false


func _until(type: String) -> void:
	while sim.current_modal().get("type", "") != type:
		bot.step()


func _force(id: String) -> void:
	sim.st.modals = []
	sim.debug_force_event(id)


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
	print("%s: day %d %s %s" % [shot_name, int(sim.st.day), sim.current_modal().get("type", "-"), sim.current_modal().get("id", "")])
