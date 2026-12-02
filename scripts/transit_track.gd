class_name TransitTrack
extends Node3D

## JET ORBITAL track (2026-11-29): the real line the walk-on densha runs on between the docking hall and Promenade Bay.
##
##   hall platform (beside A-1) -> along the hall floor -> portal in the hall's aft wall -> spiral incline tunnel
##   through the 150 m between the hall and the inner bulkhead -> out of a portal at the bulkhead's rim -> down the
##   funnel wall on trestles like a funicular -> fillet onto a viaduct over the fore sea (tunnel through the fore
##   ridge) -> over the shore, curve onto the spinward avenue -> through the old terminus -> the StationRail line into
##   the promenade platform.
##
## Everything is laid out in the spinning drum's own frame and this node is a child of the drum, so the line turns
## with the station. `pts` is the path of the car's floor centre (the car's origin), hall first; the deck top sits
## EYE below it, like StationRail's PLAT_TOP. The ride's speed profile (accelerate, cruise, brake for curves and the
## stations) is solved so the whole run takes exactly `ride_s`.

enum Kind { HALL, TUNNEL, FUNNEL, VIADUCT, CUT, RAIL }

const EYE := 0.45                 # car floor above the deck top (StationRail.PLAT_TOP)
const DECK_W := 6.8
const DECK_H := 1.5
const HALF_GAUGE := 1.1
const STEP := 4.0
const FUNNEL_CLEAR := 12.5        # car floor this far in from the funnel wall (radially); clears its light rings
const SPIRAL := 0.47              # the incline tunnel turns this far round the axis (rad) to ease its grade
const TUNNEL_END_R := StationPort.FUNNEL_OUT_R - FUNNEL_CLEAR
const DRIFT_END_Z := 12700.0      # down the funnel the line swings back to the land corridor's angle by here
const FILLET := 150.0             # smooth-max width (m of height) between the funnel slope and the viaduct
const AVENUE_RUN := 45.0          # straight on past the old terminus, between the last two blocks
const CURVE_R := 240.0            # avenue -> fore heading
const CRUISE_H := 200.0           # car floor over the habitat floor out over the sea
const CURVE_END_H := 185.0
const TUBE_R := 4.6
const TUBE_UP := 1.6
const PIER_STEP := 40.0
const TRESTLE_STEP := 32.0
const ACCEL := 120.0              # m/s2 (the rider is in the stable copy; this is only how it looks)
const LAT_ACCEL := 150.0
const CAP := {Kind.HALL: 40.0, Kind.TUNNEL: 140.0, Kind.RAIL: 70.0}

var pts := PackedVector3Array()
var kinds := PackedByteArray()
var cum := PackedFloat32Array()
var length := 0.0
var ride_s := 30.0
var cruise := 0.0
var _times := PackedFloat32Array()   # hall -> promenade, time at each point
var hall_door := {}
var bulkhead_door := {}


