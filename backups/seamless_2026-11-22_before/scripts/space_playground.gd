extends Node3D

## Orbital "Space Apartment" Playground:
## - HeroShip anchored at (0,0,0) while SectorRoot translates around it.
## - Full-scale rotating Island 3 O'Neill station with exterior windows & stationary Berth A-1 hub.
## - [U] stands up from the Helm to walk all 5 ship decks in space (1G mag-boots or [G] Zero-G).
## - Shibuya Punk x Pseudo-LCARS orbital flight HUD + Ship Log modal.

const DUST_COUNT := 160
const DUST_HALF := 80.0
const COLLISION_COOLDOWN_S := 0.75

const PROMENADE_SCENE := preload("res://scenes/ONeillPromenade.tscn")
const SHIP_SCENE := preload("res://scenes/TNGShipInterior.tscn")
## Zones are built on first visit and sit far below the flight sector, so their geometry never meets the flight ship.
const PROMENADE_ZONE_OFFSET := Vector3(0.0, -40000.0, 0.0)
const SHIP_ZONE_OFFSET := Vector3(0.0, -40000.0, 60000.0)

## Where the walk player is. FLIGHT covers both the open flight sector and the hangar walk (walking_interior).
enum Zone { FLIGHT, PROMENADE, SHIP }

@onready var ship: HeroShip = $HeroShip
@onready var sector_root: Node3D = $SectorRoot
@onready var station_ext: OrbitalStationExterior = $SectorRoot/OrbitalStationExterior
@onready var walk_player: PlayerController = $WalkPlayer
@onready var walk_collider: CollisionShape3D = $WalkPlayer/CollisionShape3D
@onready var ps2_post: PS2PostLayer = $PS2PostLayer
@onready var hud_layer: CanvasLayer = $HudLayer
@onready var sun: DirectionalLight3D = $Sun
@onready var world_env: WorldEnvironment = $WorldEnvironment

var logical_ship_pos: Vector3 = Vector3.ZERO
var waypoints: Array[Dictionary] = []
var active_wp_idx: int = 0
var walking_interior: bool = false
var _zone_kind: int = Zone.FLIGHT
var _zones: Dictionary = {}       # Zone -> zone root (Node3D), built on first visit
var _zone_envs: Dictionary = {}   # Zone -> the Environment that zone was authored with
var _space_env: Environment
var _zone_busy: bool = false

var _dust_mmi: MultiMeshInstance3D
var _dust_positions: PackedVector3Array = PackedVector3Array()
var _buoy_nodes: Array[Node3D] = []
var _traffic_ships: Array[Dictionary] = []
var _collision_timer: float = 0.0
var _toast_text: String = ""
var _toast_timer: float = 0.0
var _ship_log_open: bool = false

# Shibuya x Pseudo-LCARS Flight HUD Controls
var _reticle: ShibuyaLcarsUI.FlightReticleOverlay
var _lbl_sector: Label
var _lbl_dist_pill: Label
var _lbl_creds: Label
var _lbl_cargo: Label
var _lbl_route: Label
var _badge_panel: PanelContainer
var _badge_label: Label
var _lbl_target_main: Label
var _lbl_target_sub: Label
var _guide_arrow: ShibuyaLcarsUI.GuideArrowWidget
var _toast_card: ShibuyaLcarsUI.SkewCard
var _lbl_toast: Label
var _bar_hull: ShibuyaLcarsUI.SegmentedBar
var _bar_shld: ShibuyaLcarsUI.SegmentedBar
var _bar_cap: ShibuyaLcarsUI.SegmentedBar
var _bar_spool: ShibuyaLcarsUI.SegmentedBar
var _lbl_flags: Label
var _radar: ShibuyaLcarsUI.OrbitalRadarWidget
var _speedo: ShibuyaLcarsUI.SpeedoWidget
var _prompt_card: ShibuyaLcarsUI.SkewCard
var _lbl_prompt_key: Label
var _lbl_prompt_text: Label
var _lbl_controls: Label

var _log_backdrop: ColorRect
var _log_shell: ShibuyaLcarsUI.LcarsTerminalShell


func _ready() -> void:
	_space_env = world_env.environment
	_set_walk_mode(false)
	_build_distant_celestials()
	_build_waypoint_buoys()
	_build_orbital_traffic()
	_build_space_dust()
	_build_flight_hud()
	_build_ship_log_modal()

	ship.dock_target = station_ext.dock_target
	if sun != null:
		station_ext.set_sun_direction(sun.global_transform.basis.z)

	if GameState.spawn_docked_in_hangar:
		GameState.spawn_docked_in_hangar = false
		_begin_docked_in_hangar()
	elif GameState.spawn_in_ship or GameState.spawn_in_promenade:
		# Entry from another scene: start seated in the hangar, then walk through to the requested zone.
		var to_ship := GameState.spawn_in_ship
		GameState.spawn_in_ship = false
		GameState.spawn_in_promenade = false
		_begin_docked_in_hangar()
		call_deferred("_begin_transition", "ship" if to_ship else "promenade", 2)
	elif GameState.resume_space_coords:
		GameState.resume_space_coords = false
		logical_ship_pos = GameState.saved_space_pos
		sector_root.position = -logical_ship_pos
		if GameState.saved_space_basis.determinant() > 0.1:
			ship.global_transform.basis = GameState.saved_space_basis
		active_wp_idx = clampi(GameState.saved_space_wp_idx, 0, maxi(0, waypoints.size() - 1))
		ship.gear = HeroShip.FlightGear.IMPULSE
		ship.linear_velocity = Vector3.ZERO
		ship.use_cockpit_cam = true
		_show_toast("RETURNED TO HELM FROM SHIP INTERIOR — ALL SYSTEMS NOMINAL", 3.5)
	elif GameState.launched_from_dock and station_ext.dock_target != null:
		_begin_lift_off_from_berth()
	else:
		# Scenic orbital vantage overlooking the Fore Solarium Windows, Shoulder Decks & Berth A-1
		var vantage := Vector3(4800.0, 1900.0, 20800.0)
		sector_root.position = -vantage
		logical_ship_pos = vantage
		var look_dir := (Vector3(0.0, 400.0, 11800.0) - vantage).normalized()
		ship.global_transform.basis = Basis.looking_at(look_dir, Vector3.UP)
		ship.gear = HeroShip.FlightGear.IMPULSE
		ship.linear_velocity = look_dir * 45.0
		ship.use_cockpit_cam = false
		_show_toast("ORBITAL FLIGHT READY — [N/T] CYCLE TARGET | [L] AUTO-DOCK | [F2] PROMENADE", 4.5)

	ship.update_cameras()


