## Data-driven event system (GDD 3.10). Events live in res://data/events/*.json.
## Conditions, occurrence rules and effects are interpreted here; the key lists below are
## also the schema used by tools/validate_events.gd.
class_name EventEngine
extends RefCounted

const EVENT_KEYS := ["id", "category", "tags", "title", "text", "portrait", "weight", "weight_formula",
	"cooldown_days", "limit", "scheduled", "conditions", "choices"]
const CHOICE_KEYS := ["text", "uses_block", "check", "result", "outcomes"]
const OUTCOME_KEYS := ["chance", "if", "else", "text", "effects"]
const CONDITION_KEYS := ["level_min", "level_max", "tier", "weekday", "weekday_in", "block",
	"sprint_day", "sprint_day_min", "sprint_day_max", "quarter_day", "days_at_employer_gte",
	"stress_gte", "energy_lt", "rep_gte", "debt_gte", "clout_gte", "meetings_per_week_gte",
	"on_call", "active_task_type", "has_meeting_today", "hotfix_open", "tasks_completed_sprint_gte",
	"days_since_task_completed_lte", "task_completed_sprint_points_gte",
	"delivered_ratio_lt", "behind_pace", "flags_all", "flags_none", "days_since_flag_gte", "hook",
	"skill_gte"]
const EFFECT_KEYS := ["energy", "stress", "money", "rep", "clout", "debt", "xp", "next_morning_energy",
	"set_next_morning_energy", "task_progress", "task_rushed", "task_efficiency_mult", "bug_chance_next",
	"add_task", "remove_active_task", "swap_task_out", "complete_hotfix", "bonus_blocks", "skip_blocks",
	"skip_days", "force_evening", "forced_blocks", "consume_weekend_block", "meeting_to_action",
	"meeting_also_code", "meetings_per_week_delta", "set_flags", "clear_flags", "expires_days", "modifier",
	"perf_bonus", "collab", "reviews", "incidents_caused", "escaped_bugs", "escaped_bugs_team",
	"extra_oncall_week", "salary_mult", "threshold_mod", "open_screen", "state", "chain", "hook"]
const LIMIT_PERIODS := ["sprint", "quarter", "year", "employer", "game"]  # the GDD also lists "flag", not built yet (OIN-77)
const PORTRAITS := ["player", "marisol", "benji", "odessa", "rin", "theo", "callum", "null", "pager", "recruiter", "newhire", "?"]
const SKILL_KEYS := ["cod", "dbg", "arc", "com", "ldr"]
const CONDITION_HOOKS := ["theo_oncall_next_week"]
const EFFECT_HOOKS := ["mentor", "flaky_retry"]
const STATES := ["layoff", "counter_accepted", "switch_proceeds"]
const SKIP_KINDS := ["pto", "conference", "sick"]  # what the away screen says, first is the default
const FORCED_EVENINGS := ["overtime", "study", "hang_out", "resume", "go_home"]
const SCHEDULED_DAY_EVENTS := ["EV_MTG_ALL_HANDS", "EV_PERF_SELF_REVIEW", "EV_DL_DEMO_DAY"]
## Event stories (docs/EVENTS.md 6.1). Their chained cards keep to quiet days, see _due_this_morning().
const STORY_PREFIX := "EV_STY_"
## Card categories. The card shows the name, capitalised.
const CATEGORIES := ["bug", "career", "team", "review", "deadline", "learning", "meeting", "oncall",
	"debt", "wellbeing"]
## What a weight_formula can use, in the order event_weight() passes the values.
const WEIGHT_FORMULA_VARS := ["clout", "rep", "debt", "level"]
## Events and flags that scripts/ use by name, for the validator. Keep them in step with the code:
## tools/tests/event_validator_test.gd compares them with the source (OIN-77).
const CODE_FIRED_EVENTS := SCHEDULED_DAY_EVENTS + ["EV_WB_BURNOUT_WARNING", "EV_TEAM_LAYOFF",
	"EV_JOB_COUNTER_OFFER", "EV_ONCALL_PAGE_3AM", "EV_ONCALL_MINOR"]
