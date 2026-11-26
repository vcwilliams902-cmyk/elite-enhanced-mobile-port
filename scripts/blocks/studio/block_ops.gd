class_name BlockOps
extends RefCounted

## Pure WorldEdit + BrickCAD operations on BlockGrid (region selection, copy/cut/paste,
## rotate/flip clipboard, stack, move, fill, walls, hollow, replace/paint, symmetry math,
## and WorldEdit-style command parsing). Kept free of UI so it can be unit-tested cleanly.


## Normalize two corner cells (inclusive) into [lo, hi) half-open bounds.
static func region_bounds(pos1: Vector3i, pos2: Vector3i) -> Array:
	var lo := Vector3i(mini(pos1.x, pos2.x), mini(pos1.y, pos2.y), mini(pos1.z, pos2.z))
	var hi := Vector3i(maxi(pos1.x, pos2.x) + 1, maxi(pos1.y, pos2.y) + 1, maxi(pos1.z, pos2.z) + 1)
	return [lo, hi]


## All brick IDs in `grid` whose bounding box overlaps [lo, hi).
static func bricks_in_region(grid: BlockGrid, lo: Vector3i, hi: Vector3i) -> Array[int]:
	var out: Array[int] = []
	for id: int in grid.bricks.keys():
		var r: Dictionary = grid.bricks[id]
		var bo: Vector3i = r["origin"]
		var bh: Vector3i = bo + (r["span"] as Vector3i)
		if bo.x < hi.x and bh.x > lo.x and bo.y < hi.y and bh.y > lo.y and bo.z < hi.z and bh.z > lo.z:
			out.append(id)
	return out


## Tight [lo, hi) bounding box of a list of brick IDs. Returns [ZERO, ZERO] when empty.
static func bricks_bounds(grid: BlockGrid, ids: Array) -> Array:
	var lo := Vector3i(2147483647, 2147483647, 2147483647)
	var hi := Vector3i(-2147483647, -2147483647, -2147483647)
	var found := false
	for raw_id in ids:
		var id := int(raw_id)
		if not grid.bricks.has(id):
			continue
		found = true
		var r: Dictionary = grid.bricks[id]
		var bo: Vector3i = r["origin"]
		var bh: Vector3i = bo + (r["span"] as Vector3i)
		lo = Vector3i(mini(lo.x, bo.x), mini(lo.y, bo.y), mini(lo.z, bo.z))
		hi = Vector3i(maxi(hi.x, bh.x), maxi(hi.y, bh.y), maxi(hi.z, bh.z))
	if not found:
		return [Vector3i.ZERO, Vector3i.ZERO]
	return [lo, hi]


## Mirror a brick's origin across axis (0 = X, 2 = Z) around `center_cell` (grid boundary X = center_cell).
static func mirror_origin(origin: Vector3i, span: Vector3i, axis: int, center_cell: int = 0) -> Vector3i:
	var o := origin
	o[axis] = 2 * center_cell - origin[axis] - span[axis]
	return o


## Mirror a 90-degree yaw step across axis (0 = X mirror, 2 = Z mirror).
## Matches Godot's right-handed Y rotation (0: +Z front, 1: +X, 2: -Z, 3: -X).
static func mirror_rot_y(rot_y: int, axis: int) -> int:
	var r := ((rot_y % 4) + 4) % 4
	if axis == 0:
		# X mirror flips +X <-> -X (1 <-> 3), keeps +Z (0) and -Z (2)
		return (4 - r) % 4
	if axis == 2:
		# Z mirror flips +Z <-> -Z (0 <-> 2), keeps +X (1) and -X (3)
		return (2 - r + 4) % 4
	return r


## Copy all bricks overlapping [lo, hi) into a clipboard dictionary anchored at `lo`.
static func copy_region(grid: BlockGrid, lo: Vector3i, hi: Vector3i) -> Dictionary:
	var ids := bricks_in_region(grid, lo, hi)
	var list: Array = []
	for id: int in ids:
		var snap := BlockHistory.snapshot(grid.bricks[id])
		snap["origin"] = (snap["origin"] as Vector3i) - lo
		list.append(snap)
	return {
		"cell_m": grid.cell_m,
		"size": hi - lo,
		"bricks": list,
	}


