class_name BlockGrid
extends Node3D

## A snapped LEGO-bit brick grid (Blockland / Avorion hybrid) at any cell size (0.5 m, 2.5 m, 25 m).
## Bricks are plain data. The grid is split into CHUNK_CELLS^3 chunks; each chunk draws as ONE merged
## mesh (one surface per material, faces hidden by solid neighbours left out) and has ONE StaticBody3D
## whose solid cube cells are greedy-merged into few boxes. Chunks rebuild lazily (deferred, or flush()).
## Rotor parts still mount recursive spinning sub-grids (grid-in-grid). JSON save/load via to_dict/from_dict.

signal grid_changed

## Chunk edge length in cells. 16 keeps a rebuild cheap enough to do on every placed brick.
const CHUNK_CELLS := 16
## Physics layer (bit index 19 = layer 20) of module pick boxes: building rays see it, walkers do not,
## so players can walk inside hollow modules such as the 5-deck ship core.
const PICK_LAYER_BIT := 19
## Footprints larger than this are checked against the brick list instead of cell by cell.
const CELL_SCAN_LIMIT := 4096

@export var grid_name: String = "CoreGrid"
@export var cell_m: float = BlockKit.CELL_M
@export var is_subgrid: bool = false
@export var spin_rpm: float = 0.0
## In-game use (e.g. a ship blueprint riding on HeroShip): modules skip their model and pick box when false,
## chunks skip their physics body when collision is off, and bricks whose role is in skip_roles are not drawn.
@export var render_modules: bool = true
@export var collision_enabled: bool = true
var skip_roles: Dictionary = {}

## brick_id (int) -> {id, part, mat, origin (Vector3i), rot_y, tilt_x, span (Vector3i), chunk (Vector3i), subgrid,
##   module (Node3D, modules only)}. Module footprints are NOT written into `cells` (an O'Neill hull would be
##   hundreds of millions of cells); they are kept as boxes in `_modules`.
var bricks: Dictionary = {}
## cell (Vector3i) -> brick_id (int)
var cells: Dictionary = {}
var _next_id: int = 1
## module brick_id -> true
var _modules: Dictionary = {}

## chunk key (Vector3i) -> {"ids": Dictionary(brick_id -> true), "node": Node3D or null}
var _chunks: Dictionary = {}
var _dirty: Dictionary = {}
var _flush_queued: bool = false

static var _arrays_cache: Dictionary = {}
static var _box_shape_cache: Dictionary = {}


func _process(delta: float) -> void:
	if is_subgrid and absf(spin_rpm) > 0.001:
		rotate_object_local(Vector3.UP, spin_rpm * TAU / 60.0 * delta)


## Check whether every cell in the brick's rotated footprint is free.
func can_place(origin: Vector3i, part_id: String, rot_y: int = 0, tilt_x: int = 0) -> bool:
	var part := BlockKit.get_part(part_id)
	var kind := 0
	if BlockKit.is_module(part):
		kind = 2 if bool(part.get("hollow", false)) else 1
	return box_free(origin, part_span(part_id, rot_y, tilt_x), kind)


## Rotated footprint in cells of a part on this grid (modules depend on cell_m).
func part_span(part_id: String, rot_y: int = 0, tilt_x: int = 0) -> Vector3i:
	return BlockKit.rotated_size(BlockKit.part_cells(BlockKit.get_part(part_id), cell_m), rot_y, tilt_x)


## True when the cell box [origin, origin + span) is free for a part of `kind`:
## 0 = brick, 1 = solid module, 2 = hollow module. Modules never overlap each other; bricks may sit
## inside hollow modules (and a hollow module may be placed around existing bricks).
func box_free(origin: Vector3i, span: Vector3i, kind: int = 0) -> bool:
	var hi := origin + span
	for mid: int in _modules.keys():
		var m: Dictionary = bricks[mid]
		if kind == 0 and bool(BlockKit.get_part(String(m["part"])).get("hollow", false)):
			continue
		if _boxes_overlap(origin, hi, m["origin"] as Vector3i, (m["origin"] as Vector3i) + (m["span"] as Vector3i)):
			return false
	if kind == 2:
		return true
	var vol := span.x * span.y * span.z
	if vol > CELL_SCAN_LIMIT and bricks.size() < vol:
		# Big box, fewer bricks than cells: test each brick's box instead of every cell.
		for id: int in bricks.keys():
			if _modules.has(id):
				continue
			var r: Dictionary = bricks[id]
			if _boxes_overlap(origin, hi, r["origin"] as Vector3i, (r["origin"] as Vector3i) + (r["span"] as Vector3i)):
				return false
		return true
	for x in range(origin.x, hi.x):
		for y in range(origin.y, hi.y):
			for z in range(origin.z, hi.z):
				if cells.has(Vector3i(x, y, z)):
					return false
	return true


