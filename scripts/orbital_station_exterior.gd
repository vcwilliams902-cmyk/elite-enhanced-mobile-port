class_name OrbitalStationExterior
extends Node3D

## Full-scale (32.8 km x 8.4 km) rotating Island 3 O'Neill station exterior built from b5_oneill.glb,
## wrapped with illuminated O'Neill Solarium Skylight strips, Observation Deck windows,
## a counter-rotating counterweight ring, and a non-rotating (0.0 roll) axial docking hub with the mail slot.
## The habitat interior is added inside spinning_drum by SpacePlayground, so this is the one station in the scene:
## ships fly in through the slot (StationPort) and land on the pad inside.

const HULL_SCENE := preload("res://assets/models/b5_oneill.glb")
const ALT_SCENE_PATHS := {
	"CORIOLIS": "res://assets/models/stations/station_coriolis.glb",
	"RING": "res://assets/models/stations/station_ring.glb",
	"OUTPOST": "res://assets/models/stations/station_outpost.glb",
}
const WINDOW_SHADER := preload("res://shaders/station_exterior_windows.gdshader")
const PLATING_SHADER := preload("res://shaders/station_hull_plating.gdshader")
const OrbitalInfra := preload("res://scripts/orbital_infrastructure.gd")

@export var station_scale: float = 100.0
@export var rpm: float = 0.5
@export var spin_enabled: bool = true

var archetype: String = "ONEILL"
var spinning_drum: Node3D
var counterweight_ring: Node3D
var docking_hub: Node3D
var drum_exterior: Node3D   # outside surfaces of the drum, hidden while the ship is deep inside
var orbital_infra: Node3D   # Babylon 5 dorsal spine, aft solar wings, Zero-G capital dock, refueling depot & drydocks
var flight_volume: StationFlightVolume
## Berth ring (StationBerths): berth id -> Marker3D at the docked ship's pose, and "platform" -> the transit platform.
var berth_markers: Dictionary = {}
var drum_angle: float = 0.0

var _sun_dir := Vector3(0.42, 0.64, -0.58).normalized()
var _window_mats: Array[ShaderMaterial] = []
var _alt_exteriors: Dictionary = {}


func _ready() -> void:
	_build_station()


## Swap the visible orbital exterior mesh for a system's station archetype ("ONEILL", "CORIOLIS", "RING", "OUTPOST").
func set_archetype(type_id: String) -> void:
	var key := type_id.to_upper()
	if not ALT_SCENE_PATHS.has(key):
		key = "ONEILL"
	archetype = key
	var is_oneill := key == "ONEILL"
	if drum_exterior != null:
		drum_exterior.visible = is_oneill
	if counterweight_ring != null:
		counterweight_ring.visible = is_oneill
	if orbital_infra != null:
		orbital_infra.visible = is_oneill
	for k in _alt_exteriors.keys().duplicate():
		if String(k) == key:
			var keep_node := _alt_exteriors[k] as Node3D
			if keep_node != null:
				keep_node.visible = true
		else:
			var old_node := _alt_exteriors[k] as Node3D
			if old_node != null and is_instance_valid(old_node):
				if old_node.get_parent() != null:
					old_node.get_parent().remove_child(old_node)
				old_node.queue_free()
			_alt_exteriors.erase(k)
	if not is_oneill and not _alt_exteriors.has(key):
		var packed := load(String(ALT_SCENE_PATHS[key])) as PackedScene
		if packed != null and spinning_drum != null:
			var inst := packed.instantiate() as Node3D
			inst.name = "AltExterior_%s" % key
			inst.scale = Vector3.ONE * station_scale
			spinning_drum.add_child(inst)
			_alt_exteriors[key] = inst
	match key:
		"OUTPOST":
			rpm = 0.0
		"CORIOLIS":
			rpm = 0.65
		"RING":
			rpm = 0.45
		_:
			rpm = 0.5


