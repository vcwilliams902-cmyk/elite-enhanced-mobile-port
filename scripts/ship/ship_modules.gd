class_name ShipModules
extends RefCounted

## Every module a ship can fit, as plain data. A ship (ShipHulls) is a set of numbered slots; a module goes in a slot
## of its kind whose size is at least the module's. Grades run E (cheap, heavy, weak) .. A (best, dear):
##   E: stock part, D: light, C: middle, B: heavy and strong, A: best and dear.
##
## Slot kinds:
##   core       - one each of CORE_KINDS, fixed sizes per hull, never empty
##   optional   - internal slots: cargo racks, shield generators, fuel scoops, extra fuel, hull plating, scanners,
##                probe launchers
##   hardpoint  - weapons, size 1 (small) .. 4 (huge)
##   utility    - size 0 mounts: shield boosters (countermeasures come with combat v2)
##
## A module is {id, name, slot, kind, size, grade, cost, mass, power, min_tech, stats{...}}. "power" is MW drawn;
## a power plant's output is stats.output. Look modules up with get_module(id); the catalog is built once.

const CORE_KINDS := ["power_plant", "thrusters", "jump_drive", "life_support", "power_dist", "sensors", "fuel_tank"]
const CORE_NAMES := {
	"power_plant": "Power Plant",
	"thrusters": "Thrusters",
	"jump_drive": "Jump Drive",
	"life_support": "Life Support",
	"power_dist": "Power Distributor",
	"sensors": "Sensors",
	"fuel_tank": "Fuel Tank",
}
const OPTIONAL_NAMES := {
	"cargo": "Cargo Rack",
	"shield": "Shield Generator",
	"scoop": "Fuel Scoop",
	"fuel": "Auxiliary Fuel Tank",
	"plating": "Hull Plating",
	"scanner": "Survey Scanner",
	"probes": "Probe Launcher",
}
const GRADES := ["E", "D", "C", "B", "A"]

## How each grade bends the numbers. perf: how well it does its job. mass and power: multipliers. cost: price.
const GRADE_PERF := {"E": 0.80, "D": 0.88, "C": 1.0, "B": 1.10, "A": 1.22}
const GRADE_MASS := {"E": 1.0, "D": 0.5, "C": 1.0, "B": 1.6, "A": 1.0}
const GRADE_POWER := {"E": 0.80, "D": 0.90, "C": 1.0, "B": 1.20, "A": 1.35}
const GRADE_COST := {"E": 1.0, "D": 2.2, "C": 4.8, "B": 10.0, "A": 22.0}
const GRADE_TECH := {"E": 1, "D": 3, "C": 5, "B": 8, "A": 11}

const BASE_COST := 120.0       # a size 1 E module, credits
const COST_PER_SIZE := 2.6     # each size up costs this much more
const SIZE_MASS := {1: 1.3, 2: 2.5, 3: 5.0, 4: 10.0, 5: 20.0, 6: 40.0}  # tonnes, a C module of that size

## MW a size 1 C module draws; grows with size^0.9.
const BASE_POWER := {
	"thrusters": 0.55, "jump_drive": 0.30, "life_support": 0.25, "power_dist": 0.30, "sensors": 0.20,
	"shield": 0.60, "scoop": 0.30, "scanner": 0.40, "probes": 0.25,
}

## Jump drive: the ship mass it is built for (size 1 C), fuel it can burn in one jump, and how fuel grows with range.
const JD_OPT_MASS := {1: 40.0, 2: 70.0, 3: 120.0, 4: 260.0, 5: 500.0, 6: 900.0}
const JD_MAX_FUEL := {1: 0.5, 2: 0.6, 3: 1.2, 4: 2.0, 5: 3.3, 6: 5.3}
const JD_LINEAR := {"E": 12.0, "D": 11.0, "C": 9.0, "B": 10.0, "A": 11.0}
const JD_OPT_GRADE := {"E": 0.8, "D": 0.9, "C": 1.0, "B": 1.25, "A": 1.5}

