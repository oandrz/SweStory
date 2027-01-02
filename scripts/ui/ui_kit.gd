## Small helpers for building the UI in code with the art pack theme (GDD 6.0, 6.4).
class_name UIKit
extends RefCounted

const INK := Color("2b2135")
const DUSK := Color("4a3a52")
const MUTED := Color("7a6e7f")
const CREAM := Color("f4ece1")
const CORAL := Color("d9614c")
const AMBER := Color("f2a541")
const BUTTER := Color("f7d774")
const TEAL := Color("3f7471")
const GREEN := Color("4c7d4a")
const BLUE := Color("3a5a9e")
const TOUCH := 32  # minimum touch target, logical px

const ICON_FILES := {
	"money": "res://art/ui/icons/icon_money_16.png", "coin": "res://art/ui/icons/icon_money_16.png",
	"energy": "res://art/ui/icons/icon_energy_16.png", "calendar": "res://art/ui/icons/icon_calendar_16.png",
	"code": "res://art/ui/icons/icon_code_16.png", "social": "res://art/ui/icons/icon_social_16.png",
	"heart": "res://art/ui/icons/icon_heart_16.png", "star": "res://art/ui/icons/icon_star_16.png",
	"pager": "res://art/ui/icons/icon_energy_16.png", "tooth": "res://art/ui/icons/icon_calendar_16.png",
	"check": "res://art/ui/chips/chip_done_11x9.png", "stress": "res://art/ui/icons/icon_heart_16.png",
}

# Placeholder portraits until the 48x48 portrait set lands (GDD 7.1 art list): a 3x crop of
# the head from the character sheets, tinted per NPC.
const PORTRAIT_SHEETS := {
	"player": ["char_player", Color.WHITE], "marisol": ["char_coworker_a", Color.WHITE],
	"benji": ["char_coworker_b", Color.WHITE], "odessa": ["char_coworker_c", Color.WHITE],
	"rin": ["char_coworker_b", Color("c6e07a")], "theo": ["char_coworker_c", Color("a8e0ec")],
	"callum": ["char_coworker_a", Color("ee9b8f")], "newhire": ["char_player", Color("f7d774")],
	"recruiter": ["char_coworker_c", Color("c77dab")],
}


