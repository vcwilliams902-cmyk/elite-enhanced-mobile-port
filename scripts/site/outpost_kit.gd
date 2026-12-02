class_name OutpostKit
extends RefCounted

## Valheim-style modular architectural kit for 2kSpace planetary .site outposts & starport venues.
## Adapted from Block-Kit-Idea (2.0m x 3.75m grid, 16-direction 22.5-deg snap, baked Dreamcast vertex-AO,
## matte 0.84-0.92 roughness) with 19 pieces (all 17 Block-Kit-Idea pieces incl. 45-deg roofs/gables
## + 45-deg hip/valley corners), 6 swappable faction/biome palettes, SurfaceTool draw-call batching,
## and walkable/cover StaticBody3D colliders.

const GRID_XZ := 2.0
const HALF_GRID_XZ := 1.0
const STORY_HEIGHT := 3.75
const BASE_DECK_Y := 0.22
const ROT_STEP_RAD := PI / 8.0  # 22.5 degrees (16 directions)
const SQRT2 := 1.41421356
const INV_SQRT2 := 0.70710678

const PIECE_IDS: Array[String] = [
	# Floors & Roofs (6)
	"floor_2x2", "half_floor", "roof_angled", "roof_45_hip", "roof_45_valley", "stairs",
	# Walls & Panels (6)
	"wall_flat", "wall_half", "wall_door", "wall_window", "wall_canted", "wall_45",
	# Structural Ribs, Trim & Overhangs (4)
	"corner_rib", "beam_trim", "strut_buttress", "awning_louver",
	# Props (3)
	"prop_crate", "prop_terminal", "prop_beacon",
]

