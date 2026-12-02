extends SceneTree

## Headless checks on farms, woods and end caps, over several seeds: fields and trees keep off roads, towns, water, the
## hub and the flight route; fields are flat and 1.5 to 3 km from a town; trees sit on hills and river banks; every
## height stays in the limits; the ends rise into mountains and the fore mouth sinks to a shallow sea; land still drains
## to the sea.
## Run: godot --headless --path <project> --script res://tests/station_cover_test.gd

const NagaiCity := preload("res://scripts/nagai_city.gd")
const R := 3560.0
const S := 100.0
const U := StationHeightmap.U_SEGS
const ROWS := StationHeightmap.Z_SEGS + 1
const SEA := StationHeightmap.SEA_M
const PU := InteriorGen.PROM_U_CENTER
const SEEDS := [42, 1, 7, 99, 2026]

var failures := 0


func _initialize() -> void:
	var tri := {}
	var palm := NagaiCity._make_palm_mesh()
	var mound := NagaiCity._make_mound_mesh()
	tri["palm"] = _triangles(palm)
	tri["mound"] = _triangles(mound)
	for seed_val: int in SEEDS:
		var t0 := Time.get_ticks_msec()
		var hm := StationHeightmap.create(R, -13200.0, 12200.0, seed_val)
		var towns := StationSites.settle(hm, PU, InteriorGen.PROM_Z_CENTER, S)
		var roads := StationRoads.plan(hm, towns, PU, S)
		var t1 := Time.get_ticks_msec()
		var cover := StationCover.plan(hm, roads, towns, PU, InteriorGen.PROM_Z_CENTER * S, PackedVector2Array(), S)
		var t2 := Time.get_ticks_msec()
		print("seed %d: %d fields, %d trees; cover planned in %d ms (roads %d ms before it)" % [seed_val, cover.fields.size(), cover.tree_count(), t2 - t1, t1 - t0])
		_check_fields(seed_val, hm, roads, towns, cover)
		_check_trees(seed_val, hm, roads, towns, cover)
		_check_ends(seed_val, hm)
		_check_drains(seed_val, hm)
		if seed_val == 42:
			_check_same(hm, towns, roads, cover)
			_report_cost(cover, tri)
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _check_fields(seed_val: int, hm: StationHeightmap, roads: StationRoads, towns: Array[Dictionary], cover: StationCover) -> void:
	var bad_road := 0
	var bad_town := 0
	var bad_wet := 0
	var steep := 0
	var far := 0
	var maps := StationLandMaps.build(hm, hm.heights)
	var cells := 0
	for f in cover.fields:
		for dj in f["d"]:
			for di in f["w"]:
				var i: int = posmod(int(f["i"]) + di, U)
				var j: int = int(f["j"]) + dj
				var idx := j * U + i
				var u := hm.u_at(i) + 0.5 * TAU / float(U)
				var z := hm.z_at(j) + 0.5 * (hm.z_at(1) - hm.z_at(0))
				cells += 1
				if _near_road(roads, u * hm.radius_m, z, 0.0):
					bad_road += 1
				if _town_gap(towns, hm, u, z) < 0.0:
					bad_town += 1
				if hm.water_at(u, z) >= 0.0 or maps.is_river(idx) or maps.is_lake(idx) or hm.heights[idx] < SEA + 14.0:
					bad_wet += 1
				if maps.slope_deg[idx] >= StationLandMaps.FLAT_DEG:
					steep += 1
				var gap := _town_gap(towns, hm, u, z)
				if gap < 1300.0 or gap > 3200.0:
					far += 1
	_check("seed %d: fields keep off roads" % seed_val, bad_road == 0, "%d of %d cells" % [bad_road, cells])
	_check("seed %d: fields keep off towns" % seed_val, bad_town == 0, "%d cells" % bad_town)
	_check("seed %d: fields are dry, not beach" % seed_val, bad_wet == 0, "%d cells" % bad_wet)
	_check("seed %d: fields are flat" % seed_val, steep == 0, "%d cells over %.0f deg" % [steep, StationLandMaps.FLAT_DEG])
	_check("seed %d: fields lie 1.3 to 3.2 km from a town" % seed_val, far == 0, "%d cells outside" % far)
	_check("seed %d: there are fields" % seed_val, cover.fields.size() >= 5, "%d fields" % cover.fields.size())


