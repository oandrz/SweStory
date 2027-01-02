## Headless test suite (GDD 7.3 acceptance 3, 4, 5).
##   godot --headless --script res://tools/run_tests.gd
## Exit code 1 if any test fails.
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")

var data
var failures: Array = []
var passed := 0


func _init() -> void:
	data = DataScript.new()
	test_save_roundtrip()
	test_reload_matches_unsaved()
	test_all_events_resolve()
	test_burnout()
	test_pip_let_go_rehire()
	test_job_switch()
	test_layoff()
	test_fresh_start()
	test_formulas()
	test_level_sprints_carry_over()
	test_shop_effects_from_data()
	test_oin25_promotion_guaranteed()
	test_oin25_balance()
	test_oin25_standup_must_show()
	test_oin248_standup_counts_meeting_cards()
	test_oin67_review_and_pip_lines()
	test_oin27_job_board()
	test_oin136_recruiter_boosts_card()
	test_oin27_counter_offer_window()
	test_oin27_pacing()
	test_oin33_eod_calendar()
	test_oin135_autosave_reload_once()
	test_oin27_settled_weekend()
	test_save_migration_v1()
	test_save_migration_v1_pre_oin27()
	test_save_v2_from_0_1_8()
	test_oin178_migrate_2_to_3()
	test_oin178_away_day_counting()
	test_oin178_lowered_targets()
	test_oin178_leave_check_in()
	test_oin178_no_layoff_roll_on_leave()
	test_oin178_burnout_never_lowers_rating()
	test_oin178_warning_each_climb()
	test_oin178_burnout_tips()
	test_oin178_pip_start()
	test_oin178_pip_review()
	test_oin178_pip_help_and_banner()
	test_oin178_migrate_pip()
	test_oin213_recovery_and_welcome_back()
	test_oin213_light_day_targets()
	test_oin213_light_day_edges()
	test_oin213_review_fixes_and_cooldown()
	test_oin213_migrate_3_to_4()
	test_oin178_pip_review_fixes()
	test_save_version_refused()
	test_oin75_choices_reordered()
	test_oin75_choice_reworded_or_removed()
	test_oin75_deleted_event_cards()
	test_oin79_shipped_hints()
	test_oin79_hint_if_else()
	test_oin79_hint_rules()
	test_oin80_effect_texts_and_skip_kind()
	test_oin216_sessions_end_with_the_job()
	test_oin217_missed_sessions()
	test_oin217_same_day_and_no_room()
	test_oin217_migrate_4_to_5()
	test_oin245_story_cards_wait()
	test_oin245_no_random_card_with_a_story()
	test_oin245_played_days()
	test_oin90_task_titles()
	test_oin168_string_keys_exist()
	test_oin168_placeholders()
	test_oin168_keys_built_in_code()
	test_oin168_no_text_in_code()
	test_oin168_old_words_are_gone()
	test_oin177_states()
	test_oin177_level_1()
	test_oin177_level_2()
	test_oin177_level_3()
	test_oin177_order_and_ties()
	test_oin177_countdown()
	test_oin177_time_at_level()
	test_oin177_checklist_rows()
	test_oin177_reads_only()
	test_frame_stats()
	test_oin164_feedback_report()
	test_oin164_feedback_log()
	test_oin164_play_log()
	test_oin180_first_days()
	test_oin180_planning_ends_together()
	test_oin180_bars_in_the_evening()
	test_oin180_windows()
	test_oin180_day_offset()
	test_oin180_replay()
	test_oin180_file()
	test_oin253_no_new_employment_checks()
	test_oin253_empty_path()
	for f in failures:
		printerr("FAIL: ", f)
	print("%d checks passed, %d failed" % [passed, failures.size()])
	quit(1 if failures.size() > 0 else 0)


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func fresh(seed_value := 7) -> Array:
	var sim := Sim.new(data)
	sim.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, seed_value)
	var bot := BalancedBot.new(sim, "balanced", seed_value)
	return [sim, bot]


func play_days(sim: Sim, bot: BalancedBot, n: int) -> bool:
	return bot.play_until_day(int(sim.st.day) + n) >= 0


# QA OIN-24 B8: a run that saves and reloads every day ends identical to one that never
# touches disk (float snapping happens at autosave, not only on load).
func test_reload_matches_unsaved() -> void:
	for seed_value in [3, 21]:
		var a: Array = fresh(seed_value)
		var b: Array = fresh(seed_value)
		for day in 60:
			play_days(a[0], a[1], 1)
			play_days(b[0], b[1], 1)
			var sb: Sim = b[0]
			check(sb.load_save(JSON.parse_string(Sim.save_json(sb.to_save()))), "B8 reload failed")
		var ja := Sim.save_json(a[0].to_save())
		var jb := Sim.save_json(b[0].to_save())
		check(ja == jb, "B8 seed %d: reloaded run drifted from unsaved run" % seed_value)


# GDD 7.3 #4: save -> load -> save gives identical JSON, including RNG state.
func test_save_roundtrip() -> void:
	var p := fresh(11)
	var sim: Sim = p[0]
	for day in [3, 17, 45, 95]:
		p[1].play_until_day(day)
		var s1 := Sim.save_json(sim.to_save())
		var sim2 := Sim.new(data)
		check(sim2.load_save(JSON.parse_string(s1)), "load_save failed")
		var s2 := Sim.save_json(sim2.to_save())
		check(s1 == s2, "round-trip mismatch at day %d" % day)
		# Same RNG stream after loading.
		check(sim.rng.randi() == sim2.rng.randi(), "rng diverged after load at day %d" % day)


# GDD 7.3 #3: every event can be forced, and every choice resolves without errors.
func test_all_events_resolve() -> void:
	var p := fresh(21)
	var sim: Sim = p[0]
	p[1].play_until_day(25)
	var snap := Sim.save_json(sim.to_save())
	var count := 0
	var played := {}  # what the outcome cards say was played
	for id in data.event_order:
		var e: Dictionary = data.events[id]
		for i in e.choices.size():
			for attempt in 2:
				var s := Sim.new(data)
				s.load_save(JSON.parse_string(snap))
				s.debug_set_seed(1000 + count * 7 + attempt)
				# Make conditional effects meaningful.
				s.st.job_market.offer = {"employer_id": "omnistack", "level": 1, "salary": 99000.0, "expires_day": int(s.st.day) + 3}
				s.debug_force_event(id)
				var m := s.current_modal()
				check(m.get("type") == "event" and m.get("id") == id, "%s did not open" % id)
				check(s.resolve_modal({"choice": i}), "%s choice %d did not resolve" % [id, i])
				var outcome := s.current_modal()
				check(outcome.get("type") == "event_outcome", "%s choice %d has no outcome card" % [id, i])
				played["%s: %s" % [outcome.get("id"), outcome.get("choice")]] = true
				var b := BalancedBot.new(s, "balanced", count)
				check(b.play_until_day(int(s.st.day) + 6) >= 0, "%s choice %d: game stuck afterwards" % [id, i])
				check(is_finite(s.money()) and s.energy() >= 0 and s.stress() <= 100, "%s choice %d: bad stats" % [id, i])
				count += 1
	# Read the files directly, so an event the loader drops is noticed too (OIN-80, G22).
	var shipped := {}
	for f in DirAccess.get_files_at("res://data/events"):
		for e in JSON.parse_string(FileAccess.get_file_as_string("res://data/events/" + f)).events:
			for c in e.choices:
				shipped["%s: %s" % [e.id, c.text]] = true
	check(not shipped.is_empty(), "no events in data/events")
	for c in shipped:
		check(played.has(c), "not played: " + c)
	check(played.size() == shipped.size(), "played %d choices, but data/events has %d" % [played.size(), shipped.size()])


## OIN-216: booked help sessions and their waiting reward end with the job they were booked in.
## A player who stays still does them and is paid.
func test_oin216_sessions_end_with_the_job() -> void:
	var ends := {
		"stay": func(_s: Sim) -> void: pass,
		"layoff": func(s: Sim) -> void: s.layoff(),
		"let go": func(s: Sim) -> void: s.career_model._let_go(),
		"job change": func(s: Sim) -> void: s.job_market_model._do_switch({"employer_id": "omnistack", "level": s.level(), "salary": 99000.0}),
	}
	for how: String in ends:
		var p := fresh(216)
		var sim: Sim = p[0]
		p[1].avoid_leave = true
		p[1].apply_jobs = false
		p[1].play_until_day(12)
		for id in data.event_order:  # no event cards: they can book sessions too, or use up a booked turn
			sim.st.event_state.cooldowns[id] = 9999
		sim.events.apply_effects({"forced_blocks": {"action": "help", "count": 3, "within_days": 10, "then": {"clout": 5}}}, {})
		check(sim.st.forced_blocks.size() == 3 and sim.st.forced_rewards.size() == 1, "OIN-216 %s: not booked" % how)
		ends[how].call(sim)
		var stays := how == "stay"
		if not stays:
			check(sim.st.forced_blocks.is_empty() and sim.st.forced_rewards.is_empty(), "OIN-216 %s: sessions or reward left" % how)
		var got := {"sessions": 0, "paid": 0}
		sim.toast.connect(func(text: String) -> void: got.paid += 1 if text == data.s("events.buddy_toast") else 0)
		var guard := 0
		while int(sim.st.day) < 26 and guard < 2000:
			guard += 1
			if sim.st.stage == "block_action" and sim.current_modal().is_empty() and sim.st.day_state.block_kind == "forced_help":
				got.sessions += 1
			check(p[1].step(), "OIN-216 %s: stuck on day %d" % [how, int(sim.st.day)])
		check(got == ({"sessions": 3, "paid": 1} if stays else {"sessions": 0, "paid": 0}), "OIN-216 %s: %s" % [how, got])


## OIN-217: attending at least one booked help session pays the full reward once none are left, and
## attending none pays nothing and says so. Which one was missed makes no difference. Missed here the
## three ways a player misses one: a card that uses up the turn, leave, and an interview on the turn.
func test_oin217_missed_sessions() -> void:
	var cases := {
		"all attended": ["go", "go", "go"],
		"last missed": ["go", "go", "card"],
		"last missed on leave": ["go", "go", "leave"],
		"last missed for an interview": ["go", "go", "interview"],
		"first two missed": ["card", "card", "go"],
		"only the middle one attended": ["card", "go", "card"],
		"all missed": ["card", "card", "card"],
	}
	for how: String in cases:
		var plan: Array = cases[how]
		var s := _booked_sim(plan.size())
		var sim: Sim = s[0]
		var seen := _session_toasts(sim)
		var last := 12 + plan.size()
		var attended := 0
		var guard := 0
		while int(sim.st.day) <= last and guard < 500:
			guard += 1
			var i := int(sim.st.day) - 13
			var at_turn: bool = sim.st.stage == "block_action" and sim.current_modal().is_empty() and int(sim.st.block) == 1 and i >= 0
			# The day before, so the last session's day is a day off, or has an interview on its turn.
			if at_turn and i == plan.size() - 2:
				if plan[-1] == "leave":
					sim.skip_days(1, false, "pto")
				elif plan[-1] == "interview":
					sim.st.job_market.interviews = [{"key": "%d:1" % last, "posting": sim.st.job_market.postings[0]}]
			if at_turn and sim.st.day_state.block_kind == "forced_help":
				if plan[i] == "card":
					sim.events.apply_effects({"skip_blocks": 1}, {})
					sim.advance()
					continue
				attended += 1
			if int(sim.st.day) == last and plan[-1] != "go":
				check(seen.is_empty(), "OIN-217 %s: settled before the next morning: %s" % [how, seen])
			check(s[1].step(), "OIN-217 %s: stuck on day %d" % [how, int(sim.st.day)])
		check(attended == plan.count("go"), "OIN-217 %s: attended %d" % [how, attended])
		var want: String = data.s("events.buddy_toast" if attended > 0 else "events.sessions_missed_toast")
		check(seen == [want], "OIN-217 %s: messages %s" % [how, seen])
		check(sim.st.flags.has("oin217_paid") == (attended > 0), "OIN-217 %s: paid %s" % [how, sim.st.flags.has("oin217_paid")])
		check(sim.st.forced_blocks.is_empty() and sim.st.forced_rewards.is_empty(), "OIN-217 %s: sessions or reward left" % how)
		# Settled in the morning: the End of Day sheet counts from the snapshot, so it must be older.
		if plan[-1] != "go":
			check(is_equal_approx(sim.clout() - float(sim.st.day_state.snapshot.clout), 5.0 if attended > 0 else 0.0), "OIN-217 %s: not in the day's summary" % how)


## OIN-217: two sessions of one booking on the same day. Missing the first doesn't hold back the
## reward when the second is attended. And a booking that found no free turn leaves no reward waiting.
func test_oin217_same_day_and_no_room() -> void:
	var s := _booked_sim(1)
	var sim: Sim = s[0]
	var seen := _session_toasts(sim)
	sim.st.forced_blocks = [{"key": "13:0", "action": "help", "group": 900}, {"key": "13:1", "action": "help", "group": 900}]
	var guard := 0
	while int(sim.st.day) < 14 and seen.is_empty() and guard < 200:
		guard += 1
		if sim.st.stage == "block_action" and sim.current_modal().is_empty() and int(sim.st.day) == 13 and int(sim.st.block) == 0:
			sim.events.apply_effects({"skip_blocks": 1}, {})
			sim.advance()
			continue
		s[1].step()
	check(int(sim.st.day) == 13 and seen == [data.s("events.buddy_toast")] and sim.st.forced_blocks.is_empty() and sim.st.forced_rewards.is_empty(),
		"OIN-217 same day: day %d, %s, %s" % [int(sim.st.day), seen, sim.st.forced_blocks])
	var day := int(sim.st.day)
	sim.st.job.meeting_slots = ["%d:0" % (day + 1), "%d:1" % (day + 1), "%d:2" % (day + 1)]
	sim.events.apply_effects({"forced_blocks": {"action": "help", "count": 1, "within_days": 1, "then": {"clout": 5}}}, {})
	check(sim.st.forced_blocks.is_empty() and sim.st.forced_rewards.is_empty(), "OIN-217 no room: a reward waits for no session")


## OIN-217, v4 -> v5: a real 0.2.0 save with a help session booked for today and a reward stuck since
## an earlier one was missed. Both count as attended, so both are paid: the stuck one next morning.
func test_oin217_migrate_4_to_5() -> void:
	for miss: bool in [false, true]:
		var d := load_fixture("save_v4.json")
		check(int(d.get("version", 0)) == 4 and d.forced_blocks.size() == 1 and d.forced_rewards.size() == 2
			and d.forced_blocks[0].key == "%d:2" % int(d.day), "save_v4: no session booked today, or no stuck reward")
		var sim := Sim.new(data)
		if not sim.load_save(d):
			check(false, "save_v4 did not load")
			return
		var want := d.duplicate(true)
		want.version = Sim.SAVE_VERSION
		for r in want.forced_rewards:
			r.attended = true
		check(Sim.save_json(sim.to_save()) == Sim.save_json(Sim.normalize(want)), "save_v4: load -> save changed more than the v5 step adds")
		check_roundtrip(sim, "save_v4 on load")
		var bot := BalancedBot.new(sim, "balanced", 1094)
		for id in data.event_order:  # no event cards: they can book sessions too
			sim.st.event_state.cooldowns[id] = 9999
		var seen := _session_toasts(sim)
		var day := int(sim.st.day)
		var guard := 0
		while int(sim.st.day) == day and guard < 200:
			guard += 1
			if miss and sim.st.stage == "block_action" and sim.current_modal().is_empty() and sim.st.day_state.block_kind == "forced_help":
				sim.events.apply_effects({"skip_blocks": 1}, {})
				sim.advance()
				continue
			if int(sim.st.day) == day and int(sim.st.block) < 2:
				check(seen.is_empty(), "save_v4: paid too early")
			bot.step()
		check(seen == [data.s("events.buddy_toast"), data.s("events.buddy_toast")], "save_v4 (missed: %s): messages %s" % [miss, seen])
		check(sim.st.forced_blocks.is_empty() and sim.st.forced_rewards.is_empty(), "save_v4 (missed: %s): sessions or reward left" % miss)
		check(play_days(sim, bot, 15), "save_v4: bot got stuck")
		check_roundtrip(sim, "save_v4 after 15 days")


## A game on day 12 with no event cards to come and `n` help sessions booked, midday on day 13 and the
## days after. Returns [sim, bot].
func _booked_sim(n: int) -> Array:
	var p := fresh(217)
	var sim: Sim = p[0]
	p[1].avoid_leave = true
	p[1].apply_jobs = false
	p[1].play_until_day(12)
	for id in data.event_order:
		sim.st.event_state.cooldowns[id] = 9999
	sim.st.job.meeting_slots = []
	sim.events.apply_effects({"forced_blocks": {"action": "help", "count": 1, "within_days": 1, "then": {"clout": 5, "set_flags": ["oin217_paid"]}}}, {})
	check(sim.st.forced_rewards.size() == 1 and sim.st.forced_rewards[0].attended == false, "OIN-217: not booked: %s" % [sim.st.forced_rewards])
	sim.st.forced_rewards[0].group = 900
	sim.st.forced_blocks = range(n).map(func(i): return {"key": "%d:1" % (13 + i), "action": "help", "group": 900})
	return p


## The help-session messages shown from now on, in order.
func _session_toasts(sim: Sim) -> Array:
	var seen: Array = []
	var ours := [data.s("events.buddy_toast"), data.s("events.sessions_missed_toast")]
	sim.toast.connect(func(text: String) -> void:
		if ours.has(text):
			seen.append(text))
	return seen


## OIN-80 (G15): the texts that event effects show come from strings/en.json, and the away screen's
## kind comes from the event data.
func test_oin80_effect_texts_and_skip_kind() -> void:
	var sim: Sim = fresh(80)[0]
	var toasts: Array = []
	sim.toast.connect(func(text: String) -> void: toasts.append(text))
	sim.events.apply_effects({"hook": "mentor"}, {})
	var key := "%d:%d" % [int(sim.st.day), int(sim.st.block)]
	sim.st.forced_blocks = [{"key": key, "action": "help", "group": 1}]
	sim.st.forced_rewards = [{"group": 1, "effects": {}}]
	sim.action_tray._consume_forced_block()
	check(toasts == ["Odessa is now your mentor.", "Help sessions done!"], "OIN-80 toasts: %s" % [toasts])
	sim.st.sprint.tasks = [sim.make_task("chore", 2, "Something else")]
	sim.events.apply_effects({"swap_task_out": true}, {})
	check(sim.st.sprint.tasks[0].title == "Benji's sharing ask", "OIN-80 swapped task: %s" % [sim.st.sprint.tasks[0].title])
	for row in [["EV_LRN_CONFERENCE", "conference"], ["EV_WB_SNIFFLES", "sick"], ["EV_WB_BURNOUT_WARNING", "pto"]]:
		var kinds := {}
		for c in data.events[row[0]].choices:
			for o in c.get("outcomes", []) + c.get("result", {}).get("success", []) + c.get("result", {}).get("fail", []):
				if o.get("effects", {}).has("skip_days"):
					sim.st.employment.skip_kind = ""
					sim.events.apply_effects({"skip_days": o.effects.skip_days.merged({"n": 2}, true)}, {})
					kinds[sim.st.employment.skip_kind] = true
		check(kinds.keys() == [row[1]], "OIN-80 %s away kinds: %s" % [row[0], kinds.keys()])


# GDD 3.9 burnout: rest of day + 3 days skipped, then S = 30.
func test_burnout() -> void:
	var p := fresh(31)
	var sim: Sim = p[0]
	p[1].play_until_day(4)
	sim.debug_burnout()
	check(sim.st.employment.skip_kind == "burnout" and int(sim.st.employment.skip_days_left) == 3, "burnout did not start")
	check(int(sim.st.quarter_counters.burnouts) == 1, "burnout not counted")
	var start := int(sim.st.day)
	play_days(sim, p[1], 4)
	check(sim.st.employment.skip_kind != "burnout", "burnout did not end")  # an event may have started a day off (OIN-161)
	check(int(sim.st.day) >= start + 4, "days did not pass")
	# Second burnout in the quarter -> Extended Leave.
	var q0 := sim.quarter_abs()
	sim.debug_burnout()
	if sim.quarter_abs() == q0 and int(sim.st.quarter_counters.burnouts) == 2:
		check(sim.st.employment.skip_kind == "extended" and int(sim.st.employment.skip_days_left) == 10, "extended leave did not start")
	play_days(sim, p[1], 12)
	check(sim.st.employment.skip_kind != "extended", "extended leave did not end")


# GDD 3.9 PIP -> Let Go -> unemployed -> re-hired.
func test_pip_let_go_rehire() -> void:
	var p := fresh(41)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	bot.play_until_day(15)
	sim.debug_pip()
	bot.style = "lazy"
	bot.play_until_day(30)  # PIP sprint is 20-29; reviewed at end of day 29
	# OIN-178: the plan may pass, be extended, pause for leave or end in Let go. The verdicts have
	# their own test (test_oin178_pip_review); this one checks the way back to work.
	var outcome := "employed" if sim.employed() else "unemployed"
	if sim.employed():
		sim.debug_let_go()
	check(not sim.employed(), "not unemployed after Let Go")
	bot.style = "balanced"
	var guard := 0
	while not sim.employed() and guard < 20:
		play_days(sim, bot, 10)
		guard += 1
	check(sim.employed(), "never re-hired after Let Go (PIP outcome: %s)" % outcome)


# GDD 3.7 job switch at the next sprint boundary; Rep and counters reset.
func test_job_switch() -> void:
	var p := fresh(51)
	var sim: Sim = p[0]
	p[1].play_until_day(12)
	sim.st.job.rep = 20.0  # no counter-offer
	sim.debug_offer("omnistack", 1)
	check(sim.current_modal().get("type") == "offer", "offer modal missing")
	sim.resolve_modal({"decision": "accept"})
	check(sim.st.job_market.pending_switch != null, "no pending switch after accept")
	p[1].play_until_day(21)
	check(sim.st.job.employer_id == "omnistack", "did not switch employer")
	check(int(sim.st.job.sprints_at_employer) == 1, "ramp-up not reset")
	check(absf(sim.rep() - (30.0 + sim.clout() / 4.0)) < 6.0, "rep not reset on switch")
	# Counter-offer path.
	var p2 := fresh(52)
	var s2: Sim = p2[0]
	p2[1].play_until_day(12)
	s2.st.job.rep = 80.0
	var countered := false
	for i in 12:
		s2.debug_set_seed(500 + i)
		s2.debug_offer("pebblebyte", 1)
		s2.resolve_modal({"decision": "accept"})
		if s2.current_modal().get("id", "") == "EV_JOB_COUNTER_OFFER":
			countered = true
			s2.resolve_modal({"choice": 0})
			check(s2.has_flag("flight_risk"), "counter accepted but no flight_risk")
			break
		s2.st.job_market.pending_switch = null
		while not s2.current_modal().is_empty():
			s2.resolve_modal({})
	check(countered, "counter-offer never fired")


# GDD 3.9 layoff: severance 8 weeks, laid_off for 2 quarters.
func test_layoff() -> void:
	var p := fresh(61)
	var sim: Sim = p[0]
	p[1].play_until_day(8)
	var m0 := sim.money()
	sim.debug_layoff()
	sim.resolve_modal({"choice": 0})
	check(not sim.employed(), "not unemployed after layoff")
	check(sim.money() > m0, "no severance")
	check(int(sim.st.career.laid_off_until) > sim.quarter_abs(), "laid_off not set")
	check(sim.st.job_market.postings.size() >= 3, "job board not refreshed")


