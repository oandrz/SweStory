## SWEStory career simulation (GDD v2, sections 1-3 and 5).
##
## Pure game logic: no nodes, no file IO. The UI (and the headless bot) drive it through:
##   current_modal() / resolve_modal(answer)   - screens and event cards, one at a time
##   available_actions() / act(id, params)     - the block/evening/weekend action tray
## and listen to `changed`, `toast`, `task_completed` and `autosave_requested`.
##
## The whole game state is the `st` Dictionary, saved verbatim as JSON (GDD 5.7).
##
## Sim owns the state, the calendar, the day pipeline (advance()) and the public API. The game
## rules live in helper models that work on the same `st` (ARCHITECTURE.md §10): WeekCycle,
## SprintModel, CareerModel, JobMarket and ActionTray, plus EventEngine for events. Their
## public methods are forwarded below, so callers only ever talk to Sim.
class_name Sim
extends RefCounted

signal changed
signal toast(text: String)
signal autosave_requested
signal task_completed

const SAVE_VERSION := 5  # ARCHITECTURE.md §7: any change to the shape of st bumps this and adds a _migrate step
const SKILLS := ["cod", "dbg", "arc", "com", "ldr"]
const BLOCK_NAMES := ["morning", "midday", "afternoon", "evening"]
const RATING_ORDER := ["ni", "meets", "exceeds", "outstanding"]
const WEEK_DAYS := 5  # the calendar has work days only (GDD 1.3)
const SPRINT_DAYS := 10

var D  # Data (res://scripts/core/data.gd instance)
var st: Dictionary = {}
var rng := RandomNumberGenerator.new()
var events: EventEngine
var log_lines: Array = []  # debug event/roll log, not saved
var week_cycle: WeekCycle
var sprint_model: SprintModel
var career_model: CareerModel
var next_step: NextStep
var job_market_model: JobMarket
var action_tray: ActionTray
var _day_snapshot: Dictionary = {}


func _init(data) -> void:
	D = data
	events = EventEngine.new(self)
	week_cycle = WeekCycle.new(self)
	sprint_model = SprintModel.new(self)
	career_model = CareerModel.new(self)
	next_step = NextStep.new(self)
	job_market_model = JobMarket.new(self)
	action_tray = ActionTray.new(self)


# =====================================================================================
# New game / save
# =====================================================================================
func new_game(player_name: String, avatar: Dictionary, seed_value: int = -1) -> void:
	_init_state(player_name, avatar, seed_value)
	advance()


func _init_state(player_name: String, avatar: Dictionary, seed_value: int) -> void:
	if seed_value < 0:
		seed_value = randi()
	rng.seed = seed_value
	var start: Dictionary = D.b("start")
	st = {
		"version": SAVE_VERSION,
		"seed": str(seed_value),
		"rng_state": "",
		"day": 0,
		"block": 0,
		"stage": "day_start",
		"modals": [],
		"next_id": 1,
		"player": {"name": player_name, "avatar": avatar},
		"stats": {"energy": start.energy, "stress": start.stress, "money": start.money, "clout": start.clout},
		"skills": {},
		"inventory": {"desk_items": [], "books": [], "course_charges": 0, "treats_used_quarter": 0},
		"employment": {"status": "employed", "skip_days_left": 0, "skip_kind": "", "unemployed_weeks": 0, "overdraft_weeks": 0,
			"light_days_left": 0, "light_kind": "", "return_card": "", "light_started_day": -1},
		"job": {},
		"career": {"oncall_weeks": 0, "last_level": int(start.level), "side_project_blocks": 0, "ng_plus_count": 0,
			"staff_project_done": false, "seen_events": [], "reviews_held": 0, "first_sprint_done": false, "stress_warned": false},
		"sprint": _empty_sprint(),
		"quarter_counters": _empty_quarter_counters(),
		"day_state": _empty_day_state(),
		"weekend": {"block": 0, "blocks": 2, "consumed_next": 0, "blog_done": false, "settled": false},
		"flags": {},
		"modifiers": [],
		"meeting_mods": [],
		"event_state": {"cooldowns": {}, "limits": {}, "chains": [], "random_event_today": false},
		"job_market": {"postings": [], "interviews": [], "offer": null, "pending_switch": null},
		"forced_blocks": [],
		"forced_rewards": [],
		"flaky_retry": {"left": 0, "until_day": -1},
	}
	for s in SKILLS:
		st.skills[s] = {"lvl": 1, "xp": 0}
	career_model._start_job(String(start.employer), int(start.level), -1.0, true)
	st.job.rep = float(start.rep)


func _empty_sprint() -> Dictionary:
	return {"active": false, "tasks": [], "active_task": -1, "backlog": [], "committed": 0.0, "delivered": 0.0,
		"feature_delivered": 0.0, "capacity": 0.0, "escapes": 0, "tasks_completed": 0, "points_completed_max": 0,
		"last_task_completed_day": -99, "pip_sprint": false, "away_days": 0, "away_precut": 0, "light_days": 0}


func _empty_quarter_counters() -> Dictionary:
	return {"delivered_points": 0.0, "feature_points_delivered": 0.0, "committed_points": 0.0, "escaped_bugs": 0.0,
		"incidents_caused": 0, "reviews": 0, "helps": 0, "learn_blocks": 0, "skill_levelups": 0, "debt_tasks_done": 0,
		"collab_event_points": 0, "burnouts": 0, "perf_bonus": 0, "away_days": 0, "leave_days": 0, "burnout_days": 0,
		"light_days": 0}