static func _boxes_overlap(a_lo: Vector3i, a_hi: Vector3i, b_lo: Vector3i, b_hi: Vector3i) -> bool:
	return a_lo.x < b_hi.x and b_lo.x < a_hi.x and a_lo.y < b_hi.y and b_lo.y < a_hi.y and a_lo.z < b_hi.z and b_lo.z < a_hi.z


## Place a brick at integer cell `origin`. Returns the new brick_id, or -1 if blocked.
func place_brick(
	origin: Vector3i,
	part_id: String,
	mat_id: String = "",
	rot_y: int = 0,
	tilt_x: int = 0,
	spawn_rotor_hub: bool = true
) -> int:
	if not can_place(origin, part_id, rot_y, tilt_x):
		return -1
	var part := BlockKit.get_part(part_id)
	var resolved_mat := mat_id if mat_id != "" else String(part.get("mat", ""))
	var ry := ((rot_y % 4) + 4) % 4
	var tx := ((tilt_x % 4) + 4) % 4
	var span := BlockKit.rotated_size(BlockKit.part_cells(part, cell_m), ry, tx)
	var id := _next_id
	_next_id += 1
	var ck := chunk_of(origin)

	if BlockKit.is_module(part):
		var mrec := {
			"id": id, "part": part_id, "mat": resolved_mat, "origin": origin,
			"rot_y": ry, "tilt_x": tx, "span": span, "chunk": ck, "subgrid": null, "module": null,
		}
		bricks[id] = mrec
		_modules[id] = true
		mrec["module"] = _build_module_node(id, part)
		grid_changed.emit()
		return id

	var subgrid: BlockGrid = null
	if String(part.get("role", "")) == "rotor":
		subgrid = _attach_rotor_subgrid(id, origin, span, ry, tx, float(part.get("default_rpm", 6.0)), spawn_rotor_hub)

	var rec := {
		"id": id,
		"part": part_id,
		"mat": resolved_mat,
		"origin": origin,
		"rot_y": ry,
		"tilt_x": tx,
		"span": span,
		"chunk": ck,
		"subgrid": subgrid,
	}
	bricks[id] = rec
	for x in range(origin.x, origin.x + span.x):
		for y in range(origin.y, origin.y + span.y):
			for z in range(origin.z, origin.z + span.z):
				cells[Vector3i(x, y, z)] = id
	if not _chunks.has(ck):
		_chunks[ck] = {"ids": {}, "node": null}
	(_chunks[ck]["ids"] as Dictionary)[id] = true
	_mark_dirty_around(rec)

	grid_changed.emit()
	return id


## Remove a brick by id (and any sub-grid mounted on it).
func remove_brick(brick_id: int) -> bool:
	if not bricks.has(brick_id):
		return false
	var rec: Dictionary = bricks[brick_id]
	if _modules.has(brick_id):
		var mnode: Node = rec.get("module", null)
		if mnode != null and is_instance_valid(mnode):
			mnode.queue_free()
		_modules.erase(brick_id)
		bricks.erase(brick_id)
		grid_changed.emit()
		return true
	var origin: Vector3i = rec["origin"]
	var span: Vector3i = rec["span"]
	for x in range(origin.x, origin.x + span.x):
		for y in range(origin.y, origin.y + span.y):
			for z in range(origin.z, origin.z + span.z):
				cells.erase(Vector3i(x, y, z))
	var ck: Vector3i = rec["chunk"]
	if _chunks.has(ck):
		(_chunks[ck]["ids"] as Dictionary).erase(brick_id)
	var sub: BlockGrid = rec.get("subgrid", null)
	if sub != null and is_instance_valid(sub):
		sub.queue_free()
	_mark_dirty_around(rec)
	bricks.erase(brick_id)
	grid_changed.emit()
	return true


