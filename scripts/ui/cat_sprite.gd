## Null, the office cat. Code-drawn placeholder (12x9 px) until the 9-frame cat sprite
## from the art list (GDD 7.1) is delivered. Original pixel pattern, palette colours.
class_name CatSprite
extends Control

const PATTERN := [
	"..g......g..",
	".ggg....ggg.",
	".gwgggggwgg.",
	".gkgwwwgkgg.",
	"..ggpgpgg...",
	"...gggggggg.",
	"...ggggggggg",
	"...gg.gg.gg.",
	"...kk.kk.kk.",
]
const COLORS := {"g": Color("7a6e7f"), "w": Color("f4ece1"), "k": Color("2b2135"), "p": Color("ee9b8f")}

var px := 3
var flip := false


func _init(scale_px := 3) -> void:
	px = scale_px
	custom_minimum_size = Vector2(12 * px, 9 * px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	for y in PATTERN.size():
		var row: String = PATTERN[y]
		for x in row.length():
			var c := row[x]
			if COLORS.has(c):
				var xx := (11 - x) if flip else x
				draw_rect(Rect2(xx * px, y * px, px, px), COLORS[c])
