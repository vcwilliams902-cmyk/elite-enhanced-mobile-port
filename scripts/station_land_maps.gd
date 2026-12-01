class_name StationLandMaps
extends RefCounted
## What the land is like, worked out from a StationHeightmap: how steep it is, how high it is, where water runs, and
## how far it is to water. Town siting, roads and farms read these. One value per heightmap vertex, and neighbours
## wrap around the ring, so nothing changes at the seam.
##
## Down is outward, and the sea is level at one radius. Water therefore runs to the lowest neighbour in any
## direction: a river around the ring is as natural as one along the axis.

enum Zone { WATER, FLAT, HILL, STEEP }

const FLAT_DEG := 6.0
const STEEP_DEG := 20.0
const RIVER_KM2 := 2.5      # land draining through a point before it counts as a river
const LAKE_DEPTH_M := 3.0   # shallower hollows are left dry
const LAKE_MIN_KM2 := 0.08  # and so are puddles
const FILL_STEP_M := 0.25
const DIST_STEP_M := 20.0
const U := StationHeightmap.U_SEGS
const ROWS := StationHeightmap.Z_SEGS + 1

var heights := PackedFloat32Array()
var slope_deg := PackedFloat32Array()
var filled := PackedFloat32Array()      # water surface: the ground, or the lake or sea over it
var downstream := PackedInt32Array()    # the vertex water runs to next, or -1 in the sea
var flow_km2 := PackedFloat32Array()    # land draining through this vertex, its own patch included
var body_km2 := PackedFloat32Array()    # size of the sea or lake this vertex is in, or 0 on dry land
var water_m := PackedFloat32Array()     # distance to the nearest sea, lake or river

var _radius_m := 0.0
var _cell_z := 0.0
var _order := PackedInt32Array()        # vertices from the sea inland


## Pass hm.natural for the land before towns, or hm.heights for the land as built.
static func build(hm: StationHeightmap, from_heights: PackedFloat32Array) -> StationLandMaps:
	var maps := StationLandMaps.new()
	maps.heights = from_heights
	maps._radius_m = hm.radius_m
	maps._cell_z = hm.z_at(1) - hm.z_at(0)
	maps._find_slope()
	maps._route_water()
	maps._measure_bodies()
	maps._add_up_flow()
	maps._find_water_distance()
	return maps


func elevation(idx: int) -> float:
	return heights[idx] - StationHeightmap.SEA_M


func is_sea(idx: int) -> bool:
	return heights[idx] <= StationHeightmap.SEA_M


func is_lake(idx: int) -> bool:
	return not is_sea(idx) and body_km2[idx] > 0.0


func is_river(idx: int) -> bool:
	return not is_sea(idx) and flow_km2[idx] >= RIVER_KM2


func zone(idx: int) -> Zone:
	if is_sea(idx) or is_lake(idx):
		return Zone.WATER
	if slope_deg[idx] < FLAT_DEG:
		return Zone.FLAT
	return Zone.HILL if slope_deg[idx] < STEEP_DEG else Zone.STEEP


## Area of land one vertex stands for. The rows at the two ends are half width.
func cell_km2(idx: int) -> float:
	var row := idx / U
	var width := 0.5 if row == 0 or row == ROWS - 1 else 1.0
	return _cell_s(idx) * _cell_z * width / 1.0e6


## Metres around the ring between two neighbours, at the height of the ground.
func _cell_s(idx: int) -> float:
	return TAU / float(U) * (_radius_m - heights[idx])


static func _around(idx: int, di: int) -> int:
	var i := idx % U
	return idx - i + posmod(i + di, U)


## The eight neighbours. Vertices on an end row have five.
static func neighbours(idx: int) -> PackedInt32Array:
	var left := _around(idx, -1)
	var right := _around(idx, 1)
	var out := PackedInt32Array([left, right])
	if idx >= U:
		out.append_array([idx - U, left - U, right - U])
	if idx < U * (ROWS - 1):
		out.append_array([idx + U, left + U, right + U])
	return out


func _distance(a: int, b: int) -> float:
	var ds := 0.0 if a % U == b % U else _cell_s(a)
	var dz := 0.0 if a / U == b / U else _cell_z
	return sqrt(ds * ds + dz * dz)


func _find_slope() -> void:
	slope_deg.resize(heights.size())
	for idx in heights.size():
		var rise_s := (heights[_around(idx, 1)] - heights[_around(idx, -1)]) / (2.0 * _cell_s(idx))
		var lo := maxi(idx - U, idx % U)
		var hi := mini(idx + U, U * (ROWS - 1) + idx % U)
		var rise_z := (heights[hi] - heights[lo]) / (_cell_z * float((hi - lo) / U))
		slope_deg[idx] = rad_to_deg(atan(sqrt(rise_s * rise_s + rise_z * rise_z)))


