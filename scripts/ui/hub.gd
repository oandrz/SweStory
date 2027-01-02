## Office Hub (GDD 6.2): top bar, stat strip, office scene, banners, active task card and
## the action tray. Sim modals and UI sheets are drawn by ModalLayer on top.
class_name Hub
extends Control

signal quit_to_title
signal next_step_tapped

const TRAY_BTN := Vector2(84, 48)
const LONG_PRESS := 0.4
## Warning banners move to the bottom of the office band when it has this much spare
## height, so they don't cover the wall and its build light (OIN-108). There they stack on top
## of the next-step strip.
const BANNERS_BOTTOM_EXTRA := 32 + NEXT_SIZE_Y
const TOASTS_TOP := 58
const BELOW_TOASTS := 84  # for what shows over the office without covering a toast
const NEXT_SIZE_Y := 14  # the strip as drawn. Its touch area is UIKit.TOUCH tall, up over the office floor

var sim: Sim
var calendar_label: Label
var pips: Array = []
var menu_btn: Button
var e_bar: ProgressBar
var s_bar: ProgressBar
var money_label: Label
var rep_label: Label
var column: VBoxContainer  # the centred 266 px play column
var office_clip: Control
var office: OfficeView
var banners: VBoxContainer
var banners_at_bottom := false
var next_btn: Button  # the next-step strip (OIN-177): the touch area, with the drawn panel at its bottom
var next_panel: PanelContainer
var next_lead: Label  # the bold start, "Next:"
var next_label: Label
var next_step := {}  # Sim.next_promotion_step(), as shown
var _settled_step := {}  # the step last shown with no card open, for the "Nice!" toast. Never saved
var task_card: Button
var task_title: Label
var task_bar: ProgressBar
var task_pts: Label
var tray_grid: GridContainer
var auto_btn: Button
var more_btn: Button
var toast_panel: PanelContainer
var toast_label: Label
var tooltip: PanelContainer
var tooltip_label: Label
var modals: ModalLayer
var tutorial: Tutorial  # the first-day tips (OIN-180), on top of the modals
var auto_on := false
var auto_held := false  # OIN-247: Main's quit question is open, so Auto waits
const AUTO_NO_REPEAT := ["learn"]  # day actions Auto can't repeat (they open a picker)
var _toasts: Array = []
var _toast_busy := false
var _toast_on_top := ""
var _press_time := 0.0
var _taps: Array = []
var _auto_pending := false
var _debug_hotspot: Control  # debug builds: catches calendar taps above the modal scrim


func _ready() -> void:
	sim = Game.sim
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	Game.sim_changed.connect(refresh)
	Game.toast.connect(_queue_toast)
	get_viewport().size_changed.connect(_on_viewport_resized)
	UIKit.on_fitted(_on_viewport_resized)
	Sound.start_music()
	refresh()
	if OS.is_debug_build() and "--autoplay" in OS.get_cmdline_user_args():
		var dbg := DebugMenu.new(self)
		add_child(dbg)
		var args := OS.get_cmdline_user_args()
		var i := args.find("--days")
		dbg.quit_when_done = true
		dbg.start_autoplay(int(args[i + 1]) if i >= 0 and i + 1 < args.size() else 120)
		dbg.visible = false


