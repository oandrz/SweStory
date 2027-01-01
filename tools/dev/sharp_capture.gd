## Dev helper (OIN-103): saves the sharp presenter's final picture, the exact pixels that
## reach the screen on fractional-scale phones, for before/after comparisons with
## pixel_diff.gd. Needs a window (not --headless):
##   godot --path . --script res://tools/dev/sharp_capture.gd -- <out_dir> [WxH ...]
## Default sizes: 1008x2244 and 720x1600. For each size it saves <out_dir>/<scene>_<W>x<H>.png
## for the title screen and the hub (new game, seed 7, first-day sheet open). Game time is
## frozen (Engine.time_scale = 0) so animations can't make two runs differ.
extends SceneTree


func _init() -> void:
	var args := Array(OS.get_cmdline_user_args())
	if args.is_empty() or DisplayServer.get_name() == "headless":
		printerr("usage (windowed): godot --path . --script res://tools/dev/sharp_capture.gd -- <out_dir> [WxH ...]")
		quit(2)
		return
	var out: String = args.pop_front()
	DirAccess.make_dir_recursive_absolute(out)
	var sizes := []
	for a: String in args:
		var p := a.split("x")
		sizes.append(Vector2i(p[0].to_int(), p[1].to_int()))
	if sizes.is_empty():
		sizes = [Vector2i(1008, 2244), Vector2i(720, 1600)]
	Engine.time_scale = 0.0
	await process_frame  # the window exists from here on
	root.borderless = true  # macOS keeps windows with a title bar within the display's height
	var game: Node = root.get_node("Game")
	game.saving_enabled = false
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for scene in ["title", "hub"]:
		if scene == "hub":
			game.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, 7)
		for sz: Vector2i in sizes:
			root.size = sz
			for i in 8:
				await process_frame
			var img := await capture(root.get_node("Screen"))
			if root.size != sz:
				printerr("%dx%d: the system limited the window to %s, not saved" % [sz.x, sz.y, root.size])
				continue
			if img == null:
				printerr("%dx%d: no sharp presenter (whole-number scale?)" % [sz.x, sz.y])
				continue
			var path := out.path_join("%s_%dx%d.png" % [scene, sz.x, sz.y])
			img.save_png(path)
			print("saved ", path, " ", img.get_size())
	quit()


## ScreenFit.capture() where it exists; before OIN-103 the presenter always drew into its
## own render target, so read that.
static func capture(screen: Node) -> Image:
	if screen.has_method("capture"):
		return await screen.capture()
	await RenderingServer.frame_post_draw
	var vp: RID = screen._present_vp
	if not vp.is_valid():
		return null
	return RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(vp))
