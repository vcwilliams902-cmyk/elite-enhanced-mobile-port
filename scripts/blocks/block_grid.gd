class_name BlockGrid
extends Node3D

## A brick grid (Blockland / Brickadia / Avorion style) at any cell size (0.1 m micro, 0.5 m, 2.5 m, 25 m).
## Bricks are plain data and are shaped as they are placed: each brick has its own size in cells (Brickadia style),
## so a 10 m wall is one brick even on a fine grid. Space is tracked as brick boxes in buckets, never cell by cell.
## The grid is split into chunks about CHUNK_M across; each chunk draws as ONE merged mesh (one surface per material,
## faces pressed against solid opaque neighbours left out) and has ONE StaticBody3D (small cubes greedy-merged, every
## other brick one box). Chunks rebuild lazily (deferred, or flush()). Rotor parts mount spinning sub-grids
## (grid-in-grid). Modules (authored .glb pieces) keep their own footprint boxes. JSON save/load via to_dict/from_dict.

signal grid_changed

## Format of to_dict(): 2 added per-brick "size" (written only when it differs from the part's own size).
const FORMAT := 2
## Chunks and space buckets are about this many metres across (16 to 128 cells), so a 0.1 m grid does not
## turn into thousands of tiny chunks.
const CHUNK_M := 8.0
## Physics layer (bit index 19 = layer 20) of module pick boxes: building rays see it, walkers do not,
## so players can walk inside hollow modules such as the 5-deck ship core.
const PICK_LAYER_BIT := 19
## Cube bricks this small (in cells) are greedy-merged into bigger collision boxes; larger ones are a box each.
const MERGE_MAX_CELLS := 8
## Bricks up to this many cells are also kept cell by cell (fast lookups for the common small brick); boxes and faces
## up to this many cells are checked cell by cell too. Bigger bricks live only in the big-brick buckets.
const SMALL_CELLS := 64

@export var grid_name: String = "CoreGrid"
@export var cell_m: float = BlockKit.CELL_M
@export var is_subgrid: bool = false
@export var spin_rpm: float = 0.0
## In-game use (e.g. a ship blueprint riding on HeroShip): modules skip their model and pick box when false,
## chunks skip their physics body when collision is off, and bricks whose role is in skip_roles are not drawn.
@export var render_modules: bool = true
@export var collision_enabled: bool = true
## Draw spawn points (the builder does; in the game they are invisible markers).
@export var show_markers: bool = true
## Paint id -> Material drawn instead of the kit's material for that paint (the game puts its own animated
## materials on reserved paints, e.g. "neon_core" for the reactor). Set before the chunks are built.
var material_overrides: Dictionary = {}
var skip_roles: Dictionary = {}

## Blocks that do things: each gets a node "Fn_<id>" (a light, a sign's text, a sliding door, or markers for seats,
## terminals and spawns). Placed designs bring their own. Doors slide open when a node in the "door_opener" group
## comes within DOOR_OPEN_M of them.
const DOOR_OPEN_M := 2.2
const DOOR_SPEED := 2.5
const SEAT_SPACING_M := 0.6
var _fn_nodes: Dictionary = {}   # brick_id -> Node3D
var _doors: Array = []           # [{"node": AnimatableBody3D, "closed": Vector3, "open": Vector3, "t": float}]

## brick_id (int) -> {id, part, mat, origin (Vector3i), rot_y, tilt_x, size (Vector3i, unrotated), span (Vector3i,
##   rotated), chunk (Vector3i), subgrid, module (Node3D, modules only)}. Module footprints are kept as boxes in
##   `_modules` (an O'Neill hull would fill hundreds of millions of cells).
var bricks: Dictionary = {}
var _next_id: int = 1
## module brick_id -> true
var _modules: Dictionary = {}
## bucket (Vector3i) -> Dictionary(brick_id -> true), for every plain brick whose box touches the bucket
var _buckets: Dictionary = {}
## the same, for big bricks only (more than SMALL_CELLS cells)
var _big_buckets: Dictionary = {}
## cell (Vector3i) -> brick_id, for small bricks only
var _cells: Dictionary = {}
## Occluder bricks only, in small buckets (OCC_BUCKET cells across): the hidden-face check looks up the bricks
## pressed against a face here, so it reads a handful of neighbours instead of a whole 8 m bucket or every cell.
const OCC_BUCKET := 8
var _occ_buckets: Dictionary = {}
## Chunk and bucket edge in cells; fixed while the grid holds bricks (set from cell_m when it is empty).
var _cc: int = 16

## chunk key (Vector3i) -> {"ids": Dictionary(brick_id -> true), "node": Node3D or null}
var _chunks: Dictionary = {}
var _dirty: Dictionary = {}
var _flush_queued: bool = false
## While a saved design is loading: no overlap checks (it was valid when saved) and no neighbour bookkeeping (every
## chunk is built once at the end).
var _bulk_loading: bool = false

## Mesh cache for designs that load the same every time (stock ships, the promenade): set mesh_cache_ref to the
## design ref before the first flush and the built chunks (meshes and collision shapes as data) are kept in memory
## and in MESH_CACHE_DIR, so the next load skips the hidden-face work. Bump MESH_CACHE_VERSION when meshing changes
## in a way the script hashes in _mesh_cache_key() would not show (for example in another script).
const MESH_CACHE_DIR := "user://block_cache"
const MESH_CACHE_VERSION := 1
var mesh_cache_ref: String = ""
## Tests turn this off so they never write into the player's user:// folder.
static var mesh_cache_write: bool = true
var _mesh_cache_used: bool = false
static var _mem_mesh_cache: Dictionary = {}
static var _cache_sources: PackedStringArray = []

static var _arrays_cache: Dictionary = {}
static var _box_shape_cache: Dictionary = {}
static var _slope_shape_cache: Dictionary = {}


func _process(delta: float) -> void:
	if is_subgrid and absf(spin_rpm) > 0.001:
		rotate_object_local(Vector3.UP, spin_rpm * TAU / 60.0 * delta)
	if not _doors.is_empty():
		step_doors(delta)


## Chunk / bucket edge in cells for a cell size.
static func chunk_cells_for(c_m: float) -> int:
	return clampi(roundi(CHUNK_M / maxf(c_m, 0.001)), 16, 128)


func chunk_cells() -> int:
	return _cc


## Check whether the brick's rotated footprint is free. `size` (unrotated cells) stretches the brick; ZERO = default.
func can_place(origin: Vector3i, part_id: String, rot_y: int = 0, tilt_x: int = 0, size: Vector3i = Vector3i.ZERO,
		props: Dictionary = {}) -> bool:
	var part := BlockKit.get_part(part_id)
	var kind := 0
	if BlockKit.is_module(part):
		kind = 2 if bool(part.get("hollow", false)) else 1
		for mb: Array in _occ_boxes(part, BlockKit.part_cells(part, cell_m), rot_y, tilt_x, props, origin):
			if not box_free(mb[0] as Vector3i, (mb[1] as Vector3i) - (mb[0] as Vector3i), kind):
				return false
		return true
	for bx: Array in _occ_boxes(part, BlockKit.brick_size(part, size, cell_m), rot_y, tilt_x, props, origin):
		if not box_free(bx[0] as Vector3i, (bx[1] as Vector3i) - (bx[0] as Vector3i), 0):
			return false
	return true


## The cell boxes a brick takes up, absolute: [[lo, hi], ...] (one box unless it is a diagonal or curved wall).
func _occ_boxes(part: Dictionary, base: Vector3i, ry: int, tx: int, props: Dictionary, origin: Vector3i) -> Array:
	var out: Array = []
	for b: Array in BlockKit.occupancy_boxes(part, base, ry, tx, BlockKit.merged_props(part, props), cell_m):
		out.append([origin + (b[0] as Vector3i), origin + (b[1] as Vector3i)])
	return out


