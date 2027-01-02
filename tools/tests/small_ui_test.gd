## Small UI fixes from the 0.2.0 QA pass (OIN-247): full task titles in the Tasks sheet, a
## Sprint Review % that matches the points shown, Auto greyed out until it has something to
## repeat, and Android Back (closes sheets, never skips a card, asks before quitting). Runs as a
## scene so the real autoloads are used:
##   godot --headless --path . res://tools/tests/small_ui_test.tscn
extends Node

var failures: Array = []
var passed := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	Game.saving_enabled = false
	Game.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	var hub := Hub.new()
	add_child(hub)
	await get_tree().process_frame
	await get_tree().process_frame
	_check_back_on_card(hub)
	var bot := BalancedBot.new(Game.sim, "balanced", 1)
	for i in 20:
		var m: Dictionary = Game.sim.current_modal()
		if m.is_empty():
			break
		if not Game.sim.resolve_modal(bot.answer_for(m)):
			Game.sim.resolve_modal(bot.fallback_answer(m))
	await get_tree().process_frame
	check(Game.sim.current_modal().is_empty(), "a Sim modal is still open")
	_check_task_titles(hub)
	_check_sprint_review(hub)
	await _check_back(hub)
	await _check_back_doubled(hub)
	await _check_auto(hub)

	for f in failures:
		printerr("FAIL: ", f)
	print("small ui: %d checks passed, %d failed" % [passed, failures.size()])
	QuietQuit.quit(get_tree(), 1 if failures.size() > 0 else 0)


func _check_task_titles(hub: Hub) -> void:
	var tasks: Array = Game.sim.st.sprint.tasks
	check(not tasks.is_empty(), "the sprint has no tasks")
	hub.modals.open_sheet("tasks")
	var texts := _button_texts(hub.modals.body)
	var spare: Array = Game.sim.st.sprint.backlog
	check(not spare.is_empty(), "the sprint has no spare tasks to check")
	for t in tasks + spare:
		check(texts.any(func(s: String) -> bool: return s.contains(String(t.title))),
			"Tasks sheet cuts off '%s'" % t.title)
	for b in hub.modals.body.find_children("*", "Button", true, false):
		if b.text != Data.s("common.close"):
			check(b.autowrap_mode != TextServer.AUTOWRAP_OFF, "task row '%s' doesn't wrap, so a long title runs off" % b.text)
	hub.modals.close_sheet()


func _check_sprint_review(hub: Hub) -> void:
	# [delivered, planned after days away, expected line]
	for c in [[13.0, 12.96, "13.0 of 13.0 points done - 100%"], [12.0, 14.0, "12.0 of 14.0 points done - 86%"],
			[13.0, 12.6, "13.0 of 12.6 points done - 103%"], [0.0, 0.0, "0.0 of 0.0 points done - 100%"]]:
		hub.modals._clear()
		hub.modals._sprint_review({"delivered": c[0], "committed": c[1], "ratio": c[0] / maxf(c[1], 0.01), "rep": 0.0, "pay": 0.0, "note": ""})
		var labels := _label_texts(hub.modals.body)
		check(labels.has(c[2]), "Sprint Review for %s of %s reads %s, expected '%s'" % [c[0], c[1], labels, c[2]])
		var pct: String = String(c[2]).get_slice(" - ", 1).trim_suffix("%")
		var bar_value: String = labels[labels.find(Data.s("sprint_review.delivered")) + 1]
		check(bar_value == pct, "Sprint Review bar shows %s, the text %s%%" % [bar_value, pct])
	hub.modals._clear()
	hub.modals._hide()


func _main(hub: Hub) -> Control:
	var main: Control = preload("res://scripts/ui/main.gd").new()
	main.hub = hub  # not added to the tree: only its Back handling is used
	return main


