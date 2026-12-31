## Window-size layout test (OIN-37, OIN-88). Runs as a scene so the real autoloads and Main
## are used:
##   godot --headless --path . res://tools/tests/resize_layout_test.tscn
## Opens the hub with a sheet up, then resizes the window the way different phones,
## rotation and folding/unfolding do on Android. At every size:
## - the picture covers the window (less than one art pixel left over per axis),
## - on portrait phones the 266 px play column takes at least 90% of the screen width,
## - elsewhere the viewport stays at least 480 px tall,
## - the play column and the open sheet stay on screen and centred,
## - a tap at a control's drawn screen position reaches that control.
## It also checks the safe-area maths against made-up cutouts. Never writes the save.
extends Node

## Window sizes in device pixels: phone, Pixel Fold inner (letterboxed and full screen),
## Pixel Fold cover, Pixel Tablet portrait and landscape, Pixel 9 Pro XL at full and
## lower resolution, other common phones, a small landscape window (split screen or a
## desktop window: the scale drops below 1), and back to the phone.
const SIZES := [
	Vector2i(1080, 1920), Vector2i(1380, 1840), Vector2i(2208, 1840), Vector2i(1080, 2092),
	Vector2i(1600, 2560), Vector2i(2560, 1600), Vector2i(1344, 2992), Vector2i(1008, 2244),
	Vector2i(1080, 2400), Vector2i(720, 1600), Vector2i(1440, 3120), Vector2i(400, 300),
	Vector2i(1080, 1920),
]
const COLUMN_W := 266
const PHONE_ASPECT := 1.7

var failures: Array = []
var passed := 0
var _probe_hits := {}


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	Game.saving_enabled = false
	_check_safe_area_maths()
	var root := get_tree().root
	root.size = SIZES[0]
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child.call_deferred(main)
	await get_tree().process_frame
	Game.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	for i in 6:
		await get_tree().process_frame
	var hub: Hub = main.hub
	check(hub != null, "hub was not shown")
	if hub == null:
		return _finish()
	check(hub.modals.panel.visible, "the first-day planning sheet is not open")
	var probes := _add_probes()
	for sz in SIZES:
		root.size = sz
		for i in 3:
			await get_tree().process_frame
		_check_layout(hub, sz)
		_check_cover(sz)
		_place_probes(probes)
		await get_tree().process_frame
		_check_taps(probes, sz)
	await _check_insets_follow_scale(hub)
	_check_sheet_tap(hub)
	_finish()


func _check_layout(hub: Hub, sz: Vector2i) -> void:
	var vp := hub.get_viewport_rect().size
	var tag := "%dx%d (viewport %dx%d)" % [sz.x, sz.y, vp.x, vp.y]
	var col := hub.column.get_global_rect()
	check(absf(col.get_center().x - vp.x / 2.0) <= 1.0, tag + ": play column off centre at x=%d" % col.position.x)
	check(col.position.x >= 0 and col.end.x <= vp.x, tag + ": play column leaves the screen")
	var p := hub.modals.panel.get_global_rect()
	check(absf(p.get_center().x - vp.x / 2.0) <= 1.0, tag + ": sheet off centre at x=%d" % p.position.x)
	check(p.position.x >= 0 and p.end.x <= vp.x and p.position.y >= 0 and p.end.y <= vp.y, tag + ": sheet leaves the screen %s" % p)
	var clip := hub.office_clip.get_global_rect()
	var office_x := hub.office_clip.global_position.x + hub.office.position.x
	check(absf(office_x + OfficeView.W / 2.0 - clip.get_center().x) <= 1.0, tag + ": office not centred in its band")


