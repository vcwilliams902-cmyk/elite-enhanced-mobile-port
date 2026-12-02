class_name OrbitalInfrastructure
extends RefCounted

## Babylon 5 + Star Trek Coalition orbital megastructure & Earth-orbit infrastructure around Pacifica Station:
##   1. Non-rotating Babylon 5 dorsal spine, 12 rust-red cargo/reactor modules & twin-pronged Zero-G docking prow
##   2. 8 colossal aft photovoltaic solar/radiator wing fins
##   3. External Zero-G Capital Ship Dock right outside the mail slot with a moored ~950 m Coalition Capital Cruiser
##   4. Industrial Refueling Depot / cryogenic spherical tank farm
##   5. 2 Starfleet / B5 skeletal Orbital Shipyard Drydock cradles with ships under construction

const CAP_SHIP_MODEL := "res://assets/models/ships/hero_ship_v2.glb"
const ZERO_G_RING_MODEL := "res://assets/models/stations/zero_g_dock_ring.glb"


static func _sbs_tex(rel: String) -> Texture2D:
	var p := "res://assets/textures/SBS Textures/" + rel
	return load(p) as Texture2D if ResourceLoader.exists(p) else null


static func _mat(col: Color, glow: float = 0.0, tex: Texture2D = null, uv_scale: Vector2 = Vector2.ONE, gloss: float = 0.25) -> ShaderMaterial:
	var em := col if glow > 0.0 else Color.BLACK
	return PS2MaterialLib.make_material(col, tex, uv_scale, em, glow, Color(0.16, 0.24, 0.50), false, 0.0, gloss, false, true)


