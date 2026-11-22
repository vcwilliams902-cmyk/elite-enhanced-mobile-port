class_name NagaiTraffic
extends Node3D

## Animated Netronaut hover-traffic along the Starport Ring Road and Axial Shuto
## Expressway, plus shared Dreamcast vehicle styling for parked pad craft.

const VEHICLE_SCENES := {
	"sedan": preload("res://assets/models/vehicles/sedan.glb"),
	"coupe": preload("res://assets/models/vehicles/coupe.glb"),
	"taxi": preload("res://assets/models/vehicles/taxi.glb"),
	"van": preload("res://assets/models/vehicles/van.glb"),
	"pickup": preload("res://assets/models/vehicles/pickup.glb"),
	"speeder": preload("res://assets/models/vehicles/speeder.glb"),
	"skimmer": preload("res://assets/models/vehicles/skimmer.glb"),
	"motorcycle": preload("res://assets/models/vehicles/motorcycle.glb"),
	"limo": preload("res://assets/models/vehicles/limo.glb"),
	"bus": preload("res://assets/models/vehicles/bus.glb"),
	"shuttle": preload("res://assets/models/vehicles/shuttle.glb"),
	"hauler": preload("res://assets/models/vehicles/hauler.glb"),
}

const VEHICLE_SHADOW_SIZES := {
	"motorcycle": Vector2(1.4, 3.0),
	"bus": Vector2(3.2, 12.2),
	"shuttle": Vector2(3.6, 9.6),
	"hauler": Vector2(3.4, 11.8),
	"limo": Vector2(2.6, 7.2),
	"van": Vector2(2.8, 6.0),
	"pickup": Vector2(2.7, 5.8),
}

var radius_m: float = 3560.0
var prom_u: float = -PI * 0.5
var prom_z_m: float = 6800.0
var scale_factor: float = 100.0

var _ring_cars: Array[Dictionary] = []
var _axial_cars: Array[Dictionary] = []
var _time_acc: float = 0.0
var _roads: StationRoads
var _shadow_mm: MultiMesh


static func create(
	p_radius_m: float,
	p_prom_u: float,
	p_prom_z_m: float,
	p_scale_factor: float,
	seed_val: int,
	p_roads: StationRoads
) -> NagaiTraffic:
	var node := NagaiTraffic.new()
	node.name = "NagaiHoverTraffic"
	node.radius_m = p_radius_m
	node.prom_u = p_prom_u
	node.prom_z_m = p_prom_z_m
	node.scale_factor = p_scale_factor
	node._roads = p_roads
	node._setup(seed_val)
	return node


static func make_shared_vehicle_materials(shadow_tint: Color = Color(0.20, 0.28, 0.56)) -> Dictionary:
	return {
		"Windows": PS2MaterialLib.make_material(Color(0.08, 0.22, 0.30), null, Vector2.ONE, Color(0.14, 0.42, 0.58), 0.16, shadow_tint, false, 0.0, 0.85),
		"HeadLights": PS2MaterialLib.make_material(Color(1.0, 0.95, 0.78), null, Vector2.ONE, Color(1.0, 0.95, 0.78), 1.6, shadow_tint),
		"TailLights": PS2MaterialLib.make_material(Color(1.0, 0.20, 0.18), null, Vector2.ONE, Color(1.0, 0.20, 0.18), 1.5, shadow_tint),
		"Trim": PS2MaterialLib.make_material(Color(0.18, 0.22, 0.30), null, Vector2.ONE, Color.BLACK, 0.0, shadow_tint, false, 0.0, 0.35, false, true),
		"Thrusters": PS2MaterialLib.make_material(Color(0.28, 0.88, 1.0), null, Vector2.ONE, Color(0.28, 0.88, 1.0), 1.5, shadow_tint),
	}


