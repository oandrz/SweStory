## Sound test (OIN-115). Runs as a scene so the real autoloads and Main are used:
##   godot --headless --path . res://tools/tests/sound_test.tscn
## Taps real buttons through the root's input path and checks which effects start, using
## Sound.played, so it needs no audio device. Covers one sound per tap, priorities, the work
## limit under Auto, music that never restarts and dips for bad news, app pause, the volume steppers, and that every
## file in data/audio.json exists. The music list (OIN-179): a real piece change with the
## silence between, then the rules on short pieces made during the test. The promotion sound. Whether the sound is audible is checked by recording the game
## (README, Tests and tools). Never writes the player's save or settings.
extends Node

const SETTINGS_FILE := "user://sound_test_settings.json"
const DAY_ACTIONS := {"code": "work", "fix_bug": "work", "refactor": "work", "design_doc": "work",
	"review": "people", "help": "people", "coffee": "break", "walk": "break"}
const EVENING_ACTIONS := {"go_home": "go_home", "overtime": "work", "hang_out": "people"}
const WEEKEND_ACTIONS := {"rest": "break", "social": "people", "side_project": "work", "blog_post": "work"}
const FORCED_EVENINGS := {"overtime": "work", "resume": "work", "go_home": "go_home"}

var failures: Array = []
var passed := 0
var heard: Array = []  # sound ids started since the last _expect()
var files: Array = []  # their files
var now := 1000000  # Sound's clock while the test drives it, in ms
var main: Control
var sim: Sim


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(msg)


func _ready() -> void:
	Game.saving_enabled = false
	Game.settings_path = SETTINGS_FILE
	Game.settings.merge({"music": 0.8, "sfx": 0.8, "auto_dismiss_standup": false}, true)
	Sound.apply_volume()
	Sound.played.connect(func(id: String, file: String):
		heard.append(id)
		files.append(file))
	_check_data()
	_check_missing_file()
	Sound.clock = func() -> int: return now
	get_tree().root.size = Vector2i(1080, 1920)
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(main)
	await _frames(3)

	await _check_music_and_title()
	await _check_actions()
	await _check_cards()
	await _check_taps_only()
	await _check_task_done_and_payday()
	await _check_bad_news()
	await _check_priority()
	await _check_two_effects()
	await _check_work_limit()
	await _check_auto()
	await _check_volume()
	await _check_promotion()
	await _check_real_piece_change()
	await _check_playlist()
	_finish()


# =====================================================================================
# Data
# =====================================================================================
func _check_data() -> void:
	var conf: Dictionary = Data.audio
	check(not conf.is_empty(), "data/audio.json did not load")
	for id in conf.sounds:
		check(not conf.sounds[id].files.is_empty(), "sound '%s' has no files" % id)
		for file in conf.sounds[id].files:
			check(ResourceLoader.exists(file) and load(file) is AudioStream, "%s is missing (the audio PR adds it)" % file)
	var actions := ["meeting", "interview", "rest", "treat"] + EventEngine.FORCED_EVENINGS
	actions += Data.balance.actions.keys() + Data.balance.evening.keys() + Data.balance.weekend.keys()
	for a in actions:
		if a in ["_doc", "rest_unemployed"]:
			continue
		check(conf.actions.has(a), "action '%s' is not in data/audio.json" % a)
	for a in conf.actions:
		check(conf.actions[a] == "" or conf.sounds.has(conf.actions[a]), "action '%s' names an unknown sound '%s'" % [a, conf.actions[a]])
	check(not conf.music.pieces.is_empty(), "music.pieces is empty")
	for file in conf.music.pieces:
		var music := load(file) as AudioStreamWAV if ResourceLoader.exists(file) else null
		check(music != null, "%s is missing (the audio PR adds it)" % file)
		if music != null:
			# Imported as loops: Sound ends each piece at its length, and a loop that runs on
			# a little late stays seamless.
			check(music.loop_mode == AudioStreamWAV.LOOP_FORWARD, "%s does not loop (edit/loop_mode in its .import file)" % file)
			var frames := roundi(music.get_length() * music.mix_rate)
			check(music.loop_begin == 0 and absi(music.loop_end - frames) <= 1, "%s loops %d..%d but has %d frames" % [file, music.loop_begin, music.loop_end, frames])
	check(String(conf.music.pieces[0]).get_file() == "mus_office_day.wav", "the music does not start with Office Day")
	for key in ["fade_in_seconds", "fade_out_seconds", "silence_seconds"]:
		check(conf.music.get(key) is float and float(conf.music[key]) >= 0.0, "music.%s is not a number of seconds" % key)
	for card in conf.get("card_sounds", {}):
		check(conf.sounds.has(conf.card_sounds[card]), "card '%s' names an unknown sound '%s'" % [card, conf.card_sounds[card]])
	check(conf.get("card_sounds", {}).get("promotion", "") == "promotion", "the promotion card has no sound of its own")
	check(int(conf.sounds.promotion.priority) > int(conf.sounds.payday.priority), "the promotion sound is not above payday")


## A missing file is silence, never a crash. Prints two warnings, which is what it should do.
func _check_missing_file() -> void:
	var real: Dictionary = Data.audio
	Data.audio = {"music": {"pieces": ["res://audio/nope.wav"]}, "actions": {},
		"sounds": {"tap": {"files": ["res://audio/nope.wav"], "priority": 1}}}
	var player := SoundPlayer.new()
	add_child(player)
	var played := [0]
	player.played.connect(func(_id, _file): played[0] += 1)
	player.start_music()
	player.request("tap")
	player.request("no such sound")
	player.request_action("no such action")
	player._play_best()
	check(played[0] == 0 and not player._music.playing, "something played from a missing file")
	player.free()
	Data.audio = real


