class_name JumpGates
extends Node3D

## The system's jump gates. Each gate is one way, A -> B: it sits at the edge of the system on the line towards the
## star it leads to, with its entry face turned in towards the Sun, so a ship heading out flies straight through it.
## One model (assets/models/jump_gate.glb, from tools/build_jump_gate_blender.py) serves every gate. Each copy is
## tinted with its destination star's colour and carries the star's name on the sign under the frame.
## Like SolarSystem, gates keep a 64-bit place in the Sol frame and are drawn around a ship at the origin. Far off
## they are drawn nearer and smaller, and show a glint in the star's colour.

const GATE_SCENE := preload("res://assets/models/jump_gate.glb")
const GLINT_SHADER := preload("res://shaders/planet_glint.gdshader")

## Sol's gates. "star" is the name in data/starmap/stars.csv; Alpha Centauri's gate points at its A star.
const LINKS := [
	{"star": "Wolf 359", "label": "WOLF 359"},
	{"star": "Rigil Kentaurus", "label": "ALPHA CENTAURI"},
]
## Past Neptune (30 AU), out where the Kuiper belt thins.
const GATE_AU := 40.0
## Furthest part of the model from its centre (mast tip and hub, about 210 m), with a margin.
const GATE_R_M := 230.0
## The cruise autopilot stops this far out in front of the entry face.
const STOP_M := 2500.0
## Beyond this the model is too small to see and only the glint shows.
const DRAW_M := 20000000.0
const VORTEX_SPIN := 0.35  # rad/s

## Frame, in the model's axes (entry face +Z). The opening is a hexagon of this apothem; the frame runs out to
## FRAME_OUT_M and FRAME_HALF_DEPTH_M either side of the vortex.
const OPENING_APOTHEM_M := 124.0
const FRAME_OUT_M := 215.0
const FRAME_HALF_DEPTH_M := 28.0

## The sign panel under the frame, in the model's axes.
const SIGN_POS := Vector3(0.0, -184.0, 24.45)

const OBLIQUITY_DEG := 23.4393

## Each: label, star, spect, tint, pos (Vec3D, Sol frame), basis (Sol axes), rel, dist, root, vortex, glint.
var gates: Array[Dictionary] = []
var _built := false


func build(stars: Array[Dictionary] = []) -> void:
	if _built:
		return
	_built = true
	if stars.is_empty():
		stars = StarmapData.load_stars()
	for link: Dictionary in LINKS:
		var star := _find_star(stars, String(link["star"]))
		if star.is_empty():
			push_error("jump gates: no star called %s in the starmap" % link["star"])
			continue
		var out_dir := sol_direction(star["pos"])
		var p := out_dir * (GATE_AU * SolarBodies.AU_M)
		var tint := star_color(String(star["spect"]))
		var g := {
			"label": String(link["label"]), "star": String(link["star"]), "spect": String(star["spect"]),
			"ly": (star["pos"] as Vector3).length(), "tint": tint,
			"pos": Vec3D.new(p.x, p.y, p.z), "basis": gate_basis(out_dir),
			"rel": Vector3.ZERO, "dist": INF,
		}
		_add_gate_nodes(g)
		gates.append(g)


## Work out where each gate is from the ship. `to_world`: Sol axes to world axes.
func locate(ship_pos: Vec3D, to_world: Basis) -> void:
	for g: Dictionary in gates:
		var rel := (g["pos"] as Vec3D).minus(ship_pos)
		g["rel"] = to_world * rel
		g["dist"] = rel.length()


## Draw the gates as seen from the ship (call locate first).
func draw_view(to_world: Basis) -> void:
	for g: Dictionary in gates:
		var dist: float = g["dist"]
		var s := SolarSystem.render_scale(dist + GATE_R_M)
		var at: Vector3 = (g["rel"] as Vector3) * s
		var root := g["root"] as Node3D
		root.visible = dist < DRAW_M
		if root.visible:
			root.transform = Transform3D((to_world * (g["basis"] as Basis)).scaled(Vector3.ONE * s), at)
		var glint := g["glint"] as MeshInstance3D
		var strength := SolarSystem.glint_strength(rad_to_deg(2.0 * GATE_R_M / maxf(dist, GATE_R_M)))
		glint.visible = strength > 0.01
		if glint.visible:
			glint.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * (at.length() * SolarSystem.GLINT_ANGLE * 0.6)), at)
			(glint.material_override as ShaderMaterial).set_shader_parameter("strength", strength)


func spin(delta: float) -> void:
	for g: Dictionary in gates:
		var v := g["vortex"] as Node3D
		if v != null:
			v.rotate_object_local(Vector3.BACK, VORTEX_SPIN * delta)


## Distance from the ship to the nearest gate's outer edge.
func nearest_gap() -> float:
	var gap := INF
	for g: Dictionary in gates:
		gap = minf(gap, float(g["dist"]) - GATE_R_M)
	return gap