# GDD 3.9 Fresh Start -> New Game+.
func test_fresh_start() -> void:
	var p := fresh(71)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	bot.play_until_day(70)
	var lvl := sim.level()
	var cod_xp := sim.total_xp("cod")
	sim.debug_unemployed()
	sim.st.stats.money = -6000.0
	bot.apply_jobs = false
	var guard := 0
	while int(sim.st.career.ng_plus_count) == 0 and guard < 200:
		if not bot.step():
			break
		guard += 1
	check(int(sim.st.career.ng_plus_count) == 1, "Fresh Start did not lead to New Game+")
	check(sim.employed() and sim.st.job.employer_id == "harborline", "NG+ not employed at Harborline")
	check(sim.level() == maxi(1, lvl - 1), "NG+ level wrong")
	check(absf(sim.total_xp("cod") - cod_xp * 0.25) < 60.0, "NG+ did not keep 25% XP")
	check(absf(sim.money() - 3000.0) < 1.0 or int(sim.st.day) > 0, "NG+ money wrong")


func test_formulas() -> void:
	var p := fresh(81)
	var sim: Sim = p[0]
	# XP curve 50 n^2: 14,250 cumulative to level 10.
	var total := 0
	for n in range(1, 10):
		total += sim.xp_to_next(n)
	check(total == 14250, "xp curve total %d" % total)
	# Take-home at $80k = $2,215 per sprint.
	sim.st.job.salary = 80000.0
	check(absf(sim.take_home_per_sprint() - 2215.38) < 0.1, "take-home wrong")
	# Skill check p = clamp(0.5 + 0.1 (skill - difficulty), 0.10, 0.95).
	check(absf(sim.events.check_chance({"skill": "dbg", "difficulty": 3}) - 0.3) < 0.001, "check chance wrong")
	# Efficiency at skill 1, full energy, low stress, debt 35: (0.68) x (1 - 35/400).
	sim.st.job.debt = 35.0
	sim.st.stats.stress = 10.0
	var t := {"type": "feature", "eff_mult": 1.0}
	check(absf(sim.efficiency_for(t, 100.0) - 0.68 * (1.0 - 35.0 / 400.0)) < 0.0001, "efficiency wrong")
	# Interview chance is a probability.
	sim._refresh_postings()
	for po in sim.st.job_market.postings:
		var c := sim.interview_chance(po)
		check(c >= 0.0 and c <= 1.0, "interview chance out of range")


# GDD 3.5 [2]: a quarter counts toward quarters_at_level if 2 of its sprints were at the
# current level at ANY employer. Switch at the start of the quarter's 3rd sprint.
func test_level_sprints_carry_over() -> void:
	var p := fresh(91)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	bot.apply_jobs = false
	bot.play_until_day(14)  # sprint 2 of quarter 1, sprint day 5
	sim.st.job.rep = 20.0  # no counter-offer
	sim.debug_offer("omnistack", sim.level())
	sim.resolve_modal({"decision": "accept"})
	check(sim.st.job_market.pending_switch != null and int(sim.st.job_market.pending_switch.start_day) == 20, "switch not set for day 20")
	var q0 := int(sim.st.job.quarters_at_level)
	bot.play_until_day(21)
	check(sim.st.job.employer_id == "omnistack", "carry-over test: did not switch")
	check(int(sim.st.job.level_sprints_q) == 2, "level sprints not carried over: %d" % int(sim.st.job.level_sprints_q))
	bot.play_until_day(31)
	check(int(sim.st.job.quarters_at_level) == q0 + 1 or sim.level() > 1, "quarter with a mid-quarter switch did not count")


# Desk Shop values come from data/shop.json, not code.
func test_shop_effects_from_data() -> void:
	var p := fresh(92)
	var sim: Sim = p[0]
	sim.st.inventory.desk_items = ["chair", "monitor", "espresso", "headphones", "plant", "keyboard"]
	var shop: Dictionary = {}
	for it in data.shop.desk_items:
		shop[it.id] = it.effect
	check(absf(sim.item_effect("morning_energy", 0.0) - float(shop.chair.morning_energy)) < 0.001, "chair effect not from data")
	check(absf(sim.item_effect("efficiency_mult", 1.0, false, true) - float(shop.monitor.efficiency_mult)) < 0.001, "monitor effect not from data")
	check(absf(sim.item_effect("coffee_energy", 15.0, true) - float(shop.espresso.coffee_energy)) < 0.001, "espresso effect not from data")
	check(absf(sim.item_effect("meeting_stress", 3.0, true) - float(shop.headphones.meeting_stress)) < 0.001, "headphones effect not from data")
	check(absf(sim.item_effect_xp("cod") - float(shop.keyboard.xp_bonus.cod)) < 0.001, "keyboard effect not from data")
	check(absf(sim.weekly_expenses() - (float(data.b("expenses.base")) + float(data.b("expenses.salary_pct")) * float(sim.st.job.salary))) < 0.01, "weekly expenses wrong")


# Free the Data node: it never joins the tree, so it would leak at exit (QA OIN-24 B9).
func _finalize() -> void:
	if is_instance_valid(data):
		data.free()


# OIN-25 (supersedes OIN-27 1c): promotions are guaranteed once every requirement is met.
# The committee code stays as a dormant fallback that only rolls if promotion.chance is configured.
func test_oin25_promotion_guaranteed() -> void:
	var p := fresh(101)
	var sim: Sim = p[0]
	check(not data.balance.promotion.has("chance"), "promotion.chance still in balance.json")
	var need_q := maxi(int(data.level_info(1).min_quarters) + int(sim.employer().get("promo_quarters_mod", 0)), 1)
	sim.st.job.quarters_at_level = need_q
	sim.st.job.rating_history = ["exceeds"]
	check(sim.promotion_committee_chance() == 1.0, "committee base L1 not guaranteed")
	sim.st.job.rating_history = ["outstanding"]
	check(sim.promotion_committee_chance() == 1.0, "committee outstanding not guaranteed")
	sim.st.job.rep = 90.0
	for s in Sim.SKILLS:
		sim.st.skills[s].lvl = 9
	check(sim.promotion_committee_row() == 1.0, "guaranteed row not 1.0 when all met")
	# No RNG: every seed promotes, and no miss dialog is queued.
	var rng_state := sim.rng.state
	sim.st.modals = []
	check(sim._promotion_check() and sim.level() == 2, "not promoted with every requirement met")
	check(sim.rng.state == rng_state, "promotion check consumed RNG")
	for m in sim.st.modals:
		check(not String(m.get("text", "")).contains("Calibration"), "committee miss dialog shown")
	# Dormant fallback: a configured committee at 0% still blocks (one-line re-enable).
	var p2 := fresh(102)
	var sim2: Sim = p2[0]
	sim2.st.job.quarters_at_level = 9
	sim2.st.job.rating_history = ["exceeds"]
	sim2.st.job.rep = 90.0
	for s in Sim.SKILLS:
		sim2.st.skills[s].lvl = 9
	data.balance.promotion["chance"] = {"base": {"1": -10.0}, "per_outstanding": 0.0, "per_extra_quarter": 0.0}
	sim2.st.modals = []
	check(not sim2._promotion_check() and sim2.level() == 1, "dormant committee at 0% still promoted")
	data.balance.promotion.erase("chance")


## Zeroes the quarter counters that feed the perf score, so a test can set only what it needs.
func _clear_perf(sim: Sim) -> void:
	var qc: Dictionary = sim.st.quarter_counters
	for k in ["delivered_points", "escaped_bugs", "incidents_caused", "debt_tasks_done", "reviews", "helps",
			"collab_event_points", "learn_blocks", "skill_levelups", "perf_bonus", "burnouts"]:
		qc[k] = 0
	sim.st.job.ramp_q = []


# OIN-25: Quality x shipped, the Outstanding gate, the Pebblebyte lower posting.
func test_oin25_balance() -> void:
	var p := fresh(141)
	var sim: Sim = p[0]
	_clear_perf(sim)
	var exp := sim.expected_points() * 3.0
	sim.st.quarter_counters.delivered_points = exp * 0.5
	var b := sim.perf_review_breakdown()
	check(absf(float(b.delivery) - 50.0) < 0.01, "delivery not 50 at half the expected points")
	check(absf(float(b.quality) - 50.0) < 0.01 and absf(float(b.quality_raw) - 100.0) < 0.01, "Quality not halved at D=50")
	check(absf(float(b.quality_scale) - 0.5) < 0.001, "quality_scale not 0.5 at D=50")
	sim.st.quarter_counters.delivered_points = exp * 2.0
	b = sim.perf_review_breakdown()
	check(absf(float(b.delivery) - float(data.b("perf.delivery_cap"))) < 0.01, "delivery not capped")
	check(float(b.quality_scale) == 1.0 and absf(float(b.quality) - 100.0) < 0.01, "Quality scaled above D=100")
	# Score well above Outstanding, Collab and Growth 0: the gate drops it to Exceeds.
	sim.st.quarter_counters.perf_bonus = 40
	b = sim.perf_review_breakdown()
	check(int(b.score) >= 88, "gate test score below Outstanding min")
	check(b.rating == "exceeds" and b.gate_failed == "outstanding", "gate failure did not turn Outstanding into Exceeds")
	sim.st.quarter_counters.reviews = 20  # Collab 60
	b = sim.perf_review_breakdown()
	check(b.rating == "outstanding" and b.gate_failed == "", "gate passed but not Outstanding")
	sim.st.quarter_counters.delivered_points = exp * 0.99  # Delivery 99 < 100
	b = sim.perf_review_breakdown()
	check(int(b.score) >= 88 and b.rating == "exceeds", "Outstanding with Delivery under 100")
	# Lower posting: Pebblebyte, from 2 weeks unemployed, never under the 25% floor.
	sim.debug_unemployed()
	sim.st.career.laid_off_until = -1
	for s in Sim.SKILLS:
		sim.st.skills[s].lvl = 1
	sim.st.employment.unemployed_weeks = 1
	sim._refresh_postings()
	check(sim.st.job_market.postings.size() == 3, "lower posting before 2 weeks unemployed")
	sim.st.employment.unemployed_weeks = 2
	for i in 10:
		sim._refresh_postings()
		var ps: Array = sim.st.job_market.postings
		check(ps.size() == 4, "no lower posting after 2 weeks unemployed")
		check(ps[-1].employer_id == "pebblebyte", "lower posting not at Pebblebyte")
		check(sim.interview_chance(ps[-1]) >= 0.25, "Pebblebyte lower posting below 25%")
	# An unknown employer id falls back to a random tier instead of crashing.
	var jobs: Dictionary = data.balance.jobs
	jobs.unemployed_lower_employer = "no_such_employer"
	sim._refresh_postings()
	var ps2: Array = sim.st.job_market.postings
	check(ps2.size() == 4 and data.employers.has(ps2[-1].employer_id), "unknown lower employer not handled")
	jobs.unemployed_lower_employer = "pebblebyte"
	# The gate-fail string takes the gate numbers from balance.json.
	check(data.s("perf.gate_fail").count("%d") == 2, "perf.gate_fail must format the 2 gate numbers")


# OIN-245: later story cards keep to quiet days. These two are always eligible at 50 days in the job.
const STORY_A := "EV_STY_RIN_FAVOR"
const STORY_B := "EV_STY_NULL_CHAIR"
const STORY_LATER := "EV_STY_MENTEE_SHOUTOUT"  # not before 36 days at the employer


## A morning with these chains queued. `calendar` picks a day with or without a calendar card.
func _story_morning(chains: Array, calendar: bool, seed_value := 245) -> Sim:
	var sim: Sim = fresh(seed_value)[0]
	sim.st.modals = []
	sim.st.block = 0
	sim.st.job.days_at_employer = 50
	sim.st.event_state.chains = []
	for d in range(40, 60):
		sim.st.day = d
		if sim.weekday() < 4 and sim.events.has_event_due_today() == calendar:
			sim.st.day = d + 1
			var quiet_next := not sim.events.has_event_due_today()
			sim.st.day = d
			if quiet_next:
				break
	for c: Array in chains:
		sim.st.event_state.chains.append({"event_id": c[0], "due_day": int(sim.st.day) + int(c[1])})
	return sim


## The chained and calendar cards the morning shows, without the random roll's.
func _morning_cards(sim: Sim) -> Array:
	sim.st.modals = []
	var foreseen: Array = sim.events._due_today().map(func(e: Dictionary) -> String: return e.id)
	sim.events.on_block_start()
	var out: Array = []
	for m in sim.st.modals:
		if data.events[m.id].get("scheduled", false):
			out.append(String(m.id))
	check(foreseen == out, "OIN-245: the standup foresaw %s, the morning showed %s" % [foreseen, out])
	return out


func _stories_in(ids: Array) -> Array:
	return ids.filter(func(id: String) -> bool: return EventEngine.is_story_card(id))


func test_oin245_story_cards_wait() -> void:
	# On a calendar-card day the story waits. It shows the next morning.
	var sim := _story_morning([[STORY_A, 0]], true)
	var due := int(sim.st.day)
	var cards := _morning_cards(sim)
	check(not cards.is_empty() and _stories_in(cards).is_empty(), "OIN-245: story shown next to a calendar card: %s" % [cards])
	check(sim.st.event_state.chains == [{"event_id": STORY_A, "due_day": due}], "OIN-245: the waiting card changed: %s" % [sim.st.event_state.chains])
	# It survives a save, unchanged.
	var saved := Sim.save_json(sim.to_save())
	var loaded := Sim.new(data)
	check(loaded.load_save(JSON.parse_string(saved)), "OIN-245: save with a waiting story doesn't load")
	check(Sim.save_json(loaded.to_save()) == saved, "OIN-245: save with a waiting story isn't byte-identical")
	loaded.st.day = due + 1
	check(loaded.events.has_event_due_today(), "OIN-245: the standup doesn't know about the waiting story")
	check(_stories_in(_morning_cards(loaded)) == [STORY_A], "OIN-245: the waiting story didn't show the next morning")
	check(loaded.st.event_state.chains.is_empty(), "OIN-245: the story stayed queued after it showed")

	# Two due stories: one a morning, the longest-waiting first, whatever the queue order.
	for order: Array in [[[STORY_A, 0], [STORY_B, -1]], [[STORY_B, -1], [STORY_A, 0]]]:
		sim = _story_morning(order, false)
		check(_morning_cards(sim) == [STORY_B], "OIN-245: the longest-waiting story isn't first")
		sim.st.day = int(sim.st.day) + 1
		check(_morning_cards(sim) == [STORY_A], "OIN-245: the second story didn't show the next morning")
	# Due the same day: the one queued first.
	sim = _story_morning([[STORY_A, 0], [STORY_B, 0]], false)
	check(_morning_cards(sim) == [STORY_A], "OIN-245: a tie isn't settled by the queue order")

	# A story whose conditions fail is dropped at once: it holds nothing back, and it doesn't wait.
	for calendar: bool in [false, true]:
		sim = _story_morning([[STORY_LATER, -3], [STORY_B, 0]], calendar)
		sim.st.job.days_at_employer = 20
		check(_stories_in(_morning_cards(sim)) == ([] if calendar else [STORY_B]), "OIN-245: a dropped story held another back")
		var left: Array = sim.st.event_state.chains.map(func(c: Dictionary) -> String: return c.event_id)
		check(left == ([STORY_B] if calendar else []), "OIN-245: after a dropped story, still queued: %s" % [left])

	# Other chains show on their day, next to anything, in queue order. So does a story next to them.
	sim = _story_morning([["EV_ONCALL_POSTMORTEM", 0], [STORY_A, 0], ["EV_LRN_EARLY_EXPERT", 0], [STORY_B, 1]], false)
	check(_morning_cards(sim) == ["EV_ONCALL_POSTMORTEM", STORY_A, "EV_LRN_EARLY_EXPERT"], "OIN-245: other chains changed on a quiet day")
	check(sim.st.event_state.chains.size() == 1, "OIN-245: a story due tomorrow left the queue")
	sim = _story_morning([["EV_ONCALL_POSTMORTEM", 0], ["EV_LRN_EARLY_EXPERT", 0]], true)
	cards = _morning_cards(sim)
	check(cards.slice(-2) == ["EV_ONCALL_POSTMORTEM", "EV_LRN_EARLY_EXPERT"] and cards.size() > 2, "OIN-245: other chains wait on a calendar day: %s" % [cards])

	# Only the prefix makes a story card.
	check(EventEngine.is_story_card(STORY_A) and not EventEngine.is_story_card("EV_ONCALL_POSTMORTEM"), "OIN-245: is_story_card")


func test_oin245_no_random_card_with_a_story() -> void:
	var random_cards := {"story": 0, "other chain": 0, "calendar day, story waiting": 0}
	for i in 120:
		for how: String in random_cards:
			var chain := "EV_ONCALL_POSTMORTEM" if how == "other chain" else STORY_A
			var sim := _story_morning([[chain, 0]], how.begins_with("calendar"), 1000 + i)
			for b in 3:
				sim.st.block = b
				sim.events.on_block_start()
			for m in sim.st.modals:
				if not data.events[m.id].get("scheduled", false):
					random_cards[how] += 1
	check(random_cards["story"] == 0, "OIN-245: %d random cards on story days" % random_cards["story"])
	# About 45% of days have one: 1 - (1 - roll_p)^3. They must not disappear from the other days.
	check(random_cards["other chain"] > 30, "OIN-245: a chain that isn't a story stopped the random cards")
	check(random_cards["calendar day, story waiting"] > 30, "OIN-245: a story that only waits stopped the random cards")


## Real days through the normal loop. The all-hands card is on day 1 of every quarter, so a story
## due then shows a day later, and the standup sheet opens on both mornings.
func test_oin245_played_days() -> void:
	var p := fresh(246)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	bot.apply_jobs = false
	bot.avoid_leave = true
	bot.play_until_day(59)
	sim.st.event_state.chains = [{"event_id": "EV_STY_DUCK_MISSING", "due_day": 60}]
	var cards := {60: [], 61: []}
	var standup_opens := {}
	var last := {}
	var guard := 0
	while int(sim.st.day) <= 61 and guard < 1000:
		guard += 1
		var m := sim.current_modal()
		var day := int(sim.st.day)
		if cards.has(day) and not is_same(m, last):
			if m.get("type", "") == "standup":
				standup_opens[day] = bool(m.must_show)
			elif m.get("type", "") == "event":
				cards[day].append(String(m.id))
		last = m
		check(bot.step(), "OIN-245: stuck on day %d" % day)
	check(cards[60].has("EV_MTG_ALL_HANDS") and not cards[60].has("EV_STY_DUCK_MISSING"), "OIN-245: day 60 showed %s" % [cards[60]])
	check(cards[61].has("EV_STY_DUCK_MISSING"), "OIN-245: day 61 showed %s" % [cards[61]])
	check(standup_opens == {60: true, 61: true}, "OIN-245: standup on the two mornings: %s" % standup_opens)


# OIN-25: the standup sheet also opens on sprint day 1, scheduled/chained event days and in a PIP.
func test_oin25_standup_must_show() -> void:
	var p := fresh(151)
	var sim: Sim = p[0]
	sim.st.job_market.interviews = []
	sim.st.event_state.chains = []
	sim.st.job.oncall_this_week = false
	sim.st.day = 3  # sprint day 4, mid-week
	sim.st.job.pip = {"active": false}
	check(not sim.events.has_event_due_today(), "test day 3 is not a plain day (event due)")
	check(not sim.work_week._standup_must_show(), "standup forced on a plain day")
	sim.st.job.pip = {"active": true, "goals": []}
	check(sim.work_week._standup_must_show(), "standup not forced during a PIP")
	sim.st.job.pip = {"active": false}
	sim.st.day = 10
	check(sim.sprint_day() == 1 and sim.work_week._standup_must_show(), "standup not forced on sprint day 1")
	sim.st.day = 3
	var chain_id := ""
	for id in sim.D.events:
		if sim.events.check_conditions(sim.D.events[id].get("conditions", {})):
			chain_id = id
			break
	check(chain_id != "", "no event with passing conditions for the chain check")
	sim.st.event_state.chains = [{"event_id": chain_id, "due_day": 3}]
	check(sim.events.has_event_due_today() and sim.work_week._standup_must_show(), "standup ignores a chained event due today")


# OIN-248: the standup counts the all-hands, so it never says "No meetings today" right before one.
func test_oin248_standup_counts_meeting_cards() -> void:
	var p := fresh(248)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	var cards := _cards_until(sim, bot, func(seen): return not seen.is_empty() and String(seen[-1].type) == "standup")
	check(int(sim.st.day) == 0 and not cards.is_empty(), "no standup on the first day")
	sim.st.job.meeting_slots = []
	check(sim.standup_meetings() == 1, "first day without booked meetings: the standup counts %d, not the all-hands" % sim.standup_meetings())
	check(sim.standup_badges().contains(sim.D.s("pacing.meetings") % 1), "the standup toast leaves out the all-hands: " + sim.standup_badges())
	var next := _cards_until(sim, bot, func(seen): return seen.any(func(m): return m.get("id", "") == "EV_MTG_ALL_HANDS") or int(sim.st.day) > 0)
	check(next.any(func(m): return m.get("id", "") == "EV_MTG_ALL_HANDS"), "the standup counted an all-hands that never came")
	# A plain day, then a day with only a card that isn't a meeting: the booked turns, nothing more.
	sim.st.job.meeting_slots = []
	sim.st.event_state.chains = []
	sim.st.day = 3
	check(sim.standup_meetings() == 0, "a plain day counts %d meetings" % sim.standup_meetings())
	sim.st.event_state.chains = [{"event_id": "EV_WB_OFFICE_CAT", "due_day": 3}]
	check(sim.events.has_event_due_today() and sim.standup_meetings() == 0, "a card that isn't a meeting is counted as one")


# OIN-67: the Review screen's scaled Quality line and the PIP line on the forced standup.
func test_oin67_review_and_pip_lines() -> void:
	var p := fresh(167)
	var sim: Sim = p[0]
	var q := sim.quality_scaled_text({"quality_raw": 82.0, "quality_scale": 0.97, "quality": 82.0 * 0.97})
	check(q == "Quality 82 x 97% shipped: 80", "scaled Quality line for 82 x 0.97 is '%s'" % q)
	check(q.length() <= 40, "scaled Quality line longer than 40 characters")
	check(sim.quality_scaled_text({"quality_raw": 82.0, "quality_scale": 1.0, "quality": 82.0}) == "",
		"scaled Quality line shown when everything shipped")
	check(sim.quality_scaled_text({"quality_raw": 82.0, "quality_scale": 0.999, "quality": 81.9}) == "",
		"scaled Quality line shown when the scale rounds to 100%")
	sim.st.job.pip = {"active": false, "extensions": 0}
	check(sim.pip_standup_line() == "", "PIP line shown without a PIP")
	sim.st.job.pip = {"active": true, "extensions": 0}
	sim.st.sprint.active = true
	sim.st.sprint.pip_sprint = false
	check(sim.pip_standup_line() == "", "PIP line shown before the PIP sprint starts")
	sim.st.sprint.pip_sprint = true
	sim.st.sprint.capacity = 11.5
	sim.st.day = 12  # sprint day 3
	sim.st.sprint.away_days = 0
	sim.st.sprint.delivered = 3.5
	sim.st.sprint.pip_escapes_start = sim.st.quarter_counters.escaped_bugs
	var max_esc := int(sim.D.b("pip.max_escapes"))
	var goal := int(ceil(11.5 * float(sim.D.b("pip.deliver_ratio")) - 0.001))
	var want: String = sim.D.s("standup.pip_line") % [1, 2, 3, goal, 0, max_esc]
	check(sim.pip_standup_line() == want, "PIP line in week 1 is '%s', want '%s'" % [sim.pip_standup_line(), want])
	sim.st.day = 17  # sprint day 8
	check(sim.pip_standup_line().begins_with("Performance plan, week 2 of 2: 3 of %d points." % goal),
		"PIP line in week 2 is '%s'" % sim.pip_standup_line())


