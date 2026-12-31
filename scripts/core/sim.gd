## SWEStory career simulation (GDD v2, sections 1-3 and 5).
##
## Pure game logic: no nodes, no file IO. The UI (and the headless bot) drive it through:
##   current_modal() / resolve_modal(answer)   - screens and event cards, one at a time
##   available_actions() / act(id, params)     - the block/evening/weekend action tray
## and listen to `changed`, `toast` and `autosave_requested`.
##
## The whole game state is the `st` Dictionary, saved verbatim as JSON (GDD 5.7).
class_name Sim
extends RefCounted

signal changed
signal toast(text: String)
signal autosave_requested

const SAVE_VERSION := 2  # ARCHITECTURE.md §7: any change to the shape of st bumps this and adds a _migrate step
const SKILLS := ["cod", "dbg", "arc", "com", "ldr"]
const BLOCK_NAMES := ["morning", "midday", "afternoon", "evening"]
const RATING_ORDER := ["ni", "meets", "exceeds", "outstanding"]

var D  # Data (res://scripts/core/data.gd instance)
var st: Dictionary = {}
var rng := RandomNumberGenerator.new()
var events: EventEngine
var log_lines: Array = []  # debug event/roll log, not saved
var _day_snapshot: Dictionary = {}


func _init(data) -> void:
	D = data
	events = EventEngine.new(self)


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
		"employment": {"status": "employed", "skip_days_left": 0, "skip_kind": "", "unemployed_weeks": 0, "overdraft_weeks": 0},
		"job": {},
		"career": {"oncall_weeks": 0, "last_level": int(start.level), "side_project_blocks": 0, "ng_plus_count": 0,
			"staff_project_done": false, "seen_events": [], "reviews_held": 0, "first_sprint_done": false},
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
	_start_job(String(start.employer), int(start.level), -1.0, true)
	st.job.rep = float(start.rep)


func _empty_sprint() -> Dictionary:
	return {"active": false, "tasks": [], "active_task": -1, "backlog": [], "committed": 0.0, "delivered": 0.0,
		"feature_delivered": 0.0, "capacity": 0.0, "escapes": 0, "tasks_completed": 0, "points_completed_max": 0,
		"last_task_completed_day": -99, "pip_sprint": false}


func _empty_quarter_counters() -> Dictionary:
	return {"delivered_points": 0.0, "feature_points_delivered": 0.0, "committed_points": 0.0, "escaped_bugs": 0.0,
		"incidents_caused": 0, "reviews": 0, "helps": 0, "learn_blocks": 0, "skill_levelups": 0, "debt_tasks_done": 0,
		"collab_event_points": 0, "burnouts": 0, "perf_bonus": 0, "extended_leave": false}


func _empty_day_state() -> Dictionary:
	return {"coffees_today": 0, "overtime_last_night": false, "overtime_tonight": false, "overtime_streak": 0,
		"hangout_this_week": false, "block_used": false, "skip_rest": false, "skipped": false, "block_kind": "work",
		"forced_evening": null, "next_morning_delta": 0, "next_morning_set": -1, "meeting_also_code": 0.0,
		"meeting_also_code_until": -1, "last_action": "", "burnout_warned": false}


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
func weekday() -> int: return int(st.day) % 5  # 0 = Mon
func sprint_day() -> int: return int(st.day) % 10 + 1
func quarter_day() -> int: return int(st.day) % 30 + 1
func week_abs() -> int: return int(st.day) / 5
func sprint_abs() -> int: return int(st.day) / 10
func quarter_abs() -> int: return int(st.day) / 30
func year() -> int: return quarter_abs() / 4 + 1
func quarter_in_year() -> int: return quarter_abs() % 4 + 1
func week_in_quarter() -> int: return (int(st.day) % 30) / 5 + 1


func calendar_label() -> String:
	var wd: String = D.strings.weekdays[weekday()]
	if st.stage in ["weekend_action", "weekend_end"]:
		wd = D.strings.weekdays[5 + mini(int(st.weekend.block), 1)]
		return "Y%d Q%d W%d %s" % [year(), quarter_in_year(), week_in_quarter(), wd]
	var blk: String = D.strings.blocks[3 if st.stage in ["day_end", "weekend_start"] else mini(int(st.block), 3)]
	return "Y%d Q%d W%d %s - %s" % [year(), quarter_in_year(), week_in_quarter(), wd, blk]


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
		_toast("%s level %d!" % [D.s("skills." + s), int(sk.lvl)])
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
			ok = _resolve_planning(answer.get("commit", []))
			if ok:
				st.modals.pop_front()
		"job_board":
			ok = _resolve_job_board(m, answer)
		"offer":
			st.modals.pop_front()
			_resolve_offer(String(answer.get("decision", "later")))
		"fresh_start":
			st.modals.pop_front()
			_begin_new_game_plus()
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
			"weekend_start": _weekend_start()
			"weekend_action":
				if int(st.weekend.block) >= int(st.weekend.blocks):
					st.stage = "weekend_end"
				else:
					break
			"weekend_end": _weekend_end()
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
			_do_switch(ps.offer)
	if weekday() == 0:
		_week_start()
	if employed() and sprint_day() == 1:
		_sprint_start()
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

	# Skipped day (burnout recovery, PTO, conference, sick).
	if int(st.employment.skip_days_left) > 0:
		ds.skipped = true
		ds.skip_rest = true
		var kind: String = st.employment.skip_kind
		var total := int(st.employment.get("skip_total", st.employment.skip_days_left))
		var n := total - int(st.employment.skip_days_left) + 1
		push_modal({"type": "away", "kind": kind, "n": n, "total": total, "tip": st.employment.get("tip", "")})
		st.stage = "day_end"
		return
	if employed():
		st.job.days_at_employer = int(st.job.days_at_employer) + 1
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


## OIN-27 5a: the toast text shown when the standup is auto-dismissed.
func standup_badges() -> String:
	var parts: Array = []
	if on_call():
		parts.append(D.s("pacing.on_call"))
	var mt := meetings_on_day(int(st.day))
	if mt <= 0:
		parts.append(D.s("pacing.no_meetings"))
	else:
		parts.append(D.s("pacing.meetings" if mt == 1 else "pacing.meetings_plural") % mt)
	return D.s("pacing.standup_toast") % ", ".join(parts)


func _week_start() -> void:
	st.day_state.hangout_this_week = false
	st.day_state.meeting_also_code = 0.0
	st.weekend.blog_done = false
	if employed():
		st.job.weeks_at_employer = int(st.job.weeks_at_employer) + 1
		add_debt(float(employer().get("passive_debt_week", 0)))
		st.job.oncall_this_week = _oncall_for_week(week_abs())
		st.job.oncall_incidents_week = 0
		_place_meetings()
	else:
		st.employment.unemployed_weeks = int(st.employment.unemployed_weeks) + 1
		_refresh_postings()


func _oncall_for_week(w: int) -> bool:
	if not employed() or level() < int(D.b("oncall.unlock_level")):
		return false
	if int(st.job.get("extra_oncall_week", -1)) == w:
		return true
	var weeks := int(st.job.weeks_at_employer) + (w - week_abs())
	var off := int(st.job.oncall_offset)
	var n := int(employer().get("oncall_every", 4))
	return weeks >= off and (weeks - off) % n == 0


func on_call() -> bool:
	return employed() and bool(st.job.get("oncall_this_week", false))


func meetings_per_week() -> int:
	var n := int(D.level_info(level()).meetings) + int(employer().get("meetings_mod", 0))
	n = maxi(n, int(D.b("meetings.min_per_week")))
	for m in st.meeting_mods:
		n += int(m.value)
	return maxi(n, int(D.b("meetings.min_per_week")))


func _place_meetings() -> void:
	var count := meetings_per_week()
	var slots: Array = []
	var per_day := {}
	var base := int(st.day)
	var guard := 0
	while slots.size() < count and guard < 200:
		guard += 1
		var d := base + rng.randi_range(0, 4)
		var b := rng.randi_range(0, 2)
		var key := "%d:%d" % [d, b]
		if slots.has(key) or int(per_day.get(d, 0)) >= int(D.b("meetings.max_per_day")):
			continue
		slots.append(key)
		per_day[d] = int(per_day.get(d, 0)) + 1
	st.job.meeting_slots = slots


func meetings_on_day(d: int) -> int:
	var n := 0
	for k in st.job.get("meeting_slots", []):
		if int(String(k).get_slice(":", 0)) == d:
			n += 1
	return n


func _quarter_start() -> void:
	if employed():
		_refresh_postings()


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


func _end_of_block_checks() -> void:
	if stress() >= float(D.b("stress.burnout_at")):
		_start_burnout()
	elif stress() >= float(D.b("stress.warning_at")) and employed():
		if events.try_scheduled("EV_WB_BURNOUT_WARNING"):
			st.day_state.burnout_warned = true


