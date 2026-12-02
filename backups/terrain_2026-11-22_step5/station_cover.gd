class_name StationCover
extends RefCounted
## Farms, woods and the trees in them, on the wild land of one station. The land is planned on the final heightmap
## (after towns, roads and rivers), so nothing is put on a road, a town, the water, the hub or the rail.
##
## Fields are rectangles of whole terrain cells, 1.5 to 3 km from a town, on flat land that is not beach, with a
## one-cell gap round each. They are painted by the ground shader from a land-cover texture (one texel per quarter of
## a cell), so the field rows line up with the ring. Trees are planned here too, as data, and NagaiCity turns them into
## its palm and mound MultiMeshes.
##
## Tree data is a flat PackedFloat32Array, STRIDE numbers per tree: u, z, ground height, scale, yaw, kind (0 palm,
## 1 mound), then the two custom values the palm and mound shaders read.

const STRIDE := 8
const RES := 4                      # texels per terrain cell in the land-cover texture
const SEA := StationHeightmap.SEA_M
const FIELD_MIN_M := 1500.0         # from the edge of the nearest town
const FIELD_MAX_M := 3000.0
const MAX_FIELDS := 170
const BEACH_M := 14.0               # ground this close above the sea is beach, not field
const TOWN_CLEAR_M := 220.0         # no fields or trees this close to a town's edge
const ROAD_CLEAR_M := 45.0          # beyond the road's half width
const RAIL_CLEAR_M := 40.0
const HUB_CLEAR_M := 450.0          # round Pad 0 and the hub
const ROUTE_CLEAR_M := 260.0        # strip either side of the flight route to Pad 0 along the axis
const WOOD_FLOOR_M := 12.0          # river banks: trees from this far out ...
const WOOD_RIVER_MAX_M := 170.0     # ... to this far
const WOOD_SLOPE_DEG := 20.0        # steep ground is left bare
const WOOD_CHANCE := 0.09           # per woodland cell (hills, rivers)
const RIVER_CHANCE := 0.12          # per cell along a river bank
const WOOD_NOISE_M := 900.0         # size of the clumps of woodland on the hills

var fields: Array[Dictionary] = []  # i, j (first cell), w, d (cells), code
var trees := PackedFloat32Array()

var _image: Image
var _texture: ImageTexture


