class_name BlockDrag
extends RefCounted

## The maths behind shaping bricks with the mouse (Brickadia style), kept free of input and nodes so it can be tested.
## All positions are in a grid's local space, sizes in cells. A box is [origin, origin + span) in grid axes.
##
## Placing: press on a surface, drag across it, release. The anchor is the empty cell against the face that was
## pressed; the face's axis is the "out" axis. The box covers anchor..current in the two other axes and is `depth`
## cells deep along the out axis, growing away from the face.
##
## Resizing: press on a placed brick's face and drag: that face moves along its axis by whole cells (never below one).


## The axis (0, 1, 2) a normal mostly points along, and whether it points the positive way.
static func dominant_axis(n: Vector3) -> Array:
	var a := n.abs()
	var axis := 0
	if a.y >= a.x and a.y >= a.z:
		axis = 1
	elif a.z >= a.x and a.z >= a.y:
		axis = 2
	return [axis, n[axis] >= 0.0]


## The empty cell just outside a hit face.
static func anchor_cell(hit_local: Vector3, normal_local: Vector3, cell_m: float) -> Vector3i:
	var p := hit_local + normal_local.normalized() * (cell_m * 0.25)
	return Vector3i(floori(p.x / cell_m), floori(p.y / cell_m), floori(p.z / cell_m))


## The unrotated brick size that gives `span` once turned by (rot_y, tilt_x). Turns are quarter turns, so the
## inverse turn just moves sizes between axes.
static func unrotated_size(span: Vector3i, rot_y: int, tilt_x: int) -> Vector3i:
	var b := BlockKit.orientation_basis(rot_y, tilt_x).transposed()
	var v := Vector3(span)
	return Vector3i(
		maxi(1, roundi(absf(b.x.x) * v.x + absf(b.y.x) * v.y + absf(b.z.x) * v.z)),
		maxi(1, roundi(absf(b.x.y) * v.x + absf(b.y.y) * v.y + absf(b.z.y) * v.z)),
		maxi(1, roundi(absf(b.x.z) * v.x + absf(b.y.z) * v.y + absf(b.z.z) * v.z))
	)


## The box dragged out from `anchor` to `current` (both cells in the same layer), `depth` cells along the out axis.
## Returns [origin: Vector3i, span: Vector3i].
static func footprint(anchor: Vector3i, current: Vector3i, axis: int, positive: bool, depth: int) -> Array:
	var origin := Vector3i.ZERO
	var span := Vector3i.ONE
	for k in 3:
		if k == axis:
			var d := maxi(1, depth)
			origin[k] = anchor[k] if positive else anchor[k] - d + 1
			span[k] = d
		else:
			origin[k] = mini(anchor[k], current[k])
			span[k] = absi(current[k] - anchor[k]) + 1
	return [origin, span]


## Moves one face of a box by `steps` cells outward along its own normal (negative steps pull it in).
## The box keeps at least one cell. Returns [origin, span].
static func push_face(origin: Vector3i, span: Vector3i, axis: int, positive: bool, steps: int) -> Array:
	var o := origin
	var s := span
	if positive:
		s[axis] = maxi(1, span[axis] + steps)
	else:
		var far := origin[axis] + span[axis]   # the opposite face stays put
		var lo := mini(origin[axis] - steps, far - 1)
		o[axis] = lo
		s[axis] = far - lo
	return [o, s]


## Where a ray meets the layer of cells at `anchor` across `axis` (the plane through the layer's middle).
## Returns the cell there, or null when the ray runs along the plane or away from it.
static func plane_cell(ray_o: Vector3, ray_d: Vector3, anchor: Vector3i, axis: int, cell_m: float) -> Variant:
	var plane_at := (float(anchor[axis]) + 0.5) * cell_m
	var denom := ray_d[axis]
	if absf(denom) < 1e-5:
		return null
	var t := (plane_at - ray_o[axis]) / denom
	if t <= 0.0:
		return null
	var p := ray_o + ray_d * t
	var c := Vector3i(floori(p.x / cell_m), floori(p.y / cell_m), floori(p.z / cell_m))
	c[axis] = anchor[axis]
	return c


## Whole cells along the line from `p0` in direction `axis_dir` (unit, a grid axis) to the point on it closest to the
## ray: how far a face has been dragged.
static func line_steps(ray_o: Vector3, ray_d: Vector3, p0: Vector3, axis_dir: Vector3, cell_m: float) -> int:
	var w := p0 - ray_o
	var a := axis_dir.dot(axis_dir)
	var b := axis_dir.dot(ray_d)
	var c := ray_d.dot(ray_d)
	var d := axis_dir.dot(w)
	var e := ray_d.dot(w)
	var denom := a * c - b * b
	if absf(denom) < 1e-6:
		return 0
	var s := (b * e - c * d) / denom   # parameter along the face's line
	return roundi(s / cell_m)