## Show or hide whichever station exterior archetype is currently active (hidden when deep inside the habitat).
func set_exterior_visible(show: bool) -> void:
	var is_oneill := archetype == "ONEILL"
	if drum_exterior != null:
		drum_exterior.visible = show and is_oneill
	if counterweight_ring != null:
		counterweight_ring.visible = show and is_oneill
	if orbital_infra != null:
		orbital_infra.visible = show and is_oneill
	for k in _alt_exteriors.keys():
		var node := _alt_exteriors[k] as Node3D
		if node != null:
			node.visible = show and (String(k) == archetype)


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
	drum_exterior = Node3D.new()
	drum_exterior.name = "DrumExterior"
	spinning_drum.add_child(drum_exterior)

	counterweight_ring = Node3D.new()
	counterweight_ring.name = "CounterweightRing"
	add_child(counterweight_ring)

	# Apply Hero v3 triplanar ceramic Aztec + dark graphite louvre plating to drum & counterweight
	var drum_mats := hull_mats.duplicate()
	drum_mats["B5_Hull"] = _make_plating_mat(Color(0.90, 0.89, 0.86), 0.18, false)
	drum_mats["B5_Dark"] = _make_plating_mat(Color(0.24, 0.27, 0.32), 0.42, true)
	drum_mats["B5_TrimBlue"] = _make_plating_mat(Color(0.18, 0.38, 0.72), 0.28, false)
	hull_mats["B5_Hull"] = drum_mats["B5_Hull"]
	hull_mats["B5_Dark"] = drum_mats["B5_Dark"]
	hull_mats["B5_TrimBlue"] = drum_mats["B5_TrimBlue"]

	var glb := HULL_SCENE.instantiate()
	for child in glb.get_children():
		glb.remove_child(child)
		child.scale = Vector3.ONE * station_scale
		child.rotation.x = PI * 0.5
		if child.name.contains("Counterweight"):
			counterweight_ring.add_child(child)
			_apply_hull_materials(child, hull_mats)
		else:
			drum_exterior.add_child(child)
			ONeillStation.strip_interior_shell(child)
			_apply_hull_materials(child, drum_mats)
	glb.queue_free()

	_build_exterior_windows(st_tint)
	_build_drum_collars(st_tint, hull_mats["B5_AccentOrange"])
	_build_window_banks()
	_build_stationary_docking_hub(st_tint)
	orbital_infra = OrbitalInfra.build(self)
	StationPort.build_drum_part(spinning_drum)
	berth_markers = StationBerths.build(spinning_drum)
	flight_volume = StationFlightVolume.new()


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
	drum_exterior.add_child(sol_mi)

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
	drum_exterior.add_child(rib_mi)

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
	drum_exterior.add_child(sh_mi)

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
	drum_exterior.add_child(fr_mi)

	# 4. Aft Habitat Observation Ring (Z = -123..-115 * scale)
	var st_aft := SurfaceTool.new()
	st_aft.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cyl_arc_patch(st_aft, 42.46 * s, 42.46 * s, 0.0, TAU, -123.0 * s, -115.0 * s, 48, 1)
	var aft_mi := MeshInstance3D.new()
	aft_mi.name = "AftHabitatWindows"
	aft_mi.mesh = st_aft.commit()
	aft_mi.material_override = mat_obs_ring
	aft_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drum_exterior.add_child(aft_mi)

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
	GlowHaloLib.build_halos(drum_exterior, "DrumBeaconHalos", drum_halos)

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