const CODE_FLAGS := {
	"mentor": ["set", "read"],
	"flight_risk": ["set", "read"],
	"heisenbug_open": ["read"],
	"resume_ready": ["read"],
}
## Effects the choice hint shows. Their names are in strings/en.json, hints.labels; XP uses the
## skill's name.
const HINT_EFFECTS := ["rep", "stress", "energy", "next_morning_energy", "money", "debt", "clout"]
const HINT_MAX := 4
const HINT_GAP := "  "  # between two entries; the event card breaks a long hint here (OIN-168)

## Weak back-reference: Sim owns this engine, so a strong one would be a RefCounted cycle and
## every Sim would leak (QA OIN-24 B9).
var _sim_ref: WeakRef
var sim: Sim:
	get:
		return _sim_ref.get_ref()


func _init(s: Sim) -> void:
	_sim_ref = weakref(s)


func D():
	return sim.D


# ---------------------------------------------------------------------------- rolls
func on_block_start() -> void:
	var st := sim.st
	if int(st.block) == 0:
		# GDD 1.3 modal priority: scheduled > chained > random.
		var calendar_card := false
		if sim.employed():
			for id in SCHEDULED_DAY_EVENTS:
				if try_scheduled(id):
					calendar_card = true
		# Chained events that are due (they ignore the daily cap).
		var due := _due_this_morning(calendar_card)
		st.event_state.chains = due.keep
		for c in due.show:
			push_event(String(c.event_id))
			if is_story_card(String(c.event_id)):
				st.event_state.random_event_today = true  # OIN-245: no random card on top of it
	_random_roll()


static func is_story_card(id: String) -> bool:
	return id.begins_with(STORY_PREFIX)


## Which queued chains show this morning, and which stay queued. Changes nothing, so the standup
## can ask first. A due chain whose conditions fail is in neither list: it's dropped.
## Story cards keep to quiet days (OIN-245): none on a morning with a calendar card, and one a
## morning, the longest-waiting first. The others stay queued with their own due day.
func _due_this_morning(calendar_card: bool) -> Dictionary:
	var today := int(sim.st.day)
	var show: Array = []
	var keep: Array = []
	var story := -1  # where the story card is in show
	for c: Dictionary in sim.st.event_state.chains:
		if int(c.due_day) > today:
			keep.append(c)
			continue
		var e: Dictionary = D().events.get(c.event_id, {})
		if e.is_empty() or not check_conditions(e.get("conditions", {})):
			continue
		if not is_story_card(String(c.event_id)):
			show.append(c)
		elif calendar_card:
			keep.append(c)
		elif story < 0:
			story = show.size()
			show.append(c)
		elif int(c.due_day) < int(show[story].due_day):
			keep.append(show[story])
			show[story] = c
		else:
			keep.append(c)
	return {"show": show, "keep": keep}


func _random_roll() -> void:
	var st := sim.st
	if st.event_state.random_event_today:
		return
	if sim.employed() and int(st.job.days_at_employer) < 2:
		return
	if sim.rng.randf() >= float(D().b("events.roll_p")):
		return
	var e := pick_random()
	if e.is_empty():
		return
	st.event_state.random_event_today = true
	push_event(String(e.id))


func pick_random() -> Dictionary:
	var pool: Array = []
	var total := 0.0
	var tag_w: Dictionary = sim.employer().get("tag_weights", {}) if sim.employed() else {}
	for id in D().event_order:
		var e: Dictionary = D().events[id]
		if e.get("scheduled", false):
			continue
		if not sim.employed() and not e.get("tags", []).has("home"):
			continue
		if not eligible(e):
			continue
		var w := event_weight(e)
		for t in e.get("tags", []):
			w *= float(tag_w.get(t, 1.0))
		if w <= 0:
			continue
		pool.append([e, w])
		total += w
	if pool.is_empty():
		return {}
	var r := sim.rng.randf() * total
	for p in pool:
		r -= float(p[1])
		if r <= 0:
			return p[0]
	return pool[-1][0]


