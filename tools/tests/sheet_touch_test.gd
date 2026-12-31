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
	get_tree().quit(1 if failures.size() > 0 else 0)


func _check_body(hub: Hub, what: String) -> void:
	var buttons := _buttons(hub.modals.body)
	check(buttons.size() > 0, "%s has no body buttons" % what)
	for b in buttons:
		check(b.mouse_filter != Control.MOUSE_FILTER_STOP, "%s: '%s' swallows drags (MOUSE_FILTER_STOP)" % [what, b.text])


func _buttons(n: Node) -> Array:
	var r := []
	for c in n.get_children():
		if c is BaseButton:
			r.append(c)
		r.append_array(_buttons(c))
	return r
