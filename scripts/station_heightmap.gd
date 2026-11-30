class_name StationHeightmap
extends RefCounted
## The land inside one station, baked once. The terrain mesh and ship collision both read this copy, so a ship
## always meets the ground it can see.
##
## Heights are metres inward from the floor radius. Noise is sampled in 3D on the cylinder wall, so there is no seam
## around the ring. The sea is level at a constant radius.

const U_SEGS := 384
const Z_SEGS := 288
const SEA_M := 110.0
const SEABED_M := 15.0
## Ship collision skips the ground check above 960 m (StationFlightVolume.GROUND_CHECK_R), so peaks stay under it.
const MAX_M := 800.0
const SKIRT_M := 160.0
## End caps (see natural_height). Terraces on the mountain ring are this tall.
const CAP_TERRACE_M := 40.0
const AFT_RAMP_Z0 := -12200.0
const AFT_RAMP_Z1 := -11700.0
const FORE_RAMP_Z0 := 10900.0
const FORE_RAMP_Z1 := 11500.0
const FORE_FALL_Z0 := 11500.0
const FORE_FALL_Z1 := 11800.0
## The fore mouth: from here the ground sinks to a shallow sea at the funnel (Station Port FUNNEL_IN_Z is 12180).
const FUNNEL_RIM_Z0 := 11800.0
const FUNNEL_RIM_Z1 := 12150.0
const RIM_M := SEA_M - 8.0

var radius_m := 0.0
var z0_m := 0.0
var z1_m := 0.0
var seed_value := 0
var heights := PackedFloat32Array()  # U_SEGS per row, Z_SEGS + 1 rows
var natural := PackedFloat32Array()  # the same land before any town, for choosing where towns go
var urban := PackedFloat32Array()    # 1 on a town, 0 in the wild
var water := PackedFloat32Array()    # surface of inland water, carried onto its banks; -1 where there is none
var is_water := PackedByteArray()    # 1 where a river or lake was cut
var cut := PackedByteArray()         # per cell: 1 where a terraced town is its own ground and the mesh has a hole

var _sites: Array[Dictionary] = []
var _rough := PackedFloat32Array()
var _land: FastNoiseLite
var _hills: FastNoiseLite
var _ridges: FastNoiseLite
var _ranges: FastNoiseLite


## The bare land. apply_sites then shapes it for the towns.
static func create(p_radius_m: float, p_z0_m: float, p_z1_m: float, p_seed: int) -> StationHeightmap:
	var hm := StationHeightmap.new()
	hm.radius_m = p_radius_m
	hm.z0_m = p_z0_m
	hm.z1_m = p_z1_m
	hm.seed_value = p_seed
	hm._make_noise()
	var n := U_SEGS * (Z_SEGS + 1)
	hm.natural.resize(n)
	hm._rough.resize(n)
	for idx in n:
		var u := hm.u_at(idx % U_SEGS)
		var z := hm.z_at(idx / U_SEGS)
		hm.natural[idx] = hm.natural_height(u, z)
		hm._rough[idx] = hm._hills.get_noise_3d(cos(u) * p_radius_m, sin(u) * p_radius_m, z)
	hm.apply_sites([] as Array[Dictionary], 1.0)
	return hm


