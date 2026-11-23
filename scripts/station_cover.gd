class_name StationCover
extends RefCounted
## Farms, woods and the trees in them, on the wild land of one station. Planned on the final heightmap (after towns,
## roads and rivers), so nothing is put on a road, a town, the water, the hub or the rail.
##
## The land is planned on a finer grid than the terrain: each terrain cell is RES x RES texels (about 22 m by 33 m).
## Fields are rectangles of texels that touch their neighbours; the shader draws a hedge line on each edge. Woods are
## painted on hills and river banks with ragged edges. Both go into one RGBA texture the ground shader reads:
##   R  land cover: 0 bare, 1 wheat, 2 barley, 3 maize, 4 ploughed, 6 woodland
##   G  hedges: bit 0 = a line on the texel's left edge, bit 1 = one on its lower edge; value / 255
##   B  field shade, 0 to 255, one value per field
##
## Trees are planned here as data, and NagaiCity turns them into its palm and mound MultiMeshes. Only trees keep clear of
## the flight route between Pad 0 and the fore end. Tree data is a flat PackedFloat32Array, STRIDE numbers per tree: u, z,
## ground height, scale, yaw, kind (0 palm, 1 mound), then the two custom values the shaders read.

const STRIDE := 8
const RES := 4                       # texels per terrain cell, each way
const SEA := StationHeightmap.SEA_M
const FIELD_MIN_M := 1500.0          # fields are planned first 1.5 to 3.2 km from the edge of a town ...
const FIELD_MAX_M := 3200.0          # ... then anywhere else flat: the band alone has only 10 to 19 km2 of flat land
const FIELD_SLOPE_DEG := 6.0         # checked at all four corners of every cell a field uses
const NEAR_WATER_M := 600.0          # fields are planned from the water outward
const FIELD_W := [4, 14]             # texels across, spinward
const FIELD_D := [4, 10]             # texels deep, along the axis
const BEACH_M := 14.0                # ground this close above the sea is beach, not field
const TOWN_CLEAR_M := 220.0          # no fields or trees this close to a town's edge
const ROAD_CLEAR_M := 45.0           # beyond the road's half width
const NEAR_ROAD_M := 300.0           # trees may stand this far from a road, but not on it
const NEAR_TOWN_M := 2200.0          # and within this far of a town
const RAIL_CLEAR_M := 40.0
const HUB_CLEAR_M := 450.0           # round Pad 0 and the hub
const ROUTE_CLEAR_M := 260.0         # trees only: a strip along the flight route, from Pad 0 to the fore end
const WOOD_FLOOR_M := 12.0           # river banks: woods from this far out ...
const WOOD_RIVER_MAX_M := 170.0      # ... to this far
const WOOD_SLOPE_DEG := 20.0         # steep ground is left bare
const WOOD_HILL_DEG := 6.0
const WOOD_NOISE_M := 900.0          # size of the clumps of woodland on the hills
const TREES := 3000
const WATER_SEARCH_M := 700.0        # fields look this far for water (NEAR_WATER_M is 600), woods for river banks
const PALM_SHARE := 0.7
const SPRAWL_OUT_M := 1700.0         # suburbs spread this far past a town's edge, thinning out toward it
const SPRAWL_SLOPE_DEG := 8.0        # houses sit on gentle ground only
const SPRAWL_WATER_M := 40.0         # no houses this close to water
const SPRAWL_NEAR_CHANCE := 0.9      # share of cells that are built up next to a town ...
const SPRAWL_FAR_CHANCE := 0.12      # ... and at the outer edge
const SPRAWL_SLOT_CHANCE := 0.7      # share of the four house slots in a built-up cell that get a house
const HOUSE_STRIDE := 8              # per house: u0, u1 (radians), z0, z1 (m), ground (m), height (m), id, palette
const HOUSE_PALETTE_WALL := [Color(0.93, 0.90, 0.82), Color(0.86, 0.78, 0.62), Color(0.82, 0.87, 0.90), Color(0.78, 0.52, 0.40)]
const HOUSE_PALETTE_ROOF := [Color(0.32, 0.34, 0.38), Color(0.42, 0.26, 0.20), Color(0.30, 0.22, 0.20), Color(0.36, 0.40, 0.44)]

