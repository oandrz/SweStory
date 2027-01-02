## OIN-162 repro: what save_game() does to save.json and save.json.bak when the disk is full.
## Needs the game's user folder on a really full volume, so run it through full_disk_repro.sh,
## which mounts a tiny disk image there. It deletes the save files in that folder, so never
## point it at a real player folder. `full_disk_repro.sh --shot out.png` also opens the game
## window and captures the notice the player sees after the first failed save.
extends Node

const FILLER := "user://filler.bin"


func _state(label: String) -> void:
	var parts: Array = []
	for path in [Game.SAVE_PATH, Game.BAK_PATH, Game.TMP_PATH]:
		if not FileAccess.file_exists(path):
			parts.append("%s missing" % path.get_file())
			continue
		var ok := Game._load_from(path) != null
		var text := FileAccess.get_file_as_string(path)
		parts.append("%s %d bytes %s %s" % [path.get_file(), text.length(), "good" if ok else "DAMAGED", text.md5_text().left(6)])
	print("%-34s %s" % [label, ", ".join(parts)])


## Fills the volume, then rewrites the filler `leave` bytes shorter: less than one save
## needs, so a save can create its tmp file but not finish it. With no space at all the save
## fails earlier, at open(), and never touches the files.
func _fill(leave: int) -> int:
	var f := FileAccess.open(FILLER, FileAccess.WRITE)
	var chunk := PackedByteArray()
	chunk.resize(512)
	while f.store_buffer(chunk):
		pass
	f.close()
	var capacity := FileAccess.get_file_as_bytes(FILLER).size()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILLER))
	var filler := PackedByteArray()
	filler.resize(maxi(0, capacity - leave))
	f = FileAccess.open(FILLER, FileAccess.WRITE)
	f.store_buffer(filler)
	f.close()
	return filler.size()


func _shot_path() -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--shot")
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""


func _free_kb() -> String:
	var out: Array = []
	OS.execute("df", ["-k", OS.get_user_data_dir()], out)
	return str(out[0]).split("\n")[1].split(" ", false)[3]


func _ready() -> void:
	print("user folder: ", OS.get_user_data_dir())
	for path in [Game.SAVE_PATH, Game.BAK_PATH, Game.TMP_PATH, FILLER]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var toasts: Array = []
	Game.toast.connect(func(t): toasts.append(t))

	Game.new_game("Repro", {}, 5)
	# Play 60 days so the save is a realistic size, larger than the space left below.
	Game.saving_enabled = false
	var bot := BalancedBot.new(Game.sim, "balanced", 5)
	while int(Game.sim.st.day) < 60 and bot.step():
		pass
	while not Game.sim.current_modal().is_empty() and bot.step():
		pass  # stop with no sheet open, so a capture shows the office and the notice
	Game.saving_enabled = true
	var shot := _shot_path()
	if shot != "":
		add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())
		await get_tree().process_frame
		Game.game_started.emit()  # shows the hub, as Continue does
		await get_tree().process_frame
	Game.save_game()
	Game.sim.add_money(1)
	Game.save_game()
	_state("1. two saves, disk has space:")

	var size := FileAccess.get_file_as_bytes(Game.SAVE_PATH).size()
	print("filled disk with %d bytes, leaving about %d free" % [_fill(size * 3 / 4), size * 3 / 4])
	print("   free: %s KB" % _free_kb())
	Game.sim.add_money(2)
	Game.save_game()
	_state("2. save on a full disk:")
	if shot != "":
		for i in 20:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot)
		print("   saved the notice to ", shot.get_file())
	_fill(size * 3 / 4)  # still full: the phone hasn't been cleaned up yet
	print("   free: %s KB" % _free_kb())
	Game.sim.add_money(3)
	Game.save_game()
	_state("3. second save on a full disk:")

	var running := Game.sim
	Game.sim = null
	var cont := Game.continue_game()
	print("4. Continue after the failed saves: ", "loaded" if cont else "FAILED, nothing to load")
	if not cont:
		Game.sim = running
	print("   save-failed notices shown: %d" % toasts.count(Data.s("system.save_failed")))

	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILLER))
	Game.sim.add_money(4)
	Game.save_game()
	_state("5. save after space is freed:")
	for path in [Game.SAVE_PATH, Game.BAK_PATH, Game.TMP_PATH]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Game.saving_enabled = false  # quitting would save again
	get_tree().quit()