## Copy a specific set of brick IDs into a clipboard anchored at their tight minimum corner.
static func copy_bricks(grid: BlockGrid, ids: Array) -> Dictionary:
	var b := bricks_bounds(grid, ids)
	var lo: Vector3i = b[0]
	var hi: Vector3i = b[1]
	var list: Array = []
	for raw_id in ids:
		var id := int(raw_id)
		if not grid.bricks.has(id):
			continue
		var snap := BlockHistory.snapshot(grid.bricks[id])
		snap["origin"] = (snap["origin"] as Vector3i) - lo
		list.append(snap)
	return {
		"cell_m": grid.cell_m,
		"size": hi - lo,
		"bricks": list,
	}


## Rotate (90-degree Y steps) and/or flip (X / Z) a clipboard in-place, returning a new clipboard.
static func transform_clipboard(clip: Dictionary, rot_y_steps: int = 0, flip_x: bool = false, flip_z: bool = false) -> Dictionary:
	if clip.is_empty():
		return {}
	var sz: Vector3i = clip["size"]
	var bricks: Array = []
	for raw: Dictionary in clip["bricks"]:
		bricks.append(raw.duplicate(true))

	var steps := ((rot_y_steps % 4) + 4) % 4
	for _s in steps:
		var next_sz := Vector3i(sz.z, sz.y, sz.x)
		for b: Dictionary in bricks:
			var base: Vector3i = b["size"]
			var ry := int(b["rot_y"])
			var tx := int(b["tilt_x"])
			var yaw := float((b.get("props", {}) as Dictionary).get("yaw", 0.0))
			var sp := BlockKit.span_of(base, ry, tx, yaw)
			var o: Vector3i = b["origin"]
			# +90 deg around Y: (x, z) -> (z, sz.x - x - sp.x)
			var no := Vector3i(o.z, o.y, sz.x - o.x - sp.x)
			b["origin"] = no
			b["rot_y"] = (ry + 1) % 4
		sz = next_sz

	if flip_x:
		for b: Dictionary in bricks:
			var base: Vector3i = b["size"]
			var ry := int(b["rot_y"])
			var tx := int(b["tilt_x"])
			var yaw := float((b.get("props", {}) as Dictionary).get("yaw", 0.0))
			var sp := BlockKit.span_of(base, ry, tx, yaw)
			var o: Vector3i = b["origin"]
			b["origin"] = Vector3i(sz.x - o.x - sp.x, o.y, o.z)
			b["rot_y"] = mirror_rot_y(ry, 0)

	if flip_z:
		for b: Dictionary in bricks:
			var base: Vector3i = b["size"]
			var ry := int(b["rot_y"])
			var tx := int(b["tilt_x"])
			var yaw := float((b.get("props", {}) as Dictionary).get("yaw", 0.0))
			var sp := BlockKit.span_of(base, ry, tx, yaw)
			var o: Vector3i = b["origin"]
			b["origin"] = Vector3i(o.x, o.y, sz.z - o.z - sp.z)
			b["rot_y"] = mirror_rot_y(ry, 2)

	return {
		"cell_m": float(clip.get("cell_m", BlockKit.CELL_M)),
		"size": sz,
		"bricks": bricks,
	}


