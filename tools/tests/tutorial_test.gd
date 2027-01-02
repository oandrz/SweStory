## First-day tutorial test (OIN-180): plays it with real taps through the real Main, and checks the plan's
## "Done when" list: order, what ends each tip, Skip, closing the app at every tip, Replay, Auto, and that
## the tips change nothing in the game. Then every tip at phone, Fold cover and tablet sizes: on screen,
## clear of what it points at, touch areas of UIKit.TOUCH that don't overlap. Which tip is due is tested
## further in run_tests.gd. Runs as a scene so the real autoloads are used:
##   godot --headless --path . res://tools/tests/tutorial_test.tscn
## Uses its own tutorial file. Never writes the save or the player's tutorial file.
extends Node

const FILE := "user://tutorial_test.json"
const SEED := 4  # day one has a work turn, a meeting and another work turn
const MAX_LINES := 4
const SIZES := [Vector2i(270, 480), Vector2i(1080, 1920), Vector2i(1080, 2400), Vector2i(1080, 2092), Vector2i(1344, 2992),
	Vector2i(1600, 2560), Vector2i(2208, 1840)]

var failures: Array = []
var passed := 0
var main: Control
var hub: Hub
var sim: Sim
var bot: BalancedBot
var used_anchors := {}


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	var player_file := FileAccess.get_file_as_bytes(Game.TUTORIAL_PATH) if FileAccess.file_exists(Game.TUTORIAL_PATH) else PackedByteArray()
	Game.saving_enabled = false
	Game.settings.auto_dismiss_standup = true
	get_tree().root.size = SIZES[0]
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(3)
	await _check_only_own_file()
	Game.tutorial_path = FILE
	await _check_first_day()
	await _check_doing_something_else()
	await _check_skip()
	await _check_closing_the_app()
	await _check_replay()
	await _check_sheets_and_auto()
	await _check_bad_files()
	await _check_bot_is_the_same()
	await _check_layout()
	await _check_event_cards()
	_write("")
	var now := FileAccess.get_file_as_bytes(Game.TUTORIAL_PATH) if FileAccess.file_exists(Game.TUTORIAL_PATH) else PackedByteArray()
	check(now == player_file, "the test changed the player's tutorial file")
	for f in failures:
		printerr("FAIL: ", f)
	print("tutorial: %d checks passed, %d failed" % [passed, failures.size()])
	QuietQuit.quit(get_tree(), 1 if failures.size() > 0 else 0)


# ---------------------------------------------------------------------------- the checks
## With saving off (--autoplay, --shots, bots, the other tests), New Game neither shows tips nor
## makes the player's file.
func _check_only_own_file() -> void:
	var before := FileAccess.file_exists(Game.TUTORIAL_PATH)
	await _new_game()
	check(hub.tutorial.progress.status == TutorialProgress.OFF and not hub.tutorial.visible, "tips show while saving is off")
	hub.tutorial.replay()
	check(FileAccess.file_exists(Game.TUTORIAL_PATH) == before, "saving is off, but the player's tutorial file was written")


## The whole of day one and the next morning, by tapping what each tip asks for.
func _check_first_day() -> void:
	await _start_fresh()
	check(_status() == "active", "New Game wrote the status '%s'" % _status())
	var shown: Array = []
	for i in 60:
		if hub.tutorial.progress.status != TutorialProgress.ACTIVE:
			break
		var id := _tip()
		if id != "" and (shown.is_empty() or shown[-1] != id):
			shown.append(id)
			_check_bubble(id)
		if id == "day_done":
			_clear_toasts()
		await _do_what_it_says()
	check(shown == ["plan_hello", "plan_pick", "plan_meter", "event_choice", "hub_work", "hub_meeting", "hub_bars", "evening", "day_done"], "day one shows %s" % [shown])
	check(int(sim.st.day) == 1 and sim.st.block == 0, "the last tip isn't on the next morning: day %d, turn %d" % [sim.st.day, sim.st.block])
	check(_status() == "done" and _toast() == Data.s("tutorial.done_toast"), "at the end the status is '%s' and the toast '%s'" % [_status(), _toast()])
	# Finished for good: not in a new career, not in New Game+.
	await _start_game()
	check(_tip() == "" and _status() == "done", "a second New Game shows '%s'" % _tip())
	sim.st.modals = []
	sim.debug_fresh_start()
	for i in 2:  # the Fresh Start card, then Marisol's welcome back
		sim.resolve_modal({})
	await _frames(4)
	check(hub.modals.shown_modal.type == "planning" and _tip() == "", "New Game+ shows '%s'" % _tip())