# =====================================================================================
# Music, through the real title, avatar creator, office and back
# =====================================================================================
func _check_music_and_title() -> void:
	var music: AudioStreamPlayer = Sound._music
	if music.stream == null:
		return
	check(music.playing, "music does not play on the title screen")
	check(music.volume_linear < 0.5, "music did not fade in")
	var off_title := SoundPlayer.new()
	add_child(off_title)
	Data.audio.music.on_title = false
	off_title.start_music(true)
	check(not off_title._music.playing, "music plays on the title screen while music.on_title is off")
	off_title.start_music()
	check(off_title._music.playing, "music did not start in the office with music.on_title off")
	Data.audio.music.on_title = true
	off_title.free()
	await get_tree().create_timer(float(Data.audio.music.fade_in_seconds) + 0.3).timeout
	check(is_equal_approx(music.volume_linear, 1.0), "music fade did not finish, volume %.2f" % music.volume_linear)

	# From here on every sample must have moved by the time that passed, wrapped at the loop.
	var start := music.get_playback_position()
	var t0 := Time.get_ticks_msec()
	var still_going := func(what: String):
		var want := fposmod(start + (Time.get_ticks_msec() - t0) / 1000.0, music.stream.get_length())
		var off := absf(music.get_playback_position() - want)
		off = minf(off, music.stream.get_length() - off)
		check(music.playing and off < 0.4 and is_equal_approx(music.volume_linear, 1.0),
			"music restarted, jumped or faded: %.2fs off, volume %.2f after %s" % [off, music.volume_linear, what])

	var ng := _button("New Game")
	await _tap(ng)
	_expect(["tap"], "New Game")
	if _button("Start a new career") != null:  # the developer has a save; it is never written
		await _tap(_button("Start a new career"))
		_expect(["tap"], "Start a new career")
	await _tap(_button("+"))
	_expect(["tap"], "avatar +")
	await _tap(_button(Data.s("avatar.start")))
	_expect(["card"], "starting a career opens Sprint Planning")
	sim = Game.sim
	still_going.call("going from the title to the office")
	_day()
	await _frames(2)
	await _tap(main.hub.menu_btn)
	still_going.call("opening the menu")
	await _tap(_button("Settings"))
	still_going.call("opening Settings")
	sim.debug_force_event("EV_WB_OFFICE_CAT")
	await _frames(2)
	still_going.call("an event card")
	_day()
	await _frames(2)
	await _tap(main.hub.menu_btn)
	await _tap(_button("Save and Quit"))
	check(main.hub == null, "Save and Quit did not reach the title")
	await get_tree().create_timer(0.5).timeout
	still_going.call("quitting to the title")
	Game.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	sim = Game.sim
	await _frames(3)
	still_going.call("a second new game")

	# Home, then back to the game. Paused time doesn't count.
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	await get_tree().create_timer(0.1).timeout
	var held := music.get_playback_position()
	await get_tree().create_timer(0.6).timeout
	check(absf(music.get_playback_position() - held) < 0.05, "music kept playing in the background")
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	await get_tree().create_timer(0.5).timeout
	var moved := fposmod(music.get_playback_position() - held, music.stream.get_length())
	check(moved > 0.2 and moved < 0.9, "music did not carry on from the same place: %.2fs on" % moved)
	heard.clear()


# =====================================================================================
# One sound per tap, for each row of the table
# =====================================================================================
func _check_actions() -> void:
	for id in DAY_ACTIONS:
		_day()
		await _tap_action(id, "actions." + id)
		_expect([DAY_ACTIONS[id]], id)
	for id in EVENING_ACTIONS:
		_evening()
		await _tap_action(id, "actions." + id)
		_expect([EVENING_ACTIONS[id]], id)
	for id in WEEKEND_ACTIONS:
		_weekend()
		await _tap_action(id, "actions." + id)
		_expect([WEEKEND_ACTIONS[id]], "weekend " + id)
	# An event can force the evening. The action ID is then "forced_evening".
	for fid in FORCED_EVENINGS:
		_evening()
		sim.st.day_state.forced_evening = fid
		sim.changed.emit()
		await _tap_action(fid, "forced evening " + fid)
		_expect([FORCED_EVENINGS[fid]], "forced evening " + fid)
	_evening()
	sim.st.day_state.forced_evening = {"action": "hang_out", "free": true}
	sim.changed.emit()
	await _tap_action("hang_out", "forced evening hang_out")
	_expect(["people"], "forced evening hang_out")
	# Meeting and interview blocks have one wide button.
	for kind in ["meeting", "interview", "forced_help"]:
		_day()
		sim.st.day_state.block_kind = kind
		if kind == "interview":
			sim.st.job_market.interviews = []
		sim.changed.emit()
		await _frames(2)
		await _tap(main.hub.tray_grid.get_child(0))
		_expect(["people"], kind + " block")
	# Learn and Study open the skill picker, and the skill starts the action.
	for stage in ["learn", "study", "weekend study"]:
		if stage == "learn":
			_day()
		elif stage == "study":
			_evening()
		else:
			_weekend()
		await _tap_action(stage.get_slice(" ", stage.get_slice_count(" ") - 1), stage)
		_expect(["card"], stage + " opens the skill picker")
		await _tap(_button(Data.s("skills.cod")))
		_expect(["work"], stage + ": pick a skill")
	# Treats: the sheet, then the treat.
	_weekend()
	await _tap_action("treat", "treat")
	_expect(["card"], "Treat opens the treats sheet")
	await _tap(_button(Data.shop.treats[0].name))
	_expect(["break"], "buy a treat")
	# The job board has no action sound; the board opening is a card.
	_evening()
	await _tap_action("job_search", "job board")
	_expect(["card"], "Job Board")


