## The way the player is playing (ARCHITECTURE.md §11): the one place shared rules ask what the
## current path does or needs, instead of asking "is the player employed?". Every function here
## does nothing, so a path only writes what it needs. The career is the only path today
## (CareerPath). Like every model, a path holds no state of its own (OIN-253).
class_name PathModel
extends SimModel


# ---- day stages: things the path does ----------------------------------------------------
## The start of a day, after yesterday is cleared and the week's shared resets.
func start_day() -> void:
	pass


## A day the player works (not a day away), after the morning Energy and snapshot.
func start_work() -> void:
	pass


## The end of a day, after its End of Day card is queued.
func end_day() -> void:
	pass


## The start of the weekend, before the week is settled.
func start_weekend() -> void:
	pass


## The path's part of the weekly settle, after expenses. Returns the Weekend card's note.
func settle_week() -> String:
	return ""


## A day away (burnout, leave, sick) was taken today. `kind` is the leave's skip_kind.
func day_away(_kind: String) -> void:
	pass


## The last day of a burnout or extended leave is over.
func back_from_leave(_kind: String) -> void:
	pass


# ---- questions: things shared rules ask --------------------------------------------------
## What this turn is. `booked` is a help session booked for it ("forced_<action>"), or "".
func turn_kind(booked: String) -> String:
	return booked if booked != "" else "work"


func weekly_expenses() -> float:
	return 0.0


func needs_fresh_start() -> bool:
	return false


## The burnout card's tip, or "" for the shared tips.
func burnout_tip() -> String:
	return ""


## The event id of the burnout warning, or "" for no warning.
func burnout_warning() -> String:
	return ""


## True for a day that gets the full End of Day sheet instead of the ribbon.
func is_big_day() -> bool:
	return false


# ---- events (ARCHITECTURE.md §11.4): by default no career card can come up -----------------
## Event ids to try on the day's first turn.
func planned_events() -> Array:
	return []


## False on days with no random card.
func rolls_events_today() -> bool:
	return true


## May this event be picked at random.
func allows_event(_e: Dictionary) -> bool:
	return false


func event_tag_weights() -> Dictionary:
	return {}


## Any condition the engine doesn't answer itself. False when the path doesn't know it, whatever
## value it asks for: a missing job must never make an event eligible.
func event_condition(_key: String, _value) -> bool:
	return false
