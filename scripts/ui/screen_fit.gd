## Fits the game to the screen (OIN-88). Autoload `Screen`.
##
## The game is laid out in art pixels on a viewport that is at least 268x480 (the 266 px
## play column plus 1 px each side). Each window size gets its own viewport size and scale:
## - **Whole-number scale** wherever it fills the screen: phones where the play column
##   then takes at least 90% of the width (1080, 1344 and 1440 px wide), tablets, foldables,
##   landscape and desktop windows. Pixels stay exactly square, as before.
## - **Fractional scale** on phones where a whole number would leave the column too narrow
##   (1008 and 720 px wide). Godot's own fractional blit is nearest-neighbour, which makes
##   some art pixels a device pixel wider than others. Instead, the root viewport is
##   detached from the screen and copied to it by a separate window-sized viewport that
##   draws one full-screen quad with a sharp-bilinear shader: every art pixel is an
##   equal-sized solid block, and only the one device pixel on a block edge that straddles
##   two art pixels is blended. This costs more than Godot's single blit: the presenter's
##   render target is cleared and drawn, then copied to the screen. OIN-103 trimmed it to
##   that: blending is off, and there is no full-window rectangle under the picture. Drawing
##   straight to the screen (`viewport_set_render_direct_to_screen`) would skip the copy, but
##   on Android's GLES3 it turns the picture upside down, so it is not used.
## In both cases the viewport size is chosen so the picture covers the window to within one
## art pixel on each axis, and Godot's own stretch transform still maps input, so touches
## land on what is drawn.
class_name ScreenFit
extends Node

## Emitted at the end of every re-fit, after the new stretch is applied. Listen to this as
## well as `size_changed`: two sizes can share a viewport size but not a scale (1080x2400
## and 720x1600 are both 270x600), and Godot sends no `size_changed` then, yet the
## safe-area insets in viewport pixels still change.
signal fitted

const MIN_W := 268  # the 266 px play column plus a 1 px margin each side
const MIN_H := 480  # the hub needs 480 px of height
const BASE_W := 270  # fractional scale fits this width (the hub's design width)
const COLUMN_W := 266
const MIN_COLUMN_SHARE := 0.9  # on phones, the column takes at least 90% of the width
const PHONE_ASPECT := 1.7  # height / width at or above this counts as a portrait phone

const SHARP_SHADER := """
shader_type canvas_item;
// Every pixel is written opaque, so skip blending and lighting (OIN-103).
render_mode unshaded, blend_disabled;
// Sharp bilinear: each art pixel is an equal solid block of device pixels. Only the device
// pixel that straddles two art pixels is blended, so fractional scales keep even pixels.
uniform vec2 scale = vec2(1.0); // device pixels per art pixel
uniform sampler2D game : filter_nearest, repeat_disable; // the root viewport's picture
vec3 px(ivec2 p, ivec2 last) {
	return texelFetch(game, clamp(p, ivec2(0), last), 0).rgb;
}
void fragment() {
	ivec2 size = textureSize(game, 0);
	vec2 texel = UV * vec2(size);
	vec2 d = fract(texel) - 0.5;
	// Below 1x (a window under 270x480) there is no solid centre; clamp so the shader
	// falls back to plain bilinear instead of an undefined clamp(lo > hi).
	vec2 range = max(0.5 - 0.5 / scale, vec2(0.0));
	// Texel-space sample point, pulled to the texel centre except within one device pixel
	// of an edge. The blend is done by hand because GLES3 does not apply a linear filter
	// to the root viewport's texture.
	vec2 t = floor(texel) + (d - clamp(d, -range, range)) * scale;
	vec2 i = floor(t);
	vec2 w = t - i;
	ivec2 p = ivec2(i);
	ivec2 last = size - 1;
	vec3 top = mix(px(p, last), px(p + ivec2(1, 0), last), w.x);
	vec3 bottom = mix(px(p + ivec2(0, 1), last), px(p + ivec2(1, 1), last), w.x);
	COLOR = vec4(mix(top, bottom, w.y), 1.0);
}
"""

