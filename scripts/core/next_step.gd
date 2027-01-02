## The next-step strip (OIN-177): picks the one thing to work towards, for the line above the task
## card. It only reads the state and never rolls dice, so the hub can ask on every refresh.
## The requirements themselves come from CareerModel.promotion_requirements().
class_name NextStep
extends SimModel

const SPRINTS_PER_QUARTER := 3
const COUNTED_SPRINTS := 2  # a quarter counts as time at level with this many (GDD 3.5 [2])
const DAYS_LEFT_IN_DAYS := 5  # with this many days to the review or fewer, count days, not weeks
## Once a day is over, the hub still shows it until the next one starts (weekends too).
const DAY_IS_OVER := ["day_rollover", "weekend_start", "weekend_action", "weekend_end"]


## key:  the text's key in strings/en.json next_step
## text: the line, filled in
## how:  how to do it, for the Profile row and a long press. "" when there is nothing to explain
## tap:  what a tap opens: "profile", "offer", "job_board" or "tasks"
## goal: the requirement it is about, as in promotion_requirements(). "" for a state such as away
## done: that requirement's short name for the "Nice!" toast
## met:  every goal reached so far, so the hub can tell a goal reached from a list that changed
## job:  the job and level the goals belong to
func next_promotion_step() -> Dictionary:
	var out := {"key": "", "text": "", "how": "", "tap": "profile", "goal": "", "done": "", "met": [], "job": ""}
	var rows := sim.promotion_requirements() if sim.employed() else []
	if sim.employed():
		out.job = "%s %d" % [st.job.employer_id, sim.level()]
	for r in rows:
		if r.met:
			out.met.append(r.goal)
	if _state(out):
		return out
	var first := _first_unmet(rows)
	if first.is_empty():
		_ready_text(out)
	else:
		out.goal = first.goal
		_requirement(out, first)
	return out


# ---- what comes before the checklist -----------------------------------------------------
func _state(out: Dictionary) -> bool:
	var days := int(st.employment.skip_days_left)
	# Days off can be booked ahead. They count from the moment the player has stopped working.
	if days > 0 and (st.day_state.skipped or st.day_state.skip_rest):
		out.key = "away" if days == 1 else "away_plural"
		out.text = D.s("next_step.away" if days == 1 else "next_step.away_plural") % days
	elif not sim.employed() and st.job_market.offer != null:
		out.key = "offer"
		out.text = D.s("next_step.offer")
		out.tap = "offer"
	elif not sim.employed():
		out.key = "unemployed"
		out.text = D.s("next_step.unemployed")
		out.tap = "job_board"
	elif sim.on_performance_plan():
		out.key = "pip_now"
		out.text = D.s("next_step.pip_now") % [int(float(st.sprint.delivered) + 0.001), int(ceil(sim.pip_points_goal() - 0.001))]
		out.tap = "tasks"
	elif st.job.pip.active:
		out.key = "pip_next"
		out.text = D.s("next_step.pip_next")
	elif sim.level() >= int(D.b("max_level")):
		out.key = "top"
		out.text = D.s("next_step.top") % String(D.level_info(sim.level()).title)
	return out.key != ""


# ---- the checklist -----------------------------------------------------------------------
## The first requirement to chase, in the order of balance.json next_step_priority. Of several
## skills, the one closest to done; a tie goes to the first on the checklist.
func _first_unmet(rows: Array) -> Dictionary:
	var order: Array = D.b("next_step_priority")
	var best := {}
	for r in rows:
		if r.met or r.key == "quarters" and _time_is_up_next_review(r):
			continue
		if best.is_empty():
			best = r
			continue
		var by := order.find(_kind(r)) - order.find(_kind(best))
		if by < 0 or by == 0 and float(r.get("xp_left", 0)) < float(best.get("xp_left", 0)):
			best = r
	return best


func _kind(r: Dictionary) -> String:
	if r.key == "staff":
		return "staff_plan" if _staff_task().is_empty() else "staff_now"
	return r.key


