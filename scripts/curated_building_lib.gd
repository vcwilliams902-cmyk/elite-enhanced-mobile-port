class_name CuratedBuildingLib
extends RefCounted

## Curated GTA-3 / San Andreas / Persona 3 / Frutiger Aero Blender building library.
## Loads our 12 Blender-crafted PS2 buildings (assets/models/buildings/Bldg_*.glb),
## automatically upgrades every surface to Godot's anime/PS2 shader (ps2_nagai.gdshader)
## while preserving all SBS photo textures and neon emission, and lays out curated
## walkable street blocks around station stops for each StationTheme.Style.

const MODEL_PATHS := {
	"spacer_bar":          "res://assets/models/buildings/Bldg_SpacerBar_Corner.glb",
	"mahjong_parlor":      "res://assets/models/buildings/Bldg_MahjongParlor.glb",
	"frutiger_atrium":     "res://assets/models/buildings/Bldg_FrutigerAtrium.glb",
	"apartment_tower":     "res://assets/models/buildings/Bldg_ApartmentTower.glb",
	"konbini":             "res://assets/models/buildings/Bldg_KonbiniShop.glb",
	"akiba_pencil":        "res://assets/models/buildings/Bldg_AkibaPencil.glb",
	"paulownia_arcade":    "res://assets/models/buildings/Bldg_PaulowniaArcade.glb",
	"coalition_civic":     "res://assets/models/buildings/Bldg_CoalitionCivic.glb",
	"nyc_brownstone":      "res://assets/models/buildings/Bldg_NYC_Brownstone.glb",
	"nyc_artdeco":         "res://assets/models/buildings/Bldg_NYC_ArtDecoTower.glb",
	"brutalist_foundry":   "res://assets/models/buildings/Bldg_BrutalistFoundry.glb",
	"industrial_dive_bar": "res://assets/models/buildings/Bldg_IndustrialDiveBar.glb",
}

static var _scene_cache: Dictionary = {}


static func clear_caches() -> void:
	_scene_cache.clear()


static func _get_scene(key: String) -> PackedScene:
	if _scene_cache.has(key):
		return _scene_cache[key] as PackedScene
	var path: String = MODEL_PATHS.get(key, "")
	if path == "" or not ResourceLoader.exists(path):
		return null
	var sc := load(path) as PackedScene
	_scene_cache[key] = sc
	return sc


## Upgrade all StandardMaterial3D surfaces on a Blender GLB to the anime/PS2 shader (ps2_nagai.gdshader),
## preserving SBS photo textures, tint colors, and neon emission.
static func apply_anime_ps2_shader(root: Node, shadow_tint: Color = Color(0.24, 0.30, 0.44)) -> void:
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null:
			var sc := mi.mesh.get_surface_count()
			for si in range(sc):
				var src := mi.get_active_material(si)
				if src is StandardMaterial3D:
					var sm := src as StandardMaterial3D
					var col := sm.albedo_color
					var tex := sm.albedo_texture
					var em := sm.emission if sm.emission_enabled else Color.BLACK
					var em_str := sm.emission_energy_multiplier if sm.emission_enabled else 0.0
					var ps2 := PS2MaterialLib.make_material(col, tex, Vector2.ONE, em, em_str, shadow_tint)
					ps2.set_shader_parameter("shadow_floor", 0.44)
					ps2.set_shader_parameter("cylinder_radial_light", 0.35)
					mi.set_surface_override_material(si, ps2)
	for child in root.get_children():
		apply_anime_ps2_shader(child, shadow_tint)


## Instantiate one curated Blender building with anime/PS2 shading and optional static collision.
static func spawn_building(key: String, add_collision: bool = true, shadow_tint: Color = Color(0.24, 0.30, 0.44)) -> Node3D:
	var sc := _get_scene(key)
	if sc == null:
		return null
	var inst := sc.instantiate() as Node3D
	if inst == null:
		return null
	inst.name = "Curated_%s" % key
	apply_anime_ps2_shader(inst, shadow_tint)
	if add_collision:
		_add_static_collision(inst)
	return inst


