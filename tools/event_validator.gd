## The event and text rules (GDD 3.10), run by tools/validate_events.gd in CI and tested by
## tools/tests/event_validator_test.gd. docs/EVENTS.md §12.2 lists what each rule catches.
## Takes a data.gd instance and only reads it, so the tests can pass in broken events.
extends RefCounted

const FONT_GLYPHS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789$:.,!?/+-%' "
const ICONS := ["tooth", "heart", "energy", "stress", "auto", "menu", "lock", "pager", "coin", "star", "check", "box", "money", "calendar", "code", "social"]

var errors: Array = []
var data
var caps: Dictionary
var _event_id := ""  # the event being checked, for _chains
var _flag_reads := {}  # flag -> places that read it
var _flag_sets := {}  # flag -> places that set it
var _chains := {}  # event id -> ids it chains to


func _init(d) -> void:
	data = d


## Runs every rule and returns the error lines. Empty means the content is fine.
func validate() -> Array:
	errors.append_array(data.load_errors)
	caps = data.b("text_caps")
	for id in data.event_order:
		_check_event(data.events[id])
	_check_flags()
	_check_code_events()
	_check_scheduled_reachable()
	# Values stored both in balance.json and in an event (ARCHITECTURE.md §6.3): the burnout
	# warning is fired by sim.gd and gated again by its own condition (OIN-32), and the on-call
	# swap's hook also checks the unlock level (OIN-77).
	_check_same_as_balance("EV_WB_BURNOUT_WARNING", "stress_gte", "stress.warning_at")
	_check_same_as_balance("EV_ONCALL_SWAP", "level_min", "oncall.unlock_level")
	for type in data.tasks:
		for t in data.tasks[type]:
			_text(t, int(caps.task_title), "tasks.json/" + type)
	_check_strings(data.strings, "strings/en.json")
	return errors


# ============================================================ rules across all events

## A flag that nothing sets makes its event dead; one that nothing reads is a typo or a leftover.
func _check_flags() -> void:
	for f in EventEngine.CODE_FLAGS:
		for use in EventEngine.CODE_FLAGS[f]:
			_note(_flag_sets if use == "set" else _flag_reads, f, "EventEngine.CODE_FLAGS")
	for f in _flag_reads:
		if not _flag_sets.has(f):
			for w in _flag_reads[f]:
				_err(w, "reads flag '%s', but nothing sets it" % f)
	for f in _flag_sets:
		if not _flag_reads.has(f):
			for w in _flag_sets[f]:
				_err(w, "sets flag '%s', but nothing reads it" % f)


func _check_code_events() -> void:
	for id in EventEngine.CODE_FIRED_EVENTS + EventEngine.CODE_NAMED_EVENTS:
		if not data.events.has(id):
			_err(id, "used by code, but missing from data/events")


## Follows chains from everything that can start by itself: random events and code-fired ones.
func _check_scheduled_reachable() -> void:
	var todo: Array = EventEngine.CODE_FIRED_EVENTS.duplicate()
	for id in data.events:
		if not data.events[id].get("scheduled", false):
			todo.append(id)
	var reached := {}
	while not todo.is_empty():
		var id = todo.pop_back()
		if not reached.has(id):
			reached[id] = true
			todo.append_array(_chains.get(id, []))
	for id in data.events:
		if not reached.has(id):
			_err(id, "scheduled, but no code fires it and no event that can appear chains to it")


func _check_same_as_balance(id: String, key: String, path: String) -> void:
	if not data.events.has(id):
		return  # _check_code_events reports the ones code needs
	var conditions = data.events[id].get("conditions")
	var v = conditions.get(key) if conditions is Dictionary else null
	var want = data.b(path)
	if not _is_number(v) or not _is_number(want) or float(v) != float(want):
		_err(id, "conditions.%s (%s) must equal balance.json %s (%s)" % [key, _show(v), path, _show(want)])


# ============================================================ helpers

func _note(uses: Dictionary, flag, where: String) -> void:
	if not uses.has(flag):
		uses[flag] = []
	uses[flag].append(where)


func _is_number(v) -> bool:
	return v is int or v is float


## JSON numbers load as floats, so 6 would print as 6.0.
func _show(v) -> String:
	return str(int(v)) if v is float and v == floorf(v) and is_finite(v) else JSON.stringify(v)