func _requirement(out: Dictionary, r: Dictionary) -> void:
	var how := _kind(r)
	out.done = D.s("next_step.done." + String(r.key))
	match how:
		"skill":
			out.key = "skill"
			out.text = D.s("next_step.skill") % [D.s("skills." + r.skill), int(r.need), int(r.have)]
			out.done = D.s("next_step.done.skill") % [D.s("skills." + r.skill), int(r.need)]
		"rep":
			out.key = "rep"
			out.text = D.s("next_step.rep") % [int(r.need), int(r.have)]
			out.done = D.s("next_step.done.rep") % int(r.need)
		"ratings":
			if int(st.job.sprints_this_quarter_here) + _sprints_left() < int(D.b("jobs.check_in_min_sprints")):
				out.key = "rating_checkin"
				out.text = D.s("next_step.rating_checkin")
				how = "rating_checkin"
			elif int(r.of_last) == 1:
				out.key = "rating_one"
				out.text = D.s("next_step.rating_one") % String(r.rating)
			else:
				out.key = "rating_many"
				out.text = D.s("next_step.rating_many") % [String(r.rating), int(r.need), int(r.of_last)]
		"oncall":
			out.key = "oncall_now" if sim.on_call() else "oncall"
			out.text = D.s("next_step.oncall_now" if sim.on_call() else "next_step.oncall")
		"staff_now":
			var t := _staff_task()
			out.key = "staff_now"
			out.text = D.s("next_step.staff_now") % [int(float(t.progress) + 0.001), int(t.points)]
		"staff_plan":
			out.key = "staff_plan"
			out.text = D.s("next_step.staff_plan")
		"quarters":
			# A quarter joined too late for two sprints doesn't count, so that review is an extra one.
			out.key = "time"
			out.text = D.s("next_step.time") % (int(r.need) - int(r.have) + (0 if _quarter_counts() else 1))
	out.how = D.s("next_step.how." + how)


## Every requirement is met, or will be at the next review: count down to it.
func _ready_text(out: Dictionary) -> void:
	var days := int(D.b("time.days_per_quarter")) - _day_of_quarter()
	var when: String = D.s("next_step.when_today")
	if days > DAYS_LEFT_IN_DAYS:
		when = D.s("next_step.when_weeks") % ceili(float(days) / Sim.WEEK_DAYS)
	elif days > 1:
		when = D.s("next_step.when_days") % days
	out.key = "ready"
	out.text = D.s("next_step.ready") % when
	if D.b("promotion").get("chance") is Dictionary:
		# The review adds this quarter to the time at level before it rolls.
		var odds := sim.promotion_committee_chance(1 if _quarter_counts() else 0)
		out.key = "ready_committee"
		out.text = D.s("next_step.ready_committee") % [when, roundi(odds * 100)]


# ---- the calendar -----------------------------------------------------------------------
## The time-at-level row will be met by the next review, so it isn't something to chase.
func _time_is_up_next_review(r: Dictionary) -> bool:
	return int(r.have) + 1 >= int(r.need) and _quarter_counts()


func _quarter_counts() -> bool:
	return int(st.job.level_sprints_q) + _sprints_left() >= COUNTED_SPRINTS


## Sprints still to be reviewed this quarter, the current one included.
func _sprints_left() -> int:
	var day := _day_of_quarter()
	var left := SPRINTS_PER_QUARTER - day / Sim.SPRINT_DAYS
	if day % Sim.SPRINT_DAYS != 0 and not st.sprint.active:
		left -= 1
	return left


## 0 to 29. After day 30's review this is 0, the start of the next quarter.
func _day_of_quarter() -> int:
	return (int(st.day) + (1 if st.stage in DAY_IS_OVER else 0)) % int(D.b("time.days_per_quarter"))


func _staff_task() -> Dictionary:
	for t in st.sprint.tasks:
		if t.get("staff_project", false) and not t.done:
			return t
	return {}
