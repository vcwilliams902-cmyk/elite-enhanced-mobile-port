class_name BlockKit
extends RefCounted

## Sub-meter (0.5 m) LEGO-bit block catalog, materials, and procedural mesh generator.
## Designed for both crisp Star Trek TNG walkable interiors (0.5 m consoles, 0.25 m plates,
## 3.5-4.0 m decks) and chunky Avorion / Space Engineers style ship & station exteriors.

const CELL_M := 0.5

## Space Engineers-style grid scale tiers: every BlockGrid uses the exact same shapes
## scaled by its `cell_m` (0.5 m TNG interior, 2.5 m ship hull, 25 m O'Neill megastructure).
const SCALE_TIERS := {
	"interior": {"label": "INTERIOR (0.5m)", "cell_m": 0.5},
	"ship": {"label": "SHIP (2.5m)", "cell_m": 2.5},
	"station": {"label": "STATION (25m)", "cell_m": 25.0},
	"micro": {"label": "MICRO (0.1m)", "cell_m": 0.1},
}
## Micro is last so the F-key showcases keep their tier numbers (0 interior, 1 ship, 2 station).
const SCALE_ORDER := ["interior", "ship", "station", "micro"]

## Material swatches: visual look (PS2/Nagai shader) + mining resource mapping for Phase 3.
const MATERIALS := {
	"hull_white": {
		"label": "STARFLEET HULL",
		"color": Color(0.86, 0.88, 0.91),
		"seam": Color(0.62, 0.66, 0.72),
		"rivet": Color(0.52, 0.56, 0.62),
		"pattern": "panel",
		"resource": "alloy",
		"cost_per_cell": 1,
	},
	"hull_red": {
		"label": "CRIMSON ARMOR",
		"color": Color(0.76, 0.22, 0.20),
		"seam": Color(0.48, 0.12, 0.11),
		"rivet": Color(0.38, 0.10, 0.10),
		"pattern": "panel",
		"resource": "alloy",
		"cost_per_cell": 1,
	},
	"hull_slate": {
		"label": "DARK FRAME",
		"color": Color(0.32, 0.36, 0.42),
		"seam": Color(0.18, 0.21, 0.26),
		"rivet": Color(0.46, 0.50, 0.56),
		"pattern": "panel",
		"resource": "alloy",
		"cost_per_cell": 1,
	},
	"tng_beige": {
		"label": "TNG BULKHEAD",
		"color": Color(0.84, 0.78, 0.68),
		"seam": Color(0.64, 0.58, 0.48),
		"rivet": Color(0.72, 0.66, 0.56),
		"pattern": "grid",
		"resource": "alloy",
		"cost_per_cell": 1,
	},
	"tng_carpet": {
		"label": "TNG DECK CARPET",
		"color": Color(0.52, 0.44, 0.40),
		"seam": Color(0.44, 0.37, 0.33),
		"rivet": Color(0.56, 0.48, 0.44),
		"pattern": "solid",
		"resource": "alloy",
		"cost_per_cell": 1,
	},
	"tng_wood": {
		"label": "BRIDGE RAIL",
		"color": Color(0.46, 0.26, 0.16),
		"seam": Color(0.32, 0.16, 0.09),
		"rivet": Color(0.55, 0.33, 0.20),
		"pattern": "solid",
		"resource": "alloy",
		"cost_per_cell": 1,
	},
	"glass_cyan": {
		"label": "VIEWPORT GLASS",
		"color": Color(0.32, 0.68, 0.88),
		"seam": Color(0.18, 0.42, 0.58),
		"rivet": Color(0.62, 0.88, 1.0),
		"pattern": "grid",
		"emission": Color(0.18, 0.48, 0.68),
		"emission_energy": 0.45,
		"glass": 0.65,
		"resource": "silicate",
		"cost_per_cell": 1,
	},
	"lcars_amber": {
		"label": "AVIONICS PANEL",
		"color": Color(0.14, 0.15, 0.20),
		"seam": Color(0.98, 0.64, 0.24),
		"rivet": Color(0.55, 0.68, 1.0),
		"pattern": "lcars",
		"emission": Color(1.0, 0.66, 0.28),
		"emission_energy": 0.9,
		"resource": "silicate",
		"cost_per_cell": 2,
	},
	"glow_blue": {
		"label": "WARP / THRUST",
		"color": Color(0.28, 0.78, 1.0),
		"seam": Color(0.15, 0.52, 0.82),
		"rivet": Color(0.80, 0.96, 1.0),
		"pattern": "grid",
		"emission": Color(0.30, 0.82, 1.0),
		"emission_energy": 1.6,
		"resource": "crystal",
		"cost_per_cell": 2,
	},
	"glow_light": {
		"label": "LIGHT PANEL",
		"color": Color(1.0, 0.95, 0.84),
		"seam": Color(0.92, 0.84, 0.70),
		"rivet": Color(1.0, 1.0, 0.95),
		"pattern": "grid",
		"emission": Color(1.0, 0.92, 0.76),
		"emission_energy": 2.2,
		"resource": "silicate",
		"cost_per_cell": 1,
	},
	"leaf_green": {
		"label": "PLANTER LEAF",
		"color": Color(0.22, 0.56, 0.30),
		"seam": Color(0.14, 0.40, 0.20),
		"rivet": Color(0.36, 0.70, 0.36),
		"pattern": "solid",
		"resource": "silicate",
		"cost_per_cell": 1,
	},
	"hazard": {
		"label": "DOCK HAZARD",
		"color": Color(0.92, 0.72, 0.16),
		"seam": Color(0.14, 0.15, 0.18),
		"rivet": Color(0.14, 0.15, 0.18),
		"pattern": "hazard",
		"resource": "alloy",
		"cost_per_cell": 1,
	},
}

const MATERIAL_ORDER := [
	"hull_white", "hull_red", "hull_slate", "tng_beige", "tng_carpet",
	"tng_wood", "glass_cyan", "lcars_amber", "glow_blue", "hazard", "leaf_green", "glow_light",
]

