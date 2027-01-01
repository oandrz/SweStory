## Plays the music and the sound effects (OIN-115). Autoload `Sound`.
##
## What plays when, the priorities and the limits are data: data/audio.json. The UI asks for
## sounds through UIKit.sound() and UIKit.action_sound().
##
## One tap can finish a task, pay the player and open a card in the same frame. Requests are
## collected, and only the one with the highest priority plays at the end of the frame. A
## higher one that arrives within priority_window_ms cuts the lower one off.
##
## An autoload because the music has to keep playing while Main swaps the title for the
## office and back, and buttons on every screen need it. No game logic.
class_name SoundPlayer
extends Node

## A sound effect started. For tests, which can't listen: it's also sent when the bus is
## muted or there is no audio device.
signal played(sound: String, file: String)

const BUSES := {"music": "Music", "sfx": "SFX"}  # Game.settings key -> audio bus
const PLAYERS := 2  # the music and any two effects can't clip at full volume; three could

## Tests and the recording tool replace this to control time.
var clock := func() -> int: return Time.get_ticks_msec()

var _sounds := {}  # sound id -> {streams, priority, min_gap_ms, last_ms, next}
var _music := AudioStreamPlayer.new()
var _music_started := false
var _music_fade: Tween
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
	for i in PLAYERS:
		var p := AudioStreamPlayer.new()
		p.bus = BUSES.sfx
		_players.append(p)
		add_child(p)
	apply_volume()
	Game.task_completed.connect(request.bind("task_done"))


func _notification(what: int) -> void:
	# stream_paused keeps the position, so the music carries on from the same place.
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_music.stream_paused = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_music.stream_paused = false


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


## Asks for the sound of the card on top of Sim's queue: payday for a Sprint Review with pay,
## unless bad news comes next.
func request_card(queue: Array) -> void:
	var card: Dictionary = queue[0]
	var paid: bool = card.type == "sprint_review" and float(card.pay) > 0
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
	_fade_music(float(dip.down_seconds if on else dip.up_seconds))


## Fades the music in the first time a screen that has music opens. Later calls do nothing,
## so it plays on without a restart.
func start_music(on_title := false) -> void:
	var conf: Dictionary = Data.audio.get("music", {})
	if _music_started or _music.stream == null or (on_title and not conf.get("on_title", false)):
		return
	_music_started = true
	_music.volume_linear = 0.0
	_music.play()
	_fade_music(float(conf.get("fade_in_seconds", 0.0)))


## Applies the Music and Effects levels in Game.settings. 0 mutes the bus.
func apply_volume() -> void:
	for key in BUSES:
		var bus := AudioServer.get_bus_index(BUSES[key])
		var level: float = Game.settings[key]
		AudioServer.set_bus_mute(bus, level <= 0.0)
		if level > 0.0:
			AudioServer.set_bus_volume_db(bus, linear_to_db(level))


static func _card_name(card: Dictionary) -> String:
	return String(card.title if card.type == "info" else card.type)


## Fades from the current level to full, or to the dipped level while a bad-news card is open.
func _fade_music(seconds: float) -> void:
	if _music_fade != null:
		_music_fade.kill()
	var level := db_to_linear(float(Data.audio.music.dip.db)) if _dipped else 1.0
	_music_fade = create_tween()
	_music_fade.tween_property(_music, "volume_linear", level, seconds)


func _load_sounds() -> void:
	_music.stream = _load_stream(Data.audio.get("music", {}).get("file", ""))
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
