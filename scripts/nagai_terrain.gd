extends RefCounted
## Procedural Hiroshi Nagai terrain & sea generator for O'Neill cylinders.
## Generates a seamless cylindrical heightfield with coastal bays, beaches,
## rolling hills, and flat-graded urban districts.

const WATER_LEVEL := 1.1
const U_SEGS := 256
const Z_SEGS := 192

const NAGAI_LAWN := Color(0.16, 0.58, 0.28)
const NAGAI_LAWN_DARK := Color(0.12, 0.48, 0.24)
const SAND_BEACH := Color(0.92, 0.85, 0.68)
const COAST_SCRUB := Color(0.28, 0.55, 0.30)
const FOOTHILL_SCRUB := Color(0.48, 0.54, 0.34)
const RIDGE_ROCK := Color(0.62, 0.54, 0.44)
const SEA_BED := Color(0.08, 0.34, 0.48)


static func wrap_u_diff(a: float, b: float) -> float:
	return atan2(sin(a - b), cos(a - b))


static func make_districts(seed_val: int, prom_u: float, prom_z: float) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 101
	var districts: Array[Dictionary] = [
		# Promenade Bay: waterfront metropolis right where PromenadePlayer spawns
		{
			"name": "Promenade Bay",
			"u": prom_u,
			"z": prom_z,
			"u_half": 0.145,   # ~516 m half-width (~1032 m wide)
			"z_half": 5.2,     # ~520 m half-length (~1040 m long)
			"pad_h": 1.60,
			"is_downtown": true,
			"palette_idx": 0,
		},
		# Opposite-side harbour city
		{
			"name": "Nagai Harbor",
			"u": prom_u + PI,
			"z": 18.0,
			"u_half": 0.16,
			"z_half": 5.8,
			"pad_h": 1.42,
			"is_downtown": true,
			"palette_idx": 2,
		},
		# Mid-cylinder coastal resort town
		{
			"name": "Pacifica Terrace",
			"u": prom_u + PI * 0.52,
			"z": -38.0,
			"u_half": 0.13,
			"z_half": 4.6,
			"pad_h": 1.48,
			"is_downtown": false,
			"palette_idx": 1,
		},
		# Opposite mid-cylinder pastel suburb
		{
			"name": "Miramar Heights",
			"u": prom_u - PI * 0.55,
			"z": -62.0,
			"u_half": 0.135,
			"z_half": 4.8,
			"pad_h": 1.54,
			"is_downtown": false,
			"palette_idx": 3,
		},
		# Aft industrial/commercial hub
		{
			"name": "Torrey Bay",
			"u": prom_u + PI * 0.12,
			"z": -88.0,
			"u_half": 0.125,
			"z_half": 4.4,
			"pad_h": 1.38,
			"is_downtown": true,
			"palette_idx": 0,
		},
	]
	return districts


static func natural_height(u: float, z: float, seed_val: int) -> float:
	var phase := float(seed_val % 97) * 0.37
	var cu := cos(u)
	var su := sin(u)
	var base := (
		1.35
		+ 1.35 * sin(2.0 * u + 0.5 + phase) * cos(z * 0.032)
		+ 1.05 * cos(3.0 * u - z * 0.038 + phase * 0.5)
		+ 0.65 * sin(5.0 * cu + 3.0 * su + z * 0.055)
		+ 0.35 * cos(7.0 * u + z * 0.09)
	)
	# Amplify high ridges into dramatic 600-850m Nagai/BRC mountain peaks while keeping beaches gentle
	if base > 2.2:
		base = 2.2 + (base - 2.2) * 2.15
	return maxf(0.15, base)


static func district_blend(u: float, z: float, d: Dictionary) -> float:
	var du := absf(wrap_u_diff(u, float(d["u"])))
	var dz := absf(z - float(d["z"]))
	var uh := float(d["u_half"])
	var zh := float(d["z_half"])
	var skirt_u := 0.045
	var skirt_z := 1.6
	var tu := clampf(1.0 - (du - uh) / skirt_u, 0.0, 1.0)
	var tz := clampf(1.0 - (dz - zh) / skirt_z, 0.0, 1.0)
	return smoothstep(0.0, 1.0, minf(tu, tz))


static func height_at(u: float, z: float, seed_val: int, districts: Array[Dictionary]) -> Dictionary:
	var h := natural_height(u, z, seed_val)
	var urban := 0.0
	for d in districts:
		var b := district_blend(u, z, d)
		if b > 0.0:
			h = lerpf(h, float(d["pad_h"]), b)
			urban = maxf(urban, b)
	# Depress terrain slightly beneath the 38m plaza + 70m docking pads so cylinder chord sag never pokes through
	var prom_u := float(districts[0]["u"])
	var prom_z := float(districts[0]["z"])
	var dist_u_m := wrap_u_diff(u, prom_u) * 3400.0
	var dist_z_m := (z - prom_z) * 100.0
	var dist_prom := sqrt(dist_u_m * dist_u_m + dist_z_m * dist_z_m)
	if dist_prom < 138.0:
		var t_dep := smoothstep(138.0, 110.0, dist_prom)
		h -= 0.018 * t_dep
	return {"h": h, "urban": urban}