## The current fit, as returned by compute().
var fit := {}
## Tests only: a made-up safe rectangle in window pixels, used by UIKit.safe_margins()
## instead of the display's (which is empty on desktop). Ignored while it has no area.
var safe_area_override := Rect2()
## Tests only: the presenter's shader source, read when the presenter is created. Lets the
## sharp-present test prove that it catches a broken shader.
var shader_code := SHARP_SHADER
var _win := Vector2i.ZERO
var _xf := Transform2D()
# Sharp presenter (fractional fits only): a bare RenderingServer viewport with no parent,
# so it draws after the root viewport in the same frame.
var _present_vp := RID()
var _present_canvas := RID()
var _present_item := RID()
var _material: ShaderMaterial


## Viewport size and scale for a window of `win` device pixels. Pure, so tests can call it.
## Returns {viewport: Vector2i, scale: float, integer: bool}.
static func compute(win: Vector2i) -> Dictionary:
	var w := float(maxi(win.x, 1))
	var h := float(maxi(win.y, 1))
	var s := floori(minf(w / MIN_W, h / MIN_H))
	var phone := h / w >= PHONE_ASPECT
	if s >= 1 and (not phone or COLUMN_W * s >= MIN_COLUMN_SHARE * w):
		return {"viewport": Vector2i(floori(w / s), floori(h / s)), "scale": float(s), "integer": true}
	var f := minf(w / BASE_W, h / MIN_H)
	# The small epsilon keeps 1008 / 3.7333 from flooring to 269.
	return {"viewport": Vector2i(floori(w / f + 0.001), floori(h / f + 0.001)), "scale": f, "integer": false}


## Safe-area insets in viewport pixels: left, top, right, bottom. `safe` is the display's
## safe rectangle in window pixels and `xf` maps viewport pixels to window pixels (the
## root's final transform). Only the part of a cutout or system bar that overlaps the
## picture counts, so nothing is inset twice. Rounded up to whole art pixels.
static func safe_insets(safe: Rect2, xf: Transform2D, vp: Vector2) -> Vector4:
	var k := xf.get_scale()
	var pic := Rect2(xf.origin, vp * k)
	return Vector4(
		ceilf(maxf(0.0, safe.position.x - pic.position.x) / k.x - 0.001),
		ceilf(maxf(0.0, safe.position.y - pic.position.y) / k.y - 0.001),
		ceilf(maxf(0.0, pic.end.x - safe.end.x) / k.x - 0.001),
		ceilf(maxf(0.0, pic.end.y - safe.end.y) / k.y - 0.001))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000  # re-fit before anything else lays out in a frame
	_refit()


func _exit_tree() -> void:
	_free_presenter()


func _process(_delta: float) -> void:
	var root := get_tree().root
	if root.size != _win:
		_refit()
	elif _present_vp.is_valid():
		_sync_presenter()


## Called whenever the window size changes (rotation, fold/unfold, split screen).
func _refit() -> void:
	var root := get_tree().root
	_win = root.size
	fit = compute(_win)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER if fit.integer else Window.CONTENT_SCALE_STRETCH_FRACTIONAL
	root.content_scale_size = fit.viewport
	_xf = Transform2D(0, Vector2(-1, -1))  # force the presenter to re-place its quad
	# Rendering is off in headless runs; the stretch above is all the tests need.
	if fit.integer or DisplayServer.get_name() == "headless":
		_free_presenter()
	else:
		_sync_presenter()
	fitted.emit()


