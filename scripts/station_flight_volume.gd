class_name StationFlightVolume
extends RefCounted

## Where a ship can and cannot be around one station: open space, the mail slot, the tunnel, the funnel and the
## habitat. Positions are in station coordinates (axis +Z, real metres). The ship is a handful of hull points, and
## city buildings are boxes, so nothing here needs the physics engine.

enum Region { SPACE, SLOT, TUNNEL, FUNNEL, HABITAT }

const NagaiCity := preload("res://scripts/nagai_city.gd")

const FLOOR_R := 3560.0
const DECK_H := 161.25
const HUB_FLAT_R := 110.0
const AFT_Z := -13250.0
const GROUND_CHECK_R := 2600.0  # inside this radius (960 m up) there is never ground; see StationHeightmap.MAX_M

## Hull extents from the ship origin, in ship axes (-Z is the nose). The gear feet are the tail point.
## Measured on the flown ship at 3.8x (tests/ship_size_probe.gd, 2026-11-29): nose 77 m ahead, drive 35 m behind,
## and the Alcubierre rings span 126 m across and 59 m top to bottom, so the ring of hull points is an ellipse.
const NOSE := Vector3(0.0, 0.0, -77.0)
const TAIL := Vector3(0.0, 0.0, 35.0)
const RING_R := 63.0
const RING_RY := 29.5
const RING_Z := 0.4
const HULL_SPHERE_R := 63.0

var heightmap: StationHeightmap  # the same one the terrain mesh was drawn from
var pad_pos := Vector3.ZERO  # drum coordinates
var _hull: Array[Vector3] = []
var hull_sphere_r := HULL_SPHERE_R          # building clearance around each city probe point
var _city_probe := Vector3(0.0, 0.0, -27.0)  # second city probe, toward the nose
var _city: Array[PackedFloat32Array] = []   # u0, u1, z0, z1, top height
var _city_grid: Dictionary = {}             # Vector2i cell -> PackedInt32Array
const CELL_M := 128.0


func _init() -> void:
	set_ship_hull(NOSE.z, TAIL.z, RING_R, RING_RY, RING_RY, RING_Z, HULL_SPHERE_R)


## Size the collision hull to the ship being flown. The ring is an ellipse with separate up and down radii, so a
## ship whose origin sits on its belly (the Starter) can touch the pad instead of hovering on a big ship's ring.
func set_ship_hull(nose_z: float, tail_z: float, ring_r: float, ring_up: float, ring_down: float, ring_z: float, sphere_r: float) -> void:
	_hull = [Vector3(0.0, 0.0, nose_z), Vector3(0.0, 0.0, tail_z)]
	for i in 8:
		var a := TAU * float(i) / 8.0
		var s := sin(a)
		_hull.append(Vector3(cos(a) * ring_r, s * (ring_up if s >= 0.0 else ring_down), ring_z))
	hull_sphere_r = sphere_r
	_city_probe = Vector3(0.0, 0.0, nose_z * 0.35)


## Building footprints recorded while the city was generated.
func set_city_boxes(boxes: Array[PackedFloat32Array]) -> void:
	_city = boxes
	_city_grid.clear()
	for i in _city.size():
		var b := _city[i]
		var s0 := floori(minf(b[0], b[1]) * FLOOR_R / CELL_M)
		var s1 := floori(maxf(b[0], b[1]) * FLOOR_R / CELL_M)
		for s in range(s0, s1 + 1):
			for z in range(floori(b[2] / CELL_M), floori(b[3] / CELL_M) + 1):
				var key := Vector2i(posmod(s, _ring_cells()), z)
				if not _city_grid.has(key):
					_city_grid[key] = PackedInt32Array()
				var list: PackedInt32Array = _city_grid[key]
				list.append(i)
				_city_grid[key] = list


func _ring_cells() -> int:
	return floori(TAU * FLOOR_R / CELL_M) + 1


