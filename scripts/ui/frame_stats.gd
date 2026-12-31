## Frame-time bookkeeping for the debug FPS overlay (GDD 7.3 item 7). Pure logic, no nodes,
## so the headless tests can feed it synthetic frame times.
class_name FrameStats
extends RefCounted

const WINDOW_S := 5.0    # worst frame / lowest fps look back this far
const SLOW_MS := 20.0    # frames longer than this count as "slow" (below 50 fps)

var slow_frames := 0     # frames over SLOW_MS since the last reset
var frames := 0          # all frames since the last reset

var _t := 0.0                    # seconds since the last reset
var _recent: Array[Vector2] = [] # (end time, frame time) for frames in the last WINDOW_S
var _sec := 0                    # whole second the current bucket covers
var _sec_frames := 0             # frames that ended inside the current second
var _buckets: Array[int] = []    # frame counts of the last completed whole seconds


func add(dt: float) -> void:
	_t += dt
	frames += 1
	if dt * 1000.0 > SLOW_MS:
		slow_frames += 1
	_recent.append(Vector2(_t, dt))
	while not _recent.is_empty() and _recent[0].x < _t - WINDOW_S:
		_recent.pop_front()
	var s := int(floor(_t))
	if s != _sec:
		# Close the finished second, plus a zero for every second a long frame skipped over.
		_buckets.append(_sec_frames)
		for i in mini(s - _sec - 1, int(WINDOW_S)):
			_buckets.append(0)
		while _buckets.size() > int(WINDOW_S):
			_buckets.pop_front()
		_sec = s
		_sec_frames = 0
	_sec_frames += 1


## Longest frame in the last WINDOW_S, in milliseconds.
func worst_ms() -> float:
	var w := 0.0
	for r in _recent:
		w = maxf(w, r.y)
	return w * 1000.0


## Lowest frame count in any whole second of the last WINDOW_S (i.e. the worst 1 s average
## fps). Before the first second completes, the average over what we have so far.
func low_fps() -> float:
	if _buckets.is_empty():
		return frames / _t if _t > 0.0 else 0.0
	var lo: int = _buckets[0]
	for b in _buckets:
		lo = mini(lo, b)
	return float(lo)


func reset() -> void:
	slow_frames = 0
	frames = 0
	_t = 0.0
	_recent.clear()
	_sec = 0
	_sec_frames = 0
	_buckets.clear()