## Starter LEGO-bit catalog: size is in 0.5 m grid cells (X, Y, Z).
const PARTS := {
	"brick_1x1": {
		"label": "BRICK 1x1", "category": "HULL", "shape": "cube",
		"size": Vector3i(1, 1, 1), "mat": "hull_white", "mass": 1.0,
	},
	"brick_2x1": {
		"label": "BRICK 2x1", "category": "HULL", "shape": "cube",
		"size": Vector3i(2, 1, 1), "mat": "hull_white", "mass": 2.0,
	},
	"plate_2x2": {
		"label": "PLATE 2x2", "category": "HULL", "shape": "plate",
		"size": Vector3i(2, 1, 2), "mat": "tng_carpet", "mass": 1.5,
	},
	"beam_4x1": {
		"label": "BEAM 4x1", "category": "HULL", "shape": "cube",
		"size": Vector3i(4, 1, 1), "mat": "hull_slate", "mass": 3.5,
	},
	"slope_1x1": {
		"label": "SLOPE 1x1", "category": "HULL", "shape": "slope",
		"size": Vector3i(1, 1, 1), "mat": "hull_red", "mass": 0.6,
	},
	"slope_2x1": {
		"label": "SLOPE 2x1", "category": "HULL", "shape": "slope",
		"size": Vector3i(2, 1, 1), "mat": "hull_red", "mass": 1.2,
	},
	"stairs_1x1": {
		"label": "STAIRS", "category": "INTERIOR", "shape": "stairs",
		"size": Vector3i(1, 1, 2), "mat": "pr_walnut", "mass": 0.9,
	},
	"corner_1x1": {
		"label": "CORNER 1x1", "category": "HULL", "shape": "corner",
		"size": Vector3i(1, 1, 1), "mat": "hull_white", "mass": 0.4,
	},
	"inv_corner_1x1": {
		"label": "INNER CORNER", "category": "HULL", "shape": "inv_corner",
		"size": Vector3i(1, 1, 1), "mat": "hull_white", "mass": 0.8,
	},
	"truss_2x1": {
		"label": "TRUSS 2x1", "category": "HULL", "shape": "truss",
		"size": Vector3i(2, 1, 1), "mat": "hull_slate", "mass": 0.8,
	},
	"pillar_1x2": {
		"label": "PILLAR 1x2", "category": "INTERIOR", "shape": "cylinder",
		"size": Vector3i(1, 2, 1), "mat": "glow_blue", "mass": 1.2,
	},
	"wall_2x4": {
		"label": "TNG WALL 2x4", "category": "INTERIOR", "shape": "cube",
		"size": Vector3i(2, 4, 1), "mat": "tng_beige", "mass": 4.0,
	},
	"lcars_console": {
		"label": "AVIONICS CONSOLE", "category": "INTERIOR", "shape": "slope",
		"size": Vector3i(2, 2, 1), "mat": "lcars_amber", "mass": 1.5, "role": "console",
	},
	"window_2x2": {
		"label": "VIEWPORT 2x2", "category": "INTERIOR", "shape": "cube",
		"size": Vector3i(2, 2, 1), "mat": "glass_cyan", "mass": 2.0, "role": "window",
	},
	"thruster": {
		"label": "THRUSTER", "category": "TECH", "shape": "cylinder",
		"size": Vector3i(2, 2, 2), "mat": "glow_blue", "mass": 3.0,
		"role": "thruster", "thrust": 40.0,
	},
	"turret_mount": {
		"label": "PHASER TURRET", "category": "TECH", "shape": "slope",
		"size": Vector3i(2, 1, 2), "mat": "hull_slate", "mass": 2.5,
		"role": "turret", "stretch": false,
	},
	"docking_pad": {
		"label": "DOCK PAD 6x6", "category": "TECH", "shape": "plate",
		"size": Vector3i(6, 1, 6), "mat": "hazard", "mass": 10.0,
		"role": "dock_pad",
	},
	# --- Blocks that do things (Brickadia-style function bricks). "props" are the per-brick settings and their defaults;
	# the builder edits them with P. Game code finds them through BlockGrid.function_points().
	# Plan-view diagonal wall: a straight wall from one corner of its box to the opposite corner, one cell thick along
	# each axis. Turn it (R) for the other diagonal; stretch it square for 45 degrees. For octagons and chamfers.
	"wall_diag": {
		"label": "DIAGONAL WALL", "category": "HULL", "shape": "diag",
		"size": Vector3i(4, 4, 4), "mat": "tng_beige", "mass": 3.0,
	},
	# Bevelled panel: a box with chamfered edges (softer than a brick; the ship-interior look).
	"panel": {
		"label": "BEVELLED PANEL", "category": "HULL", "shape": "bevel",
		"size": Vector3i(2, 2, 1), "mat": "pr_cream_lt", "mass": 1.0,
	},
	# Quarter-circle wall in plan: centre at the box's (-X, -Z) corner, outer radius the box, "thick" cells deep,
	# covering "from".."to" degrees of the quarter (0 = along +X from the centre, 90 = along +Z). Four make a ring
	# (turn them with R); a big "thick" gives a quarter disc; a narrower angle leaves an opening. Occupies only the
	# cells it covers.
	"arc_wall": {
		"label": "CURVED WALL", "category": "HULL", "shape": "arc",
		"size": Vector3i(8, 4, 8), "mat": "pr_cream_lt", "mass": 3.0, "props": {"thick": 1, "from": 0.0, "to": 90.0},
	},
	# Print panel (Brickadia "prints"): its front (+Z) face shows one named cell of the promenade's authored texture
	# sheets: "screen" (signs, departure boards, glow strips) or "detail" (lockers, vents, posters). Stretch it to the
	# cell's shape; P picks the sheet and cell.
	"print_panel": {
		"label": "PRINT PANEL", "category": "DECOR", "shape": "cube",
		"size": Vector3i(8, 1, 1), "mat": "pr_black", "mass": 0.3,
		"print": true, "props": {"sheet": "screen", "cell": "sign_lounge"},
	},
	"light_panel": {
		"label": "LIGHT PANEL", "category": "FUNCTION", "shape": "plate",
		"size": Vector3i(2, 1, 2), "mat": "glow_light", "mass": 0.5,
		"role": "light", "props": {"color": "warm", "energy": "normal"},
	},
	"sign_panel": {
		"label": "SIGN", "category": "FUNCTION", "shape": "cube",
		"size": Vector3i(4, 2, 1), "mat": "hull_slate", "mass": 0.5,
		"role": "sign", "props": {"text": "SIGN", "color": "amber"},
	},
	"seat": {
		"label": "SEAT", "category": "FUNCTION", "shape": "cube",
		"size": Vector3i(2, 1, 2), "mat": "tng_carpet", "mass": 0.5,
		"role": "seat", "props": {},
	},
	"terminal": {
		"label": "TERMINAL", "category": "FUNCTION", "shape": "slope",
		"size": Vector3i(2, 2, 1), "mat": "lcars_amber", "mass": 1.0,
		"role": "terminal", "props": {"service": "trade"},
	},
	"door": {
		"label": "SLIDING DOOR", "category": "FUNCTION", "shape": "cube",
		"size": Vector3i(2, 4, 1), "mat": "hull_slate", "mass": 2.0,
		"role": "door", "props": {},
	},
	"spawn": {
		"label": "SPAWN POINT", "category": "FUNCTION", "shape": "plate",
		"size": Vector3i(1, 1, 1), "mat": "glow_blue", "mass": 0.1,
		"role": "spawn", "stretch": false, "props": {"who": "player"},
	},
	"rotor": {
		"label": "ROTOR SPINNER", "category": "TECH", "shape": "cylinder",
		"size": Vector3i(2, 1, 2), "mat": "hazard", "mass": 3.0,
		"role": "rotor", "default_rpm": 6.0, "stretch": false,
	},
}

const PART_ORDER := [
	"brick_1x1", "brick_2x1", "plate_2x2", "beam_4x1",
	"slope_1x1", "slope_2x1", "stairs_1x1", "corner_1x1", "inv_corner_1x1", "truss_2x1",
	"wall_2x4", "lcars_console", "window_2x2", "pillar_1x2",
	"thruster", "turret_mount", "docking_pad", "rotor", "wall_diag", "panel", "arc_wall", "print_panel",
	"light_panel", "sign_panel", "seat", "terminal", "door", "spawn",
]

## Roles of the blocks that do things, and the choices their settings offer.
const FUNCTION_ROLES := ["light", "sign", "seat", "terminal", "door", "spawn"]
const LIGHT_COLORS := {
	"warm": Color(1.0, 0.88, 0.70), "cool": Color(0.75, 0.88, 1.0),
	"amber": Color(1.0, 0.66, 0.28), "red": Color(1.0, 0.30, 0.25), "green": Color(0.45, 1.0, 0.6),
}
const LIGHT_ENERGY := {"low": 0.6, "normal": 1.2, "bright": 2.2}
const SIGN_COLORS := {
	"amber": Color(1.0, 0.70, 0.28), "blue": Color(0.55, 0.75, 1.0), "white": Color(0.95, 0.96, 1.0),
	"red": Color(1.0, 0.40, 0.36), "green": Color(0.5, 1.0, 0.65),
}
const TERMINAL_SERVICES := ["trade", "shipyard", "missions", "bar", "info", "shop"]
const SPAWN_WHO := ["player", "npc"]


## The role a part plays when it is one of the blocks that do things, or "".
static func function_role(part: Dictionary) -> String:
	var r := String(part.get("role", ""))
	return r if FUNCTION_ROLES.has(r) else ""


## A part's settings with its defaults filled in.
static func merged_props(part: Dictionary, props: Dictionary) -> Dictionary:
	var out: Dictionary = (part.get("props", {}) as Dictionary).duplicate()
	for k: String in props.keys():
		out[k] = props[k]
	return out

