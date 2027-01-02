## The event and text rules (GDD 3.10), run by tools/validate_events.gd in CI and tested by
## tools/tests/event_validator_test.gd. docs/EVENTS.md §12.2 lists what each rule catches.
## Takes a data.gd instance and only reads it, so the tests can pass in broken events.
extends RefCounted

## Counts script errors. GDScript prints one and carries on with the next line of the caller, so
## without this a crash in the loader or in a rule would look like clean content (OIN-78, G25).
class ScriptErrorCounter extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1


const FONT_GLYPHS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789$:.,!?/+-%' "
## The keys of UIKit.ICON_FILES. ui_kit.gd needs the autoloads, so a headless script can't load it;
## tools/tests/event_validator_test.gd compares the two lists (OIN-78).
const ICONS := ["money", "coin", "energy", "calendar", "code", "social", "heart", "star", "pager", "tooth", "check", "stress", "rep"]
## Random events allowed to have neither cooldown_days nor a limit, and the flag that makes each one
## safe: the event needs the flag to appear, and every outcome must clear it (OIN-76, G13).
const NO_COOLDOWN_NEEDED := {
	"EV_TEAM_FAVOR_RETURNED": "theo_owes",  # Theo pays the favour back once
	"EV_DEBT_COMES_DUE": "shortcut_taken",  # each shortcut comes due once
}
## ActionTray only counts a forced block as done, and pays out `then`, for "help".
const FORCED_BLOCK_ACTIONS := ["help"]
const TextWrap := preload("res://scripts/ui/text_wrap.gd")
## Keys inside add_task and forced_blocks that hold effects which run later.
const LATER_EFFECTS := ["on_complete", "on_quarter_end_unfinished", "then"]

var errors: Array = []
var data
var caps: Dictionary
var limits := {}  # effect -> [lowest, highest], from balance.json events.effect_limits
var _event_id := ""  # the event being checked, for _chains
var _flag_reads := {}  # flag -> places that read it
var _flag_sets := {}  # flag -> places that set it
var _chains := {}  # event id -> ids it chains to
var _sim: Sim  # builds the hints for _hint_fits


func _init(d) -> void:
	data = d


## Runs every rule and returns the error lines. Empty means the content is fine.
func validate() -> Array:
	errors.append_array(data.load_errors)
	caps = data.b("text_caps")
	_load_limits()
	for path in data.event_files():
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(path)) == OK:  # if not, it's in load_errors
			_check_event_file(json.data, path.get_file())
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
			_text(t, int(caps.task_title), "tasks.json/" + type, false)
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
	for id in EventEngine.CODE_FIRED_EVENTS:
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


## A broken limit is reported once here, then allows anything, so it doesn't fail every event too.
func _load_limits() -> void:
	var table: Dictionary = data.b("events.effect_limits", {})
	for k in table:
		if k == "_doc":
			continue
		var v = table[k]
		if v is Array and v.size() == 2 and _is_number(v[0]) and _is_number(v[1]) and v[0] <= v[1]:
			limits[k] = v
		else:
			_err("balance.json events.effect_limits", "%s must be [lowest, highest], got %s" % [k, _show(v)])
			limits[k] = [-INF, INF]


# ============================================================ helpers

## Appends to the list kept under key.
func _note(lists: Dictionary, key: String, value) -> void:
	lists.get_or_add(key, []).append(value)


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


## False when v isn't an object, so the caller can stop before reading keys from it.
func _object(v, required: Array, optional: Array, w: String) -> bool:
	if not (v is Dictionary):
		_err(w, "must be an object with %s, got %s" % [", ".join(required), _show(v)])
		return false
	_keys(v, required + optional, w)
	for k in required:
		if not v.has(k):
			_err(w, "missing '%s'" % k)
	return true