## Semantic faction/biome palettes: swapping one style transforms the entire outpost.
const STYLES := {
	"coastal": {
		"label": "Terran Coastal",
		"panel": Color(0.92, 0.89, 0.84),
		"panel_alt": Color(0.84, 0.48, 0.30),      # terracotta roof/wainscot
		"floor": Color(0.90, 0.88, 0.83),
		"trim": Color(0.24, 0.29, 0.35),           # matte slate ribs
		"trim_dark": Color(0.18, 0.21, 0.26),
		"wood": Color(0.47, 0.31, 0.20),           # warm walnut slats
		"accent": Color(0.86, 0.44, 0.26),         # terracotta stripe
		"awning": Color(0.86, 0.50, 0.30),
		"emissive": Color(1.0, 0.76, 0.38),
		"glass": Color(0.24, 0.62, 0.66, 0.78),    # Nagai teal glass
		"crate": Color(0.76, 0.68, 0.54),
		"screen": Color(0.26, 0.82, 0.78),
		"beacon": Color(1.0, 0.78, 0.30),
	},
	"frontier": {
		"label": "Coalition Frontier",
		"panel": Color(0.86, 0.82, 0.74),          # warm Coalition sand composite
		"panel_alt": Color(0.56, 0.59, 0.63),      # standing-seam alloy roof
		"floor": Color(0.68, 0.66, 0.62),
		"trim": Color(0.26, 0.29, 0.33),           # gunmetal ribs
		"trim_dark": Color(0.16, 0.18, 0.21),
		"wood": Color(0.36, 0.39, 0.43),           # bulkhead plate
		"accent": Color(0.88, 0.58, 0.18),         # Coalition amber stripe
		"awning": Color(0.44, 0.48, 0.52),
		"emissive": Color(1.0, 0.70, 0.24),
		"glass": Color(0.30, 0.52, 0.60, 0.82),
		"crate": Color(0.64, 0.58, 0.46),
		"screen": Color(0.28, 0.86, 0.92),
		"beacon": Color(1.0, 0.66, 0.18),
	},
	"crimson": {
		"label": "Crimson Clade Mining",
		"panel": Color(0.68, 0.34, 0.28),          # weathered oxide-red steel
		"panel_alt": Color(0.34, 0.30, 0.29),      # dark smelter roof
		"floor": Color(0.42, 0.40, 0.39),
		"trim": Color(0.20, 0.19, 0.20),           # dark iron girders
		"trim_dark": Color(0.13, 0.12, 0.13),
		"wood": Color(0.46, 0.36, 0.28),
		"accent": Color(0.92, 0.72, 0.18),         # hazard yellow
		"awning": Color(0.48, 0.26, 0.22),
		"emissive": Color(1.0, 0.48, 0.18),
		"glass": Color(0.52, 0.36, 0.28, 0.82),
		"crate": Color(0.54, 0.46, 0.36),
		"screen": Color(1.0, 0.56, 0.22),
		"beacon": Color(1.0, 0.34, 0.18),
	},
	"erani": {
		"label": "Erani Enclave",
		"panel": Color(0.30, 0.33, 0.40),          # matte obsidian-slate
		"panel_alt": Color(0.82, 0.80, 0.76),      # alabaster canopy
		"floor": Color(0.74, 0.73, 0.70),
		"trim": Color(0.76, 0.70, 0.56),           # brushed warm gold/alabaster
		"trim_dark": Color(0.18, 0.20, 0.26),
		"wood": Color(0.42, 0.38, 0.48),
		"accent": Color(0.64, 0.46, 0.88),         # Enclave violet
		"awning": Color(0.54, 0.50, 0.62),
		"emissive": Color(0.72, 0.58, 1.0),
		"glass": Color(0.38, 0.54, 0.78, 0.78),
		"crate": Color(0.52, 0.54, 0.60),
		"screen": Color(0.68, 0.56, 1.0),
		"beacon": Color(0.64, 0.82, 1.0),
	},
	"freeport": {
		"label": "Freeport Salvage",
		"panel": Color(0.66, 0.64, 0.58),          # patched salvage grey
		"panel_alt": Color(0.54, 0.38, 0.28),      # rusted corrugated roof
		"floor": Color(0.50, 0.49, 0.46),
		"trim": Color(0.24, 0.26, 0.27),
		"trim_dark": Color(0.15, 0.16, 0.17),
		"wood": Color(0.44, 0.38, 0.30),
		"accent": Color(0.92, 0.48, 0.16),         # safety orange
		"awning": Color(0.26, 0.54, 0.52),         # weathered teal tarp
		"emissive": Color(1.0, 0.72, 0.28),
		"glass": Color(0.32, 0.52, 0.48, 0.82),
		"crate": Color(0.60, 0.50, 0.36),
		"screen": Color(0.96, 0.74, 0.26),
		"beacon": Color(1.0, 0.62, 0.18),
	},
	"cryo": {
		"label": "Cryo Ice Depot",
		"panel": Color(0.88, 0.91, 0.95),          # frost-white insulated composite
		"panel_alt": Color(0.38, 0.50, 0.64),      # insulated slate-blue roof
		"floor": Color(0.78, 0.82, 0.86),
		"trim": Color(0.22, 0.30, 0.42),           # cobalt steel ribs
		"trim_dark": Color(0.14, 0.19, 0.28),
		"wood": Color(0.44, 0.52, 0.62),
		"accent": Color(0.26, 0.62, 0.88),         # cryo cyan-blue
		"awning": Color(0.32, 0.46, 0.62),
		"emissive": Color(1.0, 0.74, 0.34),        # warm sodium glow against snow
		"glass": Color(0.42, 0.74, 0.88, 0.76),
		"crate": Color(0.68, 0.72, 0.76),
		"screen": Color(0.32, 0.88, 1.0),
		"beacon": Color(1.0, 0.72, 0.24),
	},
	"office": {
		"label": "Modern Office",
		"tex": "panel",
		"panel": Color(0.85, 0.88, 0.90),          # cool precast architectural panel
		"panel_alt": Color(0.40, 0.46, 0.52),      # crisp slate flat roof / parapet
		"floor": Color(0.80, 0.82, 0.84),
		"trim": Color(0.28, 0.44, 0.54),           # anodized steel-blue mullions
		"trim_dark": Color(0.18, 0.24, 0.30),
		"wood": Color(0.56, 0.58, 0.60),
		"accent": Color(0.28, 0.48, 0.62),
		"awning": Color(0.32, 0.48, 0.58),
		"emissive": Color(0.86, 0.94, 1.0),
		"glass": Color(0.34, 0.56, 0.70, 0.74),    # cool office curtain-wall glass
		"crate": Color(0.62, 0.65, 0.68),
		"screen": Color(0.32, 0.78, 0.96),
		"beacon": Color(0.36, 0.80, 0.98),
	},
	"brick": {
		"label": "Brick Building",
		"tex": "brick",
		"panel": Color(0.62, 0.31, 0.24),          # warm kilned red-ochre brick
		"panel_alt": Color(0.34, 0.32, 0.32),      # dark slate shingle roof
		"floor": Color(0.76, 0.73, 0.68),
		"trim": Color(0.84, 0.80, 0.72),           # limestone cornices & quoins
		"trim_dark": Color(0.30, 0.27, 0.25),
		"wood": Color(0.38, 0.24, 0.16),           # painted timber frames
		"accent": Color(0.86, 0.81, 0.72),
		"awning": Color(0.24, 0.42, 0.34),         # classic shopfront green awning
		"emissive": Color(1.0, 0.82, 0.48),
		"glass": Color(0.28, 0.46, 0.54, 0.78),
		"crate": Color(0.64, 0.50, 0.36),
		"screen": Color(0.92, 0.74, 0.36),
		"beacon": Color(1.0, 0.80, 0.38),
	},
	"suburban": {
		"label": "Suburban Colony",
		"tex": "clapboard",
		"panel": Color(0.91, 0.89, 0.84),          # warm cream clapboard siding
		"panel_alt": Color(0.38, 0.42, 0.40),      # sage-charcoal shingle roof
		"floor": Color(0.74, 0.64, 0.52),          # warm porch decking
		"trim": Color(0.95, 0.94, 0.91),           # crisp white wood trim
		"trim_dark": Color(0.42, 0.40, 0.38),
		"wood": Color(0.36, 0.48, 0.40),           # sage-green shutters & doors
		"accent": Color(0.36, 0.48, 0.40),
		"awning": Color(0.40, 0.52, 0.44),
		"emissive": Color(1.0, 0.86, 0.56),
		"glass": Color(0.38, 0.60, 0.68, 0.76),
		"crate": Color(0.68, 0.56, 0.42),
		"screen": Color(0.46, 0.82, 0.68),
		"beacon": Color(1.0, 0.86, 0.52),
	},
	"industrial": {
		"label": "Industrial Yard",
		"tex": "metal",
		"panel": Color(0.49, 0.53, 0.56),          # corrugated steel cladding
		"panel_alt": Color(0.34, 0.37, 0.40),      # heavy ribbed roof deck
		"floor": Color(0.44, 0.46, 0.48),
		"trim": Color(0.24, 0.26, 0.28),           # dark I-beam girders
		"trim_dark": Color(0.15, 0.16, 0.18),
		"wood": Color(0.42, 0.40, 0.36),
		"accent": Color(0.84, 0.61, 0.16),         # hazard yellow-ochre stripe
		"awning": Color(0.36, 0.39, 0.42),
		"emissive": Color(1.0, 0.72, 0.22),
		"glass": Color(0.34, 0.46, 0.50, 0.82),
		"crate": Color(0.58, 0.50, 0.34),
		"screen": Color(0.96, 0.72, 0.22),
		"beacon": Color(1.0, 0.64, 0.16),
	},
	"medieval": {
		"label": "Medieval / European",
		"tex": "stucco",
		"panel": Color(0.87, 0.83, 0.74),          # warm limewash plaster
		"panel_alt": Color(0.58, 0.30, 0.22),      # clay roof tiles
		"floor": Color(0.64, 0.60, 0.54),          # cobblestone / flagstone
		"trim": Color(0.35, 0.25, 0.17),           # dark oak half-timber beams
		"trim_dark": Color(0.44, 0.42, 0.38),      # rough fieldstone plinth
		"wood": Color(0.42, 0.29, 0.19),           # carved oak shutters & inlays
		"accent": Color(0.52, 0.36, 0.22),
		"awning": Color(0.58, 0.28, 0.20),
		"emissive": Color(1.0, 0.74, 0.34),        # warm lantern glow
		"glass": Color(0.40, 0.52, 0.56, 0.80),
		"crate": Color(0.56, 0.42, 0.28),
		"screen": Color(1.0, 0.76, 0.36),
		"beacon": Color(1.0, 0.70, 0.26),
	},
	"corridor": {
		"label": "Space Ship Corridor",
		"tex": "panel",
		"panel": Color(0.75, 0.78, 0.82),          # brushed starship deck bulkhead
		"panel_alt": Color(0.46, 0.50, 0.56),
		"floor": Color(0.52, 0.56, 0.60),          # non-slip deck plating
		"trim": Color(0.24, 0.28, 0.34),           # heavy bulkhead frame ribs
		"trim_dark": Color(0.14, 0.17, 0.22),
		"wood": Color(0.34, 0.38, 0.44),
		"accent": Color(0.31, 0.71, 0.77),         # cyan-teal deck stripe
		"awning": Color(0.30, 0.35, 0.42),
		"emissive": Color(0.36, 0.86, 0.96),       # cool starship status strip
		"glass": Color(0.24, 0.64, 0.76, 0.72),
		"crate": Color(0.56, 0.60, 0.64),
		"screen": Color(0.30, 0.88, 0.96),
		"beacon": Color(0.36, 0.88, 1.0),
	},
}