func _check_cards() -> void:
	_day()
	await _frames(2)
	heard.clear()
	for sheet in [["Profile and Skills", "profile"], ["Tasks", "tasks"], ["Desk Shop", "shop"], ["Settings", "settings"]]:
		await _tap(main.hub.menu_btn)
		_expect(["card"], "Menu")
		await _tap(_button(sheet[0]))
		_expect(["card"], sheet[0])
		check(main.hub.modals.sheet == sheet[1], "the %s sheet did not open" % sheet[1])
		await _tap(_button("Close"))
		_expect(["tap"], "Close " + sheet[0])
	# A purchase redraws the open sheet. That's a tap, not a new card.
	sim.st.stats.money = 90000.0
	await _tap(main.hub.menu_btn)
	await _tap(_button("Desk Shop"))
	heard.clear()
	await _tap(_button(Data.shop.desk_items[0].name))
	_expect(["tap"], "buy a desk item")
	check(sim.has_item(Data.shop.desk_items[0].id), "the desk item was not bought")
	await _tap(_button("Close"))
	heard.clear()

	sim.debug_force_event("EV_WB_OFFICE_CAT")
	await _step()
	_expect(["card"], "an event card")
	var choices: Array = main.hub.modals.body.find_children("*", "Button", true, false)
	await _tap(choices[0])
	_expect(["card"], "an event choice opens its outcome")
	_day()
	await _frames(2)

	var standup := {"type": "standup", "must_show": false, "badges": "Standup"}
	await _show_modal(standup)
	_expect(["card"], "standup")
	Game.settings.auto_dismiss_standup = true
	await _show_modal(standup.duplicate())
	_expect([], "an auto-skipped standup")
	Game.settings.auto_dismiss_standup = false

	var eod := {"type": "end_of_day", "day": 1, "label": "Test day", "deltas": {}, "tomorrow_meetings": 0,
		"skipped": false, "levelups": 0, "notable": false}
	await _show_modal(eod)
	check(main.hub.modals.ribbon.visible, "a quiet End of Day did not show the ribbon")
	_expect([], "the End of Day ribbon")
	await _tap(main.hub.modals.ribbon)
	_expect(["card"], "the ribbon opened into the full sheet")
	eod = eod.duplicate()
	eod.notable = true
	await _show_modal(eod)
	_expect(["card"], "a full End of Day sheet")


func _check_taps_only() -> void:
	# Greyed out: too tired to work.
	_day()
	sim.st.stats.energy = 0.0
	sim.changed.emit()
	await _tap_action("code", "a greyed-out action")
	_expect(["tap"], "a greyed-out action")
	check(main.hub.tooltip.visible, "a greyed-out action did not show its tooltip")
	# Long press: Hub times it with the real clock.
	_day()
	await _step()
	var b := _tray_button("code")
	_press(b, true)
	await get_tree().create_timer(Hub.LONG_PRESS + 0.1).timeout
	_press(b, false)
	await _step()
	_expect(["tap"], "a long press")
	check(sim.st.day_state.last_action == "", "a long press did the action")
	# Switches and check buttons.
	await _tap(main.hub.menu_btn)
	await _tap(_button("Settings"))
	heard.clear()
	for i in 2:
		await _tap(_button("Reduce motion"))
		_expect(["tap"], "the Reduce motion switch")
	await _tap(_button("Close"))
	sim.st.inventory.course_charges = 1
	await _tap_action("learn", "learn")
	heard.clear()
	await _tap(_button("Use course"))
	_expect(["tap"], "the Use course switch")
	_day()
	await _show_modal({"type": "planning", "cards": [sim.sprint_model.make_task("feature", 3)], "carry_points": 0.0, "capacity": 5.0})
	_expect(["card"], "Sprint Planning")
	await _tap(main.hub.modals.body.find_children("*", "CheckButton", true, false)[0])
	_expect(["tap"], "pick a planning card")
	# An act() the sim refuses keeps the tap and nothing else.
	_day()
	await _frames(2)
	main.hub.act_with_params("overtime", {})
	await _step()
	_expect([], "an action the sim refuses")


func _check_task_done_and_payday() -> void:
	_day()
	sim.st.sprint.tasks[0].progress = float(sim.st.sprint.tasks[0].points) - 0.01
	await _tap_action("code", "code")
	check(sim.st.sprint.tasks[0].done, "the task was not finished")
	_expect(["task_done"], "a tap that finishes a task")
	# An action can finish two tasks: the overflow goes into the next one.
	_day()
	sim.st.sprint.tasks.append(sim.sprint_model.make_task("feature", 500))
	for i in [0, 4]:
		sim.st.sprint.tasks[i].progress = 499.99
	await _tap_action("code", "code")
	check(sim.st.sprint.tasks[0].done and sim.st.sprint.tasks[4].done, "the action did not finish two tasks")
	_expect(["task_done"], "a tap that finishes two tasks")
	var review := {"type": "sprint_review", "delivered": 5.0, "committed": 5.0, "ratio": 1.0, "rep": 2.0, "pay": 0.0, "note": ""}
	await _show_modal(review)
	_expect(["card"], "a Sprint Review without pay")
	review = review.duplicate()
	review.pay = 2600.0
	await _show_modal(review)
	_expect(["payday"], "a Sprint Review with pay")
	# A real sprint, played by the bot through the same sim signals the UI listens to.
	Game.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	sim = Game.sim
	var bot := BalancedBot.new(sim, "balanced", 7)
	var done := 0
	var reviews := 0
	for i in 200:
		await _step()
		if sim.current_modal().get("type", "") == "sprint_review":
			reviews += 1
			break
		done += heard.count("task_done")
		check(not heard.has("payday"), "payday played before the Sprint Review")
		heard.clear()
		bot.step()
	check(reviews == 1, "the bot did not reach a Sprint Review")
	check(done > 0, "no task finished in a whole sprint")
	_expect(["payday"], "the first real Sprint Review")


