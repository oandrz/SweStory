## Tests for the event validator (OIN-77): each rule gets a deliberately broken event and must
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
	data = DataScript.new()
	fixture = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	test_shipped_content()
	test_fixture_cases()
	test_every_condition_has_a_value_check()
	test_chains_reach_scheduled_events()
	test_code_events_must_exist()
	test_code_flags_need_content()
	test_values_shared_with_balance()
	test_code_lists_match_source()
	for f in failures:
		printerr("FAIL: ", f)
	print("%d checks passed, %d failed" % [passed, failures.size()])
	quit(1 if failures.size() > 0 else 0)


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


## The validator must print exactly these errors, in any order.
func expect(what: String, want: Array) -> void:
	var got: Array = EventValidator.new(data).validate()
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
	var last: String = parts.pop_back()
	for p in parts:
		root = root[int(p)] if root is Array else root[p]
	root[last] = value


func test_shipped_content() -> void:
	expect("the shipped events", [])


func test_fixture_cases() -> void:
	for c in fixture.cases:
		add_event(c.set)
		expect(c.name, c.errors)


## The "good value" case covers every condition key, so a new key must be added there too.
func test_every_condition_has_a_value_check() -> void:
	var used: Array = fixture.cases[1].set.conditions.keys()
	for k in EventEngine.CONDITION_KEYS:
		check(used.has(k), "condition '%s' has no good value in %s" % [k, FIXTURE])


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
	for id in EventEngine.CODE_FIRED_EVENTS + EventEngine.CODE_NAMED_EVENTS:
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
	_same("CODE_FIRED_EVENTS + CODE_NAMED_EVENTS", EventEngine.CODE_FIRED_EVENTS + EventEngine.CODE_NAMED_EVENTS, ids.keys())
	_same("CODE_FLAGS", EventEngine.CODE_FLAGS.keys(), flags.keys())
	for f in flags:
		_same("CODE_FLAGS." + f, EventEngine.CODE_FLAGS.get(f, []), flags[f].keys())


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