## Granular architectural detail profiles per pack (ported from Block-Kit-Idea b38a82e).
const PACK_PROFILES := {
	"frontier": {"sci_fi_door": true, "transom_door": false, "masonry_base": false, "timber_fascia": false, "glow_rib_slot": true, "divided_window": false, "window_shutters": false, "sci_fi_viewport": true, "wood_inlay": false},
	"coastal": {"sci_fi_door": false, "transom_door": true, "masonry_base": true, "timber_fascia": true, "glow_rib_slot": false, "divided_window": false, "window_shutters": false, "sci_fi_viewport": false, "wood_inlay": true},
	"office": {"sci_fi_door": false, "transom_door": true, "masonry_base": false, "timber_fascia": false, "glow_rib_slot": false, "divided_window": false, "window_shutters": false, "sci_fi_viewport": false, "wood_inlay": false},
	"brick": {"sci_fi_door": false, "transom_door": true, "masonry_base": true, "timber_fascia": false, "glow_rib_slot": false, "divided_window": true, "window_shutters": false, "sci_fi_viewport": false, "wood_inlay": false},
	"suburban": {"sci_fi_door": false, "transom_door": true, "masonry_base": true, "timber_fascia": true, "glow_rib_slot": false, "divided_window": true, "window_shutters": true, "sci_fi_viewport": false, "wood_inlay": false},
	"industrial": {"sci_fi_door": true, "transom_door": false, "masonry_base": true, "timber_fascia": false, "glow_rib_slot": true, "divided_window": true, "window_shutters": false, "sci_fi_viewport": false, "wood_inlay": false},
	"medieval": {"sci_fi_door": false, "transom_door": false, "masonry_base": true, "timber_fascia": true, "glow_rib_slot": false, "divided_window": true, "window_shutters": true, "sci_fi_viewport": false, "wood_inlay": true},
	"corridor": {"sci_fi_door": true, "transom_door": false, "masonry_base": false, "timber_fascia": false, "glow_rib_slot": true, "divided_window": false, "window_shutters": false, "sci_fi_viewport": true, "wood_inlay": false},
	"crimson": {"sci_fi_door": true, "transom_door": false, "masonry_base": false, "timber_fascia": false, "glow_rib_slot": true, "divided_window": true, "window_shutters": false, "sci_fi_viewport": true, "wood_inlay": false},
	"erani": {"sci_fi_door": true, "transom_door": true, "masonry_base": false, "timber_fascia": false, "glow_rib_slot": true, "divided_window": false, "window_shutters": false, "sci_fi_viewport": true, "wood_inlay": false},
	"freeport": {"sci_fi_door": true, "transom_door": false, "masonry_base": true, "timber_fascia": false, "glow_rib_slot": true, "divided_window": true, "window_shutters": false, "sci_fi_viewport": false, "wood_inlay": false},
	"cryo": {"sci_fi_door": true, "transom_door": false, "masonry_base": false, "timber_fascia": false, "glow_rib_slot": true, "divided_window": false, "window_shutters": false, "sci_fi_viewport": true, "wood_inlay": false},
}

static var _mat_cache: Dictionary = {}  # style_id -> Dictionary[slot_name -> StandardMaterial3D]
static var _tex_cache: Dictionary = {}  # pattern_name -> ImageTexture


## Pick an architectural style automatically for any star system / Traveller World Card across all 12 packs.
static func style_for_system(system_name: String) -> String:
	var wc := SystemLore.world_card(system_name)
	var tag_ids: Array = wc.get("tag_ids", [])
	var tl := int(wc.get("tech_level", 6))
	if tag_ids.has("ICE_HARVESTERS"):
		return "cryo"
	if tag_ids.has("CIVIC_GARDENS"):
		return "coastal"
	if tag_ids.has("PILGRIMAGE_SHRINE") or tl <= 3:
		return "medieval"
	if tag_ids.has("TERRAFORMING_RING"):
		return "suburban"
	if tag_ids.has("CORPORATE_CHARTER") or tag_ids.has("AVIONICS_HUB"):
		return "office"
	if tag_ids.has("ORBITAL_RINGYARDS") or tag_ids.has("DEBT_COLONY"):
		return "industrial"
	var meta := GalaxyNetwork.system_info(system_name)
	var fac := String(meta.get("faction", "TERRAN")).to_upper()
	match fac:
		"CRIMSON":
			return "crimson"
		"ERANI":
			return "erani"
		"FREEPORT":
			return "freeport"
		_:
			return "frontier"


static func _get_pattern_texture(pattern: String = "panel") -> ImageTexture:
	if _tex_cache.has(pattern):
		return _tex_cache[pattern] as ImageTexture
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash("outpost_tex|" + pattern))
	for y in s:
		for x in s:
			var n := rng.randf_range(-0.04, 0.04)
			var line := 0.0
			match pattern:
				"brick":
					var row := int(y / 8)
					var mortar_h := (y % 8 == 0)
					var x_off := (x + (row % 2) * 8) % 16
					var mortar_v := (x_off == 0)
					line = -0.14 if (mortar_h or mortar_v) else rng.randf_range(-0.06, 0.04)
				"clapboard":
					var slat := y % 8
					line = -0.10 if slat == 0 else (0.03 if slat == 1 else 0.0)
				"metal":
					line = -0.09 if (x % 8 == 0) else (0.04 if (x % 8 == 2) else 0.0)
				"stucco":
					line = rng.randf_range(-0.05, 0.05)
				_:
					line = -0.05 if (x == 0 or y == 0 or y == s / 2) else 0.0
			var v := clampf(0.96 + n + line, 0.72, 1.0)
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[pattern] = tex
	return tex


static func get_materials(style_id: String) -> Dictionary:
	var sid := style_id if STYLES.has(style_id) else "coastal"
	if _mat_cache.has(sid):
		return _mat_cache[sid] as Dictionary
	var pal: Dictionary = STYLES[sid]
	var panel_tex := _get_pattern_texture(String(pal.get("tex", "panel")))
	var grain := _get_pattern_texture("panel")
	var mats := {}
	for slot: String in ["panel", "panel_alt", "floor", "trim", "trim_dark", "wood", "accent", "awning", "crate"]:
		var m := StandardMaterial3D.new()
		m.albedo_color = pal[slot] as Color
		m.albedo_texture = panel_tex if slot == "panel" else grain
		m.uv1_scale = Vector3(1.0, 1.0, 1.0)
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.88 if (slot == "panel" or slot == "floor" or slot == "panel_alt") else 0.84
		m.metallic = 0.08 if (slot == "trim" or slot == "trim_dark") else 0.02
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mats[slot] = m

	var glass := StandardMaterial3D.new()
	var gcol: Color = pal["glass"] as Color
	glass.albedo_color = gcol
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.vertex_color_use_as_albedo = true
	glass.roughness = 0.24
	glass.metallic = 0.12
	mats["glass"] = glass

	for eslot: String in ["emissive", "screen", "beacon"]:
		var em := StandardMaterial3D.new()
		var ecol: Color = pal[eslot] as Color
		em.albedo_color = ecol
		em.emission_enabled = true
		em.emission = ecol
		em.emission_energy_multiplier = 1.6 if eslot == "beacon" else 1.25
		em.roughness = 0.45
		mats[eslot] = em

	_mat_cache[sid] = mats
	return mats


## Load a Block-Kit-Idea JSON file (Array of placed pieces or {"pieces": [...], "style": "..."}).
static func build_from_json(json_path: String, style_override: String = "", opts: Dictionary = {}) -> Node3D:
	var txt := FileAccess.get_file_as_string(json_path)
	if txt == "":
		push_warning("OutpostKit: empty or missing JSON: " + json_path)
		return Node3D.new()
	var parsed: Variant = JSON.parse_string(txt)
	var pieces: Array = []
	var style_id := style_override
	if parsed is Array:
		pieces = parsed as Array
	elif parsed is Dictionary:
		var pd := parsed as Dictionary
		if pd.get("pieces") is Array:
			pieces = pd["pieces"] as Array
		if style_id == "":
			style_id = String(pd.get("style", "coastal"))
	if style_id == "":
		style_id = "coastal"
	return build_from_pieces(pieces, style_id, opts)


