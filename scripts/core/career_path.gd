## The career path (ARCHITECTURE.md §11): a software engineer's jobs, sprints, reviews and job
## hunts. The only path today. Shared rules ask it through PathModel's functions; the rules
## themselves stay in CareerModel, SprintModel, WorkWeek and JobMarket. Career code only runs on
## this path, so `not sim.employed()` here always means "between jobs" (OIN-253).
class_name CareerPath
extends PathModel


# ---- day stages -----------------------------------------------------------------------------
## The order is behaviour (RNG): job switch, light days end, on-call week, meetings, sprint
## cards, postings.
func start_day() -> void:
	if sim.sprint_day() == 1:
		var ps = st.job_market.pending_switch
		if ps != null and int(ps.start_day) <= int(st.day):
			st.job_market.pending_switch = null
			sim.job_market_model._do_switch(ps.offer)
	# OIN-213: light days that ran out yesterday end before this week's meetings are placed. Not at
	# day end, so the last light day can still be given back if it becomes a day away.
	if int(st.employment.light_days_left) <= 0 and String(st.employment.light_kind) != "":
		sim.career_model._end_light_days()
	if sim.weekday() == 0:
		_week_start()
	if sim.employed() and sim.sprint_day() == 1:
		sim.sprint_model._sprint_start()
	if sim.quarter_day() == 1 and sim.employed():
		sim.job_market_model._refresh_postings()


func _week_start() -> void:
	if sim.employed():
		st.job.weeks_at_employer = int(st.job.weeks_at_employer) + 1
		sim.add_debt(float(sim.employer().get("passive_debt_week", 0)))
		st.job.oncall_this_week = sim.work_week._oncall_for_week(sim.week_abs())
		st.job.oncall_incidents_week = 0
		sim.work_week._place_meetings()
	else:
		st.employment.unemployed_weeks = int(st.employment.unemployed_weeks) + 1
		sim._refresh_postings()


func start_work() -> void:
	if sim.employed():
		st.job.days_at_employer = int(st.job.days_at_employer) + 1
		sim.career_model._count_light_today()
		sim.career_model._welcome_back_card()
		sim.push_modal({"type": "standup", "must_show": sim.work_week._standup_must_show(), "badges": sim.standup_badges()})


## The order is behaviour (RNG): on-call roll, Sprint Review, quarter end (promotion, layoff).
func end_day() -> void:
	var ds: Dictionary = st.day_state
	# 4. On-call night roll. Its card goes in front of the End of Day card queued before this.
	if sim.on_call() and not ds.skipped and not ds.skip_rest and int(st.employment.skip_days_left) == 0:
		sim.work_week._oncall_roll()
	# Rep drift (GDD 3.3).
	if sim.employed() and sim.rep() > float(D.b("rep.drift_above")):
		sim.add_rep(float(D.b("rep.drift_per_day")))
	# 6. Sprint Review on day 10/20/30.
	if sim.employed() and sim.sprint_day() == 10 and st.sprint.active:
		sim.sprint_model._sprint_review()
	# 7. Quarter end on day 30. Sim resets the shared quarter counters after this.
	if sim.quarter_day() == 30:
		sim.career_model._quarter_end()
	# Offer expiry.
	var offer = st.job_market.offer
	if offer != null and int(offer.expires_day) <= int(st.day):
		st.job_market.offer = null
		sim._toast(D.s("toasts.offer_expired"))


func start_weekend() -> void:
	if sim.on_call():
		sim.work_week._oncall_roll()


## The on-call week result and the overdraft counter (GDD 3.6, 3.9).
func settle_week() -> String:
	var oncall_note := ""
	if sim.on_call():
		st.career.oncall_weeks = int(st.career.oncall_weeks) + 1
		if int(st.job.oncall_incidents_week) == 0:
			sim.add_rep(float(D.b("oncall.quiet_week_rep")))
			sim.add_stress(float(D.b("oncall.quiet_week_stress")))
			oncall_note = D.s("pacing.oncall_quiet")
	# Overdraft and Fresh Start (GDD 3.9).
	if sim.overdrawn() and not sim.employed():
		st.employment.overdraft_weeks = int(st.employment.overdraft_weeks) + 1
	elif not sim.overdrawn():
		st.employment.overdraft_weeks = 0
	return oncall_note


func day_away(kind: String) -> void:
	sim.career_model._count_away_today(kind)


func back_from_leave(kind: String) -> void:
	sim.career_model._start_light_days(kind)


# ---- questions ------------------------------------------------------------------------------
func turn_kind(booked: String) -> String:
	var key := "%d:%d" % [int(st.day), int(st.block)]
	for iv in st.job_market.interviews:
		if iv.key == key:
			return "interview"
	if booked != "":
		return booked
	if sim.employed() and st.job.get("meeting_slots", []).has(key):
		return "meeting"
	return "work" if sim.employed() else "unemployed"


## Weekly living costs (GDD 2.3 lifestyle creep), from balance.expenses.
func weekly_expenses() -> float:
	var salary := float(st.job.get("salary", st.career.get("last_salary", 80000)))
	return float(D.b("expenses.base")) + float(D.b("expenses.salary_pct")) * salary