# =====================================================================================
# Bad news, through the real career code, so a renamed card fails here
# =====================================================================================
func _check_bad_news() -> void:
	var career := func() -> CareerModel: return sim.career_model
	var cases := {
		"Performance plan": func():
			sim.st.job.rep = 1.0
			sim.st.job.low_streak = 1
			sim.st.job.sprints_this_quarter_here = 3
			sim.st.quarter_counters.committed_points = 50.0
			career.call()._quarter_end(),
		"Burnout": func(): career.call()._start_burnout(),
		"Extended leave": func():
			sim.st.quarter_counters.burnouts = 1
			career.call()._start_burnout(),
		"Let go": func(): career.call()._let_go(),
		"Laid off": func(): career.call().layoff(),
		"fresh_start": func(): career.call()._fresh_start(),
	}
	check(cases.keys() == Data.audio.music.dip.cards, "the dip cards in data/audio.json are not the ones tested")
	for card in cases:
		await _new_day()
		cases[card].call()
		sim.changed.emit()
		var dipped: Array = []
		for i in 4:  # the card, and the few that can come before it
			await _step()
			if sim.current_modal().is_empty():
				break
			_expect(["card"], "%s: card %d" % [card, i + 1])
			if Sound._dipped:
				dipped.append(SoundPlayer._card_name(sim.current_modal()))
				break
			sim.resolve_modal({})
		check(dipped == [card], "%s: the music dipped for %s" % [card, dipped])
	# The last card is still open. Down 10 dB, then back up once it closes.
	var music: AudioStreamPlayer = Sound._music
	var dip: Dictionary = Data.audio.music.dip
	var before := music.get_playback_position()
	await get_tree().create_timer(float(dip.down_seconds) + 0.2).timeout
	check(absf(linear_to_db(music.volume_linear) - float(dip.db)) < 0.1, "dipped music is at %.1f dB" % linear_to_db(music.volume_linear))
	await _new_day()
	check(music.volume_linear < 0.6, "the music came back at once, not gently")
	await get_tree().create_timer(float(dip.up_seconds) + 0.2).timeout
	check(is_equal_approx(music.volume_linear, 1.0), "the music did not come back, volume %.2f" % music.volume_linear)
	check(fposmod(music.get_playback_position() - before, music.stream.get_length()) > 1.5, "the music restarted for a bad-news card")

	# Leaving for the title closes the card too.
	sim.career_model._let_go()
	sim.changed.emit()
	await _step()
	check(Sound._dipped, "the music did not dip for Let go")
	main.hub.save_and_quit()
	await _frames(2)
	check(not Sound._dipped, "the music stayed dipped on the title screen")

	# A dip in the middle of the fade-in goes on from the level it has reached, with no jump.
	var fading := SoundPlayer.new()
	add_child(fading)
	fading.start_music()
	await get_tree().create_timer(0.1).timeout
	var reached := fading._music.volume_linear
	fading.dip_music_for({"type": "fresh_start"})
	await _frames(1)
	check(absf(fading._music.volume_linear - reached) < 0.1, "a dip during the fade-in jumped from %.2f to %.2f" % [reached, fading._music.volume_linear])
	await get_tree().create_timer(float(dip.down_seconds) + 0.2).timeout
	check(absf(linear_to_db(fading._music.volume_linear) - float(dip.db)) < 0.1, "a dip during the fade-in ended at %.2f" % fading._music.volume_linear)
	fading.free()

	# A failed plan sprint: the review pays, but Let go is next, so no payday. A passed one pays.
	for passed_pip in [false, true]:
		await _new_day()
		sim.st.sprint.pip_sprint = true
		sim.st.sprint.pip_escapes_start = 0
		sim.st.sprint.capacity = 5.0
		sim.st.sprint.committed = 5.0
		sim.st.sprint.delivered = 5.0 if passed_pip else 0.0
		sim.st.sprint.feature_delivered = sim.st.sprint.delivered
		sim.sprint_model._sprint_review()
		check(float(sim.current_modal().pay) > 0, "the PIP Sprint Review has no pay")
		sim.changed.emit()
		await _step()
		_expect(["payday" if passed_pip else "card"], "the Sprint Review of a %s PIP" % ("passed" if passed_pip else "failed"))
		check(not Sound._dipped, "the music dipped for a Sprint Review")
		sim.resolve_modal({})
		await _step()
		check(sim.current_modal().get("title", "") == (Data.s("career.pip_pass_title") if passed_pip else Data.s("career.let_go_title")), "no PIP result card")
		_expect(["card"], "the PIP result")
		check(Sound._dipped == not passed_pip, "wrong music level for the PIP result")
	await _new_day()


# =====================================================================================
# The promotion sound (OIN-179)
# =====================================================================================
## Through the real career code, so a renamed card type fails here. It replaces the paper
## slide, and when a paid Sprint Review comes first, each card has its own sound.
func _check_promotion() -> void:
	await _new_day()
	await _step()
	heard.clear()
	files.clear()
	sim.career_model._promote()
	sim.changed.emit()
	await _step()
	check(sim.current_modal().get("type", "") == "promotion", "no promotion card")
	_expect(["promotion"], "the promotion card")
	check(files == ["res://audio/sfx/sfx_promotion.wav"], "the promotion played %s" % [files])
	files.clear()
	for p in Sound._players:
		check(is_equal_approx(p.volume_db, 0.0), "an effect player is boosted or lowered: %.1f dB" % p.volume_db)
	check(not Sound._dipped, "the music dipped for a promotion")
	var review := {"type": "sprint_review", "delivered": 5.0, "committed": 5.0, "ratio": 1.0, "rep": 2.0, "pay": 2600.0, "note": ""}
	await _show_modal(review)
	sim.career_model._promote()
	sim.changed.emit()
	await _step()
	_expect(["payday"], "a paid Sprint Review before a promotion")
	sim.resolve_modal({})
	await _step()
	_expect(["promotion"], "the promotion after a paid Sprint Review")
	# An info card without a title is named "" and sounds like any card (OIN-126).
	await _show_modal({"type": "info", "text": "no title"})
	_expect(["card"], "an info card without a title")
	check(SoundPlayer._card_name({"type": "info"}) == "", "an info card without a title is not named \"\"")
	files.clear()


