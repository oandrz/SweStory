## Draws the Sim's modal queue (event cards and review screens, GDD 6.3) and the hub's
## UI-only sheets (tasks, skill picker, menu, shop, profile, settings). One at a time,
## bottom-anchored over a 50% scrim (GDD 6.4).
class_name ModalLayer
extends Control

signal sheet_changed  # a sheet opened or closed

const PANEL_W := 262
const INNER_W := 248
const RIBBON_ITEMS := 3
const RIBBON_TEXT_W := INNER_W - 8  # the button style's own margins
const LINE_H := 13
const LIT_SECONDS := 1.5  # how long Profile lights up the row the next-step strip is about
const RIBBON_TOP := Hub.BELOW_TOASTS

var hub: Hub
var sim: Sim
var scrim: ColorRect
var panel: PanelContainer
var scroll: ScrollContainer
var body: VBoxContainer
var header: VBoxContainer  # pinned above the scroll area (e.g. the planning capacity bar)
var footer: VBoxContainer  # pinned under the scroll area (primary buttons stay visible)
var shown_modal = null  # the Sim modal Dictionary currently drawn
var sheet := ""  # UI sheet kind, "" when none
var sheet_data := {}
var planning_pct := 0.0  # how full the planning bar is, for the tutorial
var _scroll_to: Control  # what the sheet opens scrolled to, null for its top
var ribbon: Button  # OIN-27 5b: non-blocking End of Day ribbon
var _ribbon_for = null  # the end_of_day modal the ribbon is showing
var _expanded_eod = null  # an end_of_day modal the player tapped open into the full sheet


func _init(h: Hub) -> void:
	hub = h
	sim = Game.sim


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim = ColorRect.new()
	scrim.color = Color(0.17, 0.13, 0.21, 0.5)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(_on_scrim_input)
	add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	add_child(panel)
	var outer := UIKit.vbox(4)
	panel.add_child(outer)
	header = UIKit.vbox(4)
	outer.add_child(header)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	body = UIKit.vbox(4)
	body.custom_minimum_size.x = INNER_W
	scroll.add_child(body)
	footer = UIKit.vbox(2)
	outer.add_child(footer)
	ribbon = UIKit.button("", Vector2(INNER_W, 24))
	ribbon.clip_text = true
	ribbon.visible = false
	ribbon.pressed.connect(_expand_ribbon)
	add_child(ribbon)
	_hide()
	# Rotation, folding/unfolding and split-screen resize the viewport while a sheet is
	# open. The panel and ribbon are placed explicitly, so re-place them (OIN-37).
	get_viewport().size_changed.connect(_on_viewport_resized)
	# A scale change with the same viewport size (OIN-88) changes the insets but sends no
	# size_changed; Screen's fitted signal covers it.
	UIKit.on_fitted(_on_viewport_resized)


func _on_viewport_resized() -> void:
	if panel.visible:
		_layout_panel()
	if ribbon.visible:
		_place_ribbon()


func _hide() -> void:
	scrim.visible = false
	panel.visible = false


func _show() -> void:
	UIKit.pass_drags(body)  # swipes on sheet buttons scroll the body (OIN-42)
	scrim.visible = true
	panel.visible = true
	await get_tree().process_frame
	if not is_instance_valid(body):
		return
	_layout_panel()
	scroll.scroll_vertical = 0
	if _scroll_to != null:
		await get_tree().process_frame  # the scroll range follows the new size a frame later
		if _scroll_to != null:
			scroll.scroll_vertical = int(_scroll_to.position.y)


## Bottom-anchored panel, placed explicitly from the viewport size.
func _layout_panel() -> void:
	var vp := get_viewport_rect().size
	var max_h := vp.y * 0.82
	for box in [header, footer]:
		box.visible = box.get_child_count() > 0
		if box.visible:
			max_h -= box.get_combined_minimum_size().y + 4
	var h := minf(body.get_combined_minimum_size().y + 4, max_h)
	scroll.custom_minimum_size = Vector2(INNER_W, h)
	panel.size = Vector2(PANEL_W, 0)
	panel.reset_size()
	var bottom := vp.y - 8 - hub._safe_margins().w
	panel.position = Vector2(floorf((vp.x - panel.size.x) / 2.0), floorf(bottom - panel.size.y))


## OIN-27 5b: a 24 px ribbon that auto-advances; tap it to open the full End of Day sheet.
func _show_ribbon(m: Dictionary) -> void:
	sheet = ""
	shown_modal = m
	_ribbon_for = m
	_clear()
	_hide()
	ribbon.text = _ribbon_text(m)
	ribbon.size = Vector2(INNER_W, 24)
	_place_ribbon()
	ribbon.visible = true
	var secs := float(Data.b("pacing.eod_ribbon_seconds", 1.5))
	get_tree().create_timer(secs).timeout.connect(func():
		if ribbon.visible and is_same(_ribbon_for, m) and is_same(sim.current_modal(), m):
			_resolve({}))


