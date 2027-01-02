## The rules for data/tutorial/first_day.json (OIN-180), run by tools/validate_events.gd in CI and
## tested by tools/tests/tutorial_validator_test.gd. docs/TUTORIAL.md explains every key.
## Takes a data.gd instance and only reads it, so the tests can pass in broken steps.
extends RefCounted

const FILE := "tutorial/first_day.json"
const TOP_KEYS := ["version", "window_days", "replay_window_days", "bubble_width", "steps"]
const MODALS := ["planning", "event"]  # the cards that have something to point at
const STAGES := ["block_action", "evening"]
const BLOCK_KINDS := ["work", "meeting", "interview", "unemployed"]
## What the player can do in each kind of turn. tutorial_validator_test.gd compares it with ActionTray.
const ACTIONS := {
	"work": ["code", "fix_bug", "refactor", "design_doc", "review", "help", "learn", "coffee", "walk"],
	"meeting": ["meeting"],
	"interview": ["interview"],
	"unemployed": ["job_search", "learn", "side_project", "rest", "walk"],
}
const WIDTHS := [120, 262]  # a bubble any narrower wraps every word; the play column is 266 px
## Lines in strings/en.json under "tutorial" that no step shows.
const UI_TEXTS := ["got_it", "skip", "skipped_toast", "done_toast", "replay", "replay_toast"]

var errors: Array = []
var data
var _ids: Array = []  # of the steps checked so far
var _texts := {}  # every key a step shows


func _init(d) -> void:
	data = d


## Runs every rule and returns the error lines. Empty means the tutorial is fine.
func validate() -> Array:
	var t: Dictionary = data.tutorial
	_keys(t, TOP_KEYS, TOP_KEYS, FILE)
	for k in ["version", "window_days", "replay_window_days"]:
		if t.has(k):
			_whole(k, t[k], 1, 30, FILE)
	if t.has("bubble_width"):
		_whole("bubble_width", t.bubble_width, WIDTHS[0], WIDTHS[1], FILE)
	var steps = t.get("steps")
	if not steps is Array or steps.is_empty():
		_err(FILE, "steps must be a list with at least one step")
		return errors
	for i in steps.size():
		_step(steps[i], "%s step %d" % [FILE, i + 1])
	for key: String in UI_TEXTS:
		_text("tutorial." + key, [], "strings/en.json")
	for key: String in data.strings.get("tutorial", {}):
		if not UI_TEXTS.has(key) and not _texts.has("tutorial." + key):
			_err("strings/en.json", "tutorial.%s isn't shown by any step" % key)
	return errors


func _step(s, w: String) -> void:
	if not s is Dictionary:
		_err(w, "must be an object, got %s" % JSON.stringify(s))
		return
	if s.get("id") is String:
		w = "%s %s" % [FILE, s.id]
	_keys(s, TutorialProgress.STEP_KEYS, ["id", "when", "anchor", "text", "ends"], w)
	if s.has("id"):
		if not s.id is String or not s.id.is_valid_identifier() or s.id != s.id.to_lower():
			_err(w, "id must be small letters, digits and _, got %s" % JSON.stringify(s.id))
		elif _ids.has(s.id):
			_err(w, "another step has the same id")
	if s.has("after") and not _ids.has(s.after):
		_err(w, "after must be the id of an earlier step, got %s" % JSON.stringify(s.after))
	for k in ["optional", "one_outline"]:
		if s.has(k) and not s[k] is bool:
			_err(w, "%s must be true or false, got %s" % [k, JSON.stringify(s[k])])
	if s.has("width"):
		_whole("width", s.width, WIDTHS[0], WIDTHS[1], w)
	var when = s.get("when", {})
	if not when is Dictionary:
		_err(w, "when must be an object, got %s" % JSON.stringify(when))
		when = {}
	elif s.has("when"):
		_when(when, w + ".when")
		if when.has("modal") == when.has("no_modal"):
			_err(w + ".when", "needs either modal or no_modal, so the tip knows its screen")
		if when.has("day_offset") and not s.has("after"):
			_err(w + ".when", "day_offset counts from the step in 'after', so it needs one")
	if s.has("anchor"):
		_anchors(s.anchor, when, w + ".anchor")
	if s.has("ends"):
		_ends(s.ends, s.get("anchor"), when, w + ".ends")
	_texts_of(s, when, w)
	_ids.append(s.get("id"))


func _when(when: Dictionary, w: String) -> void:
	for k: String in when:
		var v = when[k]
		match k:
			"modal": _one_of(k, v, MODALS, w)
			"stage":
				for one in (v if v is Array and not v.is_empty() else [v]):
					_one_of(k, one, STAGES, w)
			"block_kind": _one_of(k, v, BLOCK_KINDS, w)
			"no_modal", "worked":
				if not v is bool or not v:
					_err(w, "%s must be true, got %s. Remove the key to turn it off" % [k, JSON.stringify(v)])
			"energy_lt", "stress_gte": _whole(k, v, 1, 100, w)
			"day_offset": _whole(k, v, 1, 5, w)
			"any_of":
				if not v is Dictionary or v.size() < 2:
					_err(w, "any_of must be an object with at least two conditions, got %s" % JSON.stringify(v))
				elif v.has("any_of") or v.has("day_offset"):
					_err(w, "any_of can't hold any_of or day_offset")
				else:
					_when(v, w + ".any_of")
			_: _err(w, "unknown key '%s'" % k)