## Whether a brick's own cells overlap [lo, hi).
func _rec_overlaps(r: Dictionary, lo: Vector3i, hi: Vector3i) -> bool:
	var o: Vector3i = r["origin"]
	if not _boxes_overlap(lo, hi, o, o + (r["span"] as Vector3i)):
		return false
	var bx: Array = r.get("boxes", [])
	if bx.size() <= 1:
		return true
	for b: Array in bx:
		if _boxes_overlap(lo, hi, b[0] as Vector3i, b[1] as Vector3i):
			return true
	return false


## Rotated footprint in cells of a part on this grid (modules depend on cell_m; bricks on `size`).
func part_span(part_id: String, rot_y: int = 0, tilt_x: int = 0, size: Vector3i = Vector3i.ZERO) -> Vector3i:
	return BlockKit.rotated_size(BlockKit.brick_size(BlockKit.get_part(part_id), size, cell_m), rot_y, tilt_x)


## True when the cell box [origin, origin + span) is free for a part of `kind`:
## 0 = brick, 1 = solid module, 2 = hollow module. Modules never overlap each other; bricks may sit
## inside hollow modules (and a hollow module may be placed around existing bricks).
func box_free(origin: Vector3i, span: Vector3i, kind: int = 0) -> bool:
	var hi := origin + span
	for mid: int in _modules.keys():
		var m: Dictionary = bricks[mid]
		if kind == 0 and bool(BlockKit.get_part(String(m["part"])).get("hollow", false)):
			continue
		if _rec_overlaps(m, origin, hi):
			return false
	if kind == 2:
		return true
	return bricks_in_box(origin, hi).is_empty()


static func _boxes_overlap(a_lo: Vector3i, a_hi: Vector3i, b_lo: Vector3i, b_hi: Vector3i) -> bool:
	return a_lo.x < b_hi.x and b_lo.x < a_hi.x and a_lo.y < b_hi.y and b_lo.y < a_hi.y and a_lo.z < b_hi.z and b_lo.z < a_hi.z


## Plain bricks (not modules) whose box overlaps [lo, hi).
func bricks_in_box(lo: Vector3i, hi: Vector3i) -> Array:
	var out: Array = []
	if bricks.is_empty():
		return out
	var d := hi - lo
	if d.x * d.y * d.z <= SMALL_CELLS:
		for x in range(lo.x, hi.x):
			for y in range(lo.y, hi.y):
				for z in range(lo.z, hi.z):
					var id: int = _cells.get(Vector3i(x, y, z), -1)
					if id > 0 and not out.has(id):
						out.append(id)
		_big_in_box(lo, hi, out)
		return out
	var b0 := _bucket_of(lo)
	var b1 := _bucket_of(hi - Vector3i.ONE)
	var seen := {}
	for bx in range(b0.x, b1.x + 1):
		for by in range(b0.y, b1.y + 1):
			for bz in range(b0.z, b1.z + 1):
				var bucket: Dictionary = _buckets.get(Vector3i(bx, by, bz), {})
				for id: int in bucket.keys():
					if seen.has(id):
						continue
					seen[id] = true
					if _rec_overlaps(bricks[id], lo, hi):
						out.append(id)
	return out


## Big bricks overlapping [lo, hi), appended to `out` (no repeats).
func _big_in_box(lo: Vector3i, hi: Vector3i, out: Array) -> void:
	if _big_buckets.is_empty():
		return
	var b0 := _bucket_of(lo)
	var b1 := _bucket_of(hi - Vector3i.ONE)
	for bx in range(b0.x, b1.x + 1):
		for by in range(b0.y, b1.y + 1):
			for bz in range(b0.z, b1.z + 1):
				var bucket: Dictionary = _big_buckets.get(Vector3i(bx, by, bz), {})
				for id: int in bucket.keys():
					if out.has(id):
						continue
					if _rec_overlaps(bricks[id], lo, hi):
						out.append(id)


## The plain brick that fills `cell`, or -1.
func cell_owner(cell: Vector3i) -> int:
	var id: int = _cells.get(cell, -1)
	if id > 0:
		return id
	var out: Array = []
	_big_in_box(cell, cell + Vector3i.ONE, out)
	return int(out[0]) if not out.is_empty() else -1


func _bucket_of(cell: Vector3i) -> Vector3i:
	return Vector3i(floori(float(cell.x) / _cc), floori(float(cell.y) / _cc), floori(float(cell.z) / _cc))


func _bucket_insert(rec: Dictionary, add: bool) -> void:
	var o: Vector3i = rec["origin"]
	var sp: Vector3i = rec["span"]
	var id: int = rec["id"]
	var boxes: Array = rec.get("boxes", [[o, o + sp]])
	var vol := 0
	for b: Array in boxes:
		var d := (b[1] as Vector3i) - (b[0] as Vector3i)
		vol += d.x * d.y * d.z
	var big := vol > SMALL_CELLS
	for b: Array in boxes:
		var lo: Vector3i = b[0]
		var hi: Vector3i = b[1]
		if not big:
			for x in range(lo.x, hi.x):
				for y in range(lo.y, hi.y):
					for z in range(lo.z, hi.z):
						if add:
							_cells[Vector3i(x, y, z)] = id
						else:
							_cells.erase(Vector3i(x, y, z))
		var b0 := _bucket_of(lo)
		var b1 := _bucket_of(hi - Vector3i.ONE)
		for bx in range(b0.x, b1.x + 1):
			for by in range(b0.y, b1.y + 1):
				for bz in range(b0.z, b1.z + 1):
					var key := Vector3i(bx, by, bz)
					_bucket_set(_buckets, key, id, add)
					if big:
						_bucket_set(_big_buckets, key, id, add)
	if bool(rec.get("occ", false)):
		# Occluders (plain cubes: one box) also go in the small face buckets the hidden-face check reads.
		var f0 := _occ_bucket_of(o)
		var f1 := _occ_bucket_of(o + sp - Vector3i.ONE)
		for bx in range(f0.x, f1.x + 1):
			for by in range(f0.y, f1.y + 1):
				for bz in range(f0.z, f1.z + 1):
					_bucket_set(_occ_buckets, Vector3i(bx, by, bz), id, add)


static func _occ_bucket_of(cell: Vector3i) -> Vector3i:
	return Vector3i(floori(float(cell.x) / OCC_BUCKET), floori(float(cell.y) / OCC_BUCKET), floori(float(cell.z) / OCC_BUCKET))


static func _bucket_set(map: Dictionary, key: Vector3i, id: int, add: bool) -> void:
	if add:
		if not map.has(key):
			map[key] = {}
		(map[key] as Dictionary)[id] = true
	elif map.has(key):
		var d: Dictionary = map[key]
		d.erase(id)
		if d.is_empty():
			map.erase(key)