## Shape the bare land for these towns, replacing any before. The first town is the one the hub stands in.
func apply_sites(towns: Array[Dictionary], scale_factor: float) -> void:
	_sites.clear()
	for t in towns:
		_sites.append({
			"u": float(t["u"]),
			"z": float(t["z"]) * scale_factor,
			"half_s": float(t["u_half"]) * radius_m,
			"half_z": float(t["z_half"]) * scale_factor,
			"pad": float(t["pad_h"]) * scale_factor,
			"shelf": float(t["shelf_m"]),
			"raise_seabed": bool(t.get("raise_seabed", false)),
			"bay": t.get("bay", Rect2()),
			"ground": t.get("ground", null),
		})
	heights = natural.duplicate()
	urban.resize(heights.size())
	urban.fill(0.0)
	water.resize(heights.size())
	water.fill(-1.0)
	is_water.resize(heights.size())
	is_water.fill(0)
	cut.resize(U_SEGS * Z_SEGS)
	cut.fill(0)
	for s in _sites:
		_cut_town(s)
	if _sites.is_empty():
		return
	for idx in heights.size():
		var u := u_at(idx % U_SEGS)
		var z := z_at(idx / U_SEGS)
		var h := heights[idx]
		var town := 0.0
		for s in _sites:
			h = _shape_site(h, wrapf(u - float(s["u"]), -PI, PI) * radius_m, z - float(s["z"]), _rough[idx], s)
		# Pads go on last, so no site's shelf or bay can cut into another town.
		for s in _sites:
			var out_s := absf(wrapf(u - float(s["u"]), -PI, PI) * radius_m) - float(s["half_s"])
			var out_z := absf(z - float(s["z"])) - float(s["half_z"])
			var b := smoothstep(0.0, 1.0, clampf(1.0 - maxf(out_s, out_z) / SKIRT_M, 0.0, 1.0))
			if b > 0.0:
				h = lerpf(h, _town_height(s, wrapf(u - float(s["u"]), -PI, PI) * radius_m, z - float(s["z"])), b)
				town = maxf(town, b)
		heights[idx] = h - _hub_depression(u, z)
		urban[idx] = town


func _make_noise() -> void:
	_land = _noise(1, 1.0 / 6500.0, 3, FastNoiseLite.FRACTAL_FBM)
	_land.domain_warp_enabled = true
	_land.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	_land.domain_warp_amplitude = 900.0
	_land.domain_warp_frequency = 1.0 / 3800.0
	_land.domain_warp_fractal_type = FastNoiseLite.DOMAIN_WARP_FRACTAL_NONE
	_hills = _noise(2, 1.0 / 1500.0, 2, FastNoiseLite.FRACTAL_FBM)
	_ridges = _noise(3, 1.0 / 3200.0, 3, FastNoiseLite.FRACTAL_RIDGED)
	_ranges = _noise(4, 1.0 / 8000.0, 2, FastNoiseLite.FRACTAL_FBM)


func _noise(salt: int, freq: float, octaves: int, fractal: FastNoiseLite.FractalType) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = seed_value * 31 + salt
	n.frequency = freq
	n.fractal_type = fractal
	n.fractal_octaves = octaves
	return n


func _town_height(s: Dictionary, ds: float, dz: float) -> float:
	var ground: TownGround = s["ground"]
	return float(s["pad"]) if ground == null else ground.height(ds, dz)


## A terraced town has its edges on grid lines, so whole cells can be left out of the terrain under it.
func _cut_town(s: Dictionary) -> void:
	if s["ground"] == null:
		return
	var ci := roundi(fposmod(float(s["u"]), TAU) / TAU * float(U_SEGS))
	var cj := roundi(inverse_lerp(z0_m, z1_m, float(s["z"])) * float(Z_SEGS))
	var cells_s := roundi(float(s["half_s"]) / radius_m / TAU * float(U_SEGS))
	var cells_z := roundi(float(s["half_z"]) / (z_at(1) - z_at(0)))
	for j in range(cj - cells_z, cj + cells_z):
		for i in range(ci - cells_s, ci + cells_s):
			cut[j * U_SEGS + posmod(i, U_SEGS)] = 1


## Cut rivers and lakes into the land, at the water level the maps gave them. Banks are raised where they must be to
## hold the water in. Under a town a river runs in a culvert.
func carve_water(maps: StationLandMaps) -> void:
	for idx in heights.size():
		if urban[idx] > 0.0 or maps.is_sea(idx):
			continue
		var river := maps.is_river(idx)
		if not river and not maps.is_lake(idx):
			continue
		is_water[idx] = 1
		water[idx] = maps.filled[idx]
		var depth := clampf(3.5 + 0.35 * maps.flow_km2[idx], 4.0, 9.0) if river else 2.0
		heights[idx] = minf(heights[idx], water[idx] - depth)
	_open_corners(maps)
	for idx in heights.size():
		if is_water[idx] == 0:
			continue
		for nb in StationLandMaps.neighbours(idx):
			if is_water[nb] == 1:
				continue
			if maps.is_sea(nb) and heights[nb] <= SEA_M:
				water[nb] = SEA_M
				continue
			water[nb] = water[idx] if water[nb] < 0.0 else minf(water[nb], water[idx])
	for idx in heights.size():
		if water[idx] >= 0.0 and is_water[idx] == 0 and heights[idx] > SEA_M and urban[idx] == 0.0:
			heights[idx] = maxf(heights[idx], water[idx] + 1.2)


