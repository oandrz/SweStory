## Dev helper (OIN-213): a burnout and an extended leave played through the real day loop at phone
## size: the burnout card, each away card with its Stress line, the Welcome back card, the standup,
## the office on the first light day and its End of Day. Then the Welcome back card when the week
## is already at the meeting minimum, and a return inside the light-day cooldown (no card). Never
## writes the player's save. Runs as a scene so the real autoloads are used:
##   godot --path . res://tools/dev/oin213_shots.tscn -- <out_dir>
extends Node

var hub: Hub
var sim: Sim
var out := "/tmp/oin213"
var n := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Game.saving_enabled = false
	get_tree().root.size = Vector2i(270, 480)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(2)
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	await _frames(6)
	hub = main.hub
	sim = Game.sim
	var bot := BalancedBot.new(sim, "balanced", 4242)
	bot.play_until_day(12)
	await _leave(bot, "burnout")
	# A second burnout in the same quarter: extended leave, 10 light days.
	while sim.st.employment.light_days_left > 0 or not sim.current_modal().is_empty() or String(sim.st.stage) != "block_action":
		bot.step()
	# Within leave.light_cooldown_days this return would get no light days and no card (OIN-227),
	# so clear the cooldown to show the extended-leave card.
	sim.st.employment.light_started_day = -1
	await _leave(bot, "extended")
	# A third burnout inside the cooldown: the return is as before this PR, straight to the day.
	while not sim.current_modal().is_empty() or String(sim.st.stage) != "block_action":
		bot.step()
	await _leave(bot, "cooldown")
	# At the weekly meeting minimum the card doesn't promise a meeting fewer.
	sim.st.modals = []
	sim.st.employment.light_started_day = -1
	sim.st.meeting_mods.append({"value": -20, "until_day": -1})
	sim.career_model._start_light_days("burnout")
	sim.career_model._welcome_back_card()
	await _shot("welcome_back_at_meeting_minimum")
	get_tree().quit()


## Burns out now and plays on, one shot per new card, until the End of Day of the first day back.
func _leave(bot: BalancedBot, tag: String) -> void:
	sim.debug_burnout()
	var last = null
	var back := false
	var office := false
	var returned := false
	var burn_day := int(sim.st.day)
	for i in 4000:
		var m := sim.current_modal()
		if not m.is_empty() and not is_same(m, last):
			var what := String(m.get("type", "-"))
			if what == "info" and String(m.get("title", "")) == Data.s("career.return_title"):
				back = true
				what = "welcome_back"
			elif what == "info":
				what = String(m.get("title", "info")).to_snake_case()
			elif what == "away":
				what = "away_day_%d" % int(m.n)
			await _shot("%s_%s" % [tag, what])
			if (back or returned) and m.type == "end_of_day":
				return
		if int(sim.st.employment.skip_days_left) == 0 and int(sim.st.day) > burn_day:
			returned = true
		if (back or returned) and not office and m.is_empty() and String(sim.st.stage) == "block_action":
			office = true
			await _shot("%s_office_first_day_back" % tag)
		last = m if not m.is_empty() else null
		if not bot.step():
			return


func _frames(k: int) -> void:
	for i in k:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	n += 1
	hub._toasts.clear()
	hub._next_toast()
	sim.changed.emit()
	await _frames(8)
	await RenderingServer.frame_post_draw
	var file := "%02d_%s.png" % [n, shot_name]
	get_tree().root.get_texture().get_image().save_png(out.path_join(file))
	print("%s: day %d stress %d light %d meetings/wk %d target %.1f" % [file, int(sim.st.day), roundi(sim.stress()),
		int(sim.st.employment.light_days_left), sim.meetings_per_week(), sim.sprint_target()])
