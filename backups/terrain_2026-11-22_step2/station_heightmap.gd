class_name StationHeightmap
extends RefCounted
## The land inside one station, baked once. The terrain mesh and ship collision both read this copy, so a ship
## always meets the ground it can see.
##
## Heights are metres inward from the floor radius. Noise is sampled in 3D on the cylinder wall, so there is no seam
## around the ring. The sea is level at a constant radius.

const U_SEGS := 256
const Z_SEGS := 192
const SEA_M := 110.0
const SEABED_M := 15.0
## Ship collision skips the ground check above 960 m (StationFlightVolume.GROUND_CHECK_R), so peaks stay under it.
const MAX_M := 800.0
## Land this far around a town eases toward the height of the town.
const SHELF_M := 1100.0
const SKIRT_M := 160.0

var radius_m := 0.0
var z0_m := 0.0
var z1_m := 0.0
var seed_value := 0
var heights := PackedFloat32Array()  # U_SEGS per row, Z_SEGS + 1 rows
var natural := PackedFloat32Array()  # the same land before any town, for choosing where towns go
var urban := PackedFloat32Array()    # 1 on a town pad, 0 in the wild

var _sites: Array[Dictionary] = []
var _land: FastNoiseLite
var _hills: FastNoiseLite
var _ridges: FastNoiseLite
var _ranges: FastNoiseLite


static func bake(p_radius_m: float, p_z0_m: float, p_z1_m: float, p_seed: int, districts: Array[Dictionary], scale_factor: float) -> StationHeightmap:
	var hm := StationHeightmap.new()
	hm.radius_m = p_radius_m
	hm.z0_m = p_z0_m
	hm.z1_m = p_z1_m
	hm.seed_value = p_seed
	for d in districts:
		var pad_m := float(d["pad_h"]) * scale_factor
		hm._sites.append({
			"u": float(d["u"]),
			"z": float(d["z"]) * scale_factor,
			"half_s": float(d["u_half"]) * p_radius_m,
			"half_z": float(d["z_half"]) * scale_factor,
			"pad": pad_m,
			"bay": d.get("bay", Rect2()),
		})
	hm._make_noise()
	hm._bake()
	return hm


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


func _bake() -> void:
	heights.resize(U_SEGS * (Z_SEGS + 1))
	natural.resize(heights.size())
	urban.resize(heights.size())
	for j in Z_SEGS + 1:
		var z := z_at(j)
		for i in U_SEGS:
			var u := u_at(i)
			var h := natural_height(u, z)
			natural[j * U_SEGS + i] = h
			var rough := _hills.get_noise_3d(cos(u) * radius_m, sin(u) * radius_m, z)
			var town := 0.0
			for s in _sites:
				var ds := wrapf(u - float(s["u"]), -PI, PI) * radius_m
				var dz := z - float(s["z"])
				h = _shape_site(h, ds, dz, rough, s)
			# Pads go on last, so no site's shelf or bay can cut into another town.
			for s in _sites:
				var out_s := absf(wrapf(u - float(s["u"]), -PI, PI) * radius_m) - float(s["half_s"])
				var out_z := absf(z - float(s["z"])) - float(s["half_z"])
				var b := smoothstep(0.0, 1.0, clampf(1.0 - maxf(out_s, out_z) / SKIRT_M, 0.0, 1.0))
				h = lerpf(h, float(s["pad"]), b)
				town = maxf(town, b)
			h -= _hub_depression(u, z)
			var idx := j * U_SEGS + i
			heights[idx] = h
			urban[idx] = town


## The land before any town touches it.
func natural_height(u: float, z: float) -> float:
	var p := Vector3(cos(u) * radius_m, sin(u) * radius_m, z)
	var c := _land.get_noise_3dv(p) + 0.06
	if c <= 0.0:
		return lerpf(SEA_M, SEABED_M, smoothstep(0.0, 0.30, -c))
	var h := SEA_M + 42.0 * smoothstep(0.0, 0.16, c)
	var upland := smoothstep(0.10, 0.50, c)
	h += upland * (75.0 + 85.0 * _hills.get_noise_3dv(p))
	var ridge := clampf(_ridges.get_noise_3dv(p) * 0.5 + 0.5, 0.0, 1.0)
	h += upland * smoothstep(0.0, 0.40, _ranges.get_noise_3dv(p)) * ridge * ridge * 520.0
	return clampf(h, SEABED_M, MAX_M)


## Ease the land around a town toward its height, then cut its bay. ds and dz are metres from the town
## centre. rough (noise, -1 to 1) keeps the edges of both from being plain ovals and squares.
func _shape_site(h: float, ds: float, dz: float, rough: float, s: Dictionary) -> float:
	var out_s := maxf(0.0, absf(ds) - float(s["half_s"]))
	var out_z := maxf(0.0, absf(dz) - float(s["half_z"]))
	var out := maxf(0.0, sqrt(out_s * out_s + out_z * out_z) + rough * 260.0)
	if out < SHELF_M:
		h = lerpf(h, float(s["pad"]), 1.0 - smoothstep(0.0, SHELF_M, out))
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
	var fu := fposmod(u, TAU) / TAU * float(U_SEGS)
	var fz := clampf(inverse_lerp(z0_m, z1_m, z), 0.0, 0.99999) * float(Z_SEGS)
	var i := floori(fu)
	var j := floori(fz)
	var a := vertex_pos(i, j)
	var c := vertex_pos(i + 1, j + 1)
	var b := vertex_pos(i + 1, j) if fu - float(i) >= fz - float(j) else vertex_pos(i, j + 1)
	# Where the line out from the axis at (u, z) meets the triangle's plane
	var n := (b - a).cross(c - a)
	var zc := clampf(z, z0_m, z1_m)
	return radius_m - (n.dot(a) - n.z * zc) / (n.x * cos(u) + n.y * sin(u))


## Drum coordinates of a vertex of the terrain mesh.
func vertex_pos(i: int, j: int) -> Vector3:
	var u := u_at(posmod(i, U_SEGS))
	var r := radius_m - vertex_height(i, j)
	return Vector3(r * cos(u), r * sin(u), z_at(j))