func event_weight(e: Dictionary) -> float:
	var f = e.get("weight_formula")
	if f is String and f != "":
		var ex := Expression.new()
		if ex.parse(f, WEIGHT_FORMULA_VARS) == OK:
			var v = ex.execute([sim.clout(), sim.rep(), sim.debt(), sim.level()])
			if not ex.has_execute_failed() and (v is float or v is int):
				return float(v)
		return 0.0
	return float(e.get("weight", 0))


## OIN-25: true when a scheduled or chained event will fire at today's first block.
## Side-effect free, so the standup can ask before on_block_start() runs.
func has_event_due_today() -> bool:
	return not _due_today().is_empty()


## OIN-248: today's planned cards that are meetings, such as the all-hands, so the standup can count
## them. They take no turn. Random meeting cards aren't known yet in the morning.
func meeting_cards_due_today() -> int:
	return _due_today().filter(func(e: Dictionary) -> bool: return e.category == "meeting").size()


## The calendar and chained events that will show this morning.
func _due_today() -> Array:
	var due: Array = []
	if sim.employed():
		for id in SCHEDULED_DAY_EVENTS:
			var e: Dictionary = D().events.get(id, {})
			if not e.is_empty() and eligible(e):
				due.append(e)
	for c in _due_this_morning(not due.is_empty()).show:
		due.append(D().events[c.event_id])
	return due


func try_scheduled(id: String) -> bool:
	var e: Dictionary = D().events.get(id, {})
	if e.is_empty() or not eligible(e):
		return false
	push_event(id)
	return true


func eligible(e: Dictionary) -> bool:
	var es: Dictionary = sim.st.event_state
	var id: String = e.id
	if es.cooldowns.has(id) and int(es.cooldowns[id]) > int(sim.st.day):
		return false
	var lim = e.get("limit")
	if lim is Dictionary:
		var rec: Dictionary = es.limits.get(id, {})
		if rec.get("period", "") == period_key(String(lim.per)) and int(rec.get("count", 0)) >= int(lim.count):
			return false
	return check_conditions(e.get("conditions", {}))


func period_key(per: String) -> String:
	match per:
		"sprint": return "s%d" % sim.sprint_abs()
		"quarter": return "q%d" % sim.quarter_abs()
		"year": return "y%d" % sim.year()
		"employer": return "e%s%d" % [sim.st.job.get("employer_id", ""), int(sim.st.job.get("joined_day", 0))]
	return "game"


func push_event(id: String, front := false) -> void:
	var e: Dictionary = D().events[id]
	var es: Dictionary = sim.st.event_state
	if int(e.get("cooldown_days", 0)) > 0:
		es.cooldowns[id] = int(sim.st.day) + int(e.cooldown_days)
	var lim = e.get("limit")
	if lim is Dictionary:
		var pk := period_key(String(lim.per))
		var rec: Dictionary = es.limits.get(id, {})
		if rec.get("period", "") != pk:
			rec = {"period": pk, "count": 0}
		rec.count = int(rec.count) + 1
		es.limits[id] = rec
	if not sim.st.career.seen_events.has(id):
		sim.st.career.seen_events.append(id)
	sim._log("event " + id)
	var choices: Array = []
	for c in e.choices:
		choices.append(choice_view(c))
	sim.push_modal({"type": "event", "id": id, "choices": choices}, front)


## What the UI shows on a choice button: label, skill check %, effect hint, uses-block marker.
func choice_view(c: Dictionary) -> Dictionary:
	var v := {"text": c.text, "uses_block": c.get("uses_block", false), "check": ""}
	if c.has("check"):
		var p := check_chance(c.check)
		v.check = D().s("event.check") % [int(round(p * 100)), D().s("skills." + String(c.check.skill))]
	v.hint = _choice_hint(c)
	return v


