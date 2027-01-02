## Dev helper (OIN-253): the career split must change nothing a player sees. Plays a career through
## the real day loop at phone size and captures the hub on workdays, at the weekend and between
## jobs, plus each new card, with a fixed seed. Run it on the commit a PR starts from and on the PR,
## then compare the two folders with tools/dev/pixel_diff.gd. Never writes the player's save. Runs
## as a scene so the real autoloads are used:
##   godot --path . res://tools/dev/oin253_shots.tscn -- <out_dir>
extends Node

const SEED := 2530

var hub: Hub
var sim: Sim
var out := "/tmp/oin253_shots"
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
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, SEED)
	await _frames(6)
	hub = main.hub
	sim = Game.sim
	var bot := BalancedBot.new(sim, "balanced", SEED)
	bot.play_until_day(3)
	await _play(bot, 9, "work")        # days 3 to 8: workdays and the first weekend
	sim.debug_let_go()
	await _play(bot, 13, "between")    # four days between jobs
	get_tree().quit()


## Plays until `day`, one shot per new card and one of the hub on each new day and stage.
func _play(bot: BalancedBot, day: int, tag: String) -> void:
	var last = null
	var last_view := ""
	for i in 20000:
		if int(sim.st.day) >= day:
			return
		var m := sim.current_modal()
		if not m.is_empty() and not is_same(m, last):
			var what := String(m.get("type", "-"))
			if what == "info":
				what = String(m.get("title", "info")).to_snake_case()
			await _shot("%s_d%d_%s" % [tag, int(sim.st.day), what])
		var view := "%d_%s" % [int(sim.st.day), String(sim.st.stage)]
		if m.is_empty() and view != last_view and String(sim.st.stage) in ["block_action", "evening", "weekend_action"]:
			last_view = view
			await _shot("%s_d%d_hub_%s" % [tag, int(sim.st.day), String(sim.st.stage)])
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
	print("%s: %s %s money %s energy %d stress %d status %s" % [file, sim.calendar_label(), String(sim.st.stage),
		Data.money(sim.money()), roundi(sim.energy()), roundi(sim.stress()), String(sim.st.employment.status)])
