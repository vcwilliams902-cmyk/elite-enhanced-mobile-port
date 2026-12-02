class_name SaveGame
extends RefCounted

## Saves in the user's data folder, Elite rules: the game is only ever saved while docked, and a save always opens
## docked at the station it was made at. Quitting or crashing in flight saves nothing, so Continue puts you back at
## your last dock and whatever happened since is lost.
##
## Slot 0 is the dock autosave (Continue), written every time you dock and after every deal at the station.
## Slots 1..SLOT_COUNT are commander saves the pilot writes from the station menu.

const PATH := "user://savegame.json"
const SLOT_COUNT := 3
const VERSION := 1

## What the old flat upgrades cost, refunded when a pre-module save loads.
const LEGACY_PART_COST := {
	"Pulse Laser Mk II": 650, "Shield Booster (+40)": 520, "Cargo Rack (+10t)": 400, "Fuel Scoop": 350,
	"Trade Scanner Mk I": 480, "ECM Countermeasure": 820, "Military Pulse Laser": 1650,
}


static func exists() -> bool:
	return FileAccess.file_exists(slot_path(0))


## Folder every slot lives in. Tests point this at a scratch folder so they never touch a player's saves.
static var base_dir := "user://"


static func slot_path(slot: int) -> String:
	return base_dir.path_join("savegame.json" if slot <= 0 else "commander_%d.json" % slot)


static func slot_exists(slot: int) -> bool:
	return FileAccess.file_exists(slot_path(slot))


static func save_slot(gs: Node, slot: int) -> bool:
	return _write(slot_path(slot), snapshot(gs))


static func load_slot(gs: Node, slot: int) -> bool:
	var d := _read(slot_path(slot))
	return not d.is_empty() and apply(gs, d)


## What the load screen shows for a slot: {exists, station, system, credits, rank, saved_at}.
static func slot_info(slot: int) -> Dictionary:
	var d := _read(slot_path(slot))
	if d.is_empty() or int(d.get("version", 0)) != VERSION:
		return {"exists": false}
	return {
		"exists": true,
		"station": String(d.get("station_name", "")),
		"system": String(d.get("system", "")),
		"credits": int(d.get("credits", 0)),
		"rank": String(d.get("rank", "")),
		"saved_at": String(d.get("saved_at", "")),
	}


static func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


static func _write(path: String, d: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("save: cannot write %s" % path)
		return false
	f.store_string(JSON.stringify(d, "\t"))
	return true


static func delete() -> void:
	if exists():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(slot_path(0)))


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
		"cargo_cost_basis": gs.cargo_cost_basis.duplicate(),
		"build_materials": gs.build_materials.duplicate(),
		"hull_hp": gs.hull_hp,
		"hull_max": gs.hull_max,
		"shield_hp": gs.shield_hp,
		"shield_max": gs.shield_max,
		"fuel_pct": gs.fuel_pct,
		"system": gs.current_system,
		"station_name": gs.station_name,
		"market_day": gs.market_day,
		"kills": gs.kills,
		"parts_owned": owned,
		"jobs_accepted": jobs,
		"active_contracts": gs.active_contracts.duplicate(true),
		"completed_contracts": gs.completed_contracts,
		"trade_profit_total": gs.trade_profit_total,
		"faction_rep": gs.faction_rep.duplicate(),
		"market_bought_today": gs.market_bought_today.duplicate(),
		"hired_crew": gs.hired_crew.duplicate(),
		"fines": (gs.get("fines") as Dictionary).duplicate(),
		"rank": String(gs.call("pilot_rank")),
		"saved_at": Time.get_datetime_string_from_system(false, true),
		"docked": flight.is_empty(),
		"flight": flight,
		"loadout": (gs.call("ship_loadout") as Dictionary).duplicate(true),
		"module_ammo": (gs.get("module_ammo") as Dictionary).duplicate(),
		"probes": int(gs.get("probes")),
		"surveyed_systems": (gs.get("surveyed_systems") as Dictionary).duplicate(true),
		"unsold_cartographics": (gs.get("unsold_cartographics") as Dictionary).duplicate(true),
		"exploration_profit_total": int(gs.get("exploration_profit_total")),
		"ship_blueprint": gs.ship_blueprint.duplicate(true),
		"ship_config": (gs.get("ship_config") as Dictionary).duplicate(true) if gs.get("ship_config") is Dictionary else {},
		"commander_name": String(gs.get("commander_name")),
		"commander_rank": String(gs.get("commander_rank")),
		"owned_hulls": (gs.get("owned_hulls") as Array).duplicate(),
		"crew_roster": (gs.get("crew_roster") as Array).duplicate(true),
		"story_quests": (gs.get("story_quests") as Dictionary).duplicate(true),
		"active_passengers": (gs.get("active_passengers") as Array).duplicate(true),
		"upkeep_last_paid_day": int(gs.get("upkeep_last_paid_day")),
		"upkeep_overdue": int(gs.get("upkeep_overdue")),
	}