## The hint line: which stats a choice moves, and which way (OIN-79, docs/EVENTS.md §4.5).
## "?" means it could go either way: the outcomes disagree. "+?" and "-?" mean it might happen:
## only some outcomes touch the stat. Choices with a skill check don't get those, because the
## check % already says the result isn't certain.
func _choice_hint(c: Dictionary) -> String:
	var outs: Array = []
	if c.has("check"):
		outs.append_array(_possible_outcomes(c.result.success))
		outs.append_array(_possible_outcomes(c.result.fail))
	else:
		outs.append_array(_possible_outcomes(c.get("outcomes", [])))
	var seen := {}  # label -> what the outcomes do to it, in order of first appearance
	for i in outs.size():
		for change in _hint_changes(outs[i].get("effects", {})):
			if change.amount == 0.0:
				continue
			if not seen.has(change.label):
				seen[change.label] = {"up": false, "down": false, "outcomes": {}, "xp": change.xp}
			var entry: Dictionary = seen[change.label]
			entry["up" if change.amount > 0.0 else "down"] = true
			entry.outcomes[i] = true
	var parts: Array = []
	for label in seen:
		var entry: Dictionary = seen[label]
		var mixed: bool = entry.up and entry.down
		var maybe: bool = not mixed and not c.has("check") and entry.outcomes.size() < outs.size()
		var sign_text := "?" if mixed else ("+" if entry.up else "-")
		parts.append({"text": label + " " + sign_text + ("?" if maybe else ""), "xp": entry.xp, "unsure": mixed or maybe})
	# Too many: drop XP first, then other stats, last one first. Never drop an uncertain one.
	for xp_only in [true, false]:
		for i in range(parts.size() - 1, -1, -1):
			if parts.size() > HINT_MAX and not parts[i].unsure and (parts[i].xp or not xp_only):
				parts.remove_at(i)
	return HINT_GAP.join(parts.map(func(part: Dictionary) -> String: return part.text))


## The outcomes a branch can still give: for if/else, only the one that fits the state right now.
func _possible_outcomes(items: Array) -> Array:
	if items.any(func(o: Dictionary) -> bool: return o.has("if")):
		return [pick_outcome(items)]  # if/else never rolls, so this leaves the RNG alone
	return items


## The stat and XP changes in `fx` that a hint can show, as {label, amount, xp}.
func _hint_changes(fx: Dictionary) -> Array:
	var changes: Array = []
	for k in fx:
		if k == "xp":
			for s in fx.xp:
				changes.append({"label": D().s("skills." + String(s)), "amount": float(fx.xp[s]), "xp": true})
		elif HINT_EFFECTS.has(k):
			changes.append({"label": D().s("hints.labels." + String(k)), "amount": float(fx[k]), "xp": false})
	return changes


func check_chance(chk: Dictionary) -> float:
	var b: Dictionary = D().b("events")
	var p := float(b.check_base) + float(b.check_per_level) * (sim.skill(String(chk.skill)) - int(chk.difficulty))
	return clampf(p, float(b.check_min), float(b.check_max))


# ---------------------------------------------------------------------------- resolution
func resolve_choice(m: Dictionary, idx: int) -> bool:
	var e: Dictionary = D().events[m.id]
	var c: Dictionary = e.choices[_tapped_choice_index(m, e, idx)]
	var success = null
	var items: Array
	if c.has("check"):
		success = sim.rng.randf() < check_chance(c.check)
		items = c.result.success if success else c.result.fail
	else:
		items = c.get("outcomes", [])
	var outcome := pick_outcome(items)
	var before := sim._snapshot()
	sim.st.modals.pop_front()
	if c.get("uses_block", false) and sim.st.stage == "block_action":
		sim.st.day_state.block_used = true
	var follow: Array = []
	apply_effects(outcome.get("effects", {}), {"follow": follow})
	var after := sim._snapshot()
	var deltas := {}
	for k in ["energy", "stress", "money", "rep", "clout", "debt", "xp"]:
		var dv := float(after[k]) - float(before[k])
		if absf(dv) > 0.01:
			deltas[k] = dv
	sim.push_modal({"type": "event_outcome", "id": m.id, "choice": c.text, "text": outcome.get("text", ""),
		"success": success, "deltas": deltas}, true)
	for f in follow:
		sim.st.modals.insert(1, f)
	return true


