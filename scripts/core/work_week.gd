## The work week (GDD 3.6, career): on-call weeks and night rolls, meetings and the standup.
## Moved out of week_cycle.gd and sim.gd (OIN-253, ARCHITECTURE.md §11.5 PR 2). Career rules: only
## career code calls in here. Sim forwards its public API here.
class_name WorkWeek
extends SimModel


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


# ---- standup (OIN-25, OIN-27, OIN-248) ------------------------------------------------
## OIN-27 5a / OIN-25: the standup sheet still opens on an interview day, the first day of an
## on-call week, sprint day 1, a day with a scheduled or chained event, and during a PIP.
func _standup_must_show() -> bool:
	if on_call() and sim.weekday() == 0:
		return true
	if sim.sprint_day() == 1 or bool(st.job.pip.get("active", false)):
		return true
	if events.has_event_due_today():
		return true
	for iv in st.job_market.interviews:
		if int(String(iv.key).get_slice(":", 0)) == int(st.day):
			return true
	return false


## OIN-248: what the standup calls today's meetings: the booked turns plus today's meeting cards.
func standup_meetings() -> int:
	return meetings_on_day(int(st.day)) + events.meeting_cards_due_today()


## OIN-27 5a: the toast text shown when the standup is auto-dismissed.
func standup_badges() -> String:
	var parts: Array = []
	if on_call():
		parts.append(D.s("pacing.on_call"))
	var mt := standup_meetings()
	if mt <= 0:
		parts.append(D.s("pacing.no_meetings"))
	else:
		parts.append(D.s("pacing.meetings" if mt == 1 else "pacing.meetings_plural") % mt)
	return D.s("pacing.standup_toast") % ", ".join(parts)
