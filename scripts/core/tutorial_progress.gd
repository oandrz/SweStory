## The first-day tips (OIN-180): which tip is due, what ends it, and when it is too late for it.
## The tips themselves are data/tutorial/first_day.json (docs/TUTORIAL.md). This only reads Sim: it
## changes nothing there, uses no RNG, draws nothing and writes no file. Tutorial
## (scripts/ui/tutorial.gd) does the drawing and keeps user://tutorial.json.
class_name TutorialProgress
extends RefCounted

const VERSION := 1  # of the saved file
const OFF := "off"  # no file: an old career, which never sees tips
const ACTIVE := "active"
const DONE := "done"
const SKIPPED := "skipped"
const NOT_STARTED := -1  # window_day of a replay that waits for its first tip

# What a step may say. tools/tutorial_validator.gd fails on anything else.
const STEP_KEYS := ["id", "optional", "after", "when", "anchor", "one_outline", "text", "text_alt", "args", "ends", "width"]
const WHEN_KEYS := ["modal", "no_modal", "stage", "block_kind", "energy_lt", "stress_gte", "day_offset", "worked", "any_of"]
const ENDS := ["got_it", "action_any", "evening_action", "planning_card_on", "planning_resolved", "event_choice", "anchor_tapped"]
const ACTION_END := "action:"  # "action:<id>" ends with that one action
const ALT_IFS := ["planning_pct_gt_100"]
const ARGS := {"capacity_round": "d", "work_label": "s"}  # name -> its placeholder in the text
## Everything Hub and ModalLayer can point at. tools/tests/tutorial_test.gd checks that they do.
const ANCHORS := ["planning.title", "planning.card0", "planning.meter", "event.hint", "hub.task_card", "hub.next_step",
	"hub.stat.energy", "hub.stat.stress", "hub.tray.slot0", "hub.tray.review", "hub.tray.help", "hub.tray.learn",
	"hub.tray.coffee", "hub.tray.walk", "hub.tray.go_home", "hub.tray.overtime", "hub.tray.study", "hub.tray.hang_out"]
const TAPPABLE := ["hub.task_card", "hub.next_step"]  # anchors that report a tap, for "anchor_tapped"

var status := OFF
var done := {}  # step id -> the day it ended
var window_day := 0  # the first day tips may show
var replay := false
var worked := false  # a work turn was taken since the tips began
var _conf: Dictionary


func _init(conf: Dictionary) -> void:
	_conf = conf


# =====================================================================================
# The saved file
# =====================================================================================
## Starts again at the first tip. `day` is NOT_STARTED for a replay, whose days count from there.
func restart(day: int, is_replay: bool) -> void:
	status = ACTIVE
	done = {}
	window_day = day
	replay = is_replay
	worked = false


func to_json() -> String:
	return JSON.stringify({"version": VERSION, "status": status, "done": done, "window_day": window_day, "replay": replay, "worked": worked})


## Anything that isn't a whole file of this version counts as no file, so the game goes on without tips.
func load_json(text: String) -> bool:
	status = OFF
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return false
	var d: Dictionary = json.data
	if not (_is_number(d.get("version")) and int(d.version) == VERSION and d.get("status") in [ACTIVE, DONE, SKIPPED] and d.get("done") is Dictionary
			and _is_number(d.get("window_day")) and d.get("replay") is bool and d.get("worked") is bool):
		return false
	done = {}
	for id: String in d.done:
		if not _is_number(d.done[id]):
			return false
		done[id] = int(d.done[id])
	window_day = int(d.window_day)
	replay = d.replay
	worked = d.worked
	status = d.status
	return true


func _is_number(v: Variant) -> bool:
	return v is int or v is float


# =====================================================================================
# Which tip is due
# =====================================================================================
## The first tip that isn't done and whose moment it is, or {}. An open menu doesn't matter here.
func due(sim: Sim) -> Dictionary:
	if status != ACTIVE:
		return {}
	var day := int(sim.st.day)
	for step: Dictionary in _conf.steps:
		if not done.has(step.id) and _in_window(step, day) and _after_ok(step, day) and _when_ok(step.when, sim):
			return step
		if window_day == NOT_STARTED:
			return {}  # a replay waits for the first tip, whatever else would fit
	return {}


