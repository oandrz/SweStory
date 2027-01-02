## The action tray (GDD 1.4, 6.2): which day, evening and weekend actions are offered, and what
## each one does. Moved out of sim.gd (OIN-53); Sim forwards available_actions() and act() here.
class_name ActionTray
extends SimModel


## Returns the tray for the current stage: [{id, label, enabled, reason, energy, stress, money, mode}].
func available_actions() -> Array:
	var out: Array = []
	if not st.modals.is_empty():
		return out
	match st.stage:
		"block_action":
			var kind: String = st.day_state.block_kind
			if kind == "meeting":
				out.append(_act_entry("meeting", true, "", "meeting"))
			elif kind == "interview":
				out.append(_act_entry("interview", true, "", "meeting"))
			elif kind.begins_with("forced_"):
				out.append(_act_entry(kind.trim_prefix("forced_"), true, "", "meeting"))
			elif kind == "unemployed":
				for id in ["job_search", "learn", "side_project", "rest", "walk"]:
					out.append(_day_entry(id))
			else:
				for id in day_tray_order():
					out.append(_day_entry(id))
		"evening":
			var fe = st.day_state.forced_evening
			if fe != null:
				var fid: String = fe if fe is String else String(fe.action)
				out.append(_act_entry("forced_evening", true, "", "evening", fid))
			else:
				for id in ["go_home", "overtime", "study", "hang_out", "job_search"]:
					out.append(_evening_entry(id))
		"weekend_action":
			for id in ["rest", "study", "social", "side_project", "blog_post", "job_search", "treat"]:
				out.append(_weekend_entry(id))
	return out


## Day tray order (GDD 6.2): matching work action first, then support actions.
func day_tray_order() -> Array:
	var first := "code"
	var t := sim.active_task()
	if not t.is_empty():
		match String(t.type):
			"bug": first = "fix_bug"
			"debt": first = "refactor"
			"design": first = "design_doc"
	var order := [first]
	for id in ["code", "fix_bug", "refactor", "design_doc", "review", "help", "learn", "coffee", "walk"]:
		if not order.has(id):
			order.append(id)
	return order


func _act_entry(id: String, enabled: bool, reason: String, mode: String, sub := "") -> Dictionary:
	var label_id := sub if sub != "" else id
	var conf: Dictionary = D.b("actions." + id, {}) if D.balance.actions.has(id) else {}
	return {"id": id, "sub": sub, "label": D.s("actions.%s.label" % label_id, label_id.capitalize()),
		"tip": D.s("actions.%s.tip" % label_id, ""), "enabled": enabled, "reason": reason, "mode": mode,
		"energy": conf.get("energy", 0), "stress": conf.get("stress", 0), "money": conf.get("money", 0)}


func _day_entry(id: String) -> Dictionary:
	var e := _act_entry(id, true, "", "day")
	var conf: Dictionary = D.balance.actions.get(id, {})
	if conf.has("unlock") and sim.level() < int(conf.unlock):
		e.enabled = false
		e.reason = D.s("disabled.locked_level") % int(conf.unlock)
		return e
	if conf.get("work", false) and id != "refactor":
		if sim.find_task_for(conf.types).is_empty():
			e.enabled = false
			e.reason = D.s("disabled.no_task") % D.s("task_types." + String(conf.types[0])).to_lower()
			return e
	if id == "rest":
		e.stress = D.b("actions.rest_unemployed.stress")
	if float(conf.get("energy", 0)) < 0 and sim.energy() < float(D.b("energy.min_to_work")):
		e.enabled = false
		e.reason = D.s("disabled.tired")
	return e


func _evening_entry(id: String) -> Dictionary:
	var e := _act_entry(id, true, "", "evening")
	var conf: Dictionary = D.balance.evening.get(id, {})
	e.energy = conf.get("energy", 0)
	e.stress = conf.get("stress", 0)
	e.money = conf.get("money", 0)
	match id:
		"overtime":
			if sim.open_tasks().is_empty():
				e.enabled = false
				e.reason = D.s("disabled.no_open_task")
			elif sim.energy() < float(D.b("energy.min_to_work")):
				e.enabled = false
				e.reason = D.s("disabled.tired")
		"study":
			if sim.energy() < float(D.b("energy.min_to_work")):
				e.enabled = false
				e.reason = D.s("disabled.tired")
		"hang_out":
			if sim.overdrawn():
				e.enabled = false
				e.reason = D.s("disabled.overdraft")
			elif st.day_state.hangout_this_week:
				e.enabled = false
				e.reason = D.s("disabled.once_week")
	return e


func _weekend_entry(id: String) -> Dictionary:
	var e := _act_entry(id, true, "", "weekend")
	var conf: Dictionary = D.balance.weekend.get(id, {})
	e.stress = conf.get("stress", 0)
	e.money = conf.get("money", 0)
	match id:
		"social":
			if sim.overdrawn():
				e.enabled = false
				e.reason = D.s("disabled.overdraft")
		"blog_post":
			if st.weekend.blog_done:
				e.enabled = false
				e.reason = D.s("disabled.once_weekend")
		"treat":
			if sim.overdrawn():
				e.enabled = false
				e.reason = D.s("disabled.overdraft")
			elif available_treats().is_empty():
				e.enabled = false
				e.reason = D.s("disabled.no_treat")
	return e


