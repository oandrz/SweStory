## Event and text validator (GDD 3.10). Runs in CI; exit code 1 fails the build on:
## unknown keys, chance sums != 1.0, text over its cap, emoji or glyphs missing from the
## Desk 9 font, unknown portrait IDs, unknown chain targets, bad hooks/states, two choices
## with the same text in one event.
## Also checks EV_WB_BURNOUT_WARNING.stress_gte matches balance stress.warning_at.
##   godot --headless --script res://tools/validate_events.gd
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")
const FONT_GLYPHS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789$:.,!?/+-%' "
const ICONS := ["tooth", "heart", "energy", "stress", "auto", "menu", "lock", "pager", "coin", "star", "check", "box", "money", "calendar", "code", "social"]

var errors: Array = []
var data
var caps: Dictionary


func _init() -> void:
	data = DataScript.new()
	errors.append_array(data.load_errors)
	caps = data.b("text_caps")
	for id in data.event_order:
		_check_event(data.events[id])
	for type in data.tasks:
		for t in data.tasks[type]:
			_text(t, int(caps.task_title), "tasks.json/" + type)
	_check_strings(data.strings, "strings/en.json")
	_check_burnout_warning()
	for e in errors:
		printerr("ERROR: ", e)
	print("validated %d events, %d errors" % [data.event_order.size(), errors.size()])
	quit(1 if errors.size() > 0 else 0)


## The burnout warning fires from sim.gd when stress >= balance stress.warning_at, and the
## event's own stress_gte condition gates it again. Both must agree (OIN-32).
func _check_burnout_warning() -> void:
	var id := "EV_WB_BURNOUT_WARNING"
	if not data.events.has(id):
		_err(id, "missing")
		return
	var gte = data.events[id].get("conditions", {}).get("stress_gte")
	var warn = data.b("stress.warning_at")
	if gte == null or warn == null or float(gte) != float(warn):
		_err(id, "conditions.stress_gte (%s) must equal balance.json stress.warning_at (%s)" % [gte, warn])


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


func _check_event(e: Dictionary) -> void:
	var w: String = e.get("id", "?")
	_keys(e, EventEngine.EVENT_KEYS, w)
	for k in ["id", "category", "title", "text", "choices"]:
		if not e.has(k):
			_err(w, "missing '%s'" % k)
	_text(e.get("title", ""), int(caps.title), w + ".title")
	_text(e.get("text", ""), int(caps.body), w + ".text")
	if not EventEngine.PORTRAITS.has(e.get("portrait", "?")):
		_err(w, "unknown portrait '%s'" % e.get("portrait"))
	var lim = e.get("limit")
	if lim != null:
		if not (lim is Dictionary) or not EventEngine.LIMIT_PERIODS.has(lim.get("per", "")) or not lim.has("count"):
			_err(w, "bad limit")
	_conditions(e.get("conditions", {}), w + ".conditions")
	if not e.get("scheduled", false) and float(e.get("weight", 0)) <= 0 and e.get("weight_formula") == null:
		_err(w, "random event with zero weight")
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


func _conditions(c: Dictionary, w: String) -> void:
	_keys(c, EventEngine.CONDITION_KEYS, w)
	if c.has("hook") and not EventEngine.CONDITION_HOOKS.has(c.hook):
		_err(w, "unknown condition hook '%s'" % c.hook)


func _effects(fx: Dictionary, w: String) -> void:
	_keys(fx, EventEngine.EFFECT_KEYS, w)
	if fx.has("xp"):
		for s in fx.xp:
			if not EventEngine.SKILL_KEYS.has(s):
				_err(w, "unknown skill '%s'" % s)
	if fx.has("chain") and not data.events.has(fx.chain.get("event_id", "")):
		_err(w, "chain to unknown event '%s'" % fx.chain.get("event_id", ""))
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


# Free the Data node: it never joins the tree, so it would leak at exit (QA OIN-24 B9).
func _finalize() -> void:
	if is_instance_valid(data):
		data.free()
