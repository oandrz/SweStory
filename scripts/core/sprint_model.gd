## Sprints and tasks (GDD 2.4, 2.5, 3.2): task progress and efficiency, bugs and debt, sprint
## planning and the Sprint Review. Moved out of sim.gd (OIN-53); Sim forwards its public API here.
class_name SprintModel
extends SimModel


# ---- tasks, efficiency, bugs and debt (GDD 2.4, 2.5, 3.2) ------------------------------
func open_tasks() -> Array:
	var out: Array = []
	for t in st.sprint.tasks:
		if not t.done:
			out.append(t)
	return out


func active_task() -> Dictionary:
	for t in st.sprint.tasks:
		if int(t.id) == int(st.sprint.active_task) and not t.done:
			return t
	var ot := open_tasks()
	if not ot.is_empty():
		st.sprint.active_task = int(ot[0].id)
		return ot[0]
	return {}


func set_active_task(id: int) -> void:
	for t in st.sprint.tasks:
		if int(t.id) == id and not t.done:
			st.sprint.active_task = id
	sim.changed.emit()


func find_task_for(types: Array) -> Dictionary:
	var a := active_task()
	if not a.is_empty() and types.has(String(a.type)):
		return a
	for t in st.sprint.tasks:
		if not t.done and types.has(String(t.type)):
			return t
	return {}


func task_skill(t: Dictionary) -> float:
	match String(t.type):
		"bug": return sim.skill("dbg")
		"debt": return (sim.skill("cod") + sim.skill("arc")) / 2.0
		"design": return sim.skill("arc")
	return sim.skill("cod")


func stress_factor() -> float:
	if sim.stress() >= float(D.b("stress.band_high_at")):
		return float(D.b("stress.band_high_f"))
	if sim.stress() >= float(D.b("stress.band_mid_at")):
		return float(D.b("stress.band_mid_f"))
	return 1.0


func energy_factor(e: float) -> float:
	if e >= float(D.b("efficiency.energy_hi")):
		return float(D.b("efficiency.energy_f_hi"))
	if e >= float(D.b("efficiency.energy_lo")):
		return float(D.b("efficiency.energy_f_mid"))
	return float(D.b("efficiency.energy_f_lo"))


## efficiency = (0.6 + 0.08 skill) x energyF x stressF x debtF x modifiers  (GDD 2.4)
func efficiency_for(t: Dictionary, e_before: float) -> float:
	var eff := float(D.b("efficiency.base")) + float(D.b("efficiency.per_skill")) * task_skill(t)
	eff *= energy_factor(e_before) * stress_factor() * (1.0 - sim.debt() / float(D.b("efficiency.debt_div")))
	eff *= sim.modifier_mult("efficiency") * float(t.get("eff_mult", 1.0))
	eff *= sim.item_effect("efficiency_mult", 1.0, false, true)
	return eff


func _work(id: String, types: Array, eff_mult: float, pay_cost: bool) -> void:
	var conf: Dictionary = D.balance.actions[id]
	var t := find_task_for(types)
	var e_before := sim.energy()
	if pay_cost:
		sim._apply_cost(conf)
	sim._grant_xp(conf.get("xp", {}))
	if t.is_empty():
		return
	var eff := efficiency_for(t, e_before) * eff_mult
	var fr: Dictionary = D.b("flaky_retry")
	if int(st.flaky_retry.left) > 0 and int(st.day) <= int(st.flaky_retry.until_day) and rng.randf() < float(fr.chance):
		st.flaky_retry.left = int(st.flaky_retry.left) - 1
		eff *= float(fr.factor)
		sim._toast(D.s("toasts.flaky_ci"))
	_progress_task(t, eff)