## icons: whether this text is drawn with UIKit.rich(). Everywhere else a tag shows as literal text.
func _text(t, cap: int, where: String, icons := true) -> void:
	if not (t is String):
		_err(where, "text is not a string")
		return
	var stripped := RegEx.create_from_string("\\[i:([a-z_]+)\\]").sub(t, "", true)
	for m in RegEx.create_from_string("\\[i:([a-z_]+)\\]").search_all(t):
		if not icons:
			_err(where, "icon tag '%s' would show as plain text, icons only work in the event text and outcome text" % m.get_string(1))
		elif not ICONS.has(m.get_string(1)):
			_err(where, "unknown icon tag '%s'" % m.get_string(1))
	if stripped.length() > cap:
		_err(where, "text is %d chars (cap %d): %s" % [stripped.length(), cap, t])
	for ch in stripped:
		if ch.unicode_at(0) > 0x2000:
			_err(where, "emoji or symbol '%s' not allowed" % ch)
		elif not FONT_GLYPHS.contains(ch):
			_err(where, "glyph '%s' is missing from the Desk 9 font" % ch)


# ============================================================ one event

## data.gd loads no events from a file of another shape, and doesn't say so.
func _check_event_file(content, w: String) -> void:
	if not _object(content, ["events"], ["_doc"], w) or not content.has("events"):
		return
	if not (content.events is Array):
		_err(w, "events must be a list, got %s" % _show(content.events))
		return
	for i in content.events.size():
		var e = content.events[i]
		if not (e is Dictionary and e.has("id")):
			_err(w, "events[%d] must be an object with an id, got %s" % [i, _show(e).left(80)])


func _check_event(e: Dictionary) -> void:
	var w: String = e.id if e.get("id") is String else _show(e.get("id"))
	_event_id = w
	_keys(e, EventEngine.EVENT_KEYS, w)
	for k in ["id", "category", "title", "text", "portrait", "choices"]:
		if not e.has(k):
			_err(w, "missing '%s'" % k)
	var id_match := RegEx.create_from_string("^EV_[A-Z0-9_]+$").search(w)
	if id_match == null or id_match.get_string() != w:
		_err(w, "id must look like EV_FAMILY_NAME (capitals, digits and _)")
	if e.has("category") and not EventEngine.CATEGORIES.has(e.category):
		_err(w, "unknown category %s" % _show(e.category))
	_tags(e.get("tags", []), w)
	_text(e.get("title", ""), int(caps.title), w + ".title", false)
	_text(e.get("text", ""), int(caps.body), w + ".text")
	if e.has("portrait") and not EventEngine.PORTRAITS.has(e.portrait):
		_err(w, "unknown portrait %s" % _show(e.portrait))
	_conditions(e.get("conditions", {}), w + ".conditions")
	_how_often(e, w)
	_weight_formula(e, w)
	var choices = e.get("choices", [])
	if not (choices is Array):
		_err(w, "choices must be a list, got %s" % _show(choices))
		return
	if choices.is_empty() or choices.size() > 3:
		_err(w, "needs 1-3 choices")
	var texts: Array = []
	for i in choices.size():
		var errors_before := errors.size()
		_choice(choices[i], "%s.choice%d" % [w, i], texts)
		if errors.size() == errors_before:  # a broken choice can't be turned into a hint
			_hint_fits(choices[i], "%s.choice%d" % [w, i])


## scheduled, weight, cooldown_days and limit.
func _how_often(e: Dictionary, w: String) -> void:
	_bool("scheduled", e.get("scheduled", false), w)
	var random: bool = not e.get("scheduled", false)
	var weight = e.get("weight", 0)
	_number("weight", weight, w)
	if random and _is_number(weight) and weight <= 0 and e.get("weight_formula") == null:
		_err(w, "random event with zero weight")
	var cooldown = e.get("cooldown_days", 0)
	_at_least("cooldown_days", cooldown, 0, w)
	var lim = e.get("limit")
	if random and _is_number(cooldown) and cooldown == 0 and lim == null and not NO_COOLDOWN_NEEDED.has(w):
		_err(w, "random event with no cooldown_days and no limit, so it could show every day")
	if lim == null:
		return
	if lim is Dictionary and lim.get("per") is String and lim.per == "flag":
		_err(w, "limit.per 'flag' is not implemented yet (GDD 3.10). Ask the events engineer to build it")
	elif _object(lim, ["per", "count"], [], w + ".limit"):
		if lim.has("per"):
			_one_of("per", lim.per, EventEngine.LIMIT_PERIODS, w + ".limit")
		if lim.has("count"):
			_at_least("count", lim.count, 1, w + ".limit")


