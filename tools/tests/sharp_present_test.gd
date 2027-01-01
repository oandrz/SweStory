## Sharp-present test (OIN-103). Renders, so it needs a window and a GPU (or Mesa's software
## GL under Xvfb, as CI does); headless runs draw nothing and fail here on purpose:
##   godot --path . res://tools/tests/sharp_present_test.tscn
## Covers the root with a known pattern (random colour per art pixel), then reads back what
## ScreenFit's sharp presenter draws for the screen on fractional-scale phones:
## - the picture is drawn at all (not black, not the clear colour),
## - every art pixel is an equal solid block of its own colour, and the one device pixel
##   straddling two art pixels is blended by how much of it each covers (the shader's maths,
##   redone here on the CPU),
## - switching to a whole-number scale drops the presenter, and switching back brings it back.
## To see it catch a broken shader, run with `-- --broken=syntax` (does not compile),
## `--broken=nearest` (plain nearest-neighbour) or `--broken=dim` (colours 2% off); each must fail.
extends Node

const FRACTIONAL := [Vector2i(720, 1600), Vector2i(1008, 2244)]
const WHOLE := Vector2i(1080, 2400)
## Per channel, in 0-255 steps: 8-bit rounding plus GPU float differences.
const TOL := 3
const BROKEN := {
	"syntax": "shader_type canvas_item;\nvoid fragment() { COLOR = oops; }\n",
	# Godot's own fractional blit: uneven blocks (some art pixels a device pixel wider).
	"nearest": "shader_type canvas_item;\nuniform vec2 scale = vec2(1.0);\nuniform sampler2D game : filter_nearest;\nvoid fragment() { ivec2 s = textureSize(game, 0); COLOR = vec4(texelFetch(game, clamp(ivec2(UV * vec2(s)), ivec2(0), s - 1), 0).rgb, 1.0); }\n",
}

var failures: Array = []
var passed := 0
var _pattern: Image


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		failures.append("needs a window: run without --headless (CI uses xvfb-run)")
		return _finish()
	var screen := get_tree().root.get_node_or_null("Screen") as ScreenFit
	check(screen != null and screen.has_method("capture"), "no Screen autoload with capture()")
	if failures.size():
		return _finish()
	# macOS won't make a window with a title bar taller than the display, which a 2400 px
	# phone is on most monitors. A borderless one can be any size.
	get_tree().root.borderless = true
	_apply_broken(screen)
	_add_pattern()
	for sz: Vector2i in FRACTIONAL:
		await _check_sharp(screen, sz)
	await _resize(WHOLE)
	check(screen.fit.integer, "%s should be a whole-number fit" % WHOLE)
	check(await screen.capture() == null, "%s: the sharp presenter is still running at a whole-number scale" % WHOLE)
	check(_root_matches_pattern(), "%s: the root viewport no longer shows the pattern 1:1" % WHOLE)
	await _check_sharp(screen, FRACTIONAL[0])
	_finish()


func _apply_broken(screen: ScreenFit) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--broken="):
			var kind := a.trim_prefix("--broken=")
			if kind == "dim":
				screen.shader_code = ScreenFit.SHARP_SHADER.replace("COLOR = vec4(mix(top, bottom, w.y), 1.0);", "COLOR = vec4(mix(top, bottom, w.y) * 0.98, 1.0);")
			else:
				screen.shader_code = BROKEN.get(kind, "")
			print("using a deliberately broken shader: ", kind)


## A random colour per art pixel, above everything, larger than any viewport used here.
func _add_pattern() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 103
	_pattern = Image.create(300, 700, false, Image.FORMAT_RGBA8)
	for y in _pattern.get_height():
		for x in _pattern.get_width():
			_pattern.set_pixel(x, y, Color8(rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255)))
	var layer := CanvasLayer.new()
	layer.layer = 1000
	var spr := Sprite2D.new()
	spr.texture = ImageTexture.create_from_image(_pattern)
	spr.centered = false
	layer.add_child(spr)
	add_child(layer)


func _resize(sz: Vector2i) -> void:
	get_tree().root.size = sz
	for i in 4:
		await get_tree().process_frame
	check(get_tree().root.size == sz, "the window is %s, not %s: the system limited its size, so the checks below mean nothing" % [get_tree().root.size, sz])


