## Sheet touch test (OIN-42). Every ModalLayer sheet scrolls its body, so a swipe that
## starts on a body button must reach the ScrollContainer: no BaseButton in the body may
## keep the default MOUSE_FILTER_STOP. Headless has no touchscreen, so this checks the
## mouse filters rather than a real swipe. Runs as a scene so the real autoloads are used:
##   godot --headless --path . res://tools/tests/sheet_touch_test.tscn
extends Node

const SHEETS := ["menu", "tasks", "skill_picker", "treats", "more", "shop", "profile", "settings"]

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
	# Sim modals share the scrolling body; the first one up is sprint planning.
	var first: Dictionary = Game.sim.current_modal()
	check(not first.is_empty(), "expected an opening Sim modal")
	_check_body(hub, "modal " + String(first.get("type", "?")))
	if String(first.get("type", "")) == "planning":
		_check_planning_button(hub, first)
	# Clear Sim modals the way the bot does, so sheets can open.
	var bot := BalancedBot.new(Game.sim, "balanced", 1)
	for i in 20:
		var m: Dictionary = Game.sim.current_modal()
		if m.is_empty():
			break
		if not Game.sim.resolve_modal(bot.answer_for(m)):
			Game.sim.resolve_modal(bot.fallback_answer(m))
	await get_tree().process_frame
	check(Game.sim.current_modal().is_empty(), "a Sim modal is still open, so sheets can't open")
	for kind in SHEETS:
		hub.modals.open_sheet(kind)
		await get_tree().process_frame
		await get_tree().process_frame
		check(hub.modals.sheet == kind, "'%s' sheet didn't open" % kind)
		_check_body(hub, kind + " sheet")
		hub.modals.close_sheet()

	for f in failures:
		printerr("FAIL: ", f)
	print("sheet touch: %d checks passed, %d failed" % [passed, failures.size()])
	QuietQuit.quit(get_tree(), 1 if failures.size() > 0 else 0)


func _check_body(hub: Hub, what: String) -> void:
	var buttons := _buttons(hub.modals.body)
	check(buttons.size() > 0, "%s has no body buttons" % what)
	for b in buttons:
		check(b.mouse_filter != Control.MOUSE_FILTER_STOP, "%s: '%s' swallows drags (MOUSE_FILTER_STOP)" % [what, b.text])


# OIN-66: "Start Sprint" must show as disabled while the commit is out of range, and
# enable once enough cards are ticked.
func _check_planning_button(hub: Hub, m: Dictionary) -> void:
	var start: Button = null
	for b in _buttons(hub.modals.footer):
		if b.text == Data.s("planning.start"):
			start = b
	check(start != null, "planning: no Start Sprint button in the footer")
	if start == null:
		return
	if float(m.carry_points) == 0.0:
		check(start.disabled, "planning: Start Sprint is enabled at 0% commit")
	var cap := float(m.capacity)
	var total := float(m.carry_points)
	var n := 0
	var toggles := _buttons(hub.modals.body).filter(func(b): return b is CheckButton)
	check(toggles.size() == m.cards.size(), "planning: %d cards drawn for %d" % [toggles.size(), m.cards.size()])
	for i in toggles.size():
		if Game.sim.planning_valid(m, n, total):
			continue
		var cb: CheckButton = toggles[i]
		var pts := int(m.cards[i].points)
		if total + pts > cap * 1.0 + 0.001:
			continue
		cb.button_pressed = true  # emits toggled, like a tap
		total += pts
		n += 1
	if Game.sim.planning_valid(m, n, total):
		check(not start.disabled, "planning: Start Sprint is still disabled at a valid commit (%d pt)" % int(total))
	else:
		check(false, "planning: couldn't tick a valid commit to test the enabled state")


func _buttons(n: Node) -> Array:
	var r := []
	for c in n.get_children():
		if c is BaseButton:
			r.append(c)
		r.append_array(_buttons(c))
	return r