## Adds progress to a task; completes it and carries overflow into the next matching task.
func _progress_task(t: Dictionary, amount: float) -> void:
	if t.is_empty() or t.done:
		return
	t.progress = float(t.progress) + amount
	if float(t.progress) + 0.0001 >= float(t.points):
		var overflow := float(t.progress) - float(t.points)
		t.progress = float(t.points)
		_complete_task(t)
		if overflow > 0.001:
			var types: Array = ["feature", "chore"] if String(t.type) in ["feature", "chore"] else [String(t.type)]
			for nt in st.sprint.tasks:
				if not nt.done and types.has(String(nt.type)):
					_progress_task(nt, overflow)
					break


func _complete_task(t: Dictionary) -> void:
	t.done = true
	var pts := float(t.points) * float(t.get("delivery_mult", 1.0))
	var sp: Dictionary = st.sprint
	var qc: Dictionary = st.quarter_counters
	sp.delivered = float(sp.delivered) + pts
	qc.delivered_points = float(qc.delivered_points) + pts
	if String(t.type) == "feature":
		sp.feature_delivered = float(sp.feature_delivered) + pts
		qc.feature_points_delivered = float(qc.feature_points_delivered) + pts
		sim.add_debt(float(D.b("debt.per_feature_point")) * float(t.points))
	sp.tasks_completed = int(sp.tasks_completed) + 1
	sp.points_completed_max = maxi(int(sp.points_completed_max), int(t.points))
	sp.last_task_completed_day = int(st.day)
	if t.get("rushed", false):
		sim.add_debt(float(D.b("debt.per_rushed_task")))
	if String(t.type) == "debt":
		sim.add_debt(-float(D.b("debt.debt_task_mult")) * float(t.points))
		qc.debt_tasks_done = int(qc.debt_tasks_done) + 1
	if t.get("staff_project", false):
		st.career.staff_project_done = true
		sim._toast(D.s("toasts.staff_shipped"))
	if t.get("on_complete") is Dictionary:
		events.apply_effects(t.on_complete, {})
	sim._toast(D.s("toasts.task_done") % t.title)
	if String(t.type) in ["feature", "chore"]:
		_bug_roll(t)
	if int(st.sprint.active_task) == int(t.id):
		var ot := open_tasks()
		st.sprint.active_task = int(ot[0].id) if not ot.is_empty() else -1
	sim.task_completed.emit()


func bug_chance(t: Dictionary) -> float:
	var b: Dictionary = D.b("bugs")
	var p := float(b.base) - float(b.per_cod) * sim.skill("cod") + float(b.per_debt) * sim.debt()
	if sim.stress() >= float(D.b("stress.band_high_at")):
		p += float(D.b("stress.band_high_bug"))
	if t.get("rushed", false):
		p += float(b.rushed)
	p += float(st.job.get("bug_chance_next", 0.0))
	return clampf(p, float(b.min), float(b.max))


func _bug_roll(t: Dictionary) -> void:
	var p := bug_chance(t)
	st.job.bug_chance_next = 0.0
	if rng.randf() >= p:
		return
	var b: Dictionary = D.b("bugs")
	if rng.randf() < float(b.caught_share):
		var card := make_task("bug", rng.randi_range(int(b.caught_points_min), int(b.caught_points_max)))
		card.caught = true
		var caught: Array = st.sprint.backlog.filter(func(c): return c.get("caught", false))
		if caught.size() >= int(b.caught_max):
			st.sprint.backlog.erase(caught[0])
			sim._toast(D.s("toasts.theo_fixed"))
		st.sprint.backlog.append(card)
		sim._toast(D.s("toasts.bug_caught"))
	else:
		st.quarter_counters.escaped_bugs = float(st.quarter_counters.escaped_bugs) + 1.0
		st.sprint.escapes = int(st.sprint.escapes) + 1
		var hf := make_task("bug", int(b.hotfix_points))
		hf.hotfix = true
		hf.title = D.s("tasks.hotfix_title") % String(t.title).left(21)
		add_committed_task(hf)
		sim._toast(D.s("toasts.bug_escaped"))