func clear_all() -> void:
	for id: int in bricks.keys():
		var sub: BlockGrid = bricks[id].get("subgrid", null)
		if sub != null and is_instance_valid(sub):
			sub.queue_free()
		var mnode: Node = bricks[id].get("module", null)
		if mnode != null and is_instance_valid(mnode):
			mnode.queue_free()
	for ck: Vector3i in _chunks.keys():
		var n: Node = _chunks[ck]["node"]
		if n != null and is_instance_valid(n):
			n.queue_free()
	bricks.clear()
	cells.clear()
	_chunks.clear()
	_dirty.clear()
	_modules.clear()
	_next_id = 1
	grid_changed.emit()


## Which chunk a cell belongs to.
static func chunk_of(cell: Vector3i) -> Vector3i:
	return Vector3i(
		floori(float(cell.x) / CHUNK_CELLS),
		floori(float(cell.y) / CHUNK_CELLS),
		floori(float(cell.z) / CHUNK_CELLS)
	)


## Local transform of a brick (center + orientation), as its mesh is drawn.
func brick_local_transform(brick_id: int) -> Transform3D:
	var rec: Dictionary = bricks[brick_id]
	return Transform3D(
		BlockKit.orientation_basis(int(rec["rot_y"]), int(rec["tilt_x"])),
		brick_center_local(rec["origin"] as Vector3i, rec["span"] as Vector3i, cell_m)
	)


## The brick a raycast hit on this grid landed on (-1 if none): steps just inside the hit face.
func brick_id_at_hit(hit_world_pos: Vector3, hit_world_normal: Vector3) -> int:
	var inv := (global_transform if is_inside_tree() else transform).affine_inverse()
	var local_pos := inv * hit_world_pos
	var local_n := (inv.basis * hit_world_normal).normalized()
	var probe := local_pos - local_n * (cell_m * 0.25)
	var cell := Vector3i(floori(probe.x / cell_m), floori(probe.y / cell_m), floori(probe.z / cell_m))
	var id := int(cells.get(cell, -1))
	if id > 0:
		return id
	return module_at_cell(cell)


## The module whose footprint holds `cell`, or -1.
func module_at_cell(cell: Vector3i) -> int:
	for mid: int in _modules.keys():
		var m: Dictionary = bricks[mid]
		if _boxes_overlap(cell, cell + Vector3i.ONE, m["origin"] as Vector3i, (m["origin"] as Vector3i) + (m["span"] as Vector3i)):
			return mid
	return -1


func is_module_brick(brick_id: int) -> bool:
	return _modules.has(brick_id)


## The instanced model root of a module brick (null for plain bricks).
func module_node(brick_id: int) -> Node3D:
	if not _modules.has(brick_id):
		return null
	return bricks[brick_id].get("module", null)


## Snap points of a module: every node named Mount_* or Marker_* in its model,
## as [{"name": String, "transform": Transform3D in this grid's local space}].
func get_module_mounts(brick_id: int) -> Array:
	var out: Array = []
	var root := module_node(brick_id)
	if root == null:
		return out
	var part := BlockKit.get_part(String(bricks[brick_id]["part"]))
	var model_xf := root.transform * module_model_transform(part)
	for sock: Dictionary in part.get("sockets", []):
		var aim: Vector3 = model_xf.basis * (sock["aim"] as Vector3)
		out.append({
			"name": String(sock["name"]),
			"kind": String(sock.get("kind", "")),
			"transform": Transform3D(Basis.IDENTITY, model_xf * (sock["pos"] as Vector3)),
			"aim": aim.normalized(),
		})
	var model: Node3D = root.get_node_or_null("Model")
	if model != null:
		_collect_mounts(model, root.transform * model.transform, out)
	return out


## Where a module's model sits inside its root node: scaled, and centred in the footprint.
static func module_model_transform(part: Dictionary) -> Transform3D:
	var s := float(part.get("scale", 1.0))
	var c: Vector3 = part.get("center_m", Vector3.ZERO)
	return Transform3D(Basis.from_scale(Vector3.ONE * s), -c * s)


func _collect_mounts(node: Node, parent_xf: Transform3D, out: Array) -> void:
	for child in node.get_children():
		var xf := parent_xf
		if child is Node3D:
			xf = parent_xf * (child as Node3D).transform
			var n := String(child.name)
			if n.begins_with("Mount_") or n.begins_with("Marker_"):
				out.append({"name": n, "transform": xf})
		_collect_mounts(child, xf, out)