## Place a brick at integer cell `origin`. `size` (unrotated cells) shapes it (ZERO = the part's own size).
## Returns the new brick_id, or -1 if blocked.
func place_brick(
	origin: Vector3i,
	part_id: String,
	mat_id: String = "",
	rot_y: int = 0,
	tilt_x: int = 0,
	spawn_rotor_hub: bool = true,
	size: Vector3i = Vector3i.ZERO,
	props: Dictionary = {}
) -> int:
	if bricks.is_empty():
		_cc = chunk_cells_for(cell_m)
	if not _bulk_loading and not can_place(origin, part_id, rot_y, tilt_x, size, props):
		return -1
	var part := BlockKit.get_part(part_id)
	var resolved_mat := mat_id if mat_id != "" else String(part.get("mat", ""))
	var ry := ((rot_y % 4) + 4) % 4
	var tx := ((tilt_x % 4) + 4) % 4
	var base := BlockKit.brick_size(part, size, cell_m)
	var yaw := float(props.get("yaw", 0.0))
	var span := BlockKit.span_of(base, ry, tx, yaw)
	var id := _next_id
	_next_id += 1
	var ck := _bucket_of(origin)

	if BlockKit.is_module(part):
		var mrec := {
			"id": id, "part": part_id, "mat": resolved_mat, "origin": origin, "size": base,
			"rot_y": ry, "tilt_x": tx, "span": span, "chunk": ck, "subgrid": null, "module": null,
		}
		bricks[id] = mrec
		_modules[id] = true
		mrec["props"] = {"yaw": yaw} if not is_zero_approx(yaw) else {}
		mrec["boxes"] = _occ_boxes(part, base, ry, tx, mrec["props"], origin)
		mrec["module"] = _build_module_node(id, part)
		_build_module_seats(id, part)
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
		"size": base,
		"rot_y": ry,
		"tilt_x": tx,
		"span": span,
		"chunk": ck,
		"subgrid": subgrid,
		"occ": String(part.get("shape", "cube")) == "cube" and BlockKit.function_role(part) == "" and is_zero_approx(yaw) \
			and float(BlockKit.get_material_def(resolved_mat).get("glass", 0.0)) <= 0.0,
		"props": BlockKit.merged_props(part, props),
	}
	rec["boxes"] = _occ_boxes(part, base, ry, tx, props, origin)
	bricks[id] = rec
	_bucket_insert(rec, true)
	if not _chunks.has(ck):
		_chunks[ck] = {"ids": {}, "node": null}
	(_chunks[ck]["ids"] as Dictionary)[id] = true
	_mark_dirty_around(rec)
	_build_fn(id)

	grid_changed.emit()
	return id


## Reshape an existing brick in place (keeps its id, part, paint and turn). False if blocked or not stretchable.
func resize_brick(brick_id: int, new_origin: Vector3i, new_size: Vector3i) -> bool:
	if not bricks.has(brick_id) or _modules.has(brick_id):
		return false
	var rec: Dictionary = bricks[brick_id]
	var part := BlockKit.get_part(String(rec["part"]))
	if not BlockKit.is_stretchable(part):
		return false
	var base := BlockKit.brick_size(part, new_size, cell_m)
	var span := BlockKit.span_of(base, int(rec["rot_y"]), int(rec["tilt_x"]), float((rec.get("props", {}) as Dictionary).get("yaw", 0.0)))
	var new_boxes := _occ_boxes(part, base, int(rec["rot_y"]), int(rec["tilt_x"]), rec.get("props", {}), new_origin)
	for b: Array in new_boxes:
		var others := bricks_in_box(b[0] as Vector3i, b[1] as Vector3i)
		others.erase(brick_id)
		if not others.is_empty() or not box_free_of_modules(b[0] as Vector3i, (b[1] as Vector3i) - (b[0] as Vector3i)):
			return false
	_mark_dirty_around(rec)
	_bucket_insert(rec, false)
	var old_ck: Vector3i = rec["chunk"]
	(_chunks[old_ck]["ids"] as Dictionary).erase(brick_id)
	rec["origin"] = new_origin
	rec["size"] = base
	rec["span"] = span
	rec["boxes"] = new_boxes
	var ck := _bucket_of(new_origin)
	rec["chunk"] = ck
	if not _chunks.has(ck):
		_chunks[ck] = {"ids": {}, "node": null}
	(_chunks[ck]["ids"] as Dictionary)[brick_id] = true
	_bucket_insert(rec, true)
	_mark_dirty_around(rec)
	_free_fn(brick_id)
	_build_fn(brick_id)
	grid_changed.emit()
	return true


## No solid module overlaps [origin, origin + span) (hollow modules allow bricks inside).
func box_free_of_modules(origin: Vector3i, span: Vector3i) -> bool:
	for mid: int in _modules.keys():
		var m: Dictionary = bricks[mid]
		if bool(BlockKit.get_part(String(m["part"])).get("hollow", false)):
			continue
		if _boxes_overlap(origin, origin + span, m["origin"] as Vector3i, (m["origin"] as Vector3i) + (m["span"] as Vector3i)):
			return false
	return true


## Remove a brick by id (and any sub-grid mounted on it).
func remove_brick(brick_id: int) -> bool:
	if not bricks.has(brick_id):
		return false
	var rec: Dictionary = bricks[brick_id]
	if _modules.has(brick_id):
		var mnode: Node = rec.get("module", null)
		if mnode != null and is_instance_valid(mnode):
			mnode.queue_free()
		_free_fn(brick_id)
		_modules.erase(brick_id)
		bricks.erase(brick_id)
		grid_changed.emit()
		return true
	_bucket_insert(rec, false)
	_free_fn(brick_id)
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
	for fid: int in _fn_nodes.keys():
		var fnode: Node = _fn_nodes[fid]
		if is_instance_valid(fnode):
			fnode.queue_free()
	_fn_nodes.clear()
	_doors.clear()
	bricks.clear()
	_buckets.clear()
	_big_buckets.clear()
	_occ_buckets.clear()
	_cells.clear()
	_chunks.clear()
	_dirty.clear()
	_modules.clear()
	_next_id = 1
	_cc = chunk_cells_for(cell_m)
	grid_changed.emit()


## Local transform of a brick (center + orientation), as its mesh is drawn.
func brick_local_transform(brick_id: int) -> Transform3D:
	var rec: Dictionary = bricks[brick_id]
	return Transform3D(
		BlockKit.brick_basis(int(rec["rot_y"]), int(rec["tilt_x"]), float((rec.get("props", {}) as Dictionary).get("yaw", 0.0))),
		brick_center_local(rec["origin"] as Vector3i, rec["span"] as Vector3i, cell_m)
	)


## The brick a raycast hit on this grid landed on (-1 if none): steps just inside the hit face.
func brick_id_at_hit(hit_world_pos: Vector3, hit_world_normal: Vector3) -> int:
	var inv := (global_transform if is_inside_tree() else transform).affine_inverse()
	var local_pos := inv * hit_world_pos
	var local_n := (inv.basis * hit_world_normal).normalized()
	var probe := local_pos - local_n * (cell_m * 0.25)
	var cell := Vector3i(floori(probe.x / cell_m), floori(probe.y / cell_m), floori(probe.z / cell_m))
	var id := cell_owner(cell)
	if id > 0:
		return id
	return module_at_cell(cell)


## The module whose footprint holds `cell`, or -1.
func module_at_cell(cell: Vector3i) -> int:
	for mid: int in _modules.keys():
		if _rec_overlaps(bricks[mid], cell, cell + Vector3i.ONE):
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
				if String(part.get("remap", "")) == "promenade":
					BlockKit.remap_promenade(model)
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