## Module blocks: authored .glb pieces placed whole on any grid tier. Footprint in cells is
## ceil(size_m * scale / cell_m) on the host grid, so one module works on 0.5 m, 2.5 m and 25 m grids.
## size_m / center_m are the model's measured bounds (Godot axes, before `scale`); the model is
## centred in its footprint. Nodes named Mount_* or Marker_* in the model become snap points.
## `cost` is the build price in Sol materials, `role` feeds grid stats.
const MODULES := {
	"mod_ship_decks": {
		"label": "5-DECK SHIP CORE", "category": "MODULE", "shape": "module",
		"scene": "res://assets/models/ship_interior_tng.glb",
		"size_m": Vector3(12.05, 19.22, 10.91), "center_m": Vector3(-0.38, 9.59, 0.0), "scale": 1.0,
		"mass": 400.0, "role": "ship_core", "cost": {"alloy": 120, "silicate": 40, "crystal": 20},
	},
	## The hero ship as flown: hull + 5-deck core drawn by HeroShipBuilder in game (the glb here is the builder
	## preview). Place with rot_y 2, tilt_x 1 so the nose is -Z and the canopy +Y, as HeroShip orients it.
	## Hollow: bricks may sit inside its bounding box, against the real hull. Sockets are exact hardpoints in
	## model space (pos, aim); a turret brick whose cells hold a socket fires from that exact spot.
	"mod_hero_ship": {
		"label": "HERO SHIP", "category": "MODULE", "shape": "module",
		"scene": "res://assets/models/hero_ship.glb",
		"size_m": Vector3(26.3, 37.0, 26.3), "center_m": Vector3(0.0, 10.0, 0.0), "scale": 1.75,
		"hollow": true, "mass": 900.0, "thrust": 160.0, "role": "ship_core",
		"cost": {"alloy": 260, "silicate": 30, "crystal": 10},
		"sockets": [
			{"name": "PhaserPort", "kind": "weapon", "pos": Vector3(7.5429, 4.5714, -0.4571), "aim": Vector3(0.6157, 0.7880, 0.0)},
			{"name": "PhaserStarboard", "kind": "weapon", "pos": Vector3(-7.5429, 4.5714, -0.4571), "aim": Vector3(-0.6157, 0.7880, 0.0)},
		],
	},
	"mod_starport_hub": {
		"label": "STARPORT HUB", "category": "MODULE", "shape": "module",
		"scene": "res://assets/models/station_starport_hub.glb",
		"size_m": Vector3(171.2, 5.4, 171.2), "center_m": Vector3(0.0, 2.7, 0.0), "scale": 1.0,
		"mass": 3000.0, "role": "dock_pad", "cost": {"alloy": 600, "silicate": 120, "crystal": 40},
	},
	"mod_konbini": {
		"label": "SPACE KONBINI", "category": "MODULE", "shape": "module",
		"scene": "res://assets/models/space_konbini.glb",
		"size_m": Vector3(15.6, 5.67, 11.69), "center_m": Vector3(0.0, 2.83, 0.64), "scale": 1.0,
		"mass": 120.0, "role": "shop", "cost": {"alloy": 40, "silicate": 20, "crystal": 0},
	},
	"mod_lounge": {
		"label": "STATION LOUNGE", "category": "MODULE", "shape": "module",
		"scene": "res://assets/models/station_lounge.glb",
		"size_m": Vector3(16.0, 4.9, 11.5), "center_m": Vector3(0.0, 2.45, 0.8), "scale": 1.0,
		"mass": 120.0, "role": "lounge", "cost": {"alloy": 40, "silicate": 20, "crystal": 0},
	},
	"mod_jump_gate": {
		"label": "JUMP GATE", "category": "MODULE", "shape": "module",
		"scene": "res://assets/models/jump_gate.glb",
		"size_m": Vector3(389.32, 430.0, 69.7), "center_m": Vector3(0.0, -1.5, -9.65), "scale": 1.0,
		"mass": 8000.0, "role": "gate", "cost": {"alloy": 900, "silicate": 200, "crystal": 300},
	},
	"mod_coriolis": {
		"label": "CORIOLIS STATION", "category": "MODULE", "shape": "module",
		"scene": "res://assets/models/stations/station_coriolis.glb",
		"size_m": Vector3(203.72, 215.58, 214.65), "center_m": Vector3(0.0, 0.0, 63.68), "scale": 1.0,
		"mass": 20000.0, "role": "station_core", "cost": {"alloy": 2000, "silicate": 400, "crystal": 200},
	},
	"mod_oneill_hull": {
		"label": "O'NEILL CYLINDER HULL", "category": "MODULE", "shape": "module",
		"scene": "res://assets/models/b5_oneill.glb",
		"size_m": Vector3(130.0, 328.0, 112.0), "center_m": Vector3(0.0, 4.0, 0.0), "scale": 100.0,
		"mass": 5000000.0, "role": "station_core", "cost": {"alloy": 200000, "silicate": 50000, "crystal": 10000},
	},
	"prop_stool": {
		"label": "BAR STOOL", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_stool.glb",
		"size_m": Vector3(0.4, 0.75, 0.4), "center_m": Vector3(0.0, 0.37, 0.0), "scale": 1.0,
		"mass": 4.0, "role": "prop", "seats": [Vector3(0, 0.75, 0)], "cost": {"alloy": 2, "silicate": 2, "crystal": 0},
	},
	"prop_cafe_chair": {
		"label": "CAFE CHAIR", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_cafe_chair.glb",
		"size_m": Vector3(0.44, 0.87, 0.44), "center_m": Vector3(0.0, 0.43, 0.01), "scale": 1.0,
		"mass": 5.0, "role": "prop", "seats": [Vector3(0, 0.47, 0)], "cost": {"alloy": 2, "silicate": 2, "crystal": 0},
	},
	"prop_cafe_chair_mustard": {
		"label": "CAFE CHAIR (MUSTARD)", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_cafe_chair_mustard.glb",
		"size_m": Vector3(0.44, 0.87, 0.44), "center_m": Vector3(0.0, 0.43, 0.01), "scale": 1.0,
		"mass": 5.0, "role": "prop", "seats": [Vector3(0, 0.47, 0)], "cost": {"alloy": 2, "silicate": 2, "crystal": 0},
	},
	"prop_cafe_table": {
		"label": "CAFE TABLE", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_cafe_table.glb",
		"size_m": Vector3(0.84, 0.77, 0.8), "center_m": Vector3(0.0, 0.38, 0.0), "scale": 1.0,
		"mass": 8.0, "role": "prop", "seats": [], "cost": {"alloy": 4, "silicate": 2, "crystal": 0},
	},
	"prop_cafe_set": {
		"label": "CAFE SET (TABLE + 4)", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_cafe_set.glb",
		"size_m": Vector3(1.76, 0.87, 1.69), "center_m": Vector3(0.01, 0.43, 0.0), "scale": 1.0,
		"mass": 28.0, "role": "prop", "seats": [Vector3(0.55, 0.47, 0.55), Vector3(-0.55, 0.47, 0.55), Vector3(-0.55, 0.47, -0.55), Vector3(0.55, 0.47, -0.55)], "cost": {"alloy": 14, "silicate": 2, "crystal": 0},
	},
	"prop_pendant": {
		"label": "PENDANT LAMP", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_pendant.glb",
		"size_m": Vector3(0.6, 1.4, 0.6), "center_m": Vector3(0.0, 0.7, 0.0), "scale": 1.0,
		"mass": 2.0, "role": "prop", "seats": [], "cost": {"alloy": 1, "silicate": 2, "crystal": 0},
	},
	"prop_palm": {
		"label": "PALM", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_palm.glb",
		"size_m": Vector3(0.8, 6.1, 0.8), "center_m": Vector3(0.0, 3.05, 0.0), "scale": 1.0,
		"mass": 60.0, "role": "prop", "seats": [], "cost": {"alloy": 30, "silicate": 2, "crystal": 0},
	},
	"prop_palm_planter": {
		"label": "PALM PLANTER + BENCH", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_palm_planter.glb",
		"size_m": Vector3(3.4, 5.6, 3.4), "center_m": Vector3(0.0, 2.8, 0.0), "scale": 1.0,
		"mass": 180.0, "role": "prop", "seats": [], "cost": {"alloy": 90, "silicate": 2, "crystal": 0},
	},
	"prop_vines": {
		"label": "HANGING VINES", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_vines.glb",
		"size_m": Vector3(2.12, 1.35, 0.1), "center_m": Vector3(-0.07, -0.67, -0.03), "scale": 1.0,
		"mass": 2.0, "role": "prop", "seats": [], "cost": {"alloy": 1, "silicate": 2, "crystal": 0},
	},
	"prop_shop_shelf": {
		"label": "SHOP SHELF", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_shop_shelf.glb",
		"size_m": Vector3(1.64, 2.0, 0.45), "center_m": Vector3(0.02, 1.0, -0.22), "scale": 1.0,
		"mass": 30.0, "role": "prop", "seats": [], "cost": {"alloy": 15, "silicate": 2, "crystal": 0},
	},
	"prop_departures": {
		"label": "DEPARTURES BOARD", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_departures.glb",
		"size_m": Vector3(1.19, 1.65, 0.4), "center_m": Vector3(0.0, 0.82, 0.0), "scale": 1.0,
		"mass": 25.0, "role": "prop", "seats": [], "cost": {"alloy": 12, "silicate": 2, "crystal": 0},
	},
	"prop_lounge_chair": {
		"label": "LOUNGE CHAIR", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_lounge_chair.glb",
		"size_m": Vector3(0.74, 1.38, 0.55), "center_m": Vector3(0.0, 0.69, 0.02), "scale": 1.0,
		"mass": 18.0, "role": "prop", "seats": [Vector3(0, 0.45, 0.05)], "cost": {"alloy": 9, "silicate": 2, "crystal": 0},
	},
	"prop_potted_plant": {
		"label": "POTTED PLANT", "category": "PROP", "shape": "module", "remap": "promenade",
		"scene": "res://assets/models/props/prop_potted_plant.glb",
		"size_m": Vector3(0.82, 0.94, 0.69), "center_m": Vector3(-0.02, 0.47, 0.07), "scale": 1.0,
		"mass": 8.0, "role": "prop", "seats": [], "cost": {"alloy": 4, "silicate": 2, "crystal": 0},
	},
}

## Authored promenade props (tools/build_promenade_props_blender.py, the "prop_*" modules above): the same furniture,
## plants and screens as the enclosed promenade, placed whole and snapped to the grid. Their footprint can be smaller
## than the model (a palm's is its trunk; the fronds overhang). They face Godot -Z. "seats" are sitting spots.
static var _prom_mats: Dictionary = {}


## The game's look for the promenade's exported materials (as PromenadeKit._add_interior does): the atlas texture
## from the glb, soft shading from its baked vertex colours, through the PS2 shader. null for other materials.
static func promenade_material(mname: String, orig: Material) -> Material:
	if _prom_mats.has(mname):
		return _prom_mats[mname]
	var tint := Color(0.20, 0.28, 0.56)
	var m: Material = null
	match mname:
		"PR_Paint", "PR_Detail":
			m = PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.BLACK, 0.0, tint, true)
		"PR_Gloss":
			m = PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.BLACK, 0.0, tint, true, 0.0, 0.30)
		"PR_Screen":
			m = PS2MaterialLib.make_material(Color(0.35, 0.35, 0.35), null, Vector2.ONE, Color.WHITE, 1.05, tint, false, 1.0)
		"PR_Wood":
			var wood := PS2TextureGen.make_tng_wood_grain_texture(Color(0.52, 0.32, 0.18), Color(0.32, 0.18, 0.09), Color(0.68, 0.45, 0.27), 128)
			m = PS2MaterialLib.make_material(Color.WHITE, wood, Vector2(2.0, 2.0), Color.BLACK, 0.0, tint, true, 0.0, 0.12)
		"PR_Glass":
			var g := ShaderMaterial.new()
			g.shader = preload("res://shaders/ship_canopy_glass.gdshader")
			g.set_shader_parameter("tint_color", Color(0.30, 0.66, 0.88))
			g.set_shader_parameter("base_alpha", 0.10)
			g.set_shader_parameter("fresnel_alpha", 0.36)
			g.set_shader_parameter("glint_strength", 0.40)
			m = g
	if m is ShaderMaterial and mname != "PR_Wood" and mname != "PR_Glass" and orig is BaseMaterial3D:
		var t := (orig as BaseMaterial3D).albedo_texture
		if t != null:
			(m as ShaderMaterial).set_shader_parameter("albedo_tex", t)
			(m as ShaderMaterial).set_shader_parameter("use_texture", true)
	if m != null:
		_prom_mats[mname] = m
	return m


## Gives every mesh under `node` the game's promenade materials.
static func remap_promenade(node: Node) -> void:
	for n in node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for si in mi.mesh.get_surface_count():
			var orig := mi.get_active_material(si)
			var pm := promenade_material(orig.resource_name if orig != null else "", orig)
			if pm != null:
				mi.set_surface_override_material(si, pm)


const MODULE_ORDER := [
	"mod_ship_decks", "mod_hero_ship", "mod_konbini", "mod_lounge",
	"mod_starport_hub", "mod_jump_gate", "mod_coriolis", "mod_oneill_hull",
	"prop_stool", "prop_cafe_chair", "prop_cafe_chair_mustard", "prop_cafe_table", "prop_cafe_set", "prop_pendant", "prop_palm", "prop_palm_planter", "prop_vines", "prop_shop_shelf", "prop_departures", "prop_lounge_chair", "prop_potted_plant"
]