func _build_module_node(id: int, part: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Module_%d" % id
	root.transform = brick_local_transform(id)
	var scene_path := String(part.get("scene", ""))
	if not render_modules:
		add_child(root)
		return root
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var packed := load(scene_path) as PackedScene
		if packed != null:
			var model := packed.instantiate() as Node3D
			if model != null:
				model.name = "Model"
				model.transform = module_model_transform(part)
				root.add_child(model)
	# Pick body on the build-ray layer only. Solid modules get a box over the footprint; hollow ones get the model's
	# own surface (builder only), so rays reach bricks inside the box and new bricks snap against the real hull.
	var body := StaticBody3D.new()
	body.name = "PickBox"
	body.collision_layer = 1 << PICK_LAYER_BIT
	body.collision_mask = 0
	body.set_meta("block_grid", self)
	body.set_meta("brick_id", id)
	var model_node: Node3D = root.get_node_or_null("Model")
	var shaped := false
	if bool(part.get("hollow", false)) and model_node != null:
		shaped = _add_model_surface(body, model_node, model_node.transform)
	if not shaped:
		var size := Vector3(BlockKit.part_cells(part, cell_m)) * cell_m
		_add_box(body, Transform3D.IDENTITY, size)
	root.add_child(body)
	add_child(root)
	return root


## Adds a concave shape per mesh under `node` to `body` (transforms relative to the module root). True if any.
func _add_model_surface(body: StaticBody3D, node: Node, xf: Transform3D) -> bool:
	var any := false
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var shape := (node as MeshInstance3D).mesh.create_trimesh_shape()
		if shape != null:
			var owner_id := body.create_shape_owner(body)
			body.shape_owner_add_shape(owner_id, shape)
			body.shape_owner_set_transform(owner_id, xf)
			any = true
	for c in node.get_children():
		if c is Node3D:
			any = _add_model_surface(body, c, xf * (c as Node3D).transform) or any
	return any


## Rebuild every dirty chunk now (normally happens deferred, once per frame).
func flush() -> void:
	_flush_queued = false
	for ck: Vector3i in _dirty.keys():
		_rebuild_chunk(ck)
	_dirty.clear()


## Number of chunk nodes currently built (one mesh + one body each).
func chunk_node_count() -> int:
	var n := 0
	for ck: Vector3i in _chunks.keys():
		if _chunks[ck]["node"] != null:
			n += 1
	return n


## Totals over built chunks: triangles drawn and collision boxes, for tests and the HUD.
func render_stats() -> Dictionary:
	var tris := 0
	var boxes := 0
	for ck: Vector3i in _chunks.keys():
		var node: Node3D = _chunks[ck]["node"]
		if node == null:
			continue
		tris += int(node.get_meta("tris", 0))
		boxes += int(node.get_meta("boxes", 0))
	return {"chunks": chunk_node_count(), "tris": tris, "boxes": boxes}


func _mark_dirty_around(rec: Dictionary) -> void:
	_dirty[rec["chunk"]] = true
	# Neighbours touching this brick change their hidden faces, so their chunks rebuild too.
	var o: Vector3i = rec["origin"]
	var sp: Vector3i = rec["span"]
	for x in range(o.x - 1, o.x + sp.x + 1):
		for y in range(o.y - 1, o.y + sp.y + 1):
			for z in range(o.z - 1, o.z + sp.z + 1):
				var inside_x := x >= o.x and x < o.x + sp.x
				var inside_y := y >= o.y and y < o.y + sp.y
				var inside_z := z >= o.z and z < o.z + sp.z
				var outside := int(not inside_x) + int(not inside_y) + int(not inside_z)
				if outside != 1:
					continue
				var nid: int = cells.get(Vector3i(x, y, z), -1)
				if nid > 0 and bricks.has(nid):
					_dirty[bricks[nid]["chunk"]] = true
	if not _flush_queued:
		_flush_queued = true
		call_deferred("flush")


## A solid, opaque full-cell brick hides any face pressed against it.
func _is_occluder(cell: Vector3i) -> bool:
	var id: int = cells.get(cell, -1)
	if id <= 0:
		return false
	var rec: Dictionary = bricks[id]
	var part := BlockKit.get_part(String(rec["part"]))
	if String(part.get("shape", "cube")) != "cube":
		return false
	return float(BlockKit.get_material_def(String(rec["mat"])).get("glass", 0.0)) <= 0.0


## True when every cell across the brick's face in axis direction `dir` is an occluder.
func _face_covered(o: Vector3i, sp: Vector3i, axis: int, positive: bool) -> bool:
	var lo := o
	var hi := o + sp
	var plane := (hi[axis] if positive else lo[axis] - 1)
	var a1 := (axis + 1) % 3
	var a2 := (axis + 2) % 3
	for i in range(lo[a1], hi[a1]):
		for j in range(lo[a2], hi[a2]):
			var c := Vector3i.ZERO
			c[axis] = plane
			c[a1] = i
			c[a2] = j
			if not _is_occluder(c):
				return false
	return true


static func _shape_arrays(shape: String, size: Vector3i, c_m: float) -> Array:
	var key := "%s|%d,%d,%d|%.3f" % [shape, size.x, size.y, size.z, c_m]
	if _arrays_cache.has(key):
		return _arrays_cache[key]
	var mesh := BlockKit.get_shape_mesh(shape, size, c_m)
	var arr := mesh.surface_get_arrays(0)
	_arrays_cache[key] = arr
	return arr


static func _box_shape(size: Vector3) -> BoxShape3D:
	var key := "%.3f,%.3f,%.3f" % [size.x, size.y, size.z]
	if _box_shape_cache.has(key):
		return _box_shape_cache[key]
	var b := BoxShape3D.new()
	b.size = size
	_box_shape_cache[key] = b
	return b


func _rebuild_chunk(ck: Vector3i) -> void:
	if not _chunks.has(ck):
		return
	var entry: Dictionary = _chunks[ck]
	var old: Node = entry["node"]
	if old != null and is_instance_valid(old):
		remove_child(old)
		old.queue_free()
	entry["node"] = null
	var ids: Dictionary = entry["ids"]
	if ids.is_empty():
		_chunks.erase(ck)
		return

	var root := Node3D.new()
	root.name = "Chunk_%d_%d_%d" % [ck.x, ck.y, ck.z]
	# mat_id -> [verts, normals, uvs]
	var surfaces: Dictionary = {}
	var tris := 0
	for id: int in ids.keys():
		tris += _append_brick_geometry(id, surfaces)

	var mesh := ArrayMesh.new()
	for mat_id: String in surfaces.keys():
		var s: Array = surfaces[mat_id]
		if (s[0] as PackedVector3Array).is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = s[0]
		arr[Mesh.ARRAY_NORMAL] = s[1]
		arr[Mesh.ARRAY_TEX_UV] = s[2]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, BlockKit.get_material(mat_id))
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	root.add_child(mi)

	var boxes := 0
	if collision_enabled:
		var body := StaticBody3D.new()
		body.name = "Body"
		body.set_meta("block_grid", self)
		body.set_meta("chunk", ck)
		root.add_child(body)
		boxes = _build_chunk_collision(ids, body)

	root.set_meta("tris", tris)
	root.set_meta("boxes", boxes)
	add_child(root)
	entry["node"] = root