## Change a brick's settings (sign text, light colour, terminal service...). Unknown keys are kept as given.
func set_brick_props(brick_id: int, props: Dictionary) -> bool:
	if not bricks.has(brick_id) or _modules.has(brick_id):
		return false
	var rec: Dictionary = bricks[brick_id]
	var part := BlockKit.get_part(String(rec["part"]))
	var merged := BlockKit.merged_props(part, props)
	if (rec["props"] as Dictionary).has("yaw") or merged.has("yaw"):
		merged["yaw"] = (rec["props"] as Dictionary).get("yaw", 0.0)   # a free yaw is fixed once placed (its span depends on it)
		if is_zero_approx(float(merged["yaw"])):
			merged.erase("yaw")
	var old_p: Dictionary = rec["props"]
	var arc_changed := String(part.get("shape", "")) == "arc" and (int(merged.get("thick", 1)) != int(old_p.get("thick", 1)) \
		or not is_equal_approx(float(merged.get("from", 0.0)), float(old_p.get("from", 0.0))) \
		or not is_equal_approx(float(merged.get("to", 90.0)), float(old_p.get("to", 90.0))))
	if arc_changed:
		# A thicker or thinner curved wall takes up different cells: check, then move it in the buckets.
		var nb := _occ_boxes(part, rec["size"] as Vector3i, int(rec["rot_y"]), int(rec["tilt_x"]), merged, rec["origin"] as Vector3i)
		for b: Array in nb:
			var others := bricks_in_box(b[0] as Vector3i, b[1] as Vector3i)
			others.erase(brick_id)
			if not others.is_empty():
				return false
		_bucket_insert(rec, false)
		rec["boxes"] = nb
		_bucket_insert(rec, true)
		_mark_dirty_around(rec)
	rec["props"] = merged
	_free_fn(brick_id)
	_build_fn(brick_id)
	_dirty[rec["chunk"]] = true
	if not _flush_queued:
		_flush_queued = true
		call_deferred("flush")
	grid_changed.emit()
	return true


## Where the blocks that do things are, for game code: [{"id", "role", "props", "transform" (grid-local)}].
## Seats give one point per sitting spot; spawns give the point on the floor; placed designs include their own.
func function_points(role: String = "") -> Array:
	var out: Array = []
	for id: int in _fn_nodes.keys():
		var c: Node3D = _fn_nodes[id]
		if not is_instance_valid(c):
			continue
		for n in c.get_children():
			if not n.has_meta("fn_role"):
				continue
			var r := String(n.get_meta("fn_role"))
			if role != "" and r != role:
				continue
			var xf := c.transform * (n as Node3D).transform
			if n.has_meta("fn_closed"):
				xf.origin = c.transform * (n.get_meta("fn_closed") as Vector3)
			out.append({"id": id, "role": r, "props": n.get_meta("fn_props"), "transform": xf})
	return out


## Sitting spots of a prop module (chairs, stools, the cafe set), as seat markers like the seat block's.
func _build_module_seats(id: int, part: Dictionary) -> void:
	var seats: Array = part.get("seats", [])
	if seats.is_empty():
		return
	var c := Node3D.new()
	c.name = "Fn_%d" % id
	c.transform = brick_local_transform(id)
	add_child(c)
	_fn_nodes[id] = c
	var mxf := module_model_transform(part)
	for sp: Vector3 in seats:
		var m := Marker3D.new()
		m.position = mxf * sp
		m.set_meta("fn_role", "seat")
		m.set_meta("fn_props", {})
		c.add_child(m)


## The node that holds a brick's function nodes (null for plain bricks).
func function_node(brick_id: int) -> Node3D:
	return _fn_nodes.get(brick_id, null)


## Slides doors toward open when an opener is near, closed otherwise.
func step_doors(delta: float) -> void:
	if not is_inside_tree():
		return
	var openers := get_tree().get_nodes_in_group("door_opener")
	for d: Dictionary in _doors:
		var node: Node3D = d["node"]
		if not is_instance_valid(node):
			continue
		var container := node.get_parent() as Node3D
		var at := container.global_transform * (d["closed"] as Vector3)
		var near := false
		for o in openers:
			if o is Node3D and (o as Node3D).global_position.distance_to(at) < DOOR_OPEN_M + float(d["reach"]):
				near = true
				break
		d["t"] = move_toward(float(d["t"]), 1.0 if near else 0.0, delta * DOOR_SPEED)
		node.position = (d["closed"] as Vector3).lerp(d["open"] as Vector3, smoothstep(0.0, 1.0, float(d["t"])))


func _free_fn(brick_id: int) -> void:
	if not _fn_nodes.has(brick_id):
		return
	var c: Node = _fn_nodes[brick_id]
	_doors = _doors.filter(func(d: Dictionary) -> bool:
		return is_instance_valid(d["node"]) and (d["node"] as Node).get_parent() != c)
	if is_instance_valid(c):
		remove_child(c)
		c.queue_free()
	_fn_nodes.erase(brick_id)


func _build_fn(brick_id: int) -> void:
	var rec: Dictionary = bricks[brick_id]
	var part := BlockKit.get_part(String(rec["part"]))
	var fns: Array = []
	if String(part.get("shape", "")) == "design":
		fns = DesignLibrary.baked(String(part["design_ref"])).get("functions", [])
	else:
		var role := BlockKit.function_role(part)
		if role == "":
			return
		fns = [{"role": role, "props": rec["props"], "xf": Transform3D.IDENTITY, "size_cells": rec["size"],
			"cell_m": cell_m, "mat": String(rec["mat"]), "shape": String(part.get("shape", "cube"))}]
	if fns.is_empty():
		return
	var c := Node3D.new()
	c.name = "Fn_%d" % brick_id
	c.transform = brick_local_transform(brick_id)
	add_child(c)
	_fn_nodes[brick_id] = c
	for f: Dictionary in fns:
		_make_fn_node(c, f)


## One block's working parts under `c` (the brick's or the placed design's centre). f: role, props, xf (from c),
## size_cells (unrotated), cell_m, mat, shape.
func _make_fn_node(c: Node3D, f: Dictionary) -> void:
	var role := String(f["role"])
	var props: Dictionary = f["props"]
	var xf: Transform3D = f["xf"]
	var cells: Vector3i = f["size_cells"]
	var cm := float(f["cell_m"])
	var size := Vector3(cells) * cm
	var top_y := 0.0 if String(f["shape"]) == "plate" else size.y * 0.5
	var tag := func(n: Node) -> void:
		n.set_meta("fn_role", role)
		n.set_meta("fn_props", props.duplicate())
	match role:
		"light":
			var l := OmniLight3D.new()
			l.light_color = BlockKit.LIGHT_COLORS.get(String(props.get("color", "warm")), BlockKit.LIGHT_COLORS["warm"])
			l.light_energy = float(BlockKit.LIGHT_ENERGY.get(String(props.get("energy", "normal")), 1.2))
			l.omni_range = clampf(2.5 + 2.0 * maxf(size.x, maxf(size.y, size.z)), 3.0, 24.0)
			l.shadow_enabled = false
			l.transform = xf
			tag.call(l)
			c.add_child(l)
		"sign":
			var text := String(props.get("text", "SIGN"))
			var lbl := Label3D.new()
			lbl.text = text
			lbl.font_size = 64
			lbl.outline_size = 10
			lbl.modulate = BlockKit.SIGN_COLORS.get(String(props.get("color", "amber")), BlockKit.SIGN_COLORS["amber"])
			lbl.pixel_size = minf(size.y * 0.62 / 64.0, size.x * 0.9 / (0.62 * 64.0 * float(maxi(1, text.length()))))
			# Text on the brick's front (+Z) face: the side that faces you when you place it from the builder camera.
			lbl.transform = xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, size.z * 0.5 + 0.004))
			tag.call(lbl)
			c.add_child(lbl)
		"door":
			var body := AnimatableBody3D.new()
			body.sync_to_physics = false   # moved from script in step_doors; with sync on, set positions are ignored
			body.transform = xf
			var mi := MeshInstance3D.new()
			mi.mesh = BlockKit.get_shape_mesh(String(f["shape"]), cells, cm)
			mi.material_override = BlockKit.get_material(String(f["mat"]))
			body.add_child(mi)
			var col := CollisionShape3D.new()
			col.shape = _box_shape(size)
			body.add_child(col)
			body.set_meta("fn_closed", xf.origin)
			tag.call(body)
			c.add_child(body)
			_doors.append({"node": body, "closed": xf.origin, "open": xf.origin + xf.basis.x.normalized() * size.x * 0.95,
				"t": 0.0, "reach": maxf(size.x, size.z) * 0.5})
		"seat":
			var n := maxi(1, floori(size.x / SEAT_SPACING_M))
			for i in n:
				var m := Marker3D.new()
				var x := (float(i) + 0.5) / float(n) * size.x - size.x * 0.5
				m.transform = xf * Transform3D(Basis.IDENTITY, Vector3(x, top_y, 0.0))
				tag.call(m)
				c.add_child(m)
		"terminal":
			var m := Marker3D.new()
			m.transform = xf
			tag.call(m)
			c.add_child(m)
		"spawn":
			var m := Marker3D.new()
			m.transform = xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -size.y * 0.5, 0.0))
			tag.call(m)
			c.add_child(m)


