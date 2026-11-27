extends SceneTree

## Headless checks on farms, woods, trees and the town edges, over five seeds. Fields keep off roads, towns, water, the
## hub and the rail, and every corner of every field is under 6 degrees. Farmland is at least 30 km2 a seed, woodland is
## painted, and trees stand in painted woods near towns and roads, never on the flight route from Pad 0 to the fore end.
## Also: the ends rise into mountains and the fore mouth sinks to a shallow sea; land still drains to the sea; lawn
## colour stays inside the towns; and the same land gives the same farms and trees.
## Run: godot --headless --path <project> --script res://tests/station_cover_test.gd

const NagaiCity := preload("res://scripts/nagai_city.gd")
const NagaiTerrain := preload("res://scripts/nagai_terrain.gd")
const PromenadeKit := preload("res://scripts/promenade_kit.gd")
const StationRail := preload("res://scripts/station_rail.gd")
const R := 3560.0
const S := 100.0
const U := StationHeightmap.U_SEGS
const Z := StationHeightmap.Z_SEGS
const SEA := StationHeightmap.SEA_M
const PU := InteriorGen.PROM_U_CENTER
const PZ := InteriorGen.PROM_Z_CENTER * S
const SEEDS := [42, 1, 7, 99, 2026]
const RES := StationCover.RES
const TREE_SLACK_M := 130.0
const FLIGHT_BOX_MIN_M := 6.0          # one terrain cell, the planner's resolution for towns and roads

var failures := 0


func _initialize() -> void:
	var tri := {}
	tri["palm"] = _triangles(NagaiCity._make_palm_mesh())
	tri["mound"] = _triangles(NagaiCity._make_mound_mesh())
	for seed_val: int in SEEDS:
		var t0 := Time.get_ticks_usec()
		var hm := StationHeightmap.create(R, -13200.0, 12200.0, seed_val)
		var towns := StationSites.settle(hm, PU, InteriorGen.PROM_Z_CENTER, S)
		var roads := StationRoads.plan(hm, towns, PU, S)
		var corridor := _rail_corridor(hm, towns, seed_val)
		var t1 := Time.get_ticks_usec()
		var cover := StationCover.plan(hm, roads, towns, PU, PZ, corridor, S)
		var t2 := Time.get_ticks_usec()
		print("seed %d: field land %.1f km2 before packing; %d fields (%.1f km2 farm), %.1f km2 woodland, %d trees; cover %.0f ms (terrain %.0f ms, cells %.0f ms, fields and woods %.0f ms, trees %.0f ms); rail corridor %d points" % [
			seed_val, cover.candidate_km2, cover.fields.size(), cover.farm_km2, cover.wood_km2, cover.tree_count(), (t2 - t1) / 1000.0,
			cover.timings["terrain"] / 1000.0, cover.timings["cells"] / 1000.0, cover.timings["fields_and_woods"] / 1000.0,
			cover.timings["trees"] / 1000.0, corridor.size()])
		_check_fields(seed_val, hm, roads, towns, corridor, cover)
		_check_woods(seed_val, cover)
		_check_trees(seed_val, hm, roads, towns, corridor, cover)
		_check_sprawl(seed_val, hm, roads, towns, corridor, cover)
		_check_lawn(seed_val, hm, towns)
		_check_ends(seed_val, hm)
		_check_drains(seed_val, hm)
		if seed_val == 42:
			_check_same(hm, towns, roads, corridor, cover)
			_report_cost(cover, tri)
		print("seed %d: built and checked in %d ms" % [seed_val, (Time.get_ticks_usec() - t0) / 1000])
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


## The real rail line, from the hub the way InteriorGen plans it.
func _rail_corridor(hm: StationHeightmap, towns: Array[Dictionary], seed_val: int) -> PackedVector2Array:
	var hub_pos := InteriorGen.map_point(InteriorGen.SurfaceKind.CYLINDER, 35.6, PU, InteriorGen.PROM_Z_CENTER, 1.6095, S)
	var h_up := Vector3(-cos(PU), -sin(PU), 0.0).normalized()
	var h_right := Vector3(-sin(PU), cos(PU), 0.0).normalized()
	var hub_xform := Transform3D(Basis(h_right, h_up, Vector3.BACK), hub_pos)
	var holder := Node3D.new()
	root.add_child(holder)
	var hub_res := PromenadeKit.build(holder, "Pacifica Station", seed_val, null, hub_xform)
	var rail := StationRail.plan(hub_res.get("rail_hook", {}), hm.radius_m, PU, PZ, 1.6 * S, float(towns[0]["u_half"]))
	holder.queue_free()
	return rail.get("corridor", PackedVector2Array())