## Append the JET ORBITAL viaduct's (s, z) footprint onto StationRail's corridor so NagaiCity & StationCover
## clear buildings, houses and trees along the full train path (no clipping through interior geometry).
static func extend_corridor(rail: Dictionary, floor_r: float, prom_u: float, prom_z_m: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var base: PackedVector2Array = rail.get("corridor", PackedVector2Array())
	out.append_array(base)
	var r_pts: PackedVector3Array = rail.get("pts", PackedVector3Array())
	if r_pts.is_empty():
		return out
	var e := r_pts[r_pts.size() - 1]
	var h_e := floor_r - Vector2(e.x, e.y).length()
	var u_e := atan2(e.y, e.x)
	var r_s := floor_r - h_e
	var lc := AVENUE_RUN + CURVE_R * PI * 0.5
	var n_arc := maxi(8, int(ceil(lc / 24.0)))
	for k in range(1, n_arc + 1):
		var l := lc * float(k) / float(n_arc)
		var s_add := l
		var zz := e.z
		if l > AVENUE_RUN:
			var ph := (l - AVENUE_RUN) / CURVE_R
			s_add = AVENUE_RUN + CURVE_R * sin(ph)
			zz = e.z + CURVE_R * (1.0 - cos(ph))
		var u_pt := u_e + s_add / r_s
		var s_rel := wrapf(u_pt - prom_u, -PI, PI) * r_s
		out.append(Vector2(s_rel, zz - prom_z_m))
	var u_line := u_e + (AVENUE_RUN + CURVE_R) / r_s
	var z_start := e.z + CURVE_R
	var z_end := StationPort.FUNNEL_IN_Z
	var n_str := maxi(8, int(ceil((z_end - z_start) / 48.0)))
	for k in range(1, n_str + 1):
		var zz := lerpf(z_start, z_end, float(k) / float(n_str))
		var s_rel := wrapf(u_line - prom_u, -PI, PI) * (floor_r - CRUISE_H)
		out.append(Vector2(s_rel, zz - prom_z_m))
	return out


## hall_xf / prom_xf: the parked cars (drum coordinates). rail_pts / rail_cum: StationRail's deck-top path in drum
## coordinates, from the promenade platform out to its far end, and d_car the distance along it of the promenade car.
static func create(hall_xf: Transform3D, prom_xf: Transform3D, rail_pts: PackedVector3Array, rail_cum: PackedFloat32Array,
		d_car: float, ground: Callable, p_ride_s: float) -> TransitTrack:
	var t := TransitTrack.new()
	t.name = "JetOrbitalTrack"
	t.ride_s = p_ride_s
	t._plan(hall_xf, prom_xf, rail_pts, rail_cum, d_car, ground)
	t._solve_profile()
	t._build(ground)
	return t


static func _pr(ang: float, z: float, r: float) -> Vector3:
	return Vector3(cos(ang) * r, sin(ang) * r, z)


static func _up(p: Vector3) -> Vector3:
	return -Vector3(p.x, p.y, 0.0).normalized()


static func funnel_r(z: float) -> float:
	return lerpf(StationPort.FUNNEL_OUT_R, StationPort.FUNNEL_IN_R, (StationPort.BULKHEAD_Z - z) / (StationPort.BULKHEAD_Z - StationPort.FUNNEL_IN_Z))


static func _smax(a: float, b: float, k: float) -> float:
	var h := maxf(k - absf(a - b), 0.0) / k
	return maxf(a, b) + h * h * k * 0.25


static func _hermite(p0: float, m0: float, p1: float, m1: float, q: float) -> float:
	var q2 := q * q
	var q3 := q2 * q
	return (2.0 * q3 - 3.0 * q2 + 1.0) * p0 + (q3 - 2.0 * q2 + q) * m0 + (-2.0 * q3 + 3.0 * q2) * p1 + (q3 - q2) * m1


func _add(p: Vector3, k: int) -> void:
	if not pts.is_empty() and pts[pts.size() - 1].distance_to(p) < 0.25:
		return
	pts.append(p)
	kinds.append(k)


func _plan(hall_xf: Transform3D, prom_xf: Transform3D, rail_pts: PackedVector3Array, rail_cum: PackedFloat32Array, d_car: float, ground: Callable) -> void:
	var floor_r := StationFlightVolume.FLOOR_R
	var h0 := hall_xf.origin
	var a_h := atan2(h0.y, h0.x)
	var r_h := Vector2(h0.x, h0.y).length()
	# Where the promenade side starts: StationRail's far end, its car floor, heading spinward (+u)
	var e := rail_pts[rail_pts.size() - 1]
	e += _up(e) * EYE
	var u_e := atan2(e.y, e.x)
	var h_e := floor_r - Vector2(e.x, e.y).length()
	var r_s := floor_r - h_e
	var u_c := u_e + (AVENUE_RUN + CURVE_R) / r_s
	var z_c := e.z + CURVE_R
	var a_top := a_h + SPIRAL

	# 1. Along the hall floor from the platform to the aft wall
	var z := h0.z
	while z > StationBerths.HALL_Z0:
		_add(_pr(a_h, z, r_h), Kind.HALL)
		z -= STEP
	# 2. Spiral incline tunnel to the inner bulkhead's rim, leaving at the funnel's grade
	var tz := StationBerths.HALL_Z0 - StationPort.BULKHEAD_Z
	var grade := (StationPort.FUNNEL_IN_R - StationPort.FUNNEL_OUT_R) / (StationPort.BULKHEAD_Z - StationPort.FUNNEL_IN_Z)
	var n := 90
	for i in n:
		var q := float(i) / float(n)
		_add(_pr(a_h + SPIRAL * smoothstep(0.0, 1.0, q), lerpf(StationBerths.HALL_Z0, StationPort.BULKHEAD_Z, q),
			_hermite(r_h, 0.0, TUNNEL_END_R, grade * tz, q)), Kind.TUNNEL)
	hall_door = {"ang": a_h, "r": r_h}
	bulkhead_door = {"ang": a_top, "r": TUNNEL_END_R}
	# 3. Down the funnel wall and out over the sea to the shore, swinging back to the land corridor's angle
	z = StationPort.BULKHEAD_Z
	while z > z_c:
		var ang := u_c + (a_top - u_c) * smoothstep(DRIFT_END_Z, StationPort.BULKHEAD_Z, z)
		var h_land := CURVE_END_H + (CRUISE_H - CURVE_END_H) * smoothstep(z_c, z_c + 700.0, z)
		var h_fun := floor_r - (funnel_r(z) - FUNNEL_CLEAR) if z > StationPort.FUNNEL_IN_Z - 400.0 else -1e9
		var h := _smax(h_land, h_fun, FILLET)
		_add(_pr(ang, z, floor_r - h), Kind.FUNNEL if h_fun > h_land else Kind.VIADUCT)
		z -= STEP
	# 4. Quarter curve onto the spinward avenue and straight on to the old terminus (built promenade-first, then reversed)
	var lc := AVENUE_RUN + CURVE_R * PI * 0.5
	var arc: Array[Vector3] = []
	var steps := int(ceil(lc / STEP))
	for i in range(steps + 1):
		var l := lc * float(i) / float(steps)
		var s := l
		var zz := e.z
		if l > AVENUE_RUN:
			var ph := (l - AVENUE_RUN) / CURVE_R
			s = AVENUE_RUN + CURVE_R * sin(ph)
			zz = e.z + CURVE_R * (1.0 - cos(ph))
		var h := lerpf(h_e, CURVE_END_H, smoothstep(0.0, lc, l))
		arc.append(_pr(u_e + s / r_s, zz, floor_r - h))
	arc.reverse()
	for p in arc:
		_add(p, Kind.VIADUCT)
	# 5. StationRail from its far end back to the promenade car
	var i_car := rail_cum.bsearch(d_car)
	for i in range(rail_pts.size() - 1, i_car - 1, -1):
		var p := rail_pts[i]
		_add(p + _up(p) * EYE, Kind.RAIL)
	pts[pts.size() - 1] = prom_xf.origin
	kinds[kinds.size() - 1] = Kind.RAIL

	# Where the land stands above the deck, the viaduct goes through it in a tunnel
	for i in pts.size():
		if kinds[i] == Kind.VIADUCT and ground.is_valid():
			var p := pts[i]
			var h := floor_r - Vector2(p.x, p.y).length()
			if p.z < StationPort.FUNNEL_IN_Z and float(ground.call(atan2(p.y, p.x), p.z)) > h - EYE - 1.0:
				kinds[i] = Kind.CUT
	var run := 0.0
	cum.resize(pts.size())
	for i in pts.size():
		if i > 0:
			run += pts[i - 1].distance_to(pts[i])
		cum[i] = run
	length = run


## Speed caps (station areas, curvature), then the fastest cruise that still makes the run take ride_s.
func _solve_profile() -> void:
	var cnt := pts.size()
	var cap := PackedFloat32Array()
	cap.resize(cnt)
	for i in cnt:
		var c := float(CAP.get(kinds[i], 1e9))
		var a := pts[maxi(0, i - 3)]
		var b := pts[i]
		var d := pts[mini(cnt - 1, i + 3)]
		var d1 := (b - a)
		var d2 := (d - b)
		if d1.length() > 0.1 and d2.length() > 0.1:
			var turn := d1.normalized().angle_to(d2.normalized())
			var k := turn / maxf(0.5 * (d1.length() + d2.length()), 0.1)
			if k > 1e-6:
				c = minf(c, sqrt(LAT_ACCEL / k))
		cap[i] = c
	var lo := 20.0
	var hi := 3000.0
	for it in 40:
		var mid := (lo + hi) * 0.5
		if _run_time(cap, mid) > ride_s:
			lo = mid
		else:
			hi = mid
	cruise = hi
	_run_time(cap, cruise, true)
	if absf(_times[cnt - 1] - ride_s) > 0.05:
		# Even flat out the run is longer than ride_s: squeeze the clock evenly
		var k := ride_s / _times[cnt - 1]
		for i in cnt:
			_times[i] *= k


func _run_time(cap: PackedFloat32Array, v_max: float, keep: bool = false) -> float:
	var cnt := pts.size()
	var v := PackedFloat32Array()
	v.resize(cnt)
	for i in cnt:
		v[i] = minf(cap[i], v_max)
	v[0] = 0.0
	v[cnt - 1] = 0.0
	for i in range(1, cnt):
		v[i] = minf(v[i], sqrt(v[i - 1] * v[i - 1] + 2.0 * ACCEL * (cum[i] - cum[i - 1])))
	for i in range(cnt - 2, -1, -1):
		v[i] = minf(v[i], sqrt(v[i + 1] * v[i + 1] + 2.0 * ACCEL * (cum[i + 1] - cum[i])))
	var t := 0.0
	if keep:
		_times.resize(cnt)
		_times[0] = 0.0
	for i in range(1, cnt):
		t += (cum[i] - cum[i - 1]) / maxf(0.5 * (v[i] + v[i - 1]), 0.05)
		if keep:
			_times[i] = t
	return t


## Distance along the line (from the hall) at ride time t, either way.
func distance_at(t: float, to_promenade: bool) -> float:
	if not to_promenade:
		return distance_at(ride_s - t, true)  # the run home is the run out played backwards
	var tt := clampf(t, 0.0, ride_s)
	var cnt := _times.size()
	var i := clampi(_times.bsearch(tt) - 1, 0, cnt - 2)
	var span := maxf(_times[i + 1] - _times[i], 1e-5)
	return lerpf(cum[i], cum[i + 1], clampf((tt - _times[i]) / span, 0.0, 1.0))


func sample(d: float) -> Vector3:
	var cnt := cum.size()
	var q := clampf(d, 0.0, length)
	var i := clampi(cum.bsearch(q) - 1, 0, cnt - 2)
	var seg := maxf(cum[i + 1] - cum[i], 0.001)
	return pts[i].lerp(pts[i + 1], clampf((q - cum[i]) / seg, 0.0, 1.0))


func kind_at(d: float) -> int:
	return kinds[clampi(cum.bsearch(clampf(d, 0.0, length)), 0, kinds.size() - 1)]


## The car's pose (drum coordinates) at distance d: floor centre on the line, front (-Z) toward the promenade, up
## square to the track and as near the station's "up" (toward the axis) as the grade allows.
func pose_at(d: float) -> Transform3D:
	var p := sample(d)
	var a := sample(d - 6.0)
	var b := sample(d + 6.0)
	var fwd := b - a
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var up := _up(p)
	if absf(fwd.dot(up)) > 0.97:
		up = fwd.cross(Vector3.RIGHT).normalized()
	return Transform3D(Basis.looking_at(fwd, up), p)


# ---- geometry ---------------------------------------------------------------------------------------------

func _frame(i: int) -> Transform3D:
	var cnt := pts.size()
	var fwd := (pts[mini(cnt - 1, i + 1)] - pts[maxi(0, i - 1)]).normalized()
	var right := fwd.cross(_up(pts[i])).normalized()
	var up := right.cross(fwd).normalized()
	return Transform3D(Basis(right, up, fwd), pts[i])


static func _at(f: Transform3D, x: float, y: float, z: float = 0.0) -> Vector3:
	return f.origin + f.basis.x * x + f.basis.y * y + f.basis.z * z


static func _mat(col: Color, glow: float = 0.0) -> ShaderMaterial:
	return PS2MaterialLib.make_material(col, null, Vector2.ONE, col if glow > 0.0 else Color.BLACK, glow, Color(0.20, 0.26, 0.42))


func _st(b: Dictionary, key: String) -> SurfaceTool:
	if not b.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		b[key] = st
	return b[key]


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(n)
		st.add_vertex(v)


## A box section (x0..x1 across, y0..y1 up from the car floor) swept between frames f and g.
static func _seg_box(st: SurfaceTool, f: Transform3D, g: Transform3D, x0: float, x1: float, y0: float, y1: float, bottom: bool = true) -> void:
	_quad(st, _at(f, x0, y1), _at(f, x1, y1), _at(g, x1, y1), _at(g, x0, y1), f.basis.y)
	_quad(st, _at(f, x1, y1), _at(f, x1, y0), _at(g, x1, y0), _at(g, x1, y1), f.basis.x)
	_quad(st, _at(f, x0, y0), _at(f, x0, y1), _at(g, x0, y1), _at(g, x0, y0), -f.basis.x)
	if bottom:
		_quad(st, _at(f, x1, y0), _at(f, x0, y0), _at(g, x0, y0), _at(g, x1, y0), -f.basis.y)


## A box with centre c and size s in frame basis (x across, y up, z along).
static func _box(st: SurfaceTool, basis: Basis, c: Vector3, s: Vector3) -> void:
	var bx := basis.x.normalized() * s.x * 0.5
	var by := basis.y.normalized() * s.y * 0.5
	var bz := basis.z.normalized() * s.z * 0.5
	for ax: Array in [[bx, by, bz], [-bx, by, -bz], [by, bz, bx], [-by, bz, -bx], [bz, bx, by], [-bz, bx, -by]]:
		var n: Vector3 = ax[0]
		var u: Vector3 = ax[1]
		var v: Vector3 = ax[2]
		var o := c + n
		_quad(st, o - u - v, o + u - v, o + u + v, o - u + v, n.normalized())


func _build(ground: Callable) -> void:
	var mats := {
		"concrete": _mat(Color(0.62, 0.62, 0.64), 0.02),
		"slate": _mat(Color(0.20, 0.22, 0.26), 0.02),
		"chrome": _mat(Color(0.86, 0.88, 0.92), 0.25),
		"glow_cyan": _mat(Color(0.30, 0.86, 1.0), 1.8),
		"amber": _mat(Color(1.0, 0.64, 0.20), 1.6),
		"tube": _mat(Color(0.30, 0.32, 0.36), 0.06),
		"tube_light": _mat(Color(0.95, 0.97, 1.0), 2.6),
		"pier": _mat(Color(0.70, 0.70, 0.72), 0.02),
	}
	var b := {}
	var cnt := pts.size()
	var frames: Array[Transform3D] = []
	for i in cnt:
		frames.append(_frame(i))
	var w := DECK_W * 0.5
	var deck_top := -EYE
	var floor_r := StationFlightVolume.FLOOR_R
	var next_pier := 0.0
	var next_light := 0.0
	for i in cnt - 1:
		var k := kinds[i]
		var k2 := kinds[i + 1]
		if k == Kind.RAIL:
			continue
		var f := frames[i]
		var g := frames[i + 1]
		if k == Kind.HALL:
			# Rails laid in the hall floor, a dark bed and the yellow line at the edges
			_seg_box(_st(b, "slate"), f, g, -1.6, 1.6, 0.03, 0.05, false)
			for sd: float in [-1.0, 1.0]:
				_seg_box(_st(b, "chrome"), f, g, sd * HALF_GAUGE - 0.08, sd * HALF_GAUGE + 0.08, 0.03, 0.13, false)
				_seg_box(_st(b, "amber"), f, g, sd * 2.3 - 0.12, sd * 2.3 + 0.12, 0.03, 0.05, false)
			continue
		# Deck, ballast, rails
		_seg_box(_st(b, "concrete"), f, g, -w, w, deck_top - DECK_H, deck_top)
		_seg_box(_st(b, "slate"), f, g, -(w - 0.7), w - 0.7, deck_top, deck_top + 0.12, false)
		for sd: float in [-1.0, 1.0]:
			_seg_box(_st(b, "chrome"), f, g, sd * HALF_GAUGE - 0.08, sd * HALF_GAUGE + 0.08, deck_top + 0.12, deck_top + 0.24, false)
		if k == Kind.VIADUCT or k == Kind.FUNNEL:
			for sd: float in [-1.0, 1.0]:
				_seg_box(_st(b, "glow_cyan"), f, g, sd * w - 0.06, sd * w + 0.06, deck_top - 0.30, deck_top - 0.10, false)
		if k == Kind.TUNNEL or k == Kind.CUT:
			_tube(_st(b, "tube"), f, g)
			if cum[i] >= next_light:
				next_light = cum[i] + 18.0
				_box(_st(b, "tube_light"), f.basis, _at(f, 0.0, TUBE_UP + TUBE_R - 0.35), Vector3(1.4, 0.12, 6.0))
				for sd: float in [-1.0, 1.0]:
					_box(_st(b, "amber"), f.basis, _at(f, sd * (TUBE_R - 0.4), 0.4), Vector3(0.12, 0.18, 2.0))
		if (k == Kind.TUNNEL or k == Kind.CUT) != (k2 == Kind.TUNNEL or k2 == Kind.CUT) or (i == 0 and k == Kind.TUNNEL):
			_portal(_st(b, "concrete"), _st(b, "amber"), g)
		# Piers down to the land or the sea; trestles down to the funnel wall
		if cum[i] >= next_pier and (k == Kind.VIADUCT or k == Kind.FUNNEL):
			var p := pts[i]
			var ang := atan2(p.y, p.x)
			var r_top := Vector2(p.x, p.y).length() + EYE + DECK_H
			var r_bot := r_top
			if k == Kind.FUNNEL and p.z > StationPort.FUNNEL_IN_Z:
				r_bot = funnel_r(p.z) + 2.0
				next_pier = cum[i] + TRESTLE_STEP
			else:
				var gh := float(ground.call(ang, p.z)) if ground.is_valid() else 0.0
				r_bot = floor_r - gh + 2.0
				if p.z > StationPort.FUNNEL_IN_Z:
					r_bot = minf(r_bot, funnel_r(p.z) + 2.0)
				next_pier = cum[i] + PIER_STEP
			if r_bot - r_top > 1.5:
				var dn := -_up(p)
				var tang := Vector3(-sin(ang), cos(ang), 0.0)
				var pb := Basis(tang, -dn, Vector3.BACK)
				var hgt := r_bot - r_top
				var c := Vector3(cos(ang) * (r_top + hgt * 0.5), sin(ang) * (r_top + hgt * 0.5), p.z)
				var thick := clampf(1.6 + hgt * 0.012, 1.6, 4.5)
				_box(_st(b, "pier"), pb, c, Vector3(thick, hgt, thick))
				_box(_st(b, "pier"), f.basis, _at(f, 0.0, deck_top - DECK_H - 0.5), Vector3(DECK_W - 0.6, 1.0, 2.6))
	for key: String in b.keys():
		var mi := MeshInstance3D.new()
		mi.name = "Track_" + key
		mi.mesh = (b[key] as SurfaceTool).commit()
		mi.material_override = mats[key]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


## Octagonal tunnel lining between two frames, seen from inside.
static func _tube(st: SurfaceTool, f: Transform3D, g: Transform3D) -> void:
	var sides := 8
	for s in sides:
		var a0 := TAU * (float(s) + 0.5) / float(sides)
		var a1 := TAU * (float(s) + 1.5) / float(sides)
		var p0 := _at(f, sin(a0) * TUBE_R, TUBE_UP + cos(a0) * TUBE_R)
		var p1 := _at(f, sin(a1) * TUBE_R, TUBE_UP + cos(a1) * TUBE_R)
		var q0 := _at(g, sin(a0) * TUBE_R, TUBE_UP + cos(a0) * TUBE_R)
		var q1 := _at(g, sin(a1) * TUBE_R, TUBE_UP + cos(a1) * TUBE_R)
		var am := (a0 + a1) * 0.5
		var n := -(f.basis.x * sin(am) + f.basis.y * cos(am)).normalized()
		_quad(st, p0, p1, q1, q0, n)


## Portal frame where the line goes into (or out of) a tunnel.
static func _portal(st: SurfaceTool, st_glow: SurfaceTool, f: Transform3D) -> void:
	var bz := f.basis
	for sd: float in [-1.0, 1.0]:
		_box(st, bz, _at(f, sd * (TUBE_R + 0.6), TUBE_UP - 0.4), Vector3(1.2, TUBE_R * 2.0 + 1.2, 1.6))
	_box(st, bz, _at(f, 0.0, TUBE_UP + TUBE_R + 0.6), Vector3(TUBE_R * 2.0 + 2.4, 1.2, 1.6))
	_box(st_glow, bz, _at(f, 0.0, TUBE_UP + TUBE_R + 0.6, 0.0) - bz.z.normalized() * 0.82, Vector3(TUBE_R * 2.0, 0.3, 0.04))


## Cut a doorway into one of the station's flat end walls (a disc mesh round the axis at `z`), where the line goes
## through it. Rebuilds the node's mesh; the material stays.
static func cut_door(mi: MeshInstance3D, z: float, r_in: float, r_out: float, door_ang: float, half_w: float, door_r0: float, door_r1: float) -> void:
	if mi == null:
		return
	var segs := 96
	var hw := half_w / maxf(door_r0, 1.0)
	var angles: Array[float] = []
	for i in segs:
		angles.append(-PI + TAU * float(i) / float(segs))
	var lo := wrapf(door_ang - hw, -PI, PI)
	var hi := wrapf(door_ang + hw, -PI, PI)
	angles.append(lo)
	angles.append(hi)
	angles.sort()
	angles.append(angles[0] + TAU)
	var rings: Array = [[r_in, door_r0, false], [door_r0, door_r1, true], [door_r1, r_out, false]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring: Array in rings:
		var ra: float = clampf(ring[0], r_in, r_out)
		var rb: float = clampf(ring[1], r_in, r_out)
		if rb - ra < 0.01:
			continue
		for i in angles.size() - 1:
			var a0 := angles[i]
			var a1 := angles[i + 1]
			if a1 - a0 < 1e-6:
				continue
			if ring[2] and absf(wrapf((a0 + a1) * 0.5 - door_ang, -PI, PI)) < hw:
				continue
			_quad(st, _pr(a0, z, ra), _pr(a1, z, ra), _pr(a1, z, rb), _pr(a0, z, rb), Vector3.BACK)
	mi.mesh = st.commit()
