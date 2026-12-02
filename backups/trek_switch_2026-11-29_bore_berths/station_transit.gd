class_name StationTransit
extends Node3D

## JET ORBITAL transit (2026-11-29): the ride between the berth ring and the promenade, about 30 s. The car leaves
## the concourse, runs down the bore wall, drops through the fore funnel (where the habitat opens up below), skims the
## land and pulls into the promenade's train hook. It is a seated ride: the walker is parked and this rig's camera
## takes over, then the walker is put down at the far platform.
##
## The path is laid out in the spinning drum's own frame and the rig is a child of the drum, so the ride stays true
## whatever the drum does (a docked ship stops the spin anyway).

signal finished(to_promenade: bool)

const RIDE_S := 30.0
const SKIP_HINT := "JET ORBITAL // [SPACE] SKIP RIDE"
const EYE_UP := 1.55           # camera height over the car floor
const FUNNEL_INSET := 70.0     # how far inside the funnel wall the line runs
const LAND_CLEAR := 160.0      # height over the land on the run to the promenade

var to_promenade := true
var _curve := Curve3D.new()
var _len := 0.0
var _t := 0.0
var _cam: Camera3D
var _car: Node3D
var _running := false
var _skippable := false


## start / end: drum-local points on the two platforms (floor level), berth ring first when going to the promenade.
## "Up" is always toward the station axis.
func setup(start: Vector3, end: Vector3, going_to_promenade: bool, skippable: bool) -> void:
	to_promenade = going_to_promenade
	_skippable = skippable
	var a := start if going_to_promenade else end   # berth ring end
	var b := end if going_to_promenade else start   # promenade end
	var pts := _route(a, b)
	if not going_to_promenade:
		pts.reverse()
	_curve.clear_points()
	_curve.bake_interval = 4.0
	for i in pts.size():
		var p: Vector3 = pts[i]
		var prev: Vector3 = pts[maxi(0, i - 1)]
		var nxt: Vector3 = pts[mini(pts.size() - 1, i + 1)]
		var tan := (nxt - prev) * 0.22
		_curve.add_point(p, -tan, tan)
	_len = _curve.get_baked_length()
	_build_rig()


static func _up_at(p: Vector3) -> Vector3:
	var r := Vector3(p.x, p.y, 0.0)
	return -r.normalized() if r.length() > 0.5 else Vector3.UP


## Berth ring -> promenade, in drum-local coordinates.
static func _route(a: Vector3, b: Vector3) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var a_ang := atan2(a.y, a.x)
	var b_ang := atan2(b.y, b.x)
	var d_ang := wrapf(b_ang - a_ang, -PI, PI)
	var lift := _up_at(a) * EYE_UP
	pts.append(a + lift)
	pts.append(a + lift + Vector3(0, 0, -40.0))
	# Down the bore wall, just inside it
	var bore := StationPort.BORE_R - 22.0
	for z: float in [StationBerths.CONCOURSE_Z0 - 160.0, StationPort.SEAM_Z, (StationPort.SEAM_Z + StationPort.BULKHEAD_Z) * 0.5, StationPort.BULKHEAD_Z + 60.0]:
		pts.append(Vector3(cos(a_ang) * bore, sin(a_ang) * bore, z))
	# Out through the mouth and down the funnel wall, turning toward the promenade's angle
	for k in range(1, 8):
		var t := float(k) / 7.0
		var z := lerpf(StationPort.BULKHEAD_Z, StationPort.FUNNEL_IN_Z, t)
		var r := lerpf(StationPort.FUNNEL_OUT_R, StationPort.FUNNEL_IN_R, t) - FUNNEL_INSET
		var ang := a_ang + d_ang * t * 0.6
		pts.append(Vector3(cos(ang) * r, sin(ang) * r, z))
	# Over the land to the promenade
	var b_r := Vector2(b.x, b.y).length()
	var z_from := StationPort.FUNNEL_IN_Z - 300.0
	for k in range(0, 6):
		var t := float(k) / 5.0
		var z := lerpf(z_from, b.z + 220.0, t)
		var ang := a_ang + d_ang * lerpf(0.6, 1.0, t)
		var r := b_r - LAND_CLEAR * (1.0 - t * 0.6)
		pts.append(Vector3(cos(ang) * r, sin(ang) * r, z))
	var b_up := _up_at(b)
	pts.append(b + b_up * 30.0 + Vector3(0, 0, 60.0))
	pts.append(b + b_up * EYE_UP + Vector3(0, 0, 14.0))
	pts.append(b + b_up * EYE_UP)
	return pts


func _build_rig() -> void:
	_cam = Camera3D.new()
	_cam.name = "TransitCam"
	_cam.fov = 72.0
	_cam.near = 0.12
	_cam.far = 30000.0
	add_child(_cam)
	_car = Node3D.new()
	_car.name = "TransitCar"
	_cam.add_child(_car)
	var shell := PS2MaterialLib.make_material(Color(0.86, 0.84, 0.80), null, Vector2.ONE, Color.BLACK, 0.0, Color(0.28, 0.24, 0.26))
	var trim := PS2MaterialLib.make_material(Color(1.0, 0.64, 0.20), null, Vector2.ONE, Color(1.0, 0.64, 0.20), 1.4, Color(0.28, 0.24, 0.26))
	# A window-framed cabin round the eye: floor, roof, pillars and a sill, so the scale outside has something to read against
	_add_box(_car, Vector3(0, -EYE_UP - 0.05, -1.0), Vector3(3.2, 0.1, 9.8), shell)
	_add_box(_car, Vector3(0, 2.6 - EYE_UP, -1.0), Vector3(3.2, 0.12, 9.8), shell)
	for sx: float in [-1.55, 1.55]:
		_add_box(_car, Vector3(sx, -0.75, -1.0), Vector3(0.1, 1.5, 9.8), shell)
		_add_box(_car, Vector3(sx, 0.05, -1.0), Vector3(0.12, 0.06, 9.8), trim)
		for z: float in [-5.0, -2.6, -0.2, 2.2]:
			_add_box(_car, Vector3(sx, 0.4, z), Vector3(0.12, 2.2, 0.16), shell)
	_add_box(_car, Vector3(0, 0.5, -5.9), Vector3(3.2, 0.12, 0.12), trim)


func _add_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func start() -> void:
	_t = 0.0
	_running = true
	_place(0.0)
	_cam.make_current()


func skip() -> void:
	if _running and _skippable:
		_t = RIDE_S


func progress() -> float:
	return clampf(_t / RIDE_S, 0.0, 1.0)


func camera() -> Camera3D:
	return _cam


## Where along the ride (0..1) the car is, eased at both platforms.
func _place(u: float) -> void:
	var s := smoothstep(0.0, 1.0, u) * 0.15 + u * 0.85
	s = clampf(s, 0.0, 1.0)
	var off := s * _len
	var p := _curve.sample_baked(off, true)
	var ahead := _curve.sample_baked(minf(_len, off + 12.0), true)
	if ahead.distance_to(p) < 0.5:
		ahead = p + (p - _curve.sample_baked(maxf(0.0, off - 12.0), true))
	var fwd := (ahead - p).normalized()
	var up := _up_at(p)
	if absf(fwd.dot(up)) > 0.97:
		up = fwd.cross(Vector3.RIGHT).normalized()
	_cam.transform = Transform3D(Basis.looking_at(fwd, up), p)


func _process(delta: float) -> void:
	if not _running:
		return
	_t += delta
	_place(minf(1.0, _t / RIDE_S))
	if _t >= RIDE_S:
		_running = false
		finished.emit(to_promenade)