## Build a batched Node3D from an array of placed piece dicts:
##   {"pieceId": String, "x": float, "y": float, "z": float, "rotStep": int, "mixedPack": String (opt)}
## Options:
##   "hide_trim": bool (default false) — skips corner_rib / beam_trim / strut_buttress / awning_louver
##   "collision_layer": int (default 1) — StaticBody3D collision layer
##   "build_colliders": bool (default true)
static func build_from_pieces(pieces: Array, style_id: String = "coastal", opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "OutpostKitStructure"
	var hide_trim := bool(opts.get("hide_trim", false))
	var build_colliders := bool(opts.get("build_colliders", true))
	var col_layer := int(opts.get("collision_layer", 1))
	var mixed_mode := (style_id == "mixed")

	# Batched SurfaceTools keyed by "style|slot"
	var tools: Dictionary = {}
	var mat_lookup: Dictionary = {}
	var col_boxes: Array[Dictionary] = []
	var col_ramps: Array[Dictionary] = []
	var interact_markers: Array[Dictionary] = []
	var piece_count := 0

	for raw in pieces:
		if not (raw is Dictionary):
			continue
		var p := raw as Dictionary
		var pid := String(p.get("pieceId", p.get("piece_id", "")))
		if pid == "":
			continue
		if hide_trim and (pid == "corner_rib" or pid == "beam_trim" or pid == "strut_buttress" or pid == "awning_louver"):
			continue
		var p_style := style_id
		if mixed_mode:
			var mp := String(p.get("mixedPack", p.get("style", "frontier")))
			p_style = mp if STYLES.has(mp) else "frontier"
		elif not STYLES.has(p_style):
			p_style = "coastal"

		var pos := Vector3(float(p.get("x", 0.0)), float(p.get("y", 0.0)), float(p.get("z", 0.0)))
		var rot_step := posmod(int(p.get("rotStep", p.get("rot_step", 0))), 16)
		var yaw := float(rot_step) * ROT_STEP_RAD
		var xform := Transform3D(Basis(Vector3.UP, yaw), pos)

		_emit_piece(pid, p_style, xform, tools, mat_lookup, col_boxes, col_ramps, interact_markers)
		piece_count += 1

	# Commit each material bucket into a single MeshInstance3D draw call
	var draw_calls := 0
	for key: String in tools.keys():
		var st := tools[key] as SurfaceTool
		st.generate_normals()
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Batch_" + key.replace("|", "_")
		mi.mesh = mesh
		mi.material_override = mat_lookup[key] as Material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)
		draw_calls += 1

	if build_colliders and (not col_boxes.is_empty() or not col_ramps.is_empty()):
		var sb := StaticBody3D.new()
		sb.name = "OutpostColliders"
		sb.collision_layer = col_layer
		sb.collision_mask = 0
		for cb in col_boxes:
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = cb["size"] as Vector3
			cs.shape = bs
			cs.transform = cb["xform"] as Transform3D
			sb.add_child(cs)
		for cr in col_ramps:
			var cs := CollisionShape3D.new()
			var cvx := ConvexPolygonShape3D.new()
			cvx.points = cr["points"] as PackedVector3Array
			cs.shape = cvx
			cs.transform = cr["xform"] as Transform3D
			sb.add_child(cs)
		root.add_child(sb)

	root.set_meta("piece_count", piece_count)
	root.set_meta("draw_calls", draw_calls)
	root.set_meta("style_id", style_id)
	root.set_meta("interact_markers", interact_markers)
	return root


static func _get_st(style_id: String, slot: String, tools: Dictionary, mat_lookup: Dictionary) -> SurfaceTool:
	var key := "%s|%s" % [style_id, slot]
	if tools.has(key):
		return tools[key] as SurfaceTool
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	tools[key] = st
	var mats := get_materials(style_id)
	mat_lookup[key] = mats.get(slot, mats["panel"])
	return st


## Dreamcast vertex-AO shade based on local Y inside the box/piece.
static func _ao_color(y: float, min_y: float, max_y: float, bot_str: float, top_str: float, x: float = 0.0, half_w: float = 0.0, edge_str: float = 0.0) -> Color:
	var span := maxf(0.001, max_y - min_y)
	var ty := clampf((y - min_y) / span, 0.0, 1.0)
	var bot_dark := pow(1.0 - ty, 2.5) * bot_str
	var top_dark := pow(ty, 3.0) * top_str
	var edge_dark := 0.0
	if half_w > 0.0 and edge_str > 0.0:
		edge_dark = pow(clampf(absf(x) / half_w, 0.0, 1.0), 3.0) * edge_str
	var shade := clampf(1.0 - bot_dark - top_dark - edge_dark, 0.58, 1.0)
	return Color(shade * 0.99, shade, minf(1.0, shade * 1.015), 1.0)


static func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color, cb: Color, cc: Color, cd: Color, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	st.set_color(ca); st.set_uv(ua); st.add_vertex(a)
	st.set_color(cb); st.set_uv(ub); st.add_vertex(b)
	st.set_color(cc); st.set_uv(uc); st.add_vertex(c)
	st.set_color(ca); st.set_uv(ua); st.add_vertex(a)
	st.set_color(cc); st.set_uv(uc); st.add_vertex(c)
	st.set_color(cd); st.set_uv(ud); st.add_vertex(d)


static func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	st.set_color(ca); st.set_uv(ua); st.add_vertex(a)
	st.set_color(cb); st.set_uv(ub); st.add_vertex(b)
	st.set_color(cc); st.set_uv(uc); st.add_vertex(c)


## Add an oriented box in piece-local space (transformed by piece_xform * local_xform) with baked vertex AO.
static func _add_box(st: SurfaceTool, piece_xform: Transform3D, size: Vector3, local_pos: Vector3, local_rot: Vector3 = Vector3.ZERO, bot_ao: float = 0.16, top_ao: float = 0.06, edge_ao: float = 0.0) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var local_b := Basis.from_euler(local_rot)
	var xf := piece_xform * Transform3D(local_b, local_pos)

	var v000 := xf * Vector3(-hx, -hy, -hz)
	var v100 := xf * Vector3(hx, -hy, -hz)
	var v110 := xf * Vector3(hx, hy, -hz)
	var v010 := xf * Vector3(-hx, hy, -hz)
	var v001 := xf * Vector3(-hx, -hy, hz)
	var v101 := xf * Vector3(hx, -hy, hz)
	var v111 := xf * Vector3(hx, hy, hz)
	var v011 := xf * Vector3(-hx, hy, hz)

	var cb_l := _ao_color(-hy, -hy, hy, bot_ao, top_ao, -hx, hx, edge_ao)
	var cb_r := _ao_color(-hy, -hy, hy, bot_ao, top_ao, hx, hx, edge_ao)
	var ct_l := _ao_color(hy, -hy, hy, bot_ao, top_ao, -hx, hx, edge_ao)
	var ct_r := _ao_color(hy, -hy, hy, bot_ao, top_ao, hx, hx, edge_ao)

	var ux := maxf(0.25, size.x * 0.5)
	var uy := maxf(0.25, size.y * 0.5)
	var uz := maxf(0.25, size.z * 0.5)

	# +Z front
	_add_quad(st, v001, v011, v111, v101, cb_l, ct_l, ct_r, cb_r, Vector2(0, uy), Vector2(0, 0), Vector2(ux, 0), Vector2(ux, uy))
	# -Z back
	_add_quad(st, v100, v110, v010, v000, cb_r, ct_r, ct_l, cb_l, Vector2(0, uy), Vector2(0, 0), Vector2(ux, 0), Vector2(ux, uy))
	# +X right
	_add_quad(st, v101, v111, v110, v100, cb_r, ct_r, ct_r, cb_r, Vector2(0, uy), Vector2(0, 0), Vector2(uz, 0), Vector2(uz, uy))
	# -X left
	_add_quad(st, v000, v010, v011, v001, cb_l, ct_l, ct_l, cb_l, Vector2(0, uy), Vector2(0, 0), Vector2(uz, 0), Vector2(uz, uy))
	# +Y top
	_add_quad(st, v011, v010, v110, v111, ct_l, ct_l, ct_r, ct_r, Vector2(0, uz), Vector2(0, 0), Vector2(ux, 0), Vector2(ux, uz))
	# -Y bottom
	_add_quad(st, v000, v001, v101, v100, cb_l, cb_l, cb_r, cb_r, Vector2(0, uz), Vector2(0, 0), Vector2(ux, 0), Vector2(ux, uz))


