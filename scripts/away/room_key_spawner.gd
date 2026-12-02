class_name RoomKeySpawner
extends RefCounted

## Converts `.ship` (and future `.site` / `.bld`) grid coordinates `(deck, x, y)` into interior
## 3D positions, provides crate-aware BFS grid pathfinding, and spawns Away-Team entities.

const AwayActorRef := preload("res://scripts/away/away_actor.gd")
const AwayInteractableRef := preload("res://scripts/away/away_interactable.gd")

var hull: Dictionary = {}
var cell_m: float = 1.5
var deck_h: float = 3.0
var mid_x: float = 0.0
var mid_y: float = 0.0
var base_lv: int = 0
var length: int = 0
var beam: int = 0
var decks: Dictionary = {}         # int level -> PackedStringArray rows
var blocked_cells: Dictionary = {} # Vector3i(gx, gy, deck) -> true
var _door_links: Dictionary = {}   # Vector3i -> Array[Vector3i]
var _walk_graph: Dictionary = {}   # Vector3i -> Array[Vector3i]


func _init(p_hull: Dictionary = {}, interior: Node3D = null) -> void:
	if not p_hull.is_empty():
		configure(p_hull, interior)


func configure(p_hull: Dictionary, interior: Node3D = null) -> void:
	hull = p_hull
	blocked_cells.clear()
	_door_links.clear()
	_walk_graph.clear()

	var bp: Dictionary = hull.get("blueprint", {})
	var plan: Dictionary = hull.get("plan", {})
	decks = plan.get("decks", {})
	length = int(plan.get("length", 0))
	beam = int(plan.get("beam", 0))

	if interior != null and interior.has_meta("grid_meta"):
		var gm: Dictionary = interior.get_meta("grid_meta")
		cell_m = float(gm.get("cell_m", 1.5))
		deck_h = float(gm.get("deck_h", 3.0))
		mid_x = float(gm.get("mid_x", 0.0))
		mid_y = float(gm.get("mid_y", 0.0))
		base_lv = int(gm.get("base_lv", 0))
		length = int(gm.get("length", length))
		beam = int(gm.get("beam", beam))
	else:
		var grid: Dictionary = bp.get("grid", {})
		cell_m = float(grid.get("cell_m", 1.5))
		deck_h = float(grid.get("deck_height_m", 3.0))
		var levels: Array = decks.keys()
		levels.sort()
		base_lv = int(levels[0]) if not levels.is_empty() else 0
		var min_x := length
		var max_x := -1
		for lv in levels:
			var rows: PackedStringArray = decks[lv]
			for y in beam:
				for x in length:
					if rows[y][x] != ".":
						min_x = mini(min_x, x)
						max_x = maxi(max_x, x)
		mid_x = float(min_x + max_x) * 0.5 if max_x >= min_x else 0.0
		mid_y = float(beam - 1) * 0.5

	if interior != null and interior.has_meta("prop_blocked_cells"):
		for c: Variant in interior.get_meta("prop_blocked_cells"):
			if c is Vector3i:
				blocked_cells[c as Vector3i] = true

	for d: Dictionary in bp.get("decks", []):
		var lv := int(d.get("level", 0))
		for dr: Dictionary in d.get("doors", []):
			var px := int(dr.get("x", -1))
			var py := int(dr.get("y", -1))
			var dir := String(dr.get("dir", ""))
			var qx := px + (1 if dir == "e" else 0)
			var qy := py + (1 if dir == "s" else 0)
			var a := Vector3i(px, py, lv)
			var b := Vector3i(qx, qy, lv)
			_add_link(_door_links, a, b)

	_walk_graph = build_walk_graph()


func cell_to_local(deck: int, gx: int, gy: int, y_offset: float = 0.0) -> Vector3:
	var wx := (float(gy) - mid_y) * cell_m
	var wz := -(float(gx) - mid_x) * cell_m
	var wy := float(deck - base_lv) * deck_h + y_offset
	return Vector3(wx, wy, wz)


func cell3_to_local(cell: Vector3i, y_offset: float = 0.0) -> Vector3:
	return cell_to_local(cell.z, cell.x, cell.y, y_offset)


func local_to_cell(pos: Vector3) -> Vector3i:
	var gx := clampi(roundi(mid_x - pos.z / maxf(0.01, cell_m)), 0, maxi(0, length - 1))
	var gy := clampi(roundi(mid_y + pos.x / maxf(0.01, cell_m)), 0, maxi(0, beam - 1))
	var lv := base_lv + roundi(pos.y / maxf(0.01, deck_h))
	var levels: Array = decks.keys()
	levels.sort()
	if not decks.has(lv) and not levels.is_empty():
		var best_lv := int(levels[0])
		var best_dist := absf(float(best_lv - lv))
		for k in levels:
			var d := absf(float(int(k) - lv))
			if d < best_dist:
				best_dist = d
				best_lv = int(k)
		lv = best_lv
	return Vector3i(gx, gy, lv)