## texts: the event's earlier choice texts. This choice's text is added to it.
func _choice(c, w: String, texts: Array) -> void:
	if not (c is Dictionary):
		_err(w, "must be an object with text and outcomes, got %s" % _show(c))
		return
	_keys(c, EventEngine.CHOICE_KEYS, w)
	_text(c.get("text", ""), int(caps.choice), w + ".text", false)
	# A card queued in a save finds its choice by text (EventEngine.resolve_choice, OIN-75).
	if texts.has(c.get("text", "")):
		_err(w, "same text as another choice: '%s'" % [c.get("text", "")])
	texts.append(c.get("text", ""))
	_bool("uses_block", c.get("uses_block", false), w)
	if not c.has("check"):
		if c.has("result"):
			_err(w, "has result but no check, so the result is never used")
		if c.has("outcomes"):
			_outcomes(c.outcomes, w)
		else:
			_err(w, "missing outcomes")
		return
	if _object(c.check, ["skill", "difficulty"], [], w + ".check"):
		if c.check.has("skill"):
			_one_of("skill", c.check.skill, EventEngine.SKILL_KEYS, w + ".check")
		if c.check.has("difficulty"):
			_at_least("difficulty", c.check.difficulty, 1, w + ".check")
	if c.has("outcomes"):
		_err(w, "has both check and outcomes, so the outcomes are never used")
	if not c.has("result"):
		_err(w, "check needs result.success and result.fail")
	elif _object(c.result, ["success", "fail"], [], w + ".result"):
		for k in ["success", "fail"]:
			if c.result.has(k):
				_outcomes(c.result[k], w + "." + k)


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


func _outcomes(items, w: String) -> void:
	if not (items is Array):
		_err(w, "outcomes must be a list, got %s" % _show(items))
		return
	if items.is_empty():
		_err(w, "no outcomes")
		return
	var sum := 0.0
	var sum_known := true
	var chances := 0
	var ifs := 0
	var elses := 0
	var plain: Array = []  # outcomes with no chance, if or else
	for i in items.size():
		var o = items[i]
		var ow := "%s.outcome%d" % [w, i]
		if not (o is Dictionary):
			_err(ow, "must be an object with text and effects, got %s" % _show(o))
			sum_known = false
			continue
		_keys(o, EventEngine.OUTCOME_KEYS, ow)
		_text(o.get("text", ""), int(caps.outcome), ow + ".text")
		if o.has("chance"):
			chances += 1
			if _is_number(o.chance) and o.chance > 0 and o.chance <= 1:
				sum += float(o.chance)
			else:
				_err(ow, "chance must be a number above 0 and up to 1, got %s" % _show(o.chance))
				sum_known = false
		if o.has("if"):
			ifs += 1
			_conditions(o["if"], ow + ".if")
		if o.has("else"):
			elses += 1
			_switch("else", o["else"], ow)
		if not o.has("chance") and not o.has("if") and not o.has("else"):
			plain.append(ow)
		var fx = o.get("effects", {})
		_effects(fx, ow + ".effects")
		var trigger = NO_COOLDOWN_NEEDED.get(_event_id)
		if trigger != null and not (fx is Dictionary and fx.get("clear_flags") is Array and fx.clear_flags.has(trigger)):
			_err(ow, "must clear '%s': the event has no cooldown, so it would show again the next day" % trigger)
	if chances > 0 and ifs + elses > 0:
		_err(w, "mixes chance and if/else outcomes, so the chances are ignored")
	elif chances > 0 and sum_known and absf(sum - 1.0) > 0.0001:
		_err(w, "chances sum to %.3f, not 1.0" % sum)
	if chances + ifs + elses > 0:
		for ow in plain:
			_err(ow, "has no chance, if or else, so it's never picked")
	elif plain.size() > 1:
		_err(w, "several outcomes but no chance or if/else")
	if ifs > 0 and elses == 0:
		_err(w, "if without else")
	if elses > 1:
		_err(w, "more than one else, so only the first is used")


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
			_bool(k, v, w)
		"flags_all", "flags_none": _flag_names(k, v, _flag_reads, w)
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