## Add an extruded right-triangle prism in XY (x in [-1, 1], y in [0, h], depth d centered on Z=0).
static func _add_gable_prism(st: SurfaceTool, piece_xform: Transform3D, w: float, h: float, d: float) -> void:
	var hx := w * 0.5
	var hz := d * 0.5
	var a0 := piece_xform * Vector3(-hx, 0.0, hz)
	var b0 := piece_xform * Vector3(hx, 0.0, hz)
	var c0 := piece_xform * Vector3(hx, h, hz)
	var a1 := piece_xform * Vector3(-hx, 0.0, -hz)
	var b1 := piece_xform * Vector3(hx, 0.0, -hz)
	var c1 := piece_xform * Vector3(hx, h, -hz)

	var c_low := _ao_color(0.0, 0.0, h, 0.22, 0.10)
	var c_hi := _ao_color(h, 0.0, h, 0.22, 0.10)

	# +Z face
	_add_tri(st, a0, c0, b0, c_low, c_hi, c_low, Vector2(0, 1), Vector2(1, 0), Vector2(1, 1))
	# -Z face
	_add_tri(st, b1, c1, a1, c_low, c_hi, c_low, Vector2(0, 1), Vector2(0, 0), Vector2(1, 1))
	# Bottom
	_add_quad(st, a1, a0, b0, b1, c_low, c_low, c_low, c_low, Vector2(0, 0), Vector2(0, 0.2), Vector2(1, 0.2), Vector2(1, 0))
	# Vertical right edge (+X)
	_add_quad(st, b0, c0, c1, b1, c_low, c_hi, c_hi, c_low, Vector2(0, 1), Vector2(0, 0), Vector2(0.2, 0), Vector2(0.2, 1))
	# Sloped 45-deg hypotenuse
	_add_quad(st, a0, a1, c1, c0, c_low, c_low, c_hi, c_hi, Vector2(0, 1), Vector2(0.2, 1), Vector2(0.2, 0), Vector2(0, 0))


## Add a 45-deg outer hip roof pyramid corner (2x2 footprint, peak at (-1, 2, -1) sloping to +X and +Z eaves).
static func _add_hip_roof(st: SurfaceTool, piece_xform: Transform3D) -> void:
	var p_peak := piece_xform * Vector3(-1.0, 2.0, -1.0)
	var p_nw := piece_xform * Vector3(-1.0, 0.0, -1.0)
	var p_ne := piece_xform * Vector3(1.0, 0.0, -1.0)
	var p_se := piece_xform * Vector3(1.0, 0.0, 1.0)
	var p_sw := piece_xform * Vector3(-1.0, 0.0, 1.0)
	var c_low := _ao_color(0.0, 0.0, 2.0, 0.20, 0.06)
	var c_hi := _ao_color(2.0, 0.0, 2.0, 0.20, 0.06)
	# Two outer 45-deg sloped faces (+Z and +X)
	_add_tri(st, p_sw, p_peak, p_se, c_low, c_hi, c_low, Vector2(0, 1), Vector2(0.5, 0), Vector2(1, 1))
	_add_tri(st, p_se, p_peak, p_ne, c_low, c_hi, c_low, Vector2(0, 1), Vector2(0.5, 0), Vector2(1, 1))
	# Two vertical inner back faces (-Z and -X)
	_add_tri(st, p_ne, p_peak, p_nw, c_low, c_hi, c_low, Vector2(0, 1), Vector2(1, 0), Vector2(1, 1))
	_add_tri(st, p_nw, p_peak, p_sw, c_low, c_hi, c_low, Vector2(0, 1), Vector2(0, 0), Vector2(1, 1))
	# Base
	_add_quad(st, p_nw, p_sw, p_se, p_ne, c_low, c_low, c_low, c_low, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))


## Add a 45-deg inner valley roof corner (2x2 footprint, high ridges along -Z and -X meeting at (+1, 0, +1) eave).
static func _add_valley_roof(st: SurfaceTool, piece_xform: Transform3D) -> void:
	var p_nw_hi := piece_xform * Vector3(-1.0, 2.0, -1.0)
	var p_ne_hi := piece_xform * Vector3(1.0, 2.0, -1.0)
	var p_sw_hi := piece_xform * Vector3(-1.0, 2.0, 1.0)
	var p_se_lo := piece_xform * Vector3(1.0, 0.0, 1.0)
	var p_nw_lo := piece_xform * Vector3(-1.0, 0.0, -1.0)
	var p_ne_lo := piece_xform * Vector3(1.0, 0.0, -1.0)
	var p_sw_lo := piece_xform * Vector3(-1.0, 0.0, 1.0)
	var c_low := _ao_color(0.0, 0.0, 2.0, 0.20, 0.06)
	var c_hi := _ao_color(2.0, 0.0, 2.0, 0.20, 0.06)
	# Two 45-deg sloped valley faces meeting at diagonal (p_nw_hi -> p_se_lo)
	_add_tri(st, p_sw_hi, p_nw_hi, p_se_lo, c_hi, c_hi, c_low, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1))
	_add_tri(st, p_nw_hi, p_ne_hi, p_se_lo, c_hi, c_hi, c_low, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1))
	# Back walls (-Z and -X)
	_add_quad(st, p_ne_lo, p_ne_hi, p_nw_hi, p_nw_lo, c_low, c_hi, c_hi, c_low, Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1))
	_add_quad(st, p_nw_lo, p_nw_hi, p_sw_hi, p_sw_lo, c_low, c_hi, c_hi, c_low, Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1))
	# Side gables (+X and +Z)
	_add_tri(st, p_se_lo, p_ne_hi, p_ne_lo, c_low, c_hi, c_low, Vector2(0, 1), Vector2(1, 0), Vector2(1, 1))
	_add_tri(st, p_sw_lo, p_sw_hi, p_se_lo, c_low, c_hi, c_low, Vector2(0, 1), Vector2(0, 0), Vector2(1, 1))


static func _add_col_box(col_boxes: Array[Dictionary], piece_xform: Transform3D, size: Vector3, local_pos: Vector3, local_rot: Vector3 = Vector3.ZERO) -> void:
	col_boxes.append({
		"size": size,
		"xform": piece_xform * Transform3D(Basis.from_euler(local_rot), local_pos),
	})