## All of this grid's bricks as one piece of geometry plus collision boxes, moved by `xf`: what a design looks like
## when it is placed inside another grid. {"surfaces": mat -> [verts, normals, uvs], "boxes": [[Transform3D,
## Vector3 size]], "tris": int}. Hidden faces between its bricks are already gone. Modules are left out.
func bake(xf: Transform3D = Transform3D.IDENTITY) -> Dictionary:
	var surfaces: Dictionary = {}
	var tris := 0
	var boxes: Array = []
	var functions: Array = []
	for id: int in bricks.keys():
		if _modules.has(id):
			continue
		var local: Dictionary = {}
		tris += _append_brick_geometry(id, local)
		_append_surfaces(local, xf, surfaces)
		var rec: Dictionary = bricks[id]
		var part := BlockKit.get_part(String(rec["part"]))
		var shape := String(part.get("shape", "cube"))
		var bxf := xf * brick_local_transform(id)
		if shape == "design":
			var inner := DesignLibrary.baked(String(part["design_ref"]))
			for box: Array in inner["boxes"]:
				boxes.append([bxf * (box[0] as Transform3D), box[1]])
			for f: Dictionary in inner.get("functions", []):
				var f2 := f.duplicate()
				f2["xf"] = bxf * (f["xf"] as Transform3D)
				functions.append(f2)
			continue
		var frole := BlockKit.function_role(part)
		if frole != "":
			functions.append({"role": frole, "props": (rec["props"] as Dictionary).duplicate(), "xf": bxf,
				"size_cells": rec["size"], "cell_m": cell_m, "mat": String(rec["mat"]), "shape": shape})
			if frole == "door" or frole == "spawn":
				continue
		var ext := Vector3(rec["size"] as Vector3i) * cell_m
		if shape == "arc":
			for ab: Array in BlockKit.arc_collision_boxes(rec["size"] as Vector3i, cell_m, rec.get("props", {})):
				boxes.append([bxf * (ab[0] as Transform3D), ab[1]])
			continue
		if shape == "diag":
			for db: Array in rec.get("boxes", []):
				boxes.append([xf * Transform3D(Basis.IDENTITY, (Vector3(db[0] as Vector3i) + Vector3(db[1] as Vector3i)) * 0.5 * cell_m),
					Vector3((db[1] as Vector3i) - (db[0] as Vector3i)) * cell_m])
			continue
		if shape == "plate":
			boxes.append([bxf * Transform3D(Basis.IDENTITY, Vector3(0.0, -ext.y * 0.25, 0.0)), Vector3(ext.x, ext.y * 0.5, ext.z)])
		else:
			boxes.append([bxf, ext])
	return {"surfaces": surfaces, "boxes": boxes, "tris": tris, "functions": functions}


## Appends ready-made surfaces (mat -> [verts, normals, uvs]) moved by `xf` onto `dst`.
static func _append_surfaces(src: Dictionary, xf: Transform3D, dst: Dictionary) -> void:
	var nb := xf.basis.inverse().transposed()
	for mat_id: String in src.keys():
		var s: Array = src[mat_id]
		if not dst.has(mat_id):
			dst[mat_id] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
		var d: Array = dst[mat_id]
		var dv: PackedVector3Array = d[0]
		var dn: PackedVector3Array = d[1]
		var du: PackedVector2Array = d[2]
		for v: Vector3 in (s[0] as PackedVector3Array):
			dv.append(xf * v)
		for n: Vector3 in (s[1] as PackedVector3Array):
			dn.append((nb * n).normalized())
		du.append_array(s[2] as PackedVector2Array)
		d[0] = dv
		d[1] = dn
		d[2] = du


## Rebuild every dirty chunk now (normally happens deferred, once per frame).
func flush() -> void:
	_flush_queued = false
	if mesh_cache_ref != "" and not _mesh_cache_used and not _dirty.is_empty():
		_mesh_cache_used = true
		if _flush_from_cache():
			return
	for ck: Vector3i in _dirty.keys():
		_rebuild_chunk(ck)
	_dirty.clear()


## The first build of a grid with `mesh_cache_ref` set: chunks come from the cache when it matches, else they are
## built and the cache is written. True when the whole build came from the cache.
func _flush_from_cache() -> bool:
	var key := _mesh_cache_key()
	var cached: Dictionary = _mem_mesh_cache.get(key, {})
	if cached.is_empty():
		cached = _read_mesh_cache(key)
	if not cached.is_empty() and _cache_fits(cached):
		_mem_mesh_cache[key] = cached
		for ck: Vector3i in _dirty.keys():
			_rebuild_chunk(ck, cached.get(ck, {}) as Dictionary)
		_dirty.clear()
		return true
	var out: Dictionary = {}
	for ck: Vector3i in _dirty.keys():
		var data := _rebuild_chunk(ck)
		if not data.is_empty():
			out[ck] = data
	_dirty.clear()
	_mem_mesh_cache[key] = out
	_write_mesh_cache(key, out)
	return true


## The cache holds exactly this grid's chunks (a guard on top of the key).
func _cache_fits(cached: Dictionary) -> bool:
	if cached.size() != _chunks.size():
		return false
	for ck: Vector3i in _chunks.keys():
		if not cached.has(ck):
			return false
	return true


## Key of this grid's cached build: the design files and print-cell sheets, the mesher scripts, and the settings
## that change what is drawn. Anything else that changes a stock design's geometry must feed in here too.
func _mesh_cache_key() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	var parts: PackedStringArray = [mesh_cache_ref, str(MESH_CACHE_VERSION), str(cell_m), str(collision_enabled),
		str(show_markers), str(render_modules), ",".join(PackedStringArray(skip_roles.keys()))]
	for f: String in _mesh_cache_sources():
		parts.append(FileAccess.get_md5(f))
	ctx.update("|".join(parts).to_utf8_buffer())
	return mesh_cache_ref.replace("/", "_") + "_" + ctx.finish().hex_encode()


static func _mesh_cache_sources() -> PackedStringArray:
	if not _cache_sources.is_empty():
		return _cache_sources
	var out: PackedStringArray = []
	for script_path: String in ["res://scripts/blocks/block_grid.gd", "res://scripts/blocks/block_kit.gd",
			"res://scripts/blocks/design_library.gd"]:
		out.append(script_path)
	for dir_path: String in [DesignLibrary.STOCK_DIR, "res://assets/models"]:
		for f: String in DirAccess.get_files_at(dir_path):
			if f.ends_with(DesignLibrary.EXT) or f.ends_with("_cells.json"):
				out.append(dir_path.path_join(f))
	_cache_sources = out
	return out


