class_name InteriorGen
extends RefCounted
## Reusable procedural interior generator for O'Neill cylinders and planetary domes,
## using Netronaut's Hiroshi Nagai terrain, road, city, and foliage style.

enum SurfaceKind { CYLINDER, DOME }

const NAGAI_SIDEWALK := Color(0.91, 0.68, 0.61)
const NAGAI_ASPHALT := Color(0.36, 0.39, 0.48)
const NAGAI_WHITE := Color(0.94, 0.94, 0.92)
const NAGAI_PASTELS := [
	Color(0.95, 0.70, 0.72), # pink
	Color(0.66, 0.86, 0.74), # mint
	Color(0.40, 0.75, 0.78), # turquoise
	Color(0.96, 0.90, 0.68), # pale yellow
]
const ACCENT := Color(0.95, 0.58, 0.18)
const SPINE := Color(0.98, 0.98, 1.0)

const NagaiTerrain := preload("res://scripts/nagai_terrain.gd")
const NagaiCity := preload("res://scripts/nagai_city.gd")
const PromenadeKit := preload("res://scripts/promenade_kit.gd")
const StarportPlazaHub := preload("res://scripts/starport_plaza_hub.gd")
const StationRail := preload("res://scripts/station_rail.gd")
const USE_STARPORT_PLAZA := true  # Oval Starport Plaza + Unified Starter Ship on the pad

const PROM_U_CENTER := -PI * 0.5
const PROM_Z_CENTER := 68.0
const PROM_U_HALF := 0.020
const PROM_Z_HALF := 1.2
const WATER_LEVEL := 1.1


static func map_point(kind: SurfaceKind, radius: float, u: float, z: float, h: float, scale_factor: float) -> Vector3:
	if kind == SurfaceKind.CYLINDER:
		var r := (radius - h) * scale_factor
		return Vector3(r * cos(u), r * sin(u), z * scale_factor)
	var x := u * radius * 0.25 * scale_factor
	return Vector3(x, h * scale_factor, z * scale_factor)


static func _push_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.set_uv(Vector2(a.x + a.y, a.z) * 0.05)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(col)
	st.set_uv(Vector2(b.x + b.y, b.z) * 0.05)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(col)
	st.set_uv(Vector2(c.x + c.y, c.z) * 0.05)
	st.add_vertex(c)


static func _push_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_push_tri(st, a, b, c, col)
	_push_tri(st, a, c, d, col)


static func _add_box(
	st: SurfaceTool,
	kind: SurfaceKind,
	radius: float,
	u0: float,
	u1: float,
	z0: float,
	z1: float,
	h_base: float,
	h_top: float,
	scale_factor: float,
	wall_col: Color,
	roof_col: Color
) -> void:
	var b := [
		map_point(kind, radius, u0, z0, h_base, scale_factor),
		map_point(kind, radius, u1, z0, h_base, scale_factor),
		map_point(kind, radius, u1, z1, h_base, scale_factor),
		map_point(kind, radius, u0, z1, h_base, scale_factor),
	]
	var t := [
		map_point(kind, radius, u0, z0, h_top, scale_factor),
		map_point(kind, radius, u1, z0, h_top, scale_factor),
		map_point(kind, radius, u1, z1, h_top, scale_factor),
		map_point(kind, radius, u0, z1, h_top, scale_factor),
	]
	_push_quad(st, b[0], b[1], t[1], t[0], wall_col)
	_push_quad(st, b[1], b[2], t[2], t[1], wall_col)
	_push_quad(st, b[2], b[3], t[3], t[2], wall_col)
	_push_quad(st, b[3], b[0], t[0], t[3], wall_col)
	_push_quad(st, t[0], t[1], t[2], t[3], roof_col)