## Weapons. dps per second of fire (or per-hit damage for seekers), range in metres, heat per second firing,
## mount "gimbal" or "seeker", dmg_type "thermal" | "kinetic" | "explosive".
const WEAPONS := {
	"phaser": {"name": "Phaser", "mount": "gimbal", "dmg_type": "thermal", "proj_speed": 0.0, "fire_rate": 0.0, "ammo": 0, "dps": 17.0, "range": 1800.0, "heat": 17.0, "power": 0.50, "mass": 2.0, "cost": 300.0, "tech": 1},
	"pulse_laser": {"name": "Pulse Laser", "mount": "gimbal", "dmg_type": "thermal", "proj_speed": 0.0, "fire_rate": 0.0, "ammo": 0, "dps": 24.0, "range": 2000.0, "heat": 19.0, "power": 0.60, "mass": 2.0, "cost": 900.0, "tech": 6},
	"mil_laser": {"name": "Military Laser", "mount": "gimbal", "dmg_type": "thermal", "proj_speed": 0.0, "fire_rate": 0.0, "ammo": 0, "dps": 34.0, "range": 2400.0, "heat": 24.0, "power": 0.85, "mass": 2.0, "cost": 2600.0, "tech": 11},
	"multicannon": {"name": "Multicannon", "mount": "gimbal", "dmg_type": "kinetic", "proj_speed": 1400.0, "fire_rate": 7.5, "ammo": 240, "dps": 22.0, "range": 2000.0, "heat": 5.5, "power": 0.35, "mass": 2.2, "cost": 550.0, "tech": 3},
	"cannon": {"name": "Autocannon", "mount": "gimbal", "dmg_type": "kinetic", "proj_speed": 980.0, "fire_rate": 1.1, "ammo": 45, "dps": 28.0, "range": 2200.0, "heat": 9.0, "power": 0.45, "mass": 2.8, "cost": 1200.0, "tech": 7},
	"missile_rack": {"name": "Seeker Missiles", "mount": "seeker", "dmg_type": "explosive", "proj_speed": 720.0, "fire_rate": 0.45, "ammo": 10, "dps": 65.0, "range": 2800.0, "heat": 14.0, "power": 0.40, "mass": 2.5, "cost": 1400.0, "tech": 6},
}
const WEAPON_SIZE_DPS := {1: 1.0, 2: 1.55, 3: 2.3, 4: 3.4}

## Shield boosters (utility): extra shield strength, by grade.
const BOOSTER_PCT := {"E": 0.08, "D": 0.12, "C": 0.16, "B": 0.20, "A": 0.25}

static var _catalog: Dictionary = {}
static var _order: Array[String] = []


static func catalog() -> Dictionary:
	if _catalog.is_empty():
		_build()
	return _catalog


static func get_module(id: String) -> Dictionary:
	return catalog().get(id, {})


static func exists(id: String) -> bool:
	return catalog().has(id)


## Every module id, in shop order (slot kind, kind, size, grade).
static func all_ids() -> Array[String]:
	catalog()
	return _order


static func core_id(kind: String, size: int, grade: String) -> String:
	return "%s_%d%s" % [kind, size, grade]


static func optional_id(kind: String, size: int, grade: String) -> String:
	return "%s_%d%s" % [kind, size, grade]


static func weapon_id(family: String, size: int) -> String:
	return "%s_%d" % [family, size]


static func booster_id(grade: String) -> String:
	return "booster_%s" % grade


## "2E Thrusters", "Pulse Laser (S)", "Shield Booster C".
static func display_name(id: String) -> String:
	var m := get_module(id)
	return String(m.get("name", id))


static func _size_cost(size: int) -> float:
	return BASE_COST * pow(COST_PER_SIZE, size - 1)


static func _size_power(base: float, size: int) -> float:
	return base * pow(float(size), 0.9)


static func _tech(grade: String, size: int) -> int:
	return int(GRADE_TECH[grade]) + (size - 1) / 2


static func _add(m: Dictionary) -> void:
	_catalog[String(m["id"])] = m
	_order.append(String(m["id"]))


