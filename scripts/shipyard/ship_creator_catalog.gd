class_name ShipCreatorCatalog
extends RefCounted

## Modular "Star Trek: Starship Creator" x Elite ship builder catalog.
## Snaps together curated, aerodynamic BlockKit ship sections:
##   1. Hull / Prow:  wedge (Coalition), bird_of_prey (Raptor), crescent_trader (Syndicate), freighter_prow (Pacifica)
##   2. Mission Core: standard, cargo_pods, drone_bay, refinery
##   3. Drive / Ring: twin_swept, triple_heavy, combat_ring, crescent_arc
##   4. Livery:       coalition (White/Crimson), pacifica (Cobalt/Gold), syndicate (Copper/Ochre), raptor (Emerald/Slate)
##
## Builds directly into upright hero_ship.glb coordinates (+Y nose, -Y drive, -Z dorsal, +Z ventral)
## so any commissioned ship drops straight onto Berth A-1 and flies in SpacePlayground!

const C := 0.25  # 0.25m fallback kit-block resolution
const MODULAR_DIR := "res://assets/models/ships/modular/"

static var _canonical_tex_cache: Dictionary = {}
static var _livery_mat_cache: Dictionary = {}
static var _strobe_meshes: Dictionary = {}
static var _strobe_mats: Dictionary = {}
static var _plume_mat: StandardMaterial3D = null


static func clear_caches() -> void:
	_canonical_tex_cache.clear()
	_livery_mat_cache.clear()
	_strobe_meshes.clear()
	_strobe_mats.clear()
	_plume_mat = null

## Real-world scale multipliers per weight class (base GLB hull ~22-35 m):
##   FIGHTER / SHUTTLE  -> ~35-42 m  (Space Shuttle Orbiter scale)
##   CORVETTE / FRIGATE -> ~65-125 m (Corvette / Defiant scale)
##   DESTROYER          -> ~185 m    (Max mail-slot class with folded TIE-wings)
##   CRUISER            -> ~355 m    (Orbit-moored Voyager / Intrepid-class scale)
##   BATTLESHIP         -> ~640 m    (Orbit-moored Enterprise-D / Galaxy-class scale)
const CLASS_SCALES := {
	"FIGHTER": 1.55,
	"INTERCEPTOR": 1.70,
	"SHUTTLE": 1.85,
	"GUNSHIP": 2.25,
	"CORVETTE": 2.60,
	"FRIGATE": 4.20,
	"DESTROYER": 6.40,
	"CRUISER": 11.50,
	"BATTLESHIP": 18.50,
}

const CLASS_LENGTHS_M := {
	"FIGHTER": 34,
	"INTERCEPTOR": 39,
	"SHUTTLE": 38,
	"GUNSHIP": 54,
	"CORVETTE": 70,
	"FRIGATE": 120,
	"DESTROYER": 190,
	"CRUISER": 355,
	"BATTLESHIP": 642,
}