func _err(where: String, msg: String) -> void:
	errors.append("%s: %s" % [where, msg])


func _keys(d: Dictionary, allowed: Array, where: String) -> void:
	for k in d:
		if not allowed.has(k):
			_err(where, "unknown key '%s'" % k)


func _text(t, cap: int, where: String) -> void:
	if not (t is String):
		_err(where, "text is not a string")
		return
	var stripped := RegEx.create_from_string("\\[i:([a-z_]+)\\]").sub(t, "", true)
	for m in RegEx.create_from_string("\\[i:([a-z_]+)\\]").search_all(t):
		if not ICONS.has(m.get_string(1)):
			_err(where, "unknown icon tag '%s'" % m.get_string(1))
	if stripped.length() > cap:
		_err(where, "text is %d chars (cap %d): %s" % [stripped.length(), cap, t])
	for ch in stripped:
		if ch.unicode_at(0) > 0x2000:
			_err(where, "emoji or symbol '%s' not allowed" % ch)
		elif not FONT_GLYPHS.contains(ch):
			_err(where, "glyph '%s' is missing from the Desk 9 font" % ch)


# ============================================================ one event

func _check_event(e: Dictionary) -> void:
	var w: String = e.get("id", "?")
	_event_id = w
	_keys(e, EventEngine.EVENT_KEYS, w)
	for k in ["id", "category", "title", "text", "choices"]:
		if not e.has(k):
			_err(w, "missing '%s'" % k)
	var id_match := RegEx.create_from_string("^EV_[A-Z0-9_]+$").search(w)
	if id_match == null or id_match.get_string() != w:
		_err(w, "id must look like EV_FAMILY_NAME (capitals, digits and _)")
	if e.has("category") and not EventEngine.CATEGORIES.has(e.category):
		_err(w, "unknown category %s" % _show(e.category))
	_tags(e.get("tags", []), w)
	_text(e.get("title", ""), int(caps.title), w + ".title")
	_text(e.get("text", ""), int(caps.body), w + ".text")
	if not EventEngine.PORTRAITS.has(e.get("portrait", "?")):
		_err(w, "unknown portrait '%s'" % e.get("portrait"))
	var lim = e.get("limit")
	if lim != null:
		if lim is Dictionary and lim.get("per") == "flag":
			_err(w, "limit.per 'flag' is not implemented yet (GDD 3.10). Ask the events engineer to build it")
		elif not (lim is Dictionary) or not EventEngine.LIMIT_PERIODS.has(lim.get("per", "")) or not lim.has("count"):
			_err(w, "bad limit")
	_conditions(e.get("conditions", {}), w + ".conditions")
	if not e.get("scheduled", false) and float(e.get("weight", 0)) <= 0 and e.get("weight_formula") == null:
		_err(w, "random event with zero weight")
	_weight_formula(e, w)
	var choices: Array = e.get("choices", [])
	if choices.is_empty() or choices.size() > 3:
		_err(w, "needs 1-3 choices")
	var texts: Array = []
	for i in choices.size():
		var c: Dictionary = choices[i]
		var cw := "%s.choice%d" % [w, i]
		_keys(c, EventEngine.CHOICE_KEYS, cw)
		_text(c.get("text", ""), int(caps.choice), cw + ".text")
		# A card queued in a save finds its choice by text (EventEngine.resolve_choice, OIN-75).
		if texts.has(c.get("text", "")):
			_err(cw, "same text as another choice: '%s'" % c.get("text", ""))
		texts.append(c.get("text", ""))
		if c.has("check"):
			var chk: Dictionary = c.check
			if not EventEngine.SKILL_KEYS.has(chk.get("skill", "")) or not chk.has("difficulty"):
				_err(cw, "bad check")
			if not c.has("result") or not c.result.has("success") or not c.result.has("fail"):
				_err(cw, "check needs result.success and result.fail")
			else:
				_outcomes(c.result.success, cw + ".success")
				_outcomes(c.result.fail, cw + ".fail")
		else:
			if not c.has("outcomes"):
				_err(cw, "missing outcomes")
			else:
				_outcomes(c.outcomes, cw)


func _tags(tags, w: String) -> void:
	if not (tags is Array):
		_err(w, "tags must be a list")
		return
	var known := ["home"]
	for id in data.employers:
		known.append_array(data.employers[id].get("tag_weights", {}).keys())
	for t in tags:
		if not known.has(t):
			_err(w, "unknown tag %s (known: %s)" % [_show(t), ", ".join(known)])


