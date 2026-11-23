class_name SolarSystem
extends Node3D

## The base Sol system as a component: the Sun, eight planets, Saturn's rings and orbit lines.
## Built once under whatever node adds it. The Sun sits at this node's origin. Callers position the node;
## it does not follow any sector or camera. See SolarBodies for scale and SunRules for heat and arrival.

var sun_radius: float = SolarBodies.SUN_R_M
var _pivots: Dictionary = {}  # name -> orbit pivot Node3D
var _spins: Array[Node3D] = []
var _built := false


func _ready() -> void:
	build()


## Build the Sun and planets. Safe to call once; later calls do nothing.
func build() -> void:
	if _built:
		return
	_built = true
	_build_sun()
	for b: Dictionary in SolarBodies.BODIES:
		_build_body(b)


## Move the planets along their orbits. `days` is the elapsed time in days, the same for everyone.
func set_time_days(days: float) -> void:
	for b: Dictionary in SolarBodies.BODIES:
		var pivot: Node3D = _pivots.get(b["name"])
		if pivot != null:
			pivot.rotation.y = TAU * days / float(b["period_d"])


## Spin the bodies on their axes. Call every frame with the frame time.
func spin(delta: float) -> void:
	for s: Node3D in _spins:
		s.rotate_y(0.2 * delta)


func _build_sun() -> void:
	var sun := MeshInstance3D.new()
	sun.name = "Sun"
	var mesh := SphereMesh.new()
	mesh.radius = sun_radius
	mesh.height = sun_radius * 2.0
	mesh.radial_segments = 48
	mesh.rings = 24
	sun.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(SolarBodies.TEX_DIR + "2k_sun.jpg")
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission_texture = mat.albedo_texture
	mat.emission_energy_multiplier = 1.4
	sun.material_override = mat
	add_child(sun)

	var light := OmniLight3D.new()
	light.name = "SunLight"
	light.omni_range = 4000000.0
	light.light_energy = 2.0
	light.omni_attenuation = 0.0
	light.shadow_enabled = false
	sun.add_child(light)


func _build_body(b: Dictionary) -> void:
	var pivot := Node3D.new()
	pivot.name = "%sOrbit" % b["name"]
	add_child(pivot)
	_pivots[b["name"]] = pivot

	var orbit_r := SolarBodies.orbit_m(b)
	_draw_orbit(orbit_r)

	var body := Node3D.new()
	body.name = str(b["name"])
	var r := SolarBodies.radius_m(b)
	var sphere := SphereMesh.new()
	sphere.radius = r
	sphere.height = r * 2.0
	sphere.radial_segments = 32
	sphere.rings = 16
	body.position = Vector3(orbit_r, 0.0, 0.0)

	# Spin is on a child so the axial tilt holds while the body turns.
	var spin_node := Node3D.new()
	spin_node.name = "Spin"
	spin_node.rotation.z = deg_to_rad(float(b["tilt_deg"]))
	body.add_child(spin_node)
	var mesh_holder := MeshInstance3D.new()
	mesh_holder.mesh = sphere
	mesh_holder.material_override = _body_material(b)
	spin_node.add_child(mesh_holder)
	_spins.append(spin_node)

	pivot.add_child(body)

	if b.get("rings", false):
		spin_node.add_child(_build_rings(r))


func _body_material(b: Dictionary) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(SolarBodies.TEX_DIR + str(b["tex"]))
	mat.roughness = 0.9 if b["kind"] == "rock" else 0.6
	mat.metallic = 0.0
	return mat


func _build_rings(body_r: float) -> MeshInstance3D:
	var inner := body_r * SolarBodies.RING_INNER_R
	var outer := body_r * SolarBodies.RING_OUTER_R
	var segs := 128
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var v00 := Vector3(cos(a0) * inner, 0.0, sin(a0) * inner)
		var v01 := Vector3(cos(a0) * outer, 0.0, sin(a0) * outer)
		var v10 := Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
		var v11 := Vector3(cos(a1) * outer, 0.0, sin(a1) * outer)
		# UV.x runs inner (0) -> outer (1) across the ring strip texture.
		for v: Array in [[v00, 0.0], [v01, 1.0], [v10, 0.0], [v01, 1.0], [v11, 1.0], [v10, 0.0]]:
			st.set_uv(Vector2(v[1], 0.5))
			st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.name = "SaturnRings"
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(SolarBodies.TEX_DIR + "2k_saturn_ring_alpha.png")
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	return mi


func _draw_orbit(radius: float) -> void:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in 129:
		var a := TAU * float(i) / 128.0
		im.surface_add_vertex(Vector3(cos(a) * radius, 0.0, sin(a) * radius))
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.4, 0.55, 0.8, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	add_child(mi)