func _make_plating_mat(color: Color, metal: float = 0.22, dark_louvre: bool = false) -> Material:
	var alb_path := "res://assets/models/ships/dark_plate.png" if dark_louvre else "res://assets/models/ships/hero_v3_aztec.png"
	var rgh_path := "res://assets/models/ships/dark_plate_rough.png" if dark_louvre else "res://assets/models/ships/hero_v3_aztec_rough.png"
	var nrm_path := "res://assets/models/ships/dark_plate_normal.png" if dark_louvre else "res://assets/models/ships/hero_v3_aztec_normal.png"
	if ResourceLoader.exists(alb_path) and ResourceLoader.exists(nrm_path):
		var sm := StandardMaterial3D.new()
		sm.albedo_color = color
		sm.albedo_texture = load(alb_path) as Texture2D
		if ResourceLoader.exists(rgh_path):
			sm.roughness_texture = load(rgh_path) as Texture2D
		sm.normal_enabled = true
		sm.normal_texture = load(nrm_path) as Texture2D
		sm.normal_scale = 0.80 if dark_louvre else 0.75
		sm.metallic = metal
		sm.roughness = 0.82 if dark_louvre else 0.85
		sm.uv1_triplanar = true
		var uv_sc := 0.024 if dark_louvre else 0.018
		sm.uv1_scale = Vector3(uv_sc, uv_sc, uv_sc)  # crisp monumental megastructure hull plates in local station units
		return sm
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
		drum_exterior.add_child(band_mi)

		var st_acc := SurfaceTool.new()
		st_acc.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add_cyl_arc_patch(st_acc, 43.0 * s, 43.0 * s, 0.0, TAU, (z_c - 0.12) * s, (z_c + 0.12) * s, 48, 1)
		var acc_mi := MeshInstance3D.new()
		acc_mi.name = "DrumCollarAccent_%d" % int(z_c)
		acc_mi.mesh = st_acc.commit()
		acc_mi.material_override = mat_orange
		acc_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		drum_exterior.add_child(acc_mi)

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
		drum_exterior.add_child(ribs)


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
	drum_exterior.add_child(mi)