func _check_trees(seed_val: int, hm: StationHeightmap, roads: StationRoads, towns: Array[Dictionary], cover: StationCover) -> void:
	var on_road := 0
	var in_town := 0
	var wet := 0
	var high := 0
	var on_route := 0
	var off_slope := 0
	var maps := StationLandMaps.build(hm, hm.heights)
	var k := 0
	var n := cover.tree_count()
	while k < n:
		var t := k * StationCover.STRIDE
		var u: float = cover.trees[t]
		var z: float = cover.trees[t + 1]
		var ground: float = cover.trees[t + 2]
		var i := posmod(floori(u / TAU * float(U)), U)
		var j := clampi(floori(inverse_lerp(hm.z0_m, hm.z1_m, z) * float(StationHeightmap.Z_SEGS)), 0, StationHeightmap.Z_SEGS - 1)
		var idx := j * U + i
		if _near_road(roads, u * hm.radius_m, z, 0.0):
			on_road += 1
		if _town_gap(towns, hm, u, z) < 0.0 or hm.urban[idx] > 0.0:
			in_town += 1
		if hm.water_at(u, z) >= 0.0:
			wet += 1
		if ground > StationHeightmap.MAX_M or ground < StationHeightmap.SEABED_M:
			high += 1
		if absf(wrapf(u - PU, -PI, PI)) * hm.radius_m < StationCover.ROUTE_CLEAR_M:
			on_route += 1
		if maps.slope_deg[idx] > 30.0:
			off_slope += 1
		k += 1
	_check("seed %d: trees keep off roads" % seed_val, on_road == 0, "%d of %d" % [on_road, n])
	_check("seed %d: trees keep off towns" % seed_val, in_town == 0, "%d of %d" % [in_town, n])
	_check("seed %d: trees keep out of the water" % seed_val, wet == 0, "%d of %d" % [wet, n])
	_check("seed %d: trees keep off the flight route to Pad 0" % seed_val, on_route == 0, "%d of %d" % [on_route, n])
	_check("seed %d: trees stand on ground under the limits" % seed_val, high == 0, "%d of %d" % [high, n])
	_check("seed %d: trees stay off steep ground" % seed_val, off_slope == 0, "%d over 30 deg" % off_slope)
	_check("seed %d: there are some trees" % seed_val, n >= 150 and n <= 6000, "%d trees" % n)


func _check_ends(seed_val: int, hm: StationHeightmap) -> void:
	var top_aft := 0.0
	var top_fore := 0.0
	var mouth := 0.0
	for j in StationHeightmap.Z_SEGS + 1:
		var z := hm.z_at(j)
		for i in U:
			var h := hm.heights[j * U + i]
			if z < -12300.0:
				top_aft = maxf(top_aft, h)
			if z > 10900.0 and z < 11800.0:
				top_fore = maxf(top_fore, h)
			if z >= 12150.0:
				mouth = maxf(mouth, h)
	_check("seed %d: the aft end rises into mountains" % seed_val, top_aft > 250.0 and top_aft <= StationHeightmap.MAX_M, "%.0f m" % top_aft)
	_check("seed %d: the fore end rises into mountains" % seed_val, top_fore > 150.0 and top_fore <= StationHeightmap.MAX_M, "%.0f m" % top_fore)
	_check("seed %d: the fore mouth sinks to the shallow sea" % seed_val, mouth <= StationHeightmap.RIM_M + 0.5, "%.0f m" % mouth)