## Which of the event's current choices the player tapped. The card's buttons come from the
## `choices` saved with it, so match on the saved text: the data may have been reordered since
## (OIN-75, G21). A reworded or removed choice isn't found and falls back to the tapped index.
func _tapped_choice_index(m: Dictionary, e: Dictionary, idx: int) -> int:
	var shown: Array = m.choices
	idx = clampi(idx, 0, shown.size() - 1)
	var text := String(shown[idx].text)
	for i in e.choices.size():
		if String(e.choices[i].text) == text:
			return i
	push_warning("%s: saved choice '%s' is no longer in the event, using its index" % [m.id, text])
	return clampi(idx, 0, e.choices.size() - 1)


## Called when a save is loaded: drops queued event and outcome cards whose event no longer
## exists, because neither the engine nor the UI can show them (OIN-75). An outcome card's
## effects were applied before it was queued, so only its text is lost.
func drop_deleted_event_cards() -> void:
	sim.st.modals = sim.st.modals.filter(func(m: Dictionary) -> bool:
		if not ["event", "event_outcome"].has(m.type) or D().events.has(m.id):
			return true
		push_warning("dropped a saved %s card: event %s no longer exists" % [m.type, m.id])
		return false)


## Within a branch: if/else items first, otherwise a weighted chance pick (GDD 3.10).
func pick_outcome(items: Array) -> Dictionary:
	var conditional := items.filter(func(o): return o.has("if") or o.has("else"))
	if not conditional.is_empty():
		for o in conditional:
			if o.has("if") and check_conditions(o["if"]):
				return o
		for o in conditional:
			if o.get("else", false):
				return o
		return {}
	if items.size() == 1 and not items[0].has("chance"):
		return items[0]
	var r := sim.rng.randf()
	for o in items:
		r -= float(o.get("chance", 0))
		if r < 0:
			return o
	return items[-1] if not items.is_empty() else {}


# ---------------------------------------------------------------------------- conditions
func check_conditions(cond: Dictionary) -> bool:
	for k in cond:
		if not _cond(k, cond[k]):
			return false
	return true


func _cond(k: String, v) -> bool:
	var st := sim.st
	var sp: Dictionary = st.sprint
	var sprint_ok: bool = sim.employed() and sp.active
	match k:
		"level_min": return sim.level() >= int(v)
		"level_max": return sim.level() <= int(v)
		"tier": return sim.employed() and st.job.tier == v
		"weekday": return sim.weekday() + 1 == int(v)
		"weekday_in": return (v as Array).map(func(x): return int(x)).has(sim.weekday() + 1)
		"block": return int(st.block) < 3 and Sim.BLOCK_NAMES[int(st.block)] == String(v)
		"sprint_day": return sprint_ok and sim.sprint_day() == int(v)
		"sprint_day_min": return sprint_ok and sim.sprint_day() >= int(v)
		"sprint_day_max": return sprint_ok and sim.sprint_day() <= int(v)
		"quarter_day": return sim.quarter_day() == int(v)
		"days_at_employer_gte": return sim.employed() and int(st.job.days_at_employer) >= int(v)
		"stress_gte": return sim.stress() >= float(v)
		"energy_lt": return sim.energy() < float(v)
		"rep_gte": return sim.rep() >= float(v)
		"debt_gte": return sim.employed() and sim.debt() >= float(v)
		"clout_gte": return sim.clout() >= float(v)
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
		"flags_all":
			for f in v:
				if not sim.has_flag(f):
					return false
			return true
		"flags_none":
			for f in v:
				if sim.has_flag(f):
					return false
			return true
		"days_since_flag_gte":
			for f in v:
				if not sim.has_flag(f) or int(st.day) - int(st.flags[f].set_day) < int(v[f]):
					return false
			return true
		"skill_gte":
			for s in v:
				if sim.skill(s) < int(v[s]):
					return false
			return true
		"hook": return _hook_condition(String(v))
	push_warning("unknown condition " + k)
	return false


