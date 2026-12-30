## Top-down office scene (GDD 6.2 band 3), built from the starter art pack at runtime.
## 16 x 14 tiles (256 x 224 px). Meeting nook top-left, coffee corner top-right, teammate
## desks in the middle, player desk front-centre, Null wandering. Walking is cosmetic only.
## Also builds the Home scene used on weekends, when unemployed and while away.
class_name OfficeView
extends Node2D

const W := 256
const H := 224
const CHAR_OFFSET := Vector2(-8, -24)
const FRAMES := "res://art/resources/sprite_frames/"
const EVENING_TINT := Color(0.78, 0.76, 0.98)  # ~25% blue-violet (GDD 6.0)
const EMPLOYER_TINT := {"pebblebyte": Color(1.0, 0.97, 0.92), "harborline": Color.WHITE, "omnistack": Color(0.94, 0.97, 1.0)}

# Tile atlas columns (manifest order).
const WOOD_A := 0
const WOOD_B := 1
const SHADOW := 2
const RUG := 3
const KITCHEN := 4
const WALL_U := 7
const WALL_L := 8

var office: Node2D
var home: Node2D
var objects: Node2D
var floor_layer: TileMapLayer
var player_seated: AnimatedSprite2D
var player_walker: AnimatedSprite2D
var player_marker: Sprite2D
var desk_overlays := {}
var build_light: Sprite2D
var windows: Array = []
var cat: CatSprite
var home_worker: AnimatedSprite2D
var _tex_cache := {}
var _walk_tween: Tween
var _cat_points := [Vector2(52, 206), Vector2(206, 196), Vector2(236, 104), Vector2(150, 86)]
var _cat_index := 0

const SEAT := Vector2(9, -14)
const PLAYER_DESK := Vector2(111, 168)
const SPOTS := {
	"coffee": Vector2(206, 74), "walk": Vector2(150, 206), "meeting": Vector2(40, 104),
	"review": Vector2(75, 150), "help": Vector2(150, 150), "desk": Vector2(128, 200),
}


func _ready() -> void:
	office = Node2D.new()
	add_child(office)
	_build_office()
	home = Node2D.new()
	add_child(home)
	_build_home()
	home.visible = false
	_wander_cat()


# ---------------------------------------------------------------------------- helpers
func _tex(name: String) -> Texture2D:
	if _tex_cache.has(name):
		return _tex_cache[name]
	for dir in ["props", "ui/chips", "ui/icons", "characters", "ui/emotes", "fx"]:
		var d := DirAccess.open("res://art/" + dir)
		if d == null:
			continue
		for f in d.get_files():
			var file := f.trim_suffix(".import")
			if file.ends_with(".png") and file.begins_with(name + "_") and file.trim_prefix(name + "_").left(1).is_valid_int():
				var t: Texture2D = load("res://art/%s/%s" % [dir, file])
				_tex_cache[name] = t
				return t
	push_warning("no texture " + name)
	return null


## Sprite whose top-left is `tl`; node position is the bottom-centre pivot for y-sorting.
func _sprite(parent: Node, name: String, tl: Vector2, parent_origin := Vector2.ZERO, hframes := 1, frame := 0) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = _tex(name)
	s.hframes = hframes
	s.frame = frame
	s.centered = false
	if s.texture:
		var sz := Vector2(s.texture.get_size()) / Vector2(hframes, 1)
		s.offset = -Vector2(floori(sz.x / 2), sz.y)
	s.position = tl - s.offset - parent_origin
	parent.add_child(s)
	return s


func _anim(parent: Node, frames: String, anim: String, tl: Vector2, offset: Vector2, parent_origin := Vector2.ZERO) -> AnimatedSprite2D:
	var a := AnimatedSprite2D.new()
	a.sprite_frames = load(FRAMES + frames + ".tres")
	a.animation = anim
	a.centered = false
	a.offset = offset
	a.position = tl - offset - parent_origin
	parent.add_child(a)
	a.play(anim)
	return a


func _floor(layer: TileMapLayer, rows: int, picker: Callable) -> void:
	for r in rows:
		for c in 16:
			layer.set_cell(Vector2i(c, r), 0, Vector2i(picker.call(r, c), 0))


## Desk station: one node at the desk's bottom-centre; children draw in order
## chair back -> worker -> desk -> desk props (art pack draw-order rule).
func _station(parent: Node2D, d: Vector2, who: String, props: Array, frames_anim := "type") -> Dictionary:
	var origin := d + Vector2(17, 21)
	var st := Node2D.new()
	st.position = origin
	parent.add_child(st)
	var worker: AnimatedSprite2D = null
	if who != "":
		_sprite(st, "prop_chair_back", d + Vector2(9, -9), origin)
		worker = _anim(st, "char_" + who, frames_anim, d + SEAT, CHAR_OFFSET, origin)
	_sprite(st, "prop_desk", d, origin)
	var made := {}
	for p: Array in props:
		made[p[0]] = _sprite(st, p[0], d + Vector2(p[1], p[2]), origin)
	return {"node": st, "worker": worker, "props": made, "origin": origin}


