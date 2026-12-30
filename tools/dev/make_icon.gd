## Builds res://icon.png (192x192) from the art pack: the player's idle frame at 6x on the
## palette's dusk background with a butter border. Re-run if the player sprite changes.
##   godot --headless --script res://tools/dev/make_icon.gd
extends SceneTree

func _init() -> void:
	var sheet := Image.load_from_file(ProjectSettings.globalize_path("res://art/characters/char_player_64x120.png"))
	var frame := sheet.get_region(Rect2i(0, 0, 16, 24))
	frame.resize(96, 144, Image.INTERPOLATE_NEAREST)
	var img := Image.create(192, 192, false, Image.FORMAT_RGBA8)
	img.fill(Color("f7d774"))
	img.fill_rect(Rect2i(8, 8, 176, 176), Color("4a3a52"))
	img.fill_rect(Rect2i(8, 150, 176, 34), Color("c98f5a"))
	img.blend_rect(frame, Rect2i(0, 0, 96, 144), Vector2i(48, 26))
	img.save_png(ProjectSettings.globalize_path("res://icon.png"))
	print("wrote res://icon.png")
	quit()