## Each cell is two triangles, and their shared edge is a dam to a river that crosses the cell the other way. Such a
## river is cut through the lower of the two corners it passes between.
func _open_corners(maps: StationLandMaps) -> void:
	for idx in heights.size():
		var next := maps.downstream[idx]
		if is_water[idx] == 0 or not maps.is_river(idx) or next < 0:
			continue
		var di := wrapi(next % U_SEGS - idx % U_SEGS, -1, 2)
		var dj := next / U_SEGS - idx / U_SEGS
		if di * dj >= 0:
			continue
		var a := idx - idx % U_SEGS + next % U_SEGS
		var b := next - next % U_SEGS + idx % U_SEGS
		if is_water[a] == 1 or is_water[b] == 1 or maps.is_sea(a) or maps.is_sea(b):
			continue
		var corner := a if heights[a] < heights[b] else b
		if urban[corner] > 0.0:
			continue
		is_water[corner] = 1
		water[corner] = 0.5 * (maps.filled[idx] + maps.filled[next])
		heights[corner] = minf(heights[corner], water[corner] - clampf(3.5 + 0.35 * maps.flow_km2[idx], 4.0, 9.0))


## The land before any town touches it.
func natural_height(u: float, z: float) -> float:
	var p := Vector3(cos(u) * radius_m, sin(u) * radius_m, z)
	var c := _land.get_noise_3dv(p) + 0.06
	var h: float
	if c <= 0.0:
		h = lerpf(SEA_M, SEABED_M, smoothstep(0.0, 0.30, -c))
	else:
		h = SEA_M + 42.0 * smoothstep(0.0, 0.16, c)
		var upland := smoothstep(0.10, 0.50, c)
		h += upland * (75.0 + 85.0 * _hills.get_noise_3dv(p))
		var ridge := clampf(_ridges.get_noise_3dv(p) * 0.5 + 0.5, 0.0, 1.0)
		h += upland * smoothstep(0.0, 0.40, _ranges.get_noise_3dv(p)) * ridge * ridge * 520.0
	var lift := _cap_lift(z)
	if lift > 0.0:
		# Mountain ring at each end: terraced crests where the ridge noise is high, smooth ones elsewhere
		var ridge_cap := clampf(_ridges.get_noise_3dv(p) * 0.5 + 0.5, 0.0, 1.0)
		var crest := 120.0 + 430.0 * ridge_cap * ridge_cap + 50.0 * _hills.get_noise_3dv(p)
		var terraced := floorf(crest / CAP_TERRACE_M) * CAP_TERRACE_M + 6.0
		crest = lerpf(crest, terraced, 0.5 * smoothstep(0.35, 0.85, ridge_cap))
		h = lerpf(h, maxf(h, crest), lift)
	# The fore end sinks into a shallow sea at the mouth of the funnel, so no cliff stands in front of the ships
	var rim := smoothstep(FUNNEL_RIM_Z0, FUNNEL_RIM_Z1, z)
	h = lerpf(h, RIM_M, rim)
	return clampf(h, SEABED_M, MAX_M)


## How much of the mountain ring applies at this z: 1 at the aft end and at the fore mountains, 0 across the middle
## and at the mouth. Promenade Bay (z about 4400 to 9600) and the towns (1900 m in from each end) sit outside it.
static func _cap_lift(z: float) -> float:
	var aft := 1.0 - smoothstep(AFT_RAMP_Z0, AFT_RAMP_Z1, z)
	var fore := smoothstep(FORE_RAMP_Z0, FORE_RAMP_Z1, z) * (1.0 - smoothstep(FORE_FALL_Z0, FORE_FALL_Z1, z))
	return maxf(aft, fore)


