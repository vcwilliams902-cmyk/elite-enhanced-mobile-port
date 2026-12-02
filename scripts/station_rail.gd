extends Node3D
## Rail line from the promenade's RAIL_HOOK to a terminus over the spinward avenue (docs/station_rail_plan.md).
## Sizes follow Netronaut's RegionRail. Everything is laid out in cylinder coordinates, so "up" always
## points at the station axis.
##
##   plan()   hook -> route (points and city corridor). Data only, no randomness: same hook, same line.
##   create() route -> track, piers, terminus, collision and one shuttle train.
##
## Route coordinates: s = metres spinward of the hub along the floor, a = metres along the axis from the
## hub, h = deck-top height above the promenade floor.

const DECK_W := 6.8
const DECK_H := 1.5
const HALF_GAUGE := 1.1
const CLEAR_H := 11.5          # height to climb to
const GRADE_BLEND := 24.0      # length over which the climb levels out
const CURVE_R := 70.0          # tight, to pass between two city lots
const STEP := 4.0
const END_S := 444.0           # buffer stop, between two cross streets and inside Promenade Bay
const PLATFORM_LEN := 42.0
const PLAT_IN := 1.65
const PLAT_OUT := 7.25
const PLAT_TOP := 0.45         # car floor above the deck

const PIER_STEP := 32.0
const RING_ROAD_IN := 101.0    # no pier legs on the ring road (radial distance from the hub)
const RING_ROAD_OUT := 123.0
const CROSS_STREET_CLEAR := 9.5
const AVENUE_LEG := 9.5        # straddle legs stand just outside the avenue pavement
const CITY_BLOCK_M := 128.0    # NagaiCity.BLOCK_M

const CAR_PITCH := 10.6
const CAR_LEN := 9.8
const CARS := 3
const CRUISE := 14.0
const ACCEL := 1.2
const DWELL := 12.0
const STOP_GAP := 2.2          # train end to buffer
## 2026-11-29: the JET ORBITAL line (TransitTrack) carries on past the far platform toward the docking hall, so the
## buffer, concourse and name board that used to close this end are left out.
const THROUGH_LINE := true

var _path := PackedVector3Array()
var _cum := PackedFloat32Array()
var _cars: Array[Node3D] = []
var _time := 0.0


# ---- route ------------------------------------------------------------------------------------------------

## `hook`: {"xform": Transform3D, "approach": Array[Vector3]} in the station's local space.
## Returns {} when there is no hook or the line cannot reach the avenue.
static func plan(hook: Dictionary, radius_m: float, prom_u: float, prom_z_m: float, floor_h: float, city_u_half: float) -> Dictionary:
	if not hook.has("xform"):
		return {}
	var xf: Transform3D = hook["xform"]
	var o := xf.origin
	var u0 := atan2(o.y, o.x)
	var r0 := Vector2(o.x, o.y).length()
	var floor_r := radius_m - floor_h
	var tang := Vector3(-sin(u0), cos(u0), 0.0)
	var up := Vector3(-cos(u0), -sin(u0), 0.0)
	var dir := xf.basis.z.normalized()
	var along := Vector2(dir.dot(tang), dir.z)
	var psi0 := along.angle()                      # heading: 0 = spinward, positive = +axis
	var g0 := dir.dot(up) / along.length()
	var s0 := wrapf(u0 - prom_u, -PI, PI) * floor_r
	var a0 := o.z - prom_z_m
	var h0 := (radius_m - r0) - floor_h

	# S-curve: turn back past the avenue heading by theta, then straighten out exactly on a = 0.
	var side := 1.0 if a0 >= 0.0 else -1.0
	var psi := psi0 * side
	var off := absf(a0)
	var cos_t := (1.0 + cos(psi) - off / CURVE_R) * 0.5
	if cos_t < 0.5 or cos_t > 1.0:
		push_warning("Station rail: the hook cannot reach the avenue with a %.0f m curve" % CURVE_R)
		return {}
	var theta := acos(cos_t)
	var l1 := CURVE_R * (psi + theta)
	var l2 := CURVE_R * theta
	if l1 < 0.0:
		push_warning("Station rail: the hook points past the avenue")
		return {}
	var s1 := s0 + CURVE_R * (sin(psi) + sin(theta))
	var a1 := off + CURVE_R * (cos_t - cos(psi))
	var s2 := s1 + CURVE_R * sin(theta)
	var total := l1 + l2 + (END_S - s2)
	if END_S - PLATFORM_LEN <= s2:
		push_warning("Station rail: no room for the terminus")
		return {}

	var pts := PackedVector3Array()
	var corridor := PackedVector2Array()
	var sa := PackedVector2Array()
	var count := int(ceil(total / STEP))
	for i in range(count + 1):
		var l := total * float(i) / float(count)
		var s := 0.0
		var a := 0.0
		if l <= l1:
			var ph := psi - l / CURVE_R
			s = s0 + CURVE_R * (sin(psi) - sin(ph))
			a = off + CURVE_R * (cos(ph) - cos(psi))
		elif l <= l1 + l2:
			var ph := -theta + (l - l1) / CURVE_R
			s = s1 + CURVE_R * (sin(ph) + sin(theta))
			a = a1 - CURVE_R * (cos(ph) - cos_t)
		else:
			s = s2 + (l - l1 - l2)
		a *= side
		sa.append(Vector2(s, a))
		corridor.append(Vector2(s, a))
		pts.append(_to_local(s, a, _height(l, h0, g0), radius_m, floor_h, prom_u, prom_z_m))

	var approach: Array = hook.get("approach", [])
	return {
		"pts": pts,
		"sa": sa,
		"corridor": corridor,
		"approach": approach,
		"hook_psi": psi0,
		"hook_dir": dir,
		"radius_m": radius_m,
		"floor_h": floor_h,
		"prom_u": prom_u,
		"prom_z_m": prom_z_m,
		"cross_streets": _cross_streets(city_u_half, floor_r),
	}