static func build_interior(
	parent: Node3D,
	kind: SurfaceKind,
	radius: float,
	z_min: float,
	z_max: float,
	seed_val: int,
	scale_factor: float,
	station_name: String = "Pacifica Station",
	palette: PaletteResource = null,
	style: int = StationTheme.Style.FRUTIGER_TOKYO
) -> Dictionary:
	# 1. Baked heightmap (used for collision & terrain/city placement)
	var heightmap := StationHeightmap.create(radius * scale_factor, z_min * scale_factor, z_max * scale_factor, seed_val)
	var districts := StationSites.settle(heightmap, PROM_U_CENTER, PROM_Z_CENTER, scale_factor)
	# Never punch flat square holes into the landscape: Frutiger-Tokyo uses organic coastlines and Commercial-Neon uses rotated NYC grids!
	heightmap.cut.fill(0)
	if style == StationTheme.Style.INDUSTRIAL_FOUNDRY:
		_build_brutalist_industrial_interior(parent, radius * scale_factor, z_min * scale_factor, z_max * scale_factor)
	else:
		NagaiTerrain.build(parent, heightmap)
		if style == StationTheme.Style.COMMERCIAL_NEON:
			var t_mi := parent.find_child("NagaiTerrain", true, false) as MeshInstance3D
			if t_mi != null and t_mi.material_override is ShaderMaterial:
				(t_mi.material_override as ShaderMaterial).set_shader_parameter("night", 0.55)
			var s_mi := parent.find_child("NagaiSea", true, false) as MeshInstance3D
			if s_mi != null and s_mi.material_override is ShaderMaterial:
				(s_mi.material_override as ShaderMaterial).set_shader_parameter("night", 0.55)

	# 2. Starport hub (before the city, which must leave room for its rail line): the StationSpec promenade kit, or the procedural hub if the kit is missing
	var hub_pos := map_point(kind, radius, PROM_U_CENTER, PROM_Z_CENTER, 1.6095, scale_factor)
	var hub_xform := Transform3D(Basis.IDENTITY, hub_pos)
	if kind == SurfaceKind.CYLINDER:
		var h_up := Vector3(-cos(PROM_U_CENTER), -sin(PROM_U_CENTER), 0.0).normalized()
		var h_right := Vector3(-sin(PROM_U_CENTER), cos(PROM_U_CENTER), 0.0).normalized()
		hub_xform = Transform3D(Basis(h_right, h_up, Vector3.BACK), hub_pos)

	var using_starport_plaza := USE_STARPORT_PLAZA and ResourceLoader.exists(StarportPlazaHub.PLAZA_GLB)
	var hub_res: Dictionary
	if using_starport_plaza:
		hub_res = StarportPlazaHub.build(parent, station_name, seed_val, palette, hub_xform, style)
	else:
		hub_res = PromenadeKit.build(parent, station_name, seed_val, palette, hub_xform)
	var rail := {}
	if kind == SurfaceKind.CYLINDER:
		rail = StationRail.plan(
			hub_res.get("rail_hook", {}), radius * scale_factor, PROM_U_CENTER, PROM_Z_CENTER * scale_factor,
			1.6 * scale_factor, float(districts[0]["u_half"])
		)

	# 3. Hiroshi Nagai City, Roads, Viaducts, Pools & Palms (cylinder-mapped)
	NagaiCity.flight_boxes = []
	if kind == SurfaceKind.CYLINDER and not using_starport_plaza:
		# the old enclosed promenade has a glass roof; the open-air Starport Plaza does not
		var hub_r := (radius - 1.6095) * scale_factor
		NagaiCity.flight_boxes.append_array(PromenadeKit.flight_boxes(PROM_U_CENTER, PROM_Z_CENTER * scale_factor, 1.6095 * scale_factor, hub_r))
	if style != StationTheme.Style.INDUSTRIAL_FOUNDRY:
		NagaiCity.build(
			parent,
			radius,
			scale_factor,
			seed_val,
			districts,
			PROM_U_CENTER,
			PROM_Z_CENTER,
			PROM_U_HALF,
			PROM_Z_HALF,
			heightmap,
			TransitTrack.extend_corridor(rail, radius * scale_factor, PROM_U_CENTER, PROM_Z_CENTER * scale_factor) if kind == SurfaceKind.CYLINDER else rail.get("corridor", PackedVector2Array()),
			style
		)

	if not rail.is_empty():
		parent.add_child(StationRail.create(rail, hub_res.get("materials", {})))

	# 3b. Curated GTA-3 / Persona 3 / Akihabara / Frutiger Aero Blender street district around the stop
	var curated_lib := load("res://scripts/curated_building_lib.gd")
	if curated_lib != null:
		curated_lib.build_curated_stop_street(parent, hub_xform, style)

	var obstacles: Array[Dictionary] = []
	var stations: Array[Dictionary] = hub_res.get("stations", [])

	var st_spine := SurfaceTool.new()
	st_spine.begin(Mesh.PRIMITIVE_TRIANGLES)

	if kind == SurfaceKind.CYLINDER:
		const S_SEGS := 8
		var r_s := 1.1 * scale_factor
		var zs0 := (z_min + 15.0) * scale_factor
		var zs1 := (z_max - 15.0) * scale_factor
		for i in range(S_SEGS):
			var ni := (i + 1) % S_SEGS
			var a0 := TAU * float(i) / float(S_SEGS)
			var a1 := TAU * float(ni) / float(S_SEGS)
			var p00 := Vector3(r_s * cos(a0), r_s * sin(a0), zs0)
			var p10 := Vector3(r_s * cos(a1), r_s * sin(a1), zs0)
			var p11 := Vector3(r_s * cos(a1), r_s * sin(a1), zs1)
			var p01 := Vector3(r_s * cos(a0), r_s * sin(a0), zs1)
			_push_quad(st_spine, p00, p10, p11, p01, SPINE)

		# Sleek Island-4 / Star Trek halo rings spaced along the central light spine
		var ring_col := Color(0.92, 0.96, 1.0)
		for rz: float in [-100.0, -60.0, -20.0, 20.0, 60.0, 100.0]:
			var rz_m := rz * scale_factor
			var r_in := 4.4 * scale_factor
			var r_out := 4.8 * scale_factor
			const R_SEGS := 24
			for i in range(R_SEGS):
				var ni := (i + 1) % R_SEGS
				var a0 := TAU * float(i) / float(R_SEGS)
				var a1 := TAU * float(ni) / float(R_SEGS)
				var q0 := Vector3(r_in * cos(a0), r_in * sin(a0), rz_m - 25.0)
				var q1 := Vector3(r_in * cos(a1), r_in * sin(a1), rz_m - 25.0)
				var q2 := Vector3(r_out * cos(a1), r_out * sin(a1), rz_m + 25.0)
				var q3 := Vector3(r_out * cos(a0), r_out * sin(a0), rz_m + 25.0)
				_push_quad(st_spine, q0, q1, q2, q3, ring_col)

	# Promenade Palm Trees framing the 4 central garden planters (10m corners) and outer plaza
	var p10_u := 10.0 / (radius * scale_factor)
	var p10_z := 10.0 / scale_factor
	var p30_u := 30.0 / (radius * scale_factor)
	var p30_z := 30.0 / scale_factor
	var palm_spots := [
		Vector3(PROM_U_CENTER - p10_u, PROM_Z_CENTER - p10_z, 1.05),
		Vector3(PROM_U_CENTER + p10_u, PROM_Z_CENTER - p10_z, 1.12),
		Vector3(PROM_U_CENTER - p10_u, PROM_Z_CENTER + p10_z, 1.08),
		Vector3(PROM_U_CENTER + p10_u, PROM_Z_CENTER + p10_z, 1.00),
		Vector3(PROM_U_CENTER - p30_u, PROM_Z_CENTER - p30_z, 1.15),
		Vector3(PROM_U_CENTER + p30_u, PROM_Z_CENTER - p30_z, 1.10),
		Vector3(PROM_U_CENTER - p30_u, PROM_Z_CENTER + p30_z, 1.18),
		Vector3(PROM_U_CENTER + p30_u, PROM_Z_CENTER + p30_z, 1.12),
	]
	var foliage_mat := ShaderMaterial.new()
	foliage_mat.shader = load("res://shaders/nagai_foliage.gdshader")
	var mm_prom_palm := MultiMesh.new()
	mm_prom_palm.transform_format = MultiMesh.TRANSFORM_3D
	mm_prom_palm.use_custom_data = true
	mm_prom_palm.mesh = NagaiCity._make_palm_mesh()
	mm_prom_palm.instance_count = palm_spots.size()
	var prom_palm_sh: Array[Transform3D] = []
	var prom_palm_alphas: Array[float] = []
	for pi in range(palm_spots.size()):
		var ps: Vector3 = palm_spots[pi]
		var xf := NagaiCity._instance_xform(radius * scale_factor, ps.x, ps.y * scale_factor, 1.615 * scale_factor, ps.z, float(pi) * 1.1)
		mm_prom_palm.set_instance_transform(pi, xf)
		mm_prom_palm.set_instance_custom_data(pi, Color(3.0 if pi % 2 == 0 else 1.0, 0.5, 0.0, 0.0))
		var up_p := xf.basis.y.normalized()
		var r_p := xf.basis.x.normalized()
		var f_p := xf.basis.z.normalized()
		var diam := 6.0 * ps.z
		prom_palm_sh.append(Transform3D(Basis(r_p * diam, up_p, f_p * diam), xf.origin + up_p * 0.08))
		prom_palm_alphas.append(0.42)
	var prom_palm_mmi := MultiMeshInstance3D.new()
	prom_palm_mmi.name = "PromenadePalms"
	prom_palm_mmi.multimesh = mm_prom_palm
	prom_palm_mmi.material_override = foliage_mat
	parent.add_child(prom_palm_mmi)
	GlowHaloLib.build_blob_shadows(parent, "PromenadePalmShadows", prom_palm_sh, prom_palm_alphas)

	if kind == SurfaceKind.CYLINDER:
		var mat_unlit := StandardMaterial3D.new()
		mat_unlit.vertex_color_use_as_albedo = true
		mat_unlit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var spine_mi := MeshInstance3D.new()
		spine_mi.name = "InteriorLightSpine"
		spine_mi.mesh = st_spine.commit()
		spine_mi.material_override = mat_unlit
		parent.add_child(spine_mi)

	# 4. Parked Ship: StarportPlazaHub already parks the unified Starter Ship on the oval pad;
	#    only fall back to the legacy hero_ship.glb when using the old promenade kit.
	var ship_inst: Node3D = hub_res.get("parked_ship", null)
	var ship_upgrades: Dictionary = hub_res.get("ship_upgrades", {})
	var ship_interior_refs: Dictionary = hub_res.get("ship_interior_refs", {})
	var hero_ship_scene: PackedScene = null if ship_inst != null else (load("res://assets/models/hero_ship.glb") as PackedScene)
	if hero_ship_scene != null:
		ship_inst = hero_ship_scene.instantiate() as Node3D
		ship_inst.name = "ParkedHeroShip"
		var ship_scale := PromenadeHubGen.HERO_SHIP_SCALE
		var pad_u := PROM_U_CENTER
		var pad_z := PROM_Z_CENTER + PromenadeHubGen.HERO_PAD_DIST / scale_factor
		var pad_h := 1.6125 + (8.9 * ship_scale) / scale_factor
		var pad_pos := map_point(kind, radius, pad_u, pad_z, pad_h, scale_factor)
		if kind == SurfaceKind.CYLINDER:
			var up_dir := Vector3(-cos(pad_u), -sin(pad_u), 0.0).normalized()
			var right_dir := Vector3(-sin(pad_u), cos(pad_u), 0.0).normalized()
			var fwd_dir := Vector3.BACK
			# Rotate 180 deg around up_dir so HeroShip_Docking_Collar (+Z) faces South into the Boarding Gangway, scaled 1.75x to enclose the 5-deck TNG interior
			ship_inst.transform = Transform3D(Basis(-right_dir, up_dir, -fwd_dir).scaled(Vector3.ONE * ship_scale), pad_pos)
		else:
			ship_inst.position = pad_pos
			ship_inst.rotation.y = PI
			ship_inst.scale = Vector3.ONE * ship_scale
		var ship_setup := HeroShipBuilder.setup_ship(ship_inst, palette, {
			"add_landing_gear": true,
			"airlock_open": false,
			"add_pad_shadow": true,
			"enable_interior_collision": false,
			"skip_legacy_interior": true,
			"closed_exterior_hull": true,
		})
		ship_upgrades = ship_setup.get("upgrades", {})
		ship_interior_refs = ship_setup
		parent.add_child(ship_inst)
		stations.append({
			"id": "ship",
			"label": "BERTH A-1 DOCKING COLLAR\n[E] Board 5-Deck Corvette Interior",
			"local_pos": hub_xform * Vector3(0.0, PromenadeHubGen.DECK_Y + 22.8, 69.0),
			"radius": 6.5,
		})
		stations.append({
			"id": "ship",
			"label": "BERTH A-1 SKYBRIDGE BOARDING GATE\n[E] Board 5-Deck Corvette Interior",
			"local_pos": hub_xform * Vector3(0.0, PromenadeHubGen.DECK_Y + 4.4, 20.6),
			"radius": 4.2,
		})
		stations.append({
			"id": "ship",
			"label": "BERTH A-1 PAD 0 BOARDING HATCH\n[E] Board 5-Deck Corvette Interior",
			"local_pos": hub_xform * Vector3(0.0, PromenadeHubGen.DECK_Y + 0.8, 36.2),
			"radius": 4.8,
		})
		stations.append({
			"id": "ship",
			"label": "BERTH A-1 PAD 0 LANDING DECK\n[E] Board 5-Deck Corvette Interior",
			"local_pos": hub_xform * Vector3(0.0, PromenadeHubGen.DECK_Y + 0.8, 56.5),
			"radius": 10.5,
		})

	# 5. Stylized drifting Nagai cloud ring & atmospheric sky-haze endcaps inside the cylinder
	if kind == SurfaceKind.CYLINDER:
		_build_endcap_haze(parent, radius, z_min, z_max, scale_factor, palette)
		var st_clouds := SurfaceTool.new()
		st_clouds.begin(Mesh.PRIMITIVE_TRIANGLES)
		const CL_U := 48
		const CL_Z := 12
		var r_cl := (radius - 14.0) * scale_factor
		var zc0 := (z_min + 12.0) * scale_factor
		var zc1 := (z_max - 12.0) * scale_factor
		for j in range(CL_Z):
			var za := lerpf(zc0, zc1, float(j) / float(CL_Z))
			var zb := lerpf(zc0, zc1, float(j + 1) / float(CL_Z))
			for i in range(CL_U):
				var ni := (i + 1) % CL_U
				var a0 := TAU * float(i) / float(CL_U)
				var a1 := TAU * float(ni) / float(CL_U)
				var p00 := Vector3(r_cl * cos(a0), r_cl * sin(a0), za)
				var p10 := Vector3(r_cl * cos(a1), r_cl * sin(a1), za)
				var p11 := Vector3(r_cl * cos(a1), r_cl * sin(a1), zb)
				var p01 := Vector3(r_cl * cos(a0), r_cl * sin(a0), zb)
				_push_quad(st_clouds, p00, p10, p11, p01, Color.WHITE)
		var cl_mat := ShaderMaterial.new()
		cl_mat.shader = load("res://shaders/nagai_clouds.gdshader")
		var cl_mi := MeshInstance3D.new()
		cl_mi.name = "NagaiClouds"
		cl_mi.mesh = st_clouds.commit()
		cl_mi.material_override = cl_mat
		parent.add_child(cl_mi)

	return {
		"obstacles": obstacles,
		"stations": stations,
		"parked_ship": ship_inst,
		"ship_upgrades": ship_upgrades,
		"ship_interior_refs": ship_interior_refs,
		"rail_hook": hub_res.get("rail_hook", {}),
		"gangway": hub_res.get("gangway", null),
		"spawn_xform": hub_res.get("spawn_xform", Transform3D.IDENTITY),
		"city_boxes": NagaiCity.flight_boxes,
		"heightmap": heightmap,
	}


