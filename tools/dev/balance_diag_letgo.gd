## Balance diagnostics (OIN-25): workdays unemployed after a Let Go that follows a job switch.
##   godot --headless --script res://tools/dev/balance_diag_letgo.gd
extends SceneTree
const DataScript := preload("res://scripts/core/data.gd")
func _init() -> void:
	var data = DataScript.new()
	var days_out := []
	var best_first := []
	var lower := []
	for i in 60:
		var sim := Sim.new(data)
		sim.new_game("Bot", {"skin":0,"hair":0,"shirt":0}, 2000+i)
		var bot := BalancedBot.new(sim, "balanced", 2000+i)
		bot.apply_jobs = false
		bot.play_until_day(150)
		while not sim.current_modal().is_empty(): bot.step()
		bot.apply_jobs = true
		sim.st.career.job_hopper_until = sim.quarter_abs() + 4
		var lvl_before := sim.level()
		sim.career_model._let_go()
		var d0 := int(sim.st.day)
		var bp := 0.0
		var steps := 0
		while not sim.employed() and steps < 60000:
			for p in sim.st.job_market.postings: bp = maxf(bp, sim.interview_chance(p))
			if not bot.step(): break
			steps += 1
		days_out.append(int(sim.st.day) - d0)
		best_first.append(sim.level())
		lower.append(sim.level() < lvl_before)
	days_out.sort()
	print("days unemployed: med %d p90 %d max %d" % [days_out[30], days_out[54], days_out[-1]])
	print("rehired below the pre-Let-Go level: %d/60 (levels %s)" % [lower.count(true), str(best_first)])
	quit(0)
