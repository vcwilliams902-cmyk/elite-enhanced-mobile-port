class_name ShipArchetypes
extends RefCounted

## Data-driven catalog of NPC and enemy ship models, flight tuning, hit radii, muzzles, and bounties.
## Every model follows the Blender +Y nose -> Godot -Z convention.

const REGISTRY := {
	# --- Pop-Fiction / Tokusatsu Enemy UFO Armada ---
	"saucer": {
		"label": "SAUCER",
		"model": "res://assets/models/saucer.glb",
		"faction": "UFO",
		"role": "fighter",
		"hp": 90.0,
		"shield": 0.0,
		"radius_m": 15.0,
		"cruise": 250.0,
		"strafe": 330.0,
		"flee": 420.0,
		"bounty": 120,
		"muzzle_l": Vector3(-2.4, -0.15, -15.5),
		"muzzle_r": Vector3( 2.4, -0.15, -15.5),
	},
	"ufo_bell": {
		"label": "BELL SCOUT",
		"model": "res://assets/models/ships/ufo_bell.glb",
		"faction": "UFO",
		"role": "scout",
		"hp": 65.0,
		"shield": 0.0,
		"radius_m": 12.0,
		"cruise": 290.0,
		"strafe": 370.0,
		"flee": 450.0,
		"bounty": 105,
		"muzzle_l": Vector3(-3.6, -0.80, -11.1),
		"muzzle_r": Vector3( 3.6, -0.80, -11.1),
	},
	"ufo_triangle": {
		"label": "AURORA TRIANGLE",
		"model": "res://assets/models/ships/ufo_triangle.glb",
		"faction": "UFO",
		"role": "fighter",
		"hp": 85.0,
		"shield": 40.0,
		"radius_m": 16.0,
		"cruise": 305.0,
		"strafe": 395.0,
		"flee": 475.0,
		"bounty": 170,
		"muzzle_l": Vector3(-3.2, -0.05, -14.8),
		"muzzle_r": Vector3( 3.2, -0.05, -14.8),
	},
	"ufo_manta": {
		"label": "DEVIL-RAY MANTA",
		"model": "res://assets/models/ships/ufo_manta.glb",
		"faction": "UFO",
		"role": "fighter",
		"hp": 95.0,
		"shield": 55.0,
		"radius_m": 16.0,
		"cruise": 315.0,
		"strafe": 405.0,
		"flee": 490.0,
		"bounty": 195,
		"muzzle_l": Vector3(-3.15, -0.05, -13.9),
		"muzzle_r": Vector3( 3.15, -0.05, -13.9),
	},
	"ufo_tripod": {
		"label": "TRIPOD HARVESTER",
		"model": "res://assets/models/ships/ufo_tripod.glb",
		"faction": "UFO",
		"role": "gunship",
		"hp": 145.0,
		"shield": 80.0,
		"radius_m": 18.0,
		"cruise": 235.0,
		"strafe": 310.0,
		"flee": 380.0,
		"bounty": 235,
		"muzzle_l": Vector3(-3.5, -0.60, -13.4),
		"muzzle_r": Vector3( 3.5, -0.60, -13.4),
	},
	"ufo_cigar": {
		"label": "NAUTILUS CIGAR",
		"model": "res://assets/models/ships/ufo_cigar.glb",
		"faction": "UFO",
		"role": "heavy",
		"hp": 195.0,
		"shield": 110.0,
		"radius_m": 22.0,
		"cruise": 195.0,
		"strafe": 255.0,
		"flee": 315.0,
		"bounty": 290,
		"muzzle_l": Vector3(-4.85, 0.0, -17.4),
		"muzzle_r": Vector3( 4.85, 0.0, -17.4),
	},

	# --- Precursor / Ancient Ring-World Automatons ---
	"auto_sentinel": {
		"label": "ORRERY SENTINEL",
		"model": "res://assets/models/ships/auto_sentinel.glb",
		"faction": "ANCIENT",
		"role": "fighter",
		"hp": 110.0,
		"shield": 65.0,
		"radius_m": 14.0,
		"cruise": 285.0,
		"strafe": 365.0,
		"flee": 445.0,
		"bounty": 215,
		"muzzle_l": Vector3(-3.6, 0.0, -12.2),
		"muzzle_r": Vector3( 3.6, 0.0, -12.2),
	},
	"auto_seraph": {
		"label": "OPHANIM SERAPH",
		"model": "res://assets/models/ships/auto_seraph.glb",
		"faction": "ANCIENT",
		"role": "gunship",
		"hp": 135.0,
		"shield": 95.0,
		"radius_m": 16.5,
		"cruise": 320.0,
		"strafe": 410.0,
		"flee": 495.0,
		"bounty": 265,
		"muzzle_l": Vector3(-4.2, 0.0, -10.4),
		"muzzle_r": Vector3( 4.2, 0.0, -10.4),
	},
	"auto_obelisk": {
		"label": "MONOLITH LANCER",
		"model": "res://assets/models/ships/auto_obelisk.glb",
		"faction": "ANCIENT",
		"role": "heavy",
		"hp": 220.0,
		"shield": 140.0,
		"radius_m": 21.0,
		"cruise": 205.0,
		"strafe": 265.0,
		"flee": 330.0,
		"bounty": 340,
		"muzzle_l": Vector3(-3.55, 0.0, -20.2),
		"muzzle_r": Vector3( 3.55, 0.0, -20.2),
	},

	# --- Human Alcubierre-Ring Fleet (Hero v3 Modular Fleet, scaled by ShipCreatorCatalog.class_scale) ---
	"terran_cutter": {
		"label": "COALITION GUNSHIP",
		"model": "res://assets/models/ships/ship_terran_cutter.glb",
		"ship_config": {"hull": "challenger", "core": "standard", "drive": "combat_ring", "livery": "coalition"},
		"faction": "TERRAN",
		"role": "gunship",
		"hp": 110.0,
		"shield": 75.0,
		"radius_m": 22.0,
		"cruise": 270.0,
		"strafe": 350.0,
		"flee": 430.0,
		"bounty": 180,
		"muzzle_l": Vector3(-7.0, -0.6, -19.0),
		"muzzle_r": Vector3( 7.0, -0.6, -19.0),
	},
	"freeport_freighter": {
		"label": "PELICAN HAULER",
		"model": "res://assets/models/ships/ship_freeport_freighter.glb",
		"ship_config": {"hull": "corellian_trader", "core": "cargo_pods", "drive": "triple_heavy", "livery": "syndicate"},
		"faction": "FREEPORT",
		"role": "pirate",
		"hp": 220.0,
		"shield": 90.0,
		"radius_m": 32.0,
		"cruise": 150.0,
		"strafe": 190.0,
		"flee": 240.0,
		"bounty": 240,
		"muzzle_l": Vector3(-6.0, -2.0, -28.0),
		"muzzle_r": Vector3( 6.0, -2.0, -28.0),
	},
	"erani_courier": {
		"label": "APOLLO INTERCEPTOR",
		"model": "res://assets/models/ships/ship_erani_courier.glb",
		"ship_config": {"hull": "apollo", "core": "standard", "drive": "twin_swept", "livery": "pacifica"},
		"faction": "ERANI",
		"role": "scout",
		"hp": 95.0,
		"shield": 55.0,
		"radius_m": 16.0,
		"cruise": 320.0,
		"strafe": 400.0,
		"flee": 500.0,
		"bounty": 210,
		"muzzle_l": Vector3(-4.5, -0.4, -15.0),
		"muzzle_r": Vector3( 4.5, -0.4, -15.0),
	},
	"raptor_kestrel": {
		"label": "KESTREL INTERCEPTOR",
		"model": "res://assets/models/ships/ship_terran_cutter.glb",
		"ship_config": {"hull": "bird_of_prey", "core": "standard", "drive": "combat_ring", "livery": "raptor"},
		"faction": "RAPTOR",
		"role": "scout",
		"hp": 105.0,
		"shield": 60.0,
		"radius_m": 17.0,
		"cruise": 310.0,
		"strafe": 395.0,
		"flee": 480.0,
		"bounty": 225,
		"muzzle_l": Vector3(-13.0, 0.0, -11.0),
		"muzzle_r": Vector3( 13.0, 0.0, -11.0),
	},
	"raptor_falcon": {
		"label": "FALCON CORVETTE",
		"model": "res://assets/models/ships/ship_terran_cutter.glb",
		"ship_config": {"hull": "falcon", "core": "standard", "drive": "combat_ring", "livery": "raptor"},
		"faction": "RAPTOR",
		"role": "pirate",
		"hp": 155.0,
		"shield": 100.0,
		"radius_m": 26.0,
		"cruise": 265.0,
		"strafe": 340.0,
		"flee": 420.0,
		"bounty": 310,
		"muzzle_l": Vector3(-18.0, 0.0, -16.0),
		"muzzle_r": Vector3( 18.0, 0.0, -16.0),
	},
}