## Deck height above the floor at path length l: climb at the hook's own grade, then level out.
static func _height(l: float, h0: float, g0: float) -> float:
	var rise := CLEAR_H - h0
	if rise <= 0.0 or g0 <= 0.001:
		return h0
	var la := maxf(0.0, (rise - g0 * GRADE_BLEND * 0.5) / g0)
	if l <= la:
		return h0 + g0 * l
	var m := minf(l - la, GRADE_BLEND)
	return h0 + g0 * la + g0 * m - g0 * m * m / (2.0 * GRADE_BLEND)


static func _to_local(s: float, a: float, h: float, radius_m: float, floor_h: float, prom_u: float, prom_z_m: float) -> Vector3:
	var r := radius_m - floor_h - h
	var u := prom_u + s / (radius_m - floor_h)
	return Vector3(r * cos(u), r * sin(u), prom_z_m + a)


## Axial streets of the promenade district, spinward side (same block maths as NagaiCity.build).
static func _cross_streets(u_half: float, floor_r: float) -> PackedFloat32Array:
	var w := u_half * 2.0 * floor_r
	var nu := maxi(2, int(floor(w / CITY_BLOCK_M)))
	var block := w / float(nu)
	var out := PackedFloat32Array()
	for i in range(nu + 1):
		var s := -0.5 * w + float(i) * block
		if s > RING_ROAD_OUT:
			out.append(s)
	return out


# ---- geometry ---------------------------------------------------------------------------------------------

static func create(route: Dictionary, mats: Dictionary) -> Node3D:
	var root := new() as Node3D
	root.name = "StationRail"
	var pts: PackedVector3Array = route["pts"]
	var frames := _frames(route)
	var n := frames.size()
	var b := {}
	var col := StaticBody3D.new()
	col.name = "RailCollision"
	root.add_child(col)

	# First frame of the platform section
	var sa: PackedVector2Array = route["sa"]
	var plat_i := n - 2
	while plat_i > 1 and sa[plat_i].x > END_S - PLATFORM_LEN:
		plat_i -= 1

	var w := DECK_W * 0.5
	_sweep(b, "concrete", frames, 0, n - 1, -w, w, -DECK_H, 0.0)
	_sweep(b, "slate", frames, 0, n - 1, -(w - 0.7), w - 0.7, 0.0, 0.12)
	for sd: float in [-1.0, 1.0]:
		_sweep(b, "chrome", frames, 0, n - 1, sd * HALF_GAUGE - 0.08, sd * HALF_GAUGE + 0.08, 0.12, 0.24)
		_sweep(b, "glow_cyan", frames, 0, plat_i, sd * w - 0.06, sd * w + 0.06, -0.30, -0.10)
	_build_piers(b, col, route)
	_build_terminus(b, col, frames, plat_i, n - 1)

	for key: String in b.keys():
		var mi := MeshInstance3D.new()
		mi.name = "Rail_" + key
		mi.mesh = (b[key] as SurfaceTool).commit()
		mi.material_override = mats.get(key)
		root.add_child(mi)
	root.call("_setup_train", route, pts, mats)
	return root


