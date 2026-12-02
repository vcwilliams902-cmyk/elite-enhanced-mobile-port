class_name CockpitRig
extends Node3D

## Zero-Blender Elite: Dangerous-style procedural cockpit frame mounted at the pilot's eye origin
## inside HeroShip's ship_model. Because it stays fixed to the hull while cockpit_cam moves with
## G-force inertia, the pilot's view shifts naturally relative to the canopy struts, glass, and HOTAS.
##
## Features:
## - Hull-class presets ("shuttle", "freighter", "corvette") with matte anodized chamfered struts.
## - Curved sun-reactive canopy glass (shaders/cockpit_canopy_glass.gdshader).
## - Angled glare-shield coaming with 5 live status annunciators (DOCK, FA, GEAR, BST, SC)
##   and 3 hologram projector emitter bases.
## - Animated left throttle quadrant and right HOTAS flight stick driven by live flight state.
## - Soft console bounce OmniLight3D + subtle local-space velocity dust motes.

const CANOPY_SHADER_PATH := "res://shaders/cockpit_canopy_glass.gdshader"
const COCKPIT_GLB_DIR := "res://assets/models/cockpits/"

var preset: String = "shuttle"
var using_glb: bool = false

var _glass_mat: ShaderMaterial = null
var _throttle_pivot: Node3D = null
var _stick_pivot: Node3D = null
var _annunciators: Dictionary = {}  # key -> StandardMaterial3D
var _sockets: Dictionary = {}       # name -> Transform3D (in CockpitRig local space)
var _console_light: OmniLight3D = null
var _throttle_smooth: float = 0.0
var _stick_pitch: float = 0.0
var _stick_roll: float = 0.0
var _stick_yaw: float = 0.0
var _throttle_rest_pos: Vector3 = Vector3(-0.56, -0.51, -0.60)
var _base_light_col: Color = Color(1.0, 0.86, 0.62)
var _shield_hit: float = 0.0
var _shield_hit_uv: Vector2 = Vector2(0.5, 0.5)
var _hit_time: float = 0.0
var _hull_ratio: float = 1.0
var _built: bool = false


func _init(p_preset: String = "shuttle") -> void:
	name = "CockpitRig"
	preset = p_preset


func _ready() -> void:
	if not _built:
		build(preset)


static func preset_for_hull(hull_id: String, hull_def: Dictionary = {}) -> String:
	var id := hull_id.to_lower()
	if id.contains("beowulf") or id.contains("freighter") or id.contains("hauler"):
		return "freighter"
	if id.contains("linnet") or id.contains("wren") or id.contains("shuttle") or id.contains("starter"):
		return "shuttle"
	var plan: Dictionary = hull_def.get("plan", {})
	var len_m := float(plan.get("length_m", 20.0))
	if len_m >= 38.0:
		return "corvette"
	if len_m >= 26.0:
		return "freighter"
	return "shuttle"


