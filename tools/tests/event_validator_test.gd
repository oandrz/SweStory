## Tests for the event validator (OIN-77, OIN-78): each rule gets a deliberately broken event and must
## print exactly the expected errors. The broken events are in fixtures/broken_events.json, and
## cases that need more than one changed event, or changed balance, are written out below.
##   godot --headless --script res://tools/tests/event_validator_test.gd
## Exit code 1 if any check fails.
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")
const EventValidator := preload("res://tools/event_validator.gd")
const FIXTURE := "res://tools/tests/fixtures/broken_events.json"

var data  # reloaded before each case, so cases can change it freely
var fixture: Dictionary
var failures: Array = []
var passed := 0


func _init() -> void:
	var script_errors := EventValidator.ScriptErrorCounter.new()
	OS.add_logger(script_errors)
	data = DataScript.new()
	fixture = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	test_shipped_content()
	test_fixture_cases()
	test_every_key_has_a_value_check()
	test_every_number_has_a_limit()
	test_broken_limits()
	test_money_limit_against_pay()
	test_chains_reach_scheduled_events()
	test_code_events_must_exist()
	test_code_flags_need_content()
	test_values_shared_with_balance()
	test_code_lists_match_source()
	test_event_file_shape()
	test_icons_match_ui_kit()
	test_skip_kinds_have_a_title()
	test_events_without_a_cooldown()
	OS.remove_logger(script_errors)
	check(script_errors.count == 0, "G25 %d script errors above: a rule crashed instead of reporting" % script_errors.count)
	for f in failures:
		printerr("FAIL: ", f)
	print("%d checks passed, %d failed" % [passed, failures.size()])
	quit(1 if failures.size() > 0 else 0)


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


## The validator must print exactly these errors, in any order. counts: which ones to look at.
func expect(what: String, want: Array, counts := func(_e): return true) -> void:
	var got: Array = EventValidator.new(data).validate().filter(counts)
	got.sort()
	want = want.duplicate()
	want.sort()
	check(got == want, "%s\n    want: %s\n    got:  %s" % [what, want, got])
	data.reload()


func add_event(changes := {}) -> Dictionary:
	var e: Dictionary = fixture.base.duplicate(true)
	for path in changes:
		_set_path(e, path, changes[path])
	data.events[e.id] = e
	data.event_order.append(e.id)
	return e


func _set_path(root, path: String, value) -> void:
	var parts := Array(path.split("."))
	var last = parts.pop_back()
	for p in parts:
		root = root[int(p)] if root is Array else root[p]
	if root is Array:
		last = int(last)
	if value is String and value == "<remove>":
		root.erase(last)
	else:
		root[last] = value


func test_shipped_content() -> void:
	expect("the shipped events", [])


## The cases use the fixture's own limits, so the Game Designer can change the real ones without
## editing them. The shipped events only have to fit the real limits (OIN-161).
func test_fixture_cases() -> void:
	var shipped: Array = data.events.keys()
	for c in fixture.cases:
		data.balance.events.effect_limits = fixture.limits
		add_event(c.set)
		expect(c.name, c.errors, func(e): return not (e.contains(", but the limit is ") and shipped.has(e.get_slice(".", 0))))


## The "good value" cases cover every condition and effect key, so a new key must be added there too.
func test_every_key_has_a_value_check() -> void:
	var conditions: Dictionary = _case("every condition key with a good value").conditions
	for k in EventEngine.CONDITION_KEYS:
		check(conditions.has(k), "condition '%s' has no good value in %s" % [k, FIXTURE])
	var effects: Dictionary = _case("every effect key with a good value").get("choices.0.outcomes.0.effects", {})
	for k in EventEngine.EFFECT_KEYS:
		check(effects.has(k), "effect '%s' has no good value in %s" % [k, FIXTURE])


## Every line in the limits table is needed: without it, a good value fails. So a limit under a
## misspelt name is noticed here, and so is a new numeric effect nobody gave a limit. Only the names
## in the table matter here, so any value the Game Designer picks is fine (OIN-161).
func test_every_number_has_a_limit() -> void:
	const ANY := [-1.0e9, 1.0e9]
	const TOO_HIGH := [1.0e9, 1.0e9]
	var effects: Dictionary = _case("every effect key with a good value").get("choices.0.outcomes.0.effects", {}).duplicate(true)
	effects.force_evening = {"action": "study", "xp": 20}  # the fixture case uses the short form
	var later := effects.duplicate(true)  # every effect again, as one that runs later
	later.erase("open_screen")
	effects.add_task.on_complete = later
	var names: Array = data.balance.events.effect_limits.keys()
	names.erase("_doc")
	for k: String in [""] + names:
		var limits := {}
		for n in names:
			limits[n] = ANY
		limits.erase(k)
		var want := "has no limit, add '%s' to balance.json events.effect_limits" % k
		if k.begins_with("later."):  # without it, the direct limit counts
			limits[k.trim_prefix("later.")] = TOO_HIGH
			want = ".on_complete: %s" % k.trim_prefix("later.")
		data.balance.events.effect_limits = limits
		add_event({"choices.0.outcomes.0.effects": effects})
		var got: Array = EventValidator.new(data).validate().filter(func(e): return e.begins_with("EV_TEST_BROKEN."))
		if k == "":
			check(got.is_empty(), "OIN-161 numbers with no limit: %s" % [got])
		else:
			check(got.any(func(e): return e.contains(want)), "OIN-161 the limit '%s' isn't used by any effect, got %s" % [k, got])
		data.reload()


