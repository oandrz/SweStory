## The first-day tutorial on screen (OIN-180): shows the tip that is due, outlines what it talks about,
## and keeps user://tutorial.json. Which tip, and when, is TutorialProgress; the tips are data
## (docs/TUTORIAL.md). Hub and ModalLayer name the things a tip can point at with register_anchor() and
## say what the player did; nothing here calls Sim to change the game.
class_name Tutorial
extends Control

const OUTLINE := 2  # px, and as far from the anchor
const POINTER := 5  # px, the triangle on the bubble's edge
const MARGIN := 4  # between the bubble and the edge of the safe area

var hub: Hub
var progress: TutorialProgress
var tip := {}  # the step that is due, also while an open sheet hides it
var bubble: CoachBubble
var _anchors := {}  # anchor id -> the controls it covers, looked up every frame: the tray is rebuilt all the time
var _queued := false
var _placed := false  # the bubble has its size and place, so it can be seen


func _init(h: Hub) -> void:
	hub = h
	progress = _load()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble = CoachBubble.new()
	add_child(bubble)
	bubble.got_it.connect(func(): _happened(["got_it"]))
	bubble.skipped.connect(_skip)
	_hide()


# =====================================================================================
# The file
# =====================================================================================
## The player tapped "Start my first day". Turns the tips on, unless they finished or skipped them
## before. Only the title screen calls this, so Continue, New Game+, bots and tools never do.
static func start_new_game() -> void:
	var p := _load()
	if p.status in [TutorialProgress.DONE, TutorialProgress.SKIPPED]:
		return
	p.restart(0, false)
	_save(p)


static func _load() -> TutorialProgress:
	var p := TutorialProgress.new(Data.tutorial)
	if Game.tutorial_allowed() and FileAccess.file_exists(Game.tutorial_path):
		p.load_json(FileAccess.get_file_as_string(Game.tutorial_path))
	return p


## If the write fails, the tips go on and only closing the app loses them.
static func _save(p: TutorialProgress) -> void:
	if Game.tutorial_allowed():
		Game.write_file(Game.tutorial_path, p.to_json())


# =====================================================================================
# Told by Hub and ModalLayer
# =====================================================================================
func register_anchor(id: String, controls: Array) -> void:
	_anchors[id] = controls


## Looks again at what is due, in the next frame: by then the cards and the tray are in place, and
## whoever changed the game has said what the player did.
func update_soon() -> void:
	if not _queued and is_inside_tree():
		_queued = true
		get_tree().process_frame.connect(_update, CONNECT_ONE_SHOT)


## A card was answered.
func modal_resolved(type: String) -> void:
	if type == "planning":
		_happened(["planning_resolved"])
	elif type == "event":
		_happened(["event_choice"])


func planning_card_toggled(on: bool) -> void:
	if on:
		_happened(["planning_card_on"])
	update_soon()  # the text about the bar depends on how full it is


## A tray, sheet or Auto action was done. `stage` is when: the game has moved on since.
func acted(id: String, stage: String) -> void:
	if stage == "evening":
		_happened(["evening_action"])
	elif stage == "block_action":
		if bool(Data.b("actions." + id, {}).get("work", false)) and progress.note_work(_day()):
			_save(progress)
		_happened(["action_any", TutorialProgress.ACTION_END + id])


func anchor_tapped(id: String) -> void:
	if tip.get("anchor", []).has(id):
		_happened(["anchor_tapped"])


## Auto would tap past a tip on the hub before anyone could read it, so it waits.
func holds_auto() -> bool:
	return progress.due(hub.sim).get("when", {}).has("no_modal")


## Settings > Replay tips. They start again at the next Sprint Planning.
func replay() -> void:
	progress.restart(TutorialProgress.NOT_STARTED, true)
	_save(progress)
	tip = {}
	_hide()
	hub.show_toast_on_top(Data.s("tutorial.replay_toast"))
	update_soon()


# =====================================================================================
# Showing and ending tips
# =====================================================================================
func _day() -> int:
	return int(hub.sim.st.day)


func _happened(what: Array) -> void:
	if not progress.finish(tip, what, _day()):
		return
	_save(progress)
	tip = {}
	_hide()
	if progress.status == TutorialProgress.DONE:
		hub.show_toast_on_top(Data.s("tutorial.done_toast"))
	update_soon()


func _skip() -> void:
	progress.skip()
	_save(progress)
	tip = {}
	_hide()
	hub.show_toast_on_top(Data.s("tutorial.skipped_toast"))
	update_soon()