## Put a snapshot back into GameState. Returns false, changing nothing, if it is not a save we can read.
static func apply(gs: Node, d: Dictionary) -> bool:
	if int(d.get("version", 0)) != VERSION or not d.has("credits") or not d.has("system"):
		return false
	gs.credits = int(d["credits"])
	gs.cargo_cap = int(d.get("cargo_cap", gs.cargo_cap))
	for k: String in gs.cargo.keys():
		gs.cargo[k] = int(Dictionary(d.get("cargo", {})).get(k, 0))
	var cb: Variant = d.get("cargo_cost_basis", {})
	gs.cargo_cost_basis = {}
	if cb is Dictionary:
		for k: String in (cb as Dictionary).keys():
			gs.cargo_cost_basis[k] = int((cb as Dictionary)[k])
	var bm: Variant = d.get("build_materials", {})
	for mk: String in gs.build_materials.keys():
		gs.build_materials[mk] = int((bm as Dictionary).get(mk, 0)) if bm is Dictionary else 0
	gs.hull_hp = int(d.get("hull_hp", gs.hull_hp))
	gs.hull_max = int(d.get("hull_max", gs.hull_max))
	gs.shield_hp = int(d.get("shield_hp", gs.shield_hp))
	gs.shield_max = int(d.get("shield_max", gs.shield_max))
	gs.fuel_pct = clampi(int(d.get("fuel_pct", gs.fuel_pct)), 0, 100)
	var saved_sys := String(d["system"])
	gs.current_system = saved_sys if saved_sys != "" else StarSystems.HOME
	var saved_st := String(d.get("station_name", ""))
	if saved_st != "":
		gs.station_name = saved_st
	else:
		var info := GalaxyNetwork.system_info(gs.current_system)
		gs.station_name = String(info.get("station_name", "Pacifica Station"))
	gs.market_day = int(d.get("market_day", 0))
	gs.kills = int(d.get("kills", 0))
	# Modules. Saves from before modules list bought parts instead: the ship comes back stock and those parts are
	# paid back in full, so nothing is lost.
	var lo: Variant = d.get("loadout", {})
	if lo is Dictionary and not (lo as Dictionary).is_empty():
		gs.call("set_loadout", lo)
	else:
		gs.call("set_loadout", ShipLoadout.stock())
		for pname in (d.get("parts_owned", []) as Array):
			gs.credits += int(LEGACY_PART_COST.get(String(pname), 0))
	var ma: Variant = d.get("module_ammo", {})
	var ammo_out := {}
	if ma is Dictionary:
		for ak: String in (ma as Dictionary).keys():
			ammo_out[ak] = maxi(0, int((ma as Dictionary)[ak]))
	gs.set("module_ammo", ammo_out)
	gs.set("probes", int(d.get("probes", 0)))
	var sv: Variant = d.get("surveyed_systems", {})
	gs.set("surveyed_systems", (sv as Dictionary).duplicate(true) if sv is Dictionary else {})
	var uc: Variant = d.get("unsold_cartographics", {})
	gs.set("unsold_cartographics", (uc as Dictionary).duplicate(true) if uc is Dictionary else {})
	gs.set("exploration_profit_total", int(d.get("exploration_profit_total", 0)))
	gs.call("apply_loadout_limits")
	gs.hull_hp = clampi(int(d.get("hull_hp", gs.hull_hp)), 0, gs.hull_max)
	gs.shield_hp = clampi(int(d.get("shield_hp", gs.shield_hp)), 0, gs.shield_max)
	var bp: Variant = d.get("ship_blueprint", {})
	gs.ship_blueprint = (bp as Dictionary).duplicate(true) if bp is Dictionary else {}
	var sc: Variant = d.get("ship_config", {})
	if sc is Dictionary:
		gs.set("ship_config", (sc as Dictionary).duplicate(true))
	var jobs: Array = d.get("jobs_accepted", [])
	for m in gs.missions:
		m["accepted"] = jobs.has(m["title"])
	var ac: Variant = d.get("active_contracts", [])
	gs.active_contracts.clear()
	if ac is Array:
		for entry in (ac as Array):
			if entry is Dictionary:
				gs.active_contracts.append((entry as Dictionary).duplicate(true))
	gs.completed_contracts = int(d.get("completed_contracts", 0))
	gs.trade_profit_total = int(d.get("trade_profit_total", 0))
	var fr: Variant = d.get("faction_rep", {})
	if fr is Dictionary:
		for fk: String in gs.faction_rep.keys():
			if (fr as Dictionary).has(fk):
				gs.faction_rep[fk] = clampi(int((fr as Dictionary)[fk]), -100, 100)
	var mbt: Variant = d.get("market_bought_today", {})
	gs.market_bought_today.clear()
	if mbt is Dictionary:
		for mk: String in (mbt as Dictionary).keys():
			gs.market_bought_today[mk] = int((mbt as Dictionary)[mk])
	var crew: Variant = d.get("hired_crew", [])
	gs.hired_crew.clear()
	if crew is Array:
		for c in (crew as Array):
			gs.hired_crew.append(String(c))
	var fn: Variant = d.get("fines", {})
	var fines_out := {}
	if fn is Dictionary:
		for fk: String in (fn as Dictionary).keys():
			var amt := int((fn as Dictionary)[fk])
			if amt > 0:
				fines_out[fk] = amt
	gs.set("fines", fines_out)
	var cname := String(d.get("commander_name", "Vance"))
	gs.set("commander_name", cname if cname != "" else "Vance")
	var crank := String(d.get("commander_rank", "Ensign"))
	gs.set("commander_rank", crank if crank != "" else "Ensign")
	var oh: Variant = d.get("owned_hulls", [])
	var oh_out: Array[String] = []
	if oh is Array and not (oh as Array).is_empty():
		for h in (oh as Array):
			oh_out.append(String(h))
	else:
		oh_out.append(String(gs.call("ship_loadout").get("hull", ShipHulls.STARTER)))
	gs.set("owned_hulls", oh_out)
	var cr: Variant = d.get("crew_roster", [])
	var cr_out: Array[Dictionary] = []
	if cr is Array:
		for entry in (cr as Array):
			if entry is Dictionary:
				cr_out.append((entry as Dictionary).duplicate(true))
	gs.set("crew_roster", cr_out)
	var sq: Variant = d.get("story_quests", {})
	if sq is Dictionary and not (sq as Dictionary).is_empty():
		gs.set("story_quests", (sq as Dictionary).duplicate(true))
	else:
		gs.set("story_quests", {"beowulf_mayday": {"stage": "NOT_STARTED", "saucer_telemetry": false, "captain_recruited": false}})
	var pax: Variant = d.get("active_passengers", [])
	var pax_out: Array[Dictionary] = []
	if pax is Array:
		for entry in (pax as Array):
			if entry is Dictionary:
				pax_out.append((entry as Dictionary).duplicate(true))
	gs.set("active_passengers", pax_out)
	gs.set("upkeep_last_paid_day", int(d.get("upkeep_last_paid_day", gs.market_day)))
	gs.set("upkeep_overdue", maxi(0, int(d.get("upkeep_overdue", 0))))
	# Elite rules: every save opens docked at its system's station. Older saves made in flight carry a "flight"
	# entry; it is ignored, so they resume at the station of the system they were made in.
	var meta := GalaxyNetwork.system_info(gs.current_system)
	if gs.current_system != StarSystems.HOME and not bool(meta.get("inhabited", false)):
		gs.current_system = StarSystems.HOME
		gs.station_name = "Pacifica Station"
	gs.pending_flight = {}
	gs.spawn_in_promenade = true
	gs.ship_location_mode = "DOCKED_STATION"
	return true


static func save_game(gs: Node, flight: Dictionary = {}) -> bool:
	return _write(slot_path(0), snapshot(gs, flight))


## Writes only the ship blueprint into the save, keeping everything else in it as it was (the block builder has no
## idea where the ship is). With no save yet, writes a fresh docked one.
static func update_ship_blueprint(gs: Node) -> bool:
	if not exists():
		return save_game(gs)
	var f := FileAccess.open(slot_path(0), FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
	f = null
	if not parsed is Dictionary:
		return save_game(gs)
	var d: Dictionary = parsed
	d["ship_blueprint"] = gs.ship_blueprint.duplicate(true)
	var w := FileAccess.open(slot_path(0), FileAccess.WRITE)
	if w == null:
		push_error("save: cannot write %s" % slot_path(0))
		return false
	w.store_string(JSON.stringify(d, "\t"))
	return true


static func load_game(gs: Node) -> bool:
	var f := FileAccess.open(slot_path(0), FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not parsed is Dictionary:
		push_warning("save: %s is not readable, starting fresh" % slot_path(0))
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
