## Send feedback (OIN-164), opened from the Menu. Three pages on one full-screen sheet:
## 1. write: the message, and whether to add the log and the save;
## 2. review: the whole report, the same string that is sent, with one button that says what
##    happens next;
## 3. done: how to finish on the form, copy again, open again, and the link.
## Nothing is copied, opened or sent before the player taps that button, and Cancel or Back
## change nothing. The only step that lets a report out is send_to_form().
class_name FeedbackSheet
extends Control

signal closed

const PANEL_W := 262
const INNER_W := 248
const MESSAGE_H := 96
const TEXT_SIZE := 8  # the readable font, in viewport pixels

## The report leaves the game here and nowhere else: change this to change where reports go.
## Tests swap in a stub through `deliver`.
var deliver: Callable = send_to_form
## Tests only: a made-up on-screen keyboard height in viewport pixels. -1 reads the real one.
var keyboard_override := -1.0
var page := "write"
var message_text := ""
var include_log := true
var include_save := true
## The report on the review and done pages: exactly what the preview shows and what is sent.
var report := ""
var opened_form := true
var message_box: TextEdit
var preview: Label
var next_btn: Button
var agree_btn: Button
var panel: PanelContainer
var scroll: ScrollContainer
var body: VBoxContainer
var footer: VBoxContainer
var _title_box: VBoxContainer
var _keyboard := 0.0

static var _font: Font


## The button is hidden until data/feedback.json has a form link.
static func available() -> bool:
	return form_url() != ""


static func form_url() -> String:
	return String(Data.feedback.get("form_url", "")).strip_edges()


## Copies the report and opens the form in the browser. The game never posts anything itself,
## and the report is not put in the web address. False if no browser opened.
static func send_to_form(text: String, url: String) -> bool:
	DisplayServer.clipboard_set(text)
	return OS.shell_open(url) == OK


## A font with every character a save or a typed message can hold. Desk 9 has no quotes,
## brackets or braces, so the report would be unreadable in it.
static func readable_font() -> Font:
	if _font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Roboto Mono", "Droid Sans Mono", "DejaVu Sans Mono", "Menlo", "Consolas", "monospace"])
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		f.hinting = TextServer.HINTING_NORMAL
		f.fallbacks = [ThemeDB.fallback_font]
		_font = f
	return _font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP  # the hub under it takes no taps
	var scrim := UIKit.color_rect(Color(0.17, 0.13, 0.21, 0.6), Vector2.ZERO)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	add_child(panel)
	var outer := UIKit.vbox(4)
	panel.add_child(outer)
	_title_box = UIKit.vbox(2)
	outer.add_child(_title_box)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	body = UIKit.vbox(4)
	body.custom_minimum_size.x = INNER_W
	scroll.add_child(body)
	footer = UIKit.vbox(2)
	outer.add_child(footer)
	get_viewport().size_changed.connect(_layout)
	UIKit.on_fitted(_layout)
	set_process(false)
	show_page("write")
	UIKit.sound("card")


## The real inputs: the running game's save, its log and Data.feedback's limits.
func build_report() -> String:
	var limits: Dictionary = Data.feedback
	var sim := Game.sim
	var player_name := String(sim.st.player.name) if sim != null and not sim.st.is_empty() else ""
	var log_part := ""
	if include_log:
		var steps: Array = sim.log_lines if sim != null else []
		var keep := int(limits.get("steps_kept", 20))
		log_part = FeedbackReport.log_text(Game.play_log.opens if Game.play_log else [], Game.play_log.errors() if Game.play_log else [],
			steps.slice(maxi(0, steps.size() - keep)), player_name, _private_dirs(), limits)
	var save_part := FeedbackReport.scrub_save(Game.export_save(), player_name) if include_save else ""
	return FeedbackReport.build(message_text.left(int(limits.get("message_max_chars", 1000))), _version_line(), log_part, save_part)


