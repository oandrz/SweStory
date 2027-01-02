## Root of the game (scenes/main.tscn). Title -> Avatar creator -> Office Hub (GDD 6.1).
extends Control

var title_screen: Control
var hub: Hub
var quit_dialog: Control  # OIN-247: "Quit SWEStory?", asked by Android Back; null when closed

# OIN-265: one Back press must do one thing. Workaround for Godot issue 123454
# (https://github.com/godotengine/godot/issues/123454): on Android, Godot 4.7 sends
# NOTIFICATION_WM_GO_BACK_REQUEST from the activity's back callback AND from every Back key-down,
# so a key press arrives as 2 requests, and a held key as one more per key repeat. Measured on an
# API 36 emulator: tap = request, key down (+38 ms), key up, request (+0.04 ms after key up);
# held = key down, request, one request per repeat, request at release (+590 ms), key up.
# The system Back button and the back gesture send one request and no key events.
# So requests are grouped by key press (key down to key up): only the first one in a press acts.
# Requests with no key press around them always act. The callback's request comes before the key
# down, and the gap includes the time handle_back() took (it can save), so it can be long on a
# slow phone. A request that acted outside a press is therefore held for the next key down within
# BACK_REQUEST_BEFORE_KEY_MS, and each one is used by one key down only: two real presses close
# together still count as two. If the app loses focus mid-press the key up may never come, so
# focus out ends the press. Remove this once the Godot bug is fixed.
const BACK_REQUEST_BEFORE_KEY_MS := 500  # the callback's request can come this long before the key down
const BACK_REQUEST_AFTER_KEY_MS := 50  # the key's own request can come just after the key up
var _back_key_down := false
var _back_press_acted := false
var _back_key_up_ms := -100000
var _back_acted_ms := -100000
var _back_unclaimed := 0  # requests that acted outside a press, not yet matched to a key down


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UIKit.INK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	Game.game_started.connect(_show_hub)
	# Dev-only command-line helpers. They never run in release exports and never write
	# the player's save file.
	var args := OS.get_cmdline_user_args() if OS.is_debug_build() else PackedStringArray()
	if args.has("--shots") or args.has("--autoplay"):
		Game.saving_enabled = false
	var shots := args.find("--shots")
	if shots >= 0:
		var dev := DevShots.new()
		dev.out_dir = args[shots + 1]
		get_tree().root.add_child.call_deferred(dev)
		return
	if "--autoplay" in args:
		Game.new_game("Bot", {"skin": 0, "hair": 0, "shirt": 0})
		return
	_show_title()


## OIN-247: Android Back (the project setting quit_on_go_back is off). In the office it closes
## the open sheet, and does nothing while a card needs a choice. With nothing open, here or on
## the title screen, it asks before quitting. Back on that question keeps playing.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and back_request_acts(Time.get_ticks_msec()):
		handle_back()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_back_key_down = false  # OIN-265: the key up can be lost, and Back must not stay ignored


func _input(ev: InputEvent) -> void:
	var key := ev as InputEventKey
	if key != null and key.keycode == KEY_BACK and not key.echo:
		back_key(key.pressed, Time.get_ticks_msec())


## OIN-265: the Back key went down or up (repeats don't count). See the note at the top.
func back_key(pressed: bool, now_ms: int) -> void:
	if pressed:
		_back_key_down = true
		if now_ms - _back_acted_ms > BACK_REQUEST_BEFORE_KEY_MS:
			_back_unclaimed = 0
		_back_press_acted = _back_unclaimed > 0
		_back_unclaimed = maxi(_back_unclaimed - 1, 0)
	else:
		_back_key_down = false
		_back_key_up_ms = now_ms


## OIN-265: whether this Back request is the first of its press, so it should act.
func back_request_acts(now_ms: int) -> bool:
	var in_press := _back_key_down or now_ms - _back_key_up_ms <= BACK_REQUEST_AFTER_KEY_MS
	if in_press and _back_press_acted:
		return false
	if not in_press:
		_back_unclaimed += 1
	_back_press_acted = true
	_back_acted_ms = now_ms
	return true


func handle_back() -> void:
	if quit_dialog != null and is_instance_valid(quit_dialog):
		close_quit_dialog()
		return
	if hub != null and is_instance_valid(hub) and hub.handle_back() != "none":
		return
	ask_quit()