## Orthonormal frames along the route: x = right, y = up (towards the axis), z = travel direction.
static func _frames(route: Dictionary) -> Array[Transform3D]:
	var pts: PackedVector3Array = route["pts"]
	var out: Array[Transform3D] = []
	var n := pts.size()
	for i in range(n):
		var fwd: Vector3 = route["hook_dir"] if i == 0 else (pts[mini(i + 1, n - 1)] - pts[i - 1]).normalized()
		var f := _frame(pts[i], fwd)
		if i == 0:
			# The kit's deck ends in a plane across the axis, not square to the track: match it exactly.
			var pu := float(route["prom_u"])
			f.basis.x = Vector3.BACK / cos(float(route["hook_psi"]))
			f.basis.y = Vector3(-cos(pu), -sin(pu), 0.0)
		out.append(f)
	return out


static func _frame(p: Vector3, fwd: Vector3) -> Transform3D:
	var radial := Vector3(-p.x, -p.y, 0.0).normalized()
	var right := fwd.cross(radial).normalized()
	var up := right.cross(fwd).normalized()
	# (right, up, fwd) is left-handed, which is fine for placing points; _basis() gives a proper rotation.
	return Transform3D(Basis(right, up, fwd), p)


static func _basis(f: Transform3D) -> Basis:
	var z := f.basis.z.normalized()
	var y := f.basis.y.normalized()
	return Basis(y.cross(z).normalized(), y, z)


static func _at(f: Transform3D, x: float, y: float, z: float = 0.0) -> Vector3:
	return f.origin + f.basis.x * x + f.basis.y * y + f.basis.z * z


static func _st(b: Dictionary, key: String) -> SurfaceTool:
	if not b.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		b[key] = st
	return b[key] as SurfaceTool


## Quad facing `out`, wound for Godot's clockwise front faces.
static func _quad(st: SurfaceTool, p: Array[Vector3], out: Vector3, uv: Array[Vector2], ao: Array[float]) -> void:
	var normal := (p[1] - p[0]).cross(p[2] - p[0])
	if normal.length_squared() < 1e-10:
		normal = (p[2] - p[0]).cross(p[3] - p[0])
	normal = normal.normalized()
	var order := [0, 1, 2, 0, 2, 3]
	if normal.dot(out) > 0.0:
		order = [0, 2, 1, 0, 3, 2]
	else:
		normal = -normal
	for i: int in order:
		var c := Color(ao[i], ao[i], ao[i]).srgb_to_linear()
		st.set_normal(normal)
		st.set_color(c)
		st.set_uv(uv[i])
		st.add_vertex(p[i])


static func _sweep(b: Dictionary, key: String, fr: Array[Transform3D], i0: int, i1: int, x0: float, x1: float, y0: float, y1: float) -> void:
	var st := _st(b, key)
	var full: Array[float] = [1.0, 1.0, 1.0, 1.0]
	var shade: Array[float] = [0.6, 0.6, 1.0, 1.0]
	var low: Array[float] = [0.55, 0.55, 0.55, 0.55]
	var run := 0.0
	for i in range(i0, i1):
		var f := fr[i]
		var g := fr[i + 1]
		var d := f.origin.distance_to(g.origin)
		var wd := x1 - x0
		var ht := y1 - y0
		var uv_w: Array[Vector2] = [Vector2(0, run), Vector2(0, run + d), Vector2(wd, run + d), Vector2(wd, run)]
		var uv_h: Array[Vector2] = [Vector2(run, ht), Vector2(run + d, ht), Vector2(run + d, 0), Vector2(run, 0)]
		_quad(st, [_at(f, x0, y1), _at(g, x0, y1), _at(g, x1, y1), _at(f, x1, y1)], f.basis.y, uv_w, full)
		_quad(st, [_at(f, x0, y0), _at(g, x0, y0), _at(g, x1, y0), _at(f, x1, y0)], -f.basis.y, uv_w, low)
		_quad(st, [_at(f, x0, y0), _at(g, x0, y0), _at(g, x0, y1), _at(f, x0, y1)], -f.basis.x, uv_h, shade)
		_quad(st, [_at(f, x1, y0), _at(g, x1, y0), _at(g, x1, y1), _at(f, x1, y1)], f.basis.x, uv_h, shade)
		run += d
	var e := fr[i1]
	var uv_e: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	_quad(st, [_at(e, x0, y0), _at(e, x1, y0), _at(e, x1, y1), _at(e, x0, y1)], e.basis.z, uv_e, full)
	if i0 > 0:
		var h := fr[i0]
		_quad(st, [_at(h, x0, y0), _at(h, x1, y0), _at(h, x1, y1), _at(h, x0, y1)], -h.basis.z, uv_e, full)


