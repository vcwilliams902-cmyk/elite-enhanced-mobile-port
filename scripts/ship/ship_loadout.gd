class_name ShipLoadout
extends RefCounted

## A ship as fitted: which module sits in each slot of its hull, and the numbers that come out of it.
##
## A loadout is plain data so it saves as JSON:
##   {"hull": "wren", "slots": {slot_key: module_id}, "prio": {slot_key: 1..5}}
## Slot keys: the core kinds ("power_plant", "thrusters", ...), "opt1".."optN" (optional internals),
## "hp1".."hpN" (hardpoints) and "ut1".."utN" (utility mounts). Core slots are never empty.
##
## Power: modules are switched on in priority order (1 first) while the power plant can carry them; a priority group
## that does not fit is switched off and adds nothing. Core modules always come first.
##
## Jump range follows   range = opt_mass / mass * (1000 * fuel / linear) ^ (1 / power_k)
## and a jump of d light-years burns   fuel = linear / 1000 * (d * mass / opt_mass) ^ power_k   tonnes.
##
## No autoloads here: GameState holds the live loadout and calls these.

const PRIO_MIN := 1
const PRIO_MAX := 5
const SELL_BACK := 0.9  # share of a module's price the outfitter pays back


## Every slot of a hull, in display order: [{key, slot, size, kind}] (kind is the core kind, else "").
static func slot_list(hull_id: String) -> Array[Dictionary]:
	var h := ShipHulls.get_hull(hull_id)
	var out: Array[Dictionary] = []
	for kind: String in ShipModules.CORE_KINDS:
		out.append({"key": kind, "slot": "core", "size": int(h["core"][kind]), "kind": kind})
	var opt: Array = h["optional"]
	for i in opt.size():
		out.append({"key": "opt%d" % (i + 1), "slot": "optional", "size": int(opt[i]), "kind": ""})
	var hps: Array = h["hardpoints"]
	for i in hps.size():
		out.append({"key": "hp%d" % (i + 1), "slot": "hardpoint", "size": int(hps[i]), "kind": ""})
	for i in int(h["utility"]):
		out.append({"key": "ut%d" % (i + 1), "slot": "utility", "size": 0, "kind": ""})
	return out


static func slot_info(hull_id: String, key: String) -> Dictionary:
	for s in slot_list(hull_id):
		if String(s["key"]) == key:
			return s
	return {}


## A hull as it leaves the yard: E-grade core modules at full size, plus the hull's stock fittings.
static func stock(hull_id: String = ShipHulls.STARTER) -> Dictionary:
	var h := ShipHulls.get_hull(hull_id)
	var slots := {}
	for kind: String in ShipModules.CORE_KINDS:
		var g := "C" if kind == "fuel_tank" else "E"
		slots[kind] = ShipModules.core_id(kind, int(h["core"][kind]), g)
	for k: String in (h["stock"] as Dictionary).keys():
		slots[k] = String(h["stock"][k])
	return {"hull": hull_id if ShipHulls.has(hull_id) else ShipHulls.STARTER, "slots": slots, "prio": {}}


## Mends a loadout read from a save: unknown hull -> starter, missing core -> stock part, bad modules dropped.
static func normalize(lo: Dictionary) -> Dictionary:
	var hull_id := String(lo.get("hull", ShipHulls.STARTER))
	if not ShipHulls.has(hull_id):
		return stock()
	var base := stock(hull_id)
	var out := {"hull": hull_id, "slots": {}, "prio": {}}
	var given: Dictionary = lo.get("slots", {}) if lo.get("slots", {}) is Dictionary else {}
	for s in slot_list(hull_id):
		var key := String(s["key"])
		var mid := String(given.get(key, ""))
		if mid != "" and fit_problem_in_slot(s, mid) == "":
			out["slots"][key] = mid
		elif String(s["slot"]) == "core":
			out["slots"][key] = String(base["slots"][key])
	var pr: Dictionary = lo.get("prio", {}) if lo.get("prio", {}) is Dictionary else {}
	for key: String in pr.keys():
		if out["slots"].has(key):
			out["prio"][key] = clampi(int(pr[key]), PRIO_MIN, PRIO_MAX)
	return out