static func _build() -> void:
	_catalog = {}
	_order = []
	# Core internals, sizes 1..6, every grade
	for kind: String in CORE_KINDS:
		for size in range(1, 7):
			for g: String in GRADES:
				if kind == "fuel_tank" and g != "C":
					continue  # a tank is a tank
				_add(_core(kind, size, g))
	# Optional internals
	for size in range(1, 7):
		_add(_simple_optional("cargo", size, "E", {"cargo_t": int(pow(2.0, size))}, 0.0, 0.0))
		_add(_simple_optional("fuel", size, "C", {"fuel_t": float(pow(2.0, size))}, 0.0, 0.0))
		for g: String in GRADES:
			var gp := float(GRADE_PERF[g])
			_add(_simple_optional("shield", size, g,
				{"shield": roundi(100.0 * pow(size / 2.0, 1.2) * gp / float(GRADE_PERF["E"])), "regen": snappedf(2.0 + size * gp, 0.1)},
				BASE_POWER["shield"], 1.0))
			_add(_simple_optional("scoop", size, g, {"scoop_tps": snappedf(0.012 * pow(size, 1.5) * gp, 0.001)}, BASE_POWER["scoop"], 0.0))
			_add(_simple_optional("plating", size, g, {"hull": roundi(18.0 * size * gp)}, 0.0, 1.4))
	for size in range(1, 4):
		for g: String in ["E", "C", "A"]:
			var gp := float(GRADE_PERF[g])
			_add(_simple_optional("scanner", size, g, {"scan_ls": roundi(500.0 * size * gp)}, BASE_POWER["scanner"], 1.0))
			_add(_simple_optional("probes", size, g, {"probe_cap": 4 * size, "probe_speed": snappedf(gp, 0.01)}, BASE_POWER["probes"], 1.0))
	# Weapons
	for fam: String in WEAPONS.keys():
		var w: Dictionary = WEAPONS[fam]
		for size in range(1, 5):
			var k := float(WEAPON_SIZE_DPS[size])
			var base_ammo := int(w.get("ammo", 0))
			var ammo := roundi(float(base_ammo) * (1.0 + 0.35 * float(size - 1))) if base_ammo > 0 else 0
			_add({
				"id": weapon_id(fam, size),
				"name": "%s %s" % [["", "S", "M", "L", "H"][size], String(w["name"])],
				"slot": "hardpoint", "kind": fam, "size": size, "grade": "",
				"cost": roundi(float(w["cost"]) * pow(2.8, size - 1)),
				"mass": float(w["mass"]) * pow(2.0, size - 1),
				"power": snappedf(float(w["power"]) * k, 0.01),
				"min_tech": int(w["tech"]) + (size - 1),
				"stats": {
					"dps": snappedf(float(w["dps"]) * k, 0.1),
					"range": float(w["range"]),
					"heat": float(w["heat"]) * sqrt(k),
					"mount": String(w["mount"]),
					"dmg_type": String(w.get("dmg_type", "thermal")),
					"proj_speed": float(w.get("proj_speed", 0.0)),
					"fire_rate": float(w.get("fire_rate", 0.0)),
					"ammo": ammo,
				},
			})
	# Utility
	for g: String in GRADES:
		_add({
			"id": booster_id(g), "name": "Shield Booster %s" % g, "slot": "utility", "kind": "booster", "size": 0, "grade": g,
			"cost": roundi(400.0 * float(GRADE_COST[g])), "mass": 3.5 * float(GRADE_MASS[g]),
			"power": snappedf(0.2 * float(GRADE_POWER[g]), 0.01), "min_tech": int(GRADE_TECH[g]),
			"stats": {"shield_pct": float(BOOSTER_PCT[g])},
		})
	_add({
		"id": "chaff_I", "name": "Chaff Launcher", "slot": "utility", "kind": "chaff", "size": 0, "grade": "I",
		"cost": 650, "mass": 1.2, "power": 0.15, "min_tech": 3,
		"stats": {"ammo": 8, "duration_s": 6.0, "cooldown_s": 10.0},
	})
	_add({
		"id": "heatsink_I", "name": "Heat Sink Launcher", "slot": "utility", "kind": "heatsink", "size": 0, "grade": "I",
		"cost": 750, "mass": 1.3, "power": 0.15, "min_tech": 4,
		"stats": {"ammo": 4, "cool_s": 8.0, "cooldown_s": 10.0},
	})
	for g: String in ["E", "C", "A"]:
		var scb_ammo := 3 if g == "E" else (4 if g == "C" else 5)
		var scb_pct := 0.35 if g == "E" else (0.48 if g == "C" else 0.60)
		_add({
			"id": "scb_%s" % g, "name": "Shield Cell Bank %s" % g, "slot": "utility", "kind": "scb", "size": 0, "grade": g,
			"cost": roundi(650.0 * float(GRADE_COST[g])), "mass": 2.4 * float(GRADE_MASS[g]),
			"power": snappedf(0.28 * float(GRADE_POWER[g]), 0.01), "min_tech": int(GRADE_TECH[g]),
			"stats": {"ammo": scb_ammo, "restore_pct": scb_pct, "cooldown_s": 12.0},
		})