func _empty_day_state() -> Dictionary:
	return {"coffees_today": 0, "overtime_last_night": false, "overtime_tonight": false, "overtime_streak": 0,
		"hangout_this_week": false, "block_used": false, "skip_rest": false, "skipped": false, "block_kind": "work",
		"forced_evening": null, "next_morning_delta": 0, "next_morning_set": -1, "meeting_also_code": 0.0,
		"meeting_also_code_until": -1, "last_action": "", "burnout_warned": false, "away_counted": false,
		"light_counted": false}


func to_save() -> Dictionary:
	Sim.snap_in_place(st)
	st.rng_state = str(rng.state)
	return Sim.normalize(st.duplicate(true))


## Autosave points snap the live state the same way a save/load would, so a game that is
## saved and reloaded plays out exactly like one that never touched disk (QA OIN-24 B8).
func _autosave() -> void:
	Sim.snap_in_place(st)
	autosave_requested.emit()


func load_save(d: Dictionary) -> bool:
	var ver := Sim.save_version_of(d)
	# No version, a garbage version or one newer than this build: refuse, and touch no state.
	if ver < 1 or ver > SAVE_VERSION:
		return false
	# Reject truncated or hand-edited saves before touching any state.
	for k in ["seed", "rng_state", "day", "stats", "skills", "job", "employment"]:
		if not d.has(k):
			return false
	var m := Sim.migrate(d.duplicate(true))
	if m.is_empty():
		return false
	st = Sim.normalize(m)
	rng.seed = int(String(st.seed))
	rng.state = int(String(st.rng_state))
	events.drop_deleted_event_cards()
	changed.emit()
	return true


## The save's version as an int, or -1 if it is missing or not a whole number.
static func save_version_of(d: Dictionary) -> int:
	var v = d.get("version")
	if not (v is int or v is float):
		return -1
	if not is_finite(float(v)) or float(v) != floorf(float(v)):
		return -1
	return int(v)


## Bring a save of any version <= SAVE_VERSION up to SAVE_VERSION, one step at a time
## (ARCHITECTURE.md §7). Returns {} if a step can't handle the data.
static func migrate(d: Dictionary) -> Dictionary:
	var ver := Sim.save_version_of(d)
	while ver < SAVE_VERSION:
		match ver:
			1: d = Sim._migrate_1_to_2(d)
			2: d = Sim._migrate_2_to_3(d)
			3: d = Sim._migrate_3_to_4(d)
			4: d = Sim._migrate_4_to_5(d)
			_: return {}
		if d.is_empty():
			return {}
		ver += 1
		d.version = ver
	return d


## v1 -> v2: OIN-27 (PR #7, v0.1.2) changed the save shape without a bump, so v1 files exist
## both with and without these keys. Fill in what a pre-OIN-27 file lacks; later code reads
## them directly.
static func _migrate_1_to_2(d: Dictionary) -> Dictionary:
	for k in ["weekend", "day_state", "quarter_counters"]:
		if not d.get(k) is Dictionary:
			return {}
	if not d.get("modals", []) is Array:
		return {}
	# OIN-27 5c: the week is settled at weekend start. false sends a pre-OIN-27 mid-weekend
	# save through the settle-at-weekend-end path in _weekend_end().
	if not d.weekend.has("settled"):
		d.weekend.settled = false
	# OIN-27 5b: set when today's burnout warning fired. Was written only when it did.
	if not d.day_state.has("burnout_warned"):
		d.day_state.burnout_warned = false
	# OIN-27 5b: skill level-ups counted since the morning. No level-ups yet for an old snapshot.
	var snap = d.day_state.get("snapshot")
	if snap is Dictionary and not snap.has("levelups"):
		snap.levelups = d.quarter_counters.get("skill_levelups", 0)
	# OIN-27 5a/5b/1c: fields added to queued modals. Old modals keep their old behavior: the
	# standup always opens, the End of Day sheet always shows in full, no committee row.
	for m in d.get("modals", []):
		if not m is Dictionary:
			continue
		match String(m.get("type", "")):
			"standup":
				if not m.has("must_show"):
					m.must_show = true
				if not m.has("badges"):
					m.badges = ""
			"end_of_day":
				if not m.has("levelups"):
					m.levelups = 0
				if not m.has("notable"):
					m.notable = true
			"perf_review":
				if not m.has("committee"):
					m.committee = -1.0
	return d


