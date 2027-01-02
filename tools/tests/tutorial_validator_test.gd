## Tests for the tutorial validator (OIN-180): each rule gets a deliberately broken tutorial and must
## print exactly the expected errors. The cases are in fixtures/broken_tutorial.json.
##   godot --headless --script res://tools/tests/tutorial_validator_test.gd
## Exit code 1 if any check fails.
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")
const EventValidator := preload("res://tools/event_validator.gd")
const TutorialValidator := preload("res://tools/tutorial_validator.gd")
const FIXTURE := "res://tools/tests/fixtures/broken_tutorial.json"

var data
var failures: Array = []
var passed := 0


func _init() -> void:
	var script_errors := EventValidator.ScriptErrorCounter.new()
	OS.add_logger(script_errors)
	data = DataScript.new()
	expect("the shipped tutorial", [])
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	_check_base_uses_everything(fixture.base.steps)
	_check_actions_match_the_tray()
	for c: Dictionary in fixture.cases:
		data.tutorial = fixture.base.duplicate(true)
		data.strings.tutorial = fixture.strings.duplicate()
		for path: String in c.get("set", {}):
			_set_path(data.tutorial, path, c.set[path])
		for key: String in c.get("texts", {}):
			_set_path(data.strings.tutorial, key, c.texts[key])
		expect(c.name, c.errors)
	OS.remove_logger(script_errors)
	check(script_errors.count == 0, "%d script errors above: a rule crashed instead of reporting" % script_errors.count)
	for f in failures:
		printerr("FAIL: ", f)
	print("tutorial validator: %d checks passed, %d failed" % [passed, failures.size()])
	quit(1 if failures.size() > 0 else 0)


## The good case holds every key, condition, end and arg, so a new one must be added there and gets a rule.
func _check_base_uses_everything(steps: Array) -> void:
	var used := {}
	for s: Dictionary in steps:
		used.merge(s)
		used.merge(s.when)
		used.merge(s.when.get("any_of", {}))
		for word: String in s.ends + s.get("args", []):
			used[word] = true
	for k: String in TutorialProgress.STEP_KEYS + TutorialProgress.WHEN_KEYS + TutorialProgress.ENDS + TutorialProgress.ARGS.keys():
		check(used.has(k), "'%s' isn't used in the base of %s" % [k, FIXTURE])


## The checker's list of what can be done in each kind of turn is what the game offers.
func _check_actions_match_the_tray() -> void:
	var sim := Sim.new(data)
	sim.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, 1)
	sim.st.modals = []
	sim.st.stage = "block_action"
	check(TutorialValidator.ACTIONS.keys() == TutorialValidator.BLOCK_KINDS, "ACTIONS and BLOCK_KINDS differ")
	for kind: String in TutorialValidator.BLOCK_KINDS:
		sim.st.day_state.block_kind = kind
		var offered: Array = sim.available_actions().map(func(a: Dictionary) -> String: return a.id)
		var listed: Array = TutorialValidator.ACTIONS[kind].duplicate()
		offered.sort()
		listed.sort()
		check(listed == offered, "a %s turn offers %s, the validator lists %s" % [kind, offered, listed])


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


## The validator must print exactly these errors, in any order.
func expect(what: String, want: Array) -> void:
	var got: Array = TutorialValidator.new(data).validate()
	got.sort()
	want = want.duplicate()
	want.sort()
	check(got == want, "%s\n    want: %s\n    got:  %s" % [what, "\n          ".join(want), "\n          ".join(got)])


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


func _finalize() -> void:
	if is_instance_valid(data):
		data.free()
