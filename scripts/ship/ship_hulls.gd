class_name ShipHulls
extends RefCounted

## Flyable hulls: their slots and what they come fitted with. A hull is
## {id, name, role, cost, mass, hull, agility, core{kind: size}, optional[sizes], hardpoints[sizes], utility, stock{}}.
## The stock entry is the loadout a new hull leaves the yard with (slot key -> module id; see ShipLoadout for keys).
## creator_id ties a hull to its Starship Creator model where one exists (ShipCreatorCatalog.HULLS ids).
##
## Shipyard buying and selling comes later; for now the pilot flies the starter and outfits it.
## More hulls come from .ship deck-plan files in the ships folders (ShipFile); built-in ids always win.

const STARTER := "wren"

const HULLS := {
	"wren": {
		"name": "Wren-class Runabout", "role": "Starter trader", "creator_id": "", "cost": 4000, "min_tech": 1,
		"mass": 20.0, "hull": 100, "agility": 1.0,
		"core": {"power_plant": 2, "thrusters": 2, "jump_drive": 2, "life_support": 1, "power_dist": 1, "sensors": 1, "fuel_tank": 1},
		"optional": [3, 3, 2, 2, 1, 1],
		"hardpoints": [1, 1],
		"utility": 2,
		"stock": {"opt1": "cargo_3E", "opt2": "cargo_3E", "opt3": "shield_2E", "opt4": "cargo_2E", "opt5": "scanner_1E", "hp1": "phaser_1", "hp2": "phaser_1"},
	},
	"tern": {
		"name": "Tern-class Courier", "role": "Fast courier", "creator_id": "tern", "cost": 38000, "min_tech": 4,
		"mass": 28.0, "hull": 120, "agility": 1.15,
		"core": {"power_plant": 3, "thrusters": 3, "jump_drive": 3, "life_support": 1, "power_dist": 3, "sensors": 2, "fuel_tank": 2},
		"optional": [3, 3, 2, 1],
		"hardpoints": [1, 1, 1],
		"utility": 3,
		"stock": {"opt1": "shield_3E", "opt2": "cargo_3E", "opt3": "cargo_2E", "opt4": "scanner_1E", "hp1": "phaser_1", "hp2": "phaser_1"},
	},
	"puffin": {
		"name": "Puffin-class Tender", "role": "Light freighter", "creator_id": "puffin", "cost": 52000, "min_tech": 4,
		"mass": 60.0, "hull": 150, "agility": 0.75,
		"core": {"power_plant": 3, "thrusters": 3, "jump_drive": 3, "life_support": 2, "power_dist": 2, "sensors": 2, "fuel_tank": 3},
		"optional": [4, 4, 3, 3, 2, 2, 1],
		"hardpoints": [1, 1],
		"utility": 2,
		"stock": {"opt1": "cargo_4E", "opt2": "cargo_4E", "opt3": "shield_3E", "opt4": "cargo_3E", "opt5": "cargo_2E", "opt7": "scanner_1E", "hp1": "phaser_1"},
	},
	"magellan": {
		"name": "Magellan-class Surveyor", "role": "Deep explorer", "creator_id": "caspian_explorer", "cost": 140000, "min_tech": 7,
		"mass": 75.0, "hull": 180, "agility": 0.8,
		"core": {"power_plant": 4, "thrusters": 4, "jump_drive": 5, "life_support": 3, "power_dist": 3, "sensors": 4, "fuel_tank": 4},
		"optional": [5, 4, 4, 3, 3, 2, 1],
		"hardpoints": [2, 1, 1],
		"utility": 4,
		"stock": {"opt1": "fuel_5C", "opt2": "shield_4E", "opt3": "cargo_4E", "opt4": "scoop_3E", "opt5": "probes_3E", "opt6": "scanner_2E", "hp1": "phaser_2"},
	},
	"skua": {
		"name": "Skua-class Q-Ship", "role": "Armed merchant", "creator_id": "skua", "cost": 160000, "min_tech": 8,
		"mass": 110.0, "hull": 260, "agility": 0.85,
		"core": {"power_plant": 4, "thrusters": 4, "jump_drive": 4, "life_support": 3, "power_dist": 4, "sensors": 3, "fuel_tank": 4},
		"optional": [5, 5, 4, 3, 3, 2],
		"hardpoints": [2, 2, 1, 1],
		"utility": 4,
		"stock": {"opt1": "cargo_5E", "opt2": "cargo_5E", "opt3": "shield_4E", "opt4": "cargo_3E", "opt6": "scanner_1E", "hp1": "phaser_2", "hp2": "phaser_2"},
	},
	"harrier": {
		"name": "Harrier-class Gunship", "role": "Bounty hunter", "creator_id": "harrier", "cost": 420000, "min_tech": 10,
		"mass": 150.0, "hull": 420, "agility": 1.0,
		"core": {"power_plant": 5, "thrusters": 5, "jump_drive": 4, "life_support": 4, "power_dist": 5, "sensors": 4, "fuel_tank": 4},
		"optional": [5, 5, 4, 3, 2],
		"hardpoints": [3, 3, 2, 2, 1],
		"utility": 6,
		"stock": {"opt1": "shield_5E", "opt2": "cargo_5E", "opt3": "plating_4E", "opt5": "scanner_1E", "hp1": "phaser_3", "hp2": "phaser_3", "hp3": "phaser_2"},
	},
	"pelican": {
		"name": "Pelican-class Hauler", "role": "Bulk freighter", "creator_id": "corellian_trader", "cost": 900000, "min_tech": 11,
		"mass": 380.0, "hull": 520, "agility": 0.5,
		"core": {"power_plant": 6, "thrusters": 6, "jump_drive": 5, "life_support": 4, "power_dist": 5, "sensors": 4, "fuel_tank": 5},
		"optional": [6, 6, 6, 5, 5, 5, 4, 3, 2],
		"hardpoints": [2, 2, 1, 1],
		"utility": 4,
		"stock": {"opt1": "cargo_6E", "opt2": "cargo_6E", "opt3": "cargo_6E", "opt4": "shield_5E", "opt5": "cargo_5E", "opt9": "scanner_1E", "hp1": "phaser_2"},
	},
}


static func has(hull_id: String) -> bool:
	return HULLS.has(hull_id) or ShipFile.hulls().has(hull_id)


static func get_hull(hull_id: String) -> Dictionary:
	if HULLS.has(hull_id):
		return HULLS[hull_id]
	return ShipFile.hulls().get(hull_id, HULLS[STARTER])


## Built-in hulls first, then the ones loaded from .ship files (see ShipFile), by id.
static func ids() -> Array:
	var out := HULLS.keys()
	var extra := ShipFile.hulls().keys()
	extra.sort()
	out.append_array(extra)
	return out


## Minimum system Tech Level required to purchase this hull at a shipyard.
static func min_tech(hull_id: String) -> int:
	var h := get_hull(hull_id)
	return int(h.get("min_tech", 5))


## True when the hull has a walkable interior (starter ship or .ship deck-plan hull).
static func is_walkable_hull(hull_id: String) -> bool:
	if hull_id == STARTER or hull_id == "":
		return true
	var h := get_hull(hull_id)
	return String(h.get("source", "")) == "file"