## Lift-off from Berth A-1. The ship starts seated on its marker, nose out, in the cockpit view,
## and runs the timed departure: spool, climb clear of the bay, then ease out to open space.
func _begin_lift_off_from_berth() -> void:
	GameState.launched_from_dock = false
	_place_ship_on_pad(true)
	ship.docked = true
	ship.use_cockpit_cam = true
	ship.undock()
	_show_toast("LIFT-OFF FROM BERTH A-1 — SPOOLING IMPULSE, CLIMBING CLEAR OF THE HUB", 4.5)


## Start the scene seated on the hangar pad, able to walk the ship. Helm E lifts off in-scene.
func _begin_docked_in_hangar() -> void:
	_place_ship_on_pad(false)
	ship.docked = true
	ship.gear = HeroShip.FlightGear.DOCKING
	ship.linear_velocity = Vector3.ZERO
	ship.angular_vel_local = Vector3.ZERO
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	GameState.ship_location_mode = "DOCKED_STATION"
	_set_walk_mode(true)
	_show_toast("DOCKED IN BERTH A-1 HANGAR — [E] AT HELM TO LIFT OFF | [F2] PROMENADE", 4.5)


## Put the render origin on the pad and the ship on it. nose_out picks the lift-off heading (out
## through the mouth) rather than the seated heading (nose into the hangar).
func _place_ship_on_pad(nose_out: bool) -> void:
	sector_root.position = Vector3.ZERO
	var bay_pos := station_ext.dock_target.global_position
	sector_root.position = -bay_pos
	logical_ship_pos = bay_pos
	var bay_basis := station_ext.dock_target.global_transform.basis
	var fwd := bay_basis.z.normalized() if nose_out else -bay_basis.z.normalized()
	ship.global_transform.basis = Basis.looking_at(fwd, bay_basis.y.normalized()).orthonormalized()


## Helm command while seated in the hangar: leave the walk and lift off, without changing scene.
func _launch_from_helm() -> void:
	_set_walk_mode(false)
	GameState.ship_location_mode = "IN_SPACE"
	_begin_lift_off_from_berth()


## Walk out of the ship to the promenade through the airlock, from the seated hangar position.
func _exit_to_promenade() -> void:
	_begin_transition("promenade", 0)


## Zone switching -----------------------------------------------------------------------------------
## The promenade and the five-deck ship interior are zones of this scene. Moving between them, the
## hangar and flight is a fade with the walk player teleported across, never a scene change.

func _begin_transition(target: String, arg: int = 0) -> void:
	if _zone_busy:
		return
	_zone_busy = true  # held until the fade back in is done, so a second request cannot land mid-fade
	var started := SceneFade.fade_then(get_tree(),
		func() -> void: _perform_transition(target, arg),
		func() -> void: _zone_busy = false)
	if not started:
		_zone_busy = false


func _on_zone_transition(target: String, arg: int) -> void:
	_begin_transition(target, arg)


func _perform_transition(target: String, arg: int) -> void:
	GameState.ship_location_mode = "DOCKED_STATION" if ship.docked else "IN_SPACE"
	match target:
		"promenade":
			_enter_zone(Zone.PROMENADE, ship.docked)
		"ship":
			_enter_zone(Zone.SHIP, arg)
		"hangar":
			_activate_zone(Zone.FLIGHT)
			_set_walk_mode(true)
		"flight":
			_activate_zone(Zone.FLIGHT)
			_set_walk_mode(false)
		"launch":
			_activate_zone(Zone.FLIGHT)
			_launch_from_helm()


## Put the walk player into a zone: the zone takes over camera, gravity and spawn, the host keeps the walk player.
func _enter_zone(kind: int, arg: Variant) -> void:
	var zone := _ensure_zone(kind)
	walking_interior = false
	ship.pilot_active = false
	_activate_zone(kind)
	walk_player.custom_up_node = null
	walk_player.zero_g_active = false
	walk_player.ladder_count = 0
	walk_player.velocity = Vector3.ZERO
	walk_player.visible = true
	walk_collider.disabled = false
	walk_player.set_physics_process(true)
	zone.call("enter_zone", arg)


## Build a zone on first use. Its own environment, player and post layer are replaced by this scene's.
func _ensure_zone(kind: int) -> Node3D:
	if _zones.has(kind):
		return _zones[kind] as Node3D
	var packed: PackedScene = PROMENADE_SCENE if kind == Zone.PROMENADE else SHIP_SCENE
	var zone := packed.instantiate() as Node3D
	zone.position = PROMENADE_ZONE_OFFSET if kind == Zone.PROMENADE else SHIP_ZONE_OFFSET
	var zone_env := zone.get_node_or_null("WorldEnvironment") as WorldEnvironment
	_zone_envs[kind] = zone_env.environment if zone_env != null else _space_env
	for node_name in ["WorldEnvironment", "Player", "PS2PostLayer"]:
		var old := zone.get_node_or_null(node_name)
		if old != null:
			zone.remove_child(old)
			old.free()
	zone.set("player", walk_player)
	zone.set("ps2_post", ps2_post)
	zone.connect("transition_requested", _on_zone_transition)
	add_child(zone)
	zone.call("set_active", false)
	_zones[kind] = zone
	return zone


