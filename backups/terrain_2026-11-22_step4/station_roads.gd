class_name StationRoads
extends RefCounted
## Roads between the towns, and the two expressways. Routes are searched for on the heightmap: they go round steep
## ground, and cross water where it is short. A deck never goes below the ground or close to water, and never climbs
## faster than its grade limit, so dips, rivers and steep ground turn into bridges and viaducts.
##
## Points are (metres spinward, metres along the axis). Metres spinward are measured at the floor radius.

const U := StationHeightmap.U_SEGS
const ROWS := StationHeightmap.Z_SEGS + 1

const STEP_M := 25.0
const LINK_GRADE := 0.07
const WAY_GRADE := 0.05
const LINK_HALF_W := 5.0
const WAY_HALF_W := 7.0
const OVER_GROUND_M := 0.6
const OVER_WATER_M := 6.0
const CROSSING_M := 8.0      # one road over another
const EASY_GRADE := 0.06     # a route on ground this steep costs twice as much
const SEA_COST := 6.0
const RIVER_COST := 2.5
const END_COST := 4.0        # near the ends of the drum
const RING_Z := 1800.0
const RING_H := 155.0
const AXIAL_DU := 0.19
const AXIAL_H := 172.0
const AXIAL_Z0 := -10500.0   # the axial expressway ends on the first dry land inside these
const AXIAL_Z1 := 9000.0
const WAY_CLIMB_M := 90.0   # an expressway climbs this far over its usual height, then goes through a tunnel
const STRAIGHTEN_M := 75.0  # roads need not follow the search grid closer than this
const AXIAL_RAMP_M := 2600.0  # the axial expressway comes down to the ground over this length at each end

var radius_m := 0.0
var links: Array[Dictionary] = []   # pts, right, deck, ground, half_w, names
var ring: Dictionary = {}
var axial: Dictionary = {}
var connected: Array[String] = []   # pairs of places joined, for tests and logs

var _hm: StationHeightmap
var _towns: Array[Dictionary] = []  # u, z, half_s, half_z in metres
var _axial_s := 0.0
var _axial_z0 := 0.0
var _axial_z1 := 0.0
var _fixed := {}   # vertex -> exact point a road must end on


static func plan(hm: StationHeightmap, districts: Array[Dictionary], prom_u: float, scale_factor: float) -> StationRoads:
	var roads := StationRoads.new()
	roads._hm = hm
	roads.radius_m = hm.radius_m
	roads._axial_s = (prom_u + AXIAL_DU) * hm.radius_m
	roads._axial_z0 = roads._dry_end(AXIAL_Z0, 1.0)
	roads._axial_z1 = roads._dry_end(AXIAL_Z1, -1.0)
	for d in districts:
		roads._towns.append({
			"name": d["name"],
			"s": float(d["u"]) * hm.radius_m,
			"z": float(d["z"]) * scale_factor,
			"half_s": float(d["u_half"]) * hm.radius_m,
			"half_z": float(d["z_half"]) * scale_factor,
		})
	roads._plan_links()
	roads._plan_ring()
	roads._plan_axial()
	return roads


func axial_start() -> Vector2:
	return (axial["pts"] as PackedVector2Array)[0]


func axial_end() -> Vector2:
	return (axial["pts"] as PackedVector2Array)[-1]


## Deck height of the axial expressway, for the traffic on it.
func axial_height(z: float) -> float:
	var pts: PackedVector2Array = axial["pts"]
	var deck: PackedFloat32Array = axial["deck"]
	var f := clampf(inverse_lerp(pts[0].y, pts[pts.size() - 1].y, z), 0.0, 1.0) * float(pts.size() - 1)
	var k := mini(floori(f), pts.size() - 2)
	return lerpf(deck[k], deck[k + 1], f - float(k))


func _dry_end(z: float, step: float) -> float:
	for k in 80:
		var u := _axial_s / radius_m
		var here := z + step * 60.0 * float(k)
		var dry := true
		for off: float in [-120.0, 0.0, 120.0]:
			dry = dry and _hm.water_at(u + off / radius_m, here) < 0.0 and _hm.water_at(u, here + off) < 0.0
		if dry:
			return here
	return z


