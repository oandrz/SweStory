## The career (GDD 3.4, 3.5, 3.9): quarter end, performance review, promotion, burnout, performance plan,
## let-go and layoff, Fresh Start and New Game+, and starting a job. Moved out of sim.gd (OIN-53);
## Sim forwards its public API here.
class_name CareerModel
extends SimModel

const QUARTER_DAYS := 30


# ---- quarter end, performance review, promotions (GDD 3.4, 3.5, pipeline step 7) ---------
func _quarter_end() -> void:
	var promoted := false
	var pip_started := false
	if sim.employed():
		var new_here := int(st.job.sprints_this_quarter_here) < int(D.b("jobs.check_in_min_sprints"))
		# OIN-178: away for half the quarter or more gets a check-in with no rating instead.
		var leave_check_in := not new_here and leave_check_in_due()
		# 7.1 quarters_at_level. A leave check-in still counts as time at level.
		if int(st.job.level_sprints_q) >= 2 or leave_check_in:
			st.job.quarters_at_level = int(st.job.quarters_at_level) + 1
		# Stretch tasks left unfinished.
		for t in st.sprint.tasks:
			if not t.done and t.get("on_quarter_end_unfinished") is Dictionary:
				events.apply_effects(t.on_quarter_end_unfinished, {})
				t.erase("on_quarter_end_unfinished")
		# 7.2 Performance Review or Check-in.
		if leave_check_in:
			_leave_check_in()
			# OIN-203: the promotion check still runs, unless a performance plan is on.
			if not bool(st.job.pip.get("active", false)):
				promoted = _promotion_check()
		elif not new_here:
			var r := perf_review_breakdown()
			_apply_rating(r)
			st.career.reviews_held = int(st.career.reviews_held) + 1
			# 7.3 Performance plan check.
			pip_started = _after_rating(r)
			# 7.4 Promotion check.
			if not pip_started:
				promoted = _promotion_check()
		else:
			sim.push_modal({"type": "info", "title": D.s("career.check_in_title"), "portrait": "marisol",
				"text": D.s("career.check_in_text")})
		# 7.5 Layoff roll. OIN-178: no roll while the player is on leave. The check comes before
		# the draw, so a career with no leave makes the same draws as before.
		if not promoted and not on_leave_now() \
				and rng.randf() < float(sim.employer().get("layoff_chance", 0.0)):
			events.try_scheduled("EV_TEAM_LAYOFF")
	# 7.6 Quarterly counters reset.
	st.quarter_counters = sim._empty_quarter_counters()
	st.inventory.treats_used_quarter = 0
	if not st.job.is_empty():
		st.job.level_sprints_q = 0
		st.job.sprints_this_quarter_here = 0
		st.job.ramp_q = []
	var qa := sim.quarter_abs() + 1
	if int(st.career.get("job_hopper_until", -1)) >= 0 and qa >= int(st.career.job_hopper_until):
		st.career.job_hopper_until = -1
	if int(st.career.get("laid_off_until", -1)) >= 0 and qa >= int(st.career.laid_off_until):
		st.career.laid_off_until = -1
	# No autosave here: this runs inside Sim._day_end, which autosaves once the stage has
	# moved past "day_end". A save from here would replay the whole day end on reload (OIN-135).


## OIN-178, OIN-203: true when the player was on leave or sick for at least
## leave.checkin_away_days this quarter. Burnout and extended leave never count here.
func leave_check_in_due() -> bool:
	return int(st.quarter_counters.leave_days) >= int(D.b("leave.checkin_away_days"))


## OIN-178: on leave right now: today is a day away, or a burnout or extended leave has started
## and has days left (a burnout on the last turn costs no work turn today, but the player is
## still at home from tomorrow). Nothing is decided against the player while this is true.
func on_leave_now() -> bool:
	return bool(st.day_state.away_counted) or (int(st.employment.skip_days_left) > 0
		and String(st.employment.skip_kind) in ["burnout", "extended"])


## OIN-178: the check-in that replaces the review after a quarter mostly away. No rating, so
## rating_history is untouched: it neither counts as a low review nor breaks a run of them. It
## pays the same raise as a Meets rating so that long leave doesn't cost pay.
func _leave_check_in() -> void:
	st.job.salary = float(st.job.salary) * (1.0 + float(rating_info("meets").get("raise", 0.0)))
	sim.push_modal({"type": "info", "title": D.s("career.check_in_title"), "portrait": "marisol",
		"text": D.s("career.checkin_leave_text") % int(st.quarter_counters.leave_days), "tip": D.s("career.checkin_leave_tip")})
	sim._log("leave check-in (%d days on leave or sick)" % int(st.quarter_counters.leave_days))


