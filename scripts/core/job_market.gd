## The job market (GDD 3.7): postings, the Job Board, interviews, offers, counter-offers and
## switching employer. Moved out of sim.gd (OIN-53); Sim forwards its public API here.
class_name JobMarket
extends SimModel


func interview_chance(posting: Dictionary) -> float:
	var base := interview_base(posting)
	var thr := interview_threshold(posting)
	var noise := int(D.b("jobs.noise"))
	var hits := 0
	for n in range(-noise, noise + 1):
		if base + n >= thr:
			hits += 1
	return float(hits) / float(2 * noise + 1)


func interview_base(posting: Dictionary) -> float:
	var j: Dictionary = D.b("jobs")
	var avg := 0.0
	for s in posting.skills:
		avg += sim.skill(s)
	avg /= maxf(posting.skills.size(), 1)
	var score := float(j.interview_base) + float(j.per_skill) * avg + float(j.per_clout) * sim.clout()
	if sim.has_flag("resume_ready"):
		score += float(j.resume_ready)
	if int(st.career.get("laid_off_until", -1)) > sim.quarter_abs():
		score += float(j.laid_off)
	if _hopper_penalty_applies():
		score += float(j.job_hopper)
	return score + float(posting.get("threshold_mod", 0))


## OIN-27 2a: the job-hopper interview penalty applies only while employed (by default).
func _hopper_penalty_applies() -> bool:
	if int(st.career.get("job_hopper_until", -1)) <= sim.quarter_abs():
		return false
	return sim.employed() or bool(D.b("jobs").get("job_hopper_applies_unemployed", true))


## OIN-27 2c: the posting's active interview modifiers, for the Job Board card.
func posting_modifiers(posting: Dictionary) -> Array:
	var j: Dictionary = D.b("jobs")
	var out: Array = []
	if sim.has_flag("resume_ready"):
		out.append(D.s("jobs.mod_resume") % int(j.resume_ready))
	if int(st.career.get("laid_off_until", -1)) > sim.quarter_abs():
		out.append(D.s("jobs.mod_laid_off") % int(j.laid_off))
	if _hopper_penalty_applies():
		out.append(D.s("jobs.mod_hopper") % int(j.job_hopper))
	var tm := int(round(float(posting.get("threshold_mod", 0))))
	if tm != 0:
		out.append(D.s("jobs.mod_recruiter" if posting.get("recruiter", false) else "jobs.mod_lower") % tm)
	return out


func interview_threshold(posting: Dictionary) -> float:
	var emp: Dictionary = D.employers[posting.employer_id]
	return float(emp.interview_threshold) + float(D.b("jobs.per_level")) * (int(posting.level) - 1)


func _make_posting(employer_id: String, lvl: int, threshold_mod := 0.0, recruiter := false) -> Dictionary:
	var emp: Dictionary = D.employers[employer_id]
	var base := float(D.level_info(lvl).base_salary) * float(emp.salary_mult)
	return {"id": sim.next_id(), "employer_id": employer_id, "tier": emp.tier, "level": lvl, "skills": emp.posting_skills,
		"threshold_mod": threshold_mod, "applied": false, "recruiter": recruiter,
		"salary_lo": base, "salary_hi": base * (1.0 + float(D.b("jobs.offer_spread")))}