## At most RIBBON_ITEMS changes, and fewer when they wouldn't fit. The sheet has them all.
func _ribbon_text(m: Dictionary) -> String:
	if UIKit.delta_line(m.deltas) == "":
		return Data.s("pacing.eod_quiet") % (int(m.day) + 1)
	var text := ""
	for items in range(RIBBON_ITEMS, 0, -1):
		text = Data.s("pacing.eod_ribbon") % (int(m.day) + 1) + "  " + UIKit.delta_line(m.deltas, items)
		if TextWrap.width(text) <= RIBBON_TEXT_W:
			break
	return text


func _place_ribbon() -> void:
	ribbon.position = Vector2(floorf((get_viewport_rect().size.x - INNER_W) / 2.0), RIBBON_TOP + hub._safe_margins().y)


func _expand_ribbon() -> void:
	if _ribbon_for == null:
		return
	_expanded_eod = _ribbon_for
	ribbon.visible = false
	_ribbon_for = null
	shown_modal = null
	sync()


func _clear() -> void:
	_scroll_to = null
	for box in [header, body, footer]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()


func _on_scrim_input(ev: InputEvent) -> void:
	# Tapping outside closes UI sheets (never Sim modals).
	if sheet != "" and ev is InputEventMouseButton and ev.pressed and shown_modal == null:
		close_sheet()


## Called on every Sim change.
func sync() -> void:
	sim = Game.sim
	var m := sim.current_modal()
	Sound.dip_music_for(m)
	if ribbon.visible and not is_same(_ribbon_for, m):
		ribbon.visible = false
		_ribbon_for = null
	if _expanded_eod != null and not is_same(_expanded_eod, m):
		_expanded_eod = null
	if m.is_empty():
		shown_modal = null
		if sheet == "":
			_hide()
		elif sheet_data.get("refresh", true):
			_draw_sheet()
		return
	if shown_modal != null and is_same(shown_modal, m):
		return
	if m.type == "standup" and Game.settings.get("auto_dismiss_standup", false) and not bool(m.must_show):
		var badges := String(m.badges)
		sim.resolve_modal({})
		if badges != "":
			hub._queue_toast(badges)
		return
	if m.type == "end_of_day" and not bool(m.notable) and not is_same(_expanded_eod, m):
		_show_ribbon(m)
		return
	sheet = ""
	shown_modal = m
	_clear()
	_draw_modal(m)
	_show()
	Sound.request_card(sim.st.modals)


# =====================================================================================
# Building blocks
# =====================================================================================
func _title(text: String, portrait := "") -> void:
	var row := UIKit.hbox(6)
	if portrait != "":
		row.add_child(UIKit.portrait(portrait))
	var l := UIKit.label(text, "LabelBold", INNER_W - (56 if portrait != "" else 0))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	body.add_child(row)


func _text(t: String, color := UIKit.INK) -> void:
	body.add_child(UIKit.rich(t, INNER_W, color))


func _line(t: String, variation := "") -> Label:
	var l := UIKit.label(t, variation, INNER_W)
	body.add_child(l)
	return l


func _button(t: String, cb: Callable, enabled := true, pinned := false) -> Button:
	var b := UIKit.button(t, Vector2(INNER_W, 36))
	b.disabled = not enabled
	b.pressed.connect(cb)
	(footer if pinned else body).add_child(b)
	return b


func _continue(label := "", answer := {}) -> void:
	_button(label if label != "" else Data.s("common.continue"), func(): _resolve(answer), true, true)


func _resolve(answer: Dictionary) -> void:
	shown_modal = null
	var type: String = sim.current_modal().get("type", "")
	if sim.resolve_modal(answer):
		hub.tutorial.modal_resolved(type)