## `others`: tasks about to join the sprint that aren't in `st` yet, so their titles count as taken.
func make_task(type: String, points: int, title := "", others: Array = []) -> Dictionary:
	if title == "":
		title = _pick_title(type, others)
	return {"id": sim.next_id(), "title": title, "type": type, "points": points, "progress": 0.0, "rushed": false,
		"hotfix": false, "delivery_mult": 1.0, "eff_mult": 1.0, "done": false}


## A random title that no task in the sprint, the backlog or `others` has. Repeats only when every
## title of the type is taken. Always one rng draw: a clash steps to the next free title instead of
## drawing again, so seeded runs and the balance tables don't change (OIN-90).
func _pick_title(type: String, others: Array) -> String:
	var pool: Array = D.tasks.get(type, ["Task"])
	var start := rng.randi_range(0, pool.size() - 1)
	var taken := {}
	for list: Array in [st.sprint.tasks, st.sprint.backlog, others]:
		for t in list:
			taken[String(t.title)] = true
	for i in pool.size():
		var title := String(pool[(start + i) % pool.size()])
		if not taken.has(title):
			return title
	return String(pool[start])


func add_committed_task(t: Dictionary) -> void:
	if not sim.employed():
		return
	st.sprint.tasks.append(t)
	st.sprint.committed = float(st.sprint.committed) + float(t.points)


func pull_card(id: int) -> bool:
	for c in st.sprint.backlog:
		if int(c.id) == id:
			st.sprint.backlog.erase(c)
			add_committed_task(c)
			sim.changed.emit()
			return true
	return false


func hotfix_open() -> bool:
	for t in open_tasks():
		if t.get("hotfix", false):
			return true
	return false


# ---- sprints (GDD 3.2) ---------------------------------------------------------------
func expected_points() -> float:
	return float(D.level_info(sim.level()).expected) * float(sim.employer().get("expected_mult", 1.0))


func ramp_factor() -> float:
	return float(D.b("ramp.factor")) if int(st.job.sprints_at_employer) <= int(D.b("ramp.sprints")) else 1.0


func capacity() -> float:
	return expected_points() * ramp_factor()


## OIN-178: the team's estimate for the next sprint, with the new-job ramp that sprint will have.
## Cards that tell the player what to plan next use this, not this sprint's number.
func next_capacity() -> float:
	var n := int(st.job.sprints_at_employer) + 1
	return expected_points() * (float(D.b("ramp.factor")) if n <= int(D.b("ramp.sprints")) else 1.0)


## OIN-178: the share of this sprint the player was at work, (10 - days away) / 10, with no
## minimum. Every kind of leave counts, on the day it is taken (CareerModel._count_away_today).
## OIN-213: a light day after a burnout counts as leave.light_day_weight of a day away:
## (10 - a_s - 0.5 x l_s) / 10.
func sprint_share() -> float:
	return _share_of(int(st.sprint.away_days))


func _share_of(away: int) -> float:
	var light := float(D.b("leave.light_day_weight")) * int(st.sprint.light_days)
	return clampf((Sim.SPRINT_DAYS - away - light) / Sim.SPRINT_DAYS, 0.0, 1.0)


## OIN-178: the team's estimate for this sprint, lowered for days away. The sprint's own capacity
## includes the new-job ramp.
func sprint_target() -> float:
	return float(st.sprint.capacity) * sprint_share()


## OIN-178: the planned points the Sprint Review measures against, lowered for days away.
## A burnout running in a v2 save already cut `committed` for its remaining days (away_precut, see
## Sim._migrate_2_to_3), so those days lower only the sprint target here, never the plan twice.
## Leave that runs into a new sprint lowers it on sprint day 1 too: planning already shows the
## lowered estimate, and the review measures the plan against that day as well. That is the
## approved rule (committed_eff = committed x (10 - a_s - 0.5 x l_s) / 10); it is in the player's
## favour.
func committed_target() -> float:
	return float(st.sprint.committed) * _share_of(maxi(int(st.sprint.away_days) - int(st.sprint.away_precut), 0))