static func _core(kind: String, size: int, g: String) -> Dictionary:
	var gp := float(GRADE_PERF[g])
	var stats := {}
	var power := 0.0
	match kind:
		"power_plant":
			stats = {"output": snappedf((1.0 + 2.2 * pow(size, 1.2)) * gp, 0.01), "heat_eff": {"E": 1.0, "D": 0.8, "C": 0.6, "B": 0.5, "A": 0.4}[g]}
		"thrusters":
			# opt_mass: the ship mass these push at full rating; perf scales the thrust itself
			stats = {"opt_mass": snappedf(35.0 * pow(size, 1.6), 0.1), "perf": gp}
		"jump_drive":
			stats = {
				"opt_mass": snappedf(JD_OPT_MASS[size] * float(JD_OPT_GRADE[g]), 0.1),
				"max_fuel": snappedf(JD_MAX_FUEL[size] * (1.0 + maxf(0.0, gp - 1.0)), 0.01),
				"linear": float(JD_LINEAR[g]),
				"power_k": 2.0 if size <= 2 else 2.0 + 0.15 * (size - 2),
			}
		"life_support":
			stats = {"oxygen_s": roundi(300.0 * gp * size)}
		"power_dist":
			stats = {
				"wep_cap": snappedf(10.0 * size * gp, 0.1), "wep_rate": snappedf(1.0 + 0.6 * size * gp, 0.01),
				"eng_cap": snappedf(8.0 * size * gp, 0.1), "eng_rate": snappedf(0.8 + 0.5 * size * gp, 0.01),
				"sys_cap": snappedf(8.0 * size * gp, 0.1), "sys_rate": snappedf(0.8 + 0.5 * size * gp, 0.01),
			}
		"sensors":
			stats = {"range": roundi(4000.0 + 1200.0 * (size - 1) * gp + 2000.0 * (gp - 0.8))}
		"fuel_tank":
			stats = {"fuel_t": float(pow(2.0, size))}
	if BASE_POWER.has(kind):
		power = _size_power(float(BASE_POWER[kind]), size) * float(GRADE_POWER[g])
	var mass := float(SIZE_MASS[size]) * float(GRADE_MASS[g])
	if kind == "fuel_tank":
		mass = 0.0  # the fuel's own weight counts, not the tank's
	return {
		"id": core_id(kind, size, g),
		"name": "%d%s %s" % [size, g, String(CORE_NAMES[kind])],
		"slot": "core", "kind": kind, "size": size, "grade": g,
		"cost": roundi(_size_cost(size) * float(GRADE_COST[g]) * (0.5 if kind == "fuel_tank" else 1.0)),
		"mass": snappedf(mass, 0.01),
		"power": snappedf(power, 0.01),
		"min_tech": _tech(g, size),
		"stats": stats,
	}


static func _simple_optional(kind: String, size: int, g: String, stats: Dictionary, base_power: float, mass_k: float) -> Dictionary:
	var power := _size_power(base_power, size) * float(GRADE_POWER[g]) if base_power > 0.0 else 0.0
	var cost_k: float = {"cargo": 0.6, "fuel": 0.5, "shield": 1.2, "scoop": 1.5, "plating": 0.9, "scanner": 1.4, "probes": 1.6}[kind]
	return {
		"id": optional_id(kind, size, g),
		"name": "%d%s %s" % [size, g, String(OPTIONAL_NAMES[kind])],
		"slot": "optional", "kind": kind, "size": size, "grade": g,
		"cost": roundi(_size_cost(size) * float(GRADE_COST[g]) * float(cost_k)),
		"mass": snappedf(float(SIZE_MASS[size]) * float(GRADE_MASS[g]) * mass_k, 0.01),
		"power": snappedf(power, 0.01),
		"min_tech": _tech(g, size),
		"stats": stats,
	}