func _build_stationary_docking_hub(st_tint: Color) -> void:
	docking_hub = Node3D.new()
	docking_hub.name = "StationaryDockingHub"
	docking_hub.position = Vector3(0.0, 0.0, 168.0 * station_scale)
	# Mounted on spinning_drum so the mail slot rotates with the station (classic Elite Coriolis / O'Neill docking)
	spinning_drum.add_child(docking_hub)

	var mat_hull := _make_plating_mat(Color(0.90, 0.89, 0.86), 0.18, false)
	var mat_cobalt := _make_plating_mat(Color(0.18, 0.38, 0.72), 0.28, false)
	var mat_crimson := _make_plating_mat(Color(0.78, 0.16, 0.15), 0.20, false)
	var mat_dark := _make_plating_mat(Color(0.24, 0.27, 0.32), 0.42, true)
	var mat_cyan := PS2MaterialLib.make_material(Color(0.28, 0.92, 1.0), null, Vector2.ONE, Color(0.28, 0.92, 1.0), 1.85, st_tint)
	var mat_amber := PS2MaterialLib.make_material(Color(1.0, 0.64, 0.20), null, Vector2.ONE, Color(1.0, 0.64, 0.20), 1.65, st_tint)
	var mat_atc_win := _make_window_mat(1, Vector2(18.0, 3.0), Color(0.45, 0.94, 1.0), 1.75)

	# 1. Mail slot and the outer half of the tunnel
	StationPort.build_hub_part(docking_hub, mat_hull, mat_dark)

	# 2. Eight Radial Structural Fin Buttresses around the rotating docking hub (4 long anchor trusses + 4 armored radiator fins)
	for i in range(4):
		var a := float(i) * TAU / 4.0 + PI * 0.25
		var arm := MeshInstance3D.new()
		arm.name = "StationaryAnchorArm_%d" % i
		var abox := BoxMesh.new()
		abox.size = Vector3(960.0, 28.0, 42.0)
		arm.mesh = abox
		arm.material_override = mat_dark if (i & 1) == 0 else mat_hull
		arm.position = Vector3(cos(a) * 710.0, sin(a) * 710.0, -20.0)
		arm.rotation.z = a
		docking_hub.add_child(arm)
		# Thin Coalition crimson/cobalt livery pinstripe along each truss
		var stripe := MeshInstance3D.new()
		stripe.name = "AnchorStripe_%d" % i
		var sbox := BoxMesh.new()
		sbox.size = Vector3(880.0, 6.0, 44.0)
		stripe.mesh = sbox
		stripe.material_override = mat_crimson if (i & 1) == 0 else mat_cobalt
		stripe.position = Vector3(cos(a) * 710.0, sin(a) * 710.0, -20.0)
		stripe.rotation.z = a
		docking_hub.add_child(stripe)

	# 4 armored dorsal/ventral/flank radiator louver fins along the hub barrel
	for i in range(4):
		var a := float(i) * TAU / 4.0
		var fin := MeshInstance3D.new()
		fin.name = "HubRadiatorFin_%d" % i
		var fbox := BoxMesh.new()
		fbox.size = Vector3(44.0, 14.0, 520.0)
		fin.mesh = fbox
		fin.material_override = mat_dark
		fin.position = Vector3(cos(a) * 246.0, sin(a) * 246.0, -240.0)
		fin.rotation.z = a
		docking_hub.add_child(fin)

	# 3. Stationary ATC Observation Tower perched upright (0.0 roll) above the docking drum
	_add_box_mesh(docking_hub, "ATC_TowerCore", Vector3(0.0, 248.0, 20.0), Vector3(44.0, 44.0, 52.0), mat_hull)
	_add_box_mesh(docking_hub, "ATC_TowerGlass", Vector3(0.0, 256.0, 20.0), Vector3(46.5, 16.0, 54.5), mat_atc_win)
	_add_box_mesh(docking_hub, "ATC_TowerRoof", Vector3(0.0, 273.0, 20.0), Vector3(52.0, 8.0, 58.0), mat_cobalt)

	# 4. Five Illuminated Approach Corridor Guide Rings (leading straight into the mail slot)
	var guide_halos: Array[Dictionary] = [
		{"pos": Vector3(0.0, 282.0, 20.0), "size": 52.0, "color": Color(1.0, 0.24, 0.16, 0.92), "pulse_speed": 2.2, "phase": 0.0},
	]
	for ri in range(5):
		var gz := 520.0 + float(ri) * 260.0
		var ring_mi := MeshInstance3D.new()
		ring_mi.name = "ApproachRing_%d" % ri
		var rt := TorusMesh.new()
		rt.inner_radius = 150.0
		rt.outer_radius = 157.0
		rt.rings = 32
		rt.ring_segments = 6
		ring_mi.mesh = rt
		ring_mi.rotation.x = PI * 0.5
		ring_mi.position = Vector3(0.0, 0.0, gz)
		ring_mi.material_override = mat_cyan if (ri & 1) == 0 else mat_amber
		docking_hub.add_child(ring_mi)
		for bi in range(4):
			var ba := float(bi) * TAU / 4.0 + PI * 0.25
			guide_halos.append({
				"pos": Vector3(cos(ba) * 154.0, sin(ba) * 154.0, gz),
				"size": 32.0,
				"color": Color(0.28, 0.92, 1.0, 0.85) if (ri & 1) == 0 else Color(1.0, 0.68, 0.22, 0.85),
				"pulse_speed": 2.8,
				"phase": float(ri) * 0.65,
			})
	GlowHaloLib.build_halos(docking_hub, "DockHubHalos", guide_halos)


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
			"name": "PACIFICA STATION MAIL SLOT",
			"short": "SLOT",
			"pos": Vector3(0.0, 0.0, StationPort.SLOT_FACE_Z),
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


## Point on the station axis, in world space.
func axis_point(z: float) -> Vector3:
	return global_transform * Vector3(0.0, 0.0, z)


## Ship position in station coordinates (the axis is +Z, the drum's spin is not included).
func to_station(world_pos: Vector3) -> Vector3:
	return global_transform.affine_inverse() * world_pos


func spin_rate() -> float:
	return (rpm * TAU) / 60.0


func _physics_process(delta: float) -> void:
	if not spin_enabled:
		return
	# The angle is kept as a number and set outright: adding small rotations to a transform drifts by metres
	drum_angle = wrapf(drum_angle + spin_rate() * delta, -PI, PI)
	if spinning_drum != null:
		spinning_drum.rotation = Vector3(0.0, 0.0, drum_angle)
	if counterweight_ring != null:
		counterweight_ring.rotation = Vector3(0.0, 0.0, -drum_angle)