# --- Routes -----------------------------------------------------------------------------------------------------

func _plan_links() -> void:
	var sources := PackedInt32Array()
	var names: Array[String] = []
	for t in _towns:
		sources.append(_vertex(float(t["s"]), float(t["z"])))
		names.append(String(t["name"]))
	for end_z: float in [_axial_z0, _axial_z1]:
		sources.append(_vertex(_axial_s, end_z))
		_fixed[sources[-1]] = Vector2(_axial_s, end_z)
		names.append("expressway %s end" % ("aft" if end_z < 0.0 else "fore"))

	var n := U * ROWS
	var cost := PackedFloat32Array()
	cost.resize(n)
	cost.fill(INF)
	var owner := PackedInt32Array()
	owner.resize(n)
	owner.fill(-1)
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var buckets: Array[PackedInt32Array] = [PackedInt32Array()]
	for k in sources.size():
		cost[sources[k]] = 0.0
		owner[sources[k]] = k
		buckets[0].append(sources[k])
	const BUCKET := 20.0
	var level := 0
	while level < buckets.size():
		var read := 0
		while read < buckets[level].size():
			var idx := buckets[level][read]
			read += 1
			if floori(cost[idx] / BUCKET) < level:
				continue
			for nb in StationLandMaps.neighbours(idx):
				var c := cost[idx] + _move_cost(idx, nb)
				if c < cost[nb]:
					cost[nb] = c
					owner[nb] = owner[idx]
					prev[nb] = idx
					var b := floori(c / BUCKET)
					while buckets.size() <= b:
						buckets.append(PackedInt32Array())
					buckets[b].append(nb)
		level += 1

	# Where the country of one place meets another's, that is a possible road. Keep the cheapest for each pair.
	var meets := {}
	for idx in n:
		for nb in StationLandMaps.neighbours(idx):
			if owner[nb] <= owner[idx]:
				continue
			var key := owner[idx] * 64 + owner[nb]
			var c := cost[idx] + cost[nb] + _move_cost(idx, nb)
			if not meets.has(key) or c < float(meets[key]["cost"]):
				meets[key] = {"a": idx, "b": nb, "cost": c, "from": owner[idx], "to": owner[nb]}
	var routes: Array = meets.values()
	routes.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["cost"]) < float(y["cost"]))
	var group := range(sources.size())
	var edges := {}
	var spare: Array = []
	for route: Dictionary in routes:
		if group[route["from"]] == group[route["to"]]:
			spare.append(route)
			continue
		var old: int = group[route["to"]]
		for k in group.size():
			if group[k] == old:
				group[k] = group[route["from"]]
		_keep_route(route, prev, names, edges)
	for k in mini(2, spare.size()):  # two more, so there is a way round
		_keep_route(spare[k], prev, names, edges)
	_make_chains(edges)
	for pass_i in 3:
		_match_ends()


func _vertex(s: float, z: float) -> int:
	var i := posmod(roundi(s / radius_m / TAU * float(U)), U)
	return clampi(roundi(inverse_lerp(_hm.z0_m, _hm.z1_m, z) * float(ROWS - 1)), 0, ROWS - 1) * U + i


func _move_cost(a: int, b: int) -> float:
	var cell_s := TAU / float(U) * radius_m
	var cell_z := _hm.z_at(1) - _hm.z_at(0)
	var d := Vector2(0.0 if a % U == b % U else cell_s, 0.0 if a / U == b / U else cell_z).length()
	var ha := _surface(a)
	var hb := _surface(b)
	var g := absf(hb - ha) / d / EASY_GRADE
	var c := d * (1.0 + g * g)
	if _hm.heights[b] < StationHeightmap.SEA_M:
		c *= SEA_COST
	elif _hm.is_water[b] == 1:
		c *= RIVER_COST
	var row := b / U
	if row < 6 or row > ROWS - 7:
		c *= END_COST
	return c


