## The short log that a feedback report can carry (OIN-164). Owned by the `Game` autoload.
## - When the game was opened, kept in user://play_log.json so testers' return visits show
##   across days (the save has no real-world dates). At most `opens_kept` lines, oldest dropped.
## - Errors and warnings from this run, caught through OS.add_logger(). Godot only writes log
##   files on desktop (debug/file_logging), and those hold full paths, so the game keeps its
##   own small list instead and never turns file logging on. Memory only, at most `errors_kept`.
## Nothing here holds the player's name or a device ID. FeedbackReport scrubs paths anyway.
class_name PlayLog
extends Logger

const PATH := "user://play_log.json"
const VERSION := 1
const ERROR_TYPES := ["ERROR", "WARNING", "SCRIPT ERROR", "SHADER ERROR"]

var path := PATH  # tests point this at a scratch file
var limits: Dictionary = {}
var listening := false  # added with OS.add_logger()
var opens: Array = []  # "2027-01-09 19:42 opened" / "... came back"
var _errors: Array = []
var _mutex := Mutex.new()  # the engine may log from any thread
var _last_open_unix := 0.0


func _init(feedback_limits: Dictionary = {}) -> void:
	limits = feedback_limits


## Errors and warnings so far, oldest first. A copy, safe to keep.
func errors() -> Array:
	_mutex.lock()
	var out := _errors.duplicate()
	_mutex.unlock()
	return out


func load_file() -> void:
	opens.clear()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary and d.get("opens") is Array:
		for o in d.opens:
			opens.append(String(o))


## The game started. Writes the file at once, so a crash later still leaves the entry.
func record_open(now_unix := -1.0) -> void:
	_add_open("opened", now_unix)


## The game came back from the background. Counts only after `resume_gap_minutes` away, so
## switching apps for a moment isn't a new visit.
func record_resume(now_unix := -1.0) -> void:
	var t := Time.get_unix_time_from_system() if now_unix < 0 else now_unix
	if _last_open_unix <= 0.0:
		return  # no open or pause recorded in this run yet, so this can't be a return
	if t - _last_open_unix >= float(limits.get("resume_gap_minutes", 30)) * 60.0:
		_add_open("came back", t)


## Call when the app goes to the background, so a resume measures time away, not time played.
func mark_active(now_unix := -1.0) -> void:
	_last_open_unix = Time.get_unix_time_from_system() if now_unix < 0 else now_unix


func _add_open(kind: String, now_unix: float) -> void:
	var t := Time.get_unix_time_from_system() if now_unix < 0 else now_unix
	_last_open_unix = t
	# Local time, to the minute: enough to tell days apart, nothing that identifies the phone.
	var local: float = t + float(Time.get_time_zone_from_system().get("bias", 0)) * 60.0
	opens.append("%s %s" % [Time.get_datetime_string_from_unix_time(int(local), true).left(16), kind])
	var keep := int(limits.get("opens_kept", 60))
	while opens.size() > keep:
		opens.pop_front()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:  # no room: the entry is lost, the game isn't
		f.store_string(JSON.stringify({"version": VERSION, "opens": opens}))


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	var where := "%s:%d" % [file, line]
	for bt in script_backtraces:  # a script's own push_error: point at the script, not the engine
		if bt.get_frame_count() > 0:
			where = "%s:%d" % [bt.get_frame_file(0), bt.get_frame_line(0)]
			break
	var text := rationale if rationale != "" else code
	_add_error("%s %s: %s, at %s" % [ERROR_TYPES[clampi(error_type, 0, ERROR_TYPES.size() - 1)], function, text.strip_edges(), where])


func _log_message(message: String, error: bool) -> void:
	if error:  # printerr(); ordinary print() output is not kept
		_add_error("ERROR " + message.strip_edges())


func _add_error(line: String) -> void:
	_mutex.lock()
	# Kept long here and cut in FeedbackReport after scrubbing, so a name or email crossing
	# the cut can't be left half in place. This cap only bounds memory.
	_errors.append(line.left(int(limits.get("line_max_chars", 160)) * 4))
	while _errors.size() > int(limits.get("errors_kept", 20)):
		_errors.pop_front()
	_mutex.unlock()
