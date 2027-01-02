## Breaks event hints into lines (OIN-168). Kept apart from UIKit, and free of the autoloads, so
## the event validator can check a hint with the same code that draws it.
class_name TextWrap
extends RefCounted

const FONT := preload("res://art/fonts/desk9.fnt")
const FONT_SIZE := 13
const HINT_W := 236  # an event choice is 248 px wide, with its text 6 px in on each side
const HINT_LINES := 2  # the most hint lines a choice may need (Game Designer, OIN-193)


static func width(text: String) -> float:
	return FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x


## Joins the entries with two spaces into lines no wider than `max_w`. An entry is never split.
static func lines(entries: Array, max_w: float) -> Array:
	var out: Array = []
	for entry: String in entries:
		if not out.is_empty() and width(out[-1] + "  " + entry) <= max_w:
			out[-1] += "  " + entry
		else:
			out.append(entry)
	return out