## Show exactly one of: the flight sector (also the hangar walk) or one zone. Hidden parts stop processing.
func _activate_zone(kind: int) -> void:
	for k in _zones:
		_zones[k].call("set_active", k == kind)
	_zone_kind = kind
	var flight := kind == Zone.FLIGHT
	sector_root.visible = flight
	sector_root.process_mode = Node.PROCESS_MODE_INHERIT if flight else Node.PROCESS_MODE_DISABLED
	ship.visible = flight
	ship.process_mode = Node.PROCESS_MODE_INHERIT if flight else Node.PROCESS_MODE_DISABLED
	hud_layer.visible = flight
	sun.visible = flight
	_dust_mmi.visible = flight
	world_env.environment = _space_env if flight else _zone_envs[kind] as Environment


func _build_distant_celestials() -> void:
	var st_tint := Color(0.16, 0.24, 0.50)

	# Distant sunlit Nagai Teal/Cobalt Gas-Ocean World
	var planet := MeshInstance3D.new()
	planet.name = "DistantPlanet"
	var p_mesh := SphereMesh.new()
	p_mesh.radius = 12000.0
	p_mesh.height = 24000.0
	p_mesh.radial_segments = 32
	p_mesh.rings = 16
	planet.mesh = p_mesh
	planet.position = Vector3(-44000.0, -14000.0, -58000.0)
	planet.material_override = PS2MaterialLib.make_material(
		Color(0.14, 0.52, 0.78), null, Vector2.ONE, Color(0.08, 0.28, 0.52), 0.22, st_tint, false, 0.0, 0.15, false, true
	)
	planet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sector_root.add_child(planet)

	# Pale cream crescent Moon
	var moon := MeshInstance3D.new()
	moon.name = "DistantMoon"
	var m_mesh := SphereMesh.new()
	m_mesh.radius = 2800.0
	m_mesh.height = 5600.0
	m_mesh.radial_segments = 24
	m_mesh.rings = 12
	moon.mesh = m_mesh
	moon.position = Vector3(-24000.0, 8200.0, -48000.0)
	moon.material_override = PS2MaterialLib.make_material(
		Color(0.92, 0.86, 0.76), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.0, false, true
	)
	moon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sector_root.add_child(moon)


func _build_waypoint_buoys() -> void:
	waypoints = station_ext.get_station_waypoints()
	var st_tint := Color(0.18, 0.26, 0.54)
	var mat_amber := PS2MaterialLib.make_material(Color(0.95, 0.58, 0.18), null, Vector2.ONE, Color(1.0, 0.62, 0.20), 1.6, st_tint)
	var mat_cyan := PS2MaterialLib.make_material(Color(0.24, 0.88, 1.0), null, Vector2.ONE, Color(0.24, 0.88, 1.0), 1.9, st_tint)
	var mat_body := PS2MaterialLib.make_material(Color(0.18, 0.22, 0.34), null, Vector2.ONE, Color.BLACK, 0.0, st_tint)

	var buoy_halos: Array[Dictionary] = []
	for wi in waypoints.size():
		var wp: Dictionary = waypoints[wi]
		if bool(wp.get("is_dock", false)):
			_buoy_nodes.append(null)
			continue
		var is_jump := String(wp["short"]) == "JUMP"
		var bnode := Node3D.new()
		bnode.name = "NavBuoy_%s" % String(wp["short"])
		bnode.position = wp["pos"]
		sector_root.add_child(bnode)

		var core := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(12.0, 28.0, 12.0)
		core.mesh = box
		core.material_override = mat_body
		bnode.add_child(core)

		var beacon := MeshInstance3D.new()
		var b_mesh := BoxMesh.new()
		b_mesh.size = Vector3(14.0, 10.0, 14.0)
		beacon.mesh = b_mesh
		beacon.position = Vector3(0.0, 18.0, 0.0)
		beacon.material_override = mat_cyan if is_jump else mat_amber
		bnode.add_child(beacon)

		buoy_halos.append({
			"pos": (wp["pos"] as Vector3) + Vector3(0.0, 20.0, 0.0),
			"size": 120.0 if is_jump else 85.0,
			"color": Color(0.28, 0.92, 1.0, 0.90) if is_jump else Color(1.0, 0.64, 0.22, 0.85),
			"pulse_speed": 2.4,
			"phase": float(wi) * 0.9,
		})
		_buoy_nodes.append(bnode)

	GlowHaloLib.build_halos(sector_root, "WaypointBuoyHalos", buoy_halos)