func _sprint_start() -> void:
	st.job.sprints_at_employer = int(st.job.sprints_at_employer) + 1
	st.job.ramp_q.append(ramp_factor())
	var old: Dictionary = st.sprint
	var carry: Array = []
	for t in old.get("tasks", []):
		if not t.done:
			carry.append(t)
	var extra: Array = old.get("backlog", []).filter(func(c): return c.get("caught", false) or c.get("keep", false))
	st.sprint = sim._empty_sprint()
	st.sprint.active = true
	st.sprint.capacity = capacity()
	st.sprint.tasks = carry
	st.sprint.pip_sprint = bool(st.job.pip.active)
	if st.sprint.pip_sprint:
		st.sprint.pip_escapes_start = st.quarter_counters.escaped_bugs
		_pip_help()
	var cards := _planning_cards(extra)
	cards.append_array(extra)
	sim.push_modal({"type": "planning", "cards": cards, "carry_points": _sum_points(carry), "capacity": st.sprint.capacity})
	if sim.has_flag("mentor"):
		sim.work_week._add_mentor_meeting()


## OIN-178: Marisol takes a meeting off each week of a plan sprint. This week's meetings were
## placed just before the sprint started, so drop the extra one now; next week's placement reads
## the new count.
func _pip_help() -> void:
	var delta := int(D.b("pip.help_meetings_delta"))
	if delta == 0:
		return
	st.meeting_mods.append({"value": delta, "until_day": int(st.day) + Sim.SPRINT_DAYS - 1})
	var slots: Array = st.job.meeting_slots
	while slots.size() > sim.meetings_per_week():
		slots.pop_back()


func _sum_points(arr: Array) -> float:
	var s := 0.0
	for t in arr:
		s += float(t.points)
	return s


## `extra`: backlog cards kept from the last sprint, listed on the same sheet.
func _planning_cards(extra: Array) -> Array:
	var p: Dictionary = D.b("planning")
	var share: Dictionary = p.share.duplicate()
	if sim.debt() >= float(p.debt_high_at):
		share.feature = float(share.feature) - (float(p.debt_share_high) - float(share.debt))
		share.debt = float(p.debt_share_high)
	if sim.level() < int(p.design_level):
		share.feature = float(share.feature) + float(share.design)
		share.design = 0.0
	var sizes: Array = D.level_info(sim.level()).card_sizes
	var cards: Array = []
	for i in int(p.cards):
		var r := rng.randf()
		var type := "feature"
		var acc := 0.0
		for k in ["feature", "bug", "debt", "design", "chore"]:
			acc += float(share[k])
			if r < acc:
				type = k
				break
		var pts := int(sizes[rng.randi_range(0, sizes.size() - 1)])
		cards.append(make_task(type, pts, "", cards + extra))
	if not st.career.first_sprint_done:
		st.career.first_sprint_done = true
		var has_bug := false
		for c in cards:
			if c.type == "bug":
				has_bug = true
		if not has_bug:
			cards[cards.size() - 1] = make_task("bug", int(sizes[0]), "", cards + extra)
	# Staff Project (GDD 3.5).
	var sp: Dictionary = D.b("promotion.staff_project")
	if sim.level() == int(sp.level) and sim.skill("arc") >= int(sp.arc_min) and not st.career.staff_project_done:
		var already := false
		for t in st.sprint.tasks:
			if t.get("staff_project", false):
				already = true
		if not already:
			var t := make_task(String(sp.type), int(sp.points), String(sp.title))
			t.delivery_mult = float(sp.delivery_mult)
			t.staff_project = true
			cards.push_front(t)
	return cards


func _resolve_planning(commit: Array) -> bool:
	var m := sim.current_modal()
	var chosen: Array = []
	var total := float(m.carry_points)
	for c in m.cards:
		if commit.has(int(c.id)):
			chosen.append(c)
			total += float(c.points)
	if not planning_valid(m, chosen.size(), total):
		return false
	st.sprint.tasks.append_array(chosen)
	st.sprint.committed = total
	st.sprint.backlog = m.cards.filter(func(c): return not commit.has(int(c.id)))
	st.sprint.active_task = int(st.sprint.tasks[0].id) if not st.sprint.tasks.is_empty() else -1
	return true