# OIN-27 2a, 2b, 3: hopper penalty only while employed, lower-posting floor, 2 postings.
func test_oin27_job_board() -> void:
	var p := fresh(111)
	var sim: Sim = p[0]
	var cur: String = sim.st.job.employer_id
	for i in 20:
		sim._refresh_postings()
		var ps: Array = sim.st.job_market.postings
		check(ps.size() == 2, "employed board does not show 2 postings")
		for po in ps:
			check(po.employer_id != cur, "employed board shows the current employer")
	var post: Dictionary = sim.st.job_market.postings[0]
	sim.st.career.job_hopper_until = sim.quarter_abs() + 4
	var employed_base := sim.interview_base(post)
	sim.st.career.job_hopper_until = -1
	check(absf(sim.interview_base(post) - employed_base - 15.0) < 0.001, "hopper penalty not applied while employed")
	sim.debug_unemployed()
	sim.st.career.job_hopper_until = sim.quarter_abs() + 4
	sim.st.career.laid_off_until = -1
	check(absf(sim.interview_base(post) - employed_base - 15.0) < 0.001, "hopper penalty applied while unemployed")
	for s in Sim.SKILLS:
		sim.st.skills[s].lvl = 1
	sim.st.employment.unemployed_weeks = 10
	sim._refresh_postings()
	var ps: Array = sim.st.job_market.postings
	check(ps.size() == 4, "unemployed board missing the lower posting")
	check(sim.interview_chance(ps[-1]) >= 0.25, "lower posting below the 25% floor")
	check(sim.posting_modifiers(ps[-1]).size() >= 1, "lower posting shows no modifier")


# OIN-136 (OIN-130 option B): the recruiter boosts an existing card and never adds one.
func _board_invariants(sim: Sim, size_before: int, label: String) -> void:
	var ps: Array = sim.st.job_market.postings
	check(ps.size() == size_before, "%s: recruiter changed the board size" % label)
	var seen := {}
	for po in ps:
		if po.get("lower", false):
			continue
		check(not seen.has(po.employer_id), "%s: two tier cards share %s" % [label, po.employer_id])
		seen[po.employer_id] = true


func test_oin136_recruiter_boosts_card() -> void:
	var tm := float(data.balance.jobs.recruiter_threshold_mod)
	for seed_value in [136, 137, 138, 139]:
		var p := fresh(seed_value)
		var sim: Sim = p[0]
		var toasts: Array = []
		sim.toast.connect(func(t): toasts.append(t))
		sim._refresh_postings()
		var ps: Array = sim.st.job_market.postings
		check(ps.size() == 2, "employed board does not start at 2 cards")
		# An applied card is never touched, so apply one and see the other get the boost.
		ps[0].applied = true
		sim.add_recruiter_posting(tm)
		_board_invariants(sim, 2, "employed 1st call")
		check(not ps[0].recruiter and float(ps[0].threshold_mod) == 0.0, "recruiter touched an applied card")
		check(ps[1].recruiter and float(ps[1].threshold_mod) == tm, "recruiter did not boost the unapplied card")
		check(toasts.is_empty(), "recruiter toasted while a card was boosted")
		# Fresh board: 1st call boosts one card, 2nd call the other, 3rd toasts and changes nothing.
		sim._refresh_postings()
		ps = sim.st.job_market.postings
		var ids_before := [ps[0].id, ps[1].id]
		var levels_before := [ps[0].level, ps[1].level]
		sim.add_recruiter_posting(tm)
		var boosted: Array = ps.filter(func(c): return c.recruiter)
		check(boosted.size() == 1, "1st recruiter call did not boost exactly one card")
		sim.add_recruiter_posting(tm)
		check(ps[0].recruiter and ps[1].recruiter, "2nd recruiter call did not boost the other card")
		var snapshot := var_to_str(sim.st.job_market.postings)
		sim.add_recruiter_posting(tm)
		_board_invariants(sim, 2, "employed 3rd call")
		check(var_to_str(sim.st.job_market.postings) == snapshot, "3rd recruiter call changed the board")
		check(toasts.size() == 1 and toasts[0] == data.s("jobs.recruiter_nothing_new"), "3rd recruiter call did not show the toast")
		check([ps[0].id, ps[1].id] == ids_before and [ps[0].level, ps[1].level] == levels_before, "recruiter changed a card's id or level")
		for c in ps:
			check(float(c.threshold_mod) == tm, "recruiter threshold_mod stacked or missing")
			check(c.employer_id != sim.st.job.employer_id, "employed board shows the current employer")
		# Unemployed: the lower card is never boosted; the 3 tier cards are, then the toast.
		sim.debug_unemployed()
		sim.st.employment.unemployed_weeks = 10
		sim._refresh_postings()
		ps = sim.st.job_market.postings
		check(ps.size() == 4 and ps[-1].get("lower", false), "unemployed board has no marked lower card")
		var low_mod := float(ps[-1].threshold_mod)
		toasts.clear()
		for i in 4:
			sim.add_recruiter_posting(tm)
			_board_invariants(sim, 4, "unemployed call %d" % (i + 1))
			check(not ps[-1].recruiter and float(ps[-1].threshold_mod) == low_mod, "recruiter boosted the lower card")
		check(ps.slice(0, 3).all(func(c): return c.recruiter), "unemployed tier cards not all boosted")
		check(toasts.size() == 1, "unemployed 4th recruiter call did not toast")
		# A pre-OIN-136 save has no `lower` marker: its non-zero threshold_mod still protects it.
		sim._refresh_postings()
		ps = sim.st.job_market.postings
		ps[-1].erase("lower")
		for i in 3:
			sim.add_recruiter_posting(tm)
		check(not ps[-1].recruiter, "recruiter boosted an unmarked legacy lower card")


# OIN-27 4: Q-4 is allowed again; Q-1..Q-3 are blocked.
func test_oin27_counter_offer_window() -> void:
	var p := fresh(121)
	var sim: Sim = p[0]
	sim.st.job.rep = 80.0
	sim.st.day = 30 * 6
	sim.st.job.counter_offer_quarter = sim.quarter_abs() - 4
	check(sim.can_counter_offer(), "counter-offer blocked at Q-4")
	sim.st.job.counter_offer_quarter = sim.quarter_abs() - 3
	check(not sim.can_counter_offer(), "counter-offer allowed at Q-3")


# OIN-27 5: one Weekend screen with the week summary, ribbon-eligible days, standup flags.
func test_oin27_pacing() -> void:
	var p := fresh(131)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	var seen := {}
	var midweek := 0  # Tue and Wed. Any single one can be notable, for example a level-up, so count them (OIN-161).
	var midweek_ribbons := 0
	var guard := 0
	while int(sim.st.day) < 40 and guard < 5000:
		var m := sim.current_modal()
		if not m.is_empty():
			seen[m.type] = int(seen.get(m.type, 0)) + 1
			if m.type == "end_of_day":
				var wd := int(m.day) % 5
				if wd in [1, 2]:
					midweek += 1
					midweek_ribbons += 0 if bool(m.notable) else 1
				if wd == 4:
					check(bool(m.notable), "Friday End of Day is not notable")
			if m.type == "standup":
				check(m.has("must_show") and String(m.get("badges", "")) != "", "standup missing must_show/badges")
		if not bot.step():
			break
		guard += 1
	check(int(seen.get("weekend", 0)) >= 7, "no merged Weekend screen")
	check(int(seen.get("week_summary", 0)) == 0 and int(seen.get("weekend_intro", 0)) == 0, "old weekend screens still shown")
	check(midweek_ribbons * 2 > midweek, "only %d of %d midweek End of Days are ribbons" % [midweek_ribbons, midweek])
	check(bool(data.b("pacing.standup_auto_dismiss_default")), "standup auto-dismiss default not on")


# OIN-33 N1: while the End of Day ribbon or sheet is up, the HUD still shows the day just played.
func test_oin33_eod_calendar() -> void:
	var p := fresh(133)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	var seen := 0
	var guard := 0
	while int(sim.st.day) < 40 and guard < 5000:
		var m := sim.current_modal()
		if m.get("type") == "end_of_day":
			seen += 1
			check(int(sim.st.day) == int(m.day), "N1: day %d shown during End of Day for day %d" % [int(sim.st.day), int(m.day)])
			check(sim.calendar_label() == String(m.label), "N1: HUD '%s' != End of Day '%s'" % [sim.calendar_label(), m.label])
			check(sim.calendar_label().ends_with(" " + String(data.strings.blocks[3])), "N1: HUD not on Evening: " + sim.calendar_label())
		if not bot.step():
			break
		guard += 1
	check(seen >= 20, "N1: too few End of Day sheets seen (%d)" % seen)


# OIN-135: a hard kill right after any autosave loses and repeats nothing. One game never stops,
# the other is killed and reloaded at every autosave, and both must write the same autosaves. A day
# end that replays on reload shows up as a second or a different save. What happens on each day
# doesn't matter, so new events can't break this by chance (OIN-161).
func test_oin135_autosave_reload_once() -> void:
	const DAYS := 65  # covers weekends, Sprint Reviews and two quarter ends
	var unstopped := _autosaves(DAYS, false)
	var reloaded := _autosaves(DAYS, true)
	check(unstopped.size() == DAYS, "OIN-135: %d autosaves in %d days" % [unstopped.size(), DAYS])
	for i in DAYS:
		if i >= unstopped.size() or i >= reloaded.size() or unstopped[i] != reloaded[i]:
			check(false, "OIN-135: autosave %d of %d is different when the game is reloaded at every autosave" % [i + 1, DAYS])
			break  # every save after the first difference is different too


## The first `count` autosaves of a bot game. With reload, each one is loaded into a new Sim as soon
## as it's written, the way Game.continue_game() does it after the app was killed.
func _autosaves(count: int, reload: bool) -> Array:
	var bot: BalancedBot = fresh(135)[1]
	var saves: Array = []
	_collect_saves(bot.sim, saves)
	var guard := 0
	while saves.size() < count and guard < 5000:
		guard += 1
		var before := saves.size()
		if not bot.step():
			break
		while reload and saves.size() > before and before < count:
			before += 1
			saves.resize(before)  # the kill comes right after the first autosave of this step
			var sim := Sim.new(data)  # a killed app keeps nothing but the save
			_collect_saves(sim, saves)
			check(sim.load_save(JSON.parse_string(saves[-1])), "OIN-135: autosave %d did not load" % before)
			bot.sim = sim
			sim.advance()
	return saves.slice(0, count)


func _collect_saves(sim: Sim, saves: Array) -> void:
	var ref: WeakRef = weakref(sim)  # a Sim whose own signal holds it would never be freed
	sim.autosave_requested.connect(func(): saves.append(Sim.save_json(ref.get_ref().to_save())))


# OIN-27 5c: a pre-change save made mid-weekend (no weekend.settled) settles exactly once at weekend end.
func test_oin27_settled_weekend() -> void:
	var p := fresh(141)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	var guard := 0
	while sim.st.stage != "weekend_action" and guard < 2000:
		bot.step()
		guard += 1
	check(sim.st.stage == "weekend_action", "never reached the weekend")
	sim.st.modals = []
	# Already settled at weekend start, so weekend end deducts nothing.
	var m0 := sim.money()
	sim._weekend_end()
	check(absf(sim.money() - m0) < 0.001 and sim.st.modals.is_empty(), "settled weekend charged twice")
	check(not bool(sim.st.weekend.settled), "settled not reset")


const FIXTURES := "res://tools/tests/fixtures/"


func load_fixture(file_name: String) -> Dictionary:
	var raw := FileAccess.get_file_as_string(FIXTURES + file_name)
	var d = JSON.parse_string(raw)
	check(d is Dictionary, "fixture %s did not parse" % file_name)
	return d if d is Dictionary else {}


## Loads a fixture, checks it reached SAVE_VERSION, and returns the Sim (null on failure).
func load_migrated(file_name: String) -> Sim:
	var d := load_fixture(file_name)
	check(int(d.get("version", 0)) == 1, "%s is not a v1 save" % file_name)
	var sim := Sim.new(data)
	if not sim.load_save(d):
		check(false, "%s did not load" % file_name)
		return null
	check(int(sim.st.version) == Sim.SAVE_VERSION, "%s not migrated to v%d" % [file_name, Sim.SAVE_VERSION])
	check(sim.st.weekend.has("settled"), "%s: migration did not write weekend.settled" % file_name)
	check(sim.st.day_state.has("burnout_warned"), "%s: migration did not write day_state.burnout_warned" % file_name)
	check(sim.st.day_state.snapshot.has("levelups"), "%s: migration did not write snapshot.levelups" % file_name)
	return sim


func check_roundtrip(sim: Sim, what: String) -> void:
	var s1 := Sim.save_json(sim.to_save())
	var sim2 := Sim.new(data)
	check(sim2.load_save(JSON.parse_string(s1)), "%s: reload failed" % what)
	check(s1 == Sim.save_json(sim2.to_save()), "%s: save -> load -> save not byte-identical" % what)


## OIN-46: a real v1 save written by v0.1.4 (tools/dev/make_save_fixture.gd) migrates, plays on and round-trips.
func test_save_migration_v1() -> void:
	var sim := load_migrated("save_v1.json")
	if sim == null:
		return
	check(sim.current_modal().get("type") == "end_of_day", "save_v1: queued End of Day modal lost")
	check_roundtrip(sim, "save_v1 after migration")
	var day0 := int(sim.st.day)
	var bot := BalancedBot.new(sim, "balanced", 1004)
	check(play_days(sim, bot, 15), "save_v1: bot got stuck after migration")
	check(int(sim.st.day) >= day0 + 15, "save_v1: did not play on")
	check_roundtrip(sim, "save_v1 after 15 days")


## OIN-46: a real pre-OIN-27 v1 save (v0.1.1), made mid-weekend before the week was settled.
func test_save_migration_v1_pre_oin27() -> void:
	var raw := load_fixture("save_v1_pre_oin27.json")
	check(not raw.weekend.has("settled"), "pre-OIN-27 fixture already has weekend.settled")
	var sim := load_migrated("save_v1_pre_oin27.json")
	if sim == null:
		return
	check(sim.st.stage == "weekend_action" and not bool(sim.st.weekend.settled), "pre-OIN-27: wrong weekend state")
	check(sim.current_modal().get("type") == "weekend_intro", "pre-OIN-27: queued weekend_intro modal lost")
	check_roundtrip(sim, "pre-OIN-27 after migration")
	# The weekend end settles the unsettled week exactly once.
	var probe := Sim.new(data)
	check(probe.load_save(load_fixture("save_v1_pre_oin27.json")), "pre-OIN-27: probe did not load")
	probe.st.modals = []
	var exp := probe.weekly_expenses()
	var m1 := probe.money()
	probe._weekend_end()
	var summaries: Array = probe.st.modals.filter(func(x): return x.type == "week_summary")
	check(summaries.size() == 1, "pre-OIN-27: weekend did not show one week summary")
	check(absf(probe.money() - (m1 - exp)) < 1.0 or int(probe.st.career.ng_plus_count) > 0, "pre-OIN-27: week not charged once")
	check(not bool(probe.st.weekend.settled), "pre-OIN-27: settled not reset")
	# And the bot plays on through the following weeks.
	var day0 := int(sim.st.day)
	var bot := BalancedBot.new(sim, "balanced", 1004)
	check(play_days(sim, bot, 15), "pre-OIN-27: bot got stuck after migration")
	check(int(sim.st.day) >= day0 + 15, "pre-OIN-27: did not play on")
	check_roundtrip(sim, "pre-OIN-27 after 15 days")


## OIN-161: a real save written by v0.1.8 (tools/dev/make_save_fixture.gd), mid-sprint with an event
## card open. It loads unchanged, saves back byte for byte, and plays on. When SAVE_VERSION goes to
## 3, this becomes the v2 -> v3 migration test: replace the byte-for-byte check with checks on what
## the migration writes.
func test_save_v2_from_0_1_8() -> void:
	var d := load_fixture("save_v2.json")
	# What the fixture is for. If it's ever made again, pick a moment that still has all of this.
	check(int(d.version) == 2 and String(d.stage) == "block_action" and bool(d.sprint.active), "save_v2: not a v2 save in a sprint")
	check(d.flags.has("mentor") and d.flags.has("theo_owes") and not d.event_state.cooldowns.is_empty() and not d.event_state.limits.is_empty(), "save_v2: no flags or used events")
	check(not d.forced_blocks.is_empty() and not d.forced_rewards.is_empty(), "save_v2: no booked blocks or reward waiting")
	var sim := Sim.new(data)
	if not sim.load_save(d):
		check(false, "save_v2 did not load")
		return
	# Nothing changes but what the v2 -> v3 step adds (OIN-178).
	var want := d.duplicate(true)
	want.version = Sim.SAVE_VERSION
	want.sprint.away_days = 0
	want.sprint.away_precut = 0
	want.quarter_counters.away_days = 0
	want.quarter_counters.leave_days = 0
	want.quarter_counters.burnout_days = 0
	want.day_state.away_counted = false
	want.quarter_counters.erase("extended_leave")
	want.career.stress_warned = false
	want.job.low_streak = 0
	want.job.pip = {"active": false, "extensions": 0}
	# And what the v3 -> v4 step adds (OIN-213).
	want.employment.light_days_left = 0
	want.employment.light_kind = ""
	want.employment.return_card = ""
	want.employment.light_started_day = -1
	want.sprint.light_days = 0
	want.quarter_counters.light_days = 0
	want.day_state.light_counted = false
	# And what the v4 -> v5 step adds (OIN-217).
	for r in want.forced_rewards:
		r.attended = true
	check(Sim.save_json(sim.to_save()) == Sim.save_json(Sim.normalize(want)), "save_v2: load -> save changed more than the later steps add")
	check(sim.current_modal().get("type") == "event" and sim.current_modal().get("id") == "EV_DL_SCOPE_CREEP", "save_v2: open event card lost")
	_check_step(sim, "Next: raise Communication to 3 - now 2", "save_v2")
	var day0 := int(sim.st.day)
	var bot := BalancedBot.new(sim, "balanced", 1078)
	check(play_days(sim, bot, 15), "save_v2: bot got stuck")
	check(int(sim.st.day) >= day0 + 15, "save_v2: did not play on")
	check_roundtrip(sim, "save_v2 after 15 days")


## OIN-178: v2 -> v3 adds the day-away counts at zero (leave before the update counts as
## zero). A burnout running in an old save already cut the planned points, so its remaining
## days don't lower the sprint target a second time, but still count for the quarter.
func test_oin178_migrate_2_to_3() -> void:
	var d := load_fixture("save_v2.json")
	var sim := Sim.new(data)
	check(sim.load_save(d), "v3: save_v2 did not load")
	check(int(sim.st.version) == Sim.SAVE_VERSION and int(sim.st.sprint.away_days) == 0 and int(sim.st.quarter_counters.away_days) == 0
		and not bool(sim.st.day_state.away_counted) and int(sim.st.sprint.away_precut) == 0, "v3: wrong new fields")
	# A burnout running in an old save: the old rule already cut this sprint's plan for its
	# remaining days (away_precut), only if it began in this sprint, and not twice for a day
	# that has started with the away card open. away_days counts every day either way.
	var start := (int(d.day) / Sim.SPRINT_DAYS) * Sim.SPRINT_DAYS
	var cases := [
		["same sprint", start + 5, 3, 2, false, 2],
		["previous sprint", start + 1, 10, 4, false, 0],
		["away card open", start + 5, 3, 2, true, 1],
	]
	for c in cases:
		var b := d.duplicate(true)
		b.day = int(c[1])
		b.sprint.active = true
		b.sprint.committed = 9.0
		b.sprint.capacity = 9.1
		b.employment.skip_total = int(c[2])
		b.employment.skip_days_left = int(c[3])
		b.employment.skip_kind = "extended"
		if bool(c[4]):
			b.stage = "day_end"
			b.day_state.skipped = true
		var sb := Sim.new(data)
		check(sb.load_save(b), "v3 %s: save did not load" % c[0])
		check(int(sb.st.sprint.away_precut) == int(c[5]), "v3 %s: away_precut %d, want %d" % [c[0], int(sb.st.sprint.away_precut), int(c[5])])
		for i in 3:
			sb.st.day_state.away_counted = false
			sb.career_model._count_away_today("extended")
		check(int(sb.st.sprint.away_days) == 3, "v3 %s: away_days %d, want 3" % [c[0], int(sb.st.sprint.away_days)])
		check(absf(sb.sprint_target() - 9.1 * 0.7) < 0.001, "v3 %s: sprint target %.2f, want 6.37" % [c[0], sb.sprint_target()])
		var want_c := 9.0 * float(10 - maxi(3 - int(c[5]), 0)) / 10.0
		check(absf(sb.committed_target() - want_c) < 0.001, "v3 %s: plan target %.2f, want %.2f" % [c[0], sb.committed_target(), want_c])
		check_roundtrip(sb, "v3 %s" % c[0])
	# Queued review cards get the fields this step added to them.
	var q := d.duplicate(true)
	q.modals.append({"type": "sprint_review", "delivered": 5.0, "committed": 5.0, "capacity": 5.0, "ratio": 1.0, "rep": 0.0, "pay": 100.0, "note": ""})
	q.modals.append({"type": "perf_review", "breakdown": {"rating": "meets", "score": 60}, "rating_name": "Meets", "raise": 0.01, "bonus": 0.0, "rep": 0.0})
	var sq := Sim.new(data)
	check(sq.load_save(q), "v3: save with queued review cards did not load")
	var sr: Array = sq.st.modals.filter(func(m): return m.type == "sprint_review")
	var pr: Array = sq.st.modals.filter(func(m): return m.type == "perf_review")
	check(sr.size() == 1 and int(sr[0].get("away_days", -1)) == 0, "v3: queued Sprint Review has no away_days")
	check(pr.size() == 1 and int(pr[0].breakdown.get("away_days", -1)) == 0 and float(pr[0].breakdown.get("share", -1.0)) == 1.0,
		"v3: queued review breakdown has no away_days or share")
	check(int(sq.st.quarter_counters.leave_days) == 0 and int(sq.st.quarter_counters.burnout_days) == 0, "v3: no leave_days or burnout_days")
	# Burnout: a warning used this quarter counts as shown for the current climb (one from an
	# earlier quarter doesn't); queued cards get tip_label; the old "Push through" flag goes.
	var w := d.duplicate(true)
	var period := "q%d" % (int(w.day) / 30)
	w.event_state.limits["EV_WB_BURNOUT_WARNING"] = {"count": 1, "period": period}
	w.modals.append({"type": "info", "title": "Burnout", "text": "x", "tip": "y"})
	w.flags["ignored_warning"] = -1
	var sw := Sim.new(data)
	check(sw.load_save(w) and bool(sw.st.career.stress_warned) and String(sw.st.modals[-1].tip_label) == "", "v3: warning or tip_label not migrated")
	check(not sw.st.quarter_counters.has("extended_leave"), "v3: extended_leave kept")
	check(not sw.st.flags.has("ignored_warning"), "v3: the ignored_warning flag was kept")
	var w2 := d.duplicate(true)
	w2.event_state.limits["EV_WB_BURNOUT_WARNING"] = {"count": 1, "period": "q%d" % (int(w2.day) / 30 - 1)}
	var sw2 := Sim.new(data)
	check(sw2.load_save(w2) and not bool(sw2.st.career.stress_warned), "v3: a warning from an earlier quarter counted as shown")
	# A current save loads as it is.
	var again := Sim.new(data)
	check(again.load_save(JSON.parse_string(Sim.save_json(sim.to_save()))) and int(again.st.version) == Sim.SAVE_VERSION, "v3: a current save did not load")


## OIN-213: plays until `until` returns true, or `max_steps`. Returns each new card, in order.
func _cards_until(sim: Sim, bot: BalancedBot, until: Callable, max_steps := 3000) -> Array:
	var seen: Array = []
	var last = null
	for i in max_steps:
		var m := sim.current_modal()
		if not m.is_empty() and not is_same(m, last):
			seen.append(m)
		last = m if not m.is_empty() else null
		if until.call(seen):
			break
		if not bot.step():
			break
	return seen