func _build_orbital_traffic() -> void:
	var specs := [
		{"glb": "res://assets/models/vehicles/shuttle.glb", "orbit_r": 4650.0, "z": 5200.0, "ang": 0.2, "speed": 0.032, "dir": 1.0, "scale": 2.4},
		{"glb": "res://assets/models/vehicles/shuttle.glb", "orbit_r": 4850.0, "z": -3800.0, "ang": 2.3, "speed": 0.028, "dir": -1.0, "scale": 2.4},
		{"glb": "res://assets/models/vehicles/skimmer.glb", "orbit_r": 4520.0, "z": 11800.0, "ang": 4.1, "speed": 0.045, "dir": 1.0, "scale": 2.8},
		{"glb": "res://assets/models/vehicles/speeder.glb", "orbit_r": 6850.0, "z": 400.0, "ang": 1.2, "speed": 0.036, "dir": -1.0, "scale": 2.8},
		{"glb": "res://assets/models/vehicles/van.glb", "orbit_r": 460.0, "z": 17650.0, "ang": 0.8, "speed": 0.14, "dir": 1.0, "scale": 2.4},
		{"glb": "res://assets/models/vehicles/shuttle.glb", "orbit_r": 540.0, "z": 18200.0, "ang": 3.8, "speed": 0.11, "dir": -1.0, "scale": 2.2},
	]
	var st_tint := Color(0.18, 0.26, 0.54)
	var hull_mat := PS2MaterialLib.make_material(Color(0.92, 0.94, 0.96), null, Vector2.ONE, Color(0.28, 0.88, 1.0), 0.35, st_tint)

	for i in specs.size():
		var sp: Dictionary = specs[i]
		var holder := Node3D.new()
		holder.name = "OrbitalTraffic_%d" % i
		var packed := load(String(sp["glb"])) as PackedScene
		if packed != null:
			var model := packed.instantiate() as Node3D
			model.scale = Vector3.ONE * float(sp["scale"])
			_tint_traffic_node(model, hull_mat)
			holder.add_child(model)
		sector_root.add_child(holder)
		_traffic_ships.append({
			"node": holder,
			"orbit_r": float(sp["orbit_r"]),
			"z": float(sp["z"]),
			"ang": float(sp["ang"]),
			"speed": float(sp["speed"]),
			"dir": float(sp["dir"]),
		})


func _tint_traffic_node(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for child in node.get_children():
		_tint_traffic_node(child, mat)


func _build_space_dust() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.12, 0.85)
	mm.mesh = box
	mm.instance_count = DUST_COUNT

	var rng := RandomNumberGenerator.new()
	rng.seed = 2030
	_dust_positions.resize(DUST_COUNT)
	for i in DUST_COUNT:
		var p := Vector3(
			rng.randf_range(-DUST_HALF, DUST_HALF),
			rng.randf_range(-DUST_HALF, DUST_HALF),
			rng.randf_range(-DUST_HALF, DUST_HALF)
		)
		_dust_positions[i] = p
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.65, 0.92, 1.0, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_dust_mmi = MultiMeshInstance3D.new()
	_dust_mmi.name = "SpaceDust"
	_dust_mmi.multimesh = mm
	_dust_mmi.material_override = mat
	_dust_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dust_mmi)