## Why a module cannot go in this slot, or "" if it can (ignoring money, tech level and power).
static func fit_problem_in_slot(slot: Dictionary, module_id: String) -> String:
	var m := ShipModules.get_module(module_id)
	if m.is_empty():
		return "UNKNOWN MODULE"
	if String(m["slot"]) != String(slot["slot"]):
		return "WRONG SLOT"
	if String(slot["slot"]) == "core":
		if String(m["kind"]) != String(slot["kind"]):
			return "WRONG SLOT"
		if int(m["size"]) != int(slot["size"]) and not (String(m["kind"]) == "fuel_tank" and int(m["size"]) <= int(slot["size"])):
			return "SIZE %d ONLY" % int(slot["size"])
		return ""
	if int(m["size"]) > int(slot["size"]):
		return "TOO BIG"
	return ""


## Why `module_id` cannot go in `key` of this loadout, or "". Checks the slot, one shield generator per ship, and
## that the core modules still have power afterwards.
static func fit_problem(lo: Dictionary, key: String, module_id: String) -> String:
	var hull_id := String(lo.get("hull", ShipHulls.STARTER))
	var slot := slot_info(hull_id, key)
	if slot.is_empty():
		return "NO SUCH SLOT"
	var p := fit_problem_in_slot(slot, module_id)
	if p != "":
		return p
	var m := ShipModules.get_module(module_id)
	if String(m["kind"]) == "shield":
		for k: String in (lo["slots"] as Dictionary).keys():
			if k != key and String(ShipModules.get_module(String(lo["slots"][k])).get("kind", "")) == "shield":
				return "ONE SHIELD ONLY"
	var trial := with_module(lo, key, module_id)
	if not bool(stats(trial)["core_powered"]):
		return "NOT ENOUGH POWER"
	return ""


## A copy of the loadout with `module_id` in `key` ("" empties a non-core slot).
static func with_module(lo: Dictionary, key: String, module_id: String) -> Dictionary:
	var out := lo.duplicate(true)
	if module_id == "":
		(out["slots"] as Dictionary).erase(key)
		(out["prio"] as Dictionary).erase(key)
	else:
		out["slots"][key] = module_id
	return out


## Modules that could go in this slot at all (any tech level), cheapest first within each kind.
static func candidates(hull_id: String, key: String) -> Array[String]:
	var slot := slot_info(hull_id, key)
	var out: Array[String] = []
	if slot.is_empty():
		return out
	for id in ShipModules.all_ids():
		if fit_problem_in_slot(slot, id) == "":
			out.append(id)
	return out


static func priority(lo: Dictionary, key: String) -> int:
	var info := slot_info(String(lo.get("hull", ShipHulls.STARTER)), key)
	if String(info.get("slot", "")) == "core":
		return 0
	return int((lo.get("prio", {}) as Dictionary).get(key, 1))


## Resale value of everything fitted (not the hull).
static func modules_value(lo: Dictionary) -> int:
	var v := 0
	for k: String in (lo["slots"] as Dictionary).keys():
		v += int(ShipModules.get_module(String(lo["slots"][k])).get("cost", 0))
	return v


## Full value of a loadout: hull cost plus fitted modules.
static func total_value(lo: Dictionary) -> int:
	var hull_id := String(lo.get("hull", ShipHulls.STARTER))
	var h := ShipHulls.get_hull(hull_id)
	return int(h.get("cost", 0)) + modules_value(lo)


## Full price of a hull as it leaves the shipyard with its stock modules.
static func stock_value(hull_id: String) -> int:
	return total_value(stock(hull_id))