var fields: Array[Dictionary] = []   # i, j (first texel), w, d (texels), code, shade
var farm_km2 := 0.0
var candidate_km2 := 0.0           # flat land a field may use, before packing, for the report
var wood_km2 := 0.0
var sprawl_km2 := 0.0              # built-up suburban ground, gardens and houses
var houses := PackedFloat32Array()   # HOUSE_STRIDE numbers per house, see the const above
var trees := PackedFloat32Array()
var timings := {}                    # microseconds per stage, for the load-time report

var _image: Image
var _texture: ImageTexture
var _wood_image: Image       # one byte per terrain cell: how wooded it is. The shader smooths it and frays the edge.


## Plan the land. districts are the towns from StationSites.settle, roads from StationRoads.plan on the same heightmap,
## rail_corridor the rail line from StationRail.plan (metres: s from Pad 0 round the ring, z minus Pad 0's z).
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
	var t_start := Time.get_ticks_usec()
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var R := hm.radius_m
	var n := U * Z
	var W := U * RES
	var H := Z * RES
	var rng := RandomNumberGenerator.new()
	rng.seed = hm.seed_value * 131 + 977

	var terrain := _light_terrain(hm)
	var vslope: PackedFloat32Array = terrain["slope"]
	var vwater: PackedFloat32Array = terrain["water_m"]
	var vwet: PackedByteArray = terrain["wet"]
	cover.timings["terrain"] = Time.get_ticks_usec() - t_start
	var t_cells := Time.get_ticks_usec()

	# Per cell: steepest corner, nearest water, and whether any corner is water or beach
	var cell_slope := PackedFloat32Array()
	var cell_water_m := PackedFloat32Array()
	var cell_wet := PackedByteArray()
	var cell_beach := PackedByteArray()
	cell_slope.resize(n)
	cell_water_m.resize(n)
	cell_wet.resize(n)
	cell_beach.resize(n)
	for j in Z:
		for i in U:
			var corners := [j * U + i, j * U + posmod(i + 1, U), (j + 1) * U + posmod(i + 1, U), (j + 1) * U + i]
			var steep := 0.0
			var near := INF
			var wet := false
			var low := INF
			for v: int in corners:
				steep = maxf(steep, vslope[v])
				near = minf(near, vwater[v])
				low = minf(low, hm.heights[v])
				wet = wet or vwet[v] == 1
			var idx := j * U + i
			cell_slope[idx] = steep
			cell_water_m[idx] = near
			cell_wet[idx] = 1 if wet else 0
			cell_beach[idx] = 1 if low < SEA + BEACH_M else 0

	# What must stay bare: roads, rail, towns, the hub, urban ground and water
	var blocked := PackedByteArray()
	blocked.resize(n)
	blocked.fill(0)
	var near_road := PackedByteArray()
	near_road.resize(n)
	near_road.fill(0)
	var road_lines: Array[Dictionary] = []
	road_lines.append_array(roads.links)
	road_lines.append(roads.ring)
	road_lines.append(roads.axial)
	for road in road_lines:
		_block_line(blocked, hm, road["pts"], float(road["half_w"]) + ROAD_CLEAR_M)
		_flag_near(near_road, hm, road["pts"], float(road["half_w"]) + NEAR_ROAD_M)
	var rail_abs := PackedVector2Array()
	for c in rail_corridor:
		rail_abs.append(Vector2(c.x + prom_u * R, c.y + prom_z_m))
	_block_line(blocked, hm, rail_abs, RAIL_CLEAR_M)
	var town_dist := PackedFloat32Array()
	town_dist.resize(n)
	town_dist.fill(INF)
	var cell_z := hm.z_at(1) - hm.z_at(0)
	for d in districts:
		var z_c := float(d["z"]) * scale_factor
		var half_s := float(d["u_half"]) * R
		var half_z := float(d["z_half"]) * scale_factor
		for j in Z:
			var z := hm.z_at(j) + 0.5 * cell_z
			for i in U:
				var idx := j * U + i
				var ds := wrapf(hm.u_at(i) + 0.5 * TAU / float(U) - float(d["u"]), -PI, PI) * R
				var gap := Vector2(maxf(0.0, absf(ds) - half_s), maxf(0.0, absf(z - z_c) - half_z)).length()
				town_dist[idx] = minf(town_dist[idx], gap)
				if gap < TOWN_CLEAR_M:
					blocked[idx] = 1
	for idx in n:
		if hm.urban[idx] > 0.0 or cell_wet[idx] == 1:
			blocked[idx] = 1
	_block_disc(blocked, hm, prom_u, prom_z_m, HUB_CLEAR_M)
	cover.timings["cells"] = Time.get_ticks_usec() - t_cells
	var t_fields := Time.get_ticks_usec()

	# Cells a field may use, and cells a wood may use (hills, or a river bank)
	var field_ok := PackedByteArray()
	field_ok.resize(n)
	field_ok.fill(0)
	var wood_ok := PackedByteArray()
	wood_ok.resize(n)
	wood_ok.fill(0)
	var wood_noise := FastNoiseLite.new()
	wood_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	wood_noise.seed = hm.seed_value * 31 + 77
	wood_noise.frequency = 1.0 / WOOD_NOISE_M
	wood_noise.fractal_octaves = 2
	var wood_val := PackedFloat32Array()
	wood_val.resize(n)
	var tiers: Array = [[], [], [], []]
	# Suburbs: built-up cells round each town, thinning out with distance, planned before fields so farms keep off them
	var sprawl := PackedByteArray()
	sprawl.resize(n)
	sprawl.fill(0)
	var sprawl_rng := RandomNumberGenerator.new()
	sprawl_rng.seed = hm.seed_value * 53 + 11
	var sprawl_cells := 0
	for j in Z:
		for i in U:
			var idx := j * U + i
			if blocked[idx] == 1 or cell_beach[idx] == 1:
				continue
			var u := hm.u_at(i) + 0.5 * TAU / float(U)
			var z := hm.z_at(j) + 0.5 * cell_z
			var steep := cell_slope[idx]
			wood_val[idx] = wood_noise.get_noise_3d(cos(u) * R, sin(u) * R, z)
			var town_gap := town_dist[idx]
			if town_gap < SPRAWL_OUT_M and steep < SPRAWL_SLOPE_DEG and cell_water_m[idx] >= SPRAWL_WATER_M:
				var t := clampf((town_gap - TOWN_CLEAR_M) / (SPRAWL_OUT_M - TOWN_CLEAR_M), 0.0, 1.0)
				if sprawl_rng.randf() < lerpf(SPRAWL_NEAR_CHANCE, SPRAWL_FAR_CHANCE, t):
					sprawl[idx] = 1
					sprawl_cells += 1
					continue
			if steep < FIELD_SLOPE_DEG:
				field_ok[idx] = 1
				# Planned in tiers: 1.5 to 3.2 km from a town and by the water first, then the rest
				var band := town_dist[idx] >= FIELD_MIN_M and town_dist[idx] <= FIELD_MAX_M
				var tier := (0 if band else 2) + (0 if cell_water_m[idx] < NEAR_WATER_M else 1)
				tiers[tier].append(idx)
			var hill := steep >= WOOD_HILL_DEG and steep < WOOD_SLOPE_DEG
			var river := cell_water_m[idx] >= WOOD_FLOOR_M and cell_water_m[idx] <= WOOD_RIVER_MAX_M and steep < WOOD_SLOPE_DEG
			if hill or river:
				wood_ok[idx] = 1

	# Fields: rectangles of texels, planned from the water outward, each one touching its neighbours
	var owner := PackedInt32Array()
	owner.resize(W * H)
	owner.fill(-1)
	for order: Array in tiers:
		for idx: int in order:
			var ci := idx % U
			var cj := idx / U
			for ty in RES:
				for tx in RES:
					var x := ci * RES + tx
					var y := cj * RES + ty
					if owner[y * W + x] != -1:
						continue
					var w0 := rng.randi_range(FIELD_W[0], FIELD_W[1])
					var d0 := rng.randi_range(FIELD_D[0], FIELD_D[1])
					var tries := [Vector2i(w0, d0), Vector2i(w0, maxi(2, d0 / 2)), Vector2i(maxi(2, w0 / 2), d0), Vector2i(3, 3), Vector2i(2, 2)]
					for size: Vector2i in tries:
						if _texels_free(owner, field_ok, U, W, H, x, y, size.x, size.y):
							var f := cover.fields.size()
							for dy in size.y:
								for dx in size.x:
									owner[(y + dy) * W + posmod(x + dx, W)] = f
							cover.fields.append({"i": x, "j": y, "w": size.x, "d": size.y, "code": _pick_crop(rng), "shade": rng.randi_range(0, 255)})
							break

	# How wooded each cell is: clumps on the hills, a steady fringe along the banks, nothing anywhere else
	var wood_data := PackedByteArray()
	wood_data.resize(n)
	wood_data.fill(0)
	for idx in n:
		if wood_ok[idx] == 0:
			continue
		var bank := cell_water_m[idx] >= WOOD_FLOOR_M and cell_water_m[idx] <= WOOD_RIVER_MAX_M
		wood_data[idx] = roundi(255.0 * (0.72 if bank else clampf(0.48 + 1.8 * wood_val[idx], 0.0, 1.0)))
	cover._wood_image = Image.create_from_data(U, Z, false, Image.FORMAT_R8, wood_data)

	# Pack the texture: crop codes, woods where no field is, hedges on field edges
	var data := PackedByteArray()
	data.resize(W * H * 4)
	var wood_texels := 0
	var field_texels := 0
	var wood_flag := PackedByteArray()
	wood_flag.resize(W * H)
	wood_flag.fill(0)
	for y in H:
		var cj := y / RES
		for x in W:
			var t := y * W + x
			var idx := cj * U + x / RES
			var f := owner[t]
			var code := 0
			var shade := 128
			if f >= 0:
				code = cover.fields[f]["code"]
				shade = cover.fields[f]["shade"]
				field_texels += 1
			elif sprawl[idx] == 1:
				code = 5
			elif wood_ok[idx] == 1:
				if wood_data[idx] > 128:
					code = 6
					wood_flag[t] = 1
					wood_texels += 1
			var edges := 0
			var left := owner[y * W + posmod(x - 1, W)]
			if left != f and (f >= 0 or left >= 0):
				edges |= 1
			if y > 0:
				var below := owner[(y - 1) * W + x]
				if below != f and (f >= 0 or below >= 0):
					edges |= 2
			data[t * 4] = code
			data[t * 4 + 1] = edges
			data[t * 4 + 2] = shade
			data[t * 4 + 3] = 255
	var cand_cells := 0
	for idx in n:
		cand_cells += field_ok[idx]
	cover.candidate_km2 = float(cand_cells) * float(RES * RES) * _texel_km2(hm)
	cover.farm_km2 = float(field_texels) * _texel_km2(hm)
	cover.wood_km2 = float(wood_texels) * _texel_km2(hm)
	cover.sprawl_km2 = float(sprawl_cells) * float(RES * RES) * _texel_km2(hm)
	cover._image = Image.create_from_data(W, H, false, Image.FORMAT_RGBA8, data)
	cover.timings["fields_and_woods"] = Time.get_ticks_usec() - t_fields
	var t_houses := Time.get_ticks_usec()
	cover._plan_houses(hm, hm.seed_value * 67 + 5, sprawl, prom_u, prom_z_m)
	cover.timings["houses"] = Time.get_ticks_usec() - t_houses
	var t_trees := Time.get_ticks_usec()

	# Trees: in painted woods near towns and roads, never on the flight route from Pad 0 to the fore end
	var eligible: Array[int] = []
	for t in W * H:
		if wood_flag[t] == 0:
			continue
		var idx := (t / W) / RES * U + (t % W) / RES
		if blocked[idx] == 0 and (town_dist[idx] < NEAR_TOWN_M or near_road[idx] == 1):
			eligible.append(t)
	var tree_rng := RandomNumberGenerator.new()
	tree_rng.seed = hm.seed_value * 17 + 3
	var accept := clampf(float(TREES) / maxf(1.0, float(eligible.size())), 0.0, 0.95)
	var z_span := hm.z1_m - hm.z0_m
	for t in eligible:
		if cover.tree_count() >= TREES:
			break
		if tree_rng.randf() > accept:
			continue
		var u := (float(t % W) + tree_rng.randf()) / float(W) * TAU
		var z := hm.z0_m + (float(t / W) + tree_rng.randf()) / float(H) * z_span
		if z >= prom_z_m and z <= hm.z1_m and absf(wrapf(u - prom_u, -PI, PI)) * R < ROUTE_CLEAR_M:
			continue
		if hm.water_at(u, z) >= 0.0:
			continue
		cover._add_tree(hm, tree_rng, u, z)
	cover.timings["trees"] = Time.get_ticks_usec() - t_trees
	cover.timings["total"] = Time.get_ticks_usec() - t_start
	return cover