## EventEngine.event_weight() turns every failure below into weight 0 without a message.
func _weight_formula(e: Dictionary, w: String) -> void:
	var f = e.get("weight_formula")
	if f == null:
		return
	if not (f is String) or f.strip_edges() == "":
		_err(w, "weight_formula must be an expression in quotes, or null")
		return
	var ex := Expression.new()
	if ex.parse(f, EventEngine.WEIGHT_FORMULA_VARS) != OK:
		_err(w, "weight_formula '%s' doesn't parse: %s" % [f, ex.get_error_text()])
		return
	var highest := -INF
	for sample in _weight_samples():
		var v = ex.execute(sample, null, false)
		if ex.has_execute_failed() or not _is_number(v) or not is_finite(v):
			_err(w, "weight_formula '%s' gives no usable number at clout %d, rep %d, debt %d, level %d" % ([f] + sample))
			return
		highest = maxf(highest, float(v))
	if highest <= 0 and not e.get("scheduled", false):
		_err(w, "weight_formula '%s' is never above 0" % f)


## Lowest, middle and highest value of each stat, at every level. Same order as WEIGHT_FORMULA_VARS.
func _weight_samples() -> Array:
	var debt_min := float(data.b("debt.min"))
	var debt_max := float(data.b("debt.max"))
	var out: Array = []
	for clout in [0.0, 50.0, 100.0]:
		for rep in [0.0, 50.0, 100.0]:
			for debt in [debt_min, (debt_min + debt_max) / 2.0, debt_max]:
				for level in range(1, data.b("levels").size() + 1):
					out.append([clout, rep, debt, level])
	return out


func _outcomes(items: Array, w: String) -> void:
	if items.is_empty():
		_err(w, "no outcomes")
		return
	var sum := 0.0
	var chance_items := 0
	var has_else := false
	var has_if := false
	for i in items.size():
		var o: Dictionary = items[i]
		var ow := "%s.outcome%d" % [w, i]
		_keys(o, EventEngine.OUTCOME_KEYS, ow)
		_text(o.get("text", ""), int(caps.outcome), ow + ".text")
		if o.has("chance"):
			sum += float(o.chance)
			chance_items += 1
		if o.has("if"):
			has_if = true
			_conditions(o["if"], ow + ".if")
		if o.get("else", false):
			has_else = true
		_effects(o.get("effects", {}), ow + ".effects")
	if chance_items > 0 and absf(sum - 1.0) > 0.0001:
		_err(w, "chances sum to %.3f, not 1.0" % sum)
	if chance_items == 0 and not has_if and items.size() > 1:
		_err(w, "several outcomes but no chance or if/else")
	if has_if and not has_else:
		_err(w, "if without else")


func _conditions(c, w: String) -> void:
	if not (c is Dictionary):
		_err(w, "must be an object like {\"weekday\": 5}")
		return
	_keys(c, EventEngine.CONDITION_KEYS, w)
	for k in c:
		if EventEngine.CONDITION_KEYS.has(k):
			_condition_value(k, c[k], w)


