## Next-step strip test (OIN-177): what a real tap and a long press on the strip do in each state,
## the Profile row it lights up, and when the "Nice!" toast shows. Which step is picked, and its
## words, are tested in run_tests.gd. Runs as a scene so the real autoloads and Main are used:
##   godot --headless --path . res://tools/tests/next_step_test.tscn
## Never writes the save.
extends Node

var failures: Array = []
var passed := 0
var main: Control
var hub: Hub
var sim: Sim
var taps := 0  # next_step_tapped signals


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	Game.saving_enabled = false
	get_tree().root.size = Vector2i(270, 480)
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(3)
	await _new_game()
	await _check_profile_row()
	await _check_review_card()
	await _check_long_press()
	await _check_other_taps()
	await _check_ribbon()
	await _check_banner()
	await _check_toast()
	await _check_debug_menu()
	for f in failures:
		printerr("FAIL: ", f)
	print("next step: %d checks passed, %d failed" % [passed, failures.size()])
	QuietQuit.quit(get_tree(), 1 if failures.size() > 0 else 0)


## A new career, played to the first turn of day two.
func _new_game() -> void:
	if sim != null:
		sim.st.modals = []
	Game.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	await _frames(3)
	hub = main.hub
	sim = Game.sim
	hub.next_step_tapped.connect(func(): taps += 1)
	_play_to(1)
	await _changed()


func _play_to(day: int) -> void:
	var bot := BalancedBot.new(sim, "balanced", 7)
	bot.play_until_day(day)
	while not sim.current_modal().is_empty():
		var m := sim.current_modal()
		if not sim.resolve_modal(bot.answer_for(m)):
			sim.resolve_modal(bot.fallback_answer(m))


func _check_profile_row() -> void:
	check(_strip() == "Next: raise Debugging to 2 - now 1", "day two: the strip says '%s'" % _strip())
	# The touch area reaches up over the office floor: tap its top edge, not the drawn strip.
	var at := hub.next_btn.get_global_rect()
	check(not hub.next_panel.get_global_rect().has_point(at.position + Vector2(40, 2)), "the touch area is no taller than the strip")
	await _tap(at.position + Vector2(40, 2))
	check(taps == 1, "a tap sent %d signals for the tutorial" % taps)
	check(hub.modals.sheet == "profile", "a tap opened '%s', not Profile" % hub.modals.sheet)
	var row := _label("--  Debugging 2 - you: 1")
	var how := _label(Data.s("next_step.how.skill"))
	check(row != null and how != null, "Profile doesn't show the row and how to do it")
	if row == null or how == null:
		return
	var view := hub.modals.scroll.get_global_rect()
	for l: Label in [_label(Data.s("promo.next")), row, how]:
		check(view.encloses(l.get_global_rect()), "'%s' isn't in view: %s in %s" % [l.text, l.get_global_rect(), view])
	check(how.get_index() == row.get_index() + 1, "the how line isn't right under its row")
	check(_lit() == [row.text], "lit rows: %s" % [_lit()])
	await get_tree().create_timer(ModalLayer.LIT_SECONDS + 0.2).timeout
	check(_lit().is_empty(), "still lit after %.1f s: %s" % [ModalLayer.LIT_SECONDS, _lit()])
	await _changed()
	check(_lit().is_empty(), "a redraw lit the row up again")
	check(_label(Data.s("next_step.how.skill")) != null, "the how line went away with the light")
	hub.modals.close_sheet()
	# With Reduce motion the light stays on.
	var keep: bool = Game.settings.reduce_motion
	Game.settings.reduce_motion = true
	await _tap(hub.next_panel.get_global_rect().get_center())
	await get_tree().create_timer(ModalLayer.LIT_SECONDS + 0.2).timeout
	check(_lit().size() == 1, "Reduce motion: lit rows are %s" % [_lit()])
	Game.settings.reduce_motion = keep
	hub.modals.close_sheet()
	# From the menu, Profile is as before: nothing lit or explained. So is the review card after it.
	hub.modals.open_sheet("profile")
	await _frames(4)
	check(_lit().is_empty() and _label(Data.s("next_step.how.skill")) == null and hub.modals.scroll.scroll_vertical == 0, "Profile from the menu is lit or scrolled")
	hub.modals.close_sheet()
	# The longest list, on the row at its end: still in view.
	sim.st.job.level = 3
	sim.st.job.rep = 90.0
	sim.st.job.rating_history = ["exceeds", "exceeds"]
	for s in Sim.SKILLS:
		sim.st.skills[s].lvl = 8
	await _changed()
	check(_strip() == "Next: plan the Staff Project next sprint", "L3: the strip says '%s'" % _strip())
	await _tap(hub.next_panel.get_global_rect().get_center())
	how = _label(Data.s("next_step.how.staff_plan"))
	check(how != null and hub.modals.scroll.get_global_rect().encloses(how.get_global_rect()), "L3: the last row's how line isn't in view")
	hub.modals.close_sheet()
	# All set: no row to light up, but the whole list is in view.
	sim.st.career.staff_project_done = true
	sim.st.job.quarters_at_level = 9
	await _changed()
	check(_strip().begins_with("All set!"), "L3: the strip says '%s'" % _strip())
	await _tap(hub.next_panel.get_global_rect().get_center())
	check(_lit().is_empty(), "All set: lit rows are %s" % [_lit()])
	var box := hub.modals.scroll
	var want := minf(_label(Data.s("promo.next")).position.y, hub.modals.body.size.y - box.size.y)
	check(want > 0 and box.scroll_vertical == int(want), "All set: Profile is scrolled to %d, not to the list at %d" % [box.scroll_vertical, want])
	for text in [Data.s("promo.next"), "OK  Ship the Staff Project"]:
		var l := _label(text)
		check(l != null and hub.modals.scroll.get_global_rect().encloses(l.get_global_rect()), "All set: '%s' isn't in view" % text)
	hub.modals.close_sheet()
	await _new_game()