## What the planner needs of the land, cheaper than StationLandMaps: slope in degrees at each vertex, the distance to
## water (sea, or a river or lake cut into the land) up to WATER_SEARCH_M, and whether a vertex is water. The carved
## water is hm.is_water, so the rivers and lakes are the same ones the terrain shows.
static func _light_terrain(hm: StationHeightmap) -> Dictionary:
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var rows := Z + 1
	var n := U * rows
	var cell_z := hm.z_at(1) - hm.z_at(0)
	var h := hm.heights
	var slope := PackedFloat32Array()
	slope.resize(n)
	var wet := PackedByteArray()
	wet.resize(n)
	var water_m := PackedFloat32Array()
	water_m.resize(n)
	water_m.fill(INF)
	var queue := PackedInt32Array()
	for idx in n:
		var i := idx % U
		var left := idx - i + posmod(i - 1, U)
		var right := idx - i + posmod(i + 1, U)
		var lo := maxi(idx - U, i)
		var hi := mini(idx + U, U * (rows - 1) + i)
		var cell_s := TAU / float(U) * (hm.radius_m - h[idx])
		var rise_s := (h[right] - h[left]) / (2.0 * cell_s)
		var rise_z := (h[hi] - h[lo]) / (cell_z * float((hi - lo) / U))
		slope[idx] = rad_to_deg(atan(sqrt(rise_s * rise_s + rise_z * rise_z)))
		var is_wet := h[idx] <= SEA or hm.is_water[idx] == 1 or hm.water[idx] >= 0.0
		wet[idx] = 1 if is_wet else 0
		if is_wet:
			water_m[idx] = 0.0
			queue.append(idx)
	# Breadth-first from the water, out to the search radius, so every point gets its nearest-water distance
	var read := 0
	while read < queue.size():
		var idx := queue[read]
		read += 1
		var i := idx % U
		var row := idx / U
		var step_s := TAU / float(U) * (hm.radius_m - h[idx])
		for nb in StationLandMaps.neighbours(idx):
			var ds := 0.0 if nb % U == i else step_s
			var dz := 0.0 if nb / U == row else cell_z
			var d := water_m[idx] + sqrt(ds * ds + dz * dz)
			if d < water_m[nb] and d <= WATER_SEARCH_M:
				water_m[nb] = d
				queue.append(nb)
	return {"slope": slope, "wet": wet, "water_m": water_m}


