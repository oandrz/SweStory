## Rebuilds res://scenes/smoke/mock_office.tscn: an in-engine copy of the art director's
## reference mock (docs/art_reference/mock_office_v2_270x480.png). It is a smoke test for the
## art import (tiles, pivots, y-sort, seated-worker draw order, fonts, theme). It is not
## gameplay. Layout coordinates are copied from build_world()/add_ui() in art/tools/gen_art_v2.py.
##
## Run after tools/build_art_resources.gd:
##   godot --headless --script res://tools/build_mock_office.gd
extends SceneTree

const OUT := "res://scenes/smoke/mock_office.tscn"
const FRAMES := "res://art/resources/sprite_frames/"
const WORLD_ORIGIN := Vector2(7, 38)  # mock OX, OY
const CHAR_OFFSET := Vector2(-8, -24)  # feet at node position

var scene_root: Node2D
var objects: Node2D


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	scene_root = Node2D.new()
	scene_root.name = "MockOffice"

	var bg_layer := _add(scene_root, CanvasLayer.new(), "Backdrop") as CanvasLayer
	bg_layer.layer = -1
	var bg := _add(bg_layer, ColorRect.new(), "Fill") as ColorRect
	bg.color = Color("2b2135")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)

	var world := _add(scene_root, Node2D.new(), "World") as Node2D
	world.position = WORLD_ORIGIN
	_build_floor(world)
	var wall := _add(world, Node2D.new(), "WallDecor") as Node2D
	objects = _add(world, Node2D.new(), "Objects") as Node2D
	objects.y_sort_enabled = true
	_build_wall_decor(wall)
	_build_objects()
	_build_hud()

	var scene := PackedScene.new()
	var err := scene.pack(scene_root)
	if err == OK:
		err = ResourceSaver.save(scene, OUT)
	if err == OK:
		err = _stabilize_unique_ids(OUT)
	print("wrote " if err == OK else "FAILED ", OUT)
	scene_root.free()
	quit(0 if err == OK else 1)


# ------------------------------------------------------------------ helpers
## PackedScene.pack() gives every node a random `unique_id`, so each rebuild rewrote every
## [node] line. Godot has no script API to set it, so rewrite the saved text with a hash of
## each node's path: the same tree always produces the same file.
func _stabilize_unique_ids(path: String) -> Error:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return FileAccess.get_open_error()
	var name_re := RegEx.create_from_string('^\\[node name="([^"]+)"')
	var parent_re := RegEx.create_from_string(' parent="([^"]*)"')
	var id_re := RegEx.create_from_string(' unique_id=\\d+')
	var used := {}
	var lines := text.split("\n")
	for i in lines.size():
		var n := name_re.search(lines[i])
		if n == null or id_re.search(lines[i]) == null:
			continue
		var p := parent_re.search(lines[i])
		var node_path := n.get_string(1)  # scene root
		if p != null:
			node_path = n.get_string(1) if p.get_string(1) == "." else p.get_string(1) + "/" + n.get_string(1)
		var id := node_path.hash() & 0x7FFFFFFF
		while id == 0 or used.has(id):
			id = (id + 1) & 0x7FFFFFFF
		used[id] = true
		lines[i] = id_re.sub(lines[i], " unique_id=%d" % id)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string("\n".join(lines))
	return OK

func _add(parent: Node, node: Node, node_name: String) -> Node:
	node.name = node_name
	parent.add_child(node, true)
	node.owner = scene_root
	return node


func _tex(name: String) -> Texture2D:
	for dir in ["props", "ui/chips", "ui/icons", "ui/bars", "characters", "ui/emotes", "fx"]:
		var d := DirAccess.open("res://art/" + dir)
		if d == null:
			continue
		for f in d.get_files():
			# exact stem match: "<name>_<size...>.png" (so prop_desk != prop_desk_lamp)
			if f.ends_with(".png") and f.begins_with(name + "_") and f.trim_prefix(name + "_").left(1).is_valid_int():
				return load("res://art/%s/%s" % [dir, f])
	push_error("No texture for " + name)
	return null


## Places a sprite whose top-left in the mock was `tl` (world px). The node position is the
## bottom-centre pivot (manifest pivot.godot_offset), so y-sort works.
func _sprite(parent: Node, name: String, tl: Vector2, parent_origin := Vector2.ZERO,
		hframes := 1, frame := 0, flip := false) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = _tex(name)
	s.hframes = hframes
	s.frame = frame
	s.centered = false
	s.flip_h = flip
	var sz := Vector2(s.texture.get_size()) / Vector2(hframes, 1)
	s.offset = -Vector2(floori(sz.x / 2), sz.y)
	s.position = tl - s.offset - parent_origin
	return _add(parent, s, name.trim_prefix("prop_").to_pascal_case()) as Sprite2D