## v2 -> v3 (OIN-178): days away lower the sprint and quarter targets. Leave taken before the
## update counts as zero. A burnout still running in an old save already cut the sprint's planned
## points for all its days (the old rule), so those days must not lower the sprint target again:
## `away_precut` holds how many of them are left. An empty sprint (unemployed) gets the keys too.
static func _migrate_2_to_3(d: Dictionary) -> Dictionary:
	for k in ["sprint", "quarter_counters", "day_state", "employment", "career", "event_state"]:
		if not d.get(k) is Dictionary:
			return {}
	if not d.sprint.has("away_days"):
		d.sprint.away_days = 0
	d.sprint.away_precut = 0
	if not d.quarter_counters.has("away_days"):
		d.quarter_counters.away_days = 0
	if not d.day_state.has("away_counted"):
		d.day_state.away_counted = false
	# OIN-178 burnout: the extended-leave cap to Meets is gone, and with it this counter. The
	# warning shows once per climb past stress.warning_at instead of once a quarter: a warning
	# already shown this quarter counts as shown for the current climb, so it doesn't repeat
	# until Stress drops below the line.
	d.quarter_counters.erase("extended_leave")
	if not d.career.has("stress_warned"):
		var rec = d.event_state.get("limits", {}).get("EV_WB_BURNOUT_WARNING")
		d.career.stress_warned = rec is Dictionary and String(rec.get("period", "")) == "q%d" % (int(d.get("day", 0)) / 30)
	# "Push through" no longer costs anything and nothing reads its flag, which has no expiry:
	# the quarter-end clear that used to remove it is gone, so remove it here.
	if d.get("flags") is Dictionary:
		d.flags.erase("ignored_warning")
	# Cards gained a tip_label (the label in front of the tip; empty means "Tip").
	for m in d.get("modals", []):
		if m is Dictionary and String(m.get("type", "")) == "info" and not m.has("tip_label"):
			m.tip_label = ""
	# OIN-178 performance plan: low_streak counts Needs Improvement ratings in a row, so an old save
	# starts from the ones at the end of its rating history. A plan already running carries on
	# under the new goals, with its one extension still unused. The old goal list goes.
	if d.get("job") is Dictionary and not d.job.is_empty():
		var pip = d.job.get("pip")
		if not pip is Dictionary:
			pip = {"active": false}
			d.job.pip = pip
		if not d.job.has("low_streak"):
			var n := 0
			var hist = d.job.get("rating_history", [])
			if hist is Array:
				for i in range(hist.size() - 1, -1, -1):
					if String(hist[i]) != "ni":
						break
					n += 1
			# Under the old rules two low reviews in a row always started a plan, so two or more
			# with no plan running means that plan was passed: the run starts again.
			if n >= 2 and not bool(pip.get("active", false)):
				n = 0
			d.job.low_streak = n
		pip.erase("goals")
		if not pip.has("extensions"):
			pip.extensions = 0
	# OIN-203: leave and sick days (check-in) and first-burnout days (quarter target). Leave
	# before the update counts as zero.
	for k in ["leave_days", "burnout_days"]:
		if not d.quarter_counters.has(k):
			d.quarter_counters[k] = 0
	# The sprint and quarter review cards gained these fields; old queued cards get "none away".
	for m in d.get("modals", []):
		if not m is Dictionary:
			continue
		match String(m.get("type", "")):
			"sprint_review":
				if not m.has("away_days"):
					m.away_days = 0
			"perf_review":
				var b = m.get("breakdown")
				if b is Dictionary:
					if not b.has("away_days"):
						b.away_days = 0
					if not b.has("share"):
						b.share = 1.0
	# A burnout running in an old save already cut this sprint's planned points (the old rule), so
	# its remaining days mustn't cut them again. Only if it began in this sprint: a burnout from
	# the previous sprint cut that sprint, and this one was planned in full afterwards. With the
	# away card open (stage day_end), today's leave day has started and won't be counted again.
	var left := int(d.employment.get("skip_days_left", 0))
	var total := int(d.employment.get("skip_total", left))
	var started := 1 if bool(d.day_state.get("skipped", false)) and String(d.get("stage", "")) == "day_end" else 0
	var burnout_day := int(d.get("day", 0)) - (total - left + started)
	if bool(d.sprint.get("active", false)) and left > 0 and String(d.employment.get("skip_kind", "")) in ["burnout", "extended"] \
			and burnout_day / SPRINT_DAYS == int(d.get("day", 0)) / SPRINT_DAYS:
		d.sprint.away_precut = maxi(left - started, 0)
	return d


## v3 -> v4 (OIN-213): light days after a burnout. A burnout or extended leave that ended before
## the update gets no light days and no Welcome back card; one still running gets them when it
## ends. Queued away cards show no Stress line.
static func _migrate_3_to_4(d: Dictionary) -> Dictionary:
	for k in ["sprint", "quarter_counters", "day_state", "employment"]:
		if not d.get(k) is Dictionary:
			return {}
	if not d.employment.has("light_days_left"):
		d.employment.light_days_left = 0
	if not d.employment.has("light_kind"):
		d.employment.light_kind = ""
	if not d.employment.has("return_card"):
		d.employment.return_card = ""
	if not d.employment.has("light_started_day"):
		d.employment.light_started_day = -1
	if not d.sprint.has("light_days"):
		d.sprint.light_days = 0
	if not d.quarter_counters.has("light_days"):
		d.quarter_counters.light_days = 0
	if not d.day_state.has("light_counted"):
		d.day_state.light_counted = false
	for m in d.get("modals", []):
		if m is Dictionary and String(m.get("type", "")) == "away" and not m.has("stress"):
			m.stress = -1
	return d


## v4 -> v5 (OIN-217): a waiting help-session reward remembers whether a session was attended. Old
## saves don't say, so they count as attended: nobody loses a reward by updating, and one already
## stuck with no sessions left is paid the next morning.
static func _migrate_4_to_5(d: Dictionary) -> Dictionary:
	if not d.get("forced_rewards") is Array:
		return {}
	for r in d.forced_rewards:
		if r is Dictionary and not r.has("attended"):
			r.attended = true
	return d


## JSON turns every number into a float. Turn integral floats back into ints so that
## save -> load -> save gives byte-identical JSON (GDD 7.3 acceptance 4).
static func normalize(v: Variant) -> Variant:
	if v is Dictionary:
		var out := {}
		for k in v:
			out[str(k)] = normalize(v[k])
		return out
	if v is Array:
		var a := []
		for x in v:
			a.append(normalize(x))
		return a
	if v is float and is_finite(v) and absf(v) < 1.0e12:
		var f: float = snappedf(v, 0.0001)  # drop float noise like 209299.99999999997
		if f == floorf(f):
			return int(f)
		return f
	return v


## Apply normalize()'s float snapping to the live state without replacing any Dictionary or
## Array, so UI code holding a reference (e.g. the shown modal) still sees the same object.
static func snap_in_place(v: Variant) -> void:
	if v is Dictionary:
		for k in v:
			var x = v[k]
			if x is Dictionary or x is Array:
				snap_in_place(x)
			elif x is float:
				v[k] = normalize(x)
	elif v is Array:
		for i in v.size():
			var x = v[i]
			if x is Dictionary or x is Array:
				snap_in_place(x)
			elif x is float:
				v[i] = normalize(x)