## The picture (viewport x scale, from the root's own stretch transform) covers the window.
func _check_cover(sz: Vector2i) -> void:
	var root := get_tree().root
	var xf := root.get_final_transform()
	var k := xf.get_scale()
	var vp := root.get_visible_rect().size
	var pic := vp * k
	var tag := "%dx%d (viewport %dx%d, scale %.3f)" % [sz.x, sz.y, vp.x, vp.y, k.x]
	check(absf(k.x - k.y) / k.x < 0.002, tag + ": art pixels are not square (%.4f x %.4f)" % [k.x, k.y])
	check(sz.x - pic.x < k.x - 0.01 and sz.x - pic.x > -0.5, tag + ": picture covers %d%% of the width; %.0f px left over is a whole art pixel or more" % [roundi(100.0 * pic.x / sz.x), sz.x - pic.x])
	check(sz.y - pic.y < k.y - 0.01 and sz.y - pic.y > -0.5, tag + ": picture covers %d%% of the height; %.0f px left over is a whole art pixel or more" % [roundi(100.0 * pic.y / sz.y), sz.y - pic.y])
	if float(sz.y) / sz.x >= PHONE_ASPECT:
		var share := COLUMN_W * k.x / sz.x
		check(share >= 0.9, tag + ": play column is only %d%% of the screen width (needs 90%%)" % roundi(100.0 * share))
	else:
		check(vp.y >= 480, tag + ": viewport is under 480 px tall, so the hub does not fit")


## Small buttons at the corners and centre of the viewport, above everything else.
func _add_probes() -> Array:
	var layer := CanvasLayer.new()
	layer.layer = 120
	add_child(layer)
	var out := []
	for probe_name in ["top_left", "centre", "bottom_right"]:
		var b := Button.new()
		b.name = probe_name
		b.size = Vector2(12, 12)
		b.button_down.connect(func(): _probe_hits[probe_name] = true)
		layer.add_child(b)
		out.append(b)
	return out


func _place_probes(probes: Array) -> void:
	var vp := get_tree().root.get_visible_rect().size
	probes[0].position = Vector2(1, 1)
	probes[1].position = (vp / 2.0 - Vector2(6, 6)).floor()
	probes[2].position = vp - Vector2(13, 13)


## Presses at each probe's drawn position in window pixels, through the root's input path.
func _check_taps(probes: Array, sz: Vector2i) -> void:
	var xf := get_tree().root.get_final_transform()
	for b: Button in probes:
		_probe_hits.erase(String(b.name))
		_tap(xf * b.get_global_rect().get_center())
		check(_probe_hits.has(String(b.name)), "%dx%d: a tap drawn on the %s button did not reach it" % [sz.x, sz.y, b.name])


## 1080x2400 and 720x1600 share a 270x600 viewport, so Godot sends no size_changed when
## switching between them, but the scale (4x to 2.67x) and so the insets change. The hub
## must re-place itself anyway (Screen's fitted signal), and so must the open sheet
## (ModalLayer). Uses a made-up safe area with a 120 px cutout band and a 96 px navigation
## bar, because the real one is empty on desktop.
func _check_insets_follow_scale(hub: Hub) -> void:
	var root := get_tree().root
	var fitter := root.get_node_or_null("Screen")
	check(fitter != null and "safe_area_override" in fitter, "no Screen.safe_area_override to inject a cutout with")
	if fitter == null or not "safe_area_override" in fitter:
		return
	# [window, top inset, bottom inset] in art pixels: 120 px and 96 px at 4x, then at 2.67x.
	for step in [[Vector2i(1080, 2400), 30, 24], [Vector2i(720, 1600), 45, 36], [Vector2i(1080, 2400), 30, 24]]:
		var sz: Vector2i = step[0]
		fitter.safe_area_override = Rect2(0, 120, sz.x, sz.y - 120 - 96)
		root.size = sz
		for i in 3:
			await get_tree().process_frame
		var want := 4 + int(step[1])  # Hub: 4 px gap below the top inset
		check(is_equal_approx(hub.column.offset_top, want), "%dx%d with a 120 px cutout: column top at %d, want %d (insets not refreshed after a scale change)" % [sz.x, sz.y, hub.column.offset_top, want])
		# ModalLayer: the sheet sits 8 px above the bottom inset (floored to a whole pixel).
		var sheet_bottom := hub.get_viewport_rect().size.y - 8 - int(step[2])
		var p: Rect2 = hub.modals.panel.get_global_rect()
		check(p.end.y <= sheet_bottom and p.end.y > sheet_bottom - 1, "%dx%d with a 96 px navigation bar: sheet bottom at %.1f, want %d (ModalLayer insets not refreshed after a scale change)" % [sz.x, sz.y, p.end.y, sheet_bottom])
	fitter.safe_area_override = Rect2()
	root.size = Vector2i(1080, 1920)
	for i in 3:
		await get_tree().process_frame