func _build_flight_hud() -> void:
	# Center Tactical Flight Reticle
	_reticle = ShibuyaLcarsUI.FlightReticleOverlay.new()
	hud_layer.add_child(_reticle)

	# --- TOP-LEFT: Acid Yellow Sector Card + Jet Black Credits / Cargo / Route ---
	var tl_box := VBoxContainer.new()
	tl_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl_box.offset_left = 18
	tl_box.offset_top = 14
	tl_box.add_theme_constant_override("separation", 6)
	tl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(tl_box)

	var sec_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_YELLOW,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		14,
		5,
		ShibuyaLcarsUI.COL_CYAN,
		"ORB-01"
	)
	var sec_row := HBoxContainer.new()
	sec_row.add_theme_constant_override("separation", 8)
	sec_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_sector = ShibuyaLcarsUI.make_label(13, ShibuyaLcarsUI.COL_BLACK, true)
	sec_row.add_child(_lbl_sector)
	var dist_pill := ShibuyaLcarsUI.make_pill_badge("0.0 KM", Color(1, 1, 1, 0.88), ShibuyaLcarsUI.COL_BLACK, 11, 6, 1)
	_lbl_dist_pill = dist_pill.get_child(0) as Label
	sec_row.add_child(dist_pill)
	sec_card.add_content(sec_row)
	tl_box.add_child(sec_card)

	var stats_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		14,
		5
	)
	var stats_col := VBoxContainer.new()
	stats_col.add_theme_constant_override("separation", 2)
	stats_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 10)
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_creds = ShibuyaLcarsUI.make_label(16, ShibuyaLcarsUI.COL_CYAN_LIGHT, true)
	stats_row.add_child(_lbl_creds)
	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(2, 16)
	div.color = ShibuyaLcarsUI.COL_ZINC_700
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_child(div)
	_lbl_cargo = ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_YELLOW, true)
	stats_row.add_child(_lbl_cargo)
	stats_col.add_child(stats_row)
	_lbl_route = ShibuyaLcarsUI.make_label(10, ShibuyaLcarsUI.COL_ZINC_400, true)
	stats_col.add_child(_lbl_route)
	stats_card.add_content(stats_col)
	tl_box.add_child(stats_card)

	# --- TOP-CENTER: White Target Pill + Crazy Taxi Guide Arrow + Toast ---
	var tc_box := VBoxContainer.new()
	tc_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc_box.offset_top = 14
	tc_box.offset_left = -260
	tc_box.offset_right = 260
	tc_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tc_box.add_theme_constant_override("separation", 6)
	tc_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(tc_box)

	var t_center := CenterContainer.new()
	t_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var target_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_WHITE,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		14,
		5
	)
	var t_row := HBoxContainer.new()
	t_row.add_theme_constant_override("separation", 10)
	t_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_panel = ShibuyaLcarsUI.make_pill_badge("IMPULSE", ShibuyaLcarsUI.COL_CYAN, ShibuyaLcarsUI.COL_BLACK, 11, 8, 2)
	_badge_label = _badge_panel.get_child(0) as Label
	t_row.add_child(_badge_panel)
	_lbl_target_main = ShibuyaLcarsUI.make_label(13, ShibuyaLcarsUI.COL_BLACK, true)
	t_row.add_child(_lbl_target_main)
	_lbl_target_sub = ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_PINK_DARK, true)
	t_row.add_child(_lbl_target_sub)
	target_card.add_content(t_row)
	t_center.add_child(target_card)
	tc_box.add_child(t_center)

	var arr_center := CenterContainer.new()
	arr_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guide_arrow = ShibuyaLcarsUI.GuideArrowWidget.new()
	arr_center.add_child(_guide_arrow)
	tc_box.add_child(arr_center)

	var toast_center := CenterContainer.new()
	toast_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_card = ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_EMERALD,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(3, 3),
		14,
		5
	)
	_toast_card.visible = false
	_lbl_toast = ShibuyaLcarsUI.make_label(11, ShibuyaLcarsUI.COL_EMERALD, true)
	_toast_card.add_content(_lbl_toast)
	toast_center.add_child(_toast_card)
	tc_box.add_child(toast_center)

	# --- TOP-RIGHT: LCARS-Capped Ship Systems Stack + Flight Flags ---
	var tr_box := VBoxContainer.new()
	tr_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr_box.offset_right = -18
	tr_box.offset_top = 14
	tr_box.add_theme_constant_override("separation", 6)
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(tr_box)

	var sys_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_NAVY_GLASS,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		12,
		6,
		ShibuyaLcarsUI.COL_PEACH,
		"SYS-05"
	)
	var sys_bars := VBoxContainer.new()
	sys_bars.add_theme_constant_override("separation", 3)
	sys_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_hull = ShibuyaLcarsUI.SegmentedBar.new("HULL", 10, ShibuyaLcarsUI.COL_PINK, ShibuyaLcarsUI.COL_YELLOW, ShibuyaLcarsUI.COL_EMERALD)
	_bar_shld = ShibuyaLcarsUI.SegmentedBar.new("SHLD", 10, ShibuyaLcarsUI.COL_PINK, ShibuyaLcarsUI.COL_LAVENDER, ShibuyaLcarsUI.COL_CYAN)
	_bar_cap = ShibuyaLcarsUI.SegmentedBar.new("CAP", 10, ShibuyaLcarsUI.COL_PINK, ShibuyaLcarsUI.COL_PEACH, ShibuyaLcarsUI.COL_YELLOW)
	_bar_spool = ShibuyaLcarsUI.SegmentedBar.new("WARP", 10, ShibuyaLcarsUI.COL_ZINC_700, ShibuyaLcarsUI.COL_YELLOW, ShibuyaLcarsUI.COL_CYAN)
	sys_bars.add_child(_bar_hull)
	sys_bars.add_child(_bar_shld)
	sys_bars.add_child(_bar_cap)
	sys_bars.add_child(_bar_spool)
	sys_card.add_content(sys_bars)
	tr_box.add_child(sys_card)

	var flag_wrap := HBoxContainer.new()
	flag_wrap.alignment = BoxContainer.ALIGNMENT_END
	flag_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var flag_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_CYAN,
		ShibuyaLcarsUI.COL_BLACK,
		1.5,
		Vector2(3, 3),
		12,
		4
	)
	_lbl_flags = ShibuyaLcarsUI.make_label(11, ShibuyaLcarsUI.COL_CYAN_LIGHT, true)
	flag_card.add_content(_lbl_flags)
	flag_wrap.add_child(flag_card)
	tr_box.add_child(flag_wrap)

	# --- BOTTOM-LEFT: Pop-Art Orbital Radar + Controls Strip ---
	var bl_box := VBoxContainer.new()
	bl_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bl_box.offset_left = 18
	bl_box.offset_bottom = -14
	bl_box.add_theme_constant_override("separation", 8)
	bl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(bl_box)

	_radar = ShibuyaLcarsUI.OrbitalRadarWidget.new()
	bl_box.add_child(_radar)

	var ctl_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_ZINC_700,
		ShibuyaLcarsUI.COL_BLACK,
		1.5,
		Vector2(3, 3),
		12,
		4,
		ShibuyaLcarsUI.COL_LAVENDER,
		"CTL"
	)
	_lbl_controls = ShibuyaLcarsUI.make_label(10, ShibuyaLcarsUI.COL_WHITE, true)
	ctl_card.add_content(_lbl_controls)
	bl_box.add_child(ctl_card)

	# --- BOTTOM-CENTER: Emerald Action Prompt ---
	var bc_center := CenterContainer.new()
	bc_center.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc_center.offset_bottom = -22
	bc_center.offset_top = -68
	bc_center.offset_left = -260
	bc_center.offset_right = 260
	bc_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bc_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(bc_center)

	_prompt_card = ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_EMERALD,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		16,
		6
	)
	_prompt_card.visible = false
	var p_row := HBoxContainer.new()
	p_row.add_theme_constant_override("separation", 8)
	p_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p_pill := ShibuyaLcarsUI.make_pill_badge("E", ShibuyaLcarsUI.COL_BLACK, ShibuyaLcarsUI.COL_YELLOW, 12, 8, 2)
	_lbl_prompt_key = p_pill.get_child(0) as Label
	p_row.add_child(p_pill)
	_lbl_prompt_text = ShibuyaLcarsUI.make_label(13, ShibuyaLcarsUI.COL_BLACK, true)
	p_row.add_child(_lbl_prompt_text)
	_prompt_card.add_content(p_row)
	bc_center.add_child(_prompt_card)

	# --- BOTTOM-RIGHT: 3-Gear Orbital Speedo ---
	_speedo = ShibuyaLcarsUI.SpeedoWidget.new()
	_speedo.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speedo.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_speedo.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_speedo.offset_right = -18
	_speedo.offset_bottom = -16
	hud_layer.add_child(_speedo)