## Floats are written with 14 significant digits (not full precision): Godot's JSON parser
## can misread the 17th digit, which would break byte-identical round-trips.
static func save_json(d: Dictionary) -> String:
	return JSON.stringify(d, "", true, false)


# =====================================================================================
# Calendar helpers (GDD 1.1)
# =====================================================================================
func weekday() -> int: return int(st.day) % WEEK_DAYS  # 0 = Mon
func sprint_day() -> int: return int(st.day) % SPRINT_DAYS + 1
func quarter_day() -> int: return int(st.day) % 30 + 1
func week_abs() -> int: return int(st.day) / WEEK_DAYS
func sprint_abs() -> int: return int(st.day) / SPRINT_DAYS
func quarter_abs() -> int: return int(st.day) / 30
func year() -> int: return quarter_abs() / 4 + 1
func quarter_in_year() -> int: return quarter_abs() % 4 + 1
func week_in_quarter() -> int: return (int(st.day) % 30) / WEEK_DAYS + 1
func week_in_year() -> int: return 6 * (quarter_in_year() - 1) + week_in_quarter()


func calendar_label() -> String:
	var wd: String = D.strings.weekdays[weekday()]
	if st.stage in ["weekend_action", "weekend_end"]:
		wd = D.strings.weekdays[5 + mini(int(st.weekend.block), 1)]
		return D.s("hub.calendar_weekend") % [year(), week_in_year(), wd]
	var blk: String = D.strings.blocks[3 if st.stage in ["day_end", "day_rollover", "weekend_start"] else mini(int(st.block), 3)]
	return D.s("hub.calendar") % [year(), week_in_year(), wd, blk]


# =====================================================================================
# Stat helpers
# =====================================================================================
func employed() -> bool: return st.employment.status == "employed"
func level() -> int: return int(st.job.get("level", st.career.last_level))
func energy() -> float: return float(st.stats.energy)
func stress() -> float: return float(st.stats.stress)
func money() -> float: return float(st.stats.money)
func rep() -> float: return float(st.job.get("rep", 30))
func debt() -> float: return float(st.job.get("debt", 0))
func clout() -> float: return float(st.stats.clout)
func skill(s: String) -> int: return int(st.skills[s].lvl)
func employer() -> Dictionary: return D.employers.get(st.job.get("employer_id", ""), {})
func has_item(id: String) -> bool: return st.inventory.desk_items.has(id)
func overdrawn() -> bool: return money() < 0


func add_energy(v: float) -> void:
	st.stats.energy = clampf(energy() + v, 0.0, 100.0)


func add_stress(v: float) -> void:
	st.stats.stress = clampf(stress() + v, 0.0, 100.0)


func add_money(v: float) -> void:
	st.stats.money = money() + v


func add_rep(v: float) -> void:
	if st.job.is_empty():
		return
	st.job.rep = clampf(rep() + v, 0.0, 100.0)


func add_clout(v: float) -> void:
	st.stats.clout = clampf(clout() + v, 0.0, 100.0)


func add_debt(v: float) -> void:
	if st.job.is_empty():
		return
	st.job.debt = clampf(debt() + v, float(D.b("debt.min")), float(D.b("debt.max")))


func xp_to_next(lvl: int) -> int:
	return int(D.b("xp.factor")) * lvl * lvl


## gain = base x (1 + sum of bonuses)  (GDD 2.2)
func add_xp(s: String, base: float, learn := false, course := false) -> float:
	if not st.skills.has(s):
		return 0.0
	var bonus := 0.0
	bonus += float(item_effect_xp(s))
	if has_flag("mentor"):
		bonus += float(D.b("xp.mentor_bonus"))
	if learn and st.inventory.books.has(s):
		bonus += float(D.b("xp.book_bonus"))
	if course:
		bonus += float(D.b("xp.course_bonus"))
	var gain := base * (1.0 + bonus)
	var sk: Dictionary = st.skills[s]
	var max_lvl := int(D.b("xp.max_level"))
	if int(sk.lvl) >= max_lvl:
		return 0.0
	sk.xp = float(sk.xp) + gain
	while int(sk.lvl) < max_lvl and float(sk.xp) >= xp_to_next(int(sk.lvl)):
		sk.xp = float(sk.xp) - xp_to_next(int(sk.lvl))
		sk.lvl = int(sk.lvl) + 1
		st.quarter_counters.skill_levelups += 1
		_toast(D.s("toasts.skill_level") % [D.s("skills." + s), int(sk.lvl)])
	if int(sk.lvl) >= max_lvl:
		sk.xp = 0
	return gain


func total_xp(s: String) -> float:
	var t := float(st.skills[s].xp)
	for n in range(1, int(st.skills[s].lvl)):
		t += xp_to_next(n)
	return t


# ---- flags and modifiers -------------------------------------------------------------
func has_flag(f: String) -> bool:
	return st.flags.has(f)


func set_flag(f: String, expires_days := -1) -> void:
	st.flags[f] = {"set_day": int(st.day), "expires_day": (int(st.day) + expires_days) if expires_days > 0 else null}


func clear_flag(f: String) -> void:
	st.flags.erase(f)


func modifier_mult(stat: String) -> float:
	var m := 1.0
	for mod in st.modifiers:
		if mod.stat == stat and mod.has("mult"):
			m *= float(mod.mult)
	return m


func _toast(t: String) -> void:
	toast.emit(t)
	_log("toast: " + t)


func _log(t: String) -> void:
	log_lines.append("[%s] %s" % [calendar_label() if not st.is_empty() else "-", t])
	if log_lines.size() > 400:
		log_lines.pop_front()