## Everything the loadout adds up to. cargo_t and fuel_t are what the ship carries now (for mass and range).
## Keys: hull, mass, mass_empty, power_out, power_draw, core_powered, powered{key: bool}, hull_max, shield_max,
## shield_regen, cargo_cap, fuel_cap_t, scoop_tps, probe_cap, scan_ls, sensor_range, thrust_factor, agility,
## jump{opt_mass, max_fuel, linear, power_k}, jump_range_ly (now), jump_range_full_ly (full tank, empty hold),
## weapons[{key, id, kind, size, dps, range, heat, mount, powered}], dist{...}
static func stats(lo: Dictionary, cargo_t: float = 0.0, fuel_t: float = -1.0) -> Dictionary:
	var hull_id := String(lo.get("hull", ShipHulls.STARTER))
	var h := ShipHulls.get_hull(hull_id)
	var slots: Dictionary = lo.get("slots", {})
	var mass_mod := 0.0
	var power_out := 0.0
	# 1. Mass and plant output
	for key: String in slots.keys():
		var m := ShipModules.get_module(String(slots[key]))
		if m.is_empty():
			continue
		mass_mod += float(m["mass"])
		if String(m["kind"]) == "power_plant":
			power_out += float(m["stats"]["output"])
	# 2. Power in priority order
	var groups := {}
	for key: String in slots.keys():
		var pr := priority(lo, key)
		if not groups.has(pr):
			groups[pr] = []
		(groups[pr] as Array).append(key)
	var order := groups.keys()
	order.sort()
	var powered := {}
	var draw := 0.0
	var core_ok := true
	var cut := false
	for pr: int in order:
		var gdraw := 0.0
		for key: String in groups[pr]:
			gdraw += float(ShipModules.get_module(String(slots[key])).get("power", 0.0))
		var fits := not cut and draw + gdraw <= power_out + 0.0001
		if pr == 0 and not fits:
			core_ok = false
		if not fits:
			cut = true
		for key: String in groups[pr]:
			powered[key] = fits or float(ShipModules.get_module(String(slots[key])).get("power", 0.0)) <= 0.0
		if fits:
			draw += gdraw
	# 3. Sum what the powered modules give
	var out := {
		"hull": hull_id, "power_out": power_out, "power_draw": snappedf(draw, 0.01), "core_powered": core_ok,
		"powered": powered, "hull_max": int(h["hull"]), "shield_max": 0, "shield_regen": 0.0, "cargo_cap": 0,
		"fuel_cap_t": 0.0, "scoop_tps": 0.0, "probe_cap": 0, "scan_ls": 0, "sensor_range": 4000, "agility": float(h["agility"]),
		"heat_eff": 1.0, "weapons": [], "dist": {}, "jump": {}, "utilities": [],
	}
	var shield_base := 0.0
	var booster := 0.0
	var thr: Dictionary = {}
	for s in slot_list(hull_id):
		var key := String(s["key"])
		if not slots.has(key):
			continue
		var m := ShipModules.get_module(String(slots[key]))
		var st: Dictionary = m.get("stats", {})
		var on := bool(powered.get(key, false))
		match String(m.get("kind", "")):
			"power_plant":
				out["heat_eff"] = float(st.get("heat_eff", 1.0))
			"cargo":
				out["cargo_cap"] = int(out["cargo_cap"]) + int(st["cargo_t"])
			"fuel_tank", "fuel":
				out["fuel_cap_t"] = float(out["fuel_cap_t"]) + float(st["fuel_t"])
			"plating":
				out["hull_max"] = int(out["hull_max"]) + int(st["hull"])
			"shield":
				if on:
					shield_base = float(st["shield"])
					out["shield_regen"] = float(st["regen"])
			"booster":
				if on:
					booster += float(st["shield_pct"])
			"chaff", "heatsink", "scb":
				(out["utilities"] as Array).append({
					"key": key, "id": String(m["id"]), "kind": String(m["kind"]),
					"powered": on, "stats": st.duplicate(),
				})
			"scoop":
				if on:
					out["scoop_tps"] = float(out["scoop_tps"]) + float(st["scoop_tps"])
			"probes":
				if on:
					out["probe_cap"] = int(out["probe_cap"]) + int(st["probe_cap"])
			"scanner":
				if on:
					out["scan_ls"] = maxi(int(out["scan_ls"]), int(st["scan_ls"]))
			"sensors":
				out["sensor_range"] = int(st["range"]) if on else 1500
			"power_dist":
				out["dist"] = st.duplicate()
			"thrusters":
				thr = st
			"jump_drive":
				out["jump"] = st.duplicate() if on else {}
		if String(m.get("slot", "")) == "hardpoint":
			(out["weapons"] as Array).append({
				"key": key, "id": String(m["id"]), "kind": String(m["kind"]), "size": int(m["size"]),
				"dps": float(st["dps"]), "range": float(st["range"]), "heat": float(st["heat"]),
				"mount": String(st["mount"]), "dmg_type": String(st.get("dmg_type", "thermal")),
				"proj_speed": float(st.get("proj_speed", 0.0)), "fire_rate": float(st.get("fire_rate", 0.0)),
				"ammo": int(st.get("ammo", 0)), "powered": on,
			})
	out["shield_max"] = roundi(shield_base * (1.0 + booster))
	var mass_empty := float(h["mass"]) + mass_mod
	var fuel_now := float(out["fuel_cap_t"]) if fuel_t < 0.0 else fuel_t
	var mass := mass_empty + fuel_now + maxf(0.0, cargo_t)
	out["mass_empty"] = snappedf(mass_empty, 0.01)
	out["mass"] = snappedf(mass, 0.01)
	# Thrust: rating times how the ship's mass compares to what the thrusters are built for. The stock starter is 1.0.
	out["thrust_factor"] = _thrust_raw(thr, mass) / _stock_thrust_raw() if not thr.is_empty() and core_ok else 0.3
	var full_mass := mass_empty + float(out["fuel_cap_t"])
	out["jump_range_ly"] = jump_range(out["jump"], mass, fuel_now)
	out["jump_range_full_ly"] = jump_range(out["jump"], full_mass, float(out["fuel_cap_t"]))
	return out