static func _map_hub_pt(kind: SurfaceKind, radius: float, uc: float, zc: float, du_m: float, dz_m: float, h: float, scale_factor: float) -> Vector3:
	return map_point(kind, radius, uc + du_m / (radius * scale_factor), zc + dz_m / scale_factor, h, scale_factor)


static func _add_cyl_disc(
	st: SurfaceTool,
	kind: SurfaceKind,
	radius: float,
	uc: float,
	zc: float,
	r_m: float,
	h_base: float,
	h_top: float,
	segs: int,
	scale_factor: float,
	wall_col: Color,
	roof_col: Color
) -> void:
	var c_top := map_point(kind, radius, uc, zc, h_top, scale_factor)
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float((i + 1) % segs) / float(segs)
		var du0 := cos(a0) * r_m
		var dz0 := sin(a0) * r_m
		var du1 := cos(a1) * r_m
		var dz1 := sin(a1) * r_m
		var b0 := _map_hub_pt(kind, radius, uc, zc, du0, dz0, h_base, scale_factor)
		var b1 := _map_hub_pt(kind, radius, uc, zc, du1, dz1, h_base, scale_factor)
		var t0 := _map_hub_pt(kind, radius, uc, zc, du0, dz0, h_top, scale_factor)
		var t1 := _map_hub_pt(kind, radius, uc, zc, du1, dz1, h_top, scale_factor)
		_push_quad(st, b0, b1, t1, t0, wall_col)
		_push_tri(st, c_top, t0, t1, roof_col)


