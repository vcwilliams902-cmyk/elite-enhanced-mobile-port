class_name SolarSystem
extends Node3D

## Draws a star system around a ship that stays at this node's origin: Sol (SolarBodies) unless build() is given
## another system from StarSystems.describe. Bodies keep their true size and place. The camera only draws so far, so a body further off is drawn as a copy that is nearer and smaller
## by the same amount, which looks exactly the same. Close up the copy and the real body are one and the same.

## Anything nearer than this is drawn where it is. Everything else ends up between here and SHELL_M.
const REAL_M := 620000.0  # all of Earth and the station stay 1:1 while the ship is near the station
const SHELL_M := 760000.0       # inside the cameras' far plane (800 km)
const GLINT_ANGLE := 0.017      # rad, how wide a glint looks
const GLINT_FULL_DEG := 0.12    # a disc smaller than this shows a full glint
const GLINT_NONE_DEG := 0.60    # a disc larger than this shows none

const PLANET_SHADER := preload("res://shaders/planet.gdshader")
const RING_SHADER := preload("res://shaders/planet_rings.gdshader")
const GLINT_SHADER := preload("res://shaders/planet_glint.gdshader")
const COMET_TAIL_SHADER := preload("res://shaders/comet_tail.gdshader")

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
		if b.has("tint"):
			var c: Color = b["tint"]
			mat.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
		if float(b.get("atmo_strength", 0.0)) > 0.0:
			var ac: Color = b.get("atmo", Color(0.32, 0.64, 1.0))
			mat.set_shader_parameter("atmo_color", Vector3(ac.r, ac.g, ac.b))
			mat.set_shader_parameter("atmo_strength", float(b["atmo_strength"]))
		if float(b.get("foliage_strength", 0.0)) > 0.0:
			var fc: Color = b.get("foliage_color", Color(0.11, 0.26, 0.11))
			mat.set_shader_parameter("foliage_color", Vector3(fc.r, fc.g, fc.b))
			mat.set_shader_parameter("foliage_strength", float(b["foliage_strength"]))
		if b.has("uv_offset"):
			mat.set_shader_parameter("uv_offset", float(b["uv_offset"]))
		if b.has("uv_flip_y"):
			mat.set_shader_parameter("uv_flip_y", float(b["uv_flip_y"]))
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
	var body_defs: Array = system.get("bodies", SolarBodies.BODIES)
	for e: Dictionary in bodies:
		e["pos"] = Vec3D.new() if e == bodies[0] else SolarBodies.position(e["def"], days, body_defs)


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
	var body_extents: Array[float] = []
	var extent_by_name: Dictionary = {}
	body_extents.resize(bodies.size())
	for i in bodies.size():
		var e: Dictionary = bodies[i]
		var extent := visible_extent(e["dist"], e["r"], bool(e["rings"]), float(e.get("ring_outer_r", SolarBodies.RING_OUTER_R)))
		if e["name"] == "Earth":
			extent = maxf(extent, earth_extent)
		body_extents[i] = extent
		extent_by_name[e["name"]] = extent

	var earth_scale := 1.0
	for i in bodies.size():
		var e: Dictionary = bodies[i]
		var dist: float = e["dist"]
		var r: float = e["r"]
		var extent := body_extents[i]
		var parent_name := String((e["def"] as Dictionary).get("parent", ""))
		if parent_name != "":
			var p_ext := float(extent_by_name.get(parent_name, 0.0))
			if p_ext > REAL_M:
				# Share the parent's compressed scale smoothly with no REAL_M cutoff so moons
				# inside or near a giant's ring system always depth-sort cleanly against it.
				extent = maxf(extent, p_ext)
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
			var tail_node: Node3D = e.get("comet_tail", null)
			if tail_node != null:
				var away := -sun_dir
				var up := Vector3.UP if absf(away.y) < 0.92 else Vector3.RIGHT
				var side := up.cross(away).normalized()
				var ortho_up := away.cross(side).normalized()
				var tail_basis := Basis(side, ortho_up, away).scaled(Vector3.ONE * s)
				tail_node.transform = Transform3D(tail_basis, at)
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
static func visible_extent(dist: float, r: float, rings: bool, ring_outer: float = SolarBodies.RING_OUTER_R) -> float:
	if rings:
		return dist + r * ring_outer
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
	var ring_outer := SolarBodies.ring_outer_r(b)
	if b.get("rings", false):
		ring_mat = ShaderMaterial.new()
		ring_mat.shader = RING_SHADER
		ring_mat.set_shader_parameter("tex", load(SolarBodies.TEX_DIR + String(b.get("ring_tex", "2k_saturn_ring_alpha.png"))))
		if b.has("ring_tint"):
			var rt: Color = b["ring_tint"]
			ring_mat.set_shader_parameter("tint", Vector3(rt.r, rt.g, rt.b))
		if b.has("ring_alpha"):
			ring_mat.set_shader_parameter("alpha_scale", float(b["ring_alpha"]))
		var rings := _build_rings(SolarBodies.ring_inner_r(b), ring_outer, str(b["name"]))
		rings.material_override = ring_mat
		spin_node.add_child(rings)

	var comet_tail: Node3D = null
	if String(b.get("kind", "")) == "comet":
		comet_tail = _build_comet_tail(b)
		add_child(comet_tail)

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

	bodies.append({"name": str(b["name"]), "star": is_star, "def": b, "r": r, "rings": bool(b.get("rings", false)),
		"ring_outer_r": ring_outer, "pos": Vec3D.new(), "rel": Vector3.ZERO, "dist": 0.0, "root": root,
		"spin": spin_node, "mat": mat, "ring_mat": ring_mat, "comet_tail": comet_tail, "glint": glint})


## In units of the planet's radius.
func _build_rings(inner: float = SolarBodies.RING_INNER_R, outer: float = SolarBodies.RING_OUTER_R, body_name: String = "Saturn") -> MeshInstance3D:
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
	mi.name = "%sRings" % body_name
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Crossed volumetric planes extending along +Z (oriented away from the Sun each frame in draw_view).
func _build_comet_tail(b: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "%sTail" % str(b["name"])
	var length := float(b.get("tail_len_m", 95000.0))
	var half_w := float(b.get("tail_width_m", 20000.0)) * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 3 crossed planes at 0, 60, 120 deg around +Z so the tail reads volumetrically from every angle.
	for k in 3:
		var ang := deg_to_rad(60.0 * float(k))
		var rx := cos(ang)
		var ry := sin(ang)
		var w0 := half_w * 0.35
		var w1 := half_w
		var p00 := Vector3(-rx * w0, -ry * w0, 0.0)
		var p01 := Vector3(rx * w0, ry * w0, 0.0)
		var p10 := Vector3(-rx * w1, -ry * w1, length)
		var p11 := Vector3(rx * w1, ry * w1, length)
		var verts := [
			[p00, Vector2(0.0, 0.0)], [p01, Vector2(0.0, 1.0)], [p10, Vector2(1.0, 0.0)],
			[p01, Vector2(0.0, 1.0)], [p11, Vector2(1.0, 1.0)], [p10, Vector2(1.0, 0.0)],
		]
		for v: Array in verts:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.name = "TailPlume"
	mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = COMET_TAIL_SHADER
	if b.has("tail_dust"):
		var dc: Color = b["tail_dust"]
		mat.set_shader_parameter("dust_color", Vector3(dc.r, dc.g, dc.b))
	if b.has("tail_ion"):
		var ic: Color = b["tail_ion"]
		mat.set_shader_parameter("ion_color", Vector3(ic.r, ic.g, ic.b))
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)
	return holder