## Ease the land around a town toward its height, then cut its bay. ds and dz are metres from the town
## centre. rough (noise, -1 to 1) keeps the edges of both from being plain ovals and squares.
func _shape_site(h: float, ds: float, dz: float, rough: float, s: Dictionary) -> float:
	var out_s := maxf(0.0, absf(ds) - float(s["half_s"]))
	var out_z := maxf(0.0, absf(dz) - float(s["half_z"]))
	var shelf := float(s["shelf"])
	var out := maxf(0.0, sqrt(out_s * out_s + out_z * out_z) + rough * shelf * 0.24)
	if out < shelf:
		var ease := 1.0 - smoothstep(0.0, shelf, out)
		if not bool(s["raise_seabed"]):
			ease *= smoothstep(SEA_M - 1.0, SEA_M + 12.0, h)  # leave the shore where it is
		h = lerpf(h, _town_height(s, ds, dz), ease)
	var bay: Rect2 = s["bay"]
	if bay.has_area():
		var q := (Vector2(ds, dz) - bay.get_center()) / (bay.size * 0.5)
		var d := q.length() + rough * 0.30
		if d < 1.0:
			h = lerpf(h, 25.0, smoothstep(1.0, 0.35, d))
	return h


## Terrain sits a little under the plaza and pads so the straight mesh edges never poke through the deck.
func _hub_depression(u: float, z: float) -> float:
	if _sites.is_empty():
		return 0.0
	var ds := wrapf(u - float(_sites[0]["u"]), -PI, PI) * radius_m
	var dz := z - float(_sites[0]["z"])
	var dist := sqrt(ds * ds + dz * dz)
	return 1.8 * (1.0 - smoothstep(110.0, 138.0, dist))


func u_at(i: int) -> float:
	return TAU * float(i) / float(U_SEGS)


func z_at(j: int) -> float:
	return lerpf(z0_m, z1_m, float(j) / float(Z_SEGS))


func vertex_height(i: int, j: int) -> float:
	return heights[clampi(j, 0, Z_SEGS) * U_SEGS + posmod(i, U_SEGS)]


func vertex_urban(i: int, j: int) -> float:
	return urban[clampi(j, 0, Z_SEGS) * U_SEGS + posmod(i, U_SEGS)]


## Ground height at any point, measured on the flat triangle the terrain mesh draws there.
func height_at(u: float, z: float) -> float:
	return _on_triangle(u, z, heights)


## Surface of river, lake or sea at a point, or -1 over dry ground.
func water_at(u: float, z: float) -> float:
	var ground := _on_triangle(u, z, heights)
	var i := floori(fposmod(u, TAU) / TAU * float(U_SEGS))
	var j := floori(clampf(inverse_lerp(z0_m, z1_m, z), 0.0, 0.99999) * float(Z_SEGS))
	if has_sheet(i, j):
		var sheet := _on_triangle(u, z, water)
		if sheet > ground:
			return maxf(sheet, SEA_M)
	return SEA_M if ground < SEA_M else -1.0


## True for a cell that inland water is drawn in.
func has_sheet(i: int, j: int) -> bool:
	if cut[clampi(j, 0, Z_SEGS - 1) * U_SEGS + posmod(i, U_SEGS)] == 1:
		return false
	var any := false
	for c: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
		var idx := clampi(c.y, 0, Z_SEGS) * U_SEGS + posmod(c.x, U_SEGS)
		if water[idx] < 0.0:
			return false
		any = any or is_water[idx] == 1
	return any


func _on_triangle(u: float, z: float, from: PackedFloat32Array) -> float:
	var fu := fposmod(u, TAU) / TAU * float(U_SEGS)
	var fz := clampf(inverse_lerp(z0_m, z1_m, z), 0.0, 0.99999) * float(Z_SEGS)
	var i := floori(fu)
	var j := floori(fz)
	var a := vertex_pos(i, j, from)
	var c := vertex_pos(i + 1, j + 1, from)
	var b := vertex_pos(i + 1, j, from) if fu - float(i) >= fz - float(j) else vertex_pos(i, j + 1, from)
	# Where the line out from the axis at (u, z) meets the triangle's plane
	var n := (b - a).cross(c - a)
	var zc := clampf(z, z0_m, z1_m)
	return radius_m - (n.dot(a) - n.z * zc) / (n.x * cos(u) + n.y * sin(u))


## Drum coordinates of a vertex of the terrain mesh, or of the water sheet.
func vertex_pos(i: int, j: int, from := heights) -> Vector3:
	var u := u_at(posmod(i, U_SEGS))
	var r := radius_m - from[clampi(j, 0, Z_SEGS) * U_SEGS + posmod(i, U_SEGS)]
	return Vector3(r * cos(u), r * sin(u), z_at(j))
