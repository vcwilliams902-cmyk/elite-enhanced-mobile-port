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
		"label": "LCARS PANEL",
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
		"label": "LCARS CONSOLE", "category": "INTERIOR", "shape": "slope",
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
	"slope_1x1", "slope_2x1", "corner_1x1", "inv_corner_1x1", "truss_2x1",
	"wall_2x4", "lcars_console", "window_2x2", "pillar_1x2",
	"thruster", "turret_mount", "docking_pad", "rotor", "wall_diag",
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
}

const MODULE_ORDER := [
	"mod_ship_decks", "mod_hero_ship", "mod_konbini", "mod_lounge",
	"mod_starport_hub", "mod_jump_gate", "mod_coriolis", "mod_oneill_hull",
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


static func get_material_def(mat_id: String) -> Dictionary:
	return MATERIALS.get(mat_id, MATERIALS["hull_white"])


static func get_material(mat_id: String) -> ShaderMaterial:
	if _mat_cache.has(mat_id):
		return _mat_cache[mat_id] as ShaderMaterial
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
		float(d.get("glass", 0.0)),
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
static func get_shape_mesh(shape: String, size_cells: Vector3i, cell_m: float = CELL_M) -> ArrayMesh:
	var key := "%s|%d,%d,%d|%.3f" % [shape, size_cells.x, size_cells.y, size_cells.z, cell_m]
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
