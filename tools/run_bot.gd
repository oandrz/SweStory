## Headless bot runs (GDD 7.3 acceptance 1, 2, 4, 6).
##   godot --headless --script res://tools/run_bot.gd -- [--seeds 20] [--days 120] [--style balanced] [--treats] [--roundtrip] [--ratings] [--no-leave] [--ignore-warning] [--force-pip DAY] [--force-burnout DAY,DAY] [--force-let-go DAY] [--hash] [--verbose]
## Prints one line per seed and a summary. Exit code 1 on a stuck game, a save mismatch or an
## option it doesn't know (a mistyped option must not look like a pass).
## --ratings adds a "ratings seed N: ..." line per seed (each review in order, and whether the
## career had any leave), for comparing two builds seed by seed (OIN-178). --no-leave makes the
## bot turn down every event choice that can start days off. --force-pip DAY starts a performance
## plan on the first workday from DAY on, once per career, with the real start cards (OIN-178:
## normal runs start too few plans to measure how often players pass one). --force-burnout DAY,DAY
## burns the player out on the first workday turn from each DAY on, once each, the way the debug
## menu does (OIN-213: only the grinder burns out on its own, so this measures the return for the
## other styles; two days in one quarter give a burnout and then an extended leave).
## --force-let-go DAY lets the player go on the first workday turn from DAY on, once per career, the
## way the debug menu does (OIN-253: ordinary runs rarely lose a job, so the between-jobs rules
## need this to be covered by the proof in ARCHITECTURE.md 11.6). --hash adds a "hash seed N: ..."
## line per seed: one SHA-256 over the save after every step, so two builds that play differently
## at any step, or draw one random number more or less, print different hashes.
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")
const VALUE_OPTS := ["--seeds", "--days", "--style", "--force-pip", "--force-burnout", "--force-let-go"]
const FLAG_OPTS := ["--roundtrip", "--treats", "--verbose", "--ratings", "--no-leave", "--ignore-warning", "--hash"]