# The first card is sprint planning: Back must leave it up and not offer to quit.
func _check_back_on_card(hub: Hub) -> void:
	var card: Dictionary = Game.sim.current_modal()
	check(not card.is_empty() and hub.modals.shown_modal != null, "expected a card at the start")
	var main := _main(hub)
	main.handle_back()
	main.handle_back()
	check(is_same(Game.sim.current_modal(), card), "Back skipped or answered the '%s' card" % card.get("type", "?"))
	check(hub.modals.shown_modal != null and hub.modals.panel.visible, "Back hid the '%s' card" % card.get("type", "?"))
	check(main.quit_dialog == null, "Back on a card asked to quit")
	_android_tap(main)  # OIN-265: the doubled request Android sends for one press
	check(is_same(Game.sim.current_modal(), card) and hub.modals.panel.visible, "one Android Back press skipped or hid the card")
	check(main.quit_dialog == null, "one Android Back press on a card asked to quit")
	main.free()


func _check_back(hub: Hub) -> void:
	check(ProjectSettings.get_setting("application/config/quit_on_go_back") == false,
		"quit_on_go_back is on, so Android Back quits the app before the game sees it")
	var main := _main(hub)
	hub.modals.open_sheet("tasks")
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)  # the path Android's Back takes
	check(hub.modals.sheet == "", "Back didn't close the Tasks sheet")
	check(main.quit_dialog == null, "Back on a sheet also asked to quit")
	# Nothing open: it asks, staying first. Saving is off in this test, so it must not say saved.
	main.handle_back()
	check(main.quit_dialog != null, "Back with nothing open didn't ask before quitting")
	var texts := _label_texts(main.quit_dialog)
	check(texts.has(Data.s("quit.not_saved")) and not texts.has(Data.s("quit.saved")),
		"the quit question claims a save that failed: %s" % [texts])
	var buttons := _button_texts(main.quit_dialog)
	check(buttons == [Data.s("quit.stay"), Data.s("quit.leave")], "quit buttons: %s, expected stay first" % [buttons])
	main.handle_back()
	check(main.quit_dialog == null, "Back on the quit question didn't keep playing")
	check(hub.modals.sheet == "", "Back with nothing open opened a sheet")
	# With saving on, it saves first and says so.
	var backup := {}
	for path in [Game.SAVE_PATH, Game.BAK_PATH, Game.TMP_PATH]:
		backup[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	Game.saving_enabled = true
	main.handle_back()
	Game.saving_enabled = false
	check(FileAccess.file_exists(Game.SAVE_PATH), "the quit question didn't save")
	check(_label_texts(main.quit_dialog).has(Data.s("quit.saved")), "the quit question doesn't say the game is saved")
	main.close_quit_dialog()
	for path in backup:
		if backup[path] == null:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(backup[path])
	main.free()
	# Title screen (no game on screen): it asks too, and says nothing about saving.
	var title := _main(null)
	title.handle_back()
	check(title.quit_dialog != null, "Back on the title screen didn't ask before quitting")
	var tt := _label_texts(title.quit_dialog)
	check(not tt.has(Data.s("quit.saved")) and not tt.has(Data.s("quit.not_saved")), "title screen quit question talks about saving")
	title.free()


# OIN-265: what Android actually sends for one Back press (Godot issue 123454), as measured on an
# API 36 emulator. A quick press: the back callback's request, key down, key up, then the key's
# own request. A held press: key down, a request, one more per key repeat, the callback's request
# at release, key up. The system Back button and the back gesture: one request, no key events.
func _back_key(main: Control, pressed: bool, echo := false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_BACK
	ev.pressed = pressed
	ev.echo = echo
	if main.has_method("_input"):  # so code without key handling fails the checks, not the script
		main._input(ev)


func _android_tap(main: Control) -> void:
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	_back_key(main, true)
	_back_key(main, false)
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)


func _android_hold(main: Control) -> void:
	_back_key(main, true)
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	for i in 3:
		_back_key(main, true, true)
		main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	_back_key(main, false)


func _check_back_doubled(hub: Hub) -> void:
	var main := _main(hub)
	var presses := {"quick press": _android_tap, "held press": _android_hold,
		"Back button or gesture": func(m: Control): m.notification(NOTIFICATION_WM_GO_BACK_REQUEST)}
	for how in presses:
		var press: Callable = presses[how]
		hub.modals.open_sheet("tasks")
		press.call(main)
		check(hub.modals.sheet == "", "%s: one Back didn't close the Tasks sheet" % how)
		check(main.quit_dialog == null, "%s: one Back closed the sheet and also asked to quit" % how)
		# Two real presses count as two, even quick ones: ask, then keep playing.
		await get_tree().create_timer(0.15).timeout
		press.call(main)
		check(main.quit_dialog != null, "%s: one Back with nothing open didn't ask before quitting" % how)
		await get_tree().create_timer(0.15).timeout
		press.call(main)
		check(main.quit_dialog == null, "%s: one Back on the quit question didn't keep playing" % how)
		check(hub.modals.sheet == "", "%s: Back with nothing open opened a sheet" % how)
		await get_tree().create_timer(0.15).timeout
	# A slow phone: the callback's request runs handle_back() (which can save) before the key down
	# arrives, so the gap can be much longer than the 38 ms measured on the emulator.
	var slow: Control = SlowBackMain.new()
	slow.hub = hub
	hub.modals.open_sheet("tasks")
	_android_tap(slow)
	check(hub.modals.sheet == "", "slow phone: one quick Back didn't close the Tasks sheet")
	check(slow.quit_dialog == null, "slow phone: one quick Back closed the sheet and also asked to quit")
	_android_tap(slow)
	check(slow.quit_dialog != null, "slow phone: one quick Back on the main screen didn't leave the quit question up")
	_android_tap(slow)
	check(slow.quit_dialog == null, "slow phone: one quick Back on the quit question didn't keep playing")
	slow.free()
	# Two held-order presses with key downs about 90 ms apart are two presses: ask, then keep playing.
	_held_order_press(main)
	check(main.quit_dialog != null, "the first of two close presses didn't ask before quitting")
	OS.delay_msec(90)
	_held_order_press(main)
	check(main.quit_dialog == null, "two presses 90 ms apart counted as one")
	# The app loses focus mid-press and the key up never comes: the next lone request still acts.
	if main.quit_dialog != null:
		main.close_quit_dialog()
	await get_tree().create_timer(0.15).timeout
	_back_key(main, true)
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	check(main.quit_dialog != null, "a Back key press with nothing open didn't ask before quitting")
	main.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await get_tree().create_timer(0.15).timeout
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	check(main.quit_dialog == null, "after a key up was lost, the Back button or gesture did nothing")
	main.free()
	var title := _main(null)
	_android_tap(title)
	check(title.quit_dialog != null, "one Android Back press on the title screen didn't leave the quit question up")
	title.free()


# Key down, request, request, key up: the order of a held press, without the repeats.
func _held_order_press(main: Control) -> void:
	_back_key(main, true)
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	_back_key(main, false)


# handle_back() takes 200 ms, as it can on a slow phone that saves before asking to quit.
class SlowBackMain extends "res://scripts/ui/main.gd":
	func handle_back() -> void:
		OS.delay_msec(200)
		super.handle_back()


func _check_auto(hub: Hub) -> void:
	var sim: Sim = Game.sim
	check(sim.st.stage == "block_action" and sim.st.day_state.block_kind == "work",
		"expected a work block, got %s/%s" % [sim.st.stage, sim.st.day_state.block_kind])
	check(String(sim.st.day_state.last_action) == "", "expected no action yet today")
	check(hub.auto_btn.disabled, "Auto is not greyed out before the day's first action")
	hub.auto_btn.button_pressed = true  # a disabled button can still be set from code
	await get_tree().create_timer(0.6).timeout
	check(String(sim.st.day_state.last_action) == "", "Auto picked '%s' for the day's first action" % sim.st.day_state.last_action)
	hub.auto_btn.button_pressed = false
	hub._sim_act("code")
	await get_tree().process_frame
	check(not hub.auto_btn.disabled, "Auto is still greyed out after Code")
	var skill: String = Sim.SKILLS[0]
	check(sim.action_enabled("learn") and sim.st.day_state.block_kind == "work", "Learn isn't available to test")
	hub.auto_btn.button_pressed = true  # on, then the player picks Learn before it repeats Code
	hub._sim_act("learn", {"skill": skill})
	await get_tree().create_timer(0.6).timeout
	check(String(sim.st.day_state.last_action) == "learn" and sim.st.day_state.block_kind == "work",
		"expected a work block after Learn, got '%s' / %s" % [sim.st.day_state.last_action, sim.st.day_state.block_kind])
	check(hub.auto_btn.disabled, "Auto isn't greyed out after Learn, which it can't repeat")
	check(not hub.auto_btn.button_pressed, "a greyed-out Auto is still on")
	# On to a work block of the next day with Code done, so Auto has something to repeat below.
	var day := int(sim.st.day)
	var bot := BalancedBot.new(sim, "balanced", 1)
	for i in 300:
		if int(sim.st.day) > day and int(sim.st.block) == 0 and sim.st.stage == "block_action" and sim.st.day_state.block_kind == "work" and sim.current_modal().is_empty():
			break
		var m: Dictionary = sim.current_modal()
		if not m.is_empty():
			if not sim.resolve_modal(bot.answer_for(m)):
				sim.resolve_modal(bot.fallback_answer(m))
		elif sim.st.stage == "evening":
			sim.act("go_home")
		else:
			var acts := sim.available_actions().filter(func(a): return a.get("enabled", true))
			sim.act(String(acts[0].id) if not acts.is_empty() else "rest")
	await get_tree().process_frame
	hub._sim_act("code")
	await get_tree().process_frame
	check(not hub.auto_btn.disabled and sim.st.day_state.block_kind == "work" and sim.st.stage == "block_action",
		"expected a work block with Auto enabled after Code (%s/%s, day %d)" % [sim.st.stage, sim.st.day_state.block_kind, int(sim.st.day)])
	# Auto on, then a card comes up: Auto stays on. The quit question opens over it and holds
	# Auto, so the card can be answered without Auto playing on (3 blocks a day leave little room).
	hub.auto_btn.button_pressed = true
	var ev_id: String = Data.events.keys()[0]
	sim.push_modal({"type": "event_outcome", "id": ev_id, "choice": "-", "text": "-", "deltas": {}, "success": null}, true)
	sim.changed.emit()
	await get_tree().process_frame
	check(hub.modals.shown_modal != null, "the test card didn't show")
	check(hub.auto_btn.button_pressed and hub.auto_on, "a card switched Auto off")
	var main := _main(hub)
	main.ask_quit()  # Back itself does nothing on a card; this is only to hold Auto
	hub.modals._resolve({})
	await get_tree().process_frame
	check(hub.auto_btn.button_pressed and hub.auto_on, "Auto is off after the card was answered")
	var snapshot := JSON.stringify(sim.st)
	await get_tree().create_timer(0.8).timeout
	check(JSON.stringify(sim.st) == snapshot, "Auto played on behind the quit question")
	main.handle_back()  # Keep playing: Auto carries on
	await get_tree().create_timer(0.5).timeout
	hub.auto_btn.button_pressed = false
	check(JSON.stringify(sim.st) != snapshot, "Auto didn't carry on after Keep playing")
	main.free()


func _button_texts(root: Node) -> Array:
	var out: Array = []
	for c in root.find_children("*", "Button", true, false):
		out.append(c.text)
	return out


func _label_texts(root: Node) -> Array:
	var out: Array = []
	for c in root.find_children("*", "Label", true, false):
		out.append(c.text)
	return out