static func _add_static_collision(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			mi.create_trimesh_collision()
	for child in node.get_children():
		_add_static_collision(child)


## Build a curated GTA-3 / Persona 3 / Akihabara street block right around a station stop's hub_xform.
## Coordinates are in hub_xform local space (x = East/West along cylinder arc, y = Up, z = North/South along axis).
## Note: Blender front (-Y) exports to glTF (+Z), so rot_y = 0 faces +Z, PI faces -Z, PI/2 faces +X, -PI/2 faces -X.
static func build_curated_stop_street(
	parent: Node3D,
	hub_xform: Transform3D,
	style: int = StationTheme.Style.FRUTIGER_TOKYO
) -> Node3D:
	var street_root := Node3D.new()
	street_root.name = "CuratedStopDistrict"
	street_root.transform = hub_xform
	parent.add_child(street_root)

	var shadow_tint := Color(0.24, 0.30, 0.44)
	var layout: Array[Dictionary] = []

	match style:
		StationTheme.Style.COMMERCIAL_NEON:
			shadow_tint = Color(0.14, 0.16, 0.28)
			layout = [
				# West Avenue (facing +X toward plaza)
				{"key": "nyc_brownstone",  "pos": Vector3(-56.0, 0.0, -34.0), "rot_y":  PI * 0.5},
				{"key": "akiba_pencil",    "pos": Vector3(-54.0, 0.0, -16.0), "rot_y":  PI * 0.5},
				{"key": "nyc_artdeco",     "pos": Vector3(-58.0, 0.0,   4.0), "rot_y":  PI * 0.5},
				{"key": "spacer_bar",      "pos": Vector3(-55.0, 0.0,  26.0), "rot_y":  PI * 0.5},
				# East Avenue (facing -X toward plaza)
				{"key": "mahjong_parlor",  "pos": Vector3( 54.0, 0.0, -30.0), "rot_y": -PI * 0.5},
				{"key": "nyc_artdeco",     "pos": Vector3( 58.0, 0.0,  -8.0), "rot_y": -PI * 0.5},
				{"key": "konbini",         "pos": Vector3( 54.0, 0.0,  14.0), "rot_y": -PI * 0.5},
				{"key": "nyc_brownstone",  "pos": Vector3( 56.0, 0.0,  34.0), "rot_y": -PI * 0.5},
				# South Commercial Strip (facing +Z toward plaza)
				{"key": "akiba_pencil",    "pos": Vector3(-28.0, 0.0, -56.0), "rot_y":  0.0},
				{"key": "coalition_civic", "pos": Vector3(  0.0, 0.0, -58.0), "rot_y":  0.0},
				{"key": "akiba_pencil",    "pos": Vector3( 28.0, 0.0, -56.0), "rot_y":  0.0},
			]
		StationTheme.Style.INDUSTRIAL_FOUNDRY:
			shadow_tint = Color(0.16, 0.14, 0.12)
			layout = [
				{"key": "brutalist_foundry",   "pos": Vector3(-54.0, 0.0, -24.0), "rot_y":  PI * 0.5},
				{"key": "industrial_dive_bar", "pos": Vector3(-52.0, 0.0,   4.0), "rot_y":  PI * 0.5},
				{"key": "brutalist_foundry",   "pos": Vector3(-54.0, 0.0,  30.0), "rot_y":  PI * 0.5},
				{"key": "brutalist_foundry",   "pos": Vector3( 54.0, 0.0, -20.0), "rot_y": -PI * 0.5},
				{"key": "industrial_dive_bar", "pos": Vector3( 52.0, 0.0,  12.0), "rot_y": -PI * 0.5},
				{"key": "brutalist_foundry",   "pos": Vector3(  0.0, 0.0, -56.0), "rot_y":  0.0},
			]
		_:
			# FRUTIGER_TOKYO: Paulownia Mall + Frutiger Aero Aquarium Atrium + Akihabara Neon + Spacer Bar + Apartments
			shadow_tint = Color(0.24, 0.34, 0.50)
			layout = [
				# West Promenade Strip (facing +X into the plaza)
				{"key": "spacer_bar",       "pos": Vector3(-54.0, 0.0, -28.0), "rot_y":  PI * 0.5},
				{"key": "mahjong_parlor",   "pos": Vector3(-54.0, 0.0,  -8.0), "rot_y":  PI * 0.5},
				{"key": "akiba_pencil",     "pos": Vector3(-53.0, 0.0,  10.0), "rot_y":  PI * 0.5},
				{"key": "apartment_tower",  "pos": Vector3(-56.0, 0.0,  30.0), "rot_y":  PI * 0.5},
				# East Waterfront Gallery (facing -X into the plaza)
				{"key": "frutiger_atrium",  "pos": Vector3( 56.0, 0.0, -22.0), "rot_y": -PI * 0.5},
				{"key": "konbini",          "pos": Vector3( 54.0, 0.0,   2.0), "rot_y": -PI * 0.5},
				{"key": "paulownia_arcade", "pos": Vector3( 55.0, 0.0,  26.0), "rot_y": -PI * 0.5},
				# South Plaza Anchor Row (facing +Z toward the bay & sky)
				{"key": "paulownia_arcade", "pos": Vector3(-26.0, 0.0, -54.0), "rot_y":  0.0},
				{"key": "coalition_civic",  "pos": Vector3(  0.0, 0.0, -56.0), "rot_y":  0.0},
				{"key": "apartment_tower",  "pos": Vector3( 28.0, 0.0, -54.0), "rot_y":  0.0},
			]

	# Paved PS2 cobblestone/plaza apron linking the curated street buildings cleanly to the central hub
	var apron_tex_path := "res://assets/textures/SBS Textures/SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Tile/Photoreal_Tile_05-512x512.png"
	var apron_tex: Texture2D = load(apron_tex_path) as Texture2D if ResourceLoader.exists(apron_tex_path) else null
	var apron_col := Color(0.76, 0.78, 0.80) if style == StationTheme.Style.FRUTIGER_TOKYO else (Color(0.32, 0.34, 0.38) if style == StationTheme.Style.COMMERCIAL_NEON else Color(0.36, 0.35, 0.34))
	var apron_mat := PS2MaterialLib.make_material(apron_col, apron_tex, Vector2(28.0, 28.0), Color.BLACK, 0.0, shadow_tint)
	var apron_mi := MeshInstance3D.new()
	apron_mi.name = "CuratedStreetApron"
	var bm := BoxMesh.new()
	bm.size = Vector3(132.0, 0.4, 128.0)
	apron_mi.mesh = bm
	apron_mi.position = Vector3(0.0, -0.22, -4.0)
	apron_mi.material_override = apron_mat
	apron_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	street_root.add_child(apron_mi)
	apron_mi.create_trimesh_collision()

	for idx in range(layout.size()):
		var item: Dictionary = layout[idx]
		var inst := spawn_building(String(item["key"]), true, shadow_tint)
		if inst == null:
			continue
		inst.name = "Curated_%s_%d" % [String(item["key"]), idx]
		inst.position = item["pos"] as Vector3
		inst.rotation.y = float(item["rot_y"])
		street_root.add_child(inst)

	return street_root