## OIN-178, OIN-203: the share of the quarter the player was at work, no minimum. Leave, sick days
## and the first burnout in a quarter lower the quarter target; extended leave (the second
## burnout on) lowers only the sprint target. OIN-213: (30 - a_q - light_day_weight x l_q) / 30.
func quarter_share() -> float:
	var away := int(st.quarter_counters.leave_days) + int(st.quarter_counters.burnout_days)
	var light := float(D.b("leave.light_day_weight")) * int(st.quarter_counters.light_days)  # 0 unless leave.light_in_quarter
	return clampf((QUARTER_DAYS - away - light) / QUARTER_DAYS, 0.0, 1.0)


func perf_review_breakdown() -> Dictionary:
	var qc: Dictionary = st.quarter_counters
	var p: Dictionary = D.b("perf")
	var ramp_avg := 1.0
	if not st.job.ramp_q.is_empty():
		ramp_avg = 0.0
		for r in st.job.ramp_q:
			ramp_avg += float(r)
		ramp_avg /= st.job.ramp_q.size()
	# OIN-178: days away lower the Delivery target, and Teamwork and Growth, which count actions,
	# are divided by the same share (capped at 100). Quality only counts bugs, so it stays.
	var share := quarter_share()
	var exp := sim.expected_points() * 3.0 * ramp_avg * share
	var dlv := minf(float(p.delivery_cap), 100.0 * float(qc.delivered_points) / maxf(exp, 0.01))
	var q := clampf(float(p.quality.base) - float(p.quality.per_escape) * float(qc.escaped_bugs)
		- float(p.quality.per_incident) * int(qc.incidents_caused) + float(p.quality.per_debt_task) * int(qc.debt_tasks_done), 0, 100)
	# OIN-25: Quality only counts for the work that shipped (Quality x clamp(Delivery / 100)).
	var q_scale := clampf(dlv / 100.0, 0.0, 1.0) if p.get("quality_delivery_scale", false) else 1.0
	var q_raw := q
	q *= q_scale
	var div := maxf(share, 0.01)
	var c := clampf((float(p.collab.per_review) * int(qc.reviews) + float(p.collab.per_help) * int(qc.helps)
		+ float(p.collab.per_collab) * int(qc.collab_event_points)) / div, 0, 100)
	var g := clampf((float(p.growth.per_learn) * int(qc.learn_blocks) + float(p.growth.per_levelup) * int(qc.skill_levelups)) / div, 0, 100)
	var w: Dictionary = D.level_info(sim.level()).weights
	var rep_term := (sim.rep() - float(D.b("rep.perf_center"))) / float(D.b("rep.perf_div"))
	var burn := int(qc.burnouts)
	# OIN-178: burnout never lowers a rating. Its leave lowers the targets like any other leave.
	var raw := float(w.d) * dlv + float(w.q) * q + float(w.c) * c + float(w.g) * g + rep_term + float(qc.perf_bonus)
	var score := int(floor(clampf(raw, 0, 100) + 0.5))
	var rating := "ni"
	var gate_failed := ""
	for r in p.ratings:
		if score < int(r.min):
			continue
		# OIN-25: a rating's gate must also pass, else the player keeps the rating below it.
		if not _rating_gate_ok(r.get("gate", {}), dlv, c, g):
			gate_failed = String(r.id)
			continue
		rating = String(r.id)
	return {"delivery": dlv, "quality": q, "collab": c, "growth": g, "rep_term": rep_term, "perf_bonus": float(qc.perf_bonus),
		"burnouts": burn, "score": score, "rating": rating, "weights": w,
		"quality_raw": q_raw, "quality_scale": q_scale, "gate_failed": gate_failed,
		"away_days": int(qc.away_days), "share": share}


## OIN-25: a rating gate {delivery, collab_or_growth}. An empty gate always passes.
static func _rating_gate_ok(gate: Dictionary, dlv: float, c: float, g: float) -> bool:
	if gate.has("delivery") and dlv < float(gate.delivery):
		return false
	if gate.has("collab_or_growth") and maxf(c, g) < float(gate.collab_or_growth):
		return false
	return true


func rating_info(id: String) -> Dictionary:
	for r in D.b("perf.ratings"):
		if r.id == id:
			return r
	return {}


func _apply_rating(r: Dictionary) -> void:
	var info := rating_info(r.rating)
	var salary := float(st.job.salary)
	var bonus := float(info.bonus) * salary / 4.0 * float(D.b("pay.take_home"))
	sim.add_money(bonus)
	st.job.salary = salary * (1.0 + float(info.raise))
	sim.add_rep(float(info.rep))
	sim.add_clout(float(info.clout))
	st.job.rating_history.append(r.rating)
	sim.push_modal({"type": "perf_review", "breakdown": r, "rating_name": info.name, "raise": float(info.raise), "bonus": bonus,
		"rep": float(info.rep), "checklist": promotion_checklist(), "committee": promotion_committee_row(), "level": sim.level()})