static func label(text: String, variation := "", wrap_width := 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if wrap_width > 0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = wrap_width
	return l


## Rich text with [i:icon] tags turned into inline icons.
static func rich(text: String, width: float, color := INK) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.custom_minimum_size.x = width
	r.add_theme_color_override("default_color", color)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.text = icon_bbcode(text)
	return r


static func icon_bbcode(text: String) -> String:
	var re := RegEx.create_from_string("\\[i:([a-z_]+)\\]")
	var out := text
	for m in re.search_all(text):
		var path: String = ICON_FILES.get(m.get_string(1), "")
		out = out.replace(m.get_string(0), "[img=11x11]%s[/img]" % path if path != "" else "")
	return out


static func button(text: String, min_size := Vector2(0, TOUCH), variation := "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.theme_type_variation = variation
	b.focus_mode = Control.FOCUS_NONE
	tap_sound(b)
	return b


## Makes a button play the tap sound. button() does this; call it for other kinds of button.
static func tap_sound(b: BaseButton) -> void:
	b.pressed.connect(sound.bind("tap"))


## Asks the Sound autoload for a sound from data/audio.json. Looked up by path, like Screen:
## a tool started with --script is compiled before the autoload names exist.
static func sound(id: String) -> void:
	var player := _sound_player()
	if player != null:
		player.request(id)


## The same for an action's own sound, which replaces the tap of the button that started it.
static func action_sound(action: String) -> void:
	var player := _sound_player()
	if player != null:
		player.request_action(action)


static func _sound_player() -> SoundPlayer:
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Sound") as SoundPlayer


## Lets drags that start on buttons under `root` reach their ScrollContainer (OIN-39,
## OIN-42). Button's default STOP filter swallows the press, so a swipe on a button
## doesn't scroll the list. A plain tap still presses the button. Only use this inside
## scrollable content whose ancestors don't handle clicks themselves.
static func pass_drags(root: Node) -> void:
	for c in root.get_children():
		if c is BaseButton:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
		pass_drags(c)


static func panel(variation := "") -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	return p


## x/y/z/w = left/top/right/bottom safe-area insets in viewport pixels (GDD 6.0). The
## maths is ScreenFit.safe_insets(), which tests call with a made-up cutout.
static func safe_margins() -> Vector4:
	var root := (Engine.get_main_loop() as SceneTree).root
	var fitter := root.get_node_or_null("Screen") as ScreenFit
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if fitter != null and fitter.safe_area_override.has_area():
		safe = fitter.safe_area_override
	elif safe.size.x <= 0 or OS.has_feature("pc") or DisplayServer.window_get_size().x <= 0:
		return Vector4.ZERO
	return ScreenFit.safe_insets(safe, root.get_final_transform(), root.get_visible_rect().size)


## Calls `f` after every screen re-fit (ScreenFit.fitted), if the Screen autoload is running.
## The connection goes away with the object that owns `f`.
static func on_fitted(f: Callable) -> void:
	var fitter := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Screen") as ScreenFit
	if fitter != null:
		fitter.fitted.connect(f)


static func vbox(sep := 2) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep := 4) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func bar(variation: String, value: float, size := Vector2(40, 7)) -> ProgressBar:
	var b := ProgressBar.new()
	b.theme_type_variation = variation
	b.show_percentage = false
	b.custom_minimum_size = size
	b.max_value = 100
	b.value = value
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


static func icon(name: String) -> TextureRect:
	var t := TextureRect.new()
	var path: String = ICON_FILES.get(name, "")
	if path != "":
		t.texture = load(path)
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


static func color_rect(c: Color, size: Vector2) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.custom_minimum_size = size
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func spacer(h := 4.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func portrait(id: String) -> Control:
	var frame := PanelContainer.new()
	frame.theme_type_variation = "PanelDark"
	frame.custom_minimum_size = Vector2(48, 48)
	if PORTRAIT_SHEETS.has(id):
		var sheet: Array = PORTRAIT_SHEETS[id]
		var at := AtlasTexture.new()
		at.atlas = load(_char_path(sheet[0]))
		at.region = Rect2(0, 0, 16, 15)
		var t := TextureRect.new()
		t.texture = at
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.custom_minimum_size = Vector2(42, 40)
		t.modulate = sheet[1]
		t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		frame.add_child(t)
	elif id == "null":
		frame.add_child(CatSprite.new())
	elif id == "pager":
		var ic := icon("energy")
		ic.custom_minimum_size = Vector2(40, 40)
		frame.add_child(ic)
	else:
		var l := label("?", "LabelLight")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		frame.add_child(l)
	return frame


static func _char_path(name: String) -> String:
	return "res://art/characters/%s_64x120.png" % name


static func signed(v: float, decimals := 0) -> String:
	var s := ("%." + str(decimals) + "f") % absf(v)
	return ("+" if v >= 0 else "-") + s


## A line with a number in it: `key` for exactly one, `key` + "_plural" for any other number.
## `args` fills the line in when it holds more than the number.
static func count(key: String, n: int, args: Array = []) -> String:
	return Data.s(key if n == 1 else key + "_plural") % (args if not args.is_empty() else [n])


## How wide a text is in the game's font.
static func text_width(text: String) -> float:
	var theme := ThemeDB.get_project_theme()
	return theme.default_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, theme.default_font_size).x


## Joins short texts with two spaces, and starts a new line where the next one wouldn't fit.
static func wrap_parts(parts: Array, width: float) -> String:
	var lines: Array = []
	for part: String in parts:
		if not lines.is_empty() and text_width(lines[-1] + "  " + part) <= width:
			lines[-1] += "  " + part
		else:
			lines.append(part)
	return "\n".join(lines)


## What changed, as "Energy -52  Stress +4". `limit` keeps only the first few (0 = all).
static func delta_line(deltas: Dictionary, limit := 0) -> String:
	var parts: Array = []
	for k in ["energy", "stress", "money", "rep", "clout", "debt", "xp"]:
		if deltas.has(k) and absf(float(deltas[k])) >= 0.5:
			var v := float(deltas[k])
			if k == "money":
				parts.append(("+" if v >= 0 else "-") + Data.money(absf(v)))
			else:
				parts.append("%s %s" % [Data.s("deltas." + k), signed(v)])
	return "  ".join(parts.slice(0, limit) if limit > 0 else parts)