# =====================================================================================
# The music list (OIN-179)
# =====================================================================================
## The real pieces: near the end of the first one, a fade-out, the silence, and the next
## piece from its start at full level. Sound's own Timer does the timing, on real time.
func _check_real_piece_change() -> void:
	var music: AudioStreamPlayer = Sound._music
	var conf: Dictionary = Data.audio.music
	if Sound._pieces.size() < 2 or Sound._piece != 0:
		check(false, "the real music is not on its first piece of several")
		return
	await _new_day()
	var first := music.stream
	var started: Array = []
	var on_start := func(file: String): started.append([Time.get_ticks_msec(), file])
	Sound.piece_started.connect(on_start)
	var length := first.get_length()
	Sound.seek_music(length - float(conf.fade_out_seconds) - 1.0)
	var t0 := Time.get_ticks_msec()
	var end_ms := t0 + roundi((float(conf.fade_out_seconds) + 1.0) * 1000)
	await get_tree().create_timer(0.5).timeout
	check(music.playing and is_equal_approx(music.volume_linear, 1.0), "the first piece is not at full level before its end: %.2f" % music.volume_linear)
	await get_tree().create_timer(0.5 + float(conf.fade_out_seconds) / 2).timeout
	var mid := music.volume_linear
	check(mid > 0.2 and mid < 0.8, "half way through the fade-out the music is at %.2f" % mid)
	await get_tree().create_timer(float(conf.fade_out_seconds) / 2 + 0.3).timeout
	check(not music.playing, "the first piece did not stop at its end")
	check(Sound._phase == "silence", "no silence after the first piece: %s" % Sound._phase)
	await get_tree().create_timer(float(conf.silence_seconds) - 0.6).timeout
	check(not music.playing and started.is_empty(), "the silence was shorter than %.1f s" % conf.silence_seconds)
	await get_tree().create_timer(0.6).timeout
	check(started.size() == 1, "no next piece after the silence")
	if started.size() == 1:
		var silence := (int(started[0][0]) - end_ms) / 1000.0
		print("real piece change: %s ended, %.2f s of silence, then %s" % [first.resource_path.get_file(), silence, String(started[0][1]).get_file()])
		check(absf(silence - float(conf.silence_seconds)) < 0.25, "the silence between pieces was %.2f s" % silence)
		check(started[0][1] == conf.pieces[1], "the second piece is %s, not %s" % [started[0][1], conf.pieces[1]])
	check(music.playing and music.stream != first, "the next piece is not playing")
	check(is_equal_approx(music.volume_linear, 1.0), "the second piece faded in: %.2f" % music.volume_linear)
	if started.size() == 1:
		var pos := music.get_playback_position()
		var since := (Time.get_ticks_msec() - int(started[0][0])) / 1000.0
		check(absf(pos - since) < 0.3, "the second piece is at %.2f s, %.2f s after it started" % [pos, since])
	Sound.piece_started.disconnect(on_start)


