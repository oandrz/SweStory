## Dev helper (OIN-217): booked help sessions, from the "Onboarding Buddy" card to the morning they are
## settled, at phone size in the real hub. Two games: one attends two sessions and misses the last, one
## misses all three (a card uses up the turn each time). Then the same message on a morning with a card
## open. Never writes the player's save. Runs as a scene so the real autoloads are used:
##   godot --path . res://tools/dev/oin217_shots.tscn -- <out_dir>
extends Node

const TURNS := ["13:1", "14:1", "15:1"]

var hub: Hub
var sim: Sim
var bot: BalancedBot
var out := "/tmp/oin217"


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
	await _game(main, "paid", 2, false)
	await _game(main, "none", 0, false)
	await _game(main, "card_open", 0, true)
	get_tree().quit()


## Books the sessions with the real card, attends the first `attend`, misses the rest.
func _game(main: Node, tag: String, attend: int, leave: bool) -> void:
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 217)
	await _frames(6)
	hub = main.hub
	sim = Game.sim
	bot = BalancedBot.new(sim, "balanced", 217)
	bot.avoid_leave = true
	bot.apply_jobs = false
	bot.play_until_day(12)
	while not (sim.st.stage == "block_action" and sim.current_modal().is_empty()):
		bot.step()
	for id in Data.event_order:
		sim.st.event_state.cooldowns[id] = 9999
	sim.st.job.meeting_slots = []
	sim.events.push_event("EV_TEAM_BUDDY")
	if tag == "paid":
		await _shot("1_card")
	sim.resolve_modal({"choice": 0})
	# Fixed turns, so every run shows the same days.
	for i in TURNS.size():
		sim.st.forced_blocks[i].key = TURNS[i]
	var held := 0
	while int(sim.st.day) < 16:
		if sim.st.stage == "block_action" and sim.current_modal().is_empty() and sim.st.day_state.block_kind == "forced_help":
			if tag == "paid" and held == 0:
				await _shot("2_session")
			held += 1
			if held > attend:
				if leave and int(sim.st.day) == 15:
					sim.skip_days(2, false, "sick")
				sim.events.apply_effects({"skip_blocks": 1}, {})
				sim.advance()
				continue
		if int(sim.st.day) == 15 and sim.st.stage in ["evening", "day_end"]:
			hub._toasts.clear()
			hub._next_toast()
		bot.step()
	print("%s: day %d, held %d, modal %s, left %s %s" % [tag, int(sim.st.day), mini(held, attend), sim.current_modal().get("type", "-"), sim.st.forced_blocks, sim.st.forced_rewards])
	while not hub.toast_label.text.begins_with("Help sessions"):  # level-ups from the reward show first
		await get_tree().process_frame
	await _shot("3_morning_" + tag, false)
	if not leave:
		while sim.current_modal().get("type", "") != "end_of_day" and int(sim.st.day) == 16:
			bot.step()
		await _shot("4_end_of_day_" + tag)


func _frames(k: int) -> void:
	for i in k:
		await get_tree().process_frame


func _shot(shot_name: String, clear := true) -> void:
	if clear:
		hub._toasts.clear()
		hub._next_toast()
	sim.changed.emit()
	await _frames(8)
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(shot_name + ".png"))
	print("%s: day %d, rep %d, toast '%s'" % [shot_name, int(sim.st.day), int(sim.rep()), hub.toast_label.text if hub.toast_panel.visible else ""])