func _above_zero(k: String, v, w: String) -> void:
	if not _is_number(v) or v <= 0:
		_err(w, "%s must be a number above 0, got %s" % [k, _show(v)])


func _at_least(k: String, v, low: int, w: String) -> void:
	if not _is_number(v) or v != floorf(v) or v < low:
		_err(w, "%s must be a whole number, %d or more, got %s" % [k, low, _show(v)])


func _bool(k: String, v, w: String) -> void:
	if not (v is bool):
		_err(w, "%s must be true or false, got %s" % [k, _show(v)])


## For keys that act just by being there: the engine never looks at the value (OIN-78, G14).
func _switch(k: String, v, w: String) -> void:
	if not (v is bool and v):
		_err(w, "%s must be true, got %s. Remove the key to turn it off" % [k, _show(v)])


## uses: _flag_reads or _flag_sets, or null when the names aren't cross-checked.
func _flag_names(k: String, v, uses, w: String) -> void:
	if not (v is Array):
		_err(w, "%s must be a list of flag names, got %s" % [k, _show(v)])
		return
	for f in v:
		if not (f is String):
			_err(w, "%s must be a list of flag names, got %s in it" % [k, _show(f)])
		elif uses != null:
			_note(uses, f, w)


func _whole(k: String, v, low: int, high: int, w: String) -> void:
	if not _is_number(v) or v != floorf(v) or v < low or v > high:
		_err(w, "%s must be a whole number from %d to %d, got %s" % [k, low, high, _show(v)])


func _one_of(k: String, v, allowed: Array, w: String) -> void:
	if not allowed.has(v):
		_err(w, "%s must be one of %s, got %s" % [k, ", ".join(allowed), _show(v)])


## nested: effects that run later (LATER_EFFECTS).
func _effects(fx, w: String, nested := false) -> void:
	if not (fx is Dictionary):
		_err(w, "must be an object like {\"rep\": 2}, got %s" % _show(fx))
		return
	_keys(fx, EventEngine.EFFECT_KEYS, w)
	for k in fx:
		if not EventEngine.EFFECT_KEYS.has(k):
			continue
		var before := errors.size()
		_effect_value(k, fx[k], w)
		if errors.size() == before:  # a value of the wrong kind has no size to check
			_limit(k, k, fx[k], w, nested)
		if fx[k] is Dictionary:
			for later in LATER_EFFECTS:
				if fx[k].has(later):
					_effects(fx[k][later], "%s.%s.%s" % [w, k, later], true)
	if fx.has("expires_days") and not fx.has("set_flags"):
		_err(w, "expires_days only works with set_flags in the same effects")
	if fx.has("open_screen") and nested:
		_err(w, "open_screen does nothing in effects that run later")


## Every number in an effect, however deep, needs a limit and must be inside it (OIN-161). Walking
## the value means a new numeric effect fails until someone gives it a limit.
## name: what the error calls it. key: its name in the limits table, where all skills share "xp".
func _limit(name: String, key: String, v, w: String, nested: bool) -> void:
	if v is Dictionary:
		for k in v:
			if not LATER_EFFECTS.has(k):  # _effects() checks those as effects of their own
				_limit("%s.%s" % [name, k], key if key == "xp" else "%s.%s" % [key, k], v[k], w, nested)
	elif v is Array:
		for item in v:
			_limit(name, key, item, w, nested)
	elif _is_number(v):
		if nested and limits.has("later." + key):
			key = "later." + key
		if not limits.has(key):
			_err(w, "%s has no limit, add '%s' to balance.json events.effect_limits" % [name, key])
		elif v < limits[key][0] or v > limits[key][1]:
			_err(w, "%s is %s, but the limit is %s to %s (balance.json events.effect_limits '%s')" % [
				name, _show(v), _show(limits[key][0]), _show(limits[key][1]), key])


