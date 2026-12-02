class_name RadioChatter
extends Node

## Atmospheric ATC & subspace radio chatter for Sol, starports, and auto-dock approach.
## Emits `chatter_received(sender, line)` and plays a subtle VHF squelch via Sfx.

signal chatter_received(sender: String, line: String)

const MIN_GAP_S := 18.0
const MAX_GAP_S := 34.0

const STATION_LINES := [
	["PACIFICA TOWER", "Coalition traffic: hold 120 m/s inside the mail slot corridor."],
	["BAY CONTROL 01", "Freighter Meridian cleared for Bay 04 hydraulic descent."],
	["JET ORBITAL", "Spinward concourse express departing East Gate in two minutes."],
	["PACIFICA ATC", "All incoming vessels: switch transponders to Coalition channel 4."],
	["UNION CUSTOMS", "Routine manifest scan active along the orbital approach lane."],
	["HARBOR MASTER", "Fuel tenders standing by on Bay 01 — docking fees waived for Coalition craft."],
]

const AUTODOCK_LINES := [
	["PACIFICA APPROACH", "Auto-dock guidance locked. Sit back and enjoy the waltz, Commander."],
	["PACIFICA TOWER", "Alignment green. Bringing you smoothly through the slot."],
	["BAY CONTROL 01", "Magnetic grapple armed. Pad 01 standing by for touchdown."],
]

const SPACE_LINES := [
	["SOL RELAY 7", "Traffic advisory: unscheduled distress burst logged in the outer Earth lane."],
	["UNION PATROL", "Deep-orbit sensor sweep clean. Watch for Freeport scavengers past the Moon."],
	["NAV BEACON SOL", "Solar weather nominal. Supercruise corridors clear to Wolf 359 and Sirius."],
	["COALITION OPS", "Reminder: unregistered craft near derelict hulls must be reported to Relay 7."],
	["CARGO NET", "High-tech medical isotopes fetching strong spreads at Sirius Highport."],
]

var enabled: bool = true
var _timer: float = 9.0
var _rng := RandomNumberGenerator.new()
var _last_line: String = ""


func _ready() -> void:
	_rng.randomize()
	_timer = _rng.randf_range(8.0, 14.0)


func step(delta: float, context: String) -> Dictionary:
	if not enabled or context == "":
		return {}
	_timer -= delta
	if _timer > 0.0:
		return {}
	_timer = _rng.randf_range(MIN_GAP_S, MAX_GAP_S)
	return emit_now(context)


func emit_now(context: String) -> Dictionary:
	var pool: Array = SPACE_LINES
	match context:
		"station":
			pool = STATION_LINES
		"autodock":
			pool = AUTODOCK_LINES
		_:
			pool = SPACE_LINES
	if pool.is_empty():
		return {}
	var pick: Array = pool[_rng.randi_range(0, pool.size() - 1)]
	if String(pick[1]) == _last_line and pool.size() > 1:
		pick = pool[(_rng.randi_range(0, pool.size() - 1) + 1) % pool.size()]
	_last_line = String(pick[1])
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and DisplayServer.get_name() != "headless":
		sfx.call("play", "radio_squelch", -15.0, _rng.randf_range(0.92, 1.08), "UI")
	chatter_received.emit(String(pick[0]), String(pick[1]))
	return {"sender": String(pick[0]), "line": String(pick[1])}
