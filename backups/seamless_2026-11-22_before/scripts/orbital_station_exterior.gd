class_name OrbitalStationExterior
extends Node3D

## Full-scale (32.8 km x 8.4 km) rotating Island 3 O'Neill station exterior built from b5_oneill.glb,
## wrapped with illuminated O'Neill Solarium Skylight strips, Observation Deck windows,
## a counter-rotating counterweight ring, and a non-rotating (0.0 roll) Berth A-1 axial docking hub.

const HULL_SCENE := preload("res://assets/models/b5_oneill.glb")
const WINDOW_SHADER := preload("res://shaders/station_exterior_windows.gdshader")
const PLATING_SHADER := preload("res://shaders/station_hull_plating.gdshader")

@export var station_scale: float = 100.0
@export var rpm: float = 0.5
@export var spin_enabled: bool = true

var spinning_drum: Node3D
var counterweight_ring: Node3D
var docking_hub: Node3D
var dock_target: Marker3D
var undock_spawn: Marker3D

## Berth A-1 hangar layout (hub-local metres). The hangar sits on the drum face and opens toward +Z.
const HANGAR_BACK_Z := 80.0
const HANGAR_MOUTH_Z := 200.0
const HANGAR_PAD_Z := 140.0
const HANGAR_HALF_W := 80.0
const HANGAR_HALF_H := 60.0

var _sun_dir := Vector3(0.42, 0.64, -0.58).normalized()
var _window_mats: Array[ShaderMaterial] = []


func _ready() -> void:
	_build_station()


func set_sun_direction(dir: Vector3) -> void:
	_sun_dir = dir.normalized()
	for m in _window_mats:
		if m != null:
			m.set_shader_parameter("sun_dir", _sun_dir)


func _build_station() -> void:
	var st_tint := Color(0.18, 0.26, 0.54)
	var hull_mats := {
		"B5_Hull": PS2MaterialLib.make_material(Color(0.84, 0.88, 0.94), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.28, false, true),
		"B5_Dark": PS2MaterialLib.make_material(Color(0.18, 0.23, 0.32), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.22, false, true),
		"B5_TrimBlue": PS2MaterialLib.make_material(Color(0.16, 0.36, 0.72), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.32, false, true),
		"B5_AccentOrange": PS2MaterialLib.make_material(Color(0.92, 0.52, 0.16), null, Vector2.ONE, Color(0.92, 0.52, 0.16), 0.22, st_tint, false, 0.0, 0.15, false, true),
		"B5_InteriorShell": PS2MaterialLib.make_material(Color(0.24, 0.34, 0.48), null, Vector2.ONE, Color.BLACK, 0.0, st_tint),
	}

	spinning_drum = Node3D.new()
	spinning_drum.name = "SpinningDrum"
	add_child(spinning_drum)

	counterweight_ring = Node3D.new()
	counterweight_ring.name = "CounterweightRing"
	add_child(counterweight_ring)

	# The drum gets procedural plating (it has no UVs); the counterweight keeps the flat materials.
	var drum_mats := hull_mats.duplicate()
	drum_mats["B5_Hull"] = _make_plating_mat(Color(0.84, 0.88, 0.94))
	drum_mats["B5_Dark"] = _make_plating_mat(Color(0.18, 0.23, 0.32))

	var glb := HULL_SCENE.instantiate()
	for child in glb.get_children():
		glb.remove_child(child)
		child.scale = Vector3.ONE * station_scale
		child.rotation.x = PI * 0.5
		if child.name.contains("Counterweight"):
			counterweight_ring.add_child(child)
			_apply_hull_materials(child, hull_mats)
		else:
			spinning_drum.add_child(child)
			_apply_hull_materials(child, drum_mats)
	glb.queue_free()

	_build_exterior_windows(st_tint)
	_build_drum_collars(st_tint, hull_mats["B5_AccentOrange"])
	_build_window_banks()
	_build_stationary_docking_hub(st_tint)