const HULLS := [
	# ==================== COALITION MULTIPURPOSE (NASA / SPACE — 9 CLASSES) ====================
	{
		"id": "mercury", "glb": "hull_mercury.glb", "family": "coalition", "class": "FIGHTER", "dock": "MAIL-SLOT",
		"name": "MERCURY-CLASS FIGHTER", "role": "Coalition Light Fighter",
		"desc": "Ultra-compact parabolic delta dart with twin wing cannons & high-G agility.",
		"hull": 75, "shield": 80, "cargo": 8, "agility": 1.48, "hardpoints": 2, "drones": 0, "cost": 320,
	},
	{
		"id": "apollo", "glb": "hull_apollo.glb", "family": "coalition", "class": "INTERCEPTOR", "dock": "MAIL-SLOT",
		"name": "APOLLO-CLASS INTERCEPTOR", "role": "Coalition Scout Interceptor",
		"desc": "Needle-nose twin-chine delta scout with dorsal air-scoop strakes.",
		"hull": 90, "shield": 95, "cargo": 12, "agility": 1.38, "hardpoints": 2, "drones": 0, "cost": 540,
	},
	{
		"id": "columbia", "glb": "hull_columbia.glb", "family": "coalition", "class": "SHUTTLE", "dock": "MAIL-SLOT",
		"name": "COLUMBIA-CLASS SHUTTLE", "role": "Coalition Orbital Runabout",
		"desc": "Stout utopian runabout with wide bridge viewport & dorsal sensor arch.",
		"hull": 100, "shield": 105, "cargo": 22, "agility": 1.18, "hardpoints": 2, "drones": 1, "cost": 480,
	},
	{
		"id": "challenger", "glb": "hull_challenger.glb", "family": "coalition", "class": "GUNSHIP", "dock": "MAIL-SLOT",
		"name": "CHALLENGER-CLASS GUNSHIP", "role": "Coalition Heavy Gunship",
		"desc": "Broad armored delta hull with quad forward cheek cannons & dorsal turret dome.",
		"hull": 135, "shield": 125, "cargo": 18, "agility": 1.08, "hardpoints": 4, "drones": 1, "cost": 880,
	},
	{
		"id": "wedge", "glb": "hull_wedge.glb", "family": "coalition", "class": "CORVETTE", "dock": "MAIL-SLOT",
		"name": "GEMINI-CLASS CORVETTE", "role": "Coalition Hero Corvette",
		"desc": "Low-profile parabolic delta fuselage with terraced circular bridge dome & stepped wing cheeks.",
		"hull": 115, "shield": 115, "cargo": 24, "agility": 1.15, "hardpoints": 2, "drones": 1, "cost": 0,
	},
	{
		"id": "caspian_explorer", "glb": "hull_caspian_explorer.glb", "family": "coalition", "class": "FRIGATE", "dock": "MAIL-SLOT",
		"name": "MAGELLAN-CLASS FRIGATE", "role": "Coalition Deep Surveyor",
		"desc": "Stepped concentric-ring circular saucer prow, rear-set panoramic canopy & heavy aft sponsons.",
		"hull": 150, "shield": 165, "cargo": 42, "agility": 1.00, "hardpoints": 3, "drones": 2, "cost": 1280,
	},
	{
		"id": "freighter_prow", "glb": "hull_freighter_prow.glb", "family": "coalition", "class": "DESTROYER", "dock": "MAIL-SLOT",
		"name": "CASSINI-CLASS DESTROYER", "role": "Coalition Heavy Escort",
		"desc": "Stretched low-profile hull with notched twin prows, recessed deflector & elevated bridge.",
		"hull": 185, "shield": 160, "cargo": 56, "agility": 0.82, "hardpoints": 4, "drones": 2, "cost": 1850,
	},
	{
		"id": "voyager", "glb": "hull_voyager.glb", "family": "coalition", "class": "CRUISER", "dock": "ORBIT-MOORED",
		"name": "VOYAGER-CLASS CRUISER", "role": "Coalition Capital Cruiser",
		"desc": "Elongated elliptical Starfleet saucer prow paired with a long armored engineering hull.",
		"hull": 260, "shield": 280, "cargo": 78, "agility": 0.68, "hardpoints": 6, "drones": 3, "cost": 3600,
	},
	{
		"id": "horizon", "glb": "hull_horizon.glb", "family": "coalition", "class": "BATTLESHIP", "dock": "ORBIT-MOORED",
		"name": "HORIZON-CLASS BATTLESHIP", "role": "Coalition Flagship",
		"desc": "Monumental terraced saucer prow, twin dorsal battle-spines, spinal phasers & command citadel.",
		"hull": 380, "shield": 360, "cargo": 110, "agility": 0.54, "hardpoints": 8, "drones": 4, "cost": 6400,
	},

	# ==================== SEA-BIRD CARGO / TRADE (9 CLASSES) ====================
	{
		"id": "tern", "glb": "hull_tern.glb", "family": "seabird", "class": "FIGHTER", "dock": "MAIL-SLOT",
		"name": "TERN-CLASS COURIER", "role": "Sea-Bird Light Courier",
		"desc": "Nimble armored cab with twin side saddle-crates for urgent station-to-station runs.",
		"hull": 80, "shield": 75, "cargo": 20, "agility": 1.32, "hardpoints": 1, "drones": 0, "cost": 290,
	},
	{
		"id": "petrel", "glb": "hull_petrel.glb", "family": "seabird", "class": "INTERCEPTOR", "dock": "MAIL-SLOT",
		"name": "PETREL-CLASS RUNNER", "role": "Sea-Bird Blockade Runner",
		"desc": "Fast stretched cab with 4 streamlined cylindrical ore/fuel pods.",
		"hull": 95, "shield": 90, "cargo": 32, "agility": 1.24, "hardpoints": 2, "drones": 0, "cost": 520,
	},
	{
		"id": "puffin", "glb": "hull_puffin.glb", "family": "seabird", "class": "SHUTTLE", "dock": "MAIL-SLOT",
		"name": "PUFFIN-CLASS TENDER", "role": "Sea-Bird Cargo Shuttle",
		"desc": "Stout orbital cargo tender with 4 heavy-duty clamped container bays.",
		"hull": 115, "shield": 100, "cargo": 42, "agility": 1.04, "hardpoints": 1, "drones": 1, "cost": 620,
	},
	{
		"id": "skua", "glb": "hull_skua.glb", "family": "seabird", "class": "GUNSHIP", "dock": "MAIL-SLOT",
		"name": "SKUA-CLASS Q-SHIP", "role": "Sea-Bird Armed Merchant",
		"desc": "Heavily armored merchant hull hiding a dorsal twin-barrel phaser turret.",
		"hull": 140, "shield": 130, "cargo": 46, "agility": 0.94, "hardpoints": 3, "drones": 1, "cost": 940,
	},
	{
		"id": "corellian_trader", "glb": "hull_corellian_trader.glb", "family": "seabird", "class": "CORVETTE", "dock": "MAIL-SLOT",
		"name": "PELICAN-CLASS HAULER", "role": "Sea-Bird Bulk Freighter",
		"desc": "Armored forward chin-cockpit cab, 6 clamped external cargo container bays & quad aft thrusters.",
		"hull": 155, "shield": 145, "cargo": 64, "agility": 0.86, "hardpoints": 2, "drones": 1, "cost": 1180,
	},
	{
		"id": "gannet", "glb": "hull_gannet.glb", "family": "seabird", "class": "FRIGATE", "dock": "MAIL-SLOT",
		"name": "GANNET-CLASS BARGE", "role": "Sea-Bird Twin-Hull Frigate",
		"desc": "Twin-hull catamaran bulk barge carrying 8 modular external cargo containers.",
		"hull": 190, "shield": 165, "cargo": 92, "agility": 0.74, "hardpoints": 2, "drones": 2, "cost": 1680,
	},
	{
		"id": "cormorant", "glb": "hull_cormorant.glb", "family": "seabird", "class": "DESTROYER", "dock": "MAIL-SLOT",
		"name": "CORMORANT-CLASS TANKER", "role": "Sea-Bird Ore Tanker",
		"desc": "Long-spine industrial ore & deuterium tanker with 10 pressurized cylindrical silos.",
		"hull": 225, "shield": 180, "cargo": 124, "agility": 0.66, "hardpoints": 3, "drones": 2, "cost": 2250,
	},
	{
		"id": "albatross", "glb": "hull_albatross.glb", "family": "seabird", "class": "CRUISER", "dock": "ORBIT-MOORED",
		"name": "ALBATROSS-CLASS CARRIER", "role": "Sea-Bird Container Cruiser",
		"desc": "Massive double-deck bulk container carrier with 20 stacked roll-cage cargo bays.",
		"hull": 310, "shield": 240, "cargo": 180, "agility": 0.56, "hardpoints": 4, "drones": 3, "cost": 3900,
	},
	{
		"id": "shearwater", "glb": "hull_shearwater.glb", "family": "seabird", "class": "BATTLESHIP", "dock": "ORBIT-MOORED",
		"name": "SHEARWATER-CLASS ARK", "role": "Sea-Bird Fleet Carrier",
		"desc": "Super-heavy armed fleet ark & refinery barge carrying 24 stacked cargo bays.",
		"hull": 420, "shield": 310, "cargo": 240, "agility": 0.50, "hardpoints": 6, "drones": 4, "cost": 6800,
	},

	# ==================== BIRDS-OF-PREY COMBAT / WARBIRDS (9 CLASSES) ====================
	{
		"id": "merlin", "glb": "hull_merlin.glb", "family": "raptor", "class": "FIGHTER", "dock": "MAIL-SLOT",
		"name": "MERLIN-CLASS FIGHTER", "role": "Raptor Light Fighter",
		"desc": "Razor-compact predator dart with ring-merged wings & twin wingtip disruptor lances.",
		"hull": 70, "shield": 75, "cargo": 6, "agility": 1.56, "hardpoints": 3, "drones": 0, "cost": 380,
	},
	{
		"id": "bird_of_prey", "glb": "hull_bird_of_prey.glb", "family": "raptor", "class": "INTERCEPTOR", "dock": "MAIL-SLOT",
		"name": "KESTREL-CLASS INTERCEPTOR", "role": "Raptor Strike Interceptor",
		"desc": "Swept predator wings merging seamlessly into the Alcubierre ring hubs with twin wingtip lances.",
		"hull": 95, "shield": 100, "cargo": 14, "agility": 1.40, "hardpoints": 4, "drones": 0, "cost": 650,
	},
	{
		"id": "sparrowhawk", "glb": "hull_sparrowhawk.glb", "family": "raptor", "class": "SHUTTLE", "dock": "MAIL-SLOT",
		"name": "SPARROWHAWK-CLASS DROPSHIP", "role": "Raptor Assault Shuttle",
		"desc": "Armored combat drop-shuttle with dorsal troop/cargo module & wingtip cannons.",
		"hull": 115, "shield": 105, "cargo": 20, "agility": 1.18, "hardpoints": 3, "drones": 1, "cost": 720,
	},
	{
		"id": "harrier", "glb": "hull_harrier.glb", "family": "raptor", "class": "GUNSHIP", "dock": "MAIL-SLOT",
		"name": "HARRIER-CLASS GUNSHIP", "role": "Raptor Assault Gunship",
		"desc": "Twin armored forward assault prongs with quad heavy nose & wingtip cannons.",
		"hull": 130, "shield": 120, "cargo": 14, "agility": 1.20, "hardpoints": 5, "drones": 0, "cost": 1050,
	},
	{
		"id": "falcon", "glb": "hull_falcon.glb", "family": "raptor", "class": "CORVETTE", "dock": "MAIL-SLOT",
		"name": "FALCON-CLASS CORVETTE", "role": "Raptor Raider Corvette",
		"desc": "Wide swept predator hull carrying quad wing-mounted heavy phaser lances.",
		"hull": 150, "shield": 140, "cargo": 20, "agility": 1.12, "hardpoints": 6, "drones": 1, "cost": 1420,
	},
	{
		"id": "osprey", "glb": "hull_osprey.glb", "family": "raptor", "class": "FRIGATE", "dock": "MAIL-SLOT",
		"name": "OSPREY-CLASS FRIGATE", "role": "Raptor Strike Frigate",
		"desc": "Twin forward torpedo prongs + quad wingtip lances for rapid capital raids.",
		"hull": 180, "shield": 165, "cargo": 28, "agility": 0.96, "hardpoints": 7, "drones": 1, "cost": 1950,
	},
	{
		"id": "gyrfalcon", "glb": "hull_gyrfalcon.glb", "family": "raptor", "class": "DESTROYER", "dock": "MAIL-SLOT",
		"name": "GYRFALCON-CLASS DESTROYER", "role": "Raptor Dread-Wing",
		"desc": "Twin-tier dihedral predator wings + twin forward prongs + 6 heavy cannon batteries.",
		"hull": 220, "shield": 195, "cargo": 32, "agility": 0.86, "hardpoints": 8, "drones": 2, "cost": 2750,
	},
	{
		"id": "eagle", "glb": "hull_eagle.glb", "family": "raptor", "class": "CRUISER", "dock": "ORBIT-MOORED",
		"name": "EAGLE-CLASS WARBIRD", "role": "Raptor Capital Cruiser",
		"desc": "Command warbird cruiser with sweeping twin-tier wings & heavy broadside lances.",
		"hull": 295, "shield": 265, "cargo": 46, "agility": 0.72, "hardpoints": 9, "drones": 3, "cost": 4200,
	},
	{
		"id": "condor", "glb": "hull_condor.glb", "family": "raptor", "class": "BATTLESHIP", "dock": "ORBIT-MOORED",
		"name": "CONDOR-CLASS DREADNOUGHT", "role": "Raptor Apex Battleship",
		"desc": "Apex warbird dreadnought with twin-tier wings, assault prongs & massive spinal plasma lance.",
		"hull": 410, "shield": 340, "cargo": 60, "agility": 0.58, "hardpoints": 12, "drones": 4, "cost": 7200,
	},
]