func _day_end() -> void:
	var ds: Dictionary = st.day_state
	# 4. On-call night roll.
	if on_call() and not ds.skipped and not ds.skip_rest and int(st.employment.skip_days_left) == 0:
		_oncall_roll()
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
		_sprint_review()
	# 7. Quarter end on day 30.
	if quarter_day() == 30:
		_quarter_end()
	if money() < float(D.b("fresh_start.money_floor")):
		_fresh_start()
	# Skipped-day bookkeeping.
	if ds.skipped and int(st.employment.skip_days_left) > 0:
		st.employment.skip_days_left = int(st.employment.skip_days_left) - 1
		if int(st.employment.skip_days_left) == 0:
			_end_skip()
	# Offer expiry.
	var offer = st.job_market.offer
	if offer != null and int(offer.expires_day) <= int(st.day):
		st.job_market.offer = null
		_toast("The job offer expired.")
	ds.overtime_streak = int(ds.overtime_streak) + (1 if ds.overtime_tonight else 0)
	# 9. Autosave.
	_autosave()
	if weekday() == 4:
		st.stage = "weekend_start"
	else:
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
		st.stats.stress = float(D.b("burnout.extended_stress_after" if kind == "extended" else "burnout.stress_after"))
		st.stats.energy = 100.0
	st.employment.skip_kind = ""
	st.employment.erase("tip")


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


func _weekend_start() -> void:
	var blocks := int(D.b("time.weekend_blocks")) - int(st.weekend.consumed_next)
	st.weekend.consumed_next = 0
	st.weekend.blocks = maxi(blocks, 0)
	st.weekend.block = 0
	st.weekend.treat_used = false
	if on_call():
		_oncall_roll()
	# OIN-27 5c: the week summary is settled here and shown as the header of one Weekend screen.
	var w := _settle_week()
	push_modal({"type": "weekend", "blocks": int(st.weekend.blocks), "expenses": w.expenses, "oncall_note": w.oncall_note})
	st.stage = "weekend_action"


func _weekend_end() -> void:
	if not bool(st.weekend.settled):
		# A pre-OIN-27 save made mid-weekend (migrated by _migrate_1_to_2): settle the week now.
		var w := _settle_week()
		push_modal({"type": "week_summary", "expenses": w.expenses, "oncall_note": w.oncall_note})
	st.weekend.settled = false
	if (not employed() and int(st.employment.overdraft_weeks) >= int(D.b("fresh_start.overdraft_weeks"))) \
			or money() < float(D.b("fresh_start.money_floor")):
		_fresh_start()
	st.day = int(st.day) + 1
	st.stage = "day_start"


## Weekly expenses, the on-call week result and the overdraft counter (GDD 2.3, 3.6, 3.9).
func _settle_week() -> Dictionary:
	st.weekend.settled = true
	# Weekly expenses (GDD 2.3 lifestyle creep).
	var exp := weekly_expenses()
	add_money(-exp)
	add_stress(item_effect("weekly_stress", 0.0))
	var oncall_note := ""
	if on_call():
		st.career.oncall_weeks = int(st.career.oncall_weeks) + 1
		if int(st.job.oncall_incidents_week) == 0:
			add_rep(float(D.b("oncall.quiet_week_rep")))
			add_stress(float(D.b("oncall.quiet_week_stress")))
			oncall_note = "Quiet on-call week: Rep +2, Stress -5"
	# Overdraft and Fresh Start (GDD 3.9).
	if overdrawn() and not employed():
		st.employment.overdraft_weeks = int(st.employment.overdraft_weeks) + 1
	elif not overdrawn():
		st.employment.overdraft_weeks = 0
	return {"expenses": exp, "oncall_note": oncall_note}


# =====================================================================================
# Actions (GDD 1.4)
# =====================================================================================
## Returns the tray for the current stage: [{id, label, enabled, reason, energy, stress, mode}].
func available_actions() -> Array:
	var out: Array = []
	if not st.modals.is_empty():
		return out
	match st.stage:
		"block_action":
			var kind: String = st.day_state.block_kind
			if kind == "meeting":
				out.append(_act_entry("meeting", true, "", "meeting"))
			elif kind == "interview":
				out.append(_act_entry("interview", true, "", "meeting"))
			elif kind.begins_with("forced_"):
				out.append(_act_entry(kind.trim_prefix("forced_"), true, "", "meeting"))
			elif kind == "unemployed":
				for id in ["job_search", "learn", "side_project", "rest", "walk"]:
					out.append(_day_entry(id))
			else:
				for id in day_tray_order():
					out.append(_day_entry(id))
		"evening":
			var fe = st.day_state.forced_evening
			if fe != null:
				var fid: String = fe if fe is String else String(fe.action)
				out.append(_act_entry("forced_evening", true, "", "evening", fid))
			else:
				for id in ["go_home", "overtime", "study", "hang_out", "job_search"]:
					out.append(_evening_entry(id))
		"weekend_action":
			for id in ["rest", "study", "social", "side_project", "blog_post", "job_search", "treat"]:
				out.append(_weekend_entry(id))
	return out


## Day tray order (GDD 6.2): matching work action first, then support actions.
func day_tray_order() -> Array:
	var first := "code"
	var t := active_task()
	if not t.is_empty():
		match String(t.type):
			"bug": first = "fix_bug"
			"debt": first = "refactor"
			"design": first = "design_doc"
	var order := [first]
	for id in ["code", "fix_bug", "refactor", "design_doc", "review", "help", "learn", "coffee", "walk"]:
		if not order.has(id):
			order.append(id)
	return order


func _act_entry(id: String, enabled: bool, reason: String, mode: String, sub := "") -> Dictionary:
	var label_id := sub if sub != "" else id
	var conf: Dictionary = D.b("actions." + id, {}) if D.balance.actions.has(id) else {}
	return {"id": id, "sub": sub, "label": D.s("actions.%s.label" % label_id, label_id.capitalize()),
		"tip": D.s("actions.%s.tip" % label_id, ""), "enabled": enabled, "reason": reason, "mode": mode,
		"energy": conf.get("energy", 0), "stress": conf.get("stress", 0)}


func _day_entry(id: String) -> Dictionary:
	var e := _act_entry(id, true, "", "day")
	var conf: Dictionary = D.balance.actions.get(id, {})
	if conf.has("unlock") and level() < int(conf.unlock):
		e.enabled = false
		e.reason = D.s("disabled.locked_level") % int(conf.unlock)
		return e
	if conf.get("work", false) and id != "refactor":
		if find_task_for(conf.types).is_empty():
			e.enabled = false
			e.reason = D.s("disabled.no_task") % D.s("task_types." + String(conf.types[0])).to_lower()
			return e
	if id == "rest":
		e.stress = D.b("actions.rest_unemployed.stress")
	if float(conf.get("energy", 0)) < 0 and energy() < float(D.b("energy.min_to_work")):
		e.enabled = false
		e.reason = D.s("disabled.tired")
	return e


func _evening_entry(id: String) -> Dictionary:
	var e := _act_entry(id, true, "", "evening")
	var conf: Dictionary = D.balance.evening.get(id, {})
	e.energy = conf.get("energy", 0)
	e.stress = conf.get("stress", 0)
	match id:
		"overtime":
			if open_tasks().is_empty():
				e.enabled = false
				e.reason = D.s("disabled.no_task") % "open"
			elif energy() < float(D.b("energy.min_to_work")):
				e.enabled = false
				e.reason = D.s("disabled.tired")
		"study":
			if energy() < float(D.b("energy.min_to_work")):
				e.enabled = false
				e.reason = D.s("disabled.tired")
		"hang_out":
			if overdrawn():
				e.enabled = false
				e.reason = D.s("disabled.overdraft")
			elif st.day_state.hangout_this_week:
				e.enabled = false
				e.reason = D.s("disabled.once_week")
	return e


func _weekend_entry(id: String) -> Dictionary:
	var e := _act_entry(id, true, "", "weekend")
	var conf: Dictionary = D.balance.weekend.get(id, {})
	e.stress = conf.get("stress", 0)
	match id:
		"social":
			if overdrawn():
				e.enabled = false
				e.reason = D.s("disabled.overdraft")
		"blog_post":
			if st.weekend.blog_done:
				e.enabled = false
				e.reason = D.s("disabled.once_weekend")
		"treat":
			if overdrawn():
				e.enabled = false
				e.reason = D.s("disabled.overdraft")
			elif available_treats().is_empty():
				e.enabled = false
				e.reason = "No treat available"
	return e


func available_treats() -> Array:
	var out: Array = []
	for t in D.shop.treats:
		if money() < float(t.price):
			continue
		if int(t.blocks) > int(st.weekend.blocks) - int(st.weekend.block):
			continue
		if int(t.per_quarter) > 0 and int(st.inventory.treats_used_quarter) >= int(t.per_quarter):
			continue
		out.append(t)
	return out


func action_enabled(id: String) -> bool:
	for a in available_actions():
		if a.id == id:
			return a.enabled
	return false


