## Writes a save file from a bot game, for the save-migration fixtures in tools/tests/fixtures/.
## Run it from a checkout of the OLD version whose save shape you want to capture (copy this
## file in if that version predates it), so the fixture is a real file that build wrote:
##   git worktree add /tmp/swe-v014 v0.1.4-prototype
##   cp tools/dev/make_save_fixture.gd /tmp/swe-v014/tools/dev/
##   godot --headless --path /tmp/swe-v014 --editor --quit
##   godot --headless --path /tmp/swe-v014 --script res://tools/dev/make_save_fixture.gd -- \
##       --seed 1004 --day 38 --until-modal end_of_day --out /abs/path/save_v1.json
## The committed fixtures were made exactly like this (rebuilds are byte-identical):
##   save_v1.json            v0.1.4-prototype  --seed 1004 --day 38 --until-modal end_of_day
##   save_v1_pre_oin27.json  v0.1.1-prototype  --seed 1004 --day 33 --until-modal weekend_intro
##   save_v2.json            v0.1.8-prototype  --seed 1078 --day 53 --until-modal event
##   save_v3.json            6fbeb1a (main)     --seed 1078 --day 41 --burnout --skip 1 --until-modal away
##   save_v4.json            1b9194e (0.2.0)    --seed 1094 --day 126
## Options: --seed N, --day N (play until this day), --burnout (then burn out, as the debug menu
## does, at the next workday turn), --skip N (pass N cards of the type --until-modal names
## first), then optionally step until
## --until-modal TYPE is the current modal or --until-stage STAGE is reached. --out PATH.
## Uses only the Sim / BalancedBot API that every save version has had.
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seed_value := int(_arg(args, "--seed", "1004"))
	var day := int(_arg(args, "--day", "38"))
	var until_modal := _arg(args, "--until-modal", "")
	var until_stage := _arg(args, "--until-stage", "")
	var out := _arg(args, "--out", "")
	var burnout := args.has("--burnout")
	var skip := int(_arg(args, "--skip", "0"))
	if out == "":
		printerr("--out is required")
		quit(1)
		return
	var data = DataScript.new()
	var sim := Sim.new(data)
	sim.new_game("Fixture", {"skin": 0, "hair": 0, "shirt": 0}, seed_value)
	var bot := BalancedBot.new(sim, "balanced", seed_value)
	if bot.play_until_day(day) < 0:
		printerr("bot got stuck before day %d" % day)
		quit(1)
		return
	var guard := 0
	while burnout and guard < 5000:
		if sim.current_modal().is_empty() and String(sim.st.stage) == "block_action" and sim.employed():
			sim.debug_burnout()
			break
		if not bot.step():
			printerr("bot got stuck")
			quit(1)
			return
		guard += 1
	var last = null
	while guard < 5000:
		var cur := sim.current_modal()
		if until_modal != "" and cur.get("type", "") == until_modal and not is_same(cur, last):
			if skip <= 0:
				break
			skip -= 1
			last = cur
		if until_stage != "" and String(sim.st.stage) == until_stage:
			break
		if until_modal == "" and until_stage == "":
			break
		if not bot.step():
			printerr("bot got stuck")
			quit(1)
			return
		guard += 1
	if guard >= 5000:
		printerr("never reached the requested modal or stage")
		quit(1)
		return
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(Sim.save_json(sim.to_save()))
	f.close()
	print("wrote %s: version %s, day %d, stage %s, modal %s" % [out, str(sim.st.version), int(sim.st.day),
		sim.st.stage, sim.current_modal().get("type", "-")])
	quit(0)


func _arg(args: PackedStringArray, key: String, def: String) -> String:
	var i := args.find(key)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else def
