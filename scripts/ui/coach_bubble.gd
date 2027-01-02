## Marisol's speech bubble for the first-day tips (OIN-180): the text, "Got it" and "Skip tips".
## Tutorial decides what it says and where it sits. Taps on the bubble itself go through to the game;
## only its two buttons catch them.
class_name CoachBubble
extends PanelContainer

signal got_it
signal skipped

const BUTTON := Vector2(52, 18)  # as drawn
const TOUCH_W := 64
const BOLD := preload("res://art/fonts/desk9_bold.fnt")

var text: RichTextLabel
var got_it_btn: Button  # the touch areas; what is drawn lies inside them
var skip_btn: Button


func _ready() -> void:
	theme_type_variation = "PanelSelected"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := UIKit.vbox(2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	text = UIKit.rich("", 0)
	text.add_theme_font_override("bold_font", BOLD)
	box.add_child(text)
	var row := Control.new()
	row.custom_minimum_size = Vector2(0, BUTTON.y)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	got_it_btn = _button(row, Data.s("tutorial.got_it"), Control.PRESET_BOTTOM_LEFT)
	got_it_btn.pressed.connect(func(): got_it.emit())
	skip_btn = _button(row, Data.s("tutorial.skip"), Control.PRESET_BOTTOM_RIGHT)
	skip_btn.pressed.connect(func(): skipped.emit())


## The name up to the first ":" is bold, like the start of the next-step strip.
func say(line: String, width: int, with_got_it: bool) -> void:
	var cut := line.find(":") + 1
	text.custom_minimum_size.x = width - get_theme_stylebox("panel").get_minimum_size().x
	text.text = "[b]%s[/b]%s" % [line.left(cut), line.substr(cut)]
	got_it_btn.visible = with_got_it


## A button drawn 18 px tall at the bottom of the bubble, with a touch area of UIKit.TOUCH that
## reaches up over the text.
func _button(row: Control, label: String, corner: LayoutPreset) -> Button:
	var touch := UIKit.button("", Vector2(TOUCH_W, UIKit.TOUCH))
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		touch.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	row.add_child(touch)
	var right := corner == Control.PRESET_BOTTOM_RIGHT
	touch.set_anchors_preset(corner)
	touch.offset_left = -TOUCH_W if right else 0
	touch.offset_right = 0 if right else TOUCH_W
	touch.offset_top = -UIKit.TOUCH
	touch.offset_bottom = 0
	var face := UIKit.button(label, BUTTON)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if right:  # "Skip tips" is the quiet one: muted words, no button around them
		for state in ["normal", "hover", "pressed"]:
			face.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		face.add_theme_color_override("font_color", UIKit.MUTED)
	touch.add_child(face)
	face.set_anchors_preset(corner)
	face.offset_left = -BUTTON.x if right else 0
	face.offset_right = 0 if right else BUTTON.x
	face.offset_top = -BUTTON.y
	face.offset_bottom = 0
	touch.button_down.connect(func(): face.modulate = Color(0.85, 0.85, 0.85))
	touch.button_up.connect(func(): face.modulate = Color.WHITE)
	return touch