func _build_ship_log_modal() -> void:
	_log_backdrop = ColorRect.new()
	_log_backdrop.visible = false
	_log_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_log_backdrop.color = Color(0.02, 0.03, 0.08, 0.58)
	_log_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_layer.add_child(_log_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_log_backdrop.add_child(center)

	_log_shell = ShibuyaLcarsUI.LcarsTerminalShell.new()
	_log_shell.set_theme_accent(ShibuyaLcarsUI.COL_LAVENDER, "LOG-03")
	_log_shell.title_label.text = "FLOOR 3 // SHIP LOG & ORBITAL TELEMETRY"
	center.add_child(_log_shell)

	var close_btn := Button.new()
	close_btn.text = "CLOSE LOG [ESC / E]"
	ShibuyaLcarsUI.style_lcars_button(close_btn, ShibuyaLcarsUI.COL_PINK, true)
	close_btn.pressed.connect(_close_ship_log)
	_log_shell.footer_box.add_child(close_btn)


func _open_ship_log() -> void:
	_ship_log_open = true
	_log_backdrop.visible = true
	walk_player.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	for c in _log_shell.content_box.get_children():
		c.queue_free()

	_log_shell.status_label.text = "CR %s  |  CARGO %d/%dt  |  HULL %d/%d  |  SHLD %d/%d  |  FUEL %d%%" % [
		ShibuyaLcarsUI.format_int(GameState.credits),
		GameState.total_cargo(),
		GameState.cargo_cap,
		GameState.hull_hp,
		GameState.hull_max,
		GameState.shield_hp,
		GameState.shield_max,
		GameState.fuel_pct,
	]

	var route_lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_YELLOW, 2)
	route_lbl.text = "PLOTTED COURSE: %s" % GameState.selected_star
	_log_shell.content_box.add_child(route_lbl)

	var active_jobs: Array[String] = []
	for m in GameState.missions:
		if bool(m["accepted"]):
			active_jobs.append("%s (%d Cr)" % [m["title"], m["reward"]])
	var job_lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_CYAN_LIGHT, 2)
	job_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	job_lbl.text = "ACTIVE CONTRACTS: %s" % (" | ".join(active_jobs) if not active_jobs.is_empty() else "None — visit Starport Lounge")
	_log_shell.content_box.add_child(job_lbl)

	var pos_lbl := ShibuyaLcarsUI.make_stroked_label(13, ShibuyaLcarsUI.COL_WHITE, 2)
	pos_lbl.text = "STATION RELATIVE COORDS: (%.0f, %.0f, %.0f) m — ALL-STOP INTERIOR WALK" % [
		logical_ship_pos.x, logical_ship_pos.y, logical_ship_pos.z
	]
	_log_shell.content_box.add_child(pos_lbl)


func _close_ship_log() -> void:
	_ship_log_open = false
	_log_backdrop.visible = false
	if walking_interior:
		walk_player.set_physics_process(true)


func _show_toast(msg: String, duration: float = 3.5) -> void:
	_toast_text = msg
	_toast_timer = duration


func _set_walk_mode(enabled: bool) -> void:
	walking_interior = enabled
	ship.pilot_active = not enabled
	walk_player.visible = enabled
	walk_player.set_physics_process(enabled)
	if walk_collider != null:
		walk_collider.disabled = not enabled

	if enabled:
		walk_player.custom_up_node = ship.ship_visual_root
		walk_player.zero_g_active = false
		walk_player.ladder_count = 0
		walk_player.global_position = ship.ship_visual_root.global_transform * Vector3(0.0, 14.65, 0.3)
		walk_player.velocity = Vector3.ZERO
		walk_player.yaw = 0.0
		walk_player.pitch = 0.0
		walk_player.cam.near = 0.15
		walk_player.cam.far = 25000.0
		walk_player.cam.make_current()
		_show_toast("INTERIOR WALK ENGAGED — [G] ZERO-G | [E] HELM OR [U] RESUME FLIGHT", 4.0)
	else:
		walk_player.custom_up_node = null
		walk_player.zero_g_active = false
		walk_player.ladder_count = 0
		walk_player.cam.current = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		ship.update_cameras()


func _nearest_interior_station() -> String:
	if not walking_interior:
		return ""
	var local_p := ship.ship_visual_root.global_transform.affine_inverse() * walk_player.global_position
	if local_p.distance_to(Vector3(0.0, 15.3, -1.2)) <= 3.0:
		return "ship_helm"
	if local_p.distance_to(Vector3(0.0, 8.2, -1.0)) <= 2.8:
		return "ship_log"
	return ""


