class_name BlockGrid
extends Node3D

## A 0.5 m sub-meter brick grid (Blockland / Avorion hybrid).
## Holds snapped LEGO-bit parts, collision bodies for raycast building & walking,
## recursive grid-in-grid spinning sub-grids (via Rotor parts), stats, and JSON serialization.

signal grid_changed

@export var grid_name: String = "CoreGrid"
@export var cell_m: float = BlockKit.CELL_M
@export var is_subgrid: bool = false
@export var spin_rpm: float = 0.0

## brick_id (int) -> {id, part, mat, origin (Vector3i), rot_y, tilt_x, span (Vector3i), node, subgrid}
var bricks: Dictionary = {}
## cell (Vector3i) -> brick_id (int)
var cells: Dictionary = {}
var _next_id: int = 1


func _process(delta: float) -> void:
	if is_subgrid and absf(spin_rpm) > 0.001:
		rotate_object_local(Vector3.UP, spin_rpm * TAU / 60.0 * delta)


## Check whether every cell in the brick's rotated footprint is free.
func can_place(origin: Vector3i, part_id: String, rot_y: int = 0, tilt_x: int = 0) -> bool:
	var part := BlockKit.get_part(part_id)
	var span := BlockKit.rotated_size(part["size"] as Vector3i, rot_y, tilt_x)
	for x in range(origin.x, origin.x + span.x):
		for y in range(origin.y, origin.y + span.y):
			for z in range(origin.z, origin.z + span.z):
				if cells.has(Vector3i(x, y, z)):
					return false
	return true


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
	var resolved_mat := mat_id if mat_id != "" else String(part["mat"])
	var ry := ((rot_y % 4) + 4) % 4
	var tx := ((tilt_x % 4) + 4) % 4
	var span := BlockKit.rotated_size(part["size"] as Vector3i, ry, tx)
	var id := _next_id
	_next_id += 1

	var node := _build_brick_node(id, origin, span, part, resolved_mat, ry, tx)
	add_child(node)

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
		"node": node,
		"subgrid": subgrid,
	}
	bricks[id] = rec
	for x in range(origin.x, origin.x + span.x):
		for y in range(origin.y, origin.y + span.y):
			for z in range(origin.z, origin.z + span.z):
				cells[Vector3i(x, y, z)] = id

	grid_changed.emit()
	return id


## Remove a brick by id (and any sub-grid mounted on it).
func remove_brick(brick_id: int) -> bool:
	if not bricks.has(brick_id):
		return false
	var rec: Dictionary = bricks[brick_id]
	var origin: Vector3i = rec["origin"]
	var span: Vector3i = rec["span"]
	for x in range(origin.x, origin.x + span.x):
		for y in range(origin.y, origin.y + span.y):
			for z in range(origin.z, origin.z + span.z):
				cells.erase(Vector3i(x, y, z))
	var node: Node = rec["node"]
	if node != null and is_instance_valid(node):
		node.queue_free()
	var sub: BlockGrid = rec.get("subgrid", null)
	if sub != null and is_instance_valid(sub):
		sub.queue_free()
	bricks.erase(brick_id)
	grid_changed.emit()
	return true


func clear_all() -> void:
	for id: int in bricks.keys():
		var rec: Dictionary = bricks[id]
		var node: Node = rec["node"]
		if node != null and is_instance_valid(node):
			node.queue_free()
		var sub: BlockGrid = rec.get("subgrid", null)
		if sub != null and is_instance_valid(sub):
			sub.queue_free()
	bricks.clear()
	cells.clear()
	_next_id = 1
	grid_changed.emit()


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
	var part := BlockKit.get_part(part_id)
	var span := BlockKit.rotated_size(part["size"] as Vector3i, rot_y, tilt_x)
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
		"materials": {"alloy": 0, "silicate": 0, "crystal": 0},
	}
	for id: int in bricks.keys():
		var rec: Dictionary = bricks[id]
		var part := BlockKit.get_part(String(rec["part"]))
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


func _build_brick_node(
	id: int,
	origin: Vector3i,
	span: Vector3i,
	part: Dictionary,
	mat_id: String,
	rot_y: int,
	tilt_x: int
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Brick_%d" % id
	body.set_meta("block_grid", self)
	body.set_meta("brick_id", id)
	body.position = brick_center_local(origin, span, cell_m)
	body.basis = BlockKit.orientation_basis(rot_y, tilt_x)

	var shape_name := String(part.get("shape", "cube"))
	var base_size: Vector3i = part["size"]
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = BlockKit.get_shape_mesh(shape_name, base_size, cell_m)
	mi.material_override = BlockKit.get_material(mat_id)
	body.add_child(mi)

	# Simple functional visual accents (turret barrel, rotor hub) scaled with cell_m.
	var role := String(part.get("role", ""))
	if role == "turret":
		var barrel := MeshInstance3D.new()
		barrel.mesh = BlockKit.get_shape_mesh("cylinder", Vector3i(1, 2, 1), cell_m)
		barrel.scale = Vector3(0.28, 0.9, 0.28)
		barrel.position = Vector3(0.0, 0.24 * cell_m, -0.7 * cell_m)
		barrel.rotation.x = PI * 0.5
		barrel.material_override = BlockKit.get_material("glow_blue")
		body.add_child(barrel)
	elif role == "rotor":
		var cap := MeshInstance3D.new()
		cap.mesh = BlockKit.get_shape_mesh("cylinder", Vector3i(1, 1, 1), cell_m)
		cap.scale = Vector3(0.55, 0.22, 0.55)
		cap.position = Vector3(0.0, cell_m * 0.55, 0.0)
		cap.material_override = BlockKit.get_material("glow_blue")
		body.add_child(cap)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var ext := Vector3(base_size) * cell_m
	if shape_name == "plate":
		box.size = Vector3(ext.x, ext.y * 0.5, ext.z)
		col.position = Vector3(0.0, -ext.y * 0.25, 0.0)
	else:
		box.size = ext
	col.shape = box
	body.add_child(col)
	return body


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