func _check_fields(seed_val: int, hm: StationHeightmap, roads: StationRoads, towns: Array[Dictionary], corridor: PackedVector2Array, cover: StationCover) -> void:
	var maps := StationLandMaps.build(hm, hm.heights)
	var steep_corners := 0
	var on_road := 0
	var in_town := 0
	var wet := 0
	var on_rail := 0
	var cells := 0
	var cell_z := hm.z_at(1) - hm.z_at(0)
	for f in cover.fields:
		var i0: int = int(f["i"]) / RES
		var j0: int = int(f["j"]) / RES
		var i1: int = (int(f["i"]) + int(f["w"]) - 1) / RES
		var j1: int = (int(f["j"]) + int(f["d"]) - 1) / RES
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var ci := posmod(i, U)
				for corner in [j * U + ci, j * U + posmod(ci + 1, U), (j + 1) * U + posmod(ci + 1, U), (j + 1) * U + ci]:
					if maps.slope_deg[corner] >= StationCover.FIELD_SLOPE_DEG:
						steep_corners += 1
				var u := hm.u_at(ci) + 0.5 * TAU / float(U)
				var z := hm.z_at(j) + 0.5 * cell_z
				cells += 1
				if _near_road(roads, u * R, z, 0.0):
					on_road += 1
				if _town_gap(towns, hm, u, z) < 0.0:
					in_town += 1
				# Wet as the game draws it: sea, or a river or lake sheet over the centre or any corner
				var sheet := hm.water_at(u, z) >= 0.0
				for corner in [j * U + ci, j * U + posmod(ci + 1, U), (j + 1) * U + posmod(ci + 1, U), (j + 1) * U + ci]:
					sheet = sheet or hm.is_water[corner] == 1 or hm.water[corner] >= 0.0
				if sheet:
					wet += 1
				if _near_points(corridor, _rel_s(u), z - PZ, 30.0):
					on_rail += 1
	_check("seed %d: every corner of every field is under 6 deg" % seed_val, steep_corners == 0, "%d corners over, of %d cells" % [steep_corners, cells])
	_check("seed %d: fields keep off roads" % seed_val, on_road == 0, "%d cells" % on_road)
	_check("seed %d: fields keep off towns" % seed_val, in_town == 0, "%d cells" % in_town)
	_check("seed %d: fields are dry" % seed_val, wet == 0, "%d cells" % wet)
	_check("seed %d: fields keep off the rail" % seed_val, on_rail == 0, "%d cells" % on_rail)
	_check("seed %d: farmland is at least 30 km2" % seed_val, cover.farm_km2 >= 30.0, "%.1f km2 in %d fields" % [cover.farm_km2, cover.fields.size()])


func _check_woods(seed_val: int, cover: StationCover) -> void:
	_check("seed %d: woodland is painted" % seed_val, cover.wood_km2 >= 5.0, "%.1f km2" % cover.wood_km2)


func _check_trees(seed_val: int, hm: StationHeightmap, roads: StationRoads, towns: Array[Dictionary], corridor: PackedVector2Array, cover: StationCover) -> void:
	var on_route := 0
	var on_road := 0
	var wet := 0
	var high := 0
	var stray := 0
	var on_rail := 0
	var n := cover.tree_count()
	for k in n:
		var t := k * StationCover.STRIDE
		var u: float = cover.trees[t]
		var z: float = cover.trees[t + 1]
		var ground: float = cover.trees[t + 2]
		if z >= PZ and z <= hm.z1_m and absf(wrapf(u - PU, -PI, PI)) * R < StationCover.ROUTE_CLEAR_M:
			on_route += 1
		if _near_road(roads, u * R, z, 0.0):
			on_road += 1
		if hm.water_at(u, z) >= 0.0:
			wet += 1
		if ground > StationHeightmap.MAX_M or ground < StationHeightmap.SEABED_M:
			high += 1
		# The planner marks whole cells, so a tree may stand one cell (about 130 m) past either limit
		var by_road := _near_road(roads, u * R, z, StationCover.NEAR_ROAD_M + TREE_SLACK_M)
		if _town_gap(towns, hm, u, z) >= StationCover.NEAR_TOWN_M + TREE_SLACK_M and not by_road:
			stray += 1
		if _near_points(corridor, _rel_s(u), z - PZ, 10.0):
			on_rail += 1
	_check("seed %d: trees keep off the flight route between Pad 0 and the fore end" % seed_val, on_route == 0, "%d of %d" % [on_route, n])
	_check("seed %d: trees keep off roads" % seed_val, on_road == 0, "%d of %d" % [on_road, n])
	_check("seed %d: trees keep out of the water" % seed_val, wet == 0, "%d of %d" % [wet, n])
	_check("seed %d: trees keep off the rail" % seed_val, on_rail == 0, "%d of %d" % [on_rail, n])
	_check("seed %d: trees stand on ground under the limits" % seed_val, high == 0, "%d of %d" % [high, n])
	_check("seed %d: trees stand near towns or roads" % seed_val, stray == 0, "%d of %d far out" % [stray, n])
	_check("seed %d: up to about 3000 trees" % seed_val, n >= 1500 and n <= StationCover.TREES, "%d trees" % n)