func _sync_presenter() -> void:
	var root := get_tree().root
	if not _present_vp.is_valid():
		_make_presenter()
	var xf := root.get_final_transform()
	if xf != _xf:
		_xf = xf
		var k := xf.get_scale()
		var rs := RenderingServer
		rs.viewport_set_size(_present_vp, _win.x, _win.y)
		var vp := root.get_visible_rect().size
		var pic := Rect2(xf.origin, vp * k)
		var win := Vector2(_win)
		var tex := root.get_texture().get_rid()
		rs.canvas_item_clear(_present_item)
		# Godot rounds the picture's rectangle (1008x2244 puts it at y = 1..2244), so up to an
		# art pixel per edge is left over. Those strips show the picture stretched to the whole
		# window, through the same shader: the pixels a full-window quad under the picture
		# used to give them, without filling the whole window twice (OIN-103). The strips
		# share the picture's edges, so every pixel is drawn once.
		for strip: Rect2 in [Rect2(0, 0, win.x, pic.position.y), Rect2(0, pic.end.y, win.x, win.y - pic.end.y),
				Rect2(0, pic.position.y, pic.position.x, pic.size.y), Rect2(pic.end.x, pic.position.y, win.x - pic.end.x, pic.size.y)]:
			if strip.has_area():
				rs.canvas_item_add_texture_rect_region(_present_item, strip, tex, Rect2(strip.position * vp / win, strip.size * vp / win))
		rs.canvas_item_add_texture_rect(_present_item, pic, tex)
		_material.set_shader_parameter("scale", k)
		_material.set_shader_parameter("game", root.get_texture())
		rs.viewport_attach_to_screen(_present_vp, Rect2(Vector2.ZERO, Vector2(_win)), DisplayServer.MAIN_WINDOW_ID)
	# Godot re-attaches the root viewport whenever its stretch changes. Detach it again so
	# only the sharp copy reaches the screen. Only INVALID_WINDOW_ID detaches; an empty rect
	# on the main window would still blit the root at its native size every frame.
	RenderingServer.viewport_attach_to_screen(root.get_viewport_rid(), Rect2(), DisplayServer.INVALID_WINDOW_ID)


## Tests and dev tools: the presenter's next frame as an Image (its render target, which
## Godot copies 1:1 to the screen), or null on a whole-number fit.
func capture() -> Image:
	if not _present_vp.is_valid():
		return null
	var vp := _present_vp
	await RenderingServer.frame_post_draw
	if vp != _present_vp:  # freed or replaced by a re-fit meanwhile
		return null
	return RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(vp))


func _make_presenter() -> void:
	var rs := RenderingServer
	var root := get_tree().root
	_material = ShaderMaterial.new()
	_material.shader = Shader.new()
	_material.shader.code = shader_code
	_present_vp = rs.viewport_create()
	_present_canvas = rs.canvas_create()
	_present_item = rs.canvas_item_create()
	rs.viewport_attach_canvas(_present_vp, _present_canvas)
	rs.canvas_item_set_parent(_present_item, _present_canvas)
	rs.canvas_item_set_material(_present_item, _material.get_rid())
	rs.viewport_set_update_mode(_present_vp, RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	rs.viewport_set_active(_present_vp, true)
	# Not attached to the screen, the root would otherwise only redraw while its texture
	# is in use; always redraw it so the copy is never a frame behind.
	rs.viewport_set_update_mode(root.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ALWAYS)


func _free_presenter() -> void:
	if not _present_vp.is_valid():
		return
	var rs := RenderingServer
	rs.viewport_attach_to_screen(_present_vp, Rect2(), DisplayServer.INVALID_WINDOW_ID)
	rs.free_rid(_present_item)
	rs.free_rid(_present_canvas)
	rs.free_rid(_present_vp)
	_present_vp = RID()
	_present_canvas = RID()
	_present_item = RID()
	_material = null
	if is_inside_tree():
		var root := get_tree().root
		rs.viewport_set_update_mode(root.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_WHEN_VISIBLE)
		# Give the screen back to the root at Godot's own stretch rectangle.
		var xf := root.get_final_transform()
		rs.viewport_attach_to_screen(root.get_viewport_rid(), Rect2(xf.origin, root.get_visible_rect().size * xf.get_scale()), DisplayServer.MAIN_WINDOW_ID)