func _anchors(anchors, when: Dictionary, w: String) -> void:
	if not anchors is Array or anchors.is_empty():
		_err(w, "must be a list with at least one anchor, got %s" % JSON.stringify(anchors))
		return
	var screen: String = str(when.modal) if when.has("modal") else "hub"
	for a in anchors:
		if not TutorialProgress.ANCHORS.has(a):
			_err(w, "unknown anchor %s (known: %s)" % [JSON.stringify(a), ", ".join(TutorialProgress.ANCHORS)])
		elif a.get_slice(".", 0) != screen:
			_err(w, "'%s' isn't on the screen this step shows on (%s)" % [a, screen])


func _ends(ends, anchors, when: Dictionary, w: String) -> void:
	if not ends is Array or ends.is_empty():
		_err(w, "must be a list with at least one way to end the tip, got %s" % JSON.stringify(ends))
		return
	var modal := str(when.get("modal"))
	for e in ends:
		if e is String and e.begins_with(TutorialProgress.ACTION_END):
			var id: String = e.trim_prefix(TutorialProgress.ACTION_END)
			var kinds := ACTIONS.keys().filter(func(kind): return ACTIONS[kind].has(id))
			if kinds.is_empty():
				_err(w, "unknown action '%s'" % id)
			elif not _has_stage(when, "block_action") or BLOCK_KINDS.has(when.get("block_kind")) and not kinds.has(when.block_kind):
				_err(w, "'%s' can't happen where this step shows" % e)
		elif not TutorialProgress.ENDS.has(e):
			_err(w, "unknown end %s (known: %s, action:<id>)" % [JSON.stringify(e), ", ".join(TutorialProgress.ENDS)])
		# An end that can't happen on the step's screen would leave the tip up for good.
		elif e.begins_with("planning_") and modal != "planning" or e == "event_choice" and modal != "event" \
				or e == "action_any" and not _has_stage(when, "block_action") or e == "evening_action" and not _has_stage(when, "evening"):
			_err(w, "'%s' can't happen where this step shows" % e)
		elif e == "anchor_tapped" and not (anchors is Array and anchors.any(func(a): return TutorialProgress.TAPPABLE.has(a))):
			_err(w, "anchor_tapped needs one of these anchors: %s" % ", ".join(TutorialProgress.TAPPABLE))


func _has_stage(when: Dictionary, stage: String) -> bool:
	var stages = when.get("stage")
	return stages.has(stage) if stages is Array else str(stages) == stage


func _texts_of(s: Dictionary, when: Dictionary, w: String) -> void:
	var args = s.get("args", [])
	if not args is Array:
		_err(w, "args must be a list, got %s" % JSON.stringify(args))
		args = []
	for a in args:
		if not TutorialProgress.ARGS.has(a):
			_err(w, "unknown arg %s (known: %s)" % [JSON.stringify(a), ", ".join(TutorialProgress.ARGS.keys())])
		elif a == "capacity_round" and str(when.get("modal")) != "planning":
			_err(w, "capacity_round only works on the planning card")
	if s.has("text"):
		_text(s.text, args.filter(func(a): return TutorialProgress.ARGS.has(a)), w)
	if not s.has("text_alt"):
		return
	if not s.text_alt is Dictionary:
		_err(w, "text_alt must be an object, got %s" % JSON.stringify(s.text_alt))
		return
	_keys(s.text_alt, ["if", "text"], ["if", "text"], w + ".text_alt")
	if s.text_alt.has("if"):
		_one_of("if", s.text_alt["if"], TutorialProgress.ALT_IFS, w + ".text_alt")
	if s.text_alt.has("text"):
		_text(s.text_alt.text, [], w + ".text_alt")


## The glyphs are checked with every other string, in event_validator.gd.
func _text(key, args: Array, w: String) -> void:
	_texts[key] = true
	if not key is String or not key.begins_with("tutorial."):
		_err(w, "text must be a key under 'tutorial.' in strings/en.json, got %s" % JSON.stringify(key))
		return
	var text = data.strings.get("tutorial", {}).get(key.trim_prefix("tutorial."))
	if not text is String or text.strip_edges() == "":
		_err(w, "%s has no text in strings/en.json" % key)
		return
	var cap := int(data.b("text_caps.body"))
	if text.length() > cap:
		_err(w, "%s is %d letters (cap %d)" % [key, text.length(), cap])
	if text.contains("[i:"):
		_err(w, "%s has an icon tag, which a tip can't draw" % key)
	var want := args.map(func(a): return TutorialProgress.ARGS[a])
	var got: Array = []
	for m in RegEx.create_from_string("%([^%]?)").search_all(text.replace("%%", "")):
		got.append(m.get_string(1))
	if got != want:
		_err(w, "%s has the placeholders [%s], but args gives [%s]" % [key, _slots(got), _slots(want)])


func _slots(kinds: Array) -> String:
	return ", ".join(kinds.map(func(k): return "%" + k))


func _keys(d: Dictionary, allowed: Array, required: Array, w: String) -> void:
	for k in d:
		if not allowed.has(k):
			_err(w, "unknown key '%s'" % k)
	for k in required:
		if not d.has(k):
			_err(w, "missing '%s'" % k)


func _one_of(k: String, v, allowed: Array, w: String) -> void:
	if not allowed.has(v):
		_err(w, "%s must be one of %s, got %s" % [k, ", ".join(allowed), JSON.stringify(v)])


func _whole(k: String, v, low: int, high: int, w: String) -> void:
	if not (v is int or v is float) or v != floorf(v) or v < low or v > high:
		_err(w, "%s must be a whole number from %d to %d, got %s" % [k, low, high, JSON.stringify(v)])


func _err(where: String, msg: String) -> void:
	errors.append("%s: %s" % [where, msg])