func _refresh_postings() -> void:
	var postings: Array = []
	var ids := ["pebblebyte", "harborline", "omnistack"]
	if sim.employed():
		var cur: String = st.job.employer_id
		var lvl := sim.level()
		var lplus := lplus1_eligible()
		var slots := 0
		if lplus and lvl < int(D.b("max_level")):
			slots = 2 if sim.clout() >= float(D.b("jobs.lplus1_clout")) else 1
		# OIN-27 3: one posting per other tier; the current employer never appears.
		var others: Array = ids.filter(func(id): return id != cur)
		var up: Array = []
		while up.size() < mini(slots, others.size()):
			var id: String = others[rng.randi_range(0, others.size() - 1)]
			if not up.has(id):
				up.append(id)
		for id in others:
			postings.append(_make_posting(id, lvl + (1 if up.has(id) else 0)))
	else:
		var lvl := int(st.career.last_level)
		for id in ids:
			postings.append(_make_posting(id, lvl))
		if int(st.employment.unemployed_weeks) >= int(D.b("jobs.unemployed_lower_after_weeks")):
			# OIN-25: the lower posting is at a fixed employer when one is set, else a random tier.
			var lid := String(D.b("jobs").get("unemployed_lower_employer", ""))
			if lid == "" or not D.employers.has(lid):
				if lid != "":
					push_warning("jobs.unemployed_lower_employer: unknown employer '%s'" % lid)
				lid = ids[rng.randi_range(0, 2)]
			var low := _make_posting(lid, maxi(1, lvl - 1), -float(D.b("jobs.unemployed_lower_threshold")))
			low["lower"] = true
			# OIN-27 2b: the lower posting's pass chance is never below the floor.
			var floor_c := float(D.b("jobs").get("lower_posting_min_chance", 0.0))
			var guard := 0
			while interview_chance(low) < floor_c and guard < 200:
				low.threshold_mod = float(low.threshold_mod) + 1.0
				guard += 1
			postings.append(low)
	st.job_market.postings = postings


## L+1 postings: every promotion requirement met except quarters, and quarters >= min - 1.
func lplus1_eligible() -> bool:
	if int(st.career.get("job_hopper_until", -1)) > sim.quarter_abs():
		return false
	var cl := sim.promotion_checklist()
	if cl.is_empty():
		return false
	var need_q := maxi(int(D.level_info(sim.level()).min_quarters) + int(sim.employer().get("promo_quarters_mod", 0)), 1)
	for c in cl:
		if c.key == "quarters":
			if int(st.job.quarters_at_level) < need_q - 1:
				return false
		elif not c.met:
			return false
	return true


## OIN-130 option B: the recruiter never adds a card. It boosts one unapplied card already
## on the board (not the employer, not the lower card, not already boosted). Board size is fixed.
func add_recruiter_posting(threshold_mod: float) -> void:
	var cur: String = String(st.job.employer_id) if sim.employed() else ""
	var candidates: Array = []
	for p in st.job_market.postings:
		if String(p.employer_id) == cur or bool(p.get("applied", false)) or bool(p.get("recruiter", false)):
			continue
		if _is_lower_posting(p):
			continue
		candidates.append(p)
	if candidates.is_empty():
		sim._toast(D.s("jobs.recruiter_nothing_new"))
		return
	var card: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
	card.recruiter = true
	card.threshold_mod = maxf(float(card.get("threshold_mod", 0.0)), threshold_mod)


## The unemployed "lower level" card. Saves from before OIN-136 have no `lower` marker, so a
## non-recruiter card with a non-zero threshold_mod also counts: regular cards have 0, and
## posting_modifiers already labels exactly that case "Lower level".
func _is_lower_posting(p: Dictionary) -> bool:
	if p.has("lower"):
		return bool(p.lower)
	return not bool(p.get("recruiter", false)) and float(p.get("threshold_mod", 0.0)) != 0.0


func _open_job_board(context: String) -> void:
	st.day_state.job_board_pending = true
	sim.push_modal({"type": "job_board", "context": context})


func _resolve_job_board(m: Dictionary, answer: Dictionary) -> bool:
	st.modals.pop_front()
	st.day_state.job_board_pending = false
	var pid := int(answer.get("apply", -1))
	var posting := {}
	for p in st.job_market.postings:
		if int(p.id) == pid and not p.applied:
			posting = p
	var applied := not posting.is_empty()
	if applied:
		posting.applied = true
		var within := int(D.b("jobs.interview_within_days"))
		var d := int(st.day) + rng.randi_range(1, within)
		var b := rng.randi_range(0, 2)
		st.job_market.interviews.append({"key": "%d:%d" % [d, b], "posting": posting})
		sim._toast("Interview booked. It shows as a 'Dentist appointment'.")
	match String(m.get("context", "")):
		"day":
			if applied:
				st.day_state.block_used = true
		"evening":
			if applied:
				sim.action_tray._finish_evening(float(D.b("evening.job_search.decay")))
		"weekend":
			if applied:
				st.weekend.block = int(st.weekend.block) + 1
	return true