## What the next level asks for, in numbers (GDD 3.5): [{key, goal, need, have, met}], or [] at the
## top level. Skills add {skill, xp_left}, ratings add {rating, of_last}. `goal` tells rows apart.
## The checklist and the next-step strip both come from this. Never put these rows in a saved card.
func promotion_requirements() -> Array:
	var out: Array = []
	if st.job.is_empty() or sim.level() >= int(D.b("max_level")):
		return out
	var req: Dictionary = D.b("promotion.requirements").get(str(sim.level()), {})
	out.append({"key": "quarters", "need": _quarters_needed(), "have": int(st.job.quarters_at_level)})
	for s in req.get("skills", {}):
		out.append({"key": "skill", "goal": "skill " + s, "skill": s, "need": int(req.skills[s]), "have": sim.skill(s),
			"xp_left": _xp_left(s, int(req.skills[s]))})
	if req.has("ratings"):
		var rr: Dictionary = req.ratings
		var hist: Array = st.job.rating_history
		var good := 0
		for x in hist.slice(maxi(0, hist.size() - int(rr.of_last))):
			if Sim.RATING_ORDER.find(x) >= Sim.RATING_ORDER.find(rr.min):
				good += 1
		out.append({"key": "ratings", "need": int(rr.need), "have": good, "of_last": int(rr.of_last), "rating": rating_info(rr.min).name})
	if req.has("rep"):
		out.append({"key": "rep", "need": float(req.rep), "have": sim.rep()})
	if req.has("oncall_weeks"):
		out.append({"key": "oncall", "need": int(req.oncall_weeks), "have": int(st.career.oncall_weeks)})
	if req.get("staff_project", false):
		out.append({"key": "staff", "need": 1, "have": 1 if st.career.staff_project_done else 0})
	for r in out:
		r.met = r.have >= r.need
		r.goal = r.get("goal", r.key)
	return out


func _quarters_needed() -> int:
	return maxi(int(D.level_info(sim.level()).min_quarters) + int(sim.employer().get("promo_quarters_mod", 0)), 1)


func _xp_left(s: String, need: int) -> float:
	var left := -float(st.skills[s].xp)
	for lvl in range(sim.skill(s), need):
		left += sim.xp_to_next(lvl)
	return maxf(left, 0.0)


## Promotion requirements as a checklist [{key, label, met}] (GDD 3.4 review screen, 3.5). The review
## card keeps these rows in the save, so a new field here is a save change (ARCHITECTURE.md §7).
func promotion_checklist() -> Array:
	return promotion_requirements().map(func(r: Dictionary) -> Dictionary:
		return {"key": r.key, "label": _checklist_label(r), "met": r.met})


func _checklist_label(r: Dictionary) -> String:
	match r.key:
		"quarters":
			return D.s("promo.checklist.quarters" if r.need == 1 else "promo.checklist.quarters_plural") % [int(r.need), int(r.have)]
		"skill":
			return D.s("promo.checklist.skill") % [D.s("skills." + r.skill), int(r.need), int(r.have)]
		"ratings":
			if int(r.of_last) == 1:
				return D.s("promo.checklist.last_rating") % String(r.rating)
			return D.s("promo.checklist.ratings") % [int(r.need), String(r.rating), int(r.of_last), int(r.have)]
		"rep":
			return D.s("promo.checklist.rep") % [int(r.need), int(r.have)]
	return D.s("promo.checklist." + String(r.key))


func _promotion_check() -> bool:
	var cl := promotion_checklist()
	if cl.is_empty():
		return false
	var all_met := true
	var all_but_quarters := true
	for c in cl:
		if not c.met:
			all_met = false
			if c.key != "quarters":
				all_but_quarters = false
	if all_met:
		var chance := promotion_committee_chance()
		if chance >= 1.0 or rng.randf() < chance:
			_promote()
			return true
		sim.push_modal({"type": "info", "title": D.s("promo.committee_title"), "portrait": "marisol",
			"text": "%s\n%s" % [D.s("promo.committee_miss"), D.s("promo.committee_next") % int(round(promotion_committee_chance(1) * 100))]})
		return false
	if all_but_quarters:
		sim.push_modal({"type": "info", "title": D.s("career.almost_title"), "portrait": "marisol", "text": D.s("career.almost_text")})
	return false