func _read_mesh_cache(key: String) -> Dictionary:
	var path := MESH_CACHE_DIR.path_join(key + ".bin")
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = f.get_var()
	return v if v is Dictionary else {}


func _write_mesh_cache(key: String, data: Dictionary) -> void:
	if not mesh_cache_write:
		return
	DirAccess.make_dir_recursive_absolute(MESH_CACHE_DIR)
	# Older builds of the same design are stale now.
	var prefix := mesh_cache_ref.replace("/", "_") + "_"
	for f: String in DirAccess.get_files_at(MESH_CACHE_DIR):
		if f.begins_with(prefix) and f.length() == prefix.length() + 32 + 4:
			DirAccess.remove_absolute(MESH_CACHE_DIR.path_join(f))
	var fw := FileAccess.open(MESH_CACHE_DIR.path_join(key + ".bin"), FileAccess.WRITE)
	if fw != null:
		fw.store_var(data)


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
	if _bulk_loading:
		return
	# Bricks touching this one change their hidden faces, so their chunks rebuild too.
	var o: Vector3i = rec["origin"]
	for nid: int in bricks_in_box(o - Vector3i.ONE, o + (rec["span"] as Vector3i) + Vector3i.ONE):
		_dirty[bricks[nid]["chunk"]] = true
	if not _flush_queued:
		_flush_queued = true
		call_deferred("flush")


## A solid, opaque cube brick hides any face pressed against it (worked out once, when it is placed).
func _is_occluder_brick(id: int) -> bool:
	return bool(bricks[id].get("occ", false))


## True when the brick's whole face in direction (axis, positive) is pressed against occluder bricks.
## The neighbours' footprints on that face are rectangles; the face is covered when their union covers it.
## Neighbours come from the small occluder buckets, so a face reads only the bricks right next to it.
func _face_covered(o: Vector3i, sp: Vector3i, axis: int, positive: bool) -> bool:
	var lo := o
	var hi := o + sp
	var layer := hi[axis] if positive else lo[axis] - 1
	var q_lo := lo
	var q_hi := hi
	q_lo[axis] = layer
	q_hi[axis] = layer + 1
	var a1 := (axis + 1) % 3
	var a2 := (axis + 2) % 3
	var fx0: int = lo[a1]
	var fx1: int = hi[a1]
	var fy0: int = lo[a2]
	var fy1: int = hi[a2]
	var b0 := _occ_bucket_of(q_lo)
	var b1 := _occ_bucket_of(q_hi - Vector3i.ONE)
	var one_bucket := b0 == b1
	var seen := {}
	var rects: Array = []
	var area := 0
	for bx in range(b0.x, b1.x + 1):
		for by in range(b0.y, b1.y + 1):
			for bz in range(b0.z, b1.z + 1):
				var bucket: Dictionary = _occ_buckets.get(Vector3i(bx, by, bz), {})
				for id: int in bucket:
					if not one_bucket:
						if seen.has(id):
							continue
						seen[id] = true
					var r: Dictionary = bricks[id]
					var ro: Vector3i = r["origin"]
					var rh: Vector3i = ro + (r["span"] as Vector3i)
					if ro[axis] > layer or rh[axis] <= layer:
						continue
					var x0 := maxi(ro[a1], fx0)
					var x1 := mini(rh[a1], fx1)
					var y0 := maxi(ro[a2], fy0)
					var y1 := mini(rh[a2], fy1)
					if x0 >= x1 or y0 >= y1:
						continue
					if x0 == fx0 and x1 == fx1 and y0 == fy0 and y1 == fy1:
						return true   # one neighbour covers the whole face
					rects.append([x0, x1, y0, y1])
					area += (x1 - x0) * (y1 - y0)
	if area < (fx1 - fx0) * (fy1 - fy0):
		return false   # not enough neighbour area to cover it, wherever it sits
	return _rects_cover(rects, fx0, fx1, fy0, fy1)


## Whether the union of rectangles (already clipped to the face) covers [x0, x1) x [y0, y1): the face is cut at every
## rectangle edge, each rectangle marks the pieces it spans, and every piece must be marked.
static func _rects_cover(rects: Array, x0: int, x1: int, y0: int, y1: int) -> bool:
	var xs := {x0: true, x1: true}
	var ys := {y0: true, y1: true}
	for r: Array in rects:
		xs[int(r[0])] = true
		xs[int(r[1])] = true
		ys[int(r[2])] = true
		ys[int(r[3])] = true
	var xl: Array = xs.keys()
	var yl: Array = ys.keys()
	xl.sort()
	yl.sort()
	var nx := xl.size() - 1
	var ny := yl.size() - 1
	var marks := PackedByteArray()
	marks.resize(nx * ny)
	for r: Array in rects:
		var i0 := xl.bsearch(int(r[0]))
		var i1 := xl.bsearch(int(r[1]))
		var j0 := yl.bsearch(int(r[2]))
		var j1 := yl.bsearch(int(r[3]))
		for i in range(i0, i1):
			var row := i * ny
			for j in range(j0, j1):
				marks[row + j] = 1
	return marks.count(0) == 0


static func _shape_arrays(shape: String, size: Vector3i, c_m: float, thick: int = 1, a_from: float = 0.0, a_to: float = 90.0) -> Array:
	var key := "%s|%d,%d,%d|%.3f|%d|%.2f|%.2f" % [shape, size.x, size.y, size.z, c_m, thick, a_from, a_to]
	if _arrays_cache.has(key):
		return _arrays_cache[key]
	var mesh := BlockKit.get_shape_mesh(shape, size, c_m, thick, a_from, a_to)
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


static func _slope_shape(size: Vector3) -> ConvexPolygonShape3D:
	var key := "%.3f,%.3f,%.3f" % [size.x, size.y, size.z]
	if _slope_shape_cache.has(key):
		return _slope_shape_cache[key]
	var h := size * 0.5
	var s := ConvexPolygonShape3D.new()
	s.points = PackedVector3Array([
		Vector3(-h.x, -h.y, -h.z),
		Vector3( h.x, -h.y, -h.z),
		Vector3(-h.x, -h.y,  h.z),
		Vector3( h.x, -h.y,  h.z),
		Vector3(-h.x,  h.y, -h.z),
		Vector3( h.x,  h.y, -h.z),
	])
	_slope_shape_cache[key] = s
	return s


## Rebuild one chunk's node: one merged mesh and (with collision on) one body. `cached` is that chunk's entry from
## the mesh cache ({tris, surfaces, shapes}); without it the geometry is worked out from the bricks.
func _rebuild_chunk(ck: Vector3i, cached: Dictionary = {}) -> Dictionary:
	if not _chunks.has(ck):
		return {}
	var entry: Dictionary = _chunks[ck]
	var old: Node = entry["node"]
	if old != null and is_instance_valid(old):
		remove_child(old)
		old.queue_free()
	entry["node"] = null
	var ids: Dictionary = entry["ids"]
	if ids.is_empty():
		_chunks.erase(ck)
		return {}
	var data := cached if not cached.is_empty() else _chunk_data(ids)
	_make_chunk_node(ck, data)
	return data


## A chunk's geometry as plain data: {tris, surfaces: mat_id -> [verts, normals, uvs], shapes: [[kind, xf, size]]}.
func _chunk_data(ids: Dictionary) -> Dictionary:
	var surfaces: Dictionary = {}
	var tris := 0
	for id: int in ids.keys():
		tris += _append_brick_geometry(id, surfaces)
	var shapes: Array = []
	if collision_enabled:
		_build_chunk_collision(ids, shapes)
	return {"tris": tris, "surfaces": surfaces, "shapes": shapes}


