## Dev helper (OIN-164): the Send feedback flow at a phone window size. Menu, write (with and
## without the on-screen keyboard), review (top and scrolled), done. Saves the viewport, one
## pixel per art pixel. Never writes the player's save, never copies or opens anything: the
## sheet's deliver step is stubbed.
## Runs as a scene so the real autoloads are used:
##   godot --path . res://tools/dev/oin164_shots.tscn -- <out_dir>
extends Node

var game: Node
var root: Window


func _ready() -> void:
	root = get_tree().root
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "/tmp/oin164"
	DirAccess.make_dir_recursive_absolute(out)
	game = root.get_node("Game")
	game.saving_enabled = false
	root.size = Vector2i(1080, 2400)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child.call_deferred(main)
	await get_tree().process_frame
	game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	await _frames(6)
	BalancedBot.new(game.sim, "balanced", 4242).play_until_day(12)
	while not game.sim.st.modals.is_empty():
		game.sim.resolve_modal({})
	game.sim_changed.emit()
	var hub: Hub = main.hub
	hub.modals.open_sheet("menu")
	await _shot(out.path_join("1_menu.png"))
	var sheet := FeedbackSheet.new()
	sheet.deliver = func(_t, _u): return true
	hub.modals.close_sheet()
	hub.modals.add_child(sheet)
	await _shot(out.path_join("2_write_empty.png"))
	sheet.message_box.text = "The Job Board button was greyed out and I didn't know why. Also: loved the cat!"
	sheet.message_box.text_changed.emit()
	await _shot(out.path_join("3_write.png"))
	sheet.keyboard_override = 210
	sheet._layout()
	await _shot(out.path_join("4_write_keyboard.png"))
	sheet.keyboard_override = 0
	sheet.next_btn.pressed.emit()
	await _shot(out.path_join("5_review_top.png"))
	sheet.scroll.scroll_vertical = 900
	await _shot(out.path_join("6_review_log.png"))
	sheet.scroll.scroll_vertical = 100000
	await _shot(out.path_join("7_review_end.png"))
	sheet.agree_btn.pressed.emit()
	await _shot(out.path_join("8_done.png"))
	sheet.opened_form = false
	sheet.show_page("done")
	await _shot(out.path_join("9_done_no_browser.png"))
	print("report letters: ", sheet.report.length())
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(path: String) -> void:
	await _frames(8)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
