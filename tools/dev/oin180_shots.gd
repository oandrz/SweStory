## Dev helper (OIN-180): every first-day tip at small phone, phone, Fold cover and tablet sizes, plus the
## three toasts. Saves the viewport, one pixel per art pixel. Uses its own tutorial file and never
## writes the player's. Runs as a scene so the real autoloads are used:
##   godot --path . res://tools/dev/oin180_shots.tscn -- <out_dir>
extends Node

const SIZES := {"small": Vector2i(270, 480), "phone": Vector2i(1080, 2400), "fold_cover": Vector2i(1080, 2092),
	"tablet": Vector2i(1600, 2560)}
const FILE := "user://oin180_shots_tutorial.json"

var hub: Hub
var sim: Sim
var bot: BalancedBot
var out := "/tmp/oin180"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Game.saving_enabled = false
	Game.tutorial_path = FILE
	Game.settings.reduce_motion = true  # a steady outline
	get_tree().root.size = SIZES.small
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(2)
	for size: String in SIZES:
		get_tree().root.size = ScreenFit.compute(SIZES[size]).viewport
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
		Tutorial.start_new_game()
		if sim != null:
			sim.st.modals = []
		Game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4)
		await _frames(6)
		hub = main.hub
		sim = Game.sim
		bot = BalancedBot.new(sim, "balanced", 4)
		await _day(size)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	get_tree().quit()


func _day(size: String) -> void:
	var n := 0
	var last := ""
	while hub.tutorial.progress.status == TutorialProgress.ACTIVE and int(sim.st.day) < 2:
		var tip := hub.tutorial.tip
		if not tip.is_empty() and tip.id != last:
			last = tip.id
			n += 1
			await _shot("%s_%02d_%s" % [size, n, tip.id])
			if tip.id == "plan_meter":
				var cards := hub.modals.body.find_children("*", "CheckButton", true, false)
				for cb: CheckButton in cards:
					cb.button_pressed = true
				await _shot("%s_%02d_plan_meter_over" % [size, n])
				for cb: CheckButton in cards:
					cb.button_pressed = false
			if tip.ends.has("got_it"):
				hub.tutorial.bubble.got_it.emit()
				await _frames(3)
				continue
		await _play()
	await _shot(size + "_done_toast")
	hub.modals.open_sheet("settings")
	await _frames(3)
	hub.tutorial.replay()
	await _shot(size + "_replay_toast")
	hub.modals.close_sheet()
	hub.tutorial._skip()
	await _shot(size + "_skipped_toast")


func _play() -> void:
	var m := sim.current_modal()
	if m.get("type", "") == "planning":
		var cards := hub.modals.body.find_children("*", "CheckButton", true, false)
		var commit := bot.plan_commit(m)
		if not cards[0].button_pressed:
			for i in cards.size():
				cards[i].button_pressed = commit.has(int(m.cards[i].id)) or i == 0
				break
		else:
			hub.modals._resolve({"commit": commit})
	elif not m.is_empty():
		hub.modals._resolve(bot.answer_for(m))
	elif sim.st.stage == "evening":
		hub._act("go_home", {})
	else:
		hub._act("meeting" if sim.st.day_state.block_kind == "meeting" else sim.day_tray_order()[0], {})
	await _frames(3)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	hub._toasts = hub._toasts.slice(-1)
	if hub._toasts.size() == 1:
		hub._next_toast()
	await _frames(8)
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(shot_name + ".png"))
	print("%s %s bubble %s panel %s" % [shot_name, get_viewport().get_visible_rect().size, hub.tutorial.bubble.get_rect(), hub.modals.panel.get_rect() if hub.modals.panel.visible else Rect2()])