func available_treats() -> Array:
	var out: Array = []
	for t in D.shop.treats:
		if sim.money() < float(t.price):
			continue
		if int(t.blocks) > int(st.weekend.blocks) - int(st.weekend.block):
			continue
		if int(t.per_quarter) > 0 and int(st.inventory.treats_used_quarter) >= int(t.per_quarter):
			continue
		out.append(t)
	return out


func action_enabled(id: String) -> bool:
	for a in available_actions():
		if a.id == id:
			return a.enabled
	return false


## Performs a tray action. params: {skill, course} for learn/study, {treat} for treats.
func act(id: String, params: Dictionary = {}) -> bool:
	if not st.modals.is_empty():
		return false
	var entry := {}
	for a in available_actions():
		if a.id == id:
			entry = a
	if entry.is_empty() or not entry.enabled:
		return false
	match st.stage:
		"block_action":
			_do_day_action(id, params)
			st.day_state.last_action = id
			if not st.day_state.get("job_board_pending", false):
				st.day_state.block_used = true
		"evening":
			_do_evening_action(id, params)
		"weekend_action":
			_do_weekend_action(id, params)
	sim.advance()
	return true


# ---- day actions -------------------------------------------------------------------------
func _do_day_action(id: String, params: Dictionary) -> void:
	var conf: Dictionary = D.balance.actions.get(id, {})
	match id:
		"code", "fix_bug", "design_doc":
			sim.sprint_model._work(id, conf.types, 1.0, true)
		"refactor":
			if sim.find_task_for(conf.types).is_empty():
				sim._apply_cost(conf)
				sim._grant_xp(conf.get("xp", {}))
				sim.add_debt(float(conf.no_task_debt))
			else:
				sim.sprint_model._work(id, conf.types, 1.0, true)
		"review":
			sim._apply_cost(conf)
			sim._grant_xp(conf.xp)
			st.quarter_counters.reviews += 1
			if rng.randf() < float(conf.catch_chance):
				sim.add_rep(float(conf.catch_rep))
				sim._toast(D.s("toasts.review_catch"))
		"help":
			sim._apply_cost(conf)
			sim._grant_xp(conf.xp)
			st.quarter_counters.helps += 1
			_consume_forced_block()
		"learn":
			sim._apply_cost(conf)
			var course := _use_course(params)
			sim.add_xp(String(params.get("skill", sim.lowest_skill())), float(conf.learn_xp), true, course)
			st.quarter_counters.learn_blocks += 1
		"coffee":
			st.day_state.coffees_today = int(st.day_state.coffees_today) + 1
			if int(st.day_state.coffees_today) <= int(conf.full_uses):
				sim.add_energy(sim.item_effect("coffee_energy", float(conf.energy), true))
				sim.add_stress(float(conf.stress))
			else:
				sim.add_energy(float(conf.reduced_energy))
				sim.add_stress(float(conf.reduced_stress))
		"walk":
			sim._apply_cost(conf)
		"rest":
			sim.add_stress(float(D.b("actions.rest_unemployed.stress")))
		"side_project":
			_side_project()
		"meeting":
			_meeting()
		"interview":
			sim.job_market_model._interview_block()
		"job_search":
			sim.job_market_model._open_job_board("day")


func _use_course(params: Dictionary) -> bool:
	if params.get("course", false) and int(st.inventory.course_charges) > 0:
		st.inventory.course_charges = int(st.inventory.course_charges) - 1
		return true
	return false


func _meeting() -> void:
	var conf: Dictionary = D.b("actions.meeting")
	sim.add_energy(float(conf.energy))
	sim.add_stress(sim.item_effect("meeting_stress", float(conf.stress), true))
	sim._grant_xp(conf.xp)
	var mac := float(st.day_state.meeting_also_code)
	if mac > 0:
		var t := sim.find_task_for(["feature", "chore"])
		if not t.is_empty():
			sim.sprint_model._progress_task(t, sim.efficiency_for(t, sim.energy()) * mac)


func _side_project() -> void:
	var conf: Dictionary = D.b("weekend.side_project")
	sim._grant_xp(conf.xp)
	st.career.side_project_blocks = int(st.career.side_project_blocks) + 1
	if int(st.career.side_project_blocks) % int(conf.clout_every) == 0:
		sim.add_clout(1)
		sim._toast(D.s("toasts.side_project"))


## The player attends the help session booked for this turn. If it was the last one still to come,
## the reward is paid now.
func _consume_forced_block() -> void:
	var now := int(st.day) * 3 + int(st.block)
	var key := "%d:%d" % [int(st.day), int(st.block)]
	for booked in st.forced_blocks.filter(func(fb): return fb.key == key):
		var group: int = booked.group
		for r in st.forced_rewards:
			if r.group == group:
				r.attended = true
		# One missed earlier today is over too, so it doesn't hold the reward back.
		st.forced_blocks = st.forced_blocks.filter(func(fb): return fb.group != group or _turn_of(fb.key) > now)
		_settle_sessions(group)