## The plan's "Else" column: the tips give way to whatever the player does.
func _check_doing_something_else() -> void:
	# A card during the first tip moves straight on to the third.
	await _start_fresh()
	await _tap_control(_cards()[0])
	check(_tip() == "plan_meter", "a card during the first tip: now '%s'" % _tip())
	check(_text() == Data.s("tutorial.plan_meter") % 9, "the meter tip says '%s'" % _text())
	# More than 100%: other words, and back again. The list may need a scroll to reach the last card.
	for cb: CheckButton in _cards().slice(1):
		cb.button_pressed = true
	await _frames(4)
	check(_text() == Data.s("tutorial.plan_meter_over"), "over 100%% the meter tip says '%s'" % _text())
	_cards()[1].button_pressed = false
	_cards()[2].button_pressed = false
	await _frames(4)
	check(_text() == Data.s("tutorial.plan_meter") % 9, "back under 100%% it says '%s'" % _text())
	# Start Sprint during the first tip ends all three.
	await _start_fresh()
	hub.modals._resolve({"commit": bot.plan_commit(sim.current_modal())})
	await _frames(4)
	check(hub.tutorial.progress.done.keys() == ["plan_hello", "plan_pick", "plan_meter"] and _tip() == "", "Start Sprint during the first tip: done %s, now '%s'" % [hub.tutorial.progress.done.keys(), _tip()])
	# The task card ends the work tip and opens the tasks as usual. Another action ends it too.
	await _go_to("hub_work")
	await _tap_control(hub.task_card)
	check(hub.modals.sheet == "tasks" and hub.tutorial.progress.done.has("hub_work") and not hub.tutorial.visible, "the task card opened '%s' with the tip '%s'" % [hub.modals.sheet, _tip()])
	hub.modals.close_sheet()
	await _frames(4)
	check(_tip() == "", "before any work turn, after the task card: '%s'" % _tip())
	await _go_to("hub_work")
	await _tap_control(_tray("learn"))
	check(hub.modals.sheet == "skill_picker" and hub.tutorial.tip.id == "hub_work" and not hub.tutorial.visible, "the skill picker doesn't hide the tip")
	hub.act_with_params("learn", {"skill": "cod"})
	await _frames(4)
	check(hub.tutorial.progress.done.has("hub_work"), "Learn didn't end the work tip")
	# Tired: the rest tip, which Got it ends as well.
	await _go_to("hub_bars")
	while sim.st.day_state.block_kind != "work":
		hub._act(sim.available_actions()[0].id, {})
		await _frames(3)
	sim.st.stats.energy = 40.0
	await _tap_control(hub.tutorial.bubble.got_it_btn)
	check(_tip() == "hub_rest", "tired after the bars tip: '%s'" % _tip())
	_check_bubble("hub_rest")
	await _tap_control(hub.tutorial.bubble.got_it_btn)
	check(_tip() == "", "Got it on the rest tip: '%s'" % _tip())
	# The strip opens Profile as usual and ends the tutorial.
	await _go_to("day_done")
	_clear_toasts()
	await _tap_control(hub.next_panel)
	check(hub.modals.sheet == "profile" and _status() == "done" and _toast() == Data.s("tutorial.done_toast"), "the strip opened '%s', status '%s', toast '%s'" % [hub.modals.sheet, _status(), _toast()])
	check(hub.toast_panel.z_index > 0, "the last toast is behind the shade")
	hub.modals.close_sheet()


## Skip on any tip: no tip after that, also after closing the app, and a toast above an open card.
func _check_skip() -> void:
	for id in ["plan_hello", "plan_pick", "plan_meter", "event_choice", "hub_work", "hub_bars", "evening", "day_done"]:
		await _go_to(id)
		_clear_toasts()
		await _tap_control(hub.tutorial.bubble.skip_btn)
		check(_status() == "skipped" and not hub.tutorial.visible, "Skip on %s: status '%s'" % [id, _status()])
		check(_toast() == Data.s("tutorial.skipped_toast") and hub.toast_panel.z_index > 0, "Skip on %s: toast '%s'" % [id, _toast()])
		await _reopen(Game.export_save())
		for i in 12:
			await _play_on()
			check(_tip() == "", "after Skip on %s: '%s'" % [id, _tip()])
	await _start_game()
	check(_tip() == "" and _status() == "skipped", "New Game after Skip shows '%s'" % _tip())