func next_id() -> int:
	st.next_id = int(st.next_id) + 1
	return int(st.next_id)


# =====================================================================================
# Modal queue (GDD 1.3: one modal at a time)
# =====================================================================================
func current_modal() -> Dictionary:
	return st.modals[0] if not st.modals.is_empty() else {}


func push_modal(m: Dictionary, front := false) -> void:
	if front:
		st.modals.push_front(m)
	else:
		st.modals.append(m)


## Resolves the top modal. Returns false if the answer was rejected (e.g. bad commit).
func resolve_modal(answer: Dictionary = {}) -> bool:
	if st.modals.is_empty():
		return false
	var m: Dictionary = st.modals[0]
	var ok := true
	match m.type:
		"event":
			ok = events.resolve_choice(m, int(answer.get("choice", 0)))
		"planning":
			ok = sprint_model._resolve_planning(answer.get("commit", []))
			if ok:
				st.modals.pop_front()
		"job_board":
			ok = job_market_model._resolve_job_board(m, answer)
		"offer":
			st.modals.pop_front()
			job_market_model._resolve_offer(String(answer.get("decision", "later")))
		"fresh_start":
			st.modals.pop_front()
			career_model._begin_new_game_plus()
		_:
			st.modals.pop_front()
	if ok:
		advance()
	return ok


# =====================================================================================
# Time machine (GDD 1.3 end-of-period pipeline)
# =====================================================================================
func advance() -> void:
	var guard := 0
	while guard < 500:
		guard += 1
		if not st.modals.is_empty():
			break
		match st.stage:
			"day_start": _day_start()
			"block_start": _block_start()
			"block_action":
				if st.day_state.block_used or st.day_state.skip_rest:
					st.stage = "block_end"
				else:
					break
			"block_end": _block_end()
			"evening":
				if st.day_state.skip_rest:
					st.stage = "day_end"
				else:
					break
			"day_end": _day_end()
			"day_rollover": _day_rollover()
			"weekend_start": week_cycle._weekend_start()
			"weekend_action":
				if int(st.weekend.block) >= int(st.weekend.blocks):
					st.stage = "weekend_end"
				else:
					break
			"weekend_end": week_cycle._weekend_end()
			_:
				break
	changed.emit()


func _snapshot() -> Dictionary:
	var xp := 0.0
	for s in SKILLS:
		xp += total_xp(s)
	return {"energy": energy(), "stress": stress(), "money": money(), "rep": rep(), "clout": clout(), "debt": debt(), "xp": xp,
		"levelups": int(st.quarter_counters.skill_levelups) if st.has("quarter_counters") else 0}


func _day_start() -> void:
	var ds: Dictionary = st.day_state
	var was_overtime: bool = ds.overtime_tonight
	var streak: int = ds.overtime_streak
	var nm_delta: float = ds.next_morning_delta
	var nm_set: float = ds.next_morning_set
	var hang: bool = ds.hangout_this_week
	var mac: float = ds.meeting_also_code
	var mac_until: int = ds.meeting_also_code_until
	st.day_state = _empty_day_state()
	ds = st.day_state
	ds.overtime_last_night = was_overtime
	ds.overtime_streak = streak if was_overtime else 0
	ds.hangout_this_week = hang
	ds.meeting_also_code = mac
	ds.meeting_also_code_until = mac_until
	st.block = 0
	st.event_state.random_event_today = false
	_expire_timed()

	if sprint_day() == 1:
		var ps = st.job_market.pending_switch
		if ps != null and int(ps.start_day) <= int(st.day):
			st.job_market.pending_switch = null
			job_market_model._do_switch(ps.offer)
	# OIN-213: light days that ran out yesterday end before this week's meetings are placed. Not at
	# day end, so the last light day can still be given back if it becomes a day away.
	if int(st.employment.light_days_left) <= 0 and String(st.employment.light_kind) != "":
		career_model._end_light_days()
	if weekday() == 0:
		week_cycle._week_start()
	if employed() and sprint_day() == 1:
		sprint_model._sprint_start()
	if quarter_day() == 1:
		_quarter_start()

	# Morning energy (GDD 2.3) - the only place the overtime penalty applies.
	var e := float(D.b("energy.morning_base")) - float(D.b("energy.morning_stress_factor")) * stress()
	e += item_effect("morning_energy", 0.0)
	if was_overtime:
		e -= float(D.b("energy.overtime_penalty"))
	e += nm_delta
	if nm_set >= 0:
		e = nm_set
	st.stats.energy = clampf(e, float(D.b("energy.morning_min")), float(D.b("energy.morning_max")))
	_day_snapshot = _snapshot()
	st.day_state["snapshot"] = _day_snapshot
	action_tray.settle_missed_sessions()  # OIN-217: after the snapshot, so End of Day shows the reward
	_rearm_burnout_warning()

	# Skipped day (burnout recovery, PTO, conference, sick).
	if int(st.employment.skip_days_left) > 0:
		ds.skipped = true
		ds.skip_rest = true
		var kind: String = st.employment.skip_kind
		var total := int(st.employment.get("skip_total", st.employment.skip_days_left))
		var n := total - int(st.employment.skip_days_left) + 1
		var shown := -1
		# OIN-213: no line once Stress is at or under the end value (a restful weekend): it isn't
		# falling any more, and it isn't pulled back up either.
		if (kind == "burnout" or kind == "extended") and stress() > _recovery_stress_target(kind):
			_recovery_stress_step(kind)
			shown = roundi(stress())
		push_modal({"type": "away", "kind": kind, "n": n, "total": total, "tip": st.employment.get("tip", ""), "stress": shown})
		career_model._count_away_today(kind)
		st.stage = "day_end"
		return
	if employed():
		st.job.days_at_employer = int(st.job.days_at_employer) + 1
		career_model._count_light_today()
		career_model._welcome_back_card()
		push_modal({"type": "standup", "must_show": _standup_must_show(), "badges": standup_badges()})
	st.stage = "block_start"


