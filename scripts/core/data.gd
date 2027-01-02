## Loads every designer-tunable data file under res://data/ (GDD 5.8).
## Autoloaded as `Data`. The simulation reads constants through here, never from literals.
extends Node

const DATA_DIR := "res://data/"

var balance: Dictionary = {}
var employers: Dictionary = {}
var shop: Dictionary = {}
var tasks: Dictionary = {}
var strings: Dictionary = {}
var cosmetics: Dictionary = {}
var audio: Dictionary = {}  # sound mapping, read by the Sound autoload only
var feedback: Dictionary = {}  # Send feedback: form link and size limits (OIN-164)
var tutorial: Dictionary = {}  # the first-day tips, read by TutorialProgress and Tutorial (OIN-180)
var events: Dictionary = {}  # id -> event dict
var event_order: Array = []  # ids in load order, for stable weighted picks
var load_errors: Array = []


func _init() -> void:
	reload()


func reload() -> void:
	load_errors.clear()
	balance = _load_json("balance.json")
	employers = _strip_doc(_load_json("employers.json"))
	shop = _load_json("shop.json")
	tasks = _strip_doc(_load_json("tasks.json"))
	strings = _load_json("strings/en.json")
	cosmetics = _load_json("cosmetics.json")
	audio = _load_json("audio.json")
	feedback = _strip_doc(_load_json("feedback.json"))
	tutorial = _strip_doc(_load_json("tutorial/first_day.json"))
	events.clear()
	event_order.clear()
	for path in event_files():
		var d := _load_json(path.trim_prefix(DATA_DIR))
		for e in d.get("events", []):
			if events.has(e.id):
				load_errors.append("duplicate event id " + e.id)
			events[e.id] = e
			event_order.append(e.id)


func event_files() -> Array:
	var out: Array = []
	var dir := DirAccess.open(DATA_DIR + "events")
	if dir == null:
		load_errors.append("missing res://data/events")
		return out
	var files := Array(dir.get_files())
	files.sort()
	for f in files:
		if f.ends_with(".json"):
			out.append(DATA_DIR + "events/" + f)
	return out


func _load_json(rel: String) -> Dictionary:
	var path := DATA_DIR + rel
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		load_errors.append("cannot open " + path)
		return {}
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK:
		load_errors.append("%s:%d %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	return json.data if json.data is Dictionary else {}


func _strip_doc(d: Dictionary) -> Dictionary:
	d.erase("_doc")
	return d


## Reads a balance constant by dotted path, e.g. b("stress.burnout_at").
func b(path: String, default: Variant = null) -> Variant:
	var cur: Variant = balance
	for part in path.split("."):
		if cur is Dictionary and cur.has(part):
			cur = cur[part]
		elif cur is Array and part.is_valid_int() and int(part) < cur.size():
			cur = cur[int(part)]
		else:
			if default == null:
				push_error("balance key missing: " + path)
			return default
	return cur


func level_info(level: int) -> Dictionary:
	for l in balance.get("levels", []):
		if int(l.level) == level:
			return l
	return balance.levels[0]


func s(path: String, default: String = "") -> String:
	var cur: Variant = strings
	for part in path.split("."):
		if cur is Dictionary and cur.has(part):
			cur = cur[part]
		else:
			return default if default != "" else path
	return str(cur)


func money(v: float) -> String:
	var sym: String = balance.get("currency_symbol", "$")
	var n := int(round(absf(v)))
	var digits := str(n)
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return ("-" if v < -0.5 else "") + sym + digits + out