## OIN-213 (fairness text sections 6 and 9): Stress falls evenly over the leave to the same end
## value on the same day, the away card shows it, and the morning after the leave a Welcome back
## card comes before the standup, with light days and one meeting fewer a week.
func test_oin213_recovery_and_welcome_back() -> void:
	for kind in ["burnout", "extended"]:
		var sim := _at_turn(71, 0, "block_action")
		var bot := BalancedBot.new(sim, "balanced", 71)
		var base_meetings := sim.meetings_per_week()
		if kind == "extended":
			sim.st.quarter_counters.burnouts = 1
		sim.debug_burnout()
		var days := int(data.b("burnout.extended_days" if kind == "extended" else "burnout.days"))
		var target := float(data.b("burnout.extended_stress_after" if kind == "extended" else "burnout.stress_after"))
		var light := int(data.b("leave.light_days_extended" if kind == "extended" else "leave.light_days"))
		check(String(sim.st.employment.skip_kind) == kind and int(sim.st.employment.skip_days_left) == days, "%s: did not start" % kind)
		var cards := _cards_until(sim, bot, func(seen): return not seen.is_empty() and String(seen[-1].type) == "standup")
		var aways: Array = cards.filter(func(m): return m.type == "away")
		check(aways.size() == days, "%s: %d away cards, want %d" % [kind, aways.size(), days])
		# An even step from 100 on day 1, never up, and the usual value on the last day. (A weekend
		# in between can move Stress; the steps after it even that out.)
		var ok := aways.size() == days and int(aways[0].stress) == roundi(100.0 - (100.0 - target) / days) and int(aways[-1].stress) == roundi(target)
		for i in range(1, aways.size()):
			ok = ok and int(aways[i].stress) <= int(aways[i - 1].stress)
		check(ok, "%s: away card Stress %s" % [kind, str(aways.map(func(m): return int(m.stress)))])
		var i_back := -1
		var i_away := -1
		for i in cards.size():
			if cards[i].type == "info" and String(cards[i].get("title", "")) == data.s("career.return_title"):
				i_back = i
			if cards[i].type == "away":
				i_away = i
		check(i_back > i_away and i_back < cards.size() - 1, "%s: no Welcome back card between the leave and the standup" % kind)
		if i_back < 0:
			continue
		var c: Dictionary = cards[i_back]
		check(String(c.text) == data.s("career.return_text") % light and String(c.tip) == data.s("career.return_tip")
			and String(c.tip_label) == data.s("career.return_label"), "%s: Welcome back text: %s" % [kind, c.text])
		check(int(sim.st.employment.light_days_left) == light - 1 and int(sim.st.sprint.light_days) >= 1, "%s: first light day not counted" % kind)
		check(sim.stress() <= target + 15.0, "%s: Stress on return %.1f" % [kind, sim.stress()])
		check(sim.meetings_per_week() == maxi(base_meetings - 1, int(data.b("meetings.min_per_week"))), "%s: no meeting fewer a week" % kind)
		check(String(sim.st.employment.return_card) == "", "%s: card would show twice" % kind)
		# The light days run out: the meeting goes back.
		var light_left := func(_seen): return int(sim.st.employment.light_days_left) == 0 and String(sim.st.employment.light_kind) == ""
		_cards_until(sim, bot, light_left, 8000)
		check(sim.meetings_per_week() == base_meetings or int(sim.st.employment.skip_days_left) > 0, "%s: meeting not back after the light days" % kind)
		check(not sim.st.meeting_mods.any(func(m): return String(m.get("source", "")) == "light"), "%s: light meeting change kept" % kind)
		check_roundtrip(sim, "OIN-213 %s" % kind)


## OIN-213 section 9: target_s = capacity x (10 - a_s - 0.5 x l_s) / 10, the plan the same, and the
## quarter (30 - a_q - 0.5 x l_q) / 30 with l_q counting light days after a first burnout only.
func test_oin213_light_day_targets() -> void:
	var sim := _at_turn(72, 0, "block_action")
	sim.st.sprint.capacity = 10.0
	sim.st.sprint.committed = 12.0
	sim.st.sprint.away_days = 2
	sim.st.sprint.light_days = 3
	check(is_equal_approx(sim.sprint_target(), 6.5) and is_equal_approx(sim.committed_target(), 7.8), "light days: sprint targets %.2f / %.2f" % [sim.sprint_target(), sim.committed_target()])
	var pt := sim.planning_targets({"capacity": 10.0})
	check(int(pt.about) == roundi(6.5), "light days: planning target %s" % [pt])
	var qc: Dictionary = sim.st.quarter_counters
	qc.leave_days = 3
	qc.burnout_days = 1
	qc.light_days = 4
	check(is_equal_approx(sim.career_model.quarter_share(), 24.0 / 30.0), "light days: quarter share %.3f" % sim.career_model.quarter_share())
	# Counting (OIN-227): a light day lowers only the sprint target, after either kind of leave.
	for kind in ["burnout", "extended"]:
		sim = _at_turn(73, 0, "block_action")
		sim.st.sprint.light_days = 0
		sim.st.quarter_counters.light_days = 0
		sim.career_model._start_light_days(kind)
		sim.st.day_state.light_counted = false
		sim.career_model._count_light_today()
		var q_want := 0
		check(int(sim.st.sprint.light_days) == 1 and int(sim.st.quarter_counters.light_days) == q_want, "%s: light day counted %d / %d" % [kind, int(sim.st.sprint.light_days), int(sim.st.quarter_counters.light_days)])
	# Without light days nothing changes from the OIN-178 numbers.
	sim = _at_turn(74, 0, "block_action")
	sim.st.sprint.capacity = 10.0
	sim.st.sprint.away_days = 3
	check(is_equal_approx(sim.sprint_target(), 7.0), "no light days: target changed")


## OIN-213: a light day that becomes a day away is given back, a new burnout replaces the light
## days, the card doesn't promise a meeting at the weekly minimum, and the job ending clears it all.
func test_oin213_light_day_edges() -> void:
	var sim := _at_turn(75, 0, "block_action")
	sim.career_model._start_light_days("burnout")
	sim.career_model._count_light_today()
	check(int(sim.st.employment.light_days_left) == 4 and int(sim.st.sprint.light_days) == 1, "edges: light day not counted")
	sim.events.apply_effects({"skip_days": {"n": 1, "start": "today", "kind": "sick"}}, {})
	check(int(sim.st.employment.light_days_left) == 5 and int(sim.st.sprint.light_days) == 0 and int(sim.st.quarter_counters.light_days) == 0
		and int(sim.st.sprint.away_days) == 1, "edges: a sick light day still counted as light")
	# A new burnout on a light day: the day is away, not light, and the old light days go.
	sim = _at_turn(76, 0, "block_end")
	sim.career_model._start_light_days("burnout")
	sim.career_model._count_light_today()
	sim.st.stats.stress = 100.0
	sim._end_of_block_checks()
	check(int(sim.st.employment.light_days_left) == 0 and String(sim.st.employment.light_kind) == "" and int(sim.st.sprint.light_days) == 0
		and int(sim.st.quarter_counters.light_days) == 0 and String(sim.st.employment.return_card) == "", "edges: burnout on a light day kept light days")
	check(not sim.st.meeting_mods.any(func(m): return String(m.get("source", "")) == "light"), "edges: burnout kept the light meeting change")
	# Returning midweek: one of this week's meetings still to come is dropped.
	sim = _at_turn(77, 0, "block_action")
	sim.st.day = 5 * (int(sim.st.day) / 5 + 1) + 1  # a Tuesday
	var before := sim.meetings_per_week()
	var slots: Array = ["%d:0" % int(sim.st.day)]
	for i in before - 1:
		slots.append("%d:%d" % [int(sim.st.day) + 1 + i / 2, i % 2])
	sim.st.job.meeting_slots = slots.duplicate()
	sim.career_model._start_light_days("burnout")
	check(before > int(data.b("meetings.min_per_week")), "edges: test needs a week above the meeting minimum")
	check(sim.st.job.meeting_slots.size() == before - 1 and sim.st.job.meeting_slots.has(slots[0]) and not sim.st.job.meeting_slots.has(slots[-1]),
		"edges: midweek return did not drop one meeting still to come: %s" % [sim.st.job.meeting_slots])
	# At the weekly minimum: the card says so instead.
	sim = _at_turn(78, 0, "block_action")
	sim.st.meeting_mods.append({"value": -20, "until_day": -1})
	sim.career_model._start_light_days("burnout")
	check(String(sim.st.employment.return_card) == "career.return_text_no_meeting", "edges: card promises a meeting at the minimum")
	sim.st.modals = [{"type": "planning", "cards": [], "carry_points": 0.0, "capacity": 9.0}]
	sim.career_model._welcome_back_card()
	check(sim.st.modals.size() == 2 and String(sim.st.modals[0].get("title", "")) == data.s("career.return_title")
		and String(sim.st.modals[0].text) == data.s("career.return_text_no_meeting") % int(data.b("leave.light_days")),
		"edges: Welcome back not before sprint planning")
	# Job ends: light days go with it.
	sim.career_model._become_unemployed()
	check(int(sim.st.employment.light_days_left) == 0 and String(sim.st.employment.return_card) == ""
		and not sim.st.meeting_mods.any(func(m): return String(m.get("source", "")) == "light"), "edges: light days kept after the job ended")
	# No Stress line on other away cards.
	sim = _at_turn(79, 0, "block_action")
	sim.events.apply_effects({"skip_days": {"n": 2, "start": "tomorrow", "kind": "pto"}}, {})
	sim.st.modals = []
	sim.st.stage = "day_start"
	var s0 := sim.stress()
	sim._day_start()
	var aw: Dictionary = sim.current_modal()
	check(aw.get("type") == "away" and int(aw.stress) == -1 and is_equal_approx(sim.stress(), s0), "edges: a day off shows or moves Stress")


## OIN-213, Software Architect review on PR #68 and OIN-227: the week after the light days keeps
## its meetings, Stress never rises on a leave day, light days end with the job, the midweek trim
## drops exactly one upcoming meeting, and light days come at most once per light_cooldown_days.
func test_oin213_review_fixes_and_cooldown() -> void:
	var light_mod := func(sim: Sim) -> bool: return sim.st.meeting_mods.any(func(m): return String(m.get("source", "")) == "light")
	# Light days that ended on a Friday: Monday's week is placed with the full count.
	var sim := _at_turn(81, 0, "block_action")
	var base := sim.meetings_per_week()
	sim.st.day = 10 * (int(sim.st.day) / 10 + 1) + 5  # a Monday mid-sprint, no planning or mentor meeting
	sim.career_model._start_light_days("burnout")
	sim.st.employment.light_days_left = 0
	sim.st.employment.return_card = ""
	sim.st.modals = []
	sim.st.stage = "day_start"
	sim._day_start()
	var week: Array = sim.st.job.meeting_slots.filter(func(k): return int(String(k).get_slice(":", 0)) < int(sim.st.day) + 5)
	check(week.size() == base and not light_mod.call(sim) and String(sim.st.employment.light_kind) == "",
		"review 1: the week after the light days has %d meetings, want %d" % [week.size(), base])
	# Stress already under the end value after a restful weekend: no line, and it isn't pulled up.
	for kind in ["burnout", "extended"]:
		sim = _at_turn(82, 0, "block_action")
		sim.st.employment.skip_kind = kind
		sim.st.employment.skip_days_left = 2
		sim.st.employment.skip_total = 3
		sim.st.stats.stress = 8.0
		sim.st.modals = []
		sim.st.stage = "day_start"
		sim._day_start()
		check(int(sim.current_modal().get("stress", 0)) == -1 and is_equal_approx(sim.stress(), 8.0), "review 2 %s: Stress under the end value moved or showed" % kind)
		sim.st.employment.skip_days_left = 1
		sim.time_off._end_skip()
		check(is_equal_approx(sim.stress(), 8.0), "review 2 %s: leave end raised Stress to %.1f" % [kind, sim.stress()])
	# A v3 save on its last leave day (Stress still 100) still lands on the end value.
	sim = _at_turn(83, 0, "block_action")
	sim.st.employment.skip_kind = "burnout"
	sim.st.stats.stress = 100.0
	sim.time_off._end_skip()
	check(is_equal_approx(sim.stress(), float(data.b("burnout.stress_after"))), "review 2: a v3 leave didn't end at the usual Stress")
	# A new job: the light days and the card stay with the old one.
	sim = _at_turn(84, 0, "block_action")
	sim.career_model._start_light_days("extended")
	var other := ""
	for e in data.employers:
		if String(e) != String(sim.st.job.employer_id):
			other = String(e)
	sim.career_model._start_job(other, sim.level(), -1.0, false)
	check(int(sim.st.employment.light_days_left) == 0 and String(sim.st.employment.return_card) == "" and not light_mod.call(sim), "review 3: light days followed the player to a new job")
	# Midweek trim: one upcoming meeting goes whatever the placed slots, and never one already past.
	for extra in [1, -1]:
		sim = _at_turn(85, 0, "block_action")
		sim.st.day = 5 * (int(sim.st.day) / 5 + 1) + 1  # a Tuesday
		sim.st.meeting_mods.append({"value": 2, "until_day": -1})  # a busy week, so there is always one to come
		var count: int = sim.meetings_per_week() + int(extra)
		var slots: Array = ["%d:0" % (int(sim.st.day) - 1)]
		for i in count - 1:
			slots.append("%d:%d" % [int(sim.st.day) + 1 + i / 3, i % 3])
		sim.st.job.meeting_slots = slots.duplicate()
		sim.career_model._start_light_days("burnout")
		check(sim.st.job.meeting_slots.size() == count - 1 and sim.st.job.meeting_slots.has(slots[0]) and not sim.st.job.meeting_slots.has(slots[-1]),
			"review 4 (%+d slots): trimmed to %s" % [extra, sim.st.job.meeting_slots])
	# Cooldown (OIN-227): a second return within light_cooldown_days gets no light days and no card.
	sim = _at_turn(86, 0, "block_action")
	var cd := int(data.b("leave.light_cooldown_days"))
	var d0 := int(sim.st.day)
	sim.career_model._start_light_days("burnout")
	check(int(sim.st.employment.light_started_day) == d0 and String(sim.st.employment.return_card) != "", "cooldown: first light days not given")
	sim.st.day = d0 + cd - 1
	sim.career_model._start_light_days("extended")
	check(int(sim.st.employment.light_days_left) == 0 and String(sim.st.employment.return_card) == "" and not light_mod.call(sim)
		and int(sim.st.employment.light_started_day) == d0, "cooldown: light days given again after %d days" % (cd - 1))
	sim.st.day = d0 + cd
	sim.career_model._start_light_days("extended")
	check(int(sim.st.employment.light_days_left) == int(data.b("leave.light_days_extended")) and int(sim.st.employment.light_started_day) == d0 + cd,
		"cooldown: no light days after %d days" % cd)
	check_roundtrip(sim, "OIN-213 cooldown")


## OIN-213: a real v3 save (tools/dev/make_save_fixture.gd on main 6fbeb1a), in a burnout
## on its second day with the away card open and Stress still at 100. It gains only the v4 fields,
## Stress then falls to the usual value on the last day, and the light days and card follow.
func test_oin213_migrate_3_to_4() -> void:
	var d := load_fixture("save_v3.json")
	check(int(d.get("version", 0)) == 3 and String(d.employment.skip_kind) == "burnout" and int(d.employment.skip_days_left) == 2
		and d.modals.size() == 1 and String(d.modals[0].type) == "away", "save_v3: not a v3 save in a burnout")
	var sim := Sim.new(data)
	if not sim.load_save(d):
		check(false, "save_v3 did not load")
		return
	var want := d.duplicate(true)
	want.version = Sim.SAVE_VERSION
	want.employment.light_days_left = 0
	want.employment.light_kind = ""
	want.employment.return_card = ""
	want.employment.light_started_day = -1
	want.sprint.light_days = 0
	want.quarter_counters.light_days = 0
	want.day_state.light_counted = false
	want.modals[0].stress = -1
	check(Sim.save_json(sim.to_save()) == Sim.save_json(Sim.normalize(want)), "save_v3: load -> save changed more than the v4 step adds")
	var bot := BalancedBot.new(sim, "balanced", 1078)
	var cards := _cards_until(sim, bot, func(seen): return not seen.is_empty() and String(seen[-1].type) == "standup")
	var aways: Array = cards.filter(func(m): return m.type == "away")
	check(cards.size() >= 1 and int(cards[0].get("stress", 0)) == -1, "save_v3: the open away card gained a Stress line")
	check(aways.size() == 2 and int(aways[-1].stress) == int(data.b("burnout.stress_after")), "save_v3: last leave day Stress %s" % str(aways.map(func(m): return m.get("stress"))))
	var back: Array = cards.filter(func(m): return m.type == "info" and String(m.get("title", "")) == data.s("career.return_title"))
	check(back.size() == 1 and int(sim.st.employment.light_days_left) == int(data.b("leave.light_days")) - 1, "save_v3: no light days after the burnout")
	var day0 := int(sim.st.day)
	check(play_days(sim, bot, 15) and int(sim.st.day) >= day0 + 15, "save_v3: did not play on")
	check_roundtrip(sim, "save_v3 after 15 days")


## A fresh sim at the start of a workday turn with no cards up, for the OIN-178 tests.
func _at_turn(seed_value: int, block: int, stage: String) -> Sim:
	var p := fresh(seed_value)
	var sim: Sim = p[0]
	p[1].play_until_day(12)
	sim.st.modals = []
	sim.st.block = block
	sim.st.stage = stage
	sim.st.day_state = sim._empty_day_state()
	sim.st.employment.skip_days_left = 0
	sim.st.sprint.away_days = 0
	sim.st.quarter_counters.away_days = 0
	return sim


## OIN-178 (CPO, 2027-01-02): a day counts as away if leave costs any of its three work turns,
## once, on the day it is taken. skip_blocks is not leave.
func test_oin178_away_day_counting() -> void:
	# Burnout in the first turn: turns 2 and 3 are lost, so today counts, plus each leave day.
	var sim := _at_turn(51, 0, "block_end")
	sim.st.stats.stress = 100.0
	sim._end_of_block_checks()
	check(int(sim.st.sprint.away_days) == 1 and int(sim.st.quarter_counters.away_days) == 1, "burnout in turn 1: day not counted")
	sim.career_model._count_away_today("burnout")
	check(int(sim.st.quarter_counters.away_days) == 1, "a day was counted twice")
	# Burnout after the third turn costs only the evening.
	sim = _at_turn(52, 2, "block_end")
	sim.st.stats.stress = 100.0
	sim._end_of_block_checks()
	check(sim.st.employment.skip_kind == "burnout" and int(sim.st.quarter_counters.away_days) == 0, "burnout after turn 3 counted")
	# The leave days themselves count as they start, in the sprint they fall in.
	sim.st.modals = []
	sim.st.stage = "day_start"
	sim._day_start()
	check(bool(sim.st.day_state.skipped) and int(sim.st.quarter_counters.away_days) == 1, "a burnout leave day was not counted")
	# A day off booked for tomorrow doesn't lower today's target; it counts when taken.
	sim = _at_turn(53, 1, "block_action")
	var t0 := sim.sprint_target()
	sim.events.apply_effects({"skip_days": {"n": 1, "start": "tomorrow", "kind": "pto"}}, {})
	check(int(sim.st.sprint.away_days) == 0 and is_equal_approx(sim.sprint_target(), t0), "booking a day off lowered today's target")
	sim.st.modals = []
	sim.st.stage = "day_start"
	sim._day_start()
	check(int(sim.st.sprint.away_days) == 1 and int(sim.st.quarter_counters.away_days) == 1, "the booked day off was not counted once")
	# Sick from the current turn on: today is one of its days and counts once.
	sim = _at_turn(54, 1, "block_action")
	sim.events.apply_effects({"skip_days": {"n": 1, "start": "today", "kind": "sick"}}, {})
	check(int(sim.st.quarter_counters.away_days) == 1 and int(sim.st.employment.skip_days_left) == 0, "sick today: wrong count")
	# The last turn already used by the card: no work turn is lost.
	sim = _at_turn(55, 2, "block_action")
	sim.st.day_state.block_used = true
	sim.events.apply_effects({"skip_days": {"n": 1, "start": "today", "kind": "sick"}}, {})
	check(int(sim.st.quarter_counters.away_days) == 0, "leave after the last turn counted")
	# Evening and weekend have no work turns.
	for stage in ["evening", "weekend_action"]:
		sim = _at_turn(56, 3, stage)
		sim.events.apply_effects({"skip_days": {"n": 2, "start": "today", "kind": "pto"}}, {})
		check(int(sim.st.quarter_counters.away_days) == 0, "leave starting in %s counted today" % stage)
	# skip_blocks uses up a turn; it isn't leave.
	sim = _at_turn(57, 0, "block_action")
	sim.events.apply_effects({"skip_blocks": 1}, {})
	check(int(sim.st.quarter_counters.away_days) == 0, "skip_blocks counted as leave")
	# Burnout no longer cuts the planned points up front.
	sim = _at_turn(58, 0, "block_end")
	var committed := float(sim.st.sprint.committed)
	sim.st.stats.stress = 100.0
	sim._end_of_block_checks()
	check(is_equal_approx(float(sim.st.sprint.committed), committed), "burnout still cuts the planned points up front")


## OIN-178: targets fall in proportion to workdays away, with no minimum.
func test_oin178_lowered_targets() -> void:
	var sim := _at_turn(61, 0, "block_action")
	sim.st.sprint.capacity = 10.0
	sim.st.sprint.committed = 12.0
	sim.st.sprint.away_days = 3
	check(is_equal_approx(sim.sprint_target(), 7.0) and is_equal_approx(sim.committed_target(), 8.4), "sprint targets not lowered")
	var pt := sim.planning_targets({"capacity": 10.0})
	check(int(pt.about) == 7 and int(pt.min) == 4 and int(pt.max) == 10, "planning targets not lowered: %s" % [pt])
	# Sprint Review measures against the lowered plan.
	sim.st.sprint.delivered = 8.4
	var rep0 := sim.rep()
	sim.sprint_model._sprint_review()
	var sr: Dictionary = sim.st.modals.filter(func(m): return m.type == "sprint_review")[0]
	check(is_equal_approx(float(sr.committed), 8.4) and is_equal_approx(float(sr.ratio), 1.0), "Sprint Review not lowered: %s" % [sr])
	check(sim.rep() > rep0 - 0.01, "a fully delivered lowered plan cost Reputation")
	# A sprint spent fully away has no target: Reputation doesn't move.
	sim = _at_turn(62, 0, "block_action")
	sim.st.sprint.away_days = 10
	sim.st.sprint.delivered = 0.0
	sim.st.job.rep = 50.0
	sim.sprint_model._sprint_review()
	check(is_equal_approx(sim.rep(), 50.0), "a sprint fully away moved Reputation")
	# Quarter review: Delivery's target, Teamwork and Growth fall with the quarter's share.
	sim = _at_turn(63, 0, "block_action")
	var qc: Dictionary = sim.st.quarter_counters
	qc.delivered_points = 20.0
	qc.reviews = 2
	qc.helps = 1
	qc.learn_blocks = 3
	qc.skill_levelups = 0
	qc.leave_days = 0
	var b0 := sim.perf_review_breakdown()
	qc.leave_days = 10
	var b1 := sim.perf_review_breakdown()
	check(is_equal_approx(float(b1.share), 20.0 / 30.0), "quarter share wrong")
	check(is_equal_approx(float(b1.delivery), minf(float(data.b("perf.delivery_cap")), float(b0.delivery) * 1.5)), "Delivery target not lowered")
	check(is_equal_approx(float(b1.collab), minf(100.0, float(b0.collab) * 1.5)) and is_equal_approx(float(b1.growth), minf(100.0, float(b0.growth) * 1.5)), "Teamwork/Growth not divided by the share")
	qc.leave_days = 0
	var b2 := sim.perf_review_breakdown()
	check(b2.score == b0.score and b2.rating == b0.rating, "no leave changed the review")