## OIN-27 5a / OIN-25: the standup sheet still opens on an interview day, the first day of an
## on-call week, sprint day 1, a day with a scheduled or chained event, and during a PIP.
func _standup_must_show() -> bool:
	if on_call() and weekday() == 0:
		return true
	if sprint_day() == 1 or bool(st.job.pip.get("active", false)):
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


func _quarter_start() -> void:
	if employed():
		job_market_model._refresh_postings()


func _block_start() -> void:
	var ds: Dictionary = st.day_state
	if ds.skip_rest:
		st.stage = "day_end"
		return
	ds.block_used = false
	var key := "%d:%d" % [int(st.day), int(st.block)]
	ds.block_kind = "work" if employed() else "unemployed"
	if employed() and st.job.get("meeting_slots", []).has(key):
		ds.block_kind = "meeting"
	for fb in st.forced_blocks:
		if fb.key == key:
			ds.block_kind = "forced_" + String(fb.action)
	for iv in st.job_market.interviews:
		if iv.key == key:
			ds.block_kind = "interview"
	events.on_block_start()
	st.stage = "block_action"


func _block_end() -> void:
	_end_of_block_checks()
	st.block = int(st.block) + 1
	st.day_state.block_used = false
	if st.day_state.skip_rest:
		st.stage = "day_end"
	elif int(st.block) >= 3:
		st.stage = "evening"
	else:
		st.stage = "block_start"


## OIN-178: the burnout warning shows each time Stress climbs past stress.warning_at, at the end
## of a turn: once per climb, not once a quarter and not every turn while it stays high.
func _end_of_block_checks() -> void:
	if stress() >= float(D.b("stress.burnout_at")):
		career_model._start_burnout()
	elif stress() >= float(D.b("stress.warning_at")) and employed() and not bool(st.career.stress_warned):
		if events.try_scheduled("EV_WB_BURNOUT_WARNING"):
			st.day_state.burnout_warned = true
			st.career.stress_warned = true
	_rearm_burnout_warning()


## Stress back under the warning line: the next climb past it warns again.
func _rearm_burnout_warning() -> void:
	if stress() < float(D.b("stress.warning_at")):
		st.career.stress_warned = false


func _day_end() -> void:
	var ds: Dictionary = st.day_state
	# 4. On-call night roll.
	if on_call() and not ds.skipped and not ds.skip_rest and int(st.employment.skip_days_left) == 0:
		week_cycle._oncall_roll()
	# 5. End-of-Day summary.
	var snap: Dictionary = ds.get("snapshot", _snapshot())
	var now := _snapshot()
	if not ds.skipped:
		push_modal({"type": "end_of_day", "day": int(st.day), "label": calendar_label(),
			"deltas": {"energy": now.energy - snap.energy, "stress": now.stress - snap.stress, "money": now.money - snap.money,
				"rep": now.rep - snap.rep, "xp": now.xp - snap.xp},
			"tomorrow_meetings": meetings_on_day(int(st.day) + 1) if weekday() < 4 else 0, "skipped": ds.skipped,
			"levelups": int(st.quarter_counters.skill_levelups) - int(snap.levelups),
			"notable": _eod_notable(snap)})
	# Rep drift (GDD 3.3).
	if employed() and rep() > float(D.b("rep.drift_above")):
		add_rep(float(D.b("rep.drift_per_day")))
	# 6. Sprint Review on day 10/20/30.
	if employed() and sprint_day() == 10 and st.sprint.active:
		sprint_model._sprint_review()
	# 7. Quarter end on day 30.
	if quarter_day() == 30:
		career_model._quarter_end()
	if money() < float(D.b("fresh_start.money_floor")):
		career_model._fresh_start()
	# Skipped-day bookkeeping.
	if ds.skipped and int(st.employment.skip_days_left) > 0:
		st.employment.skip_days_left = int(st.employment.skip_days_left) - 1
		if int(st.employment.skip_days_left) == 0:
			_end_skip()
	# Offer expiry.
	var offer = st.job_market.offer
	if offer != null and int(offer.expires_day) <= int(st.day):
		st.job_market.offer = null
		_toast(D.s("toasts.offer_expired"))
	ds.overtime_streak = int(ds.overtime_streak) + (1 if ds.overtime_tonight else 0)
	# OIN-33 N1: the day number moves on in its own stage, after the End of Day sheet is
	# resolved, so the HUD still shows today while the ribbon or sheet is up.
	# The stage moves on BEFORE the autosave: a save that still said "day_end" would replay
	# this whole function on reload (second on-call roll, rep drift, Sprint Review, quarter
	# end and a second End of Day) on top of the modals already queued (OIN-135).
	st.stage = "weekend_start" if weekday() == 4 else "day_rollover"
	# 9. Autosave.
	_autosave()


func _day_rollover() -> void:
	st.day = int(st.day) + 1
	st.stage = "day_start"


## OIN-27 5b: days that still get the full End of Day sheet instead of the ribbon.
func _eod_notable(snap: Dictionary) -> bool:
	if weekday() == 4 or quarter_day() == 30:
		return true
	if employed() and sprint_day() == 10 and st.sprint.active:
		return true
	if st.job_market.offer != null or bool(st.day_state.burnout_warned):
		return true
	return int(st.quarter_counters.skill_levelups) > int(snap.levelups)