func _anim(parent: Node, frames: String, anim: String, tl: Vector2, offset: Vector2,
		parent_origin := Vector2.ZERO, play := true, frame := 0) -> AnimatedSprite2D:
	var a := AnimatedSprite2D.new()
	a.sprite_frames = load(FRAMES + frames + ".tres")
	a.animation = anim
	a.frame = frame
	if play:
		a.autoplay = anim
	a.centered = false
	a.offset = offset
	a.position = tl - offset - parent_origin
	return _add(parent, a, frames.trim_prefix("char_").to_pascal_case()) as AnimatedSprite2D


func _bar(parent: Node, variation: String, rect: Rect2, value: float) -> ProgressBar:
	var b := ProgressBar.new()
	b.theme_type_variation = variation
	b.show_percentage = false
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = Vector2.ZERO
	b.value = value
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return _add(parent, b, variation) as ProgressBar


func _label(parent: Node, text: String, pos: Vector2, variation := "") -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.theme_type_variation = variation
	return _add(parent, l, "Label") as Label


# ------------------------------------------------------------------ world
func _build_floor(world: Node2D) -> void:
	var tm := _add(world, TileMapLayer.new(), "Floor") as TileMapLayer
	tm.tile_set = load("res://art/resources/tileset_office.tres")
	# Atlas columns (manifest order).
	const WOOD_A := 0; const WOOD_B := 1; const SHADOW := 2; const RUG := 3; const KITCHEN := 4
	const CONCRETE := 5; const TAPE := 6; const WALL_U := 7; const WALL_L := 8
	for r in 22:
		for c in 16:
			var t: int
			if r == 0: t = WALL_U
			elif r == 1: t = WALL_L
			elif r == 2: t = SHADOW
			elif r == 19: t = TAPE
			elif r > 19: t = CONCRETE
			elif r >= 13 and c >= 10: t = KITCHEN
			elif r >= 14 and r <= 17 and c >= 1 and c <= 6: t = RUG
			elif r >= 6 and r <= 8 and c >= 9 and c <= 12: t = RUG
			else: t = WOOD_B if (r * 7 + c * 3) % 5 == 0 else WOOD_A
			tm.set_cell(Vector2i(c, r), 0, Vector2i(t, 0))
	# 1 px teal border around the lounge rug (drawn in code in the mock too).
	var border := _add(world, Node2D.new(), "LoungeRugBorder") as Node2D
	var rr := Rect2(16, 14 * 16, 6 * 16, 4 * 16)
	for e in [Rect2(rr.position, Vector2(rr.size.x, 1)), Rect2(rr.position + Vector2(0, rr.size.y - 1), Vector2(rr.size.x, 1)),
			Rect2(rr.position, Vector2(1, rr.size.y)), Rect2(rr.position + Vector2(rr.size.x - 1, 0), Vector2(1, rr.size.y))]:
		var cr := _add(border, ColorRect.new(), "Edge") as ColorRect
		cr.color = Color("3f7471")
		cr.position = e.position
		cr.size = e.size
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _build_wall_decor(wall: Node2D) -> void:
	_sprite(wall, "prop_window_day", Vector2(4, 3))
	_sprite(wall, "prop_whiteboard_kanban", Vector2(44, 2))
	_sprite(wall, "prop_build_light", Vector2(96, 6), Vector2.ZERO, 2, 0)  # frame 0 = passing
	_sprite(wall, "prop_metrics_tv", Vector2(112, 4))
	_sprite(wall, "prop_wall_clock", Vector2(152, 8))
	_sprite(wall, "prop_window_day", Vector2(172, 3))


