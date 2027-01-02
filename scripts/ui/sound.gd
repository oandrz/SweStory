## Plays the music and the sound effects (OIN-115). Autoload `Sound`.
##
## What plays when, the priorities and the limits are data: data/audio.json. The UI asks for
## sounds through UIKit.sound() and UIKit.action_sound().
##
## One tap can finish a task, pay the player and open a card in the same frame. Requests are
## collected, and only the one with the highest priority plays at the end of the frame. A
## higher one that arrives within priority_window_ms cuts the lower one off.
##
## The music is a list of pieces (OIN-179): each plays once to its end, fading out over its
## last seconds, then a silence, then the next piece in the list, round and round. Only the
## first piece fades in. With one piece it plays again after the silence. The pieces are
## imported as loops, so a Timer ends each one at its length instead of waiting for
## `finished`; it pauses with the app, like the music.
##
## An autoload because the music has to keep playing while Main swaps the title for the
## office and back, and buttons on every screen need it. No game logic.
class_name SoundPlayer
extends Node

## A sound effect started. For tests, which can't listen: it's also sent when the bus is
## muted or there is no audio device.
signal played(sound: String, file: String)
## A music piece started, from its beginning. For tests and the recording tool.
signal piece_started(file: String)

const BUSES := {"music": "Music", "sfx": "SFX"}  # Game.settings key -> audio bus
const PLAYERS := 2  # the music and any two effects can't clip at full volume; three could

## Tests and the recording tool replace this to control time.
var clock := func() -> int: return Time.get_ticks_msec()

var _sounds := {}  # sound id -> {streams, priority, min_gap_ms, last_ms, next}
var _music := AudioStreamPlayer.new()
var _music_started := false
var _music_fade: Tween
var _pieces: Array[AudioStream] = []
var _piece := 0  # index in _pieces of the piece playing, or of the last one during a silence
var _phase := ""  # "play", then "fade_out" over the last seconds, then "silence"
var _music_timer := Timer.new()  # ends the phase above
var _dipped := false  # a bad-news card is open
var _players: Array[AudioStreamPlayer] = []
var _requests: Array[String] = []
var _action_requested := false
var _last_player: AudioStreamPlayer  # the effect that started last, with its time and priority
var _last_ms := -1000000
var _last_priority := 0


func _ready() -> void:
	for key in BUSES:
		var bus: String = BUSES[key]
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	_load_sounds()
	_music.bus = BUSES.music
	add_child(_music)
	_music_timer.one_shot = true
	_music_timer.timeout.connect(_on_music_timer_timeout)
	add_child(_music_timer)
	for i in PLAYERS:
		var p := AudioStreamPlayer.new()
		p.bus = BUSES.sfx
		_players.append(p)
		add_child(p)
	apply_volume()
	Game.task_completed.connect(request.bind("task_done"))


func _notification(what: int) -> void:
	# stream_paused keeps the position, so the music carries on from the same place. The
	# timer and any fade wait with it, so a piece still ends at its length.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		var paused := what == NOTIFICATION_APPLICATION_PAUSED
		_music.stream_paused = paused
		_music_timer.paused = paused
		if _music_fade != null and _music_fade.is_valid():
			if paused:
				_music_fade.pause()
			else:
				_music_fade.play()


## Asks for a sound effect. The best request plays at the end of the frame.
func request(sound: String) -> void:
	if _requests.is_empty():
		_play_best.call_deferred()
	_requests.append(sound)


## Asks for the sound of a day, evening or weekend action. It replaces the button's tap, even
## when min_gap_ms keeps the action itself silent.
func request_action(action: String) -> void:
	var sound: String = Data.audio.get("actions", {}).get(action, "")
	if sound != "":
		_action_requested = true
		request(sound)


## Asks for the sound of the card on top of Sim's queue: the card's own sound if
## card_sounds names one (the promotion), else payday for a Sprint Review with pay, unless bad
## news comes next, else the paper slide.
func request_card(queue: Array) -> void:
	var card: Dictionary = queue[0]
	var own: String = Data.audio.get("card_sounds", {}).get(_card_name(card), "")
	if own != "":
		request(own)
		return
	var paid: bool = card.get("type", "") == "sprint_review" and float(card.get("pay", 0)) > 0
	if paid and queue.size() > 1 and _card_name(queue[1]) in Data.audio.get("payday_not_before", []):
		paid = false
	request("payday" if paid else "card")


## Lowers the music while a bad-news card is open and brings it back afterwards. Call it with
## the open card, or {} for none.
func dip_music_for(card: Dictionary) -> void:
	var dip: Dictionary = Data.audio.get("music", {}).get("dip", {})
	var on: bool = not card.is_empty() and _card_name(card) in dip.get("cards", [])
	if on == _dipped:
		return
	_dipped = on
	if _phase == "play":  # a fade-out carries on, and the next piece starts at the new level
		_fade_music(float(dip.down_seconds if on else dip.up_seconds))


## Fades the first piece in the first time a screen that has music opens. Later calls do
## nothing, so the music plays on without a restart.
func start_music(on_title := false) -> void:
	var conf: Dictionary = Data.audio.get("music", {})
	if _music_started or _pieces.is_empty() or (on_title and not conf.get("on_title", false)):
		return
	_music_started = true
	_start_piece(0, float(conf.get("fade_in_seconds", 0.0)))


