extends RefCounted
## Procedural Hiroshi Nagai terrain & sea generator for O'Neill cylinders.
## Draws the station's baked heightmap (StationHeightmap).

const SEA_M := StationHeightmap.SEA_M

const NAGAI_LAWN := Color(0.16, 0.58, 0.28)
const NAGAI_LAWN_DARK := Color(0.12, 0.48, 0.24)
const SAND_BEACH := Color(0.92, 0.85, 0.68)
const COAST_SCRUB := Color(0.28, 0.55, 0.30)
const FOOTHILL_SCRUB := Color(0.48, 0.54, 0.34)
const RIDGE_ROCK := Color(0.62, 0.54, 0.44)
const SEA_BED := Color(0.08, 0.34, 0.48)


static func wrap_u_diff(a: float, b: float) -> float:
	return atan2(sin(a - b), cos(a - b))


static func _terrain_color(h: float, urban: float, u: float, z_m: float) -> Color:
	if urban > 0.65:
		var checker := posmod(floori(u * 24.0) + floori(z_m * 0.008), 2)
		var lawn := NAGAI_LAWN if checker == 0 else NAGAI_LAWN_DARK
		return Color(lawn.r, lawn.g, lawn.b, 0.0).srgb_to_linear()
	var col: Color
	if h < SEA_M - 12.0:
		col = SEA_BED
	elif h < SEA_M + 10.0:
		col = SAND_BEACH
	elif h < SEA_M + 75.0:
		col = COAST_SCRUB
	elif h < SEA_M + 165.0:
		col = FOOTHILL_SCRUB
	else:
		col = RIDGE_ROCK
	var lin := col.srgb_to_linear()
	lin.a = 1.0
	return lin


## A cell is lawn only when all four corners are inside a town. Skirt cells outside a town rectangle keep the wild colours.
static func is_lawn_cell(hm: StationHeightmap, i: int, j: int) -> bool:
	for v: float in [hm.vertex_urban(i, j), hm.vertex_urban(i + 1, j), hm.vertex_urban(i + 1, j + 1), hm.vertex_urban(i, j + 1)]:
		if v < 0.99:
			return false
	return true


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


## Attach curated 2000s Screaming Brain Studios photo-sourced textures to any nagai_ground ShaderMaterial.
static func apply_photo_textures(mat: ShaderMaterial) -> void:
	const BASE := "res://assets/textures/SBS Textures/"
	var paths := {
		"tex_grass": BASE + "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Grass/Photoreal_Grass_06-512x512.png",
		"tex_upland": BASE + "SBS - Photorealistic Texture Pack 2 - 256x256/256x256/Ground/Ground_09-256x256.png",
		"tex_sand": BASE + "SBS - Photorealistic Texture Pack 2 - 256x256/256x256/Ground/Ground_13-256x256.png",
		"tex_rock": BASE + "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Stone/Photoreal_Stone_07-512x512.png",
		"tex_wood": BASE + "SBS - Photorealistic Texture Pack 3 - 256x256/256x256/Foliage/PTP-Foliage_02-256x256.png",
	}
	var ok := true
	for k: String in paths.keys():
		var p: String = paths[k]
		if ResourceLoader.exists(p):
			mat.set_shader_parameter(k, load(p))
		else:
			ok = false
	mat.set_shader_parameter("has_photo_tex", ok)


static func _push_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_push_tri(st, a, b, c, col)
	_push_tri(st, a, c, d, col)


static func _sea_point(radius_m: float, u: float, z_m: float) -> Vector3:
	var r := radius_m - SEA_M
	return Vector3(r * cos(u), r * sin(u), z_m)


static func build(parent: Node3D, hm: StationHeightmap) -> void:
	var st_ground := SurfaceTool.new()
	st_ground.begin(Mesh.PRIMITIVE_TRIANGLES)

	for j in range(StationHeightmap.Z_SEGS):
		for i in range(StationHeightmap.U_SEGS):
			if hm.cut[j * StationHeightmap.U_SEGS + i] == 1:
				continue
			var h := 0.25 * (hm.vertex_height(i, j) + hm.vertex_height(i + 1, j) + hm.vertex_height(i + 1, j + 1) + hm.vertex_height(i, j + 1))
			var col := _terrain_color(h, 1.0 if is_lawn_cell(hm, i, j) else 0.0, hm.u_at(i), hm.z_at(j))
			# The same two triangles per cell that StationHeightmap.height_at reads
			_push_quad(st_ground, hm.vertex_pos(i, j), hm.vertex_pos(i + 1, j), hm.vertex_pos(i + 1, j + 1), hm.vertex_pos(i, j + 1), col)

	var ground_mat := ShaderMaterial.new()
	ground_mat.shader = load("res://shaders/nagai_ground.gdshader")
	ground_mat.set_shader_parameter("radius_m", hm.radius_m)
	apply_photo_textures(ground_mat)

	var ground_mi := MeshInstance3D.new()
	ground_mi.name = "NagaiTerrain"
	ground_mi.mesh = st_ground.commit()
	ground_mi.material_override = ground_mat
	parent.add_child(ground_mi)
	ground_mi.create_trimesh_collision()

	# Sea cylinder
	var st_sea := SurfaceTool.new()
	st_sea.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEA_U := StationHeightmap.U_SEGS
	const SEA_Z := 32
	for j in range(SEA_Z):
		var za := lerpf(hm.z0_m, hm.z1_m, float(j) / float(SEA_Z))
		var zb := lerpf(hm.z0_m, hm.z1_m, float(j + 1) / float(SEA_Z))
		for i in range(SEA_U):
			var ni := (i + 1) % SEA_U
			var u0 := TAU * (float(i) / float(SEA_U))
			var u1 := TAU * (float(ni) / float(SEA_U))
			var a := _sea_point(hm.radius_m, u0, za)
			var b := _sea_point(hm.radius_m, u0, zb)
			var c := _sea_point(hm.radius_m, u1, zb)
			var d := _sea_point(hm.radius_m, u1, za)
			_push_quad(st_sea, a, d, c, b, Color.WHITE)

	# Rivers and lakes: the sheet runs on under the banks, so the ground makes the shoreline
	for j in range(StationHeightmap.Z_SEGS):
		for i in range(StationHeightmap.U_SEGS):
			if hm.has_sheet(i, j):
				_push_quad(st_sea, hm.vertex_pos(i, j, hm.water), hm.vertex_pos(i + 1, j, hm.water), hm.vertex_pos(i + 1, j + 1, hm.water), hm.vertex_pos(i, j + 1, hm.water), Color.WHITE)

	var sea_mat := ShaderMaterial.new()
	sea_mat.shader = load("res://shaders/nagai_sea.gdshader")

	var sea_mi := MeshInstance3D.new()
	sea_mi.name = "NagaiSea"
	sea_mi.mesh = st_sea.commit()
	sea_mi.material_override = sea_mat
	parent.add_child(sea_mi)