## Which part of the station a point is in.
func region_at(p: Vector3) -> Region:
	var r := Vector2(p.x, p.y).length()
	if p.z >= StationPort.SLOT_FACE_Z or p.z <= AFT_Z - 200.0 or r >= _wall_mid(p.z):
		return Region.SPACE
	if p.z >= StationPort.SLOT_BACK_Z:
		return Region.SLOT
	if p.z >= StationPort.BULKHEAD_Z:
		return Region.TUNNEL
	if p.z >= StationPort.FUNNEL_IN_Z:
		return Region.FUNNEL
	return Region.HABITAT


## Radius halfway through the station wall at this z: inside of it is the interior, outside of it is space.
func _wall_mid(z: float) -> float:
	if z < StationPort.FUNNEL_IN_Z:
		return 3880.0
	if z < StationPort.BULKHEAD_Z:
		return lerpf(3880.0, 1900.0, inverse_lerp(StationPort.FUNNEL_IN_Z, StationPort.BULKHEAD_Z, z))
	if z < StationBerths.HALL_Z0:
		return lerpf(StationPort.FUNNEL_OUT_R, StationBerths.HALL_R, inverse_lerp(StationPort.BULKHEAD_Z, StationBerths.HALL_Z0, z))
	if StationBerths.in_hall(z):
		return StationBerths.BERTH_FLOOR_R + 40.0  # the docking hall, pad pits included
	return 200.0


## Ground or sea height (metres above the floor radius) at a drum-coordinate point.
func ground_height(u: float, z: float) -> float:
	var du := wrapf(u - InteriorGen.PROM_U_CENTER, -PI, PI) * FLOOR_R
	var dz := z - InteriorGen.PROM_Z_CENTER * 100.0
	if du * du + dz * dz < HUB_FLAT_R * HUB_FLAT_R:
		return DECK_H
	return maxf(heightmap.water_at(u, z), heightmap.height_at(u, z))


func _support(basis: Basis, dir: Vector3) -> float:
	var best := -INF
	for p in _hull:
		best = maxf(best, (basis * p).dot(dir))
	return best


## Push the ship out of anything it is touching. Inputs and outputs are in station coordinates.
## drum_angle is the drum's turn about Z relative to the station node.
func resolve(p: Vector3, basis: Basis, vel: Vector3, drum_angle: float) -> Dictionary:
	var out := {"hit": false, "push": Vector3.ZERO, "vel": vel, "impact": 0.0}
	match region_at(p):
		Region.SPACE:
			_resolve_space(p, basis, drum_angle, out)
		Region.SLOT:
			_resolve_slot(p, basis, drum_angle, out)
		Region.TUNNEL:
			_resolve_tunnel(p, basis, drum_angle, out)
		_:
			_resolve_interior(p, basis, drum_angle, out)
	return out


func _contact(out: Dictionary, normal: Vector3, depth: float) -> void:
	if depth <= 0.0:
		return
	out["hit"] = true
	out["push"] = (out["push"] as Vector3) + normal * depth
	var v: Vector3 = out["vel"]
	var vn := v.dot(normal)
	if vn < 0.0:
		out["vel"] = v - normal * (vn * 1.25)
		out["impact"] = maxf(float(out["impact"]), -vn)


func _radial(p: Vector3) -> Vector3:
	var r := Vector2(p.x, p.y)
	return Vector3(r.x, r.y, 0.0).normalized() if r.length() > 0.5 else Vector3.UP


func _resolve_space(p: Vector3, basis: Basis, drum_angle: float, out: Dictionary) -> void:
	var n := _radial(p)
	var r := Vector2(p.x, p.y).length()
	# Slot face, coming in from outside
	if p.z >= StationPort.SLOT_FACE_Z:
		var ax := StationPort.SLOT_FACE_Z - (p.z - _support(basis, Vector3.FORWARD))
		if ax > 0.0 and r < StationPort.HUB_R + RING_R:
			_resolve_slot_edge(p, basis, drum_angle, out, ax, Vector3.BACK)
		return
	if p.z > StationPort.SEAM_Z:
		_contact(out, n, StationPort.HUB_R + _support(basis, -n) - r)
	# Drum, counterweight ring and tapered nose
	if p.z >= -15800.0 and p.z <= 16650.0:
		var shell := 4260.0
		if absf(p.z) <= 1050.0:
			shell = 6550.0
		elif p.z > 13800.0:
			shell = lerpf(3650.0, 1700.0, clampf((p.z - 13800.0) / 2850.0, 0.0, 1.0))
		_contact(out, n, shell + 8.0 - r)


