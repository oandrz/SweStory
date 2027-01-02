## Dev helper (OIN-178): the performance plan cards, banners and standup line, and a normal
## Sprint Review without a plan, at phone size through the real career code. Never writes the
## player's save. Runs as a scene so the real autoloads are used:
##   godot --path . res://tools/dev/oin178_shots.tscn -- <out_dir>
extends Node

var hub: Hub
var sim: Sim
var out := "/tmp/oin178"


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
	_play_to(12)
	var cm := sim.career_model
	# A normal Sprint Review, no plan.
	sim.st.sprint.delivered = float(sim.st.sprint.committed)
	sim.sprint_model._sprint_review()
	await _shot("01_sprint_review_no_plan")
	_clear()
	sim.st.sprint.active = true
	# First low review, then the second in a row: the two start cards.
	var r := cm.perf_review_breakdown()
	r.rating = "ni"
	r.delivery = 55.0
	sim.st.job.low_streak = 0
	cm._after_rating(r)
	await _shot("02_first_low_review")
	_clear()
	cm._after_rating(r)
	await _shot("03_plan_start_a")
	sim.resolve_modal({})
	await _shot("04_plan_start_b")
	_clear()
	await _shot("05_banner_plan_next")
	# The plan sprint: banner and standup line.
	sim.st.sprint.pip_sprint = true
	sim.st.sprint.capacity = 13.0
	sim.st.sprint.away_days = 0
	sim.st.sprint.delivered = 4.0
	sim.st.sprint.pip_escapes_start = sim.st.quarter_counters.escaped_bugs
	await _shot("06_banner_plan_now")
	sim.push_modal({"type": "standup", "must_show": true, "badges": ""})
	await _shot("07_standup_plan_line")
	_clear()
	# The verdicts.
	var goal := cm.pip_goal()
	_verdict(goal, 0, 0, 0)
	await _shot("08_plan_passed")
	_verdict(ceil(goal * 0.6), 0, 0, 0)
	await _shot("09_plan_extended")
	_clear()
	await _shot("10_banner_plan_last_sprint")
	_verdict(0.0, 0, 5, 0)
	await _shot("11_plan_paused")
	_verdict(1.0, 0, 0, 1)
	await _shot("12_let_go")
	get_tree().quit()


func _verdict(done: float, bugs: int, away: int, extensions: int) -> void:
	_clear()
	sim.st.job.pip = {"active": true, "extensions": extensions}
	sim.st.sprint.active = true
	sim.st.sprint.pip_sprint = true
	sim.st.sprint.capacity = 13.0
	sim.st.sprint.away_days = away
	sim.st.sprint.delivered = done
	sim.st.sprint.pip_escapes_start = float(sim.st.quarter_counters.escaped_bugs) - bugs
	sim.st.day_state.away_counted = false
	sim.career_model._pip_review()


func _clear() -> void:
	while not sim.st.modals.is_empty():
		sim.resolve_modal({})


func _play_to(day: int) -> void:
	var bot := BalancedBot.new(sim, "balanced", 4242)
	bot.play_until_day(day)
	_clear()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	hub._toasts.clear()
	hub._next_toast()
	sim.changed.emit()
	await _frames(8)
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(shot_name + ".png"))
	print("%s: %s" % [shot_name, sim.current_modal().get("title", sim.current_modal().get("type", "-"))])
