extends SceneTree

## Headless checks on the baked station land: repeatable, seamless, inside its limits, the same for ships as for the
## mesh, and with open water beside Promenade Bay. Pass a folder after "--" to also save a top-down map there.
## Run: godot --headless --path <project> --script res://tests/station_heightmap_test.gd [-- <folder>]

const NagaiTerrain := preload("res://scripts/nagai_terrain.gd")
const S := 100.0
const R := 3560.0

var failures := 0
var _towns: Array[Dictionary] = []   # of the last station baked


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var hm := _bake(42)
	print("bake: %d ms" % (Time.get_ticks_msec() - t0))

	_check("another seed gives other land", hm.heights != _bake(43).heights)
	_check("same seed gives the same land", hm.heights == _bake(42).heights)
	_check_limits(hm)
	_check_seam(hm)
	_check_mesh_matches(hm)
	_check_towns(hm)
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_save_map(hm, args[0])
	for seed_val: int in [1, 7, 99, 12345]:
		_check_limits(_bake(seed_val))

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _bake(seed_val: int) -> StationHeightmap:
	var hm := StationHeightmap.create(R, -13200.0, 12200.0, seed_val)
	_towns = StationSites.settle(hm, InteriorGen.PROM_U_CENTER, InteriorGen.PROM_Z_CENTER, S)
	return hm


func _check_limits(hm: StationHeightmap) -> void:
	var lo := INF
	var hi := -INF
	var land := 0
	var by_slope := [0, 0, 0]
	for j in StationHeightmap.Z_SEGS:
		for i in StationHeightmap.U_SEGS:
			var h := hm.vertex_height(i, j)
			lo = minf(lo, h)
			hi = maxf(hi, h)
			if h <= StationHeightmap.SEA_M:
				continue
			land += 1
			var deg := _slope_deg(hm, i, j)
			by_slope[0 if deg < 6.0 else (1 if deg < 18.0 else 2)] += 1
	var cells := float(StationHeightmap.U_SEGS * StationHeightmap.Z_SEGS)
	_check("seed %d stays in the height limits" % hm.seed_value, lo >= 10.0 and hi <= StationHeightmap.MAX_M, "%.0f to %.0f m" % [lo, hi])
	_check("seed %d has both land and sea" % hm.seed_value, land > cells * 0.40 and land < cells * 0.75,
		"%.0f%% land; under 6 deg %.0f%%, 6-18 %.0f%%, steeper %.0f%%" % [100.0 * land / cells, 100.0 * by_slope[0] / land, 100.0 * by_slope[1] / land, 100.0 * by_slope[2] / land])


func _slope_deg(hm: StationHeightmap, i: int, j: int) -> float:
	var h := hm.vertex_height(i, j)
	var cell_s := TAU / float(StationHeightmap.U_SEGS) * (R - h)
	var cell_z := hm.z_at(1) - hm.z_at(0)
	return rad_to_deg(atan(Vector2((hm.vertex_height(i + 1, j) - h) / cell_s, (hm.vertex_height(i, j + 1) - h) / cell_z).length()))


func _check_seam(hm: StationHeightmap) -> void:
	var worst_seam := 0.0
	var worst_inside := 0.0
	for j in StationHeightmap.Z_SEGS:
		worst_seam = maxf(worst_seam, absf(hm.vertex_height(0, j) - hm.vertex_height(-1, j)))
		for i in range(1, StationHeightmap.U_SEGS):
			worst_inside = maxf(worst_inside, absf(hm.vertex_height(i, j) - hm.vertex_height(i - 1, j)))
		var z := hm.z_at(j) + 30.0
		if absf(hm.height_at(TAU - 1e-6, z) - hm.height_at(1e-6, z)) > 0.05:
			_check("ground height closes the ring", false, "z %.0f" % z)
	_check("no step where the ring closes", worst_seam <= worst_inside, "%.1f m there, %.1f m elsewhere" % [worst_seam, worst_inside])