func _apply_hull_materials(node: Node, mat_map: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var orig := mi.get_active_material(si)
				var mname := orig.resource_name if orig != null else ""
				if mat_map.has(mname):
					mi.set_surface_override_material(si, mat_map[mname])
	for child in node.get_children():
		_apply_hull_materials(child, mat_map)


func _make_window_mat(mode: int, grid: Vector2, glow_col: Color, strength: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = WINDOW_SHADER
	mat.set_shader_parameter("window_mode", mode)
	mat.set_shader_parameter("mullion_color", Color(0.09, 0.13, 0.22))
	mat.set_shader_parameter("grid_scale", grid)
	mat.set_shader_parameter("emissive_strength", strength)
	mat.set_shader_parameter("sun_dir", _sun_dir)
	mat.set_shader_parameter("interior_glow_col", glow_col)
	_window_mats.append(mat)
	return mat


func _build_exterior_windows(st_tint: Color) -> void:
	var s := station_scale
	var mat_solarium := _make_window_mat(0, Vector2(10.0, 26.0), Color(0.32, 0.88, 0.96), 1.35)
	var mat_obs_rib := _make_window_mat(1, Vector2(14.0, 72.0), Color(1.0, 0.84, 0.48), 1.55)
	var mat_obs_ring := _make_window_mat(1, Vector2(160.0, 6.0), Color(1.0, 0.84, 0.48), 1.65)
	var mat_obs_shoulder := _make_window_mat(1, Vector2(120.0, 5.0), Color(0.45, 0.92, 1.0), 1.60)
	var mat_frame := PS2MaterialLib.make_material(Color(0.16, 0.36, 0.72), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.35, false, true)

	# 1. Three Colossal Longitudinal O'Neill Solarium Skylight Strips (Aft & Fore bays)
	var st_sol := SurfaceTool.new()
	st_sol.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r_sky := 42.42 * s
	var ang_half_sky := deg_to_rad(15.5)
	for i in range(3):
		var center_a := float(i) * TAU / 3.0
		_add_cyl_arc_patch(st_sol, r_sky, r_sky, center_a - ang_half_sky, center_a + ang_half_sky, 24.0 * s, 108.0 * s, 8, 6)
		_add_cyl_arc_patch(st_sol, r_sky, r_sky, center_a - ang_half_sky, center_a + ang_half_sky, -104.0 * s, -24.0 * s, 8, 6)
	var sol_mi := MeshInstance3D.new()
	sol_mi.name = "ExteriorSolariumSkylights"
	sol_mi.mesh = st_sol.commit()
	sol_mi.material_override = mat_solarium
	sol_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spinning_drum.add_child(sol_mi)

	# 2. Three Midship Rib Observation Deck Galleries (between the giant skylights)
	var st_rib := SurfaceTool.new()
	st_rib.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r_rib := 42.46 * s
	var ang_half_rib := deg_to_rad(7.5)
	for i in range(3):
		var center_a := float(i) * TAU / 3.0 + TAU / 6.0
		_add_cyl_arc_patch(st_rib, r_rib, r_rib, center_a - ang_half_rib, center_a + ang_half_rib, 24.0 * s, 104.0 * s, 4, 8)
		_add_cyl_arc_patch(st_rib, r_rib, r_rib, center_a - ang_half_rib, center_a + ang_half_rib, -102.0 * s, -24.0 * s, 4, 8)
	var rib_mi := MeshInstance3D.new()
	rib_mi.name = "ExteriorMidshipWindows"
	rib_mi.mesh = st_rib.commit()
	rib_mi.material_override = mat_obs_rib
	rib_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spinning_drum.add_child(rib_mi)

	# 3. Fore Shoulder Concourse Observation Decks (Z = +114..+135 * scale, matching hull taper 42->36)
	var st_sh := SurfaceTool.new()
	st_sh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r_sh0 := 41.78 * s
	var r_sh1 := 36.96 * s
	_add_cyl_arc_patch(st_sh, r_sh0, r_sh1, 0.0, TAU, 114.0 * s, 135.0 * s, 48, 2)
	var sh_mi := MeshInstance3D.new()
	sh_mi.name = "ForeShoulderObservationDecks"
	sh_mi.mesh = st_sh.commit()
	sh_mi.material_override = mat_obs_shoulder
	sh_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spinning_drum.add_child(sh_mi)

	# Cobalt collar frame ring accentuating the Fore Shoulder Decks
	var st_fr := SurfaceTool.new()
	st_fr.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl_arc_patch(st_fr, 42.52 * s, 42.52 * s, 0.0, TAU, 109.0 * s, 112.5 * s, 48, 1)
	_add_cyl_arc_patch(st_fr, 42.52 * s, 42.52 * s, 0.0, TAU, -114.0 * s, -111.0 * s, 48, 1)
	var fr_mi := MeshInstance3D.new()
	fr_mi.name = "HullWindowTrimRings"
	fr_mi.mesh = st_fr.commit()
	fr_mi.material_override = mat_frame
	fr_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spinning_drum.add_child(fr_mi)

	# 4. Aft Habitat Observation Ring (Z = -123..-115 * scale)
	var st_aft := SurfaceTool.new()
	st_aft.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl_arc_patch(st_aft, 42.46 * s, 42.46 * s, 0.0, TAU, -123.0 * s, -115.0 * s, 48, 1)
	var aft_mi := MeshInstance3D.new()
	aft_mi.name = "AftHabitatWindows"
	aft_mi.mesh = st_aft.commit()
	aft_mi.material_override = mat_obs_ring
	aft_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spinning_drum.add_child(aft_mi)

	# 5. Counterweight Outer Rim Observation Gallery (R = 56.25 * scale, Z = -5.8..+5.8 * scale)
	var st_cw := SurfaceTool.new()
	st_cw.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl_arc_patch(st_cw, 56.48 * s, 56.48 * s, 0.0, TAU, -5.8 * s, 5.8 * s, 48, 1)
	var cw_mi := MeshInstance3D.new()
	cw_mi.name = "CounterweightRimWindows"
	cw_mi.mesh = st_cw.commit()
	cw_mi.material_override = mat_obs_ring
	cw_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	counterweight_ring.add_child(cw_mi)

	# 6. Navigation Strobe Beacon Halos on Spinning Drum & Counterweight Tips
	var drum_halos: Array[Dictionary] = []
	for i in range(6):
		var a := float(i) * TAU / 6.0
		drum_halos.append({
			"pos": Vector3(cos(a) * 42.6 * s, sin(a) * 42.6 * s, 108.0 * s),
			"size": 240.0,
			"color": Color(0.32, 0.90, 1.0, 0.85) if (i & 1) == 0 else Color(1.0, 0.62, 0.22, 0.85),
			"pulse_speed": 1.8,
			"phase": float(i) * 0.7,
		})
	GlowHaloLib.build_halos(spinning_drum, "DrumBeaconHalos", drum_halos)

	var cw_halos: Array[Dictionary] = []
	for i in range(4):
		var a := float(i) * TAU / 4.0
		cw_halos.append({
			"pos": Vector3(cos(a) * 65.5 * s, sin(a) * 65.5 * s, 0.0),
			"size": 320.0,
			"color": Color(1.0, 0.58, 0.18, 0.90),
			"pulse_speed": 2.2,
			"phase": float(i) * 1.1,
		})
	GlowHaloLib.build_halos(counterweight_ring, "CounterweightBeaconHalos", cw_halos)


func _make_plating_mat(color: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PLATING_SHADER
	mat.set_shader_parameter("base_color", color)
	return mat


# Thick ribbed collars at each bay joint, with an orange accent band (reference: segmented drum rings).
func _build_drum_collars(st_tint: Color, mat_orange: Material) -> void:
	var s := station_scale
	var mat_collar := PS2MaterialLib.make_material(Color(0.50, 0.56, 0.66), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.30, false, true)
	var rib_count := 48
	var rib_box := BoxMesh.new()
	rib_box.size = Vector3(0.7 * s, 0.35 * s, 1.4 * s)   # tangential, radial, axial

	for z_c: float in [24.0, -24.0, 104.0, -104.0]:
		var st_band := SurfaceTool.new()
		st_band.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add_cyl_arc_patch(st_band, 42.7 * s, 42.7 * s, 0.0, TAU, (z_c - 0.6) * s, (z_c + 0.6) * s, 48, 1)
		var band_mi := MeshInstance3D.new()
		band_mi.name = "DrumCollarBand_%d" % int(z_c)
		band_mi.mesh = st_band.commit()
		band_mi.material_override = mat_collar
		band_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spinning_drum.add_child(band_mi)

		var st_acc := SurfaceTool.new()
		st_acc.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add_cyl_arc_patch(st_acc, 43.0 * s, 43.0 * s, 0.0, TAU, (z_c - 0.12) * s, (z_c + 0.12) * s, 48, 1)
		var acc_mi := MeshInstance3D.new()
		acc_mi.name = "DrumCollarAccent_%d" % int(z_c)
		acc_mi.mesh = st_acc.commit()
		acc_mi.material_override = mat_orange
		acc_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spinning_drum.add_child(acc_mi)

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = rib_box
		mm.instance_count = rib_count
		for i in range(rib_count):
			var a := float(i) * TAU / float(rib_count)
			var origin := Vector3(cos(a) * 42.85 * s, sin(a) * 42.85 * s, z_c * s)
			mm.set_instance_transform(i, Transform3D(Basis(Vector3(0, 0, 1), a - PI * 0.5), origin))
		var ribs := MultiMeshInstance3D.new()
		ribs.name = "DrumCollarRibs_%d" % int(z_c)
		ribs.multimesh = mm
		ribs.material_override = mat_collar
		ribs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spinning_drum.add_child(ribs)


# Rectangular window banks set into the plating between the skylights and observation ribs (reference: window blocks).
func _build_window_banks() -> void:
	var s := station_scale
	var mat_bank := _make_window_mat(1, Vector2(8.0, 14.0), Color(1.0, 0.84, 0.48), 1.2)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 42.44 * s
	var half := deg_to_rad(5.0)
	for i in range(6):
		var c := deg_to_rad(30.0) + float(i) * TAU / 6.0
		_add_cyl_arc_patch(st, r, r, c - half, c + half, 34.0 * s, 62.0 * s, 3, 4)
		_add_cyl_arc_patch(st, r, r, c - half, c + half, -62.0 * s, -34.0 * s, 3, 4)
	var mi := MeshInstance3D.new()
	mi.name = "ExteriorWindowBanks"
	mi.mesh = st.commit()
	mi.material_override = mat_bank
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spinning_drum.add_child(mi)


func _build_stationary_docking_hub(st_tint: Color) -> void:
	docking_hub = Node3D.new()
	docking_hub.name = "StationaryDockingHub"
	docking_hub.position = Vector3(0.0, 0.0, 168.0 * station_scale)
	add_child(docking_hub)

	var mat_hull := PS2MaterialLib.make_material(Color(0.86, 0.90, 0.95), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.32, false, true)
	var mat_cobalt := PS2MaterialLib.make_material(Color(0.16, 0.36, 0.76), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.35, false, true)
	var mat_dark := PS2MaterialLib.make_material(Color(0.16, 0.20, 0.28), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.25, false, true)
	var mat_cyan := PS2MaterialLib.make_material(Color(0.28, 0.92, 1.0), null, Vector2.ONE, Color(0.28, 0.92, 1.0), 1.85, st_tint)
	var mat_amber := PS2MaterialLib.make_material(Color(1.0, 0.64, 0.20), null, Vector2.ONE, Color(1.0, 0.64, 0.20), 1.65, st_tint)
	var mat_atc_win := _make_window_mat(1, Vector2(18.0, 3.0), Color(0.45, 0.94, 1.0), 1.75)

	# 1. Stationary Cylindrical Docking Drum (outer_r = 120m, inner_r = 48m, Z = -90..+90m)
	var st_drum := SurfaceTool.new()
	st_drum.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl_arc_patch(st_drum, 120.0, 120.0, 0.0, TAU, -90.0, 90.0, 16, 1)
	var drum_mi := MeshInstance3D.new()
	drum_mi.name = "DockingDrumOuter"
	drum_mi.mesh = st_drum.commit()
	drum_mi.material_override = mat_hull
	docking_hub.add_child(drum_mi)

	# Berth A-1 hangar: an enclosed bay that protrudes from the drum face. The ship sits on a pad
	# inside, and leaves and enters through the open mouth at HANGAR_MOUTH_Z (hub-local).
	# Interior is HANGAR_HALF_W wide and HANGAR_HALF_H tall, sized for the 46 x 46 x 65 m Corvette.
	var hz := (HANGAR_BACK_Z + HANGAR_MOUTH_Z) * 0.5
	var hd := HANGAR_MOUTH_Z - HANGAR_BACK_Z
	var wall_out := HANGAR_HALF_W + 4.0
	_add_box_mesh(docking_hub, "BayCeiling", Vector3(0.0, HANGAR_HALF_H + 4.0, hz), Vector3(wall_out * 2.0, 8.0, hd), mat_hull)
	_add_box_mesh(docking_hub, "BayFloor", Vector3(0.0, -HANGAR_HALF_H - 4.0, hz), Vector3(wall_out * 2.0, 8.0, hd), mat_dark)
	for sx: float in [-1.0, 1.0]:
		_add_box_mesh(docking_hub, "BayWall_%d" % int(sx), Vector3(sx * wall_out, 0.0, hz), Vector3(8.0, HANGAR_HALF_H * 2.0 + 8.0, hd), mat_hull)
		# Mouth posts: the open side of the bay is the gap between these
		_add_box_mesh(docking_hub, "BayPost_%d" % int(sx), Vector3(sx * (HANGAR_HALF_W - 4.0), 0.0, HANGAR_MOUTH_Z), Vector3(8.0, HANGAR_HALF_H * 2.0 + 8.0, 14.0), mat_amber)
	_add_box_mesh(docking_hub, "BayLint", Vector3(0.0, HANGAR_HALF_H - 4.0, HANGAR_MOUTH_Z), Vector3(HANGAR_HALF_W * 2.0 + 16.0, 16.0, 14.0), mat_cyan)
	_add_box_mesh(docking_hub, "BayBackWall", Vector3(0.0, 0.0, HANGAR_BACK_Z - 2.0), Vector3(wall_out * 2.0, HANGAR_HALF_H * 2.0 + 8.0, 4.0), mat_dark)

	# Landing pad and floor guide lights from the mouth to the pad
	_add_box_mesh(docking_hub, "BayLandingPad", Vector3(0.0, -HANGAR_HALF_H + 0.5, HANGAR_PAD_Z), Vector3(64.0, 1.0, 96.0), mat_amber)
	for gx: float in [-1.0, 1.0]:
		_add_box_mesh(docking_hub, "BayGuideLight_%d" % int(gx), Vector3(gx * (HANGAR_HALF_W - 6.0), -HANGAR_HALF_H + 0.8, (HANGAR_PAD_Z + HANGAR_MOUTH_Z) * 0.5), Vector3(2.0, 0.6, HANGAR_MOUTH_Z - HANGAR_PAD_Z), mat_cyan)

	# 2. Four Stationary Radial Anchor Trusses extending inside the 1,200m rotating collar (with bearing gap)
	for i in range(4):
		var a := float(i) * TAU / 4.0 + PI * 0.25
		var arm := MeshInstance3D.new()
		arm.name = "StationaryAnchorArm_%d" % i
		var abox := BoxMesh.new()
		abox.size = Vector3(1080.0, 26.0, 38.0)
		arm.mesh = abox
		arm.material_override = mat_cobalt if (i & 1) == 0 else mat_hull
		arm.position = Vector3(cos(a) * 640.0, sin(a) * 640.0, -20.0)
		arm.rotation.z = a
		docking_hub.add_child(arm)

	# 3. Stationary ATC Observation Tower perched upright (0.0 roll) above the docking drum
	_add_box_mesh(docking_hub, "ATC_TowerCore", Vector3(0.0, 134.0, 20.0), Vector3(44.0, 44.0, 52.0), mat_hull)
	_add_box_mesh(docking_hub, "ATC_TowerGlass", Vector3(0.0, 142.0, 20.0), Vector3(46.5, 16.0, 54.5), mat_atc_win)
	_add_box_mesh(docking_hub, "ATC_TowerRoof", Vector3(0.0, 159.0, 20.0), Vector3(52.0, 8.0, 58.0), mat_cobalt)

	# 4. Five Illuminated Approach Corridor Guide Rings (leading straight into Berth A-1)
	var guide_halos: Array[Dictionary] = [
		{"pos": Vector3(0.0, 168.0, 20.0), "size": 52.0, "color": Color(1.0, 0.24, 0.16, 0.92), "pulse_speed": 2.2, "phase": 0.0},
	]
	for ri in range(5):
		var gz := 260.0 + float(ri) * 260.0
		var ring_mi := MeshInstance3D.new()
		ring_mi.name = "ApproachRing_%d" % ri
		var rt := TorusMesh.new()
		rt.inner_radius = 68.0
		rt.outer_radius = 75.0
		rt.rings = 16
		rt.ring_segments = 6
		ring_mi.mesh = rt
		ring_mi.rotation.x = PI * 0.5
		ring_mi.position = Vector3(0.0, 0.0, gz)
		ring_mi.material_override = mat_cyan if (ri & 1) == 0 else mat_amber
		docking_hub.add_child(ring_mi)
		for bi in range(4):
			var ba := float(bi) * TAU / 4.0 + PI * 0.25
			guide_halos.append({
				"pos": Vector3(cos(ba) * 75.0, sin(ba) * 75.0, gz),
				"size": 32.0,
				"color": Color(0.28, 0.92, 1.0, 0.85) if (ri & 1) == 0 else Color(1.0, 0.68, 0.22, 0.85),
				"pulse_speed": 2.8,
				"phase": float(ri) * 0.65,
			})
	GlowHaloLib.build_halos(docking_hub, "DockHubHalos", guide_halos)

	# 5. DockTarget: the pad inside the hangar. Ship origin sits 23 m above the floor (its hull
	# extends 23 m either side of origin). -Z points into the bay, +Z out through the mouth.
	dock_target = Marker3D.new()
	dock_target.name = "DockTarget"
	dock_target.position = Vector3(0.0, -HANGAR_HALF_H + 23.0, HANGAR_PAD_Z)
	docking_hub.add_child(dock_target)

	# UndockSpawn: just outside the mouth, on the approach axis
	undock_spawn = Marker3D.new()
	undock_spawn.name = "UndockSpawn"
	undock_spawn.position = Vector3(0.0, 0.0, HANGAR_MOUTH_Z + 220.0)
	docking_hub.add_child(undock_spawn)


func _add_box_mesh(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_cyl_arc_patch(
	st: SurfaceTool,
	r0: float,
	r1: float,
	a_start: float,
	a_end: float,
	z_start: float,
	z_end: float,
	u_segs: int,
	z_segs: int
) -> void:
	for j in range(z_segs):
		var tz0 := float(j) / float(z_segs)
		var tz1 := float(j + 1) / float(z_segs)
		var za := lerpf(z_start, z_end, tz0)
		var zb := lerpf(z_start, z_end, tz1)
		var ra := lerpf(r0, r1, tz0)
		var rb := lerpf(r0, r1, tz1)
		for i in range(u_segs):
			var tu0 := float(i) / float(u_segs)
			var tu1 := float(i + 1) / float(u_segs)
			var aa := lerpf(a_start, a_end, tu0)
			var ab := lerpf(a_start, a_end, tu1)

			var p00 := Vector3(ra * cos(aa), ra * sin(aa), za)
			var p10 := Vector3(ra * cos(ab), ra * sin(ab), za)
			var p11 := Vector3(rb * cos(ab), rb * sin(ab), zb)
			var p01 := Vector3(rb * cos(aa), rb * sin(aa), zb)

			_push_outward_quad(
				st, p00, p10, p11, p01,
				Vector2(tu0, tz0), Vector2(tu1, tz0), Vector2(tu1, tz1), Vector2(tu0, tz1)
			)


func _push_outward_quad(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2, uvd: Vector2
) -> void:
	# Outward-facing CW winding for Godot 4 (matching PromenadeHubGen._push_quad_uv)
	_push_tri_uv(st, a, d, c, uva, uvd, uvc)
	_push_tri_uv(st, a, c, b, uva, uvc, uvb)


func _push_tri_uv(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2
) -> void:
	var n := (c - a).cross(b - a)
	n = n.normalized() if n.length_squared() > 1e-8 else Vector3.UP
	st.set_normal(n)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_uv(uvb)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_uv(uvc)
	st.add_vertex(c)


func get_station_waypoints() -> Array[Dictionary]:
	var s := station_scale
	return [
		{
			"name": "BERTH A-1 DOCKING",
			"short": "BERTH",
			"pos": Vector3(0.0, -HANGAR_HALF_H + 23.0, 168.0 * s + HANGAR_PAD_Z),
			"is_dock": true,
		},
		{
			"name": "FORE SOLARIUM WINDOWS",
			"short": "SOLAR",
			"pos": Vector3(5400.0, 1200.0, 7200.0),
			"is_dock": false,
		},
		{
			"name": "COUNTERWEIGHT RING",
			"short": "RING",
			"pos": Vector3(7200.0, 1800.0, 0.0),
			"is_dock": false,
		},
		{
			"name": "AFT RADIATOR SPIRES",
			"short": "AFT",
			"pos": Vector3(-5600.0, 2200.0, -13500.0),
			"is_dock": false,
		},
		{
			"name": "WOLF 359 JUMP BUOY",
			"short": "JUMP",
			"pos": Vector3(-4200.0, 1400.0, 29500.0),
			"is_dock": false,
		},
	]


func resolve_ship_collision(ship_rel_pos: Vector3, ship_vel: Vector3) -> Dictionary:
	# Analytical shell collision around the 32.8km O'Neill drum while keeping the fore docking mouth open.
	var s := station_scale
	var z_min := -158.0 * s
	var z_max := 166.5 * s
	if ship_rel_pos.z >= z_min and ship_rel_pos.z <= z_max:
		var shell_r := 42.6 * s
		if absf(ship_rel_pos.z) <= 10.5 * s:
			shell_r = 65.5 * s
		elif ship_rel_pos.z > 138.0 * s:
			shell_r = lerpf(36.5 * s, 17.0 * s, clampf((ship_rel_pos.z - 138.0 * s) / (28.5 * s), 0.0, 1.0))
		var r_xy := Vector2(ship_rel_pos.x, ship_rel_pos.y)
		var dist := r_xy.length()
		if dist < shell_r:
			var n2 := r_xy.normalized() if dist > 1.0 else Vector2.UP
			var normal := Vector3(n2.x, n2.y, 0.0)
			var push := normal * (shell_r - dist + 8.0)
			var vn := ship_vel.dot(normal)
			var new_vel := ship_vel
			if vn < 0.0:
				new_vel -= normal * (vn * 1.35)
			return {"hit": true, "push": push, "vel": new_vel, "impact": absf(vn)}
	return {"hit": false, "push": Vector3.ZERO, "vel": ship_vel, "impact": 0.0}


func _physics_process(delta: float) -> void:
	if not spin_enabled:
		return
	var omega := (rpm * TAU) / 60.0
	if spinning_drum != null:
		spinning_drum.rotate_z(omega * delta)
	if counterweight_ring != null:
		counterweight_ring.rotate_z(-omega * delta)
