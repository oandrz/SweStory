## Debug menu layout test (OIN-39). On a phone-shaped 270x600 screen, the menu must fit the
## width, have something to scroll, and let a drag that starts on a button reach the
## ScrollContainer. Headless has no touchscreen, so this checks the layout and mouse filters
## rather than a real swipe. Runs as a scene so the real `Data` and `Game` autoloads are used:
##   godot --headless --path . res://tools/tests/debug_menu_touch_test.tscn
extends Node

const PHONE := Vector2(270, 600)  # Pixel 6 (1080x2400) at the 270 px design width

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
	var screen := Control.new()
	screen.size = PHONE
	add_child(screen)
	var menu := DebugMenu.new(null)
	screen.add_child(menu)
	for i in 3:
		await get_tree().process_frame

	var sc: ScrollContainer = menu.get_child(0)
	check(menu.size.x <= PHONE.x, "menu is %.0f px wide on a %.0f px screen" % [menu.size.x, PHONE.x])
	check(sc.get_v_scroll_bar().max_value > sc.get_v_scroll_bar().page, "menu has nothing to scroll")
	check(sc.get_v_scroll_bar().get_global_rect().end.x <= PHONE.x, "scroll bar is off-screen")
	var buttons := _buttons(menu)
	check(buttons.size() > 30, "expected the full set of debug buttons, got %d" % buttons.size())
	for b in buttons:
		check(b.mouse_filter != Control.MOUSE_FILTER_STOP, "'%s' swallows drags (MOUSE_FILTER_STOP)" % b.text)
		check(b.get_global_rect().end.x <= PHONE.x, "'%s' is clipped off the right edge" % b.text)
		# Clipped text lets a button shrink to its padding (OIN-42: Close/Refresh were 8 px).
		check(b.size.x >= 44, "'%s' is only %.0f px wide" % [b.text, b.size.x])

	for f in failures:
		printerr("FAIL: ", f)
	print("debug menu touch: %d checks passed, %d failed" % [passed, failures.size()])
	get_tree().quit(1 if failures.size() > 0 else 0)


func _buttons(n: Node) -> Array:
	var r := []
	for c in n.get_children():
		if c is BaseButton:
			r.append(c)
		r.append_array(_buttons(c))
	return r
