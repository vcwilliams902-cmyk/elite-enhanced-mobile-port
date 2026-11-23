class_name SolarSystem
extends Node3D

## Draws a star system around a ship that stays at this node's origin: Sol (SolarBodies) unless build() is given
## another system from StarSystems.describe. Bodies keep their true size and place. The camera only draws so far, so a body further off is drawn as a copy that is nearer and smaller
## by the same amount, which looks exactly the same. Close up the copy and the real body are one and the same.

## Anything nearer than this is drawn where it is. Everything else ends up between here and SHELL_M.
const REAL_M := 170000.0  # all of Earth and the station, while the ship is near the station
const SHELL_M := 235000.0       # inside the cameras' far plane (250 km)
const GLINT_ANGLE := 0.017      # rad, how wide a glint looks
const GLINT_FULL_DEG := 0.12    # a disc smaller than this shows a full glint
const GLINT_NONE_DEG := 0.60    # a disc larger than this shows none

const PLANET_SHADER := preload("res://shaders/planet.gdshader")
const RING_SHADER := preload("res://shaders/planet_rings.gdshader")
const GLINT_SHADER := preload("res://shaders/planet_glint.gdshader")

var sun_radius: float = SolarBodies.SUN_R_M
## The system's star first, then its bodies in order. Each: name, star (bool), def, r, pos (Vec3D, system frame with
## the star at the origin), rel (Vector3 from the ship, world axes, true distance), dist, and the nodes.
var bodies: Array[Dictionary] = []
## StarSystems.describe() of what is drawn. "name" is the starmap name ("Sol", "Wolf 359", ...).
var system: Dictionary = {}
var _built := false


func _ready() -> void:
	build()


## Build the star and its bodies (Sol when `def` is empty). Safe to call once; later calls do nothing.
func build(def: Dictionary = {}) -> void:
	if _built:
		return
	_built = true
	system = def if not def.is_empty() else StarSystems.describe(StarSystems.HOME)
	var star: Dictionary = system["star"]
	sun_radius = float(star["radius_m"])
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 96
	sphere.rings = 48
	_add_body(star, sun_radius, sphere, _star_material(star["color"]), true)
	for b: Dictionary in system["bodies"]:
		if bool(b.get("star", false)):
			_add_body(b, SolarBodies.radius_m(b), sphere, _star_material(b["color"]), true)
			continue
		var mat := ShaderMaterial.new()
		mat.shader = PLANET_SHADER
		mat.set_shader_parameter("tex", load(SolarBodies.TEX_DIR + str(b["tex"])))
		_add_body(b, SolarBodies.radius_m(b), sphere, mat)
	set_time_days(0.0)


## Throw away what is drawn and build another system.
func rebuild(def: Dictionary) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	bodies.clear()
	_built = false
	build(def)


## Name of the system's main star as it appears in `bodies` ("Sun" in Sol).
func star_name() -> String:
	return String(bodies[0]["name"])


func _star_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(SolarBodies.TEX_DIR + "2k_sun.jpg")
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


## Move the planets along their orbits. `days` after J2000, the same for everyone.
func set_time_days(days: float) -> void:
	for e: Dictionary in bodies:
		e["pos"] = Vec3D.new() if e == bodies[0] else SolarBodies.position(e["def"], days)


## Spin the bodies on their axes. Call every frame with the frame time.
func spin(delta: float) -> void:
	for e: Dictionary in bodies:
		(e["spin"] as Node3D).rotate_object_local(Vector3.UP, 0.01 * delta)


## Work out where everything is from the ship. `to_world`: Sol axes to world axes.
func locate(ship_pos: Vec3D, to_world: Basis) -> void:
	for e: Dictionary in bodies:
		var rel := (e["pos"] as Vec3D).minus(ship_pos)
		e["rel"] = to_world * rel
		e["dist"] = rel.length()


