## The week (GDD 1.1, 2.3, 3.6): week start, the weekend and weekly expenses. Moved out of
## sim.gd (OIN-53); on-call and meetings are in work_week.gd (OIN-253). Sim calls in from its
## day pipeline and forwards its public API here.
class_name WeekCycle
extends SimModel


func _week_start() -> void:
	st.day_state.hangout_this_week = false
	st.day_state.meeting_also_code = 0.0
	st.weekend.blog_done = false


# ---- weekend (GDD 1.1, 2.3) -----------------------------------------------------------
func _weekend_start() -> void:
	var blocks := int(D.b("time.weekend_blocks")) - int(st.weekend.consumed_next)
	st.weekend.consumed_next = 0
	st.weekend.blocks = maxi(blocks, 0)
	st.weekend.block = 0
	st.weekend.treat_used = false
	sim.path.start_weekend()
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
	if sim.path.needs_fresh_start():
		sim.career_model._fresh_start()
	st.day = int(st.day) + 1
	st.stage = "day_start"


## Weekly expenses and item Stress (GDD 2.3), then the path's part (on-call week, overdraft).
func _settle_week() -> Dictionary:
	st.weekend.settled = true
	# Weekly expenses (GDD 2.3 lifestyle creep).
	var exp := sim.weekly_expenses()
	sim.add_money(-exp)
	sim.add_stress(sim.item_effect("weekly_stress", 0.0))
	var oncall_note := sim.path.settle_week()
	return {"expenses": exp, "oncall_note": oncall_note}


