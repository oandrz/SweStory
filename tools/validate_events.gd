## Event, text and tutorial validator (GDD 3.10). Runs in CI; exit code 1 fails the build on any error.
## The rules are in tools/event_validator.gd, and docs/EVENTS.md §12.2 lists them. The tutorial's are in
## tools/tutorial_validator.gd and docs/TUTORIAL.md.
##   godot --headless --script res://tools/validate_events.gd
extends SceneTree

const DataScript := preload("res://scripts/core/data.gd")
const EventValidator := preload("res://tools/event_validator.gd")
const TutorialValidator := preload("res://tools/tutorial_validator.gd")

var data


func _init() -> void:
	var script_errors := EventValidator.ScriptErrorCounter.new()
	OS.add_logger(script_errors)
	data = DataScript.new()
	var validator := EventValidator.new(data)
	validator.validate()
	var errors: Array = validator.errors
	errors.append_array(TutorialValidator.new(data).validate())
	if script_errors.count > 0:
		errors.append("%d script error(s) while checking, see SCRIPT ERROR above. Part of the content wasn't checked" % script_errors.count)
	OS.remove_logger(script_errors)
	for e in errors:
		printerr("ERROR: ", e)
	print("validated %d events and %d tutorial steps, %d errors" % [data.event_order.size(), data.tutorial.get("steps", []).size(), errors.size()])
	quit(1 if errors.size() > 0 else 0)


# Free the Data node: it never joins the tree, so it would leak at exit (QA OIN-24 B9).
func _finalize() -> void:
	if is_instance_valid(data):
		data.free()