func needs_fresh_start() -> bool:
	return (not sim.employed() and int(st.employment.overdraft_weeks) >= int(D.b("fresh_start.overdraft_weeks"))) \
			or sim.money() < float(D.b("fresh_start.money_floor"))


## OIN-178: the workload tips, which come before the shared ones.
func burnout_tip() -> String:
	if sim.employed() and (sim.on_call() or sim._oncall_for_week(sim.week_abs() - 1)):
		return D.s("tips.oncall")
	if sim.employed() and bool(st.sprint.active) and float(st.sprint.committed) > float(st.sprint.capacity) + 0.001:
		# "Plan about %d points next time": a normal sprint's estimate, not this one's after days away.
		return D.s("tips.overcommit") % roundi(float(st.sprint.capacity))
	return ""


func burnout_warning() -> String:
	return "EV_WB_BURNOUT_WARNING" if sim.employed() else ""


func is_big_day() -> bool:
	if sim.employed() and sim.sprint_day() == 10 and st.sprint.active:
		return true
	return st.job_market.offer != null


# ---- events (ARCHITECTURE.md §11.4) ---------------------------------------------------------
## The calendar cards, tried on the day's first turn (GDD 1.3: before chained and random ones).
func planned_events() -> Array:
	return EventEngine.SCHEDULED_DAY_EVENTS if sim.employed() else []


## No random card in the first days at a new employer.
func rolls_events_today() -> bool:
	return not (sim.employed() and int(st.job.days_at_employer) < 2)


## Between jobs, only events tagged "home" come up at random.
func allows_event(e: Dictionary) -> bool:
	return sim.employed() or e.get("tags", []).has("home")


func event_tag_weights() -> Dictionary:
	return sim.employer().get("tag_weights", {}) if sim.employed() else {}


## The career's 20 event conditions. Between jobs, `tier` and `days_at_employer_gte` are false,
## `level_min` and `rep_gte` read the last job, and `on_call: false` is true.
func event_condition(k: String, v) -> bool:
	var sp: Dictionary = st.sprint
	var sprint_ok: bool = sim.employed() and sp.active
	match k:
		"level_min": return sim.level() >= int(v)
		"level_max": return sim.level() <= int(v)
		"tier": return sim.employed() and st.job.tier == v
		"sprint_day": return sprint_ok and sim.sprint_day() == int(v)
		"sprint_day_min": return sprint_ok and sim.sprint_day() >= int(v)
		"sprint_day_max": return sprint_ok and sim.sprint_day() <= int(v)
		"days_at_employer_gte": return sim.employed() and int(st.job.days_at_employer) >= int(v)
		"rep_gte": return sim.rep() >= float(v)
		"debt_gte": return sim.employed() and sim.debt() >= float(v)
		"meetings_per_week_gte": return sim.employed() and sim.meetings_per_week() >= int(v)
		"on_call": return sim.on_call() == bool(v)
		"active_task_type":
			var t := sim.active_task()
			if t.is_empty():
				return false
			return (v as Array).has(String(t.type)) if v is Array else String(t.type) == String(v)
		"has_meeting_today": return sim.employed() and (sim.meetings_on_day(int(st.day)) > 0) == bool(v)
		"hotfix_open": return sim.hotfix_open() == bool(v)
		"tasks_completed_sprint_gte": return sprint_ok and int(sp.tasks_completed) >= int(v)
		"days_since_task_completed_lte": return sprint_ok and int(st.day) - int(sp.last_task_completed_day) <= int(v)
		"task_completed_sprint_points_gte": return sprint_ok and int(sp.points_completed_max) >= int(v)
		"delivered_ratio_lt": return sprint_ok and float(sp.delivered) / maxf(sim.committed_target(), 0.01) < float(v)
		"behind_pace":
			if not sprint_ok:
				return false
			var behind := float(sp.delivered) < sim.committed_target() * sim.sprint_day() / 10.0
			return behind == bool(v)
		"hook": return _hook_condition(String(v))
	push_warning("unknown condition " + k)
	return false


func _hook_condition(name: String) -> bool:
	match name:
		"theo_oncall_next_week":
			# Theo is on call next week and you are free this week and next.
			if not sim.employed() or sim.level() < int(D.b("oncall.unlock_level")):
				return false
			return not sim.on_call() and not sim._oncall_for_week(sim.week_abs() + 1)
	return false


# ---- tray and screens ------------------------------------------------------------------------
## Between jobs the day tray is the job hunt's; at work it is the day tray order (GDD 6.2). Read from
## the turn kind set at the turn's start, so the list never changes in the middle of a turn.
func actions(stage: String) -> Array:
	match stage:
		"day":
			if String(st.day_state.block_kind) == "unemployed":
				return ["job_search", "learn", "side_project", "rest", "walk"]
			return sim.day_tray_order()
		"evening": return ["go_home", "overtime", "study", "hang_out", "job_search"]
		"weekend": return ["rest", "study", "social", "side_project", "blog_post", "job_search", "treat"]
	return []


func works_from_home() -> bool:
	return not sim.employed()


func calendar_note() -> String:
	if sim.employed():
		return ""
	return D.s("hub.calendar_unemployed") % maxi(1, int(st.employment.unemployed_weeks))


func next_step() -> Dictionary:
	return sim.next_step.next_promotion_step()