static var _mat_cache: Dictionary = {}
static var _mesh_cache: Dictionary = {}


static func get_part(part_id: String) -> Dictionary:
	if DesignLibrary.is_design_part(part_id):
		return DesignLibrary.part_for(part_id)
	if MODULES.has(part_id):
		return MODULES[part_id]
	return PARTS.get(part_id, PARTS["brick_1x1"])


static func is_module(part: Dictionary) -> bool:
	return String(part.get("shape", "")) == "module"


## Largest stretch along any axis, in cells.
const MAX_STRETCH := 2048


## Bricks are shaped as you place them (Brickadia style): any size in cells, unless the part says "stretch": false
## (turrets and rotors keep their size; modules are sized by their model).
static func is_stretchable(part: Dictionary) -> bool:
	return not is_module(part) and bool(part.get("stretch", true))


## The unrotated size a brick of `part` gets when asked for `size` (ZERO = the part's own size).
static func brick_size(part: Dictionary, size: Vector3i, cell_m: float) -> Vector3i:
	if bool(part.get("missing", false)) and size != Vector3i.ZERO:
		return size  # a design whose file is gone keeps the footprint its host saved
	if size == Vector3i.ZERO or not is_stretchable(part):
		return part_cells(part, cell_m)
	return Vector3i(clampi(size.x, 1, MAX_STRETCH), clampi(size.y, 1, MAX_STRETCH), clampi(size.z, 1, MAX_STRETCH))


## Every placeable id: bricks first, then modules (the builder cycles through this).
static func all_part_ids() -> Array:
	return PART_ORDER + MODULE_ORDER


## Unrotated footprint in cells of a part on a grid with cell size `cell_m`.
static func part_cells(part: Dictionary, cell_m: float) -> Vector3i:
	if not part.has("size_m"):   # modules and placed designs are sized in metres
		return part["size"] as Vector3i
	var m: Vector3 = (part["size_m"] as Vector3) * float(part.get("scale", 1.0))
	var c := maxf(cell_m, 0.001)
	return Vector3i(
		maxi(1, ceili(m.x / c - 0.001)),
		maxi(1, ceili(m.y / c - 0.001)),
		maxi(1, ceili(m.z / c - 0.001))
	)


## The promenade / ship-interior palette (assets/models/promenade_interior_PromenadePalette.png, sampled), as flat
## seamless paints "pr_<name>", plus neon strips and a ceiling light. This is the look of the authored interiors.
const PALETTE := {
	"cream_lt": "ece4d2", "cream": "cec0a4", "terrazzo": "e2dbcc", "terrazzo_dk": "c4baaa", "sand": "e8d4ac",
	"white": "d6dce0", "wall": "bec7cf", "steel": "808c9a", "steel_lt": "acb6c2", "graphite": "343e4e",
	"black": "161b25", "navy": "243e68", "ceil": "465264", "solar": "1e3056", "teal": "266c92", "teal_lt": "3e94ba",
	"lounge_floor": "225c7c", "pool": "34a8d0", "pool_dk": "1c70a0", "sky": "76bae8", "mint": "92d2ba", "green": "3e7848",
	"salmon": "ec927c", "peach": "f6c29c", "coral": "e6685c", "pink": "ec70a4", "lilac": "b8a8dc", "plum": "462c54",
	"plum_lt": "704a74", "burgundy": "74242e", "red": "b0302a", "orange": "de7028", "mustard": "c49438",
	"sun": "f4cc5c", "brass": "be9650", "tan": "ac9676", "sheet": "ced4d8", "blanket": "2c6084", "olive": "687054",
	"black2": "222936", "walnut": "804e2c", "walnut_dk": "40281b", "trunk": "947250",
	"leaf": "488e4e", "palm": "3e8a58", "palm_dk": "266042",
	# ship interior (assets/models/ship_interior_tng_ShipPalette.png, sampled): ribs, wall paints per deck, cases
	"rib": "96a4b4", "rib_dk": "58667a", "wall2": "a8b4bf", "wall_lo": "8c9aaa", "bluecase": "3c68a0", "rubber": "282c34",
	"d1_rib": "7c8c9e", "d1_wall": "acb8c2", "d1_wall2": "92a0ae", "d3_rib": "a09a94", "d3_wall": "d4ccbc",
	"d3_wall2": "c2b49c", "d4_wall2": "bcbeba", "d5_rib": "606e86", "d5_wall": "b6c0cc", "d5_wall2": "96a4b8",
	"hazard": "e2a82c",
	# ship floors as the game draws them (TNG_Carpet_Teal / _Crimson / Deck_Grate, from the retired walkable interior)
	"carpet_teal": "1f5670", "carpet_bridge": "22406a", "grate": "8c96a4",
	# hero hull (HeroShipBuilder HS_* colours)
	"hs_silver": "dbe0e6", "hs_cobalt": "295cc2", "hs_dark": "333d52", "hs_amber": "eb8a29",
}
const NEON := {"cyan": "4fe0ff", "pink": "ff6fb0", "warm": "ffe2b0", "amber": "ffaa40", "white": "f2f6ff",
	"red": "ff4a3c", "green": "5cff8a",
	# glows the game swaps for its own animated materials (BlockGrid.material_overrides): reactor plasma, main drive
	# and thruster glow, Alcubierre emitters. In the builder they are plain cyan neon.
	"core": "48e0ff", "drive": "52dcff", "coil": "48e0fe"}

static var _palette_defs: Dictionary = {}


static func _palette_def(mat_id: String) -> Dictionary:
	if _palette_defs.is_empty():
		for k: String in PALETTE.keys():
			var c := Color(String(PALETTE[k]))
			var pat := "wood" if k == "walnut" or k == "walnut_dk" else "solid"
			if k in ["terrazzo", "terrazzo_dk"]:
				pat = "terrazzo"
			elif k == "lounge_floor" or k.begins_with("carpet_"):
				pat = "pile"
			elif k == "grate":
				pat = "grid"
			elif k in ["hs_silver", "hs_cobalt", "hs_dark"]:
				pat = "panel"
			var sheen := 0.14 if pat == "wood" else (0.32 if k in ["pool", "pool_dk", "solar", "brass"] else 0.0)
			var seam := c
			var rivet := c
			if pat == "panel":   # hull plating: faint seams, like the flat-shaded authored hull
				seam = c.darkened(0.16)
				rivet = c.darkened(0.08)
				sheen = 0.3 if k == "hs_silver" else 0.22
			elif pat == "grid":
				seam = c.darkened(0.4)
			_palette_defs["pr_" + k] = {"label": k.to_upper().replace("_", " "), "color": c, "seam": seam, "rivet": rivet,
				"pattern": pat, "gloss": sheen, "resource": "alloy", "cost_per_cell": 1}
		for k: String in NEON.keys():
			var n := Color(String(NEON[k]))
			_palette_defs["neon_" + k] = {"label": "NEON " + k.to_upper(), "color": n, "seam": n, "rivet": n,
				"pattern": "solid", "emission": n, "emission_energy": 2.4, "resource": "crystal", "cost_per_cell": 1}
		_palette_defs["pr_glass"] = {"label": "CLEAR GLASS", "color": Color(0.78, 0.90, 0.97), "seam": Color(0.7, 0.85, 0.95),
			"rivet": Color(1, 1, 1), "pattern": "solid", "glass": 0.35, "emission": Color(0.25, 0.35, 0.42),
			"emission_energy": 0.15, "resource": "silicate", "cost_per_cell": 1}
		_palette_defs["pr_ceiling_light"] = {"label": "CEILING LIGHT", "color": Color("fff4dc"), "seam": Color("fff4dc"),
			"rivet": Color("fff4dc"), "pattern": "solid", "emission": Color("fff0d0"), "emission_energy": 1.8,
			"resource": "silicate", "cost_per_cell": 1}
	return _palette_defs.get(mat_id, {})


## The authored texture sheets print panels show, and their named cells (pixel rects) from the promenade build.
## "ship_screen" / "ship_detail" are the ship interior's sheets (deck signs, LIFT, reactor and nav screens, lockers).
const PRINT_SHEETS := {
	"screen": "res://assets/models/promenade_interior_PromenadeSigns.png",
	"detail": "res://assets/models/promenade_interior_PromenadeDetail.png",
	"ship_screen": "res://assets/models/ship_interior_tng_ShipScreens.png",
	"ship_detail": "res://assets/models/ship_interior_tng_ShipDetail.png",
}
const PRINT_SHEET_SIZE := {"screen": Vector2(2048, 1024), "detail": Vector2(512, 512),
	"ship_screen": Vector2(2048, 1024), "ship_detail": Vector2(512, 512)}
## sheet -> [cells json, key in it]
const PRINT_CELLS := {
	"screen": ["res://assets/models/promenade_interior_cells.json", "screen"],
	"detail": ["res://assets/models/promenade_interior_cells.json", "detail"],
	"ship_screen": ["res://assets/models/ship_interior_cells.json", "screen"],
	"ship_detail": ["res://assets/models/ship_interior_cells.json", "detail"],
}
static var _print_cells: Dictionary = {}   # sheet -> cells
static var _cells_files: Dictionary = {}   # json path -> parsed


## Named cells of a sheet: name -> [x, y, w, h] in pixels.
static func print_cells(sheet: String) -> Dictionary:
	if not _print_cells.has(sheet):
		var src: Array = PRINT_CELLS.get(sheet, PRINT_CELLS["screen"])
		var path := String(src[0])
		if not _cells_files.has(path):
			_cells_files[path] = {}
			var f := FileAccess.open(path, FileAccess.READ)
			if f != null:
				var parsed: Variant = JSON.parse_string(f.get_as_text())
				if parsed is Dictionary:
					_cells_files[path] = parsed
		_print_cells[sheet] = (_cells_files[path] as Dictionary).get(String(src[1]), {})
	return _print_cells[sheet]


