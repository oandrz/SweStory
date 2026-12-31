## The week (GDD 1.1, 2.3, 3.6): week start, meetings, on-call, the weekend and weekly expenses.
## Moved out of sim.gd (OIN-53). Sim calls in from its day pipeline and forwards its public API here.
class_name WeekCycle
extends SimModel


func _week_start() -> void:
	st.day_state.hangout_this_week = false
	st.day_state.meeting_also_code = 0.0
	st.weekend.blog_done = false
	if sim.employed():
		st.job.weeks_at_employer = int(st.job.weeks_at_employer) + 1
		sim.add_debt(float(sim.employer().get("passive_debt_week", 0)))
		st.job.oncall_this_week = _oncall_for_week(sim.week_abs())
		st.job.oncall_incidents_week = 0
		_place_meetings()
	else:
		st.employment.unemployed_weeks = int(st.employment.unemployed_weeks) + 1
		sim._refresh_postings()


func _oncall_for_week(w: int) -> bool:
	if not sim.employed() or sim.level() < int(D.b("oncall.unlock_level")):
		return false
	if int(st.job.get("extra_oncall_week", -1)) == w:
		return true
	var weeks := int(st.job.weeks_at_employer) + (w - sim.week_abs())
	var off := int(st.job.oncall_offset)
	var n := int(sim.employer().get("oncall_every", 4))
	return weeks >= off and (weeks - off) % n == 0


func on_call() -> bool:
	return sim.employed() and bool(st.job.get("oncall_this_week", false))


func meetings_per_week() -> int:
	var n := int(D.level_info(sim.level()).meetings) + int(sim.employer().get("meetings_mod", 0))
	n = maxi(n, int(D.b("meetings.min_per_week")))
	for m in st.meeting_mods:
		n += int(m.value)
	return maxi(n, int(D.b("meetings.min_per_week")))


func _place_meetings() -> void:
	var count := meetings_per_week()
	var slots: Array = []
	var per_day := {}
	var base := int(st.day)
	var guard := 0
	while slots.size() < count and guard < 200:
		guard += 1
		var d := base + rng.randi_range(0, 4)
		var b := rng.randi_range(0, 2)
		var key := "%d:%d" % [d, b]
		if slots.has(key) or int(per_day.get(d, 0)) >= int(D.b("meetings.max_per_day")):
			continue
		slots.append(key)
		per_day[d] = int(per_day.get(d, 0)) + 1
	st.job.meeting_slots = slots


func meetings_on_day(d: int) -> int:
	var n := 0
	for k in st.job.get("meeting_slots", []):
		if int(String(k).get_slice(":", 0)) == d:
			n += 1
	return n


# ---- weekend (GDD 1.1, 2.3) -----------------------------------------------------------
func _weekend_start() -> void:
	var blocks := int(D.b("time.weekend_blocks")) - int(st.weekend.consumed_next)
	st.weekend.consumed_next = 0
	st.weekend.blocks = maxi(blocks, 0)
	st.weekend.block = 0
	st.weekend.treat_used = false
	if on_call():
		_oncall_roll()
	# OIN-27 5c: the week summary is settled here and shown as the header of one Weekend screen.
	var w := _settle_week()
	sim.push_modal({"type": "weekend", "blocks": int(st.weekend.blocks), "expenses": w.expenses, "oncall_note": w.oncall_note})
	st.stage = "weekend_action"


func _weekend_end() -> void:
	if not bool(st.weekend.settled):
		# A pre-OIN-27 save made mid-weekend (migrated by _migrate_1_to_2): settle the week now.
		var w := _settle_week()
		sim.push_modal({"type": "week_summary", "expenses": w.expenses, "oncall_note": w.oncall_note})
	st.weekend.settled = false
	if (not sim.employed() and int(st.employment.overdraft_weeks) >= int(D.b("fresh_start.overdraft_weeks"))) \
			or sim.money() < float(D.b("fresh_start.money_floor")):
		sim.career_model._fresh_start()
	st.day = int(st.day) + 1
	st.stage = "day_start"


## Weekly expenses, the on-call week result and the overdraft counter (GDD 2.3, 3.6, 3.9).
func _settle_week() -> Dictionary:
	st.weekend.settled = true
	# Weekly expenses (GDD 2.3 lifestyle creep).
	var exp := weekly_expenses()
	sim.add_money(-exp)
	sim.add_stress(sim.item_effect("weekly_stress", 0.0))
	var oncall_note := ""
	if on_call():
		st.career.oncall_weeks = int(st.career.oncall_weeks) + 1
		if int(st.job.oncall_incidents_week) == 0:
			sim.add_rep(float(D.b("oncall.quiet_week_rep")))
			sim.add_stress(float(D.b("oncall.quiet_week_stress")))
			oncall_note = "Quiet on-call week: Rep +2, Stress -5"
	# Overdraft and Fresh Start (GDD 3.9).
	if sim.overdrawn() and not sim.employed():
		st.employment.overdraft_weeks = int(st.employment.overdraft_weeks) + 1
	elif not sim.overdrawn():
		st.employment.overdraft_weeks = 0
	return {"expenses": exp, "oncall_note": oncall_note}


## Weekly living costs (GDD 2.3 lifestyle creep), from balance.expenses.
func weekly_expenses() -> float:
	var salary := float(st.job.get("salary", st.career.get("last_salary", 80000)))
	return float(D.b("expenses.base")) + float(D.b("expenses.salary_pct")) * salary


func _add_mentor_meeting() -> void:
	# One forced meeting block per sprint with Odessa (GDD event 26).
	for i in 20:
		var d := int(st.day) + rng.randi_range(0, 4)
		var b := rng.randi_range(0, 2)
		var key := "%d:%d" % [d, b]
		if not st.job.meeting_slots.has(key) and meetings_on_day(d) < int(D.b("meetings.max_per_day")):
			st.job.meeting_slots.append(key)
			return


# ---- on-call (GDD 3.6) ---------------------------------------------------------------
func oncall_incident_chance() -> float:
	var o: Dictionary = D.b("oncall")
	var p := float(o.base) + float(o.per_debt) * sim.debt() + minf(float(o.escape_cap), float(o.per_escape) * float(st.quarter_counters.escaped_bugs))
	if sim.has_flag("heisenbug_open"):
		p += float(o.heisenbug)
	return clampf(p, float(o.min), float(o.max))


func _oncall_roll() -> void:
	var p := oncall_incident_chance()
	sim._log("on-call roll p=%.2f" % p)
	if rng.randf() >= p:
		return
	st.job.oncall_incidents_week = int(st.job.oncall_incidents_week) + 1
	sim.clear_flag("heisenbug_open")
	var o: Dictionary = D.b("oncall")
	var page_p := clampf(float(o.page_base) + sim.debt() / float(o.page_debt_div), float(o.page_base), float(o.page_max))
	events.push_event("EV_ONCALL_PAGE_3AM" if rng.randf() < page_p else "EV_ONCALL_MINOR", true)
