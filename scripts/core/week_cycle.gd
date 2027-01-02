## The week (GDD 1.1, 2.3, 3.6): week start, the weekend and weekly expenses. Moved out of
## sim.gd (OIN-53); on-call and meetings are in work_week.gd (OIN-253). Sim calls in from its
## day pipeline and forwards its public API here.
class_name WeekCycle
extends SimModel


func _week_start() -> void:
	st.day_state.hangout_this_week = false
	st.day_state.meeting_also_code = 0.0
	st.weekend.blog_done = false
	if sim.employed():
		st.job.weeks_at_employer = int(st.job.weeks_at_employer) + 1
		sim.add_debt(float(sim.employer().get("passive_debt_week", 0)))
		st.job.oncall_this_week = sim.work_week._oncall_for_week(sim.week_abs())
		st.job.oncall_incidents_week = 0
		sim.work_week._place_meetings()
	else:
		st.employment.unemployed_weeks = int(st.employment.unemployed_weeks) + 1
		sim._refresh_postings()


# ---- weekend (GDD 1.1, 2.3) -----------------------------------------------------------
func _weekend_start() -> void:
	var blocks := int(D.b("time.weekend_blocks")) - int(st.weekend.consumed_next)
	st.weekend.consumed_next = 0
	st.weekend.blocks = maxi(blocks, 0)
	st.weekend.block = 0
	st.weekend.treat_used = false
	if sim.on_call():
		sim.work_week._oncall_roll()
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
	return {"expenses": exp, "oncall_note": oncall_note}


## Weekly living costs (GDD 2.3 lifestyle creep), from balance.expenses.
func weekly_expenses() -> float:
	var salary := float(st.job.get("salary", st.career.get("last_salary", 80000)))
	return float(D.b("expenses.base")) + float(D.b("expenses.salary_pct")) * salary