## Call with the tip that is about to show. Returns true if that changed the file.
func begin_window(day: int) -> bool:
	if window_day != NOT_STARTED:
		return false
	window_day = day
	return true


## Ends the tutorial when every tip is done or too late. Returns true if it did. A day before the
## window means the calendar started over (New Game+), so the rest is too late as well.
func close_if_over(day: int) -> bool:
	if status != ACTIVE or window_day == NOT_STARTED:
		return false
	for step: Dictionary in _conf.steps:
		if not done.has(step.id) and day >= window_day and not _missed(step, day):
			return false
	status = DONE
	return true


## The day a step may first show, counted from the window's first day.
func _offset(step: Dictionary) -> int:
	return int(step.when.get("day_offset", 0))


func _days() -> int:
	return int(_conf.replay_window_days if replay else _conf.window_days)


func _in_window(step: Dictionary, day: int) -> bool:
	return window_day == NOT_STARTED or day >= window_day + _offset(step) and not _missed(step, day)


func _missed(step: Dictionary, day: int) -> bool:
	return window_day != NOT_STARTED and day >= window_day + _offset(step) + _days()


## The step named in "after" is done, or too late. With a day_offset, that many days later.
func _after_ok(step: Dictionary, day: int) -> bool:
	if not step.has("after"):
		return true
	if done.has(step.after):
		return day >= int(done[step.after]) + _offset(step)
	return _missed(_step(step.after), day)


func _when_ok(when: Dictionary, sim: Sim) -> bool:
	for key: String in when:
		if not _holds(key, when[key], sim):
			return false
	return true


func _holds(key: String, want: Variant, sim: Sim) -> bool:
	match key:
		"modal": return sim.current_modal().get("type", "") == want
		"no_modal": return sim.current_modal().is_empty()
		"stage": return sim.st.stage in want if want is Array else sim.st.stage == want
		"block_kind": return sim.st.day_state.block_kind == want
		"energy_lt": return sim.energy() < float(want)
		"stress_gte": return sim.stress() >= float(want)
		"day_offset": return true  # a matter of days, see _in_window() and _after_ok()
		"worked": return worked
		"any_of": return want.keys().any(func(k: String) -> bool: return _holds(k, want[k], sim))
	return false


func _step(id: String) -> Dictionary:
	for step: Dictionary in _conf.steps:
		if step.id == id:
			return step
	return {}


# =====================================================================================
# What ends a tip
# =====================================================================================
## `happened` is what the player just did, in the words of ENDS. Ends `step` if that is one of its
## ends, and with it each step right after it that the same thing ends: starting the sprint during
## the first tip finishes all the planning tips. A tap on a tip or on what it points at only ends
## that tip. Returns true if it ended.
func finish(step: Dictionary, happened: Array, day: int) -> bool:
	if status != ACTIVE or step.is_empty() or not happened.any(func(what: String) -> bool: return step.ends.has(what)):
		return false
	done[step.id] = day
	if not (happened.has("got_it") or happened.has("anchor_tapped")):
		for next: Dictionary in _conf.steps:
			if next.get("after", "") == step.id and not done.has(next.id):
				finish(next, happened, day)
	if done.has(_conf.steps[-1].id):
		status = DONE
	return true


## Remembers that a work turn was taken, for "worked". Returns true if that is new.
func note_work(day: int) -> bool:
	if worked or status != ACTIVE or window_day == NOT_STARTED or day < window_day:
		return false
	worked = true
	return true


func skip() -> void:
	status = SKIPPED


# =====================================================================================
# What a tip says
# =====================================================================================
## `planning_pct` is how full the planning bar is, which only the planning card knows.
func text_of(step: Dictionary, sim: Sim, planning_pct: float) -> String:
	if step.has("text_alt") and step.text_alt["if"] == "planning_pct_gt_100" and planning_pct > 100.0:
		return sim.D.s(step.text_alt.text)
	var values: Array = step.get("args", []).map(func(arg: String) -> Variant: return _arg(arg, sim))
	return sim.D.s(step.text) % values if not values.is_empty() else sim.D.s(step.text)


func _arg(arg: String, sim: Sim) -> Variant:
	if arg == "capacity_round":
		return int(sim.planning_targets(sim.current_modal()).about)
	return sim.D.s("actions.%s.label" % sim.day_tray_order()[0])