## A cell's rectangle in UV space (0..1), or the whole sheet if the name is unknown.
static func print_uv(sheet: String, cell: String) -> Rect2:
	var r: Variant = print_cells(sheet).get(cell, null)
	if not r is Array:
		return Rect2(0, 0, 1, 1)
	var sz: Vector2 = PRINT_SHEET_SIZE.get(sheet, Vector2(2048, 1024))
	return Rect2(float(r[0]) / sz.x, float(r[1]) / sz.y, float(r[2]) / sz.x, float(r[3]) / sz.y)


## Every paint: the kit's own, then the palette, neon, clear glass and ceiling light.
static func all_material_ids() -> Array:
	_palette_def("")
	var ids: Array = MATERIAL_ORDER.duplicate()
	for k: String in PALETTE.keys():
		ids.append("pr_" + k)
	for k: String in NEON.keys():
		ids.append("neon_" + k)
	ids.append_array(["pr_glass", "pr_ceiling_light"])
	return ids


static func get_material_def(mat_id: String) -> Dictionary:
	if MATERIALS.has(mat_id):
		return MATERIALS[mat_id]
	var p := _palette_def(mat_id)
	return p if not p.is_empty() else MATERIALS["hull_white"]


static func get_material(mat_id: String) -> ShaderMaterial:  # pr_glass is the see-through canopy glass shader
	if _mat_cache.has(mat_id):
		return _mat_cache[mat_id] as ShaderMaterial
	if mat_id == "pr_glass":
		# Clear glass, as the authored promenade draws its glass in the game (see-through, fresnel edges)
		var gl := ShaderMaterial.new()
		gl.shader = preload("res://shaders/ship_canopy_glass.gdshader")
		gl.set_shader_parameter("tint_color", Color(0.30, 0.66, 0.88))
		gl.set_shader_parameter("base_alpha", 0.10)
		gl.set_shader_parameter("fresnel_alpha", 0.36)
		gl.set_shader_parameter("glint_strength", 0.40)
		_mat_cache[mat_id] = gl
		return gl
	if mat_id.begins_with("print_"):
		var sheet := mat_id.trim_prefix("print_")
		var tex := load(String(PRINT_SHEETS.get(sheet, PRINT_SHEETS["screen"]))) as Texture2D
		var pm: ShaderMaterial
		if sheet.ends_with("screen"):   # screens and signs glow from their own pixels, like PR_Screen / SI_Screen
			pm = PS2MaterialLib.make_material(Color(0.55, 0.55, 0.55), tex, Vector2.ONE, Color.WHITE, 1.0, Color(0.20, 0.28, 0.56), false, 1.0)
		else:
			pm = PS2MaterialLib.make_material(Color.WHITE, tex)
		_mat_cache[mat_id] = pm
		return pm
	var d := get_material_def(mat_id)
	var base: Color = d["color"]
	var seam: Color = d["seam"]
	var rivet: Color = d["rivet"]
	var pattern := String(d.get("pattern", "panel"))
	var tex: Texture2D = null
	match pattern:
		"panel":
			tex = PS2MaterialLib.make_panel_texture(base, seam, rivet, 128)
		"grid":
			tex = PS2MaterialLib.make_grid_texture(base, seam, 128, 32)
		"hazard":
			tex = PS2MaterialLib.make_crate_texture(base, seam, 128)
		"lcars":
			tex = _make_lcars_texture(base, seam, rivet)
		"wood":
			tex = PS2TextureGen.make_tng_wood_grain_texture(base, base.darkened(0.42), base.lightened(0.24), 128)
		"terrazzo", "pile":
			tex = _make_floor_texture(base, pattern == "terrazzo")
		_:
			tex = null
	var mat := PS2MaterialLib.make_material(
		Color.WHITE if tex != null else base,
		tex,
		Vector2.ONE,
		Color(d.get("emission", Color.BLACK)),
		float(d.get("emission_energy", 0.0)),
		Color(0.20, 0.28, 0.56),
		false,
		0.75 if pattern == "lcars" else 0.0,
		maxf(float(d.get("glass", 0.0)), float(d.get("gloss", 0.0))),
		false,
		false
	)
	_mat_cache[mat_id] = mat
	return mat


static func make_ghost_material(valid: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(0.28, 0.92, 0.58, 0.42) if valid else Color(0.98, 0.26, 0.26, 0.48)
	return m


## Seamless floor finish with no seam lines: terrazzo (warm base, scattered pastel and dark chips) or a soft
## carpet pile (tonal loop noise). Pixel noise only, so it tiles without a visible repeat.
static func _make_floor_texture(base: Color, chips: bool) -> ImageTexture:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var chip_cols := [Color("ec927c"), Color("92d2ba"), Color("76bae8"), Color("8a8478"), Color("f4cc5c"), Color("fbf6ec")]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741 if chips else 7742
	for y in sz:
		for x in sz:
			var n := rng.randf() - 0.5
			var c := base.lightened(n * 0.05) if n > 0.0 else base.darkened(-n * 0.05)
			if not chips:
				c = c.darkened(0.03 * float((x + y) & 1))
			img.set_pixel(x, y, c)
	if chips:
		for i in 190:
			var cx := rng.randi_range(0, sz - 1)
			var cy := rng.randi_range(0, sz - 1)
			var r := rng.randi_range(0, 1)
			var col: Color = chip_cols[rng.randi_range(0, chip_cols.size() - 1)]
			col = base.lerp(col, 0.4)
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					img.set_pixel(posmod(cx + dx, sz), posmod(cy + dy, sz), col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _make_lcars_texture(bg: Color, amber: Color, blue: Color) -> ImageTexture:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(bg)
	for y in sz:
		for x in sz:
			# Top & left LCARS elbow frame
			if y < 14 or x < 18:
				img.set_pixel(x, y, amber if y < 64 else blue)
			# Horizontal readout bars
			elif y >= 26 and y < 38 and x >= 26 and x < 114:
				img.set_pixel(x, y, blue if (x / 20) % 2 == 0 else amber)
			elif y >= 48 and y < 60 and x >= 26 and x < 96:
				img.set_pixel(x, y, amber)
			elif y >= 72 and y < 86 and x >= 26 and x < 116:
				img.set_pixel(x, y, Color(0.95, 0.45, 0.55) if x < 72 else blue)
			elif y >= 96 and y < 112 and x >= 26 and x < 84:
				img.set_pixel(x, y, amber)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Build or retrieve a cached mesh for (shape, size_cells, cell_m) centered on the brick's local bounding box.
## Local bounds are [-half, +half] where half = Vector3(size_cells) * cell_m * 0.5.
## UVs are normalized in cell units so panel seams scale proportionally across 0.5 m, 2.5 m, and 25 m grids.
static func get_shape_mesh(shape: String, size_cells: Vector3i, cell_m: float = CELL_M, thick: int = 1,
		a_from: float = 0.0, a_to: float = 90.0) -> ArrayMesh:
	var key := "%s|%d,%d,%d|%.3f|%d|%.2f|%.2f" % [shape, size_cells.x, size_cells.y, size_cells.z, cell_m, thick, a_from, a_to]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh
	var ext := Vector3(size_cells) * cell_m
	# Panel seams follow the cell, but never finer than the 0.5 m interior grid (micro props would look busy).
	var uv_scale := CELL_M / maxf(cell_m, CELL_M)
	var mesh: ArrayMesh
	match shape:
		"plate":
			# Half-height slab sitting on the bottom face of the cell footprint.
			mesh = _build_box_mesh(Vector3(ext.x, ext.y * 0.5, ext.z), Vector3(0.0, -ext.y * 0.25, 0.0), uv_scale)
		"slope":
			mesh = _build_slope_mesh(ext, uv_scale)
		"stairs":
			mesh = _build_stairs_mesh(ext, uv_scale)
		"corner":
			mesh = _build_corner_mesh(ext, uv_scale)
		"inv_corner":
			mesh = _build_inv_corner_mesh(ext, uv_scale)
		"truss":
			mesh = _build_truss_mesh(ext, uv_scale)
		"cylinder":
			mesh = _build_cylinder_mesh(ext, uv_scale)
		"diag":
			mesh = _build_diag_mesh(ext, cell_m, uv_scale)
		"bevel":
			mesh = _build_bevel_mesh(ext, minf(0.06, minf(cell_m * 0.15, minf(ext.x, minf(ext.y, ext.z)) * 0.2)), uv_scale)
		"arc":
			mesh = _build_arc_mesh(ext, float(maxi(1, thick)) * cell_m, uv_scale, deg_to_rad(a_from), deg_to_rad(a_to))
		_:
			mesh = _build_box_mesh(ext, Vector3.ZERO, uv_scale)
	_mesh_cache[key] = mesh
	return mesh


static func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, uv_scale: float = 1.0) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.length_squared() < 0.0001:
		return
	st.set_normal(n)
	for v: Vector3 in [a, b, c]:
		var uv := _triplanar_uv(v, n) * uv_scale
		st.set_uv(uv)
		st.add_vertex(v)


static func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv_scale: float = 1.0) -> void:
	_add_tri(st, a, b, c, uv_scale)
	_add_tri(st, a, c, d, uv_scale)


static func _triplanar_uv(v: Vector3, n: Vector3) -> Vector2:
	var an := n.abs()
	if an.y >= an.x and an.y >= an.z:
		return Vector2(v.x, v.z)
	if an.x >= an.y and an.x >= an.z:
		return Vector2(v.z, v.y)
	return Vector2(v.x, v.y)