# ---------------------------------------------------------------------------- office
func _build_office() -> void:
	floor_layer = TileMapLayer.new()
	floor_layer.tile_set = load("res://art/resources/tileset_office.tres")
	office.add_child(floor_layer)
	_floor(floor_layer, 14, func(r, c):
		if r == 0: return WALL_U
		if r == 1: return WALL_L
		if r == 2: return SHADOW
		if r >= 3 and r <= 6 and c >= 11: return KITCHEN
		if r >= 4 and r <= 7 and c >= 1 and c <= 4: return RUG
		return WOOD_B if (r * 7 + c * 3) % 5 == 0 else WOOD_A)

	var wall := Node2D.new()
	office.add_child(wall)
	windows.append(_sprite(wall, "prop_window_day", Vector2(4, 3)))
	_sprite(wall, "prop_whiteboard_kanban", Vector2(44, 2))
	build_light = _sprite(wall, "prop_build_light", Vector2(96, 6), Vector2.ZERO, 2, 0)
	_sprite(wall, "prop_metrics_tv", Vector2(110, 4))
	_sprite(wall, "prop_wall_clock", Vector2(150, 8))
	windows.append(_sprite(wall, "prop_window_day", Vector2(170, 3)))

	objects = Node2D.new()
	objects.y_sort_enabled = true
	office.add_child(objects)

	# Meeting nook (top-left).
	_sprite(objects, "prop_stool", Vector2(16, 66)); _sprite(objects, "prop_stool", Vector2(48, 66))
	_sprite(objects, "prop_round_table", Vector2(21, 74))
	_sprite(objects, "prop_stool", Vector2(14, 92)); _sprite(objects, "prop_stool", Vector2(50, 92))
	_sprite(objects, "prop_plant_large", Vector2(70, 40))

	# Coffee corner (top-right).
	var counter := _sprite(objects, "prop_kitchen_counter", Vector2(182, 40))
	_sprite(counter, "prop_coffee_machine", Vector2(188, 30), counter.position)
	_sprite(counter, "prop_mug_green", Vector2(206, 35), counter.position)
	_sprite(objects, "prop_fridge", Vector2(234, 32))
	_sprite(objects, "prop_water_cooler", Vector2(232, 76))
	_anim(objects, "prop_server_rack", "default", Vector2(148, 40), Vector2(-9, -34))

	# Teammate desks (middle).
	_station(objects, Vector2(30, 118), "coworker_a",
		[["prop_monitor_back", 0, -9], ["prop_keyboard_mech", 16, 2], ["prop_photo_frame", 26, -2]])
	_station(objects, Vector2(111, 118), "coworker_b",
		[["prop_laptop_back_b", 10, -3], ["prop_can_blue", 27, -1], ["prop_desk_lamp", 1, -6]])
	_station(objects, Vector2(192, 118), "coworker_c",
		[["prop_monitor_back_plain", 1, -9], ["prop_laptop_back_c", 14, -3], ["prop_headphones", 2, 4]])

	# Player desk (front-centre). Desk items are overlays shown when bought (GDD 6.2).
	var ps := _station(objects, PLAYER_DESK, "player", [["prop_laptop_back_a", 10, -3], ["prop_rubber_duck", 1, -1]])
	player_seated = ps.worker
	var o: Vector2 = ps.origin
	var node: Node2D = ps.node
	desk_overlays = {
		"plant": _sprite(node, "prop_succulent", PLAYER_DESK + Vector2(1, 5), o),
		"keyboard": _sprite(node, "prop_keyboard_mech", PLAYER_DESK + Vector2(18, 3), o),
		"monitor": _sprite(node, "prop_monitor_back", PLAYER_DESK + Vector2(-6, -9), o),
		"headphones": _sprite(node, "prop_headphones", PLAYER_DESK + Vector2(26, 6), o),
		"espresso": _sprite(node, "prop_mug_red", PLAYER_DESK + Vector2(27, 0), o),
		"chair": _sprite(node, "prop_chair_back", PLAYER_DESK + Vector2(9, -9), o),
	}
	node.move_child(desk_overlays.chair, 0)
	player_marker = _sprite(node, "marker_you", PLAYER_DESK + Vector2(7, -38), o)

	_sprite(objects, "prop_plant_large", Vector2(4, 176))
	_sprite(objects, "prop_bookshelf", Vector2(216, 172))
	_sprite(objects, "prop_beanbag", Vector2(40, 196))

	player_walker = _anim(objects, "char_player", "idle_down", Vector2(120, 186), CHAR_OFFSET)
	player_walker.visible = false

	cat = CatSprite.new(1)
	cat.position = _cat_points[0]
	objects.add_child(cat)


