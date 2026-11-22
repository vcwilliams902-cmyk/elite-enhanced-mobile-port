extends SceneTree

## Headless checks on rivers, terraces and roads, over several seeds: water stays in its banks, towns are walkable
## slopes, and every town is joined by roads that keep clear of the ground, the water and each other.
## Run: godot --headless --path <project> --script res://tests/station_roads_test.gd [-- <folder>]

const NagaiTerrain := preload("res://scripts/nagai_terrain.gd")
const NagaiCity := preload("res://scripts/nagai_city.gd")
const S := 100.0
const R := 3560.0
const U := StationHeightmap.U_SEGS
const ROWS := StationHeightmap.Z_SEGS + 1
const SEA := StationHeightmap.SEA_M
const PU := InteriorGen.PROM_U_CENTER

var failures := 0


func _initialize() -> void:
	for seed_val: int in [42, 1, 7, 99, 2026]:
		var hm := StationHeightmap.create(R, -13200.0, 12200.0, seed_val)
		var towns := StationSites.settle(hm, PU, InteriorGen.PROM_Z_CENTER, S)
		var t0 := Time.get_ticks_msec()
		var roads := StationRoads.plan(hm, towns, PU, S)
		print("seed %d: roads planned in %d ms: %s" % [seed_val, Time.get_ticks_msec() - t0, ", ".join(roads.connected)])
		_check_water(seed_val, hm)
		_check_terraces(seed_val, hm, towns)
		_check_network(seed_val, roads, towns)
		_check_decks(seed_val, hm, roads)
		_check_crossings(seed_val, roads)
		if seed_val == 42:
			_check_same(hm, towns, roads)
			_count_triangles(roads)
			var args := OS.get_cmdline_user_args()
			if not args.is_empty():
				_save(hm, towns, roads, args[0])
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _check_water(seed_val: int, hm: StationHeightmap) -> void:
	var wet := 0
	var dry_bed := 0
	var spills := 0
	var by_town := 0
	var bank := 0.0
	for idx in hm.heights.size():
		if hm.is_water[idx] == 0:
			continue
		wet += 1
		if hm.heights[idx] > hm.water[idx] - 1.5:
			dry_bed += 1
		for nb in StationLandMaps.neighbours(idx):
			if hm.urban[nb] > 0.0:
				by_town += 1
			if hm.is_water[nb] == 0 and hm.heights[nb] > SEA and hm.urban[nb] == 0.0:
				bank = maxf(bank, hm.heights[nb] - hm.natural[nb])
				if hm.heights[nb] < hm.water[nb] + 1.0:
					spills += 1
	_check("seed %d: inland water is cut into the land" % seed_val, wet > 300 and dry_bed == 0, "%d vertices, %d not deep enough" % [wet, dry_bed])
	_check("seed %d: banks hold the water in" % seed_val, spills == 0, "%d low; %d beside a town skirt" % [spills, by_town])


func _check_terraces(seed_val: int, hm: StationHeightmap, towns: Array[Dictionary]) -> void:
	for t in towns:
		if not t.has("ground"):
			continue
		var g: TownGround = t["ground"]
		var steepest := 0.0
		var step := 0.0
		var work := 0.0
		for a in range(-5, 6):
			for b in range(-5, 6):
				var ds := float(a) / 5.0 * g.half_s
				var dz := float(b) / 5.0 * g.half_z
				steepest = maxf(steepest, g.grade(ds, dz))
				step = maxf(step, absf(g.height(ds, dz) - g.height(ds + 64.0, dz + 64.0)))
				var idx := hm.natural[clampi(roundi(inverse_lerp(hm.z0_m, hm.z1_m, float(t["z"]) * S + dz) * float(ROWS - 1)), 0, ROWS - 1) * U + posmod(roundi((float(t["u"]) + ds / R) / TAU * float(U)), U)]
				work = maxf(work, absf(idx - g.height(ds, dz)))
		_check("seed %d: %s slopes gently" % [seed_val, t["name"]], steepest <= TownGround.MAX_GRADE + 0.02 and g.height(0, 0) > SEA,
			"up to %.1f%%, blocks step up to %.1f m, cut or fill up to %.0f m" % [steepest * 100.0, step, work])


