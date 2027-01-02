## Send feedback test (OIN-164). Runs as a scene so the real autoloads and the hub are used:
##   godot --headless --path . res://tools/tests/feedback_test.tscn
## - The Menu shows the button only while data/feedback.json has a form link.
## - Cancel and Back send, copy and open nothing. The real save is unchanged throughout.
## - The preview is the string that is sent, it has no typed name, and its save loads.
## - The log and the save can each be left out.
## - At phone window sizes, with and without the on-screen keyboard: the sheet stays on screen
##   and above the keyboard, the buttons are big enough and take taps where they are drawn,
##   the message box stays in view while typing, and the review page scrolls.
## The deliver step is a stub, so nothing is copied or opened. Never writes the save.
extends Node

const SIZES := [Vector2i(1080, 2400), Vector2i(1080, 1920), Vector2i(720, 1600), Vector2i(1380, 1840), Vector2i(270, 480)]
const KEYBOARD_SHARE := 0.45  # a large phone keyboard, as a share of the viewport height
const NAME := "Zed"
const SENTINEL := "clipboard before the test"

var failures: Array = []
var passed := 0
var sent: Array = []  # [text, url] per deliver call


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	Game.saving_enabled = false
	if not FeedbackSheet.available():  # the test runs whether or not data/ has a link yet
		Data.feedback.form_url = "https://example.com/form"
	var root := get_tree().root
	root.size = SIZES[0]
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child.call_deferred(main)
	await get_tree().process_frame
	Game.new_game(NAME, {"skin": 0, "hair": 0, "shirt": 0}, 164)
	var bot := BalancedBot.new(Game.sim, "balanced", 164)
	bot.play_until_day(20)
	for i in 50:  # clear Sim modals the way the bot does, so the Menu can open
		var m: Dictionary = Game.sim.current_modal()
		if m.is_empty():
			break
		if not Game.sim.resolve_modal(bot.answer_for(m)):
			Game.sim.resolve_modal(bot.fallback_answer(m))
	Game.sim.changed.emit()
	await _frames(4)
	var hub: Hub = main.hub
	var save_before := Game.export_save()
	var file_before := FileAccess.get_file_as_bytes(Game.SAVE_PATH) if FileAccess.file_exists(Game.SAVE_PATH) else PackedByteArray()
	DisplayServer.clipboard_set(SENTINEL)
	var clip_before := DisplayServer.clipboard_get()  # "" on headless, where the clipboard is a no-op

	await _check_menu(hub)
	# Cancel from the write page, then from the review page, then Back: nothing leaves.
	var sheet := await _open(hub)
	sheet.message_box.text = "hello"
	sheet.message_box.text_changed.emit()
	_press(_find(sheet.footer, Data.s("feedback.cancel")))
	await _frames(2)
	check(not is_instance_valid(sheet), "Cancel on the write page didn't close the sheet")
	sheet = await _open(hub)
	check(sheet.next_btn.disabled, "Next is enabled with no message")
	_type(sheet, "The Job Board was greyed out, and I didn't know why. " + "x".repeat(2000))
	check(sheet.message_text.length() == int(Data.feedback.message_max_chars), "the message is not cut at message_max_chars")
	check(not sheet.next_btn.disabled, "Next is disabled with a message")
	_press(sheet.next_btn)
	await _frames(2)
	check(sheet.page == "review", "Next didn't show the review page")
	_press(_find(sheet.footer, Data.s("feedback.back")))
	await _frames(2)
	check(sheet.page == "write" and sheet.message_box.text == sheet.message_text and sheet.message_text.begins_with("The Job Board"), "Back lost the message")
	_press(sheet.next_btn)
	await _frames(2)
	_press(_find(sheet.footer, Data.s("feedback.cancel")))
	await _frames(2)
	check(sent.is_empty(), "Cancel or Back sent something: %d calls" % sent.size())
	check(DisplayServer.clipboard_get() == clip_before, "Cancel or Back changed the clipboard")

	# The full report: preview == sent, no name, the save loads.
	sheet = await _open(hub)
	_type(sheet, "Loved the cat, %s" % "thanks")
	_press(sheet.next_btn)
	await _frames(2)
	var shown := sheet.preview.text
	check(shown == sheet.report and shown == sheet.build_report(), "the preview is not the report")
	check(sent.is_empty(), "the review page sent something before the player agreed")
	_press(sheet.agree_btn)
	await _frames(2)
	check(sent.size() == 1 and String(sent[0][0]) == shown, "what was sent is not what the preview showed")
	check(sent.size() == 1 and String(sent[0][1]) == FeedbackSheet.form_url(), "the report went somewhere other than the form link")
	check(sheet.page == "done", "agreeing didn't show the done page")
	check(not RegEx.create_from_string("(?i)(?<![a-z])zed(?![a-z])").search(shown), "the typed name is in the report")
	check(shown.contains("Opened the game:") and shown.contains(FeedbackReport.SAVE_START), "the report is missing the log or the save")
	var d = JSON.parse_string(FeedbackReport.save_from(shown))
	var loaded := Sim.new(Data)
	check(d is Dictionary and loaded.load_save(d), "the save in the report doesn't load")
	check(d is Dictionary and String(d.player.name) == FeedbackReport.PLAYER_STAND_IN, "the sent save still has the typed name")
	check(not _texts(sheet).any(func(t): return t.contains(Data.s("feedback.no_browser"))), "the done page says the form didn't open")
	sheet.deliver = func(t, u):
		sent.append([t, u])
		return false  # no browser on this phone
	_press(_find(sheet.body, Data.s("feedback.open_again")))
	await _frames(2)
	check(_texts(sheet).any(func(t): return t.contains(Data.s("feedback.no_browser"))), "no browser: the player isn't told")
	check(_texts(sheet).has(FeedbackSheet.form_url()), "no browser: the link isn't shown")
	_press(_find(sheet.footer, Data.s("feedback.close")))
	await _frames(2)

	# The log and the save can each be left out.
	for leave in [["log", "Log: left out"], ["save", "Save: left out"]]:
		sheet = await _open(hub)
		_type(sheet, "hi")
		var label := Data.s("feedback.include_" + leave[0])
		var toggle: CheckButton = _find(sheet.body, label)
		toggle.button_pressed = false
		_press(sheet.next_btn)
		await _frames(2)
		check(sheet.report.contains(leave[1]), "leaving out the %s didn't remove it" % leave[0])
		check(leave[0] != "save" or not sheet.report.contains(FeedbackReport.SAVE_START), "the save is still attached")
		check(leave[0] != "log" or not sheet.report.contains("Recent game steps"), "the log is still attached")
		sheet.close()
		await _frames(2)

	check(Game.export_save() == save_before, "the real save changed")
	var file_after := FileAccess.get_file_as_bytes(Game.SAVE_PATH) if FileAccess.file_exists(Game.SAVE_PATH) else PackedByteArray()
	check(file_after == file_before, "the save file changed")
	check(String(Game.sim.st.player.name) == NAME, "the player's name changed in the running game")

	await _check_layouts(hub)
	for f in failures:
		printerr("FAIL: ", f)
	print("feedback: %d checks passed, %d failed" % [passed, failures.size()])
	QuietQuit.quit(get_tree(), 1 if failures.size() > 0 else 0)