## Performs a tray action. params: {skill, course} for learn/study, {treat} for treats.
func act(id: String, params: Dictionary = {}) -> bool:
	if not st.modals.is_empty():
		return false
	var entry := {}
	for a in available_actions():
		if a.id == id:
			entry = a
	if entry.is_empty() or not entry.enabled:
		return false
	match st.stage:
		"block_action":
			_do_day_action(id, params)
			st.day_state.last_action = id
			if not st.day_state.get("job_board_pending", false):
				st.day_state.block_used = true
		"evening":
			_do_evening_action(id, params)
		"weekend_action":
			_do_weekend_action(id, params)
	advance()
	return true


func _do_day_action(id: String, params: Dictionary) -> void:
	var conf: Dictionary = D.balance.actions.get(id, {})
	match id:
		"code", "fix_bug", "design_doc":
			_work(id, conf.types, 1.0, true)
		"refactor":
			if find_task_for(conf.types).is_empty():
				_apply_cost(conf)
				_grant_xp(conf.get("xp", {}))
				add_debt(float(conf.no_task_debt))
			else:
				_work(id, conf.types, 1.0, true)
		"review":
			_apply_cost(conf)
			_grant_xp(conf.xp)
			st.quarter_counters.reviews += 1
			if rng.randf() < float(conf.catch_chance):
				add_rep(float(conf.catch_rep))
				_toast("You caught a teammate's bug. Rep +1")
		"help":
			_apply_cost(conf)
			_grant_xp(conf.xp)
			st.quarter_counters.helps += 1
			_consume_forced_block()
		"learn":
			_apply_cost(conf)
			var course := _use_course(params)
			add_xp(String(params.get("skill", lowest_skill())), float(conf.learn_xp), true, course)
			st.quarter_counters.learn_blocks += 1
		"coffee":
			st.day_state.coffees_today = int(st.day_state.coffees_today) + 1
			if int(st.day_state.coffees_today) <= int(conf.full_uses):
				add_energy(item_effect("coffee_energy", float(conf.energy), true))
				add_stress(float(conf.stress))
			else:
				add_energy(float(conf.reduced_energy))
				add_stress(float(conf.reduced_stress))
		"walk":
			_apply_cost(conf)
		"rest":
			add_stress(float(D.b("actions.rest_unemployed.stress")))
		"side_project":
			_side_project()
		"meeting":
			_meeting()
		"interview":
			_interview_block()
		"job_search":
			_open_job_board("day")


func _apply_cost(conf: Dictionary) -> void:
	add_energy(float(conf.get("energy", 0)))
	add_stress(float(conf.get("stress", 0)))


func _grant_xp(xp: Dictionary) -> void:
	for s in xp:
		add_xp(String(s), float(xp[s]))


func _use_course(params: Dictionary) -> bool:
	if params.get("course", false) and int(st.inventory.course_charges) > 0:
		st.inventory.course_charges = int(st.inventory.course_charges) - 1
		return true
	return false


func lowest_skill() -> String:
	var best := "cod"
	for s in SKILLS:
		if total_xp(s) < total_xp(best):
			best = s
	return best


func _meeting() -> void:
	var conf: Dictionary = D.b("actions.meeting")
	add_energy(float(conf.energy))
	add_stress(item_effect("meeting_stress", float(conf.stress), true))
	_grant_xp(conf.xp)
	var mac := float(st.day_state.meeting_also_code)
	if mac > 0:
		var t := find_task_for(["feature", "chore"])
		if not t.is_empty():
			_progress_task(t, efficiency_for(t, energy()) * mac)


func _side_project() -> void:
	var conf: Dictionary = D.b("weekend.side_project")
	_grant_xp(conf.xp)
	st.career.side_project_blocks = int(st.career.side_project_blocks) + 1
	if int(st.career.side_project_blocks) % int(conf.clout_every) == 0:
		add_clout(1)
		_toast("Side project: Clout +1")


func _consume_forced_block() -> void:
	var key := "%d:%d" % [int(st.day), int(st.block)]
	for i in range(st.forced_blocks.size() - 1, -1, -1):
		if st.forced_blocks[i].key == key:
			var group: int = st.forced_blocks[i].group
			st.forced_blocks.remove_at(i)
			var left := 0
			for fb in st.forced_blocks:
				if fb.group == group:
					left += 1
			if left == 0:
				for r in st.forced_rewards:
					if r.group == group:
						events.apply_effects(r.effects, {})
						_toast("Onboarding buddy done!")
				st.forced_rewards = st.forced_rewards.filter(func(r): return r.group != group)


func _do_evening_action(id: String, params: Dictionary) -> void:
	var ev_conf: Dictionary = D.b("evening")
	var action := id
	var fe = st.day_state.forced_evening
	var fixed_xp := -1.0
	var free := false
	if id == "forced_evening":
		if fe is String:
			action = fe
		else:
			action = String(fe.action)
			fixed_xp = float(fe.get("xp", -1))
			free = bool(fe.get("free", false))
			if fe.has("skill"):
				params = {"skill": fe.skill}
	var decay := 5.0
	match action:
		"go_home", "resume":
			decay = float(ev_conf.go_home.decay)
		"overtime":
			var c: Dictionary = ev_conf.overtime
			var t := active_task()
			if t.is_empty():
				var ot := open_tasks()
				t = ot[0] if not ot.is_empty() else {}
			if not t.is_empty():
				_progress_task(t, efficiency_for(t, energy()))
				_grant_xp({_skill_key_for(String(t.type)): float(c.xp)})
			add_energy(float(c.energy))
			add_stress(float(c.stress))
			st.day_state.overtime_tonight = true
			decay = float(c.decay)
		"study":
			var c: Dictionary = ev_conf.study
			add_energy(float(c.energy))
			add_stress(float(c.stress))
			var course := _use_course(params)
			add_xp(String(params.get("skill", lowest_skill())), fixed_xp if fixed_xp > 0 else float(c.learn_xp), true, course)
			decay = float(c.decay)
		"hang_out":
			var c: Dictionary = ev_conf.hang_out
			add_stress(float(c.stress))
			if not free:
				add_money(float(c.money))
				st.day_state.hangout_this_week = true
			_grant_xp(c.xp)
			decay = float(c.decay)
		"job_search":
			_open_job_board("evening")
			return
	_finish_evening(decay)


func _finish_evening(decay: float) -> void:
	add_stress(-decay)
	if stress() >= float(D.b("stress.burnout_at")):
		_start_burnout()
	st.block = 3
	st.stage = "day_end"


func _do_weekend_action(id: String, params: Dictionary) -> void:
	var w: Dictionary = D.b("weekend")
	var used := 1
	match id:
		"rest":
			add_stress(float(w.rest.stress))
		"study":
			add_stress(float(w.study.stress))
			add_xp(String(params.get("skill", lowest_skill())), float(w.study.learn_xp), true, _use_course(params))
		"social":
			add_stress(float(w.social.stress))
			add_money(float(w.social.money))
			_grant_xp(w.social.xp)
		"side_project":
			_side_project()
		"blog_post":
			add_stress(float(w.blog_post.stress))
			_grant_xp(w.blog_post.xp)
			add_clout(float(w.blog_post.clout))
			st.weekend.blog_done = true
		"job_search":
			_open_job_board("weekend")
			return
		"treat":
			var tid: String = params.get("treat", "")
			var treat := {}
			for t in available_treats():
				if t.id == tid or tid == "":
					treat = t
					break
			if treat.is_empty():
				return
			add_money(-float(treat.price))
			add_stress(float(treat.stress))
			used = int(treat.blocks)
			if int(treat.per_quarter) > 0:
				st.inventory.treats_used_quarter = int(st.inventory.treats_used_quarter) + 1
	st.weekend.block = int(st.weekend.block) + used


func _skill_key_for(task_type: String) -> String:
	match task_type:
		"bug": return "dbg"
		"design": return "arc"
		"debt": return "cod"
	return "cod"


# =====================================================================================
# Tasks, efficiency, bugs and debt (GDD 2.4, 2.5, 3.2)
# =====================================================================================
func open_tasks() -> Array:
	var out: Array = []
	for t in st.sprint.tasks:
		if not t.done:
			out.append(t)
	return out


func active_task() -> Dictionary:
	for t in st.sprint.tasks:
		if int(t.id) == int(st.sprint.active_task) and not t.done:
			return t
	var ot := open_tasks()
	if not ot.is_empty():
		st.sprint.active_task = int(ot[0].id)
		return ot[0]
	return {}


func set_active_task(id: int) -> void:
	for t in st.sprint.tasks:
		if int(t.id) == id and not t.done:
			st.sprint.active_task = id
	changed.emit()


func find_task_for(types: Array) -> Dictionary:
	var a := active_task()
	if not a.is_empty() and types.has(String(a.type)):
		return a
	for t in st.sprint.tasks:
		if not t.done and types.has(String(t.type)):
			return t
	return {}


func task_skill(t: Dictionary) -> float:
	match String(t.type):
		"bug": return skill("dbg")
		"debt": return (skill("cod") + skill("arc")) / 2.0
		"design": return skill("arc")
	return skill("cod")