## The quarterly review shows the same list as Profile, with its heading, and lights nothing up,
## even right after the strip opened Profile.
func _check_review_card() -> void:
	await _tap(hub.next_panel.get_global_rect().get_center())
	var in_profile := _list_rows()
	hub.modals.close_sheet()
	var rep := sim.rep()
	sim.career_model._apply_rating(sim.perf_review_breakdown())
	sim.st.job.rep = rep
	sim.st.job.rating_history.pop_back()
	sim.st.modals = [sim.st.modals[-1]]
	sim.st.modals[0].checklist = sim.promotion_checklist()
	await _changed()
	check(hub.modals.shown_modal != null and hub.modals.shown_modal.type == "perf_review", "the review card isn't open")
	check(_label(Data.s("promo.next")) != null, "the review card has no 'Next promotion:' heading")
	check(in_profile.size() == 5 and _list_rows() == in_profile, "the review card lists %s, Profile %s" % [_list_rows(), in_profile])
	check(_lit().is_empty() and _label(Data.s("next_step.how.skill")) == null, "the review card lights up a row")
	await _new_game()


func _check_long_press() -> void:
	var before := taps
	await _tap(hub.next_panel.get_global_rect().get_center(), Hub.LONG_PRESS + 0.1)
	check(hub.tooltip.visible and hub.tooltip_label.text == Data.s("next_step.how.skill"), "a long press shows '%s'" % hub.tooltip_label.text)
	check(hub.modals.sheet == "" and taps == before, "a long press opened '%s'" % hub.modals.sheet)
	hub.hide_tooltip()