## OIN-217, every morning: sessions missed up to yesterday are off the calendar by now
## (Sim._expire_timed), so a group whose last one was missed is settled here.
func settle_missed_sessions() -> void:
	for r in st.forced_rewards.duplicate():
		_settle_sessions(int(r.group))


## Once a group has no sessions left: the full reward if the player attended at least one, or a
## message if they attended none (OIN-234). Either way nothing stays in forced_rewards.
func _settle_sessions(group: int) -> void:
	if st.forced_blocks.any(func(fb): return fb.group == group):
		return
	var done: Array = st.forced_rewards.filter(func(r): return r.group == group)
	st.forced_rewards = st.forced_rewards.filter(func(r): return r.group != group)
	for r in done:
		if r.attended:
			events.apply_effects(r.effects, {})
			sim._toast(D.s("events.buddy_toast"))
		else:
			sim._toast(D.s("events.sessions_missed_toast"))


func _turn_of(key: String) -> int:
	return int(key.get_slice(":", 0)) * 3 + int(key.get_slice(":", 1))


# ---- evening actions ---------------------------------------------------------------------
func _do_evening_action(id: String, params: Dictionary) -> void:
	var ev_conf: Dictionary = D.b("evening")
	var action := id
	var fe = st.day_state.forced_evening
	var fixed_xp := -1.0
	var free := false
	if id == "forced_evening":
		if fe is String:
			action = fe
		else:
			action = String(fe.action)
			fixed_xp = float(fe.get("xp", -1))
			free = bool(fe.get("free", false))
			if fe.has("skill"):
				params = {"skill": fe.skill}
	var decay := 5.0
	match action:
		"go_home", "resume":
			decay = float(ev_conf.go_home.decay)
		"overtime":
			var c: Dictionary = ev_conf.overtime
			var t := sim.active_task()
			if t.is_empty():
				var ot := sim.open_tasks()
				t = ot[0] if not ot.is_empty() else {}
			if not t.is_empty():
				sim.sprint_model._progress_task(t, sim.efficiency_for(t, sim.energy()))
				sim._grant_xp({_skill_key_for(String(t.type)): float(c.xp)})
			sim.add_energy(float(c.energy))
			sim.add_stress(float(c.stress))
			st.day_state.overtime_tonight = true
			decay = float(c.decay)
		"study":
			var c: Dictionary = ev_conf.study
			sim.add_energy(float(c.energy))
			sim.add_stress(float(c.stress))
			var course := _use_course(params)
			sim.add_xp(String(params.get("skill", sim.lowest_skill())), fixed_xp if fixed_xp > 0 else float(c.learn_xp), true, course)
			decay = float(c.decay)
		"hang_out":
			var c: Dictionary = ev_conf.hang_out
			sim.add_stress(float(c.stress))
			if not free:
				sim.add_money(float(c.money))
				st.day_state.hangout_this_week = true
			sim._grant_xp(c.xp)
			decay = float(c.decay)
		"job_search":
			sim.job_market_model._open_job_board("evening")
			return
	_finish_evening(decay)


func _finish_evening(decay: float) -> void:
	sim.add_stress(-decay)
	if sim.stress() >= float(D.b("stress.burnout_at")):
		sim.career_model._start_burnout()
	st.block = 3
	st.stage = "day_end"


# ---- weekend actions ---------------------------------------------------------------------
func _do_weekend_action(id: String, params: Dictionary) -> void:
	var w: Dictionary = D.b("weekend")
	var used := 1
	match id:
		"rest":
			sim.add_stress(float(w.rest.stress))
		"study":
			sim.add_stress(float(w.study.stress))
			sim.add_xp(String(params.get("skill", sim.lowest_skill())), float(w.study.learn_xp), true, _use_course(params))
		"social":
			sim.add_stress(float(w.social.stress))
			sim.add_money(float(w.social.money))
			sim._grant_xp(w.social.xp)
		"side_project":
			_side_project()
		"blog_post":
			sim.add_stress(float(w.blog_post.stress))
			sim._grant_xp(w.blog_post.xp)
			sim.add_clout(float(w.blog_post.clout))
			st.weekend.blog_done = true
		"job_search":
			sim.job_market_model._open_job_board("weekend")
			return
		"treat":
			var tid: String = params.get("treat", "")
			var treat := {}
			for t in available_treats():
				if t.id == tid or tid == "":
					treat = t
					break
			if treat.is_empty():
				return
			sim.add_money(-float(treat.price))
			sim.add_stress(float(treat.stress))
			used = int(treat.blocks)
			if int(treat.per_quarter) > 0:
				st.inventory.treats_used_quarter = int(st.inventory.treats_used_quarter) + 1
	st.weekend.block = int(st.weekend.block) + used


func _skill_key_for(task_type: String) -> String:
	match task_type:
		"bug": return "dbg"
		"design": return "arc"
		"debt": return "cod"
	return "cod"
