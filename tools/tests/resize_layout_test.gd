## Window-resize layout test (OIN-37). Runs as a scene so the real autoloads and Main are used:
##   godot --headless --path . res://tools/tests/resize_layout_test.tscn
## Opens the hub with a sheet up, then resizes the window the way rotation and
## folding/unfolding do on Android. The play column and the open sheet must stay centred
## and on screen at every size. Never writes the player's save.
extends Node

## Window sizes in device pixels: phone, Pixel Fold inner (letterboxed and full screen),
## Pixel Fold cover, Pixel Tablet portrait and landscape, and back to the phone.
const SIZES := [
	Vector2i(1080, 1920), Vector2i(1380, 1840), Vector2i(2208, 1840), Vector2i(1080, 2092),
	Vector2i(1600, 2560), Vector2i(2560, 1600), Vector2i(1080, 1920),
]

var failures: Array = []
var passed := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	Game.saving_enabled = false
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
	for sz in SIZES:
		root.size = sz
		for i in 3:
			await get_tree().process_frame
		_check_layout(hub, sz)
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


func _finish() -> void:
	if failures.is_empty():
		print("resize layout test: %d checks passed" % passed)
		get_tree().quit(0)
	else:
		for f in failures:
			printerr("FAIL: ", f)
		print("resize layout test: %d failed, %d passed" % [failures.size(), passed])
		get_tree().quit(1)