func _hook_condition(name: String) -> bool:
	match name:
		"theo_oncall_next_week":
			# Theo is on call next week and you are free this week and next.
			if not sim.employed() or sim.level() < int(D().b("oncall.unlock_level")):
				return false
			return not sim.on_call() and not sim._oncall_for_week(sim.week_abs() + 1)
	return false


# ---------------------------------------------------------------------------- effects
func apply_effects(fx: Dictionary, ctx: Dictionary) -> void:
	var st := sim.st
	var expires := int(fx.get("expires_days", -1))
	for k in fx:
		var v = fx[k]
		match k:
			"energy": sim.add_energy(float(v))
			"stress": sim.add_stress(float(v))
			"money": sim.add_money(float(v))
			"rep": sim.add_rep(float(v))
			"clout": sim.add_clout(float(v))
			"debt": sim.add_debt(float(v))
			"xp":
				for s in v:
					sim.add_xp(String(s), float(v[s]))
			"next_morning_energy": st.day_state.next_morning_delta = float(st.day_state.next_morning_delta) + float(v)
			"set_next_morning_energy": st.day_state.next_morning_set = float(v)
			"task_progress":
				var t := sim.active_task()
				if not t.is_empty():
					sim._progress_task(t, float(v))
			"task_rushed":
				var t := sim.active_task()
				if not t.is_empty():
					t.rushed = true
			"task_efficiency_mult":
				var t := sim.active_task()
				if not t.is_empty():
					t.eff_mult = float(t.get("eff_mult", 1.0)) * float(v)
			"bug_chance_next":
				if not st.job.is_empty():
					st.job.bug_chance_next = float(st.job.get("bug_chance_next", 0.0)) + float(v)
			"add_task": _add_task(v)
			"remove_active_task":
				var t := sim.active_task()
				if not t.is_empty():
					st.sprint.tasks.erase(t)
					st.sprint.committed = maxf(float(st.sprint.committed) - float(t.points), 0.0)
					st.sprint.active_task = -1
			"swap_task_out": _swap_task_out()
			"complete_hotfix":
				for t in sim.open_tasks():
					if t.get("hotfix", false):
						sim._progress_task(t, float(t.points) - float(t.progress))
						break
			"bonus_blocks":
				for i in int(v.count):
					var t := sim.active_task()
					if t.is_empty():
						break
					sim._progress_task(t, sim.efficiency_for(t, 100.0) * float(v.eff_mult))
			"skip_blocks": st.day_state.block_used = true
			"skip_days":
				sim.skip_days(int(v.n), String(v.get("start", "tomorrow")) == "today", String(v.get("kind", SKIP_KINDS[0])))
			"force_evening": st.day_state.forced_evening = v
			"forced_blocks": _forced_blocks(v)
			"consume_weekend_block": st.weekend.consumed_next = int(st.weekend.consumed_next) + int(v)
			"meeting_to_action": _meeting_to_action()
			"meeting_also_code": st.day_state.meeting_also_code = float(v)
			"meetings_per_week_delta":
				var days := int(v.get("days", -1))
				st.meeting_mods.append({"value": int(v.value), "until_day": -1 if days < 0 else int(st.day) + days})
				if int(v.value) < 0:
					_drop_upcoming_meeting()
			"set_flags":
				for f in v:
					sim.set_flag(String(f), expires)
			"clear_flags":
				for f in v:
					sim.clear_flag(String(f))
			"expires_days": pass
			"modifier":
				var m := {"id": v.id, "stat": v.stat, "until_day": int(st.day) + int(v.get("days", 1)) - 1}
				if v.has("mult"):
					m.mult = float(v.mult)
				if v.has("add"):
					m.add = float(v.add)
				st.modifiers.append(m)
			"perf_bonus": st.quarter_counters.perf_bonus = float(st.quarter_counters.perf_bonus) + float(v)
			"collab": st.quarter_counters.collab_event_points = int(st.quarter_counters.collab_event_points) + int(v)
			"reviews": st.quarter_counters.reviews = int(st.quarter_counters.reviews) + int(v)
			"incidents_caused": st.quarter_counters.incidents_caused = int(st.quarter_counters.incidents_caused) + int(v)
			"escaped_bugs": st.quarter_counters.escaped_bugs = float(st.quarter_counters.escaped_bugs) + float(v)
			"escaped_bugs_team":
				st.quarter_counters.escaped_bugs = float(st.quarter_counters.escaped_bugs) + float(v) * float(D().b("events.team_escape_weight"))
			"extra_oncall_week":
				if not st.job.is_empty():
					st.job.extra_oncall_week = sim.week_abs() + 1
			"salary_mult":
				if not st.job.is_empty():
					st.job.salary = float(st.job.salary) * float(v)
			"threshold_mod": sim.add_recruiter_posting(float(v))
			"open_screen":
				if String(v) == "job_board" and ctx.has("follow"):
					ctx.follow.append({"type": "job_board", "context": "none"})
			"state":
				match String(v):
					"layoff": sim.layoff()
					"counter_accepted": sim.cancel_offer_counter()
					"switch_proceeds": sim.accept_switch()
			"chain": st.event_state.chains.append({"event_id": v.event_id, "due_day": int(st.day) + int(v.get("delay_days", 1))})
			"hook": _effect_hook(String(v))
			_:
				push_warning("unknown effect " + k)