## Appends one brick's triangles (minus hidden faces) to the per-material arrays. Returns triangles added.
func _append_brick_geometry(id: int, surfaces: Dictionary) -> int:
	var rec: Dictionary = bricks[id]
	var part := BlockKit.get_part(String(rec["part"]))
	if skip_roles.has(String(part.get("role", ""))):
		return 0
	var shape := String(part.get("shape", "cube"))
	var o: Vector3i = rec["origin"]
	var sp: Vector3i = rec["span"]
	var xf := brick_local_transform(id)
	var added := _append_arrays(_shape_arrays(shape, part["size"] as Vector3i, cell_m), xf, String(rec["mat"]), surfaces, o, sp)

	# Small functional accents (turret barrel, rotor hub), merged into the glow surface.
	var role := String(part.get("role", ""))
	if role == "turret":
		var b := Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)) * Basis.from_scale(Vector3(0.28, 0.9, 0.28))
		var local := Transform3D(b, Vector3(0.0, 0.24 * cell_m, -0.7 * cell_m))
		added += _append_arrays(_shape_arrays("cylinder", Vector3i(1, 2, 1), cell_m), xf * local, "glow_blue", surfaces)
	elif role == "rotor":
		var local := Transform3D(Basis.from_scale(Vector3(0.55, 0.22, 0.55)), Vector3(0.0, cell_m * 0.55, 0.0))
		added += _append_arrays(_shape_arrays("cylinder", Vector3i(1, 1, 1), cell_m), xf * local, "glow_blue", surfaces)
	return added