## One arm per kind of value. A new effect key fails here until it gets one.
func _effect_value(k: String, v, w: String) -> void:
	var kw := w + "." + k  # where the keys inside an object effect are reported
	match k:
		"energy", "stress", "money", "rep", "clout", "debt", "next_morning_energy", "task_progress", \
		"bug_chance_next", "perf_bonus", "escaped_bugs", "escaped_bugs_team", "threshold_mod":
			_number(k, v, w)
		"set_next_morning_energy":
			if not _is_number(v) or v < 0 or v > 100:
				_err(w, "%s must be a number from 0 to 100, got %s" % [k, _show(v)])
		"task_efficiency_mult", "salary_mult", "meeting_also_code": _above_zero(k, v, w)
		"collab", "reviews", "incidents_caused":
			if not _is_number(v) or v != floorf(v):
				_err(w, "%s must be a whole number, got %s" % [k, _show(v)])
		"consume_weekend_block": _whole(k, v, 1, int(data.b("time.weekend_blocks")), w)
		"expires_days": _at_least(k, v, 1, w)
		"task_rushed", "remove_active_task", "swap_task_out", "complete_hotfix", "meeting_to_action", \
		"extra_oncall_week":
			_switch(k, v, w)
		"skip_blocks":
			if not _is_number(v) or v != 1:
				_err(w, "skip_blocks must be 1, got %s. It always skips just the current block" % _show(v))
		"set_flags": _flag_names(k, v, _flag_sets, w)
		"clear_flags": _flag_names(k, v, null, w)
		"open_screen": _one_of(k, v, ["job_board"], w)
		"state": _one_of(k, v, EventEngine.STATES, w)
		"hook": _one_of(k, v, EventEngine.EFFECT_HOOKS, w)
		"xp":
			if not (v is Dictionary):
				_err(w, "xp must be {skill: amount}, got %s" % _show(v))
				return
			for s in v:
				_one_of(k, s, EventEngine.SKILL_KEYS, w)
				_number("%s.%s" % [k, s], v[s], w)
		"add_task":
			_object_values(v, ["type", "points"], ["title_key", "committed", "hotfix", "delivery_mult",
					"on_complete", "on_quarter_end_unfinished"], kw)
		"bonus_blocks":
			_object_values(v, ["count", "eff_mult"], [], kw)
		"skip_days":
			_object_values(v, ["n"], ["start", "kind"], kw)
		"meetings_per_week_delta":
			if _object(v, ["value"], ["days"], kw):
				_meetings_delta(v, kw)
		"forced_blocks":
			_object_values(v, ["action", "count", "within_days"], ["then"], kw)
		"modifier": _modifier(v, kw)
		"force_evening": _force_evening(v, w, kw)
		"chain": _chain(v, w, kw)
		_:
			_err(w, "effect '%s' has no value check, add one to tools/event_validator.gd" % k)


## The keys inside add_task, bonus_blocks, skip_days and forced_blocks.
func _object_values(d, required: Array, optional: Array, w: String) -> void:
	if not _object(d, required, optional, w):
		return
	for k in required + optional:
		if not d.has(k):
			continue
		var v = d[k]
		match k:
			"type": _one_of(k, v, data.tasks.keys(), w)
			"points", "count", "within_days", "n": _at_least(k, v, 1, w)
			"title_key": _text(v, int(caps.task_title), w + ".title_key", false)
			"committed", "hotfix": _bool(k, v, w)
			"delivery_mult", "eff_mult": _above_zero(k, v, w)
			"start": _one_of(k, v, ["today", "tomorrow"], w)
			"kind": _one_of(k, v, EventEngine.SKIP_KINDS, w)
			"action": _one_of(k, v, FORCED_BLOCK_ACTIONS, w)
			"on_complete", "on_quarter_end_unfinished", "then": pass  # _effects() checks LATER_EFFECTS
			_: _err(w, "'%s' has no value check, add one to tools/event_validator.gd" % k)