func show_page(p: String) -> void:
	page = p
	for box in [_title_box, body, footer]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	message_box = null
	preview = null
	next_btn = null
	agree_btn = null
	match p:
		"write": _write_page()
		"review": _review_page()
		"done": _done_page()
	UIKit.pass_drags(body)
	_layout()
	scroll.scroll_vertical = 0


func close() -> void:
	closed.emit()
	queue_free()


# =====================================================================================
# Pages
# =====================================================================================
func _write_page() -> void:
	_title(Data.s("feedback.title"))
	_wrap(Data.s("feedback.intro"))
	var max_chars := int(Data.feedback.get("message_max_chars", 1000))
	message_box = TextEdit.new()
	message_box.custom_minimum_size = Vector2(INNER_W, MESSAGE_H)
	message_box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	message_box.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_box.placeholder_text = Data.s("feedback.placeholder")
	message_box.add_theme_font_override("font", readable_font())
	message_box.add_theme_font_size_override("font_size", TEXT_SIZE + 1)
	message_box.text = message_text
	body.add_child(message_box)
	var count := _muted("")
	var need := _muted(Data.s("feedback.need_message"))
	var update := func():
		if message_box.text.length() > max_chars:
			message_box.text = message_box.text.left(max_chars)
			message_box.set_caret_line(message_box.get_line_count() - 1)
			message_box.set_caret_column(message_box.get_line(message_box.get_line_count() - 1).length())
		message_text = message_box.text
		count.text = Data.s("feedback.count") % [message_text.length(), max_chars]
		var empty := message_text.strip_edges() == ""
		need.visible = empty
		if next_btn != null:
			next_btn.disabled = empty
	message_box.text_changed.connect(update)
	message_box.focus_entered.connect(func(): set_process(true))
	message_box.focus_exited.connect(func():
		set_process(false)
		_set_keyboard(0.0))
	_toggle(Data.s("feedback.include_log"), Data.s("feedback.log_hint"), include_log, func(on): include_log = on)
	_toggle(Data.s("feedback.include_save"), Data.s("feedback.save_hint"), include_save, func(on): include_save = on)
	next_btn = _button(Data.s("feedback.next"), func():
		report = build_report()
		show_page("review"), footer)
	_button(Data.s("feedback.cancel"), close, footer)
	update.call()


func _review_page() -> void:
	_title(Data.s("feedback.review_title"))
	_wrap(Data.s("feedback.review_intro"))
	var box := UIKit.panel("PanelSelected")
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE  # a panel stops touches by default, and then swipes can't scroll
	preview = Label.new()
	preview.text = report
	preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview.custom_minimum_size.x = INNER_W - 8
	preview.add_theme_font_override("font", readable_font())
	preview.add_theme_font_size_override("font_size", TEXT_SIZE)
	preview.add_theme_color_override("font_color", UIKit.INK)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE  # drags scroll the page
	box.add_child(preview)
	body.add_child(box)
	var size := UIKit.label(Data.s("feedback.size") % report.length(), "", INNER_W)
	size.add_theme_color_override("font_color", UIKit.MUTED)
	footer.add_child(size)
	var hint := UIKit.label(Data.s("feedback.agree_hint"), "", INNER_W)
	footer.add_child(hint)
	agree_btn = _button(Data.s("feedback.agree"), func():
		opened_form = deliver.call(report, form_url())
		show_page("done"), footer)
	var row := UIKit.hbox(4)
	for b in [[Data.s("feedback.back"), func(): show_page("write")], [Data.s("feedback.cancel"), close]]:
		var btn := UIKit.button(b[0], Vector2((INNER_W - 4) / 2, 36))
		btn.pressed.connect(b[1])
		row.add_child(btn)
	footer.add_child(row)