static func _build_box_mesh(ext: Vector3, offset: Vector3, uv_scale: float = 1.0) -> ArrayMesh:
	var h := ext * 0.5
	var p000 := offset + Vector3(-h.x, -h.y, -h.z)
	var p100 := offset + Vector3( h.x, -h.y, -h.z)
	var p010 := offset + Vector3(-h.x,  h.y, -h.z)
	var p110 := offset + Vector3( h.x,  h.y, -h.z)
	var p001 := offset + Vector3(-h.x, -h.y,  h.z)
	var p101 := offset + Vector3( h.x, -h.y,  h.z)
	var p011 := offset + Vector3(-h.x,  h.y,  h.z)
	var p111 := offset + Vector3( h.x,  h.y,  h.z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_quad(st, p001, p101, p111, p011, uv_scale) # +Z
	_add_quad(st, p100, p000, p010, p110, uv_scale) # -Z
	_add_quad(st, p101, p100, p110, p111, uv_scale) # +X
	_add_quad(st, p000, p001, p011, p010, uv_scale) # -X
	_add_quad(st, p011, p111, p110, p010, uv_scale) # +Y
	_add_quad(st, p000, p100, p101, p001, uv_scale) # -Y
	return st.commit()


## 45-degree wedge: full height at -Z (back), slopes down to +Z (front bottom).
static func _build_slope_mesh(ext: Vector3, uv_scale: float = 1.0) -> ArrayMesh:
	var h := ext * 0.5
	var b00 := Vector3(-h.x, -h.y, -h.z)
	var b10 := Vector3( h.x, -h.y, -h.z)
	var b01 := Vector3(-h.x, -h.y,  h.z)
	var b11 := Vector3( h.x, -h.y,  h.z)
	var t00 := Vector3(-h.x,  h.y, -h.z)
	var t10 := Vector3( h.x,  h.y, -h.z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_quad(st, b00, b10, b11, b01, uv_scale)     # bottom (-Y)
	_add_quad(st, b10, b00, t00, t10, uv_scale)     # back (-Z)
	_add_quad(st, b01, b11, t10, t00, uv_scale)     # sloped face (+Y/+Z)
	_add_tri(st, b00, b01, t00, uv_scale)           # left (-X)
	_add_tri(st, b11, b10, t10, uv_scale)           # right (+X)
	return st.commit()


## Stepped stair flight: rises from +Z (bottom) to -Z (top), matching slope orientation.
static func _build_stairs_mesh(ext: Vector3, uv_scale: float = 1.0) -> ArrayMesh:
	var h := ext * 0.5
	var n := clampi(roundi(ext.y / 0.22), 2, 32)
	var step_h := ext.y / float(n)
	var step_d := ext.z / float(n)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var y0 := -h.y + float(i) * step_h
		var y1 := -h.y + float(i + 1) * step_h
		var zf := h.z - float(i) * step_d
		var zb := h.z - float(i + 1) * step_d
		# Riser (+Z)
		_add_quad(st, Vector3(-h.x, y0, zf), Vector3(h.x, y0, zf), Vector3(h.x, y1, zf), Vector3(-h.x, y1, zf), uv_scale)
		# Tread (+Y)
		_add_quad(st, Vector3(-h.x, y1, zf), Vector3(h.x, y1, zf), Vector3(h.x, y1, zb), Vector3(-h.x, y1, zb), uv_scale)
		# Right side (+X)
		_add_quad(st, Vector3(h.x, -h.y, zf), Vector3(h.x, -h.y, zb), Vector3(h.x, y1, zb), Vector3(h.x, y1, zf), uv_scale)
		# Left side (-X)
		_add_quad(st, Vector3(-h.x, -h.y, zb), Vector3(-h.x, -h.y, zf), Vector3(-h.x, y1, zf), Vector3(-h.x, y1, zb), uv_scale)
	# Back (-Z) and bottom (-Y)
	_add_quad(st, Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), uv_scale)
	_add_quad(st, Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z), uv_scale)
	return st.commit()