func stress_factor() -> float:
	if stress() >= float(D.b("stress.band_high_at")):
		return float(D.b("stress.band_high_f"))
	if stress() >= float(D.b("stress.band_mid_at")):
		return float(D.b("stress.band_mid_f"))
	return 1.0


func energy_factor(e: float) -> float:
	if e >= float(D.b("efficiency.energy_hi")):
		return float(D.b("efficiency.energy_f_hi"))
	if e >= float(D.b("efficiency.energy_lo")):
		return float(D.b("efficiency.energy_f_mid"))
	return float(D.b("efficiency.energy_f_lo"))


## efficiency = (0.6 + 0.08 skill) x energyF x stressF x debtF x modifiers  (GDD 2.4)
func efficiency_for(t: Dictionary, e_before: float) -> float:
	var eff := float(D.b("efficiency.base")) + float(D.b("efficiency.per_skill")) * task_skill(t)
	eff *= energy_factor(e_before) * stress_factor() * (1.0 - debt() / float(D.b("efficiency.debt_div")))
	eff *= modifier_mult("efficiency") * float(t.get("eff_mult", 1.0))
	eff *= item_effect("efficiency_mult", 1.0, false, true)
	return eff


func _work(id: String, types: Array, eff_mult: float, pay_cost: bool) -> void:
	var conf: Dictionary = D.balance.actions[id]
	var t := find_task_for(types)
	var e_before := energy()
	if pay_cost:
		_apply_cost(conf)
	_grant_xp(conf.get("xp", {}))
	if t.is_empty():
		return
	var eff := efficiency_for(t, e_before) * eff_mult
	var fr: Dictionary = D.b("flaky_retry")
	if int(st.flaky_retry.left) > 0 and int(st.day) <= int(st.flaky_retry.until_day) and rng.randf() < float(fr.chance):
		st.flaky_retry.left = int(st.flaky_retry.left) - 1
		eff *= float(fr.factor)
		_toast("Flaky CI ate half your progress.")
	_progress_task(t, eff)


## Adds progress to a task; completes it and carries overflow into the next matching task.
func _progress_task(t: Dictionary, amount: float) -> void:
	if t.is_empty() or t.done:
		return
	t.progress = float(t.progress) + amount
	if float(t.progress) + 0.0001 >= float(t.points):
		var overflow := float(t.progress) - float(t.points)
		t.progress = float(t.points)
		_complete_task(t)
		if overflow > 0.001:
			var types: Array = ["feature", "chore"] if String(t.type) in ["feature", "chore"] else [String(t.type)]
			for nt in st.sprint.tasks:
				if not nt.done and types.has(String(nt.type)):
					_progress_task(nt, overflow)
					break


func _complete_task(t: Dictionary) -> void:
	t.done = true
	var pts := float(t.points) * float(t.get("delivery_mult", 1.0))
	var sp: Dictionary = st.sprint
	var qc: Dictionary = st.quarter_counters
	sp.delivered = float(sp.delivered) + pts
	qc.delivered_points = float(qc.delivered_points) + pts
	if String(t.type) == "feature":
		sp.feature_delivered = float(sp.feature_delivered) + pts
		qc.feature_points_delivered = float(qc.feature_points_delivered) + pts
		add_debt(float(D.b("debt.per_feature_point")) * float(t.points))
	sp.tasks_completed = int(sp.tasks_completed) + 1
	sp.points_completed_max = maxi(int(sp.points_completed_max), int(t.points))
	sp.last_task_completed_day = int(st.day)
	if t.get("rushed", false):
		add_debt(float(D.b("debt.per_rushed_task")))
	if String(t.type) == "debt":
		add_debt(-float(D.b("debt.debt_task_mult")) * float(t.points))
		qc.debt_tasks_done = int(qc.debt_tasks_done) + 1
	if t.get("staff_project", false):
		st.career.staff_project_done = true
		_toast("Staff Project shipped!")
	if t.get("on_complete") is Dictionary:
		events.apply_effects(t.on_complete, {})
	_toast("Done: %s" % t.title)
	if String(t.type) in ["feature", "chore"]:
		_bug_roll(t)
	if int(st.sprint.active_task) == int(t.id):
		var ot := open_tasks()
		st.sprint.active_task = int(ot[0].id) if not ot.is_empty() else -1


func bug_chance(t: Dictionary) -> float:
	var b: Dictionary = D.b("bugs")
	var p := float(b.base) - float(b.per_cod) * skill("cod") + float(b.per_debt) * debt()
	if stress() >= float(D.b("stress.band_high_at")):
		p += float(D.b("stress.band_high_bug"))
	if t.get("rushed", false):
		p += float(b.rushed)
	p += float(st.job.get("bug_chance_next", 0.0))
	return clampf(p, float(b.min), float(b.max))


func _bug_roll(t: Dictionary) -> void:
	var p := bug_chance(t)
	st.job.bug_chance_next = 0.0
	if rng.randf() >= p:
		return
	var b: Dictionary = D.b("bugs")
	if rng.randf() < float(b.caught_share):
		var card := make_task("bug", rng.randi_range(int(b.caught_points_min), int(b.caught_points_max)))
		card.caught = true
		var caught: Array = st.sprint.backlog.filter(func(c): return c.get("caught", false))
		if caught.size() >= int(b.caught_max):
			st.sprint.backlog.erase(caught[0])
			_toast("Theo fixed it.")
		st.sprint.backlog.append(card)
		_toast("QA caught a bug. It's in the backlog.")
	else:
		st.quarter_counters.escaped_bugs = float(st.quarter_counters.escaped_bugs) + 1.0
		st.sprint.escapes = int(st.sprint.escapes) + 1
		var hf := make_task("bug", int(b.hotfix_points))
		hf.hotfix = true
		hf.title = "Hotfix: " + String(t.title).left(21)
		add_committed_task(hf)
		_toast("A bug escaped to production! Hotfix added.")


func make_task(type: String, points: int, title := "") -> Dictionary:
	if title == "":
		var pool: Array = D.tasks.get(type, ["Task"])
		title = String(pool[rng.randi_range(0, pool.size() - 1)])
	return {"id": next_id(), "title": title, "type": type, "points": points, "progress": 0.0, "rushed": false,
		"hotfix": false, "delivery_mult": 1.0, "eff_mult": 1.0, "done": false}


func add_committed_task(t: Dictionary) -> void:
	if not employed():
		return
	st.sprint.tasks.append(t)
	st.sprint.committed = float(st.sprint.committed) + float(t.points)


func pull_card(id: int) -> bool:
	for c in st.sprint.backlog:
		if int(c.id) == id:
			st.sprint.backlog.erase(c)
			add_committed_task(c)
			changed.emit()
			return true
	return false


func hotfix_open() -> bool:
	for t in open_tasks():
		if t.get("hotfix", false):
			return true
	return false


# =====================================================================================
# Sprints (GDD 3.2)
# =====================================================================================
func expected_points() -> float:
	return float(D.level_info(level()).expected) * float(employer().get("expected_mult", 1.0))


func ramp_factor() -> float:
	return float(D.b("ramp.factor")) if int(st.job.sprints_at_employer) <= int(D.b("ramp.sprints")) else 1.0


func capacity() -> float:
	return expected_points() * ramp_factor()


func _sprint_start() -> void:
	st.job.sprints_at_employer = int(st.job.sprints_at_employer) + 1
	st.job.ramp_q.append(ramp_factor())
	var old: Dictionary = st.sprint
	var carry: Array = []
	for t in old.get("tasks", []):
		if not t.done:
			carry.append(t)
	var extra: Array = old.get("backlog", []).filter(func(c): return c.get("caught", false) or c.get("keep", false))
	st.sprint = _empty_sprint()
	st.sprint.active = true
	st.sprint.capacity = capacity()
	st.sprint.tasks = carry
	st.sprint.pip_sprint = bool(st.job.pip.active)
	if st.sprint.pip_sprint:
		st.sprint.pip_escapes_start = st.quarter_counters.escaped_bugs
	var cards := _planning_cards()
	cards.append_array(extra)
	push_modal({"type": "planning", "cards": cards, "carry_points": _sum_points(carry), "capacity": st.sprint.capacity})
	if has_flag("mentor"):
		_add_mentor_meeting()


func _sum_points(arr: Array) -> float:
	var s := 0.0
	for t in arr:
		s += float(t.points)
	return s