## The centre of every mesh triangle must sit on the ground that ships are stopped by.
func _check_mesh_matches(hm: StationHeightmap) -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	NagaiTerrain.build(holder, hm)
	var verts: PackedVector3Array = (holder.get_node("NagaiTerrain") as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var vol := StationFlightVolume.new()
	vol.heightmap = hm
	var worst := 0.0
	var tested := 0
	for t in range(0, verts.size() - 2, 21):
		var c := (verts[t] + verts[t + 1] + verts[t + 2]) / 3.0
		var mesh_h := R - Vector2(c.x, c.y).length()
		if mesh_h < StationHeightmap.SEA_M + 1.0:
			continue
		var u := atan2(c.y, c.x)
		var ds := wrapf(u - InteriorGen.PROM_U_CENTER, -PI, PI) * R
		if Vector2(ds, c.z - InteriorGen.PROM_Z_CENTER * S).length() < StationFlightVolume.HUB_FLAT_R:
			continue
		tested += 1
		worst = maxf(worst, absf(maxf(mesh_h, hm.water_at(u, c.z)) - vol.ground_height(u, c.z)))
	_check("ships and mesh agree on the ground", tested > 1000 and worst < 1.0, "%d triangles, worst %.2f m" % [tested, worst])
	holder.free()


func _check_towns(hm: StationHeightmap) -> void:
	for d in _towns:
		var u0 := float(d["u"])
		var z0 := float(d["z"]) * S
		var half_s := float(d["u_half"]) * R
		var half_z := float(d["z_half"]) * S
		var pad := float(d["pad_h"]) * S
		var off := 0.0
		var sea_dist := INF
		var steepest := 0.0
		for sx in range(-30, 31):
			for sz in range(-30, 31):
				var s := float(sx) * 60.0
				var z := z0 + float(sz) * 60.0
				var h := hm.height_at(u0 + s / R, z)
				var out := maxf(absf(s) - half_s, absf(z - z0) - half_z)
				if out < -140.0 and Vector2(s, z - z0).length() > 260.0:
					off = maxf(off, absf(h - (pad if not d.has("ground") else (d["ground"] as TownGround).height(s, z - z0))))
				elif out > 0.0 and h < StationHeightmap.SEA_M:
					sea_dist = minf(sea_dist, out)
				if out > -90.0 and out < 400.0:
					var h2 := hm.height_at(u0 + (s + 60.0) / R, z)
					var h3 := hm.height_at(u0 + s / R, z + 60.0)
					steepest = maxf(steepest, rad_to_deg(atan(Vector2(h2 - h, h3 - h).length() / 60.0)))
		var town_name := String(d["name"])
		_check("%s stands on its ground" % town_name, off < 1.0, "%.2f m off" % off)
		_check("%s has no cliff at its edge" % town_name, steepest < 35.0, "%.0f deg, sea %s m away" % [steepest, "none in 1.2 km" if is_inf(sea_dist) else "%.0f" % sea_dist])
		if d.has("bay"):
			_check("%s is by the sea" % town_name, sea_dist < 500.0, "%.0f m" % sea_dist)


func _save_map(hm: StationHeightmap, folder: String) -> void:
	var w := 3 * StationHeightmap.U_SEGS
	var hgt := 3 * 291  # cells are longer along the axis, so this keeps the map square to the land
	var img := Image.create(w, hgt, false, Image.FORMAT_RGB8)
	for y in hgt:
		for x in w:
			var u := TAU * float(x) / float(w) - PI  # Promenade Bay a quarter in from the left
			var z := lerpf(hm.z0_m, hm.z1_m, float(y) / float(hgt))
			var h := hm.height_at(u, z)
			var col := NagaiTerrain._terrain_color(h, 0.0, u, z).linear_to_srgb()
			if h < StationHeightmap.SEA_M:
				col = Color(0.10, 0.45, 0.62).lerp(Color(0.04, 0.16, 0.34), (StationHeightmap.SEA_M - h) / 95.0)
			var shade := clampf(0.5 + (hm.height_at(u + 40.0 / R, z + 40.0) - h) / 60.0, 0.0, 1.0)
			col = col.darkened(0.45 * shade) if h > StationHeightmap.SEA_M else col
			for d in _towns:
				var out := maxf(absf(wrapf(u - float(d["u"]), -PI, PI)) - float(d["u_half"]), (absf(z / S - float(d["z"])) - float(d["z_half"])) * S / R)
				if out < 0.0:
					col = Color(0.95, 0.72, 0.70) if out < -0.02 else Color(1.0, 0.25, 0.35)
			img.set_pixel(x, y, col)
	img.save_png(folder.path_join("station_map.png"))


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