## The whole-point targets a planning card shows: what the team expects, and the least and most the
## player can plan. The exact capacity stays in the rules. Screens read targets from here only, so
## a rule that lowers them changes one place (OIN-168).
func planning_targets(m: Dictionary) -> Dictionary:
	var cap := float(m.capacity) * sprint_share()
	return {"about": roundi(cap), "min": ceili(cap * float(D.b("planning.commit_min")) - 0.001),
		"max": floori(cap * float(D.b("planning.commit_max")) + 0.001)}


## Commit must be 50-150% of capacity (GDD 3.2). Carry-over can't be uncommitted, so if it
## alone exceeds 150% you may start with no new cards; if all cards can't reach 50%, take all.
func planning_valid(m: Dictionary, chosen_count: int, total: float) -> bool:
	var cap := float(m.capacity) * sprint_share()
	if total > cap * float(D.b("planning.commit_max")) + 0.001 and chosen_count > 0:
		return false
	if total < cap * float(D.b("planning.commit_min")) - 0.001 and chosen_count < m.cards.size():
		return false
	return true


func _sprint_review() -> void:
	var sp: Dictionary = st.sprint
	var sr: Dictionary = D.b("sprint_review")
	# OIN-178: days away lower the planned points. A sprint spent fully away has no target, so
	# it neither earns nor costs Reputation.
	var target := committed_target()
	var ratio := float(sp.delivered) / maxf(target, 0.01)
	var rep_delta := 0.0
	if target < 0.01:
		ratio = 1.0
	elif ratio >= float(sr.good_ratio):
		rep_delta = float(sr.rep_good)
		if float(sp.committed) > float(sp.capacity) + 0.001:
			rep_delta += float(sr.rep_overcommit_bonus)
	elif ratio < float(sr.ok_ratio):
		rep_delta = float(sr.rep_bad)
	sim.add_rep(rep_delta)
	var pay := take_home_per_sprint()
	sim.add_money(pay)
	st.quarter_counters.committed_points = float(st.quarter_counters.committed_points) + float(sp.committed)
	st.job.sprints_this_quarter_here = int(st.job.sprints_this_quarter_here) + 1
	st.job.level_sprints_q = int(st.job.level_sprints_q) + 1
	var mentor_note := ""
	if sim.has_flag("mentor"):
		var low := sim.lowest_skill()
		var mxp := float(D.b("mentor.sprint_review_xp"))
		sim.add_xp(low, mxp)
		mentor_note = D.s("sprint_review.mentor_note") % [int(mxp), D.s("skills." + low)]
	sim.push_modal({"type": "sprint_review", "delivered": float(sp.delivered), "committed": target,
		"capacity": sprint_target(), "away_days": int(sp.away_days), "ratio": ratio, "rep": rep_delta, "pay": pay, "note": mentor_note})
	if sp.pip_sprint:
		sim.career_model._pip_review()
	sp.active = false


func take_home_per_sprint() -> float:
	return float(st.job.salary) / float(D.b("pay.periods_per_year")) * float(D.b("pay.take_home"))


## An event's add_task effect (docs/EVENTS.md). Moved from EventEngine (OIN-253).
func _add_task(v: Dictionary) -> void:
	if not sim.employed():
		return
	var t := sim.make_task(String(v.type), int(v.points), String(v.get("title_key", "")))
	t.hotfix = bool(v.get("hotfix", false))
	t.delivery_mult = float(v.get("delivery_mult", 1.0))
	if v.has("on_complete"):
		t.on_complete = v.on_complete
	if v.has("on_quarter_end_unfinished"):
		t.on_quarter_end_unfinished = v.on_quarter_end_unfinished
	if v.get("committed", false) and st.sprint.active:
		sim.add_committed_task(t)
	else:
		t.keep = true
		st.sprint.backlog.append(t)