## The rules on short pieces made here: each plays once and fades out, the silence, a
## different piece at full level, round the list, a pause in the middle, a dip in a silence,
## one piece on its own, and no pieces.
func _check_playlist() -> void:
	var real: Dictionary = Data.audio
	var conf := real.duplicate(true)
	conf.music.merge({"fade_in_seconds": 0.3, "fade_out_seconds": 0.4, "silence_seconds": 0.6}, true)
	var tones := [_tone(1.2, 330.0), _tone(1.4, 440.0), _tone(1.0, 550.0)]
	var pieces: Array[AudioStream] = []
	pieces.assign(tones)

	Data.audio = conf
	var player := SoundPlayer.new()
	add_child(player)
	player._pieces = pieces.duplicate()
	var log := _watch(player)
	player.start_music()
	await get_tree().create_timer(0.1).timeout
	check(player._music.volume_linear < 0.5, "the first piece did not fade in")
	# A, B, C, then A again.
	var total := 0.0
	for t in tones:
		total += t.get_length() + 0.6
	await get_tree().create_timer(total + 0.4).timeout
	var order: Array = log.starts.map(func(s): return s[1])
	check(order == [tones[0], tones[1], tones[2], tones[0]], "the pieces played in the order %s" % [order.map(func(t): return tones.find(t))])
	for i in range(1, mini(log.starts.size(), 4)):
		var prev: AudioStream = log.starts[i - 1][1]
		var gap: float = (int(log.starts[i][0]) - int(log.starts[i - 1][0])) / 1000.0 - prev.get_length()
		check(absf(gap - 0.6) < 0.3, "piece %d: %.2f s of silence before it, want 0.6" % [i + 1, gap])
		check(log.start_level[i] > 0.99, "piece %d faded in: %.2f at its start" % [i + 1, log.start_level[i]])
	check(log.max_silent_level == 0.0, "something played during a silence: %.2f" % log.max_silent_level)
	check(log.end_level.size() >= 3 and log.end_level.slice(0, 3).all(func(v): return v < 0.15), "a piece did not fade out to its end: %s" % [log.end_level])
	check(log.pre_fade_level.size() >= 3 and log.pre_fade_level.slice(0, 3).all(func(v): return v > 0.99), "a piece was not at full level before its fade-out: %s" % [log.pre_fade_level])

	# Home in the middle of a piece: it ends that much later, from the same place.
	await player.piece_started
	var piece_start := Time.get_ticks_msec()
	var piece: AudioStream = player._music.stream
	await get_tree().create_timer(0.3).timeout
	var n: int = log.starts.size()
	player.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	await get_tree().create_timer(1.0).timeout
	check(player._music.stream == piece and player._phase == "play", "the piece ended while the app was in the background")
	check(log.starts.size() == n, "a piece started while the app was in the background")
	player.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	while player._phase != "silence":
		await get_tree().process_frame
	var played := (Time.get_ticks_msec() - piece_start) / 1000.0 - 1.0
	check(absf(played - piece.get_length()) < 0.3, "after a pause the piece played %.2f s of %.2f" % [played, piece.get_length()])

	# A bad-news card, then Home, during a fade-out: it still ends in silence, and it waits
	# while the app is in the background.
	while player._phase != "fade_out":
		await get_tree().process_frame
	player.dip_music_for({"type": "fresh_start"})
	check(player._phase == "fade_out", "a dip stopped the fade-out")
	await get_tree().create_timer(0.1).timeout
	player.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	var held := player._music.volume_linear
	await get_tree().create_timer(0.6).timeout
	check(player._phase == "fade_out" and is_equal_approx(player._music.volume_linear, held), "the fade-out went on in the background")
	player.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	while player._phase != "silence":
		await get_tree().process_frame
	check(log.end_level[-1] < 0.15, "after a dip and a pause the fade-out ended at %.2f" % log.end_level[-1])
	player.dip_music_for({})

	# A bad-news card during a silence: the next piece starts at the dipped level.
	while player._phase != "silence":
		await get_tree().process_frame
	player.dip_music_for({"type": "fresh_start"})
	check(not player._music.playing, "a dip in a silence started the music")
	while player._phase != "play":
		await get_tree().process_frame
	await get_tree().process_frame
	check(absf(linear_to_db(player._music.volume_linear) - float(conf.music.dip.db)) < 0.1, "a piece after a dip in a silence is at %.2f" % player._music.volume_linear)
	player.free()

	# One piece: it plays again after the silence, at full level, with no fade-in.
	player = SoundPlayer.new()
	add_child(player)
	player._pieces = [tones[0]]
	log = _watch(player)
	player.start_music()
	await get_tree().create_timer(tones[0].get_length() * 2 + 0.6 + 0.3).timeout
	check(log.starts.size() == 2 and log.starts.all(func(s): return s[1] == tones[0]), "one piece: %d starts" % log.starts.size())
	if log.starts.size() == 2:
		var gap: float = (int(log.starts[1][0]) - int(log.starts[0][0])) / 1000.0 - tones[0].get_length()
		check(absf(gap - 0.6) < 0.3, "one piece: %.2f s of silence before it played again" % gap)
		check(log.start_level[1] > 0.99, "one piece: it faded in the second time")
	player.free()

	# No pieces: nothing plays and nothing fails.
	player = SoundPlayer.new()
	add_child(player)
	player._pieces = []
	player.start_music()
	player.seek_music(1.0)
	await get_tree().create_timer(0.2).timeout
	check(not player._music.playing and player._phase == "", "music with no pieces")
	player.free()
	Data.audio = real


## Follows a player every frame: when each piece starts and its level then, the level just
## before each fade-out and at each end, and the loudest moment of any silence.
func _watch(player: SoundPlayer) -> Dictionary:
	var log := {"starts": [], "start_level": [], "pre_fade_level": [], "end_level": [], "max_silent_level": 0.0, "phase": ""}
	player.piece_started.connect(func(_file: String):
		log.starts.append([Time.get_ticks_msec(), player._music.stream])
		log.start_level.append(player._music.volume_linear))
	var follow := func():
		if not is_instance_valid(player):
			return
		if player._phase != log.phase:
			if player._phase == "fade_out":
				log.pre_fade_level.append(log.get("last_level", 0.0))
			elif player._phase == "silence":
				log.end_level.append(log.get("last_level", 1.0))
			log.phase = player._phase
		if player._phase == "silence" and player._music.playing:
			log.max_silent_level = maxf(log.max_silent_level, player._music.volume_linear)
		log.last_level = player._music.volume_linear
	get_tree().process_frame.connect(follow)
	player.tree_exiting.connect(func(): get_tree().process_frame.disconnect(follow))
	return log


## A looping sine, faded in and out at its ends, like the real pieces as imported.
func _tone(seconds: float, hz: float) -> AudioStreamWAV:
	var rate := 32000
	var frames := roundi(seconds * rate)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		var edge := minf(1.0, minf(i, frames - i) / 320.0)
		data.encode_s16(i * 2, roundi(sin(TAU * hz * i / rate) * 8000.0 * edge))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.data = data
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = frames
	return s


func _new_day() -> void:
	Game.new_game("Test", {"skin": 0, "hair": 0, "shirt": 0}, 7)
	sim = Game.sim
	_day()
	await _step()
	heard.clear()


# =====================================================================================
# Priority and limits
# =====================================================================================
func _check_priority() -> void:
	_day()
	await _step()
	heard.clear()
	var order := ["tap", "card", "people", "task_done", "payday", "promotion"]
	for i in order.size():
		for j in range(i + 1, order.size()):
			var low: String = order[i]
			var high: String = order[j]
			for pair in [[low, high], [high, low]]:
				# The same frame.
				await _step()
				Sound.request(pair[0])
				Sound.request(pair[1])
				await _frames(2)
				_expect([high], "%s and %s in one frame" % pair)
				# 149 ms apart: the higher one cuts the lower one off, or keeps it out.
				await _step()
				Sound.request(pair[0])
				await _frames(1)
				var first: AudioStreamPlayer = Sound._last_player
				now += 149
				Sound.request(pair[1])
				await _frames(1)
				_expect([low, high] if pair[0] == low else [high], "%s then %s within 150 ms" % pair)
				if pair[0] == low:
					check(first == Sound._last_player, "%s did not cut %s off" % [high, low])
				# 150 ms apart: both play.
				await _step()
				Sound.request(pair[0])
				await _frames(1)
				first = Sound._last_player
				now += 150
				var ringing := first.playing
				Sound.request(pair[1])
				await _frames(1)
				_expect(pair, "%s then %s after 150 ms" % pair)
				check(first != Sound._last_player or not ringing, "%s cut %s off after 150 ms" % [pair[1], pair[0]])


