## On-device FPS overlay for the 60 fps check (GDD 7.3 item 7). Dev builds only: toggled
## from the debug menu, which itself only exists in debug builds, and toggle() refuses to
## run in a release build as a second guard. It hangs off the tree root, so it stays up
## after the debug menu closes and across Hub rebuilds. Nothing here touches the save.
class_name FpsOverlay
extends CanvasLayer

const VSYNC_NAMES := {
	DisplayServer.VSYNC_DISABLED: "off",
	DisplayServer.VSYNC_ENABLED: "on",
	DisplayServer.VSYNC_ADAPTIVE: "adaptive",
	DisplayServer.VSYNC_MAILBOX: "mailbox",
}
const REDRAW_S := 0.25  # label refresh interval; rebuilding text every frame is wasted work
# Top-left corner of the office view: just below the Hub's top bar and stats bar, which
# start 4 px under the safe-area inset and end ~58 px lower (Hub._build).
const BELOW_HUD_Y := 62.0
const HUB_HALF_W := 133.0

static var _instance: FpsOverlay

var stats := FrameStats.new()
var _label: Label
var _panel: PanelContainer
var _since_redraw := 0.0
var _last_us := 0


static func is_on() -> bool:
	return is_instance_valid(_instance)


## Turns the overlay on or off. Returns the new state.
static func toggle(tree: SceneTree) -> bool:
	if is_on():
		_instance.queue_free()
		_instance = null
		return false
	if not OS.is_debug_build():
		return false
	_instance = FpsOverlay.new()
	tree.root.add_child(_instance)
	return true


static func reset() -> void:
	if is_on():
		_instance.stats.reset()
		_instance._redraw()


func _ready() -> void:
	layer = 128  # above everything, including the debug menu
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.theme = ThemeDB.get_default_theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_panel)
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", 8)
	_panel.add_child(_label)
	_redraw()


func _process(delta: float) -> void:
	# Real wall-clock time between frames. The _process delta is smoothed by Godot
	# (application/run/delta_smoothing) and scaled by Engine.time_scale, so it can hide hitches.
	var now := Time.get_ticks_usec()
	if _last_us > 0:
		stats.add((now - _last_us) / 1000000.0)
	_last_us = now
	_since_redraw += delta
	if _since_redraw >= REDRAW_S:
		_since_redraw = 0.0
		_redraw()


func _redraw() -> void:
	if _label == null:
		return
	_label.text = "\n".join(lines())
	# Re-placed on every redraw so rotation or a safe-area change can't park it on the bars.
	var vp := get_viewport().get_visible_rect().size
	_panel.position = Vector2(floorf(vp.x / 2.0 - HUB_HALF_W) + 2.0, BELOW_HUD_Y + UIKit.safe_margins(vp).y)


func lines() -> PackedStringArray:
	var hz := DisplayServer.screen_get_refresh_rate()
	var vsync := DisplayServer.window_get_vsync_mode()
	return PackedStringArray([
		"FPS %d   low %d (5s)" % [roundi(Engine.get_frames_per_second()), roundi(stats.low_fps())],
		"worst %.1f ms (5s)" % stats.worst_ms(),
		">%d ms: %d of %d frames" % [int(FrameStats.SLOW_MS), stats.slow_frames, stats.frames],
		"display %s  vsync %s  max_fps %s" % [
			("%.0f Hz" % hz) if hz > 0.0 else "? Hz",
			VSYNC_NAMES.get(vsync, str(vsync)),
			str(Engine.max_fps) if Engine.max_fps > 0 else "0 (no cap)"],
	])
