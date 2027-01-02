## Auto-play bot (GDD 5.3 player profiles, 7.1 debug auto-play, 7.3 acceptance runs).
## Styles: "balanced" (2 work + 1 support, Walk if S >= 55, Rest + Study weekends),
## "grinder" (overtime nightly, never walks), "lazy" (1 work block a day), "random",
## "steady" (OIN-25: 3 work blocks a day, Walk only if S >= 75, shops like balanced).
## buy_treats (off by default, run_bot --treats): non-grinder styles spend weekend
## blocks on the strongest affordable treat when stress is high (OIN-32 part C).
class_name BalancedBot
extends RefCounted

var sim: Sim
var style := "balanced"
var rng := RandomNumberGenerator.new()
var work_today := 0
var support_today := 0
var last_day := -1
var apply_jobs := true
var searched_day := -1
var buy_treats := false
var avoid_leave := false  # run_bot --no-leave: never pick an event choice that can start days off (OIN-178)
var ignore_warning := false  # run_bot --ignore-warning: never take the burnout warning's days off (OIN-203)
const TREAT_STRESS_AT := 50.0
const TREAT_CASH_CUSHION := 3000.0


func _init(s: Sim, bot_style := "balanced", seed_value := 1) -> void:
	sim = s
	style = bot_style
	rng.seed = seed_value


## Performs one input. Returns false if nothing could be done (stuck).
func step() -> bool:
	var m := sim.current_modal()
	if not m.is_empty():
		if sim.resolve_modal(answer_for(m)):
			return true
		return sim.resolve_modal(fallback_answer(m))
	var acts := sim.available_actions()
	if acts.is_empty():
		return false
	if int(sim.st.day) != last_day:
		last_day = int(sim.st.day)
		work_today = 0
		support_today = 0
		_shop()
	var pick := choose_action(acts)
	if pick.is_empty():
		return false
	var ok := sim.act(pick.id, pick.get("params", {}))
	if ok and pick.has("kind"):
		if pick.kind == "work":
			work_today += 1
		elif pick.kind == "support":
			support_today += 1
	if not ok:
		for a in acts:
			if a.enabled and sim.act(a.id, {"skill": learn_skill()}):
				return true
	return ok


func answer_for(m: Dictionary) -> Dictionary:
	match m.type:
		"event":
			var pick := rng.randi_range(0, m.choices.size() - 1)
			if (avoid_leave or (ignore_warning and String(m.get("id", "")) == "EV_WB_BURNOUT_WARNING")) and _gives_leave(m, pick):
				for i in m.choices.size():
					if not _gives_leave(m, i):
						pick = i
						break
			return {"choice": pick}
		"planning":
			return {"commit": plan_commit(m)}
		"job_board":
			return job_board_answer()
		"offer":
			return {"decision": offer_decision()}
	return {}


## True if the card's choice `i` can start days off (any outcome with skip_days).
func _gives_leave(m: Dictionary, i: int) -> bool:
	var shown = m.choices[i]
	var text := String(shown.get("text", "")) if shown is Dictionary else String(shown)
	for c in sim.D.events.get(String(m.id), {}).get("choices", []):
		if String(c.get("text", "")) == text:
			return JSON.stringify(c).contains("\"skip_days\"")
	return false


func fallback_answer(m: Dictionary) -> Dictionary:
	if m.type == "planning":
		var all: Array = []
		for c in m.cards:
			all.append(int(c.id))
		return {"commit": all}
	return {}


func plan_commit(m: Dictionary) -> Array:
	var cap := float(m.capacity) * sim.sprint_share()  # the lowered target the planning sheet shows (OIN-178)
	var total := float(m.carry_points)
	var target := cap * (1.0 if style != "grinder" else 1.2)
	var chosen: Array = []
	var cards: Array = m.cards.duplicate()
	# Staff project and caught bugs first, then the rest in offered order.
	cards.sort_custom(func(a, b): return int(a.get("staff_project", false)) > int(b.get("staff_project", false)))
	for c in cards:
		if total + float(c.points) <= target + 0.01:
			chosen.append(int(c.id))
			total += float(c.points)
	if total < cap * 0.5:
		cards.sort_custom(func(a, b): return float(a.points) < float(b.points))
		for c in cards:
			if total >= cap * 0.5:
				break
			if not chosen.has(int(c.id)):
				chosen.append(int(c.id))
				total += float(c.points)
	return chosen


func job_board_answer() -> Dictionary:
	if not apply_jobs:
		return {}
	var best := {}
	var best_p := 0.0
	for p in sim.st.job_market.postings:
		if p.applied:
			continue
		var pc := sim.interview_chance(p)
		var want: bool = not sim.employed() or int(p.level) > sim.level()
		if want and pc > best_p:
			best = p
			best_p = pc
	if best.is_empty() or best_p < 0.15:
		return {}
	return {"apply": int(best.id)}


