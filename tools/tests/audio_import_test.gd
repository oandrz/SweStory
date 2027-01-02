## Checks the audio files as Godot imported them (OIN-110): compressed (QOA), the music
## loops over exactly its own length, effects don't loop, sizes stay inside the budget in
## the sound direction, and the decoded music has no jump at the loop join.
##   godot --headless --script res://tools/tests/audio_import_test.gd
extends SceneTree

const MUSIC_MAX := 1_300_000
const SFX_MAX := 25_000
## Effects that are allowed to be longer than the rest (OIN-179).
const SFX_MAX_BY_FILE := {"sfx_promotion.wav": 40_000}
## Three music pieces of about 1.25 MB each plus the effects (OIN-179).
const TOTAL_MAX := 4_500_000

var _fails := 0


func _init() -> void:
	var total := 0
	for dir: String in ["res://audio/music", "res://audio/sfx"]:
		var music := dir.ends_with("music")
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".wav"):
				continue
			var s := load(dir.path_join(f)) as AudioStreamWAV
			_check(s != null, f, "didn't import")
			if s == null:
				continue
			var size := s.data.size()
			total += size
			var frames := roundi(s.get_length() * s.mix_rate)
			_check(s.format == AudioStreamWAV.FORMAT_QOA, f, "isn't QOA compressed")
			_check(size <= (MUSIC_MAX if music else int(SFX_MAX_BY_FILE.get(f, SFX_MAX))), f, "is too big: %d bytes" % size)
			if music:
				_check(s.loop_mode == AudioStreamWAV.LOOP_FORWARD, f, "doesn't loop")
				_check(s.loop_begin == 0 and s.loop_end == frames, f, "loops %d..%d, not 0..%d" % [s.loop_begin, s.loop_end, frames])
				_check_join(s, f)
			else:
				_check(s.loop_mode == AudioStreamWAV.LOOP_DISABLED, f, "loops")
			print("%-20s %6.2f s  %8d bytes" % [f, s.get_length(), size])
	_check(total > 0 and total <= TOTAL_MAX, "all files", "total is %d bytes" % total)
	print("total %d bytes" % total)
	print("audio import: %s" % ("OK" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails > 0 else 0)


## Mixes one second of music across the join and compares the sharpest bend within 5 ms of
## it with the sharpest bend anywhere else in that second.
func _check_join(s: AudioStreamWAV, f: String) -> void:
	var rate := int(AudioServer.get_mix_rate())
	var p := s.instantiate_playback()
	p.start(s.get_length() - 0.5)
	var a: PackedVector2Array = p.mix_audio(1.0, rate)
	_check(a.size() == rate, f, "playback stopped at the join")
	var near := 0.0
	var other := 0.0
	for i in range(int(rate * 0.05), a.size() - 1):
		var bend := maxf(absf(a[i + 1].x - 2 * a[i].x + a[i - 1].x), absf(a[i + 1].y - 2 * a[i].y + a[i - 1].y))
		if absi(i - rate / 2) < rate / 200:
			near = maxf(near, bend)
		else:
			other = maxf(other, bend)
	print("loop join: sharpest bend %.4f near the join, %.4f elsewhere" % [near, other])
	_check(near <= other, f, "possible click at the loop join")


func _check(ok: bool, what: String, problem: String) -> void:
	if not ok:
		_fails += 1
		printerr("FAIL %s %s" % [what, problem])