## OIN-27 1c: the promotion committee's odds once every requirement is met.
## extra_q previews a later quarter. Returns 1.0 (guaranteed) if promotion.chance is absent.
func promotion_committee_chance(extra_q := 0) -> float:
	var ch = D.balance.get("promotion", {}).get("chance")
	if not ch is Dictionary or st.job.is_empty():
		return 1.0
	var hist: Array = st.job.rating_history
	var outstanding := 0
	for x in hist.slice(maxi(0, hist.size() - 3)):
		if x == "outstanding":
			outstanding += 1
	var extra := maxi(0, int(st.job.quarters_at_level) + extra_q - _quarters_needed())
	var c := float(ch.base.get(str(sim.level()), 1.0)) + float(ch.per_outstanding) * outstanding + float(ch.per_extra_quarter) * extra
	return clampf(c, 0.0, 1.0)


## The committee row for the review checklist: the chance once every other row is met, else -1.
func promotion_committee_row() -> float:
	var cl := promotion_checklist()
	if cl.is_empty():
		return -1.0
	for c in cl:
		if not c.met:
			return -1.0
	return promotion_committee_chance()


func _promote() -> void:
	var new_level := sim.level() + 1
	var base := float(D.level_info(new_level).base_salary)
	st.job.salary = maxf(float(st.job.salary) * float(D.b("promotion.salary_mult")), base)
	st.job.level = new_level
	st.career.last_level = new_level
	st.job.quarters_at_level = 0
	st.job.level_sprints_q = 0
	sim.add_rep(float(D.b("promotion.rep_bonus")))
	if new_level >= 3:
		sim.clear_flag("mentor")
	var title: String = D.level_info(new_level).title
	var final := new_level >= int(D.b("max_level"))
	sim.push_modal({"type": "promotion", "level": new_level, "title": title, "salary": float(st.job.salary), "final": final})


# ---- failure states (GDD 3.9) ------------------------------------------------------------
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
		_count_away_today(String(st.employment.skip_kind))
	# OIN-213: light days still to come belong to the last leave; this one brings its own. After
	# the count above, which gives today's light day back if today became a day away.
	_end_light_days()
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
			_count_away_today(kind)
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


## OIN-178: counts today, once, as a day away for the sprint and quarter targets. Weekends are
## not days in the calendar, so they never count. See Sim._migrate_2_to_3 for away_precut.
## `kind` is the leave's skip_kind. OIN-203: burnout isn't leave. Burnout days count towards the
## quarter target but not the check-in; extended-leave days lower only the sprint target.
func _count_away_today(kind: String) -> void:
	if not sim.employed() or bool(st.day_state.away_counted):
		return
	st.day_state.away_counted = true
	_uncount_light_today()
	var qc: Dictionary = st.quarter_counters
	qc.away_days = int(qc.away_days) + 1
	match kind:
		"burnout":
			qc.burnout_days = int(qc.burnout_days) + 1
		"extended":
			pass
		_:
			qc.leave_days = int(qc.leave_days) + 1
	st.sprint.away_days = int(st.sprint.away_days) + 1
	sim._log("day away (sprint %d, quarter %d)" % [int(st.sprint.away_days), int(st.quarter_counters.away_days)])


# ---- light days after a burnout (OIN-213) -------------------------------------------------
## The workdays back after a burnout (leave.light_days) or extended leave (light_days_extended):
## one meeting fewer a week, and each day counts as light_day_weight of a day away in the sprint
## target. Not in the quarter target unless leave.light_in_quarter (OIN-227: light days help the
## way back after a crash, they mustn't reward burning out). Only if the last light days started
## leave.light_cooldown_days or more days ago; otherwise the return is as before, with no card.
## A day away (leave, sick, a new burnout) isn't a light day: it doesn't use one up.

## Sim._end_skip, on the last day of a burnout or extended leave.
func _start_light_days(kind: String) -> void:
	_end_light_days()
	if not sim.employed():
		return
	var n := int(D.b("leave.light_days_extended" if kind == "extended" else "leave.light_days"))
	if n <= 0:
		return
	var last := int(st.employment.light_started_day)
	if last >= 0 and int(st.day) - last < int(D.b("leave.light_cooldown_days")):
		sim._log("no light days: cooldown (last started day %d)" % last)
		return
	st.employment.light_started_day = int(st.day)
	var before := sim.meetings_per_week()
	var removes := _light_removes_meeting()
	st.employment.light_days_left = n
	st.employment.light_kind = kind
	st.employment.return_card = "career.return_text" if removes else "career.return_text_no_meeting"
	var delta := int(D.b("leave.light_meetings_delta"))
	if delta != 0:
		st.meeting_mods.append({"value": delta, "until_day": -1, "source": "light"})
	# This week's meetings are already placed. Take as many off the days still to come as the weekly
	# count fell by (the placed slots can differ from the count: a mentor meeting, a cancelled one);
	# a new week (after a Friday) is placed with the lower count anyway.
	var drop := before - sim.meetings_per_week()
	if removes and sim.weekday() < 4:
		var slots: Array = st.job.meeting_slots
		var i := slots.size() - 1
		while drop > 0 and i >= 0:
			if int(String(slots[i]).get_slice(":", 0)) > int(st.day):
				slots.remove_at(i)
				drop -= 1
			i -= 1
	sim._log("light days: %d (%s)" % [n, kind])