## Transform source triangles into chunk space. When `sp` is given, triangles lying flat on the brick's
## outer face are dropped if that whole face is pressed against solid neighbours.
func _append_arrays(
	src: Array, xf: Transform3D, mat_id: String, surfaces: Dictionary,
	o: Vector3i = Vector3i.ZERO, sp: Vector3i = Vector3i.ZERO
) -> int:
	if not surfaces.has(mat_id):
		surfaces[mat_id] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
	var dst: Array = surfaces[mat_id]
	var dv: PackedVector3Array = dst[0]
	var dn: PackedVector3Array = dst[1]
	var du: PackedVector2Array = dst[2]
	var sv: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var sn: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var su: PackedVector2Array = src[Mesh.ARRAY_TEX_UV]
	var nb := xf.basis.inverse().transposed()
	var cull := sp != Vector3i.ZERO
	var covered := [false, false, false, false, false, false]
	var lo := Vector3(o) * cell_m
	var hi := Vector3(o + sp) * cell_m
	if cull:
		for axis in 3:
			covered[axis * 2] = _face_covered(o, sp, axis, true)
			covered[axis * 2 + 1] = _face_covered(o, sp, axis, false)
	var eps := cell_m * 0.001
	var added := 0
	var i := 0
	while i + 2 < sv.size():
		var a := xf * sv[i]
		var b := xf * sv[i + 1]
		var c := xf * sv[i + 2]
		var n := (nb * sn[i]).normalized()
		var skip := false
		if cull:
			for axis in 3:
				if absf(n[axis]) < 0.999:
					continue
				var pos := n[axis] > 0.0
				if not covered[axis * 2 + (0 if pos else 1)]:
					break
				var plane: float = hi[axis] if pos else lo[axis]
				skip = absf(a[axis] - plane) < eps and absf(b[axis] - plane) < eps and absf(c[axis] - plane) < eps
				break
		if not skip:
			dv.append(a)
			dv.append(b)
			dv.append(c)
			var nn := [(nb * sn[i]).normalized(), (nb * sn[i + 1]).normalized(), (nb * sn[i + 2]).normalized()]
			dn.append(nn[0])
			dn.append(nn[1])
			dn.append(nn[2])
			du.append(su[i])
			du.append(su[i + 1])
			du.append(su[i + 2])
			added += 1
		i += 3
	dst[0] = dv
	dst[1] = dn
	dst[2] = du
	return added


## One body per chunk. Solid cube cells are greedy-merged into boxes; other shapes get their own box.
func _build_chunk_collision(ids: Dictionary, body: StaticBody3D) -> int:
	var solid: Dictionary = {}
	var boxes := 0
	for id: int in ids.keys():
		var rec: Dictionary = bricks[id]
		var part := BlockKit.get_part(String(rec["part"]))
		var shape := String(part.get("shape", "cube"))
		var o: Vector3i = rec["origin"]
		var sp: Vector3i = rec["span"]
		if shape == "cube":
			for x in range(o.x, o.x + sp.x):
				for y in range(o.y, o.y + sp.y):
					for z in range(o.z, o.z + sp.z):
						solid[Vector3i(x, y, z)] = true
			continue
		var ext := Vector3(part["size"] as Vector3i) * cell_m
		var local := Transform3D.IDENTITY
		var size := ext
		if shape == "plate":
			size = Vector3(ext.x, ext.y * 0.5, ext.z)
			local.origin = Vector3(0.0, -ext.y * 0.25, 0.0)
		_add_box(body, brick_local_transform(id) * local, size)
		boxes += 1

	var keys: Array = solid.keys()
	keys.sort_custom(func(p: Vector3i, q: Vector3i) -> bool:
		if p.z != q.z:
			return p.z < q.z
		if p.y != q.y:
			return p.y < q.y
		return p.x < q.x)
	var used: Dictionary = {}
	for start: Vector3i in keys:
		if used.has(start):
			continue
		var w := 1
		while solid.has(start + Vector3i(w, 0, 0)) and not used.has(start + Vector3i(w, 0, 0)):
			w += 1
		var h := 1
		while _row_free(solid, used, start + Vector3i(0, h, 0), w):
			h += 1
		var d := 1
		while _slab_free(solid, used, start + Vector3i(0, 0, d), w, h):
			d += 1
		for x in w:
			for y in h:
				for z in d:
					used[start + Vector3i(x, y, z)] = true
		var size := Vector3(w, h, d) * cell_m
		var center := (Vector3(start) + Vector3(w, h, d) * 0.5) * cell_m
		_add_box(body, Transform3D(Basis.IDENTITY, center), size)
		boxes += 1
	return boxes


static func _row_free(solid: Dictionary, used: Dictionary, from: Vector3i, w: int) -> bool:
	for x in w:
		var c := from + Vector3i(x, 0, 0)
		if not solid.has(c) or used.has(c):
			return false
	return true