func _end_skip() -> void:
	var kind: String = st.employment.skip_kind
	if kind == "burnout" or kind == "extended":
		# Already there after the last day's step (_recovery_stress_step), or under it after a
		# restful weekend; this is for a v3 save, whose Stress didn't fall during the leave.
		st.stats.stress = minf(stress(), _recovery_stress_target(kind))
		st.stats.energy = 100.0
	st.employment.skip_kind = ""
	st.employment.erase("tip")
	if kind == "burnout" or kind == "extended":
		career_model._start_light_days(kind)


## OIN-213: Stress after a burnout or extended leave.
func _recovery_stress_target(kind: String) -> float:
	return float(D.b("burnout.extended_stress_after" if kind == "extended" else "burnout.stress_after"))


## OIN-213: on each day of a burnout or extended leave, Stress falls by an even share of what is
## left to fall, so it reaches the target on the last day, when it used to jump there. Worked out
## from today's value, so anything that moved Stress in between (a weekend) is evened out too.
func _recovery_stress_step(kind: String) -> void:
	var target := _recovery_stress_target(kind)
	var left := maxi(int(st.employment.skip_days_left), 1)
	st.stats.stress = stress() - (stress() - target) / float(left)


func _expire_timed() -> void:
	var d := int(st.day)
	for f in st.flags.keys():
		var exp = st.flags[f].get("expires_day")
		if exp != null and int(exp) <= d:
			st.flags.erase(f)
	var keep: Array = []
	for m in st.modifiers:
		if int(m.until_day) >= d:
			keep.append(m)
	st.modifiers = keep
	var mm: Array = []
	for m in st.meeting_mods:
		if int(m.until_day) < 0 or int(m.until_day) >= d:
			mm.append(m)
	st.meeting_mods = mm
	var fbs: Array = []
	for fb in st.forced_blocks:
		if int(String(fb.key).get_slice(":", 0)) >= d:
			fbs.append(fb)
	st.forced_blocks = fbs
	st.job_market.interviews = st.job_market.interviews.filter(func(iv): return int(String(iv.key).get_slice(":", 0)) >= d)


# =====================================================================================
# Action helpers (GDD 1.4), shared by the tray and the models
# =====================================================================================
func _apply_cost(conf: Dictionary) -> void:
	add_energy(float(conf.get("energy", 0)))
	add_stress(float(conf.get("stress", 0)))


func _grant_xp(xp: Dictionary) -> void:
	for s in xp:
		add_xp(String(s), float(xp[s]))


func lowest_skill() -> String:
	var best := "cod"
	for s in SKILLS:
		if total_xp(s) < total_xp(best):
			best = s
	return best


# =====================================================================================
# Desk Shop item effects (GDD 5.2)
# =====================================================================================
## Desk Shop effect of the owned items (data/shop.json is the only source of the values).
## replace=true: an owned item's value replaces `default` (espresso, headphones).
## mult=true: values multiply (monitor). Otherwise values add (chair, plant).
func item_effect(key: String, default: float, replace := false, mult := false) -> float:
	var v := default
	for it in D.shop.desk_items:
		if has_item(it.id) and it.effect.has(key):
			if replace:
				v = float(it.effect[key])
			elif mult:
				v *= float(it.effect[key])
			else:
				v += float(it.effect[key])
	return v


func item_effect_xp(skill_id: String) -> float:
	var v := 0.0
	for it in D.shop.desk_items:
		if has_item(it.id) and it.effect.has("xp_bonus"):
			v += float(it.effect.xp_bonus.get(skill_id, 0.0))
	return v


# =====================================================================================
# Public API of the helper models (ARCHITECTURE.md §10). Thin forwarders: the bodies live in
# the model scripts under scripts/core/, so UI, bot and tools code keeps calling Sim.
# =====================================================================================
# ---- WeekCycle forwarders (bodies in scripts/core/week_cycle.gd) ----
func _oncall_for_week(w: int) -> bool: return week_cycle._oncall_for_week(w)
func on_call() -> bool: return week_cycle.on_call()
func meetings_per_week() -> int: return week_cycle.meetings_per_week()
func meetings_on_day(d: int) -> int: return week_cycle.meetings_on_day(d)
func _weekend_end() -> void: week_cycle._weekend_end()
func weekly_expenses() -> float: return week_cycle.weekly_expenses()
func oncall_incident_chance() -> float: return week_cycle.oncall_incident_chance()


# ---- SprintModel forwarders (bodies in scripts/core/sprint_model.gd) ----
func open_tasks() -> Array: return sprint_model.open_tasks()
func active_task() -> Dictionary: return sprint_model.active_task()
func set_active_task(id: int) -> void: sprint_model.set_active_task(id)
func find_task_for(types: Array) -> Dictionary: return sprint_model.find_task_for(types)
func task_skill(t: Dictionary) -> float: return sprint_model.task_skill(t)
func stress_factor() -> float: return sprint_model.stress_factor()
func energy_factor(e: float) -> float: return sprint_model.energy_factor(e)
func efficiency_for(t: Dictionary, e_before: float) -> float: return sprint_model.efficiency_for(t, e_before)
func _progress_task(t: Dictionary, amount: float) -> void: sprint_model._progress_task(t, amount)
func bug_chance(t: Dictionary) -> float: return sprint_model.bug_chance(t)
func make_task(type: String, points: int, title := "") -> Dictionary: return sprint_model.make_task(type, points, title)
func add_committed_task(t: Dictionary) -> void: sprint_model.add_committed_task(t)
func pull_card(id: int) -> bool: return sprint_model.pull_card(id)
func hotfix_open() -> bool: return sprint_model.hotfix_open()
func expected_points() -> float: return sprint_model.expected_points()
func ramp_factor() -> float: return sprint_model.ramp_factor()
func capacity() -> float: return sprint_model.capacity()
func sprint_share() -> float: return sprint_model.sprint_share()
func sprint_target() -> float: return sprint_model.sprint_target()
func committed_target() -> float: return sprint_model.committed_target()
func quality_scaled_text(breakdown: Dictionary) -> String: return career_model.quality_scaled_text(breakdown)
func pip_standup_line() -> String: return career_model.pip_standup_line()
func pip_banner() -> String: return career_model.pip_banner()
func on_performance_plan() -> bool: return career_model.on_performance_plan()
func pip_goal() -> int: return career_model.pip_goal()
func planning_targets(m: Dictionary) -> Dictionary: return sprint_model.planning_targets(m)
func planning_valid(m: Dictionary, chosen_count: int, total: float) -> bool: return sprint_model.planning_valid(m, chosen_count, total)
func take_home_per_sprint() -> float: return sprint_model.take_home_per_sprint()