## True if light_meetings_delta takes a meeting off the week (not already at the weekly minimum).
func _light_removes_meeting() -> bool:
	return int(D.b("leave.light_meetings_delta")) < 0 and sim.meetings_per_week() > int(D.b("meetings.min_per_week"))


## Sim._day_start, on a workday at work: uses up one light day and counts it for the targets.
func _count_light_today() -> void:
	if int(st.employment.light_days_left) <= 0:
		if String(st.employment.light_kind) != "":
			_end_light_days()
		return
	st.employment.light_days_left = int(st.employment.light_days_left) - 1
	st.day_state.light_counted = true
	st.sprint.light_days = int(st.sprint.light_days) + 1
	if _light_counts_in_quarter():
		st.quarter_counters.light_days = int(st.quarter_counters.light_days) + 1


## Today turned into a day away after it was counted as a light day: give the light day back.
func _uncount_light_today() -> void:
	if not bool(st.day_state.light_counted):
		return
	st.day_state.light_counted = false
	st.employment.light_days_left = int(st.employment.light_days_left) + 1
	st.sprint.light_days = maxi(int(st.sprint.light_days) - 1, 0)
	if _light_counts_in_quarter():
		st.quarter_counters.light_days = maxi(int(st.quarter_counters.light_days) - 1, 0)


func _light_counts_in_quarter() -> bool:
	return bool(D.b("leave.light_in_quarter"))


## No light days left, or a new burnout or the job ended: drop the meeting change and the card.
func _end_light_days() -> void:
	st.employment.light_days_left = 0
	st.employment.light_kind = ""
	st.employment.return_card = ""
	st.meeting_mods = st.meeting_mods.filter(func(m): return String(m.get("source", "")) != "light")


## The morning after the leave ends, before the standup (and before sprint planning on a sprint's
## first day, since the card tells the player to plan lighter).
## The text key was chosen when the light days started: at the weekly minimum of meetings already,
## the card doesn't promise one fewer.
func _welcome_back_card() -> void:
	var key := String(st.employment.return_card)
	if key == "":
		return
	st.employment.return_card = ""
	var n := int(D.b("leave.light_days_extended" if String(st.employment.light_kind) == "extended" else "leave.light_days"))
	var card := {"type": "info", "title": D.s("career.return_title"), "portrait": "marisol", "text": D.s(key) % n,
		"tip": D.s("career.return_tip"), "tip_label": D.s("career.return_label")}
	var at: int = st.modals.size()
	for i in st.modals.size():
		if String(st.modals[i].get("type", "")) == "planning":
			at = i
			break
	st.modals.insert(at, card)


## OIN-178: what a Needs Improvement rating starts. low_streak counts Needs Improvement ratings in a
## row at this job; any better rating resets it (a check-in never gets here, so it leaves it as it
## is). The first low review gets a warning card; pip.low_reviews_in_row in a row starts a plan.
## Returns true when a plan started or is already running, which skips the promotion check.
func _after_rating(r: Dictionary) -> bool:
	var streak := int(st.job.low_streak) + 1 if r.rating == "ni" else 0
	st.job.low_streak = streak
	# A plan already running (paused or extended into this quarter's end): no new cards and no
	# promotion, whatever the rating. The start card promises level and pay stay the same.
	if bool(st.job.pip.active):
		return true
	if r.rating != "ni":
		return false
	var part := biggest_gap(r)
	if streak >= int(D.b("pip.low_reviews_in_row")):
		_start_pip(part)
		return true
	if streak == 1:
		sim.push_modal({"type": "info", "title": D.s("career.low_title"), "portrait": "marisol",
			"text": D.s("career.low_text") % low_reason(part, r), "tip": low_tip(part), "tip_label": D.s("career.low_tip_label")})
	return false


const GAP_PARTS := ["delivery", "quality", "collab", "growth"]


## OIN-178: the part of the review with the biggest weighted gap, weight x (100 - value). Ties go
## to the first in GAP_PARTS. Quality uses its own score, before the shipped-work scale, so a low
## Delivery isn't blamed on bugs.
static func biggest_gap(r: Dictionary) -> String:
	var w: Dictionary = r.weights
	var vals := {"delivery": float(r.delivery), "quality": float(r.get("quality_raw", r.quality)),
		"collab": float(r.collab), "growth": float(r.growth)}
	var wk := {"delivery": "d", "quality": "q", "collab": "c", "growth": "g"}
	var best := ""
	var best_gap := -1.0
	for k in GAP_PARTS:
		var gap := float(w[wk[k]]) * (100.0 - float(vals[k]))
		if gap > best_gap + 0.0001:
			best = k
			best_gap = gap
	return best