func build(p_preset: String = "shuttle") -> void:
	preset = p_preset
	_built = true
	using_glb = false
	_throttle_pivot = null
	_stick_pivot = null
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_annunciators.clear()
	_sockets.clear()

	var is_freighter := (preset == "freighter")
	var is_corvette := (preset == "corvette")
	var accent_col := Color("#F5A623") if is_freighter else (Color("#2EC4B6") if preset == "shuttle" else Color("#FFB338"))

	# Default socket transforms (overridden if a bespoke Blender .glb provides matching Empty/Marker3D nodes)
	_sockets["RadarSocket"] = Transform3D(Basis.from_euler(Vector3(0.30, 0.0, 0.0)), Vector3(0.0, -0.32, -0.90))
	_sockets["NavSocket"] = Transform3D(Basis.from_euler(Vector3(0.12, 0.52, 0.0)), Vector3(-0.74, -0.14, -0.82))
	_sockets["ShipSocket"] = Transform3D(Basis.from_euler(Vector3(0.12, -0.52, 0.0)), Vector3(0.74, -0.14, -0.82))

	var glb_path := "%scockpit_%s.glb" % [COCKPIT_GLB_DIR, preset]
	if ResourceLoader.exists(glb_path):
		var packed := load(glb_path) as PackedScene
		if packed != null:
			var shell := packed.instantiate() as Node3D
			if shell != null:
				shell.name = "CockpitShellGLB"
				add_child(shell)
				using_glb = true
				_bind_glb_nodes(shell)

	if not using_glb:
		var mat_strut := _make_metal_mat(Color("#1A1E26"), 0.44, 0.58)
		var mat_coaming := _make_metal_mat(Color("#13161C"), 0.62, 0.28)
		var mat_grip := _make_metal_mat(Color("#17191E"), 0.78, 0.12)
		var mat_accent := _make_emit_mat(accent_col, 1.45)
		var mat_cyan := _make_emit_mat(Color("#2EC4B6"), 1.35)

		# 1. Matte anodized chamfered canopy struts
		_build_canopy_frame(mat_strut, mat_accent, is_freighter, is_corvette)

		# 2. Angled glare-shield coaming + 5 live annunciators + 3 holo projector bases
		_build_coaming(mat_coaming, mat_strut, mat_accent, mat_cyan, is_freighter)

		# 3. Animated HOTAS (left throttle quadrant + right flight stick)
		_build_hotas(mat_strut, mat_grip, mat_accent, mat_cyan)

	# Curved sun-reactive canopy glass (always procedural shader so sun glare & frost react live)
	_build_canopy_glass(accent_col)

	# Soft console instrument bounce light
	_console_light = OmniLight3D.new()
	_console_light.name = "ConsoleBounceLight"
	_console_light.position = Vector3(0.0, -0.18, -0.78)
	_base_light_col = accent_col.lerp(Color(1.0, 0.92, 0.80), 0.45)
	_console_light.light_color = _base_light_col
	_console_light.light_energy = 0.42
	_console_light.omni_range = 2.6
	_console_light.shadow_enabled = false
	add_child(_console_light)


func trigger_shield_hit(intensity: float = 1.0, uv: Vector2 = Vector2(0.5, 0.5)) -> void:
	_shield_hit = maxf(_shield_hit, clampf(intensity, 0.2, 1.0))
	_shield_hit_uv = uv


func set_hull_ratio(ratio: float) -> void:
	_hull_ratio = clampf(ratio, 0.0, 1.0)


func socket_transform(socket_name: String) -> Transform3D:
	return _sockets.get(socket_name, Transform3D.IDENTITY) as Transform3D