# =====================================================================================
# Build
# =====================================================================================
func _build() -> void:
	var safe := _safe_margins()
	# A 270 px column centred on screen; extra width shows the backdrop (GDD 6.0).
	var root := UIKit.vbox(4)
	column = root
	add_child(root)
	root.anchor_left = 0.5
	root.anchor_right = 0.5
	root.anchor_top = 0.0
	root.anchor_bottom = 1.0
	root.offset_left = -133
	root.offset_right = 133
	_apply_safe_insets()

	# 1. Top bar (24): calendar, block pips, menu.
	var top := UIKit.panel()
	top.custom_minimum_size.y = 24
	root.add_child(top)
	var th := UIKit.hbox(4)
	top.add_child(th)
	calendar_label = UIKit.label("")
	calendar_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	calendar_label.mouse_filter = Control.MOUSE_FILTER_STOP
	calendar_label.gui_input.connect(_on_calendar_input)
	th.add_child(calendar_label)
	var pip_box := UIKit.hbox(2)
	pip_box.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in 4:
		var p := UIKit.color_rect(UIKit.MUTED, Vector2(6, 6))
		p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pips.append(p)
		pip_box.add_child(p)
	th.add_child(pip_box)
	menu_btn = UIKit.button(Data.s("hub.menu"), Vector2(44, 18))
	menu_btn.pressed.connect(func(): modals.open_sheet("menu"))
	th.add_child(menu_btn)

	# 2. Stat strip (24): Energy, Stress (notches at 60/80), money, Reputation.
	var stats := UIKit.panel("PanelDark")
	stats.custom_minimum_size.y = 24
	root.add_child(stats)
	var sh := UIKit.hbox(3)
	stats.add_child(sh)
	var e_label := UIKit.label(Data.s("hub.stat_energy"), "LabelLight")
	sh.add_child(_stat_tap(e_label, "energy"))
	e_bar = UIKit.bar("BarEnergy", 100, Vector2(38, 7))
	sh.add_child(_stat_tap(e_bar, "energy"))
	var s_label := UIKit.label(Data.s("hub.stat_stress"), "LabelLight")
	sh.add_child(_stat_tap(s_label, "stress"))
	s_bar = UIKit.bar("BarSocial", 10, Vector2(38, 7))
	for notch in [60, 80]:
		var n := UIKit.color_rect(UIKit.INK, Vector2(1, 7))
		n.position = Vector2(38 * notch / 100.0, 0)
		s_bar.add_child(n)
	sh.add_child(_stat_tap(s_bar, "stress"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(sp)
	money_label = UIKit.label("", "LabelLight")
	sh.add_child(_stat_tap(money_label, "money"))
	sh.add_child(_stat_tap(UIKit.icon("rep"), "rep"))
	rep_label = UIKit.label("", "LabelLight")
	sh.add_child(_stat_tap(rep_label, "rep"))

	# 3. Office scene (>= 224, grows on tall screens).
	office_clip = Control.new()
	office_clip.clip_contents = true
	office_clip.custom_minimum_size = Vector2(256, 200)
	office_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	office_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(office_clip)
	var floor_bg := ColorRect.new()
	floor_bg.color = Color("5a3b2e")
	floor_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	floor_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	office_clip.add_child(floor_bg)
	office = OfficeView.new()
	office_clip.add_child(office)
	banners = UIKit.vbox(1)
	banners.mouse_filter = Control.MOUSE_FILTER_IGNORE
	office_clip.add_child(banners)
	_place_banners(false)
	_build_next_step()
	office_clip.resized.connect(_layout_office)

	# 4. Active task card (40).
	task_card = UIKit.button("", Vector2(0, 40))
	task_card.pressed.connect(func():
		tutorial.anchor_tapped("hub.task_card")
		modals.open_sheet("tasks"))
	root.add_child(task_card)
	var tc := UIKit.vbox(1)
	tc.set_anchors_preset(Control.PRESET_FULL_RECT)
	tc.offset_left = 6
	tc.offset_right = -6
	tc.offset_top = 4
	tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	task_card.add_child(tc)
	task_title = UIKit.label("")
	task_title.clip_text = true
	task_title.custom_minimum_size.x = 240
	tc.add_child(task_title)
	var trow := UIKit.hbox(4)
	trow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tc.add_child(trow)
	task_bar = UIKit.bar("BarProgress", 0, Vector2(130, 7))
	trow.add_child(task_bar)
	task_pts = UIKit.label("")
	trow.add_child(task_pts)

	# 5. Action tray (136): 2 rows of 3 buttons, then Auto and More.
	var tray := UIKit.vbox(4)
	tray.custom_minimum_size.y = 136
	root.add_child(tray)
	tray_grid = GridContainer.new()
	tray_grid.columns = 3
	tray_grid.add_theme_constant_override("h_separation", 4)
	tray_grid.add_theme_constant_override("v_separation", 4)
	tray_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tray.add_child(tray_grid)
	var bottom := UIKit.hbox(4)
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	tray.add_child(bottom)
	auto_btn = UIKit.button(Data.s("hub.auto"), Vector2(126, 32))
	auto_btn.toggle_mode = true
	auto_btn.toggled.connect(func(on):
		auto_on = on
		_maybe_auto())
	bottom.add_child(auto_btn)
	more_btn = UIKit.button(Data.s("hub.more"), Vector2(126, 32))
	more_btn.pressed.connect(func(): modals.open_sheet("more"))
	bottom.add_child(more_btn)

	# Overlays: toast, tooltip, modal layer.
	toast_panel = UIKit.panel("PanelSelected")
	toast_panel.visible = false
	toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_panel.position = Vector2(10, TOASTS_TOP + safe.y)
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_label = UIKit.label("", "", 240)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_panel.add_child(toast_label)
	add_child(toast_panel)

	tutorial = Tutorial.new(self)
	tutorial.register_anchor("hub.stat.energy", [e_label, e_bar])
	tutorial.register_anchor("hub.stat.stress", [s_label, s_bar])
	tutorial.register_anchor("hub.task_card", [task_card])
	tutorial.register_anchor("hub.next_step", [next_panel])
	next_step_tapped.connect(tutorial.anchor_tapped.bind("hub.next_step"))
	modals = ModalLayer.new(self)
	modals.sheet_changed.connect(tutorial.update_soon)
	modals.child_exiting_tree.connect(func(_form: Node): tutorial.update_soon())  # the feedback form closed
	add_child(modals)
	add_child(tutorial)
	if OS.is_debug_build():
		# The modal scrim covers the calendar, so mirror it with an invisible hotspot above
		# the scrim while a modal or sheet is open (QA OIN-24 B6).
		_debug_hotspot = Control.new()
		_debug_hotspot.mouse_filter = Control.MOUSE_FILTER_STOP
		_debug_hotspot.visible = false
		_debug_hotspot.gui_input.connect(_on_calendar_input)
		add_child(_debug_hotspot)
	set_process(_debug_hotspot != null)

	tooltip = UIKit.panel()
	tooltip.visible = false
	tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip_label = UIKit.label("", "", 170)
	tooltip.add_child(tooltip_label)
	add_child(tooltip)


## The next-step strip: one line pinned to the bottom of the office band, on top of the task card.
func _build_next_step() -> void:
	next_btn = UIKit.button("", Vector2(OfficeView.W, UIKit.TOUCH))
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		next_btn.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	office_clip.add_child(next_btn)
	_pin_to_bottom(next_btn, UIKit.TOUCH)
	next_panel = UIKit.panel()
	# The normal cream panel, with its padding cut down to what a 14 px line has room for.
	var box: StyleBox = get_theme_stylebox("panel", "PanelContainer").duplicate()
	box.content_margin_top = 1
	box.content_margin_bottom = 0
	next_panel.add_theme_stylebox_override("panel", box)
	next_panel.custom_minimum_size = Vector2(OfficeView.W, NEXT_SIZE_Y)
	next_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	next_btn.add_child(next_panel)
	_pin_to_bottom(next_panel, NEXT_SIZE_Y)
	var row := UIKit.hbox(3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	next_panel.add_child(row)
	var star := UIKit.icon("star")
	star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	star.custom_minimum_size = Vector2(11, 11)
	row.add_child(star)
	next_lead = UIKit.label("", "LabelBold")
	row.add_child(next_lead)
	next_label = UIKit.label("")
	row.add_child(next_label)
	next_btn.button_down.connect(func():
		_press_time = Time.get_ticks_msec() / 1000.0
		next_panel.modulate = Color(0.85, 0.85, 0.85))
	next_btn.button_up.connect(func(): next_panel.modulate = Color.WHITE)
	next_btn.pressed.connect(func():
		if Time.get_ticks_msec() / 1000.0 - _press_time >= LONG_PRESS and next_step.how != "":
			show_tooltip(next_step.how, next_panel.get_global_rect().get_center())
		else:
			_tap_next_step())


## As wide as the office scene, centred on its parent's bottom edge. Set by hand: the parent has no
## size yet while the hub is being built, so the layout presets would place it wrong.
func _pin_to_bottom(c: Control, height: int) -> void:
	c.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	c.offset_left = -OfficeView.W / 2.0
	c.offset_right = OfficeView.W / 2.0
	c.offset_top = -height
	c.offset_bottom = 0


func _safe_margins() -> Vector4:
	return UIKit.safe_margins()


func _stat_tap(c: Control, stat: String) -> Control:
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			show_tooltip(_stat_tip(stat), c.get_global_rect().get_center()))
	return c


func _stat_tip(stat: String) -> String:
	match stat:
		"energy": return Data.s("hub.tip_energy") % int(sim.energy())
		"stress": return Data.s("hub.tip_stress") % int(sim.stress())
		"money": return Data.s("hub.tip_money") % [Data.money(sim.money()), Data.money(sim.weekly_expenses())]
		"rep": return Data.s("hub.tip_rep") % [int(sim.rep()), sim.employer().get("name", Data.s("hub.last_job"))]
	return ""


## Rotation, folding/unfolding and split-screen resize the window while the game runs
## (OIN-37). Anchored controls follow by themselves; explicitly placed ones are re-placed
## here. ModalLayer re-places its own panel and ribbon. Also runs on Screen.fitted, which
## covers a scale change that keeps the viewport size (the insets still change, OIN-88).
func _on_viewport_resized() -> void:
	_apply_safe_insets()
	_layout_office()
	if toast_panel != null and toast_panel.visible:
		_center_toast()


## The safe area changes with the screen (e.g. a foldable's cover vs. inner display).
func _apply_safe_insets() -> void:
	var safe := _safe_margins()
	column.offset_top = 4 + safe.y
	column.offset_bottom = -(8 + safe.w)
	if toast_panel != null:
		toast_panel.position.y = TOASTS_TOP + safe.y


func _center_toast() -> void:
	toast_panel.position.x = floorf((get_viewport_rect().size.x - toast_panel.size.x) / 2.0)


## The scene sits at the top of its band, centred across; OfficeView fills the rest of the
## band with floor (and a lounge when it fits). Runs on every refresh, so it only changes
## things when the band's size did (OIN-108).
func _layout_office() -> void:
	if office == null or office_clip == null:
		return
	var sz := office_clip.size
	office.position = Vector2(floorf((sz.x - OfficeView.W) / 2.0), 0)
	office.set_area(sz.y)
	var bottom := sz.y - OfficeView.H >= BANNERS_BOTTOM_EXTRA
	if bottom != banners_at_bottom:
		_place_banners(bottom)


## Pins the banner stack to the top edge of the office band, or to the next-step strip at its
## bottom. There it grows upwards, so it stays flush with the strip whatever the number of banners.
func _place_banners(bottom: bool) -> void:
	banners_at_bottom = bottom
	# Zero-height rect on the edge; the stack's minimum size sets its height either way.
	banners.set_anchors_preset(Control.PRESET_BOTTOM_WIDE if bottom else Control.PRESET_TOP_WIDE)
	banners.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	banners.offset_left = 0
	banners.offset_right = 0
	banners.offset_top = -NEXT_SIZE_Y if bottom else 0
	banners.offset_bottom = banners.offset_top


# =====================================================================================
# Refresh
# =====================================================================================
func refresh() -> void:
	if sim == null or sim.st.is_empty():
		return
	calendar_label.text = sim.calendar_label()
	if not sim.employed():
		calendar_label.text = Data.s("hub.calendar_unemployed") % maxi(1, int(sim.st.employment.unemployed_weeks))
	var blk := int(sim.st.block)
	for i in 4:
		pips[i].color = UIKit.BUTTER if i == blk and not sim.st.stage.begins_with("weekend") else (UIKit.TEAL if i < blk else UIKit.MUTED)
	menu_btn.text = Data.s("hub.menu_offer" if sim.st.job_market.offer != null else "hub.menu")
	e_bar.value = sim.energy()
	s_bar.value = sim.stress()
	money_label.text = Data.money(sim.money())
	money_label.add_theme_color_override("font_color", UIKit.CORAL if sim.overdrawn() else UIKit.CREAM)
	rep_label.text = str(int(sim.rep()))
	_refresh_banners()
	_refresh_next_step()
	_refresh_task_card()
	_refresh_tray()
	office.update_state(sim)
	_layout_office()
	modals.sync()
	tutorial.update_soon()
	_maybe_auto()


func _refresh_banners() -> void:
	for c in banners.get_children():
		c.queue_free()
	var list: Array = []
	if sim.overdrawn():
		list.append([Data.s("hub.banner_overdrawn"), UIKit.CORAL])
	var pip := sim.pip_banner()
	if pip != "":
		list.append([pip, UIKit.CORAL])
	if sim.on_call():
		list.append([Data.s("hub.banner_oncall"), UIKit.AMBER])
	for b in list.slice(0, 2):
		var p := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = b[1]
		sb.content_margin_left = 4
		p.add_theme_stylebox_override("panel", sb)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.custom_minimum_size.y = 12
		p.add_child(UIKit.rich(b[0], 240, UIKit.INK))
		banners.add_child(p)


func _refresh_next_step() -> void:
	next_step = sim.next_promotion_step()
	_write_next_step(next_step.text)
	# Compared only between moments with no card open, so the toast isn't lost behind one. A promotion
	# or a new job changes the list, and a loaded game starts with nothing to compare.
	if not sim.current_modal().is_empty():
		return
	if _settled_step.get("goal", "") != "" and _settled_step.job == next_step.job and next_step.met.has(_settled_step.goal):
		_queue_toast(Data.s("next_step.done_toast") % String(_settled_step.done))
	_settled_step = next_step


## The start of the line up to its first ":" or "!" is bold: "Next:", "All set!".
func _write_next_step(text: String) -> void:
	var cut := 0
	for i in text.length():
		if text[i] in ":!":
			cut = i + 1
			break
	next_lead.text = text.left(cut)
	next_lead.visible = cut > 0
	next_label.text = text.substr(cut).strip_edges()


func _tap_next_step() -> void:
	# A card is waiting behind the end-of-day ribbon, which lets taps through: nothing could open.
	if not sim.current_modal().is_empty():
		return
	match next_step.tap:
		"offer":
			sim.push_modal({"type": "offer"}, true)
			sim.changed.emit()
		"job_board":
			if sim.action_enabled("job_search"):
				act_with_params("job_search", {})
			else:
				show_tooltip(_job_board_reason(), next_panel.get_global_rect().get_center())
		"tasks":
			modals.open_sheet("tasks")
		_:
			modals.open_sheet("profile", {"goal": next_step.goal, "how": next_step.how, "lit": true})
	next_step_tapped.emit()


func _job_board_reason() -> String:
	for a in sim.available_actions():
		if a.id == "job_search" and a.reason != "":
			return a.reason
	return Data.s("disabled.evening_only")


func _refresh_task_card() -> void:
	var t := sim.active_task() if sim.employed() else {}
	if t.is_empty():
		var bl: int = sim.st.sprint.backlog.size() if sim.employed() else 0
		task_title.text = _spare_tasks_text(bl) if sim.employed() and sim.st.sprint.active else Data.s("hub.task_no_sprint" if sim.employed() else "hub.task_job_hunting")
		task_bar.value = 0
		task_pts.text = ""
		return
	var type_name := Data.s("task_types." + String(t.type))
	task_title.text = "%s: %s%s" % [type_name, t.title, Data.s("hub.task_rushed") if t.get("rushed", false) else ""]
	task_bar.value = 100.0 * float(t.progress) / maxf(float(t.points), 0.01)
	task_pts.text = UIKit.count("hub.task_pts", int(t.points), [float(t.progress), int(t.points)])


func _spare_tasks_text(n: int) -> String:
	return Data.s("hub.task_none_empty") if n == 0 else UIKit.count("hub.task_none", n)


func _refresh_tray() -> void:
	for c in tray_grid.get_children():
		c.queue_free()
	var acts := sim.available_actions()
	var shown: Array = []
	var stage: String = sim.st.stage
	more_btn.disabled = true
	# A card up (events, reviews) isn't a reason to switch Auto off: it carries on once answered.
	var work_block: bool = stage == "block_action" and sim.st.day_state.block_kind == "work" and sim.current_modal().is_empty()
	auto_btn.disabled = not work_block or not auto_can_repeat()
	if work_block and auto_btn.disabled and auto_on:
		# OIN-247: nothing Auto can repeat (the day's first choice is the player's, and Learn
		# needs a skill), so it greys out and goes off rather than staying on unseen.
		auto_btn.set_pressed_no_signal(false)
		auto_on = false
	if acts.is_empty():
		var waiting := UIKit.label("...", "LabelLight")
		tray_grid.add_child(waiting)
		return
	if acts.size() == 1 and acts[0].mode == "meeting":
		var one: Dictionary = acts[0].duplicate()
		one.label = Data.s("hub.meeting_tap") % one.label
		var b := _tray_button(one, Vector2(256, 48))
		tray_grid.columns = 1
		tray_grid.add_child(b)
		tutorial.register_anchor("hub.tray.slot0", [b])
		return
	tray_grid.columns = 3
	if stage == "block_action" and sim.employed():
		shown = _day_tray(acts)
	else:
		shown = acts.slice(0, 6)
	for a in shown:
		var b := _tray_button(a, TRAY_BTN)
		tray_grid.add_child(b)
		tutorial.register_anchor("hub.tray." + String(a.id), [b])
		if a == shown[0]:
			tutorial.register_anchor("hub.tray.slot0", [b])
	more_btn.disabled = acts.size() <= shown.size()


## Contextual 6 (GDD 6.2): matching work first, then Review/Help/Learn/Coffee/Walk;
## Refactor replaces Help when Debt >= 60.
func _day_tray(acts: Array) -> Array:
	var by_id := {}
	for a in acts:
		by_id[a.id] = a
	var first: String = sim.day_tray_order()[0]
	var ids: Array = [first, "review", "help", "learn", "coffee", "walk"]
	if sim.debt() >= 60 and first != "refactor":
		ids[2] = "refactor"
	var out: Array = []
	for id in ids:
		if by_id.has(id):
			out.append(by_id[id])
	return out


func more_actions() -> Array:
	var acts := sim.available_actions()
	var shown := _day_tray(acts) if sim.st.stage == "block_action" and sim.employed() else acts.slice(0, 6)
	return acts.filter(func(a): return not shown.has(a))


func _tray_button(a: Dictionary, size: Vector2) -> Button:
	var b := UIKit.button("", size)
	var v := UIKit.vbox(0)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var l := UIKit.label(a.label)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	for cost in cost_parts(a):
		var c := UIKit.label(cost)
		c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		c.add_theme_color_override("font_color", UIKit.MUTED)
		v.add_child(c)
	if not a.enabled:
		b.modulate = Color(1, 1, 1, 0.45)
	if sim.st.stage == "evening" and a.id == "go_home":
		b.theme_type_variation = ""
		b.add_theme_stylebox_override("normal", b.get_theme_stylebox("pressed"))
	b.button_down.connect(func(): _press_time = Time.get_ticks_msec() / 1000.0)
	b.pressed.connect(func():
		var held := Time.get_ticks_msec() / 1000.0 - _press_time
		if held >= LONG_PRESS or not a.enabled:
			show_tooltip(a.reason if not a.enabled else a.tip, b.get_global_rect().get_center())
		else:
			do_action(a))
	return b


## What an action costs or gives, one short text per stat: a line each on a tray button, joined on
## the one-line buttons of the More sheet.
func cost_parts(a: Dictionary) -> Array:
	var parts: Array = []
	if float(a.get("energy", 0)) != 0:
		parts.append(Data.s("hub.cost_energy") % UIKit.signed(float(a.energy)))
	if float(a.get("stress", 0)) != 0:
		parts.append(Data.s("hub.cost_stress") % UIKit.signed(float(a.stress)))
	if float(a.get("money", 0)) != 0:
		parts.append(Data.money(float(a.money)))
	return parts


func do_action(a: Dictionary) -> void:
	hide_tooltip()
	var id: String = a.id
	var sub: String = a.get("sub", "")
	if id in ["learn", "study"]:
		modals.open_sheet("skill_picker", {"action": id})
		return
	if id == "treat":
		modals.open_sheet("treats")
		return
	_act(id, {})
	office.play_action(sub if sub != "" else id, bool(Game.settings.get("reduce_motion", false)))


func _act(id: String, params: Dictionary) -> void:
	modals.close_sheet()
	_sim_act(id, params)


## Every tray, sheet and Auto action goes through here, so each one gets its sound.
func _sim_act(id: String, params := {}) -> void:
	var sound := id
	var forced = sim.st.day_state.forced_evening  # read first: act() moves on to the next day
	if id == "forced_evening" and forced != null:
		sound = forced if forced is String else String(forced.action)
	var stage: String = sim.st.stage  # the same
	if sim.act(id, params):
		UIKit.action_sound(sound)
		tutorial.acted(id, stage)


## OIN-247: what Android Back does in the office. It closes the feedback form or the open
## sheet ("closed"). A card that needs a choice (events, reviews, planning) stays up and Back
## does nothing ("card"): Back never skips a card or picks an answer; that includes the End of
## Day ribbon's short wait. "none": nothing is open, so Main asks before quitting.
func handle_back() -> String:
	for c in modals.get_children():
		if c is FeedbackSheet and not c.is_queued_for_deletion():
			c.close()
			return "closed"
	if modals.shown_modal != null:
		return "card"
	if modals.sheet != "":
		modals.close_sheet()
		return "closed"
	return "none"


func act_with_params(id: String, params: Dictionary) -> void:
	_act(id, params)


## OIN-247: Auto repeats today's last action, so it is greyed out until there is one it can
## repeat. Learn asks for a skill each time, so Auto can't repeat it.
func auto_can_repeat() -> bool:
	var last: String = sim.st.day_state.get("last_action", "")
	return last != "" and last not in AUTO_NO_REPEAT and sim.action_enabled(last)


func _maybe_auto() -> void:
	if not auto_on or _auto_pending or auto_held:
		return
	if sim.st.stage != "block_action" or not sim.current_modal().is_empty() or sim.st.day_state.block_kind != "work":
		if sim.st.stage == "evening":
			auto_btn.button_pressed = false
		return
	if tutorial.holds_auto():  # after the Evening check: Auto goes off there, also under a tip
		return
	var last: String = sim.st.day_state.get("last_action", "")
	if not auto_can_repeat():  # greyed out by _refresh_tray; belt and braces
		return
	_auto_pending = true
	get_tree().create_timer(0.35).timeout.connect(func():
		_auto_pending = false
		if auto_on and not auto_held and sim.st.stage == "block_action" and sim.current_modal().is_empty() and sim.action_enabled(last) and not tutorial.holds_auto():
			_sim_act(last)
			office.play_action(last, bool(Game.settings.get("reduce_motion", false))))


# =====================================================================================
# Toasts, tooltips, debug
# =====================================================================================
func _queue_toast(t: String) -> void:
	if not is_inside_tree():
		return  # engine shutting down (a save failing at exit): nothing can be shown
	_toasts.append(t)
	if not _toast_busy:
		_next_toast()


## For a toast about the tips, which can come while a card or a sheet is open. Other toasts stay under
## the shade behind the card.
func show_toast_on_top(t: String) -> void:
	_toast_on_top = t
	_queue_toast(t)


func _next_toast() -> void:
	if _toasts.is_empty():
		_toast_busy = false
		toast_panel.visible = false
		return
	_toast_busy = true
	toast_label.text = _toasts.pop_front()
	toast_panel.z_index = 1 if toast_label.text == _toast_on_top else 0
	toast_panel.visible = true
	toast_panel.reset_size()
	_center_toast()
	get_tree().create_timer(1.2 if _toasts.size() > 2 else 2.0).timeout.connect(_next_toast)


func show_tooltip(text: String, at: Vector2) -> void:
	if text == "":
		return
	tooltip_label.text = text
	tooltip.visible = true
	tooltip.reset_size()
	var vp := get_viewport_rect().size
	tooltip.position = Vector2(clampf(at.x - tooltip.size.x / 2.0, 8, vp.x - tooltip.size.x - 8), clampf(at.y - tooltip.size.y - 12, 8, vp.y - tooltip.size.y))
	var my := tooltip.get_instance_id()
	get_tree().create_timer(2.5).timeout.connect(func():
		if is_instance_valid(tooltip) and tooltip.get_instance_id() == my and tooltip_label.text == text:
			tooltip.visible = false)


func hide_tooltip() -> void:
	tooltip.visible = false


func _input(event: InputEvent) -> void:
	if tooltip.visible and event is InputEventMouseButton and event.pressed:
		hide_tooltip()


func _process(_delta: float) -> void:
	_debug_hotspot.visible = modals.scrim.visible
	if _debug_hotspot.visible:
		var r := calendar_label.get_global_rect()
		_debug_hotspot.global_position = r.position
		_debug_hotspot.size = r.size


## Triple-tap the calendar opens the debug menu in dev builds (GDD 7.1).
func _on_calendar_input(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT):
		return
	var now := Time.get_ticks_msec()
	_taps.append(now)
	_taps = _taps.filter(func(t): return now - t < 700)
	if _taps.size() >= 3 and OS.is_debug_build():
		_taps.clear()
		var dbg := DebugMenu.new(self)
		add_child(dbg)


func save_and_quit() -> void:
	Game.save_game()
	quit_to_title.emit()