static func _slab_free(solid: Dictionary, used: Dictionary, from: Vector3i, w: int, h: int) -> bool:
	for y in h:
		if not _row_free(solid, used, from + Vector3i(0, y, 0), w):
			return false
	return true


func _add_box(body: StaticBody3D, xf: Transform3D, size: Vector3) -> void:
	var owner_id := body.create_shape_owner(body)
	body.shape_owner_add_shape(owner_id, _box_shape(size))
	body.shape_owner_set_transform(owner_id, xf)


## Compute the local position of a brick's center given its cell origin, rotated span, and grid cell size.
static func brick_center_local(origin: Vector3i, span: Vector3i, cell_size: float = BlockKit.CELL_M) -> Vector3:
	return (Vector3(origin) + Vector3(span) * 0.5) * cell_size


## Given a world-space raycast hit on this grid, compute the snapped cell origin for a new brick
## flush against the hit surface normal.
func snap_origin_from_hit(
	hit_world_pos: Vector3,
	hit_world_normal: Vector3,
	part_id: String,
	rot_y: int = 0,
	tilt_x: int = 0
) -> Vector3i:
	var inv := global_transform.affine_inverse()
	var local_pos := inv * hit_world_pos
	var local_n := (inv.basis * hit_world_normal).normalized()
	# Step slightly outside the hit face into the target empty cell.
	var probe := local_pos + local_n * (cell_m * 0.25)
	var cell := Vector3i(
		floori(probe.x / cell_m),
		floori(probe.y / cell_m),
		floori(probe.z / cell_m)
	)
	var span := part_span(part_id, rot_y, tilt_x)
	# Pull origin back along negative normal directions so multi-cell bricks sit flush on the hit face.
	var ox := cell.x - (span.x - 1) if local_n.x < -0.5 else cell.x
	var oy := cell.y - (span.y - 1) if local_n.y < -0.5 else cell.y
	var oz := cell.z - (span.z - 1) if local_n.z < -0.5 else cell.z
	return Vector3i(ox, oy, oz)


## Aggregate stats across this grid and all nested sub-grids.
func get_stats() -> Dictionary:
	var stats := {
		"bricks": 0,
		"subgrids": 0,
		"mass": 0.0,
		"thrust": 0.0,
		"turrets": 0,
		"dock_pads": 0,
		"consoles": 0,
		"modules": 0,
		"roles": {},
		"materials": {"alloy": 0, "silicate": 0, "crystal": 0},
	}
	for id: int in bricks.keys():
		var rec: Dictionary = bricks[id]
		var part := BlockKit.get_part(String(rec["part"]))
		if _modules.has(id):
			stats["bricks"] = int(stats["bricks"]) + 1
			stats["modules"] = int(stats["modules"]) + 1
			stats["mass"] = float(stats["mass"]) + float(part.get("mass", 1.0))
			stats["thrust"] = float(stats["thrust"]) + float(part.get("thrust", 0.0))
			var roles: Dictionary = stats["roles"]
			var role := String(part.get("role", ""))
			roles[role] = int(roles.get(role, 0)) + 1
			if role == "dock_pad":
				stats["dock_pads"] = int(stats["dock_pads"]) + 1
			var mcost: Dictionary = part.get("cost", {})
			var mm: Dictionary = stats["materials"]
			for k: String in mcost.keys():
				mm[k] = int(mm.get(k, 0)) + int(mcost[k])
			continue
		var mat_def := BlockKit.get_material_def(String(rec["mat"]))
		var span: Vector3i = rec["span"]
		var vol := span.x * span.y * span.z
		stats["bricks"] = int(stats["bricks"]) + 1
		stats["mass"] = float(stats["mass"]) + float(part.get("mass", 1.0))
		stats["thrust"] = float(stats["thrust"]) + float(part.get("thrust", 0.0))
		match String(part.get("role", "")):
			"turret":
				stats["turrets"] = int(stats["turrets"]) + 1
			"dock_pad":
				stats["dock_pads"] = int(stats["dock_pads"]) + 1
			"console":
				stats["consoles"] = int(stats["consoles"]) + 1
		var res_key := String(mat_def.get("resource", "alloy"))
		var mats: Dictionary = stats["materials"]
		mats[res_key] = int(mats.get(res_key, 0)) + vol * int(mat_def.get("cost_per_cell", 1))
		var sub: BlockGrid = rec.get("subgrid", null)
		if sub != null and is_instance_valid(sub):
			stats["subgrids"] = int(stats["subgrids"]) + 1
			var sub_s := sub.get_stats()
			stats["bricks"] = int(stats["bricks"]) + int(sub_s["bricks"])
			stats["subgrids"] = int(stats["subgrids"]) + int(sub_s["subgrids"])
			stats["mass"] = float(stats["mass"]) + float(sub_s["mass"])
			stats["thrust"] = float(stats["thrust"]) + float(sub_s["thrust"])
			stats["turrets"] = int(stats["turrets"]) + int(sub_s["turrets"])
			stats["dock_pads"] = int(stats["dock_pads"]) + int(sub_s["dock_pads"])
			stats["consoles"] = int(stats["consoles"]) + int(sub_s["consoles"])
			stats["modules"] = int(stats["modules"]) + int(sub_s["modules"])
			var sub_mats: Dictionary = sub_s["materials"]
			for k: String in sub_mats.keys():
				mats[k] = int(mats.get(k, 0)) + int(sub_mats[k])
	return stats