static func _thrust_raw(thr: Dictionary, mass: float) -> float:
	if thr.is_empty():
		return 0.0
	return float(thr["perf"]) * sqrt(float(thr["opt_mass"]) / maxf(mass, 1.0))


static var _stock_raw := -1.0


## The stock starter's thrust figure laden with half a hold and a full tank, so the starter flies as it always has.
static func _stock_thrust_raw() -> float:
	if _stock_raw < 0.0:
		var lo := stock()
		var h := ShipHulls.get_hull(ShipHulls.STARTER)
		var mass := float(h["mass"])
		var thr := {}
		var cap := 0.0
		var fuel := 0.0
		for key: String in (lo["slots"] as Dictionary).keys():
			var m := ShipModules.get_module(String(lo["slots"][key]))
			mass += float(m["mass"])
			if String(m["kind"]) == "thrusters":
				thr = m["stats"]
			if String(m["kind"]) == "cargo":
				cap += float(m["stats"]["cargo_t"])
			if String(m["kind"]) == "fuel_tank":
				fuel = float(m["stats"]["fuel_t"])
		_stock_raw = _thrust_raw(thr, mass + fuel + cap * 0.5)
	return maxf(_stock_raw, 0.0001)


## How far one jump reaches at this mass, limited by the drive's per-jump fuel and the fuel aboard.
static func jump_range(jd: Dictionary, mass: float, fuel_t: float) -> float:
	if jd.is_empty() or mass <= 0.0:
		return 0.0
	var fuel := minf(float(jd["max_fuel"]), maxf(0.0, fuel_t))
	if fuel <= 0.0:
		return 0.0
	var r := float(jd["opt_mass"]) / mass * pow(1000.0 * fuel / float(jd["linear"]), 1.0 / float(jd["power_k"]))
	return snappedf(r, 0.01)


## Tonnes of fuel a jump of `ly` burns at this mass, or -1 if the drive cannot make it in one jump.
static func jump_fuel_t(jd: Dictionary, mass: float, ly: float) -> float:
	if jd.is_empty() or mass <= 0.0:
		return -1.0
	var f := float(jd["linear"]) * 0.001 * pow(ly * mass / float(jd["opt_mass"]), float(jd["power_k"]))
	if f > float(jd["max_fuel"]) + 0.00001:
		return -1.0
	return f


## The powered weapon on hardpoint i of stats()["weapons"], or {} (empty, unpowered or no such hardpoint).
static func powered_weapon(weapons: Array, i: int) -> Dictionary:
	if i < 0 or i >= weapons.size():
		return {}
	var w: Dictionary = weapons[i]
	return w if bool(w.get("powered", false)) else {}