## Desk station. Node sits at the desk's bottom-centre so the whole station y-sorts as one
## unit; children are NOT y-sorted and draw in the required order:
## chair back -> worker -> desk -> desk props -> chips.
func _station(station_name: String, d: Vector2, who: String, props: Array, chips: Array = [],
		tall := false, seat := 9, empty_hire := false) -> Node2D:
	var desk_name := "prop_desk_standing" if tall else "prop_desk"
	var desk_h := 28 if tall else 21
	var st := _add(objects, Node2D.new(), station_name) as Node2D
	var origin := d + Vector2(17, desk_h)
	st.position = origin
	if who != "" and not tall:
		_sprite(st, "prop_chair_back", d + Vector2(seat, -9), origin)
	if who != "":
		var anim := "idle_down" if tall else "type"
		_anim(st, "char_" + who, anim, d + Vector2(seat, -18 if tall else -14), CHAR_OFFSET, origin)
	_sprite(st, desk_name, d, origin)
	for p: Array in props:
		_sprite(st, p[0], d + Vector2(p[1], p[2]), origin)
	if empty_hire:
		_sprite(st, "prop_chair_tucked", d + Vector2(9, -6), origin)
		_sprite(st, "chip_hire", d + Vector2(12, -16), origin)
	for c: Array in chips:
		match c[0]:
			"bar":
				_bar(st, "BarTask", Rect2(d + Vector2(c[1], c[2]) - origin, Vector2(20, 5)), 60)
			"fx":
				_anim(st, "fx_code_glyphs", "default", d + Vector2(c[1], c[2]), Vector2(-4, -10), origin)
			"emote_happy":
				_sprite(st, "emotes", d + Vector2(c[1], c[2]), origin, 3, 0)
			_:
				_sprite(st, c[0], d + Vector2(c[1], c[2]), origin)
	return st


func _build_objects() -> void:
	_sprite(objects, "prop_plant_large", Vector2(208, 16))
	_anim(objects, "prop_server_rack", "default", Vector2(234, 22), Vector2(-9, -34))
	_sprite(objects, "prop_can_green", Vector2(228, 50))

	# Pod A: player + coworker A
	_station("StationPlayer", Vector2(16, 64), "player",
		[["prop_laptop_back_a", 10, -3], ["prop_rubber_duck", 1, -1], ["prop_mug_red", 26, 0], ["prop_succulent", 1, 5]],
		[["marker_you", 7, -45], ["bar", 7, -27], ["fx", 22, -26]])
	_station("StationCoworkerA", Vector2(48, 64), "coworker_a",
		[["prop_monitor_back", 0, -9], ["prop_keyboard_mech", 16, 2], ["prop_headphones", 2, 5], ["prop_photo_frame", 26, -2]],
		[["chip_done", 18, -28]], false, 16)
	_station("StationCoworkerC", Vector2(104, 64), "coworker_c",
		[["prop_laptop_back_b", 10, -3], ["prop_can_blue", 27, -1], ["prop_desk_lamp", 1, -6]],
		[["emote_happy", 18, -36]], true)
	# Pod B: coworker B's empty desk + hire-here desk
	_station("StationCoworkerB", Vector2(16, 150), "",
		[["prop_monitor_back_plain", 1, -9], ["prop_laptop_back_c", 14, -3], ["prop_can_green", 28, -2],
		 ["prop_can_blue", 25, 0], ["prop_headphones", 2, 4]])
	_sprite(objects, "prop_chair_back", Vector2(29, 168))  # pulled out
	_station("StationHire", Vector2(48, 150), "", [], [], false, 9, true)
	_sprite(objects, "prop_plant_large", Vector2(84, 120))

	# Meeting nook
	_sprite(objects, "prop_stool", Vector2(152, 92)); _sprite(objects, "prop_stool", Vector2(186, 92))
	_sprite(objects, "prop_round_table", Vector2(156, 98))
	_sprite(objects, "prop_stool", Vector2(150, 116)); _sprite(objects, "prop_stool", Vector2(188, 116))
	_sprite(objects, "prop_beanbag", Vector2(222, 108))
	_sprite(objects, "prop_plant_large", Vector2(232, 124))

	# Coworker B walking to the kitchen, sleepy. Shadow drawn behind the character.
	var b := _anim(objects, "char_coworker_b", "walk_down", Vector2(127, 174), CHAR_OFFSET, Vector2.ZERO, false, 1)
	var sh := _sprite(b, "char_shadow", Vector2(128, 194), b.position)
	sh.show_behind_parent = true
	_sprite(b, "emotes", Vector2(140, 162), b.position, 3, 2)

	# Lounge
	_sprite(objects, "prop_bookshelf", Vector2(0, 182))
	_sprite(objects, "prop_sofa", Vector2(40, 222))
	_sprite(objects, "prop_beanbag", Vector2(86, 240))
	_sprite(objects, "prop_plant_large", Vector2(92, 200))
	_sprite(objects, "prop_beanbag", Vector2(124, 248)); _sprite(objects, "prop_plant_large", Vector2(136, 226))
	# Kitchen
	# Coffee machine and mug sit ON the counter: children of it, so they draw on top regardless of y-sort.
	var counter := _sprite(objects, "prop_kitchen_counter", Vector2(162, 204))
	_sprite(counter, "prop_coffee_machine", Vector2(168, 194), counter.position)
	_sprite(counter, "prop_mug_green", Vector2(186, 199), counter.position)
	_sprite(objects, "prop_fridge", Vector2(214, 190)); _sprite(objects, "prop_water_cooler", Vector2(236, 200))


