## Window-size layout test (OIN-37, OIN-88). Runs as a scene so the real autoloads and Main
## are used:
##   godot --headless --path . res://tools/tests/resize_layout_test.tscn
## Opens the hub with a sheet up, then resizes the window the way different phones,
## rotation and folding/unfolding do on Android. At every size:
## - the picture covers the window (less than one art pixel left over per axis),
## - on portrait phones the 266 px play column takes at least 90% of the screen width,
## - elsewhere the viewport stays at least 480 px tall,
## - the play column and the open sheet stay on screen and centred,
## - a tap at a control's drawn screen position reaches that control,
## - the office and home floors cover the whole office band, and the lounge, when shown,
##   sits wholly inside it (OIN-108).
## It also checks the safe-area maths against made-up cutouts, the lounge and banner
## thresholds, and that a live tall/short/tall resize leaves no leftovers. Never writes the save.
extends Node

## Window sizes in device pixels: phone, Pixel Fold inner (letterboxed and full screen),
## Pixel Fold cover, Pixel Tablet portrait and landscape, Pixel 9 Pro XL at full and
## lower resolution, other common phones, a small landscape window (split screen or a
## desktop window: the scale drops below 1), the smallest supported 270x480, and back to the phone.
const SIZES := [
	Vector2i(1080, 1920), Vector2i(1380, 1840), Vector2i(2208, 1840), Vector2i(1080, 2092),
	Vector2i(1600, 2560), Vector2i(2560, 1600), Vector2i(1344, 2992), Vector2i(1008, 2244),
	Vector2i(1080, 2400), Vector2i(720, 1600), Vector2i(1440, 3120), Vector2i(1080, 2160),
	Vector2i(400, 300), Vector2i(270, 480), Vector2i(1080, 1920),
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
		_check_office_fill(hub, "%dx%d" % [sz.x, sz.y])
		_check_next_step(hub, "%dx%d" % [sz.x, sz.y])
		_place_probes(probes)
		await get_tree().process_frame
		_check_taps(probes, sz)
	await _check_insets_follow_scale(hub)
	_check_lounge_threshold(hub)
	await _check_banner_placement(hub)
	await _check_lounge_with_cutout(hub)
	await _check_live_resize(hub)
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


## Both floors (office and home) have a tile under every pixel of the office band, the scene
## sits at the band's top, and a shown lounge is wholly inside the band (OIN-108).
func _check_office_fill(hub: Hub, tag: String) -> void:
	var office := hub.office
	var band := hub.office_clip.size
	var area := Rect2(Vector2(-office.position.x, 0), band)  # the band in office pixels
	tag += " (office band %dx%d)" % [band.x, band.y]
	check(office.position.y == 0, tag + ": office not at the top of its band (y=%d)" % office.position.y)
	for layer: TileMapLayer in [office.floor_layer, office.home_floor]:
		var missing: Array = []
		for r in range(0, ceili(area.end.y / 16.0)):
			for c in range(floori(area.position.x / 16.0), floori((area.end.x - 1) / 16.0) + 1):
				if layer.get_cell_source_id(Vector2i(c, r)) == -1:
					missing.append(Vector2i(c, r))
		check(missing.is_empty(), tag + ": %s floor has %d bare cells, e.g. %s" % ["office" if layer == office.floor_layer else "home", missing.size(), missing.slice(0, 3)])
	var extra := floori(band.y) - OfficeView.H
	check(office.lounge_visible() == (extra >= OfficeView.LOUNGE_MIN_EXTRA), tag + ": lounge shown=%s with %d px spare" % [office.lounge_visible(), extra])
	if office.lounge_visible():
		check(area.encloses(office.lounge_rect()), tag + ": lounge %s spills out of the band %s" % [office.lounge_rect(), area])
	check(hub.banners_at_bottom == (extra >= Hub.BANNERS_BOTTOM_EXTRA), tag + ": banners at bottom=%s with %d px spare" % [hub.banners_at_bottom, extra])


## The next-step strip (OIN-177) ends on the office band's bottom edge, clear of the task card and
## of the "You" marker, with a touch area that is big enough and stays on the office.
func _check_next_step(hub: Hub, tag: String) -> void:
	var band := hub.office_clip.get_global_rect()
	var strip := hub.next_panel.get_global_rect()
	var touch := hub.next_btn.get_global_rect()
	check(strip.size == Vector2(OfficeView.W, Hub.NEXT_SIZE_Y), tag + ": next-step strip is %s" % strip.size)
	check(absf(strip.end.y - band.end.y) < 0.5 and absf(strip.get_center().x - band.get_center().x) <= 1.0, tag + ": next-step strip %s isn't at the bottom of the band %s" % [strip, band])
	check(not strip.intersects(hub.task_card.get_global_rect()), tag + ": next-step strip covers the task card")
	check(touch.size.y >= UIKit.TOUCH and touch.encloses(strip) and band.encloses(touch), tag + ": next-step touch area is %s" % touch)
	var you := hub.office.player_marker
	var marker := you.get_global_transform() * you.get_rect()
	check(not strip.intersects(marker), tag + ": next-step strip %s covers the You marker %s" % [strip, marker])


## Rug cells below the office rows (the lounge rug), counted in the office floor.
func _lounge_rug_cells(office: OfficeView) -> int:
	var n := 0
	for cell: Vector2i in office.floor_layer.get_used_cells():
		if cell.y >= OfficeView.ROWS and office.floor_layer.get_cell_atlas_coords(cell).x == OfficeView.RUG:
			n += 1
	return n


## The lounge shows at 80 px spare and not at 79 (OfficeView on its own, then put back).
func _check_lounge_threshold(hub: Hub) -> void:
	var office := hub.office
	office.set_area(OfficeView.H + 80)
	check(office.lounge_visible(), "lounge hidden with exactly 80 px spare")
	check(_lounge_rug_cells(office) == 18, "lounge rug at 80 px spare has %d cells, want 18" % _lounge_rug_cells(office))
	check(office.rows() == 19, "office floor at 304 px has %d rows, want 19" % office.rows())
	office.set_area(OfficeView.H + 79)
	check(not office.lounge_visible(), "lounge shown with only 79 px spare")
	check(_lounge_rug_cells(office) == 0, "79 px spare left %d lounge rug cells" % _lounge_rug_cells(office))
	for e: Array in office._lounge_nodes:
		check(not e[0].visible, "a lounge prop is still visible at 79 px spare")
	hub._layout_office()


## With both banners on, they sit on the next-step strip at the bottom of the band at 46 px spare
## (clear of the wall and build light) and at the top at 45. Bottom placement follows the count.
func _check_banner_placement(hub: Hub) -> void:
	var sim := hub.sim
	var money: float = sim.st.stats.money
	var oncall: bool = sim.st.job.get("oncall_this_week", false)
	sim.st.stats.money = -100
	sim.st.job.oncall_this_week = true
	hub.refresh()
	await get_tree().process_frame
	check(hub.banners.get_child_count() == 2, "want two banners (overdrawn, on call), got %d" % hub.banners.get_child_count())
	var w := hub.office_clip.size.x
	for step in [[46, true], [45, false], [46, true]]:
		hub.office_clip.size = Vector2(w, OfficeView.H + step[0])
		await get_tree().process_frame
		var band := hub.office_clip.get_global_rect()
		var b := hub.banners.get_global_rect()
		var tag := "banners with %d px spare" % step[0]
		check(hub.banners_at_bottom == step[1], tag + ": at bottom=%s, want %s" % [hub.banners_at_bottom, step[1]])
		check(b.size.y >= 24, tag + ": stack is %d px tall, want both banners" % b.size.y)
		if step[1]:
			var strip := hub.next_panel.get_global_rect()
			check(absf(b.end.y - strip.position.y) < 0.5, tag + ": stack ends at y=%d, next-step strip starts at %d" % [b.end.y, strip.position.y])
			var light := hub.office.build_light
			var light_y := hub.office.global_position.y + light.position.y
			check(b.position.y > light_y, tag + ": stack top %d covers the build light at %d" % [b.position.y, light_y])
		else:
			check(absf(b.position.y - band.position.y) < 0.5, tag + ": stack starts at y=%d, band at %d" % [b.position.y, band.position.y])
		check(not b.intersects(hub.next_panel.get_global_rect()), tag + ": stack covers the next-step strip")
	# One banner gone: the stack shrinks and still ends on the next-step strip.
	hub.office_clip.size = Vector2(w, OfficeView.H + 120)
	sim.st.job.oncall_this_week = false
	hub.refresh()
	for i in 2:
		await get_tree().process_frame
	var band := hub.office_clip.get_global_rect()
	var b := hub.banners.get_global_rect()
	check(b.size.y < 24 and absf(b.end.y - (band.end.y - Hub.NEXT_SIZE_Y)) < 0.5, "one banner at the bottom: stack %s, band ends at %d" % [b, band.end.y])
	sim.st.stats.money = money
	sim.st.job.oncall_this_week = oncall
	hub.refresh()
	get_tree().root.size = Vector2i(1080, 1920)
	for i in 3:
		await get_tree().process_frame


## With a camera cutout taking height from the band, the lounge fits whole or isn't shown.
func _check_lounge_with_cutout(hub: Hub) -> void:
	var root := get_tree().root
	var fitter := root.get_node_or_null("Screen")
	if fitter == null or not "safe_area_override" in fitter:
		return
	for cut in [130, 300, 420, 520]:
		for sz: Vector2i in [Vector2i(1344, 2992), Vector2i(1080, 2400)]:
			fitter.safe_area_override = Rect2(0, cut, sz.x, sz.y - cut)
			root.size = sz
			for i in 3:
				await get_tree().process_frame
			_check_office_fill(hub, "%dx%d with a %d px cutout" % [sz.x, sz.y, cut])
	fitter.safe_area_override = Rect2()
	root.size = Vector2i(1080, 1920)
	for i in 3:
		await get_tree().process_frame


## Tall, short, tall again while the game runs: no leftover rug, no extra props, and Null
## on a stop that exists, including when it was walking to the lounge as it went away.
func _check_live_resize(hub: Hub) -> void:
	var root := get_tree().root
	var office := hub.office
	var props := office.objects.get_child_count()
	var tweens := get_tree().get_processed_tweens().size()
	for sz: Vector2i in [Vector2i(1344, 2992), Vector2i(1080, 1920), Vector2i(1344, 2992), Vector2i(1008, 2244), Vector2i(1080, 1920), Vector2i(1344, 2992)]:
		var was_lounge := office.lounge_visible()
		if was_lounge:
			office._cat_index = office._cat_points.size() - 1
			office._wander_cat()  # now heading for the lounge stop
		root.size = sz
		for i in 3:
			await get_tree().process_frame
		var tag := "live resize to %dx%d" % [sz.x, sz.y]
		_check_office_fill(hub, tag)
		var lounge := office.lounge_visible()
		check(_lounge_rug_cells(office) == (18 if lounge else 0), tag + ": %d lounge rug cells (lounge shown=%s)" % [_lounge_rug_cells(office), lounge])
		check(office.objects.get_child_count() == props, tag + ": %d scene objects, was %d" % [office.objects.get_child_count(), props])
		var stops := office.cat_stops()
		check(stops.has(office.cat_target()), tag + ": Null is heading to %s, not a stop" % office.cat_target())
		var band := Rect2(Vector2(-office.position.x, 0), hub.office_clip.size)
		check(band.has_point(office.cat.position) and band.has_point(office.cat_target()), tag + ": Null at %s heading to %s, outside the band %s" % [office.cat.position, office.cat_target(), band])
		check(get_tree().get_processed_tweens().size() <= tweens, tag + ": %d tweens running, was %d (extra cat chains?)" % [get_tree().get_processed_tweens().size(), tweens])
	root.size = Vector2i(1080, 1920)
	for i in 3:
		await get_tree().process_frame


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
		QuietQuit.quit(get_tree(), 0)
	else:
		for f in failures:
			printerr("FAIL: ", f)
		print("resize layout test: %d failed, %d passed" % [failures.size(), passed])
		QuietQuit.quit(get_tree(), 1)