static func _pick_crop(rng: RandomNumberGenerator) -> int:
	var r := rng.randf()
	if r < 0.35:
		return 1  # wheat
	if r < 0.55:
		return 2  # barley
	if r < 0.80:
		return 3  # maize
	return 4      # ploughed


## True when every texel of the w by d rectangle at (x, y) is unowned and lies on ground a field may use.
static func _texels_free(owner: PackedInt32Array, field_ok: PackedByteArray, U: int, W: int, H: int, x: int, y: int, w: int, d: int) -> bool:
	if y < 0 or y + d > H:
		return false
	for dy in d:
		for dx in w:
			var xx := posmod(x + dx, W)
			var yy := y + dy
			if owner[yy * W + xx] != -1 or field_ok[(yy / RES) * U + xx / RES] == 0:
				return false
	return true


static func _texel_km2(hm: StationHeightmap) -> float:
	var cell_s := TAU * hm.radius_m / float(StationHeightmap.U_SEGS)
	var cell_z := hm.z_at(1) - hm.z_at(0)
	return cell_s / float(RES) * cell_z / float(RES) / 1.0e6


## Mark every cell within clear_m of these (s, z) points, metres round the ring and along the axis.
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


## Flag the cells whose centre is within radius_m of these (s, z) points. Exact, unlike the box in _block_line, so a
## tree on a flagged cell is never far beyond the radius.
static func _flag_near(flags: PackedByteArray, hm: StationHeightmap, pts: PackedVector2Array, radius_m: float) -> void:
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var cell_s := TAU * hm.radius_m / float(U)
	var cell_z := hm.z_at(1) - hm.z_at(0)
	var ri := ceili(radius_m / cell_s)
	var rj := ceili(radius_m / cell_z)
	for p in pts:
		var i0 := posmod(floori(p.x / hm.radius_m / TAU * float(U)), U)
		var j0 := clampi(floori(inverse_lerp(hm.z0_m, hm.z1_m, p.y) * float(Z)), 0, Z - 1)
		for dj in range(-rj, rj + 1):
			var j := j0 + dj
			if j < 0 or j >= Z:
				continue
			var zc := hm.z_at(j) + 0.5 * cell_z
			for di in range(-ri, ri + 1):
				var i := posmod(i0 + di, U)
				var sc := (float(i0 + di) + 0.5) * cell_s
				if Vector2(sc, zc).distance_to(p) <= radius_m:
					flags[j * U + i] = 1