func _meetings_delta(d: Dictionary, w: String) -> void:
	var value = d.get("value", 1)
	if not _is_number(value) or value != floorf(value) or value == 0:
		_err(w, "value must be a whole number other than 0, got %s" % _show(value))
	var days = d.get("days", -1)
	if not _is_number(days) or days != floorf(days) or (days < 1 and days != -1):
		_err(w, "days must be a whole number, 1 or more, or -1 for permanent, got %s" % _show(days))


## Only efficiency multipliers are read by the game (OIN-78, G16).
func _modifier(v, w: String) -> void:
	if not _object(v, ["id", "stat", "mult"], ["days", "add"], w):
		return
	if v.has("add"):
		_err(w, "add is not implemented, only mult is. Ask the events engineer to build it")
	if v.has("stat") and not ["efficiency"].has(v.stat):
		_err(w, "stat %s is not implemented, only efficiency is. Ask the events engineer to build it" % _show(v.stat))
	if v.has("id") and not (v.id is String):
		_err(w, "id must be a name in quotes, got %s" % _show(v.id))
	if v.has("mult"):
		_above_zero("mult", v.mult, w)
	_at_least("days", v.get("days", 1), 1, w)


## Either an action name, or an object that also sets how the action plays.
func _force_evening(v, w: String, kw: String) -> void:
	if not (v is Dictionary):
		_one_of("force_evening", v, EventEngine.FORCED_EVENINGS, w)
		return
	_object(v, ["action"], ["free", "skill", "xp"], kw)
	var action = v.get("action")
	if v.has("action"):
		_one_of("action", action, EventEngine.FORCED_EVENINGS, kw)
	if v.has("free"):
		_bool("free", v.free, kw)
		if not ["hang_out"].has(action):
			_err(kw, "free only works with hang_out")
	if v.has("skill"):
		_one_of("skill", v.skill, EventEngine.SKILL_KEYS, kw)
	if v.has("xp"):
		_above_zero("xp", v.xp, kw)
	for k in ["skill", "xp"]:
		if v.has(k) and not ["study"].has(action):
			_err(kw, "%s only works with study" % k)


func _chain(v, w: String, kw: String) -> void:
	if not _object(v, ["event_id"], ["delay_days"], kw):
		return
	if v.has("event_id"):
		if not data.events.has(v.event_id):
			_err(w, "chain to unknown event '%s'" % [v.event_id])
		_note(_chains, _event_id, v.event_id)
	_at_least("delay_days", v.get("delay_days", 1), 1, kw)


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


## The hint under a choice has room for two lines (OIN-193). The player sees only the if/else
## outcome that fits them, so each of those is checked as its own hint.
func _hint_fits(c: Dictionary, w: String) -> void:
	if _sim == null:
		_sim = Sim.new(data)
		_sim.new_game("", {"skin": 0, "hair": 0, "shirt": 0}, 1)
	var worst: Array = []
	for version: Dictionary in _hint_versions(c):
		var entries := Array(String(_sim.events.choice_view(version).hint).split(EventEngine.HINT_GAP, false))
		if c.get("uses_block", false):
			entries.push_front(data.s("event.uses_block"))
		var lines := TextWrap.lines(entries, TextWrap.HINT_W)
		if lines.size() > worst.size():
			worst = lines
	if worst.size() > TextWrap.HINT_LINES:
		_err(w, "the hint needs %d lines and the button has room for %d, so change fewer stats or skills: %s" % [worst.size(), TextWrap.HINT_LINES, EventEngine.HINT_GAP.join(worst)])


func _hint_versions(c: Dictionary) -> Array:
	var out: Array = []
	if not c.has("check"):
		for items: Array in _seen_together(c.outcomes):
			out.append({"text": c.text, "outcomes": items})
		return out
	for success: Array in _seen_together(c.result.success):
		for fail: Array in _seen_together(c.result.fail):
			out.append({"text": c.text, "check": c.check, "result": {"success": success, "fail": fail}})
	return out


## The sets of outcomes one hint can cover: each if/else outcome alone, or all the random ones.
func _seen_together(items: Array) -> Array:
	if items.any(func(o: Dictionary) -> bool: return o.has("if")):
		return items.map(func(o: Dictionary) -> Array: return [{"effects": o.get("effects", {})}])
	return [items]