## Closing the app at each tip and opening it again: the same tip. If the phone also lost the last few
## turns (the game went back to an older save), no finished tip comes back.
func _check_closing_the_app() -> void:
	await _start_fresh()
	var first_save := Game.export_save()
	var seen := {}
	for i in 60:
		if hub.tutorial.progress.status != TutorialProgress.ACTIVE:
			break
		var id := _tip()
		if id != "" and not seen.has(id):
			seen[id] = true
			var words := _text()
			var ended := hub.tutorial.progress.done.keys()
			var save := Game.export_save()
			await _reopen(save)
			check(_tip() == id and (id == "plan_meter" or _text() == words), "closed during %s: now '%s', '%s'" % [id, _tip(), _text()])
			await _reopen(first_save)
			check(not ended.has(_tip()), "back at the first save with %s done: '%s' again" % [ended, _tip()])
			await _reopen(save)
			if id == "plan_meter":
				await _tap_control(_cards()[0])  # the ticks aren't part of the save
		await _do_what_it_says()
	check(seen.size() == 9 and _status() == "done", "closing at every tip: %s, status '%s'" % [seen.keys(), _status()])


## Settings > Replay tips: the toast at once, then every tip from the next Sprint Planning.
func _check_replay() -> void:
	_clear_toasts()
	hub.modals.open_sheet("settings")
	await _frames(4)
	for b: Button in hub.modals.body.find_children("*", "Button", true, false):
		if b.text == Data.s("tutorial.replay"):
			await _tap_control(b)
	check(_toast() == Data.s("tutorial.replay_toast") and hub.toast_panel.z_index > 0, "Replay: toast '%s'" % _toast())
	check(_status() == "active", "Replay: status '%s'" % _status())
	hub.modals.close_sheet()
	var shown := {}
	for i in 400:
		if hub.tutorial.progress.status != TutorialProgress.ACTIVE:
			break
		if _tip() != "" and not shown.has(_tip()):
			shown[_tip()] = int(sim.st.day)
		await _do_what_it_says()
	check(shown.get("plan_hello") == 10 and shown.keys().slice(0, 3) == ["plan_hello", "plan_pick", "plan_meter"], "Replay shows %s" % [shown])
	check(shown.has("hub_work") and shown.has("evening") and shown.get("day_done") == 11 and _status() == "done", "Replay ends with %s, '%s'" % [shown, _status()])


func _check_sheets_and_auto() -> void:
	# A sheet hides the tip, and the tip is back when it closes.
	await _go_to("hub_bars")
	hub.modals.open_sheet("menu")
	await _frames(4)
	check(not hub.tutorial.visible, "the tip shows over the menu")
	hub.modals.close_sheet()
	await _frames(4)
	check(_tip() == "hub_bars", "after the menu: '%s'" % _tip())
	if sim.st.day_state.block_kind == "meeting":
		hub._act("meeting", {})
		await _frames(4)
	# Auto waits for the tip, then goes on by itself.
	sim.st.day_state.last_action = "review"
	sim.st.stats.energy = 100.0
	sim.st.stats.stress = 0.0
	var turn: int = sim.st.block
	hub.auto_btn.button_pressed = true
	await get_tree().create_timer(0.8).timeout
	check(sim.st.block == turn and hub.auto_on and _tip() == "hub_bars", "Auto went on to turn %d under the tip" % sim.st.block)
	await _tap_control(hub.tutorial.bubble.got_it_btn)
	await get_tree().create_timer(0.6).timeout
	check(sim.st.block > turn or sim.st.stage == "evening", "Auto didn't go on after Got it")
	# Auto takes the day's last turn: it goes off in the Evening, also under the evening tip, and the
	# next day is the player's own.
	await _go_to("hub_bars")
	await _tap_control(hub.tutorial.bubble.got_it_btn)
	sim.st.block = 2
	sim.st.day_state.block_kind = "work"
	sim.st.day_state.last_action = "review"
	sim.st.stats.energy = 100.0
	sim.st.stats.stress = 0.0
	await _changed()
	hub.auto_btn.button_pressed = true
	await get_tree().create_timer(0.6).timeout
	check(sim.st.stage == "evening" and _tip() == "evening", "after Auto's last turn: %s, tip '%s'" % [sim.st.stage, _tip()])
	check(not hub.auto_on and not hub.auto_btn.button_pressed, "Auto stays on in the Evening under the tip")
	while _tip() != "day_done":
		await _do_what_it_says()
	hub._act("review", {})
	await _frames(4)
	await _tap_control(hub.tutorial.bubble.got_it_btn)
	turn = sim.st.block
	await get_tree().create_timer(0.8).timeout
	check(sim.st.block == turn, "Auto took turn %d of the next day by itself" % turn)
	# Replay while a tip is up.
	await _go_to("hub_bars")
	hub.tutorial.replay()
	check(not hub.tutorial.visible, "a tip is still up after Replay")
	await _frames(4)
	await _go_to("hub_bars")
	# Without tips it runs as before.
	await _tap_control(hub.tutorial.bubble.skip_btn)
	check(not hub.tutorial.holds_auto(), "Auto waits after Skip")