func _interview_block() -> void:
	var key := "%d:%d" % [int(st.day), int(st.block)]
	for iv in st.job_market.interviews.duplicate():
		if iv.key != key:
			continue
		st.job_market.interviews.erase(iv)
		var p: Dictionary = iv.posting
		var noise := int(D.b("jobs.noise"))
		var score := interview_base(p) + rng.randi_range(-noise, noise)
		var passed := score >= interview_threshold(p)
		var emp_name: String = D.employers[p.employer_id].name
		sim.push_modal({"type": "interview_result", "passed": passed, "employer": emp_name, "level": int(p.level)})
		if passed:
			var emp: Dictionary = D.employers[p.employer_id]
			var salary := float(D.level_info(int(p.level)).base_salary) * float(emp.salary_mult) * (1.0 + rng.randf_range(0, float(D.b("jobs.offer_spread"))))
			st.job_market.offer = {"employer_id": p.employer_id, "level": int(p.level), "salary": salary,
				"expires_day": int(st.day) + int(D.b("jobs.offer_days"))}
			sim.push_modal({"type": "offer"})


## GDD 3.7: no counter-offer from this employer in the last 4 quarters (Q-4 is allowed again, OIN-27 4).
func can_counter_offer() -> bool:
	return sim.employed() and sim.rep() >= float(D.b("jobs.counter_rep_min")) and not sim.has_flag("flight_risk") \
		and int(st.job.get("counter_offer_quarter", -99)) <= sim.quarter_abs() - int(D.b("jobs.counter_quarters"))


func _resolve_offer(decision: String) -> void:
	var offer = st.job_market.offer
	if offer == null:
		return
	match decision:
		"accept":
			if can_counter_offer() and rng.randf() < float(D.b("jobs.counter_chance")):
				st.job.counter_offer_quarter = sim.quarter_abs()
				events.push_event("EV_JOB_COUNTER_OFFER", true)
			else:
				accept_switch()
		"decline":
			st.job_market.offer = null


func accept_switch() -> void:
	var offer = st.job_market.offer
	if offer == null:
		return
	st.job_market.offer = null
	var start := int(st.day) + 1
	while start % 10 != 0:
		start += 1
	if sim.employed() and sim.sprint_day() >= 9:
		start += 10
	st.job_market.pending_switch = {"offer": offer, "start_day": start}
	var emp_name: String = D.employers[offer.employer_id].name
	sim.push_modal({"type": "info", "title": "Offer accepted", "portrait": "recruiter",
		"text": "You start at %s on day 1 of the next sprint." % emp_name})


func cancel_offer_counter() -> void:
	st.job_market.offer = null
	sim.set_flag("flight_risk")


func _do_switch(offer: Dictionary) -> void:
	var was_employed := sim.employed()
	if was_employed and sim.quarter_abs() - int(st.job.joined_quarter) < int(D.b("jobs.job_hopper_if_left_within_quarters")):
		st.career.job_hopper_until = sim.quarter_abs() + int(D.b("jobs.job_hopper_quarters"))
	var old_level := sim.level()
	var keep_q := int(st.job.get("quarters_at_level", 0))
	sim.career_model._start_job(String(offer.employer_id), int(offer.level), float(offer.salary), false)
	st.job.quarters_at_level = keep_q if int(offer.level) == old_level else 0
	st.career.last_level = int(offer.level)
	sim.clear_flag("flight_risk")
	st.quarter_counters = sim._empty_quarter_counters()
	st.sprint = sim._empty_sprint()
	st.employment.unemployed_weeks = 0
	st.employment.overdraft_weeks = 0
	st.job.oncall_this_week = false
	_refresh_postings()
	var emp: Dictionary = D.employers[offer.employer_id]
	sim.push_modal({"type": "info", "title": "First day at %s" % emp.name, "portrait": "newhire",
		"text": "Welcome, %s! Salary: %s a year." % [D.level_info(int(offer.level)).title, D.money(float(offer.salary))]})