func test_broken_limits() -> void:
	data.balance.events.effect_limits.merge({"rep": [5, -5], "stress": [1], "energy": ["low", "high"], "debt": 6}, true)
	var where := "balance.json events.effect_limits: "
	expect("OIN-161 limits of the wrong shape", [where + "rep must be [lowest, highest], got [5,-5]",
		where + "stress must be [lowest, highest], got [1]", where + "energy must be [lowest, highest], got [\"low\",\"high\"]",
		where + "debt must be [lowest, highest], got 6"])


## One event must not outweigh a week of normal work, for the worst paid player too (OIN-161).
func test_money_limit_against_pay() -> void:
	var lowest := INF
	for id in data.employers:
		lowest = minf(lowest, float(data.level_info(1).base_salary) * float(data.employers[id].salary_mult))
	var week := lowest / 52.0 * float(data.b("pay.take_home"))
	for amount in data.b("events.effect_limits.money"):
		check(absf(amount) <= week, "OIN-161 the money limit %s is more than a week of the lowest take-home pay (%d)" % [amount, week])


## What the named fixture case changes.
func _case(name: String) -> Dictionary:
	for c in fixture.cases:
		if c.name == name:
			return c.set
	check(false, "no case '%s' in %s" % [name, FIXTURE])
	return {"conditions": {}}


func test_chains_reach_scheduled_events() -> void:
	const EFFECTS := "choices.0.outcomes.0.effects"
	add_event({EFFECTS: {"chain": {"event_id": "EV_TEST_NEXT"}}})
	add_event({"id": "EV_TEST_NEXT", "scheduled": true, EFFECTS: {"chain": {"event_id": "EV_TEST_LAST"}}})
	add_event({"id": "EV_TEST_LAST", "scheduled": true})
	expect("G11 a chain of scheduled events from a random one", [])
	# Two scheduled events that only chain to each other never start.
	add_event({"id": "EV_TEST_A", "scheduled": true, EFFECTS: {"chain": {"event_id": "EV_TEST_B"}}})
	add_event({"id": "EV_TEST_B", "scheduled": true, EFFECTS: {"chain": {"event_id": "EV_TEST_A"}}})
	var why := ": scheduled, but no code fires it and no event that can appear chains to it"
	expect("G11 a closed loop of scheduled events", ["EV_TEST_A" + why, "EV_TEST_B" + why])


func test_code_events_must_exist() -> void:
	for id in EventEngine.CODE_FIRED_EVENTS:
		data.events.erase(id)
		data.event_order.erase(id)
		var got: Array = EventValidator.new(data).validate()
		check(got.has(id + ": used by code, but missing from data/events"), "G11 %s was removed, got %s" % [id, got])
		data.reload()


## Code reads heisenbug_open, so the event that sets it can't just stop doing so.
func test_code_flags_need_content() -> void:
	for c in data.events.EV_BUG_HEISENBUG.choices:
		for branch in [c.get("outcomes", []), c.get("result", {}).get("success", []), c.get("result", {}).get("fail", [])]:
			for o in branch:
				o.effects.erase("set_flags")
	expect("G3 code reads a flag nothing sets", ["EventEngine.CODE_FLAGS: reads flag 'heisenbug_open', but nothing sets it"])


func test_values_shared_with_balance() -> void:
	data.balance.oncall.unlock_level = 3
	expect("G20 oncall.unlock_level changed",
		["EV_ONCALL_SWAP: conditions.level_min (2) must equal balance.json oncall.unlock_level (3)"])
	data.events.EV_ONCALL_SWAP.conditions.erase("level_min")
	expect("G20 level_min removed",
		["EV_ONCALL_SWAP: conditions.level_min (null) must equal balance.json oncall.unlock_level (2)"])
	data.balance.stress.warning_at = 70
	expect("stress.warning_at changed",
		["EV_WB_BURNOUT_WARNING: conditions.stress_gte (62) must equal balance.json stress.warning_at (70)"])