## Lawn colour is only inside a town. Cells outside every town rectangle keep the wild colours.
## Suburbs: built-up ground and houses sit round the towns, on dry gentle land, never in water, and each house stays
## under the flight box height so ships do not have to fly round it.
func _check_sprawl(seed_val: int, hm: StationHeightmap, roads: StationRoads, towns: Array[Dictionary], corridor: PackedVector2Array, cover: StationCover) -> void:
	_check("seed %d: suburbs are planned" % seed_val, cover.sprawl_km2 >= 2.0 and cover.house_count() >= 200, "%.1f km2, %d houses" % [cover.sprawl_km2, cover.house_count()])
	var in_water := 0
	var far := 0
	var tall := 0
	var on_corridor := 0
	for k: int in cover.house_count():
		var h: int = k * StationCover.HOUSE_STRIDE
		var u: float = (cover.houses[h] + cover.houses[h + 1]) * 0.5
		var z: float = (cover.houses[h + 2] + cover.houses[h + 3]) * 0.5
		if hm.water_at(u, z) >= 0.0:
			in_water += 1
		if _town_gap(towns, hm, u, z) > StationCover.SPRAWL_OUT_M + TREE_SLACK_M:
			far += 1
		if cover.houses[h + 5] + 0.8 >= FLIGHT_BOX_MIN_M:
			tall += 1
		if _near_points(corridor, wrapf(u - PU, -PI, PI) * hm.radius_m, z - PZ, 30.0):
			on_corridor += 1
	_check("seed %d: no house in water" % seed_val, in_water == 0, "%d in water" % in_water)
	_check("seed %d: every house is near a town" % seed_val, far == 0, "%d far out" % far)
	_check("seed %d: houses are under the flight box height" % seed_val, tall == 0, "%d too tall" % tall)
	_check("seed %d: no house on the rail corridor" % seed_val, on_corridor == 0, "%d on the rail" % on_corridor)


func _check_lawn(seed_val: int, hm: StationHeightmap, towns: Array[Dictionary]) -> void:
	var lawn_outside := 0
	var lawn := 0
	var cell_z := hm.z_at(1) - hm.z_at(0)
	for j in Z:
		for i in U:
			if not NagaiTerrain.is_lawn_cell(hm, i, j):
				continue
			lawn += 1
			var u := hm.u_at(i) + 0.5 * TAU / float(U)
			var z := hm.z_at(j) + 0.5 * cell_z
			if _town_gap(towns, hm, u, z) > 1.0:
				lawn_outside += 1
	_check("seed %d: lawn colour only inside towns" % seed_val, lawn_outside == 0 and lawn > 0, "%d lawn cells, %d outside a town" % [lawn, lawn_outside])


func _check_ends(seed_val: int, hm: StationHeightmap) -> void:
	var top_aft := 0.0
	var top_fore := 0.0
	var mouth := 0.0
	for j in Z + 1:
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


func _check_same(hm: StationHeightmap, towns: Array[Dictionary], roads: StationRoads, corridor: PackedVector2Array, cover: StationCover) -> void:
	var again := StationCover.plan(hm, roads, towns, PU, PZ, corridor, S)
	var same := again.trees == cover.trees and again.fields.size() == cover.fields.size() and again.farm_km2 == cover.farm_km2
	_check("same land gives the same farms, woods and trees", same)


func _report_cost(cover: StationCover, tri: Dictionary) -> void:
	var palms := 0
	var mounds := 0
	for k in cover.tree_count():
		if cover.trees[k * StationCover.STRIDE + 5] < 0.5:
			palms += 1
		else:
			mounds += 1
	var tree_tris := palms * int(tri["palm"]) + mounds * int(tri["mound"])
	print("seed 42 cost: %d palms (%d triangles each) and %d mounds (%d each): %d tree triangles in total" % [palms, tri["palm"], mounds, tri["mound"], tree_tris])
	print("seed 42 cost: land-cover texture %d x %d RGBA8, %.1f MB" % [U * RES, Z * RES, float(U * RES * Z * RES * 4) / 1.0e6])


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


## Arc length from Pad 0 round the ring, in metres, wrapped to the nearest way round.
func _rel_s(u: float) -> float:
	return wrapf(u - PU, -PI, PI) * R


## True if a point (metres) is within the road's half width, plus extra, of its centre line. The ring road closes on
## itself, so the point is also tried one turn either side.
func _near_road(roads: StationRoads, s: float, z: float, extra: float) -> bool:
	for turn in [0.0, -TAU * R, TAU * R]:
		if _near_road_turn(roads, s + turn, z, extra):
			return true
	return false


func _near_road_turn(roads: StationRoads, s: float, z: float, extra: float) -> bool:
	var lines: Array[Dictionary] = []
	lines.append_array(roads.links)
	lines.append(roads.ring)
	lines.append(roads.axial)
	for road in lines:
		var pts: PackedVector2Array = road["pts"]
		var half := float(road["half_w"]) + extra
		for k in range(pts.size() - 1):
			var a := pts[k]
			var ab := pts[k + 1] - a
			var t := clampf((Vector2(s, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			if (a + ab * t).distance_to(Vector2(s, z)) < half:
				return true
	return false


func _near_points(pts: PackedVector2Array, s: float, z: float, clear_m: float) -> bool:
	for p in pts:
		if p.distance_to(Vector2(s, z)) < clear_m:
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
