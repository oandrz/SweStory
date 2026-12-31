## Base for the helper models Sim splits its game rules into (ARCHITECTURE.md §10).
##
## A model holds no state of its own: it works on Sim's `st`, `D` and `rng` through a weak
## back-reference, the pattern EventEngine uses. Sim owns its models, so a strong reference
## here would be a RefCounted cycle and every Sim would leak (QA OIN-24 B9).
## Sim keeps the public API; UI, bot and tools code calls Sim, never a model directly.
class_name SimModel
extends RefCounted

var _sim_ref: WeakRef
var sim: Sim:
	get:
		return _sim_ref.get_ref()
## Read through Sim every time: new_game and load_save replace Sim's `st` Dictionary.
var st: Dictionary:
	get:
		return sim.st
var D:
	get:
		return sim.D
var rng: RandomNumberGenerator:
	get:
		return sim.rng
var events: EventEngine:
	get:
		return sim.events


func _init(s: Sim) -> void:
	_sim_ref = weakref(s)