func _planning_cards() -> Array:
	var p: Dictionary = D.b("planning")
	var share: Dictionary = p.share.duplicate()
	if debt() >= float(p.debt_high_at):
		share.feature = float(share.feature) - (float(p.debt_share_high) - float(share.debt))
		share.debt = float(p.debt_share_high)
	if level() < int(p.design_level):
		share.feature = float(share.feature) + float(share.design)
		share.design = 0.0
	var sizes: Array = D.level_info(level()).card_sizes
	var cards: Array = []
	for i in int(p.cards):
		var r := rng.randf()
		var type := "feature"
		var acc := 0.0
		for k in ["feature", "bug", "debt", "design", "chore"]:
			acc += float(share[k])
			if r < acc:
				type = k
				break
		var pts := int(sizes[rng.randi_range(0, sizes.size() - 1)])
		cards.append(make_task(type, pts))
	if not st.career.first_sprint_done:
		st.career.first_sprint_done = true
		var has_bug := false
		for c in cards:
			if c.type == "bug":
				has_bug = true
		if not has_bug:
			cards[cards.size() - 1] = make_task("bug", int(sizes[0]))
	# Staff Project (GDD 3.5).
	var sp: Dictionary = D.b("promotion.staff_project")
	if level() == int(sp.level) and skill("arc") >= int(sp.arc_min) and not st.career.staff_project_done:
		var already := false
		for t in st.sprint.tasks:
			if t.get("staff_project", false):
				already = true
		if not already:
			var t := make_task(String(sp.type), int(sp.points), String(sp.title))
			t.delivery_mult = float(sp.delivery_mult)
			t.staff_project = true
			cards.push_front(t)
	return cards


func _resolve_planning(commit: Array) -> bool:
	var m := current_modal()
	var chosen: Array = []
	var total := float(m.carry_points)
	for c in m.cards:
		if commit.has(int(c.id)):
			chosen.append(c)
			total += float(c.points)
	if not planning_valid(m, chosen.size(), total):
		return false
	st.sprint.tasks.append_array(chosen)
	st.sprint.committed = total
	st.sprint.backlog = m.cards.filter(func(c): return not commit.has(int(c.id)))
	st.sprint.active_task = int(st.sprint.tasks[0].id) if not st.sprint.tasks.is_empty() else -1
	return true


## Commit must be 50-150% of capacity (GDD 3.2). Carry-over can't be uncommitted, so if it
## alone exceeds 150% you may start with no new cards; if all cards can't reach 50%, take all.
func planning_valid(m: Dictionary, chosen_count: int, total: float) -> bool:
	var cap := float(m.capacity)
	if total > cap * float(D.b("planning.commit_max")) + 0.001 and chosen_count > 0:
		return false
	if total < cap * float(D.b("planning.commit_min")) - 0.001 and chosen_count < m.cards.size():
		return false
	return true


func _sprint_review() -> void:
	var sp: Dictionary = st.sprint
	var sr: Dictionary = D.b("sprint_review")
	var committed := maxf(float(sp.committed), 0.01)
	var ratio := float(sp.delivered) / committed
	var rep_delta := 0.0
	if ratio >= float(sr.good_ratio):
		rep_delta = float(sr.rep_good)
		if float(sp.committed) > float(sp.capacity) + 0.001:
			rep_delta += float(sr.rep_overcommit_bonus)
	elif ratio < float(sr.ok_ratio):
		rep_delta = float(sr.rep_bad)
	add_rep(rep_delta)
	var pay := take_home_per_sprint()
	add_money(pay)
	st.quarter_counters.committed_points = float(st.quarter_counters.committed_points) + float(sp.committed)
	st.job.sprints_this_quarter_here = int(st.job.sprints_this_quarter_here) + 1
	st.job.level_sprints_q = int(st.job.level_sprints_q) + 1
	var mentor_note := ""
	if has_flag("mentor"):
		var low := lowest_skill()
		var mxp := float(D.b("mentor.sprint_review_xp"))
		add_xp(low, mxp)
		mentor_note = "Odessa's mentoring: +%d %s XP" % [int(mxp), D.s("skills_short." + low)]
	push_modal({"type": "sprint_review", "delivered": float(sp.delivered), "committed": float(sp.committed),
		"capacity": float(sp.capacity), "ratio": ratio, "rep": rep_delta, "pay": pay, "note": mentor_note})
	if sp.pip_sprint:
		_pip_review()
	sp.active = false


## Weekly living costs (GDD 2.3 lifestyle creep), from balance.expenses.
func weekly_expenses() -> float:
	var salary := float(st.job.get("salary", st.career.get("last_salary", 80000)))
	return float(D.b("expenses.base")) + float(D.b("expenses.salary_pct")) * salary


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


func take_home_per_sprint() -> float:
	return float(st.job.salary) / float(D.b("pay.periods_per_year")) * float(D.b("pay.take_home"))


# =====================================================================================
# Quarter end, performance review, promotions (GDD 3.4, 3.5, pipeline step 7)
# =====================================================================================
func _quarter_end() -> void:
	var promoted := false
	var pip_started := false
	if employed():
		# 7.1 quarters_at_level
		if int(st.job.level_sprints_q) >= 2:
			st.job.quarters_at_level = int(st.job.quarters_at_level) + 1
		# Stretch tasks left unfinished.
		for t in st.sprint.tasks:
			if not t.done and t.get("on_quarter_end_unfinished") is Dictionary:
				events.apply_effects(t.on_quarter_end_unfinished, {})
				t.erase("on_quarter_end_unfinished")
		# 7.2 Performance Review or Check-in.
		if int(st.job.sprints_this_quarter_here) >= int(D.b("jobs.check_in_min_sprints")):
			var r := perf_review_breakdown()
			_apply_rating(r)
			st.career.reviews_held = int(st.career.reviews_held) + 1
			# 7.3 PIP check (Rep after the rating change).
			var hist: Array = st.job.rating_history
			var two_ni: bool = hist.size() >= 2 and hist[-1] == "ni" and hist[-2] == "ni"
			if r.rating == "ni" and (rep() < float(D.b("pip.rep_below")) or two_ni) and not st.job.pip.active:
				st.job.pip = {"active": true, "goals": ["Deliver 100% of capacity", "50% of points are features", "At most 1 escaped bug"]}
				pip_started = true
				push_modal({"type": "info", "title": "Performance Plan", "portrait": "marisol",
					"text": "Marisol: 'Next sprint is a PIP. Hit these goals and we're good.' Goals are in the banner."})
			# 7.4 Promotion check.
			if not pip_started:
				promoted = _promotion_check()
		else:
			push_modal({"type": "info", "title": "Check-in", "portrait": "marisol",
				"text": "Marisol: 'You're still new here, so this quarter is a check-in. No rating yet.'"})
		# 7.5 Layoff roll.
		if not promoted and rng.randf() < float(employer().get("layoff_chance", 0.0)):
			events.try_scheduled("EV_TEAM_LAYOFF")
	# 7.6 Quarterly counters reset.
	st.quarter_counters = _empty_quarter_counters()
	st.inventory.treats_used_quarter = 0
	clear_flag("ignored_warning")
	if not st.job.is_empty():
		st.job.level_sprints_q = 0
		st.job.sprints_this_quarter_here = 0
		st.job.ramp_q = []
	var qa := quarter_abs() + 1
	if int(st.career.get("job_hopper_until", -1)) >= 0 and qa >= int(st.career.job_hopper_until):
		st.career.job_hopper_until = -1
	if int(st.career.get("laid_off_until", -1)) >= 0 and qa >= int(st.career.laid_off_until):
		st.career.laid_off_until = -1
	_autosave()


func perf_review_breakdown() -> Dictionary:
	var qc: Dictionary = st.quarter_counters
	var p: Dictionary = D.b("perf")
	var ramp_avg := 1.0
	if not st.job.ramp_q.is_empty():
		ramp_avg = 0.0
		for r in st.job.ramp_q:
			ramp_avg += float(r)
		ramp_avg /= st.job.ramp_q.size()
	var exp := expected_points() * 3.0 * ramp_avg
	var dlv := minf(float(p.delivery_cap), 100.0 * float(qc.delivered_points) / maxf(exp, 0.01))
	var q := clampf(float(p.quality.base) - float(p.quality.per_escape) * float(qc.escaped_bugs)
		- float(p.quality.per_incident) * int(qc.incidents_caused) + float(p.quality.per_debt_task) * int(qc.debt_tasks_done), 0, 100)
	# OIN-25: Quality only counts for the work that shipped (Quality x clamp(Delivery / 100)).
	var q_scale := clampf(dlv / 100.0, 0.0, 1.0) if p.get("quality_delivery_scale", false) else 1.0
	var q_raw := q
	q *= q_scale
	var c := clampf(float(p.collab.per_review) * int(qc.reviews) + float(p.collab.per_help) * int(qc.helps)
		+ float(p.collab.per_collab) * int(qc.collab_event_points), 0, 100)
	var g := clampf(float(p.growth.per_learn) * int(qc.learn_blocks) + float(p.growth.per_levelup) * int(qc.skill_levelups), 0, 100)
	var w: Dictionary = D.level_info(level()).weights
	var rep_term := (rep() - float(D.b("rep.perf_center"))) / float(D.b("rep.perf_div"))
	var burn := int(qc.burnouts)
	var raw := float(w.d) * dlv + float(w.q) * q + float(w.c) * c + float(w.g) * g + rep_term + float(qc.perf_bonus) \
		- float(p.burnout_penalty) * burn - (float(p.ignored_warning_penalty) if has_flag("ignored_warning") and burn > 0 else 0.0)
	var score := int(floor(clampf(raw, 0, 100) + 0.5))
	var rating := "ni"
	var gate_failed := ""
	for r in p.ratings:
		if score < int(r.min):
			continue
		# OIN-25: a rating's gate must also pass, else the player keeps the rating below it.
		if not _rating_gate_ok(r.get("gate", {}), dlv, c, g):
			gate_failed = String(r.id)
			continue
		rating = String(r.id)
	if qc.extended_leave and RATING_ORDER.find(rating) > RATING_ORDER.find("meets"):
		rating = "meets"
	return {"delivery": dlv, "quality": q, "collab": c, "growth": g, "rep_term": rep_term, "perf_bonus": float(qc.perf_bonus),
		"burnouts": burn, "score": score, "rating": rating, "weights": w,
		"quality_raw": q_raw, "quality_scale": q_scale, "gate_failed": gate_failed}