## One arm per kind of value. A new condition key fails here until it gets one.
func _condition_value(k: String, v, w: String) -> void:
	match k:
		"weekday": _whole(k, v, 1, Sim.WEEK_DAYS, w)
		"weekday_in":
			if not (v is Array) or v.is_empty():
				_err(w, "weekday_in must be a list of weekdays, got %s" % _show(v))
				return
			for d in v:
				_whole(k, d, 1, Sim.WEEK_DAYS, w)
		"sprint_day", "sprint_day_min", "sprint_day_max": _whole(k, v, 1, Sim.SPRINT_DAYS, w)
		"quarter_day": _whole(k, v, 1, int(data.b("time.days_per_quarter")), w)
		"level_min", "level_max": _whole(k, v, 1, data.b("levels").size(), w)
		# The evening is its own stage, so no event can match it.
		"block": _one_of(k, v, Sim.BLOCK_NAMES.slice(0, 3), w)
		"tier": _one_of(k, v, data.employers.values().map(func(e): return e.tier), w)
		"active_task_type":
			if v is Array and v.is_empty():
				_err(w, "active_task_type is an empty list, so it never matches")
			for t in v if v is Array else [v]:
				_one_of(k, t, data.tasks.keys(), w)
		"hook":
			if not EventEngine.CONDITION_HOOKS.has(v):
				_err(w, "unknown condition hook '%s'" % [v])
		"days_at_employer_gte", "stress_gte", "energy_lt", "rep_gte", "debt_gte", "clout_gte", \
		"meetings_per_week_gte", "tasks_completed_sprint_gte", "days_since_task_completed_lte", \
		"task_completed_sprint_points_gte", "delivered_ratio_lt":
			_number(k, v, w)
		"on_call", "has_meeting_today", "hotfix_open", "behind_pace":
			if not (v is bool):
				_err(w, "%s must be true or false, got %s" % [k, _show(v)])
		"flags_all", "flags_none":
			if not (v is Array):
				_err(w, "%s must be a list of flag names, got %s" % [k, _show(v)])
				return
			for f in v:
				_note(_flag_reads, f, w)
		"days_since_flag_gte":
			if not (v is Dictionary):
				_err(w, "days_since_flag_gte must be {flag: days}, got %s" % _show(v))
				return
			for f in v:
				_note(_flag_reads, f, w)
				_number("%s.%s" % [k, f], v[f], w)
		"skill_gte":
			if not (v is Dictionary):
				_err(w, "skill_gte must be {skill: level}, got %s" % _show(v))
				return
			for s in v:
				_one_of(k, s, EventEngine.SKILL_KEYS, w)
				_number("%s.%s" % [k, s], v[s], w)
		_:
			_err(w, "condition '%s' has no value check, add one to tools/event_validator.gd" % k)


func _number(k: String, v, w: String) -> void:
	if not _is_number(v):
		_err(w, "%s must be a number, got %s" % [k, _show(v)])


func _whole(k: String, v, low: int, high: int, w: String) -> void:
	if not _is_number(v) or v != floorf(v) or v < low or v > high:
		_err(w, "%s must be a whole number from %d to %d, got %s" % [k, low, high, _show(v)])


func _one_of(k: String, v, allowed: Array, w: String) -> void:
	if not allowed.has(v):
		_err(w, "%s must be one of %s, got %s" % [k, ", ".join(allowed), _show(v)])


func _effects(fx: Dictionary, w: String) -> void:
	_keys(fx, EventEngine.EFFECT_KEYS, w)
	if fx.has("xp"):
		for s in fx.xp:
			if not EventEngine.SKILL_KEYS.has(s):
				_err(w, "unknown skill '%s'" % s)
	for f in fx.get("set_flags", []):
		_note(_flag_sets, f, w)
	if fx.has("chain"):
		var target = fx.chain.get("event_id", "")
		if not data.events.has(target):
			_err(w, "chain to unknown event '%s'" % target)
		if not _chains.has(_event_id):
			_chains[_event_id] = []
		_chains[_event_id].append(target)
	if fx.has("hook") and not EventEngine.EFFECT_HOOKS.has(fx.hook):
		_err(w, "unknown effect hook '%s'" % fx.hook)
	if fx.has("state") and not EventEngine.STATES.has(fx.state):
		_err(w, "unknown state '%s'" % fx.state)
	if fx.has("force_evening"):
		var fe = fx.force_evening
		var a: String = fe if fe is String else String(fe.get("action", ""))
		if not EventEngine.FORCED_EVENINGS.has(a):
			_err(w, "unknown forced evening '%s'" % a)
	if fx.has("add_task"):
		var t: Dictionary = fx.add_task
		if not data.tasks.has(t.get("type", "")):
			_err(w, "unknown task type '%s'" % t.get("type", ""))
		_text(t.get("title_key", ""), int(caps.task_title), w + ".add_task.title_key")
		for k in ["on_complete", "on_quarter_end_unfinished"]:
			if t.has(k):
				_effects(t[k], w + ".add_task." + k)
	if fx.has("forced_blocks") and fx.forced_blocks.has("then"):
		_effects(fx.forced_blocks.then, w + ".forced_blocks.then")


func _check_strings(v, w: String) -> void:
	if v is Dictionary:
		for k in v:
			if k != "_doc":
				_check_strings(v[k], w + "." + k)
	elif v is Array:
		for i in v.size():
			_check_strings(v[i], "%s[%d]" % [w, i])
	elif v is String:
		_text(v.replace("%s", "").replace("%d", ""), 200, w)