func offer_decision() -> String:
	var o = sim.st.job_market.offer
	if o == null:
		return "decline"
	if not sim.employed():
		return "accept"
	if int(o.level) > sim.level():
		return "accept"
	return "decline"


func learn_skill() -> String:
	for c in sim.promotion_checklist():
		if c.key == "skill" and not c.met:
			for s in Sim.SKILLS:
				if String(c.label).begins_with(sim.D.s("skills." + s)):
					return s
	return sim.lowest_skill()


func choose_action(acts: Array) -> Dictionary:
	var stage: String = sim.st.stage
	var ids := {}
	for a in acts:
		if a.enabled:
			ids[a.id] = a
	if ids.is_empty():
		return {}
	if acts.size() == 1:
		return {"id": acts[0].id}
	if style == "random":
		var keys := ids.keys()
		return {"id": keys[rng.randi_range(0, keys.size() - 1)], "params": {"skill": learn_skill()}}
	match stage:
		"block_action":
			if not sim.employed():
				if apply_jobs and searched_day != int(sim.st.day) and ids.has("job_search") and sim.st.job_market.interviews.is_empty() \
						and sim.st.job_market.offer == null and sim.st.job_market.pending_switch == null:
					searched_day = int(sim.st.day)
					return {"id": "job_search"}
				if sim.stress() >= 40 and ids.has("rest"):
					return {"id": "rest"}
				return {"id": "learn", "params": {"skill": learn_skill()}} if ids.has("learn") else {"id": ids.keys()[0]}
			if sim.open_tasks().is_empty() and not sim.st.sprint.backlog.is_empty():
				sim.pull_card(int(sim.st.sprint.backlog[0].id))
				acts = sim.available_actions()
				ids.clear()
				for a in acts:
					if a.enabled:
						ids[a.id] = a
			if style != "grinder" and sim.stress() >= (75 if style == "steady" else 55) and ids.has("walk"):
				return {"id": "walk"}
			if sim.energy() < 25 and ids.has("coffee") and int(sim.st.day_state.coffees_today) < 2:
				return {"id": "coffee"}
			var work_id := ""
			for id in sim.day_tray_order():
				if id in ["code", "fix_bug", "refactor", "design_doc"] and ids.has(id):
					work_id = id
					break
			var max_work := 2 if style == "balanced" else (3 if style in ["grinder", "steady"] else 1)
			if work_id != "" and work_today < max_work:
				return {"id": work_id, "kind": "work"}
			var support := ["review", "help", "learn"]
			var sid: String = support[(int(sim.st.day) + support_today) % 3]
			if style == "lazy":
				sid = "walk"
			if ids.has(sid):
				return {"id": sid, "kind": "support", "params": {"skill": learn_skill(), "course": true}}
			if work_id != "":
				return {"id": work_id, "kind": "work"}
			return {"id": ids.keys()[0]}
		"evening":
			if ids.has("forced_evening"):
				return {"id": "forced_evening"}
			if style == "grinder" and ids.has("overtime"):
				return {"id": "overtime"}
			if apply_jobs and searched_day != int(sim.st.day) and ids.has("job_search") and sim.lplus1_eligible() and sim.st.job_market.interviews.is_empty() \
					and sim.st.job_market.offer == null and rng.randf() < 0.1:
				searched_day = int(sim.st.day)
				return {"id": "job_search"}
			return {"id": "go_home"}
		"weekend_action":
			if style == "grinder":
				return {"id": "study", "params": {"skill": learn_skill()}}
			if buy_treats and ids.has("treat") and sim.stress() >= TREAT_STRESS_AT:
				var tid := _pick_treat()
				if tid != "":
					return {"id": "treat", "params": {"treat": tid}}
			if int(sim.st.weekend.block) == 0 and ids.has("rest"):
				return {"id": "rest"}
			if ids.has("study"):
				return {"id": "study", "params": {"skill": learn_skill(), "course": true}}
			return {"id": ids.keys()[0]}
	return {"id": ids.keys()[0]}


## Strongest stress relief among available treats that keeps a cash cushion.
func _pick_treat() -> String:
	var best := ""
	var best_stress := 0.0
	for t in sim.available_treats():
		if sim.money() - float(t.price) < TREAT_CASH_CUSHION:
			continue
		if float(t.stress) < best_stress:
			best_stress = float(t.stress)
			best = t.id
	return best


func _shop() -> void:
	if not style in ["balanced", "steady"] or not sim.employed():
		return
	if sim.money() > 4000:
		for it in sim.D.shop.desk_items:
			if not sim.has_item(it.id) and sim.money() - float(it.price) > 3000:
				sim.buy_item(it.id)
		var s := learn_skill()
		if not sim.st.inventory.books.has(s):
			sim.buy_book(s)


## Plays until `day` (absolute workday) is reached or `max_steps` inputs were made.
func play_until_day(day: int, max_steps := 200000) -> int:
	var steps := 0
	while int(sim.st.day) < day and steps < max_steps:
		if not step():
			return -steps
		steps += 1
	return steps