## The ship's place in gate `i`'s own axes (entry face +Z), from its world offset.
func to_gate_local(i: int, to_world: Basis) -> Vector3:
	var g: Dictionary = gates[i]
	return (to_world * (g["basis"] as Basis)).transposed() * -(g["rel"] as Vector3)


## How far to push a ship at `local` (gate axes) so it is clear of the frame, along the gate's axis.
## Zero when it is clear: in front, behind, or inside the opening.
static func frame_push(local: Vector3) -> Vector3:
	if absf(local.z) >= FRAME_HALF_DEPTH_M:
		return Vector3.ZERO
	var r := Vector2(local.x, local.y).length()
	if r > FRAME_OUT_M:
		return Vector3.ZERO
	var a := rad_to_deg(atan2(local.y, local.x))
	if r < hex_radius(OPENING_APOTHEM_M, a):
		return Vector3.ZERO
	var side := 1.0 if local.z >= 0.0 else -1.0
	return Vector3(0.0, 0.0, side * FRAME_HALF_DEPTH_M - local.z)


## Distance to a hexagon with flat top and bottom, of this apothem, at angle `a_deg` from +X.
static func hex_radius(apothem: float, a_deg: float) -> float:
	return apothem / cos(deg_to_rad(fposmod(a_deg, 60.0) - 30.0))


## A starmap position (light-years, equatorial: +Z to the celestial north pole) as a unit direction in the Sol frame
## (ecliptic, +Y north, planets at (cos L, 0, -sin L) for ecliptic longitude L).
static func sol_direction(eq: Vector3) -> Vector3:
	var e := deg_to_rad(OBLIQUITY_DEG)
	var x := eq.x
	var y := eq.y * cos(e) + eq.z * sin(e)
	var z := -eq.y * sin(e) + eq.z * cos(e)
	return Vector3(x, z, -y).normalized()


## Gate axes in the Sol frame: -Z (the way ships fly through) points out to the star, so +Z (the entry face) faces
## the Sun, and the sign hangs towards ecliptic south.
static func gate_basis(out_dir: Vector3) -> Basis:
	var up := Vector3.UP if absf(out_dir.y) < 0.95 else Vector3.BACK
	return Basis.looking_at(out_dir, up)


## A star's colour from its spectral class.
static func star_color(spect: String) -> Color:
	match spect.substr(0, 1).to_upper():
		"O":
			return Color(0.55, 0.68, 1.0)
		"B":
			return Color(0.62, 0.75, 1.0)
		"A":
			return Color(0.85, 0.9, 1.0)
		"F":
			return Color(1.0, 0.95, 0.8)
		"G":
			return Color(1.0, 0.78, 0.35)
		"K":
			return Color(1.0, 0.52, 0.18)
		"M":
			return Color(1.0, 0.22, 0.06)
	return Color(0.4, 0.7, 1.0)


static func _find_star(stars: Array[Dictionary], star_name: String) -> Dictionary:
	for s: Dictionary in stars:
		if String(s["name"]) == star_name:
			return s
	return {}


func _add_gate_nodes(g: Dictionary) -> void:
	var tint: Color = g["tint"]
	var root := GATE_SCENE.instantiate() as Node3D
	root.name = "Gate_%s" % String(g["label"]).replace(" ", "_")
	add_child(root)
	var emitter_col := Color(0.55 + 0.45 * tint.r, 0.55 + 0.45 * tint.g, 0.55 + 0.45 * tint.b)
	for mi: MeshInstance3D in _mesh_instances(root):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for si in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(si) as StandardMaterial3D
			if base == null:
				continue
			var col: Color
			match base.resource_name:
				"accent":
					col = tint
				"emitter":
					col = emitter_col
				"vortex":
					col = tint
				_:
					continue
			var mat := base.duplicate() as StandardMaterial3D
			mat.emission_enabled = true
			mat.emission = col
			if base.resource_name != "vortex":
				mat.albedo_color = col
			mi.set_surface_override_material(si, mat)
		if mi.name == "Gate_Vortex":
			g["vortex"] = mi
	if not g.has("vortex"):
		g["vortex"] = null

	var sign := Label3D.new()
	sign.name = "DestinationSign"
	sign.text = String(g["label"])
	sign.font_size = 96
	sign.outline_size = 0
	sign.pixel_size = 0.07 if String(g["label"]).length() < 10 else 0.045
	sign.modulate = Color(1.0, 0.93, 0.85)
	sign.position = SIGN_POS
	sign.shaded = false
	sign.double_sided = false
	sign.fixed_size = false
	root.add_child(sign)

	var glint := MeshInstance3D.new()
	glint.name = "%sGlint" % root.name
	glint.mesh = GlowHaloLib.make_xy_quad_mesh()
	var gm := ShaderMaterial.new()
	gm.shader = GLINT_SHADER
	gm.set_shader_parameter("tint", tint)
	glint.material_override = gm
	glint.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	glint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glint)
	g["root"] = root
	g["glint"] = glint


static func _mesh_instances(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n as MeshInstance3D)
	for c in n.get_children():
		out.append_array(_mesh_instances(c))
	return out
