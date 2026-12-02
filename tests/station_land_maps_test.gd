extends SceneTree

## Headless checks on the slope, flow and water-distance maps. Pass a folder after "--" to also save map images there.
## Run: godot --headless --path <project> --script res://tests/station_land_maps_test.gd [-- <folder>]

const S := 100.0
const R := 3560.0
const U := StationHeightmap.U_SEGS
const ROWS := StationHeightmap.Z_SEGS + 1
const SEA := StationHeightmap.SEA_M

var failures := 0


func _initialize() -> void:
	var hm := _bake(42)
	var t0 := Time.get_ticks_msec()
	var maps := StationLandMaps.build(hm, hm.heights)
	print("build: %d ms" % (Time.get_ticks_msec() - t0))

	_check_known_slopes(hm)
	_check_hollow(hm)
	_check_ring_turn(hm, maps)
	_check_repeat(hm, maps)
	_check_water("seed 42 as built", maps)
	_check_water("seed 42 before towns", StationLandMaps.build(hm, hm.natural))
	for seed_val: int in [1, 7, 99]:
		var other := _bake(seed_val)
		_check_water("seed %d before towns" % seed_val, StationLandMaps.build(other, other.natural))

	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_save(hm, StationLandMaps.build(hm, hm.natural), args[0])
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _bake(seed_val: int) -> StationHeightmap:
	var hm := StationHeightmap.create(R, -13200.0, 12200.0, seed_val)
	StationSites.settle(hm, InteriorGen.PROM_U_CENTER, InteriorGen.PROM_Z_CENTER, S)
	return hm


func _made_land(height_of: Callable) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(U * ROWS)
	for idx in out.size():
		out[idx] = height_of.call(idx % U, idx / U)
	return out


func _check_known_slopes(hm: StationHeightmap) -> void:
	var cell_z := hm.z_at(1) - hm.z_at(0)
	var ramp := StationLandMaps.build(hm, _made_land(func(_i: int, j: int) -> float: return 100.0 + 0.02 * cell_z * float(j)))
	var want := rad_to_deg(atan(0.02))
	var worst := 0.0
	for deg in ramp.slope_deg:
		worst = maxf(worst, absf(deg - want))
	_check("a steady ramp has one slope, ends included", worst < 0.01, "%.3f deg off" % worst)

	# Ground that only rises around the ring: 100 m over a half turn, as a wave with no seam
	var wave := StationLandMaps.build(hm, _made_land(func(i: int, _j: int) -> float: return 250.0 + 50.0 * sin(TAU * float(i) / float(U))))
	want = rad_to_deg(atan(50.0 / (R - 250.0)))
	_check("slope is right where the ring closes", absf(wave.slope_deg[0] - want) < 0.01, "%.3f deg, want %.3f" % [wave.slope_deg[0], want])


## A crater with a notch in its rim: it must fill to the notch and spill out through it, then run to the sea.
func _check_hollow(hm: StationHeightmap) -> void:
	var rim := func(i: int, j: int) -> float:
		if j < 20:
			return 50.0
		var d := Vector2(wrapi(i + 4, -U / 2, U / 2), j - 60).length()  # centred across the seam, any grid size
		if d < 6.0:
			return 150.0
		if d < 9.0:
			return 205.0 if j < 60 and absi(wrapi(i + 4, -U / 2, U / 2)) <= 1 else 300.0
		return 120.0 + 1.5 * float(j)
	var maps := StationLandMaps.build(hm, _made_land(rim))
	var centre := 60 * U + (U - 4)
	_check("a hollow fills to its lowest lip", absf(maps.filled[centre] - 210.0) < 10.0 and maps.is_lake(centre), "surface %.1f m" % maps.filled[centre])
	var through_notch := false
	var idx := centre
	for k in 500:
		if idx < 0 or maps.is_sea(idx):
			break
		through_notch = through_notch or (absf(maps.heights[idx] - 205.0) < 0.01)
		idx = maps.downstream[idx]
	# The crater is sized in grid cells, so its lake shrinks as the grid gets finer: over 1 km2 at 256 x 192
	var min_km2 := 1.0 * (256.0 / float(U)) * (193.0 / float(ROWS))
	_check("the whole hollow is one lake", absf(maps.body_km2[centre] - maps.body_km2[centre + 3]) < 0.001 and maps.body_km2[centre] > min_km2,
		"%.2f km2 (need over %.2f)" % [maps.body_km2[centre], min_km2])
	_check("it spills out through the notch to the sea", through_notch and idx >= 0 and maps.is_sea(idx))