func _update() -> void:
	_queued = false
	if progress.close_if_over(_day()):
		_save(progress)
	tip = progress.due(hub.sim)
	if not tip.is_empty() and progress.begin_window(_day()):
		_save(progress)
	if tip.is_empty() or hub.modals.covers_hub():
		_hide()
	else:
		bubble.say(progress.text_of(tip, hub.sim, hub.modals.planning_pct), int(tip.get("width", Data.tutorial.bubble_width)), tip.ends.has("got_it"))
		if not visible:
			visible = true
			_placed = false
			modulate.a = 0.0  # until the next frame has given the text its height
		set_process(true)
	hub._maybe_auto()  # it may have waited for a tip that is gone now


func _hide() -> void:
	visible = false
	set_process(false)


## Runs only while a tip shows: the outline pulses, and it follows a scrolled list, a resized window
## and a tray that was rebuilt.
func _process(_delta: float) -> void:
	bubble.reset_size()
	_place()
	queue_redraw()
	if _placed:
		modulate.a = 1.0
	_placed = true


## On a card, the bubble sits right above it. On the hub it sits over the office, away from what it
## points at: below the stat bars, or up where the end-of-day ribbon goes, clear of the toasts.
func _place() -> void:
	var safe := UIKit.safe_margins()
	var screen := get_viewport_rect().size
	var band := hub.office_clip.get_global_rect()
	var y := Hub.BELOW_TOASTS + safe.y
	if tip.when.has("modal"):
		y = hub.modals.panel.global_position.y - bubble.size.y - POINTER - 1
	elif _points_up(band.get_center().y):
		y = band.end.y - UIKit.TOUCH - bubble.size.y
	y = clampf(y, safe.y + MARGIN, maxf(safe.y + MARGIN, screen.y - safe.w - MARGIN - bubble.size.y))
	bubble.position = Vector2((screen.x - bubble.size.x) / 2.0, y).floor()


func _points_up(y: float) -> bool:
	var rects := _outlines()
	return not rects.is_empty() and rects[0].get_center().y < y


## What to draw a line around, in screen positions. Empty when nothing the tip names is on screen: then
## the bubble shows without one.
func _outlines() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for id: String in tip.anchor:
		var rect := Rect2()
		for c: Variant in _anchors.get(id, []):
			if is_instance_valid(c) and not c.is_queued_for_deletion() and c.is_visible_in_tree():
				var seen := _seen_part(c)
				if seen.has_area():
					rect = rect.merge(seen) if rect.has_area() else seen
		if rect.has_area():
			out.append(rect)
	if tip.get("one_outline", false) and not out.is_empty():
		var all := out[0]
		for r in out:
			all = all.merge(r)
		out = [all]
	return out


## Without what is scrolled out of view.
func _seen_part(c: Control) -> Rect2:
	var rect := c.get_global_rect()
	var up := c.get_parent()
	while up is Control:
		if up is ScrollContainer:
			rect = rect.intersection(up.get_global_rect())
		up = up.get_parent()
	return rect


func _draw() -> void:
	if tip.is_empty():
		return
	var color := UIKit.BUTTER
	if not Game.settings.get("reduce_motion", false):
		color.a = 0.65 + 0.35 * cos(TAU * Time.get_ticks_msec() / 1000.0)
	var rects := _outlines()
	if rects.is_empty():
		return
	var screen := get_viewport_rect().grow(-OUTLINE - 1)
	for r in rects:
		var line := r.grow(OUTLINE).intersection(screen)
		draw_rect(line.grow(1.5), UIKit.INK, false, 1)  # butter alone is hard to see on the cream cards
		draw_rect(line, color, false, OUTLINE)
	var box := bubble.get_rect()
	var x := floorf(clampf(rects[0].get_center().x, box.position.x + 12, box.end.x - 12))
	var down := rects[0].get_center().y > box.get_center().y
	var edge := box.end.y if down else box.position.y
	var side := 1 if down else -1
	for i in range(1, POINTER + 1):  # row by row, so it stays as crisp as the pixel art around it
		var half := POINTER - i
		var y := edge + side * i - (1 if down else 0)
		draw_rect(Rect2(x - half - 1, y, 2 * half + 3, 1), UIKit.INK)
		if half > 0:
			draw_rect(Rect2(x - half, y, 2 * half + 1, 1), UIKit.BUTTER)