const CORES := [
	{
		"id": "standard",
		"glb": "",
		"name": "MULTI-ROLE CORE",
		"desc": "Clean internal deck stack with minimal mass penalty.",
		"hull": 0, "shield": 0, "cargo": 0, "agility": 0.0, "hardpoints": 0, "drones": 0, "cost": 0,
	},
	{
		"id": "cargo_pods",
		"glb": "core_cargo_pods.glb",
		"name": "EXTERNAL CARGO PODS",
		"desc": "Twin chamfered flank cargo containers (+32t capacity).",
		"hull": 20, "shield": 0, "cargo": 32, "agility": -0.10, "hardpoints": 0, "drones": 0, "cost": 350,
	},
	{
		"id": "drone_bay",
		"glb": "core_drone_bay.glb",
		"name": "AI WINGMAN / DRONE BAY",
		"desc": "Armored dorsal-flank launch bays supporting +2 autonomous drones or wingmen.",
		"hull": 15, "shield": 15, "cargo": 0, "agility": -0.05, "hardpoints": 0, "drones": 2, "cost": 550,
	},
	{
		"id": "refinery",
		"glb": "core_refinery.glb",
		"name": "RING MINING REFINERY",
		"desc": "Ore-hopper spine, mineral silos & plasma scoop for Saturn's Rings mining.",
		"hull": 25, "shield": 10, "cargo": 16, "agility": -0.08, "hardpoints": 1, "drones": 1, "cost": 480,
	},
]

const DRIVES := [
	{
		"id": "twin_swept",
		"glb": "drive_twin_swept.glb",
		"name": "TWIN RETRACTABLE RINGS",
		"desc": "Dual telescoping Alcubierre rings <-> curved TIE-Fighter docking wings.",
		"hull": 0, "shield": 10, "cargo": 0, "agility": 0.05, "hardpoints": 0, "drones": 0, "cost": 0,
		"ring_tilt": 0.0,
	},
	{
		"id": "triple_heavy",
		"glb": "drive_triple_heavy.glb",
		"name": "TRIPLE FREIGHTER RINGS",
		"desc": "Three stacked heavy retractable warp rings & outboard crimson Bussard nacelles.",
		"hull": 20, "shield": 25, "cargo": 8, "agility": -0.08, "hardpoints": 0, "drones": 0, "cost": 420,
		"ring_tilt": 0.0,
	},
	{
		"id": "combat_ring",
		"glb": "drive_combat_ring.glb",
		"name": "QUAD-NACELLE STRIKE RING",
		"desc": "Starfury-style 4-nacelle & 4-laser-pod telescoping Alcubierre X-wing combat ring.",
		"hull": 0, "shield": 25, "cargo": 0, "agility": 0.22, "hardpoints": 2, "drones": 0, "cost": 580,
		"ring_tilt": 0.0,
	},
	{
		"id": "crescent_arc",
		"glb": "drive_crescent_arc.glb",
		"name": "MERCHANT HALF-RING ARC",
		"desc": "Open 180-deg dorsal telescoping Alcubierre arc leaving ventral cargo bay clear.",
		"hull": 10, "shield": 15, "cargo": 10, "agility": 0.10, "hardpoints": 0, "drones": 0, "cost": 380,
		"ring_tilt": 0.0,
	},
]

const LIVERIES := [
	{
		"id": "coalition", "name": "COALITION WHITE / RED",
		"primary": "pr_hs_silver", "accent": "hull_red", "trim": "pr_hs_dark", "glow": "neon_coil", "dome": "neon_red",
		"c_pri": Color(1.0, 1.0, 1.0), "c_acc": Color(0.78, 0.16, 0.15), "c_sec": Color(0.78, 0.82, 0.88),
		"c_coil": Color(0.28, 0.90, 1.0), "c_bussard": Color(0.95, 0.12, 0.08),
	},
	{
		"id": "pacifica", "name": "PACIFICA COBALT / GOLD",
		"primary": "pr_hs_silver", "accent": "pr_hs_cobalt", "trim": "pr_hs_amber", "glow": "neon_coil", "dome": "neon_red",
		"c_pri": Color(0.94, 0.96, 1.0), "c_acc": Color(0.18, 0.42, 0.86), "c_sec": Color(0.92, 0.74, 0.28),
		"c_coil": Color(0.32, 0.92, 1.0), "c_bussard": Color(0.95, 0.14, 0.10),
	},
	{
		"id": "syndicate", "name": "GUILD COPPER / OCHRE",
		"primary": "pr_hs_amber", "accent": "tng_wood", "trim": "pr_hs_dark", "glow": "neon_coil", "dome": "neon_amber",
		"c_pri": Color(0.88, 0.66, 0.44), "c_acc": Color(0.54, 0.22, 0.12), "c_sec": Color(0.74, 0.56, 0.36),
		"c_coil": Color(1.0, 0.72, 0.24), "c_bussard": Color(1.0, 0.44, 0.10),
	},
	{
		"id": "raptor", "name": "RAPTOR EMERALD / SLATE",
		"primary": "pr_hs_dark", "accent": "leaf_green", "trim": "pr_hs_silver", "glow": "neon_green", "dome": "neon_red",
		"c_pri": Color(0.32, 0.48, 0.38), "c_acc": Color(0.18, 0.72, 0.38), "c_sec": Color(0.24, 0.30, 0.34),
		"c_coil": Color(0.24, 1.0, 0.52), "c_bussard": Color(0.95, 0.14, 0.10),
	},
]


const ATTACHMENTS := [
	{
		"id": "cargo_pod",
		"glb": "part_cargo_pod.glb",
		"name": "CARGO POD",
		"desc": "Chamfered Aztec cargo container (+16t each).",
		"hull": 10, "shield": 0, "cargo": 16, "agility": -0.04, "hardpoints": 0, "drones": 0, "cost": 180,
	},
	{
		"id": "drone_bay",
		"glb": "part_drone_bay.glb",
		"name": "DRONE BAY",
		"desc": "Armored AI Wingman / Collector Drone bay (+1 drone).",
		"hull": 8, "shield": 8, "cargo": 0, "agility": -0.02, "hardpoints": 0, "drones": 1, "cost": 280,
	},
	{
		"id": "phaser_lance",
		"glb": "part_phaser_lance.glb",
		"name": "PHASER LANCE",
		"desc": "Twin-barrel Coalition heavy phaser cannon (+1 hardpoint).",
		"hull": 5, "shield": 0, "cargo": 0, "agility": -0.02, "hardpoints": 1, "drones": 0, "cost": 320,
	},
	{
		"id": "sensor_dish",
		"glb": "part_sensor_dish.glb",
		"name": "SENSOR DISH",
		"desc": "Long-range astrometrics & mining scanner (+15 shield).",
		"hull": 4, "shield": 15, "cargo": 0, "agility": 0.0, "hardpoints": 0, "drones": 0, "cost": 210,
	},
	{
		"id": "bussard_pod",
		"glb": "part_bussard_pod.glb",
		"name": "BUSSARD POD",
		"desc": "Auxiliary crimson-dome warp booster (+0.08 agility, +12 shield).",
		"hull": 6, "shield": 12, "cargo": 0, "agility": 0.08, "hardpoints": 0, "drones": 0, "cost": 290,
	},
]


static func default_config() -> Dictionary:
	return {
		"hull": "wedge",
		"core": "standard",
		"drive": "twin_swept",
		"livery": "coalition",
		"hull_scale": [1.0, 1.0, 1.0],
		"attachments": [],
	}


static func find_by_id(list: Array, id: String) -> Dictionary:
	var lookup := "wedge" if id == "aztec_v2" else id
	for item: Dictionary in list:
		if String(item["id"]) == lookup:
			return item
	return list[0]


static func class_scale(hull_id: String) -> float:
	var h := find_by_id(HULLS, hull_id)
	var cls := String(h.get("class", "CORVETTE"))
	return float(CLASS_SCALES.get(cls, 2.60))


