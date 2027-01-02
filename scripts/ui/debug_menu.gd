## Debug menu (GDD 7.1). Dev builds only: triple-tap the calendar. Uses the default Godot
## theme on purpose so it never looks like part of the game.
class_name DebugMenu
extends PanelContainer

var hub: Hub
var sim: Sim
var out: Label
var bot: BalancedBot
var autoplay_days := 0
var autoplay_target := -1
var quit_when_done := false


func _init(h: Hub) -> void:
	hub = h
	sim = Game.sim


func _ready() -> void:
	theme = ThemeDB.get_default_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	# _fit_for_touch() clips text with a 0 minimum width, so an HBox child that doesn't
	# expand shrinks to its padding (OIN-42). Share the row instead.
	for b in [_btn("Close", queue_free), _btn("Refresh", _refresh)]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(b)
	out = Label.new()
	out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	out.custom_minimum_size.x = 250
	out.add_theme_font_size_override("font_size", 8)
	v.add_child(out)

	# The overlay stays up after Close and is never saved.
	_section(v, "Performance")
	var fps_toggle := Button.new()
	_fit_for_touch(fps_toggle)
	fps_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	fps_toggle.text = _fps_text()
	fps_toggle.pressed.connect(func():
		FpsOverlay.toggle(get_tree())
		fps_toggle.text = _fps_text())
	v.add_child(fps_toggle)
	var fps_reset := Button.new()
	_fit_for_touch(fps_reset)
	fps_reset.alignment = HORIZONTAL_ALIGNMENT_LEFT
	fps_reset.text = "Reset FPS stats"
	fps_reset.pressed.connect(FpsOverlay.reset)
	v.add_child(fps_reset)

	_section(v, "Set values")
	_grid(v, [
		["E +25", func(): sim.add_energy(25)], ["E -25", func(): sim.add_energy(-25)],
		["S +25", func(): sim.add_stress(25)], ["S -25", func(): sim.add_stress(-25)],
		["$ +1000", func(): sim.add_money(1000)], ["$ -1000", func(): sim.add_money(-1000)],
		["Rep +10", func(): sim.add_rep(10)], ["Rep -10", func(): sim.add_rep(-10)],
		["Clout +10", func(): sim.add_clout(10)], ["Debt +10", func(): sim.add_debt(10)],
		["Debt -10", func(): sim.add_debt(-10)], ["All skills +1", _skills_up],
		["Level +1", _level_up], ["Ratings: 3x Exceeds", func(): sim.st.job.rating_history = ["exceeds", "exceeds", "exceeds"]],
		["Quarters +1", func(): sim.st.job.quarters_at_level = int(sim.st.job.quarters_at_level) + 1],
		["Seed = 42", func(): sim.debug_set_seed(42)],
	])
	_section(v, "Employer")
	_grid(v, [
		["Offer Pebblebyte", func(): sim.debug_offer("pebblebyte", sim.level())],
		["Offer Harborline", func(): sim.debug_offer("harborline", sim.level())],
		["Offer Omnistack", func(): sim.debug_offer("omnistack", sim.level())],
		["Offer L+1 Omni", func(): sim.debug_offer("omnistack", mini(sim.level() + 1, 4))],
	])
	_section(v, "Time jumps (auto-play with the balanced bot)")
	_grid(v, [
		["+1 block", func(): _autoplay_steps(1)], ["+1 day", func(): start_autoplay(1)],
		["+1 week", func(): start_autoplay(5)], ["To sprint end", func(): start_autoplay(10 - sim.sprint_day() + 1)],
		["To quarter end", func(): start_autoplay(30 - sim.quarter_day() + 1)], ["10x auto 1 year", func(): start_autoplay(120)],
		["Stop auto", func(): autoplay_target = -1],
	])
	_section(v, "Force")
	_grid(v, [
		["Burnout", sim.debug_burnout], ["Plan next sprint", sim.debug_pip], ["Let go", sim.debug_let_go],
		["Unemployed", sim.debug_unemployed], ["Layoff", sim.debug_layoff], ["Fresh Start", sim.debug_fresh_start],
		["On-call week", sim.debug_oncall_week], ["Incident", sim.debug_incident],
	])
	var picker := OptionButton.new()
	_fit_for_touch(picker)
	picker.fit_to_longest_item = false  # long event ids would widen the menu
	for id in Data.event_order:
		picker.add_item(id)
	v.add_child(picker)
	v.add_child(_btn("Force event", func():
		sim.debug_force_event(picker.get_item_text(picker.selected))
		queue_free()))
	_section(v, "Save")
	_grid(v, [
		["Export save to clipboard", func(): DisplayServer.clipboard_set(Game.export_save())],
		["Import save from clipboard", func():
			if Game.import_save(FeedbackReport.save_from(DisplayServer.clipboard_get())):  # a save or a whole feedback report
				queue_free()],
		["Print event log", func(): print("\n".join(sim.log_lines))],
	])
	_refresh()


