## Builds the plain-text feedback report (OIN-164): the player's message and the game version
## first, then the log, then the save between clear markers. Pure: no nodes, no file IO, so the
## tests can check that no name or private path gets in. The player previews exactly the
## string build() returns, and FeedbackSheet sends that same string.
## The headings and markers are a file format, not screen text: keep them stable, because
## save_from() and whoever reads the form answers rely on them.
class_name FeedbackReport
extends RefCounted

const TITLE := "SWEStory feedback"
const SAVE_START := "----- SAVE START -----"
const SAVE_END := "----- SAVE END -----"
const PLAYER_STAND_IN := "Player"
const NO_LINES := "  none"


## The whole report. An empty log_text or save_text means the player left it out.
static func build(message: String, version_line: String, log_text: String, save_text: String) -> String:
	var out := PackedStringArray([TITLE, "Version: " + version_line, "", "Message:", message.strip_edges(), ""])
	if log_text == "":
		out.append("Log: left out")
	else:
		out.append("Log:")
		out.append(log_text)
	out.append("")
	if save_text == "":
		out.append("Save: left out")
	else:
		out.append_array([SAVE_START, save_text, SAVE_END])
	return "\n".join(out) + "\n"


## The save text inside a report, or the text unchanged if it has no markers, so the debug
## menu's Import save accepts a whole pasted report. The last markers win: the message comes
## first, so markers typed into it can't hide the real save.
static func save_from(report: String) -> String:
	var a := report.rfind(SAVE_START)
	var b := report.rfind(SAVE_END)
	if a < 0 or b < a:
		return report
	return report.substr(a + SAVE_START.length(), b - a - SAVE_START.length()).strip_edges()


## A copy of the save with the typed name replaced, one top-level key per line so it reads
## on a phone. Still valid JSON that Sim.load_save() accepts. The real save is not touched.
## Keys are left alone: they are ids from data/, never typed by the player.
## Returns "" if `save_json` isn't a save.
static func scrub_save(save_json: String, player_name: String) -> String:
	var json := JSON.new()  # not JSON.parse_string(): a bad save shouldn't print an engine error
	if json.parse(save_json) != OK or not (json.data is Dictionary):
		return ""
	var d: Variant = json.data
	d = _replace_in_values(Sim.normalize(d), player_name)  # normalize: 42, not 42.0
	if d.get("player") is Dictionary:
		d.player.name = PLAYER_STAND_IN
	var keys: Array = d.keys()
	keys.sort()  # the same order Sim.save_json() writes
	var lines := PackedStringArray()
	for i in keys.size():
		lines.append("%s: %s%s" % [JSON.stringify(keys[i]), JSON.stringify(d[keys[i]], "", true, false), "," if i < keys.size() - 1 else ""])
	return "{\n" + "\n".join(lines) + "\n}"


## The log: when the game was opened, then errors and warnings, then recent game steps. Each
## line is cut to `line_max_chars`. Errors and steps together stay under `log_max_chars`; the
## oldest steps go first, then the oldest errors. The opens list is already capped by PlayLog.
static func log_text(opens: Array, errors: Array, steps: Array, player_name: String, private_dirs: Array, limits: Dictionary) -> String:
	var line_max := int(limits.get("line_max_chars", 160))
	var cap := int(limits.get("log_max_chars", 2000))
	var clean := func(lines: Array) -> Array:
		var r: Array = []
		for l in lines:
			r.append(scrub_text(String(l), player_name, private_dirs).left(line_max))
		return r
	var e: Array = clean.call(errors)
	var s: Array = clean.call(steps)
	while _chars(e) + _chars(s) > cap and not (e.is_empty() and s.is_empty()):
		if not s.is_empty():
			s.pop_front()
		else:
			e.pop_front()
	var out := PackedStringArray(["Opened the game:"])
	out.append_array(_or_none(clean.call(opens)))
	out.append("Errors and warnings:")
	out.append_array(_or_none(e))
	out.append("Recent game steps:")
	out.append_array(_or_none(s))
	return "\n".join(out)


## Removes the typed name, folders that can hold a user name (user data, home), any other
## home-folder path, and email addresses.
static func scrub_text(t: String, player_name: String, private_dirs: Array) -> String:
	for dir in private_dirs:
		if String(dir).length() > 1:
			t = t.replace(String(dir), "~")
	t = RegEx.create_from_string("(?i)(/Users/|/home/|[A-Z]:\\\\Users\\\\)[^/\\\\\\s]+").sub(t, "$1someone", true)
	t = RegEx.create_from_string("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}").sub(t, "email removed", true)
	var re := _name_regex(player_name)
	return re.sub(t, PLAYER_STAND_IN, true) if re != null else t


## Matches the name as a whole word, in any case. null for an empty name.
static func _name_regex(player_name: String) -> RegEx:
	var n := player_name.strip_edges()
	if n == "":
		return null
	var esc := ""
	for ch in n:
		esc += ("\\" + ch) if "\\^$.|?*+()[]{}/-".contains(ch) else ch
	return RegEx.create_from_string("(?i)(?<![A-Za-z0-9])" + esc + "(?![A-Za-z0-9])")


static func _replace_in_values(v: Variant, player_name: String) -> Variant:
	var re := _name_regex(player_name)
	if re == null:
		return v
	return _walk(v, re)


static func _walk(v: Variant, re: RegEx) -> Variant:
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _walk(v[k], re)
		return d
	if v is Array:
		var a: Array = []
		for x in v:
			a.append(_walk(x, re))
		return a
	if v is String:
		return re.sub(v, PLAYER_STAND_IN, true)
	return v


static func _chars(lines: Array) -> int:
	var n := 0
	for l in lines:
		n += String(l).length() + 1
	return n


static func _or_none(lines: Array) -> Array:
	return lines if not lines.is_empty() else [NO_LINES]