func _make_chunk_node(ck: Vector3i, data: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Chunk_%d_%d_%d" % [ck.x, ck.y, ck.z]
	var surfaces: Dictionary = data["surfaces"]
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
		var smat: Material = material_overrides.get(mat_id, null)
		mesh.surface_set_material(mesh.get_surface_count() - 1, smat if smat != null else BlockKit.get_material(mat_id))
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	root.add_child(mi)

	var shapes: Array = data["shapes"]
	if collision_enabled:
		var body := StaticBody3D.new()
		body.name = "Body"
		body.set_meta("block_grid", self)
		body.set_meta("chunk", ck)
		root.add_child(body)
		_apply_shapes(body, shapes)

	root.set_meta("tris", int(data["tris"]))
	root.set_meta("boxes", shapes.size() if collision_enabled else 0)
	add_child(root)
	_chunks[ck]["node"] = root


## Appends one brick's triangles (minus hidden faces) to the per-material arrays. Returns triangles added.
func _append_brick_geometry(id: int, surfaces: Dictionary) -> int:
	var rec: Dictionary = bricks[id]
	var part := BlockKit.get_part(String(rec["part"]))
	if skip_roles.has(String(part.get("role", ""))):
		return 0
	var frole := BlockKit.function_role(part)
	if frole == "door" or (frole == "spawn" and not show_markers):
		return 0   # doors are drawn by their own moving node; spawns only show in the builder
	var shape := String(part.get("shape", "cube"))
	var o: Vector3i = rec["origin"]
	var sp: Vector3i = rec["span"]
	var xf := brick_local_transform(id)
	if shape == "design":
		var bk := DesignLibrary.baked(String(part["design_ref"]))
		_append_surfaces(bk["surfaces"] as Dictionary, xf, surfaces)
		return int(bk["tris"])
	var bp: Dictionary = rec.get("props", {})
	var arrays := _shape_arrays(shape, rec["size"] as Vector3i, cell_m, int(bp.get("thick", 1)),
		float(bp.get("from", 0.0)), float(bp.get("to", 90.0)))
	var added := _append_arrays(arrays, xf, String(rec["mat"]), surfaces, o, sp)
	if bool(part.get("print", false)):
		added += _append_print(rec, xf, surfaces)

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


## A print panel's picture: one quad just in front of its +Z face, UV-mapped to the chosen cell of its sheet.
func _append_print(rec: Dictionary, xf: Transform3D, surfaces: Dictionary) -> int:
	var props: Dictionary = rec.get("props", {})
	var sheet := String(props.get("sheet", "screen"))
	var uv := BlockKit.print_uv(sheet, String(props.get("cell", "")))
	var h := Vector3(rec["size"] as Vector3i) * cell_m * 0.5
	var z := h.z + 0.003
	var mat := "print_" + sheet
	if not surfaces.has(mat):
		surfaces[mat] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
	var d: Array = surfaces[mat]
	var dv: PackedVector3Array = d[0]
	var dn: PackedVector3Array = d[1]
	var du: PackedVector2Array = d[2]
	var tl := Vector3(-h.x, h.y, z)
	var tr := Vector3(h.x, h.y, z)
	var br := Vector3(h.x, -h.y, z)
	var bl := Vector3(-h.x, -h.y, z)
	var uv_tl := uv.position
	var uv_tr := Vector2(uv.end.x, uv.position.y)
	var uv_br := uv.end
	var uv_bl := Vector2(uv.position.x, uv.end.y)
	var n := (xf.basis * Vector3.BACK).normalized()
	for tri: Array in [[bl, br, tr, uv_bl, uv_br, uv_tr], [bl, tr, tl, uv_bl, uv_tr, uv_tl]]:
		for k in 3:
			dv.append(xf * (tri[k] as Vector3))
			dn.append(n)
			du.append(tri[k + 3] as Vector2)
	d[0] = dv
	d[1] = dn
	d[2] = du
	return 2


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
			dn.append((nb * sn[i]).normalized())
			dn.append((nb * sn[i + 1]).normalized())
			dn.append((nb * sn[i + 2]).normalized())
			du.append(su[i])
			du.append(su[i + 1])
			du.append(su[i + 2])
			added += 1
		i += 3
	dst[0] = dv
	dst[1] = dn
	dst[2] = du
	return added


## One body per chunk. Small cube bricks are greedy-merged by cell into bigger boxes; every other brick is one box
## (a stretched cube is already one big box).
func _build_chunk_collision(ids: Dictionary, out: Array) -> int:
	var solid: Dictionary = {}
	var boxes := 0
	for id: int in ids.keys():
		var rec: Dictionary = bricks[id]
		var part := BlockKit.get_part(String(rec["part"]))
		var shape := String(part.get("shape", "cube"))
		var o: Vector3i = rec["origin"]
		var sp: Vector3i = rec["span"]
		var crole := BlockKit.function_role(part)
		if crole == "door" or crole == "spawn":
			continue   # a door's body moves with it; spawn points are not solid
		if shape == "design":
			var bxf := brick_local_transform(id)
			for box: Array in DesignLibrary.baked(String(part["design_ref"]))["boxes"]:
				_shape_out(out, bxf * (box[0] as Transform3D), box[1] as Vector3)
				boxes += 1
			continue
		var yawed := not is_zero_approx(float((rec.get("props", {}) as Dictionary).get("yaw", 0.0)))
		if shape == "cube" and sp.x * sp.y * sp.z <= MERGE_MAX_CELLS and not yawed:
			for x in range(o.x, o.x + sp.x):
				for y in range(o.y, o.y + sp.y):
					for z in range(o.z, o.z + sp.z):
						solid[Vector3i(x, y, z)] = true
			continue
		var ext := Vector3(rec["size"] as Vector3i) * cell_m
		if shape == "arc" and not yawed:
			var bxf := brick_local_transform(id)
			for ab: Array in BlockKit.arc_collision_boxes(rec["size"] as Vector3i, cell_m, rec.get("props", {})):
				_shape_out(out, bxf * (ab[0] as Transform3D), ab[1] as Vector3)
				boxes += 1
			continue
		if shape == "diag" and not yawed:
			for b: Array in rec.get("boxes", []):
				_shape_out(out, Transform3D(Basis.IDENTITY, (Vector3(b[0] as Vector3i) + Vector3(b[1] as Vector3i)) * 0.5 * cell_m),
					Vector3((b[1] as Vector3i) - (b[0] as Vector3i)) * cell_m)
				boxes += 1
			continue
		if shape == "slope" or shape == "stairs":
			out.append([1, brick_local_transform(id), ext])
			boxes += 1
			continue
		var local := Transform3D.IDENTITY
		var size := ext
		if shape == "plate":
			size = Vector3(ext.x, ext.y * 0.5, ext.z)
			local.origin = Vector3(0.0, -ext.y * 0.25, 0.0)
		_shape_out(out, brick_local_transform(id) * local, size)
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
		_shape_out(out, Transform3D(Basis.IDENTITY, center), size)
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


## Collision shapes are worked out as data ([kind, transform, size]; kind 0 box, 1 slope) and added to the body
## afterwards, so a chunk's collision can be cached with its mesh.
static func _shape_out(out: Array, xf: Transform3D, size: Vector3) -> void:
	out.append([0, xf, size])


func _apply_shapes(body: StaticBody3D, shapes: Array) -> void:
	for sh: Array in shapes:
		if int(sh[0]) == 1:
			var col := CollisionShape3D.new()
			col.shape = _slope_shape(sh[2] as Vector3)
			col.transform = sh[1] as Transform3D
			body.add_child(col)
		else:
			_add_box(body, sh[1] as Transform3D, sh[2] as Vector3)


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
	tilt_x: int = 0,
	size: Vector3i = Vector3i.ZERO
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
	var span := part_span(part_id, rot_y, tilt_x, size)
	# Pull origin back along negative normal directions so multi-cell bricks sit flush on the hit face.
	var ox := cell.x - (span.x - 1) if local_n.x < -0.5 else cell.x
	var oy := cell.y - (span.y - 1) if local_n.y < -0.5 else cell.y
	var oz := cell.z - (span.z - 1) if local_n.z < -0.5 else cell.z
	return Vector3i(ox, oy, oz)


## Aggregate stats across this grid and all nested sub-grids. A stretched brick weighs (and a stretched thruster
## pushes) in proportion to its volume against the part's own size.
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
		if part.has("design_ref") and not bool(part.get("missing", false)):
			# A placed design weighs, pushes and costs what its own bricks do.
			stats["bricks"] = int(stats["bricks"]) + 1
			stats["mass"] = float(stats["mass"]) + float(part.get("mass", 1.0))
			stats["thrust"] = float(stats["thrust"]) + float(part.get("thrust", 0.0))
			var dstats: Dictionary = DesignLibrary.load_ref(String(part["design_ref"])).get("stats", {})
			var dm: Dictionary = dstats.get("materials", {})
			var tm: Dictionary = stats["materials"]
			for k: String in dm.keys():
				tm[k] = int(tm.get(k, 0)) + int(dm[k])
			var roles_d: Dictionary = stats["roles"]
			roles_d["design"] = int(roles_d.get("design", 0)) + 1
			continue
		var own: Vector3i = part.get("size", span)
		var scale := float(vol) / float(maxi(1, own.x * own.y * own.z))
		stats["bricks"] = int(stats["bricks"]) + 1
		stats["mass"] = float(stats["mass"]) + float(part.get("mass", 1.0)) * scale
		stats["thrust"] = float(stats["thrust"]) + float(part.get("thrust", 0.0)) * scale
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


## Serialize this grid and any nested sub-grids into a plain JSON-safe Dictionary. A brick's "size" is written only
## when it was stretched away from its part's own size, so old blueprints and new ones read the same.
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
		var part := BlockKit.get_part(String(rec["part"]))
		var sz: Vector3i = rec["size"]
		if part.has("design_ref") or (BlockKit.is_stretchable(part) and sz != (part["size"] as Vector3i)):
			entry["size"] = [sz.x, sz.y, sz.z]
		var props: Dictionary = rec.get("props", {})
		if not props.is_empty() and props != BlockKit.merged_props(part, {}):
			entry["props"] = props.duplicate()
		var sub: BlockGrid = rec.get("subgrid", null)
		if sub != null and is_instance_valid(sub):
			entry["subgrid"] = sub.to_dict()
		list.append(entry)
	return {
		"format": FORMAT,
		"name": grid_name,
		"cell_m": cell_m,
		"spin_rpm": spin_rpm,
		"bricks": list,
	}


## Rebuild this grid (and nested sub-grids) from a Dictionary produced by `to_dict()` (format 1 or 2).
func from_dict(data: Dictionary) -> void:
	cell_m = maxf(0.01, float(data.get("cell_m", cell_m)))
	clear_all()
	grid_name = String(data.get("name", grid_name))
	spin_rpm = float(data.get("spin_rpm", spin_rpm))
	_bulk_loading = true
	for item_v in data.get("bricks", []):
		if not (item_v is Dictionary):
			continue
		var item: Dictionary = item_v
		var o_arr: Array = item.get("origin", [0, 0, 0])
		if o_arr.size() < 3:
			continue
		var origin := Vector3i(int(o_arr[0]), int(o_arr[1]), int(o_arr[2]))
		var size := Vector3i.ZERO
		var s_arr: Variant = item.get("size", null)
		if s_arr is Array and (s_arr as Array).size() == 3:
			size = Vector3i(int(s_arr[0]), int(s_arr[1]), int(s_arr[2]))
		var has_sub := item.has("subgrid") and (item["subgrid"] is Dictionary)
		var id := place_brick(
			origin,
			String(item.get("part", "brick_1x1")),
			String(item.get("mat", "")),
			int(item.get("rot_y", 0)),
			int(item.get("tilt_x", 0)),
			not has_sub,
			size,
			item.get("props", {}) if item.get("props", null) is Dictionary else {}
		)
		if id > 0 and item.get("props", null) is Dictionary:
			set_brick_props(id, item["props"] as Dictionary)
		if id > 0 and has_sub:
			var sub: BlockGrid = bricks[id].get("subgrid", null)
			if sub != null:
				sub.from_dict(item["subgrid"] as Dictionary)
	_bulk_loading = false
	if not _flush_queued:
		_flush_queued = true
		call_deferred("flush")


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


## The first, slow hidden-face check (cell by cell / whole-bucket scan). Kept only so tests can check the fast
## one gives the same answer; the game never calls it.
## The neighbours' footprints on that face are rectangles; the face is covered when their union covers it.
func _face_covered_reference(o: Vector3i, sp: Vector3i, axis: int, positive: bool) -> bool:
	var lo := o
	var hi := o + sp
	var layer := hi[axis] if positive else lo[axis] - 1
	var q_lo := lo
	var q_hi := hi
	q_lo[axis] = layer
	q_hi[axis] = layer + 1
	var a1 := (axis + 1) % 3
	var a2 := (axis + 2) % 3
	if (hi[a1] - lo[a1]) * (hi[a2] - lo[a2]) <= SMALL_CELLS:
		# Small face: every cell across it must belong to an occluder.
		var c := Vector3i.ZERO
		c[axis] = layer
		for i in range(lo[a1], hi[a1]):
			for j in range(lo[a2], hi[a2]):
				c[a1] = i
				c[a2] = j
				var id := cell_owner(c)
				if id <= 0 or not _is_occluder_brick(id):
					return false
		return true
	var rects: Array = []   # [x0, x1, y0, y1] clipped to the face, in (a1, a2) cells
	for id: int in bricks_in_box(q_lo, q_hi):
		if not _is_occluder_brick(id):
			continue
		var r: Dictionary = bricks[id]
		var ro: Vector3i = r["origin"]
		var rh: Vector3i = ro + (r["span"] as Vector3i)
		rects.append([maxi(ro[a1], lo[a1]), mini(rh[a1], hi[a1]), maxi(ro[a2], lo[a2]), mini(rh[a2], hi[a2])])
	if rects.is_empty():
		return false
	return _rects_cover_reference(rects, lo[a1], hi[a1], lo[a2], hi[a2])


## Whether the union of rectangles covers [x0, x1) x [y0, y1), by cutting the face at every rectangle edge.
static func _rects_cover_reference(rects: Array, x0: int, x1: int, y0: int, y1: int) -> bool:
	var xs := {x0: true, x1: true}
	var ys := {y0: true, y1: true}
	for r: Array in rects:
		xs[int(r[0])] = true
		xs[int(r[1])] = true
		ys[int(r[2])] = true
		ys[int(r[3])] = true
	var xl: Array = xs.keys()
	var yl: Array = ys.keys()
	xl.sort()
	yl.sort()
	for i in xl.size() - 1:
		var cx0: int = xl[i]
		var cx1: int = xl[i + 1]
		if cx1 <= x0 or cx0 >= x1:
			continue
		for j in yl.size() - 1:
			var cy0: int = yl[j]
			var cy1: int = yl[j + 1]
			if cy1 <= y0 or cy0 >= y1:
				continue
			var hit := false
			for r: Array in rects:
				if int(r[0]) <= cx0 and int(r[1]) >= cx1 and int(r[2]) <= cy0 and int(r[3]) >= cy1:
					hit = true
					break
			if not hit:
				return false
	return true