## No file, a damaged one or a full phone: the game goes on.
func _check_bad_files() -> void:
	await _start_fresh()
	var save := Game.export_save()
	for text in ["", "{\"version\":1,\"status\":\"act", "null", "{\"version\":99,\"status\":\"active\"}"]:
		_write(text)
		await _reopen(save)
		check(_tip() == "" and not sim.current_modal().is_empty(), "Continue with the file '%s' shows '%s'" % [text, _tip()])
		await _play_on()
	_write("{\"version\":1,\"status\":\"act")
	await _start_game()
	check(_tip() == "plan_hello", "New Game with a damaged file shows '%s'" % _tip())
	var kept := FileAccess.get_file_as_string(FILE)
	Game.simulate_full_disk_at = 5
	await _tap_control(hub.tutorial.bubble.got_it_btn)
	Game.simulate_full_disk_at = -1
	check(_tip() == "plan_pick" and FileAccess.get_file_as_string(FILE) == kept, "a full phone: tip '%s', file %s" % [_tip(), FileAccess.get_file_as_string(FILE)])


## The bot plays a month on the real hub with the tips on, done and off: the same game to the last digit.
func _check_bot_is_the_same() -> void:
	var results := {}
	for status in ["active", "done", "off"]:
		_write("")
		if status != "off":
			Tutorial.start_new_game()
		if status == "done":
			hub.tutorial.progress.status = TutorialProgress.DONE
			Tutorial._save(hub.tutorial.progress)
		await _new_game()
		check(hub.tutorial.progress.status == status, "the bot starts with the tips '%s', not '%s'" % [hub.tutorial.progress.status, status])
		var steps := 0
		var tips := 0
		while int(sim.st.day) < 30 and bot.step():
			steps += 1
			tips += 1 if hub.tutorial.visible else 0
			if int(sim.st.day) < 2 or steps % 10 == 0:
				await _frames(3)
		results[status] = Game.export_save()
		check((tips > 0) == (status == "active"), "the bot saw %d tips with the status '%s'" % [tips, status])
	check(results.active == results.done and results.done == results.off, "the bot's month depends on the tutorial")