# ---------------------------------------------------------------------------- home
func _build_home() -> void:
	var fl := TileMapLayer.new()
	fl.tile_set = load("res://art/resources/tileset_office.tres")
	home.add_child(fl)
	_floor(fl, 14, func(r, c):
		if r == 0: return WALL_U
		if r == 1: return WALL_L
		if r == 2: return SHADOW
		if r >= 8 and r <= 12 and c >= 2 and c <= 9: return RUG
		return WOOD_B if (r * 5 + c * 3) % 7 == 0 else WOOD_A)
	var wall := Node2D.new()
	home.add_child(wall)
	windows.append(_sprite(wall, "prop_window_day", Vector2(30, 3)))
	windows.append(_sprite(wall, "prop_window_day", Vector2(150, 3)))
	_sprite(wall, "prop_wall_clock", Vector2(100, 8))
	var obj := Node2D.new()
	obj.y_sort_enabled = true
	home.add_child(obj)
	_sprite(obj, "prop_bookshelf", Vector2(206, 30))
	_sprite(obj, "prop_plant_large", Vector2(186, 40))
	var st := _station(obj, Vector2(150, 96), "player", [["prop_laptop_back_a", 10, -3], ["prop_mug_red", 26, 0], ["prop_desk_lamp", 1, -6]])
	home_worker = st.worker
	_sprite(obj, "prop_sofa", Vector2(50, 150))
	_sprite(obj, "prop_beanbag", Vector2(110, 170))
	_sprite(obj, "prop_plant_large", Vector2(10, 136))
	var hcat := CatSprite.new(1)
	hcat.position = Vector2(70, 166)
	obj.add_child(hcat)


# ---------------------------------------------------------------------------- state
func update_state(sim: Sim) -> void:
	if sim == null or sim.st.is_empty():
		return
	var at_home: bool = sim.st.stage in ["weekend_action", "weekend_end"] or not sim.employed() or sim.st.day_state.get("skipped", false)
	office.visible = not at_home
	home.visible = at_home
	var evening: bool = sim.st.stage in ["evening", "day_end", "weekend_start"] or int(sim.st.block) >= 3
	modulate = EVENING_TINT if evening else Color.WHITE
	for w: Sprite2D in windows:
		w.texture = _tex("prop_window_night" if evening else "prop_window_day")
	if build_light:
		build_light.frame = 1 if sim.hotfix_open() else 0
	floor_layer.modulate = EMPLOYER_TINT.get(sim.st.job.get("employer_id", ""), Color.WHITE)
	for id in desk_overlays:
		desk_overlays[id].visible = sim.has_item(id)
	if not _is_walking():
		var working: bool = sim.st.stage == "block_action" and sim.st.day_state.last_action in ["code", "fix_bug", "refactor", "design_doc", "learn"]
		player_seated.play("type" if working or sim.st.stage == "block_action" else "idle_down")
	home_worker.play("type" if sim.st.stage == "weekend_action" else "idle_down")


func _is_walking() -> bool:
	return _walk_tween != null and _walk_tween.is_running()


## Cosmetic walk to a spot for the action and back to the desk (never blocks input).
func play_action(id: String, reduce_motion := false) -> void:
	if not office.visible or reduce_motion:
		return
	var spot_key := ""
	match id:
		"coffee": spot_key = "coffee"
		"walk": spot_key = "walk"
		"meeting", "interview": spot_key = "meeting"
		"review": spot_key = "review"
		"help": spot_key = "help"
	if spot_key == "":
		return
	if _walk_tween:
		_walk_tween.kill()
	var start: Vector2 = SPOTS.desk
	var target: Vector2 = SPOTS[spot_key]
	player_seated.visible = false
	player_marker.visible = false
	player_walker.visible = true
	player_walker.position = start
	_walk_tween = create_tween()
	_walk_leg(start, target)
	_walk_tween.tween_interval(0.6)
	_walk_leg(target, start)
	_walk_tween.tween_callback(func():
		player_walker.visible = false
		player_seated.visible = true
		player_marker.visible = true)


func _walk_leg(from: Vector2, to: Vector2) -> void:
	var d := to - from
	var anim := "walk_side"
	if absf(d.y) > absf(d.x):
		anim = "walk_down" if d.y > 0 else "walk_up"
	_walk_tween.tween_callback(func():
		player_walker.flip_h = d.x < 0 and anim == "walk_side"
		player_walker.play(anim))
	_walk_tween.tween_property(player_walker, "position", to, d.length() / 60.0)
	_walk_tween.tween_callback(func(): player_walker.play("idle_down"))


func _wander_cat() -> void:
	if cat == null:
		return
	_cat_index = (_cat_index + 1) % _cat_points.size()
	var to: Vector2 = _cat_points[_cat_index]
	cat.flip = to.x < cat.position.x
	cat.queue_redraw()
	var t := create_tween()
	t.tween_property(cat, "position", to, cat.position.distance_to(to) / 18.0)
	t.tween_interval(3.0)
	t.tween_callback(_wander_cat)