func cell_char(deck: int, gx: int, gy: int) -> String:
	if not decks.has(deck) or gx < 0 or gy < 0 or gx >= length or gy >= beam:
		return "."
	return (decks[deck] as PackedStringArray)[gy][gx]


func is_walkable_cell(deck: int, gx: int, gy: int) -> bool:
	var ch := cell_char(deck, gx, gy)
	if ch == "" or not ShipFile.CATALOG.has(ch):
		return false
	if not bool(ShipFile.CATALOG[ch][1]):
		return false
	return not blocked_cells.has(Vector3i(gx, gy, deck))


func set_cell_blocked(cell: Vector3i, is_blocked: bool) -> void:
	if is_blocked:
		blocked_cells[cell] = true
	else:
		blocked_cells.erase(cell)
	_walk_graph = build_walk_graph()


func build_walk_graph() -> Dictionary:
	var graph: Dictionary = {}
	var levels: Array = decks.keys()
	levels.sort()

	for lv_raw in levels:
		var lv := int(lv_raw)
		for gy in beam:
			for gx in length:
				if not is_walkable_cell(lv, gx, gy):
					continue
				var a := Vector3i(gx, gy, lv)
				var ch := cell_char(lv, gx, gy)
				if not graph.has(a):
					graph[a] = []
				for s: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
					var nx := gx + s.x
					var ny := gy + s.y
					if not is_walkable_cell(lv, nx, ny):
						continue
					var o := cell_char(lv, nx, ny)
					if o == ch or (ShipFile.OPEN.has(ch) and ShipFile.OPEN.has(o)):
						_add_link(graph, a, Vector3i(nx, ny, lv))
				if ShipFile.VERTICAL.has(ch) and is_walkable_cell(lv + 1, gx, gy):
					if cell_char(lv + 1, gx, gy) == ch:
						_add_link(graph, a, Vector3i(gx, gy, lv + 1))

	for a: Vector3i in _door_links.keys():
		if not is_walkable_cell(a.z, a.x, a.y):
			continue
		for b: Vector3i in _door_links[a]:
			if is_walkable_cell(b.z, b.x, b.y):
				_add_link(graph, a, b)

	return graph


func find_path(from_cell: Vector3i, to_cell: Vector3i, occupied: Dictionary = {}) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if from_cell == to_cell:
		return out
	if not _walk_graph.has(from_cell) or not _walk_graph.has(to_cell):
		return out

	var queue: Array[Vector3i] = [from_cell]
	var head := 0
	var came_from := {from_cell: from_cell}

	while head < queue.size():
		var cur := queue[head]
		head += 1
		if cur == to_cell:
			break
		var neighbors: Array = _walk_graph.get(cur, [])
		for nxt: Vector3i in neighbors:
			if came_from.has(nxt):
				continue
			if nxt != to_cell and occupied.has(nxt):
				continue
			came_from[nxt] = cur
			queue.append(nxt)

	if not came_from.has(to_cell):
		return out

	var rev: Array[Vector3i] = []
	var step := to_cell
	while step != from_cell:
		rev.append(step)
		step = came_from[step]
	rev.reverse()
	return rev


## Score how good `cell` is as tactical cover against `threat_cell` (cargo crates, doorway corners, bulkheads).
func cover_score(cell: Vector3i, threat_cell: Vector3i) -> float:
	if cell.z != threat_cell.z or not _walk_graph.has(cell):
		return 0.0
	var to_threat := Vector2(float(threat_cell.x - cell.x), float(threat_cell.y - cell.y))
	var threat_len := to_threat.length()
	if threat_len < 0.01:
		return 0.0
	var threat_dir := to_threat / threat_len

	var neighbors: Array = _walk_graph.get(cell, [])
	var linked_set := {}
	for n: Vector3i in neighbors:
		linked_set[n] = true

	var score := 0.0
	var has_side_wall := false
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nb := Vector3i(cell.x + d.x, cell.y + d.y, cell.z)
		var align := Vector2(float(d.x), float(d.y)).dot(threat_dir)
		if blocked_cells.has(nb):
			# Waist-high cargo crate / prop cover (lets actor fire over/around it)
			score += 3.0 if align > 0.25 else 1.5
		elif not linked_set.has(nb):
			# Solid bulkhead: directly in front blocks LOS (penalize), beside us is a peek corner
			if align > 0.65:
				score -= 2.5
			elif absf(align) <= 0.65:
				has_side_wall = true
				score += 0.9

	# Doorway jamb / corner bonus: standing at or next to a door with a side wall to peek around
	if has_side_wall:
		var near_door := _door_links.has(cell)
		if not near_door:
			for n: Vector3i in neighbors:
				if _door_links.has(n):
					near_door = true
					break
		if near_door:
			score += 2.2
	return maxf(0.0, score)


