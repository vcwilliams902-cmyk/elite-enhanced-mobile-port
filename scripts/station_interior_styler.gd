class_name StationInteriorStyler
extends RefCounted

## Reusable station interior theme generator/styler.
## Adapts the docking hall, habitat interior, lighting, holo-ads, and industrial scaffolding to match any
## StationTheme profile across ONEILL, CORIOLIS, RING, and OUTPOST stations.

const OVERLAY_NAME := "StationThemeOverlay"
const HOLO_SHADER := preload("res://shaders/holo_screen.gdshader")


static func _sbs_tex(path: String) -> Texture2D:
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


static func _mat(col: Color, glow: float = 0.0, tex: Texture2D = null, uv_scale: Vector2 = Vector2.ONE) -> ShaderMaterial:
	var em := col if glow > 0.0 else Color.BLACK
	return PS2MaterialLib.make_material(col, tex, uv_scale, em, glow, Color(0.20, 0.24, 0.34))


## Apply a StationTheme profile to the station's spinning_drum and ONeillStation habitat.
static func apply(drum: Node3D, habitat: Node3D, theme: Dictionary) -> void:
	if drum == null or theme.is_empty():
		return
	# Clear any previous theme overlay
	var old := drum.get_node_or_null(OVERLAY_NAME)
	if old != null:
		old.queue_free()

	var style: int = int(theme.get("style", StationTheme.Style.FRUTIGER_TOKYO))
	var hide_garden: bool = bool(theme.get("hide_garden_terrain", false))
	var night_val: float = float(theme.get("night_blend", 0.0))

	# 1. Toggle/re-shade the O'Neill garden interior (bare metal for Industrial Foundry, dusk neon for Commercial!)
	if habitat != null:
		for node_name: String in ["NagaiTerrain", "NagaiTerraces", "NagaiSea", "NagaiClouds", "NagaiCityBuildings", "NagaiRoadsAndViaducts"]:
			var n := habitat.find_child(node_name, true, false) as Node3D
			if n == null:
				continue
			n.visible = not hide_garden
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.material_override is ShaderMaterial:
					var sm := mi.material_override as ShaderMaterial
					sm.set_shader_parameter("night", night_val)

	# 2. Build style-specific 3D interior overlay inside the docking hall & concourse
	var overlay := Node3D.new()
	overlay.name = OVERLAY_NAME
	drum.add_child(overlay)

	match style:
		StationTheme.Style.COMMERCIAL_NEON:
			_build_commercial_holo_ads(overlay, theme)
		StationTheme.Style.INDUSTRIAL_FOUNDRY:
			_build_industrial_scaffolding(overlay, theme)
		_:
			# FRUTIGER_TOKYO keeps the clean sunlit Coalition garden bay + subtle welcome banner
			_build_frutiger_accents(overlay, theme)


## Commercial Sector: towering contemporary holo-ad billboards & neon signage ringing the docking hall & A-1 apron.
static func _build_commercial_holo_ads(root: Node3D, theme: Dictionary) -> void:
	var ads: Array = theme.get("holo_ads", ["ORBITAL EXCHANGE // 24H"])
	var neon_cols := [
		Color(0.24, 0.90, 1.0),   # cyan
		Color(0.96, 0.24, 0.68),  # magenta
		Color(1.0, 0.72, 0.16),   # amber
		Color(0.32, 1.0, 0.62),   # mint
	]
	var mat_frame := _mat(Color(0.12, 0.14, 0.20), 0.02)

	# 8 massive glowing holo-ad billboards suspended around the docking hall ring
	for k in range(8):
		var a := TAU * (float(k) + 0.15) / 8.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var bb := Basis(t, d, Vector3.BACK)
		var col: Color = neon_cols[k % neon_cols.size()]
		var z_pos := lerpf(StationBerths.HALL_Z0 + 180.0, StationBerths.HALL_Z1 - 180.0, float(k % 3) / 2.0)
		var pos := d * (StationBerths.HALL_R - 110.0) + Vector3(0.0, 0.0, z_pos)
		_box(root, "HoloFrame_%d" % k, bb, pos, Vector3(110.0, 34.0, 2.5), mat_frame)
		var holo_mat := ShaderMaterial.new()
		holo_mat.shader = HOLO_SHADER
		holo_mat.set_shader_parameter("base_color", col)
		holo_mat.set_shader_parameter("glow_strength", 1.8)
		_box(root, "HoloPanel_%d" % k, bb, pos - d * 2.0, Vector3(104.0, 28.0, 0.6), holo_mat)
		_label(root, String(ads[k % ads.size()]), pos - d * 3.0 + Vector3(0, 0, -2.0), bb, 7.5, col)

	# Station welcome holo-sign above Berth A-1 apron
	var a1 := StationBerths.berth("A-1")
	var d1 := StationBerths.dir_of(a1)
	var t1 := StationBerths.tan_of(a1)
	var b1 := Basis(t1, d1, Vector3.BACK)
	var p_sign := d1 * (StationBerths.HALL_R - 32.0) + Vector3(0, 0, float(a1["z0"]) - 12.0)
	_label(root, "%s // %s" % [String(theme["station_name"]).to_upper(), String(theme["style_label"])],
		p_sign, b1, 4.2, Color(0.30, 0.92, 1.0))