## Staying is the big button on top; tapping outside also stays. In a game it saves first, and
## says the progress is saved only when it is (QA: a killed app lost the day since the last save).
func ask_quit() -> void:
	var in_game := hub != null and is_instance_valid(hub)
	var saved := Game.save_game() if in_game else false
	if in_game:
		hub.auto_held = true  # the day doesn't play on behind the question
	quit_dialog = Control.new()
	quit_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(quit_dialog)
	var scrim := ColorRect.new()
	scrim.color = Color(0.17, 0.13, 0.21, 0.6)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			close_quit_dialog())
	quit_dialog.add_child(scrim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	quit_dialog.add_child(center)
	var panel := UIKit.panel()
	center.add_child(panel)
	var col := UIKit.vbox(6)
	panel.add_child(col)
	col.add_child(UIKit.label(Data.s("quit.title"), "LabelBold"))
	if in_game:
		col.add_child(UIKit.label(Data.s("quit.saved" if saved else "quit.not_saved"), "", 200))
	var stay := UIKit.button(Data.s("quit.stay"), Vector2(200, 44))
	stay.pressed.connect(close_quit_dialog)
	col.add_child(stay)
	var leave := UIKit.button(Data.s("quit.leave"), Vector2(200, 32))
	leave.pressed.connect(func(): get_tree().quit())
	col.add_child(leave)


func close_quit_dialog() -> void:
	if quit_dialog != null and is_instance_valid(quit_dialog):
		quit_dialog.queue_free()
	quit_dialog = null
	if hub != null and is_instance_valid(hub) and hub.auto_held:
		hub.auto_held = false
		hub._maybe_auto()


func _clear() -> void:
	for c in get_children():
		if c is ColorRect:
			continue
		c.queue_free()
	hub = null


func _show_title() -> void:
	_clear()
	Sound.start_music(true)
	Sound.dip_music_for({})  # leaving the game closes any card
	title_screen = _centered_column()
	var col: VBoxContainer = title_screen.get_child(0)
	var logo := UIKit.label(Data.s("title.name"), "LabelBold")
	logo.add_theme_color_override("font_color", UIKit.BUTTER)
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(logo)
	var sub := UIKit.label(Data.s("title.sub"), "LabelLight")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	col.add_child(UIKit.spacer(24))
	if Game.has_save():
		var cont := UIKit.button(Data.s("common.continue"), Vector2(160, 36))
		cont.pressed.connect(func():
			if not Game.continue_game():
				sub.text = Data.s("title.load_failed"))
		col.add_child(cont)
	var ng := UIKit.button(Data.s("title.new_game"), Vector2(160, 36))
	ng.pressed.connect(func():
		if Game.has_save():
			_confirm_overwrite()
		else:
			_show_avatar_creator())
	col.add_child(ng)
	col.add_child(UIKit.spacer(24))
	var v := UIKit.label(Data.s("title.version") % ProjectSettings.get_setting("application/config/version"), "LabelLight")
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(v)


func _centered_column() -> Control:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var col := UIKit.vbox(6)
	center.add_child(col)
	return center


func _confirm_overwrite() -> void:
	_clear()
	var c := _centered_column()
	var col: VBoxContainer = c.get_child(0)
	col.add_child(UIKit.label(Data.s("title.overwrite_1"), "LabelLight"))
	col.add_child(UIKit.label(Data.s("title.overwrite_2"), "LabelLight"))
	var yes := UIKit.button(Data.s("title.overwrite_yes"), Vector2(180, 36))
	yes.pressed.connect(_show_avatar_creator)
	col.add_child(yes)
	var no := UIKit.button(Data.s("title.overwrite_no"), Vector2(180, 36))
	no.pressed.connect(_show_title)
	col.add_child(no)


## Avatar creator (GDD 6.3). The layered avatar art is pending, so skin/hair/shirt are
## stored in the save and previewed as a tint on the player sprite.
func _show_avatar_creator() -> void:
	_clear()
	var c := _centered_column()
	var col: VBoxContainer = c.get_child(0)
	var avatar := {"skin": 0, "hair": 0, "shirt": 0}
	var shirts := [Color.WHITE, Color("a8e0ec"), Color("c6e07a"), Color("f7d774"), Color("ee9b8f"), Color("c77dab")]
	col.add_child(UIKit.label(Data.s("avatar.title"), "LabelLight"))
	var preview_holder := CenterContainer.new()
	preview_holder.custom_minimum_size = Vector2(160, 60)
	col.add_child(preview_holder)
	var preview := UIKit.portrait("player")
	preview_holder.add_child(preview)
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = Data.s("avatar.name_hint")
	name_edit.max_length = 12
	name_edit.custom_minimum_size = Vector2(180, 32)
	name_edit.text = Data.s("avatar.default_name")
	col.add_child(name_edit)
	for key in ["skin", "hair", "shirt"]:
		var count := 6 if key == "shirt" else 4
		var row := UIKit.hbox(4)
		var lbl := UIKit.label(Data.s("avatar." + key) % [1, count], "LabelLight")
		lbl.custom_minimum_size.x = 90
		var prev := UIKit.button("-", Vector2(36, 32))
		var next := UIKit.button("+", Vector2(36, 32))
		var change := func(dirn: int):
			avatar[key] = posmod(int(avatar[key]) + dirn, count)
			lbl.text = Data.s("avatar." + key) % [int(avatar[key]) + 1, count]
			preview.get_child(0).modulate = shirts[int(avatar.shirt)] if preview.get_child_count() > 0 else Color.WHITE
		prev.pressed.connect(change.bind(-1))
		next.pressed.connect(change.bind(1))
		row.add_child(prev)
		row.add_child(lbl)
		row.add_child(next)
		col.add_child(row)
	col.add_child(UIKit.spacer(8))
	var start := UIKit.button(Data.s("avatar.start"), Vector2(180, 36))
	start.pressed.connect(func():
		var n := name_edit.text.strip_edges()
		Tutorial.start_new_game()
		Game.new_game(n if n != "" else Data.s("avatar.default_name"), avatar))
	col.add_child(start)


func _show_hub() -> void:
	_clear()
	hub = Hub.new()
	add_child(hub)
	hub.quit_to_title.connect(_show_title)