var data


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var bad := _unknown_option(args)
	if bad != "":
		printerr("unknown option: %s (known: %s)" % [bad, " ".join(VALUE_OPTS + FLAG_OPTS)])
		quit(1)
		return
	var seeds := _arg(args, "--seeds", 10)
	var days := _arg(args, "--days", 120)
	var style := _sarg(args, "--style", "balanced")
	var roundtrip := args.has("--roundtrip")
	var treats := args.has("--treats")
	var verbose := args.has("--verbose")
	var show_ratings := args.has("--ratings")
	var no_leave := args.has("--no-leave")
	var force_pip := _arg(args, "--force-pip", -1)
	var ignore_warning := args.has("--ignore-warning")
	var force_let_go := _arg(args, "--force-let-go", -1)
	var hash_saves := args.has("--hash")
	var force_burn: Array = []
	for x in _sarg(args, "--force-burnout", "").split(",", false):
		force_burn.append(int(x))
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
	var score_sum := 0.0
	var score_n := 0
	var burnouts := 0
	var steps_total := 0
	# OIN-178: career outcomes, counted from the cards shown (works on older builds too).
	var outcome := {"let_go": 0, "laid_off": 0, "pip_start": 0, "pip_forced": 0, "pip_pass": 0, "pip_pass_after_ext": 0, "pip_ext": 0,
		"pip_pause": 0, "low_card": 0, "leave_check_in": 0}
	var careers_let_go := 0
	var away_cards := 0
	var away_days_total := 0
	# OIN-213: after each burnout or extended leave, the first light_days (5) or light_days_extended
	# (10) workdays back. Same window on builds without light days, so two builds compare directly.
	var ret := {"returns": 0, "returns_ext": 0, "stayed_under_warning": 0, "reburn_in_window": 0, "max_sum": 0.0, "end_sum": 0.0, "end_n": 0}
	var extended_total := 0
	for i in seeds:
		var seed_value := 1000 + i
		var sim := Sim.new(data)
		sim.new_game("Bot", {"skin": 0, "hair": 0, "shirt": 0}, seed_value)
		var bot := BalancedBot.new(sim, style, seed_value)
		bot.buy_treats = treats
		bot.avoid_leave = no_leave
		bot.ignore_warning = ignore_warning
		var promo_day := {}
		var modal_types := {}
		var burn := 0
		var steps := 0
		var stuck := false
		var last_level := sim.level()
		var last_burn := 0
		var rating_seq: Array = []
		var had_leave := false
		var was_let_go := false
		var last_away_q := 0
		var last_modal = null
		var forced := false
		var burn_forced := 0
		var let_go_forced := false
		var hasher: HashingContext = null
		if hash_saves:
			hasher = HashingContext.new()
			hasher.start(HashingContext.HASH_SHA256)
		var in_ext := false
		var was_leave_kind := ""
		var win_left := 0
		var win_max := 0.0
		var win_day := -1
		while int(sim.st.day) < days and steps < 100000:
			if force_pip >= 0 and not forced and int(sim.st.day) >= force_pip and sim.employed() \
					and sim.current_modal().is_empty() and String(sim.st.stage) == "block_action" \
					and not bool(sim.st.job.pip.get("active", false)):
				forced = true
				outcome.pip_forced += 1
				sim.career_model._start_pip("delivery")
			if burn_forced < force_burn.size() and int(sim.st.day) >= int(force_burn[burn_forced]) and sim.employed() \
					and sim.current_modal().is_empty() and String(sim.st.stage) == "block_action" \
					and int(sim.st.employment.skip_days_left) == 0:
				burn_forced += 1
				sim.st.stats.stress = 100.0
				sim.career_model._start_burnout()
				sim.advance()
			if force_let_go >= 0 and not let_go_forced and int(sim.st.day) >= force_let_go and sim.employed() \
					and sim.current_modal().is_empty() and String(sim.st.stage) == "block_action":
				let_go_forced = true
				sim.debug_let_go()
			var m := sim.current_modal()
			if not m.is_empty() and not is_same(m, last_modal):
				modal_types[m.type] = int(modal_types.get(m.type, 0)) + 1
				if m.type == "perf_review":
					var r: String = m.breakdown.rating
					ratings[r] = int(ratings.get(r, 0)) + 1
					score_sum += float(m.breakdown.get("score", 0))
					score_n += 1
					rating_seq.append(r)
				elif m.type == "away":
					away_cards += 1
					had_leave = true
				elif m.type == "info":
					var title := String(m.get("title", ""))
					if title == data.s("career.let_go_title"):
						outcome.let_go += 1
						was_let_go = true
					elif title == data.s("career.laid_off_title"):
						outcome.laid_off += 1
					elif title == data.s("career.pip_title"):
						outcome.pip_start += 1
						in_ext = false
					elif title == data.s("career.pip_pass_title"):
						outcome.pip_pass += 1
						if in_ext:
							outcome.pip_pass_after_ext += 1
					elif title == data.s("career.pip_ext_title"):
						outcome.pip_ext += 1
						in_ext = true
					elif title == data.s("career.pip_pause_title"):
						outcome.pip_pause += 1
					elif title == data.s("career.low_title"):
						outcome.low_card += 1
					elif title == data.s("career.check_in_title") and String(m.get("text", "")) != data.s("career.check_in_text"):
						outcome.leave_check_in += 1
			last_modal = m if not m.is_empty() else null
			var aq := int(sim.st.quarter_counters.get("away_days", 0))
			if aq > last_away_q:
				away_days_total += aq - last_away_q
			last_away_q = aq
			# Leave: days booked, or today's turns given up while employed (burnout, sick from today).
			if int(sim.st.employment.skip_days_left) > 0 or (sim.employed() and bool(sim.st.day_state.skip_rest)
					and not String(sim.st.stage).begins_with("weekend")):
				had_leave = true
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
				if win_left > 0:
					ret.reburn_in_window += 1
					win_left = 0
			last_burn = qb
			# OIN-213: a burnout or extended leave just ended: watch Stress over the next workdays.
			var kind_now := String(sim.st.employment.skip_kind) if int(sim.st.employment.skip_days_left) > 0 else ""
			if was_leave_kind in ["burnout", "extended"] and kind_now == "" and sim.employed():
				ret.returns += 1
				if was_leave_kind == "extended":
					ret.returns_ext += 1
					extended_total += 1
				win_left = int(data.b("leave.light_days_extended" if was_leave_kind == "extended" else "leave.light_days", 10 if was_leave_kind == "extended" else 5))
				win_max = 0.0
				win_day = int(sim.st.day)
			was_leave_kind = kind_now
			if win_left > 0 and not String(sim.st.stage).begins_with("weekend"):
				win_max = maxf(win_max, sim.stress())
				if int(sim.st.day) != win_day:
					win_day = int(sim.st.day)
					win_left -= 1
					if win_left == 0:
						ret.max_sum += win_max
						ret.end_sum += sim.stress()
						ret.end_n += 1
						if win_max < float(data.b("stress.warning_at")):
							ret.stayed_under_warning += 1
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
			if hasher != null:
				hasher.update(_save_text(sim).to_utf8_buffer())
		steps_total += steps
		var seen: Array = sim.st.career.seen_events
		if burn > 0:
			had_leave = true
		if was_let_go:
			careers_let_go += 1
		if show_ratings:
			print("ratings seed %d: leave=%s %s" % [seed_value, had_leave, ",".join(rating_seq)])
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
		if hasher != null:
			print("hash seed %d: %s" % [seed_value, hasher.finish().hex_encode()])
		if verbose:
			print("   modals: ", modal_types)
	print("---")
	print("style=%s treats=%s seeds=%d days=%d force_pip=%d force_burnout=%s" % [style, treats, seeds, days, force_pip, str(force_burn)])
	if force_let_go >= 0:
		print("force_let_go=%d" % force_let_go)
	for l in [2, 3, 4]:
		var arr: Array = promo_q[l]
		arr.sort()
		var med := "-" if arr.is_empty() else "Q%.1f" % (arr[arr.size() / 2])
		print("L%d reached in %d/%d runs, median %s" % [l, arr.size(), seeds, med])
	print("distinct events per run: avg %.1f min %d; distinct overall %d/%d" % [float(total_events) / seeds, min_events, all_seen.size(), data.events.size()])
	print("perf reviews per run min %d; ratings %s; burnouts total %d; mean review score %.1f" % [min_reviews, str(ratings), burnouts, score_sum / maxf(score_n, 1)])
	print("careers let go %d/%d; cards: %s; away-day cards %d; days away counted %d (%.1f per career)" % [
		careers_let_go, seeds, str(outcome), away_cards, away_days_total, float(away_days_total) / seeds])
	print("returns from burnout %d (extended %d, extended leaves %.2f per career); window done %d: Stress stayed under %d in %d (%.0f%%), mean max %.1f, mean at end %.1f; burnout again inside the window %d" % [
		ret.returns, ret.returns_ext, float(extended_total) / seeds, ret.end_n, int(data.b("stress.warning_at")), ret.stayed_under_warning,
		100.0 * ret.stayed_under_warning / maxf(ret.end_n, 1), ret.max_sum / maxf(ret.end_n, 1), ret.end_sum / maxf(ret.end_n, 1), ret.reburn_in_window])
	var never: Array = []
	for id in data.event_order:
		if not all_seen.has(id):
			never.append(id)
	print("never seen: ", never)
	print("failures: %d" % failures)
	quit(1 if failures > 0 else 0)


## The save as `to_save()` writes it, built from a copy: `to_save()` snaps the live state, and
## snapping after every step could change how the game plays on (only save points snap it).
func _save_text(sim: Sim) -> String:
	var copy: Dictionary = sim.st.duplicate(true)
	Sim.snap_in_place(copy)
	copy.rng_state = str(sim.rng.state)
	return Sim.save_json(Sim.normalize(copy))


## The first argument that isn't a known option or the value after one, or "".
func _unknown_option(args: PackedStringArray) -> String:
	var i := 0
	while i < args.size():
		if args[i] in VALUE_OPTS:
			if i + 1 >= args.size():
				return args[i] + " (needs a value)"
			i += 2
		elif args[i] in FLAG_OPTS:
			i += 1
		else:
			return args[i]
	return ""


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