## The mix has room for the music and two effects. A third takes the place of the oldest, and
## an effect that has ended doesn't count.
func _check_two_effects() -> void:
	await get_tree().create_timer(1.6).timeout  # longer than any effect
	now += 30000
	var players: Array = []
	for id in ["payday", "task_done", "people"]:
		Sound.request(id)
		await _frames(1)
		players.append(Sound._last_player)
		now += 200
	_expect(["payday", "task_done", "people"], "three effects in a row")
	check(Sound._players.size() == 2 and players[0] != players[1], "payday and task done don't ring together")
	check(players[2] == players[0], "the third effect did not replace the oldest")
	await get_tree().create_timer(1.6).timeout
	Sound.request("payday")
	await _frames(1)
	var long: AudioStreamPlayer = Sound._last_player
	for i in 2:
		now += 200
		Sound.request("tap")
		await get_tree().create_timer(0.2).timeout
		check(Sound._last_player != long, "tap %d cut payday off while the other player was free" % (i + 1))
	heard.clear()


func _check_work_limit() -> void:
	await _step()
	files.clear()
	for step in [[0, ["work"]], [350, []], [350, []], [300, ["work"]], [999, []], [1, ["work"]], [1000, ["work"]]]:
		_day()
		await _frames(2)
		now += int(step[0])
		_press(_tray_button("code"), true)
		_press(_tray_button("code"), false)
		await _frames(2)
		_expect(step[1], "Code %d ms later" % step[0])
	var names := files.map(func(f): return String(f).get_file().get_basename())
	check(names.size() == 4 and names[0] == names[3] and names[0] != names[1] and names[1] != names[2] and names[0] != names[2],
		"the three work sounds don't rotate: %s" % [names])
	# A skipped work sound hides its tap, but not a card that opens with it.
	now += 200
	Sound.request("tap")
	Sound.request_action("code")
	Sound.request("card")
	await _frames(2)
	_expect(["card"], "a card that opens with a skipped work sound")


## The real Auto button and the real clock. The day is held at its first block, or Auto
## would stop at the evening.
func _check_auto() -> void:
	await _step()
	var ahead := now - Time.get_ticks_msec()
	Sound.clock = func() -> int: return Time.get_ticks_msec() + ahead
	_day()
	sim.st.day_state.last_action = "code"
	sim.changed.emit()
	await get_tree().create_timer(1.1).timeout
	heard.clear()
	var times: Array = []
	var log_time := func(id: String, _file: String):
		if id == "work":
			times.append(Time.get_ticks_msec())
	Sound.played.connect(log_time)
	var acts := [0]
	var count := func():
		acts[0] += 1
		_day(false)
		sim.st.day_state.last_action = "code"
	sim.changed.connect(count)
	await _tap(main.hub.auto_btn)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 4500:
		await get_tree().process_frame
	main.hub.auto_btn.button_pressed = false
	sim.changed.disconnect(count)
	Sound.played.disconnect(log_time)
	check(acts[0] >= 8, "Auto worked only %d times in 4.5 s" % acts[0])
	check(times.size() >= 3 and times.size() <= 5, "%d work sounds in 4.5 s of Auto" % times.size())
	for i in range(1, times.size()):
		check(times[i] - times[i - 1] >= 1000, "Auto played two work sounds %d ms apart" % (times[i] - times[i - 1]))
	check(heard.count("tap") == 1 and heard.size() == times.size() + 1, "Auto played something else: %s" % [heard])
	await get_tree().create_timer(0.5).timeout
	now = Time.get_ticks_msec() + ahead
	Sound.clock = func() -> int: return now


# =====================================================================================
# Volume
# =====================================================================================
func _check_volume() -> void:
	_day()
	await _frames(2)
	await _tap(main.hub.menu_btn)
	await _tap(_button("Settings"))
	heard.clear()
	var labels: Array = main.hub.modals.body.find_children("*", "Label", true, false).map(func(l): return l.text)
	check(not labels.any(func(t): return "prototype yet" in t), "Settings still says audio isn't in the prototype")
	for key in ["music", "sfx"]:
		var bus := AudioServer.get_bus_index(SoundPlayer.BUSES[key])
		check(bus > 0 and AudioServer.get_bus_send(bus) == &"Master", "no %s bus under Master (bus %d sends to '%s')" % [key, bus, AudioServer.get_bus_send(bus)])
		var minus := _stepper(key, "-")
		var plus := _stepper(key, "+")
		for i in range(7, -1, -1):
			await _tap(minus)
			_expect(["tap"], "%s -" % key)
			_check_level(key, bus, i / 10.0)
		check(minus.disabled, "%s - still works at 0" % key)
		for i in range(1, 11):
			await _tap(plus)
			_check_level(key, bus, i / 10.0)
		check(plus.disabled, "%s + still works at 100%%" % key)
		await _tap(minus)
		await _tap(minus)
		await _tap(minus)
		heard.clear()
	# A restart: a new Game reads the file back.
	var restarted := _reload_settings()
	check(is_equal_approx(restarted.music, 0.7) and is_equal_approx(restarted.sfx, 0.7), "volumes after a restart: %s" % restarted)
	for bad in [[{"music": 7, "sfx": -3}, 1.0, 0.0], [{"music": "loud", "sfx": null}, 0.8, 0.8], [{"music": 0}, 0.0, 0.8]]:
		var f := FileAccess.open(SETTINGS_FILE, FileAccess.WRITE)
		f.store_string(JSON.stringify(bad[0]))
		f.close()
		var got := _reload_settings()
		check(got.music is float and is_equal_approx(got.music, bad[1]) and got.sfx is float and is_equal_approx(got.sfx, bad[2]),
			"settings %s read as %s" % [bad[0], got])