const UFO_IDS := ["saucer", "ufo_bell", "ufo_triangle", "ufo_manta", "ufo_tripod", "ufo_cigar"]
const AUTOMATON_IDS := ["auto_sentinel", "auto_seraph", "auto_obelisk"]
const HOSTILE_IDS := [
	"saucer", "ufo_bell", "ufo_triangle", "ufo_manta", "ufo_tripod", "ufo_cigar",
	"auto_sentinel", "auto_seraph", "auto_obelisk",
]
const HUMAN_IDS := ["terran_cutter", "freeport_freighter", "erani_courier", "raptor_kestrel", "raptor_falcon"]


static func get_def(id: String) -> Dictionary:
	return REGISTRY.get(id, REGISTRY["saucer"])


## Pick an enemy UFO or Ancient Automaton archetype for an arrival encounter based on system security & seed.
static func pick_hostile_for_system(system_name: String, rng: RandomNumberGenerator = null) -> String:
	var info := GalaxyNetwork.system_info(system_name)
	var sec := String(info.get("security", "LOW"))
	var pool: Array[String]
	match sec:
		"ANARCHY":
			pool = ["ufo_cigar", "auto_obelisk", "ufo_tripod", "auto_seraph", "ufo_manta", "ufo_triangle"]
		"LOW":
			pool = ["saucer", "ufo_manta", "ufo_tripod", "auto_sentinel", "auto_seraph", "ufo_triangle"]
		"MEDIUM":
			pool = ["saucer", "ufo_bell", "ufo_triangle", "ufo_manta", "auto_sentinel"]
		_:
			pool = ["ufo_bell", "saucer", "auto_sentinel", "ufo_manta"]
	if rng != null:
		return pool[rng.randi() % pool.size()]
	return pool[randi() % pool.size()]