static func _terrain_color(h: float, urban: float, u: float, z: float) -> Color:
	if urban > 0.65:
		var checker := posmod(floori(u * 24.0) + floori(z * 0.8), 2)
		var lawn := NAGAI_LAWN if checker == 0 else NAGAI_LAWN_DARK
		return Color(lawn.r, lawn.g, lawn.b, 0.0).srgb_to_linear()
	var col: Color
	if h < WATER_LEVEL - 0.12:
		col = SEA_BED
	elif h < WATER_LEVEL + 0.10:
		col = SAND_BEACH
	elif h < WATER_LEVEL + 0.75:
		col = COAST_SCRUB
	elif h < WATER_LEVEL + 1.65:
		col = FOOTHILL_SCRUB
	else:
		col = RIDGE_ROCK
	var lin := col.srgb_to_linear()
	lin.a = 1.0
	return lin


static func _push_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(c)


static func _push_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_push_tri(st, a, b, c, col)
	_push_tri(st, a, c, d, col)


static func _map_cyl(radius: float, u: float, z: float, h: float, scale_factor: float) -> Vector3:
	var r := (radius - h) * scale_factor
	return Vector3(r * cos(u), r * sin(u), z * scale_factor)


static func build(
	parent: Node3D,
	radius: float,
	z_min: float,
	z_max: float,
	seed_val: int,
	scale_factor: float,
	districts: Array[Dictionary]
) -> void:
	var st_ground := SurfaceTool.new()
	st_ground.begin(Mesh.PRIMITIVE_TRIANGLES)

	var grid: Array = []
	for j in range(Z_SEGS + 1):
		var z := z_min + (z_max - z_min) * (float(j) / float(Z_SEGS))
		var row: Array = []
		for i in range(U_SEGS):
			var u := TAU * (float(i) / float(U_SEGS))
			var info := height_at(u, z, seed_val, districts)
			var h: float = info["h"]
			var urban: float = info["urban"]
			row.append({
				"p": _map_cyl(radius, u, z, h, scale_factor),
				"h": h,
				"u_flag": urban,
				"u": u,
				"z": z,
			})
		grid.append(row)

	for j in range(Z_SEGS):
		for i in range(U_SEGS):
			var ni := (i + 1) % U_SEGS
			var c00: Dictionary = grid[j][i]
			var c10: Dictionary = grid[j][ni]
			var c11: Dictionary = grid[j + 1][ni]
			var c01: Dictionary = grid[j + 1][i]
			var avg_h := 0.25 * (float(c00["h"]) + float(c10["h"]) + float(c11["h"]) + float(c01["h"]))
			var avg_u := 0.25 * (float(c00["u_flag"]) + float(c10["u_flag"]) + float(c11["u_flag"]) + float(c01["u_flag"]))
			var col := _terrain_color(avg_h, avg_u, float(c00["u"]), float(c00["z"]))
			_push_quad(st_ground, c00["p"], c10["p"], c11["p"], c01["p"], col)

	var ground_mat := ShaderMaterial.new()
	ground_mat.shader = load("res://shaders/nagai_ground.gdshader")
	ground_mat.set_shader_parameter("radius_m", radius * scale_factor)

	var ground_mi := MeshInstance3D.new()
	ground_mi.name = "NagaiTerrain"
	ground_mi.mesh = st_ground.commit()
	ground_mi.material_override = ground_mat
	parent.add_child(ground_mi)
	ground_mi.create_trimesh_collision()

	# Sea cylinder
	var st_sea := SurfaceTool.new()
	st_sea.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEA_U := U_SEGS
	const SEA_Z := 32
	for j in range(SEA_Z):
		var za := z_min + (z_max - z_min) * (float(j) / float(SEA_Z))
		var zb := z_min + (z_max - z_min) * (float(j + 1) / float(SEA_Z))
		for i in range(SEA_U):
			var ni := (i + 1) % SEA_U
			var u0 := TAU * (float(i) / float(SEA_U))
			var u1 := TAU * (float(ni) / float(SEA_U))
			var a := _map_cyl(radius, u0, za, WATER_LEVEL, scale_factor)
			var b := _map_cyl(radius, u0, zb, WATER_LEVEL, scale_factor)
			var c := _map_cyl(radius, u1, zb, WATER_LEVEL, scale_factor)
			var d := _map_cyl(radius, u1, za, WATER_LEVEL, scale_factor)
			_push_quad(st_sea, a, d, c, b, Color.WHITE)

	var sea_mat := ShaderMaterial.new()
	sea_mat.shader = load("res://shaders/nagai_sea.gdshader")

	var sea_mi := MeshInstance3D.new()
	sea_mi.name = "NagaiSea"
	sea_mi.mesh = st_sea.commit()
	sea_mi.material_override = sea_mat
	parent.add_child(sea_mi)
