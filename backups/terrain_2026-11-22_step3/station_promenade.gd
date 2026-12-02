class_name StationPromenade
extends Node3D

const HERO_SHIP_GLB := preload("res://assets/models/hero_ship.glb")
const HERO_BUILDINGS_GLB := preload("res://assets/models/station_hero_buildings.glb")

@export var palette: PaletteResource = preload("res://resources/palette_station_a.tres")

var world_env: WorldEnvironment

var _mat_concrete: ShaderMaterial
var _mat_trim: ShaderMaterial
var _mat_accent: ShaderMaterial
var _mat_overhang: ShaderMaterial
var _mat_water: ShaderMaterial
var _mat_kiosk_body: ShaderMaterial
var _mat_kiosk_glow: ShaderMaterial
var _mat_ship_hull: ShaderMaterial


func _ready() -> void:
	_init_materials()
	_build_concourse()
	apply_palette(palette)


func _init_materials() -> void:
	var concrete_tex := PS2MaterialLib.make_grid_texture(
		Color(0.95, 0.95, 0.95), Color(0.76, 0.78, 0.84), 128, 32
	)
	var water_tex := PS2MaterialLib.make_water_texture(
		Color(0.85, 0.96, 1.0), Color(1.0, 1.0, 1.0), 128
	)
	var hull_tex := PS2MaterialLib.make_panel_texture(
		Color(0.92, 0.94, 0.96), Color(0.58, 0.62, 0.72), Color(0.40, 0.44, 0.56)
	)

	_mat_concrete = PS2MaterialLib.make_material(Color.WHITE, concrete_tex, Vector2(10, 10))
	_mat_trim = PS2MaterialLib.make_material(Color.WHITE)
	_mat_accent = PS2MaterialLib.make_material(Color.WHITE)
	_mat_overhang = PS2MaterialLib.make_material(Color.WHITE, concrete_tex, Vector2(4, 2))
	_mat_water = PS2MaterialLib.make_material(Color.WHITE, water_tex, Vector2(4, 4), Color(0.1, 0.4, 0.45), 0.18)
	_mat_kiosk_body = PS2MaterialLib.make_material(Color.WHITE)
	_mat_kiosk_glow = PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.WHITE, 1.8)
	_mat_ship_hull = PS2MaterialLib.make_material(Color(0.92, 0.94, 0.98), hull_tex, Vector2(3, 5))