## OIN-25: a rating gate {delivery, collab_or_growth}. An empty gate always passes.
static func _rating_gate_ok(gate: Dictionary, dlv: float, c: float, g: float) -> bool:
	if gate.has("delivery") and dlv < float(gate.delivery):
		return false
	if gate.has("collab_or_growth") and maxf(c, g) < float(gate.collab_or_growth):
		return false
	return true


func rating_info(id: String) -> Dictionary:
	for r in D.b("perf.ratings"):
		if r.id == id:
			return r
	return {}


func _apply_rating(r: Dictionary) -> void:
	var info := rating_info(r.rating)
	var salary := float(st.job.salary)
	var bonus := float(info.bonus) * salary / 4.0 * float(D.b("pay.take_home"))
	add_money(bonus)
	st.job.salary = salary * (1.0 + float(info.raise))
	add_rep(float(info.rep))
	add_clout(float(info.clout))
	st.job.rating_history.append(r.rating)
	push_modal({"type": "perf_review", "breakdown": r, "rating_name": info.name, "raise": float(info.raise), "bonus": bonus,
		"rep": float(info.rep), "checklist": promotion_checklist(), "committee": promotion_committee_row(), "level": level()})


## Promotion requirements as a checklist [{label, met}] (GDD 3.4 review screen, 3.5).
func promotion_checklist() -> Array:
	var out: Array = []
	if st.job.is_empty() or level() >= int(D.b("max_level")):
		return out
	var req: Dictionary = D.b("promotion.requirements").get(str(level()), {})
	var need_q := int(D.level_info(level()).min_quarters) + int(employer().get("promo_quarters_mod", 0))
	need_q = maxi(need_q, 1)
	out.append({"key": "quarters", "label": "Quarters at level: %d - you: %d" % [need_q, int(st.job.quarters_at_level)],
		"met": int(st.job.quarters_at_level) >= need_q})
	for s in req.get("skills", {}):
		var need := int(req.skills[s])
		out.append({"key": "skill", "label": "%s %d - you: %d" % [D.s("skills." + s), need, skill(s)], "met": skill(s) >= need})
	if req.has("ratings"):
		var rr: Dictionary = req.ratings
		var hist: Array = st.job.rating_history
		var last: Array = hist.slice(maxi(0, hist.size() - int(rr.of_last)))
		var good := 0
		for x in last:
			if RATING_ORDER.find(x) >= RATING_ORDER.find(rr.min):
				good += 1
		var rname: String = rating_info(rr.min).name
		var lbl := ("Last rating %s or better" % rname) if int(rr.of_last) == 1 else ("%d of last %d at %s+" % [int(rr.need), int(rr.of_last), rname])
		out.append({"key": "ratings", "label": lbl, "met": good >= int(rr.need)})
	if req.has("rep"):
		out.append({"key": "rep", "label": "Reputation %d - you: %d" % [int(req.rep), int(rep())], "met": rep() >= float(req.rep)})
	if req.has("oncall_weeks"):
		out.append({"key": "oncall", "label": "On-call week completed", "met": int(st.career.oncall_weeks) >= int(req.oncall_weeks)})
	if req.get("staff_project", false):
		out.append({"key": "staff", "label": "Ship the Staff Project", "met": bool(st.career.staff_project_done)})
	return out


func _promotion_check() -> bool:
	var cl := promotion_checklist()
	if cl.is_empty():
		return false
	var all_met := true
	var all_but_quarters := true
	for c in cl:
		if not c.met:
			all_met = false
			if c.key != "quarters":
				all_but_quarters = false
	if all_met:
		var chance := promotion_committee_chance()
		if chance >= 1.0 or rng.randf() < chance:
			_promote()
			return true
		push_modal({"type": "info", "title": D.s("promo.committee_title"), "portrait": "marisol",
			"text": "Marisol: '%s'\n%s" % [D.s("promo.committee_miss"), D.s("promo.committee_next") % int(round(promotion_committee_chance(1) * 100))]})
		return false
	if all_but_quarters:
		push_modal({"type": "info", "title": "Almost there", "portrait": "marisol", "text": "Marisol: 'You're close - one more quarter.'"})
	return false


## OIN-27 1c: the promotion committee's odds once every requirement is met.
## extra_q previews a later quarter. Returns 1.0 (guaranteed) if promotion.chance is absent.
func promotion_committee_chance(extra_q := 0) -> float:
	var ch = D.balance.get("promotion", {}).get("chance")
	if not ch is Dictionary or st.job.is_empty():
		return 1.0
	var need_q := maxi(int(D.level_info(level()).min_quarters) + int(employer().get("promo_quarters_mod", 0)), 1)
	var hist: Array = st.job.rating_history
	var outstanding := 0
	for x in hist.slice(maxi(0, hist.size() - 3)):
		if x == "outstanding":
			outstanding += 1
	var extra := maxi(0, int(st.job.quarters_at_level) + extra_q - need_q)
	var c := float(ch.base.get(str(level()), 1.0)) + float(ch.per_outstanding) * outstanding + float(ch.per_extra_quarter) * extra
	return clampf(c, 0.0, 1.0)


## The committee row for the review checklist: the chance once every other row is met, else -1.
func promotion_committee_row() -> float:
	var cl := promotion_checklist()
	if cl.is_empty():
		return -1.0
	for c in cl:
		if not c.met:
			return -1.0
	return promotion_committee_chance()


func _promote() -> void:
	var new_level := level() + 1
	var base := float(D.level_info(new_level).base_salary)
	st.job.salary = maxf(float(st.job.salary) * float(D.b("promotion.salary_mult")), base)
	st.job.level = new_level
	st.career.last_level = new_level
	st.job.quarters_at_level = 0
	st.job.level_sprints_q = 0
	add_rep(float(D.b("promotion.rep_bonus")))
	if new_level >= 3:
		clear_flag("mentor")
	var title: String = D.level_info(new_level).title
	var final := new_level >= int(D.b("max_level"))
	push_modal({"type": "promotion", "level": new_level, "title": title, "salary": float(st.job.salary), "final": final})


# =====================================================================================
# On-call (GDD 3.6)
# =====================================================================================
func oncall_incident_chance() -> float:
	var o: Dictionary = D.b("oncall")
	var p := float(o.base) + float(o.per_debt) * debt() + minf(float(o.escape_cap), float(o.per_escape) * float(st.quarter_counters.escaped_bugs))
	if has_flag("heisenbug_open"):
		p += float(o.heisenbug)
	return clampf(p, float(o.min), float(o.max))


func _oncall_roll() -> void:
	var p := oncall_incident_chance()
	_log("on-call roll p=%.2f" % p)
	if rng.randf() >= p:
		return
	st.job.oncall_incidents_week = int(st.job.oncall_incidents_week) + 1
	clear_flag("heisenbug_open")
	var o: Dictionary = D.b("oncall")
	var page_p := clampf(float(o.page_base) + debt() / float(o.page_debt_div), float(o.page_base), float(o.page_max))
	events.push_event("EV_ONCALL_PAGE_3AM" if rng.randf() < page_p else "EV_ONCALL_MINOR", true)


# =====================================================================================
# Failure states (GDD 3.9)
# =====================================================================================
func _start_burnout() -> void:
	# Already recovering from a burnout: nothing more to do. Pending PTO, conference or sick
	# days are replaced by the burnout, so the player never comes back at S = 100.
	if int(st.employment.skip_days_left) > 0 and st.employment.skip_kind in ["burnout", "extended"]:
		return
	var qc: Dictionary = st.quarter_counters
	qc.burnouts = int(qc.burnouts) + 1
	var extended := int(qc.burnouts) >= 2
	var days := int(D.b("burnout.extended_days" if extended else "burnout.days"))
	if extended:
		qc.extended_leave = true
	st.employment.skip_days_left = days
	st.employment.skip_total = days
	st.employment.skip_kind = "extended" if extended else "burnout"
	var streak := int(st.day_state.overtime_streak) + (1 if st.day_state.overtime_tonight else 0)
	var tip: String = (D.s("tips.overtime") % streak) if streak >= 2 else D.s("tips.generic")
	st.employment.tip = tip
	st.day_state.skip_rest = true
	st.day_state.block_used = true
	if employed() and st.sprint.active:
		var cut := expected_points() * days / 10.0
		st.sprint.committed = maxf(float(st.sprint.committed) - cut, 0.0)
	push_modal({"type": "info", "title": "Extended Leave" if extended else "Burnout", "portrait": "player",
		"text": ("You hit the wall again. %d days of leave." % days) if extended else "You hit the wall. Time to recover at home for a few days.",
		"tip": tip}, true)
	_log("burnout (%s)" % st.employment.skip_kind)