func _interior_deck_label() -> String:
	var local_p := ship.ship_visual_root.global_transform.affine_inverse() * walk_player.global_position
	if local_p.y < 3.4:
		return "IN-FLIGHT // FLOOR 1: ENGINEERING"
	if local_p.y < 7.0:
		return "IN-FLIGHT // FLOOR 2: CARGO BAY"
	if local_p.y < 10.6:
		return "IN-FLIGHT // FLOOR 3: LIVING SPACE"
	if local_p.y < 14.2:
		return "IN-FLIGHT // FLOOR 4: QUARTERS"
	return "IN-FLIGHT // FLOOR 5: BRIDGE"


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if _zone_kind != Zone.FLIGHT:
		return  # the promenade and ship zones handle their own keys

	if _ship_log_open:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_E:
			_close_ship_log()
		return

	if walking_interior:
		match event.keycode:
			KEY_U:
				_set_walk_mode(false)
			KEY_G:
				walk_player.set_zero_g(not walk_player.zero_g_active)
			KEY_E:
				var near := _nearest_interior_station()
				if near == "ship_helm":
					if ship.docked:
						_launch_from_helm()
					else:
						_set_walk_mode(false)
				elif near == "ship_log":
					_open_ship_log()
			KEY_F2:
				if ship.docked:
					_exit_to_promenade()
			KEY_F3:
				if ps2_post != null:
					ps2_post.cycle_preset()
		return

	match event.keycode:
		KEY_N, KEY_T:
			if waypoints.size() > 0:
				active_wp_idx = (active_wp_idx + 1) % waypoints.size()
				_show_toast("NAV TARGET: %s" % String(waypoints[active_wp_idx]["name"]), 2.5)
		KEY_U:
			_begin_transition("ship", 5)
		KEY_E:
			# Seated in the hangar, E walks the ship; in flight the ship's own helm is used.
			if ship.docked:
				_set_walk_mode(true)
		KEY_F1:
			get_tree().change_scene_to_file("res://scenes/Milestone1Demo.tscn")
		KEY_F3:
			if ps2_post != null:
				ps2_post.cycle_preset()
		KEY_F2, KEY_F4:
			_exit_to_promenade()


func _physics_process(delta: float) -> void:
	if _collision_timer > 0.0:
		_collision_timer = maxf(0.0, _collision_timer - delta)

	# 1. Origin-centered universe translation around HeroShip at (0,0,0)
	if ship.docked and station_ext.dock_target != null:
		var dock_err := station_ext.dock_target.global_position
		sector_root.position -= dock_err
		logical_ship_pos = -sector_root.position
	elif ship.pilot_active:
		sector_root.position -= ship.linear_velocity * delta
		logical_ship_pos = -sector_root.position

		var hit := station_ext.resolve_ship_collision(logical_ship_pos, ship.linear_velocity)
		if bool(hit["hit"]):
			var push: Vector3 = hit["push"]
			sector_root.position -= push
			logical_ship_pos = -sector_root.position
			ship.linear_velocity = hit["vel"]
			var impact := float(hit["impact"])
			if impact > 25.0 and _collision_timer <= 0.0:
				_collision_timer = COLLISION_COOLDOWN_S
				var dmg := clampi(roundi(impact * 0.05), 2, 16)
				GameState.apply_hull_damage(dmg)
				HeroShipBuilder.sync_from_game_state(ship.ship_refs)
				_show_toast("HULL GRAZED STATION SUPERSTRUCTURE (-%d)" % dmg, 2.5)

	# 2. Update station clearance & autopilot target in current render coords
	ship.station_clearance_m = _compute_station_clearance(logical_ship_pos)
	if waypoints.size() > 0:
		var wp_local: Vector3 = waypoints[active_wp_idx]["pos"]
		ship.cruise_target_pos = sector_root.position + wp_local

	# 3. Wrap space dust relative to ship velocity
	if _dust_mmi != null and _dust_mmi.multimesh != null:
		var mm := _dust_mmi.multimesh
		var spd := ship.linear_velocity.length()
		var streak := 1.0 + clampf(spd / 160.0, 0.0, 28.0)
		var dir := ship.linear_velocity.normalized() if spd > 1.0 else -ship.global_transform.basis.z
		var dust_up := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
		var dust_basis := Basis.looking_at(dir, dust_up).scaled(Vector3(1.0, 1.0, streak))
		for i in DUST_COUNT:
			var p := _dust_positions[i] - ship.linear_velocity * delta
			p.x = fposmod(p.x + DUST_HALF, DUST_HALF * 2.0) - DUST_HALF
			p.y = fposmod(p.y + DUST_HALF, DUST_HALF * 2.0) - DUST_HALF
			p.z = fposmod(p.z + DUST_HALF, DUST_HALF * 2.0) - DUST_HALF
			_dust_positions[i] = p
			mm.set_instance_transform(i, Transform3D(dust_basis, p))


func _compute_station_clearance(rel_pos: Vector3) -> float:
	var s := station_ext.station_scale
	var z_clamped := clampf(rel_pos.z, -160.0 * s, 168.0 * s)
	var dz := absf(rel_pos.z - z_clamped)
	var hull_r := 65.5 * s if absf(rel_pos.z) <= 10.5 * s else 42.5 * s
	var dr := maxf(0.0, Vector2(rel_pos.x, rel_pos.y).length() - hull_r)
	if rel_pos.z > 166.5 * s:
		dr = 0.0
	return sqrt(dr * dr + dz * dz)


func _process(delta: float) -> void:
	# Animate ambient shuttle traffic along orbital rings
	for tr in _traffic_ships:
		tr["ang"] = float(tr["ang"]) + float(tr["speed"]) * float(tr["dir"]) * delta
		var a: float = float(tr["ang"])
		var r: float = float(tr["orbit_r"])
		var pos := Vector3(cos(a) * r, sin(a) * r, float(tr["z"]))
		var radial_up := Vector3(cos(a), sin(a), 0.0)
		var tangent := Vector3(-sin(a) * float(tr["dir"]), cos(a) * float(tr["dir"]), 0.0).normalized()
		var n_node := tr["node"] as Node3D
		if n_node != null:
			n_node.position = pos
			n_node.basis = Basis.looking_at(tangent, radial_up).orthonormalized()

	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		_toast_card.visible = true
		_lbl_toast.text = _toast_text
	else:
		_toast_card.visible = false

	_update_flight_hud()