func _check_sharp(screen: ScreenFit, sz: Vector2i) -> void:
	await _resize(sz)
	var tag := "%dx%d" % [sz.x, sz.y]
	var root := get_tree().root
	check(not screen.fit.integer, tag + " should be a fractional fit")
	check(_root_matches_pattern(), tag + ": the root viewport does not show the pattern 1:1")
	var img := await screen.capture()
	check(img != null, tag + ": no sharp presenter to read back")
	if img == null:
		return
	img.convert(Image.FORMAT_RGBA8)
	check(img.get_size() == sz, tag + ": presenter picture is %s" % img.get_size())
	if img.get_size() != sz:
		return
	var data := img.get_data()
	# Not black, and not one flat colour (a shader that failed to compile draws nothing).
	var dark := 0
	var samples := 0
	var first := data.slice(0, 3)
	var flat := true
	for i in range(0, data.size(), 4 * 97):
		samples += 1
		if data[i] < 8 and data[i + 1] < 8 and data[i + 2] < 8:
			dark += 1
		if flat and data.slice(i, i + 3) != first:
			flat = false
	check(dark < samples / 50, tag + ": %d%% of the picture is black" % (100 * dark / samples))
	check(not flat, tag + ": the picture is one flat colour")
	# Every device pixel against the shader's maths, in three 160 px squares inside the
	# picture (corner, centre, far corner) and every 11th pixel elsewhere.
	var xf := root.get_final_transform()
	var pic := Rect2(xf.origin, root.get_visible_rect().size * xf.get_scale())
	var vp := root.get_visible_rect().size
	var k := xf.get_scale()
	var inner := Rect2i(Vector2i(pic.position.ceil()), Vector2i(pic.size.floor()) - Vector2i(1, 1))
	var squares := [Rect2i(inner.position, Vector2i(160, 160)),
		Rect2i(inner.get_center() - Vector2i(80, 80), Vector2i(160, 160)),
		Rect2i(inner.end - Vector2i(160, 160), Vector2i(160, 160))]
	var bad := 0
	var solid := 0
	var blended := 0
	var worst := ""
	var px := []
	for r: Rect2i in squares:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				px.append(Vector2i(x, y))
	for y in range(inner.position.y, inner.end.y, 11):
		for x in range(inner.position.x, inner.end.x, 11):
			px.append(Vector2i(x, y))
	for p: Vector2i in px:
		var want := _expected(Vector2(p) + Vector2(0.5, 0.5), pic, vp, k)
		var i := 4 * (p.y * sz.x + p.x)
		var err := maxi(maxi(absi(data[i] - want[0]), absi(data[i + 1] - want[1])), absi(data[i + 2] - want[2]))
		if want[3]:
			solid += 1
		else:
			blended += 1
		if err > TOL:
			bad += 1
			if worst.is_empty():
				worst = " (first at %s: got %d,%d,%d want %d,%d,%d)" % [p, data[i], data[i + 1], data[i + 2], want[0], want[1], want[2]]
	check(bad == 0, tag + ": %d of %d device pixels are not equal art-pixel blocks with coverage-blended edges%s" % [bad, px.size(), worst])
	check(solid > 0 and blended > 0, tag + ": expected both solid and edge pixels (%d solid, %d blended)" % [solid, blended])


## The sharp shader's colour for the device pixel centred at `c`: [r, g, b, solid] where
## solid means the device pixel lies wholly inside one art pixel.
func _expected(c: Vector2, pic: Rect2, vp: Vector2, k: Vector2) -> Array:
	var texel := (c - pic.position) / pic.size * vp
	var d := texel - texel.floor() - Vector2(0.5, 0.5)
	var rng := Vector2(maxf(0.5 - 0.5 / k.x, 0.0), maxf(0.5 - 0.5 / k.y, 0.0))
	var t := texel.floor() + (d - d.clamp(-rng, rng)) * k
	var i := Vector2i(t.floor())
	var w := t - t.floor()
	var top := _px(i).lerp(_px(i + Vector2i(1, 0)), w.x)
	var bottom := _px(i + Vector2i(0, 1)).lerp(_px(i + Vector2i(1, 1)), w.x)
	var col := top.lerp(bottom, w.y)
	var solid := (w.x < 0.001 or w.x > 0.999) and (w.y < 0.001 or w.y > 0.999)
	return [roundi(col.r * 255), roundi(col.g * 255), roundi(col.b * 255), solid]


func _px(p: Vector2i) -> Color:
	var vp := Vector2i(get_tree().root.get_visible_rect().size)
	return _pattern.get_pixelv(p.clamp(Vector2i.ZERO, vp - Vector2i.ONE))


## The root viewport's own picture is the pattern, pixel for pixel (spot checks).
func _root_matches_pattern() -> bool:
	var img := get_tree().root.get_texture().get_image()
	if img == null:
		return false
	for y in range(0, img.get_height(), 7):
		for x in range(0, img.get_width(), 5):
			if not img.get_pixel(x, y).is_equal_approx(_pattern.get_pixel(x, y)):
				return false
	return true


func _finish() -> void:
	if failures.is_empty():
		print("sharp present test: %d checks passed" % passed)
		get_tree().quit(0)
	else:
		for f in failures:
			printerr("FAIL: ", f)
		print("sharp present test: %d failed, %d passed" % [failures.size(), passed])
		get_tree().quit(1)