func _add_task(v: Dictionary) -> void:
	var st := sim.st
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


func _swap_task_out() -> void:
	# Benji's ask replaces an unstarted task of the same size: committed stays the same.
	for t in sim.open_tasks():
		if float(t.progress) <= 0.0 and not t.get("hotfix", false) and not t.get("staff_project", false):
			t.title = D().s("events.sharing_ask_title")
			t.type = "feature"
			return


func _forced_blocks(v: Dictionary) -> void:
	var st := sim.st
	var group := sim.next_id()
	var placed := 0
	var guard := 0
	while placed < int(v.count) and guard < 100:
		guard += 1
		var d := int(st.day) + sim.rng.randi_range(1, int(v.within_days))
		var b := sim.rng.randi_range(0, 2)
		var key := "%d:%d" % [d, b]
		if st.job.get("meeting_slots", []).has(key):
			continue
		var taken := false
		for fb in st.forced_blocks:
			if fb.key == key:
				taken = true
		if taken:
			continue
		st.forced_blocks.append({"key": key, "action": v.action, "group": group})
		placed += 1
	if v.has("then") and placed > 0:
		st.forced_rewards.append({"group": group, "effects": v.then, "attended": false})


func _meeting_to_action() -> void:
	var st := sim.st
	var key := "%d:%d" % [int(st.day), int(st.block)]
	if st.job.meeting_slots.has(key):
		st.job.meeting_slots.erase(key)
		st.day_state.block_kind = "work"
		return
	for k in st.job.meeting_slots:
		if int(String(k).get_slice(":", 0)) == int(st.day):
			st.job.meeting_slots.erase(k)
			return


func _drop_upcoming_meeting() -> void:
	var st := sim.st
	if st.job.is_empty():
		return
	var now := int(st.day) * 3 + int(st.block)
	for k in st.job.get("meeting_slots", []):
		var at := int(String(k).get_slice(":", 0)) * 3 + int(String(k).get_slice(":", 1))
		if at > now:
			st.job.meeting_slots.erase(k)
			return


func _effect_hook(name: String) -> void:
	match name:
		"mentor":
			sim.set_flag("mentor")
			sim._toast(D().s("events.mentor_toast"))
		"flaky_retry":
			var fr: Dictionary = D().b("flaky_retry")
			sim.st.flaky_retry = {"left": int(fr.blocks), "until_day": int(sim.st.day) + int(fr.days)}