## Plan the land. districts are the towns from StationSites.settle, roads from StationRoads.plan on the same heightmap.
static func plan(
	hm: StationHeightmap,
	roads: StationRoads,
	districts: Array[Dictionary],
	prom_u: float,
	prom_z_m: float,
	rail_corridor: PackedVector2Array,
	scale_factor: float
) -> StationCover:
	var cover := StationCover.new()
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var n := U * Z
	var R := hm.radius_m
	var cell_s := TAU * R / float(U)
	var cell_z := hm.z_at(1) - hm.z_at(0)
	var rng := RandomNumberGenerator.new()
	rng.seed = hm.seed_value * 131 + 977
	var maps := StationLandMaps.build(hm, hm.heights)

	# What must stay bare: roads, rail, towns, hub, the flight route, water
	var blocked := PackedByteArray()
	blocked.resize(n)
	blocked.fill(0)
	for link in roads.links:
		_block_line(blocked, hm, link["pts"], float(link["half_w"]) + ROAD_CLEAR_M)
	_block_line(blocked, hm, roads.ring["pts"], float(roads.ring["half_w"]) + ROAD_CLEAR_M)
	_block_line(blocked, hm, roads.axial["pts"], float(roads.axial["half_w"]) + ROAD_CLEAR_M)
	var rail_abs := PackedVector2Array()
	for c in rail_corridor:
		rail_abs.append(Vector2(c.x + prom_u * R, c.y + prom_z_m))
	_block_line(blocked, hm, rail_abs, RAIL_CLEAR_M)

	var town_dist := PackedFloat32Array()
	town_dist.resize(n)
	town_dist.fill(INF)
	for d in districts:
		var z_c := float(d["z"]) * scale_factor
		var half_s := float(d["u_half"]) * R
		var half_z := float(d["z_half"]) * scale_factor
		for j in Z:
			var z := hm.z_at(j) + 0.5 * cell_z
			for i in U:
				var idx := j * U + i
				var ds := wrapf(hm.u_at(i) + 0.5 * TAU / float(U) - float(d["u"]), -PI, PI) * R
				var out := Vector2(maxf(0.0, absf(ds) - half_s), maxf(0.0, absf(z - z_c) - half_z))
				var gap := out.length()
				town_dist[idx] = minf(town_dist[idx], gap)
				if gap < TOWN_CLEAR_M:
					blocked[idx] = 1
	_block_disc(blocked, hm, prom_u, prom_z_m, HUB_CLEAR_M)
	for j in Z:
		for i in U:
			var du := absf(wrapf(hm.u_at(i) + 0.5 * TAU / float(U) - prom_u, -PI, PI)) * R
			if du < ROUTE_CLEAR_M:
				blocked[j * U + i] = 1

	var wet := PackedByteArray()
	wet.resize(n)
	var cand := PackedByteArray()
	cand.resize(n)
	cand.fill(0)
	for idx in n:
		if hm.urban[idx] > 0.0:
			blocked[idx] = 1
		var is_wet := maps.is_sea(idx) or maps.is_lake(idx) or maps.is_river(idx) or hm.water[idx] >= 0.0
		wet[idx] = 1 if is_wet else 0
		if is_wet:
			blocked[idx] = 1
		if blocked[idx] == 1 or hm.heights[idx] < SEA + BEACH_M:
			continue
		if maps.slope_deg[idx] < StationLandMaps.FLAT_DEG and town_dist[idx] >= FIELD_MIN_M and town_dist[idx] <= FIELD_MAX_M:
			cand[idx] = 1

	# Fields: greedy rectangles of cells, nearest water first, each with a one-cell gap round it
	var reserved := PackedByteArray()
	reserved.resize(n)
	reserved.fill(0)
	var code := PackedByteArray()
	code.resize(n)
	code.fill(0)
	var order: Array = []
	for idx in n:
		if cand[idx] == 1:
			order.append(Vector2(maps.water_m[idx] + rng.randf() * 1200.0, idx))
	order.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	for entry: Vector2 in order:
		if cover.fields.size() >= MAX_FIELDS:
			break
		var seed_idx := int(entry.y)
		if reserved[seed_idx] == 1:
			continue
		var i0 := seed_idx % U
		var j0 := seed_idx / U
		var placed := false
		for attempt in 3:
			var w := rng.randi_range(2, 4)
			var d := rng.randi_range(1, 3)
			if _rect_free(cand, reserved, U, Z, i0, j0, w, d):
				var crop := _pick_crop(rng)
				for j in range(j0, j0 + d):
					for i in range(i0, i0 + w):
						code[j * U + posmod(i, U)] = crop
				for j in range(j0 - 1, j0 + d + 1):
					for i in range(i0 - 1, i0 + w + 1):
						if j >= 0 and j < Z:
							reserved[j * U + posmod(i, U)] = 1
				cover.fields.append({"i": i0, "j": j0, "w": w, "d": d, "code": crop})
				placed = true
				break
		if not placed:
			continue

	# Woodland on the hills in clumps, and a line of trees along the river banks
	var wood_noise := FastNoiseLite.new()
	wood_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	wood_noise.seed = hm.seed_value * 31 + 77
	wood_noise.frequency = 1.0 / WOOD_NOISE_M
	wood_noise.fractal_octaves = 2
	var tree_rng := RandomNumberGenerator.new()
	tree_rng.seed = hm.seed_value * 17 + 3
	for j in Z:
		for i in U:
			var idx := j * U + i
			if blocked[idx] == 1 or reserved[idx] == 1 or code[idx] != 0 or wet[idx] == 1:
				continue
			var u := hm.u_at(i)
			var slope := maps.slope_deg[idx]
			var river := maps.water_m[idx] >= WOOD_FLOOR_M and maps.water_m[idx] <= WOOD_RIVER_MAX_M and slope < WOOD_SLOPE_DEG
			var hill := slope >= StationLandMaps.FLAT_DEG and slope < WOOD_SLOPE_DEG and wood_noise.get_noise_3d(cos(u) * R, sin(u) * R, hm.z_at(j)) > 0.0
			if not river and not hill:
				continue
			var chance := RIVER_CHANCE if river else WOOD_CHANCE
			if tree_rng.randf() > chance:
				continue
			for k in tree_rng.randi_range(1, 2):
				cover._add_tree(hm, tree_rng, i, j, hill and not river)
	cover._paint(hm, code)
	return cover


static func _pick_crop(rng: RandomNumberGenerator) -> int:
	var r := rng.randf()
	if r < 0.35:
		return 1  # wheat
	if r < 0.55:
		return 2  # barley
	if r < 0.80:
		return 3  # maize
	return 4      # ploughed


