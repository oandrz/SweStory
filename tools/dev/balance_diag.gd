## Balance diagnostics (OIN-25): per-level perf averages, promotion reach and timing in quarters,
## rating counts, peak stress and burnout warnings for one bot style.
##   godot --headless --script res://tools/dev/balance_diag.gd -- [--seeds 50] [--days 360] [--style balanced] [--why]
extends SceneTree
const DataScript := preload("res://scripts/core/data.gd")
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := int(args[args.find("--seeds")+1]) if args.has("--seeds") else 50
	var days := int(args[args.find("--days")+1]) if args.has("--days") else 360
	var style := args[args.find("--style")+1] if args.has("--style") else "balanced"
	var data = DataScript.new()
	var agg := {}
	var promo := {2: [], 3: [], 4: []}
	var peakS := []
	var warn := 0
	var burn := 0
	var rc := {}
	var walks := 0
	for i in seeds:
		var sim := Sim.new(data)
		sim.new_game("Bot", {"skin":0,"hair":0,"shirt":0}, 1000+i)
		var bot := BalancedBot.new(sim, style, 1000+i)
		var last := 1
		var pk := 0.0
		var steps := 0
		var lastb := 0
		while int(sim.st.day) < days and steps < 100000:
			var m := sim.current_modal()
			if not m.is_empty() and m.type == "perf_review" and not m.has("_seen"):
				m["_seen"] = true
				var b: Dictionary = m.breakdown
				rc[b.rating] = int(rc.get(b.rating,0)) + 1
				var L := int(m.level)
				if not agg.has(L): agg[L] = {"n":0,"d":0.0,"q":0.0,"c":0.0,"g":0.0,"rep":0.0,"score":0.0,"min":999,"max":-1}
				var a: Dictionary = agg[L]
				a.n += 1; a.d += b.delivery; a.q += b.quality; a.c += b.collab; a.g += b.growth; a.rep += b.rep_term; a.score += b.score
				a.min = mini(a.min, b.score); a.max = maxi(a.max, b.score)
			if not m.is_empty() and m.type == "event" and String(m.get("id", "")) == "EV_WB_BURNOUT_WARNING" and not m.has("_w"):
				m["_w"] = true; warn += 1
			if not bot.step(): break
			steps += 1
			pk = maxf(pk, sim.stress())
			var qb := int(sim.st.quarter_counters.burnouts)
			if qb > lastb: burn += qb - lastb
			lastb = qb
			if sim.level() > last: promo[sim.level()].append(float(sim.st.day)/30.0)
			last = sim.level()
		peakS.append(pk)
		if sim.level() == 3 and args.has("--why"):
			var un := []
			for c in sim.promotion_checklist():
				if not c.met: un.append(c.label)
			print("  stuck L3: ", un, " hist ", sim.st.job.rating_history.slice(-3), " denied ", sim.st.job.get("promo_denied", 0), " emp ", sim.st.job.employer_id)
		walks += int(sim.st.get("stats_walks", 0))
	print("style=%s seeds=%d" % [style, seeds])
	for L in agg:
		var a: Dictionary = agg[L]; var n := float(a.n)
		print("L%d n=%d D=%.0f Q=%.0f C=%.0f G=%.0f rep=%.1f score=%.1f [%d..%d]" % [L, a.n, a.d/n, a.q/n, a.c/n, a.g/n, a.rep/n, a.score/n, a.min, a.max])
	for l in [2,3,4]:
		var arr: Array = promo[l]; arr.sort()
		if arr.is_empty(): print("L%d 0%%" % l); continue
		print("L%d %d%% p10 Q%.1f med Q%.1f p90 Q%.1f" % [l, 100*arr.size()/seeds, arr[int(arr.size()*0.1)], arr[arr.size()/2], arr[int(arr.size()*0.9)]])
	peakS.sort()
	print("ratings ", rc, " walks/run-year %.1f" % (float(walks)/seeds/(days/120.0)))
	print("peak stress median %.0f p90 %.0f; burnouts %d; warning events %d" % [peakS[seeds/2], peakS[int(seeds*0.9)], burn, warn])
	quit(0)