## Draw everything as seen from the ship (call locate first). `earth_extent`: the furthest point of anything that
## shares Earth's drawing scale (the station). Returns that scale.
func draw_view(to_world: Basis, earth_extent: float = 0.0) -> float:
	var earth_scale := 1.0
	for e: Dictionary in bodies:
		var dist: float = e["dist"]
		var r: float = e["r"]
		var extent := visible_extent(dist, r, bool(e["rings"]))
		if e["name"] == "Earth":
			extent = maxf(extent, earth_extent)
		var s := render_scale(extent)
		if e["name"] == "Earth":
			earth_scale = s
		var at: Vector3 = e["rel"] * s
		(e["root"] as Node3D).transform = Transform3D(to_world.scaled(Vector3.ONE * (r * s)), at)
		if not e["star"]:
			var p := e["pos"] as Vec3D
			var sun_dir := (to_world * Vector3(-p.x, -p.y, -p.z)).normalized()
			(e["mat"] as ShaderMaterial).set_shader_parameter("sun_dir", sun_dir)
			if e["ring_mat"] != null:
				(e["ring_mat"] as ShaderMaterial).set_shader_parameter("sun_dir", sun_dir)
		var glint := e["glint"] as MeshInstance3D
		var strength := glint_strength(rad_to_deg(2.0 * r / maxf(dist, r)))
		glint.visible = strength > 0.01
		if glint.visible:
			glint.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * (at.length() * GLINT_ANGLE)), at)
			(glint.material_override as ShaderMaterial).set_shader_parameter("strength", strength)
	return earth_scale


func body(body_name: String) -> Dictionary:
	for e: Dictionary in bodies:
		if e["name"] == body_name:
			return e
	return {}


## The furthest part of a body that can be seen: its horizon, or the far side of its rings.
static func visible_extent(dist: float, r: float, rings: bool) -> float:
	if rings:
		return dist + r * SolarBodies.RING_OUTER_R
	return sqrt(maxf(0.0, dist * dist - r * r))


## How much nearer and smaller to draw something that reaches this far. Nearer things always end up nearer.
static func render_scale(extent: float) -> float:
	if extent <= REAL_M:
		return 1.0
	return (REAL_M + (SHELL_M - REAL_M) * (1.0 - REAL_M / extent)) / extent


static func glint_strength(disc_deg: float) -> float:
	return 1.0 - smoothstep(GLINT_FULL_DEG, GLINT_NONE_DEG, disc_deg)


func _add_body(b: Dictionary, r: float, sphere: Mesh, mat: Material, is_star: bool = false) -> void:
	var root := Node3D.new()
	root.name = str(b["name"])
	add_child(root)
	# Spin is on a child so the axial tilt holds while the body turns.
	var spin_node := Node3D.new()
	spin_node.name = "Spin"
	spin_node.rotation.z = deg_to_rad(float(b["tilt_deg"]))
	root.add_child(spin_node)
	var mesh := MeshInstance3D.new()
	mesh.mesh = sphere
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spin_node.add_child(mesh)
	var ring_mat: ShaderMaterial = null
	if b.get("rings", false):
		ring_mat = ShaderMaterial.new()
		ring_mat.shader = RING_SHADER
		ring_mat.set_shader_parameter("tex", load(SolarBodies.TEX_DIR + "2k_saturn_ring_alpha.png"))
		var rings := _build_rings()
		rings.material_override = ring_mat
		spin_node.add_child(rings)

	var glint := MeshInstance3D.new()
	glint.name = "%sGlint" % b["name"]
	glint.mesh = GlowHaloLib.make_xy_quad_mesh()
	var gm := ShaderMaterial.new()
	gm.shader = GLINT_SHADER
	gm.set_shader_parameter("tint", b["glint"])
	glint.material_override = gm
	glint.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	glint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glint)

	bodies.append({"name": str(b["name"]), "star": is_star, "def": b, "r": r, "rings": bool(b.get("rings", false)), "pos": Vec3D.new(),
		"rel": Vector3.ZERO, "dist": 0.0, "root": root, "spin": spin_node, "mat": mat, "ring_mat": ring_mat, "glint": glint})


## In units of the planet's radius.
func _build_rings() -> MeshInstance3D:
	var inner := SolarBodies.RING_INNER_R
	var outer := SolarBodies.RING_OUTER_R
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
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