static func _rect_free(cand: PackedByteArray, reserved: PackedByteArray, U: int, Z: int, i0: int, j0: int, w: int, d: int) -> bool:
	if j0 < 0 or j0 + d > Z:
		return false
	for j in range(j0, j0 + d):
		for i in range(i0, i0 + w):
			var idx := j * U + posmod(i, U)
			if cand[idx] == 0 or reserved[idx] == 1:
				return false
	return true


## Mark every cell within clear_m of these (s, z) points, metres from the ring's zero and the drum's z0.
static func _block_line(blocked: PackedByteArray, hm: StationHeightmap, pts: PackedVector2Array, clear_m: float) -> void:
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var cell_s := TAU * hm.radius_m / float(U)
	var cell_z := hm.z_at(1) - hm.z_at(0)
	var ri := ceili(clear_m / cell_s)
	var rj := ceili(clear_m / cell_z)
	for p in pts:
		var i0 := posmod(floori(p.x / hm.radius_m / TAU * float(U)), U)
		var j0 := clampi(floori(inverse_lerp(hm.z0_m, hm.z1_m, p.y) * float(Z)), 0, Z - 1)
		for dj in range(-rj, rj + 1):
			var j := j0 + dj
			if j < 0 or j >= Z:
				continue
			for di in range(-ri, ri + 1):
				blocked[j * U + posmod(i0 + di, U)] = 1


static func _block_disc(blocked: PackedByteArray, hm: StationHeightmap, u: float, z: float, r_m: float) -> void:
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var cell_s := TAU * hm.radius_m / float(U)
	var cell_z := hm.z_at(1) - hm.z_at(0)
	for j in Z:
		for i in U:
			var ds := wrapf(hm.u_at(i) + 0.5 * TAU / float(U) - u, -PI, PI) * hm.radius_m
			var dz := hm.z_at(j) + 0.5 * cell_z - z
			if Vector2(ds, dz).length() < r_m:
				blocked[j * U + i] = 1


func _add_tree(hm: StationHeightmap, rng: RandomNumberGenerator, i: int, j: int, hill: bool) -> void:
	var U := StationHeightmap.U_SEGS
	var u := hm.u_at(i) + rng.randf() * TAU / float(U)
	var z := hm.z_at(j) + rng.randf() * (hm.z_at(1) - hm.z_at(0))
	if hm.water_at(u, z) >= 0.0:
		return  # a tree never stands in a river or lake
	var ground := hm.height_at(u, z)
	var kind := 1.0 if hill and rng.randf() < 0.35 else 0.0
	var variant := 0.0
	var tint := rng.randf()
	if kind > 0.5:
		variant = float(rng.randi_range(0, 2))
	else:
		variant = 3.0 if rng.randf() < 0.6 else 1.0
	var scale := rng.randf_range(0.95, 1.3) if kind < 0.5 else rng.randf_range(0.8, 1.5)
	trees.append_array(PackedFloat32Array([u, z, ground, scale, rng.randf() * TAU, kind, variant, tint]))


## One byte per terrain cell: its land cover code, written out to a texture the ground shader reads.
func _paint(hm: StationHeightmap, code: PackedByteArray) -> void:
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var w := U * RES
	var h := Z * RES
	var data := PackedByteArray()
	data.resize(w * h)
	for y in h:
		var row := (y / RES) * U
		for x in w:
			data[y * w + x] = code[row + x / RES]
	_image = Image.create_from_data(w, h, false, Image.FORMAT_R8, data)


## Give the terrain and the terraced lawns the land-cover texture, so the ground shader paints fields and woods.
func apply_to(parent: Node3D, hm: StationHeightmap) -> void:
	if _texture == null:
		_texture = ImageTexture.create_from_image(_image)
	for node_name in ["NagaiTerrain", "NagaiTerraces"]:
		var node := parent.find_child(node_name, false, false) as MeshInstance3D
		if node == null or not (node.material_override is ShaderMaterial):
			continue
		var mat := node.material_override as ShaderMaterial
		mat.set_shader_parameter("cover_tex", _texture)
		mat.set_shader_parameter("has_cover", true)
		mat.set_shader_parameter("z0_m", hm.z0_m)
		mat.set_shader_parameter("z1_m", hm.z1_m)
		mat.set_shader_parameter("sea_m", SEA)


func tree_count() -> int:
	return trees.size() / STRIDE


func texture() -> ImageTexture:
	if _texture == null:
		_texture = ImageTexture.create_from_image(_image)
	return _texture
