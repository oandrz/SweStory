## Time off (GDD 3.9, shared): burnout, days away and the way back. Moved out of career_model.gd
## and sim.gd (OIN-253, ARCHITECTURE.md §11.5 PR 2). Sim forwards its public API here.
class_name TimeOff
extends SimModel


func _start_burnout() -> void:
	# Already recovering from a burnout: nothing more to do. Pending PTO, conference or sick
	# days are replaced by the burnout, so the player never comes back at S = 100.
	if int(st.employment.skip_days_left) > 0 and st.employment.skip_kind in ["burnout", "extended"]:
		return
	var qc: Dictionary = st.quarter_counters
	qc.burnouts = int(qc.burnouts) + 1
	var extended := int(qc.burnouts) >= 2
	var days := int(D.b("burnout.extended_days" if extended else "burnout.days"))
	st.employment.skip_days_left = days
	st.employment.skip_total = days
	st.employment.skip_kind = "extended" if extended else "burnout"
	var tip := burnout_tip()
	st.employment.tip = tip
	# OIN-178: the day of the burnout counts as away if it costs a work turn. The leave days
	# that follow count one by one as they are taken, in the sprint they fall in.
	if _work_turns_left():
		sim.career_model._count_away_today(String(st.employment.skip_kind))
	# OIN-213: light days still to come belong to the last leave; this one brings its own. After
	# the count above, which gives today's light day back if today became a day away.
	sim.career_model._end_light_days()
	st.day_state.skip_rest = true
	st.day_state.block_used = true
	sim.push_modal({"type": "info", "title": D.s("career.extended_title" if extended else "career.burnout_title"), "portrait": "player",
		"text": D.s("career.extended_text" if extended else "career.burnout_text") % days,
		"tip": tip}, true)
	sim._log("burnout (%s)" % st.employment.skip_kind)


## OIN-178: the burnout card's tip names the likeliest cause. The first match wins, and three of
## the four name the workload, not the player's habits.
func burnout_tip() -> String:
	if sim.employed() and (sim.on_call() or sim._oncall_for_week(sim.week_abs() - 1)):
		return D.s("tips.oncall")
	if sim.employed() and bool(st.sprint.active) and float(st.sprint.committed) > float(st.sprint.capacity) + 0.001:
		# "Plan about %d points next time": a normal sprint's estimate, not this one's after days away.
		return D.s("tips.overcommit") % roundi(float(st.sprint.capacity))
	var streak := int(st.day_state.overtime_streak) + (1 if st.day_state.overtime_tonight else 0)
	if streak >= 2:
		return D.s("tips.overtime") % streak
	return D.s("tips.generic")


func skip_days(n: int, start_today: bool, kind: String) -> void:
	if start_today:
		# OIN-178: today is already one of the n days. It counts as away if it costs a work turn.
		if _work_turns_left():
			sim.career_model._count_away_today(kind)
		st.day_state.skip_rest = true
		st.day_state.block_used = true
		n -= 1
	if n > 0:
		st.employment.skip_days_left = int(st.employment.skip_days_left) + n
		st.employment.skip_total = int(st.employment.skip_days_left)
		st.employment.skip_kind = kind


## OIN-178: true while leave starting now would cost at least one of today's three work turns.
## A burnout is checked at the end of a turn (stage block_end, turn already played); an event
## card shows before the turn's action (block_action), unless its choice used up the turn.
func _work_turns_left() -> bool:
	match String(st.stage):
		"day_start", "block_start":
			return int(st.block) < 3
		"block_action":
			return int(st.block) < (2 if bool(st.day_state.block_used) else 3)
		"block_end":
			return int(st.block) < 2
	return false


func _end_skip() -> void:
	var kind: String = st.employment.skip_kind
	if kind == "burnout" or kind == "extended":
		# Already there after the last day's step (_recovery_stress_step), or under it after a
		# restful weekend; this is for a v3 save, whose Stress didn't fall during the leave.
		st.stats.stress = minf(sim.stress(), _recovery_stress_target(kind))
		st.stats.energy = 100.0
	st.employment.skip_kind = ""
	st.employment.erase("tip")
	if kind == "burnout" or kind == "extended":
		sim.career_model._start_light_days(kind)


## OIN-213: Stress after a burnout or extended leave.
func _recovery_stress_target(kind: String) -> float:
	return float(D.b("burnout.extended_stress_after" if kind == "extended" else "burnout.stress_after"))


## OIN-213: on each day of a burnout or extended leave, Stress falls by an even share of what is
## left to fall, so it reaches the target on the last day, when it used to jump there. Worked out
## from today's value, so anything that moved Stress in between (a weekend) is evened out too.
func _recovery_stress_step(kind: String) -> void:
	var target := _recovery_stress_target(kind)
	var left := maxi(int(st.employment.skip_days_left), 1)
	st.stats.stress = sim.stress() - (sim.stress() - target) / float(left)