static func style_vehicle_instance(node: Node, shell_mat: Material, shared_mats: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var orig := mi.get_active_material(si)
				var mi_name: String = String(mi.name)
				var mname: String = orig.resource_name if orig != null else mi_name
				if mname == "Shell" or mi_name == "Shell":
					mi.set_surface_override_material(si, shell_mat)
				elif shared_mats.has(mname):
					mi.set_surface_override_material(si, shared_mats[mname])
				elif shared_mats.has(mi_name):
					mi.set_surface_override_material(si, shared_mats[mi_name])
	for child in node.get_children():
		style_vehicle_instance(child, shell_mat, shared_mats)


func _setup(seed_val: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 808

	var shell_colors := [
		Color(0.95, 0.92, 0.84), # Syd Mead ivory
		Color(0.16, 0.38, 0.78), # Coalition cobalt
		Color(0.94, 0.72, 0.16), # Taxi gold
		Color(0.86, 0.34, 0.24), # Coral terracotta
		Color(0.24, 0.78, 0.88), # Dreamcast cyan
		Color(0.36, 0.74, 0.56), # Mint
		Color(0.84, 0.54, 0.22), # Burnt ochre
	]
	var shadow_tint := Color(0.20, 0.28, 0.56)
	var shared_mats := make_shared_vehicle_materials(shadow_tint)
	var shell_mats: Array[Material] = []
	for col in shell_colors:
		shell_mats.append(PS2MaterialLib.make_material(col, null, Vector2.ONE, Color.BLACK, 0.0, shadow_tint, false, 0.0, 0.28, false, true))
	var taxi_mat: Material = shell_mats[2]

	var ring_mix := ["sedan", "coupe", "taxi", "van", "pickup", "speeder", "skimmer", "motorcycle", "limo", "bus"]
	var axial_mix := ["speeder", "skimmer", "shuttle", "coupe", "sedan", "van", "limo", "bus"]

	var ring_count := 24
	var axial_count := 12
	for i in range(ring_count):
		var lane := i & 1
		var r_lane := 109.2 if lane == 0 else 114.8
		var speed := (0.14 if lane == 0 else -0.16) * rng.randf_range(0.88, 1.12)
		var kind: String = ring_mix[(i + rng.randi_range(0, 2)) % ring_mix.size()]
		var scene: PackedScene = VEHICLE_SCENES[kind]
		var inst := scene.instantiate() as Node3D
		inst.name = "RingVehicle_%d_%s" % [i, kind]
		var s_mat: Material = taxi_mat if kind == "taxi" else shell_mats[i % shell_mats.size()]
		style_vehicle_instance(inst, s_mat, shared_mats)
		add_child(inst)
		var sh_sz: Vector2 = VEHICLE_SHADOW_SIZES.get(kind, Vector2(2.6, 5.4))
		_ring_cars.append({
			"node": inst,
			"theta": TAU * float(i) / float(ring_count) + rng.randf_range(-0.08, 0.08),
			"r_lane": r_lane,
			"speed": speed,
			"h_m": 160.75,
			"sh_sz": sh_sz,
		})

	var z0 := _roads.axial_start().y + 60.0
	var z1 := _roads.axial_end().y - 60.0
	for i in range(axial_count):
		var lane := i & 1
		var kind: String = axial_mix[(i + rng.randi_range(0, 2)) % axial_mix.size()]
		var scene: PackedScene = VEHICLE_SCENES[kind]
		var inst := scene.instantiate() as Node3D
		inst.name = "AxialVehicle_%d_%s" % [i, kind]
		var s_mat: Material = shell_mats[(i + 1) % shell_mats.size()]
		style_vehicle_instance(inst, s_mat, shared_mats)
		add_child(inst)
		var sh_sz: Vector2 = VEHICLE_SHADOW_SIZES.get(kind, Vector2(2.6, 5.4))
		_axial_cars.append({
			"node": inst,
			"z": lerpf(z0, z1, float(i) / float(axial_count)),
			"z0": z0,
			"z1": z1,
			"du_m": -3.2 if lane == 0 else 3.2,
			"speed": 52.0 if lane == 0 else -56.0,
			"sh_sz": sh_sz,
		})

	# Grounded blob shadow MultiMesh beneath every vehicle
	_shadow_mm = MultiMesh.new()
	_shadow_mm.transform_format = MultiMesh.TRANSFORM_3D
	_shadow_mm.use_colors = true
	_shadow_mm.mesh = GlowHaloLib.make_xz_quad_mesh()
	_shadow_mm.instance_count = ring_count + axial_count
	for i in range(ring_count):
		_shadow_mm.set_instance_color(i, Color(1.0, 1.0, 1.0, 0.52))
	for i in range(axial_count):
		_shadow_mm.set_instance_color(ring_count + i, Color(1.0, 1.0, 1.0, 0.46))

	var sh_mat := ShaderMaterial.new()
	sh_mat.shader = GlowHaloLib.BLOB_SHADER
	var sh_mmi := MultiMeshInstance3D.new()
	sh_mmi.name = "TrafficBlobShadows"
	sh_mmi.multimesh = _shadow_mm
	sh_mmi.material_override = sh_mat
	sh_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sh_mmi)

	_update_transforms(0.0)


func _process(delta: float) -> void:
	_time_acc += delta
	_update_transforms(delta)


func _update_transforms(delta: float) -> void:
	var idx := 0
	for car in _ring_cars:
		car["theta"] = fmod(float(car["theta"]) + float(car["speed"]) * delta + TAU, TAU)
		var th: float = car["theta"]
		var r_lane: float = car["r_lane"]
		var h_m: float = car["h_m"] + 0.08 * sin(_time_acc * 3.5 + float(idx))
		var r_cyl := radius_m - h_m
		var u := prom_u + sin(th) * r_lane / r_cyl
		var z := prom_z_m + cos(th) * r_lane
		var pos := Vector3(r_cyl * cos(u), r_cyl * sin(u), z)
		var up := Vector3(-cos(u), -sin(u), 0.0).normalized()
		var tang := Vector3(-sin(u), cos(u), 0.0).normalized()
		var dir_sign := 1.0 if float(car["speed"]) >= 0.0 else -1.0
		var fwd := (tang * (cos(th) * dir_sign) + Vector3.BACK * (-sin(th) * dir_sign)).normalized()
		var bz := -fwd
		var bx := up.cross(bz).normalized()
		var v_node: Node3D = car["node"]
		v_node.transform = Transform3D(Basis(bx, up, bz), pos)
		if _shadow_mm != null:
			var sh_sz: Vector2 = car["sh_sz"]
			var r_sh := radius_m - 160.37
			var sh_pos := Vector3(r_sh * cos(u), r_sh * sin(u), z)
			_shadow_mm.set_instance_transform(idx, Transform3D(Basis(bx * sh_sz.x, up, bz * sh_sz.y), sh_pos))
		idx += 1

	var u_ax := prom_u + 0.19
	for car in _axial_cars:
		var z := float(car["z"]) + float(car["speed"]) * delta
		var z0: float = car["z0"]
		var z1: float = car["z1"]
		if z > z1:
			z = z0
		elif z < z0:
			z = z1
		car["z"] = z
		var deck := _roads.axial_height(z)
		var h_m := deck + 0.55 + 0.07 * sin(_time_acc * 3.2 + float(idx))
		var r_cyl := radius_m - h_m
		var u := u_ax + float(car["du_m"]) / r_cyl
		var pos := Vector3(r_cyl * cos(u), r_cyl * sin(u), z)
		var up := Vector3(-cos(u), -sin(u), 0.0).normalized()
		var rise := _roads.axial_height(z + 12.0) - _roads.axial_height(z - 12.0)
		var fwd := (Vector3.BACK * 24.0 + up * rise).normalized()
		if float(car["speed"]) < 0.0:
			fwd = -fwd
		up = (up - fwd * up.dot(fwd)).normalized()
		var bz := -fwd
		var bx := up.cross(bz).normalized()
		var v_node: Node3D = car["node"]
		v_node.transform = Transform3D(Basis(bx, up, bz), pos)
		if _shadow_mm != null:
			var sh_sz: Vector2 = car["sh_sz"]
			var r_sh := radius_m - deck - 0.08
			var sh_pos := Vector3(r_sh * cos(u), r_sh * sin(u), z)
			_shadow_mm.set_instance_transform(idx, Transform3D(Basis(bx * sh_sz.x, up, bz * sh_sz.y), sh_pos))
		idx += 1