## OIN-178: away for 15 of 30 days or more: a check-in with no rating and the Meets raise.
func test_oin178_leave_check_in() -> void:
	var sim := _at_turn(71, 0, "day_end")
	sim.st.job.sprints_this_quarter_here = 3
	sim.st.job.level_sprints_q = 1
	sim.st.quarter_counters.leave_days = 15
	var hist: Array = sim.st.job.rating_history.duplicate()
	var salary := float(sim.st.job.salary)
	var q_at := int(sim.st.job.quarters_at_level)
	var held := int(sim.st.career.reviews_held)
	sim.career_model._quarter_end()
	check(sim.st.job.rating_history == hist and int(sim.st.career.reviews_held) == held, "leave check-in gave a rating")
	check(is_equal_approx(float(sim.st.job.salary), salary * (1.0 + float(sim.rating_info("meets").raise))), "leave check-in did not pay the Meets raise")
	check(int(sim.st.job.quarters_at_level) == q_at + 1, "leave check-in did not count as time at level")
	var ci: Array = sim.st.modals.filter(func(m): return m.type == "info" and String(m.get("text", "")).contains("15 of 30"))
	check(ci.size() == 1 and String(ci[0].title) == data.s("career.check_in_title") and String(ci[0].tip) == data.s("career.checkin_leave_tip"), "no leave check-in card")
	check(sim.st.modals.filter(func(m): return m.type == "perf_review").is_empty(), "a review showed with the leave check-in")
	# One day fewer gets a normal review.
	sim = _at_turn(72, 0, "day_end")
	sim.st.job.sprints_this_quarter_here = 3
	sim.st.quarter_counters.leave_days = 14
	sim.career_model._quarter_end()
	check(sim.st.modals.filter(func(m): return m.type == "perf_review").size() == 1, "14 days away did not get a review")
	# OIN-203: burnout isn't leave. 14 days of leave plus burnout days still gets a review, and
	# the quarter target counts the first burnout's days but not extended leave.
	sim = _at_turn(73, 0, "day_end")
	sim.st.job.sprints_this_quarter_here = 3
	var qc: Dictionary = sim.st.quarter_counters
	qc.leave_days = 14
	qc.burnout_days = 4
	qc.away_days = 29
	check(not sim.career_model.leave_check_in_due(), "burnout days counted towards the check-in")
	check(is_equal_approx(sim.quarter_share(), 12.0 / 30.0), "quarter share %.3f, want leave + first-burnout days only" % sim.quarter_share())
	for kind in ["burnout", "extended", "pto"]:
		sim.st.day_state.away_counted = false
		sim.career_model._count_away_today(kind)
	check(int(qc.leave_days) == 15 and int(qc.burnout_days) == 5 and int(qc.away_days) == 32, "days not split by kind: %s" % str(qc))
	# A leave check-in still runs the promotion check, unless a plan is on. An L1 who meets
	# every requirement is promoted at a leave check-in (the quarter counts as time at level).
	for pip_on in [false, true]:
		sim = _at_turn(74, 0, "day_end")
		sim.st.job.sprints_this_quarter_here = 3
		sim.st.quarter_counters.leave_days = 15
		sim.st.skills.cod.lvl = 5
		sim.st.skills.dbg.lvl = 5
		sim.st.job.rep = 80.0
		sim.st.job.rating_history = ["exceeds"]
		sim.st.job.quarters_at_level = 5
		sim.st.job.pip = {"active": pip_on}
		var lvl := sim.level()
		sim.career_model._quarter_end()
		check((sim.level() == lvl + 1) != pip_on, "leave check-in promotion with plan %s: level %d -> %d" % [pip_on, lvl, sim.level()])


## OIN-178 (CPO): no quarter-end layoff roll while the player is on leave that day. The check
## comes before the draw, so a day at work makes exactly the same draws as before.
func test_oin178_no_layoff_roll_on_leave() -> void:
	var emp: Dictionary = data.employers[String(fresh(81)[0].st.job.employer_id)]
	var old_chance = emp.get("layoff_chance", 0.0)
	emp.layoff_chance = 1.0
	# "burnout": a burnout on the last turn of the day costs no work turn, so today isn't a day
	# away, but the player is on leave from tomorrow.
	for away in [true, false, "burnout"]:
		var sim := _at_turn(81, 0, "day_end")
		sim.st.job.sprints_this_quarter_here = 0  # new-starter check-in: no other draws
		sim.st.day_state.away_counted = away is bool and away
		if away is String:
			sim.st.employment.skip_days_left = 3
			sim.st.employment.skip_kind = "burnout"
		var state := sim.rng.state
		sim.career_model._quarter_end()
		var laid_off: bool = not sim.st.modals.filter(func(m): return m.type == "event" and m.id == "EV_TEAM_LAYOFF").is_empty()
		if not (away is bool and not away):
			check(not laid_off and sim.rng.state == state, "layoff rolled while on leave (%s)" % str(away))
		else:
			check(laid_off, "layoff did not roll at work")
	emp.layoff_chance = old_chance


## OIN-178: burnout never lowers a rating: no burnout or ignored-warning penalty, and no cap at
## Meets after extended leave.
func test_oin178_burnout_never_lowers_rating() -> void:
	var sim := _at_turn(91, 0, "block_action")
	_clear_perf(sim)
	var qc: Dictionary = sim.st.quarter_counters
	qc.delivered_points = sim.expected_points() * 3.0 * 1.1
	qc.reviews = 10
	qc.helps = 10
	qc.learn_blocks = 10
	var b0 := sim.perf_review_breakdown()
	qc.burnouts = 2
	var b1 := sim.perf_review_breakdown()
	check(b1.score == b0.score and b1.rating == b0.rating, "burnouts changed the review: %s vs %s" % [b1.score, b0.score])
	check(Sim.RATING_ORDER.find(String(b1.rating)) > Sim.RATING_ORDER.find("meets"), "extended leave still caps the rating at Meets (%s)" % b1.rating)
	check(not data.b("perf").has("burnout_penalty") and not data.b("perf").has("ignored_warning_penalty"), "burnout penalties still in balance.json")
	var ev: Dictionary = data.events.EV_WB_BURNOUT_WARNING
	check(not JSON.stringify(ev).contains("ignored_warning"), "Push through still sets ignored_warning")


## OIN-178: the warning shows each time Stress climbs past stress.warning_at, at the end of a
## turn. Not again while it stays high, and not limited to once a quarter.
func test_oin178_warning_each_climb() -> void:
	var sim := _at_turn(92, 0, "block_end")
	var at := float(data.b("stress.warning_at"))
	var warnings := func() -> int:
		return sim.st.modals.filter(func(m): return m.type == "event" and m.id == "EV_WB_BURNOUT_WARNING").size()
	sim.st.stats.stress = at + 1.0
	sim._end_of_block_checks()
	check(warnings.call() == 1 and bool(sim.st.career.stress_warned), "no warning when Stress crossed the line")
	sim._end_of_block_checks()
	check(warnings.call() == 1, "the warning repeated while Stress stayed high")
	sim.st.stats.stress = at - 5.0
	sim._end_of_block_checks()
	check(not bool(sim.st.career.stress_warned), "the warning did not re-arm below the line")
	sim.st.stats.stress = at + 3.0
	sim._end_of_block_checks()
	check(warnings.call() == 2, "the second climb in the quarter did not warn")
	# Stress falling overnight re-arms it too.
	sim.st.stats.stress = at - 20.0
	sim.st.modals = []
	sim.st.stage = "day_start"
	sim._day_start()
	check(not bool(sim.st.career.stress_warned), "a calmer morning did not re-arm the warning")


## OIN-178: the burnout card's tip names the likeliest cause; the first match wins.
func test_oin178_burnout_tips() -> void:
	var sim := _at_turn(93, 0, "block_end")
	sim.st.job.oncall_this_week = true
	check(sim.time_off.burnout_tip() == data.s("tips.oncall"), "on-call tip not first")
	sim.st.job.oncall_this_week = false
	sim.st.job.extra_oncall_week = -1
	var oncall_last := sim._oncall_for_week(sim.week_abs() - 1)
	sim.st.sprint.capacity = 10.0
	sim.st.sprint.committed = 13.0
	sim.st.sprint.away_days = 1
	if not oncall_last:
		check(sim.time_off.burnout_tip() == data.s("tips.overcommit") % 10, "overcommit tip (a normal sprint's 10, not 9 after a day away): %s" % sim.time_off.burnout_tip())
		sim.st.sprint.committed = 10.0
		sim.st.day_state.overtime_streak = 2
		check(sim.time_off.burnout_tip() == data.s("tips.overtime") % 2, "overtime tip wrong")
		sim.st.day_state.overtime_streak = 0
		check(sim.time_off.burnout_tip() == data.s("tips.generic"), "generic tip wrong")
	else:
		check(sim.time_off.burnout_tip() == data.s("tips.oncall"), "last week's on-call tip missing")
	# The card says how many days.
	sim.st.stats.stress = 100.0
	sim._end_of_block_checks()
	var card: Dictionary = sim.st.modals.filter(func(m): return m.type == "info")[0]
	check(String(card.text) == data.s("career.burnout_text") % int(data.b("burnout.days")), "burnout card text wrong")


## OIN-46: a save from a newer build, or with no or a garbage version, is refused without touching state.
func test_save_version_refused() -> void:
	var base := load_fixture("save_v1.json")
	var cases := {"future": Sim.SAVE_VERSION + 1, "zero": 0, "negative": -1, "fraction": 1.5, "string": "1", "null": null}
	for name in cases:
		var d := base.duplicate(true)
		d.version = cases[name]
		var sim := Sim.new(data)
		check(not sim.load_save(d), "version %s was accepted" % name)
		check(sim.st.is_empty(), "version %s touched state" % name)
	var nov := base.duplicate(true)
	nov.erase("version")
	var sim := Sim.new(data)
	check(not sim.load_save(nov) and sim.st.is_empty(), "save with no version was accepted")
	# Migration works on a copy: the caller's dictionary is left as it was.
	var keep := base.duplicate(true)
	Sim.new(data).load_save(keep)
	check(int(keep.version) == 1 and keep.hash() == base.hash(), "load_save mutated its argument")


# OIN-75 (G21): a card queued in a save applies the choice its button shows, even if the
# event's choices changed since the save was written. `changed` is a second Data instance that
# stands in for the content of a later release.
func _save_with_card(id: String) -> String:
	var p := fresh(75)
	var sim: Sim = p[0]
	p[1].play_until_day(12)
	sim.st.modals = []
	sim.debug_force_event(id)
	check(sim.current_modal().get("id") == id, "OIN-75 %s did not open" % id)
	return Sim.save_json(sim.to_save())


func _load_with(d, save_text: String) -> Sim:
	var sim := Sim.new(d)
	check(sim.load_save(JSON.parse_string(save_text)), "OIN-75 save did not load")
	return sim


## The whole game state after loading `save_text` with content `d` and tapping button `idx`.
func _state_after_tap(d, save_text: String, idx: int) -> String:
	var sim := _load_with(d, save_text)
	check(sim.resolve_modal({"choice": idx}), "OIN-75 choice %d did not resolve" % idx)
	return Sim.save_json(sim.to_save())


func test_oin75_choices_reordered() -> void:
	var changed = DataScript.new()
	for id in changed.event_order:
		changed.events[id].choices.reverse()
	for id in data.event_order:
		var n: int = data.events[id].choices.size()
		if n < 2:
			continue
		var save_text := _save_with_card(id)
		for i in n:
			check(_state_after_tap(changed, save_text, i) == _state_after_tap(data, save_text, i),
				"OIN-75 %s: button %d applied another choice after a reorder" % [id, i])
	changed.free()


func test_oin75_choice_reworded_or_removed() -> void:
	var id := "EV_CR_47_COMMENTS"
	var save_text := _save_with_card(id)
	var shown: Array = data.events[id].choices.map(func(c): return c.text)
	check(shown.size() == 3, "OIN-75 %s no longer has 3 choices" % id)

	# Reworded in place: not found by text, so the index fallback applies the same choice.
	var changed = DataScript.new()
	changed.events[id].choices[0].text = "Fix all 47"
	for i in 3:
		var a := _load_with(changed, save_text)
		var b := _load_with(data, save_text)
		a.resolve_modal({"choice": i})
		b.resolve_modal({"choice": i})
		check(a.current_modal().get("text") == b.current_modal().get("text")
			and a.current_modal().get("deltas") == b.current_modal().get("deltas"),
			"OIN-75 button %d applied another choice after a reword" % i)
		check(a.current_modal().get("choice") == ("Fix all 47" if i == 0 else shown[i]),
			"OIN-75 outcome card names the wrong choice for button %d" % i)
	changed.free()

	# First choice removed: the other two still apply what they show. The removed one falls
	# back to the choice now at its index.
	changed = DataScript.new()
	changed.events[id].choices.remove_at(0)
	for i in [1, 2]:
		check(_state_after_tap(changed, save_text, i) == _state_after_tap(data, save_text, i),
			"OIN-75 button %d applied another choice after a removal" % i)
	var first := _load_with(changed, save_text)
	check(first.resolve_modal({"choice": 0}) and first.current_modal().get("choice") == shown[1],
		"OIN-75 removed first choice did not fall back to its index")
	changed.free()

	# Last choice removed: its index is now out of range and clamps to the new last choice.
	changed = DataScript.new()
	changed.events[id].choices.remove_at(2)
	var last := _load_with(changed, save_text)
	check(last.resolve_modal({"choice": 2}) and last.current_modal().get("choice") == shown[1],
		"OIN-75 removed last choice did not clamp")
	changed.free()


func test_oin75_deleted_event_cards() -> void:
	var gone := "EV_CR_47_COMMENTS"
	var kept := "EV_BUG_FRIDAY"
	var changed = DataScript.new()
	changed.events.erase(gone)
	changed.event_order.erase(gone)

	# Queue: deleted event, deleted event's outcome, a card that isn't an event, a live event.
	var p := fresh(75)
	var sim: Sim = p[0]
	p[1].play_until_day(12)
	sim.st.modals = []
	sim.debug_force_event(gone)
	sim.resolve_modal({"choice": 0})
	check(sim.current_modal().get("type") == "event_outcome", "OIN-75 no outcome card queued")
	sim.events.push_event(gone)
	sim.push_modal({"type": "standup", "must_show": true, "badges": ""})
	sim.events.push_event(kept)
	sim.st.event_state.chains = [{"event_id": gone, "due_day": int(sim.st.day) + 1}]
	var save_text := Sim.save_json(sim.to_save())

	var same := _load_with(data, save_text)
	check(Sim.save_json(same.to_save()) == save_text, "OIN-75 load changed a save with no deleted events")

	var s := _load_with(changed, save_text)
	var left: Array = s.st.modals.map(func(m): return [m.type, m.get("id", "")])
	check(left == [["standup", ""], ["event", kept]], "OIN-75 wrong cards left after load: %s" % [left])
	check(int(s.st.version) == Sim.SAVE_VERSION, "OIN-75 save version changed")
	check_roundtrip(s, "OIN-75 deleted event")
	s.advance()
	var bot := BalancedBot.new(s, "balanced", 75)
	check(bot.play_until_day(int(s.st.day) + 10) >= 0, "OIN-75 game stuck after dropping cards")

	# A save holding only the deleted card carries on instead of stopping on an empty queue.
	var only := _load_with(changed, _save_with_card(gone))
	check(only.st.modals.is_empty(), "OIN-75 deleted card still queued")
	only.advance()
	bot = BalancedBot.new(only, "balanced", 75)
	check(bot.play_until_day(int(only.st.day) + 10) >= 0, "OIN-75 game stuck on an empty queue")
	changed.free()


# OIN-79 (G19): the hint line shows when a stat can go either way or might not change.
func _card_hint(sim: Sim, id: String, text: String) -> String:
	sim.st.modals = []
	sim.debug_force_event(id)
	for c in sim.current_modal().get("choices", []):
		if c.text == text:
			return c.hint
	return "no choice '%s' in %s" % [text, id]