## A ship half through the rotating letterbox: push it back out, or sideways into the gap, whichever is shorter.
func _resolve_slot_edge(p: Vector3, basis: Basis, drum_angle: float, out: Dictionary, axial: float, axial_normal: Vector3) -> void:
	var rot_to_slot := Basis(Vector3.BACK, -drum_angle)
	var rot_from_slot := Basis(Vector3.BACK, drum_angle)
	var lp := rot_to_slot * p
	var lb := rot_to_slot * basis
	var sx := signf(lp.x) if absf(lp.x) > 0.01 else 1.0
	var sy := signf(lp.y) if absf(lp.y) > 0.01 else 1.0
	var px := absf(lp.x) + _support(lb, Vector3(sx, 0.0, 0.0)) - StationPort.SLOT_HALF_W
	var py := absf(lp.y) + _support(lb, Vector3(0.0, sy, 0.0)) - StationPort.SLOT_HALF_H
	if px <= 0.0 and py <= 0.0:
		return
	if axial < maxf(px, py):
		_contact(out, axial_normal, axial)
	else:
		if px > 0.0:
			_contact(out, rot_from_slot * Vector3(-sx, 0.0, 0.0), px)
		if py > 0.0:
			_contact(out, rot_from_slot * Vector3(0.0, -sy, 0.0), py)


func _resolve_slot(p: Vector3, basis: Basis, drum_angle: float, out: Dictionary) -> void:
	_resolve_slot_edge(p, basis, drum_angle, out, INF, Vector3.BACK)


func _resolve_tunnel(p: Vector3, basis: Basis, drum_angle: float, out: Dictionary) -> void:
	var n := _radial(p)
	var r := Vector2(p.x, p.y).length()
	if StationBerths.in_hall(p.z):
		_resolve_hall(p, basis, drum_angle, n, r, out)
	else:
		_contact(out, -n, r + _support(basis, n) - StationPort.BORE_R)
	var ax := p.z + _support(basis, Vector3.BACK) - StationPort.SLOT_BACK_Z
	if ax > 0.0:
		_resolve_slot_edge(p, basis, drum_angle, out, ax, Vector3.FORWARD)


## Docking hall: its round floor (or the pit under a pad), the pit's sides, and the two end walls round the bore.
func _resolve_hall(p: Vector3, basis: Basis, drum_angle: float, n: Vector3, r: float, out: Dictionary) -> void:
	var b := StationBerths.berth_at(r, atan2(p.y, p.x) - drum_angle, p.z)
	if b.is_empty():
		_contact(out, -n, r + _support(basis, n) - StationBerths.HALL_R)
	else:
		var a := float(b["ang"]) + drum_angle
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var hw := float(b["half_w"])
		_contact(out, -d, p.dot(d) + _support(basis, d) - StationBerths.BERTH_FLOOR_R)
		# Pit sides and ends only matter once the hull is down in the pit
		if p.dot(d) + _support(basis, d) > StationBerths.HALL_R:
			_contact(out, -t, p.dot(t) + _support(basis, t) - hw)
			_contact(out, t, -p.dot(t) + _support(basis, -t) - hw)
	# End walls: fore wall opens at BORE_R (mail-slot tunnel); aft structural ring opens wide at AFT_GATE_R
	var reach := r + _support(basis, n)
	if reach > StationPort.BORE_R:
		_contact(out, Vector3.FORWARD, p.z + _support(basis, Vector3.BACK) - StationBerths.HALL_Z1)
	if reach > StationPort.AFT_GATE_R:
		_contact(out, Vector3.BACK, StationBerths.HALL_Z0 - (p.z - _support(basis, Vector3.FORWARD)))