func _check_layout() -> void:
	for sz: Vector2i in SIZES:
		for cutout in [0, 100]:
			if cutout > 0 and float(sz.y) / sz.x < 1.9:
				continue  # only tall phones have a camera in the picture
			get_tree().root.size = sz
			(get_node("/root/Screen") as ScreenFit).safe_area_override = Rect2(0, cutout, sz.x, sz.y - cutout) if cutout > 0 else Rect2()
			await _start_fresh()
			var seen := {}
			for i in 60:
				if hub.tutorial.progress.status != TutorialProgress.ACTIVE:
					break
				if _tip() != "" and not seen.has(_tip()):
					seen[_tip()] = true
					_check_bubble("%s at %dx%d, cutout %d" % [_tip(), sz.x, sz.y, cutout])
				await _do_what_it_says()
			check(seen.size() == 9, "%dx%d: only %s" % [sz.x, sz.y, seen.keys()])
	(get_node("/root/Screen") as ScreenFit).safe_area_override = Rect2()
	# The window changes while a tip shows (fold, unfold, rotate): the tip follows.
	await _go_to("plan_hello")
	for sz: Vector2i in SIZES + [SIZES[0]]:
		get_tree().root.size = sz
		await _frames(5)
		_check_bubble("resized to %dx%d" % [sz.x, sz.y])
	# The outline follows the list and goes away with a card that is scrolled out of it.
	await _go_to("plan_pick")
	var at := hub.tutorial._outlines()
	get_tree().root.size = Vector2i(270, 480)
	hub.modals.scroll.custom_minimum_size.y = 120
	await _frames(3)
	hub.modals.scroll.scroll_vertical = 10
	await _frames(3)
	check(hub.tutorial._outlines()[0].position.y < at[0].position.y + 400 and hub.tutorial._outlines().size() == 1, "the outline is lost after a small scroll")
	hub.modals.scroll.scroll_vertical = 100
	await _frames(3)
	check(hub.tutorial._outlines().is_empty() and hub.tutorial.visible, "a card out of view still has an outline: %s" % [hub.tutorial._outlines()])


## In a replay any card can be the first one: the tip stays above it, at the smallest size. And the hub
## names every anchor a designer may use.
func _check_event_cards() -> void:
	await _go_to("event_choice")
	for id: String in Data.event_order:
		sim.st.modals = [{"type": "event", "id": id, "choices": Data.events[id].choices.map(func(c: Dictionary) -> Dictionary: return sim.events.choice_view(c))}]
		await _changed()
		check(_tip() == "event_choice", "%s: the tip is '%s'" % [id, _tip()])
		_check_bubble("event_choice on " + id)
	for id: String in TutorialProgress.ANCHORS:
		check(hub.tutorial._anchors.has(id) or used_anchors.has(id), "nothing registers the anchor '%s'" % id)


## The bubble as it is now: on screen, whole text in at most four lines, off the card and off what it
## points at, and its two buttons easy to hit.
func _check_bubble(where: String) -> void:
	var t := hub.tutorial
	var screen := get_viewport().get_visible_rect()
	var safe := UIKit.safe_margins()
	var inside := Rect2(screen.position + Vector2(safe.x, safe.y), screen.size - Vector2(safe.x + safe.z, safe.y + safe.w))
	var box := t.bubble.get_global_rect()
	check(t.visible and t.modulate.a == 1.0, "%s: no bubble" % where)
	check(inside.encloses(box), "%s: bubble %s leaves the screen %s" % [where, box, inside])
	check(box.size.x == int(t.tip.get("width", Data.tutorial.bubble_width)), "%s: the bubble is %d px wide" % [where, box.size.x])
	check(t.bubble.text.get_line_count() <= MAX_LINES, "%s: %d lines: %s" % [where, t.bubble.text.get_line_count(), _text()])
	check(t.bubble.text.get_global_rect().size.y >= t.bubble.text.get_content_height(), "%s: the text is cut off" % where)
	check(not _text().contains("%") and not _text().contains("tutorial."), "%s: the text is '%s'" % [where, _text()])
	var panel := hub.modals.panel.get_global_rect()
	check(not hub.modals.panel.visible or box.end.y + Tutorial.POINTER <= panel.position.y, "%s: bubble %s has no room for its pointer above the card %s" % [where, box, panel])
	var rects := t._outlines()
	if t.tip.id == "event_choice" and sim.st.modals[0].choices.all(func(c: Dictionary) -> bool: return c.hint == "" and c.check == "" and not c.uses_block):
		check(rects.is_empty(), "%s: an outline, but no choice has a hint" % where)
	else:
		check(rects.size() == (1 if t.tip.get("one_outline", false) else t.tip.anchor.size()), "%s: %d outlines for %s" % [where, rects.size(), t.tip.anchor])
	for r in rects:
		check(screen.encloses(r) and not box.intersects(r), "%s: outline %s, bubble %s, screen %s" % [where, r, box, screen])
	var skip := t.bubble.skip_btn.get_global_rect()
	check(skip.size.y >= UIKit.TOUCH and skip.size.x >= UIKit.TOUCH and box.grow(0.5).encloses(skip), "%s: Skip's touch area is %s" % [where, skip])
	check(t.bubble.got_it_btn.visible == t.tip.ends.has("got_it"), "%s: Got it shows: %s" % [where, t.bubble.got_it_btn.visible])
	if t.bubble.got_it_btn.visible:
		var got_it := t.bubble.got_it_btn.get_global_rect()
		check(got_it.size.y >= UIKit.TOUCH and got_it.size.x >= UIKit.TOUCH and box.grow(0.5).encloses(got_it), "%s: Got it's touch area is %s" % [where, got_it])
		check(not got_it.intersects(skip), "%s: Got it %s and Skip %s overlap" % [where, got_it, skip])