func low_reason(part: String, r: Dictionary) -> String:
	match part:
		"delivery":
			return D.s("career.low_reason.delivery") % roundi(float(r.delivery))
		"quality":
			var n := int(st.quarter_counters.escaped_bugs)
			return D.s("career.low_reason.quality" if n == 1 else "career.low_reason.quality_plural") % n
	return D.s("career.low_reason." + part)


func low_tip(part: String) -> String:
	if part == "delivery":
		return D.s("career.low_tip.delivery") % roundi(sim.sprint_model.next_capacity())
	return D.s("career.low_tip." + part)


## OIN-178: a plan covers the next sprint. Two cards: why and what's at stake, then the goals and
## Marisol's help. The goal is for the coming sprint before any leave lowers it.
func _start_pip(part: String) -> void:
	st.job.pip = {"active": true, "extensions": 0}
	var p: Dictionary = D.b("pip")
	var esc := int(p.max_escapes)
	sim.push_modal({"type": "info", "title": D.s("career.pip_title"), "portrait": "marisol",
		"text": D.s("career.pip_text") % D.s("career.low_part." + part), "tip": D.s("career.pip_keep"),
		"tip_label": D.s("career.pip_keep_label")})
	sim.push_modal({"type": "info", "title": D.s("career.pip_goals_title"), "portrait": "marisol",
		"text": D.s("career.pip_goals_text" if esc == 1 else "career.pip_goals_text_plural") % [pip_goal_for(sim.sprint_model.next_capacity()), esc],
		"tip": D.s("career.pip_help" if pip_help_removes_meeting() else "career.pip_help_no_meeting"), "tip_label": D.s("career.pip_help_label")})
	sim._log("performance plan starts")


## OIN-178: true if Marisol's help (pip.help_meetings_delta) takes a meeting off the week. At the
## weekly minimum already (an L1 at Pebblebyte), it removes nothing and the card says so.
func pip_help_removes_meeting() -> bool:
	return int(D.b("pip.help_meetings_delta")) < 0 and sim.meetings_per_week() > int(D.b("meetings.min_per_week"))


## OIN-178: the plan's points goal for a sprint target, rounded up to whole points.
static func _pip_goal_of(target: float, ratio: float) -> int:
	return int(ceil(ratio * target - 0.001))


func pip_goal_for(target: float) -> int:
	return _pip_goal_of(target, float(D.b("pip.deliver_ratio")))


## OIN-178: this plan sprint's points goal, worked out again each day with the days away so far.
func pip_goal() -> int:
	return pip_goal_for(sim.sprint_target())


## OIN-178: bugs that reached users since this plan sprint started.
## A team bug counts 0.5, so subtract first and then round down: the same bugs count the same
## wherever the sprint starts.
func pip_escapes() -> int:
	return int(floor(float(st.quarter_counters.escaped_bugs) - float(st.sprint.get("pip_escapes_start", 0)) + 0.001))


## In the performance plan's sprint. `pip_sprint` alone stays true after that sprint's review, and
## `pip.active` alone is also true in the days before it starts.
func on_performance_plan() -> bool:
	return sim.employed() and bool(st.job.pip.get("active", false)) and bool(st.sprint.get("active", false)) \
		and bool(st.sprint.get("pip_sprint", false))