## Outer corner tetrahedron-like wedge: full height at (-X, -Z) back-left corner.
static func _build_corner_mesh(ext: Vector3, uv_scale: float = 1.0) -> ArrayMesh:
	var h := ext * 0.5
	var b00 := Vector3(-h.x, -h.y, -h.z)
	var b10 := Vector3( h.x, -h.y, -h.z)
	var b01 := Vector3(-h.x, -h.y,  h.z)
	var b11 := Vector3( h.x, -h.y,  h.z)
	var apex := Vector3(-h.x, h.y, -h.z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_quad(st, b00, b10, b11, b01, uv_scale)     # bottom
	_add_tri(st, b10, b00, apex, uv_scale)          # back (-Z)
	_add_tri(st, b00, b01, apex, uv_scale)          # left (-X)
	_add_tri(st, b01, b11, apex, uv_scale)          # front slope
	_add_tri(st, b11, b10, apex, uv_scale)          # right slope
	return st.commit()


## Inverted corner: full cube except the (+X, +Y, +Z) front-right-top octant is cut diagonally.
static func _build_inv_corner_mesh(ext: Vector3, uv_scale: float = 1.0) -> ArrayMesh:
	var h := ext * 0.5
	var b00 := Vector3(-h.x, -h.y, -h.z)
	var b10 := Vector3( h.x, -h.y, -h.z)
	var b01 := Vector3(-h.x, -h.y,  h.z)
	var b11 := Vector3( h.x, -h.y,  h.z)
	var t00 := Vector3(-h.x,  h.y, -h.z)
	var t10 := Vector3( h.x,  h.y, -h.z)
	var t01 := Vector3(-h.x,  h.y,  h.z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_quad(st, b00, b10, b11, b01, uv_scale)     # bottom
	_add_quad(st, b10, b00, t00, t10, uv_scale)     # back (-Z)
	_add_quad(st, b00, b01, t01, t00, uv_scale)     # left (-X)
	_add_tri(st, t00, t01, t10, uv_scale)           # top triangle
	_add_tri(st, b01, b11, t01, uv_scale)           # front-left triangle
	_add_tri(st, b11, b10, t10, uv_scale)           # right-back triangle
	_add_tri(st, b11, t10, t01, uv_scale)           # diagonal inner bevel
	return st.commit()


## Open girder / scaffolding truss built from 12 thin edge struts.
static func _build_truss_mesh(ext: Vector3, uv_scale: float = 1.0) -> ArrayMesh:
	var h := ext * 0.5
	var t := minf(ext.x, minf(ext.y, ext.z)) * 0.16
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 4 X-beams
	for sy: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_append_subbox(st, Vector3(0.0, sy * (h.y - t * 0.5), sz * (h.z - t * 0.5)), Vector3(ext.x, t, t), uv_scale)
	# 4 Y-posts
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_append_subbox(st, Vector3(sx * (h.x - t * 0.5), 0.0, sz * (h.z - t * 0.5)), Vector3(t, ext.y, t), uv_scale)
	# 4 Z-beams
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			_append_subbox(st, Vector3(sx * (h.x - t * 0.5), sy * (h.y - t * 0.5), 0.0), Vector3(t, t, ext.z), uv_scale)
	return st.commit()


static func _append_subbox(st: SurfaceTool, c: Vector3, ext: Vector3, uv_scale: float = 1.0) -> void:
	var h := ext * 0.5
	var p000 := c + Vector3(-h.x, -h.y, -h.z)
	var p100 := c + Vector3( h.x, -h.y, -h.z)
	var p010 := c + Vector3(-h.x,  h.y, -h.z)
	var p110 := c + Vector3( h.x,  h.y, -h.z)
	var p001 := c + Vector3(-h.x, -h.y,  h.z)
	var p101 := c + Vector3( h.x, -h.y,  h.z)
	var p011 := c + Vector3(-h.x,  h.y,  h.z)
	var p111 := c + Vector3( h.x,  h.y,  h.z)
	_add_quad(st, p001, p101, p111, p011, uv_scale)
	_add_quad(st, p100, p000, p010, p110, uv_scale)
	_add_quad(st, p101, p100, p110, p111, uv_scale)
	_add_quad(st, p000, p001, p011, p010, uv_scale)
	_add_quad(st, p011, p111, p110, p010, uv_scale)
	_add_quad(st, p000, p100, p101, p001, uv_scale)


## Plan-view diagonal wall: a hexagonal prism running from the (-X, -Z) corner of the box to the (+X, +Z) corner,
## `a` (one cell) thick along each axis, full height.
static func _build_diag_mesh(ext: Vector3, a_m: float, uv_scale: float = 1.0) -> ArrayMesh:
	var h := ext * 0.5
	var a := minf(a_m, minf(ext.x, ext.z) * 0.5)
	var plan := [
		Vector2(-h.x, -h.z), Vector2(-h.x + a, -h.z), Vector2(h.x, h.z - a),
		Vector2(h.x, h.z), Vector2(h.x - a, h.z), Vector2(-h.x, -h.z + a),
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := plan.size()
	for i in range(1, n - 1):
		var p0: Vector2 = plan[0]
		var p1: Vector2 = plan[i]
		var p2: Vector2 = plan[i + 1]
		_add_tri(st, Vector3(p0.x, -h.y, p0.y), Vector3(p1.x, -h.y, p1.y), Vector3(p2.x, -h.y, p2.y), uv_scale)   # bottom
		_add_tri(st, Vector3(p0.x, h.y, p0.y), Vector3(p2.x, h.y, p2.y), Vector3(p1.x, h.y, p1.y), uv_scale)     # top
	for i in n:
		var p: Vector2 = plan[i]
		var q: Vector2 = plan[(i + 1) % n]
		_add_quad(st, Vector3(q.x, -h.y, q.y), Vector3(p.x, -h.y, p.y), Vector3(p.x, h.y, p.y), Vector3(q.x, h.y, q.y), uv_scale)
	return st.commit()


## Adds a planar polygon (convex, listed in order) turned to face away from the origin, or toward `want` if given.
static func _add_poly_facing(st: SurfaceTool, pts: Array, want: Vector3, uv_scale: float) -> void:
	var a: Vector3 = pts[0]
	var n := ((pts[1] as Vector3) - a).cross((pts[2] as Vector3) - a)
	if n.length_squared() < 1e-12 and pts.size() > 3:
		n = ((pts[2] as Vector3) - a).cross((pts[3] as Vector3) - a)
	var p := pts.duplicate()
	if n.dot(want) < 0.0:
		p.reverse()
	for i in range(1, p.size() - 1):
		_add_tri(st, p[0], p[i], p[i + 1], uv_scale)


## A box with chamfered edges `c` wide: six inset faces, twelve edge strips, eight corner triangles.
static func _build_bevel_mesh(ext: Vector3, c: float, uv_scale: float = 1.0) -> ArrayMesh:
	var h := ext * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# p(sx, sy, sz, k): the corner (sx, sy, sz) pulled in by c on every axis but k
	var p := func(sx: float, sy: float, sz: float, k: int) -> Vector3:
		var v := Vector3(sx * (h.x - c), sy * (h.y - c), sz * (h.z - c))
		v[k] = [sx, sy, sz][k] * h[k]
		return v
	for k in 3:
		var a1 := (k + 1) % 3
		var a2 := (k + 2) % 3
		for s: float in [-1.0, 1.0]:
			var face: Array = []
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var sv := Vector3.ZERO
				sv[k] = s
				sv[a1] = q.x
				sv[a2] = q.y
				face.append(p.call(sv.x, sv.y, sv.z, k))
			var want := Vector3.ZERO
			want[k] = s
			_add_poly_facing(st, face, want, uv_scale)
	# Edge strips: along axis e, between the faces of the other two axes
	for e in 3:
		var b1 := (e + 1) % 3
		var b2 := (e + 2) % 3
		for s1: float in [-1.0, 1.0]:
			for s2: float in [-1.0, 1.0]:
				var quad: Array = []
				for se: float in [-1.0, 1.0]:
					var sv := Vector3.ZERO
					sv[e] = se
					sv[b1] = s1
					sv[b2] = s2
					quad.append(p.call(sv.x, sv.y, sv.z, b1))
				for se: float in [1.0, -1.0]:
					var sv2 := Vector3.ZERO
					sv2[e] = se
					sv2[b1] = s1
					sv2[b2] = s2
					quad.append(p.call(sv2.x, sv2.y, sv2.z, b2))
				var want2 := Vector3.ZERO
				want2[b1] = s1
				want2[b2] = s2
				_add_poly_facing(st, quad, want2, uv_scale)
	# Corner triangles
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				_add_poly_facing(st, [p.call(sx, sy, sz, 0), p.call(sx, sy, sz, 1), p.call(sx, sy, sz, 2)], Vector3(sx, sy, sz), uv_scale)
	return st.commit()


## Quarter-circle wall in plan, centre at the box's (-X, -Z) corner, from (+X, -Z) round to (-X, +Z): outer radius
## the box (elliptical if it is not square), `t` metres thick, full height. Thick enough, it is a quarter disc.
static func _build_arc_mesh(ext: Vector3, t: float, uv_scale: float = 1.0, ang0: float = 0.0, ang1: float = PI * 0.5) -> ArrayMesh:
	var h := ext * 0.5
	var rx := ext.x
	var rz := ext.z
	var ix := maxf(0.0, rx - t)
	var iz := maxf(0.0, rz - t)
	var c := Vector3(-h.x, 0.0, -h.z)
	var sweep := clampf(ang1 - ang0, 0.001, PI * 0.5)
	var n := clampi(ceili(maxf(rx, rz) * 3.0 * sweep / (PI * 0.5)), 2, 48)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pt := func(r_x: float, r_z: float, a: float, y: float) -> Vector3:
		return Vector3(c.x + r_x * cos(a), y, c.z + r_z * sin(a))
	for i in n:
		var a0 := ang0 + sweep * float(i) / float(n)
		var a1 := ang0 + sweep * float(i + 1) / float(n)
		var am := (a0 + a1) * 0.5
		var o0b: Vector3 = pt.call(rx, rz, a0, -h.y)
		var o1b: Vector3 = pt.call(rx, rz, a1, -h.y)
		var o0t: Vector3 = pt.call(rx, rz, a0, h.y)
		var o1t: Vector3 = pt.call(rx, rz, a1, h.y)
		var i0b: Vector3 = pt.call(ix, iz, a0, -h.y)
		var i1b: Vector3 = pt.call(ix, iz, a1, -h.y)
		var i0t: Vector3 = pt.call(ix, iz, a0, h.y)
		var i1t: Vector3 = pt.call(ix, iz, a1, h.y)
		var radial := Vector3(cos(am), 0.0, sin(am))
		_add_poly_facing(st, [o0t, o1t, i1t, i0t], Vector3.UP, uv_scale)
		_add_poly_facing(st, [o0b, o1b, i1b, i0b], Vector3.DOWN, uv_scale)
		_add_poly_facing(st, [o0b, o1b, o1t, o0t], radial, uv_scale)
		if ix > 0.001 or iz > 0.001:
			_add_poly_facing(st, [i0b, i1b, i1t, i0t], -radial, uv_scale)
	# End caps, facing back along the curve at the start and on along it at the end
	var e0 := ang0
	var e1 := ang0 + sweep
	_add_poly_facing(st, [pt.call(rx, rz, e0, -h.y), pt.call(ix, iz, e0, -h.y), pt.call(ix, iz, e0, h.y), pt.call(rx, rz, e0, h.y)], Vector3(sin(e0), 0.0, -cos(e0)), uv_scale)
	_add_poly_facing(st, [pt.call(rx, rz, e1, -h.y), pt.call(ix, iz, e1, -h.y), pt.call(ix, iz, e1, h.y), pt.call(rx, rz, e1, h.y)], Vector3(-sin(e1), 0.0, cos(e1)), uv_scale)
	return st.commit()


## The cells a brick really takes up, as boxes [lo, hi) relative to its origin (rotated grid axes). Most shapes fill
## their whole box; diagonal and curved walls take only the cells whose centres fall inside them, so the space they
## curve round stays free. Rows of cells are merged into runs.
static func occupancy_boxes(part: Dictionary, size: Vector3i, rot_y: int, tilt_x: int, props: Dictionary, cell_m: float) -> Array:
	var yaw := float(props.get("yaw", 0.0))
	var span := span_of(size, rot_y, tilt_x, yaw)
	var shape := String(part.get("shape", "cube"))
	if not is_zero_approx(yaw):
		# A turned brick takes the cells whose centres fall inside it (so thin turned walls stay thin). Each row of
		# cells is one interval, found from the two pairs of edges (not cell by cell).
		var binv := brick_basis(rot_y, tilt_x, yaw).inverse()
		var hb := Vector3(rotated_size(size, rot_y, tilt_x)) * 0.5 if tilt_x % 2 == 0 else Vector3(size) * 0.5
		hb = Vector3(size) * 0.5
		var turned: Array = []
		var cx := float(span.x) * 0.5
		var cz := float(span.z) * 0.5
		# q = binv * (dx, 0, dz): q.x = ax*dx + bx*dz, q.z = az*dx + bz*dz (y is unaffected by a yaw)
		var ax := binv.x.x
		var bx := binv.z.x
		var az := binv.x.z
		var bz := binv.z.z
		for z in span.z:
			var dz := float(z) + 0.5 - cz
			var lo := -INF
			var hi := INF
			for pair: Array in [[ax, bx, hb.x + 0.01], [az, bz, hb.z + 0.01]]:
				var a: float = pair[0]
				var bb: float = pair[1] * dz
				var lim: float = pair[2]
				if absf(a) < 1e-9:
					if absf(bb) > lim:
						lo = INF
					continue
				var e0 := (-lim - bb) / a
				var e1 := (lim - bb) / a
				lo = maxf(lo, minf(e0, e1))
				hi = minf(hi, maxf(e0, e1))
			if hi < lo:
				continue
			# cells x whose centre (x + 0.5 - cx) lies in [lo, hi]
			var x0 := clampi(ceili(lo + cx - 0.5), 0, span.x)
			var x1 := clampi(floori(hi + cx - 0.5) + 1, 0, span.x)
			if x1 > x0:
				turned.append([Vector3i(x0, 0, z), Vector3i(x1, span.y, z + 1)])
		return turned if not turned.is_empty() else [[Vector3i.ZERO, span]]
	if shape == "cylinder" and size.x * size.z > 4 and (tilt_x % 2) == 0:
		# A round pillar takes the cells inside its circle (its square's corners stay free).
		var cyl: Array = []
		for z in span.z:
			var start := -1
			for x in span.x + 1:
				var inside := false
				if x < span.x:
					var u := (float(x) + 0.5) / float(span.x) * 2.0 - 1.0
					var w := (float(z) + 0.5) / float(span.z) * 2.0 - 1.0
					inside = u * u + w * w <= 1.0
				if inside and start < 0:
					start = x
				elif not inside and start >= 0:
					cyl.append([Vector3i(start, 0, z), Vector3i(x, span.y, z + 1)])
					start = -1
		return cyl if not cyl.is_empty() else [[Vector3i.ZERO, span]]
	if shape != "diag" and shape != "arc":
		return [[Vector3i.ZERO, span]]
	if shape == "arc":
		return _arc_rows(size, rot_y, tilt_x, props, span)
	var ang_from := deg_to_rad(float(props.get("from", 0.0)))
	var ang_to := deg_to_rad(float(props.get("to", 90.0)))
	var inv := orientation_basis(rot_y, tilt_x).transposed()
	var ext := Vector3(size)          # in cells, unrotated
	var h := ext * 0.5
	var thick := float(maxi(1, int(props.get("thick", 1)))) if shape == "arc" else 1.0
	var out: Array = []
	for z in span.z:
		var run_start := -1
		for x in span.x + 1:
			var inside := false
			if x < span.x:
				var cc := Vector3(float(x) + 0.5, float(span.y) * 0.5, float(z) + 0.5) - Vector3(span) * 0.5
				var q := inv * cc     # unrotated local, in cells, centred
				if shape == "diag":
					# distance from the corner-to-corner line, compared with half the band's width
					var dir := Vector2(ext.x, ext.z).normalized()
					var rel := Vector2(q.x + h.x, q.z + h.z)
					var off := absf(rel.x * dir.y - rel.y * dir.x)
					inside = off <= 0.5 * 1.4143
				else:
					var rx := ext.x
					var rz := ext.z
					var px := (q.x + h.x)
					var pz := (q.z + h.z)
					var d_out := sqrt(pow(px / rx, 2.0) + pow(pz / rz, 2.0))
					var d_in := sqrt(pow(px / maxf(rx - thick, 0.001), 2.0) + pow(pz / maxf(rz - thick, 0.001), 2.0)) if rx > thick and rz > thick else 2.0
					var ang := atan2(pz / rz, px / rx)
					inside = d_out < 1.0 and (d_in >= 1.0 or rx <= thick or rz <= thick) \
						and ang >= ang_from - 0.0001 and ang <= ang_to + 0.0001
			if inside and run_start < 0:
				run_start = x
			elif not inside and run_start >= 0:
				out.append([Vector3i(run_start, 0, z), Vector3i(x, span.y, z + 1)])
				run_start = -1
	if out.is_empty():
		out.append([Vector3i.ZERO, Vector3i.ONE])
	return out


## A curved wall's cells, worked out a row at a time from the circle (not cell by cell): rows run along the wall's own
## X in its unrotated frame, then each row box is turned into the grid's axes.
static func _arc_rows(size: Vector3i, rot_y: int, tilt_x: int, props: Dictionary, span: Vector3i) -> Array:
	var rx := float(size.x)
	var rz := float(size.z)
	var thick := float(maxi(1, int(props.get("thick", 1))))
	var ix := maxf(0.0, rx - thick)
	var iz := maxf(0.0, rz - thick)
	var t_from := tan(deg_to_rad(clampf(float(props.get("from", 0.0)), 0.0, 90.0)))
	var a_to := clampf(float(props.get("to", 90.0)), 0.0, 90.0)
	var t_to := tan(deg_to_rad(a_to))
	var b := orientation_basis(rot_y, tilt_x)
	var half := Vector3(size) * 0.5
	var half_span := Vector3(span) * 0.5
	var out: Array = []
	for zi in size.z:
		var pz := float(zi) + 0.5
		if pz >= rz:
			break
		var xo := rx * sqrt(maxf(0.0, 1.0 - pow(pz / rz, 2.0)))
		var xi := ix * sqrt(maxf(0.0, 1.0 - pow(pz / iz, 2.0))) if iz > 0.0 and pz < iz else 0.0
		var lo := xi
		var hi := xo
		# angle limits: from <= atan2(pz/rz, px/rx) <= to
		if a_to < 89.999:
			lo = maxf(lo, rx * (pz / rz) / maxf(t_to, 1e-6))
		if t_from > 1e-6:
			hi = minf(hi, rx * (pz / rz) / t_from)
		var x0 := ceili(lo - 0.5)
		var x1 := ceili(hi - 0.5)
		x0 = clampi(x0, 0, size.x)
		x1 = clampi(x1, 0, size.x)
		if x1 <= x0:
			continue
		# Row box in the unrotated frame (cells, centred), turned into grid axes
		var p0 := Vector3(float(x0), 0.0, float(zi)) - half
		var p1 := Vector3(float(x1), float(size.y), float(zi + 1)) - half
		var c0 := b * p0 + half_span
		var c1 := b * p1 + half_span
		var lo_i := Vector3i(roundi(minf(c0.x, c1.x)), roundi(minf(c0.y, c1.y)), roundi(minf(c0.z, c1.z)))
		var hi_i := Vector3i(roundi(maxf(c0.x, c1.x)), roundi(maxf(c0.y, c1.y)), roundi(maxf(c0.z, c1.z)))
		out.append([lo_i, hi_i])
	if out.is_empty():
		out.append([Vector3i.ZERO, Vector3i.ONE])
	return out


## Collision for a curved wall: one box per stretch of the curve, lying along it (a few dozen at most, not one per
## row of cells). [[Transform3D relative to the brick's centre (unrotated frame), Vector3 size]].
static func arc_collision_boxes(size: Vector3i, cell_m: float, props: Dictionary) -> Array:
	var ext := Vector3(size) * cell_m
	var ro := (ext.x + ext.z) * 0.5
	var t := float(maxi(1, int(props.get("thick", 1)))) * cell_m
	var ri := maxf(0.0, ro - t)
	var a0 := deg_to_rad(clampf(float(props.get("from", 0.0)), 0.0, 90.0))
	var a1 := deg_to_rad(clampf(float(props.get("to", 90.0)), 0.0, 90.0))
	var sweep := maxf(a1 - a0, 0.001)
	var n := clampi(ceili(ro * 0.8 * sweep / (PI * 0.5)), 1, 24)
	var c := Vector3(-ext.x * 0.5, 0.0, -ext.z * 0.5)
	var out: Array = []
	for i in n:
		var am := a0 + sweep * (float(i) + 0.5) / float(n)
		var d := sweep / float(n)
		var radial := Vector3(cos(am), 0.0, sin(am))
		var tangent := Vector3(-sin(am), 0.0, cos(am))
		var rm := (ri + ro) * 0.5
		var centre := c + Vector3(radial.x * rm * ext.x / ro / 1.0, 0.0, radial.z * rm * ext.z / ro)
		var basis := Basis(radial, Vector3.UP, tangent)
		out.append([Transform3D(basis, centre), Vector3(maxf(ro - ri, cell_m), ext.y, 2.0 * ro * sin(d * 0.5) + cell_m)])
	return out


static func _build_cylinder_mesh(ext: Vector3, uv_scale: float = 1.0) -> ArrayMesh:
	var segs := 16
	var rx := ext.x * 0.5
	var ry := ext.y * 0.5
	var rz := ext.z * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top_c := Vector3(0.0, ry, 0.0)
	var bot_c := Vector3(0.0, -ry, 0.0)
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var t0 := Vector3(cos(a0) * rx, ry, sin(a0) * rz)
		var t1 := Vector3(cos(a1) * rx, ry, sin(a1) * rz)
		var b0 := Vector3(cos(a0) * rx, -ry, sin(a0) * rz)
		var b1 := Vector3(cos(a1) * rx, -ry, sin(a1) * rz)
		_add_quad(st, b1, b0, t0, t1, uv_scale)
		_add_tri(st, top_c, t1, t0, uv_scale)
		_add_tri(st, bot_c, b0, b1, uv_scale)
	return st.commit()


## A brick's full turn: a free yaw (degrees, about +Y) on top of its quarter turns. Free yaw lets props, signs and
## facets follow a curve; the brick still sits on a grid cell origin.
static func brick_basis(rot_y: int, tilt_x: int, yaw_deg: float = 0.0) -> Basis:
	if is_zero_approx(yaw_deg):
		return orientation_basis(rot_y, tilt_x)
	return Basis(Vector3.UP, deg_to_rad(yaw_deg)) * orientation_basis(rot_y, tilt_x)


## The cells a brick spans: its quarter-turned size, or with a free yaw the box round the turned brick.
static func span_of(base_size: Vector3i, rot_y: int, tilt_x: int, yaw_deg: float = 0.0) -> Vector3i:
	if is_zero_approx(yaw_deg):
		return rotated_size(base_size, rot_y, tilt_x)
	var b := brick_basis(rot_y, tilt_x, yaw_deg)
	var v := Vector3(base_size)
	var r := Vector3(
		absf(b.x.x) * v.x + absf(b.y.x) * v.y + absf(b.z.x) * v.z,
		absf(b.x.y) * v.x + absf(b.y.y) * v.y + absf(b.z.y) * v.z,
		absf(b.x.z) * v.x + absf(b.y.z) * v.y + absf(b.z.z) * v.z
	)
	return Vector3i(maxi(1, ceili(r.x - 0.01)), maxi(1, ceili(r.y - 0.01)), maxi(1, ceili(r.z - 0.01)))


## Compute the rotated cell footprint (positive Vector3i extents) for yaw (0..3) and tilt (0..3).
static func rotated_size(base_size: Vector3i, rot_y: int, tilt_x: int = 0) -> Vector3i:
	var b := orientation_basis(rot_y, tilt_x)
	var v := Vector3(base_size)
	var r := Vector3(
		absf(b.x.x) * v.x + absf(b.y.x) * v.y + absf(b.z.x) * v.z,
		absf(b.x.y) * v.x + absf(b.y.y) * v.y + absf(b.z.y) * v.z,
		absf(b.x.z) * v.x + absf(b.y.z) * v.y + absf(b.z.z) * v.z
	)
	return Vector3i(maxi(1, roundi(r.x)), maxi(1, roundi(r.y)), maxi(1, roundi(r.z)))


static func orientation_basis(rot_y: int, tilt_x: int = 0) -> Basis:
	var ry := ((rot_y % 4) + 4) % 4
	var tx := ((tilt_x % 4) + 4) % 4
	return Basis(Vector3.UP, ry * PI * 0.5) * Basis(Vector3.RIGHT, tx * PI * 0.5)