## Turn the land a third of the way round: the maps must turn with it, so no vertex knows where the seam is.
func _check_ring_turn(hm: StationHeightmap, maps: StationLandMaps) -> void:
	var by := 85
	var turned := StationLandMaps.build(hm, _made_land(func(i: int, j: int) -> float: return hm.heights[j * U + posmod(i - by, U)]))
	var slope_off := 0.0
	var fill_off := 0.0
	var rivers := 0
	var same := 0
	for idx in maps.heights.size():
		var t := idx - idx % U + posmod(idx % U + by, U)
		slope_off = maxf(slope_off, absf(maps.slope_deg[idx] - turned.slope_deg[t]))
		fill_off = maxf(fill_off, absf(maps.filled[idx] - turned.filled[t]))
		if maps.is_river(idx):
			rivers += 1
			same += 1 if turned.is_river(t) else 0
	_check("slope does not depend on the seam", slope_off < 0.001)
	_check("water level does not depend on the seam", fill_off <= StationLandMaps.FILL_STEP_M, "%.2f m" % fill_off)
	_check("rivers do not depend on the seam", rivers > 0 and same > rivers * 0.95, "%d of %d" % [same, rivers])


func _check_repeat(hm: StationHeightmap, maps: StationLandMaps) -> void:
	var again := StationLandMaps.build(hm, hm.heights)
	_check("same land gives the same maps", again.flow_km2 == maps.flow_km2 and again.water_m == maps.water_m and again.downstream == maps.downstream)


func _check_water(label: String, maps: StationLandMaps) -> void:
	var lost := 0
	var uphill := 0
	var land := 0.0
	var into_sea := 0.0
	var count := {"lake": 0, "river": 0}
	var zones := [0.0, 0.0, 0.0, 0.0]
	var near := 0.0
	var biggest := 0.0
	var seas := {}
	var puddles := 0
	var far := 0.0
	for idx in maps.heights.size():
		zones[maps.zone(idx)] += maps.cell_km2(idx)
		if not is_finite(maps.water_m[idx]):
			lost += 1
		if maps.body_km2[idx] > 0.0:
			puddles += 1 if not maps.is_sea(idx) and maps.body_km2[idx] < StationLandMaps.LAKE_MIN_KM2 else 0
			if maps.is_sea(idx):
				seas[snappedf(maps.body_km2[idx], 0.01)] = true
		if maps.is_sea(idx):
			into_sea += maps.flow_km2[idx]
			continue
		land += maps.cell_km2(idx)
		biggest = maxf(biggest, maps.flow_km2[idx])
		far = maxf(far, maps.water_m[idx])
		near += maps.cell_km2(idx) if maps.zone(idx) == StationLandMaps.Zone.FLAT and maps.water_m[idx] < 600.0 else 0.0
		count["lake"] += 1 if maps.is_lake(idx) else 0
		count["river"] += 1 if maps.is_river(idx) else 0
		var next := maps.downstream[idx]
		if next < 0:
			lost += 1
		elif maps.filled[next] > maps.filled[idx] + StationLandMaps.FILL_STEP_M:
			uphill += 1
	_check("%s: all land drains to the sea" % label, lost == 0, "%d cut off" % lost)
	_check("%s: water never runs uphill" % label, uphill == 0, "%d places" % uphill)
	_check("%s: all the rain reaches the sea" % label, absf(land - into_sea) < land * 0.001, "%.1f of %.1f km2" % [into_sea, land])
	_check("%s: has rivers" % label, count["river"] > 50,
		"%d river and %d lake vertices, largest basin %.1f km2, furthest from water %.0f m" % [count["river"], count["lake"], biggest, far])
	_check("%s: no puddles count as lakes" % label, puddles == 0)
	var sizes := seas.keys()
	sizes.sort()
	sizes.reverse()
	print("    seas (km2): %s" % str(sizes.slice(0, 8)))
	print("    land: flat %.0f, hill %.0f, steep %.0f km2; flat and within 600 m of water %.0f km2" % [zones[1], zones[2], zones[3], near])


func _save(hm: StationHeightmap, maps: StationLandMaps, folder: String) -> void:
	for kind in ["zones", "flow", "water"]:
		var img := Image.create(3 * U, 873, false, Image.FORMAT_RGB8)
		for y in 873:
			for x in 3 * U:
				var i := posmod(x / 3 - U / 2, U)  # Promenade Bay a quarter in from the left, like station_map.png
				var j := mini(ROWS - 1, y * ROWS / 873)
				img.set_pixel(x, y, _colour(kind, maps, j * U + i))
		img.save_png(folder.path_join("station_%s.png" % kind))


func _colour(kind: String, maps: StationLandMaps, idx: int) -> Color:
	if maps.is_sea(idx):
		return Color(0.08, 0.28, 0.48)
	if kind == "water":
		return Color(0.95, 0.93, 0.80).lerp(Color(0.45, 0.16, 0.10), clampf(maps.water_m[idx] / 2500.0, 0.0, 1.0))
	if maps.is_lake(idx):
		return Color(0.30, 0.66, 0.86)
	if kind == "flow":
		if maps.is_river(idx):
			return Color(0.10, 0.45, 0.85)
		return Color(0.20, 0.32, 0.18).lerp(Color(0.80, 0.82, 0.66), clampf(maps.elevation(idx) / 450.0, 0.0, 1.0))
	if maps.is_river(idx):
		return Color(0.30, 0.66, 0.86)
	return [Color.BLACK, Color(0.60, 0.80, 0.42), Color(0.86, 0.74, 0.40), Color(0.52, 0.36, 0.30)][maps.zone(idx)]


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