## Paste a clipboard at `target_origin`. Returns array of newly placed brick IDs.
static func paste_clipboard(
	grid: BlockGrid,
	clip: Dictionary,
	target_origin: Vector3i,
	history: BlockHistory = null,
	overwrite: bool = false,
	label: String = "Paste"
) -> Array[int]:
	var placed: Array[int] = []
	if clip.is_empty():
		return placed
	var list: Array = clip.get("bricks", [])
	if list.is_empty():
		return placed

	var own_tx := history != null and not history.is_open()
	if own_tx:
		history.begin(label)

	if overwrite:
		var sz: Vector3i = clip["size"]
		var existing := bricks_in_region(grid, target_origin, target_origin + sz)
		for eid: int in existing:
			if grid.bricks.has(eid):
				if history != null:
					history.record_remove(grid.bricks[eid])
				grid.remove_brick(eid)

	for b: Dictionary in list:
		var o: Vector3i = (b["origin"] as Vector3i) + target_origin
		var id := grid.place_brick(
			o,
			String(b["part"]),
			String(b["mat"]),
			int(b["rot_y"]),
			int(b["tilt_x"]),
			true,
			b["size"] as Vector3i,
			(b.get("props", {}) as Dictionary).duplicate(true)
		)
		if id != -1:
			placed.append(id)
			if history != null:
				history.record_add(grid.bricks[id])

	grid.flush()
	if own_tx:
		history.commit()
	return placed


## Remove all bricks overlapping [lo, hi). Returns count removed.
static func clear_region(grid: BlockGrid, lo: Vector3i, hi: Vector3i, history: BlockHistory = null) -> int:
	var ids := bricks_in_region(grid, lo, hi)
	if ids.is_empty():
		return 0
	var own_tx := history != null and not history.is_open()
	if own_tx:
		history.begin("Clear Region")
	var removed := 0
	for id: int in ids:
		if grid.bricks.has(id):
			if history != null:
				history.record_remove(grid.bricks[id])
			if grid.remove_brick(id):
				removed += 1
	grid.flush()
	if own_tx:
		history.commit()
	return removed


## Fill [lo, hi) with a part + material. Uses one stretched brick when stretchable; tiles otherwise.
static func fill_region(
	grid: BlockGrid,
	lo: Vector3i,
	hi: Vector3i,
	part_id: String,
	mat_id: String,
	rot_y: int = 0,
	tilt_x: int = 0,
	history: BlockHistory = null,
	overwrite: bool = true
) -> int:
	var span := hi - lo
	if span.x <= 0 or span.y <= 0 or span.z <= 0:
		return 0
	var own_tx := history != null and not history.is_open()
	if own_tx:
		history.begin("Fill Region")
	if overwrite:
		clear_region(grid, lo, hi, history)

	var part := BlockKit.get_part(part_id)
	var count := 0
	if BlockKit.is_stretchable(part):
		var unrot := BlockDrag.unrotated_size(span, rot_y, tilt_x)
		var id := grid.place_brick(lo, part_id, mat_id, rot_y, tilt_x, true, unrot)
		if id != -1:
			count += 1
			if history != null:
				history.record_add(grid.bricks[id])
	else:
		var step := grid.part_span(part_id, rot_y, tilt_x)
		var x := lo.x
		while x + step.x <= hi.x:
			var y := lo.y
			while y + step.y <= hi.y:
				var z := lo.z
				while z + step.z <= hi.z:
					var id := grid.place_brick(Vector3i(x, y, z), part_id, mat_id, rot_y, tilt_x)
					if id != -1:
						count += 1
						if history != null:
							history.record_add(grid.bricks[id])
					z += step.z
				y += step.y
			x += step.x
	grid.flush()
	if own_tx:
		history.commit()
	return count


## Build 4 perimeter walls around [lo, hi) with given thickness (in cells).
static func walls_region(
	grid: BlockGrid,
	lo: Vector3i,
	hi: Vector3i,
	part_id: String,
	mat_id: String,
	thickness: int = 1,
	history: BlockHistory = null
) -> int:
	var span := hi - lo
	var t := maxi(1, thickness)
	if span.x <= 0 or span.y <= 0 or span.z <= 0:
		return 0
	if span.x <= 2 * t or span.z <= 2 * t:
		return fill_region(grid, lo, hi, part_id, mat_id, 0, 0, history, true)

	var own_tx := history != null and not history.is_open()
	if own_tx:
		history.begin("Walls")
	clear_region(grid, lo, hi, history)
	var placed := 0
	# North (-Z) and South (+Z) full width
	placed += fill_region(grid, lo, Vector3i(hi.x, hi.y, lo.z + t), part_id, mat_id, 0, 0, history, false)
	placed += fill_region(grid, Vector3i(lo.x, lo.y, hi.z - t), hi, part_id, mat_id, 0, 0, history, false)
	# West (-X) and East (+X) between N/S walls
	placed += fill_region(grid, Vector3i(lo.x, lo.y, lo.z + t), Vector3i(lo.x + t, hi.y, hi.z - t), part_id, mat_id, 0, 0, history, false)
	placed += fill_region(grid, Vector3i(hi.x - t, lo.y, lo.z + t), Vector3i(hi.x, hi.y, hi.z - t), part_id, mat_id, 0, 0, history, false)
	grid.flush()
	if own_tx:
		history.commit()
	return placed