func _btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	_fit_for_touch(b)
	b.pressed.connect(func():
		cb.call()
		sim.changed.emit()
		_refresh())
	return b


func _fps_text() -> String:
	return "FPS overlay: ON" if FpsOverlay.is_on() else "FPS overlay: off"


## Makes a button work on a 270 px wide touch screen (OIN-39):
## - PASS lets a drag that starts on the button reach the ScrollContainer, so the menu
##   scrolls. Button's default STOP filter swallows the press, and the menu is nearly all
##   buttons. A plain tap still presses the button.
## - Clipped, ellipsized text keeps long labels from widening the grid past the viewport.
func _fit_for_touch(b: BaseButton) -> void:
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	b.custom_minimum_size = Vector2(0, 28)
	b.set("clip_text", true)
	b.set("text_overrun_behavior", TextServer.OVERRUN_TRIM_ELLIPSIS)


func _section(v: VBoxContainer, t: String) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)


func _grid(v: VBoxContainer, items: Array) -> void:
	var g := GridContainer.new()
	g.columns = 2
	v.add_child(g)
	for it in items:
		var b := _btn(it[0], it[1])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(b)


func _skills_up() -> void:
	for s in Sim.SKILLS:
		if int(sim.st.skills[s].lvl) < 10:
			sim.st.skills[s].lvl = int(sim.st.skills[s].lvl) + 1


func _level_up() -> void:
	if sim.employed() and sim.level() < 4:
		sim._promote()


## Hidden counters and a live performance-score breakdown.
func _refresh() -> void:
	if not is_instance_valid(out):
		return
	var b := sim.perf_review_breakdown() if sim.employed() else {}
	var qc: Dictionary = sim.st.quarter_counters
	var lines: Array = [
		"%s  stage=%s  seed=%s  day=%d" % [sim.calendar_label(), sim.st.stage, sim.st.seed, int(sim.st.day)],
		"L%d q_at_level=%d sprints_here=%d ramp=%.1f cap=%.1f debt=%.1f rep=%.1f" % [sim.level(), int(sim.st.job.get("quarters_at_level", 0)),
			int(sim.st.job.get("sprints_at_employer", 0)), sim.ramp_factor() if sim.employed() else 0.0, sim.capacity() if sim.employed() else 0.0, sim.debt(), sim.rep()],
		"quarter: " + JSON.stringify(qc),
		"flags: " + JSON.stringify(sim.st.flags.keys()) + " mods: " + str(sim.st.modifiers.size()),
		"perf now: " + (("D%.0f Q%.0f C%.0f G%.0f rep%+.1f bonus%.0f -> %d %s" % [b.delivery, b.quality, b.collab, b.growth, b.rep_term, b.perf_bonus, b.score, b.rating]) if not b.is_empty() else "-"),
		"on-call p=%.2f  events seen %d/%d" % [sim.oncall_incident_chance(), sim.st.career.seen_events.size(), sim.D.events.size()],
		"log: " + " | ".join(sim.log_lines.slice(maxi(0, sim.log_lines.size() - 6))),
	]
	out.text = "\n".join(lines)


func start_autoplay(days: int) -> void:
	bot = BalancedBot.new(sim, "balanced", int(sim.st.day) + 1)
	autoplay_target = int(sim.st.day) + days


func _autoplay_steps(n: int) -> void:
	bot = BalancedBot.new(sim, "balanced", int(sim.st.day) + 1)
	for i in n:
		bot.step()


func _process(_dt: float) -> void:
	if autoplay_target < 0 or bot == null:
		return
	# 10x speed: several inputs per frame, still rendered.
	for i in 10:
		if int(sim.st.day) >= autoplay_target or not bot.step():
			var stuck := int(sim.st.day) < autoplay_target
			autoplay_target = -1
			_refresh()
			if quit_when_done:
				print("AUTOPLAY %s: %s L%d events %d reviews %d money %s" % ["STUCK" if stuck else "DONE", sim.calendar_label(),
					sim.level(), sim.st.career.seen_events.size(), int(sim.st.career.reviews_held), Data.money(sim.money())])
				get_tree().quit(1 if stuck else 0)
			return
	if Engine.get_process_frames() % 10 == 0:
		_refresh()