func _bind_glb_nodes(shell: Node3D) -> void:
	for node in shell.find_children("*", "", true, false):
		if not (node is Node3D):
			continue
		var n3 := node as Node3D
		var nm := String(n3.name)
		if nm == "ThrottlePivot":
			_throttle_pivot = n3
			_throttle_rest_pos = n3.position
		elif nm == "StickPivot":
			_stick_pivot = n3
		elif nm in ["RadarSocket", "NavSocket", "ShipSocket"]:
			var xf := Transform3D.IDENTITY
			var cur: Node = n3
			while cur != null and cur != self:
				if cur is Node3D:
					xf = (cur as Node3D).transform * xf
				cur = cur.get_parent()
			_sockets[nm] = xf
		elif nm.begins_with("Annunciator_") and n3 is MeshInstance3D:
			var key := nm.substr("Annunciator_".length()).to_lower()
			var pmat := _make_emit_mat(Color("#2A2F39"), 0.2)
			(n3 as MeshInstance3D).material_override = pmat
			_annunciators[key] = pmat
		if n3 is GeometryInstance3D:
			(n3 as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# --- Struts & Canopy Frame --------------------------------------------------------------------------------------

func _build_canopy_frame(mat_strut: Material, mat_accent: Material, is_freighter: bool, is_corvette: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var w_bot := 1.24 if is_freighter else (1.16 if is_corvette else 1.04)
	var w_top := 1.12 if is_freighter else (1.02 if is_corvette else 0.88)
	var y_top := 0.72 if is_freighter else (0.76 if is_corvette else 0.68)
	var z_front := -1.24
	var z_brow := -1.16
	var r_main := 0.044 if is_freighter else 0.036

	# Main upper brow arch (3 segments for a smooth chamfered curve)
	var brow_pts: Array[Vector3] = [
		Vector3(-w_top, y_top - 0.04, z_brow),
		Vector3(-w_top * 0.44, y_top + 0.05, z_brow - 0.05),
		Vector3(w_top * 0.44, y_top + 0.05, z_brow - 0.05),
		Vector3(w_top, y_top - 0.04, z_brow),
	]
	for i in brow_pts.size() - 1:
		_add_chamfer_strut(st, brow_pts[i], brow_pts[i + 1], r_main)

	# Left & Right A-pillars + overhead side rails sweeping back past the pilot's head
	for side in [-1.0, 1.0]:
		var p_dash := Vector3(side * w_bot, -0.36, z_front + 0.04)
		var p_mid := Vector3(side * (w_bot + 0.04), 0.22, z_front)
		var p_top := Vector3(side * w_top, y_top - 0.04, z_brow)
		var p_rear := Vector3(side * (w_top + 0.06), y_top + 0.02, -0.18)
		var p_side_low := Vector3(side * (w_bot + 0.14), -0.36, -0.25)
		_add_chamfer_strut(st, p_dash, p_mid, r_main)
		_add_chamfer_strut(st, p_mid, p_top, r_main)
		_add_chamfer_strut(st, p_top, p_rear, r_main * 1.05)
		_add_chamfer_strut(st, p_dash, p_side_low, r_main * 0.9)

		# Freighter gets Lakon-style angled lower corner braces; Corvette gets overhead cross-ribs
		if is_freighter:
			var p_brace := Vector3(side * (w_top * 0.62), y_top + 0.03, z_brow - 0.03)
			_add_chamfer_strut(st, p_mid, p_brace, r_main * 0.65)
		elif is_corvette:
			var p_rib := Vector3(side * (w_top * 0.44), y_top + 0.05, z_brow - 0.05)
			var p_rib_back := Vector3(side * (w_top * 0.46), y_top + 0.09, -0.20)
			_add_chamfer_strut(st, p_rib, p_rib_back, r_main * 0.7)

	st.generate_normals()
	var frame_mi := MeshInstance3D.new()
	frame_mi.name = "CanopyStruts"
	frame_mi.mesh = st.commit()
	frame_mi.material_override = mat_strut
	frame_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(frame_mi)

	# Thin recessed emissive trim strip under the brow arch
	var trim_st := SurfaceTool.new()
	trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_chamfer_strut(trim_st, brow_pts[1] + Vector3(0, -0.042, 0.01), brow_pts[2] + Vector3(0, -0.042, 0.01), 0.006)
	trim_st.generate_normals()
	var trim_mi := MeshInstance3D.new()
	trim_mi.name = "BrowAccentTrim"
	trim_mi.mesh = trim_st.commit()
	trim_mi.material_override = mat_accent
	trim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trim_mi)


func _build_canopy_glass(accent_col: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg_x := 16
	var seg_y := 8
	var radius := 1.42
	var half_yaw := 0.92
	var y_min := -0.44
	var y_max := 0.78

	for iy in seg_y:
		var v0 := float(iy) / float(seg_y)
		var v1 := float(iy + 1) / float(seg_y)
		var y0 := lerpf(y_min, y_max, v0)
		var y1 := lerpf(y_min, y_max, v1)
		for ix in seg_x:
			var u0 := float(ix) / float(seg_x)
			var u1 := float(ix + 1) / float(seg_x)
			var a0 := lerpf(-half_yaw, half_yaw, u0)
			var a1 := lerpf(-half_yaw, half_yaw, u1)
			var p00 := Vector3(sin(a0) * radius, y0, -cos(a0) * radius + 0.14)
			var p10 := Vector3(sin(a1) * radius, y0, -cos(a1) * radius + 0.14)
			var p01 := Vector3(sin(a0) * radius, y1, -cos(a0) * radius + 0.14)
			var p11 := Vector3(sin(a1) * radius, y1, -cos(a1) * radius + 0.14)
			_add_quad_uv(st, p00, p10, p11, p01, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))

	st.generate_normals()
	var glass_mi := MeshInstance3D.new()
	glass_mi.name = "CanopyGlass"
	glass_mi.mesh = st.commit()
	glass_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if ResourceLoader.exists(CANOPY_SHADER_PATH):
		_glass_mat = ShaderMaterial.new()
		_glass_mat.shader = load(CANOPY_SHADER_PATH) as Shader
		_glass_mat.set_shader_parameter("dash_glow_color", accent_col)
		glass_mi.material_override = _glass_mat
	else:
		var fallback := StandardMaterial3D.new()
		fallback.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fallback.albedo_color = Color(0.55, 0.80, 0.95, 0.08)
		glass_mi.material_override = fallback
	add_child(glass_mi)


# --- Glare-Shield Coaming, Annunciators & Projector Bases -------------------------------------------------------

func _build_coaming(mat_coaming: Material, mat_strut: Material, mat_accent: Material, mat_cyan: Material, is_freighter: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 10
	var half_w := 1.24 if is_freighter else 1.08
	for i in segs:
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var x0 := lerpf(-half_w, half_w, t0)
		var x1 := lerpf(-half_w, half_w, t1)
		var curve0 := absf(x0 / half_w) * 0.24
		var curve1 := absf(x1 / half_w) * 0.24
		var a0 := Vector3(x0, -0.37, -1.20 + curve0)
		var a1 := Vector3(x1, -0.37, -1.20 + curve1)
		var b0 := Vector3(x0 * 0.90, -0.39, -0.74 + curve0 * 0.85)
		var b1 := Vector3(x1 * 0.90, -0.39, -0.74 + curve1 * 0.85)
		var c0 := Vector3(x0 * 0.88, -0.58, -0.68 + curve0 * 0.80)
		var c1 := Vector3(x1 * 0.88, -0.58, -0.68 + curve1 * 0.80)
		_add_quad_uv(st, a0, a1, b1, b0, Vector2(t0, 0), Vector2(t1, 0), Vector2(t1, 1), Vector2(t0, 1))
		_add_quad_uv(st, b0, b1, c1, c0, Vector2(t0, 0), Vector2(t1, 0), Vector2(t1, 1), Vector2(t0, 1))
	st.generate_normals()
	var cowl := MeshInstance3D.new()
	cowl.name = "GlareShield"
	cowl.mesh = st.commit()
	cowl.material_override = mat_coaming
	cowl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cowl)

	# 5 live illuminated status annunciator pips tucked along the coaming brow
	var keys := ["dock", "fa", "gear", "boost", "sc"]
	for i in keys.size():
		var x := lerpf(-0.24, 0.24, float(i) / float(keys.size() - 1))
		var pip := MeshInstance3D.new()
		pip.name = "Annunciator_%s" % keys[i]
		var box := BoxMesh.new()
		box.size = Vector3(0.068, 0.014, 0.022)
		pip.mesh = box
		pip.position = Vector3(x, -0.378, -0.76)
		pip.rotation.x = 0.28
		var pmat := _make_emit_mat(Color("#2A2F39"), 0.2)
		pip.material_override = pmat
		pip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(pip)
		_annunciators[keys[i]] = pmat

	# 3 hologram projector emitter bases (center radar + left NAV + right SHIP)
	var emitters := [
		{"pos": Vector3(0.0, -0.372, -0.90), "r": 0.075, "mat": mat_accent},
		{"pos": Vector3(-0.74, -0.372, -0.82), "r": 0.052, "mat": mat_accent},
		{"pos": Vector3(0.74, -0.372, -0.82), "r": 0.052, "mat": mat_cyan},
	]
	for em: Dictionary in emitters:
		var base := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = float(em["r"])
		cyl.bottom_radius = float(em["r"]) * 1.18
		cyl.height = 0.024
		cyl.radial_segments = 12
		base.mesh = cyl
		base.position = em["pos"] as Vector3
		base.material_override = mat_strut
		base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(base)

		var lens := MeshInstance3D.new()
		var lcyl := CylinderMesh.new()
		lcyl.top_radius = float(em["r"]) * 0.72
		lcyl.bottom_radius = float(em["r"]) * 0.72
		lcyl.height = 0.008
		lcyl.radial_segments = 12
		lens.mesh = lcyl
		lens.position = (em["pos"] as Vector3) + Vector3(0, 0.013, 0)
		lens.material_override = em["mat"] as Material
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lens)