## Clear bricks strictly inside [lo + t, hi - t).
static func hollow_region(grid: BlockGrid, lo: Vector3i, hi: Vector3i, thickness: int = 1, history: BlockHistory = null) -> int:
	var t := maxi(1, thickness)
	var ilo := lo + Vector3i(t, t, t)
	var ihi := hi - Vector3i(t, t, t)
	if ilo.x >= ihi.x or ilo.y >= ihi.y or ilo.z >= ihi.z:
		return 0
	var own_tx := history != null and not history.is_open()
	if own_tx:
		history.begin("Hollow Region")
	var removed := clear_region(grid, ilo, ihi, history)
	if own_tx:
		history.commit()
	return removed


## Replace material on bricks in [lo, hi). If `from_mat` is "", paints ALL bricks in the region.
static func replace_material(
	grid: BlockGrid,
	lo: Vector3i,
	hi: Vector3i,
	from_mat: String,
	to_mat: String,
	history: BlockHistory = null
) -> int:
	var ids := bricks_in_region(grid, lo, hi)
	return paint_bricks(grid, ids, to_mat, from_mat, history)


## Repaint a list of brick IDs to `to_mat` (optionally filtering by `from_mat`).
static func paint_bricks(
	grid: BlockGrid,
	ids: Array,
	to_mat: String,
	from_mat: String = "",
	history: BlockHistory = null
) -> int:
	if to_mat == "" or not BlockKit.all_material_ids().has(to_mat):
		return 0
	var own_tx := history != null and not history.is_open()
	if own_tx:
		history.begin("Paint" if from_mat == "" else "Replace %s -> %s" % [from_mat, to_mat])
	var changed := 0
	for raw_id in ids:
		var id := int(raw_id)
		if not grid.bricks.has(id) or grid.is_module_brick(id):
			continue
		var r: Dictionary = grid.bricks[id]
		if from_mat != "" and String(r["mat"]) != from_mat:
			continue
		if String(r["mat"]) == to_mat:
			continue
		var before := BlockHistory.snapshot(r)
		var after := before.duplicate(true)
		after["mat"] = to_mat
		grid.remove_brick(id)
		var nid := grid.place_brick(
			after["origin"] as Vector3i,
			String(after["part"]),
			to_mat,
			int(after["rot_y"]),
			int(after["tilt_x"]),
			true,
			after["size"] as Vector3i,
			(after.get("props", {}) as Dictionary).duplicate(true)
		)
		if nid != -1:
			changed += 1
			if history != null:
				history.record_modify(before, after)
	grid.flush()
	if own_tx:
		history.commit()
	return changed


## WorldEdit //stack: repeat `ids` `count` times along unit `dir` by their tight bounding-box extent + `gap`.
static func stack_bricks(
	grid: BlockGrid,
	ids: Array,
	count: int,
	dir: Vector3i,
	history: BlockHistory = null,
	gap: int = 0
) -> Array[int]:
	var placed: Array[int] = []
	if ids.is_empty() or count <= 0 or dir == Vector3i.ZERO:
		return placed
	var clip := copy_bricks(grid, ids)
	var b := bricks_bounds(grid, ids)
	var lo: Vector3i = b[0]
	var sz: Vector3i = clip["size"]
	var step := Vector3i(
		dir.x * (sz.x + gap),
		dir.y * (sz.y + gap),
		dir.z * (sz.z + gap)
	)
	if step == Vector3i.ZERO:
		return placed

	var own_tx := history != null and not history.is_open()
	if own_tx:
		history.begin("Stack x%d" % count)
	for i in range(1, count + 1):
		var target := lo + step * i
		var added := paste_clipboard(grid, clip, target, history, false)
		placed.append_array(added)
	if own_tx:
		history.commit()
	return placed