func _build_concourse() -> void:
	# Main concrete apron (44m wide x 52m long)
	_add_box("ConcreteApron", Vector3(0.0, -0.25, 0.0), Vector3(44.0, 0.5, 52.0), _mat_concrete)

	# Landing Pad markings on +Z side (where the 5-story ship parks)
	_add_box("PadBorder_N", Vector3(-6.0, 0.02, 10.0), Vector3(14.0, 0.04, 0.45), _mat_accent, false)
	_add_box("PadBorder_S", Vector3(-6.0, 0.02, 24.0), Vector3(14.0, 0.04, 0.45), _mat_accent, false)
	_add_box("PadBorder_W", Vector3(-13.0, 0.02, 17.0), Vector3(0.45, 0.04, 14.0), _mat_accent, false)
	_add_box("PadBorder_E", Vector3(1.0, 0.02, 17.0), Vector3(0.45, 0.04, 14.0), _mat_accent, false)

	# Parked 5-story Hero Ship on the landing pad (Blender GLB)
	var parked_ship := HERO_SHIP_GLB.instantiate()
	parked_ship.name = "ParkedHeroShip"
	parked_ship.position = Vector3(-6.0, 0.0, 17.0)
	add_child(parked_ship)

	# Turquoise reflecting pool / water feature
	_add_box("PoolRim_N", Vector3(9.0, 0.25, -4.0), Vector3(14.0, 0.5, 0.6), _mat_overhang)
	_add_box("PoolRim_S", Vector3(9.0, 0.25, 10.0), Vector3(14.0, 0.5, 0.6), _mat_overhang)
	_add_box("PoolRim_W", Vector3(2.3, 0.25, 3.0), Vector3(0.6, 0.5, 14.0), _mat_overhang)
	_add_box("PoolRim_E", Vector3(15.7, 0.25, 3.0), Vector3(0.6, 0.5, 14.0), _mat_overhang)
	_add_box("WaterSurface", Vector3(9.0, 0.14, 3.0), Vector3(13.0, 0.1, 13.4), _mat_water, false)

	# Geometric Nagai architectural overhang & colonnade casting sharp hard shadows
	_add_box("OverhangRoof", Vector3(0.0, 6.2, -13.0), Vector3(36.0, 0.7, 12.0), _mat_overhang)
	for px: float in [-15.0, -5.0, 5.0, 15.0]:
		_add_box("ColonnadePillar_%d" % int(px), Vector3(px, 3.1, -8.0), Vector3(1.1, 6.2, 1.1), _mat_overhang)
		_add_box("ColonnadePillarBack_%d" % int(px), Vector3(px, 3.1, -18.0), Vector3(1.1, 6.2, 1.1), _mat_overhang)
	_add_box("ConcourseBackdropWall", Vector3(0.0, 4.2, -21.0), Vector3(44.0, 8.4, 1.2), _mat_trim)
	_add_box("ConcourseAccentBand", Vector3(0.0, 6.8, -20.3), Vector3(42.0, 0.8, 0.2), _mat_accent, false)

	# Blender Hero Buildings: Commodities Kiosk (center), Control Tower (+X), Nagai Pavilion (-X)
	var hero_buildings := HERO_BUILDINGS_GLB.instantiate()
	hero_buildings.name = "StationHeroBuildings"
	hero_buildings.position = Vector3(0.0, 0.0, -7.5)
	add_child(hero_buildings)

	var kiosk_label := Label3D.new()
	kiosk_label.name = "KioskSign"
	kiosk_label.text = "COMMODITIES"
	kiosk_label.position = Vector3(0.0, 4.0, -5.2)
	kiosk_label.font_size = 54
	kiosk_label.outline_size = 8
	kiosk_label.modulate = Color(1.0, 1.0, 1.0)
	add_child(kiosk_label)

	# Perimeter low seawall / parapet
	_add_box("Parapet_W", Vector3(-21.5, 0.65, 0.0), Vector3(1.0, 1.3, 52.0), _mat_overhang)
	_add_box("Parapet_E", Vector3(21.5, 0.65, 0.0), Vector3(1.0, 1.3, 52.0), _mat_overhang)
	_add_box("Parapet_S", Vector3(0.0, 0.65, 25.5), Vector3(44.0, 1.3, 1.0), _mat_overhang)


func apply_palette(p: PaletteResource) -> void:
	if p == null:
		return
	palette = p
	var mats := [
		_mat_concrete, _mat_trim, _mat_accent, _mat_overhang,
		_mat_water, _mat_kiosk_body, _mat_kiosk_glow, _mat_ship_hull
	]
	for m in mats:
		if m != null:
			m.set_shader_parameter("shadow_tint", p.shadow_tint)

	if _mat_concrete != null:
		_mat_concrete.set_shader_parameter("albedo_color", p.primary_concrete)
		_mat_trim.set_shader_parameter("albedo_color", p.secondary_trim)
		_mat_accent.set_shader_parameter("albedo_color", p.accent_color)
		_mat_overhang.set_shader_parameter("albedo_color", p.overhang_color)
		_mat_water.set_shader_parameter("albedo_color", p.water_color)
		_mat_water.set_shader_parameter("emission_color", p.water_color * 0.45)
		_mat_kiosk_body.set_shader_parameter("albedo_color", p.kiosk_body_color)
		_mat_kiosk_glow.set_shader_parameter("albedo_color", p.kiosk_glow_color)
		_mat_kiosk_glow.set_shader_parameter("emission_color", p.kiosk_glow_color)

	if world_env != null and world_env.environment != null:
		var env := world_env.environment
		env.ambient_light_color = p.ambient_indigo
		if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
			sky_mat.sky_top_color = p.sky_top_color
			sky_mat.sky_horizon_color = p.sky_horizon_color
			sky_mat.ground_horizon_color = p.sky_horizon_color


func _add_box(node_name: String, pos: Vector3, size: Vector3, mat: Material, with_collision: bool = true) -> Node3D:
	var root: Node3D
	if with_collision:
		var sb := StaticBody3D.new()
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		sb.add_child(col)
		root = sb
	else:
		root = Node3D.new()

	root.name = node_name
	root.position = pos

	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	root.add_child(mi)
	add_child(root)
	return root