func skip_days(n: int, start_today: bool, kind: String) -> void:
	if start_today:
		st.day_state.skip_rest = true
		st.day_state.block_used = true
		n -= 1
	if n > 0:
		st.employment.skip_days_left = int(st.employment.skip_days_left) + n
		st.employment.skip_total = int(st.employment.skip_days_left)
		st.employment.skip_kind = kind


func _pip_review() -> void:
	var sp: Dictionary = st.sprint
	var p: Dictionary = D.b("pip")
	var escapes := float(st.quarter_counters.escaped_bugs) - float(sp.get("pip_escapes_start", 0))
	var pass_deliver := float(sp.delivered) >= float(sp.capacity) * float(p.deliver_ratio) - 0.001
	var pass_feature := float(sp.feature_delivered) >= float(sp.delivered) * float(p.feature_share) - 0.001
	var pass_bugs := escapes <= float(p.max_escapes)
	st.job.pip = {"active": false, "goals": []}
	if pass_deliver and pass_feature and pass_bugs:
		add_rep(float(p.pass_rep))
		push_modal({"type": "info", "title": "PIP passed", "portrait": "marisol", "text": "Marisol: 'Great sprint. The plan is closed. Rep +5.'"})
	else:
		_let_go()


func _let_go() -> void:
	var weeks := float(D.b("severance.let_go_weeks"))
	var sev := float(st.job.salary) / 52.0 * float(D.b("pay.take_home")) * weeks
	add_money(sev)
	push_modal({"type": "info", "title": "Let Go", "portrait": "marisol", "sad": true,
		"text": "Marisol: 'I'm sorry. We have to let you go.' Severance: %s." % D.money(sev)})
	_become_unemployed()


func layoff() -> void:
	var weeks := float(D.b("severance.layoff_weeks"))
	var sev := float(st.job.salary) / 52.0 * float(D.b("pay.take_home")) * weeks
	add_money(sev)
	st.career.laid_off_until = quarter_abs() + int(D.b("jobs.laid_off_quarters"))
	push_modal({"type": "info", "title": "Laid Off", "portrait": "marisol", "sad": true,
		"text": "Your role was cut. Severance: %s. Interviewers will be kind about it." % D.money(sev)})
	_become_unemployed()


func _become_unemployed() -> void:
	st.career.last_level = level()
	st.career.last_salary = float(st.job.salary)
	st.employment.status = "unemployed"
	st.employment.unemployed_weeks = 0
	st.job.pip = {"active": false, "goals": []}
	st.job.oncall_this_week = false
	st.job.meeting_slots = []
	st.sprint = _empty_sprint()
	st.day_state.skip_rest = true
	st.day_state.block_used = true
	_refresh_postings()


func _fresh_start() -> void:
	for m in st.modals:
		if m.type == "fresh_start":
			return
	push_modal({"type": "fresh_start", "level": maxi(1, int(st.career.last_level) - 1), "clout": clout()})


func _begin_new_game_plus() -> void:
	var keep := float(D.b("fresh_start.xp_keep"))
	var totals := {}
	for s in SKILLS:
		totals[s] = total_xp(s) * keep
	var lvl := maxi(1, int(st.career.last_level) - 1)
	var player: Dictionary = st.player
	var cl := clout()
	var ng := int(st.career.ng_plus_count) + 1
	_init_state(player.name, player.avatar, rng.randi())
	for s in SKILLS:
		st.skills[s] = {"lvl": 1, "xp": 0}
		var left := float(totals[s])
		while int(st.skills[s].lvl) < int(D.b("xp.max_level")) and left >= xp_to_next(int(st.skills[s].lvl)):
			left -= xp_to_next(int(st.skills[s].lvl))
			st.skills[s].lvl = int(st.skills[s].lvl) + 1
		st.skills[s].xp = left
	st.stats.clout = cl
	st.stats.money = float(D.b("fresh_start.money"))
	st.career.ng_plus_count = ng
	_start_job("harborline", lvl, -1.0, true)
	st.job.rep = float(D.b("fresh_start.rep"))
	st.career.last_level = lvl
	push_modal({"type": "info", "title": "New Game+", "portrait": "marisol",
		"text": "A fresh start at Harborline as %s. Your skills and Clout came with you." % D.level_info(lvl).title})


# =====================================================================================
# Jobs (GDD 3.7)
# =====================================================================================
func _start_job(employer_id: String, lvl: int, salary: float, first: bool) -> void:
	var emp: Dictionary = D.employers[employer_id]
	if salary < 0:
		salary = float(D.level_info(lvl).base_salary) * float(emp.salary_mult)
	var keep_q := 0
	var keep_sprints := 0
	if not st.job.is_empty() and level() == lvl:
		keep_q = int(st.job.get("quarters_at_level", 0))
		keep_sprints = int(st.job.get("level_sprints_q", 0))  # GDD 3.5 [2]: sprints at this level count at any employer
	var n := int(emp.oncall_every)
	st.job = {
		"employer_id": employer_id, "tier": emp.tier, "level": lvl, "salary": salary, "rep": 30.0,
		"debt": float(emp.start_debt), "quarters_at_level": keep_q, "rating_history": [], "days_at_employer": 0,
		"weeks_at_employer": 0, "sprints_at_employer": 0, "oncall_offset": rng.randi_range(2, n + 1),
		"oncall_this_week": false, "oncall_incidents_week": 0, "meeting_slots": [], "sprints_this_quarter_here": 0,
		"level_sprints_q": keep_sprints, "ramp_q": [], "joined_quarter": quarter_abs() if not st.is_empty() else 0,
		"joined_day": int(st.get("day", 0)), "pip": {"active": false, "goals": []}, "bug_chance_next": 0.0,
		"extra_oncall_week": -1,
	}
	st.employment.status = "employed"
	st.career.last_level = lvl
	if not first:
		st.job.rep = float(D.b("jobs.new_rep_base")) + clout() / float(D.b("jobs.new_rep_clout_div"))


func interview_chance(posting: Dictionary) -> float:
	var base := interview_base(posting)
	var thr := interview_threshold(posting)
	var noise := int(D.b("jobs.noise"))
	var hits := 0
	for n in range(-noise, noise + 1):
		if base + n >= thr:
			hits += 1
	return float(hits) / float(2 * noise + 1)


func interview_base(posting: Dictionary) -> float:
	var j: Dictionary = D.b("jobs")
	var avg := 0.0
	for s in posting.skills:
		avg += skill(s)
	avg /= maxf(posting.skills.size(), 1)
	var score := float(j.interview_base) + float(j.per_skill) * avg + float(j.per_clout) * clout()
	if has_flag("resume_ready"):
		score += float(j.resume_ready)
	if int(st.career.get("laid_off_until", -1)) > quarter_abs():
		score += float(j.laid_off)
	if _hopper_penalty_applies():
		score += float(j.job_hopper)
	return score + float(posting.get("threshold_mod", 0))


## OIN-27 2a: the job-hopper interview penalty applies only while employed (by default).
func _hopper_penalty_applies() -> bool:
	if int(st.career.get("job_hopper_until", -1)) <= quarter_abs():
		return false
	return employed() or bool(D.b("jobs").get("job_hopper_applies_unemployed", true))


## OIN-27 2c: the posting's active interview modifiers, for the Job Board card.
func posting_modifiers(posting: Dictionary) -> Array:
	var j: Dictionary = D.b("jobs")
	var out: Array = []
	if has_flag("resume_ready"):
		out.append(D.s("jobs.mod_resume") % int(j.resume_ready))
	if int(st.career.get("laid_off_until", -1)) > quarter_abs():
		out.append(D.s("jobs.mod_laid_off") % int(j.laid_off))
	if _hopper_penalty_applies():
		out.append(D.s("jobs.mod_hopper") % int(j.job_hopper))
	var tm := int(round(float(posting.get("threshold_mod", 0))))
	if tm != 0:
		out.append(D.s("jobs.mod_recruiter" if posting.get("recruiter", false) else "jobs.mod_lower") % tm)
	return out


func interview_threshold(posting: Dictionary) -> float:
	var emp: Dictionary = D.employers[posting.employer_id]
	return float(emp.interview_threshold) + float(D.b("jobs.per_level")) * (int(posting.level) - 1)


func _make_posting(employer_id: String, lvl: int, threshold_mod := 0.0, recruiter := false) -> Dictionary:
	var emp: Dictionary = D.employers[employer_id]
	var base := float(D.level_info(lvl).base_salary) * float(emp.salary_mult)
	return {"id": next_id(), "employer_id": employer_id, "tier": emp.tier, "level": lvl, "skills": emp.posting_skills,
		"threshold_mod": threshold_mod, "applied": false, "recruiter": recruiter,
		"salary_lo": base, "salary_hi": base * (1.0 + float(D.b("jobs.offer_spread")))}