## OIN-178: the plan's verdict at the Sprint Review. Away pip.pause_away_days or more: no verdict,
## the plan moves to the next sprint with the same stage. Pass: both goals met. Extend: exactly one
## goal missed, at least extend_min_ratio of the points goal done, and an extension left. Still
## on leave today and not passed: paused too, so nobody is let go while on leave. Otherwise let go.
## A pause never uses up the extension.
func _pip_review() -> void:
	var sp: Dictionary = st.sprint
	var p: Dictionary = D.b("pip")
	var goal := pip_goal()
	var done := float(sp.delivered)
	var esc := pip_escapes()
	var ok_pts := done >= float(goal) - 0.001
	var ok_bugs := esc <= int(p.max_escapes)
	var away := int(sp.away_days)
	var paused_away := away >= int(p.pause_away_days)
	if paused_away or (not (ok_pts and ok_bugs) and on_leave_now()):
		var text: String = D.s("career.pip_pause_text") % away if paused_away else D.s("career.pip_pause_leave_text")
		sim.push_modal({"type": "info", "title": D.s("career.pip_pause_title"), "portrait": "marisol",
			"text": text, "tip": D.s("career.pip_pause_tip")})
		sim._log("performance plan paused (%d days away)" % away)
		return
	if ok_pts and ok_bugs:
		st.job.pip = {"active": false, "extensions": 0}
		st.job.low_streak = 0
		sim.add_rep(float(p.pass_rep))
		sim.push_modal({"type": "info", "title": D.s("career.pip_pass_title"), "portrait": "marisol",
			"text": D.s("career.pip_pass_text"), "tip": D.s("career.pip_pass_tip") % int(p.pass_rep)})
		sim._log("performance plan passed")
		return
	var miss := pip_miss_text(ok_pts, ok_bugs, done, goal, esc)
	var ext := int(st.job.pip.get("extensions", 0))
	if ok_pts != ok_bugs and done >= float(p.extend_min_ratio) * goal - 0.001 and ext < int(p.extend_max):
		st.job.pip.extensions = ext + 1
		var me := int(p.max_escapes)
		sim.push_modal({"type": "info", "title": D.s("career.pip_ext_title"), "portrait": "marisol",
			"text": D.s("career.pip_ext_text") % miss, "tip_label": D.s("career.pip_ext_label"),
			"tip": D.s("career.pip_ext_tip" if me == 1 else "career.pip_ext_tip_plural") % [pip_goal_for(sim.sprint_model.next_capacity()), me]})
		sim._log("performance plan extended")
		return
	_let_go(miss)


## OIN-178: the missed goals, for the extension and let go cards, joined with " and ".
func pip_miss_text(ok_pts: bool, ok_bugs: bool, done: float, goal: int, esc: int) -> String:
	var parts: Array = []
	if not ok_pts:
		parts.append(D.s("career.pip_miss_points") % [int(floor(done + 0.001)), goal])
	if not ok_bugs:
		parts.append(D.s("career.pip_miss_bugs") % esc)
	return D.s("career.pip_miss_join").join(PackedStringArray(parts))


## OIN-67: the Review screen's "Quality 82 x 97% shipped = 80" line, or "" when the shipped
## scale rounds to 100% (the plain Quality bar says it all).
func quality_scaled_text(b: Dictionary) -> String:
	var pct := int(round(float(b.get("quality_scale", 1.0)) * 100))
	if pct >= 100:
		return ""
	return D.s("perf.quality_scaled") % [int(round(float(b.quality_raw))), pct, int(round(float(b.quality)))]


## OIN-67, OIN-178: the line at the top of the standup during a plan sprint, or "" outside one.
func pip_standup_line() -> String:
	if not on_performance_plan():
		return ""
	var week := (sim.sprint_day() - 1) / Sim.WEEK_DAYS + 1
	var weeks := Sim.SPRINT_DAYS / Sim.WEEK_DAYS
	return D.s("standup.pip_line") % [week, weeks, int(floor(float(st.sprint.delivered) + 0.001)), pip_goal(),
		pip_escapes(), int(D.b("pip.max_escapes"))]


## OIN-178: the plan banner on the office screen, or "".
func pip_banner() -> String:
	if not sim.employed() or not bool(st.job.pip.get("active", false)):
		return ""
	if not on_performance_plan():
		return D.s("hub.banner_pip_next")
	if int(st.sprint.away_days) >= int(D.b("pip.pause_away_days")):
		return D.s("hub.banner_pip_paused")
	var key := "hub.banner_pip_ext" if int(st.job.pip.get("extensions", 0)) > 0 else "hub.banner_pip_now"
	return D.s(key) % [int(floor(float(st.sprint.delivered) + 0.001)), pip_goal()]


## `miss`: the plan goals that were missed. Empty (debug menu): the points goal as it stands.
func _let_go(miss := "") -> void:
	if miss == "":
		miss = pip_miss_text(false, true, float(st.sprint.get("delivered", 0.0)), pip_goal(), 0)
	var weeks := float(D.b("severance.let_go_weeks"))
	var sev := float(st.job.salary) / 52.0 * float(D.b("pay.take_home")) * weeks
	sim.add_money(sev)
	sim.push_modal({"type": "info", "title": D.s("career.let_go_title"), "portrait": "marisol", "sad": true,
		"text": D.s("career.let_go_text") % [miss, D.money(sev)], "tip": D.s("career.jobloss_tip"),
		"tip_label": D.s("career.jobloss_label")})
	_become_unemployed()