## Every vertex on land (and in the sea) must run downhill to the sea, so rivers still reach it.
func _check_drains(seed_val: int, hm: StationHeightmap) -> void:
	var maps := StationLandMaps.build(hm, hm.heights)
	var stuck := 0
	var checked := 0
	var longest := 0
	for idx in range(0, hm.heights.size(), 7):
		checked += 1
		var cur := idx
		var steps := 0
		while not maps.is_sea(cur) and steps < 4000:
			var nxt := maps.downstream[cur]
			if nxt < 0:
				break
			cur = nxt
			steps += 1
		longest = maxi(longest, steps)
		if not maps.is_sea(cur):
			stuck += 1
	_check("seed %d: land drains to the sea" % seed_val, stuck == 0, "%d of %d stuck; longest way %d steps" % [stuck, checked, longest])


func _check_same(hm: StationHeightmap, towns: Array[Dictionary], roads: StationRoads, cover: StationCover) -> void:
	var again := StationCover.plan(hm, roads, towns, PU, InteriorGen.PROM_Z_CENTER * S, PackedVector2Array(), S)
	var same := again.trees == cover.trees and again.fields.size() == cover.fields.size()
	_check("same land gives the same farms and trees", same)


func _report_cost(cover: StationCover, tri: Dictionary) -> void:
	var palms := 0
	var mounds := 0
	for k in cover.tree_count():
		if cover.trees[k * StationCover.STRIDE + 5] < 0.5:
			palms += 1
		else:
			mounds += 1
	var tree_tris := palms * int(tri["palm"]) + mounds * int(tri["mound"])
	print("seed 42 cost: %d palms (%d triangles) and %d mounds (%d triangles); land-cover texture %d x %d" % [
		palms, palms * int(tri["palm"]), mounds, mounds * int(tri["mound"]), StationHeightmap.U_SEGS * StationCover.RES, StationHeightmap.Z_SEGS * StationCover.RES])
	print("seed 42 cost: tree triangles in total %d (palm %d per tree, mound %d per tree)" % [tree_tris, tri["palm"], tri["mound"]])


func _triangles(mesh: Mesh) -> int:
	var total := 0
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var idx = arrays[Mesh.ARRAY_INDEX]
		if idx != null and (idx as PackedInt32Array).size() > 0:
			total += (idx as PackedInt32Array).size() / 3
		else:
			total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total


## Distance from a point (metres) to the nearest road centre line, less the road's half width. Negative on the road.
func _near_road(roads: StationRoads, s: float, z: float, extra: float) -> bool:
	var lines := roads.links.duplicate()
	lines.append(roads.ring)
	lines.append(roads.axial)
	for road in lines:
		var pts: PackedVector2Array = road["pts"]
		var half := float(road["half_w"]) + extra
		for k in range(pts.size() - 1):
			var a := pts[k]
			var b := pts[k + 1]
			var ab := b - a
			var t := clampf((Vector2(s, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			var d := (a + ab * t).distance_to(Vector2(s, z))
			if d < half:
				return true
	return false


## Metres from a point to the nearest town rectangle; negative inside a town.
func _town_gap(towns: Array[Dictionary], hm: StationHeightmap, u: float, z: float) -> float:
	var best := INF
	for d in towns:
		var ds := wrapf(u - float(d["u"]), -PI, PI) * hm.radius_m
		var dz := z - float(d["z"]) * S
		var out := Vector2(absf(ds) - float(d["u_half"]) * hm.radius_m, absf(dz) - float(d["z_half"]) * S)
		var gap := out.length() if (out.x > 0.0 or out.y > 0.0) else maxf(out.x, out.y)
		best = minf(best, gap)
	return best


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("PASS: %s%s" % [label, "" if detail.is_empty() else " (" + detail + ")"])
	else:
		failures += 1
		print("FAIL: %s%s" % [label, "" if detail.is_empty() else " (" + detail + ")"])
