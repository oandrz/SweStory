## Builds Godot resources from the art pack manifest (res://art/manifest.json).
##
## Outputs (overwritten on every run, do not hand-edit):
##   res://art/resources/tileset_office.tres          TileSet (16 px atlas, wall collision, "tile_name" custom data)
##   res://art/resources/sprite_frames/*.tres         SpriteFrames for characters and animated strips
##   res://ui/theme/swestory_theme.tres               Project theme (Desk 9 font, 9-slice panels, buttons, bars)
##
## Run from the project root (after an import pass so textures exist):
##   godot --headless --import
##   godot --headless --script res://tools/build_art_resources.gd
extends SceneTree

const MANIFEST := "res://art/manifest.json"
const OUT_TILESET := "res://art/resources/tileset_office.tres"
const OUT_FRAMES_DIR := "res://art/resources/sprite_frames"
const OUT_THEME := "res://ui/theme/swestory_theme.tres"

# Palette keys from art/tools/gen_art_v2.py (Cozy 32 v2).
const INK := Color("2b2135")      # K: outline / text on light panels
const CREAM := Color("f4ece1")    # W: text on dark panels

var _failed := false


func _init() -> void:
	var manifest := _load_manifest()
	if manifest.is_empty():
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_FRAMES_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_THEME.get_base_dir()))

	for asset: Dictionary in manifest["assets"]:
		match asset["kind"]:
			"tileset_atlas":
				_save(_build_tileset(asset), OUT_TILESET)
			"character_sheet":
				_save(_build_character_frames(asset), "%s/%s.tres" % [OUT_FRAMES_DIR, _stem(asset)])
			"sprite_strip":
				if asset["frames"].has("fps"):  # animated strips only (build light / emotes are state frames)
					_save(_build_strip_frames(asset), "%s/%s.tres" % [OUT_FRAMES_DIR, _stem(asset)])
	_save(_build_theme(), OUT_THEME)
	quit(1 if _failed else 0)


func _load_manifest() -> Dictionary:
	var text := FileAccess.get_file_as_string(MANIFEST)
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Could not parse %s" % MANIFEST)
		return {}
	return data


func _tex(rel: String) -> Texture2D:
	var t: Texture2D = load("res://art/" + rel)
	if t == null:
		push_error("Missing texture res://art/%s (run `godot --headless --import` first)" % rel)
		_failed = true
	return t


## "characters/char_player_64x120.png" -> "char_player"; strips drop size/frame suffixes too.
func _stem(asset: Dictionary) -> String:
	var parts: PackedStringArray = asset["path"].get_file().get_basename().split("_")
	var keep: PackedStringArray = []
	for p in parts:
		if p.contains("x") and p.replace("x", "").is_valid_int():
			break
		keep.append(p)
	return "_".join(keep)


func _save(res: Resource, path: String) -> void:
	var err := ResourceSaver.save(res, path)
	if err != OK:
		push_error("Failed to save %s (%s)" % [path, error_string(err)])
		_failed = true
	else:
		print("wrote ", path)


# ------------------------------------------------------------------ TileSet
func _build_tileset(asset: Dictionary) -> TileSet:
	var size: Array = asset["frames"]["tile_size"]
	var tile_size := Vector2i(int(size[0]), int(size[1]))
	var names: Array = asset["frames"]["names"]

	var ts := TileSet.new()
	ts.tile_size = tile_size
	ts.add_physics_layer()
	ts.add_custom_data_layer()
	ts.set_custom_data_layer_name(0, "tile_name")
	ts.set_custom_data_layer_type(0, TYPE_STRING)

	var src := TileSetAtlasSource.new()
	src.texture = _tex(asset["path"])
	src.texture_region_size = tile_size
	ts.add_source(src, 0)

	var half := Vector2(tile_size) / 2.0
	var box := PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])
	for i in names.size():
		var coords := Vector2i(i, 0)
		src.create_tile(coords)
		var td := src.get_tile_data(coords, 0)
		td.set_custom_data("tile_name", names[i])
		if String(names[i]).begins_with("wall_"):  # manifest: "Collision: wall_upper, wall_lower"
			td.add_collision_polygon(0)
			td.set_collision_polygon_points(0, 0, box)
	return ts


# ------------------------------------------------------------------ SpriteFrames
func _frame(tex: Texture2D, rect: Rect2) -> AtlasTexture:
	var a := AtlasTexture.new()
	a.atlas = tex
	a.region = rect
	return a


func _build_character_frames(asset: Dictionary) -> SpriteFrames:
	var tex := _tex(asset["path"])
	var cell: Array = asset["frames"]["cell"]
	var cw := int(cell[0])
	var ch := int(cell[1])
	var sf := SpriteFrames.new()
	sf.remove_animation(&"default")
	var anims: Dictionary = asset["frames"]["animations"]
	for anim_name: String in anims:
		var a: Dictionary = anims[anim_name]
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, float(a["fps"]))
		sf.set_animation_loop(anim_name, true)
		for f in a["frames"]:
			sf.add_frame(anim_name, _frame(tex, Rect2(int(f) * cw, int(a["row"]) * ch, cw, ch)))
	return sf


func _build_strip_frames(asset: Dictionary) -> SpriteFrames:
	var tex := _tex(asset["path"])
	var cell: Array = asset["frames"]["cell"]
	var sf := SpriteFrames.new()
	sf.set_animation_speed(&"default", float(asset["frames"]["fps"]))
	sf.set_animation_loop(&"default", true)
	for i in int(asset["frames"]["hframes"]):
		sf.add_frame(&"default", _frame(tex, Rect2(i * int(cell[0]), 0, int(cell[0]), int(cell[1]))))
	return sf