static func class_length_m(hull_id: String) -> int:
	var h := find_by_id(HULLS, hull_id)
	var cls := String(h.get("class", "CORVETTE"))
	return int(CLASS_LENGTHS_M.get(cls, 70))


static func compute_stats(cfg: Dictionary) -> Dictionary:
	var h := find_by_id(HULLS, String(cfg.get("hull", "wedge")))
	var c := find_by_id(CORES, String(cfg.get("core", "standard")))
	var d := find_by_id(DRIVES, String(cfg.get("drive", "twin_swept")))
	var hs := _get_hull_scale(cfg)
	var vol_factor := clampf((hs.x * hs.y * hs.z - 1.0) * 0.5, -0.25, 0.65)
	var hull_v := roundi((int(h["hull"]) + int(c["hull"]) + int(d["hull"])) * (1.0 + vol_factor))
	var shld_v := int(h["shield"]) + int(c["shield"]) + int(d["shield"])
	var cargo_v := roundi((int(h["cargo"]) + int(c["cargo"]) + int(d["cargo"])) * (1.0 + maxf(0.0, vol_factor)))
	var agil_v := float(h["agility"]) + float(c["agility"]) + float(d["agility"]) - vol_factor * 0.25
	var hp_v := int(h["hardpoints"]) + int(c["hardpoints"]) + int(d["hardpoints"])
	var dr_v := int(h["drones"]) + int(c["drones"]) + int(d["drones"])
	var cost_v := int(h["cost"]) + int(c["cost"]) + int(d["cost"])

	var atts: Variant = cfg.get("attachments", [])
	if atts is Array:
		for raw_a in (atts as Array):
			if not (raw_a is Dictionary):
				continue
			var a: Dictionary = raw_a
			var adef := find_by_id(ATTACHMENTS, String(a.get("id", "")))
			var mult := 2 if bool(a.get("mirror", false)) else 1
			hull_v += int(adef["hull"]) * mult
			shld_v += int(adef["shield"]) * mult
			cargo_v += int(adef["cargo"]) * mult
			agil_v += float(adef["agility"]) * mult
			hp_v += int(adef["hardpoints"]) * mult
			dr_v += int(adef["drones"]) * mult
			cost_v += int(adef["cost"]) * mult

	var cls := String(h.get("class", "CORVETTE"))
	return {
		"role": String(h["role"]),
		"class": cls,
		"length_m": roundi(float(CLASS_LENGTHS_M.get(cls, 70)) * hs.y),
		"world_scale": float(CLASS_SCALES.get(cls, 2.60)),
		"hull": maxi(50, hull_v),
		"shield": maxi(50, shld_v),
		"cargo": maxi(4, cargo_v),
		"agility": clampf(agil_v, 0.50, 1.75),
		"hardpoints": hp_v,
		"drones": dr_v,
		"cost": cost_v,
		"ring_tilt": float(d.get("ring_tilt", 0.0)),
	}


static func _get_hull_scale(cfg: Dictionary) -> Vector3:
	var raw: Variant = cfg.get("hull_scale", [1.0, 1.0, 1.0])
	if raw is Array and (raw as Array).size() >= 3:
		var a: Array = raw
		return Vector3(
			clampf(float(a[0]), 0.75, 1.35),
			clampf(float(a[1]), 0.75, 1.45),
			clampf(float(a[2]), 0.75, 1.35)
		)
	return Vector3.ONE


## Builds a ready-to-render Node3D assembling modular Blender 5.3 Aztec Hull + Mission Core +
## Retractable Alcubierre Drive GLBs with live Fleet Livery tinting, in hero_ship.glb's upright
## coordinate frame (+Y nose, -Y drive, -Z dorsal). Falls back to BlockKit if GLBs are missing.
static func build_ship_node(cfg: Dictionary, material_overrides: Dictionary = {}) -> Node3D:
	var hull_def := find_by_id(HULLS, String(cfg.get("hull", "wedge")))
	var core_def := find_by_id(CORES, String(cfg.get("core", "standard")))
	var drive_def := find_by_id(DRIVES, String(cfg.get("drive", "twin_swept")))
	var liv := find_by_id(LIVERIES, String(cfg.get("livery", "coalition")))

	var hull_path := MODULAR_DIR + String(hull_def.get("glb", ""))
	var drive_path := MODULAR_DIR + String(drive_def.get("glb", ""))
	if String(hull_def.get("glb", "")) != "" and ResourceLoader.exists(hull_path):
		var root_mod := Node3D.new()
		root_mod.name = "CommissionedShip"
		var hs := _get_hull_scale(cfg)
		var hull_inst := _instantiate_glb(hull_path, "ModularHull")
		if hull_inst != null:
			hull_inst.scale = hs
			root_mod.add_child(hull_inst)
		var core_glb := String(core_def.get("glb", ""))
		if core_glb != "" and ResourceLoader.exists(MODULAR_DIR + core_glb):
			var core_inst := _instantiate_glb(MODULAR_DIR + core_glb, "ModularCore")
			if core_inst != null:
				core_inst.scale = hs
				root_mod.add_child(core_inst)
		if String(drive_def.get("glb", "")) != "" and ResourceLoader.exists(drive_path):
			var drive_inst := _instantiate_glb(drive_path, "ModularDrive")
			if drive_inst != null:
				root_mod.add_child(drive_inst)
		# KSP-style surface-attached modular pods (with optional X-mirror symmetry)
		var atts: Variant = cfg.get("attachments", [])
		if atts is Array and not (atts as Array).is_empty():
			var att_root := Node3D.new()
			att_root.name = "ModularAttachments"
			root_mod.add_child(att_root)
			var idx := 0
			for raw_a in (atts as Array):
				if not (raw_a is Dictionary):
					continue
				var a: Dictionary = raw_a
				var adef := find_by_id(ATTACHMENTS, String(a.get("id", "")))
				var apath := MODULAR_DIR + String(adef.get("glb", ""))
				if not ResourceLoader.exists(apath):
					continue
				var p_arr: Array = a.get("pos", [0.0, 0.0, 0.0])
				var pos := Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2])) if p_arr.size() >= 3 else Vector3.ZERO
				var rot_y := float(a.get("rot_y", 0.0))
				var sc := clampf(float(a.get("scale", 1.0)), 0.5, 1.8)
				var inst := _instantiate_glb(apath, "Att_%d" % idx)
				if inst != null:
					inst.position = pos
					inst.rotation_degrees = Vector3(0.0, rot_y, 0.0)
					inst.scale = Vector3.ONE * sc
					att_root.add_child(inst)
				if bool(a.get("mirror", false)) and absf(pos.x) > 0.35:
					var inst_m := _instantiate_glb(apath, "Att_%d_Mirror" % idx)
					if inst_m != null:
						inst_m.position = Vector3(-pos.x, pos.y, pos.z)
						inst_m.rotation_degrees = Vector3(0.0, -rot_y, 0.0)
						inst_m.scale = Vector3.ONE * sc
						att_root.add_child(inst_m)
				idx += 1
		_apply_livery_recursive(root_mod, liv)
		_add_human_scale_details(root_mod, hs)
		return root_mod

	var root := Node3D.new()
	root.name = "CommissionedShip"

	# 1. Hull + Mission Core grid
	var hull_grid := _new_grid("BlockHull", material_overrides)
	var b := _Builder.new(hull_grid, liv)
	match String(cfg.get("hull", "wedge")):
		"bird_of_prey":
			b.build_bird_of_prey()
		"corellian_trader":
			b.build_corellian_trader()
		"freighter_prow":
			b.build_freighter_prow()
		_:
			b.build_wedge()
	match String(cfg.get("core", "standard")):
		"cargo_pods":
			b.add_cargo_pods()
		"drone_bay":
			b.add_drone_bay()
		"refinery":
			b.add_refinery()
	hull_grid.flush()
	root.add_child(hull_grid)

	# 2. Main Drive bells grid
	var drive_grid := _new_grid("Alcubierre_BlockDrive", material_overrides)
	var bd := _Builder.new(drive_grid, liv)
	bd.build_engines()
	drive_grid.flush()
	root.add_child(drive_grid)

	# 3. Alcubierre Rings / Nacelles grid (tilted forward if swept)
	var ring_grid := _new_grid("Alcubierre_BlockRings", material_overrides)
	var br := _Builder.new(ring_grid, liv)
	match String(cfg.get("drive", "twin_swept")):
		"triple_heavy":
			br.build_triple_rings()
		"combat_ring":
			br.build_combat_ring()
		"crescent_arc":
			br.build_crescent_arc()
		_:
			br.build_twin_swept_rings()
	ring_grid.flush()
	ring_grid.position = Vector3(0.0, 0.5, 0.0)
	ring_grid.rotation_degrees = Vector3(float(drive_def.get("ring_tilt", 0.0)), 0.0, 0.0)
	root.add_child(ring_grid)

	return root