func layoff() -> void:
	var weeks := float(D.b("severance.layoff_weeks"))
	var sev := float(st.job.salary) / 52.0 * float(D.b("pay.take_home")) * weeks
	sim.add_money(sev)
	st.career.laid_off_until = sim.quarter_abs() + int(D.b("jobs.laid_off_quarters"))
	sim.push_modal({"type": "info", "title": D.s("career.laid_off_title"), "portrait": "marisol", "sad": true,
		"text": D.s("career.laid_off_text") % D.money(sev), "tip": D.s("career.laid_off_tip"),
		"tip_label": D.s("career.jobloss_label")})
	_become_unemployed()


func _become_unemployed() -> void:
	st.career.last_level = sim.level()
	st.career.last_salary = float(st.job.salary)
	st.employment.status = "unemployed"
	st.employment.unemployed_weeks = 0
	st.job.pip = {"active": false, "extensions": 0}
	st.job.oncall_this_week = false
	st.job.meeting_slots = []
	_clear_booked_sessions()
	_end_light_days()
	st.sprint = sim._empty_sprint()
	st.day_state.skip_rest = true
	st.day_state.block_used = true
	sim._refresh_postings()


## OIN-216: help sessions an event booked, and the reward waiting for them, belong to the job they
## were booked in. Without this they happened while unemployed, or at the next employer.
func _clear_booked_sessions() -> void:
	st.forced_blocks = []
	st.forced_rewards = []


func _fresh_start() -> void:
	for m in st.modals:
		if m.type == "fresh_start":
			return
	sim.push_modal({"type": "fresh_start", "level": maxi(1, int(st.career.last_level) - 1), "clout": sim.clout()})


func _begin_new_game_plus() -> void:
	var keep := float(D.b("fresh_start.xp_keep"))
	var totals := {}
	for s in Sim.SKILLS:
		totals[s] = sim.total_xp(s) * keep
	var lvl := maxi(1, int(st.career.last_level) - 1)
	var player: Dictionary = st.player
	var cl := sim.clout()
	var ng := int(st.career.ng_plus_count) + 1
	sim._init_state(player.name, player.avatar, rng.randi())
	for s in Sim.SKILLS:
		st.skills[s] = {"lvl": 1, "xp": 0}
		var left := float(totals[s])
		while int(st.skills[s].lvl) < int(D.b("xp.max_level")) and left >= sim.xp_to_next(int(st.skills[s].lvl)):
			left -= sim.xp_to_next(int(st.skills[s].lvl))
			st.skills[s].lvl = int(st.skills[s].lvl) + 1
		st.skills[s].xp = left
	st.stats.clout = cl
	st.stats.money = float(D.b("fresh_start.money"))
	st.career.ng_plus_count = ng
	_start_job("harborline", lvl, -1.0, true)
	st.job.rep = float(D.b("fresh_start.rep"))
	st.career.last_level = lvl
	sim.push_modal({"type": "info", "title": D.s("career.ng_plus_title"), "portrait": "marisol",
		"text": D.s("career.ng_plus_text") % D.level_info(lvl).title})


# ---- jobs (GDD 3.7) ----------------------------------------------------------------------
func _start_job(employer_id: String, lvl: int, salary: float, first: bool) -> void:
	var emp: Dictionary = D.employers[employer_id]
	if salary < 0:
		salary = float(D.level_info(lvl).base_salary) * float(emp.salary_mult)
	var keep_q := 0
	var keep_sprints := 0
	if not st.job.is_empty() and sim.level() == lvl:
		keep_q = int(st.job.get("quarters_at_level", 0))
		keep_sprints = int(st.job.get("level_sprints_q", 0))  # GDD 3.5 [2]: sprints at this level count at any employer
	var n := int(emp.oncall_every)
	st.job = {
		"employer_id": employer_id, "tier": emp.tier, "level": lvl, "salary": salary, "rep": 30.0,
		"debt": float(emp.start_debt), "quarters_at_level": keep_q, "rating_history": [], "days_at_employer": 0,
		"weeks_at_employer": 0, "sprints_at_employer": 0, "oncall_offset": rng.randi_range(2, n + 1),
		"oncall_this_week": false, "oncall_incidents_week": 0, "meeting_slots": [], "sprints_this_quarter_here": 0,
		"level_sprints_q": keep_sprints, "ramp_q": [], "joined_quarter": sim.quarter_abs() if not st.is_empty() else 0,
		"joined_day": int(st.get("day", 0)), "pip": {"active": false, "extensions": 0}, "low_streak": 0, "bug_chance_next": 0.0,
		"extra_oncall_week": -1,
	}
	_clear_booked_sessions()
	_end_light_days()  # OIN-213: Marisol's lighter load was agreed at the old job
	st.employment.status = "employed"
	st.career.last_level = lvl
	if not first:
		st.job.rep = float(D.b("jobs.new_rep_base")) + sim.clout() / float(D.b("jobs.new_rep_clout_div"))