static func build(station: Node3D) -> Node3D:
	var root := Node3D.new()
	root.name = "OrbitalInfrastructure"
	station.add_child(root)

	var t_steel := _sbs_tex("SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_01-256x256.png")
	var t_corrug := _sbs_tex("SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_05-256x256.png")

	var mat_hull := _mat(Color(0.76, 0.80, 0.86), 0.0, t_steel, Vector2(4.0, 4.0), 0.30)
	var mat_dark := _mat(Color(0.24, 0.28, 0.34), 0.0, t_corrug, Vector2(6.0, 6.0), 0.20)
	var mat_rust := _mat(Color(0.68, 0.22, 0.16), 0.02, t_corrug, Vector2(2.0, 2.0), 0.15)
	var mat_solar := _mat(Color(0.14, 0.36, 0.78), 0.12, t_steel, Vector2(8.0, 4.0), 0.55)
	var mat_tank := _mat(Color(0.86, 0.88, 0.90), 0.0, t_steel, Vector2(3.0, 3.0), 0.35)
	var mat_hazard := _mat(Color(0.95, 0.62, 0.14), 0.35, null, Vector2.ONE, 0.15)
	var mat_cyan := _mat(Color(0.30, 0.90, 1.0), 1.9, null, Vector2.ONE, 0.0)
	var mat_amber := _mat(Color(1.0, 0.64, 0.18), 1.8, null, Vector2.ONE, 0.0)
	var mat_white := _mat(Color(0.96, 0.98, 1.0), 2.4, null, Vector2.ONE, 0.0)

	var halos: Array[Dictionary] = []

	# 1. BABYLON 5 DORSAL SPINE, 12 RUST-RED CARGO MODULES & FORE ZERO-G DOCKING PROW ------------------
	var spine_y := 4850.0
	_box(root, "B5_DorsalSpineMain", Vector3(0.0, spine_y, 3800.0), Vector3(520.0, 380.0, 27600.0), mat_dark)
	_box(root, "B5_DorsalSpineCap", Vector3(0.0, spine_y + 220.0, 3800.0), Vector3(340.0, 120.0, 26800.0), mat_hull)
	# Twin fore Zero-G docking prow prongs jutting past the mail slot (z = 17000..19800)
	for sx: float in [-1.0, 1.0]:
		_box(root, "B5_ForeProw_%d" % int(sx), Vector3(sx * 240.0, spine_y - 120.0, 18400.0), Vector3(140.0, 220.0, 3200.0), mat_hull)
		_box(root, "B5_ForeProwTip_%d" % int(sx), Vector3(sx * 240.0, spine_y - 120.0, 20050.0), Vector3(90.0, 120.0, 180.0), mat_cyan)
		halos.append({
			"pos": Vector3(sx * 240.0, spine_y - 120.0, 20180.0),
			"size": 220.0,
			"color": Color(0.35, 0.92, 1.0, 0.92),
			"pulse_speed": 1.8,
			"phase": 0.0 if sx > 0.0 else 1.5,
		})
	# Structural collar struts linking dorsal spine down to aft/fore non-rotating mounts
	_box(root, "B5_ForeMountStrut", Vector3(0.0, 2600.0, 16900.0), Vector3(320.0, 4400.0, 460.0), mat_dark)
	_box(root, "B5_AftMountStrut", Vector3(0.0, 2600.0, -14200.0), Vector3(360.0, 4600.0, 620.0), mat_dark)
	# 12 iconic rust-red Coalition cargo/reactor pods along the midship dorsal spine
	for i in range(12):
		var cz := lerpf(-7600.0, 7400.0, float(i) / 11.0)
		_box(root, "B5_SpineCargo_%d" % i, Vector3(0.0, spine_y + 420.0, cz), Vector3(680.0, 440.0, 920.0), mat_rust)
		_box(root, "B5_SpineCargoTrim_%d" % i, Vector3(0.0, spine_y + 650.0, cz), Vector3(620.0, 40.0, 860.0), mat_hazard)

	# 2. 8 COLOSSAL BABYLON 5 AFT SOLAR / RADIATOR WING FINS -------------------------------------------
	var fin_z := [-11400.0, -13000.0, -14600.0, -16200.0]
	var fin_angles := [deg_to_rad(52.0), deg_to_rad(128.0), deg_to_rad(-52.0), deg_to_rad(-128.0)]
	for fi in range(fin_z.size()):
		var fz: float = fin_z[fi]
		for ai in range(fin_angles.size()):
			var ang: float = fin_angles[ai]
			var dir := Vector3(cos(ang), sin(ang), 0.0)
			var fin_len := 6400.0 if (fi == 1 or fi == 2) else 5200.0
			var r_mid := 4700.0 + fin_len * 0.5
			var pos := dir * r_mid + Vector3(0.0, 0.0, fz)
			var rot := Vector3(0.0, 0.0, ang)
			# Photovoltaic blue radiator panel + structural spine & cyan edge
			_box_rot(root, "B5_SolarFin_%d_%d" % [fi, ai], pos, Vector3(fin_len, 45.0, 1100.0), rot, mat_solar)
			_box_rot(root, "B5_SolarSpine_%d_%d" % [fi, ai], pos, Vector3(fin_len + 120.0, 90.0, 160.0), rot, mat_dark)
			_box_rot(root, "B5_SolarTip_%d_%d" % [fi, ai], dir * (4700.0 + fin_len + 40.0) + Vector3(0.0, 0.0, fz),
				Vector3(80.0, 80.0, 960.0), rot, mat_cyan)

	# 3. EXTERNAL ZERO-G CAPITAL SHIP DOCK + MOORED ~950 m COALITION CAPITAL CRUISER -------------------
	var dock_pos := Vector3(2450.0, 1450.0, 17900.0)
	_build_zero_g_capital_dock(root, dock_pos, mat_hull, mat_dark, mat_hazard, mat_cyan, mat_amber, mat_white, halos)

	# 4. INDUSTRIAL REFUELING DEPOT / CRYOGENIC TANK FARM ----------------------------------------------
	var fuel_pos := Vector3(-2550.0, -1150.0, 17650.0)
	_build_refueling_depot(root, fuel_pos, mat_tank, mat_dark, mat_hazard, mat_amber, mat_cyan, halos)

	# 5. TWO STARFLEET / B5 ORBITAL SHIPYARD DRYDOCK CRADLES -------------------------------------------
	_build_orbital_drydock(root, "OrbitalDrydock_Alpha", Vector3(5200.0, -2100.0, 14800.0), 0.18,
		mat_hull, mat_dark, mat_hazard, mat_cyan, mat_white, halos)
	_build_orbital_drydock(root, "OrbitalDrydock_Beta", Vector3(-5400.0, 2200.0, 13200.0), -0.24,
		mat_hull, mat_dark, mat_hazard, mat_cyan, mat_white, halos)

	GlowHaloLib.build_halos(root, "OrbitalInfraHalos", halos)
	return root