## Moves the piece that is playing to `seconds` from its start and its end to match. For
## tests and the recording tool, which can't wait a whole piece. Does nothing in a silence.
func seek_music(seconds: float) -> void:
	if _phase != "play" and _phase != "fade_out":
		return
	_music.seek(seconds)
	_phase = "play"
	_fade_music(0.0)
	_end_piece_in(_music.stream.get_length() - seconds)


## Applies the Music and Effects levels in Game.settings. 0 mutes the bus.
func apply_volume() -> void:
	for key in BUSES:
		var bus := AudioServer.get_bus_index(BUSES[key])
		var level: float = Game.settings[key]
		AudioServer.set_bus_mute(bus, level <= 0.0)
		if level > 0.0:
			AudioServer.set_bus_volume_db(bus, linear_to_db(level))


## An info card without a title is named "" (OIN-126).
static func _card_name(card: Dictionary) -> String:
	var type: String = card.get("type", "")
	return String(card.get("title", "") if type == "info" else type)


## Full, or the dipped level while a bad-news card is open.
func _music_level() -> float:
	return db_to_linear(float(Data.audio.music.dip.db)) if _dipped else 1.0


## Fades from the current level to _music_level(), or to silence while a piece ends.
func _fade_music(seconds: float) -> void:
	if _music_fade != null:
		_music_fade.kill()
	var level := _music_level() if _phase == "play" else 0.0
	_music_fade = create_tween()
	_music_fade.tween_property(_music, "volume_linear", level, seconds)


## Starts piece i from its beginning: fading in from silence, or at once at full level.
func _start_piece(i: int, fade_in: float) -> void:
	_piece = i
	_phase = "play"
	_music.stream = _pieces[i]
	_music.volume_linear = 0.0 if fade_in > 0.0 else _music_level()
	_music.play()
	if fade_in > 0.0:
		_fade_music(fade_in)
	elif _music_fade != null:
		_music_fade.kill()
	_end_piece_in(_music.stream.get_length())
	piece_started.emit(_music.stream.resource_path)


## Sets the timer for the start of the fade-out, `left` seconds before the piece ends.
func _end_piece_in(left: float) -> void:
	var fade_out := float(Data.audio.music.get("fade_out_seconds", 0.0))
	_music_timer.start(maxf(left - fade_out, 0.001))


func _on_music_timer_timeout() -> void:
	match _phase:
		"play":
			# Measured on the music itself, so the fade ends with the piece. The clamp covers a
			# piece that already wrapped to its start.
			_phase = "fade_out"
			var fade_out := float(Data.audio.music.get("fade_out_seconds", 0.0))
			var left := clampf(_music.stream.get_length() - _music.get_playback_position(), 0.001, fade_out + 0.25)
			_fade_music(left)
			_music_timer.start(left)
		"fade_out":
			_music.stop()
			_phase = "silence"
			_music_timer.start(maxf(float(Data.audio.music.get("silence_seconds", 0.0)), 0.001))
		"silence":
			_start_piece((_piece + 1) % _pieces.size(), 0.0)


func _load_sounds() -> void:
	for file in Data.audio.get("music", {}).get("pieces", []):
		var stream := _load_stream(file)
		if stream != null:
			_pieces.append(stream)
	var conf: Dictionary = Data.audio.get("sounds", {})
	for id in conf:
		var streams: Array[AudioStream] = []
		for file in conf[id].files:
			var stream := _load_stream(file)
			if stream != null:
				streams.append(stream)
		_sounds[id] = {"streams": streams, "priority": int(conf[id].priority),
			"min_gap_ms": int(conf[id].get("min_gap_ms", 0)), "last_ms": -1000000, "next": 0}


## Exported builds hold the imported sound and not the WAV, so ask ResourceLoader, not
## FileAccess. A missing file is a warning and silence.
func _load_stream(file: String) -> AudioStream:
	if not ResourceLoader.exists(file):
		push_warning("sound file missing: '%s'" % file)
		return null
	return load(file) as AudioStream


func _play_best() -> void:
	var now: int = clock.call()
	var best := ""
	for id in _requests:
		if not _sounds.has(id) or (id == "tap" and _action_requested):
			continue
		var s: Dictionary = _sounds[id]
		if now - int(s.last_ms) < int(s.min_gap_ms):
			continue
		if best == "" or int(s.priority) > int(_sounds[best].priority):
			best = id
	_requests.clear()
	_action_requested = false
	if best != "":
		_play(best, now)


func _play(id: String, now: int) -> void:
	var s: Dictionary = _sounds[id]
	if s.streams.is_empty():
		return
	if now - _last_ms < int(Data.audio.get("priority_window_ms", 0)):
		if int(s.priority) <= _last_priority:
			return
		_last_player.stop()
	else:
		_last_player = _free_player()
	var stream: AudioStream = s.streams[int(s.next) % s.streams.size()]
	s.next = int(s.next) + 1
	s.last_ms = now
	_last_ms = now
	_last_priority = int(s.priority)
	_last_player.stream = stream
	_last_player.play()
	played.emit(id, stream.resource_path)


## An idle player, or the one that started first.
func _free_player() -> AudioStreamPlayer:
	for p in _players:
		if not p.playing:
			return p
	return _players[0] if _players[1] == _last_player else _players[1]