## Move a set of bricks by `delta` cells. Returns the new brick IDs.
static func move_bricks(
	grid: BlockGrid,
	ids: Array,
	delta: Vector3i,
	history: BlockHistory = null
) -> Array[int]:
	var moved: Array[int] = []
	if ids.is_empty() or delta == Vector3i.ZERO:
		return moved
	var snaps: Array = []
	for raw_id in ids:
		var id := int(raw_id)
		if grid.bricks.has(id):
			snaps.append({"id": id, "snap": BlockHistory.snapshot(grid.bricks[id])})
	if snaps.is_empty():
		return moved

	var own_tx := history != null and not history.is_open()
	if own_tx:
		history.begin("Move (%d,%d,%d)" % [delta.x, delta.y, delta.z])

	# Remove all first so bricks moving into each other's old footprints don't collide
	for item: Dictionary in snaps:
		var id := int(item["id"])
		if grid.bricks.has(id):
			if history != null:
				history.record_remove(grid.bricks[id])
			grid.remove_brick(id)

	var failed := false
	for item: Dictionary in snaps:
		var s: Dictionary = item["snap"]
		var nid := grid.place_brick(
			(s["origin"] as Vector3i) + delta,
			String(s["part"]),
			String(s["mat"]),
			int(s["rot_y"]),
			int(s["tilt_x"]),
			true,
			s["size"] as Vector3i,
			(s.get("props", {}) as Dictionary).duplicate(true)
		)
		if nid == -1:
			failed = true
			break
		moved.append(nid)
		if history != null:
			history.record_add(grid.bricks[nid])

	if failed:
		# Roll back any already-placed bricks and restore originals
		for mid: int in moved:
			grid.remove_brick(mid)
		moved.clear()
		for item: Dictionary in snaps:
			var s: Dictionary = item["snap"]
			var rid := BlockHistory._place_snapshot(grid, s)
			if rid != -1:
				moved.append(rid)
		if own_tx:
			history.cancel()
		grid.flush()
		return []

	grid.flush()
	if own_tx:
		history.commit()
	return moved


## Parse a direction word (+x, -x, east, west, up, down, north, south, etc.) into a unit Vector3i.
static func parse_dir(token: String, fallback_forward: Vector3i = Vector3i(0, 0, -1)) -> Vector3i:
	match token.to_lower():
		"up", "u", "+y", "y":
			return Vector3i(0, 1, 0)
		"down", "d", "-y":
			return Vector3i(0, -1, 0)
		"east", "e", "right", "+x", "x":
			return Vector3i(1, 0, 0)
		"west", "w", "left", "-x":
			return Vector3i(-1, 0, 0)
		"south", "s", "back", "+z", "z":
			return Vector3i(0, 0, 1)
		"north", "n", "front", "fwd", "-z":
			return Vector3i(0, 0, -1)
		"me", "look":
			return fallback_forward
	return Vector3i.ZERO


## Parse a WorldEdit-style command line into {"cmd": String, "args": PackedStringArray}.
static func parse_command(raw: String) -> Dictionary:
	var s := raw.strip_edges()
	while s.begins_with("/") or s.begins_with(":"):
		s = s.substr(1)
	s = s.strip_edges()
	if s == "":
		return {"cmd": "", "args": PackedStringArray()}
	var parts := s.split(" ", false)
	var cmd := parts[0].to_lower()
	var args := PackedStringArray()
	for i in range(1, parts.size()):
		args.append(parts[i])
	return {"cmd": cmd, "args": args}