static func _block_disc(blocked: PackedByteArray, hm: StationHeightmap, u: float, z: float, r_m: float) -> void:
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var cell_z := hm.z_at(1) - hm.z_at(0)
	for j in Z:
		for i in U:
			var ds := wrapf(hm.u_at(i) + 0.5 * TAU / float(U) - u, -PI, PI) * hm.radius_m
			var dz := hm.z_at(j) + 0.5 * cell_z - z
			if Vector2(ds, dz).length() < r_m:
				blocked[j * U + i] = 1


## Houses in the built-up cells: each cell has four house slots, each may hold one low house (under 6 m tall, so the
## flight code does not record it as a box to fly around). Keeps off Pad 0's hub and the flight route like the trees do.
func _plan_houses(hm: StationHeightmap, seed_val: int, sprawl: PackedByteArray, prom_u: float, prom_z_m: float) -> void:
	var U := StationHeightmap.U_SEGS
	var Z := StationHeightmap.Z_SEGS
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var cell_s := TAU / float(U)
	var cell_z := hm.z_at(1) - hm.z_at(0)
	for j in Z:
		for i in U:
			if sprawl[j * U + i] == 0:
				continue
			for qj in 2:
				for qi in 2:
					if rng.randf() > SPRAWL_SLOT_CHANCE:
						continue
					var u := hm.u_at(i) + (0.25 + 0.5 * qi + rng.randf_range(-0.08, 0.08)) * cell_s
					var z := hm.z_at(j) + (0.25 + 0.5 * qj + rng.randf_range(-0.08, 0.08)) * cell_z
					if z < hm.z0_m + StationSites.END_M or z > hm.z1_m - StationSites.END_M:
						continue
					var ds := absf(wrapf(u - prom_u, -PI, PI)) * hm.radius_m
					if ds < 650.0 and absf(z - prom_z_m) < 650.0:
						continue  # round Pad 0 and the hub
					if z >= prom_z_m and z <= hm.z1_m and ds < ROUTE_CLEAR_M + 60.0:
						continue  # keep the flight route to the fore end clear
					var ground := hm.height_at(u, z)
					var w_m := rng.randf_range(7.5, 10.5)
					var d_m := rng.randf_range(8.0, 12.0)
					var du := 0.5 * w_m / maxf(1.0, hm.radius_m - ground)
					var dz := 0.5 * d_m
					var height := rng.randf_range(3.2, 4.6)
					houses.append_array(PackedFloat32Array([
						u - du, u + du, z - dz, z + dz, ground, height,
						rng.randf(), float(rng.randi_range(0, HOUSE_PALETTE_WALL.size() - 1)),
					]))