## Work inland from the sea, always from the lowest water surface reached so far. A hollow fills up to the lip it
## spills over, so every patch of land has a way down to the sea.
func _route_water() -> void:
	var n := heights.size()
	filled.resize(n)
	downstream.resize(n)
	downstream.fill(-1)
	_order.clear()
	var rank := PackedInt32Array()
	rank.resize(n)
	rank.fill(-1)
	var queued := PackedByteArray()
	queued.resize(n)
	var buckets: Array[PackedInt32Array] = []
	buckets.resize(ceili(StationHeightmap.MAX_M / FILL_STEP_M) + 2)

	for idx in n:
		if is_sea(idx):
			filled[idx] = StationHeightmap.SEA_M
			queued[idx] = 1
			rank[idx] = _order.size()
			_order.append(idx)
	var sea_count := _order.size()
	for k in sea_count:
		_reach(_order[k], queued, buckets)

	for level in buckets.size():
		var read := 0
		while read < buckets[level].size():
			var idx := buckets[level][read]
			read += 1
			rank[idx] = _order.size()
			_order.append(idx)
			# Steepest way down, among neighbours whose own way to the sea is already known
			var best := -INF
			for nb in neighbours(idx):
				if rank[nb] >= 0 and rank[nb] < rank[idx]:
					var fall := (filled[idx] - filled[nb]) / _distance(idx, nb)
					if fall > best:
						best = fall
						downstream[idx] = nb
			_reach(idx, queued, buckets)


func _reach(from: int, queued: PackedByteArray, buckets: Array[PackedInt32Array]) -> void:
	for nb in neighbours(from):
		if queued[nb] == 0:
			queued[nb] = 1
			filled[nb] = maxf(heights[nb], filled[from])
			buckets[floori(filled[nb] / FILL_STEP_M)].append(nb)


## Joined-up sea, and joined-up hollows deep enough to hold water. Small hollows are dropped.
func _measure_bodies() -> void:
	body_km2.resize(heights.size())
	body_km2.fill(0.0)
	var seen := PackedByteArray()
	seen.resize(heights.size())
	for start in heights.size():
		if seen[start] == 1 or not _holds_water(start):
			continue
		var sea := is_sea(start)
		var body := PackedInt32Array([start])
		seen[start] = 1
		var area := 0.0
		var read := 0
		while read < body.size():
			var idx := body[read]
			read += 1
			area += cell_km2(idx)
			for nb in neighbours(idx):
				if seen[nb] == 0 and is_sea(nb) == sea and _holds_water(nb):
					seen[nb] = 1
					body.append(nb)
		if sea or area >= LAKE_MIN_KM2:
			for idx in body:
				body_km2[idx] = area


func _holds_water(idx: int) -> bool:
	return is_sea(idx) or filled[idx] - heights[idx] >= LAKE_DEPTH_M


func _add_up_flow() -> void:
	flow_km2.resize(heights.size())
	flow_km2.fill(0.0)
	for k in range(_order.size() - 1, -1, -1):
		var idx := _order[k]
		if is_sea(idx):
			continue
		flow_km2[idx] += cell_km2(idx)
		flow_km2[downstream[idx]] += flow_km2[idx]


func _find_water_distance() -> void:
	water_m.resize(heights.size())
	water_m.fill(INF)
	var buckets: Array[PackedInt32Array] = [PackedInt32Array()]
	for idx in heights.size():
		if is_sea(idx) or is_lake(idx) or is_river(idx):
			water_m[idx] = 0.0
			buckets[0].append(idx)
	var level := 0
	while level < buckets.size():
		var read := 0
		while read < buckets[level].size():
			var idx := buckets[level][read]
			read += 1
			if floori(water_m[idx] / DIST_STEP_M) < level:
				continue  # a shorter way was found since
			for nb in neighbours(idx):
				var d := water_m[idx] + _distance(idx, nb)
				# water_m holds 32-bit floats: without the margin a d that rounds up when stored keeps "beating"
				# itself and the same vertex is queued again and again (this hung on some lands)
				if d < water_m[nb] - 0.01:
					water_m[nb] = d
					var b := floori(d / DIST_STEP_M)
					while buckets.size() <= b:
						buckets.append(PackedInt32Array())
					buckets[b].append(nb)
		level += 1