static func _build_zero_g_capital_dock(
	root: Node3D,
	center: Vector3,
	mat_hull: Material,
	mat_dark: Material,
	mat_hazard: Material,
	mat_cyan: Material,
	mat_amber: Material,
	mat_white: Material,
	halos: Array[Dictionary]
) -> void:
	var dock := Node3D.new()
	dock.name = "ZeroG_CapitalDock"
	dock.position = center
	root.add_child(dock)

	# Sculpted Blender Zero-G Docking Ring (1:100 scale -> 1.24 km coaxial mooring rings + ATC tower + fuel spheres)
	if ResourceLoader.exists(ZERO_G_RING_MODEL):
		var ring_packed := load(ZERO_G_RING_MODEL) as PackedScene
		if ring_packed != null:
			var ring_inst := ring_packed.instantiate() as Node3D
			ring_inst.name = "ZeroGDockingRingModel"
			ring_inst.scale = Vector3.ONE * 100.0
			dock.add_child(ring_inst)
	else:
		# Fallback procedural gantry if GLB is missing
		_box(dock, "DockSpine", Vector3(-340.0, 0.0, 0.0), Vector3(120.0, 140.0, 1350.0), mat_dark)
		_box(dock, "DockSpineTrim", Vector3(-275.0, 0.0, 0.0), Vector3(18.0, 24.0, 1300.0), mat_hazard)
		for uz: float in [-420.0, 0.0, 420.0]:
			_box(dock, "UmbilicalArm_%d" % int(uz), Vector3(-160.0, 0.0, uz), Vector3(360.0, 48.0, 56.0), mat_hull)
			_box(dock, "UmbilicalClamp_%d" % int(uz), Vector3(10.0, 0.0, uz), Vector3(60.0, 95.0, 95.0), mat_hazard)
	for sy: float in [-1.0, 1.0]:
		halos.append({
			"pos": center + Vector3(410.0, sy * 410.0, 610.0),
			"size": 210.0,
			"color": Color(1.0, 0.68, 0.24, 0.9),
			"pulse_speed": 2.0,
			"phase": 0.6 * sy,
		})

	# Full-scale (~950 m) Coalition Capital Cruiser moored cleanly inside the Zero-G docking rings!
	var cap := Node3D.new()
	cap.name = "MooredCapitalCruiser"
	cap.position = Vector3.ZERO
	dock.add_child(cap)
	if ResourceLoader.exists(CAP_SHIP_MODEL):
		var packed := load(CAP_SHIP_MODEL) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			inst.scale = Vector3.ONE * 30.0  # ~950 m full-scale Coalition battleship/cruiser
			cap.add_child(inst)
	else:
		# Fallback sculpted Coalition cruiser silhouette
		_box(cap, "CapHull", Vector3.ZERO, Vector3(240.0, 110.0, 920.0), mat_hull)
		_box(cap, "CapBridge", Vector3(0.0, 95.0, -180.0), Vector3(95.0, 75.0, 180.0), mat_hull)
		_box(cap, "CapEngines", Vector3(0.0, 0.0, 465.0), Vector3(180.0, 70.0, 28.0), mat_cyan)
	# Glowing mooring beacon at bow & stern
	halos.append({
		"pos": center + Vector3(120.0, 120.0, -480.0),
		"size": 240.0,
		"color": Color(0.35, 0.90, 1.0, 0.88),
		"pulse_speed": 1.2,
		"phase": 0.0,
	})


static func _build_refueling_depot(
	root: Node3D,
	center: Vector3,
	mat_tank: Material,
	mat_dark: Material,
	mat_hazard: Material,
	mat_amber: Material,
	mat_cyan: Material,
	halos: Array[Dictionary]
) -> void:
	var depot := Node3D.new()
	depot.name = "IndustrialRefuelingDepot"
	depot.position = center
	root.add_child(depot)

	# Central manifold truss frame
	_box(depot, "ManifoldCore", Vector3.ZERO, Vector3(180.0, 180.0, 1500.0), mat_dark)
	_box(depot, "ManifoldBand", Vector3.ZERO, Vector3(205.0, 32.0, 1460.0), mat_hazard)

	# 6 colossal pressurized spherical cryogenic fuel tanks (3 port, 3 starboard)
	var sph := SphereMesh.new()
	sph.radius = 220.0
	sph.height = 440.0
	sph.radial_segments = 20
	sph.rings = 10
	for sx: float in [-1.0, 1.0]:
		for ti in range(3):
			var tz := lerpf(-520.0, 520.0, float(ti) / 2.0)
			var tmi := MeshInstance3D.new()
			tmi.name = "CryoTank_%d_%d" % [int(sx), ti]
			tmi.mesh = sph
			tmi.position = Vector3(sx * 330.0, 0.0, tz)
			tmi.material_override = mat_tank
			tmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			depot.add_child(tmi)
			_box(depot, "TankPipe_%d_%d" % [int(sx), ti], Vector3(sx * 165.0, 0.0, tz), Vector3(190.0, 44.0, 44.0), mat_hazard)

	# Twin cylindrical propellant silos dorsal/ventral + refueling boom
	var cyl := CylinderMesh.new()
	cyl.top_radius = 120.0
	cyl.bottom_radius = 120.0
	cyl.height = 1100.0
	cyl.radial_segments = 16
	for sy: float in [-1.0, 1.0]:
		var cmi := MeshInstance3D.new()
		cmi.name = "PropellantSilo_%d" % int(sy)
		cmi.mesh = cyl
		cmi.position = Vector3(0.0, sy * 290.0, 0.0)
		cmi.rotation.x = PI * 0.5
		cmi.material_override = mat_tank
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		depot.add_child(cmi)
		halos.append({
			"pos": center + Vector3(0.0, sy * 380.0, 620.0),
			"size": 210.0,
			"color": Color(1.0, 0.62, 0.18, 0.92),
			"pulse_speed": 2.4,
			"phase": 1.1 * sy,
		})
	_box(depot, "FuelDockBeacon", Vector3(0.0, 0.0, 780.0), Vector3(140.0, 140.0, 60.0), mat_cyan)
	_box(depot, "FuelDockWarn", Vector3(0.0, 0.0, -780.0), Vector3(140.0, 140.0, 60.0), mat_amber)