## A tap at a real control's drawn position: the first button of the open sheet.
func _check_sheet_tap(hub: Hub) -> void:
	var btn: Button = null
	for n in hub.modals.panel.find_children("*", "Button", true, false):
		if n.is_visible_in_tree() and not n.disabled:
			btn = n
			break
	check(btn != null, "the open sheet has no button to tap")
	if btn == null:
		return
	var hit := [false]
	btn.button_down.connect(func(): hit[0] = true)
	_tap(get_tree().root.get_final_transform() * btn.get_global_rect().get_center())
	check(hit[0], "a tap drawn on the sheet's '%s' button did not reach it" % btn.text)


func _tap(at: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = at
		ev.global_position = at
		get_tree().root.push_input(ev)


## Safe-area insets with made-up cutouts (safe_margins() is zero on desktop). Loaded by
## path so this file still runs, and fails clearly, on a build without ScreenFit.
func _check_safe_area_maths() -> void:
	var path := "res://scripts/ui/screen_fit.gd"
	var sf: Script = load(path) if ResourceLoader.exists(path) else null
	check(sf != null, "no ScreenFit.safe_insets() to test the safe-area maths with")
	if sf == null:
		return
	# Picture fills a 1344x2992 screen at 5x from (2, 1); 130 px cutout band, 63 px nav bar.
	var xf := Transform2D(0, Vector2(5, 5), 0, Vector2(2, 1))
	var ins: Vector4 = sf.safe_insets(Rect2(0, 130, 1344, 2992 - 130 - 63), xf, Vector2(268, 598))
	check(ins == Vector4(0, 26, 0, 13), "safe insets at 5x: got %s, want (0, 26, 0, 13)" % ins)
	# Fractional 3.7333x on 1008x2244: 98 px top, nothing at the bottom, 40 px side cutout.
	var k := 1008.0 / 270.0
	xf = Transform2D(0, Vector2(k, k), 0, Vector2.ZERO)
	ins = sf.safe_insets(Rect2(40, 98, 1008 - 40, 2244 - 98), xf, Vector2(270, 601))
	check(ins == Vector4(11, 27, 0, 0), "safe insets at 3.73x: got %s, want (11, 27, 0, 0)" % ins)
	# Letterboxed picture starting 200 px down: a 120 px cutout is already clear of it.
	xf = Transform2D(0, Vector2(3, 3), 0, Vector2(0, 200))
	ins = sf.safe_insets(Rect2(0, 120, 1380, 1840 - 120), xf, Vector2(460, 480))
	check(ins == Vector4.ZERO, "a cutout above a letterboxed picture must not inset it: got %s" % ins)
	# A window under 480 px tall gets a scale below 1 that still fits the whole hub.
	var small: Dictionary = sf.compute(Vector2i(400, 300))
	check(not small.integer and small.scale < 1.0 and small.viewport.y >= 480 and small.viewport.x >= 268, "400x300 should fit a >= 268x480 viewport at a scale below 1: got %s" % small)


func _finish() -> void:
	if failures.is_empty():
		print("resize layout test: %d checks passed" % passed)
		get_tree().quit(0)
	else:
		for f in failures:
			printerr("FAIL: ", f)
		print("resize layout test: %d failed, %d passed" % [failures.size(), passed])
		get_tree().quit(1)