func _check_menu(hub: Hub) -> void:
	var url: String = Data.feedback.form_url
	hub.modals.open_sheet("menu")
	await _frames(2)
	check(_find(hub.modals.body, Data.s("feedback.menu")) != null, "the Menu has no Send feedback button")
	hub.modals.close_sheet()
	Data.feedback.form_url = ""
	hub.modals.open_sheet("menu")
	await _frames(2)
	check(_find(hub.modals.body, Data.s("feedback.menu")) == null, "Send feedback shows with no form link")
	hub.modals.close_sheet()
	Data.feedback.form_url = url
	# The Menu button opens the sheet.
	hub.modals.open_sheet("menu")
	await _frames(2)
	_press(_find(hub.modals.body, Data.s("feedback.menu")))
	await _frames(2)
	var opened := hub.modals.find_children("*", "FeedbackSheet", true, false)
	check(opened.size() == 1 and hub.modals.sheet == "", "the Menu button didn't open the sheet or didn't close the Menu")
	for s in opened:
		s.queue_free()
	await _frames(2)


func _check_layouts(hub: Hub) -> void:
	var root := get_tree().root
	for sz in SIZES:
		root.size = sz
		await _frames(3)
		var vp := hub.get_viewport_rect().size
		for kb in [0.0, floorf(vp.y * KEYBOARD_SHARE)]:
			var tag := "%dx%d keyboard %d" % [sz.x, sz.y, kb]
			var sheet := await _open(hub)
			sheet.keyboard_override = kb
			sheet._layout()
			_type(sheet, "A short note")
			await _frames(3)
			_check_page(sheet, vp, kb, tag + " write")
			if kb > 0.0:
				sheet.scroll.ensure_control_visible(sheet.message_box)
				await _frames(2)
				var box := sheet.message_box.get_global_rect()
				var view := sheet.scroll.get_global_rect()
				check(box.position.y >= view.position.y - 1 and box.position.y + 24 <= view.end.y + 1, tag + ": the message box is hidden while typing")
			_tap_check(sheet.next_btn, tag + " Next")
			await _frames(2)
			check(sheet.page == "review", tag + ": tapping Next didn't open the review page")
			await _frames(2)
			_check_page(sheet, vp, kb, tag + " review")
			var bar := sheet.scroll.get_v_scroll_bar()
			check(bar.max_value > sheet.scroll.size.y + 100, tag + ": the review page doesn't scroll (%d in %d)" % [bar.max_value, sheet.scroll.size.y])
			check(sheet.preview.get_global_rect().end.x <= sheet.panel.get_global_rect().end.x, tag + ": the preview is wider than the sheet")
			_tap_check(sheet.agree_btn, tag + " agree")
			await _frames(2)
			check(sheet.page == "done", tag + ": tapping the agree button didn't finish")
			sheet.close()
			await _frames(2)
	root.size = SIZES[0]
	await _frames(2)


