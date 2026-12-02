class_name PhaserTurret
extends Node3D

## A gimballed phaser on the hero ship: a fixed base on the hull, a yaw ring on that, a pitch yoke on the ring and a
## barrel on the yoke. It slews to follow a target inside its arc, and while firing draws a solid beam from the
## muzzle to the point it is hitting. The mount's own forward is local -Z.

const SLEW_RATE := 2.8                 # rad/s
const ARC_RAD := 1.75                  # how far off the mount's forward it can aim (about 100 degrees)
const MUZZLE_Z := -4.4
const BEAM_CORE := Color(1.0, 0.96, 0.82)
const BEAM_GLOW := Color(1.0, 0.55, 0.12)

var firing := false
var yaw_node: Node3D
var pitch_node: Node3D
var muzzle: Marker3D
var _dir := Vector3(0.0, 0.0, -1.0)    # where the barrel points, in the mount's frame
var _beam: Node3D
var _core: MeshInstance3D
var _glow: MeshInstance3D
var _flash: MeshInstance3D
var _emitter_mat: StandardMaterial3D
var _t := 0.0


func _ready() -> void:
	_build()


func _mat(color: Color, metal: float, rough: float, emit: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
	return m


func _add(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _build() -> void:
	var chrome := _mat(Color(0.84, 0.88, 0.92), 0.8, 0.3)
	var navy := _mat(Color(0.10, 0.16, 0.34), 0.4, 0.5)
	_emitter_mat = _mat(BEAM_GLOW, 0.0, 0.3, 1.2)
	# base: a low cylinder, sunk into the hull
	var base := CylinderMesh.new()
	base.top_radius = 2.5
	base.bottom_radius = 2.9
	base.height = 1.6
	_add(self, base, Vector3.ZERO, navy)
	yaw_node = Node3D.new()
	yaw_node.name = "Yaw"
	yaw_node.position = Vector3(0.0, 0.5, 0.0)
	add_child(yaw_node)
	# the ring and the two arms of the yoke
	var ring := CylinderMesh.new()
	ring.top_radius = 2.0
	ring.bottom_radius = 2.2
	ring.height = 0.7
	_add(yaw_node, ring, Vector3(0.0, 0.3, 0.0), chrome)
	for sx: float in [-1.0, 1.0]:
		var arm := BoxMesh.new()
		arm.size = Vector3(0.5, 2.0, 2.0)
		_add(yaw_node, arm, Vector3(sx * 1.45, 1.4, 0.0), navy)
	pitch_node = Node3D.new()
	pitch_node.name = "Pitch"
	pitch_node.position = Vector3(0.0, 1.5, 0.0)
	yaw_node.add_child(pitch_node)
	# the housing, the barrel and the emitter ring at its tip
	var housing := BoxMesh.new()
	housing.size = Vector3(1.9, 1.5, 3.0)
	_add(pitch_node, housing, Vector3(0.0, 0.0, -0.4), chrome)
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.38
	barrel.bottom_radius = 0.38
	barrel.height = 3.4
	_add(pitch_node, barrel, Vector3(0.0, 0.0, -3.0), chrome, Vector3(PI / 2.0, 0.0, 0.0))
	var tip := CylinderMesh.new()
	tip.top_radius = 0.55
	tip.bottom_radius = 0.55
	tip.height = 0.5
	_add(pitch_node, tip, Vector3(0.0, 0.0, MUZZLE_Z + 0.25), _emitter_mat, Vector3(PI / 2.0, 0.0, 0.0))
	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.0, 0.0, MUZZLE_Z - 0.2)
	pitch_node.add_child(muzzle)

	# the beam: a bright thin core inside a wide soft glow, both along local Y and stretched to length
	_beam = Node3D.new()
	_beam.name = "Beam"
	_beam.top_level = true
	_beam.visible = false
	add_child(_beam)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 10
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	_core = _add(_beam, cyl, Vector3.ZERO, _beam_mat(BEAM_CORE, 1.0))
	_glow = _add(_beam, cyl, Vector3.ZERO, _beam_mat(BEAM_GLOW, 0.45))
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	_flash = _add(_beam, ball, Vector3.ZERO, _beam_mat(BEAM_GLOW, 0.8))


func _beam_mat(color: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## True if a world direction is inside this mount's arc.
func can_aim(world_dir: Vector3) -> bool:
	var d := (global_transform.basis.inverse() * world_dir).normalized()
	return d.angle_to(Vector3(0.0, 0.0, -1.0)) <= ARC_RAD


## Slew toward a world direction, held inside the arc. Returns how far off the barrel still is (radians).
func aim_toward(world_dir: Vector3, delta: float) -> float:
	var want := (global_transform.basis.inverse() * world_dir).normalized()
	var off := want.angle_to(Vector3(0.0, 0.0, -1.0))
	if off > ARC_RAD:
		var fwd := Vector3(0.0, 0.0, -1.0)
		var axis := fwd.cross(want)
		if axis.length() < 0.001:
			axis = Vector3.UP
		want = fwd.rotated(axis.normalized(), ARC_RAD)
	var turn := _dir.angle_to(want)
	if turn > 0.0001:
		_dir = _dir.slerp(want, clampf(SLEW_RATE * delta / turn, 0.0, 1.0)).normalized()
	yaw_node.rotation.y = atan2(-_dir.x, -_dir.z)
	pitch_node.rotation.x = asin(clampf(_dir.y, -1.0, 1.0))
	return _dir.angle_to((global_transform.basis.inverse() * world_dir).normalized())


## Barrel direction in the world.
func barrel_dir() -> Vector3:
	return global_transform.basis * _dir


## Return to rest, pointing straight out of the mount.
func stow(delta: float) -> void:
	aim_toward(global_transform.basis * Vector3(0.0, 0.0, -1.0), delta)


## Show the beam from the muzzle to a world point, or hide it. width scales the beam on far targets so it stays seen.
func show_beam(on: bool, end_world: Vector3 = Vector3.ZERO, delta: float = 0.0) -> void:
	firing = on
	_beam.visible = on
	_emitter_mat.emission_energy_multiplier = 4.0 if on else 1.2
	if not on:
		return
	_t += delta
	var from := muzzle.global_position
	var vec := end_world - from
	var len := maxf(vec.length(), 0.1)
	var dir := vec / len
	var pulse := 1.0 + 0.18 * sin(_t * 46.0)
	var w := maxf(0.28, len * 0.0011) * pulse
	var mid := from + vec * 0.5
	var up := Quaternion(Vector3.UP, dir)
	_beam.global_transform = Transform3D(Basis(up), mid)
	_core.scale = Vector3(w * 0.6, len, w * 0.6)
	_glow.scale = Vector3(w * 2.3, len, w * 2.3)
	_flash.position = _beam.global_transform.basis.inverse() * (end_world - mid)
	_flash.scale = Vector3.ONE * (w * 4.0 + 1.5)
