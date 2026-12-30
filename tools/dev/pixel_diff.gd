## Dev helper: counts pixels that differ between two same-size PNGs, overall and per HUD
## region, and optionally writes a diff mask (differing pixels red over a dimmed copy of A).
##   godot --headless --script res://tools/dev/pixel_diff.gd -- <a.png> <b.png> [diff.png] [--tol=N]
## --tol=N ignores per-channel differences up to N (0-255). Use it to separate layout
## mismatches from small colour shifts (e.g. tint).
## Typical use: compare a screenshot.gd capture with docs/art_reference/mock_office_v2_270x480.png.
extends SceneTree

## Regions of the 270x480 layout (x, y, w, h). The world animates, so the HUD regions are the
## stable numbers to compare.
const REGIONS := {
	"top_bar": Rect2i(0, 0, 270, 36),
	"expand_button": Rect2i(104, 354, 66, 25),
	"bottom_bar": Rect2i(0, 392, 270, 88),
	"level_chip": Rect2i(228, 448, 42, 20),
	"energy_bar": Rect2i(103, 14, 40, 7),
	"task_bar": Rect2i(30, 75, 20, 5),  # player's worker task bar
}


func _init() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var tol := 0.0
	for arg: String in args.duplicate():
		if arg.begins_with("--tol="):
			tol = arg.trim_prefix("--tol=").to_float() / 255.0
			args.erase(arg)
	if args.size() < 2:
		printerr("usage: -- <a.png> <b.png> [diff.png] [--tol=N]")
		quit(2)
		return
	var a := Image.load_from_file(args[0])
	var b := Image.load_from_file(args[1])
	a.convert(Image.FORMAT_RGBA8)
	b.convert(Image.FORMAT_RGBA8)
	if a.get_size() != b.get_size():
		printerr("size mismatch ", a.get_size(), " vs ", b.get_size())
		quit(2)
		return
	var mask := Image.create(a.get_width(), a.get_height(), false, Image.FORMAT_RGBA8)
	var total := 0
	for y in a.get_height():
		for x in a.get_width():
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if maxf(maxf(absf(ca.r - cb.r), absf(ca.g - cb.g)), maxf(absf(ca.b - cb.b), absf(ca.a - cb.a))) > tol + 0.001:
				total += 1
				mask.set_pixel(x, y, Color.RED)
			else:
				mask.set_pixel(x, y, ca.darkened(0.7))
	print("all: %d" % total)
	for key: String in REGIONS:
		var r: Rect2i = REGIONS[key]
		var n := 0
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if mask.get_pixel(x, y) == Color.RED:
					n += 1
		print("%s: %d" % [key, n])
	if args.size() > 2:
		mask.save_png(args[2])
	quit()