func _check_page(sheet: FeedbackSheet, vp: Vector2, kb: float, tag: String) -> void:
	var p := sheet.panel.get_global_rect()
	check(p.position.x >= 0 and p.end.x <= vp.x and p.position.y >= 0, tag + ": the sheet leaves the screen %s" % p)
	check(p.end.y <= vp.y - kb + 0.5, tag + ": the sheet goes under the keyboard (%d > %d)" % [p.end.y, vp.y - kb])
	check(p.size.x <= 270, tag + ": the sheet is wider than a 270 px phone")
	for b in sheet.footer.find_children("*", "BaseButton", true, false):
		var r: Rect2 = b.get_global_rect()
		check(r.size.y >= UIKit.TOUCH, tag + ": '%s' is %d px tall" % [b.text, r.size.y])
		check(p.encloses(r), tag + ": '%s' is outside the sheet" % b.text)
	# Swipes must reach the ScrollContainer: nothing in the body may stop a touch, except the
	# message box, which needs it to place the cursor (found on the emulator: a panel did).
	for c in sheet.body.find_children("*", "Control", true, false):
		var in_box: bool = sheet.message_box != null and sheet.message_box.is_ancestor_of(c)
		if not (c is BaseButton or c is TextEdit or in_box):
			check(c.mouse_filter != Control.MOUSE_FILTER_STOP, tag + ": a %s in the body stops swipes" % c.get_class())
	for b in sheet.body.find_children("*", "BaseButton", true, false):
		check(b.mouse_filter != Control.MOUSE_FILTER_STOP, tag + ": '%s' swallows drags" % b.text)
		check(b.get_global_rect().size.y >= UIKit.TOUCH, tag + ": '%s' is too small to tap" % b.text)


func _open(hub: Hub) -> FeedbackSheet:
	var sheet := FeedbackSheet.new()
	sheet.deliver = func(t, u):
		sent.append([t, u])
		return true
	hub.modals.add_child(sheet)
	await _frames(2)
	return sheet


func _type(sheet: FeedbackSheet, t: String) -> void:
	sheet.message_box.text = t
	sheet.message_box.text_changed.emit()


func _press(b: BaseButton) -> void:
	check(b != null, "button not found")
	if b != null:
		b.pressed.emit()


## Presses where the button is drawn, through the root's input path, as a finger would.
func _tap_check(b: Button, tag: String) -> void:
	if b == null:
		check(false, tag + ": no button")
		return
	var hit := [false]
	b.button_down.connect(func(): hit[0] = true)
	var at := get_tree().root.get_final_transform() * b.get_global_rect().get_center()
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = at
		ev.global_position = at
		get_tree().root.push_input(ev)
	check(hit[0], tag + ": a tap drawn on the button did not reach it")


func _find(n: Node, text: String) -> BaseButton:
	for b in n.find_children("*", "BaseButton", true, false):
		if String(b.text) == text:
			return b
	return null


func _texts(sheet: FeedbackSheet) -> Array:
	var out: Array = []
	for l in sheet.find_children("*", "Label", true, false):
		out.append(String(l.text))
	return out


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
