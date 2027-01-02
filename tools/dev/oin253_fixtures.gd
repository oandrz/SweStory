## Dev helper (OIN-253): every save in tools/tests/fixtures/ loads and plays on the same way. For
## each save_*.json: load it, play 90 days with the balanced bot, and print where it ended and one
## SHA-256 over the save after every step (the same hash as run_bot --hash). Run it on a PR and on
## the commit it starts from; the output must be identical. Exit code 1 if a save doesn't load or
## the bot gets stuck.
##   godot --headless --script res://tools/dev/oin253_fixtures.gd
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")
const FIXTURES := "res://tools/tests/fixtures/"
const DAYS := 90

var data


func _init() -> void:
	data = DataScript.new()
	var failures := 0
	var files := Array(DirAccess.get_files_at(FIXTURES))
	files.sort()
	for f: String in files:
		if not (f.begins_with("save_") and f.ends_with(".json")):
			continue
		var sim := Sim.new(data)
		if not sim.load_save(JSON.parse_string(FileAccess.get_file_as_string(FIXTURES + f))):
			print("%s: did not load" % f)
			failures += 1
			continue
		var day0 := int(sim.st.day)
		var bot := BalancedBot.new(sim, "balanced", 1004)
		var hasher := HashingContext.new()
		hasher.start(HashingContext.HASH_SHA256)
		var steps := 0
		var stuck := false
		while int(sim.st.day) < day0 + DAYS and steps < 100000:
			if not bot.step():
				stuck = true
				break
			steps += 1
			hasher.update(_save_text(sim).to_utf8_buffer())
		if stuck:
			failures += 1
		print("%s: day %d -> %d steps %d status %s money %s%s hash %s" % [f, day0, int(sim.st.day), steps,
			sim.st.employment.status, data.money(sim.money()), " STUCK" if stuck else "", hasher.finish().hex_encode()])
	print("fixtures failures: %d" % failures)
	quit(1 if failures > 0 else 0)


func _save_text(sim: Sim) -> String:
	var copy: Dictionary = sim.st.duplicate(true)
	Sim.snap_in_place(copy)
	copy.rng_state = str(sim.rng.state)
	return Sim.save_json(Sim.normalize(copy))


func _finalize() -> void:
	if is_instance_valid(data):
		data.free()