static func _emit_piece(pid: String, style_id: String, xf: Transform3D, tools: Dictionary, mat_lookup: Dictionary, col_boxes: Array[Dictionary], col_ramps: Array[Dictionary], interact_markers: Array[Dictionary]) -> void:
	var H := STORY_HEIGHT
	var prof: Dictionary = PACK_PROFILES.get(style_id, PACK_PROFILES["frontier"])
	var p_scifi_door := bool(prof.get("sci_fi_door", false))
	var p_transom := bool(prof.get("transom_door", false))
	var p_masonry := bool(prof.get("masonry_base", false))
	var p_timber := bool(prof.get("timber_fascia", false))
	var p_glow_rib := bool(prof.get("glow_rib_slot", false))
	var p_div_win := bool(prof.get("divided_window", false))
	var p_shutters := bool(prof.get("window_shutters", false))
	var p_viewport := bool(prof.get("sci_fi_viewport", false))
	var p_wood_inlay := bool(prof.get("wood_inlay", false))
	var st_panel := _get_st(style_id, "panel", tools, mat_lookup)
	var st_alt := _get_st(style_id, "panel_alt", tools, mat_lookup)
	var st_floor := _get_st(style_id, "floor", tools, mat_lookup)
	var st_trim := _get_st(style_id, "trim", tools, mat_lookup)
	var st_dark := _get_st(style_id, "trim_dark", tools, mat_lookup)
	var st_wood := _get_st(style_id, "wood", tools, mat_lookup)
	var st_accent := _get_st(style_id, "accent", tools, mat_lookup)
	var st_awning := _get_st(style_id, "awning", tools, mat_lookup)
	var st_glass := _get_st(style_id, "glass", tools, mat_lookup)
	var st_em := _get_st(style_id, "emissive", tools, mat_lookup)
	var st_crate := _get_st(style_id, "crate", tools, mat_lookup)
	var st_scr := _get_st(style_id, "screen", tools, mat_lookup)
	var st_bcn := _get_st(style_id, "beacon", tools, mat_lookup)

	match pid:
		"floor_2x2":
			_add_box(st_floor, xf, Vector3(2.0, 0.14, 2.0), Vector3(0, -0.07, 0), Vector3.ZERO, 0.16, 0.04, 0.06)
			_add_box(st_trim, xf, Vector3(2.02, 0.08, 2.02), Vector3(0, -0.18, 0), Vector3.ZERO, 0.22, 0.04)
			_add_col_box(col_boxes, xf, Vector3(2.0, 0.22, 2.0), Vector3(0, -0.11, 0))

		"half_floor":
			_add_box(st_floor, xf, Vector3(2.0, 0.14, 1.0), Vector3(0, -0.07, 0), Vector3.ZERO, 0.16, 0.04, 0.06)
			_add_box(st_trim, xf, Vector3(2.02, 0.08, 1.02), Vector3(0, -0.18, 0), Vector3.ZERO, 0.22, 0.04)
			_add_col_box(col_boxes, xf, Vector3(2.0, 0.22, 1.0), Vector3(0, -0.11, 0))

		"roof_angled":
			# Exact 45-degree pitch (2.0m rise over 2.0m run) matching Block-Kit-Idea 10bfb0e
			var slope_len := SQRT2 * 2.0 + 0.22
			var shift_fwd := 0.11
			var r_pos := Vector3(0.0, 1.0 - shift_fwd * INV_SQRT2 + 0.08 * INV_SQRT2, shift_fwd * INV_SQRT2 + 0.08 * INV_SQRT2)
			var r_xf := xf * Transform3D(Basis(Vector3.RIGHT, PI * 0.25), r_pos)
			_add_box(st_alt, r_xf, Vector3(2.02, 0.14, slope_len), Vector3(0, 0.02, 0), Vector3.ZERO, 0.12, 0.04)
			for rx in [-0.94, -0.32, 0.32, 0.94]:
				_add_box(st_trim, r_xf, Vector3(0.08, 0.075, slope_len + 0.02), Vector3(rx, 0.11, 0), Vector3.ZERO, 0.12, 0.04)
			for rz in [-0.95, 0.0, 0.95]:
				_add_box(st_wood, r_xf, Vector3(1.94, 0.10, 0.12), Vector3(0, -0.09, rz), Vector3.ZERO, 0.16, 0.04)
			_add_box(st_trim, r_xf, Vector3(2.04, 0.22, 0.10), Vector3(0, -0.02, slope_len * 0.5 + 0.02), Vector3.ZERO, 0.16, 0.04)
			# Ridge cap beam at peak (z = -0.98, y = 2.02)
			_add_box(st_trim, xf, Vector3(2.04, 0.16, 0.22), Vector3(0, 2.02, -0.98), Vector3.ZERO, 0.14, 0.04)
			_add_col_box(col_boxes, r_xf, Vector3(2.02, 0.18, slope_len), Vector3(0, 0.02, 0))

		"roof_45_hip":
			_add_hip_roof(st_alt, xf)
			# Diagonal hip ridge beam
			var hip_len := sqrt(2.0 * 2.0 + 2.0 * 2.0 + 2.0 * 2.0)
			_add_box(st_trim, xf, Vector3(0.12, 0.12, hip_len), Vector3(0.0, 1.0, 0.0), Vector3(atan2(2.0, SQRT2 * 2.0), PI * 0.25, 0.0), 0.12, 0.04)
			_add_col_box(col_boxes, xf, Vector3(2.0, 1.0, 2.0), Vector3(0, 0.5, 0))

		"roof_45_valley":
			_add_valley_roof(st_alt, xf)
			_add_col_box(col_boxes, xf, Vector3(2.0, 1.0, 2.0), Vector3(0, 0.5, 0))

		"stairs":
			# 2.0m wide x 3.75m rise x 4.0m run (bottom at z=+1.0, top at z=-3.0, y=3.75)
			var steps := 14
			var run := 4.0
			for i in steps:
				var frac := (float(i) + 0.5) / float(steps)
				var sy := frac * H
				var sz := 1.0 - frac * run
				_add_box(st_floor, xf, Vector3(1.86, 0.10, run / float(steps) + 0.06), Vector3(0, sy - 0.05, sz), Vector3.ZERO, 0.16, 0.04)
			# Side stringers & handrails
			var diag := sqrt(run * run + H * H)
			var pitch := atan2(H, run)
			for sx in [-0.94, 0.94]:
				_add_box(st_trim, xf, Vector3(0.12, 0.22, diag), Vector3(sx, H * 0.5 - 0.12, -1.0), Vector3(pitch, 0, 0), 0.18, 0.04)
				_add_box(st_wood, xf, Vector3(0.07, 0.07, diag), Vector3(sx, H * 0.5 + 0.88, -1.0), Vector3(pitch, 0, 0), 0.10, 0.04)
				for pf in [0.08, 0.5, 0.92]:
					_add_box(st_trim, xf, Vector3(0.07, 0.95, 0.07), Vector3(sx, pf * H + 0.45, 1.0 - pf * run), Vector3.ZERO, 0.16, 0.04)
			# Smooth walkable ramp collider (never catches player capsule on individual treads)
			var pts := PackedVector3Array([
				Vector3(-0.96, 0.0, 1.0), Vector3(0.96, 0.0, 1.0),
				Vector3(-0.96, H, -3.0), Vector3(0.96, H, -3.0),
				Vector3(-0.96, -0.18, 1.0), Vector3(0.96, -0.18, 1.0),
				Vector3(-0.96, H - 0.18, -3.0), Vector3(0.96, H - 0.18, -3.0),
			])
			col_ramps.append({"points": pts, "xform": xf})

		"wall_flat":
			_add_box(st_panel, xf, Vector3(2.0, H, 0.22), Vector3(0, H * 0.5, 0), Vector3.ZERO, 0.22, 0.09, 0.08)
			_add_box(st_alt if p_masonry else st_dark, xf, Vector3(2.02, 0.26 if p_masonry else 0.20, 0.25), Vector3(0, 0.13 if p_masonry else 0.10, 0), Vector3.ZERO, 0.24, 0.05)
			_add_box(st_wood if p_timber else st_accent, xf, Vector3(1.96, 0.10 if p_timber else 0.08, 0.25), Vector3(0, H - 0.28, 0), Vector3.ZERO, 0.10, 0.04)
			if p_wood_inlay:
				_add_box(st_wood, xf, Vector3(1.56, 0.62, 0.245), Vector3(0, 1.95, 0), Vector3.ZERO, 0.14, 0.05)
			_add_col_box(col_boxes, xf, Vector3(2.0, H, 0.24), Vector3(0, H * 0.5, 0))

		"wall_half":
			var hh := 1.18
			_add_box(st_panel, xf, Vector3(2.0, hh, 0.20), Vector3(0, hh * 0.5, 0), Vector3.ZERO, 0.22, 0.06, 0.06)
			_add_box(st_wood if p_timber else st_accent, xf, Vector3(2.04, 0.12, 0.26), Vector3(0, hh + 0.04, 0), Vector3.ZERO, 0.10, 0.04)
			_add_box(st_alt if p_masonry else st_dark, xf, Vector3(2.02, 0.14, 0.23), Vector3(0, 0.07, 0), Vector3.ZERO, 0.24, 0.04)
			_add_col_box(col_boxes, xf, Vector3(2.0, hh + 0.1, 0.24), Vector3(0, (hh + 0.1) * 0.5, 0))

		"wall_door":
			# Clear doorway opening: 1.24m wide x 2.55m high
			var door_h := 2.55
			var jamb_w := 0.38
			var frame_st := st_wood if p_timber else st_trim
			_add_box(st_panel, xf, Vector3(jamb_w, door_h, 0.22), Vector3(-1.0 + jamb_w * 0.5, door_h * 0.5, 0), Vector3.ZERO, 0.22, 0.06)
			_add_box(st_panel, xf, Vector3(jamb_w, door_h, 0.22), Vector3(1.0 - jamb_w * 0.5, door_h * 0.5, 0), Vector3.ZERO, 0.22, 0.06)
			var top_h := H - door_h
			_add_box(st_panel, xf, Vector3(2.0, top_h, 0.22), Vector3(0, door_h + top_h * 0.5, 0), Vector3.ZERO, 0.10, 0.10)
			_add_box(frame_st, xf, Vector3(0.08, door_h, 0.28), Vector3(-0.62, door_h * 0.5, 0), Vector3.ZERO, 0.20, 0.05)
			_add_box(frame_st, xf, Vector3(0.08, door_h, 0.28), Vector3(0.62, door_h * 0.5, 0), Vector3.ZERO, 0.20, 0.05)
			_add_box(frame_st, xf, Vector3(1.36, 0.12, 0.28), Vector3(0, door_h + 0.04, 0), Vector3.ZERO, 0.12, 0.04)
			if p_scifi_door:
				# Chamfered sci-fi airlock gussets + overhead status strip
				_add_box(st_dark, xf, Vector3(0.24, 0.24, 0.29), Vector3(-0.56, door_h - 0.12, 0), Vector3(0, 0, PI * 0.25), 0.14, 0.04)
				_add_box(st_dark, xf, Vector3(0.24, 0.24, 0.29), Vector3(0.56, door_h - 0.12, 0), Vector3(0, 0, PI * 0.25), 0.14, 0.04)
				_add_box(st_em, xf, Vector3(0.54, 0.05, 0.29), Vector3(0, door_h + 0.18, 0), Vector3.ZERO, 0.0, 0.0)
			elif p_transom:
				# Architectural glass transom panel above doorway
				_add_box(st_glass, xf, Vector3(1.18, 0.36, 0.06), Vector3(0, door_h + 0.32, 0), Vector3.ZERO, 0.06, 0.04)
				_add_box(frame_st, xf, Vector3(1.26, 0.06, 0.26), Vector3(0, door_h + 0.52, 0), Vector3.ZERO, 0.10, 0.04)
			_add_col_box(col_boxes, xf, Vector3(jamb_w, H, 0.24), Vector3(-1.0 + jamb_w * 0.5, H * 0.5, 0))
			_add_col_box(col_boxes, xf, Vector3(jamb_w, H, 0.24), Vector3(1.0 - jamb_w * 0.5, H * 0.5, 0))
			_add_col_box(col_boxes, xf, Vector3(1.24, top_h, 0.24), Vector3(0, door_h + top_h * 0.5, 0))

		"wall_window":
			var sill_h := 1.05
			var win_h := 1.65
			var head_h := H - sill_h - win_h
			var wframe_st := st_wood if p_timber else st_trim
			_add_box(st_panel, xf, Vector3(2.0, sill_h, 0.22), Vector3(0, sill_h * 0.5, 0), Vector3.ZERO, 0.24, 0.05)
			_add_box(st_panel, xf, Vector3(2.0, head_h, 0.22), Vector3(0, sill_h + win_h + head_h * 0.5, 0), Vector3.ZERO, 0.08, 0.10)
			_add_box(st_panel, xf, Vector3(0.24, win_h, 0.22), Vector3(-0.88, sill_h + win_h * 0.5, 0), Vector3.ZERO, 0.14, 0.06)
			_add_box(st_panel, xf, Vector3(0.24, win_h, 0.22), Vector3(0.88, sill_h + win_h * 0.5, 0), Vector3.ZERO, 0.14, 0.06)
			_add_box(wframe_st, xf, Vector3(1.72, 0.08, 0.28), Vector3(0, sill_h + 0.02, 0), Vector3.ZERO, 0.14, 0.04)
			_add_box(wframe_st, xf, Vector3(1.72, 0.08, 0.28), Vector3(0, sill_h + win_h - 0.02, 0), Vector3.ZERO, 0.12, 0.04)
			_add_box(wframe_st, xf, Vector3(0.06, win_h, 0.14), Vector3(0, sill_h + win_h * 0.5, 0), Vector3.ZERO, 0.12, 0.04)
			if p_div_win:
				# Traditional divided-light horizontal crossbar mullion
				_add_box(wframe_st, xf, Vector3(1.56, 0.055, 0.14), Vector3(0, sill_h + win_h * 0.5, 0), Vector3.ZERO, 0.10, 0.04)
			if p_shutters:
				# Side shutters / pilasters framing the window
				_add_box(st_wood, xf, Vector3(0.22, win_h - 0.04, 0.27), Vector3(-0.86, sill_h + win_h * 0.5, 0), Vector3.ZERO, 0.14, 0.04)
				_add_box(st_wood, xf, Vector3(0.22, win_h - 0.04, 0.27), Vector3(0.86, sill_h + win_h * 0.5, 0), Vector3.ZERO, 0.14, 0.04)
			if p_viewport:
				# Chamfered sci-fi bezel corners
				for vx in [-0.72, 0.72]:
					_add_box(st_dark, xf, Vector3(0.18, 0.18, 0.27), Vector3(vx, sill_h + win_h - 0.12, 0), Vector3(0, 0, PI * 0.25), 0.12, 0.04)
			_add_box(st_glass, xf, Vector3(1.52, win_h - 0.08, 0.05), Vector3(0, sill_h + win_h * 0.5, 0), Vector3.ZERO, 0.06, 0.04)
			_add_col_box(col_boxes, xf, Vector3(2.0, H, 0.24), Vector3(0, H * 0.5, 0))

		"wall_canted":
			# Lower armored canted plinth + upper recessed bulkhead
			_add_box(st_panel, xf, Vector3(2.0, H, 0.22), Vector3(0, H * 0.5, 0), Vector3.ZERO, 0.22, 0.09, 0.08)
			_add_box(st_dark, xf, Vector3(1.94, 1.35, 0.34), Vector3(0, 0.68, 0.04), Vector3(0.16, 0, 0), 0.24, 0.06)
			_add_box(st_wood, xf, Vector3(1.72, 0.85, 0.26), Vector3(0, 2.25, 0), Vector3.ZERO, 0.14, 0.05)
			_add_box(st_accent, xf, Vector3(1.96, 0.09, 0.28), Vector3(0, 1.42, 0.02), Vector3.ZERO, 0.10, 0.04)
			_add_col_box(col_boxes, xf, Vector3(2.0, H, 0.34), Vector3(0, H * 0.5, 0.03))

		"wall_45":
			# Exact 45-degree gable infill triangle (2.0m x 2.0m) matching Block-Kit-Idea 10bfb0e
			var gh := 2.0
			_add_gable_prism(st_panel, xf, 2.0, gh, 0.22)
			_add_box(st_alt, xf, Vector3(1.94, 0.18, 0.25), Vector3(0.03, 0.09, 0), Vector3.ZERO, 0.24, 0.06)
			_add_box(st_trim, xf, Vector3(0.09, gh, 0.25), Vector3(0.96, gh * 0.5, 0), Vector3.ZERO, 0.18, 0.06)
			_add_box(st_trim, xf, Vector3(SQRT2 * 2.0, 0.11, 0.26), Vector3(0, 1.0, 0), Vector3(0, 0, PI * 0.25), 0.12, 0.04)
			_add_box(st_wood, xf, Vector3(0.84, 0.52, 0.25), Vector3(0.46, 0.72, 0), Vector3.ZERO, 0.14, 0.06)
			_add_col_box(col_boxes, xf, Vector3(2.0, 1.0, 0.24), Vector3(0, 0.5, 0))

		"corner_rib":
			var ph := H + 0.08
			_add_box(st_wood if p_timber else st_trim, xf, Vector3(0.28, ph, 0.28), Vector3(0, ph * 0.5 - 0.04, 0), Vector3.ZERO, 0.20, 0.06)
			_add_box(st_alt if p_masonry else st_dark, xf, Vector3(0.34, 0.22, 0.34), Vector3(0, 0.11, 0), Vector3.ZERO, 0.24, 0.04)
			_add_box(st_accent, xf, Vector3(0.31, 0.08, 0.31), Vector3(0, H - 0.18, 0), Vector3.ZERO, 0.08, 0.04)
			if p_glow_rib:
				_add_box(st_em, xf, Vector3(0.05, 0.65, 0.30), Vector3(0, H * 0.58, 0), Vector3.ZERO, 0.0, 0.0)
			_add_col_box(col_boxes, xf, Vector3(0.32, H, 0.32), Vector3(0, H * 0.5, 0))

		"beam_trim":
			_add_box(st_wood if p_timber else st_trim, xf, Vector3(2.08, 0.24, 0.30), Vector3(0, 0, 0), Vector3.ZERO, 0.16, 0.04)
			_add_box(st_accent, xf, Vector3(2.04, 0.06, 0.32), Vector3(0, -0.05, 0), Vector3.ZERO, 0.08, 0.04)

		"strut_buttress":
			_add_box(st_trim, xf, Vector3(0.30, H * 0.96, 0.58), Vector3(0, H * 0.45, 0.26), Vector3(-0.14, 0, 0), 0.22, 0.06)
			_add_box(st_dark, xf, Vector3(0.36, 0.28, 0.78), Vector3(0, 0.14, 0.34), Vector3.ZERO, 0.24, 0.04)
			_add_col_box(col_boxes, xf, Vector3(0.36, H * 0.9, 0.70), Vector3(0, H * 0.45, 0.30))

		"awning_louver":
			var a_xf := xf * Transform3D(Basis(Vector3.RIGHT, 0.26), Vector3(0, 0, 0.62))
			for i in 5:
				var lz := -0.48 + float(i) * 0.24
				_add_box(st_awning, a_xf, Vector3(1.96, 0.045, 0.18), Vector3(0, 0, lz), Vector3.ZERO, 0.12, 0.04)
			for sx in [-0.96, 0.96]:
				_add_box(st_trim, a_xf, Vector3(0.08, 0.10, 1.24), Vector3(sx, -0.02, 0), Vector3.ZERO, 0.14, 0.04)

		"prop_crate":
			_add_box(st_crate, xf, Vector3(0.84, 0.76, 0.84), Vector3(0, 0.38, 0), Vector3.ZERO, 0.22, 0.05)
			_add_box(st_trim, xf, Vector3(0.88, 0.08, 0.88), Vector3(0, 0.74, 0), Vector3.ZERO, 0.10, 0.04)
			_add_box(st_accent, xf, Vector3(0.86, 0.09, 0.14), Vector3(0, 0.40, 0.36), Vector3.ZERO, 0.10, 0.04)
			_add_col_box(col_boxes, xf, Vector3(0.86, 0.78, 0.86), Vector3(0, 0.39, 0))

		"prop_terminal":
			_add_box(st_trim, xf, Vector3(0.68, 1.05, 0.48), Vector3(0, 0.525, 0), Vector3.ZERO, 0.22, 0.05)
			_add_box(st_dark, xf, Vector3(0.64, 0.56, 0.16), Vector3(0, 1.32, -0.06), Vector3(-0.18, 0, 0), 0.14, 0.04)
			_add_box(st_scr, xf, Vector3(0.54, 0.44, 0.04), Vector3(0, 1.32, 0.03), Vector3(-0.18, 0, 0), 0.0, 0.0)
			_add_col_box(col_boxes, xf, Vector3(0.70, 1.55, 0.52), Vector3(0, 0.775, 0))
			interact_markers.append({"kind": "terminal", "pos": xf.origin, "yaw": xf.basis.get_euler().y})

		"prop_beacon":
			_add_box(st_dark, xf, Vector3(0.46, 0.24, 0.46), Vector3(0, 0.12, 0), Vector3.ZERO, 0.24, 0.04)
			_add_box(st_trim, xf, Vector3(0.28, 0.56, 0.28), Vector3(0, 0.52, 0), Vector3.ZERO, 0.18, 0.04)
			_add_box(st_bcn, xf, Vector3(0.24, 0.22, 0.24), Vector3(0, 0.90, 0), Vector3.ZERO, 0.0, 0.0)
			_add_box(st_trim, xf, Vector3(0.32, 0.08, 0.32), Vector3(0, 1.05, 0), Vector3.ZERO, 0.10, 0.04)
			_add_col_box(col_boxes, xf, Vector3(0.46, 1.10, 0.46), Vector3(0, 0.55, 0))
