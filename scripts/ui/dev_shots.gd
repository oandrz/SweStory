## Dev helper: plays a seeded game with the bot and saves screenshots of key screens.
##   godot --path . --resolution 270x480 -- --shots /tmp/shots
## Not reachable from the game UI.
class_name DevShots
extends Node

var out_dir := "/tmp/swestory_shots"
var taken := {}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	await get_tree().process_frame
	await _shot("00_title")
	Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	var bot := BalancedBot.new(Game.sim, "balanced", 4242)
	var steps := 0
	while steps < 6000 and taken.size() < 22:
		var sim: Sim = Game.sim
		var m := sim.current_modal()
		var key := ""
		if not m.is_empty():
			key = String(m.type)
			if key == "event":
				key = "event_" + String(m.id).to_lower()
		else:
			key = "hub_" + String(sim.st.stage) + ("_" + String(sim.st.day_state.block_kind) if sim.st.stage == "block_action" else "")
		if not taken.has(key) and (not key.begins_with("event_") or taken.keys().filter(func(k): return k.begins_with("event_")).size() < 4):
			taken[key] = true
			await _shot("%02d_%s" % [taken.size(), key])
		if not bot.step():
			break
		steps += 1
		if steps % 40 == 0:
			await get_tree().process_frame
	print("shots: ", taken.keys())
	get_tree().quit()


func _shot(name: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