func _check_other_taps() -> void:
	# On a performance plan: the Tasks sheet.
	sim.st.job.pip.active = true
	sim.st.sprint.pip_sprint = true
	await _changed()
	await _tap(hub.next_panel.get_global_rect().get_center())
	check(hub.modals.sheet == "tasks", "performance plan: a tap opened '%s'" % hub.modals.sheet)
	hub.modals.close_sheet()
	# Out of work: the Job Board by day, which is the Job Board action.
	sim.debug_let_go()
	_play_to(2)
	await _changed()
	check(_strip() == Data.s("next_step.unemployed"), "out of work: the strip says '%s'" % _strip())
	await _tap(hub.next_panel.get_global_rect().get_center())
	check(sim.current_modal().get("type", "") == "job_board", "out of work: a tap opened %s" % [sim.current_modal()])
	_play_to(2)
	# Where the Job Board is closed, the reason shows instead.
	var stage: String = sim.st.stage
	var kind: String = sim.st.day_state.block_kind
	sim.st.stage = "block_action"
	sim.st.day_state.block_kind = "interview"
	await _changed()
	await _tap(hub.next_panel.get_global_rect().get_center())
	check(hub.tooltip.visible and hub.tooltip_label.text == Data.s("disabled.evening_only") and sim.current_modal().is_empty(), "closed Job Board: the tip says '%s'" % hub.tooltip_label.text)
	hub.hide_tooltip()
	sim.st.stage = stage
	sim.st.day_state.block_kind = kind
	# An offer waiting: its card.
	sim.debug_offer("harborline", 1)
	sim.resolve_modal({"choice": "later"})
	sim.st.modals = []
	await _changed()
	check(_strip() == Data.s("next_step.offer"), "offer: the strip says '%s'" % _strip())
	await _tap(hub.next_panel.get_global_rect().get_center())
	check(sim.current_modal().get("type", "") == "offer", "offer: a tap opened %s" % [sim.current_modal()])
	sim.st.modals = []
	await _new_game()


## The end-of-day ribbon lets taps through, but its card is still pending, so nothing can open: a tap
## does nothing and sends no signal, in work or out of it.
func _check_ribbon() -> void:
	for out_of_work in [false, true]:
		if out_of_work:
			sim.debug_let_go()
			_play_to(2)
		var who := "out of work" if out_of_work else "in work"
		sim.push_modal({"type": "end_of_day", "day": 2, "notable": false, "deltas": {}})
		await _changed()
		check(hub.modals.ribbon.visible, "%s: the ribbon isn't showing" % who)
		var before := taps
		await _tap(hub.next_panel.get_global_rect().get_center())
		check(hub.modals.ribbon.visible, "%s: the ribbon went away before the check" % who)
		check(taps == before, "%s, ribbon: a tap that opens nothing sent a signal" % who)
		check(not hub.tooltip.visible, "%s, ribbon: a tap shows '%s'" % [who, hub.tooltip_label.text])
		check(hub.modals.sheet == "" and sim.st.modals.size() == 1, "%s, ribbon: a tap opened '%s', cards %s" % [who, hub.modals.sheet, sim.st.modals])
		# Once the day has ended, the same tap works.
		sim.resolve_modal({})
		await _changed()
		sim.st.modals = []
		await _changed()
		await _tap(hub.next_panel.get_global_rect().get_center())
		check(taps == before + 1, "%s: after the ribbon, a tap sent %d signals" % [who, taps - before])
		hub.modals.close_sheet()
		sim.st.modals = []
	await _new_game()


## The banner and the strip agree on whether the performance plan is running.
func _check_banner() -> void:
	sim.st.job.pip.active = true
	for row in [[false, "hub.banner_pip_next"], [true, "hub.banner_pip_now"]]:
		sim.st.sprint.pip_sprint = row[0]
		await _changed()
		var want: String = Data.s(row[1]) if not row[0] else Data.s(row[1]) % [int(float(sim.st.sprint.delivered) + 0.001), sim.pip_goal()]
		check(_banner() == want, "plan running=%s: the banner says '%s'" % [row[0], _banner()])
	sim.st.job.pip.active = false
	sim.st.sprint.active = false
	await _changed()
	check(_banner() == "", "the plan is over, but the banner says '%s'" % _banner())
	sim.st.sprint.active = true
	sim.st.sprint.pip_sprint = false