func house_count() -> int:
	return houses.size() / HOUSE_STRIDE


func _add_tree(hm: StationHeightmap, rng: RandomNumberGenerator, u: float, z: float) -> void:
	var ground := hm.height_at(u, z)
	var kind := 0.0 if rng.randf() < PALM_SHARE else 1.0
	var variant := 0.0
	if kind > 0.5:
		variant = float(rng.randi_range(0, 2))
	else:
		variant = 3.0 if rng.randf() < 0.6 else 1.0
	var scale := rng.randf_range(0.95, 1.3) if kind < 0.5 else rng.randf_range(0.8, 1.5)
	trees.append_array(PackedFloat32Array([u, z, ground, scale, rng.randf() * TAU, kind, variant, rng.randf()]))


## Give the terrain and the terraced lawns the land-cover texture, so the ground shader paints fields and woods.
func apply_to(parent: Node3D, hm: StationHeightmap) -> void:
	var tex := texture()
	var wood_tex := ImageTexture.create_from_image(_wood_image)
	for node_name in ["NagaiTerrain", "NagaiTerraces"]:
		var node := parent.find_child(node_name, false, false) as MeshInstance3D
		if node == null or not (node.material_override is ShaderMaterial):
			continue
		var mat := node.material_override as ShaderMaterial
		mat.set_shader_parameter("cover_tex", tex)
		mat.set_shader_parameter("wood_tex", wood_tex)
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