static func _new_grid(n: String, overrides: Dictionary) -> BlockGrid:
	var g := BlockGrid.new()
	g.name = n
	g.cell_m = C
	g.collision_enabled = false
	g.show_markers = false
	g.material_overrides = overrides
	return g


static func _instantiate_glb(path: String, node_name: String) -> Node3D:
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate() as Node3D
	if inst != null:
		inst.name = node_name
	return inst


static func _canonical_ship_tex(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	var p := tex.resource_path
	if p == "":
		return tex
	const SUFFIX_MAP := [
		["_hero_v3_aztec_normal.png", "res://assets/models/ships/hero_v3_aztec_normal.png"],
		["_hero_v3_aztec_rough.png", "res://assets/models/ships/hero_v3_aztec_rough.png"],
		["_hero_v3_aztec.png", "res://assets/models/ships/hero_v3_aztec.png"],
		["_dark_plate_normal.png", "res://assets/models/ships/dark_plate_normal.png"],
		["_dark_plate_rough.png", "res://assets/models/ships/dark_plate_rough.png"],
		["_dark_plate.png", "res://assets/models/ships/dark_plate.png"],
		["_hero_ship_aztec_normal.png", "res://assets/models/ships/hero_ship_aztec_normal.png"],
		["_hero_ship_aztec_rough.png", "res://assets/models/ships/hero_ship_aztec_rough.png"],
		["_hero_ship_aztec.png", "res://assets/models/ships/hero_ship_aztec.png"],
	]
	for pair: Array in SUFFIX_MAP:
		if p.ends_with(String(pair[0])):
			var canon := String(pair[1])
			if p == canon:
				return tex
			if _canonical_tex_cache.has(canon):
				return _canonical_tex_cache[canon] as Texture2D
			if ResourceLoader.exists(canon):
				var loaded := load(canon) as Texture2D
				if loaded != null:
					_canonical_tex_cache[canon] = loaded
					return loaded
			return tex
	return tex


static func _apply_livery_recursive(node: Node, liv: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var liv_id := String(liv.get("id", (liv.get("c_pri", Color.WHITE) as Color).to_html()))
			for si in range(mi.mesh.get_surface_count()):
				var orig := mi.get_active_material(si)
				if not (orig is StandardMaterial3D):
					continue
				var sm := orig as StandardMaterial3D
				var mname := sm.resource_name
				var is_livery := mname in ["HS_Aztec_Primary", "HS_Aztec_Accent", "HS_Aztec_Secondary", "HS_Alcubierre_Cyan", "HS_Bussard_Red"]
				var alb := _canonical_ship_tex(sm.albedo_texture)
				var nrm := _canonical_ship_tex(sm.normal_texture)
				var rgh := _canonical_ship_tex(sm.roughness_texture)
				var remapped := (alb != sm.albedo_texture) or (nrm != sm.normal_texture) or (rgh != sm.roughness_texture)
				if not is_livery and not remapped:
					continue
				var alb_p := alb.resource_path if alb != null else ""
				var nrm_p := nrm.resource_path if nrm != null else ""
				var rgh_p := rgh.resource_path if rgh != null else ""
				var key := "%s|%s|%s|%s|%s" % [liv_id if is_livery else "shared", mname, alb_p, nrm_p, rgh_p]
				if _livery_mat_cache.has(key):
					mi.set_surface_override_material(si, _livery_mat_cache[key] as Material)
					continue
				var dup := sm.duplicate() as StandardMaterial3D
				if remapped:
					dup.albedo_texture = alb
					dup.normal_texture = nrm
					dup.roughness_texture = rgh
				match mname:
					"HS_Aztec_Primary":
						dup.albedo_color = liv.get("c_pri", Color.WHITE)
					"HS_Aztec_Accent":
						dup.albedo_color = liv.get("c_acc", Color(0.78, 0.16, 0.15))
					"HS_Aztec_Secondary":
						dup.albedo_color = liv.get("c_sec", Color(0.78, 0.82, 0.88))
					"HS_Alcubierre_Cyan":
						var cc: Color = liv.get("c_coil", Color(0.28, 0.90, 1.0))
						dup.albedo_color = cc
						dup.emission = cc
					"HS_Bussard_Red":
						var cb: Color = liv.get("c_bussard", Color(0.95, 0.12, 0.08))
						dup.albedo_color = cb
						dup.emission = cb
				_livery_mat_cache[key] = dup
				mi.set_surface_override_material(si, dup)
	for child in node.get_children():
		_apply_livery_recursive(child, liv)


## Adds human-scale spacecraft reference cues to every fabricated ship:
##   - Port Red / Starboard Green aviation nav strobes + Dorsal/Ventral double-flash white beacons
##   - Throttle-reactive additive Epstein thruster plasma plumes behind the main & flanking drive bells
static func _add_human_scale_details(root: Node3D, hs: Vector3) -> void:
	var strobes := Node3D.new()
	strobes.name = "ShipNavStrobes"
	root.add_child(strobes)

	var specs := [
		{"name": "StrobePortRed", "pos": Vector3(-13.15, 0.2, 0.0), "col": Color(1.0, 0.14, 0.12), "r": 0.34},
		{"name": "StrobeStbdGreen", "pos": Vector3(13.15, 0.2, 0.0), "col": Color(0.14, 1.0, 0.36), "r": 0.34},
		{"name": "StrobeBeaconDorsal", "pos": Vector3(0.0, 5.2 * hs.y, -4.15 * hs.z), "col": Color(1.0, 0.96, 0.88), "r": 0.28},
		{"name": "StrobeBeaconVentral", "pos": Vector3(0.0, 15.8 * hs.y, 2.35 * hs.z), "col": Color(1.0, 0.96, 0.88), "r": 0.26},
	]
	for sp: Dictionary in specs:
		var mi := MeshInstance3D.new()
		var sname := String(sp["name"])
		mi.name = sname
		var rad := float(sp["r"])
		var rkey := roundi(rad * 100.0)
		if not _strobe_meshes.has(rkey):
			var sph := SphereMesh.new()
			sph.radius = rad
			sph.height = rad * 2.0
			sph.radial_segments = 10
			sph.rings = 6
			_strobe_meshes[rkey] = sph
		mi.mesh = _strobe_meshes[rkey] as Mesh
		if not _strobe_mats.has(sname):
			var mat := StandardMaterial3D.new()
			var c: Color = sp["col"]
			mat.albedo_color = c
			mat.emission_enabled = true
			mat.emission = c
			mat.emission_energy_multiplier = 3.2
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_strobe_mats[sname] = mat
		mi.material_override = _strobe_mats[sname] as Material
		mi.position = sp["pos"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		strobes.add_child(mi)

	# Throttle-reactive translucent cyan-white Epstein drive plasma plumes (-Y aft axis)
	var plumes := Node3D.new()
	plumes.name = "ShipEnginePlumes"
	root.add_child(plumes)
	if _plume_mat == null:
		_plume_mat = StandardMaterial3D.new()
		_plume_mat.albedo_color = Color(0.45, 0.92, 1.0, 0.42)
		_plume_mat.emission_enabled = true
		_plume_mat.emission = Color(0.38, 0.90, 1.0)
		_plume_mat.emission_energy_multiplier = 2.6
		_plume_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_plume_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_plume_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_plume_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var plume_defs := [
		{"name": "PlumeMain", "pos": Vector3(0.0, -8.35 * hs.y, 0.0), "r": 2.05 * hs.x, "len": 5.5},
		{"name": "PlumePort", "pos": Vector3(-4.1 * hs.x, -7.15 * hs.y, 0.0), "r": 1.05 * hs.x, "len": 3.4},
		{"name": "PlumeStbd", "pos": Vector3(4.1 * hs.x, -7.15 * hs.y, 0.0), "r": 1.05 * hs.x, "len": 3.4},
	]
	for pd: Dictionary in plume_defs:
		var pivot := Node3D.new()
		pivot.name = String(pd["name"])
		pivot.position = pd["pos"]
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = float(pd["r"])
		cm.bottom_radius = 0.05
		cm.height = float(pd["len"])
		cm.radial_segments = 16
		cone.mesh = cm
		cone.material_override = _plume_mat
		cone.position = Vector3(0.0, -float(pd["len"]) * 0.5, 0.0)
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(cone)
		plumes.add_child(pivot)


## Animates blinking aviation nav strobes, sweeping sensor dishes, and throttle-reactive thruster plumes.
static func animate_ship_details(ship_root: Node3D, t_sec: float, throttle: float = 0.25) -> void:
	if ship_root == null:
		return
	var strobes := ship_root.find_child("ShipNavStrobes", true, false) as Node3D
	if strobes != null:
		# Aviation double-flash anti-collision pattern (every 1.6s: flash at 0.00..0.09 and 0.18..0.27)
		var cyc := fmod(t_sec, 1.6)
		var dbl_on := (cyc < 0.09) or (cyc > 0.18 and cyc < 0.27)
		var cyc_b := fmod(t_sec + 0.8, 1.6)
		var dbl_b := (cyc_b < 0.09) or (cyc_b > 0.18 and cyc_b < 0.27)
		var nav_pulse := 0.55 + 0.45 * sin(t_sec * 3.8)
		for ch in strobes.get_children():
			var mi := ch as MeshInstance3D
			if mi == null:
				continue
			match mi.name:
				"StrobeBeaconDorsal":
					mi.visible = dbl_on
				"StrobeBeaconVentral":
					mi.visible = dbl_b
				"StrobePortRed", "StrobeStbdGreen":
					mi.scale = Vector3.ONE * lerpf(0.75, 1.25, nav_pulse)

	var plumes := ship_root.find_child("ShipEnginePlumes", true, false) as Node3D
	if plumes != null:
		var flicker := 0.92 + 0.08 * sin(t_sec * 38.0)
		var sy := clampf(throttle, 0.08, 2.4) * flicker
		var sxz := lerpf(0.72, 1.12, clampf(throttle * 0.6, 0.0, 1.0))
		for ch in plumes.get_children():
			if ch is Node3D:
				(ch as Node3D).scale = Vector3(sxz, sy, sxz)

	# Gently sweep any fabricated astrometrics sensor dishes!
	var att_root := ship_root.find_child("ModularAttachments", true, false) as Node3D
	if att_root != null:
		for ch in att_root.get_children():
			if ch is Node3D and ch.find_child("Part_SensorDish_Mesh", true, false) != null:
				var dish := ch.find_child("Part_SensorDish_Mesh", true, false) as Node3D
				dish.rotation_degrees.z = sin(t_sec * 0.9) * 32.0


# ==================================================================
# Procedural Kit-Block Geometry Builder
# ==================================================================

class _Builder extends RefCounted:
	var g: BlockGrid
	var pri: String
	var acc: String
	var trm: String
	var glw: String
	var dom: String

	func _init(grid: BlockGrid, liv: Dictionary) -> void:
		g = grid
		pri = String(liv["primary"])
		acc = String(liv["accent"])
		trm = String(liv["trim"])
		glw = String(liv["glow"])
		dom = String(liv["dome"])

	func _c(m: float) -> int:
		return roundi(m / C)

	func _put(o: Vector3i, part: String, mat: String, size: Vector3i, props: Dictionary = {}, rot: int = 0, tilt: int = 0) -> void:
		g._bulk_loading = true
		g.place_brick(o, part, mat, rot, tilt, true, size, props)
		g._bulk_loading = false

	func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, mat: String, part: String = "brick_1x1", rot: int = 0, tilt: int = 0) -> void:
		var sx := maxi(1, _c(absf(x1 - x0)))
		var sy := maxi(1, _c(absf(y1 - y0)))
		var sz := maxi(1, _c(absf(z1 - z0)))
		var size := Vector3i(sz, sy, sx) if (rot % 2 == 1) else Vector3i(sx, sy, sz)
		_put(Vector3i(_c(minf(x0, x1)), _c(minf(y0, y1)), _c(minf(z0, z1))), part, mat, size, {}, rot, tilt)

	func cyl(x: float, z: float, y0: float, y1: float, d: float, mat: String) -> void:
		var n := maxi(1, _c(d))
		_put(Vector3i(roundi(x / C - n * 0.5), _c(y0), roundi(z / C - n * 0.5)), "pillar_1x2", mat,
			Vector3i(n, maxi(1, _c(y1 - y0)), n))

	func cone(x: float, z: float, y0: float, y1: float, d0: float, d1: float, mat: String, steps: int = 4) -> void:
		var h := (y1 - y0) / float(steps)
		for i in steps:
			var t := (float(i) + 0.5) / float(steps)
			cyl(x, z, y0 + h * i, y0 + h * (i + 1), lerpf(d0, d1, t), mat)

	func at_xz(x: float, z: float, y0: float, yaw: float, w: float, h: float, d: float, mat: String) -> void:
		var size := Vector3i(maxi(1, _c(w)), maxi(1, _c(h)), maxi(1, _c(d)))
		var span := BlockKit.span_of(size, 0, 0, yaw)
		_put(Vector3i(roundi(x / C - span.x * 0.5), _c(y0), roundi(z / C - span.z * 0.5)), "brick_1x1", mat, size, {"yaw": fposmod(yaw, 360.0)})

	func ring(r0: float, r1: float, y0: float, y1: float, mat: String, quarters: Array = [0, 1, 2, 3]) -> void:
		var R := _c(r1)
		var thick := maxi(1, _c(r1 - r0))
		for q: int in quarters:
			var ox := 0 if q == 0 or q == 1 else -R
			var oz := 0 if q == 0 or q == 3 else -R
			_put(Vector3i(ox, _c(y0), oz), "arc_wall", mat, Vector3i(R, maxi(1, _c(y1 - y0)), R),
				{"thick": thick, "from": 0.0, "to": 90.0}, q, 0)

	func wedge(y0: float, y1: float, rx0: float, rz0: float, rx1: float, rz1: float, mat: String) -> void:
		rx0 = snappedf(rx0, C); rz0 = snappedf(rz0, C); rx1 = snappedf(rx1, C); rz1 = snappedf(rz1, C)
		if rx1 > 0.1 and rz1 > 0.1:
			box(-rx1, rx1, y0, y1, -rz1, rz1, mat)
		if rz0 > rz1 + 0.1 and rx1 > 0.1:
			box(-rx1, rx1, y0, y1, rz1, rz0, mat, "slope_1x1", 0, 0)
			box(-rx1, rx1, y0, y1, -rz0, -rz1, mat, "slope_1x1", 2, 0)
		if rx0 > rx1 + 0.1 and rz1 > 0.1:
			box(rx1, rx0, y0, y1, -rz1, rz1, mat, "slope_1x1", 1, 0)
			box(-rx0, -rx1, y0, y1, -rz1, rz1, mat, "slope_1x1", 3, 0)
		if rx0 > rx1 + 0.1 and rz0 > rz1 + 0.1:
			box(rx1, rx0, y0, y1, rz1, rz0, mat, "corner_1x1", 0, 0)
			box(rx1, rx0, y0, y1, -rz0, -rz1, mat, "corner_1x1", 1, 0)
			box(-rx0, -rx1, y0, y1, -rz0, -rz1, mat, "corner_1x1", 2, 0)
			box(-rx0, -rx1, y0, y1, rz1, rz0, mat, "corner_1x1", 3, 0)

	func aft_taper(y0: float, y1: float, rx0: float, rz0: float, rx1: float, rz1: float, mat: String) -> void:
		rx0 = snappedf(rx0, C); rz0 = snappedf(rz0, C); rx1 = snappedf(rx1, C); rz1 = snappedf(rz1, C)
		if rx0 > 0.1 and rz0 > 0.1:
			box(-rx0, rx0, y0, y1, -rz0, rz0, mat)
		if rz1 > rz0 + 0.1 and rx0 > 0.1:
			box(-rx0, rx0, y0, y1, rz0, rz1, mat, "slope_1x1", 2, 2)
			box(-rx0, rx0, y0, y1, -rz1, -rz0, mat, "slope_1x1", 0, 2)
		if rx1 > rx0 + 0.1 and rz0 > 0.1:
			box(rx0, rx1, y0, y1, -rz0, rz0, mat, "slope_1x1", 1, 2)
			box(-rx1, -rx0, y0, y1, -rz0, rz0, mat, "slope_1x1", 3, 2)
		if rx1 > rx0 + 0.1 and rz1 > rz0 + 0.1:
			box(rx0, rx1, y0, y1, rz0, rz1, mat, "corner_1x1", 3, 2)
			box(rx0, rx1, y0, y1, -rz1, -rz0, mat, "corner_1x1", 0, 2)
			box(-rx1, -rx0, y0, y1, -rz1, -rz0, mat, "corner_1x1", 1, 2)
			box(-rx1, -rx0, y0, y1, rz0, rz1, mat, "corner_1x1", 2, 2)

	func nacelle(nx: float, nz: float, y_aft: float, y_fwd: float, diam: float) -> void:
		var r := diam * 0.5
		var dome_h := diam * 0.72
		var tail_h := diam * 0.80
		cyl(nx, nz, y_aft + tail_h, y_fwd - dome_h, diam, pri)
		var mid_y := lerpf(y_aft + tail_h, y_fwd - dome_h, 0.45)
		cyl(nx, nz, mid_y - 0.35, mid_y + 0.35, diam + 0.2, acc)
		cyl(nx, nz, y_fwd - dome_h - 0.3, y_fwd - dome_h + 0.15, diam + 0.15, trm)
		box(nx - r - 0.2, nx + r + 0.2, y_aft + tail_h + 0.7, y_fwd - dome_h - 0.7, nz - r * 0.35, nz + r * 0.35, glw)
		for i in 4:
			var t0 := float(i) / 4.0
			var t1 := float(i + 1) / 4.0
			var tm := (t0 + t1) * 0.5
			cyl(nx, nz, y_fwd - dome_h + t0 * dome_h, y_fwd - dome_h + t1 * dome_h, diam * sqrt(maxf(0.1, 1.0 - tm * tm * 0.9)), dom)
		cone(nx, nz, y_aft, y_aft + tail_h, diam * 0.45, diam * 0.95, trm, 3)
		cyl(nx, nz, y_aft - 0.3, y_aft, diam * 0.32, glw)

	# -------------------- 1. Coalition Wedge (Elite / Sagan)
	func build_wedge() -> void:
		aft_taper(-5.0, -0.5, 4.4, 2.5, 7.5, 3.8, trm)
		wedge(-0.5, 5.5, 7.5, 3.8, 6.5, 3.5, pri)
		wedge(5.5, 15.0, 6.5, 3.5, 3.2, 2.2, pri)
		wedge(15.0, 20.0, 3.2, 2.2, 1.2, 1.0, pri)
		# Forward canopy + nose needle + crimson dorsal stripe
		box(-1.8, 1.8, 14.5, 18.0, -3.0, -1.7, "pr_glass", "slope_1x1", 2, 0)
		box(-0.5, 0.5, -0.5, 11.5, -3.9, -2.8, acc, "slope_1x1", 2, 0)
		box(-1.4, 1.4, 11.5, 13.2, -3.4, -2.9, glw)
		cyl(0.0, -0.2, 20.0, 24.5, 0.3, trm)
		for sx: float in [-1.0, 1.0]:
			box(minf(sx * 7.2, sx * 7.6), maxf(sx * 7.2, sx * 7.6), -0.5, 5.0, -1.4, 1.4, acc)

	# -------------------- 2. Raptor Swept-Wing (Bird of Prey / Krait)
	func build_bird_of_prey() -> void:
		# Sleek central predator body + forward beak-neck + glowing blue command dome!
		aft_taper(-5.0, -1.0, 4.0, 2.4, 6.2, 3.2, trm)
		wedge(-1.0, 6.5, 6.2, 3.2, 3.4, 2.2, pri)
		# Long forward bird-of-prey neck & aggressive beak prow (y = 6.5 .. 19.5)
		wedge(6.5, 15.0, 2.6, 1.9, 1.9, 1.5, pri)
		wedge(15.0, 19.5, 2.8, 2.0, 1.2, 1.1, acc)
		# Glowing blue/cyan predator cockpit dome tucked on the dorsal beak
		cyl(0.0, -1.6, 14.5, 16.5, 2.2, "pr_glass")
		box(-1.0, 1.0, 18.8, 20.2, -0.8, 0.8, glw)
		# Wide swept-forward/swept-back aggressive crescent wings (x = ±5.5 .. ±16.5!)
		for sx: float in [-1.0, 1.0]:
			var rot_out := 1 if sx > 0.0 else 3
			# Inner swept wing root
			box(minf(4.0 * sx, 10.5 * sx), maxf(4.0 * sx, 10.5 * sx), -2.5, 5.0, -1.6, 1.6, pri)
			box(minf(4.0 * sx, 10.5 * sx), maxf(4.0 * sx, 10.5 * sx), 5.0, 8.5, -1.4, 1.4, pri, "slope_1x1", rot_out, 0)
			# Outer swept wing blade curving slightly forward + bold faction accent stripe
			box(minf(10.5 * sx, 16.5 * sx), maxf(10.5 * sx, 16.5 * sx), 0.5, 7.5, -1.1, 1.1, pri)
			box(minf(10.5 * sx, 16.5 * sx), maxf(10.5 * sx, 16.5 * sx), 7.5, 11.5, -0.9, 0.9, acc, "slope_1x1", rot_out, 0)
			box(minf(6.0 * sx, 14.5 * sx), maxf(6.0 * sx, 14.5 * sx), 1.5, 3.5, -1.8, -1.2, acc)
			# Twin wingtip heavy phaser cannon lances jutting forward!
			cyl(16.6 * sx, 0.0, 2.0, 14.8, 0.75, trm)
			cyl(16.6 * sx, 0.0, 14.8, 16.2, 0.45, dom)

	# -------------------- 3. Corellian Saucer-Trader (YT-1300 / YT-2400 inspired!)
	func build_corellian_trader() -> void:
		# Wide, low-profile circular saucer hull in the XY flight plane (x = -11..+11, y = -3..+15)
		# Built from concentric stepped octagonal/disc slabs + beveled outer rim!
		var yc := 5.5
		var segs := 16
		var r_disc := 10.5
		for i in segs:
			var ang := (float(i) + 0.5) * TAU / float(segs)
			var cx := sin(ang) * (r_disc * 0.62)
			var cy := yc + cos(ang) * (r_disc * 0.62)
			box(cx - 3.6, cx + 3.6, cy - 3.6, cy + 3.6, -2.4, 2.4, pri)
		# Central circular core & raised dorsal/ventral turret dome
		box(-7.5, 7.5, yc - 7.5, yc + 7.5, -2.8, 2.8, pri)
		box(-4.2, 4.2, yc - 4.2, yc + 4.2, -3.5, 3.5, trm)
		box(-2.4, 2.4, yc - 2.4, yc + 2.4, -3.9, -3.3, acc)
		# Side docking airlock rings (port & starboard YT-style cylindrical airlock collars!)
		box(-12.2, -9.8, yc - 2.2, yc + 2.2, -2.2, 2.2, trm)
		box(-12.6, -12.0, yc - 1.4, yc + 1.4, -1.4, 1.4, acc)
		box(9.8, 12.2, yc - 2.2, yc + 2.2, -2.2, 2.2, trm)
		# Twin iconic Corellian forward cargo mandibles framing the central freight-clamp notch (y = 12..22)
		for sx: float in [-1.0, 1.0]:
			var rot_out := 1 if sx > 0.0 else 3
			box(minf(1.8 * sx, 5.2 * sx), maxf(1.8 * sx, 5.2 * sx), 12.0, 21.5, -2.0, 2.0, pri)
			box(minf(5.2 * sx, 8.2 * sx), maxf(5.2 * sx, 8.2 * sx), 12.0, 20.5, -1.8, 1.8, pri, "slope_1x1", rot_out, 0)
			# Faction crimson/accent stripes & forward floodlight tips on each mandible
			box(minf(2.2 * sx, 4.8 * sx), maxf(2.2 * sx, 4.8 * sx), 13.5, 19.5, -2.3, -1.8, acc)
			box(minf(2.0 * sx, 3.6 * sx), maxf(2.0 * sx, 3.6 * sx), 21.2, 22.0, -0.8, 0.8, glw)
		# Iconic OFFSET STARBOARD COCKPIT TUBE (YT-1300 signature asymmetric silhouette!)
		box(6.2, 11.4, 6.5, 10.5, -1.8, 1.8, trm)             # connecting radial corridor
		cyl(11.6, 0.0, 8.5, 16.5, 3.0, pri)                  # cylindrical starboard cockpit pod
		cyl(11.6, 0.0, 15.8, 17.8, 2.6, "pr_glass")          # forward conical glass cockpit nose
		cyl(11.6, 0.0, 12.0, 13.0, 3.2, acc)                 # cockpit band accent
		# Round dorsal sensor dish mounted port-forward!
		cyl(-5.8, -3.8, 11.0, 12.2, 3.0, trm)
		cyl(-5.8, -4.1, 11.2, 12.0, 2.0, glw)
		# Wide glowing rear Corellian sublight engine slit across the aft rim (y = -5.5..-3.5)
		box(-6.8, 6.8, -5.2, -3.2, -1.8, 1.8, trm)
		box(-6.2, 6.2, -5.8, -5.0, -1.0, 1.0, glw)

	# -------------------- 4. Pacifica Limo-Wedge (Notched Freighter)
	func build_freighter_prow() -> void:
		aft_taper(-5.5, -1.0, 5.5, 3.0, 8.8, 4.4, trm)
		wedge(-1.0, 14.5, 8.8, 4.4, 6.2, 3.2, pri)
		# Twin aerodynamic notched prow mandibles (y = 14.5 .. 21.5)
		for sx: float in [-1.0, 1.0]:
			var rot_out := 1 if sx > 0.0 else 3
			box(minf(2.2 * sx, 4.2 * sx), maxf(2.2 * sx, 4.2 * sx), 14.5, 20.5, -2.0, 2.0, pri)
			box(minf(4.2 * sx, 6.2 * sx), maxf(4.2 * sx, 6.2 * sx), 14.5, 20.5, -2.0, 2.0, pri, "slope_1x1", rot_out, 0)
			box(minf(2.4 * sx, 4.2 * sx), maxf(2.4 * sx, 4.2 * sx), 15.0, 19.5, -2.4, -1.8, acc)
		# Glowing cyan deflector tucked into the forward notch + sloped bridge canopy
		box(-2.2, 2.2, 14.0, 16.5, -2.5, 2.5, trm)
		box(-1.8, 1.8, 16.2, 17.0, -1.6, 1.6, glw)
		box(-2.8, 2.8, 8.5, 13.5, -5.2, -3.2, "pr_glass", "slope_1x1", 2, 0)
		box(-0.7, 0.7, -1.0, 8.5, -4.6, -3.6, acc, "slope_1x1", 2, 0)

	# -------------------- Mission Core Add-ons
	func add_cargo_pods() -> void:
		for sx: float in [-1.0, 1.0]:
			var rot_out := 1 if sx > 0.0 else 3
			var x0 := minf(6.8 * sx, 10.2 * sx)
			var x1 := maxf(6.8 * sx, 10.2 * sx)
			box(minf(4.5 * sx, 6.8 * sx), maxf(4.5 * sx, 6.8 * sx), 0.5, 2.0, -1.4, 1.4, trm)
			box(minf(4.5 * sx, 6.8 * sx), maxf(4.5 * sx, 6.8 * sx), 6.5, 8.0, -1.4, 1.4, trm)
			box(x0, x1, 0.5, 8.5, -2.6, 2.6, "pr_hs_amber")
			box(x0, x1, 8.5, 10.5, -2.4, 2.4, trm, "slope_1x1", rot_out, 0)
			box(x0, x1, -1.5, 0.5, -2.4, 2.4, trm, "slope_1x1", rot_out, 2)
			box(x0 - 0.2, x1 + 0.2, 3.8, 5.2, -2.8, 2.8, acc)

	func add_drone_bay() -> void:
		for sx: float in [-1.0, 1.0]:
			var x0 := minf(5.5 * sx, 8.8 * sx)
			var x1 := maxf(5.5 * sx, 8.8 * sx)
			box(x0, x1, 1.0, 7.5, -2.2, 2.2, trm)
			box(x0, x1, 2.0, 6.5, -2.5, -2.0, acc)
			# Glowing cyan drone launch bay doors facing forward
			box(x0 + 0.4, x1 - 0.4, 7.2, 8.0, -1.4, 1.4, glw)

	func add_refinery() -> void:
		# Dorsal industrial amber ore-hopper + glowing plasma collector core
		box(-3.2, 3.2, 1.5, 8.5, 2.8, 5.6, trm)
		box(-2.4, 2.4, 2.5, 7.5, 5.4, 6.2, "pr_hs_amber")
		cyl(0.0, 4.5, 8.5, 10.2, 2.2, glw)

	# -------------------- Main Engines
	func build_engines() -> void:
		cone(0.0, 0.0, -7.8, -5.0, 5.2, 3.8, trm, 5)
		cyl(0.0, 0.0, -8.5, -7.8, 4.4, "neon_drive")
		for sx: float in [-4.4, 4.4]:
			cone(sx, 0.0, -6.8, -3.5, 2.7, 3.1, trm, 4)
			cyl(sx, 0.0, -3.5, -3.2, 2.3, acc)
			cyl(sx, 0.0, -7.6, -6.8, 2.1, "neon_drive")

	# -------------------- 4 Alcubierre Ring / Drive Assemblies
	func build_twin_swept_rings() -> void:
		for yc: float in [-2.6, 1.8]:
			ring(11.4, 13.2, yc - 0.45, yc + 0.45, trm)
			ring(11.7, 12.9, yc + 0.45, yc + 0.72, pri)
			ring(11.0, 11.4, yc - 0.25, yc + 0.25, glw)
		for theta: float in [PI * 0.5, -PI * 0.5, PI]:
			var sx := sin(theta); var sz := cos(theta)
			var yaw := rad_to_deg(atan2(sx, sz))
			for yc: float in [-2.6, 1.8]:
				at_xz(sx * 8.5, sz * 8.5, yc - 0.3, yaw, 1.0, 0.6, 6.0, pri)
				at_xz(sx * 8.5, sz * 8.5, yc + 0.3, yaw, 0.5, 0.2, 5.6, acc)
			nacelle(sx * 12.4, sz * 12.4, -4.4, 3.8, 1.7)

	func build_triple_rings() -> void:
		for yc: float in [-4.0, -1.2, 1.6]:
			ring(12.2, 14.0, yc - 0.45, yc + 0.45, trm)
			ring(12.5, 13.7, yc + 0.45, yc + 0.72, pri)
			ring(11.7, 12.2, yc - 0.28, yc + 0.28, glw)
			box(-12.2, 12.2, yc - 0.35, yc + 0.35, -0.7, 0.7, pri)
			box(-0.7, 0.7, yc - 0.35, yc + 0.35, -12.2, 12.2, pri)
		nacelle(-13.4, 0.0, -6.2, 4.2, 2.6)
		nacelle(13.4, 0.0, -6.2, 4.2, 2.6)

	func build_combat_ring() -> void:
		# Single thick high-output warp ring + oversized twin strike nacelles
		ring(11.5, 13.6, -1.4, 0.6, trm)
		ring(11.8, 13.3, 0.6, 1.1, pri)
		ring(11.0, 11.5, -1.0, 0.2, glw)
		box(-11.8, 11.8, -0.8, 0.2, -0.9, 0.9, pri)
		box(-11.4, 11.4, 0.2, 0.5, -0.5, 0.5, acc)
		nacelle(-12.8, 0.0, -5.8, 5.5, 2.8)
		nacelle(12.8, 0.0, -5.8, 5.5, 2.8)

	func build_crescent_arc() -> void:
		# Open 180-deg dorsal Alcubierre half-ring arc (quarters 1 & 2 = -Z dorsal side!)
		ring(11.4, 13.4, -1.8, 0.4, trm, [1, 2])
		ring(11.7, 13.1, 0.4, 0.9, pri, [1, 2])
		ring(10.9, 11.4, -1.3, -0.1, glw, [1, 2])
		box(-11.8, 11.8, -1.2, -0.2, -0.8, 0.8, pri)
		box(-0.8, 0.8, -1.2, -0.2, -11.8, -3.5, pri)
		nacelle(-12.4, -0.5, -4.8, 3.8, 2.2)
		nacelle(12.4, -0.5, -4.8, 3.8, 2.2)
