class_name HoloRadar
extends Node3D

## Scanner hologram: a disc with the ship in the middle. Every contact stands on a stalk, over or under the disc, so
## its foot shows the bearing and its head the height. Away from the pilot is ahead of the ship. Distance is
## logarithmic, so the pad and the far side of the station both fit.

const RADIUS := 0.62
const HEIGHT := 0.40          # head height of a contact straight overhead at full range
const RANGE_M := 32000.0
const LOG_START_M := 800.0
const MAX_CONTACTS := 20

var _contacts: Array[Dictionary] = []   # pooled nodes
var _mats: Dictionary = {}
var _tag: Label3D
var _sweep: Node3D


func _init() -> void:
	name = "HoloRadar"


func _ready() -> void:
	_build_disc()
	for i in MAX_CONTACTS:
		_contacts.append(_make_contact(i))
	_tag = Label3D.new()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.no_depth_test = true
	_tag.render_priority = 11  # over the holo screen
	_tag.outline_render_priority = 10
	_tag.font_size = 44
	_tag.outline_size = 14
	_tag.pixel_size = 0.0016
	_tag.modulate = SpaceUI.COL_AMBER_HI
	_tag.layers = ShipWindows.ROOM_LAYER
	_tag.visible = false
	add_child(_tag)


func _process(delta: float) -> void:
	_sweep.rotate_y(-delta * 0.9)


## Each contact: rel (metres; x right, y up, -z ahead), color, kind ("ship", "nav", "station", "pad"), active, label.
func set_contacts(list: Array[Dictionary]) -> void:
	_tag.visible = false
	for i in _contacts.size():
		var c := _contacts[i]
		var root := c["root"] as Node3D
		if i >= list.size():
			root.visible = false
			continue
		root.visible = true
		var d := list[i]
		var p := to_disc(d["rel"])
		var mat := _mat(d["color"])
		var head := c["head"] as MeshInstance3D
		var stalk := c["stalk"] as MeshInstance3D
		var foot := c["foot"] as MeshInstance3D
		root.position = Vector3(p.x, 0.0, p.z)
		head.position.y = p.y
		head.mesh = c["meshes"][d.get("kind", "ship")]
		head.material_override = mat
		head.rotation.y = 0.0
		stalk.visible = absf(p.y) > 0.012
		stalk.position.y = p.y * 0.5
		stalk.scale.y = maxf(absf(p.y), 0.001)
		stalk.material_override = mat
		foot.material_override = mat
		if bool(d.get("active", false)):
			_tag.visible = true
			_tag.text = String(d.get("label", ""))
			# Lifted clear of the console screen behind the scanner (was +0.10; the label collided with it).
			_tag.position = Vector3(p.x, p.y + 0.22, p.z)
			head.scale = Vector3.ONE * (1.25 + 0.2 * sin(Time.get_ticks_msec() * 0.006))
		else:
			head.scale = Vector3.ONE


## Ship space in metres to disc space in metres of the hologram.
static func to_disc(rel: Vector3) -> Vector3:
	var dist := rel.length()
	if dist < 1.0:
		return Vector3.ZERO
	var r := log(1.0 + dist / LOG_START_M) / log(1.0 + RANGE_M / LOG_START_M)
	var v := rel / dist * minf(r, 1.0)
	return Vector3(v.x * RADIUS, v.y * HEIGHT, v.z * RADIUS)


func _mat(col: Color) -> StandardMaterial3D:
	if not _mats.has(col):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = col
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		if col.a < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mats[col] = m
	return _mats[col]


func _add(parent: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = ShipWindows.ROOM_LAYER
	parent.add_child(mi)
	return mi


func _build_disc() -> void:
	var cyan := SpaceUI.COL_CYAN
	_add(self, _ring(0.0, RADIUS, 48), _mat(Color(0.02, 0.07, 0.15, 0.86))).position.y = -0.004
	for i in 4:
		var r := RADIUS * float(i + 1) / 4.0
		var w := 0.009 if i == 3 else 0.004
		_add(self, _ring(r - w, r, 48), _mat(cyan if i == 3 else Color(cyan, 0.55)))
	for i in 8:
		var bar := BoxMesh.new()
		bar.size = Vector3(0.004, 0.002, RADIUS * (1.0 if i % 2 == 0 else 0.25))
		var a := TAU * float(i) / 8.0
		var mi := _add(self, bar, _mat(Color(cyan, 0.40)))
		mi.position = Vector3(sin(a), 0.0, cos(a)) * (RADIUS - bar.size.z * 0.5)
		mi.rotation.y = a
	# What lies ahead
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v: Vector3 in [Vector3.ZERO, Vector3(-0.55, 0, -0.835), Vector3(0.55, 0, -0.835)]:
		st.add_vertex(v * RADIUS * 0.985)
	_add(self, st.commit(), _mat(Color(cyan, 0.14))).position.y = -0.002

	_sweep = Node3D.new()
	add_child(_sweep)
	var arm := BoxMesh.new()
	arm.size = Vector3(0.006, 0.002, RADIUS)
	_add(_sweep, arm, _mat(Color(cyan, 0.7))).position.z = -RADIUS * 0.5

	# The ship, nose ahead
	var ship_mesh := PrismMesh.new()
	ship_mesh.size = Vector3(0.065, 0.11, 0.028)
	var me := _add(self, ship_mesh, _mat(SpaceUI.COL_TEXT))
	me.rotation.x = -PI * 0.5
	me.position.y = 0.012


func _make_contact(i: int) -> Dictionary:
	var root := Node3D.new()
	root.name = "Contact%d" % i
	root.visible = false
	add_child(root)
	var sphere := SphereMesh.new()
	sphere.radius = 0.02
	sphere.height = 0.04
	sphere.radial_segments = 8
	sphere.rings = 4
	var diamond := SphereMesh.new()
	diamond.radius = 0.034
	diamond.height = 0.08
	diamond.radial_segments = 4
	diamond.rings = 1
	var drum := CylinderMesh.new()
	drum.top_radius = 0.045
	drum.bottom_radius = 0.045
	drum.height = 0.07
	drum.radial_segments = 10
	var pad := CylinderMesh.new()
	pad.top_radius = 0.042
	pad.bottom_radius = 0.042
	pad.height = 0.02
	pad.radial_segments = 8
	var stalk := BoxMesh.new()
	stalk.size = Vector3(0.010, 1.0, 0.010)
	var mat := _mat(Color.WHITE)
	return {
		"root": root,
		"meshes": {"ship": sphere, "nav": diamond, "station": drum, "pad": pad},
		"head": _add(root, sphere, mat),
		"stalk": _add(root, stalk, mat),
		"foot": _add(root, _ring(0.016, 0.026, 10), mat),
	}


static func _ring(r0: float, r1: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := Vector3(sin(a0), 0.0, cos(a0))
		var d1 := Vector3(sin(a1), 0.0, cos(a1))
		for v: Vector3 in [d0 * r0, d0 * r1, d1 * r1, d0 * r0, d1 * r1, d1 * r0]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	return st.commit()