func _update_flight_hud() -> void:
	if waypoints.is_empty():
		return

	var wp: Dictionary = waypoints[active_wp_idx]
	var target_world := sector_root.position + (wp["pos"] as Vector3)
	var target_name := String(wp["name"])
	var target_short := String(wp["short"])
	var target_dist := target_world.length()
	var st_dist := sector_root.position.length()
	var dock_world := station_ext.dock_target.global_position if station_ext.dock_target != null else target_world
	var dock_dist := dock_world.length()

	# Top-Left
	_lbl_sector.text = _interior_deck_label() if walking_interior else "SOL // %s" % GameState.station_name.to_upper()
	_lbl_dist_pill.text = "%.1f KM" % (st_dist / 1000.0)
	_lbl_creds.text = "%s CR" % ShibuyaLcarsUI.format_int(GameState.credits)
	_lbl_cargo.text = "CARGO %d/%dT" % [GameState.total_cargo(), GameState.cargo_cap]
	_lbl_route.text = "COURSE: %s" % GameState.selected_star.to_upper()

	# Top-Center Target Pill & Crazy Taxi Guide Arrow
	var badge_sb := _badge_panel.get_theme_stylebox("panel") as StyleBoxFlat
	var mode_txt := ship.get_autopilot_label() if not walking_interior else ("ZERO-G" if walk_player.zero_g_active else "WALK 1G")
	badge_sb.bg_color = ship.get_gear_color() if not walking_interior else ShibuyaLcarsUI.COL_LAVENDER
	_badge_label.text = mode_txt
	_lbl_target_main.text = target_name
	var closing_ms := 0.0
	if target_dist > 1.0:
		closing_ms = ship.linear_velocity.dot(target_world / target_dist)
	_lbl_target_sub.text = "%+d M/S" % roundi(closing_ms)

	var inv_ship := ship.global_transform.basis.inverse()
	var local_t := inv_ship * target_world
	var az_angle := atan2(local_t.x, -local_t.z)
	_guide_arrow.set_data(az_angle, target_dist, target_short, local_t.z > 0.0)

	# Top-Right Systems Stack
	_bar_hull.set_value(GameState.hull_ratio())
	_bar_shld.set_value(GameState.shield_ratio())
	_bar_cap.set_value(ship.boost_capacitor)
	_bar_spool.set_value(ship.supercruise_spool, "LOCK" if ship.supercruise_spool >= 0.99 else ("%d%%" % roundi(ship.supercruise_spool * 100.0)))
	var cam_tag := "INTERIOR" if walking_interior else ("BRIDGE" if ship.use_cockpit_cam else "CHASE")
	var fa_tag := "FA:ON" if ship.flight_assist else "DRIFT"
	var aim_tag := "AIM:MOUSE" if ship.mouse_aim_enabled else "AIM:KEYS"
	var vid_tag := ps2_post.get_preset_label().to_upper() if ps2_post != null else "NATIVE"
	_lbl_flags.text = "%s · %s · %s · F3:%s" % [fa_tag, cam_tag, aim_tag, vid_tag]

	# Bottom-Left Radar (Ship-Local Coords)
	var radar_wps: Array = []
	for w in waypoints:
		radar_wps.append({
			"short": w["short"],
			"rel_pos": inv_ship * (sector_root.position + (w["pos"] as Vector3)),
		})
	var station_rel := inv_ship * sector_root.position
	var station_axis_rel := inv_ship * Vector3.BACK
	var dock_rel := inv_ship * dock_world
	_radar.set_data(station_rel, station_axis_rel, 32800.0, 4200.0, dock_rel, radar_wps, active_wp_idx, 28000.0)

	# Bottom-Left Controls Bar
	if walking_interior:
		_lbl_controls.text = "WASD WALK · SPACE/C LIFT · G ZERO-G · E TERMINAL · U HELM · F3 VIDEO"
	else:
		_lbl_controls.text = "W/S THRUST · A/D/SPC/C STRAFE · ARROWS/RMB STEER · Q/E ROLL · 1/2/3 GEAR · N/T TARGET · L DOCK · U WALK · F2 PROMENADE"

	# Bottom-Right Speedo
	_speedo.set_data(
		ship.linear_velocity.length(),
		ship.get_max_gear_speed(),
		ship.get_gear_label(),
		ship.get_gear_color(),
		ship.boost_active,
		ship.supercruise_spool
	)

	# Center Tactical Flight Reticle
	if walking_interior:
		_reticle.visible = false
	else:
		_reticle.visible = true
		var active_cam := ship.cockpit_cam if ship.use_cockpit_cam else ship.chase_cam
		_reticle.set_flight_data(
			active_cam,
			ship.linear_velocity,
			ship.mouse_aim_enabled or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT),
			ship.mouse_aim_vec,
			target_world,
			target_short,
			target_dist,
			closing_ms,
			ship.supercruise_spool,
			ship.docked
		)

	# Bottom-Center Contextual Prompt
	if walking_interior:
		var near := _nearest_interior_station()
		if near == "ship_helm":
			_prompt_card.visible = true
			_lbl_prompt_key.text = "E"
			_lbl_prompt_text.text = "RESUME BRIDGE FLIGHT"
		elif near == "ship_log":
			_prompt_card.visible = true
			_lbl_prompt_key.text = "E"
			_lbl_prompt_text.text = "OPEN SHIP LOG & TELEMETRY"
		else:
			_prompt_card.visible = false
	elif ship.docked:
		_prompt_card.visible = true
		_lbl_prompt_key.text = "E"
		_lbl_prompt_text.text = "DISEMBARK TO PROMENADE BAY"
	elif dock_dist <= 2600.0 and ship.autopilot != HeroShip.AutopilotMode.APPROACH_DOCK:
		_prompt_card.visible = true
		_lbl_prompt_key.text = "L"
		_lbl_prompt_text.text = "ENGAGE AUTO-DOCK (BERTH A-1)"
	else:
		_prompt_card.visible = false