# ---- CareerModel forwarders (bodies in scripts/core/career_model.gd) ----
func perf_review_breakdown() -> Dictionary: return career_model.perf_review_breakdown()
func quarter_share() -> float: return career_model.quarter_share()
func rating_info(id: String) -> Dictionary: return career_model.rating_info(id)
func promotion_requirements() -> Array: return career_model.promotion_requirements()
func promotion_checklist() -> Array: return career_model.promotion_checklist()
func next_promotion_step() -> Dictionary: return next_step.next_promotion_step()
func _promotion_check() -> bool: return career_model._promotion_check()
func promotion_committee_chance(extra_q := 0) -> float: return career_model.promotion_committee_chance(extra_q)
func promotion_committee_row() -> float: return career_model.promotion_committee_row()
func _promote() -> void: career_model._promote()
func skip_days(n: int, start_today: bool, kind: String) -> void: career_model.skip_days(n, start_today, kind)
func layoff() -> void: career_model.layoff()


# ---- JobMarket forwarders (bodies in scripts/core/job_market.gd) ----
func interview_chance(posting: Dictionary) -> float: return job_market_model.interview_chance(posting)
func interview_base(posting: Dictionary) -> float: return job_market_model.interview_base(posting)
func posting_modifiers(posting: Dictionary) -> Array: return job_market_model.posting_modifiers(posting)
func interview_threshold(posting: Dictionary) -> float: return job_market_model.interview_threshold(posting)
func _refresh_postings() -> void: job_market_model._refresh_postings()
func lplus1_eligible() -> bool: return job_market_model.lplus1_eligible()
func add_recruiter_posting(threshold_mod: float) -> void: job_market_model.add_recruiter_posting(threshold_mod)
func can_counter_offer() -> bool: return job_market_model.can_counter_offer()
func accept_switch() -> void: job_market_model.accept_switch()
func cancel_offer_counter() -> void: job_market_model.cancel_offer_counter()


# ---- ActionTray forwarders (bodies in scripts/core/action_tray.gd) ----
func available_actions() -> Array: return action_tray.available_actions()
func day_tray_order() -> Array: return action_tray.day_tray_order()
func available_treats() -> Array: return action_tray.available_treats()
func action_enabled(id: String) -> bool: return action_tray.action_enabled(id)
func act(id: String, params: Dictionary = {}) -> bool: return action_tray.act(id, params)


# =====================================================================================
# Desk Shop (GDD 5.2)
# =====================================================================================
func buy_item(id: String) -> bool:
	if overdrawn() or has_item(id):
		return false
	for it in D.shop.desk_items:
		if it.id == id and money() >= float(it.price):
			add_money(-float(it.price))
			st.inventory.desk_items.append(id)
			changed.emit()
			return true
	return false


func buy_book(s: String) -> bool:
	var price := float(D.shop.book.price)
	if overdrawn() or st.inventory.books.has(s) or money() < price:
		return false
	add_money(-price)
	st.inventory.books.append(s)
	changed.emit()
	return true


func buy_course() -> bool:
	var price := float(D.shop.course.price)
	if overdrawn() or money() < price:
		return false
	add_money(-price)
	st.inventory.course_charges = int(st.inventory.course_charges) + int(D.shop.course.charges)
	changed.emit()
	return true


# =====================================================================================
# Debug hooks (GDD 7.1 debug menu). Used by the in-game debug menu and the test suite.
# =====================================================================================
func debug_force_event(id: String) -> void:
	if D.events.has(id):
		events.push_event(id, true)
		changed.emit()


func debug_burnout() -> void:
	st.stats.stress = 100.0
	career_model._start_burnout()
	advance()


func debug_pip() -> void:
	if employed():
		st.job.pip = {"active": true, "extensions": 0}
		changed.emit()


func debug_let_go() -> void:
	if employed():
		career_model._let_go()
		advance()


func debug_layoff() -> void:
	if employed():
		events.push_event("EV_TEAM_LAYOFF", true)
		changed.emit()


func debug_unemployed() -> void:
	if employed():
		career_model._become_unemployed()
		advance()


func debug_fresh_start() -> void:
	career_model._fresh_start()
	changed.emit()


func debug_oncall_week() -> void:
	if employed():
		st.job.oncall_this_week = true
		changed.emit()


func debug_incident() -> void:
	if employed():
		st.job.oncall_incidents_week = int(st.job.get("oncall_incidents_week", 0)) + 1
		events.push_event("EV_ONCALL_PAGE_3AM", true)
		changed.emit()


func debug_offer(employer_id: String, lvl: int) -> void:
	st.job_market.offer = {"employer_id": employer_id, "level": lvl,
		"salary": float(D.level_info(lvl).base_salary) * float(D.employers[employer_id].salary_mult), "expires_day": int(st.day) + 3}
	push_modal({"type": "offer"}, true)
	changed.emit()


func debug_set_seed(seed_value: int) -> void:
	rng.seed = seed_value
	st.seed = str(seed_value)