func _check_network(seed_val: int, roads: StationRoads, towns: Array[Dictionary]) -> void:
	var group := {}
	for t in towns:
		group[t["name"]] = t["name"]
	for pair in roads.connected:
		var ends := pair.split(" - ")
		for e in ends:
			if not group.has(e):
				group[e] = e
		var old: String = group[ends[1]]
		for k: String in group:
			if group[k] == old:
				group[k] = group[ends[0]]
	var first: String = group["Promenade Bay"]
	_check("seed %d: every town is on the road network" % seed_val, group.values().all(func(g: String) -> bool: return g == first), "%d roads" % roads.links.size())


func _check_decks(seed_val: int, hm: StationHeightmap, roads: StationRoads) -> void:
	var length := 0.0
	var raised := 0.0
	var buried := 0
	var low := 0
	var steepest := 0.0
	var top := 0.0
	var all: Array[Dictionary] = roads.links.duplicate()
	all.append_array([roads.ring, roads.axial])
	var tunnel := 0.0
	for road in all:
		var pts: PackedVector2Array = road["pts"]
		var deck: PackedFloat32Array = road["deck"]
		var way := road == roads.ring or road == roads.axial
		for k in pts.size():
			var u := pts[k].x / R
			var h := hm.height_at(u, pts[k].y)
			var w := hm.water_at(u, pts[k].y)
			buried += 1 if deck[k] < h + 0.3 and not way else 0
			tunnel += 40.0 if way and roads._in_tunnel(road, k) else 0.0
			low += 1 if w > 0.0 and deck[k] < w + 4.0 else 0
			top = maxf(top, deck[k] - maxf(h, w))
			if k > 0:
				var d := pts[k].distance_to(pts[k - 1])
				steepest = maxf(steepest, absf(deck[k] - deck[k - 1]) / d)
				length += d
				raised += d if deck[k] - h > 3.0 else 0.0
	_check("seed %d: no road runs underground" % seed_val, buried == 0, "%d points" % buried)
	_check("seed %d: bridges clear the water" % seed_val, low == 0, "%d points" % low)
	_check("seed %d: no road is too steep" % seed_val, steepest <= 0.0705, "%.1f%%" % (steepest * 100.0))
	_check("seed %d: no absurd viaducts" % seed_val, top < 200.0, "highest deck %.0f m over the ground or water" % top)
	print("    %.1f km of road, %.1f km raised, %.1f km of tunnel" % [length / 1000.0, raised / 1000.0, tunnel / 1000.0])
	var ends := {}
	var joined := 0
	var off := 0.0
	for road in roads.links:
		var deck: PackedFloat32Array = road["deck"]
		for e: Array in [[road["ends"][0], deck[0]], [road["ends"][1], deck[-1]]]:
			if ends.has(e[0]):
				off = maxf(off, absf(ends[e[0]] - e[1]))
			ends[e[0]] = e[1]
	for road in roads.links:
		for e: Array in [[road["pts"][0], road["deck"][0]], [road["pts"][-1], road["deck"][-1]]]:
			for x: Array in [[roads.axial_start(), roads.axial["deck"][0]], [roads.axial_end(), roads.axial["deck"][-1]]]:
				if Vector2(wrapf((e[0].x - x[0].x) / R, -PI, PI) * R, e[0].y - x[0].y).length() < 1.0:
					joined += 1
					off = maxf(off, absf(e[1] - x[1]))
	_check("seed %d: roads meet level at junctions" % seed_val, off < 0.5 and joined >= 2, "%.2f m, %d onto the expressway" % [off, joined])


## Roads that cross without a junction must leave room for traffic between them.
func _check_crossings(seed_val: int, roads: StationRoads) -> void:
	var named := [["ring", roads.ring], ["axial", roads.axial]]
	for k in roads.links.size():
		named.append(["link %d" % k, roads.links[k]])
	var bad: Array[String] = []
	var crossings := 0
	for x in named.size():
		for y in range(x + 1, named.size()):
			var a: Dictionary = named[x][1]
			var b: Dictionary = named[y][1]
			var pa: PackedVector2Array = a["pts"]
			var pb: PackedVector2Array = b["pts"]
			for i in pa.size() - 1:
				for j in pb.size() - 1:
					if absf(pa[i].y - pb[j].y) > 60.0:
						continue
					var off := Vector2(wrapf((pb[j].x - pa[i].x) / R, -PI, PI) * R, pb[j].y - pa[i].y)
					if absf(off.x) > 60.0:
						continue
					var q0 := pa[i] + off
					var hit: Variant = Geometry2D.segment_intersects_segment(pa[i], pa[i + 1], q0, q0 + pb[j + 1] - pb[j])
					if hit == null:
						continue
					var near_end := _near_end(pa, i) and _near_end(pb, j)
					if near_end:
						continue
					crossings += 1
					var gap := absf(a["deck"][i] - b["deck"][j])
					if gap < 5.0:
						bad.append("%s x %s %.1f m" % [named[x][0], named[y][0], gap])
	_check("seed %d: roads cross with room between" % seed_val, bad.is_empty(), "%d crossings %s" % [crossings, ", ".join(bad)])


