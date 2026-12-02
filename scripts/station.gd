class_name ONeillStation
extends Node3D

@export var station_scale: float = 100.0
@export var seed_value: int = 42
@export var station_name: String = "Pacifica Station"
@export var palette: PaletteResource = preload("res://resources/palette_station_a.tres")
@export var rpm: float = 0.5
@export var spin_enabled: bool = true
## Inside OrbitalStationExterior the hull already exists, so only the habitat is built.
@export var embedded: bool = false
var interior_style: int = StationTheme.Style.FRUTIGER_TOKYO

const HULL_SCENE := preload("res://assets/models/b5_oneill.glb")

var hull_pivot: Node3D
var cw_pivot: Node3D
var obstacles: Array = []
var promenade_stations: Array = []
var parked_ship: Node3D
var ship_upgrades: Dictionary = {}
var ship_interior_refs: Dictionary = {}
## Where the player's ship stands when docked: origin of the docked ship, +Y off the deck, +Z away from the plaza.
var pad_marker: Marker3D
var gangway: BoardingGangway  # null when the old procedural hub is in use
var rail_hook: Dictionary = {}  # promenade train hook ("xform" in hull_pivot space), for the JET ORBITAL transit
var city_boxes: Array[PackedFloat32Array] = []
var heightmap: StationHeightmap
var _walk_bodies: Array[StaticBody3D] = []
var _fore_cap_open: bool = false
var _parked_ship_hidden: bool = false
var _walk_collision_enabled: bool = true
var promenade_spawn_local: Transform3D = Transform3D.IDENTITY


func _ready() -> void:
	if not embedded and get_parent() == get_tree().current_scene:
		return  # ONeillPromenade.tscn opened on its own hands over to SpacePlayground, so do not build it twice
	hull_pivot = Node3D.new()
	hull_pivot.name = "HullPivot"
	add_child(hull_pivot)

	cw_pivot = Node3D.new()
	cw_pivot.name = "CounterweightPivot"
	add_child(cw_pivot)

	if not embedded:
		_build_hull()

	_build_interior_style(interior_style)


func _build_interior_style(style: int) -> void:
	interior_style = style
	var result := InteriorGen.build_interior(
		hull_pivot,
		InteriorGen.SurfaceKind.CYLINDER,
		35.6,
		-132.0,
		122.0,
		seed_value,
		station_scale,
		station_name,
		palette,
		style
	)
	obstacles = result["obstacles"]
	promenade_stations = result.get("stations", [])
	parked_ship = result.get("parked_ship", null)
	ship_upgrades = result.get("ship_upgrades", {})
	ship_interior_refs = result.get("ship_interior_refs", {})
	city_boxes = result.get("city_boxes", city_boxes)
	heightmap = result["heightmap"]
	gangway = result.get("gangway", null)
	rail_hook = result.get("rail_hook", {})
	promenade_spawn_local = result.get("spawn_xform", Transform3D.IDENTITY)
	if parked_ship != null:
		_build_pad_marker()


## Regenerate the station interior live for a new StationTheme.Style (FRUTIGER_TOKYO / COMMERCIAL_NEON / INDUSTRIAL_FOUNDRY).
func rebuild_interior(new_style: int, new_station_name: String = "") -> void:
	if new_station_name != "":
		station_name = new_station_name
	# Preserve the JET ORBITAL promenade train car (owned by TransitLine) across live interior rebuilds.
	var saved_car: Node3D = hull_pivot.find_child("JetOrbitalCar_Promenade", true, false) as Node3D
	var saved_car_xf := Transform3D.IDENTITY
	if saved_car != null and saved_car.get_parent() != null:
		saved_car_xf = saved_car.transform
		saved_car.get_parent().remove_child(saved_car)
	for child in hull_pivot.get_children():
		hull_pivot.remove_child(child)
		child.queue_free()
	_walk_bodies.clear()
	_build_interior_style(new_style)
	if saved_car != null:
		var new_rail := hull_pivot.get_node_or_null("StationRail")
		if new_rail != null:
			new_rail.add_child(saved_car)
			saved_car.transform = saved_car_xf
		else:
			hull_pivot.add_child(saved_car)
			saved_car.transform = saved_car_xf
	if _parked_ship_hidden:
		hide_parked_ship()
	if _fore_cap_open:
		open_fore_cap()
	if not _walk_collision_enabled:
		set_walk_collision(false)