static func _corner(f: Transform3D, c: Vector3, h: Vector3, x: float, y: float, z: float) -> Vector3:
	return _at(f, c.x + x * h.x, c.y + y * h.y, c.z + z * h.z)


## Box in a frame: centre and size in the frame's (right, up, travel) axes.
static func _box(b: Dictionary, key: String, f: Transform3D, c: Vector3, s: Vector3, ao_low: float = 0.6) -> void:
	var st := _st(b, key)
	var h := s * 0.5
	var full: Array[float] = [1.0, 1.0, 1.0, 1.0]
	var shade: Array[float] = [ao_low, ao_low, 1.0, 1.0]
	var lows: Array[float] = [ao_low, ao_low, ao_low, ao_low]
	var uv_x: Array[Vector2] = [Vector2(0, s.y), Vector2(s.z, s.y), Vector2(s.z, 0), Vector2(0, 0)]
	var uv_z: Array[Vector2] = [Vector2(0, s.y), Vector2(s.x, s.y), Vector2(s.x, 0), Vector2(0, 0)]
	var uv_y: Array[Vector2] = [Vector2(0, 0), Vector2(s.x, 0), Vector2(s.x, s.z), Vector2(0, s.z)]
	for k: float in [-1.0, 1.0]:
		var qx: Array[Vector3] = [_corner(f, c, h, k, -1.0, -1.0), _corner(f, c, h, k, -1.0, 1.0), _corner(f, c, h, k, 1.0, 1.0), _corner(f, c, h, k, 1.0, -1.0)]
		var qz: Array[Vector3] = [_corner(f, c, h, -1.0, -1.0, k), _corner(f, c, h, 1.0, -1.0, k), _corner(f, c, h, 1.0, 1.0, k), _corner(f, c, h, -1.0, 1.0, k)]
		var qy: Array[Vector3] = [_corner(f, c, h, -1.0, k, -1.0), _corner(f, c, h, 1.0, k, -1.0), _corner(f, c, h, 1.0, k, 1.0), _corner(f, c, h, -1.0, k, 1.0)]
		_quad(st, qx, f.basis.x * k, uv_x, shade)
		_quad(st, qz, f.basis.z * k, uv_z, shade)
		_quad(st, qy, f.basis.y * k, uv_y, full if k > 0.0 else lows)