func _near_end(pts: PackedVector2Array, i: int) -> bool:
	return i < 4 or i > pts.size() - 6


func _check_same(hm: StationHeightmap, towns: Array[Dictionary], roads: StationRoads) -> void:
	var again := StationRoads.plan(hm, towns, PU, S)
	var same: bool = again.links.size() == roads.links.size() and again.ring["deck"] == roads.ring["deck"] and again.axial["deck"] == roads.axial["deck"]
	for k in mini(again.links.size(), roads.links.size()):
		same = same and again.links[k]["pts"] == roads.links[k]["pts"] and again.links[k]["deck"] == roads.links[k]["deck"]
	_check("same land gives the same roads", same)


func _count_triangles(roads: StationRoads) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ln := SurfaceTool.new()
	ln.begin(Mesh.PRIMITIVE_TRIANGLES)
	roads.draw(st, ln, {"asphalt": Color.GRAY, "deck": Color.GRAY, "pier": Color.GRAY, "link_edge": Color.WHITE, "link_mid": Color.WHITE, "way_edge": Color.WHITE, "way_mid": Color.WHITE})
	var mesh := st.commit()
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var bad := 0
	for v in verts:
		bad += 0 if v.is_finite() else 1
	_check("road mesh is sound", bad == 0 and verts.size() > 1000, "%d triangles, %d of lines" % [verts.size() / 3, (ln.commit().surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3])


func _save(hm: StationHeightmap, towns: Array[Dictionary], roads: StationRoads, folder: String) -> void:
	var w := 4 * U
	var hgt := 1164
	var img := Image.create(w, hgt, false, Image.FORMAT_RGB8)
	for y in hgt:
		for x in w:
			var u := TAU * float(x) / float(w) - PI
			var z := lerpf(hm.z0_m, hm.z1_m, float(y) / float(hgt))
			var h := hm.height_at(u, z)
			var water := hm.water_at(u, z)
			var col := NagaiTerrain._terrain_color(h, 0.0, u, z).linear_to_srgb()
			if h > SEA:
				col = col.darkened(0.45 * clampf(0.5 + (hm.height_at(u + 40.0 / R, z + 40.0) - h) / 60.0, 0.0, 1.0))
			if water > 0.0:
				col = Color(0.10, 0.45, 0.62) if water <= SEA + 0.01 else Color(0.25, 0.65, 0.88)
			for t in towns:
				if absf(wrapf(u - float(t["u"]), -PI, PI)) < float(t["u_half"]) and absf(z / S - float(t["z"])) < float(t["z_half"]):
					col = Color(0.95, 0.72, 0.70)
			img.set_pixel(x, y, col)
	var all: Array[Dictionary] = [roads.ring, roads.axial]
	all.append_array(roads.links)
	for road in all:
		var pts: PackedVector2Array = road["pts"]
		var deck: PackedFloat32Array = road["deck"]
		for k in pts.size():
			var raised := deck[k] - hm.height_at(pts[k].x / R, pts[k].y) > 3.0
			var col := Color(1.0, 0.85, 0.15) if raised else (Color(0.15, 0.15, 0.2))
			if road["half_w"] > 6.0:
				col = Color.WHITE if raised else Color(0.75, 0.75, 0.8)
			var x := posmod(roundi((pts[k].x / R + PI) / TAU * w), w)
			var y := clampi(roundi(inverse_lerp(hm.z0_m, hm.z1_m, pts[k].y) * hgt), 0, hgt - 1)
			for dx in 2:
				for dy in 2:
					img.set_pixel(posmod(x + dx, w), mini(y + dy, hgt - 1), col)
	img.save_png(folder.path_join("station_roads.png"))


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