func _surface(idx: int) -> float:
	return maxf(_hm.heights[idx], maxf(StationHeightmap.SEA_M, _hm.water[idx] if _hm.is_water[idx] == 1 else 0.0))


func _keep_route(route: Dictionary, prev: PackedInt32Array, names: Array[String], edges: Dictionary) -> void:
	connected.append("%s - %s" % [names[route["from"]], names[route["to"]]])
	_add_edge(edges, route["a"], route["b"])
	for start: int in [route["a"], route["b"]]:
		var idx := start
		while prev[idx] >= 0:
			_add_edge(edges, idx, prev[idx])
			idx = prev[idx]


func _add_edge(edges: Dictionary, a: int, b: int) -> void:
	for pair: Array in [[a, b], [b, a]]:
		if not edges.has(pair[0]):
			edges[pair[0]] = {}
		edges[pair[0]][pair[1]] = true


func _vertex_point(idx: int) -> Vector2:
	return Vector2(_hm.u_at(idx % U) * radius_m, _hm.z_at(idx / U))


## Which town a point is in or on the edge of, or -1.
func _town_at(p: Vector2) -> int:
	for k in _towns.size():
		var t := _towns[k]
		if absf(_ds(p.x, float(t["s"]))) <= float(t["half_s"]) + 1.0 and absf(p.y - float(t["z"])) <= float(t["half_z"]) + 1.0:
			return k
	return -1


func _ds(a: float, b: float) -> float:
	return wrapf((a - b) / radius_m, -PI, PI) * radius_m


## Where a step out of a town crosses its edge street.
func _edge_point(inside: Vector2, outside: Vector2, t: Dictionary) -> Vector2:
	var a := Vector2(_ds(inside.x, float(t["s"])), inside.y - float(t["z"]))
	var step := Vector2(_ds(outside.x, inside.x), outside.y - inside.y)
	var f := 1.0
	var far := a + step
	if absf(far.x) > float(t["half_s"]) and absf(step.x) > 0.01:
		f = minf(f, (signf(far.x) * float(t["half_s"]) - a.x) / step.x)
	if absf(far.y) > float(t["half_z"]) and absf(step.y) > 0.01:
		f = minf(f, (signf(far.y) * float(t["half_z"]) - a.y) / step.y)
	return inside + step * clampf(f, 0.0, 1.0)


## Break the network into runs between junctions, so no stretch is drawn twice.
func _make_chains(edges: Dictionary) -> void:
	var outside := {}   # the same network with everything inside a town dropped
	var gates := {}     # vertex -> town it leaves
	for a: int in edges:
		if _town_at(_vertex_point(a)) >= 0:
			continue
		for b: int in edges[a]:
			var town := _town_at(_vertex_point(b))
			if town < 0:
				_add_edge(outside, a, b)
			else:
				# A town vertex becomes its own end for each road that meets it
				var gate := -1 - gates.size()
				gates[gate] = _edge_point(_vertex_point(b), _vertex_point(a), _towns[town])
				_add_edge(outside, a, gate)
	var done := {}
	for start: int in outside:
		if not _is_node(outside, start):
			continue
		for first: int in outside[start]:
			if done.has(Vector2i(start, first)):
				continue
			var run: Array[int] = [start, first]
			done[Vector2i(start, first)] = true
			while not _is_node(outside, run[-1]):
				for next: int in outside[run[-1]]:
					if next != run[-2]:
						run.append(next)
						break
			done[Vector2i(run[-1], run[-2])] = true
			_add_link(run, gates)


func _is_node(edges: Dictionary, idx: int) -> bool:
	return (edges[idx] as Dictionary).size() != 2 or _fixed.has(idx)


func _add_link(run: Array[int], gates: Dictionary) -> void:
	var pts := PackedVector2Array()
	for idx in run:
		var p: Vector2 = gates[idx] if idx < 0 else (_fixed[idx] if _fixed.has(idx) else _vertex_point(idx))
		if not pts.is_empty():
			p.x = pts[-1].x + _ds(p.x, pts[-1].x)
		pts.append(p)
	pts = _straighten(pts, STRAIGHTEN_M)
	for pass_i in 3:
		pts = _cut_corners(pts)
	var road := _make_road(_even_steps(pts, STEP_M), LINK_HALF_W)
	road["ends"] = [run[0], run[-1]]
	_set_deck(road, LINK_GRADE, false)
	links.append(road)