static func _col_box(col: StaticBody3D, f: Transform3D, c: Vector3, s: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = s
	cs.shape = shape
	cs.transform = Transform3D(_basis(f), _at(f, c.x, c.y, c.z))
	col.add_child(cs)


## A frame standing on the floor at (s, a), facing spinward, square to the avenue.
static func _floor_frame(route: Dictionary, s: float, a: float) -> Transform3D:
	var p := _to_local(s, a, 0.0, route["radius_m"], route["floor_h"], route["prom_u"], route["prom_z_m"])
	var radial := Vector3(-p.x, -p.y, 0.0).normalized()
	var tang := Vector3(radial.y, -radial.x, 0.0)  # spinward
	return Transform3D(Basis(Vector3.BACK, radial, tang), p)


static func _build_piers(b: Dictionary, col: StaticBody3D, route: Dictionary) -> void:
	var sa: PackedVector2Array = route["sa"]
	var streets: PackedFloat32Array = route["cross_streets"]
	var pts: PackedVector3Array = route["pts"]
	var floor_r: float = float(route["radius_m"]) - float(route["floor_h"])
	var since := 0.0  # the kit's last pier stands 2 m before the hook
	for i in range(1, sa.size()):
		since += pts[i - 1].distance_to(pts[i])
		if since < PIER_STEP:
			continue
		var s := sa[i].x
		var a := sa[i].y
		var rad := sa[i].length()
		if rad > RING_ROAD_IN and rad < RING_ROAD_OUT:
			continue
		var on_street := false
		for st_s in streets:
			if absf(s - st_s) < CROSS_STREET_CLEAR:
				on_street = true
		if on_street:
			continue
		since = 0.0
		var deck_h := floor_r - Vector2(pts[i].x, pts[i].y).length()
		var under := deck_h - DECK_H
		if rad > RING_ROAD_OUT and absf(a) < AVENUE_LEG:
			# Straddle pier: legs either side of the avenue, beam under the girder
			var f := _floor_frame(route, s, 0.0)
			_box(b, "concrete", f, Vector3(0.0, under - 0.55, 0.0), Vector3(AVENUE_LEG * 2.0 + 1.0, 1.1, 1.4))
			for sd: float in [-1.0, 1.0]:
				var leg := Vector3(sd * AVENUE_LEG, (under - 1.1 - 3.0) * 0.5, 0.0)
				var size := Vector3(1.0, under - 1.1 + 3.0, 1.4)
				_box(b, "concrete", f, leg, size)
				_col_box(col, f, leg, size)
		else:
			var f := _floor_frame(route, s, a)
			var c := Vector3(0.0, (under - 3.0) * 0.5, 0.0)
			var size := Vector3(1.6, under + 3.0, 1.6)
			_box(b, "concrete", f, c, size)
			_col_box(col, f, c, size)


## Two side platforms in the kit's manner: lit edge, one canopy wing per side sloping up from the track.
static func _build_terminus(b: Dictionary, col: StaticBody3D, fr: Array[Transform3D], i0: int, i1: int) -> void:
	for sd: float in [-1.0, 1.0]:
		var lo := minf(sd * PLAT_IN, sd * PLAT_OUT)
		var hi := maxf(sd * PLAT_IN, sd * PLAT_OUT)
		_sweep(b, "concrete", fr, i0, i1, lo, hi, 0.02, PLAT_TOP)
		var edge := sd * (DECK_W * 0.5)
		_sweep(b, "concrete", fr, i0, i1, minf(edge, sd * (PLAT_OUT - 0.15)), maxf(edge, sd * (PLAT_OUT - 0.15)), -0.55, 0.02)
		_sweep(b, "gold", fr, i0, i1, sd * (PLAT_IN + 0.22) - 0.14, sd * (PLAT_IN + 0.22) + 0.14, PLAT_TOP, PLAT_TOP + 0.02)
		_rail_run(b, col, fr, i0, i1, sd * (PLAT_OUT - 0.12))
		# canopy
		var c0 := i0 + 1
		var c1 := i1 - 2
		var st := _st(b, "trim" if sd < 0.0 else "concrete")
		var under := _st(b, "soffit")
		var full: Array[float] = [1.0, 1.0, 1.0, 1.0]
		var uv: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		var xi := sd * 1.9
		var xo := sd * (PLAT_OUT + 0.3)
		for i in range(c0, c1):
			var f := fr[i]
			var g := fr[i + 1]
			for lift: float in [0.0, 0.22]:
				var q: Array[Vector3] = [_at(f, xi, 3.75 + lift), _at(g, xi, 3.75 + lift), _at(g, xo, 4.65 + lift), _at(f, xo, 4.65 + lift)]
				_quad(st if lift > 0.0 else under, q, f.basis.y if lift > 0.0 else -f.basis.y, uv, full)
			for lip: Vector2 in [Vector2(xi, 3.75), Vector2(xo, 4.65)]:
				var q2: Array[Vector3] = [_at(f, lip.x, lip.y), _at(g, lip.x, lip.y), _at(g, lip.x, lip.y + 0.22), _at(f, lip.x, lip.y + 0.22)]
				_quad(st, q2, f.basis.x * (-sd if lip.x == xi else sd), uv, full)
		_sweep(b, "glow_warm", fr, c0, c1, xi - 0.06, xi + 0.06, 3.66, 3.75)
		var k := c0
		while k <= c1:
			_box(b, "slate", fr[k], Vector3(sd * 5.6, (PLAT_TOP + 4.3) * 0.5, 0.0), Vector3(0.22, 4.3 - PLAT_TOP, 0.22))
			k += 3
		# footprint collision, one box per route step
		for i in range(i0, i1):
			var len_m := fr[i].origin.distance_to(fr[i + 1].origin)
			_col_box(col, fr[i], Vector3((lo + hi) * 0.5, PLAT_TOP * 0.5 - 0.1, len_m * 0.5), Vector3(hi - lo, PLAT_TOP + 0.2, len_m + 0.05))

	if THROUGH_LINE:
		return
	# Concourse behind the buffer joins the two platforms
	var e := fr[i1]
	_box(b, "concrete", e, Vector3(0.0, -0.05, 2.0), Vector3(PLAT_OUT * 2.0, PLAT_TOP * 2.0 + 0.1, 4.0))
	_col_box(col, e, Vector3(0.0, PLAT_TOP * 0.5 - 0.1, 2.0), Vector3(PLAT_OUT * 2.0, PLAT_TOP + 0.2, 4.0))
	for sd: float in [-1.0, 1.0]:
		_box(b, "amber", e, Vector3(sd * 0.9, 0.6, -0.5), Vector3(0.25, 1.1, 0.25))
		_box(b, "concrete", e, Vector3(sd * (PLAT_OUT - 0.6), -3.0, 2.0), Vector3(1.0, 5.2, 1.0))
		_rail_box(b, col, e, Vector3(sd * (PLAT_OUT - 0.12), PLAT_TOP, 2.0), 4.0, false)
		# close the open ends of the platforms at the approach side
		_rail_box(b, col, fr[i0], Vector3(sd * (PLAT_IN + PLAT_OUT) * 0.5, PLAT_TOP, 0.1), PLAT_OUT - PLAT_IN - 0.3, true)
	_box(b, "crimson", e, Vector3(0.0, 1.05, -0.5), Vector3(2.6, 0.35, 0.3))
	_rail_box(b, col, e, Vector3(0.0, PLAT_TOP, 3.88), PLAT_OUT * 2.0 - 0.3, true)
	# Nobody walks off the platform on to the open viaduct
	_col_box(col, fr[i0], Vector3(0.0, 1.5, 0.0), Vector3(PLAT_IN * 2.0, 3.0, 0.3))
	# Station name over the buffer, read from the platforms and the arriving train
	_box(b, "slate", e, Vector3(0.0, 3.4, 0.9), Vector3(5.2, 1.7, 0.25))
	for sd: float in [-1.0, 1.0]:
		_box(b, "slate", e, Vector3(sd * 2.3, 1.6, 0.9), Vector3(0.2, 2.3, 0.2))
	var sign_q: Array[Vector3] = [_at(e, -2.45, 2.65, 0.76), _at(e, 2.45, 2.65, 0.76), _at(e, 2.45, 4.15, 0.76), _at(e, -2.45, 4.15, 0.76)]
	var sign_uv: Array[Vector2] = [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	var lit: Array[float] = [1.0, 1.0, 1.0, 1.0]
	_quad(_st(b, "bill_jsr"), sign_q, -e.basis.z, sign_uv, lit)


static func _rail_run(b: Dictionary, col: StaticBody3D, fr: Array[Transform3D], i0: int, i1: int, x: float) -> void:
	_sweep(b, "chrome", fr, i0, i1, x - 0.05, x + 0.05, PLAT_TOP + 1.0, PLAT_TOP + 1.08)
	_sweep(b, "slate", fr, i0, i1, x - 0.025, x + 0.025, PLAT_TOP + 0.5, PLAT_TOP + 0.55)
	for i in range(i0, i1 + 1):
		_box(b, "slate", fr[i], Vector3(x, PLAT_TOP + 0.5, 0.0), Vector3(0.08, 1.0, 0.08))
		if i < i1:
			var len_m := fr[i].origin.distance_to(fr[i + 1].origin)
			_col_box(col, fr[i], Vector3(x, PLAT_TOP + 0.55, len_m * 0.5), Vector3(0.12, 1.1, len_m + 0.05))


static func _rail_dims(across: bool, length: float, t: float, h: float) -> Vector3:
	return Vector3(length, h, t) if across else Vector3(t, h, length)


## Straight railing in one frame, `across` the track or along it.
static func _rail_box(b: Dictionary, col: StaticBody3D, f: Transform3D, c: Vector3, length: float, across: bool) -> void:
	_box(b, "chrome", f, c + Vector3(0.0, 1.04, 0.0), _rail_dims(across, length, 0.1, 0.08))
	_box(b, "slate", f, c + Vector3(0.0, 0.52, 0.0), _rail_dims(across, length, 0.05, 0.05))
	for k in range(3):
		var t := (float(k) - 1.0) * (length * 0.5 - 0.06)
		_box(b, "slate", f, c + (Vector3(t, 0.5, 0.0) if across else Vector3(0.0, 0.5, t)), Vector3(0.08, 1.0, 0.08))
	_col_box(col, f, c + Vector3(0.0, 0.55, 0.0), _rail_dims(across, length, 0.12, 1.1))


# ---- train ------------------------------------------------------------------------------------------------

func _setup_train(route: Dictionary, pts: PackedVector3Array, mats: Dictionary) -> void:
	var approach: Array = route["approach"]
	for p: Vector3 in approach:
		_path.append(p)
	for p in pts:
		if _path.is_empty() or _path[_path.size() - 1].distance_to(p) > 0.5:
			_path.append(p)
	var run := 0.0
	for i in range(_path.size()):
		if i > 0:
			run += _path[i - 1].distance_to(_path[i])
		_cum.append(run)

	var b := {}
	var f := Transform3D.IDENTITY
	_box(b, "concrete", f, Vector3(0.0, 1.0, 0.0), Vector3(2.9, 1.1, CAR_LEN))
	_box(b, "accent", f, Vector3(0.0, 1.26, 0.0), Vector3(2.96, 0.32, CAR_LEN + 0.06))
	_box(b, "shop_glass", f, Vector3(0.0, 1.98, 0.0), Vector3(2.84, 0.86, CAR_LEN - 0.04))
	_box(b, "concrete", f, Vector3(0.0, 2.75, 0.0), Vector3(2.8, 0.7, CAR_LEN))
	_box(b, "glow_warm", f, Vector3(0.0, 3.13, 0.0), Vector3(0.5, 0.06, 4.0))
	_box(b, "slate", f, Vector3(0.0, 0.34, 0.0), Vector3(2.2, 0.24, CAR_LEN - 1.6))
	var meshes := {}
	for key: String in b.keys():
		meshes[key] = (b[key] as SurfaceTool).commit()
	for c in range(CARS):
		var car := Node3D.new()
		car.name = "RailCar%d" % c
		for key: String in meshes.keys():
			var mi := MeshInstance3D.new()
			mi.mesh = meshes[key]
			mi.material_override = mats.get(key)
			car.add_child(mi)
		add_child(car)
		_cars.append(car)
	_place_train(0.0)


func _process(delta: float) -> void:
	if _cars.is_empty():
		return
	_time += delta
	_place_train(_time)


## Position is a pure function of time: dwell, run out, dwell, run back.
func _place_train(t: float) -> void:
	var length := CAR_PITCH * float(CARS - 1) + CAR_LEN
	var span := _cum[_cum.size() - 1] - length - STOP_GAP * 2.0
	if span <= 0.0:
		return
	var t_acc := CRUISE / ACCEL
	var d_acc := 0.5 * ACCEL * t_acc * t_acc
	if d_acc * 2.0 > span:
		d_acc = span * 0.5
		t_acc = sqrt(2.0 * d_acc / ACCEL)
	var top := ACCEL * t_acc
	var t_run := t_acc * 2.0 + (span - d_acc * 2.0) / top
	var m := fmod(t, (t_run + DWELL) * 2.0)
	var out := true
	if m >= t_run + DWELL:
		m -= t_run + DWELL
		out = false
	m = maxf(0.0, m - DWELL)
	var d := 0.0
	if m < t_acc:
		d = 0.5 * ACCEL * m * m
	elif m < t_run - t_acc:
		d = d_acc + top * (m - t_acc)
	else:
		var left := t_run - m
		d = span - 0.5 * ACCEL * left * left
	var tail := STOP_GAP + (d if out else span - d)
	for c in range(_cars.size()):
		var centre := tail + CAR_LEN * 0.5 + CAR_PITCH * float(c)
		# Sit each car on its two bogies so it follows curves and the climb
		var p0 := _sample(centre - 3.2)
		var p1 := _sample(centre + 3.2)
		var fr := _frame((p0 + p1) * 0.5, (p1 - p0).normalized())
		_cars[c].transform = Transform3D(_basis(fr), fr.origin)


func _sample(d: float) -> Vector3:
	var n := _cum.size()
	var q := clampf(d, 0.0, _cum[n - 1])
	var i := clampi(_cum.bsearch(q) - 1, 0, n - 2)
	var seg := maxf(_cum[i + 1] - _cum[i], 0.001)
	return _path[i].lerp(_path[i + 1], clampf((q - _cum[i]) / seg, 0.0, 1.0))