func _check_level(key: String, bus: int, level: float) -> void:
	check(is_equal_approx(Game.settings[key], level), "%s is %s, want %s" % [key, Game.settings[key], level])
	check(AudioServer.is_bus_mute(bus) == (level == 0.0), "%s at %s: mute is %s" % [key, level, AudioServer.is_bus_mute(bus)])
	if level > 0.0:
		var db := AudioServer.get_bus_volume_db(bus)
		check(absf(db - linear_to_db(level)) < 0.01, "%s at %s plays at %.2f dB" % [key, level, db])
	check(is_equal_approx(_reload_settings()[key], level), "%s at %s was not saved" % [key, level])


func _reload_settings() -> Dictionary:
	var g = load("res://scripts/core/game.gd").new()
	g.settings_path = SETTINGS_FILE
	g._load_settings()
	var s: Dictionary = g.settings
	g.free()
	return s


# =====================================================================================
# Helpers
# =====================================================================================
## An empty workday block at full energy, with a big task of each type and no random events.
func _day(emit := true) -> void:
	_calm()
	sim.st.stage = "block_action"
	sim.st.block = 0
	if emit:
		sim.changed.emit()


func _evening() -> void:
	_calm()
	sim.st.stage = "evening"
	sim.st.block = 3
	sim.changed.emit()


func _weekend() -> void:
	_calm()
	sim.st.stage = "weekend_action"
	sim.st.weekend = {"block": 0, "blocks": 3, "consumed_next": 0, "blog_done": false, "settled": true}
	sim.changed.emit()


func _calm() -> void:
	var st := sim.st
	st.day = 1
	st.modals = []
	st.stats.merge({"energy": 100.0, "stress": 10.0, "money": 5000.0}, true)
	st.job.level = 3
	st.job.oncall_this_week = false
	st.job.meeting_slots = []
	st.event_state.random_event_today = true
	st.event_state.chains = []
	st.forced_blocks = []
	st.inventory.treats_used_quarter = 0
	st.day_state = sim._empty_day_state()
	st.day_state.snapshot = sim._snapshot()
	st.sprint = sim._empty_sprint()
	st.sprint.active = true
	for type in ["feature", "bug", "debt", "design"]:
		st.sprint.tasks.append(sim.sprint_model.make_task(type, 500))
	st.sprint.active_task = int(st.sprint.tasks[0].id)


func _show_modal(m: Dictionary) -> void:
	_day()
	await _step()
	heard.clear()
	sim.st.modals = [m]
	sim.changed.emit()
	await _step()


## Taps an action the way a player does: in the tray, or in the More sheet.
func _tap_action(id: String, what: String) -> void:
	await _step()
	heard.clear()
	var b := _tray_button(id)
	if b == null:
		await _tap(main.hub.more_btn)
		_expect(["card"], "More, for " + what)
		b = _button(Data.s("actions.%s.label" % id, id.capitalize()))
	check(b != null, "no button for " + what)
	if b != null:
		await _tap(b)


func _tray_button(id: String) -> Button:
	var label := Data.s("actions.%s.label" % id, id.capitalize())
	for b in main.hub.tray_grid.get_children():
		if b.is_queued_for_deletion() or not b is Button:
			continue
		for l in b.find_children("*", "Label", true, false):
			if l.text in [label, Data.s("hub.meeting_tap") % label]:
				return b
	return null


## The first visible button whose text starts with `text`.
func _button(text: String) -> Button:
	for b in main.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.is_queued_for_deletion() and b.text.begins_with(text):
			return b
	return null


func _stepper(key: String, sign_text: String) -> Button:
	for row in main.hub.modals.body.get_children():
		if row is HBoxContainer and row.get_child(0) is Label and row.get_child(0).text == Data.s("settings." + key):
			for b in row.get_children():
				if b is Button and b.text == sign_text:
					return b
	check(false, "no %s button for %s in Settings" % [sign_text, key])
	return null


## A real press and release at the drawn position, half a minute after the last one.
func _tap(b: Button) -> void:
	if b == null:
		check(false, "a button to tap is missing")
		return
	await _step()
	if main.hub != null and main.hub.modals.scroll.is_ancestor_of(b):
		main.hub.modals.scroll.ensure_control_visible(b)
		await _frames(2)
	_press(b, true)
	_press(b, false)
	await _frames(3)


func _press(b: Button, pressed: bool) -> void:
	var at: Vector2 = get_tree().root.get_final_transform() * b.get_global_rect().get_center()
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = at
	ev.global_position = at
	get_tree().root.push_input(ev)


## Lets the UI settle, then moves Sound's clock past every limit.
func _step() -> void:
	await _frames(3)
	now += 30000


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _expect(want: Array, what: String) -> void:
	check(heard == want, "%s: heard %s, want %s" % [what, heard, want])
	heard.clear()


func _finish() -> void:
	if FileAccess.file_exists(SETTINGS_FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	for f in failures:
		printerr("FAIL: ", f)
	print("sound: %d checks passed, %d failed" % [passed, failures.size()])
	QuietQuit.quit(get_tree(), 1 if failures.size() > 0 else 0)