func _stamp(text: String, color: Color) -> void:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_content_margin_all(3)
	p.add_theme_stylebox_override("panel", sb)
	var l := UIKit.label(text, "LabelBold")
	l.add_theme_color_override("font_color", UIKit.CREAM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	body.add_child(p)


func _bar_row(label: String, value: float, max_v := 100.0, variation := "BarProgress") -> void:
	var row := UIKit.hbox(4)
	var l := UIKit.label(label)
	l.custom_minimum_size.x = 84
	row.add_child(l)
	row.add_child(UIKit.bar(variation, 100.0 * value / max_v, Vector2(110, 7)))
	row.add_child(UIKit.label(str(int(round(value)))))
	body.add_child(row)


# =====================================================================================
# Sim modals
# =====================================================================================
func _draw_modal(m: Dictionary) -> void:
	match m.type:
		"event": _event(m)
		"event_outcome": _event_outcome(m)
		"standup": _standup()
		"planning": _planning(m)
		"end_of_day": _end_of_day(m)
		"sprint_review": _sprint_review(m)
		"perf_review": _perf_review(m)
		"promotion": _promotion(m)
		"job_board": _job_board(m)
		"interview_result": _interview_result(m)
		"offer": _offer()
		"away": _away(m)
		"weekend": _weekend(m)
		"weekend_intro": _weekend_intro(m)
		"week_summary": _week_summary(m)
		"fresh_start": _fresh_start(m)
		_: _info(m)


func _event(m: Dictionary) -> void:
	var e: Dictionary = Data.events[m.id]
	_title(e.title, e.get("portrait", "?"))
	_line(String(e.category).capitalize(), "").add_theme_color_override("font_color", UIKit.MUTED)
	_text(e.text)
	body.add_child(UIKit.spacer(2))
	var hints: Array = []  # of the first choice that has any, for the tutorial's outline
	for i in m.choices.size():
		var c: Dictionary = m.choices[i]
		var b := UIKit.button("", Vector2(INNER_W, 36))
		var v := UIKit.vbox(0)
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 6
		v.offset_top = 3
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(v)
		v.add_child(UIKit.label(String(c.text)))
		var hint := Array(String(c.get("hint", "")).split(EventEngine.HINT_GAP, false))
		if c.uses_block:
			hint.push_front(Data.s("event.uses_block"))
		var muted := TextWrap.lines(hint, TextWrap.HINT_W)
		if String(c.check) != "":
			muted.push_front(String(c.check))
		var first := hints.is_empty()
		for line: String in muted:
			var h := UIKit.label(line)
			h.add_theme_color_override("font_color", UIKit.MUTED)
			h.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN  # as wide as its text
			v.add_child(h)
			if first:
				hints.append(h)
		b.custom_minimum_size.y = maxf(36, LINE_H * (1 + muted.size()) + 9)
		var idx: int = i
		b.pressed.connect(func(): _resolve({"choice": idx}))
		body.add_child(b)
	hub.tutorial.register_anchor("event.hint", hints)


func _event_outcome(m: Dictionary) -> void:
	var e: Dictionary = Data.events[m.id]
	_title(e.title, e.get("portrait", "?"))
	if m.success != null:
		_stamp(Data.s("event.success" if m.success else "event.fail"), UIKit.GREEN if m.success else UIKit.CORAL)
	_line(Data.s("event.you_chose") % String(m.choice)).add_theme_color_override("font_color", UIKit.MUTED)
	_text(m.text)
	var d := UIKit.delta_line(m.deltas)
	if d != "":
		_line(d, "LabelBold")
	_continue()


func _standup() -> void:
	_title(Data.s("standup.title"), "marisol")
	# OIN-67: the PIP target first, in the Job Board's 0% coral.
	var pip := sim.pip_standup_line()
	if pip != "":
		_line(pip).add_theme_color_override("font_color", UIKit.CORAL)
	if sim.st.sprint.active:
		var ot := sim.open_tasks()
		_line(UIKit.count("standup.day", ot.size(), [sim.sprint_day(), Sim.SPRINT_DAYS, ot.size()]))
		var t := sim.active_task()
		if not t.is_empty():
			_line(Data.s("standup.today") % t.title)
	var mt := sim.meetings_on_day(int(sim.st.day))
	_line(Data.s("standup.meetings") % mt if mt > 0 else Data.s("standup.no_meetings"))
	if sim.on_call():
		_text(Data.s("standup.on_call"))
	for iv in sim.st.job_market.interviews:
		if int(String(iv.key).get_slice(":", 0)) == int(sim.st.day):
			_text(Data.s("standup.interview"))
	_continue(Data.s("standup.start"))


func _planning(m: Dictionary) -> void:
	var picked := {}
	_title(Data.s("planning.title"))
	var cap := float(m.capacity) * sim.sprint_share()  # lowered for days away (OIN-178)
	var targets := sim.planning_targets(m)
	var bar := UIKit.bar("BarProgress", 0, Vector2(INNER_W, 7))
	bar.max_value = 150
	body.add_child(bar)
	var cap_label := _line("")
	hub.tutorial.register_anchor("planning.title", body.get_children().slice(0, 1))
	hub.tutorial.register_anchor("planning.meter", [bar, cap_label])
	# Keep the title and capacity readout visible while scrolling long card lists (QA OIN-24 B4).
	for n in body.get_children():
		body.remove_child(n)
		header.add_child(n)
	if float(m.carry_points) > 0:
		_line(UIKit.count("planning.carry", int(m.carry_points))).add_theme_color_override("font_color", UIKit.MUTED)
	# Build the button before `update`: GDScript lambdas capture locals by value, so a
	# button assigned after the lambda is created would stay null inside it (OIN-66).
	# It lives in the footer, so creating it early doesn't change the layout.
	var start_btn := _button(Data.s("planning.start"), func():
		var ids: Array = []
		for k in picked:
			if picked[k]:
				ids.append(int(k))
		_resolve({"commit": ids}), true, true)
	var update := func():
		var total := float(m.carry_points)
		var n := 0
		for c in m.cards:
			if picked.get(int(c.id), false):
				total += float(c.points)
				n += 1
		var pct := 100.0 * total / maxf(cap, 0.01)
		bar.value = pct
		planning_pct = pct
		cap_label.text = Data.s("planning.meter") % [int(total), int(targets.about), Data.s("planning.verdict." + _plan_verdict(total, pct, targets))]
		cap_label.add_theme_color_override("font_color", UIKit.CORAL if pct > 130 else (UIKit.AMBER if pct > 100 else UIKit.INK))
		start_btn.disabled = not sim.planning_valid(m, n, total)
	for c in m.cards:
		var cb := CheckButton.new()
		cb.focus_mode = Control.FOCUS_NONE
		cb.custom_minimum_size = Vector2(INNER_W, 36)
		var tag := ""
		if c.get("caught", false):
			tag = Data.s("planning.tag_caught")
		if c.get("staff_project", false):
			tag = Data.s("planning.tag_staff")
		# Two lines, drawn over the button because its own text can't have a muted half.
		var v := UIKit.vbox(0)
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 6
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cb.add_child(v)
		v.add_child(UIKit.label(String(c.title).left(22)))
		var sub := UIKit.label(UIKit.count("planning.card_sub", int(c.points), [Data.s("task_types." + String(c.type)), int(c.points), tag]))
		sub.add_theme_color_override("font_color", UIKit.MUTED)
		sub.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(sub)
		if c == m.cards[0]:
			hub.tutorial.register_anchor("planning.card0", [sub])
		cb.button_pressed = picked.get(int(c.id), false)
		var cid := int(c.id)
		UIKit.tap_sound(cb)
		cb.toggled.connect(func(on):
			picked[cid] = on
			update.call()
			hub.tutorial.planning_card_toggled(on))
		body.add_child(cb)
	var tip := UIKit.label(Data.s("planning.range") % [int(targets.min), int(targets.max)], "", INNER_W)
	footer.add_child(tip)
	tip.add_theme_color_override("font_color", UIKit.MUTED)
	update.call()


## The word after the planned points. It turns at the same points as the meter's colours and the
## limits Start Sprint checks.
func _plan_verdict(total: float, pct: float, targets: Dictionary) -> String:
	if total < float(targets.min):
		return "add_more"
	if total > float(targets.max):
		return "over_limit"
	if pct > 130:
		return "too_much"
	if pct > 100:
		return "stretch"
	return "just_right" if pct >= 80 else "light"


func _end_of_day(m: Dictionary) -> void:
	_title(Data.s("end_of_day.title"))
	_line(String(m.label))
	var d := UIKit.delta_line(m.deltas)
	_line(d if d != "" else Data.s("end_of_day.quiet"), "LabelBold")
	if int(m.tomorrow_meetings) > 0:
		_line(UIKit.count("end_of_day.tomorrow", int(m.tomorrow_meetings)))
	body.add_child(UIKit.spacer(20))  # 44 px reserved under Continue for post-MVP
	_continue(Data.s("end_of_day.next"))


func _sprint_review(m: Dictionary) -> void:
	_title(Data.s("sprint_review.title"), "marisol")
	# OIN-247: the % is worked out from the points as shown (one decimal each), so the bar and
	# the text agree and 13.0 of 13.0 reads 100%. Reputation still uses the Sim's exact ratio.
	var done := snappedf(float(m.delivered), 0.1)
	var planned := snappedf(float(m.committed), 0.1)
	var pct := roundi(100.0 * done / planned) if planned > 0.0 else 100
	_bar_row(Data.s("sprint_review.delivered"), minf(pct, 150.0), 150.0)
	_line(Data.s("sprint_review.points") % [done, planned, pct])
	_line(Data.s("common.reputation") % UIKit.signed(float(m.rep)), "LabelBold")
	_text(Data.s("sprint_review.pay") % Data.money(float(m.pay)))
	if String(m.note) != "":
		_line(m.note)
	_continue()


func _perf_review(m: Dictionary) -> void:
	var b: Dictionary = m.breakdown
	_title(Data.s("perf.title"), "marisol")
	_bar_row(Data.s("perf.delivery"), float(b.delivery), float(Data.b("perf.delivery_cap", 120.0)))
	_bar_row(Data.s("perf.quality"), float(b.quality))
	# OIN-25 / OIN-67: Quality is scaled by how much shipped; say so, in body ink, when it bit.
	var qs := sim.quality_scaled_text(b)
	if qs != "":
		_line(qs)
	_bar_row(Data.s("perf.collab"), float(b.collab))
	_bar_row(Data.s("perf.growth"), float(b.growth))
	_line(Data.s("perf.score") % int(b.score), "LabelBold")
	var colors := {"ni": UIKit.CORAL, "meets": UIKit.MUTED, "exceeds": UIKit.TEAL, "outstanding": UIKit.GREEN}
	_stamp(String(m.rating_name).to_upper(), colors.get(b.rating, UIKit.MUTED))
	# Only when the gate set the rating.
	if String(b.get("gate_failed", "")) == "outstanding" and String(b.rating) == "exceeds":
		var gate: Dictionary = _rating_gate("outstanding")
		_line(Data.s("perf.gate_fail") % [int(gate.get("delivery", 0)), int(gate.get("collab_or_growth", 0))]) \
			.add_theme_color_override("font_color", UIKit.CORAL)
	var money := Data.s("perf.raise") % int(round(float(m.raise) * 100))
	if float(m.bonus) > 0:
		money += "  " + Data.s("perf.bonus") % Data.money(float(m.bonus))
	_line(money)
	if float(m.rep) != 0:
		_line(Data.s("common.reputation") % UIKit.signed(float(m.rep)))
	var cl: Array = m.checklist
	if not cl.is_empty():
		_line(Data.s("promo.next"), "LabelBold")
		_checklist(cl)
		_committee_row(float(m.committee))
	_continue()


## The promotion requirements, on the review card and in Profile. Opened from the next-step strip,
## Profile explains the row the strip is about and lights it up for a moment.
func _checklist(rows: Array) -> void:
	var goals := sim.promotion_requirements().map(func(r: Dictionary) -> String: return r.goal)
	var mine: int = goals.find(sheet_data.goal) if sheet == "profile" and sheet_data.has("goal") else -1
	for i in rows.size():
		var l := _line(Data.s("promo.met" if rows[i].met else "promo.unmet") + "  " + String(rows[i].label))
		l.add_theme_color_override("font_color", UIKit.GREEN if rows[i].met else UIKit.CORAL)
		if i == mine:
			if sheet_data.lit:
				_light_up(l)
			_line(sheet_data.how).add_theme_color_override("font_color", UIKit.MUTED)


func _light_up(l: Label) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UIKit.BUTTER
	l.add_theme_stylebox_override("normal", sb)
	var color := l.get_theme_color("font_color")
	l.add_theme_color_override("font_color", UIKit.INK)  # the red is hard to read on yellow
	if Game.settings.get("reduce_motion", false):
		return
	var data := sheet_data
	var id := l.get_instance_id()  # not the row itself: a redraw may free it first
	get_tree().create_timer(LIT_SECONDS).timeout.connect(func():
		data.lit = false  # a redraw of this sheet doesn't light it up again
		var row := instance_from_id(id) as Label
		if row != null:
			row.remove_theme_stylebox_override("normal")
			row.add_theme_color_override("font_color", color))


## OIN-25: the gate of a perf rating from balance.json, or {} if it has none.
func _rating_gate(id: String) -> Dictionary:
	for r in Data.b("perf.ratings", []):
		if String(r.id) == id:
			return r.get("gate", {})
	return {}


## OIN-27 1c: the promotion committee's odds, shown once every other requirement is met.
## OIN-25: promotions are guaranteed again (chance 1.0), so the row only shows if a committee is configured.
func _committee_row(chance: float) -> void:
	if chance < 0.0 or chance >= 1.0:
		return
	_line("..  " + Data.s("promo.committee_row") % int(round(chance * 100))).add_theme_color_override("font_color", UIKit.TEAL)


func _promotion(m: Dictionary) -> void:
	_title(Data.s("promo.title"), "marisol")
	_stamp(String(m.title).to_upper(), UIKit.GREEN)
	_text(Data.s("promo.text"))
	_line(Data.s("promo.salary") % Data.money(float(m.salary)), "LabelBold")
	if m.final:
		_text(Data.s("promo.final"))
	elif int(m.level) == 3:
		_line(Data.s("promo.manager_track")).add_theme_color_override("font_color", UIKit.MUTED)
	_continue(Data.s("promo.celebrate"))


func _job_board(m: Dictionary) -> void:
	_title(Data.s("job_board.title"), "recruiter")
	var postings: Array = sim.st.job_market.postings
	if postings.is_empty():
		_line(Data.s("job_board.none"))
	for p in postings:
		var emp: Dictionary = Data.employers[p.employer_id]
		var row := UIKit.panel("PanelDark")
		var v := UIKit.vbox(1)
		row.add_child(v)
		var title := "%s - %s%s" % [emp.name, Data.level_info(int(p.level)).title, Data.s("job_board.via_recruiter") if p.get("recruiter", false) else ""]
		v.add_child(UIKit.label(title, "LabelLight", INNER_W - 8))
		var chance := sim.interview_chance(p)
		v.add_child(UIKit.label(Data.s("job_board.pay") % [Data.money(float(p.salary_lo)), Data.money(float(p.salary_hi)), int(round(chance * 100))], "LabelLight"))
		# OIN-27 2c: show why the chance is what it is.
		var mods: Array = sim.posting_modifiers(p)
		if chance <= 0.0:
			mods.append(Data.s("jobs.zero_hint"))
		if not mods.is_empty():
			var ml := UIKit.label(", ".join(mods), "LabelLight", INNER_W - 8)
			ml.add_theme_color_override("font_color", UIKit.CORAL if chance <= 0.0 else UIKit.MUTED)
			v.add_child(ml)
		var ap := UIKit.button(Data.s("job_board.applied" if p.applied else "job_board.apply"), Vector2(INNER_W - 8, 32))
		ap.disabled = p.applied or String(m.get("context", "")) == "none" and false
		var pid := int(p.id)
		ap.pressed.connect(func(): _resolve({"apply": pid}))
		v.add_child(ap)
		body.add_child(row)
	_continue(Data.s("common.close"), {})


func _interview_result(m: Dictionary) -> void:
	_title(Data.s("interview.title") % m.employer, "recruiter")
	_stamp(Data.s("interview.passed" if m.passed else "interview.failed"), UIKit.GREEN if m.passed else UIKit.CORAL)
	_text(Data.s("interview.passed_text" if m.passed else "interview.failed_text"))
	_continue()


func _offer() -> void:
	var o = sim.st.job_market.offer
	if o == null:
		_line(Data.s("offer.gone"))
		_continue()
		return
	var emp: Dictionary = Data.employers[o.employer_id]
	_title(Data.s("offer.title"), "recruiter")
	_line("%s" % emp.name, "LabelBold")
	_line(Data.level_info(int(o.level)).title)
	_line(Data.s("offer.salary") % Data.money(float(o.salary)))
	_line(UIKit.count("offer.expires", maxi(0, int(o.expires_day) - int(sim.st.day))))
	if sim.employed():
		_line(Data.s("offer.current") % Data.money(float(sim.st.job.salary))).add_theme_color_override("font_color", UIKit.MUTED)
	_button(Data.s("offer.accept"), func(): _resolve({"decision": "accept"}))
	_button(Data.s("offer.decline"), func(): _resolve({"decision": "decline"}))
	_button(Data.s("offer.later"), func(): _resolve({"decision": "later"}))


func _away(m: Dictionary) -> void:
	_title(Data.s("away." + String(m.kind), Data.s("away.other")), "player")
	_line(Data.s("away.day") % [int(m.n), int(m.total)], "LabelBold")
	# OIN-213: Stress falls day by day during a burnout or extended leave (-1: no line).
	if int(m.stress) >= 0:
		_line(Data.s("away.stress") % int(m.stress))
	if String(m.get("tip", "")) != "":
		var p := UIKit.panel("PanelSelected")
		p.add_child(UIKit.label(Data.s("common.tip") % String(m.tip), "", INNER_W - 8))
		body.add_child(p)
	body.add_child(UIKit.spacer(20))
	_continue()


func _weekend_intro(m: Dictionary) -> void:
	_title(Data.s("pacing.weekend_title"), "null")
	_text(UIKit.count("pacing.weekend_intro", int(m.blocks)))
	if sim.on_call():
		_text(Data.s("pacing.weekend_on_call"))
	_continue()


## OIN-27 5c: the week summary as a header strip above the weekend.
func _weekend(m: Dictionary) -> void:
	var strip := UIKit.panel("PanelSelected")
	var v := UIKit.vbox(1)
	strip.add_child(v)
	v.add_child(UIKit.label(Data.s("pacing.week_header"), "LabelBold"))
	v.add_child(UIKit.rich(Data.s("pacing.weekly_costs") % Data.money(float(m.expenses)), INNER_W - 8))
	if String(m.oncall_note) != "":
		v.add_child(UIKit.label(m.oncall_note, "", INNER_W - 8))
	body.add_child(strip)
	_title(Data.s("pacing.weekend_title"), "null")
	_text(UIKit.count("pacing.weekend_blocks", int(m.blocks)))
	if sim.on_call():
		_text(Data.s("pacing.weekend_on_call"))
	_continue(Data.s("pacing.weekend_start"))


func _week_summary(m: Dictionary) -> void:
	_title(Data.s("pacing.week_header"))
	_text(Data.s("pacing.weekly_costs") % Data.money(float(m.expenses)))
	if String(m.oncall_note) != "":
		_line(m.oncall_note)
	_continue(Data.s("pacing.new_week"))


func _fresh_start(m: Dictionary) -> void:
	_title(Data.s("fresh_start.title"), "player")
	_text(Data.s("fresh_start.text"))
	_line(Data.s("fresh_start.keep") % int(m.clout))
	_line(Data.s("fresh_start.start_as") % Data.level_info(int(m.level)).title)
	_continue(Data.s("fresh_start.begin"))


func _info(m: Dictionary) -> void:
	_title(String(m.get("title", "")), String(m.get("portrait", "")))
	_text(String(m.get("text", "")))
	if String(m.get("tip", "")) != "":
		var p := UIKit.panel("PanelSelected")
		var label := String(m.get("tip_label", ""))  # OIN-178: any label; empty is the usual "Tip"
		var line := (Data.s("common.tip_labeled") % [label, String(m.tip)]) if label != "" else (Data.s("common.tip") % String(m.tip))
		p.add_child(UIKit.label(line, "", INNER_W - 8))
		body.add_child(p)
	_continue(Data.s("common.ok"))


# =====================================================================================
# UI sheets
# =====================================================================================
func open_sheet(kind: String, data := {}) -> void:
	if not sim.current_modal().is_empty():
		return
	sheet = kind
	sheet_data = data
	_draw_sheet()
	sheet_changed.emit()
	UIKit.sound("card")  # not in _draw_sheet(), which also redraws an open sheet


func close_sheet() -> void:
	sheet = ""
	sheet_data = {}
	if shown_modal == null:
		_hide()
	sheet_changed.emit()


## A sheet or the feedback form is open on top of the hub.
func covers_hub() -> bool:
	return sheet != "" or get_children().any(func(c: Node) -> bool: return c is FeedbackSheet and not c.is_queued_for_deletion())


func _draw_sheet() -> void:
	_clear()
	match sheet:
		"menu": _menu()
		"tasks": _tasks_sheet()
		"skill_picker": _skill_picker()
		"treats": _treats()
		"more": _more()
		"shop": _shop()
		"profile": _profile()
		"settings": _settings()
		_:
			close_sheet()
			return
	_show()


func _back_button() -> void:
	body.add_child(UIKit.spacer(2))
	_button(Data.s("common.close"), close_sheet)


func _menu() -> void:
	_title(Data.s("menu.title"))
	_button(Data.s("menu.profile"), func(): open_sheet("profile"))
	_button(Data.s("menu.tasks"), func(): open_sheet("tasks"))
	_button(Data.s("menu.shop"), func(): open_sheet("shop"), not sim.overdrawn())
	var can_board: bool = sim.action_enabled("job_search")
	var jb := _button(Data.s("menu.job_board" if can_board else "menu.job_board_closed"), func():
		hub.act_with_params("job_search", {}), can_board)
	if not can_board:
		jb.tooltip_text = Data.s("disabled.evening_only")
	if sim.st.job_market.offer != null:
		_button(Data.s("menu.offer"), func():
			close_sheet()
			sim.push_modal({"type": "offer"}, true)
			sim.changed.emit())
	_button(Data.s("menu.settings"), func(): open_sheet("settings"))
	if FeedbackSheet.available():  # OIN-164: hidden until data/feedback.json has a form link
		_button(Data.s("feedback.menu"), func():
			close_sheet()
			add_child(FeedbackSheet.new()))
	_button(Data.s("menu.quit"), func():
		close_sheet()
		hub.save_and_quit())
	_back_button()


func _tasks_sheet() -> void:
	_title(Data.s("tasks.title"))
	if not sim.employed() or not sim.st.sprint.active:
		_line(Data.s("tasks.no_sprint"))
		_back_button()
		return
	_line(Data.s("tasks.totals") % [roundi(sim.committed_target()), float(sim.st.sprint.delivered)])
	var active := sim.active_task()
	for t in sim.st.sprint.tasks:
		var label := Data.s("tasks.row") % [Data.s("tasks.done") if t.done else (Data.s("tasks.now") if not active.is_empty() and int(t.id) == int(active.id) else "-"),
			Data.s("task_types." + String(t.type)), String(t.title), float(t.progress), int(t.points)]
		var b := _task_button(label)
		b.disabled = t.done
		var tid := int(t.id)
		b.pressed.connect(func():
			sim.set_active_task(tid)
			_draw_sheet())
		body.add_child(b)
	if not sim.st.sprint.backlog.is_empty():
		_line(Data.s("tasks.backlog"), "LabelBold")
		for c in sim.st.sprint.backlog:
			var b := _task_button(Data.s("tasks.backlog_row") % [int(c.points), Data.s("task_types." + String(c.type)), String(c.title)])
			var cid := int(c.id)
			b.pressed.connect(func():
				sim.pull_card(cid)
				_draw_sheet())
			body.add_child(b)
	_back_button()


## OIN-247: a task row shows the whole title, on a second line when it is long.
func _task_button(label: String) -> Button:
	var b := UIKit.button(label, Vector2(INNER_W, 36))
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return b


func _skill_picker() -> void:
	var action: String = sheet_data.get("action", "learn")
	_title(Data.s("skill_picker.title." + action))
	var use_course: bool = sheet_data.get("course", false)
	var charges := int(sim.st.inventory.course_charges)
	if charges > 0:
		var cb := CheckButton.new()
		cb.text = Data.s("skill_picker.course") % charges
		cb.button_pressed = use_course
		cb.custom_minimum_size = Vector2(INNER_W, 32)
		UIKit.tap_sound(cb)
		cb.toggled.connect(func(on): sheet_data.course = on)
		body.add_child(cb)
	for s in Sim.SKILLS:
		var sk: Dictionary = sim.st.skills[s]
		var row := UIKit.hbox(4)
		var b := UIKit.button("%s %d" % [Data.s("skills." + s), int(sk.lvl)], Vector2(150, 36))
		var skill_id: String = s
		b.pressed.connect(func():
			var id := action
			var params := {"skill": skill_id, "course": sheet_data.get("course", false)}
			if sim.st.stage == "evening":
				id = "study" if sim.st.day_state.forced_evening == null else "forced_evening"
			hub.act_with_params(id, params))
		row.add_child(b)
		var book: bool = sim.st.inventory.books.has(s)
		var bb := UIKit.button(Data.s("skill_picker.book" if not book else "skill_picker.have_book"), Vector2(94, 36))
		bb.disabled = book or sim.overdrawn() or sim.money() < float(Data.shop.book.price)
		bb.tooltip_text = "%s: %s" % [Data.money(float(Data.shop.book.price)), Data.shop.book.desc]
		bb.pressed.connect(func():
			sim.buy_book(skill_id)
			_draw_sheet())
		row.add_child(bb)
		body.add_child(row)
		var need := sim.xp_to_next(int(sk.lvl))
		body.add_child(UIKit.bar("BarSkill", 100.0 * float(sk.xp) / need, Vector2(INNER_W, 5)))
	_back_button()


func _treats() -> void:
	_title(Data.s("treats.title"))
	for t in Data.shop.treats:
		var ok := sim.available_treats().has(t)
		var tid: String = t.id
		_button(Data.s("treats.row" if int(t.blocks) == 1 else "treats.row_plural") % [t.name, Data.money(float(t.price)), int(t.blocks), int(t.stress)],
			func(): hub.act_with_params("treat", {"treat": tid}), ok)
	_back_button()


func _more() -> void:
	_title(Data.s("more.title"))
	for a in hub.more_actions():
		var act: Dictionary = a
		var b := _button(("%s  %s" % [a.label, ", ".join(hub.cost_parts(a))]).strip_edges(), func():
			close_sheet()
			hub.do_action(act), a.enabled)
		if not a.enabled:
			b.text += "\n" + String(a.reason)
	_back_button()


func _shop() -> void:
	_title(Data.s("shop.title"))
	_line(Data.s("shop.money") % Data.money(sim.money()), "LabelBold")
	for it in Data.shop.desk_items:
		var have := sim.has_item(it.id)
		var iid: String = it.id
		var b := _button("%s - %s" % [it.name, Data.s("shop.owned") if have else Data.money(float(it.price))], func():
			sim.buy_item(iid)
			_draw_sheet(), not have and sim.money() >= float(it.price) and not sim.overdrawn())
		b.tooltip_text = it.desc
		var d := _line("   " + String(it.desc))
		d.add_theme_color_override("font_color", UIKit.MUTED)
	_button(Data.s("shop.course") % [Data.money(float(Data.shop.course.price)), int(Data.shop.course.charges)], func():
		sim.buy_course()
		_draw_sheet(), sim.money() >= float(Data.shop.course.price) and not sim.overdrawn())
	_line(Data.s("shop.books_hint")).add_theme_color_override("font_color", UIKit.MUTED)
	_back_button()


func _profile() -> void:
	var p: Dictionary = sim.st.player
	_title(String(p.name), "player")
	if sim.employed():
		_line(Data.s("profile.job") % [Data.level_info(sim.level()).title, sim.employer().name], "LabelBold")
		_line(Data.s("profile.salary") % Data.money(float(sim.st.job.salary)))
	else:
		_line(Data.s("profile.between_jobs") % int(sim.st.career.last_level), "LabelBold")
	_line(Data.s("profile.stats") % [int(sim.clout()), int(sim.rep()), int(sim.debt())])
	_line(Data.s("profile.quarter") % [sim.year(), sim.quarter_in_year()])
	for s in Sim.SKILLS:
		var sk: Dictionary = sim.st.skills[s]
		_bar_row("%s %d" % [Data.s("skills_short." + s), int(sk.lvl)], float(sk.xp), float(sim.xp_to_next(int(sk.lvl))), "BarSkill")
	var cl := sim.promotion_checklist()
	if not cl.is_empty():
		var top := _line(Data.s("promo.next"), "LabelBold")
		if sheet_data.has("goal"):
			_scroll_to = top
		_checklist(cl)
		_committee_row(sim.promotion_committee_row())
	if sim.level() >= 3:
		_line(Data.s("profile.manager_track")).add_theme_color_override("font_color", UIKit.MUTED)
	_button(Data.s("profile.company"), func(): pass, false)
	_back_button()


func _settings() -> void:
	_title(Data.s("settings.title"))
	for k: String in ["auto_dismiss_standup", "reduce_motion"]:
		var cb := CheckButton.new()
		cb.text = Data.s("settings." + k)
		cb.custom_minimum_size = Vector2(INNER_W, 32)
		cb.button_pressed = bool(Game.settings.get(k, false))
		UIKit.tap_sound(cb)
		cb.toggled.connect(func(on):
			Game.settings[k] = on
			Game.save_settings())
		body.add_child(cb)
	_volume_row("music")
	_volume_row("sfx")
	_button(Data.s("tutorial.replay"), hub.tutorial.replay)
	_back_button()


## A - / + stepper for a volume in Game.settings, in 10% steps. Applies and saves at once.
func _volume_row(key: String) -> void:
	var row := UIKit.hbox(4)
	var name_label := UIKit.label(Data.s("settings." + key))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var minus := UIKit.button("-", Vector2(36, 32))
	var value := UIKit.label("")
	value.custom_minimum_size.x = 36
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plus := UIKit.button("+", Vector2(36, 32))
	var step := func(dirn: int):
		var tenths := clampi(roundi(float(Game.settings[key]) * 10.0) + dirn, 0, 10)
		value.text = "%d%%" % (tenths * 10)
		minus.disabled = tenths == 0
		plus.disabled = tenths == 10
		if dirn != 0:
			Game.settings[key] = tenths / 10.0
			Game.save_settings()
			Sound.apply_volume()
	minus.pressed.connect(step.bind(-1))
	plus.pressed.connect(step.bind(1))
	for c in [minus, value, plus]:
		row.add_child(c)
	body.add_child(row)
	step.call(0)