## The Game Designer's table (OIN-76), the choices rule 2 also changes, and some that stay the same.
func test_oin79_shipped_hints() -> void:
	var sim: Sim = fresh(79)[0]
	for row in [
		# Mixed, by chance.
		["EV_CR_47_COMMENTS", "Propose a linter", "Architecture +  Tech Debt -  Rep ?"],
		["EV_DL_DEMO_DAY", "Fake it with a mock", "Tech Debt +  Rep ?"],
		["EV_MTG_ALL_HANDS", "Ask about snacks", "Stress -  Rep ?"],
		# Mixed, behind a skill check.
		["EV_MTG_ALL_HANDS", "Ask about the roadmap", "Rep ?  Clout +  Stress +"],
		["EV_TEAM_REORG_RUMOR", "Ask Marisol directly", "Stress ?"],
		["EV_ONCALL_PAGE_3AM", "Dive in solo", "Energy -  Stress +  Rep ?  Debugging +"],
		["EV_PERF_CREDIT_TAKEN", "Clarify in the channel", "Rep ?  Stress +"],
		["EV_CR_STYLE_WAR", "Call a vote, move on", "Rep +  Stress ?"],
		["EV_MTG_COULD_BE_A_MESSAGE", "Suggest async updates", "Rep ?"],
		# Only some outcomes touch the stat.
		["EV_BUG_FRIDAY", "Quietly log off", "Stress -  Rep -?"],
		["EV_ONCALL_PAGE_3AM", "Snooze and hope", "Rep -?  Stress +?"],
		["EV_BUG_WORKS_LOCALLY", "Say staging is broken", "Stress -  Rep -?"],
		["EV_PERF_SELF_REVIEW", "Oversell a little", "Rep -?"],
		["EV_PERF_CREDIT_TAKEN", "Talk to Callum privately", "Communication +  Rep +?"],
		["EV_CR_LGTM", "Review it carefully", "Coding +  Debugging +  Rep +?"],
		["EV_DL_HOTFIX_FRIDAY", "Ship the hotfix now", "Stress +  Rep -?"],
		["EV_MTG_COULD_BE_A_MESSAGE", "Attend and multitask", "Rep -?"],
		["EV_DEBT_COMES_DUE", "Patch over it", "Tech Debt +  Rep -?"],
		["EV_WB_OFFICE_CAT", "Gently relocate Null", "Rep +?"],
		# Certain, with and without a check.
		["EV_CR_47_COMMENTS", "Address every one", "Coding +  Communication +  Stress +  Rep +"],
		["EV_CR_47_COMMENTS", "Hop on a quick call", "Rep +  Communication +  Stress +"],
		["EV_CR_LGTM", "Approve", "Rep +"],
	]:
		var hint := _card_hint(sim, row[0], row[1])
		check(hint == row[2], "OIN-79 %s '%s': hint is '%s', not '%s'" % [row[0], row[1], hint, row[2]])

	# No entry is wider than its button (242 px of text), so the event card can always break a long
	# hint between two of them. tools/tests/text_fit_test.gd checks the cards themselves.
	var font: Font = load("res://art/fonts/desk9.fnt")
	for id in data.event_order:
		for c in data.events[id].choices:
			for entry: String in sim.events.choice_view(c).hint.split(EventEngine.HINT_GAP):
				var width := font.get_string_size(entry, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				check(width <= 242, "OIN-79 %s: hint entry '%s' is %d px wide" % [id, entry, width])


func test_oin79_hint_if_else() -> void:
	var sim: Sim = fresh(79)[0]
	for row in [[3, "Communication +  Rep -"], [4, "Communication +  Rep +"]]:
		sim.st.skills.com.lvl = row[0]
		check(sim.skill("com") == row[0], "OIN-79 could not set Communication to %d" % row[0])
		var rng_before: int = sim.rng.state
		var hint := _card_hint(sim, "EV_DL_DEMO_DAY", "Demo what works")
		check(hint == row[1], "OIN-79 if/else at Com %d: hint is '%s', not '%s'" % [row[0], hint, row[1]])
		check(sim.rng.state == rng_before, "OIN-79 building a hint used the RNG")


## Rules no shipped choice needs today: amounts of 0, negative XP and the 4-entry limit.
func test_oin79_hint_rules() -> void:
	var sim: Sim = fresh(79)[0]
	var certain := func(fx: Dictionary) -> Array: return [{"text": "", "effects": fx}]
	var either := func(a: Dictionary, b: Dictionary) -> Array:
		return [{"chance": 0.5, "text": "", "effects": a}, {"chance": 0.5, "text": "", "effects": b}]
	for row in [
		["zero is left out", certain.call({"stress": 0, "rep": 2, "xp": {"cod": 0}}), "Rep +"],
		["zero in one outcome is no change", either.call({"rep": 0}, {"rep": 2}), "Rep +?"],
		["XP loss", certain.call({"xp": {"cod": -5}}), "Coding -"],
		["mixed XP", either.call({"xp": {"cod": 5}}, {"xp": {"cod": -5}}), "Coding ?"],
		["both energy effects share a label", certain.call({"energy": -5, "next_morning_energy": -5}), "Energy -"],
		["mixed wins over maybe", [{"chance": 0.3, "effects": {"rep": 1}}, {"chance": 0.3, "effects": {"rep": -1}},
			{"chance": 0.4, "effects": {}}], "Rep ?"],
		["limit drops the last XP first", certain.call({"xp": {"cod": 5, "dbg": 5}, "rep": 1, "stress": 1, "debt": 1}),
			"Coding +  Rep +  Stress +  Tech Debt +"],
		["limit drops the last stat when no XP is left",
			certain.call({"rep": 1, "stress": 1, "energy": 1, "money": 1, "debt": 1}), "Rep +  Stress +  Energy +  Money +"],
		["limit keeps uncertain entries", either.call({"rep": 1, "stress": 1, "energy": 1, "money": 1, "xp": {"cod": 5}},
			{"rep": 1, "stress": 1, "energy": 1, "money": -1}), "Rep +  Stress +  Money ?  Coding +?"],
	]:
		var hint: String = sim.events.choice_view({"text": "x", "outcomes": row[1]}).hint
		check(hint == row[2], "OIN-79 %s: hint is '%s', not '%s'" % [row[0], hint, row[2]])


# OIN-90: no task title is listed twice while its type still has unused titles, and avoiding the
# repeat takes no extra rng draw (which would shift every seeded run and the balance tables).
func test_oin90_task_titles() -> void:
	var first_plans := 0
	for seed_value in range(1, 101):
		var sim: Sim = fresh(seed_value)[0]
		while sim.current_modal().is_empty() and sim.st.stage != "block_action":
			sim.advance()
		if String(sim.current_modal().get("type", "")) == "planning":
			first_plans += 1
			var twice := _repeated_title(sim)
			check(twice == "", "OIN-90 first planning, seed %d: '%s' listed twice" % [seed_value, twice])
	check(first_plans == 100, "OIN-90 first planning seen in %d of 100 new games" % first_plans)

	# A year of play per seed: carry-over, QA-caught bugs and event tasks share the sheet too.
	var plans := 0
	var with_kept := 0
	for seed_value in [1, 2, 3, 4, 5]:
		var pair: Array = fresh(seed_value)
		var sim: Sim = pair[0]
		var last_day := -1
		var twice := ""
		var used_up := {}
		while int(sim.st.day) < 120 and twice == "":
			var m := sim.current_modal()
			if String(m.get("type", "")) == "planning" and int(sim.st.day) != last_day:
				last_day = int(sim.st.day)
				plans += 1
				if not sim.st.sprint.tasks.is_empty() or m.cards.any(func(c): return c.get("caught", false) or c.get("keep", false)):
					with_kept += 1
			twice = _repeated_title(sim, used_up)
			if not pair[1].step():
				break
		check(twice == "", "OIN-90 seed %d day %d: '%s' listed twice" % [seed_value, int(sim.st.day), twice])
	check(plans >= 40 and with_kept > 0, "OIN-90 year covered %d plannings, %d with kept tasks" % [plans, with_kept])

	# Same seed, one free pick and one clash: different title, same rng state afterwards.
	var a: Sim = fresh(90)[0]
	var b: Sim = fresh(90)[0]
	var free := a.make_task("feature", 1)
	b.st.sprint.backlog.append(b.make_task("feature", 1, String(free.title)))
	var moved := b.make_task("feature", 1)
	check(String(moved.title) != String(free.title), "OIN-90 clash repeated '%s'" % free.title)
	check(a.rng.state == b.rng.state, "OIN-90 a clash used extra rng draws")

	# Every title once, then repeats are allowed.
	var c: Sim = fresh(91)[0]
	var pool: Array = data.tasks.chore
	var seen := {}
	for i in pool.size():
		var t := c.make_task("chore", 1)
		seen[String(t.title)] = true
		c.st.sprint.backlog.append(t)
	check(seen.size() == pool.size(), "OIN-90 used %d of %d chore titles before repeating" % [seen.size(), pool.size()])
	check(pool.has(c.make_task("chore", 1).title), "OIN-90 no title once the pool ran out")


## A pool title that is on two of the tasks the player can see now (planning cards, sprint, backlog)
## while its type still had a title to spare, or "". A type goes in `used_up` once it ran out: a
## repeat made then can stay after a title frees up, so that type isn't checked again (OIN-161).
func _repeated_title(sim: Sim, used_up := {}) -> String:
	var tasks: Array = sim.st.sprint.tasks + sim.st.sprint.backlog
	var m := sim.current_modal()
	if String(m.get("type", "")) == "planning":
		tasks += m.cards
	var titles := tasks.map(func(t): return String(t.title))
	for type in data.tasks:
		var pool: Array = data.tasks[type]
		if pool.all(func(title): return titles.has(title)):
			used_up[type] = true
		if not used_up.has(type):
			for title in pool:
				if titles.count(title) > 1:
					return title
	return ""


# ---------------------------------------------------------------- OIN-177: the next-step strip
## A game at `level` on day 1, with everything for the next level met except time at level.
func _at_level(level: int) -> Sim:
	var sim: Sim = fresh(177)[0]
	sim.st.modals = []
	sim.st.job.level = level
	sim.st.job.rep = 90.0
	for s in Sim.SKILLS:
		sim.st.skills[s] = {"lvl": 8, "xp": 0.0}
	sim.st.job.rating_history = ["exceeds", "exceeds", "exceeds"]
	sim.st.career.oncall_weeks = 1
	sim.st.career.staff_project_done = true
	sim.st.job.quarters_at_level = int(data.level_info(level).min_quarters)
	return sim


func _check_step(sim: Sim, text: String, where: String, tap := "profile") -> void:
	var step := sim.next_promotion_step()
	check(step.text == text, "%s: the strip says '%s', not '%s'" % [where, step.text, text])
	check(step.tap == tap, "%s: a tap opens %s, not %s" % [where, step.tap, tap])
	check(step.goal == "" or step.how != "" and step.done != "", "%s: no how line or toast name" % where)


func test_oin177_states() -> void:
	var sim := _at_level(1)
	# Days off booked for tomorrow don't count while the player is still at work.
	sim.skip_days(3, false, "conference")
	_check_step(sim, "All set! Promotion chat in 6 weeks", "conference tomorrow")
	sim.st.day_state.skip_rest = true
	_check_step(sim, "Resting up - back in 3 days", "away")
	sim.st.employment.skip_days_left = 1
	_check_step(sim, "Resting up - back in 1 day", "away, last day")
	sim.st.employment.skip_days_left = 0
	# The performance plan: about to start, running, and over. pip_sprint stays true after it.
	sim.debug_pip()
	_check_step(sim, "Next: a performance plan starts soon", "plan next sprint")
	sim.st.sprint.pip_sprint = true
	sim.st.sprint.capacity = 11.5
	sim.st.sprint.delivered = 4.9
	var goal := int(ceil(11.5 * float(data.b("pip.deliver_ratio")) - 0.001))
	_check_step(sim, "Next: performance plan - 4 of %d done" % goal, "plan sprint", "tasks")
	check(sim.pip_standup_line().contains("4 of %d points" % goal), "the standup's target isn't the strip's: " + sim.pip_standup_line())
	check(sim.pip_goal() == goal, "pip_goal is %d" % sim.pip_goal())
	sim.st.sprint.feature_delivered = 11.5
	sim.st.sprint.delivered = 11.5
	sim.career_model._pip_review()
	check(sim.employed(), "the review failed a plan that reached the goal")
	sim.st.sprint.active = false
	check(sim.next_promotion_step().key == "ready", "the plan is still on the strip after its review")
	sim.st.job.pip.active = true  # the quarter's review starts a new plan the same day
	_check_step(sim, "Next: a performance plan starts soon", "a second plan, right after the first")
	sim.st.job.pip.active = false
	# Out of work, then an offer. Time off comes first.
	sim.st.modals = []
	sim.debug_let_go()
	sim.st.modals = []
	_check_step(sim, "Next: find a job on the Job Board", "let go", "job_board")
	sim.debug_offer("harborline", 1)
	_check_step(sim, "Next: a job offer is waiting!", "offer", "offer")
	sim.st.employment.skip_days_left = 2
	sim.st.day_state.skip_rest = true
	_check_step(sim, "Resting up - back in 2 days", "away with an offer")
	# An offer doesn't replace the step while the player has a job.
	var l4 := _at_level(4)
	l4.st.job_market.offer = {"employer_id": "omnistack", "level": 4, "salary": 1.0, "expires_day": 9}
	_check_step(l4, "Top of the ladder! Staff Engineer", "L4")
	check(l4.promotion_requirements().is_empty(), "L4 has requirements")
	for how in [["burnout", "away_plural"], ["layoff", "unemployed"]]:
		var s := _at_level(1)
		if how[0] == "burnout":
			s.debug_burnout()
		else:
			s.career_model.layoff()
		check(s.next_promotion_step().key == how[1], "%s: the strip shows %s" % [how[0], s.next_promotion_step().key])


func test_oin177_level_1() -> void:
	var day_one: Sim = fresh(1771)[0]
	_check_step(day_one, "Next: raise Debugging to 2 - now 1", "day one")
	var sim := _at_level(1)
	sim.st.skills.cod.lvl = 2
	_check_step(sim, "Next: raise Coding to 3 - now 2", "L1 Coding")
	sim.st.skills.cod.lvl = 3
	sim.st.job.rep = 39.9
	_check_step(sim, "Next: grow Reputation to 40 - now 39", "L1 Reputation")
	check(sim.next_promotion_step().done == "Reputation 40", "L1 Reputation toast: " + sim.next_promotion_step().done)
	sim.st.job.rep = 40.0
	sim.st.job.rating_history = ["exceeds", "ni"]
	_check_step(sim, "Next: Meets or better at your review", "L1 rating")
	sim.st.job.rating_history = []
	sim.st.day = 20
	_check_step(sim, "Next: settle in - first rating next review", "L1, one sprint at a new job")
	sim.st.job.rating_history = ["meets"]
	sim.st.day = 0
	sim.st.job.quarters_at_level = 0
	_check_step(sim, "Next: keep it up - eligible in 2 reviews", "L1 time")
	sim.st.job.quarters_at_level = 1
	_check_step(sim, "All set! Promotion chat in 6 weeks", "L1, time is up at this review")


func test_oin177_level_2() -> void:
	var sim := _at_level(2)
	for row in [["cod", 5, "Coding"], ["dbg", 4, "Debugging"], ["arc", 3, "Architecture"], ["com", 3, "Communication"]]:
		sim.st.skills[row[0]].lvl = int(row[1]) - 1
		_check_step(sim, "Next: raise %s to %d - now %d" % [row[2], row[1], int(row[1]) - 1], "L2 " + row[2])
		sim.st.skills[row[0]].lvl = int(row[1])
	sim.st.job.rep = 54.0
	_check_step(sim, "Next: grow Reputation to 55 - now 54", "L2 Reputation")
	sim.st.job.rep = 55.0
	sim.st.job.rating_history = ["exceeds", "exceeds", "meets", "meets"]
	_check_step(sim, "Next: earn Exceeds in 2 of 3 reviews", "L2 rating")
	sim.st.job.rating_history = ["meets", "outstanding", "exceeds"]
	sim.st.career.oncall_weeks = 0
	_check_step(sim, "Next: finish an on-call week", "L2 on-call")
	sim.st.job.oncall_this_week = true
	_check_step(sim, "Next: get through this on-call week", "L2 on call now")
	sim.st.career.oncall_weeks = 1
	sim.st.job.quarters_at_level = 0
	_check_step(sim, "Next: keep it up - eligible in 3 reviews", "L2 time")


func test_oin177_level_3() -> void:
	var sim := _at_level(3)
	sim.st.career.staff_project_done = false
	_check_step(sim, "Next: plan the Staff Project next sprint", "L3 Staff Project")
	var t := sim.make_task("design", 8, "Staff Project: New Platform")
	t.staff_project = true
	t.progress = 2.9
	sim.st.sprint.tasks.append(t)
	_check_step(sim, "Next: ship the Staff Project - 2 of 8", "L3 Staff Project in the sprint")
	sim.st.career.staff_project_done = true
	for row in [["cod", 6, "Coding"], ["arc", 5, "Architecture"], ["com", 5, "Communication"], ["ldr", 3, "Leadership"]]:
		sim.st.skills[row[0]].lvl = int(row[1]) - 1
		_check_step(sim, "Next: raise %s to %d - now %d" % [row[2], row[1], int(row[1]) - 1], "L3 " + row[2])
		sim.st.skills[row[0]].lvl = int(row[1])
	sim.st.job.rep = 59.0
	_check_step(sim, "Next: grow Reputation to 60 - now 59", "L3 Reputation")
	sim.st.job.rep = 60.0
	sim.st.job.rating_history = ["exceeds"]
	_check_step(sim, "Next: earn Exceeds in 2 of 3 reviews", "L3 rating")
	sim.st.job.rating_history = ["exceeds", "exceeds"]
	sim.st.job.quarters_at_level = 0
	_check_step(sim, "Next: keep it up - eligible in 4 reviews", "L3 time")


## Everything unmet, then met one by one: the strip follows the order in balance.json.
func test_oin177_order_and_ties() -> void:
	var order: Array = data.b("next_step_priority")
	var known := ["skill", "staff_now", "rep", "ratings", "staff_plan", "oncall", "quarters"]
	for k in known:
		check(order.count(k) == 1, "next_step_priority lists '%s' %d times" % [k, order.count(k)])
	check(order.size() == known.size(), "next_step_priority has an entry the strip doesn't know: %s" % [order])
	# The plan's order, with the Staff Project first planned and then not.
	for in_sprint in [true, false]:
		var sim := _at_level(3)
		sim.st.career.staff_project_done = false
		sim.st.job.rep = 10.0
		sim.st.job.rating_history = ["meets"]
		sim.st.job.quarters_at_level = 0
		sim.st.skills.ldr.lvl = 1
		if in_sprint:
			var t := sim.make_task("design", 8)
			t.staff_project = true
			sim.st.sprint.tasks.append(t)
		var seen: Array = []
		for i in 5:
			seen.append(sim.next_promotion_step().key)
			match seen[-1]:
				"skill": sim.st.skills.ldr.lvl = 3
				"staff_now", "staff_plan": sim.st.career.staff_project_done = true
				"rep": sim.st.job.rep = 90.0
				"rating_many": sim.st.job.rating_history = ["exceeds", "exceeds"]
		check(seen == (["skill", "staff_now", "rep", "rating_many", "time"] if in_sprint else ["skill", "rep", "rating_many", "staff_plan", "time"]),
			"the order with the Staff Project %s is %s" % ["in the sprint" if in_sprint else "not planned", seen])
	# The skill closest to done, by XP over every level in between, not by levels.
	var l2 := _at_level(2)
	l2.st.skills.cod = {"lvl": 4, "xp": 0.0}  # 800 XP to go
	l2.st.skills.com = {"lvl": 1, "xp": 0.0}  # 50 + 200 to go
	check(l2.next_promotion_step().goal == "skill com", "the closest skill is %s" % l2.next_promotion_step().goal)
	l2.st.skills.cod.xp = 560.0  # 240 to go
	check(l2.next_promotion_step().goal == "skill cod", "XP already earned isn't counted: %s" % l2.next_promotion_step().goal)
	l2.st.skills.cod.xp = 550.0  # 250, a tie: the first on the checklist
	check(l2.next_promotion_step().goal == "skill cod", "a tie goes to %s" % l2.next_promotion_step().goal)
	l2.st.skills.cod.lvl = 5
	l2.st.skills.arc = {"lvl": 1, "xp": 0.0}
	check(l2.next_promotion_step().goal == "skill arc", "a tie between later skills goes to %s" % l2.next_promotion_step().goal)


func test_oin177_countdown() -> void:
	var sim := _at_level(1)
	for row in [[0, "in 6 weeks"], [4, "in 6 weeks"], [5, "in 5 weeks"], [19, "in 3 weeks"], [24, "in 2 weeks"], [25, "in 5 days"], [28, "in 2 days"], [29, "today"]]:
		sim.st.day = row[0]
		_check_step(sim, "All set! Promotion chat " + row[1], "day %d" % (row[0] + 1))
	# The weekend after a Friday counts from Monday. After day 30 that is the next quarter.
	sim.st.stage = "weekend_action"
	sim.st.day = 24
	_check_step(sim, "All set! Promotion chat in 5 days", "the weekend before the last week")
	sim.st.day = 29
	sim.st.sprint.active = false
	_check_step(sim, "All set! Promotion chat in 6 weeks", "the weekend after a review")
	# A committee, if one is ever configured. This quarter's time at level is in the odds.
	sim.st.stage = "block_action"
	sim.st.sprint.active = true
	sim.st.day = 0
	sim.st.job.quarters_at_level = 2
	data.balance.promotion["chance"] = {"base": {"1": 0.5}, "per_outstanding": 0.0, "per_extra_quarter": 0.1}
	_check_step(sim, "All set! Committee in 6 weeks: 60% odds", "committee")
	sim.st.day = 29
	sim.st.job.level_sprints_q = 2
	_check_step(sim, "All set! Committee today: 60% odds", "committee today")
	data.balance.promotion.erase("chance")


## "Eligible in %d reviews" and "All set!" keep their word: play on with every other requirement met
## and count the reviews to the promotion. Starting late in a quarter, that quarter doesn't count.
func test_oin177_time_at_level() -> void:
	for start_day: int in [0, 10, 20]:
		for have: int in [0, 1]:
			var sim := _at_level(1)
			sim.st.day = start_day
			sim.st.job.quarters_at_level = have
			var step := sim.next_promotion_step()
			var said := 1 if step.key == "ready" else int(step.text)
			if step.key == "time":
				said = int(step.text.get_slice("eligible in ", 1))
			var reviews := 0
			while sim.level() == 1 and reviews < 6:
				var left := 3 - (start_day / 10 if reviews == 0 else 0)
				sim.st.day = 29
				sim.st.job.level_sprints_q = left
				sim.st.job.sprints_this_quarter_here = 2
				sim.st.quarter_counters.delivered_points = 200.0
				sim.career_model._quarter_end()
				reviews += 1
			check(said == reviews, "day %d with %d: the strip said %d reviews, it took %d ('%s')" % [start_day + 1, have, said, reviews, step.text])


## The review card keeps the checklist rows in the save, so their fields must not change (§7).
func test_oin177_checklist_rows() -> void:
	var sim := _at_level(2)
	sim.st.job.quarters_at_level = 1
	sim.st.job.rating_history = ["meets", "exceeds"]
	sim.st.career.oncall_weeks = 0
	var labels: Array = []
	for row in sim.promotion_checklist():
		check(row.keys() == ["key", "label", "met"], "a saved checklist row has %s" % [row.keys()])
		labels.append(row.label)
	check(labels == ["Time at level: 3 reviews - you: 1", "Coding 5 - you: 8", "Debugging 4 - you: 8", "Architecture 3 - you: 8", "Communication 3 - you: 8",
		"2 Exceeds in your last 3 reviews - you: 1", "Reputation 55 - you: 90", "Finish an on-call week"], "L2 checklist: %s" % [labels])
	labels = _at_level(1).promotion_checklist().map(func(r: Dictionary) -> String: return r.label)
	check(labels.has("Last review: Meets or better"), "L1 checklist: %s" % [labels])
	check(_at_level(3).promotion_checklist()[-1].label == "Ship the Staff Project", "L3 checklist has no Staff Project")
	# Pebblebyte asks for one review less.
	var small := _at_level(1)
	small.st.job.employer_id = "pebblebyte"
	check(small.promotion_checklist()[0].label == "Time at level: 1 review - you: 2", "Pebblebyte: " + small.promotion_checklist()[0].label)


## Asking for the step changes nothing and rolls no dice, in every state a bot year reaches.
func test_oin177_reads_only() -> void:
	var p := fresh(1777)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	var keys := {}
	for i in 1500:
		if i % 5 == 0:
			var before := Sim.save_json(sim.to_save())
			var step := sim.next_promotion_step()
			keys[step.key] = true
			if Sim.save_json(sim.to_save()) != before:
				check(false, "the strip changed the game on day %d" % int(sim.st.day))
				break
			if step.text == "" or step.text.contains("%") or step.text.contains("next_step."):
				check(false, "day %d: the strip says '%s'" % [int(sim.st.day), step.text])
				break
		if not bot.step():
			break
	check(keys.size() >= 4, "a bot year only showed %s" % [keys.keys()])


# OIN-35: FPS overlay numbers (worst frame / lowest 1 s fps over 5 s, slow-frame count).
func test_frame_stats() -> void:
	var fs := FrameStats.new()
	for i in 600:  # 10 s at 60 fps, with one 50 ms hitch at ~2 s and one 25 ms frame at ~8 s
		fs.add(0.05 if i == 120 else (0.025 if i == 480 else 1.0 / 60.0))
	check(fs.frames == 600, "frame_stats: frame count")
	check(fs.slow_frames == 2, "frame_stats: two frames over 20 ms, got %d" % fs.slow_frames)
	check(absf(fs.worst_ms() - 25.0) < 0.01, "frame_stats: 50 ms hitch aged out of the 5 s window, worst=%.2f" % fs.worst_ms())
	check(fs.low_fps() >= 58.0 and fs.low_fps() <= 60.0, "frame_stats: low fps near 60, got %.1f" % fs.low_fps())
	fs.add(2.5)  # a 2.5 s stall leaves empty seconds behind it
	check(fs.low_fps() == 0.0, "frame_stats: stall shows as 0 fps second")
	check(absf(fs.worst_ms() - 2500.0) < 0.01, "frame_stats: stall is the worst frame")
	fs.reset()
	check(fs.frames == 0 and fs.slow_frames == 0 and fs.worst_ms() == 0.0 and fs.low_fps() == 0.0, "frame_stats: reset clears everything")


# OIN-164: the feedback report carries no typed name, its save still loads, and the real
# save is not touched.
func test_oin164_feedback_report() -> void:
	var sim := Sim.new(data)
	sim.new_game("Zed", {"skin": 0, "hair": 0, "shirt": 0}, 164)
	BalancedBot.new(sim, "balanced", 164).play_until_day(40)
	var real := Sim.save_json(sim.to_save())
	sim.log_lines.append("[Y1] zed pressed Code")
	var log := FeedbackReport.log_text(["2027-01-09 19:42 opened"], ["ERROR boom, Zed"], sim.log_lines, "Zed", [], data.feedback)
	var save := FeedbackReport.scrub_save(real)
	var report := FeedbackReport.build("Loved it", "0.1.8, macOS, release build", log, save)
	check(RegEx.create_from_string("(?i)(?<![a-z])zed(?![a-z])").search(report) == null, "OIN-164: the typed name is in the report")
	check(report.begins_with(FeedbackReport.TITLE + "\nVersion: 0.1.8"), "OIN-164: the report doesn't start with the title and version")
	check(report.find("Message:\nLoved it") < report.find("Log:\n") and report.find("Log:\n") < report.find(FeedbackReport.SAVE_START), "OIN-164: message, log and save are out of order")
	var sent := FeedbackReport.save_from(report)
	var d = JSON.parse_string(sent)
	check(d is Dictionary, "OIN-164: the save in the report is not JSON")
	var loaded := Sim.new(data)
	check(d is Dictionary and loaded.load_save(d), "OIN-164: the save in the report doesn't load")
	check(String(loaded.st.player.name) == FeedbackReport.PLAYER_STAND_IN, "OIN-164: the loaded save's name is not Player")
	check(int(loaded.st.day) == int(sim.st.day) and is_equal_approx(loaded.money(), sim.money()), "OIN-164: the loaded save lost progress")
	check(Sim.save_json(sim.to_save()) == real and String(sim.st.player.name) == "Zed", "OIN-164: building the report changed the real save")
	# Markers typed into the message can't hide the real save.
	var tricky := FeedbackReport.build("%s\n{}\n%s" % [FeedbackReport.SAVE_START, FeedbackReport.SAVE_END], "v", "", save)
	check(FeedbackReport.save_from(tricky) == save, "OIN-164: markers in the message fooled save_from()")
	check(FeedbackReport.save_from(real) == real, "OIN-164: save_from() changed a plain save")
	# Left out.
	var bare := FeedbackReport.build("Hi", "v", "", "")
	check(bare.contains("Log: left out") and bare.contains("Save: left out") and not bare.contains(FeedbackReport.SAVE_START), "OIN-164: a left-out log or save is still in the report")
	check(FeedbackReport.scrub_save("not json") == "", "OIN-164: scrub_save() accepted a non-save")
	# Names with regex characters, and an empty name.
	check(FeedbackReport.scrub_text("hi a.b and axb", "a.b", []) == "hi Player and axb", "OIN-164: a name with a dot matched too much")
	check(FeedbackReport.scrub_text("hi (x)", "(x)", []) == "hi Player", "OIN-164: a name with brackets was not removed")
	check(FeedbackReport.scrub_text("same", "", []) == "same", "OIN-164: an empty name changed the text")
	check(FeedbackReport.scrub_text("Zedd met zed", "Zed", []) == "Zedd met Player", "OIN-164: the name matched inside a longer word")
	# OIN-194: a name that is also part of an id leaves ids whole, in the log and in the save.
	check(FeedbackReport.scrub_text("[Y1] event EV_BUG_FRIDAY, block_start. Bug said hi", "Bug", []) == "[Y1] event EV_BUG_FRIDAY, block_start. Player said hi",
		"OIN-194: the log scrub rewrote an id: " + FeedbackReport.scrub_text("[Y1] event EV_BUG_FRIDAY, block_start. Bug said hi", "Bug", []))
	for n in ["Block", "Bug", "Mid", "Startup", "1"]:
		var s2 := Sim.new(data)
		s2.new_game(n, {"skin": 0, "hair": 0, "shirt": 0}, 164)
		BalancedBot.new(s2, "balanced", 164).play_until_day(44)  # day 44: a meeting_slots entry holds a lone 1
		var real2: Dictionary = JSON.parse_string(Sim.save_json(s2.to_save()))
		var sent2 = JSON.parse_string(FeedbackReport.scrub_save(Sim.save_json(s2.to_save())))
		real2.player.name = FeedbackReport.PLAYER_STAND_IN
		check(sent2 is Dictionary and Sim.save_json(Sim.normalize(sent2)) == Sim.save_json(Sim.normalize(real2)),
			"OIN-194: with the name '%s' the sent save differs from the real one by more than player.name" % n)
	# The save stores the typed name in one place only. If this fails, something new stores
	# it, and scrub_save() must learn that place too.
	var s3 := Sim.new(data)
	s3.new_game("Qvzx", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	BalancedBot.new(s3, "balanced", 7).play_until_day(120)
	check(Sim.save_json(s3.to_save()).count("Qvzx") == 1, "OIN-194: the save stores the typed name in more than one place")
	check(not "\n".join(s3.log_lines).contains("Qvzx"), "OIN-194: the game log holds the typed name")


# OIN-164: the log has no private paths or email addresses, lines are cut, and errors and
# steps stay under the limit.
func test_oin164_feedback_log() -> void:
	var t := FeedbackReport.scrub_text("open /Users/alice/Library/x and /home/bob/y and C:\\Users\\carol\\z and /opt/data/app/save.json mail a.b@c.io",
		"", ["/opt/data/app"])
	for bad in ["alice", "bob", "carol", "/opt/data", "a.b@c.io"]:
		check(not t.contains(bad), "OIN-164: '%s' is still in the scrubbed log: %s" % [bad, t])
	check(t.contains("~/save.json"), "OIN-164: a private folder was not shortened to ~")
	var limits := {"log_max_chars": 600, "line_max_chars": 50}
	var errors: Array = []
	var steps: Array = []
	for i in 40:
		errors.append("error %d %s" % [i, "x".repeat(80)])
		steps.append("step %d %s" % [i, "y".repeat(80)])
	var log := FeedbackReport.log_text([], errors, steps, "", [], limits)
	var body := log.get_slice("Errors and warnings:\n", 1)
	check(body.length() <= 600 + 40, "OIN-164: errors and steps are %d letters, over the 600 limit" % body.length())
	for line in log.split("\n"):
		check(line.length() <= 50, "OIN-164: a log line is longer than line_max_chars: " + line)
	check(log.contains("error 39") and not log.contains("step 0 "), "OIN-164: the newest lines were dropped instead of the oldest")
	check(log.contains("Opened the game:\n" + FeedbackReport.NO_LINES), "OIN-164: an empty opens list doesn't say none")
	# Real limits: a full log fits the 2,000-letter cap plus 60 opens.
	var opens: Array = []
	for i in int(data.feedback.opens_kept):
		opens.append("2027-01-%02d 19:42 came back" % (i % 28 + 1))
	var full := FeedbackReport.log_text(opens, errors, steps, "", [], data.feedback)
	check(full.length() <= int(data.feedback.log_max_chars) + int(data.feedback.opens_kept) * (int(data.feedback.line_max_chars) + 1) + 80,
		"OIN-164: the full log is %d letters" % full.length())


# OIN-164: PlayLog keeps two weeks of opens across runs, counts a return from the background
# only after the gap, and catches errors.
func test_oin164_play_log() -> void:
	var path := "user://test_play_log.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var pl := PlayLog.new(data.feedback)
	pl.path = path
	var t0 := float(Time.get_unix_time_from_datetime_string("2027-01-01T09:00:00"))
	for i in 70:
		pl.record_open(t0 + i * 6 * 3600)  # four a day for 17.5 days
	check(pl.opens.size() == int(data.feedback.opens_kept), "OIN-164: PlayLog kept %d opens" % pl.opens.size())
	check(RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2} opened$").search(String(pl.opens[0])) != null, "OIN-164: open line format: " + String(pl.opens[0]))
	var last := t0 + 69 * 6 * 3600
	pl.mark_active(last + 60)
	pl.record_resume(last + 60 + 5 * 60)  # five minutes away
	check(pl.opens.size() == 60 and String(pl.opens[-1]).ends_with("opened"), "OIN-164: a short trip to another app counted as a visit")
	pl.mark_active(last + 600)
	pl.record_resume(last + 600 + 3 * 3600)
	check(String(pl.opens[-1]).ends_with("came back"), "OIN-164: coming back after hours was not recorded")
	var again := PlayLog.new(data.feedback)
	again.path = path
	again.load_file()
	check(again.opens == pl.opens, "OIN-164: opens were not kept in the file")
	# Days between the first and last kept open: at least two weeks.
	var first_day := Time.get_unix_time_from_datetime_string(String(again.opens[0]).left(10))
	var last_day := Time.get_unix_time_from_datetime_string(String(again.opens[-1]).left(10))
	check((last_day - first_day) / 86400 >= 14, "OIN-164: the opens kept cover under two weeks")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	OS.add_logger(pl)
	push_error("feedback test error")
	printerr("feedback test printerr")
	print("feedback test print")
	OS.remove_logger(pl)
	var errs := pl.errors()
	check(errs.size() == 2 and String(errs[0]).contains("feedback test error") and String(errs[1]).contains("feedback test printerr"),
		"OIN-164: PlayLog caught %s" % str(errs))
	check(String(errs[0]).contains("res://tools/run_tests.gd:"), "OIN-164: push_error doesn't point at the script: " + String(errs[0]))
	# OIN-194 nits: a return with no earlier open isn't a visit, and a name crossing the line
	# cut is scrubbed before the cut.
	var fresh_log := PlayLog.new(data.feedback)
	fresh_log.path = path
	fresh_log.record_resume(t0)
	check(fresh_log.opens.is_empty(), "OIN-194: a resume with no open before it was logged")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	fresh_log._add_error("x".repeat(154) + " Alexander crashed")  # the 160 cut falls inside the name
	var cut := FeedbackReport.log_text([], fresh_log.errors(), [], "Alexander", [], data.feedback)
	check(not cut.contains("Alexa"), "OIN-194: part of the name survived the line cut: " + cut)

## OIN-180: one thing a player does during the tips, told to `p` the way Hub and ModalLayer do. Returns
## the tip that was up. `read_tips` is how often the player taps Got it before doing anything else.
func _tutorial_turn(sim: Sim, p: TutorialProgress, bot: BalancedBot, luck: RandomNumberGenerator, read_tips := 1.0) -> String:
	var day := int(sim.st.day)
	p.close_if_over(day)
	var tip := p.due(sim)
	if not tip.is_empty():
		p.begin_window(day)
		if tip.ends.has("got_it") and luck.randf() < read_tips:
			p.finish(tip, ["got_it"], day)
			return tip.id
	var m := sim.current_modal()
	if m.get("type", "") == "planning" and p.finish(tip, ["planning_card_on"], day):
		return tip.id  # Start Sprint is disabled until a card is on
	if not m.is_empty():
		if not sim.resolve_modal(bot.answer_for(m)):
			sim.resolve_modal(bot.fallback_answer(m))
		if m.type == "planning":
			p.finish(tip, ["planning_resolved"], day)
		elif m.type == "event":
			p.finish(tip, ["event_choice"], day)
		return tip.get("id", "")
	var stage: String = sim.st.stage
	var acts := sim.available_actions().filter(func(a: Dictionary) -> bool: return a.enabled and a.id != "job_search")
	var id: String = acts[luck.randi() % acts.size()].id
	sim.act(id)
	if stage == "evening":
		p.finish(tip, ["evening_action"], day)
	elif stage == "block_action":
		if bool(data.balance.actions.get(id, {}).get("work", false)):
			p.note_work(day)
		p.finish(tip, ["action_any", "action:" + id], day)
	return tip.get("id", "")


func _tutorial_on(sim: Sim) -> TutorialProgress:
	var p := TutorialProgress.new(data.tutorial)
	p.restart(int(sim.st.day), false)
	return p


## The tips shown from New Game to the first turn of day three, each one once, in order.
func _tips_of_first_days(seed_value: int, read_tips: float, reload := false) -> Array:
	var f := fresh(seed_value)
	var sim: Sim = f[0]
	var p := _tutorial_on(sim)
	var luck := RandomNumberGenerator.new()
	luck.seed = seed_value
	var shown: Array = []
	while int(sim.st.day) < 2:
		if reload:  # as if the app was closed after every single tap
			var again := TutorialProgress.new(data.tutorial)
			check(again.load_json(p.to_json()), "OIN-180 seed %d: the tutorial file doesn't load" % seed_value)
			p = again
		var id := _tutorial_turn(sim, p, f[1], luck, read_tips)
		if id != "" and (shown.is_empty() or shown[-1] != id):
			shown.append(id)
	check(p.close_if_over(2) or p.status == TutorialProgress.DONE, "OIN-180 seed %d: still going on day three" % seed_value)
	check(p.due(sim).is_empty(), "OIN-180 seed %d: a tip shows on day three" % seed_value)
	return shown


## Whatever a player does on day one: the tips come in the order of the file, none comes back, and the
## ones that aren't optional always show, even without one turn of work. Closing the app changes nothing.
func test_oin180_first_days() -> void:
	var order: Array = data.tutorial.steps.map(func(s: Dictionary) -> String: return s.id)
	var always: Array = data.tutorial.steps.filter(func(s: Dictionary) -> bool: return not s.get("optional", false)).map(func(s: Dictionary) -> String: return s.id)
	check(always.size() == 8 and order.size() == 10, "OIN-180 %d tips, %d of them on every first day" % [order.size(), always.size()])
	var seen := {}
	for seed_value in 400:
		var shown := _tips_of_first_days(seed_value, 1.0)
		for id: String in shown:
			check(shown.count(id) == 1, "OIN-180 seed %d: %s shows twice: %s" % [seed_value, id, shown])
			seen[id] = true
		for id: String in always:
			check(shown.has(id), "OIN-180 seed %d: %s never shows: %s" % [seed_value, id, shown])
		# A meeting can come after the first work turn, so only that one can be out of place.
		var in_order := shown.filter(func(id: String) -> bool: return id != "hub_meeting")
		check(in_order == order.filter(func(id: String) -> bool: return in_order.has(id)), "OIN-180 seed %d: out of order: %s" % [seed_value, shown])
		if seed_value < 40:
			var again := _tips_of_first_days(seed_value, 1.0, true)
			check(again == shown, "OIN-180 seed %d: closing the app changes the tips\n    was: %s\n    now: %s" % [seed_value, shown, again])
			_tips_of_first_days(seed_value, 0.2)  # a player who ignores most tips still gets out of them
	check(seen.size() == order.size(), "OIN-180 400 first days only showed %s" % [seen.keys()])


## A card picked during the first tip ends the second one too. Starting the sprint ends all three.
func test_oin180_planning_ends_together() -> void:
	for row in [[["planning_card_on"], ["plan_hello", "plan_pick"]], [["planning_resolved"], ["plan_hello", "plan_pick", "plan_meter"]],
		[["got_it"], ["plan_hello"]]]:
		var sim: Sim = fresh()[0]
		var p := _tutorial_on(sim)
		check(p.finish(p.due(sim), row[0], 0) and p.done.keys() == row[1], "OIN-180 %s ends %s, not %s" % [row[0], p.done.keys(), row[1]])
	# A tap that isn't one of the tip's ends does nothing.
	var sim: Sim = fresh()[0]
	var p := _tutorial_on(sim)
	check(not p.finish(p.due(sim), ["event_choice"], 0) and p.done.is_empty(), "OIN-180 an event choice ended a planning tip")
	check(p.text_of(p.due(sim), sim, 0.0) == data.s("tutorial.plan_hello"), "OIN-180 the first tip says something else")
	p.finish(p.due(sim), ["planning_card_on"], 0)
	check(p.text_of(p.due(sim), sim, 100.0) == data.s("tutorial.plan_meter") % 9, "OIN-180 the meter tip says '%s'" % p.text_of(p.due(sim), sim, 100.0))
	check(p.text_of(p.due(sim), sim, 101.0) == data.s("tutorial.plan_meter_over"), "OIN-180 over 100%% the meter tip says '%s'" % p.text_of(p.due(sim), sim, 101.0))


## First work turn in the Afternoon: the Energy and Stress tip shows in the Evening, before its own tip.
func test_oin180_bars_in_the_evening() -> void:
	var f := fresh()
	var sim: Sim = f[0]
	while not sim.current_modal().is_empty():
		sim.resolve_modal(f[1].answer_for(sim.current_modal()))
	var p := _tutorial_on(sim)
	for id in ["plan_hello", "plan_pick", "plan_meter", "event_choice"]:
		p.done[id] = 0
	sim.st.block = 2
	sim.st.day_state.block_kind = "work"
	check(p.due(sim).id == "hub_work" and p.text_of(p.due(sim), sim, 0.0).contains("Tap %s to" % data.s("actions.%s.label" % sim.day_tray_order()[0])), "OIN-180 the work tip is %s" % [p.due(sim)])
	# A tap on the task card ends the work tip, but the bars wait for a turn of real work.
	check(p.finish(p.due(sim), ["anchor_tapped"], 0) and p.due(sim).is_empty(), "OIN-180 after looking at the task: %s" % [p.due(sim)])
	p.note_work(0)
	sim.act(sim.day_tray_order()[0])
	check(sim.st.stage == "evening" and p.due(sim).get("id") == "hub_bars", "OIN-180 in the %s: %s" % [sim.st.stage, p.due(sim)])
	p.finish(p.due(sim), ["got_it"], 0)
	check(p.due(sim).get("id") == "evening", "OIN-180 after the bars: %s" % [p.due(sim)])
	# The rest tip: tired or stressed, either one is enough.
	sim.st.stage = "block_action"
	for row in [[60.0, 29.0, false], [59.0, 0.0, true], [100.0, 30.0, true]]:
		sim.st.stats.energy = row[0]
		sim.st.stats.stress = row[1]
		check((p.due(sim).get("id", "") == "hub_rest") == row[2], "OIN-180 Energy %d, Stress %d: %s" % [row[0], row[1], p.due(sim)])


## A tip whose day has passed never shows, and New Game+ ends a replay that was under way.
func test_oin180_windows() -> void:
	var f := fresh()
	var sim: Sim = f[0]
	var p := _tutorial_on(sim)
	play_days(sim, f[1], 1)
	while not sim.current_modal().is_empty():
		sim.resolve_modal(f[1].answer_for(sim.current_modal()))
	check(not p.close_if_over(1) and p.due(sim).get("id") == "day_done", "OIN-180 day two without a tip so far: %s" % [p.due(sim)])
	play_days(sim, f[1], 1)
	check(p.close_if_over(2) and p.status == TutorialProgress.DONE, "OIN-180 day three: still %s" % p.status)
	p.restart(TutorialProgress.NOT_STARTED, true)
	check(not p.close_if_over(0) and not p.note_work(0), "OIN-180 a replay that hasn't begun is over")
	check(p.begin_window(20) and not p.begin_window(21) and p.window_day == 20, "OIN-180 a replay began on day %d" % p.window_day)
	check(not p.close_if_over(29) and p.close_if_over(0), "OIN-180 a replay goes on into New Game+")


## day_offset counts from the day the "after" step ended, not from the first day of the window.
func test_oin180_day_offset() -> void:
	var when := {"no_modal": true}
	var p := TutorialProgress.new({"window_days": 9, "replay_window_days": 9, "steps": [
		{"id": "first", "when": when, "ends": ["got_it"]},
		{"id": "later", "after": "first", "when": {"no_modal": true, "day_offset": 2}, "ends": ["got_it"]}]})
	var sim: Sim = fresh()[0]
	sim.st.modals = []
	p.restart(0, false)
	sim.st.day = 3
	p.finish(p.due(sim), ["got_it"], 3)
	for row in [[3, ""], [4, ""], [5, "later"], [6, "later"]]:
		sim.st.day = row[0]
		check(p.due(sim).get("id", "") == row[1], "OIN-180 first ended on day 3, on day %d the tip is '%s'" % [row[0], p.due(sim).get("id", "")])


## A replay waits for a Sprint Planning, counts its ten days from there, and ends the morning after.
func test_oin180_replay() -> void:
	var f := fresh(31)
	var sim: Sim = f[0]
	var luck := RandomNumberGenerator.new()
	play_days(sim, f[1], 11)  # just after a planning, so the next one is as far away as it gets
	var p := TutorialProgress.new(data.tutorial)
	p.restart(TutorialProgress.NOT_STARTED, true)
	var shown := {}
	while p.status == TutorialProgress.ACTIVE and int(sim.st.day) < 40:
		var day := int(sim.st.day)
		var id := _tutorial_turn(sim, p, f[1], luck)
		if id != "" and not shown.has(id):
			shown[id] = day
	check(shown.get("plan_hello") == 20 and shown.get("evening") == 20 and shown.get("day_done") == 21, "OIN-180 a replay from day 11 shows %s" % [shown])
	check(p.status == TutorialProgress.DONE, "OIN-180 a replay is still %s after its last tip" % p.status)


## A missing, damaged or newer tutorial.json means no tips, never an error. Reading a tip changes nothing.
func test_oin180_file() -> void:
	var p := TutorialProgress.new(data.tutorial)
	var sim: Sim = fresh()[0]
	check(p.status == TutorialProgress.OFF and p.due(sim).is_empty(), "OIN-180 tips without a file")
	p.restart(0, false)
	p.finish(p.due(sim), ["got_it"], 0)
	var good := p.to_json()
	var bad := ["", "{", "[]", "5", "null", good.left(good.length() / 2), good.replace("active", "maybe"), good.replace("\"version\":1", "\"version\":2")]
	for key in ["version", "status", "done", "window_day", "replay", "worked"]:
		for value: Variant in [null, [], "x"]:
			var d: Dictionary = JSON.parse_string(good)
			d[key] = value
			bad.append(JSON.stringify(d))
	bad.append(good.replace("\"plan_hello\":0", "\"plan_hello\":\"x\""))
	for text: String in bad:
		check(not p.load_json(text) and p.status == TutorialProgress.OFF and p.due(sim).is_empty(), "OIN-180 this file gives tips: %s" % text)
	check(p.load_json(good) and p.to_json() == good and p.due(sim).id == "plan_pick", "OIN-180 a good file doesn't load back: %s" % p.to_json())
	var before := Sim.save_json(sim.to_save())
	p.text_of(p.due(sim), sim, 0.0)
	check(Sim.save_json(sim.to_save()) == before, "OIN-180 asking for a tip changed the game")
	p.skip()
	check(p.due(sim).is_empty() and p.load_json(p.to_json()) and p.status == TutorialProgress.SKIPPED, "OIN-180 tips after Skip")


## OIN-168: data.gd's s() shows the key itself when a string is missing, so every key the scripts
## ask for must be in strings/en.json. A key that is only the start of one ("avatar." + key) must
## be a group there.
func test_oin168_string_keys_exist() -> void:
	var literal := RegEx.create_from_string("\"([^\"]*)\"")
	var found := 0
	for path in _script_files():
		var code := FileAccess.get_file_as_string(path)
		for call_name in [".s(", "UIKit.count("]:
			var at := code.find(call_name)
			while at >= 0:
				var is_first := true
				for m in literal.search_all(_call_arguments(code, at + call_name.length() - 1)):
					var key := m.get_string(1)
					if not key.contains("."):
						continue
					found += 1
					var is_group := key.ends_with(".") or key.contains("%")
					var want: Variant = _string_at(key.get_slice("%", 0).trim_suffix("."))
					check(want is Dictionary if is_group else want is String,
						"%s asks for '%s', which isn't in strings/en.json" % [path, key])
					if call_name == "UIKit.count(" and is_first:
						check(_string_at(key + "_plural") is String, "%s: '%s' has no _plural" % [path, key])
					is_first = false
				at = code.find(call_name, at + 1)
	check(found > 200, "only %d string keys found in scripts/, the search is broken" % found)


## OIN-168: a line whose %d and %s don't match the values the script gives it shows up raw in the
## game ("Day %d of %d"). Checks how many there are, and the kind and order where the script makes
## the kind plain: int() and roundi() for %d, float() for %.1f, Data.money() and String() for %s.
func test_oin168_placeholders() -> void:
	var literal := RegEx.create_from_string("^\\s*\"([^\"]*)\"")
	var either := RegEx.create_from_string("^\\s*\"([^\"]*)\" if .* else \"([^\"]*)\"$")
	var slot := RegEx.create_from_string("%(?:%|[+.\\d]*([dfs]))")
	var lines := 0
	for path in _script_files():
		var code := FileAccess.get_file_as_string(path)
		for call_name in [".s(", "UIKit.count("]:
			var at := code.find(call_name)
			while at >= 0:
				var inside := _call_arguments(code, at + call_name.length() - 1)
				var after := code.substr(at + call_name.length() + inside.length() + 1, 400)
				at = code.find(call_name, at + 1)
				var keys: Array = []
				var values: Array = []
				if call_name == ".s(":
					var m := either.search(inside)
					if m == null:
						m = literal.search(inside)
					if m == null or inside.begins_with("\"") and inside.contains("\" + "):
						continue  # the key is built in code, see the next test
					for i in range(1, m.get_group_count() + 1):
						keys.append(m.get_string(i))
					values = _format_values(after)
				else:
					var args := _split_arguments(inside)
					keys = [args[0].trim_prefix("\"").trim_suffix("\"")]
					keys.append(keys[0] + "_plural")
					values = _split_arguments(args[2].trim_prefix("[").trim_suffix("]")) if args.size() > 2 else ["int(n)"]
				for key: String in keys:
					var text: Variant = _string_at(key)
					if not text is String:
						continue  # reported by test_oin168_string_keys_exist
					var kinds: Array = []
					for m in slot.search_all(text):
						if m.get_string(1) != "":
							kinds.append(m.get_string(1))
					if values.is_empty() and (kinds.is_empty() or after.begins_with(")") or after.begins_with(",") or after.begins_with(" if ")):
						continue  # no values here, or they are added outside a bracket
					lines += 1
					check(kinds.size() == values.size(), "%s: '%s' has %d placeholders for %d values: %s" % [path, key, kinds.size(), values.size(), text])
					for i in mini(kinds.size(), values.size()):
						var want := _value_kind(values[i])
						check(want == "" or want == kinds[i], "%s: placeholder %d of '%s' is %%%s, but the script gives it %s" % [path, i + 1, key, kinds[i], values[i]])
	check(lines > 70, "only %d formatted lines found in scripts/, the search is broken" % lines)


## The values after a string: `% [a, b]`, `% a` or nothing.
func _format_values(after: String) -> Array:
	if not after.begins_with(" % "):
		return []
	after = after.substr(3)
	if after.begins_with("["):
		return _split_arguments(_call_arguments(after.replace("[", "(").replace("]", ")"), 0))
	return [after.get_slice("\n", 0)]


## Splits at the commas that aren't inside brackets or quotes.
func _split_arguments(text: String) -> Array:
	var out: Array = []
	var depth := 0
	var quoted := false
	var start := 0
	for i in text.length():
		if text[i] == "\"":
			quoted = not quoted
		elif quoted:
			continue
		elif text[i] in "([{":
			depth += 1
		elif text[i] in ")]}":
			depth -= 1
		elif text[i] == "," and depth == 0:
			out.append(text.substr(start, i - start).strip_edges())
			start = i + 1
	out.append(text.substr(start).strip_edges())
	return out


func _value_kind(value: String) -> String:
	for start in ["int(", "roundi(", "maxi("]:
		if value.begins_with(start):
			return "d"
	if value.begins_with("float("):
		return "f"
	for start in ["Data.money(", "D.money(", "Data.s(", "D.s(", "D().s(", "String(", "UIKit.signed("]:
		if value.begins_with(start):
			return "s"
	return ""


## OIN-168: keys with a part that comes from the game, such as "deltas." + stat. A missing one would
## show the key itself, so every name the game can put there is listed here.
func test_oin168_keys_built_in_code() -> void:
	var task_types: Array = data.tasks.keys()
	for group in [["deltas", ["energy", "stress", "rep", "clout", "debt", "xp"]], ["hints.labels", EventEngine.HINT_EFFECTS],
		["avatar", ["skin", "hair", "shirt"]], ["settings", ["auto_dismiss_standup", "reduce_motion", "music", "sfx"]],
		["skill_picker.title", ["learn", "study"]], ["away", ["burnout", "extended", "other"] + EventEngine.SKIP_KINDS],
		["planning.verdict", ["add_more", "light", "just_right", "stretch", "too_much", "over_limit"]],
		["skills", Sim.SKILLS], ["skills_short", Sim.SKILLS], ["task_types", task_types],
		["promo.checklist", ["oncall", "staff"]], ["next_step.done", ["skill", "rep", "ratings", "oncall", "staff", "quarters"]],
		["next_step.how", ["skill", "rep", "ratings", "rating_checkin", "oncall", "staff_now", "staff_plan", "quarters"]]]:
		for name: String in group[1]:
			check(_string_at(group[0] + "." + name) is String, "strings/en.json has no %s.%s" % [group[0], name])
	for part in ["skin", "hair", "shirt"]:
		check(str(_string_at("avatar." + part)).count("%d") == 2, "avatar.%s needs two %%d, for 1/4" % part)


## OIN-168: player-facing text lives in data, so nothing that draws text or makes a card or a
## toast gets it as a literal. The debug and dev tools are for us, not players.
func test_oin168_no_text_in_code() -> void:
	var draws := RegEx.create_from_string("(?:\\b(?:_title|_line|_text|_button|_continue|_stamp|_bar_row|_toast|UIKit\\.label|UIKit\\.button|UIKit\\.rich)\\(|\\.text \\+?= |\\.placeholder_text = |\"(?:title|text|tip|note|label|reason)\": )\\(?\"([^\"]*)\"")
	var words := RegEx.create_from_string("[A-Za-z]{2}|^[A-Z]")
	check(draws.search("_line(\"Done for today\")") != null, "the search for text in code is broken")
	for path in _script_files():
		if path.get_file() in ["debug_menu.gd", "dev_shots.gd", "fps_overlay.gd"]:
			continue
		for m in draws.search_all(FileAccess.get_file_as_string(path)):
			check(words.search(m.get_string(1)) == null, "%s has the text '%s', move it to strings/en.json" % [path, m.get_string(1)])


## OIN-168: one word for one thing. These words were replaced and must not come back. A text
## that has to keep one for a while goes in `on_hold` (empty since OIN-178 renamed the performance
## plan). The short skill names stay in the Profile bars, where width forces them.
func test_oin168_old_words_are_gone() -> void:
	var old := RegEx.create_from_string("\\b(pts?|[Cc]ommit(ted)?|Collab|PIP|[Bb]locks?|backlog|Refactor|Cod|Dbg|Arc|Com|Ldr)\\b")
	var on_hold := []
	var texts := {}
	_collect_texts(data.strings, "", texts)
	check(texts.size() > 250, "only %d texts found in strings/en.json" % texts.size())
	for key in on_hold:
		check(texts.has(key), "on_hold lists '%s', which isn't in strings/en.json" % key)
	for key: String in texts:
		if key != "_doc" and not key.begins_with("skills_short.") and not on_hold.has(key):
			var found := old.search(texts[key])
			check(found == null, "strings/en.json %s uses the old word '%s': %s" % [key, found.get_string() if found != null else "", texts[key]])


func _collect_texts(v: Variant, path: String, out: Dictionary) -> void:
	if v is Dictionary:
		for k: String in v:
			_collect_texts(v[k], k if path == "" else path + "." + k, out)
	elif v is Array:
		for i in v.size():
			_collect_texts(v[i], "%s.%d" % [path, i], out)
	else:
		out[path] = str(v)


func _script_files() -> Array:
	var out: Array = []
	for dir in ["res://scripts/core/", "res://scripts/ui/", "res://scripts/bot/"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				out.append(dir + f)
	return out


## The text between a call's brackets. `open` is the index of the opening one.
func _call_arguments(code: String, open: int) -> String:
	var depth := 0
	for i in range(open, code.length()):
		if code[i] == "(":
			depth += 1
		elif code[i] == ")":
			depth -= 1
			if depth == 0:
				return code.substr(open + 1, i - open - 1)
	return ""


func _string_at(path: String) -> Variant:
	var cur: Variant = data.strings
	for part in path.split("."):
		if not (cur is Dictionary and cur.has(part)):
			return null
		cur = cur[part]
	return cur


## OIN-178: a mid-sprint career with its cards cleared, for the plan tests.
func _pip_sim(seed_value: int) -> Sim:
	var p := fresh(seed_value)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	bot.play_until_day(12)
	sim.st.modals.clear()
	return sim


func _review(sim: Sim, rating: String) -> Dictionary:
	var r := sim.career_model.perf_review_breakdown()
	r.rating = rating
	return r


func _titles(sim: Sim) -> Array:
	return sim.st.modals.map(func(m): return String(m.get("title", "")))


## OIN-178: a plan starts on the second Needs Improvement in a row, not on low Reputation alone.
## The first gets a warning card with a reason and a tip; a better rating resets the run.
func test_oin178_pip_start() -> void:
	var sim := _pip_sim(1781)
	var cm := sim.career_model
	sim.st.job.rep = 0.0
	check(not cm._after_rating(_review(sim, "ni")), "first low review started a plan (or skipped promotion)")
	check(not bool(sim.st.job.pip.active), "a plan started on one low review with Reputation 0")
	check(int(sim.st.job.low_streak) == 1, "low_streak is %d after one low review" % int(sim.st.job.low_streak))
	check(_titles(sim) == [sim.D.s("career.low_title")], "first low review cards: %s" % str(_titles(sim)))
	var m: Dictionary = sim.st.modals[0] if not sim.st.modals.is_empty() else {}
	check(String(m.get("tip_label", "")) == sim.D.s("career.low_tip_label") and String(m.get("tip", "")) != "", "low review card has no tip")
	check(String(m.get("text", "")).length() <= 200, "low review card text is over 200 characters")
	sim.st.modals.clear()
	check(cm._after_rating(_review(sim, "ni")), "second low review did not start a plan")
	check(bool(sim.st.job.pip.active) and int(sim.st.job.pip.extensions) == 0, "plan state after start: %s" % str(sim.st.job.pip))
	check(_titles(sim) == [sim.D.s("career.pip_title"), sim.D.s("career.pip_goals_title")], "plan start cards: %s" % str(_titles(sim)))
	var goal := int(ceil(float(sim.D.b("pip.deliver_ratio")) * sim.sprint_model.capacity() - 0.001))
	check(sim.st.modals.size() == 2 and String(sim.st.modals[1].text).begins_with("1. Finish %d points." % goal), "plan goals card doesn't show %d points" % goal)
	var help_key := "career.pip_help" if sim.meetings_per_week() > int(sim.D.b("meetings.min_per_week")) else "career.pip_help_no_meeting"
	check(sim.st.modals.size() == 2 and String(sim.st.modals[1].tip) == sim.D.s(help_key), "plan goals card has the wrong help text")
	var at_min: bool = sim.career_model.pip_help_removes_meeting()
	sim.st.meeting_mods.append({"value": -20, "until_day": -1})
	check(not sim.career_model.pip_help_removes_meeting(), "help at the weekly minimum still takes a meeting off")
	sim.st.meeting_mods.pop_back()
	check(sim.career_model.pip_help_removes_meeting() == at_min, "meeting mod not undone")
	# A third low review while the plan runs: no new plan, no cards.
	sim.st.modals.clear()
	check(cm._after_rating(_review(sim, "ni")) and sim.st.modals.is_empty(), "a low review during a plan showed cards")
	# A better rating while a plan runs: the run resets, but no promotion check (returns true).
	check(cm._after_rating(_review(sim, "exceeds")) and int(sim.st.job.low_streak) == 0, "a rating during a plan went on to the promotion check")
	sim.st.job.pip = {"active": false, "extensions": 0}
	sim.st.job.low_streak = 1
	check(not cm._after_rating(_review(sim, "meets")) and int(sim.st.job.low_streak) == 0, "a Meets rating did not reset low_streak")
	# The biggest weighted gap picks the reason; ties go to the first part.
	var w := {"d": 0.5, "q": 0.2, "c": 0.15, "g": 0.15}
	check(CareerModel.biggest_gap({"weights": w, "delivery": 40.0, "quality": 90.0, "collab": 60.0, "growth": 60.0}) == "delivery", "gap: delivery")
	check(CareerModel.biggest_gap({"weights": w, "delivery": 100.0, "quality": 20.0, "quality_raw": 50.0, "collab": 100.0, "growth": 100.0}) == "quality", "gap: quality")
	check(CareerModel.biggest_gap({"weights": w, "delivery": 100.0, "quality": 100.0, "collab": 0.0, "growth": 0.0}) == "collab", "gap: tie goes to collab")
	# A leave check-in leaves the run as it is.
	sim.st.job.low_streak = 1
	sim.st.job.pip = {"active": false, "extensions": 0}
	sim.st.quarter_counters.leave_days = int(sim.D.b("leave.checkin_away_days"))
	sim.st.job.sprints_this_quarter_here = 3
	cm._quarter_end()
	check(int(sim.st.job.low_streak) == 1, "a leave check-in changed low_streak to %d" % int(sim.st.job.low_streak))


## OIN-178: set up the plan sprint's results and run the verdict.
func _pip_verdict(sim: Sim, delivered: float, bugs: int, away: int, away_today := false, extensions := 0) -> void:
	if not sim.employed():
		return
	sim.st.modals.clear()
	sim.st.job.pip = {"active": true, "extensions": extensions}
	sim.st.sprint.active = true
	sim.st.sprint.pip_sprint = true
	sim.st.sprint.capacity = 13.0
	sim.st.sprint.away_days = away
	sim.st.sprint.delivered = delivered
	sim.st.sprint.pip_escapes_start = int(sim.st.quarter_counters.escaped_bugs) - bugs
	sim.st.day_state.away_counted = away_today
	sim.career_model._pip_review()


func test_oin178_pip_review() -> void:
	var D = data
	var ratio := float(D.b("pip.deliver_ratio"))
	var goal := int(ceil(ratio * 13.0 - 0.001))
	var sim := _pip_sim(1782)
	check(sim.career_model._pip_goal_of(13.0 * 8.0 / 10.0, ratio) == int(ceil(ratio * 10.4 - 0.001)), "two days away don't lower the goal")
	# Pass: both goals. Rep + pass_rep, low_streak back to 0.
	sim.st.job.low_streak = 2
	var rep := sim.rep()
	_pip_verdict(sim, goal, 1, 0)
	check(not bool(sim.st.job.pip.active) and int(sim.st.job.low_streak) == 0, "pass did not close the plan")
	check(absf(sim.rep() - minf(100.0, rep + float(D.b("pip.pass_rep")))) < 0.01, "pass did not add Reputation")
	check(_titles(sim) == [D.s("career.pip_pass_title")], "pass cards: %s" % str(_titles(sim)))
	# Extend: one goal missed with half the points done. Once only.
	_pip_verdict(sim, ceil(goal * 0.5), 0, 0)
	check(bool(sim.st.job.pip.active) and int(sim.st.job.pip.extensions) == 1 and sim.employed(), "half the points did not extend the plan")
	check(_titles(sim) == [D.s("career.pip_ext_title")], "extend cards: %s" % str(_titles(sim)))
	check(String(sim.st.modals[0].text).contains(D.s("career.pip_miss_points") % [int(ceil(goal * 0.5)), goal]), "extend card doesn't name the missed goal")
	_pip_verdict(sim, goal, 2, 0)
	check(bool(sim.st.job.pip.active) and int(sim.st.job.pip.extensions) == 1, "too many bugs with the points done did not extend")
	# Pause: away pause_away_days or more. No verdict, the extension isn't used.
	_pip_verdict(sim, 0.0, 5, int(D.b("pip.pause_away_days")))
	check(sim.employed() and bool(sim.st.job.pip.active) and int(sim.st.job.pip.extensions) == 0, "pause ended the plan or used the extension")
	check(_titles(sim) == [D.s("career.pip_pause_title")], "pause cards: %s" % str(_titles(sim)))
	# On leave today, away fewer days: paused unless passed.
	_pip_verdict(sim, 0.0, 0, 2, true)
	check(sim.employed() and bool(sim.st.job.pip.active) and _titles(sim) == [D.s("career.pip_pause_title")], "let go while on leave")
	_pip_verdict(sim, goal, 0, 2, true)
	check(not bool(sim.st.job.pip.active) and _titles(sim) == [D.s("career.pip_pass_title")], "on leave and passed: not passed")
	# The goal falls with days away: 2 of 10 days away lowers it.
	var low_goal := int(ceil(ratio * 13.0 * 0.8 - 0.001))
	_pip_verdict(sim, low_goal, 0, 2)
	check(_titles(sim) == [D.s("career.pip_pass_title")], "the lowered goal (%d) did not pass" % low_goal)
	# Let go: less than half the points.
	_pip_verdict(sim, floor(goal * 0.5) - 1.0, 0, 0)
	check(not sim.employed() and _titles(sim) == [D.s("career.let_go_title")], "under half the points was not Let go")
	var lg: Dictionary = sim.st.modals[0] if not sim.st.modals.is_empty() else {}
	check(String(lg.get("text", "")).contains(D.s("career.pip_miss_points") % [int(floor(goal * 0.5)) - 1, goal]), "Let go card doesn't name the missed goal")
	check(String(lg.get("tip_label", "")) == D.s("career.jobloss_label"), "Let go card has no What's next tip")
	# Let go: both goals missed, and any miss in the extra sprint.
	for c in [[0.0, 3, 0], [goal - 1.0, 0, 1]]:
		sim = _pip_sim(1783)
		_pip_verdict(sim, float(c[0]), int(c[1]), 0, false, int(c[2]))
		check(not sim.employed(), "still employed after %s" % str(c))
	sim = _pip_sim(1784)
	_pip_verdict(sim, 0.0, 2, 0)
	check(String(sim.st.modals[0].text).contains(D.s("career.pip_miss_join")), "both misses not joined on the Let go card")


## OIN-178: Marisol takes a meeting off each plan sprint week; the banner shows the goal.
func test_oin178_pip_help_and_banner() -> void:
	var sim := _pip_sim(1785)
	var D = data
	var base := sim.meetings_per_week()
	sim.st.job.pip = {"active": true, "extensions": 0}
	check(sim.pip_banner() == D.s("hub.banner_pip_next"), "banner before the plan sprint: '%s'" % sim.pip_banner())
	sim.st.job.meeting_slots = ["%d:0" % int(sim.st.day)]
	for i in base - 1:
		sim.st.job.meeting_slots.append("%d:%d" % [int(sim.st.day) + 1 + i / 3, i % 3])
	sim.sprint_model._sprint_start()
	var want := maxi(base + int(D.b("pip.help_meetings_delta")), int(D.b("meetings.min_per_week")))
	check(sim.meetings_per_week() == want, "plan sprint meetings a week: %d, want %d" % [sim.meetings_per_week(), want])
	check(sim.st.job.meeting_slots.size() <= want, "this week's meetings weren't cut: %d" % sim.st.job.meeting_slots.size())
	sim.st.sprint.delivered = 2.5
	var goal: int = sim.career_model.pip_goal()
	check(sim.pip_banner() == D.s("hub.banner_pip_now") % [2, goal], "plan sprint banner: '%s'" % sim.pip_banner())
	check(sim.pip_banner().length() <= 40, "plan banner over 40 characters")
	sim.st.job.pip.extensions = 1
	check(sim.pip_banner() == D.s("hub.banner_pip_ext") % [2, goal], "extra sprint banner: '%s'" % sim.pip_banner())
	sim.st.sprint.away_days = int(D.b("pip.pause_away_days"))
	check(sim.pip_banner() == D.s("hub.banner_pip_paused"), "paused banner: '%s'" % sim.pip_banner())
	check_roundtrip(sim, "plan sprint")


## OIN-178: v2 -> v3 turns an old plan into the new one, and low_streak counts the Needs
## Improvement ratings at the end of the history.
func test_oin178_migrate_pip() -> void:
	var sim := _pip_sim(1786)
	var d: Dictionary = sim.to_save()
	d.version = 2
	d.job.erase("low_streak")
	d.job.pip = {"active": true, "goals": ["Deliver 100% of capacity", "50% of points are features", "At most 1 escaped bug"]}
	d.job.rating_history = ["ni", "meets", "ni", "ni"]
	var sim2 := Sim.new(data)
	check(sim2.load_save(JSON.parse_string(Sim.save_json(d))), "v2 save with a plan did not load")
	check(int(sim2.st.job.low_streak) == 2, "low_streak from history: %d" % int(sim2.st.job.low_streak))
	check(bool(sim2.st.job.pip.active) and int(sim2.st.job.pip.extensions) == 0 and not sim2.st.job.pip.has("goals"), "old plan: %s" % str(sim2.st.job.pip))
	d.job.rating_history = ["ni", "exceeds"]
	d.job.erase("low_streak")
	check(sim2.load_save(JSON.parse_string(Sim.save_json(d))) and int(sim2.st.job.low_streak) == 0, "low_streak after a better rating")
	# Two in a row with no plan running: the old rules started one, so it was passed. Start again.
	d.job.rating_history = ["meets", "ni", "ni"]
	d.job.pip = {"active": false, "goals": []}
	check(sim2.load_save(JSON.parse_string(Sim.save_json(d))) and int(sim2.st.job.low_streak) == 0, "a passed old plan still counts as two low reviews")
	d.job.rating_history = ["meets", "ni"]
	check(sim2.load_save(JSON.parse_string(Sim.save_json(d))) and int(sim2.st.job.low_streak) == 1, "one trailing low review not kept")
	# A plan sprint with an old burnout running: the goal falls with every day away.
	var sim3 := _pip_sim(1787)
	var b: Dictionary = sim3.to_save()
	b.version = 2
	b.job.erase("low_streak")
	b.job.pip = {"active": true, "goals": []}
	b.sprint.active = true
	b.sprint.pip_sprint = true
	b.sprint.capacity = 9.1
	b.sprint.away_days = 0
	b.day = (int(b.day) / Sim.SPRINT_DAYS) * Sim.SPRINT_DAYS + 3
	b.stage = "day_start"
	b.day_state.skipped = false
	b.employment.skip_kind = "burnout"
	b.employment.skip_total = 4
	b.employment.skip_days_left = 3
	var s3 := Sim.new(data)
	check(s3.load_save(JSON.parse_string(Sim.save_json(b))), "v2 plan sprint with a burnout did not load")
	for i in 3:
		s3.st.day_state.away_counted = false
		s3.career_model._count_away_today("burnout")
	var want_goal := int(ceil(float(data.b("pip.deliver_ratio")) * 9.1 * 0.7 - 0.001))
	check(s3.pip_goal() == want_goal, "old plan with a burnout: goal %d, want %d" % [s3.pip_goal(), want_goal])


## OIN-178 (#59 review): a burnout on the last turn of sprint day 10 pauses the plan through a
## real day end; cards name next sprint's number; half bugs count evenly.
func test_oin178_pip_review_fixes() -> void:
	var p := fresh(1788)
	var sim: Sim = p[0]
	var bot: BalancedBot = p[1]
	bot.play_until_day(19)
	check(sim.sprint_day() == 10 and sim.employed(), "not on sprint day 10 (day %d)" % int(sim.st.day))
	sim.st.modals.clear()
	sim.st.job.pip = {"active": true, "extensions": 0}
	sim.st.sprint.pip_sprint = true
	sim.st.sprint.pip_escapes_start = sim.st.quarter_counters.escaped_bugs
	sim.st.sprint.capacity = 10.0
	sim.st.sprint.delivered = 3.0
	sim.st.sprint.away_days = 0
	sim.st.employment.skip_days_left = 0
	sim.st.day_state = sim._empty_day_state()
	sim.st.block = 2
	sim.st.stage = "block_end"
	sim.st.stats.stress = 100.0
	sim._end_of_block_checks()
	check(sim.st.employment.skip_kind == "burnout" and not bool(sim.st.day_state.away_counted), "no last-turn burnout")
	var seen: Array = []
	var d0 := int(sim.st.day)
	var guard := 0
	while int(sim.st.day) == d0 and guard < 200:
		guard += 1
		var m := sim.current_modal()
		if not m.is_empty() and not seen.has(String(m.get("title", m.type))):
			seen.append(String(m.get("title", m.type)))
		if not bot.step():
			break
	check(sim.employed(), "let go the evening a burnout started: %s" % str(seen))
	check(seen.has(data.s("career.pip_pause_title")) and not seen.has(data.s("career.let_go_title")), "no pause card: %s" % str(seen))
	check(bool(sim.st.job.pip.active) and int(sim.st.job.pip.extensions) == 0, "the pause ended the plan or used the extension")
	# Cards about the next sprint use that sprint's ramp, not this one's.
	var q := _pip_sim(1789)
	q.st.job.sprints_at_employer = int(data.b("ramp.sprints"))
	var full := q.sprint_model.expected_points()
	check(absf(q.sprint_model.next_capacity() - full) < 0.001 and q.sprint_model.capacity() < full, "next sprint's estimate still has the ramp")
	check(q.career_model.low_tip("delivery") == data.s("career.low_tip.delivery") % roundi(full), "low review tip: %s" % q.career_model.low_tip("delivery"))
	# Half bugs: the same 1.5 bugs count as 1 wherever the sprint started.
	for start in [0.0, 0.5]:
		q.st.sprint.pip_escapes_start = start
		q.st.quarter_counters.escaped_bugs = start + 1.5
		check(q.career_model.pip_escapes() == 1, "1.5 bugs from %.1f counted as %d" % [start, q.career_model.pip_escapes()])


# =====================================================================================
# OIN-253: the career behind one boundary (ARCHITECTURE.md §11)
# =====================================================================================
## Shared code asks the path, never "is the player employed?". employed() is for career code: sim.gd
## keeps it only in its definition and the debug hooks. And only scripts/core/ talks to the path.
func test_oin253_no_new_employment_checks() -> void:
	var call := RegEx.create_from_string("(?<![A-Za-z_])employed\\(\\)")  # not unemployed()
	for f in ["scripts/core/sim.gd", "scripts/core/week_cycle.gd", "scripts/core/time_off.gd", "scripts/core/event_engine.gd",
			"scripts/core/action_tray.gd", "scripts/ui/office_view.gd"]:
		var fn := ""
		var found: Array = []
		var lines := FileAccess.get_file_as_string("res://" + f).split("\n")
		for i in lines.size():
			var line := lines[i]
			if line.begins_with("func ") or line.begins_with("static func "):
				fn = line.trim_prefix("static ").trim_prefix("func ").get_slice("(", 0)
			if call.search(line) == null:
				continue
			if f == "scripts/core/sim.gd" and (fn == "employed" or fn.begins_with("debug_")):
				continue
			found.append("%s:%d" % [f, i + 1])
		check(found.is_empty(), "OIN-253: employed() in shared code, ask the path instead (ARCHITECTURE.md §11): %s" % ", ".join(found))
	var re := RegEx.create_from_string("sim\\s*\\.\\s*path\\b")
	var files := _script_files()
	for dir in ["res://tools/", "res://tools/tests/", "res://tools/dev/"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd") and dir + f != "res://tools/run_tests.gd":
				files.append(dir + f)
	for f: String in files:
		if f.begins_with("res://scripts/core/"):
			continue
		check(re.search(FileAccess.get_file_as_string(f)) == null, "OIN-253: %s uses sim.path; only scripts/core/ may, screens use Sim's forwarders" % f)


## A path that does nothing still plays: from the middle of a career, a plain PathModel plays 130 days
## without getting stuck, and leaves the career's state alone.
func test_oin253_empty_path() -> void:
	var a: Array = fresh(253)
	var sim: Sim = a[0]
	var bot: BalancedBot = a[1]
	check(play_days(sim, bot, 60), "OIN-253 empty path: the career got stuck before the switch")
	var guard := 0
	while (not sim.current_modal().is_empty() or String(sim.st.stage) != "block_action") and guard < 1000:
		guard += 1
		bot.step()
	sim.path = PathModel.new(sim)
	# Changing path clears the career's chained cards (ARCHITECTURE.md §11.4).
	sim.st.event_state.chains = []
	var before := {}
	for k in ["job", "career", "sprint", "job_market"]:
		before[k] = JSON.stringify(Sim.normalize(sim.st[k]), "", true)
	var day0 := int(sim.st.day)
	var rb := BalancedBot.new(sim, "random", 253)
	var ok := rb.play_until_day(day0 + 130) >= 0
	check(ok and int(sim.st.day) >= day0 + 130, "OIN-253 empty path: stuck at day %d stage %s" % [int(sim.st.day), sim.st.stage])
	for k in before:
		check(JSON.stringify(Sim.normalize(sim.st[k]), "", true) == before[k], "OIN-253 empty path: st.%s changed" % k)
	check(sim.at_home() and sim.calendar_note() == "" and sim.next_promotion_step().text == "", "OIN-253 empty path: screen defaults wrong")
	check(sim.available_actions().size() >= 1, "OIN-253 empty path: empty tray")

