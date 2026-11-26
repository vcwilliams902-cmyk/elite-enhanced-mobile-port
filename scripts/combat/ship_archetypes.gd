class_name ShipArchetypes
extends RefCounted

## Data-driven catalog of NPC and enemy ship models, flight tuning, hit radii, muzzles, and bounties.
## Every model follows the Blender +Y nose -> Godot -Z convention.

const REGISTRY := {
	# --- Pop-Fiction Enemy UFOs ---
	"saucer": {
		"label": "SAUCER",
		"model": "res://assets/models/saucer.glb",
		"faction": "UFO",
		"hp": 90.0,
		"radius_m": 15.0,
		"cruise": 250.0,
		"strafe": 330.0,
		"flee": 420.0,
		"bounty": 120,
		"muzzle_l": Vector3(-2.4, -0.15, -15.5),
		"muzzle_r": Vector3( 2.4, -0.15, -15.5),
	},
	"ufo_triangle": {
		"label": "BLACK TRIANGLE",
		"model": "res://assets/models/ships/ufo_triangle.glb",
		"faction": "UFO",
		"hp": 75.0,
		"radius_m": 15.0,
		"cruise": 300.0,
		"strafe": 390.0,
		"flee": 470.0,
		"bounty": 165,
		"muzzle_l": Vector3(-3.2, 0.0, -9.2),
		"muzzle_r": Vector3( 3.2, 0.0, -9.2),
	},
	"ufo_cigar": {
		"label": "CIGAR GUNSHIP",
		"model": "res://assets/models/ships/ufo_cigar.glb",
		"faction": "UFO",
		"hp": 185.0,
		"radius_m": 22.0,
		"cruise": 195.0,
		"strafe": 250.0,
		"flee": 310.0,
		"bounty": 280,
		"muzzle_l": Vector3(-4.8, 0.0, -14.0),
		"muzzle_r": Vector3( 4.8, 0.0, -14.0),
	},
	"ufo_bell": {
		"label": "BELL SCOUT",
		"model": "res://assets/models/ships/ufo_bell.glb",
		"faction": "UFO",
		"hp": 60.0,
		"radius_m": 11.0,
		"cruise": 290.0,
		"strafe": 370.0,
		"flee": 450.0,
		"bounty": 95,
		"muzzle_l": Vector3(-3.5, -1.0, -8.8),
		"muzzle_r": Vector3( 3.5, -1.0, -8.8),
	},

	# --- Human Alcubierre-Ring Fleet ---
	"terran_cutter": {
		"label": "COALITION CUTTER",
		"model": "res://assets/models/ships/ship_terran_cutter.glb",
		"faction": "TERRAN",
		"hp": 110.0,
		"radius_m": 14.0,
		"cruise": 270.0,
		"strafe": 350.0,
		"flee": 430.0,
		"bounty": 180,
		"muzzle_l": Vector3(-3.1, -0.9, -10.2),
		"muzzle_r": Vector3( 3.1, -0.9, -10.2),
	},
	"freeport_freighter": {
		"label": "RING FREIGHTER",
		"model": "res://assets/models/ships/ship_freeport_freighter.glb",
		"faction": "FREEPORT",
		"hp": 220.0,
		"radius_m": 26.0,
		"cruise": 150.0,
		"strafe": 190.0,
		"flee": 240.0,
		"bounty": 240,
		"muzzle_l": Vector3(-3.2, -2.2, -26.0),
		"muzzle_r": Vector3( 3.2, -2.2, -26.0),
	},
	"erani_courier": {
		"label": "ERANI COURIER",
		"model": "res://assets/models/ships/ship_erani_courier.glb",
		"faction": "ERANI",
		"hp": 95.0,
		"radius_m": 15.0,
		"cruise": 320.0,
		"strafe": 400.0,
		"flee": 500.0,
		"bounty": 210,
		"muzzle_l": Vector3(-2.0, -0.4, -10.6),
		"muzzle_r": Vector3( 2.0, -0.4, -10.6),
	},
}

const UFO_IDS := ["saucer", "ufo_triangle", "ufo_cigar", "ufo_bell"]
const HUMAN_IDS := ["terran_cutter", "freeport_freighter", "erani_courier"]


static func get_def(id: String) -> Dictionary:
	return REGISTRY.get(id, REGISTRY["saucer"])


## Pick an enemy UFO archetype for an arrival encounter based on system security & seed.
static func pick_hostile_for_system(system_name: String, rng: RandomNumberGenerator = null) -> String:
	var info := GalaxyNetwork.system_info(system_name)
	var sec := String(info.get("security", "LOW"))
	var pool: Array[String]
	match sec:
		"ANARCHY":
			pool = ["ufo_cigar", "ufo_triangle", "saucer"]
		"LOW":
			pool = ["saucer", "ufo_triangle", "ufo_bell"]
		"MEDIUM":
			pool = ["saucer", "ufo_bell", "ufo_triangle"]
		_:
			pool = ["ufo_bell", "saucer"]
	if rng != null:
		return pool[rng.randi() % pool.size()]
	return pool[randi() % pool.size()]
