## Headless bot runs (GDD 7.3 acceptance 1, 2, 4, 6).
##   godot --headless --script res://tools/run_bot.gd -- [--seeds 20] [--days 120] [--style balanced] [--treats] [--roundtrip]
## Prints one line per seed and a summary. Exit code 1 on a stuck game or save mismatch.
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")

var data


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := _arg(args, "--seeds", 10)
	var days := _arg(args, "--days", 120)
	var style := _sarg(args, "--style", "balanced")
	var roundtrip := args.has("--roundtrip")
	var treats := args.has("--treats")
	var verbose := args.has("--verbose")
	data = DataScript.new()
	if not data.load_errors.is_empty():
		printerr("data errors: ", data.load_errors)
		quit(1)
		return
	var failures := 0
	var promo_q := {2: [], 3: [], 4: []}
	var total_events := 0
	var min_events := 999
	var min_reviews := 999
	var all_seen := {}
	var ratings := {}
	var burnouts := 0
	var steps_total := 0
	for i in seeds:
		var seed_value := 1000 + i
		var sim := Sim.new(data)
		sim.new_game("Bot", {"skin": 0, "hair": 0, "shirt": 0}, seed_value)
		var bot := BalancedBot.new(sim, style, seed_value)
		bot.buy_treats = treats
		var promo_day := {}
		var modal_types := {}
		var burn := 0
		var steps := 0
		var stuck := false
		var last_level := sim.level()
		var last_burn := 0
		while int(sim.st.day) < days and steps < 100000:
			var m := sim.current_modal()
			if not m.is_empty():
				modal_types[m.type] = int(modal_types.get(m.type, 0)) + 1
				if m.type == "perf_review":
					var r: String = m.breakdown.rating
					ratings[r] = int(ratings.get(r, 0)) + 1
			if not bot.step():
				stuck = true
				break
			steps += 1
			if sim.level() > last_level:
				promo_day[sim.level()] = int(sim.st.day)
			last_level = sim.level()
			var qb := int(sim.st.quarter_counters.burnouts)
			if qb > last_burn:
				burn += qb - last_burn
			last_burn = qb
			if roundtrip and steps % 997 == 0:
				var s1 := Sim.save_json(sim.to_save())
				var sim2 := Sim.new(data)
				sim2.load_save(JSON.parse_string(s1))
				var s2 := Sim.save_json(sim2.to_save())
				if s1 != s2:
					printerr("seed %d: save round-trip mismatch at day %d" % [seed_value, int(sim.st.day)])
					failures += 1
					break
				sim = sim2
				bot.sim = sim2
		steps_total += steps
		var seen: Array = sim.st.career.seen_events
		for e in seen:
			all_seen[e] = true
		var reviews := int(modal_types.get("perf_review", 0))
		total_events += seen.size()
		min_events = mini(min_events, seen.size())
		min_reviews = mini(min_reviews, reviews)
		burnouts += burn
		for l in promo_day:
			promo_q[l].append(float(promo_day[l]) / 30.0)
		if stuck or steps >= 100000:
			failures += 1
			printerr("seed %d STUCK at %s stage=%s modal=%s" % [seed_value, sim.calendar_label(), sim.st.stage, sim.current_modal().get("type", "-")])
			for a in sim.available_actions():
				printerr("   ", a)
		print("seed %d: day %d L%d %s money %s rep %d events %d reviews %d burnouts %d steps %d promos %s status %s" % [
			seed_value, int(sim.st.day), sim.level(), sim.st.job.get("employer_id", ""), data.money(sim.money()), int(sim.rep()),
			seen.size(), reviews, burn, steps, str(promo_day), sim.st.employment.status])
		if verbose:
			print("   modals: ", modal_types)
	print("---")
	print("style=%s treats=%s seeds=%d days=%d" % [style, treats, seeds, days])
	for l in [2, 3, 4]:
		var arr: Array = promo_q[l]
		arr.sort()
		var med := "-" if arr.is_empty() else "Q%.1f" % (arr[arr.size() / 2])
		print("L%d reached in %d/%d runs, median %s" % [l, arr.size(), seeds, med])
	print("distinct events per run: avg %.1f min %d; distinct overall %d/%d" % [float(total_events) / seeds, min_events, all_seen.size(), data.events.size()])
	print("perf reviews per run min %d; ratings %s; burnouts total %d" % [min_reviews, str(ratings), burnouts])
	var never: Array = []
	for id in data.event_order:
		if not all_seen.has(id):
			never.append(id)
	print("never seen: ", never)
	print("failures: %d" % failures)
	quit(1 if failures > 0 else 0)


func _arg(args: PackedStringArray, name: String, default: int) -> int:
	var i := args.find(name)
	return int(args[i + 1]) if i >= 0 and i + 1 < args.size() else default


func _sarg(args: PackedStringArray, name: String, default: String) -> String:
	var i := args.find(name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else default


# Free the Data node: it never joins the tree, so it would leak at exit (QA OIN-24 B9).
func _finalize() -> void:
	if is_instance_valid(data):
		data.free()