# --- Animated HOTAS Controls (Throttle + Stick) -----------------------------------------------------------------

func _build_hotas(mat_strut: Material, mat_grip: Material, mat_accent: Material, mat_cyan: Material) -> void:
	# Left Throttle Quadrant
	var t_housing := MeshInstance3D.new()
	var tbox := BoxMesh.new()
	tbox.size = Vector3(0.14, 0.06, 0.24)
	t_housing.mesh = tbox
	t_housing.position = Vector3(-0.56, -0.54, -0.60)
	t_housing.material_override = mat_strut
	t_housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(t_housing)

	_throttle_pivot = Node3D.new()
	_throttle_pivot.name = "ThrottlePivot"
	_throttle_pivot.position = Vector3(-0.56, -0.51, -0.60)
	add_child(_throttle_pivot)

	var t_arm := MeshInstance3D.new()
	var ac := BoxMesh.new()
	ac.size = Vector3(0.032, 0.11, 0.036)
	t_arm.mesh = ac
	t_arm.position = Vector3(0, 0.055, 0)
	t_arm.material_override = mat_strut
	t_arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_throttle_pivot.add_child(t_arm)

	var t_grip := MeshInstance3D.new()
	var gc := CylinderMesh.new()
	gc.top_radius = 0.026
	gc.bottom_radius = 0.026
	gc.height = 0.13
	gc.radial_segments = 10
	t_grip.mesh = gc
	t_grip.position = Vector3(0.015, 0.115, 0)
	t_grip.rotation.z = PI * 0.5
	t_grip.material_override = mat_grip
	t_grip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_throttle_pivot.add_child(t_grip)

	var t_pip := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(0.07, 0.008, 0.012)
	t_pip.mesh = pb
	t_pip.position = Vector3(0.015, 0.140, 0.014)
	t_pip.material_override = mat_accent
	t_pip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_throttle_pivot.add_child(t_pip)

	# Right HOTAS Flight Stick
	var s_base := MeshInstance3D.new()
	var sb := CylinderMesh.new()
	sb.top_radius = 0.052
	sb.bottom_radius = 0.072
	sb.height = 0.055
	sb.radial_segments = 12
	s_base.mesh = sb
	s_base.position = Vector3(0.56, -0.54, -0.60)
	s_base.material_override = mat_strut
	s_base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(s_base)

	_stick_pivot = Node3D.new()
	_stick_pivot.name = "StickPivot"
	_stick_pivot.position = Vector3(0.56, -0.51, -0.60)
	add_child(_stick_pivot)

	var s_shaft := MeshInstance3D.new()
	var sc := CylinderMesh.new()
	sc.top_radius = 0.020
	sc.bottom_radius = 0.024
	sc.height = 0.15
	sc.radial_segments = 10
	s_shaft.mesh = sc
	s_shaft.position = Vector3(0, 0.075, 0)
	s_shaft.material_override = mat_grip
	s_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stick_pivot.add_child(s_shaft)

	var s_head := MeshInstance3D.new()
	var sh := BoxMesh.new()
	sh.size = Vector3(0.044, 0.042, 0.056)
	s_head.mesh = sh
	s_head.position = Vector3(0, 0.155, -0.008)
	s_head.material_override = mat_strut
	s_head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stick_pivot.add_child(s_head)

	var s_hat := MeshInstance3D.new()
	var hat := CylinderMesh.new()
	hat.top_radius = 0.011
	hat.bottom_radius = 0.008
	hat.height = 0.012
	hat.radial_segments = 8
	s_hat.mesh = hat
	s_hat.position = Vector3(-0.008, 0.180, 0.006)
	s_hat.material_override = mat_cyan
	s_hat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stick_pivot.add_child(s_hat)


