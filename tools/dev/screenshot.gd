## Dev helper: renders a scene for a few frames and saves a PNG of the viewport.
##   godot --path . --resolution 270x480 --script res://tools/dev/screenshot.gd -- <scene> <out.png>
extends SceneTree

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var scene_path := args[0] if args.size() > 0 else "res://scenes/smoke/mock_office.tscn"
	var out := args[1] if args.size() > 1 else "user://screenshot.png"
	root.add_child((load(scene_path) as PackedScene).instantiate())
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	quit()
