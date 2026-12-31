## Event and text validator (GDD 3.10). Runs in CI; exit code 1 fails the build on any error.
## The rules are in tools/event_validator.gd, and docs/EVENTS.md §12.2 lists them.
##   godot --headless --script res://tools/validate_events.gd
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")
const EventValidator := preload("res://tools/event_validator.gd")

var data


func _init() -> void:
	data = DataScript.new()
	var errors: Array = EventValidator.new(data).validate()
	for e in errors:
		printerr("ERROR: ", e)
	print("validated %d events, %d errors" % [data.event_order.size(), errors.size()])
	quit(1 if errors.size() > 0 else 0)


# Free the Data node: it never joins the tree, so it would leak at exit (QA OIN-24 B9).
func _finalize() -> void:
	if is_instance_valid(data):
		data.free()