func _resolve_interior(p: Vector3, basis: Basis, drum_angle: float, out: Dictionary) -> void:
	var n := _radial(p)
	var r := Vector2(p.x, p.y).length()

	_contact(out, Vector3.BACK, AFT_Z - (p.z - _support(basis, Vector3.FORWARD)))

	# Open structural collar around the aft gateway ring
	var ax := p.z + _support(basis, Vector3.BACK) - StationPort.BULKHEAD_Z
	if ax > 0.0:
		var rd := r + RING_R - StationPort.AFT_GATE_R
		if rd > 0.0:
			if ax < rd:
				_contact(out, Vector3.FORWARD, ax)
			else:
				_contact(out, -n, rd)

	if p.z >= StationPort.FUNNEL_IN_Z:
		var wall := lerpf(StationPort.FUNNEL_IN_R, StationPort.FUNNEL_OUT_R, inverse_lerp(StationPort.FUNNEL_IN_Z, StationPort.BULKHEAD_Z, p.z))
		_contact(out, -n, r + _support(basis, n) - wall)
		return

	if r < GROUND_CHECK_R - 50.0:
		return  # above the highest peak
	# Ground: deepest hull point wins
	var deepest := 0.0
	var deep_n := -n
	for hp in _hull:
		var q := p + basis * hp
		var qr := Vector2(q.x, q.y).length()
		if qr < GROUND_CHECK_R:
			continue
		var depth := qr - (FLOOR_R - ground_height(atan2(q.y, q.x) - drum_angle, q.z))
		if depth > deepest:
			deepest = depth
			deep_n = -_radial(q)
	_contact(out, deep_n, deepest)

	for c: Vector3 in [p, p + basis * _city_probe]:
		_resolve_city(c, drum_angle, out)


## One hull sphere against nearby building boxes, in unrolled (arc, z, height) space.
func _resolve_city(c: Vector3, drum_angle: float, out: Dictionary) -> void:
	var r := Vector2(c.x, c.y).length()
	var u := wrapf(atan2(c.y, c.x) - drum_angle, -PI, PI)
	var h := FLOOR_R - r
	if h > 460.0:
		return
	var up := -_radial(c)
	var tangent := Vector3(up.y, -up.x, 0.0)  # direction of growing u
	var cs := floori(fposmod(u, TAU) * FLOOR_R / CELL_M)
	var cz := floori(c.z / CELL_M)
	var seen := {}
	for ds in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			var key := Vector2i(posmod(cs + ds, _ring_cells()), cz + dz)
			if not _city_grid.has(key):
				continue
			for idx in (_city_grid[key] as PackedInt32Array):
				if seen.has(idx):
					continue
				seen[idx] = true
				var b := _city[idx]
				if h > b[4] + hull_sphere_r:
					continue
				var um := 0.5 * (b[0] + b[1])
				var off_s := wrapf(u - um, -PI, PI) * r
				var half_s := 0.5 * absf(b[1] - b[0]) * r
				var near := Vector3(
					clampf(off_s, -half_s, half_s),
					clampf(c.z, b[2], b[3]),
					minf(h, b[4]))
				var d := Vector3(off_s, c.z, h) - near
				var dist := d.length()
				if dist >= hull_sphere_r:
					continue
				if dist < 0.01:
					# Centre is inside the walls: leave by the nearest side, or over the roof
					var ss := 1.0 if off_s >= 0.0 else -1.0
					var sz := 1.0 if c.z >= 0.5 * (b[2] + b[3]) else -1.0
					var gap_s := half_s - absf(off_s)
					var gap_z := (b[3] - c.z) if sz > 0.0 else (c.z - b[2])
					var gap_h := b[4] - h
					if gap_h <= minf(gap_s, gap_z):
						_contact(out, up, gap_h + hull_sphere_r)
					elif gap_s <= gap_z:
						_contact(out, tangent * ss, gap_s + hull_sphere_r)
					else:
						_contact(out, Vector3.BACK * sz, gap_z + hull_sphere_r)
					continue
				d /= dist
				_contact(out, (tangent * d.x + Vector3.BACK * d.y + up * d.z).normalized(), hull_sphere_r - dist)