# ------------------------------------------------------------------ HUD
func _build_hud() -> void:
	var layer := _add(scene_root, CanvasLayer.new(), "HUD") as CanvasLayer
	var ui := _add(layer, Control.new(), "Root") as Control
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Top bar
	var top := _add(ui, Panel.new(), "TopBar") as Panel
	top.position = Vector2(2, 2)
	top.size = Vector2(266, 32)
	_icon(top, "icon_money", Vector2(4, 8))
	_label(top, "$1,250", Vector2(22, 11), "LabelBold")
	_icon(top, "icon_energy", Vector2(84, 8))
	var energy := _bar(top, "BarEnergy", Rect2(101, 12, 40, 7), 70)
	# 10-pip overlay drawn over the fill. A ProgressBar has no over texture, so it's a child
	# TextureRect (manifest allows either). Native 40x7, never stretched.
	_icon(energy, "bar_ticks_energy_seg10", Vector2.ZERO).name = "Ticks"
	_label(top, "7/10", Vector2(145, 11))
	_icon(top, "icon_calendar", Vector2(176, 8))
	_label(top, "Mon 9:40", Vector2(194, 11))

	# Expansion button over the concrete strip (world row 19 + 14 px), centred on the world
	# like the mock: text width 45 + 11 px padding.
	var exp := _add(ui, Button.new(), "ExpandButton") as Button
	exp.text = "Expand +"
	exp.size = Vector2(56, 17)
	exp.position = Vector2(WORLD_ORIGIN.x + floorf((256 - 55) / 2.0), 38 + 19 * 16 + 14)

	# Bottom bar, anchored to the bottom edge so taller phones keep it at the thumb.
	var bottom := _add(ui, Control.new(), "BottomBar") as Control
	bottom.anchor_top = 1.0; bottom.anchor_bottom = 1.0; bottom.anchor_right = 1.0
	bottom.offset_top = -88; bottom.offset_bottom = 0
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for row in [[0, "4a3a52", 88], [0, "2b2135", 1], [1, "7a6e7f", 1]]:
		var cr := _add(bottom, ColorRect.new(), "Bg") as ColorRect
		cr.color = Color(row[1]); cr.position = Vector2(0, row[0]); cr.size = Vector2(270, row[2])
		cr.set_anchor(SIDE_RIGHT, 1.0); cr.offset_right = 0
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var group := ButtonGroup.new()
	var labels := [["Work", "icon_code"], ["Learn", "icon_star"], ["Chat", "icon_social"], ["Rest", "icon_heart"]]
	for i in labels.size():
		var btn := _add(bottom, Button.new(), labels[i][0] + "Button") as Button
		btn.text = labels[i][0]
		btn.icon = _tex(labels[i][1])
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		btn.theme_type_variation = "ButtonTab"
		btn.toggle_mode = true
		btn.button_group = group
		btn.button_pressed = i == 0
		btn.position = Vector2(6 + i * 66, 8)
		btn.size = Vector2(60, 45)

	# Stats strip
	var sy := 60.0
	var x := 6.0
	for it in [["icon_code", 60, "12", "BarSkill"], ["icon_social", 25, "5", "BarSocial"], ["icon_heart", 80, "", "BarProgress"]]:
		_icon(bottom, it[0], Vector2(x, sy - 2))
		_bar(bottom, it[3], Rect2(x + 17, sy + 3, 30, 7), it[1])
		if it[2] != "":
			_label(bottom, it[2], Vector2(x + 51, sy + 1), "LabelLight")
		x += 51 + (it[2].length() * 6 + 8 if it[2] != "" else 4)
	var lv := _add(bottom, PanelContainer.new(), "LevelChip") as PanelContainer
	lv.theme_type_variation = "PanelChip"
	lv.position = Vector2(232, sy - 1)
	var lvl := _label(lv, "Lv 2", Vector2.ZERO, "LabelChip")
	lvl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _icon(parent: Node, name: String, pos: Vector2) -> TextureRect:
	var t := TextureRect.new()
	t.texture = _tex(name)
	t.position = pos
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return _add(parent, t, name.to_pascal_case()) as TextureRect