func _refresh_postings() -> void:
	var postings: Array = []
	var ids := ["pebblebyte", "harborline", "omnistack"]
	if employed():
		var cur: String = st.job.employer_id
		var lvl := level()
		var lplus := lplus1_eligible()
		var slots := 0
		if lplus and lvl < int(D.b("max_level")):
			slots = 2 if clout() >= float(D.b("jobs.lplus1_clout")) else 1
		# OIN-27 3: one posting per other tier; the current employer never appears.
		var others: Array = ids.filter(func(id): return id != cur)
		var up: Array = []
		while up.size() < mini(slots, others.size()):
			var id: String = others[rng.randi_range(0, others.size() - 1)]
			if not up.has(id):
				up.append(id)
		for id in others:
			postings.append(_make_posting(id, lvl + (1 if up.has(id) else 0)))
	else:
		var lvl := int(st.career.last_level)
		for id in ids:
			postings.append(_make_posting(id, lvl))
		if int(st.employment.unemployed_weeks) >= int(D.b("jobs.unemployed_lower_after_weeks")):
			# OIN-25: the lower posting is at a fixed employer when one is set, else a random tier.
			var lid := String(D.b("jobs").get("unemployed_lower_employer", ""))
			if lid == "" or not D.employers.has(lid):
				if lid != "":
					push_warning("jobs.unemployed_lower_employer: unknown employer '%s'" % lid)
				lid = ids[rng.randi_range(0, 2)]
			var low := _make_posting(lid, maxi(1, lvl - 1), -float(D.b("jobs.unemployed_lower_threshold")))
			# OIN-27 2b: the lower posting's pass chance is never below the floor.
			var floor_c := float(D.b("jobs").get("lower_posting_min_chance", 0.0))
			var guard := 0
			while interview_chance(low) < floor_c and guard < 200:
				low.threshold_mod = float(low.threshold_mod) + 1.0
				guard += 1
			postings.append(low)
	st.job_market.postings = postings


## L+1 postings: every promotion requirement met except quarters, and quarters >= min - 1.
func lplus1_eligible() -> bool:
	if int(st.career.get("job_hopper_until", -1)) > quarter_abs():
		return false
	var cl := promotion_checklist()
	if cl.is_empty():
		return false
	var need_q := maxi(int(D.level_info(level()).min_quarters) + int(employer().get("promo_quarters_mod", 0)), 1)
	for c in cl:
		if c.key == "quarters":
			if int(st.job.quarters_at_level) < need_q - 1:
				return false
		elif not c.met:
			return false
	return true


func add_recruiter_posting(threshold_mod: float) -> void:
	var ids := ["pebblebyte", "harborline", "omnistack"]
	var id: String = ids[rng.randi_range(0, 2)]
	if employed() and id == st.job.employer_id:
		id = ids[(ids.find(id) + 1) % 3]
	st.job_market.postings.append(_make_posting(id, level(), threshold_mod, true))


func _open_job_board(context: String) -> void:
	st.day_state.job_board_pending = true
	push_modal({"type": "job_board", "context": context})


func _resolve_job_board(m: Dictionary, answer: Dictionary) -> bool:
	st.modals.pop_front()
	st.day_state.job_board_pending = false
	var pid := int(answer.get("apply", -1))
	var posting := {}
	for p in st.job_market.postings:
		if int(p.id) == pid and not p.applied:
			posting = p
	var applied := not posting.is_empty()
	if applied:
		posting.applied = true
		var within := int(D.b("jobs.interview_within_days"))
		var d := int(st.day) + rng.randi_range(1, within)
		var b := rng.randi_range(0, 2)
		st.job_market.interviews.append({"key": "%d:%d" % [d, b], "posting": posting})
		_toast("Interview booked. It shows as a 'Dentist appointment'.")
	match String(m.get("context", "")):
		"day":
			if applied:
				st.day_state.block_used = true
		"evening":
			if applied:
				_finish_evening(float(D.b("evening.job_search.decay")))
		"weekend":
			if applied:
				st.weekend.block = int(st.weekend.block) + 1
	return true


func _interview_block() -> void:
	var key := "%d:%d" % [int(st.day), int(st.block)]
	for iv in st.job_market.interviews.duplicate():
		if iv.key != key:
			continue
		st.job_market.interviews.erase(iv)
		var p: Dictionary = iv.posting
		var noise := int(D.b("jobs.noise"))
		var score := interview_base(p) + rng.randi_range(-noise, noise)
		var passed := score >= interview_threshold(p)
		var emp_name: String = D.employers[p.employer_id].name
		push_modal({"type": "interview_result", "passed": passed, "employer": emp_name, "level": int(p.level)})
		if passed:
			var emp: Dictionary = D.employers[p.employer_id]
			var salary := float(D.level_info(int(p.level)).base_salary) * float(emp.salary_mult) * (1.0 + rng.randf_range(0, float(D.b("jobs.offer_spread"))))
			st.job_market.offer = {"employer_id": p.employer_id, "level": int(p.level), "salary": salary,
				"expires_day": int(st.day) + int(D.b("jobs.offer_days"))}
			push_modal({"type": "offer"})


## GDD 3.7: no counter-offer from this employer in the last 4 quarters (Q-4 is allowed again, OIN-27 4).
func can_counter_offer() -> bool:
	return employed() and rep() >= float(D.b("jobs.counter_rep_min")) and not has_flag("flight_risk") \
		and int(st.job.get("counter_offer_quarter", -99)) <= quarter_abs() - int(D.b("jobs.counter_quarters"))


func _resolve_offer(decision: String) -> void:
	var offer = st.job_market.offer
	if offer == null:
		return
	match decision:
		"accept":
			if can_counter_offer() and rng.randf() < float(D.b("jobs.counter_chance")):
				st.job.counter_offer_quarter = quarter_abs()
				events.push_event("EV_JOB_COUNTER_OFFER", true)
			else:
				accept_switch()
		"decline":
			st.job_market.offer = null


func accept_switch() -> void:
	var offer = st.job_market.offer
	if offer == null:
		return
	st.job_market.offer = null
	var start := int(st.day) + 1
	while start % 10 != 0:
		start += 1
	if employed() and sprint_day() >= 9:
		start += 10
	st.job_market.pending_switch = {"offer": offer, "start_day": start}
	var emp_name: String = D.employers[offer.employer_id].name
	push_modal({"type": "info", "title": "Offer accepted", "portrait": "recruiter",
		"text": "You start at %s on day 1 of the next sprint." % emp_name})


func cancel_offer_counter() -> void:
	st.job_market.offer = null
	set_flag("flight_risk")


func _do_switch(offer: Dictionary) -> void:
	var was_employed := employed()
	if was_employed and quarter_abs() - int(st.job.joined_quarter) < int(D.b("jobs.job_hopper_if_left_within_quarters")):
		st.career.job_hopper_until = quarter_abs() + int(D.b("jobs.job_hopper_quarters"))
	var old_level := level()
	var keep_q := int(st.job.get("quarters_at_level", 0))
	_start_job(String(offer.employer_id), int(offer.level), float(offer.salary), false)
	st.job.quarters_at_level = keep_q if int(offer.level) == old_level else 0
	st.career.last_level = int(offer.level)
	clear_flag("flight_risk")
	st.quarter_counters = _empty_quarter_counters()
	st.sprint = _empty_sprint()
	st.employment.unemployed_weeks = 0
	st.employment.overdraft_weeks = 0
	st.job.oncall_this_week = false
	_refresh_postings()
	var emp: Dictionary = D.employers[offer.employer_id]
	push_modal({"type": "info", "title": "First day at %s" % emp.name, "portrait": "newhire",
		"text": "Welcome, %s! Salary: %s a year." % [D.level_info(int(offer.level)).title, D.money(float(offer.salary))]})


func _add_mentor_meeting() -> void:
	# One forced meeting block per sprint with Odessa (GDD event 26).
	for i in 20:
		var d := int(st.day) + rng.randi_range(0, 4)
		var b := rng.randi_range(0, 2)
		var key := "%d:%d" % [d, b]
		if not st.job.meeting_slots.has(key) and meetings_on_day(d) < int(D.b("meetings.max_per_day")):
			st.job.meeting_slots.append(key)
			return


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
	_start_burnout()
	advance()


func debug_pip() -> void:
	if employed():
		st.job.pip = {"active": true, "goals": ["Deliver 100% of capacity", "50% of points are features", "At most 1 escaped bug"]}
		changed.emit()


func debug_let_go() -> void:
	if employed():
		_let_go()
		advance()


func debug_layoff() -> void:
	if employed():
		events.push_event("EV_TEAM_LAYOFF", true)
		changed.emit()


func debug_unemployed() -> void:
	if employed():
		_become_unemployed()
		advance()


func debug_fresh_start() -> void:
	_fresh_start()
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