# --- Per-Frame Live Telemetry Update ----------------------------------------------------------------------------

func update_from_ship(ship: HeroShip, delta: float, sun_world_dir: Vector3 = Vector3.ZERO) -> void:
	if ship == null or not _built:
		return
	var local_vel := ship.global_transform.basis.inverse() * ship.linear_velocity
	var fwd_speed := -local_vel.z
	var speed_norm := clampf(fwd_speed / 120.0, -0.6, 1.2)
	if ship.gear == HeroShip.FlightGear.SUPERCRUISE:
		speed_norm = maxf(speed_norm, ship.sc_throttle)
	if ship.boost_active:
		speed_norm = 1.25

	var k := clampf(delta * 9.0, 0.0, 1.0)
	_throttle_smooth = lerpf(_throttle_smooth, speed_norm, k)
	_stick_pitch = lerpf(_stick_pitch, clampf(ship.angular_vel_local.x * 0.32, -0.34, 0.34), k)
	_stick_roll = lerpf(_stick_roll, clampf(-ship.angular_vel_local.z * 0.32, -0.34, 0.34), k)
	_stick_yaw = lerpf(_stick_yaw, clampf(ship.angular_vel_local.y * 0.25, -0.24, 0.24), k)

	if _throttle_pivot != null:
		_throttle_pivot.rotation.x = -_throttle_smooth * 0.38
		_throttle_pivot.position.z = _throttle_rest_pos.z - clampf(_throttle_smooth, -0.4, 1.0) * 0.045
	if _stick_pivot != null:
		_stick_pivot.rotation = Vector3(_stick_pitch, _stick_yaw, _stick_roll)

	# Annunciator LED states
	_set_pip("dock", Color("#F5A623") if (ship.docked or ship.departing) else Color("#242933"), 1.8 if (ship.docked or ship.departing) else 0.15)
	_set_pip("fa", Color("#2EC4B6") if ship.flight_assist else Color("#E63946"), 1.5 if ship.flight_assist else 2.2)
	var gear_col := Color("#52D88A") if ship.gear == HeroShip.FlightGear.DOCKING else (Color("#F5A623") if ship.gear == HeroShip.FlightGear.IMPULSE else Color("#3CE0F0"))
	_set_pip("gear", gear_col, 1.6)
	_set_pip("boost", Color("#FFB338") if ship.boost_active else Color("#242933"), 2.4 if ship.boost_active else 0.15)
	var sc_on := (ship.gear == HeroShip.FlightGear.SUPERCRUISE or ship.supercruise_spool > 0.02)
	_set_pip("sc", Color("#3CE0F0") if sc_on else Color("#242933"), (1.8 + ship.supercruise_spool * 1.2) if sc_on else 0.15)

	# Update canopy glass shader sun direction (real SpacePlayground._sun_dir), boost frost, shield ripple & hull cracks
	_hit_time += delta
	if _shield_hit > 0.0:
		_shield_hit = maxf(0.0, _shield_hit - delta * 1.8)
	var hull_dmg := clampf((0.45 - _hull_ratio) / 0.45, 0.0, 1.0)
	if _glass_mat != null:
		var sun_world := sun_world_dir.normalized() if sun_world_dir.length_squared() > 0.001 else Vector3(0.4, 0.5, -0.76).normalized()
		var sun_local := ship.global_transform.basis.inverse() * sun_world
		_glass_mat.set_shader_parameter("sun_dir_local", sun_local)
		_glass_mat.set_shader_parameter("boost_amount", 1.0 if ship.boost_active else ship.supercruise_spool)
		_glass_mat.set_shader_parameter("shield_hit_amount", _shield_hit)
		_glass_mat.set_shader_parameter("shield_hit_uv", _shield_hit_uv)
		_glass_mat.set_shader_parameter("hit_time", _hit_time)
		_glass_mat.set_shader_parameter("hull_damage_amount", hull_dmg)
	if _console_light != null:
		if hull_dmg > 0.2:
			var flicker := 0.72 + 0.28 * sin(_hit_time * 19.0) * sin(_hit_time * 7.3)
			_console_light.light_color = _base_light_col.lerp(Color(1.0, 0.28, 0.18), hull_dmg * 0.65)
			_console_light.light_energy = 0.42 * flicker
		else:
			_console_light.light_color = _base_light_col
			_console_light.light_energy = 0.42 + _shield_hit * 0.25