# ------------------------------------------------------------------ Theme
func _nine(rel: String, margin: int, content := -1) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = _tex(rel)
	sb.set_texture_margin_all(margin)
	sb.set_content_margin_all(content if content >= 0 else margin + 1)
	return sb


func _bar_fill(rel: String) -> StyleBoxTexture:
	# 6x5 fill: 1 px highlight row on top, stretched. Inset 1 px inside the bar frame.
	var sb := StyleBoxTexture.new()
	sb.texture = _tex(rel)
	sb.texture_margin_top = 1
	sb.set_expand_margin_all(-1)
	return sb


func _build_theme() -> Theme:
	var th := Theme.new()
	th.default_font = load("res://art/fonts/desk9.fnt")
	th.default_font_size = 13  # Desk 9 is a 13 px line bitmap font; never use other sizes.
	var bold: Font = load("res://art/fonts/desk9_bold.fnt")

	var light := _nine("ui/panels/panel_light_12.png", 3, 4)
	var selected := _nine("ui/panels/panel_selected_12.png", 3, 4)
	var dark := _nine("ui/panels/panel_dark_12.png", 3, 4)

	# Labels: ink on light panels by default.
	th.set_color("font_color", "Label", INK)
	th.set_type_variation("LabelBold", "Label")  # money and level values
	th.set_font("font", "LabelBold", bold)
	th.set_type_variation("LabelLight", "Label")  # on dark panels
	th.set_color("font_color", "LabelLight", CREAM)
	# Bold text inside a chip. Desk 9's 13 px line has 4 rows below the cap baseline but the
	# deepest descender uses 2, so trim the last 2 rows to fit text into the 15 px chip.
	var bold_tight := FontVariation.new()
	bold_tight.base_font = bold
	bold_tight.spacing_bottom = -2
	th.set_type_variation("LabelChip", "LabelBold")
	th.set_font("font", "LabelChip", bold_tight)

	# Panels
	for t: String in ["Panel", "PanelContainer"]:
		th.set_stylebox("panel", t, light)
	th.set_type_variation("PanelDark", "PanelContainer")
	th.set_stylebox("panel", "PanelDark", dark)
	th.set_type_variation("PanelSelected", "PanelContainer")
	th.set_stylebox("panel", "PanelSelected", selected)

	# Buttons: light panel, selected (butter yellow) when pressed / toggled on.
	# Glyph rows start at the top of the 13 px Desk 9 line, so the top padding is where the
	# text sits: 4 px (border + highlight + 2) like the mock, 4 + 13 = 17 px tall.
	_button_styles(th, "Button", 4, 0)
	th.set_type_variation("ButtonTab", "Button")  # icon-over-text tab (Work/Learn/Chat/Rest), 45 px tall
	_button_styles(th, "ButtonTab", 3, 0)
	for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		th.set_color(c, "Button", INK)
	th.set_color("font_disabled_color", "Button", Color(INK, 0.5))
	th.set_constant("h_separation", "Button", 4)

	# Small yellow chip (e.g. "Lv 2"): selected panel, text 3 px below the top edge so it
	# clears the highlight row. Pair it with a LabelChip label: 3 + 11 + 1 = 15 px tall.
	th.set_type_variation("PanelChip", "PanelContainer")
	var chip: StyleBoxTexture = selected.duplicate()
	chip.content_margin_top = 3
	chip.content_margin_bottom = 1
	th.set_stylebox("panel", "PanelChip", chip)

	# Progress bars: dark frame + coloured fill. Variations per stat colour.
	var frame := _nine("ui/bars/bar_frame_8x7.png", 2, 0)
	th.set_stylebox("background", "ProgressBar", frame)
	th.set_stylebox("fill", "ProgressBar", _bar_fill("ui/bars/bar_fill_progress_6x5.png"))
	th.set_color("font_color", "ProgressBar", CREAM)
	for v: String in ["energy", "progress", "skill", "social"]:
		var type_name := "Bar" + v.capitalize()
		th.set_type_variation(type_name, "ProgressBar")
		th.set_stylebox("fill", type_name, _bar_fill("ui/bars/bar_fill_%s_6x5.png" % v))
	# Worker task bar (20x5 over a worker's head): small frame, 9-slice 1 px, and a 6x3 fill
	# inset 1 px (inner 18x3). The fill is already 3 px tall, so it only stretches horizontally.
	th.set_type_variation("BarTask", "ProgressBar")
	th.set_stylebox("background", "BarTask", _nine("ui/bars/bar_frame_small_8x5.png", 1, 0))
	var task_fill := StyleBoxTexture.new()
	task_fill.texture = _tex("ui/bars/bar_fill_task_6x3.png")
	task_fill.set_expand_margin_all(-1)
	th.set_stylebox("fill", "BarTask", task_fill)
	return th


func _button_styles(th: Theme, type_name: String, pad_top: int, pad_bottom: int) -> void:
	var states := {
		"normal": "panel_light_12", "hover": "panel_light_12", "disabled": "panel_light_12",
		"pressed": "panel_selected_12", "hover_pressed": "panel_selected_12",
	}
	for state: String in states:
		var sb := _nine("ui/panels/%s.png" % states[state], 3, 4)
		sb.content_margin_top = pad_top
		sb.content_margin_bottom = pad_bottom
		if state == "disabled":
			sb.modulate_color = Color(1, 1, 1, 0.6)
		th.set_stylebox(state, type_name, sb)
	th.set_stylebox("focus", type_name, StyleBoxEmpty.new())