# ---------------------------------------------------------------------------- helpers
## The Start button on the title screen, which is the only thing that turns the tips on.
func _start_game() -> void:
	_drop_cards()
	main._show_avatar_creator()
	await _frames(2)
	for b: Button in main.find_children("*", "Button", true, false):
		if b.text == Data.s("avatar.start") and not b.is_queued_for_deletion():
			b.pressed.emit()
	await _new_game()


func _start_fresh() -> void:
	_write("")
	await _start_game()


## The same first day every time: the button's own career has a random seed.
func _new_game() -> void:
	_drop_cards()
	Game.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, SEED)
	await _take_hub()


func _drop_cards() -> void:
	if sim != null and not sim.st.is_empty():
		sim.st.modals = []


## As if the app was closed and Continue was tapped.
func _reopen(save: String) -> void:
	check(Game.import_save(save), "the save doesn't load")
	await _take_hub()


func _take_hub() -> void:
	await _frames(6)
	hub = main.hub
	sim = Game.sim
	bot = BalancedBot.new(sim, "balanced", SEED)
	for id: String in hub.tutorial._anchors:
		used_anchors[id] = true


## Plays a new first day up to this tip.
func _go_to(id: String) -> void:
	await _start_fresh()
	for i in 60:
		if _tip() == id:
			return
		await _do_what_it_says()
	check(false, "never reached the tip '%s'" % id)


## Ends the tip the way it asks, with a real tap. Without a tip, plays on.
func _do_what_it_says() -> void:
	for id: String in hub.tutorial._anchors:
		used_anchors[id] = true
	var t := hub.tutorial
	match _tip():
		"": await _play_on()
		"plan_pick": await _tap_control(_cards()[0])
		"event_choice": await _tap_control(hub.modals.body.find_children("*", "Button", true, false)[-1])
		"hub_work", "hub_meeting": await _tap_control(t._anchors["hub.tray.slot0"][0])
		"evening": await _tap_control(_tray("go_home"))
		_: await _tap_control(t.bubble.got_it_btn)


func _play_on() -> void:
	var m := sim.current_modal()
	if hub.modals.ribbon.visible or not m.is_empty() and hub.modals.shown_modal == null:
		sim.resolve_modal({})
	elif not m.is_empty():
		hub.modals._resolve(bot.answer_for(m))
	elif sim.st.stage == "evening":
		hub._act("go_home", {})
	elif sim.st.stage == "weekend_action":
		hub._act("rest", {})
	else:
		hub._act(sim.day_tray_order()[0] if sim.action_enabled(sim.day_tray_order()[0]) else sim.available_actions().filter(func(a: Dictionary) -> bool: return a.enabled)[-1].id, {})
	await _frames(4)


func _tip() -> String:
	return hub.tutorial.tip.get("id", "") if hub.tutorial.visible else ""


func _text() -> String:
	return hub.tutorial.bubble.text.get_parsed_text()


func _toast() -> String:
	return hub.toast_label.text if hub.toast_panel.visible else ""


func _clear_toasts() -> void:
	hub._toasts.clear()
	hub._next_toast()


func _status() -> String:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(FILE)) if FileAccess.file_exists(FILE) else null
	return d.status if d is Dictionary else "no file"


func _write(text: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	if text != "":
		var f := FileAccess.open(FILE, FileAccess.WRITE)
		f.store_string(text)
		f.close()


func _cards() -> Array:
	return hub.modals.body.find_children("*", "CheckButton", true, false)


func _tray(id: String) -> Button:
	return hub.tutorial._anchors["hub.tray." + id][0]


func _changed() -> void:
	sim.changed.emit()
	await _frames(5)


func _tap_control(c: Control) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = get_tree().root.get_final_transform() * c.get_global_rect().get_center()
		ev.global_position = ev.position
		get_tree().root.push_input(ev)
	await _frames(5)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