static func _add_konbini_collision(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var n := mi.name
		if not ("Window" in n or "AwningLight" in n or "CeilingLight" in n or "CoveLight" in n):
			mi.create_trimesh_collision()
	for child in node.get_children():
		_add_konbini_collision(child)


static func _add_ramp_z(
	st: SurfaceTool,
	kind: SurfaceKind,
	radius: float,
	u0: float,
	u1: float,
	z_top: float,
	z_bot: float,
	h_top: float,
	h_bot: float,
	scale_factor: float,
	col: Color
) -> void:
	var p0 := map_point(kind, radius, u0, z_top, h_top, scale_factor)
	var p1 := map_point(kind, radius, u1, z_top, h_top, scale_factor)
	var p2 := map_point(kind, radius, u1, z_bot, h_bot, scale_factor)
	var p3 := map_point(kind, radius, u0, z_bot, h_bot, scale_factor)
	_push_quad(st, p0, p1, p2, p3, col)


static func _add_ramp_u(
	st: SurfaceTool,
	kind: SurfaceKind,
	radius: float,
	u_top: float,
	u_bot: float,
	z0: float,
	z1: float,
	h_top: float,
	h_bot: float,
	scale_factor: float,
	col: Color
) -> void:
	var p0 := map_point(kind, radius, u_top, z0, h_top, scale_factor)
	var p1 := map_point(kind, radius, u_top, z1, h_top, scale_factor)
	var p2 := map_point(kind, radius, u_bot, z1, h_bot, scale_factor)
	var p3 := map_point(kind, radius, u_bot, z0, h_bot, scale_factor)
	_push_quad(st, p0, p1, p2, p3, col)


static func _build_endcap_haze(
	parent: Node3D,
	radius: float,
	z_min: float,
	z_max: float,
	scale_factor: float,
	palette: PaletteResource
) -> void:
	var r_m := radius * scale_factor
	var shader := load("res://shaders/nagai_endcap_haze.gdshader") as Shader
	if shader == null:
		return

	var endcaps := [
		{"name": "AftEndcapHaze", "z": (z_min - 1.5) * scale_factor, "hole": 0.0},
		{"name": "ForeEndcapHaze", "z": (z_max + 1.5) * scale_factor, "hole": 0.0},
	]
	const SEGS := 48
	for ec in endcaps:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var z_m: float = ec["z"]
		var center := Vector3(0.0, 0.0, z_m)
		for i in range(SEGS):
			var a0 := TAU * float(i) / float(SEGS)
			var a1 := TAU * float((i + 1) % SEGS) / float(SEGS)
			var p0 := Vector3(r_m * cos(a0), r_m * sin(a0), z_m)
			var p1 := Vector3(r_m * cos(a1), r_m * sin(a1), z_m)
			if z_m < 0.0:
				_push_tri(st, center, p1, p0, Color.WHITE)
			else:
				_push_tri(st, center, p0, p1, Color.WHITE)
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("radius_m", r_m)
		mat.set_shader_parameter("inner_hole_norm", float(ec["hole"]))
		if palette != null:
			mat.set_shader_parameter("sky_zenith", palette.sky_top_color.lerp(Color(0.32, 0.62, 0.96), 0.55))
			mat.set_shader_parameter("warm_band", palette.sky_horizon_color)
		var mi := MeshInstance3D.new()
		mi.name = String(ec["name"])
		mi.mesh = st.commit()
		mi.material_override = mat
		parent.add_child(mi)


## INDUSTRIAL_FOUNDRY interior: monolithic brutalist poured-concrete cylinder walls, heavy ribbed buttress arches,
## industrial steel silos/scaffolding, and warm amber work-lights (replaces green O'Neill garden terrain).
static func _build_brutalist_industrial_interior(parent: Node3D, radius_m: float, z0_m: float, z1_m: float) -> void:
	var root := Node3D.new()
	root.name = "BrutalistIndustrialInterior"
	parent.add_child(root)

	const SBS := "res://assets/textures/SBS Textures/"
	var conc_path := SBS + "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_07-512x512.png"
	var metal_path := SBS + "SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_05-256x256.png"
	var t_conc: Texture2D = load(conc_path) as Texture2D if ResourceLoader.exists(conc_path) else null
	var t_metal: Texture2D = load(metal_path) as Texture2D if ResourceLoader.exists(metal_path) else null
	var mat_conc := PS2MaterialLib.make_material(Color(0.46, 0.44, 0.42), t_conc, Vector2(24.0, 24.0), Color(0.14, 0.13, 0.12), 0.22, Color(0.24, 0.22, 0.20))
	var mat_rib := PS2MaterialLib.make_material(Color(0.36, 0.35, 0.34), t_conc, Vector2(8.0, 8.0), Color(0.12, 0.11, 0.10), 0.18, Color(0.20, 0.19, 0.18))
	var mat_steel := PS2MaterialLib.make_material(Color(0.30, 0.32, 0.36), t_metal, Vector2(6.0, 6.0), Color(0.10, 0.11, 0.13), 0.18, Color(0.18, 0.19, 0.22))
	var mat_amber := PS2MaterialLib.make_material(Color(1.0, 0.60, 0.16), null, Vector2.ONE, Color(1.0, 0.60, 0.16), 2.0, Color(0.20, 0.16, 0.12))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 48
	var z_steps := 16
	var r_wall := radius_m - 110.0
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		for j in range(z_steps):
			var za := lerpf(z0_m, z1_m, float(j) / float(z_steps))
			var zb := lerpf(z0_m, z1_m, float(j + 1) / float(z_steps))
			var p0 := Vector3(cos(a0) * r_wall, sin(a0) * r_wall, za)
			var p1 := Vector3(cos(a1) * r_wall, sin(a1) * r_wall, za)
			var p2 := Vector3(cos(a1) * r_wall, sin(a1) * r_wall, zb)
			var p3 := Vector3(cos(a0) * r_wall, sin(a0) * r_wall, zb)
			for v: Vector3 in [p0, p2, p1, p0, p3, p2]:
				st.set_normal(-Vector3(v.x, v.y, 0.0).normalized())
				st.set_uv(Vector2(atan2(v.y, v.x) / TAU + 0.5, (v.z - z0_m) / (z1_m - z0_m)))
				st.add_vertex(v)
	var shell_mi := MeshInstance3D.new()
	shell_mi.name = "BrutalistConcreteShell"
	shell_mi.mesh = st.commit()
	shell_mi.material_override = mat_conc
	shell_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shell_mi)

	for k in range(12):
		var a := TAU * float(k) / 12.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var bb := Basis(t, d, Vector3.BACK)
		var rib_mi := MeshInstance3D.new()
		rib_mi.name = "BrutalistRib_%d" % k
		var bm := BoxMesh.new()
		bm.size = Vector3(110.0, 140.0, z1_m - z0_m)
		rib_mi.mesh = bm
		rib_mi.transform = Transform3D(bb, d * (r_wall - 65.0) + Vector3(0, 0, (z0_m + z1_m) * 0.5))
		rib_mi.material_override = mat_rib
		rib_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(rib_mi)
		for zi in range(6):
			var zz := lerpf(z0_m + 2200.0, z1_m - 2200.0, float(zi) / 5.0)
			var blk := MeshInstance3D.new()
			blk.name = "BrutalistMonolith_%d_%d" % [k, zi]
			var bbm := BoxMesh.new()
			bbm.size = Vector3(260.0, 220.0 + float((k + zi) % 3) * 90.0, 340.0)
			blk.mesh = bbm
			blk.transform = Transform3D(bb, d * (r_wall - 110.0) + t * 240.0 + Vector3(0, 0, zz))
			blk.material_override = mat_steel if ((k + zi) % 2 == 0) else mat_rib
			blk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(blk)
		var lmi := MeshInstance3D.new()
		lmi.name = "BrutalistLight_%d" % k
		var lbm := BoxMesh.new()
		lbm.size = Vector3(14.0, 8.0, z1_m - z0_m - 600.0)
		lmi.mesh = lbm
		lmi.transform = Transform3D(bb, d * (r_wall - 138.0) + Vector3(0, 0, (z0_m + z1_m) * 0.5))
		lmi.material_override = mat_amber
		lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(lmi)