## Drop every point that is closer than this to the line without it.
static func _straighten(pts: PackedVector2Array, within: float) -> PackedVector2Array:
	var far := 0.0
	var at_k := -1
	for k in range(1, pts.size() - 1):
		var off := pts[k].distance_to(Geometry2D.get_closest_point_to_segment(pts[k], pts[0], pts[-1]))
		if off > far:
			far = off
			at_k = k
	if far <= within:
		return PackedVector2Array([pts[0], pts[-1]])
	var out := _straighten(pts.slice(0, at_k + 1), within)
	out.remove_at(out.size() - 1)
	out.append_array(_straighten(pts.slice(at_k), within))
	return out


static func _cut_corners(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	for k in pts.size() - 1:
		if k > 0:
			out.append(pts[k].lerp(pts[k + 1], 0.25))
		if k < pts.size() - 2:
			out.append(pts[k].lerp(pts[k + 1], 0.75))
	out.append(pts[-1])
	return out


static func _even_steps(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var length := 0.0
	for k in pts.size() - 1:
		length += pts[k].distance_to(pts[k + 1])
	var count := maxi(1, roundi(length / step))
	var out := PackedVector2Array([pts[0]])
	var k := 0
	var along := 0.0
	for c in range(1, count):
		var want := length * float(c) / float(count)
		while k < pts.size() - 2 and along + pts[k].distance_to(pts[k + 1]) < want:
			along += pts[k].distance_to(pts[k + 1])
			k += 1
		out.append(pts[k].lerp(pts[k + 1], (want - along) / maxf(0.001, pts[k].distance_to(pts[k + 1]))))
	out.append(pts[-1])
	return out


func _plan_ring() -> void:
	var pts := PackedVector2Array()
	var count := roundi(TAU * radius_m / 40.0)
	for k in count + 1:
		pts.append(Vector2(TAU * radius_m * float(k) / float(count), RING_Z))
	ring = _make_road(pts, WAY_HALF_W)
	var need: PackedFloat32Array = ring["need"]
	for k in need.size():
		need[k] = clampf(need[k] + 6.0, RING_H, RING_H + WAY_CLIMB_M)
	ring["need"] = need
	_go_over(ring, links)
	_set_deck(ring, WAY_GRADE, true)


func _plan_axial() -> void:
	var pts := PackedVector2Array()
	var count := roundi((_axial_z1 - _axial_z0) / 40.0)
	for k in count + 1:
		pts.append(Vector2(_axial_s, lerpf(_axial_z0, _axial_z1, float(k) / float(count))))
	axial = _make_road(pts, WAY_HALF_W)
	var need: PackedFloat32Array = axial["need"]
	for k in need.size():
		var end := minf(pts[k].y - _axial_z0, _axial_z1 - pts[k].y) / AXIAL_RAMP_M
		if end >= 1.0:
			need[k] = clampf(need[k] + 6.0, AXIAL_H, AXIAL_H + WAY_CLIMB_M)
		else:
			need[k] = maxf(need[k], lerpf(need[k], AXIAL_H, smoothstep(0.0, 1.0, end)))
	axial["need"] = need
	var under: Array[Dictionary] = links.duplicate()
	under.append(ring)
	_go_over(axial, under)
	need = axial["need"]
	for road in links:
		for e: Array in [[road["ends"][0], road["deck"][0]], [road["ends"][1], road["deck"][-1]]]:
			if _fixed.has(e[0]):
				var at_end := 0 if (_fixed[e[0]] as Vector2).y == _axial_z0 else need.size() - 1
				need[at_end] = maxf(need[at_end], e[1])
	axial["need"] = need
	_set_deck(axial, WAY_GRADE, false)
	# The roads that join it come up to its ends
	var deck: PackedFloat32Array = axial["deck"]
	for road in links:
		var need2: PackedFloat32Array = road["need"]
		for e: Array in [[0, road["ends"][0]], [need2.size() - 1, road["ends"][1]]]:
			if _fixed.has(e[1]):
				need2[e[0]] = maxf(need2[e[0]], deck[0] if (_fixed[e[1]] as Vector2).y == _axial_z0 else deck[-1])
		road["need"] = need2
	for pass_i in 3:
		_match_ends()


## Centreline, sideways direction, ground under it and the lowest the deck may be.
func _make_road(pts: PackedVector2Array, half_w: float) -> Dictionary:
	var right := PackedVector2Array()
	var ground := PackedFloat32Array()
	var need := PackedFloat32Array()
	for k in pts.size():
		var t := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
		right.append(Vector2(-t.y, t.x))
		var low := INF
		var must := -INF
		for side: float in [-1.0, 0.0, 1.0]:
			var p := pts[k] + right[k] * (half_w + 1.0) * side
			var h := _hm.height_at(p.x / radius_m, p.y)
			var w := _hm.water_at(p.x / radius_m, p.y)
			low = minf(low, h)
			must = maxf(must, maxf(h + OVER_GROUND_M, w + OVER_WATER_M if w > 0.0 else -INF))
		ground.append(low)
		need.append(must)
	return {"pts": pts, "right": right, "ground": ground, "need": need, "deck": PackedFloat32Array(), "half_w": half_w}


## Raise what this road needs where it passes over others.
func _go_over(road: Dictionary, others: Array[Dictionary]) -> void:
	var pts: PackedVector2Array = road["pts"]
	var need: PackedFloat32Array = road["need"]
	for other in others:
		var pts2: PackedVector2Array = other["pts"]
		var deck2: PackedFloat32Array = other["deck"]
		var reach := float(road["half_w"]) + float(other["half_w"]) + 22.0
		for j in pts2.size():
			if road == axial and _joins_axial(other, j):
				continue
			for k in _points_near(pts, pts2[j], reach):
				need[k] = maxf(need[k], deck2[j] + CROSSING_M)
	road["need"] = need


## True near the end of a road that runs onto the axial expressway, where the two meet instead of crossing.
func _joins_axial(road: Dictionary, j: int) -> bool:
	if not road.has("ends"):
		return false
	var pts: PackedVector2Array = road["pts"]
	return (_fixed.has(road["ends"][0]) and float(j) * STEP_M < 400.0) or (_fixed.has(road["ends"][1]) and float(pts.size() - 1 - j) * STEP_M < 400.0)


## The expressways run straight along one axis, so the near points are a short range.
func _points_near(pts: PackedVector2Array, p: Vector2, reach: float) -> Array:
	var along_s := absf(pts[-1].x - pts[0].x) > absf(pts[-1].y - pts[0].y)
	var off := absf(p.y - pts[0].y) if along_s else absf(_ds(p.x, pts[0].x))
	if off > reach:
		return []
	var f := fposmod(p.x - pts[0].x, TAU * radius_m) / (pts[-1].x - pts[0].x) if along_s else inverse_lerp(pts[0].y, pts[-1].y, p.y)
	var mid := roundi(f * float(pts.size() - 1))
	var span := ceili(reach / 40.0)
	return range(maxi(0, mid - span), mini(pts.size() - 1, mid + span) + 1)


## Lowest deck that meets every need without climbing faster than the grade limit.
func _set_deck(road: Dictionary, grade: float, closed: bool) -> void:
	var pts: PackedVector2Array = road["pts"]
	var deck: PackedFloat32Array = (road["need"] as PackedFloat32Array).duplicate()
	var last := deck.size() - 1
	for pass_i in (2 if closed else 1):
		for k in range(1, deck.size()):
			deck[k] = maxf(deck[k], deck[k - 1] - grade * pts[k].distance_to(pts[k - 1]))
		if closed:
			deck[0] = maxf(deck[0], deck[last])
			deck[last] = deck[0]
		for k in range(last - 1, -1, -1):
			deck[k] = maxf(deck[k], deck[k + 1] - grade * pts[k].distance_to(pts[k + 1]))
		if closed:
			deck[last] = maxf(deck[0], deck[last])
			deck[0] = deck[last]
	road["deck"] = deck


## Roads that share a junction must arrive at one height.
func _match_ends() -> void:
	var top := {}
	for road in links:
		var deck: PackedFloat32Array = road["deck"]
		for e: Array in [[road["ends"][0], deck[0]], [road["ends"][1], deck[-1]]]:
			top[e[0]] = maxf(float(top.get(e[0], -INF)), e[1])
	for road in links:
		var need: PackedFloat32Array = road["need"]
		need[0] = maxf(need[0], top[road["ends"][0]])
		need[need.size() - 1] = maxf(need[-1], top[road["ends"][1]])
		road["need"] = need
		_set_deck(road, LINK_GRADE, false)


# --- Drawing ----------------------------------------------------------------------------------------------------

func draw(st_road: SurfaceTool, st_line: SurfaceTool, cols: Dictionary) -> void:
	for road in links:
		_draw_road(st_road, st_line, road, cols, cols["link_edge"], cols["link_mid"])
	for road: Dictionary in [ring, axial]:
		_draw_road(st_road, st_line, road, cols, cols["way_edge"], cols["way_mid"])


func _draw_road(st_road: SurfaceTool, st_line: SurfaceTool, road: Dictionary, cols: Dictionary, edge_col: Color, mid_col: Color) -> void:
	var pts: PackedVector2Array = road["pts"]
	var right: PackedVector2Array = road["right"]
	var deck: PackedFloat32Array = road["deck"]
	var ground: PackedFloat32Array = road["ground"]
	var w := float(road["half_w"])
	var since_pier := 0.0
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var ra := right[k]
		var rb := right[k + 1]
		var ha := deck[k]
		var hb := deck[k + 1]
		var gap := maxf(ha - ground[k], hb - ground[k + 1])
		if _in_tunnel(road, k) or _in_tunnel(road, k + 1):
			# A hood over the road until the hill covers it, with a mouth where it starts
			if minf(ground[k] - ha, ground[k + 1] - hb) < 10.0:
				strip(st_road, radius_m, a, b, ra, rb, -w - 2.6, w + 2.6, ha + 9.0, hb + 9.0, ha + 9.0, hb + 9.0, cols["deck"])
				for side: float in [-1.0, 1.0]:
					_wall(st_road, a, b, ra, rb, side * (w + 2.6), ha - 4.0, ha + 9.0, hb - 4.0, hb + 9.0, cols["deck"])
			if not _in_tunnel(road, k):
				_portal(st_road, a, ra, w, ha, cols)
			elif not _in_tunnel(road, k + 1):
				_portal(st_road, b, rb, w, hb, cols)
			continue
		strip(st_road, radius_m, a, b, ra, rb, -w, w, ha, hb, ha, hb, cols["asphalt"])
		strip(st_line, radius_m, a, b, ra, rb, -0.1, 0.1, ha + 0.08, hb + 0.08, ha + 0.08, hb + 0.08, mid_col)
		var raised := gap > 2.2
		for side: float in [-1.0, 1.0]:
			var o0 := minf(side * (w - 0.45), side * (w - 0.15))
			strip(st_line, radius_m, a, b, ra, rb, o0, o0 + 0.3, ha + 0.08, hb + 0.08, ha + 0.08, hb + 0.08, edge_col)
			var out := side * (w + 0.6)
			var lip := 1.1 if raised else 0.14
			strip(st_road, radius_m, a, b, ra, rb, minf(side * w, out), maxf(side * w, out), ha + lip, hb + lip, ha + lip, hb + lip, cols["deck"])
			var drop := 1.7 if raised else gap + 1.0
			_wall(st_road, a, b, ra, rb, out, ha - drop, ha + lip, hb - drop, hb + lip, cols["deck"])
			if raised:
				_wall(st_road, a, b, ra, rb, side * w, ha, ha + lip, hb, hb + lip, cols["deck"])
		if raised:
			strip(st_road, radius_m, a, b, ra, rb, -w - 0.6, w + 0.6, ha - 1.7, hb - 1.7, ha - 1.7, hb - 1.7, cols["deck"])
		since_pier += a.distance_to(b)
		if since_pier > 85.0 and gap > 5.0:
			since_pier = 0.0
			_pier(st_road, a, ra, ground[k] - 4.0, ha - 1.6, cols["pier"])


## Only the expressways ever go under the ground.
func _in_tunnel(road: Dictionary, k: int) -> bool:
	return road["deck"][k] + 0.3 < road["ground"][k]


## A dark mouth in a pale frame, where a road goes into a hill.
func _portal(st: SurfaceTool, p: Vector2, r: Vector2, w: float, h: float, cols: Dictionary) -> void:
	var o := w + 0.6
	_quad(st, at(radius_m, p - r * o, h), at(radius_m, p + r * o, h), at(radius_m, p + r * o, h + 6.5), at(radius_m, p - r * o, h + 6.5), Color(0.01, 0.01, 0.015))
	for f: Array in [[-o - 2.0, -o, -4.0, 9.0], [o, o + 2.0, -4.0, 9.0], [-o, o, 6.5, 9.0]]:
		_quad(st, at(radius_m, p + r * f[0], h + f[2]), at(radius_m, p + r * f[1], h + f[2]), at(radius_m, p + r * f[1], h + f[3]), at(radius_m, p + r * f[0], h + f[3]), cols["deck"])


func _pier(st: SurfaceTool, p: Vector2, r: Vector2, h0: float, h1: float, col: Color) -> void:
	var f := Vector2(r.y, -r.x)
	var corners := [p + r * 2.6 + f * 1.3, p - r * 2.6 + f * 1.3, p - r * 2.6 - f * 1.3, p + r * 2.6 - f * 1.3]
	for k in 4:
		_quad(st, at(radius_m, corners[k], h0), at(radius_m, corners[(k + 1) % 4], h0), at(radius_m, corners[(k + 1) % 4], h1), at(radius_m, corners[k], h1), col)


func _wall(st: SurfaceTool, a: Vector2, b: Vector2, ra: Vector2, rb: Vector2, o: float, a0: float, a1: float, b0: float, b1: float, col: Color) -> void:
	wall(st, radius_m, a, b, ra, rb, o, a0, a1, b0, b1, col)


static func at(r_m: float, p: Vector2, h: float) -> Vector3:
	var u := p.x / r_m
	return Vector3((r_m - h) * cos(u), (r_m - h) * sin(u), p.y)


## A strip of surface from a to b, between two distances to the right of the centreline. Heights are left, then right.
static func strip(st: SurfaceTool, r_m: float, a: Vector2, b: Vector2, ra: Vector2, rb: Vector2, o0: float, o1: float, ha0: float, hb0: float, ha1: float, hb1: float, col: Color) -> void:
	_quad(st, at(r_m, a + ra * o1, ha1), at(r_m, a + ra * o0, ha0), at(r_m, b + rb * o0, hb0), at(r_m, b + rb * o1, hb1), col)


## An upright face from a to b at one distance to the right of the centreline, from heights a0 to a1 and b0 to b1.
static func wall(st: SurfaceTool, r_m: float, a: Vector2, b: Vector2, ra: Vector2, rb: Vector2, o: float, a0: float, a1: float, b0: float, b1: float, col: Color) -> void:
	if o < 0.0:
		_quad(st, at(r_m, a + ra * o, a0), at(r_m, b + rb * o, b0), at(r_m, b + rb * o, b1), at(r_m, a + ra * o, a1), col)
	else:
		_quad(st, at(r_m, b + rb * o, b0), at(r_m, a + ra * o, a0), at(r_m, a + ra * o, a1), at(r_m, b + rb * o, b1), col)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a).normalized()
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(n)
		st.set_color(col)
		st.add_vertex(v)
