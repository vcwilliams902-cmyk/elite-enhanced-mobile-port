class_name SaveGame
extends RefCounted

## One save file in the user's data folder. It holds what the player owns and where the ship is. Where the ship
## is comes in two kinds: docked (the game opens on foot in the promenade) or in flight (the ship is put back at
## its place in the system, heading the way it was). Written when you dock and when you arrive from a jump.

const PATH := "user://savegame.json"
const VERSION := 1


static func exists() -> bool:
	return FileAccess.file_exists(PATH)


static func delete() -> void:
	if exists():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


## Everything to keep, as plain data. flight is the ship's place in space, or empty when docked.
static func snapshot(gs: Node, flight: Dictionary = {}) -> Dictionary:
	var owned: Array[String] = []
	for p in gs.parts:
		if bool(p.get("owned", false)):
			owned.append(String(p["name"]))
	var jobs: Array[String] = []
	for m in gs.missions:
		if bool(m.get("accepted", false)):
			jobs.append(String(m["title"]))
	return {
		"version": VERSION,
		"credits": gs.credits,
		"cargo_cap": gs.cargo_cap,
		"cargo": gs.cargo.duplicate(),
		"hull_hp": gs.hull_hp,
		"hull_max": gs.hull_max,
		"shield_hp": gs.shield_hp,
		"shield_max": gs.shield_max,
		"fuel_pct": gs.fuel_pct,
		"system": gs.current_system,
		"market_day": gs.market_day,
		"kills": gs.kills,
		"parts_owned": owned,
		"jobs_accepted": jobs,
		"docked": flight.is_empty(),
		"flight": flight,
		"ship_blueprint": gs.ship_blueprint.duplicate(true),
		"ship_config": (gs.get("ship_config") as Dictionary).duplicate(true) if gs.get("ship_config") is Dictionary else {},
	}


## Put a snapshot back into GameState. Returns false, changing nothing, if it is not a save we can read.
static func apply(gs: Node, d: Dictionary) -> bool:
	if int(d.get("version", 0)) != VERSION or not d.has("credits") or not d.has("system"):
		return false
	gs.credits = int(d["credits"])
	gs.cargo_cap = int(d.get("cargo_cap", gs.cargo_cap))
	for k: String in gs.cargo.keys():
		gs.cargo[k] = int(Dictionary(d.get("cargo", {})).get(k, 0))
	gs.hull_hp = int(d.get("hull_hp", gs.hull_hp))
	gs.hull_max = int(d.get("hull_max", gs.hull_max))
	gs.shield_hp = int(d.get("shield_hp", gs.shield_hp))
	gs.shield_max = int(d.get("shield_max", gs.shield_max))
	gs.fuel_pct = clampi(int(d.get("fuel_pct", gs.fuel_pct)), 0, 100)
	gs.current_system = String(d["system"])
	gs.market_day = int(d.get("market_day", 0))
	gs.kills = int(d.get("kills", 0))
	var owned: Array = d.get("parts_owned", [])
	for p in gs.parts:
		p["owned"] = owned.has(p["name"])
	var bp: Variant = d.get("ship_blueprint", {})
	gs.ship_blueprint = (bp as Dictionary).duplicate(true) if bp is Dictionary else {}
	var sc: Variant = d.get("ship_config", {})
	if sc is Dictionary:
		gs.set("ship_config", (sc as Dictionary).duplicate(true))
	var jobs: Array = d.get("jobs_accepted", [])
	for m in gs.missions:
		m["accepted"] = jobs.has(m["title"])
	var flight: Dictionary = d.get("flight", {})
	if bool(d.get("docked", true)) or flight.is_empty():
		# Docked: open on foot in the promenade, at home (the only station so far).
		gs.current_system = StarSystems.HOME
		gs.pending_flight = {}
		gs.spawn_in_promenade = true
		gs.ship_location_mode = "DOCKED_STATION"
	else:
		gs.pending_flight = flight
		gs.ship_location_mode = "IN_SPACE"
	return true


static func save_game(gs: Node, flight: Dictionary = {}) -> bool:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		push_error("save: cannot write %s" % PATH)
		return false
	f.store_string(JSON.stringify(snapshot(gs, flight), "\t"))
	return true


## Writes only the ship blueprint into the save, keeping everything else in it as it was (the block builder has no
## idea where the ship is). With no save yet, writes a fresh docked one.
static func update_ship_blueprint(gs: Node) -> bool:
	if not exists():
		return save_game(gs)
	var f := FileAccess.open(PATH, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
	f = null
	if not parsed is Dictionary:
		return save_game(gs)
	var d: Dictionary = parsed
	d["ship_blueprint"] = gs.ship_blueprint.duplicate(true)
	var w := FileAccess.open(PATH, FileAccess.WRITE)
	if w == null:
		push_error("save: cannot write %s" % PATH)
		return false
	w.store_string(JSON.stringify(d, "\t"))
	return true


static func load_game(gs: Node) -> bool:
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not parsed is Dictionary:
		push_warning("save: %s is not readable, starting fresh" % PATH)
		return false
	return apply(gs, parsed)


## Vectors and bases as flat number lists, so they survive JSON.
static func pack_vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func unpack_vec(a: Variant) -> Vector3:
	if a is Array and (a as Array).size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


static func pack_basis(b: Basis) -> Array:
	return pack_vec(b.x) + pack_vec(b.y) + pack_vec(b.z)


static func unpack_basis(a: Variant) -> Basis:
	if a is Array and (a as Array).size() == 9:
		var l: Array = a
		return Basis(unpack_vec(l.slice(0, 3)), unpack_vec(l.slice(3, 6)), unpack_vec(l.slice(6, 9)))
	return Basis.IDENTITY