static func _build_orbital_drydock(
	root: Node3D,
	dock_name: String,
	center: Vector3,
	yaw: float,
	mat_hull: Material,
	mat_dark: Material,
	mat_hazard: Material,
	mat_cyan: Material,
	mat_white: Material,
	halos: Array[Dictionary]
) -> void:
	var dd := Node3D.new()
	dd.name = dock_name
	dd.position = center
	dd.rotation.y = yaw
	root.add_child(dd)

	var ln := 1320.0
	var hw := 240.0
	var hh := 210.0
	# 4 longitudinal box-truss corner rails
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			_box(dd, "Rail_%d_%d" % [int(sx), int(sy)], Vector3(sx * hw, sy * hh, 0.0), Vector3(42.0, 42.0, ln), mat_hull)
			_box(dd, "RailLight_%d_%d" % [int(sx), int(sy)], Vector3(sx * (hw - 24.0), sy * (hh - 24.0), 0.0), Vector3(12.0, 12.0, ln - 80.0), mat_white)
	# 6 open skeletal rib frames along the drydock cradle
	for ri in range(6):
		var rz := lerpf(-ln * 0.46, ln * 0.46, float(ri) / 5.0)
		for sy: float in [-1.0, 1.0]:
			_box(dd, "RibTop_%d_%d" % [ri, int(sy)], Vector3(0.0, sy * hh, rz), Vector3(hw * 2.0 + 40.0, 32.0, 32.0), mat_dark)
		for sx: float in [-1.0, 1.0]:
			_box(dd, "RibSide_%d_%d" % [ri, int(sx)], Vector3(sx * hw, 0.0, rz), Vector3(32.0, hh * 2.0 + 40.0, 32.0), mat_dark)
	# Command control pod atop the drydock + glowing entry beacons
	_box(dd, "ControlPod", Vector3(0.0, hh + 65.0, -ln * 0.25), Vector3(180.0, 95.0, 260.0), mat_hull)
	_box(dd, "ControlWin", Vector3(0.0, hh + 75.0, -ln * 0.25 + 132.0), Vector3(140.0, 26.0, 10.0), mat_cyan)
	_box(dd, "DrydockStripe", Vector3(0.0, hh + 18.0, ln * 0.46), Vector3(hw * 1.9, 20.0, 42.0), mat_hazard)

	# Starship hull under construction inside the cradle
	if ResourceLoader.exists(CAP_SHIP_MODEL):
		var packed := load(CAP_SHIP_MODEL) as PackedScene
		if packed != null:
			var ship := packed.instantiate() as Node3D
			ship.scale = Vector3.ONE * 22.0
			dd.add_child(ship)
	for sx: float in [-1.0, 1.0]:
		var wp := center + Basis(Vector3.UP, yaw) * Vector3(sx * hw, hh, ln * 0.5)
		halos.append({
			"pos": wp,
			"size": 220.0,
			"color": Color(0.35, 0.92, 1.0, 0.9),
			"pulse_speed": 1.6,
			"phase": 0.8 * sx,
		})


static func _box(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _box_rot(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, rot: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