## Serialize this grid and any nested sub-grids into a plain JSON-safe Dictionary.
func to_dict() -> Dictionary:
	var list: Array = []
	for id: int in bricks.keys():
		var rec: Dictionary = bricks[id]
		var o: Vector3i = rec["origin"]
		var entry := {
			"part": String(rec["part"]),
			"mat": String(rec["mat"]),
			"origin": [o.x, o.y, o.z],
			"rot_y": int(rec["rot_y"]),
			"tilt_x": int(rec["tilt_x"]),
		}
		var sub: BlockGrid = rec.get("subgrid", null)
		if sub != null and is_instance_valid(sub):
			entry["subgrid"] = sub.to_dict()
		list.append(entry)
	return {
		"name": grid_name,
		"cell_m": cell_m,
		"spin_rpm": spin_rpm,
		"bricks": list,
	}


## Rebuild this grid (and nested sub-grids) from a Dictionary produced by `to_dict()`.
func from_dict(data: Dictionary) -> void:
	clear_all()
	grid_name = String(data.get("name", grid_name))
	cell_m = maxf(0.1, float(data.get("cell_m", cell_m)))
	spin_rpm = float(data.get("spin_rpm", spin_rpm))
	for item_v in data.get("bricks", []):
		if not (item_v is Dictionary):
			continue
		var item: Dictionary = item_v
		var o_arr: Array = item.get("origin", [0, 0, 0])
		if o_arr.size() < 3:
			continue
		var origin := Vector3i(int(o_arr[0]), int(o_arr[1]), int(o_arr[2]))
		var has_sub := item.has("subgrid") and (item["subgrid"] is Dictionary)
		var id := place_brick(
			origin,
			String(item.get("part", "brick_1x1")),
			String(item.get("mat", "")),
			int(item.get("rot_y", 0)),
			int(item.get("tilt_x", 0)),
			not has_sub
		)
		if id > 0 and has_sub:
			var sub: BlockGrid = bricks[id].get("subgrid", null)
			if sub != null:
				sub.from_dict(item["subgrid"] as Dictionary)


func _attach_rotor_subgrid(
	rotor_id: int,
	origin: Vector3i,
	span: Vector3i,
	rot_y: int,
	tilt_x: int,
	rpm: float,
	spawn_hub: bool,
	sub_cell_m: float = -1.0
) -> BlockGrid:
	var sub := BlockGrid.new()
	sub.name = "SubGrid_%d" % rotor_id
	sub.grid_name = "Rotor_%d" % rotor_id
	sub.cell_m = sub_cell_m if sub_cell_m > 0.0 else cell_m
	sub.is_subgrid = true
	sub.spin_rpm = rpm
	var b := BlockKit.orientation_basis(rot_y, tilt_x)
	var center := brick_center_local(origin, span, cell_m)
	var rotor_local_h := float((BlockKit.get_part("rotor")["size"] as Vector3i).y) * cell_m * 0.5
	# Mount the child grid flush on the rotor's local +Y face.
	sub.position = center + b.y * (rotor_local_h + cell_m * 0.08)
	sub.basis = b
	add_child(sub)
	if spawn_hub:
		# Place a starter 2x1x2 spinning plate centered at (-1, 0, -1) so the pilot can immediately build on it.
		sub.place_brick(Vector3i(-1, 0, -1), "plate_2x2", "hull_slate", 0, 0, false)
	return sub
