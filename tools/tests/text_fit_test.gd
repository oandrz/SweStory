## Text fit test (OIN-168): on the smallest supported screen, 270x480, no text is cut off or
## spills out of its button, card or screen. Runs as a scene so the real autoloads and Main are used:
##   godot --headless --path . res://tools/tests/text_fit_test.tscn
## It draws the real screens with the longest values the game can show: every shipped event card,
## every planning verdict, the performance plan banners, every tray, a late ribbon. Never writes the save.
extends Node

const SCREEN := Vector2(270, 480)
const COLUMN_W := 266
const TOGGLE_W := 36  # the switch at the right end of a planning card

var failures: Array = []
var passed := 0
var hub: Hub
var sim: Sim


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	Game.saving_enabled = false
	Data.balance.pacing.eod_ribbon_seconds = 1.0e6  # the ribbon stays until it has been checked
	get_tree().root.size = Vector2i(SCREEN)
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(3)
	_check_text(main, "title")
	main._confirm_overwrite()
	await _frames(3)
	_check_text(main, "overwrite question")
	main._show_avatar_creator()
	await _frames(3)
	_check_text(main, "avatar")
	Game.new_game("WWWWWWWWWWWW", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	await _frames(3)
	hub = main.hub
	sim = Game.sim
	check(get_viewport().get_visible_rect().size == SCREEN, "the viewport is %s, not 270x480" % get_viewport().get_visible_rect().size)
	await _check_planning()
	await _check_first_day()
	await _check_event_cards()
	await _check_ribbon()
	await _check_cards()
	await _check_trays()
	await _check_hub()
	await _check_next_step()
	await _check_sheets()
	await _check_that_the_check_works()
	_finish()


func _check_planning() -> void:
	var title := _longest_task_title()
	var cards := [
		{"id": 1, "type": "feature", "points": 13, "title": title},
		{"id": 2, "type": "debt", "points": 13, "title": title, "staff_project": true},
		{"id": 3, "type": "bug", "points": 1, "title": title, "caught": true},
		{"id": 4, "type": "design", "points": 1, "title": title}]
	for row in [
		[[], 9.1, 0, "0 of about 9 points  Add more"], [[], 9.1, 5, "5 of about 9 points  Light"],
		[[], 9.1, 8, "8 of about 9 points  Just right"], [[], 9.1, 10, "10 of about 9 points  A stretch"],
		[[], 9.1, 13, "13 of about 9 points  Too much"], [[], 9.1, 14, "14 of about 9 points  Over the limit"],
		[[0, 1], 15.4, 10, "36 of about 15 points  Over the limit"], [[2], 9.1, 4, "5 of about 9 points  Light"]]:
		await _card({"type": "planning", "cards": cards, "carry_points": row[2], "capacity": row[1]})
		var toggles: Array = hub.modals.body.find_children("*", "CheckButton", true, false)
		for i in row[0]:
			toggles[i].button_pressed = true
		await _frames(2)
		var where := "planning '%s'" % row[3]
		check(_texts(hub.modals.header).has(row[3]), "%s: the meter says %s" % [where, _texts(hub.modals.header)])
		_check_text(hub, where)
		for cb: CheckButton in toggles:
			for l: Label in cb.find_children("*", "Label", true, false):
				check(TextWrap.width(l.text) <= cb.size.x - 6 - TOGGLE_W, "%s: '%s' runs under the switch" % [where, l.text])
		check(_texts(hub.modals.footer).has("Plan between 5 and 13 points." if row[1] == 9.1 else "Plan between 8 and 23 points."),
			"%s: the range says %s" % [where, _texts(hub.modals.footer)])
	# The numbers on the card are the ones the rules accept.
	var m := {"type": "planning", "cards": cards, "carry_points": 0, "capacity": 9.1}
	var t := sim.planning_targets(m)
	check(sim.planning_valid(m, 1, t.min) and not sim.planning_valid(m, 1, t.min - 1), "%d points is not the least you can plan" % t.min)
	check(sim.planning_valid(m, 1, t.max) and not sim.planning_valid(m, 1, t.max + 1), "%d points is not the most you can plan" % t.max)


## Plays into the first working day, so the cards below have a job and a sprint to draw.
func _check_first_day() -> void:
	sim.st.modals.clear()
	Game.new_game("WWWWWWWWWWWW", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	await _frames(3)
	sim = Game.sim
	hub = get_tree().root.get_child(-1).hub
	var bot := BalancedBot.new(sim, "balanced", 7)
	while sim.st.stage != "block_action" or not sim.current_modal().is_empty():
		_check_text(hub, "day 1 " + String(sim.current_modal().get("type", "hub")))
		if not bot.step():
			break
		await _frames(2)
	check(sim.st.stage == "block_action", "day 1 never reached the first turn")


func _check_event_cards() -> void:
	for id: String in Data.event_order:
		var views: Array = Data.events[id].choices.map(func(c: Dictionary) -> Dictionary: return sim.events.choice_view(c))
		await _card({"type": "event", "id": id, "choices": views})
		_check_text(hub, id)
		for i in views.size():
			var shown := "  ".join(_texts(hub.modals.body))
			check(views[i].hint == "" or shown.contains(views[i].hint), "%s choice %d: the card doesn't show the whole hint '%s'" % [id, i, views[i].hint])
	# More than any shipped choice: a check, a turn and four entries on two full lines.
	await _card({"type": "event", "id": Data.event_order[0], "choices": [{"text": "Ask about the roadmap", "uses_block": true,
		"check": Data.s("event.check") % [100, Data.s("skills.com")], "hint": "Communication +?  Architecture -?  Tech Debt +?  Rep ?"}]})
	_check_text(hub, "longest event choice")


func _check_ribbon() -> void:
	for row in [
		[0, {"energy": -52, "stress": 4, "xp": 30}, "Day 1 done  Energy -52  Stress +4  XP +30"],
		[0, {"energy": -52, "stress": 4, "money": 120, "rep": 2, "xp": 30}, "Day 1 done  Energy -52  Stress +4  +$120"],
		[719, {"energy": -52, "stress": 14, "xp": 130}, "Day 720 done  Energy -52  Stress +14"],
		[719, {}, "Day 720 done, a quiet day"]]:
		await _card({"type": "end_of_day", "day": row[0], "label": "", "deltas": row[1], "notable": false, "tomorrow_meetings": 0, "skipped": false})
		check(hub.modals.ribbon.visible and hub.modals.ribbon.text == row[2], "ribbon is '%s', not '%s'" % [hub.modals.ribbon.text, row[2]])
		_check_text(hub, "ribbon day %d" % (row[0] + 1))


func _check_cards() -> void:
	var all := {"energy": -100, "stress": -100, "money": -12000, "rep": -10, "clout": 10, "debt": 15, "xp": 120}
	sim.st.job.pip.active = true
	sim.st.sprint.pip_sprint = true
	sim.st.job.oncall_this_week = true
	for m in [
		{"type": "standup", "must_show": true, "badges": ""},
		{"type": "end_of_day", "day": 99, "label": sim.calendar_label(), "deltas": all, "notable": true, "tomorrow_meetings": 3, "skipped": false},
		{"type": "event_outcome", "id": Data.event_order[0], "choice": "Ask about the roadmap", "text": "Done.", "success": true, "deltas": all},
		{"type": "event_outcome", "id": Data.event_order[0], "choice": "Ask about the roadmap", "text": "Done.", "success": false, "deltas": all},
		{"type": "sprint_review", "delivered": 23.5, "committed": 23.0, "capacity": 15.4, "ratio": 1.02, "rep": -5.0, "pay": 12345.0,
			"note": Data.s("sprint_review.mentor_note") % [40, Data.s("skills.com")]},
		{"type": "weekend", "blocks": 2, "expenses": 12345.0, "oncall_note": Data.s("pacing.oncall_quiet")},
		{"type": "job_board", "context": "day"},
		{"type": "info", "title": Data.s("career.burnout_title"), "text": Data.s("career.burnout_text"), "tip": Data.s("tips.generic")},
		{"type": "info", "title": Data.s("career.extended_title"), "portrait": "player",
			"text": Data.s("career.extended_text") % 10, "tip": Data.s("tips.overcommit") % 18},
		{"type": "info", "title": Data.s("career.burnout_title"), "portrait": "player",
			"text": Data.s("career.burnout_text") % 3, "tip": Data.s("tips.generic"), "tip_label": "Marisol's help"},
		{"type": "info", "title": Data.s("career.check_in_title"), "portrait": "marisol",
			"text": Data.s("career.checkin_leave_text") % 30, "tip": Data.s("career.checkin_leave_tip")},
		# OIN-178 performance plan cards, with the longest values each can take.
		{"type": "info", "title": Data.s("career.low_title"), "portrait": "marisol", "tip_label": Data.s("career.low_tip_label"),
			"text": Data.s("career.low_text") % (Data.s("career.low_reason.quality_plural") % 99), "tip": Data.s("career.low_tip.delivery") % 99},
		{"type": "info", "title": Data.s("career.low_title"), "portrait": "marisol", "tip_label": Data.s("career.low_tip_label"),
			"text": Data.s("career.low_text") % Data.s("career.low_reason.growth"), "tip": Data.s("career.low_tip.growth")},
		{"type": "info", "title": Data.s("career.pip_title"), "portrait": "marisol", "tip_label": Data.s("career.pip_keep_label"),
			"text": Data.s("career.pip_text") % Data.s("career.low_part.quality"), "tip": Data.s("career.pip_keep")},
		{"type": "info", "title": Data.s("career.pip_goals_title"), "portrait": "marisol", "tip_label": Data.s("career.pip_help_label"),
			"text": Data.s("career.pip_goals_text_plural") % [99, 99], "tip": Data.s("career.pip_help")},
		{"type": "info", "title": Data.s("career.pip_goals_title"), "portrait": "marisol", "tip_label": Data.s("career.pip_help_label"),
			"text": Data.s("career.pip_goals_text_plural") % [99, 99], "tip": Data.s("career.pip_help_no_meeting")},
		{"type": "info", "title": Data.s("career.pip_pass_title"), "portrait": "marisol",
			"text": Data.s("career.pip_pass_text"), "tip": Data.s("career.pip_pass_tip") % 99},
		{"type": "info", "title": Data.s("career.pip_ext_title"), "portrait": "marisol", "tip_label": Data.s("career.pip_ext_label"),
			"text": Data.s("career.pip_ext_text") % (Data.s("career.pip_miss_points") % [99, 99]), "tip": Data.s("career.pip_ext_tip_plural") % [99, 99]},
		{"type": "info", "title": Data.s("career.pip_pause_title"), "portrait": "marisol",
			"text": Data.s("career.pip_pause_text") % 10, "tip": Data.s("career.pip_pause_tip")},
		{"type": "info", "title": Data.s("career.pip_pause_title"), "portrait": "marisol",
			"text": Data.s("career.pip_pause_leave_text"), "tip": Data.s("career.pip_pause_tip")},
		{"type": "info", "title": Data.s("career.let_go_title"), "portrait": "marisol", "sad": true, "tip_label": Data.s("career.jobloss_label"),
			"text": Data.s("career.let_go_text") % [Data.s("career.pip_miss_points") % [99, 99] + Data.s("career.pip_miss_join") + Data.s("career.pip_miss_bugs") % 99, "$999,999"], "tip": Data.s("career.jobloss_tip")},
		{"type": "info", "title": Data.s("career.laid_off_title"), "portrait": "marisol", "sad": true, "tip_label": Data.s("career.jobloss_label"),
			"text": Data.s("career.laid_off_text") % "$999,999", "tip": Data.s("career.laid_off_tip")}]:
		await _card(m)
		_check_text(hub, "card " + String(m.type))


func _check_trays() -> void:
	sim.st.modals.clear()
	var types := {}
	for stage in [["block_action", "work"], ["block_action", "meeting"], ["block_action", "interview"], ["block_action", "forced_help"],
		["evening", "work"], ["weekend_action", "work"]]:
		sim.st.stage = stage[0]
		sim.st.day_state.block_kind = stage[1]
		for type in ["feature", "bug", "debt", "design"]:
			sim.st.sprint.tasks = [sim.make_task(type, 13, _longest_task_title())]
			sim.st.sprint.tasks[0].rushed = true
			sim.st.sprint.active_task = int(sim.st.sprint.tasks[0].id)
			sim.st.job.debt = 70.0
			sim.changed.emit()
			await _frames(2)
			_check_text(hub, "%s/%s tray, %s task" % [stage[0], stage[1], type])
			for l in _texts(hub.tray_grid):
				types[l] = true
			hub.modals.open_sheet("more")
			await _frames(2)
			_check_text(hub, "%s/%s More sheet" % stage)
			hub.modals.close_sheet()
	for want in ["Clean Up", "Energy -20", "Stress +4", "Side Project", "-$60", "Interview - tap to join"]:
		check(types.has(want), "no tray button says '%s'" % want)
	sim.st.stage = "block_action"
	sim.st.day_state.block_kind = "work"


func _check_hub() -> void:
	sim.st.stats.energy = 100.0
	sim.st.stats.stress = 100.0
	sim.st.job.rep = 100.0
	sim.st.day = 719  # the last Friday of a year: week 24
	for money in [1234567.0, -12345.0]:
		sim.st.stats.money = money
		sim.st.job.pip.active = money > 0
		for block in 3:
			sim.st.block = block
			sim.changed.emit()
			await _frames(2)
			_check_text(hub, "hub with %s" % Data.money(money))
	check(hub.calendar_label.text == "Y6 Week 24 - Fri Afternoon", "calendar says '%s'" % hub.calendar_label.text)
	for backlog in [0, 1, 12]:
		sim.st.sprint.tasks = []
		sim.st.sprint.backlog = []
		for i in backlog:
			sim.st.sprint.backlog.append(sim.make_task("feature", 1))
		sim.changed.emit()
		await _frames(2)
		_check_text(hub, "hub, %d spare tasks" % backlog)
	for stat in ["energy", "stress", "money", "rep"]:
		hub.show_tooltip(hub._stat_tip(stat), Vector2(135, 40))
		await _frames(2)
		_check_text(hub, stat + " tip")
	hub.hide_tooltip()


## Every line of the next-step strip (OIN-177) with its longest values, in the strip itself: 240 px
## after the icon, one line, no wider than the strip. Then its toast and its long-press tips.
func _check_next_step() -> void:
	var skill := Data.s("skills.com")
	var when := Data.s("next_step.when_weeks") % 6
	var longest := {"skill": [skill, 10, 9], "rep": [100, 99], "rating_one": ["Exceeds"], "rating_many": ["Outstanding", 2, 3],
		"rating_checkin": [], "oncall": [], "oncall_now": [], "staff_now": [7, 8], "staff_plan": [], "time": [5], "ready": [when],
		"ready_committee": [when, 100], "away": [1], "away_plural": [10], "offer": [], "unemployed": [], "pip_next": [], "pip_now": [18, 20],
		"top": [Data.level_info(4).title]}
	var parts := ["when_today", "when_days", "when_weeks", "done_toast", "done", "how"]
	for key: String in Data.strings.next_step:
		check(longest.has(key) or parts.has(key), "next_step.%s isn't in the text fit test" % key)
	for key: String in longest:
		var line: String = Data.s("next_step." + key)
		if not longest[key].is_empty():
			line = line % longest[key]
		hub._write_next_step(line)
		await _frames(2)
		var where := "strip '%s'" % line
		_check_text(hub, where)
		check(hub.next_panel.size == Vector2(OfficeView.W, Hub.NEXT_SIZE_Y), "%s: the strip grew to %s" % [where, hub.next_panel.size])
		var start: float = hub.next_lead.position.x if hub.next_lead.visible else hub.next_label.position.x
		var width: float = hub.next_label.position.x + TextWrap.width(hub.next_label.text) - start
		check(width <= 240, "%s is %d px wide" % [where, width])
	hub._toasts.clear()
	for goal in [Data.s("next_step.done.skill") % [skill, 5], Data.s("next_step.done.rep") % 60, Data.s("next_step.done.quarters")]:
		hub.toast_label.text = Data.s("next_step.done_toast") % goal
		hub.toast_panel.visible = true
		hub.toast_panel.reset_size()
		hub._center_toast()
		await _frames(2)
		_check_text(hub, "next-step toast")
	hub.toast_panel.visible = false
	for how: String in Data.strings.next_step.how:
		hub.show_tooltip(Data.s("next_step.how." + how), hub.next_panel.get_global_rect().get_center())
		await _frames(2)
		_check_text(hub, "how tip " + how)
	hub.hide_tooltip()
	hub.refresh()


func _check_sheets() -> void:
	sim.st.sprint.tasks = [sim.make_task("debt", 13, _longest_task_title())]
	sim.st.inventory.course_charges = 5
	for sheet in ["menu", "tasks", "treats", "shop", "profile", "settings"]:
		hub.modals.open_sheet(sheet)
		await _frames(2)
		_check_text(hub, sheet + " sheet")
	# The longest checklists, each opened from the strip with its row explained.
	for level in [1, 2, 3]:
		sim.st.job.level = level
		for r in sim.promotion_requirements():
			var how: String = Data.s("next_step.how." + ("staff_plan" if r.key == "staff" else String(r.key)))
			hub.modals.open_sheet("profile", {"goal": r.goal, "how": how, "lit": true})
			await _frames(4)
			_check_text(hub, "L%d profile at %s" % [level, r.goal])
			check(_texts(hub.modals.body).has(how), "L%d profile doesn't explain %s" % [level, r.goal])
	for action in ["learn", "study"]:
		hub.modals.open_sheet("skill_picker", {"action": action})
		await _frames(2)
		_check_text(hub, action + " sheet")
	hub.modals.close_sheet()


# ---------------------------------------------------------------------------- the check
## Every text drawn under `root` fits: on screen, inside its own control, and inside the button
## it lies on.
func _check_text(root: Node, where: String) -> void:
	for c: Control in root.find_children("*", "Control", true, false):
		if not (c is Label or c is Button or c is RichTextLabel) or c.is_queued_for_deletion() or not c.is_visible_in_tree():
			continue
		if c.text == "":
			continue
		check(_fits(c), "%s: '%s' doesn't fit" % [where, c.text])
	# A row that is too wide can also push its whole sheet or the play column wider.
	if hub != null:
		check(hub.column.size.x <= COLUMN_W, "%s: the play column grew to %d px" % [where, hub.column.size.x])
		if hub.modals.panel.visible:
			check(hub.modals.body.size.x <= ModalLayer.INNER_W, "%s: the sheet's content grew to %d px" % [where, hub.modals.body.size.x])


func _fits(c: Control) -> bool:
	var at := c.get_global_rect()
	if at.position.x < 0 or at.end.x > SCREEN.x:
		return false
	if c is Label and c.autowrap_mode == TextServer.AUTOWRAP_OFF or c is Button:
		var room := c.size.x
		if c is Button:
			room -= c.get_theme_stylebox("normal").get_minimum_size().x
		for line: String in c.text.split("\n"):
			if c.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x > room:
				return false
	var up := c.get_parent()
	while up is Control:
		if up is Button and not up.get_global_rect().grow(0.5).encloses(at):
			return false
		up = up.get_parent()
	return true


## The check has to fail on a text that is too wide and on one line too many.
func _check_that_the_check_works() -> void:
	var b := UIKit.button("", Vector2(84, 48))
	add_child(b)
	var box := UIKit.vbox(0)
	b.add_child(box)
	for text in ["Energy -20", "Stress +4", "-$60", "one too many"]:
		box.add_child(UIKit.label(text))
	await _frames(2)
	check(_fits(box.get_child(0)), "a text that fits was reported")
	check(not _fits(box.get_child(3)), "a fourth line on a tray button was not reported")
	var ribbon := UIKit.button("Day 120 done  Energy -52  Stress +14  XP +130", Vector2(248, 24))
	ribbon.clip_text = true
	add_child(ribbon)
	ribbon.size = Vector2(248, 24)
	check(not _fits(ribbon), "a cut-off ribbon was not reported")
	b.queue_free()
	ribbon.queue_free()


func _card(m: Dictionary) -> void:
	sim.st.modals = [m]
	sim.changed.emit()
	await _frames(2)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _texts(root: Node) -> Array:
	return root.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return not l.is_queued_for_deletion()).map(func(l: Label) -> String: return l.text)


func _longest_task_title() -> String:
	var longest := ""
	for pool in Data.tasks.values():
		for title: String in pool:
			if TextWrap.width(title) > TextWrap.width(longest):
				longest = title
	return longest


func _finish() -> void:
	for f in failures:
		printerr("FAIL: ", f)
	print("text fit: %d checks passed, %d failed" % [passed, failures.size()])
	QuietQuit.quit(get_tree(), 1 if failures.size() > 0 else 0)