func _build_hull() -> void:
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
			strip_interior_shell(mi)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.create_trimesh_collision()
		for sub in child.get_children():
			if sub is MeshInstance3D:
				(sub as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glb.queue_free()


func _build_pad_marker() -> void:
	pad_marker = Marker3D.new()
	pad_marker.name = "PadMarker"
	if parked_ship.name == "ParkedStarterShip":
		var ship_xf := parked_ship.transform
		if parked_ship.get_parent() != null and parked_ship.get_parent() != hull_pivot:
			ship_xf = (parked_ship.get_parent() as Node3D).transform * ship_xf
		pad_marker.transform = ship_xf
		hull_pivot.add_child(pad_marker)
		return
	var up := Vector3(-cos(InteriorGen.PROM_U_CENTER), -sin(InteriorGen.PROM_U_CENTER), 0.0)
	var ship_in_hull := parked_ship.position
	if parked_ship.get_parent() != null and parked_ship.get_parent() != hull_pivot:
		ship_in_hull = (parked_ship.get_parent() as Node3D).transform * parked_ship.position
	pad_marker.transform = Transform3D(Basis(up.cross(Vector3.BACK), up, Vector3.BACK), ship_in_hull)
	hull_pivot.add_child(pad_marker)


## The flyable ship stands on the pad when docked, so the model built for the promenade alone is hidden when flying.
func hide_parked_ship() -> void:
	_parked_ship_hidden = true
	if parked_ship != null:
		parked_ship.visible = false
		parked_ship.process_mode = Node.PROCESS_MODE_DISABLED


func show_parked_ship() -> void:
	_parked_ship_hidden = false
	if parked_ship != null:
		parked_ship.visible = true
		parked_ship.process_mode = Node.PROCESS_MODE_INHERIT


## Swap the parked walkable ship on the Starport Plaza pad when the player switches hulls (e.g., Linnet -> Beowulf).
func sync_parked_ship_hull(hull_id: String) -> void:
	if parked_ship == null or not is_instance_valid(parked_ship) or parked_ship.name != "ParkedStarterShip":
		return
	var target := hull_id if hull_id != "" else ShipHulls.STARTER
	if String(parked_ship.get_meta("hull_id", "")) == target:
		return
	var parent_node := parked_ship.get_parent() as Node3D
	if parent_node == null:
		return
	var saved_xf := parked_ship.transform
	var new_ship := StarportPlazaHub.build_parked_ship_for_hull(target, 0.85)
	if new_ship == null:
		return
	new_ship.name = "ParkedStarterShip"
	new_ship.transform = saved_xf
	parent_node.remove_child(parked_ship)
	parked_ship.queue_free()
	parent_node.add_child(new_ship)
	parked_ship = new_ship
	if _parked_ship_hidden:
		hide_parked_ship()
	if not _walk_collision_enabled:
		set_walk_collision(false)
	# Update the ship_helm interactable to match the new hull's bridge seat.
	if parked_ship.has_meta("helm_pos"):
		var ship_to_hull := parked_ship.transform
		if parent_node != hull_pivot:
			ship_to_hull = parent_node.transform * ship_to_hull
		var helm_local: Vector3 = parked_ship.get_meta("helm_pos")
		for st: Dictionary in promenade_stations:
			if String(st.get("id", "")) == "ship_helm":
				st["local_pos"] = ship_to_hull * helm_local
				break


## Open the fore end cap so ships can see and fly through to the funnel and the mail slot.
func open_fore_cap() -> void:
	_fore_cap_open = true
	var haze := hull_pivot.get_node_or_null("ForeEndcapHaze") as MeshInstance3D
	if haze != null:
		(haze.material_override as ShaderMaterial).set_shader_parameter("inner_hole_norm", 0.78)


## Walking collision is only in the physics world while someone can walk here. In flight the whole station
## moves past the ship every tick, and moving hundreds of static bodies would be wasted work.
func set_walk_collision(enabled: bool) -> void:
	_walk_collision_enabled = enabled
	if _walk_bodies.is_empty():
		_collect_bodies(hull_pivot)
	for b in _walk_bodies:
		b.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED


func _collect_bodies(node: Node) -> void:
	if node == parked_ship:
		return
	if node is StaticBody3D:
		_walk_bodies.append(node as StaticBody3D)
	for child in node.get_children():
		_collect_bodies(child)


static func strip_interior_shell(node: Node) -> void:
	var mi := node as MeshInstance3D
	if mi == null:
		return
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
	if ship_interior_refs.has("cargo_slots") and parked_ship != null:
		StarportPlazaHub.sync_cargo_crates(parked_ship, ship_interior_refs["cargo_slots"])
	else:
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
	if promenade_spawn_local != Transform3D.IDENTITY:
		return hull_pivot.global_transform * promenade_spawn_local
	# 14 m south of the hub centre: the atrium by the main entrance, clear of the lounge in the middle
	var pose := promenade_world_pose(InteriorGen.PROM_U_CENTER, InteriorGen.PROM_Z_CENTER - 0.14, 0.15)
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