## The lists in event_engine.gd are kept by hand, so compare them with what scripts/ really use.
## The scan only sees literal names. If code passes a flag or an event ID in a variable, add it to
## the list by hand, and teach this scan about it.
func test_code_lists_match_source() -> void:
	var ids := {}
	var flags := {}
	for id in EventEngine.SCHEDULED_DAY_EVENTS:
		ids[id] = true
	for path in _scripts("res://scripts"):
		var text := FileAccess.get_file_as_string(path)
		if path.ends_with("/event_engine.gd"):
			text = text.substr(text.find("\nfunc "))  # skip the lists themselves
		for m in RegEx.create_from_string("\"(EV_[A-Z0-9_]+)\"").search_all(text):
			ids[m.get_string(1)] = true
		for m in RegEx.create_from_string("\\b(set|has)_flag\\(\"(\\w+)\"").search_all(text):
			var uses: Dictionary = flags.get_or_add(m.get_string(2), {})
			uses["set" if m.get_string(1) == "set" else "read"] = true
	_same("CODE_FIRED_EVENTS", EventEngine.CODE_FIRED_EVENTS, ids.keys())
	_same("CODE_FLAGS", EventEngine.CODE_FLAGS.keys(), flags.keys())
	for f in flags:
		_same("CODE_FLAGS." + f, EventEngine.CODE_FLAGS.get(f, []), flags[f].keys())


func test_event_file_shape() -> void:
	for c in [
		[{"_doc": "Notes.", "events": []}, []],
		[[1], ["bugs.json: must be an object with events, got [1]"]],
		[{"event": []}, ["bugs.json: unknown key 'event'", "bugs.json: missing 'events'"]],
		[{"events": 5}, ["bugs.json: events must be a list, got 5"]],
		[{"events": [{"id": "EV_BUG_OK"}, 5, {"title": "No id"}]}, ["bugs.json: events[1] must be an object with an id, got 5",
			"bugs.json: events[2] must be an object with an id, got {\"title\":\"No id\"}"]],
	]:
		var v := EventValidator.new(data)
		v._check_event_file(c[0], "bugs.json")
		check(v.errors == c[1], "G25 file %s\n    want: %s\n    got:  %s" % [c[0], c[1], v.errors])


## The validator can't load ui_kit.gd, so its icon list is a copy. Read the original from the source.
func test_icons_match_ui_kit() -> void:
	var text := FileAccess.get_file_as_string("res://scripts/ui/ui_kit.gd")
	var block := RegEx.create_from_string("const ICON_FILES := \\{([^}]*)\\}").search(text)
	check(block != null, "G9 no ICON_FILES in ui_kit.gd")
	if block == null:
		return
	var drawn: Array = []
	for m in RegEx.create_from_string("\"(\\w+)\": \"(res://[^\"]+)\"").search_all(block.get_string(1)):
		drawn.append(m.get_string(1))
		check(ResourceLoader.exists(m.get_string(2)), "G9 icon '%s' has no file %s" % [m.get_string(1), m.get_string(2)])
	var listed := EventValidator.ICONS.duplicate()
	listed.sort()
	drawn.sort()
	check(listed == drawn, "G9 EventValidator.ICONS is out of step with UIKit.ICON_FILES\n    listed: %s\n    drawn:  %s" % [listed, drawn])


## The away screen falls back to "Away" for a kind it has no title for (OIN-80, G15).
func test_skip_kinds_have_a_title() -> void:
	var text := FileAccess.get_file_as_string("res://scripts/ui/modal_layer.gd")
	var titles := RegEx.create_from_string("func _away\\(.*\\n\\tvar titles := \\{(.*)\\}").search(text)
	check(titles != null, "G15 no titles in ModalLayer._away()")
	for kind in EventEngine.SKIP_KINDS:
		check(titles != null and titles.get_string(1).contains("\"%s\": " % kind), "G15 skip_days kind '%s' has no title in ModalLayer._away()" % kind)


func test_events_without_a_cooldown() -> void:
	for id in EventValidator.NO_COOLDOWN_NEEDED:
		var flag: String = EventValidator.NO_COOLDOWN_NEEDED[id]
		var conditions: Dictionary = data.events[id].conditions
		check((conditions.get("flags_all", []) + conditions.get("days_since_flag_gte", {}).keys()).has(flag),
			"G13 %s is exempt because of '%s', but can appear without it" % [id, flag])
	data.events.EV_TEAM_FAVOR_RETURNED.choices[0].outcomes[0].effects.erase("clear_flags")
	expect("G13 an exempt event that doesn't clear its flag", ["EV_TEAM_FAVOR_RETURNED.choice0.outcome0: must clear 'theo_owes': the event has no cooldown, so it would show again the next day"])


func _same(what: String, listed: Array, used: Array) -> void:
	listed = listed.duplicate()
	listed.sort()
	used.sort()
	check(listed == used, "EventEngine.%s is out of step with scripts/\n    listed: %s\n    used:   %s" % [what, listed, used])


func _scripts(dir: String) -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir + "/" + d))
	return out


# Free the Data node: it never joins the tree, so it would leak at exit (QA OIN-24 B9).
func _finalize() -> void:
	if is_instance_valid(data):
		data.free()
