## Dev helper (OIN-67): screenshots the Performance Review with a scaled Quality line and the
## standup during a PIP sprint. Never writes the player's save.
##   godot --path . --resolution 270x480 --script res://tools/dev/oin67_shots.gd -- <out_dir>
extends SceneTree


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "/tmp/oin67"
	DirAccess.make_dir_recursive_absolute(out)
	var game: Node = root.get_node("Game")
	game.saving_enabled = false
	root.add_child((load("res://scenes/main.tscn") as PackedScene).instantiate())
	await process_frame
	game.new_game("Sam", {"skin": 0, "hair": 0, "shirt": 0}, 4242)
	await _frames(6)
	var sim: Sim = game.sim
	sim.st.modals.clear()

	# 1. Performance Review: Quality 82 scaled by 97% shipped.
	var b: Dictionary = sim.career_model.perf_review_breakdown()
	b.delivery = 97.0
	b.quality_raw = 82.0
	b.quality_scale = 0.97
	b.quality = 82.0 * 0.97
	sim.push_modal({"type": "perf_review", "breakdown": b, "rating_name": "Meets", "raise": 0.03, "bonus": 0.0,
		"rep": 0.0, "checklist": [], "committee": -1.0, "level": sim.level()})
	await _shot(game, out.path_join("oin67_review_quality_scaled.png"))
	sim.st.modals.clear()

	# 2. Forced standup on day 3 of a PIP sprint (week 1 of 2).
	sim.st.day = 12
	sim.st.job.pip = {"active": true, "goals": []}
	sim.st.sprint.active = true
	sim.st.sprint.pip_sprint = true
	sim.st.sprint.capacity = 11.5
	sim.push_modal({"type": "standup", "must_show": true, "badges": ""})
	await _shot(game, out.path_join("oin67_standup_pip.png"))
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(game: Node, path: String) -> void:
	game.sim_changed.emit()
	await _frames(8)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
