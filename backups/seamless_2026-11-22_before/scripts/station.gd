class_name ONeillStation
extends Node3D

@export var station_scale: float = 100.0
@export var seed_value: int = 42
@export var station_name: String = "Lave Orbital"
@export var palette: PaletteResource = preload("res://resources/palette_station_a.tres")
@export var rpm: float = 0.5
@export var spin_enabled: bool = true

const HULL_SCENE := preload("res://assets/models/b5_oneill.glb")

var hull_pivot: Node3D
var cw_pivot: Node3D
var obstacles: Array = []
var promenade_stations: Array = []
var parked_ship: Node3D
var ship_upgrades: Dictionary = {}
var ship_interior_refs: Dictionary = {}


func _ready() -> void:
	hull_pivot = Node3D.new()
	hull_pivot.name = "HullPivot"
	add_child(hull_pivot)

	cw_pivot = Node3D.new()
	cw_pivot.name = "CounterweightPivot"
	add_child(cw_pivot)

	var glb := HULL_SCENE.instantiate()
	for child in glb.get_children():
		glb.remove_child(child)
		# b5_oneill.glb is modeled with its cylinder axis along +Y; rotate +90 deg around X to align with InteriorGen's Z axis.
		child.rotation.x = PI * 0.5
		if child.name.contains("Counterweight"):
			child.scale = Vector3.ONE * station_scale
			cw_pivot.add_child(child)
		else:
			# Push outer cylinder shell slightly outside NagaiTerrain and strip B5_InteriorShell so 20-sided chords never poke through.
			child.scale = Vector3(station_scale * 1.03, station_scale, station_scale * 1.03)
			hull_pivot.add_child(child)
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			_strip_interior_shell_surface(mi)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.create_trimesh_collision()
		for sub in child.get_children():
			if sub is MeshInstance3D:
				(sub as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glb.queue_free()

	var result := InteriorGen.build_interior(
		hull_pivot,
		InteriorGen.SurfaceKind.CYLINDER,
		35.6,
		-132.0,
		122.0,
		seed_value,
		station_scale,
		station_name,
		palette
	)
	obstacles = result["obstacles"]
	promenade_stations = result.get("stations", [])
	parked_ship = result.get("parked_ship", null)
	ship_upgrades = result.get("ship_upgrades", {})
	ship_interior_refs = result.get("ship_interior_refs", {})


func _strip_interior_shell_surface(mi: MeshInstance3D) -> void:
	var src_mesh := mi.mesh as ArrayMesh
	if src_mesh == null:
		return
	var sc := src_mesh.get_surface_count()
	var has_shell := false
	for si in range(sc):
		var mat := src_mesh.surface_get_material(si)
		if mat != null and "B5_InteriorShell" in mat.resource_name:
			has_shell = true
			break
	if not has_shell:
		return
	var filtered := ArrayMesh.new()
	for si in range(sc):
		var mat := src_mesh.surface_get_material(si)
		if mat != null and "B5_InteriorShell" in mat.resource_name:
			continue
		var arrays := src_mesh.surface_get_arrays(si)
		var prim: Mesh.PrimitiveType = src_mesh.surface_get_primitive_type(si)
		filtered.add_surface_from_arrays(prim, arrays)
		var new_idx := filtered.get_surface_count() - 1
		if mat != null:
			filtered.surface_set_material(new_idx, mat)
	mi.mesh = filtered


func set_ship_upgrade_visible(upgrade_key: String, is_visible: bool) -> void:
	if not ship_upgrades.has(upgrade_key):
		return
	var grp := ship_upgrades[upgrade_key] as Node3D
	if grp != null:
		grp.visible = is_visible


func update_ship_systems(hull_ratio: float, shield_ratio: float, cargo_dict: Dictionary) -> void:
	HeroShipBuilder.update_ship_systems(ship_interior_refs, hull_ratio, shield_ratio, cargo_dict)


func _process(delta: float) -> void:
	var holo := ship_interior_refs.get("holo_starmap", null) as Node3D
	if holo != null and is_instance_valid(holo):
		holo.rotate_y(delta * 0.45)


func _physics_process(delta: float) -> void:
	if not spin_enabled:
		return
	var omega := (rpm * TAU) / 60.0
	hull_pivot.rotate_z(omega * delta)
	cw_pivot.rotate_z(-omega * delta)


func get_promenade_spawn_transform() -> Transform3D:
	var pose := promenade_world_pose(InteriorGen.PROM_U_CENTER, InteriorGen.PROM_Z_CENTER - 0.09, 0.15)
	var pos: Vector3 = pose["pos"]
	var up_dir: Vector3 = pose["up"]
	var right_dir: Vector3 = pose["right"]
	var fwd_z: Vector3 = pose["fwd_z"]
	# Face +Z toward the parked Hero Ship on the landing pad
	var basis := Basis(-right_dir, up_dir, -fwd_z)
	return Transform3D(basis, pos)


func promenade_world_pose(u: float, z: float, eye_height_m: float) -> Dictionary:
	var uc := clampf(u, InteriorGen.PROM_U_CENTER - InteriorGen.PROM_U_HALF + 0.001,
		InteriorGen.PROM_U_CENTER + InteriorGen.PROM_U_HALF - 0.001)
	var zc := clampf(z, InteriorGen.PROM_Z_CENTER - InteriorGen.PROM_Z_HALF + 0.03,
		InteriorGen.PROM_Z_CENTER + InteriorGen.PROM_Z_HALF - 0.03)
	var deck_h := 1.612 + eye_height_m / station_scale
	var local_pos := InteriorGen.map_point(
		InteriorGen.SurfaceKind.CYLINDER, 35.6, uc, zc, deck_h, station_scale
	)
	var local_up := Vector3(-cos(uc), -sin(uc), 0.0)
	var local_right := Vector3(-sin(uc), cos(uc), 0.0)
	var xf := hull_pivot.global_transform
	return {
		"pos": xf * local_pos,
		"up": (xf.basis * local_up).normalized(),
		"right": (xf.basis * local_right).normalized(),
		"fwd_z": (xf.basis * Vector3.BACK).normalized(),
		"u": uc,
		"z": zc,
	}