func _done_page() -> void:
	_title(Data.s("feedback.done_title"))
	_wrap(Data.s("feedback.done_text") if opened_form else Data.s("feedback.no_browser"))
	if opened_form:
		_wrap(Data.s("feedback.link"))
	var link := UIKit.label(form_url(), "", INNER_W)  # the bold face draws "m" as a block
	link.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	body.add_child(link)
	var copy := _button(Data.s("feedback.copy_again"), func(): pass, body)
	copy.pressed.connect(func():
		DisplayServer.clipboard_set(report)  # the player already agreed to this report
		copy.text = Data.s("feedback.copied"))
	_button(Data.s("feedback.open_again"), func():
		opened_form = deliver.call(report, form_url())
		show_page("done"), body)
	_button(Data.s("feedback.close"), close, footer)


# =====================================================================================
# Layout: the panel fills the screen above the safe area and the on-screen keyboard
# =====================================================================================
func _process(_dt: float) -> void:
	# Only while the message box has focus, to follow the keyboard as it slides.
	_set_keyboard(_keyboard_height())


func _keyboard_height() -> float:
	if keyboard_override >= 0.0:
		return keyboard_override
	var px := float(DisplayServer.virtual_keyboard_get_height())
	if px <= 0.0:
		return 0.0
	return ceilf(px / maxf(get_tree().root.get_final_transform().get_scale().y, 0.01))


func _set_keyboard(h: float) -> void:
	if h != _keyboard:
		_keyboard = h
		_layout()


func _layout() -> void:
	if not is_instance_valid(panel):
		return
	if keyboard_override >= 0.0:
		_keyboard = keyboard_override
	var vp := get_viewport_rect().size
	var safe := UIKit.safe_margins()
	var top := 6.0 + safe.y
	var bottom := vp.y - 6.0 - maxf(safe.w, _keyboard)
	panel.position = Vector2(floorf((vp.x - PANEL_W) / 2.0), top)
	panel.size = Vector2(PANEL_W, maxf(bottom - top, 0.0))
	if message_box != null and _keyboard > 0.0:
		scroll.ensure_control_visible.call_deferred(message_box)


# =====================================================================================
# Building blocks
# =====================================================================================
func _title(t: String) -> void:
	_title_box.add_child(UIKit.label(t, "LabelBold", INNER_W))


func _wrap(t: String) -> Label:
	var l := UIKit.label(t, "", INNER_W)
	body.add_child(l)
	return l


func _muted(t: String) -> Label:
	var l := _wrap(t)
	l.add_theme_color_override("font_color", UIKit.MUTED)
	return l


func _button(t: String, cb: Callable, box: VBoxContainer) -> Button:
	var b := UIKit.button(t, Vector2(INNER_W, 36))
	b.pressed.connect(cb)
	box.add_child(b)
	return b


func _toggle(t: String, hint: String, on: bool, cb: Callable) -> void:
	var c := CheckButton.new()
	c.text = t
	c.custom_minimum_size = Vector2(INNER_W, 32)
	c.button_pressed = on
	c.focus_mode = Control.FOCUS_NONE
	UIKit.tap_sound(c)
	c.toggled.connect(cb)
	body.add_child(c)
	_muted(hint)


func _version_line() -> String:
	return "%s, %s, %s" % [ProjectSettings.get_setting("application/config/version", "?"), OS.get_name(),
		"debug build" if OS.is_debug_build() else "release build"]


## Folders whose path can contain the player's user name, longest first so the most specific
## one is replaced.
func _private_dirs() -> Array:
	var dirs: Array = []
	for d in [OS.get_user_data_dir(), OS.get_data_dir(), OS.get_config_dir(), OS.get_cache_dir(),
			OS.get_executable_path().get_base_dir(), ProjectSettings.globalize_path("res://").trim_suffix("/"),
			OS.get_environment("HOME"), OS.get_environment("USERPROFILE")]:
		if String(d).length() > 1 and not dirs.has(d):
			dirs.append(d)
	dirs.sort_custom(func(a, b): return String(a).length() > String(b).length())
	return dirs