func _set_pip(key: String, col: Color, energy: float) -> void:
	if not _annunciators.has(key):
		return
	var m := _annunciators[key] as StandardMaterial3D
	m.albedo_color = col
	m.emission = col
	m.emission_energy_multiplier = energy


# --- Procedural Mesh Helpers ------------------------------------------------------------------------------------

static func _add_chamfer_strut(st: SurfaceTool, a: Vector3, b: Vector3, radius: float) -> void:
	var dir := b - a
	var length := dir.length()
	if length < 0.001:
		return
	var fwd := dir / length
	var up := Vector3.UP if absf(fwd.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var right := fwd.cross(up).normalized()
	up = right.cross(fwd).normalized()

	var sides := 6
	for i in sides:
		var ang0 := float(i) / float(sides) * TAU + PI / 6.0
		var ang1 := float(i + 1) / float(sides) * TAU + PI / 6.0
		var o0 := (right * cos(ang0) + up * sin(ang0)) * radius
		var o1 := (right * cos(ang1) + up * sin(ang1)) * radius
		_add_quad_uv(st, a + o0, a + o1, b + o1, b + o0, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))


static func _add_quad_uv(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2) -> void:
	st.set_uv(uv0); st.add_vertex(p0)
	st.set_uv(uv1); st.add_vertex(p1)
	st.set_uv(uv2); st.add_vertex(p2)
	st.set_uv(uv0); st.add_vertex(p0)
	st.set_uv(uv2); st.add_vertex(p2)
	st.set_uv(uv3); st.add_vertex(p3)


static func _make_metal_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


static func _make_emit_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.25
	return m