## Industrial / Mining / Outpost: bare metal inner shell, raw steel scaffolding towers, overhead crane trusses & amber work-lights.
static func _build_industrial_scaffolding(root: Node3D, theme: Dictionary) -> void:
	var tex_dict: Dictionary = theme.get("textures", {})
	var t_wall := _sbs_tex(String(tex_dict.get("wall", "")))
	var t_grate := _sbs_tex(String(tex_dict.get("metal", "")))
	var mat_iron := _mat(Color(0.20, 0.19, 0.18), 0.01, t_wall, Vector2(6.0, 6.0))
	var mat_scaf := _mat(Color(0.32, 0.30, 0.28), 0.02, t_grate, Vector2(4.0, 4.0))
	var mat_rust := _mat(Color(0.52, 0.24, 0.14), 0.02, t_wall, Vector2(3.0, 3.0))
	var mat_amber := _mat(Color(1.0, 0.58, 0.14), 1.9)

	# Bare corrugated metal bulkhead closing the aft end (replaces the sunlit O'Neill garden view for industrial/outpost stations!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 48
	var z_aft := StationBerths.HALL_Z0 - 4.0
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var p0 := Vector3(cos(a0) * StationBerths.HALL_R, sin(a0) * StationBerths.HALL_R, z_aft)
		var p1 := Vector3(cos(a1) * StationBerths.HALL_R, sin(a1) * StationBerths.HALL_R, z_aft)
		var c := Vector3(0.0, 0.0, z_aft)
		for v: Vector3 in [c, p0, p1, c, p1, p0]:
			st.set_normal(Vector3.BACK)
			st.set_uv(Vector2(v.x * 0.005, v.y * 0.005))
			st.add_vertex(v)
	var back_mi := MeshInstance3D.new()
	back_mi.name = "IndustrialAftBulkhead"
	back_mi.mesh = st.commit()
	back_mi.material_override = mat_iron
	back_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(back_mi)

	# 12 raw steel scaffolding towers & catwalk bridges jutting inward around the docking hall
	for k in range(12):
		var a := TAU * float(k) / 12.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var bb := Basis(t, d, Vector3.BACK)
		var zz := StationBerths.HALL_Z0 + 160.0 + float(k % 3) * 280.0
		# Vertical scaffold legs + cross-deck catwalk + amber work-lamp
		for sx: float in [-14.0, 14.0]:
			_box(root, "ScafLeg_%d_%d" % [k, int(sx)], bb, d * (StationBerths.HALL_R - 45.0) + t * sx + Vector3(0, 0, zz),
				Vector3(3.0, 90.0, 3.0), mat_scaf)
		for h_lvl: float in [28.0, 62.0, 88.0]:
			_box(root, "ScafDeck_%d_%d" % [k, int(h_lvl)], bb, d * (StationBerths.HALL_R - h_lvl) + Vector3(0, 0, zz),
				Vector3(34.0, 2.2, 12.0), mat_rust if h_lvl > 70.0 else mat_scaf)
		_box(root, "ScafLamp_%d" % k, bb, d * (StationBerths.HALL_R - 92.0) + Vector3(0, 0, zz),
			Vector3(12.0, 2.5, 4.0), mat_amber)

	var a1 := StationBerths.berth("A-1")
	var d1 := StationBerths.dir_of(a1)
	var t1 := StationBerths.tan_of(a1)
	var b1 := Basis(t1, d1, Vector3.BACK)
	var p_sign := d1 * (StationBerths.HALL_R - 32.0) + Vector3(0, 0, float(a1["z0"]) - 12.0)
	_label(root, "%s // %s" % [String(theme["station_name"]).to_upper(), String(theme["style_label"])],
		p_sign, b1, 4.2, Color(1.0, 0.62, 0.16))


static func _build_frutiger_accents(root: Node3D, theme: Dictionary) -> void:
	var a1 := StationBerths.berth("A-1")
	var d1 := StationBerths.dir_of(a1)
	var t1 := StationBerths.tan_of(a1)
	var b1 := Basis(t1, d1, Vector3.BACK)
	var p_sign := d1 * (StationBerths.HALL_R - 32.0) + Vector3(0, 0, float(a1["z0"]) - 12.0)
	_label(root, "%s // %s" % [String(theme["station_name"]).to_upper(), String(theme["style_label"])],
		p_sign, b1, 3.8, Color(0.35, 0.94, 1.0))


static func _box(root: Node3D, node_name: String, basis: Basis, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.transform = Transform3D(basis, pos)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


static func _label(root: Node3D, text: String, pos: Vector3, basis: Basis, size_m: float, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = size_m / 64.0
	l.font_size = 64
	l.modulate = col
	l.outline_size = 8
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.transform = Transform3D(Basis(-basis.x, -basis.y, -basis.z), pos)
	root.add_child(l)