## Bounded same-deck BFS from `from_cell` to pick a nearby crate/doorway cover cell facing `threat_cell`.
func find_cover_cell(
	from_cell: Vector3i,
	threat_cell: Vector3i,
	preferred_range_m: float,
	occupied: Dictionary = {},
	max_steps: int = 4
) -> Vector3i:
	if from_cell.z != threat_cell.z or not _walk_graph.has(from_cell):
		return from_cell

	var queue: Array[Vector3i] = [from_cell]
	var dist_map := {from_cell: 0}
	var head := 0
	var threat_pos := cell3_to_local(threat_cell, 0.0)

	var best_cell := from_cell
	var best_val := -9999.0

	while head < queue.size():
		var cur := queue[head]
		head += 1
		var steps := int(dist_map[cur])

		if cur != threat_cell and (cur == from_cell or not occupied.has(cur)):
			var cov := cover_score(cur, threat_cell)
			if cov > 0.0 or cur == from_cell:
				var d_m := cell3_to_local(cur, 0.0).distance_to(threat_pos)
				var range_pen := absf(d_m - preferred_range_m) * 0.35
				if d_m < 2.6:
					range_pen += (2.6 - d_m) * 1.4
				elif d_m > preferred_range_m + 5.0:
					range_pen += (d_m - (preferred_range_m + 5.0)) * 0.8
				var val := cov - range_pen - float(steps) * 0.45
				if val > best_val:
					best_val = val
					best_cell = cur

		if steps >= max_steps:
			continue
		for nxt: Vector3i in _walk_graph.get(cur, []):
			if nxt.z != from_cell.z or dist_map.has(nxt):
				continue
			if nxt == threat_cell or occupied.has(nxt):
				continue
			dist_map[nxt] = steps + 1
			queue.append(nxt)

	return best_cell


func spawn_sandbox_manifest(parent: Node3D, manifest: Dictionary, use_avatar: bool = true) -> Dictionary:
	var ps_cfg: Dictionary = manifest.get("player_spawn", {"deck": 0, "x": 13, "y": 2, "yaw": -PI * 0.5})
	var p_deck := int(ps_cfg.get("deck", 0))
	var px := int(ps_cfg.get("x", 13))
	var py := int(ps_cfg.get("y", 2))
	var p_yaw := float(ps_cfg.get("yaw", -PI * 0.5))
	var p_pos := cell_to_local(p_deck, px, py, 0.08)

	var actors: Array = []
	for e: Dictionary in manifest.get("enemies", []):
		var actor = AwayActorRef.new()
		actor.actor_id = String(e.get("id", "pirate_%d" % actors.size()))
		actor.display_name = String(e.get("name", "Freeport Pirate"))
		actor.faction = String(e.get("faction", "FREEPORT"))
		var ed := int(e.get("deck", 0))
		var ex := int(e.get("x", 14))
		var ey := int(e.get("y", 5))
		actor.grid_cell = Vector3i(ex, ey, ed)
		actor.avatar_seed = int(e.get("seed", 101 + actors.size() * 17))
		actor.max_shield = float(e.get("max_shield", 25.0))
		actor.shield = actor.max_shield
		actor.max_hp = float(e.get("max_hp", 55.0))
		actor.hp = actor.max_hp
		actor.damage = float(e.get("damage", 12.0))
		actor.preferred_range_m = float(e.get("preferred_range_m", 5.2))
		actor.position = cell_to_local(ed, ex, ey, 0.0)
		actor.setup_visuals(use_avatar)
		parent.add_child(actor)
		actors.append(actor)

	var interactables: Array = []
	for item_cfg: Dictionary in manifest.get("interactables", []):
		var item = AwayInteractableRef.new()
		item.interact_id = String(item_cfg.get("id", "item_%d" % interactables.size()))
		item.kind = String(item_cfg.get("kind", "terminal"))
		item.display_name = String(item_cfg.get("name", "Console"))
		item.prompt_text = String(item_cfg.get("prompt_text", "USE"))
		var id := int(item_cfg.get("deck", 0))
		var ix := int(item_cfg.get("x", 0))
		var iy := int(item_cfg.get("y", 0))
		item.grid_cell = Vector3i(ix, iy, id)
		item.interact_radius = float(item_cfg.get("radius", 2.4))
		item.locked = bool(item_cfg.get("locked", false))
		item.used = bool(item_cfg.get("used", false))
		item.target_deck = int(item_cfg.get("target_deck", 1))
		item.avatar_seed = int(item_cfg.get("seed", 404))
		item.position = cell_to_local(id, ix, iy, 0.0)
		item.rotation.y = float(item_cfg.get("yaw", 0.0))
		item.setup_visuals(use_avatar)
		parent.add_child(item)
		interactables.append(item)
		if item.kind == "barrier" and item.locked:
			set_cell_blocked(item.grid_cell, true)

	return {
		"player_spawn": p_pos,
		"player_yaw": p_yaw,
		"actors": actors,
		"interactables": interactables,
	}


static func _add_link(graph: Dictionary, a: Vector3i, b: Vector3i) -> void:
	if not graph.has(a):
		graph[a] = []
	if not graph.has(b):
		graph[b] = []
	var la: Array = graph[a]
	if not la.has(b):
		la.append(b)
	var lb: Array = graph[b]
	if not lb.has(a):
		lb.append(a)