func _check_toast() -> void:
	await _changed()
	await _toasts()
	# A goal reached while a card is open: the toast waits for the card to close.
	sim.st.skills.dbg.lvl = 2
	sim.push_modal({"type": "info", "title": "Test", "text": "Test"})
	await _changed()
	check((await _toasts()).is_empty(), "the toast shows behind an open card")
	sim.resolve_modal({})
	await _changed()
	check(await _toasts() == ["Nice! Debugging 2 done."], "reaching a goal shows %s" % [hub._toasts])
	await _changed()
	check((await _toasts()).is_empty(), "the toast shows twice")
	# The list changes, but no goal was reached: a promotion, a worse rating, a day off, a new job.
	sim._promote()
	sim.st.modals = []
	await _changed()
	check((await _toasts()).is_empty(), "a promotion shows a toast")
	sim.st.employment.skip_days_left = 2
	sim.st.day_state.skip_rest = true
	await _changed()
	check((await _toasts()).is_empty(), "a day off shows a toast")
	sim.st.employment.skip_days_left = 0
	sim.st.day_state.skip_rest = false
	for s in Sim.SKILLS:
		sim.st.skills[s].lvl = 8
	sim.st.job.rep = 20.0
	await _changed()
	await _toasts()
	check(_strip().contains("Reputation"), "expected the Reputation step, got '%s'" % _strip())
	sim.st.job.employer_id = "omnistack"
	sim.st.job.rep = 90.0
	await _changed()
	check((await _toasts()).is_empty(), "a new job shows a toast")
	# Right after loading, there is nothing to compare with.
	var save := Game.export_save()
	check(Game.import_save(save), "the save didn't load")
	await _frames(3)
	hub = main.hub
	sim = Game.sim
	await _changed()
	check((await _toasts()).is_empty(), "a loaded game starts with a toast")
	await _new_game()


## The debug menu's states, on the real buttons' functions (plan section 9, 3).
func _check_debug_menu() -> void:
	sim.debug_burnout()
	check(_step_key() == "away_plural", "Burnout: the step is %s" % _step_key())
	await _new_game()
	sim.debug_pip()
	check(_step_key() == "pip_next", "PIP: the step is %s" % _step_key())
	await _new_game()
	sim.debug_let_go()
	check(_step_key() == "unemployed", "Let Go: the step is %s" % _step_key())
	await _new_game()
	for i in 3:
		sim._promote()
	sim.st.modals = []
	await _changed()
	check(_strip() == "Top of the ladder! Staff Engineer", "L4: the strip says '%s'" % _strip())
	await _tap(hub.next_panel.get_global_rect().get_center())
	check(hub.modals.sheet == "profile", "L4: a tap opened '%s'" % hub.modals.sheet)
	hub.modals.close_sheet()


# ---------------------------------------------------------------------------- helpers
func _step_key() -> String:
	return sim.next_promotion_step().key


func _strip() -> String:
	return (hub.next_lead.text + " " + hub.next_label.text).strip_edges()


func _banner() -> String:
	for b in hub.banners.get_children():
		if not b.is_queued_for_deletion():
			return b.get_child(0).get_parsed_text()
	return ""


func _label(text: String) -> Label:
	for l: Label in hub.modals.body.find_children("*", "Label", true, false):
		if l.text == text and not l.is_queued_for_deletion():
			return l
	return null


func _list_rows() -> Array:
	var out: Array = []
	for l: Label in hub.modals.body.find_children("*", "Label", true, false):
		if not l.is_queued_for_deletion() and (l.text.begins_with("--  ") or l.text.begins_with("OK  ")):
			out.append(l.text)
	return out


func _lit() -> Array:
	return hub.modals.body.find_children("*", "Label", true, false).filter(func(l: Label) -> bool:
		return not l.is_queued_for_deletion() and l.has_theme_stylebox_override("normal")).map(func(l: Label) -> String: return l.text)


## The "Nice!" toasts shown or waiting, then clears them.
func _toasts() -> Array:
	var out := hub._toasts.duplicate()
	if hub.toast_panel.visible:
		out.push_front(hub.toast_label.text)
	hub._toasts.clear()
	hub._next_toast()
	await _frames(1)
	return out.filter(func(t: String) -> bool: return t.begins_with("Nice!"))


func _changed() -> void:
	sim.changed.emit()
	await _frames(3)


func _tap(at: Vector2, held := 0.0) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = get_tree().root.get_final_transform() * at
		ev.global_position = ev.position
		get_tree().root.push_input(ev)
		if pressed and held > 0.0:
			await get_tree().create_timer(held).timeout
	await _frames(5)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
