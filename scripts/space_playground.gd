extends Node3D

## The one scene: space, the station, and everything inside the station.
## - HeroShip anchored at (0,0,0) while SectorRoot moves around it.
## - Full-scale Island 3 O'Neill station with the habitat and promenade built inside its drum. The ship lifts off
##   Pad 0 on the promenade, flies to the axis and out through the tunnel and mail slot, and lands the same way.
## - The habitat turns with the drum. Near the station the whole sector is turned back by the same amount, so the
##   city holds still around the ship and the stars turn instead. In open space the stars hold still.
## - The cockpit view is the captain's chair on the ship's own bridge (see bridge_station.gd). [U] stands up from it
##   to walk the ship, whose rooms are the one part that is still a zone of its own.
## - Tactical Avionics orbital flight HUD + Ship Log modal.

const DUST_COUNT := 160
const DUST_HALF := 80.0
const COLLISION_COOLDOWN_S := 0.75

const PROMENADE_SCENE := preload("res://scenes/ONeillPromenade.tscn")
const SHIP_SCENE_PATH := "res://scenes/TNGShipInterior.tscn"
## The ship's rooms are bigger than the hull they are in, so they live in their own spot of the sector, kept apart
## by layers rather than distance: they draw only on ShipWindows.ROOM_LAYER (hidden when not aboard), sector lights
## leave that layer alone, and their bodies sit on physics layer ROOM_BODY_BIT, which only the walker touches while
## aboard. Kept within ~2 km of the origin on purpose: at 72 km (the old offset) 32-bit positions only resolve ~4 mm,
## so 2-3 mm trim offsets z-fought and the walker's contacts on the stairs were just as coarse. Here they resolve ~0.1 mm.
const SHIP_ZONE_OFFSET := Vector3(0.0, -1500.0, 0.0)
const AWAY_ZONE_OFFSET := Vector3(0.0, -3200.0, 0.0)
const HANGAR_ZONE_OFFSET := Vector3(0.0, -4800.0, 0.0)
const SITE_ZONE_OFFSET := Vector3(0.0, -6400.0, 0.0)
const PROMENADE_SITE_PATH := "res://sites/pacifica_promenade.site"
const ROOM_BODY_BIT := 10     # physics layer 11: everything solid in the ship's rooms
const ROOM_WALKER_BIT := 11   # physics layer 12: the walker while aboard (room areas look for this)
const WALKER_LAYER := 2       # the walker's usual layer / mask (Player.tscn)
const WALKER_MASK := 1
const BeowulfMaydayQuestRef := preload("res://scripts/quests/beowulf_mayday.gd")
const QuestLogUIRef := preload("res://scripts/quests/quest_log_ui.gd")
const AwayZoneRef := preload("res://scripts/away/away_zone.gd")
const HangarZoneRef := preload("res://scripts/station/hangar_zone.gd")
const SiteZoneRef := preload("res://scripts/site/site_zone.gd")
const RadioChatterRef := preload("res://scripts/audio/radio_chatter.gd")
## Station orbit around Earth (see OrbitFrame). Off holds it at its place at orbit time 0.
const ORBIT_ENABLED := true
const SOL_HULL_BURN_TOAST_S := 4.0
const STATION_DRAW_M := 20000000.0   # past this the station is far too small to see
const STATION_REACH_M := 20000.0     # its furthest part from its centre
const STATION_AVOID_R_M := 8000.0     # kept clear all along its axis
const DOCK_STOP_M := 24000.0         # cruising back to the station from far off ends this far from the slot
const DUST_MAX_VISUAL_SPEED := 360.0  # stays well below DUST_HALF*fps so dust never aliases backwards
## While the ship is in another system the station is parked this far off, out of every distance check.
const AWAY_STATION := Vector3(0.0, 0.0, 1.0e12)
const JUMP_FADE_IN_S := 0.6
const JUMP_HOLD_S := 1.4
const JUMP_FADE_OUT_S := 0.9
const ARRIVE_SPEED := 120.0   # m/s, coasting out of the far gate

## Who the player is right now: flying, promenade, ship interior, away mission, sunken hangar, or .site concourse/outpost.
enum Zone { FLIGHT, PROMENADE, SHIP, AWAY, HANGAR, SITE }

## Off: docking opens the station menu (Elite style) and the promenade is not walked. The walking code is all still
## here; set this back to true to bring the on-foot station and boarding ramp back.
const WALKABLE_INTERIORS := true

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
var _last_ship_walk_xf: Transform3D = Transform3D.IDENTITY
var _zone_kind: int = Zone.FLIGHT
var _zones: Dictionary = {}       # Zone -> zone root (Node3D), built on first visit
var _zone_envs: Dictionary = {}   # Zone -> the Environment that zone was authored with
var _space_env: Environment
var _zone_busy: bool = false

## The promenade script and the habitat it owns, living inside station_ext.spinning_drum.
var promenade: Node3D
var habitat: ONeillStation
var pad: Marker3D   # where the docked ship sits: berth A-1 of the berth ring (Pad 0 retired 2026-11-29)
var berth_port: BerthPort  # on foot round the docked ship: ramp, concourse, JET ORBITAL transit
var transit_line: TransitLine  # walk-on JET ORBITAL densha, docking hall <-> promenade
var _live_env: Environment
var _habitat_env: Environment
var _habitat_sun: DirectionalLight3D
var _habitat_sun_energy: float = 1.9
var _space_sun_energy: float = 1.9
var inside_t: float = 0.0   # 0 = lit by open space, 1 = lit by the habitat
var spin_lock: float = 0.0  # 0 = stars hold still, 1 = the habitat holds still
var _bridge: BridgeStation   # the captain's chair, holo screen and scanner
var _landing_hud: LandingHud
var _windows: ShipWindows   # live view out of the interior's windows
var _living_window: StarterLivingWindow   # the Starter's living-room portholes, seen while walking its interior
var _sector_angle: float = 0.0
var combat: CombatManager = null
var asteroid_field: AsteroidField = null
var _was_docked: bool = false
var _last_region: StationFlightVolume.Region = StationFlightVolume.Region.SPACE

var _dust_mmi: MultiMeshInstance3D
var _dust_positions: PackedVector3Array = PackedVector3Array()
var _buoy_nodes: Array[Node3D] = []
var _traffic_ships: Array[Dictionary] = []
var _collision_timer: float = 0.0
var _toast_text: String = ""
var _solar: SolarSystem
var _gates: JumpGates
var _stars: Array[Dictionary] = []
var _station_wp_count: int = 0       # waypoints before this are the station's own; after it, the system's
var _gate_local_prev: Array[Vector3] = []
var _jumping: bool = false
var _ship_sol := Vec3D.new()         # the ship's place in the Sol frame
var _sol_to_world := Basis.IDENTITY
var _saved_docked: bool = false        # for noticing the moment the ship docks
var _prev_shield_hp: int = -1
var _prev_hull_hp: int = -1
var _pause_open: bool = false
var _pause_layer: CanvasLayer = null
var _station_menu: StationMenu = null
var _pause_resume_btn: Button = null
var _pause_quit_btn: Button = null
var _pause_quit_armed := false
var _far: bool = false               # _ship_sol leads and the sector follows it, instead of the other way round
var _sector_s: float = 1.0           # how much nearer and smaller the station is drawn (1 unless it is far off)
var _sun_dir := Vector3.UP           # world, ship to Sun
var _sun_up := Vector3.UP            # the light's own up, as it was set in the scene
var _sky_sun_dir := Vector3.ZERO
var _dock_stop: bool = false
var _orbit_t: float = 0.0
var _sun_state: int = SunRules.Heat.SAFE
var _sun_burn_acc: float = 0.0
var _scoop_accum_t: float = 0.0
var _scoop_active: bool = false
var _scoop_rate_now: float = 0.0
var _scoop_toast_cd: float = 0.0
var _customs_scanned_this_approach: bool = false
var _customs_scan_t: float = 0.0
var _customs_scan_dur: float = 0.0
var _hail_ui: HailUI = null
var _active_encounter: Dictionary = {}
var _encounter_cd: float = 85.0
var _encounter_rng := RandomNumberGenerator.new()
var _toast_timer: float = 0.0
var _ship_log_open: bool = false
var _has_station: bool = true
var _station_host_name: String = "Earth"
var current_station_theme: Dictionary = {}
var _galaxy_map_layer: CanvasLayer = null
var _galaxy_map: GalaxyMap = null
var _galaxy_map_open: bool = false
var _room_isolate_cb: Callable = Callable()
var _beowulf_beacon_sol: Vec3D = null
var _beowulf_wreck: Node3D = null
var _beowulf_saucer: Saucer = null
var _beowulf_hail_delay: float = 11.0
var _beowulf_board_prompt_t: float = 0.0
var _away_zone: AwayZoneRef = null
var _quest_log_ui: QuestLogUIRef = null
var _quest_log_open: bool = false
var _phase2_outpost_sol: Vec3D = null
var _hangar_zone: HangarZoneRef = null
var _site_zone: SiteZoneRef = null
var _radio_chatter: RadioChatterRef = null

# Tactical Avionics Flight HUD Controls
var _reticle: SpaceUI.FlightReticleOverlay
var _lbl_sector: Label
var _lbl_dist_pill: Label
var _lbl_creds: Label
var _lbl_cargo: Label
var _lbl_rank: Label
var _bar_rank: ProgressBar
var _lbl_route: Label
var _badge_panel: PanelContainer
var _badge_label: Label
var _lbl_target_main: Label
var _lbl_target_sub: Label
var _guide_arrow: SpaceUI.GuideArrowWidget
var _toast_card: SpaceUI.TacticalPanel
var _lbl_toast: Label
var _bar_hull: SpaceUI.InstrumentBar
var _bar_shld: SpaceUI.InstrumentBar
var _bar_cap: SpaceUI.InstrumentBar
var _bar_spool: SpaceUI.InstrumentBar
var _lbl_pips: Label
var _lbl_flags: Label
var _radar: SpaceUI.OrbitalRadarWidget
var _speedo: SpaceUI.SpeedoWidget
var _prompt_card: SpaceUI.TacticalPanel
var _lbl_prompt_key: Label
var _lbl_prompt_text: Label
var _lbl_controls: Label

var _log_backdrop: ColorRect
var _log_shell: SpaceUI.TerminalShell


func _ready() -> void:
	GameInput.ensure_actions()
	_space_env = world_env.environment
	# Subtle bloom so engine bells, phaser beams and emergency beacons bloom cleanly (Pass E).
	_space_env.glow_enabled = true
	_space_env.glow_hdr_threshold = 1.08
	_space_env.glow_intensity = 0.35
	_space_env.glow_bloom = 0.08
	_live_env = _space_env.duplicate() as Environment
	world_env.environment = _live_env
	if ship != null and ship.cockpit_holo != null:
		ship.cockpit_holo.setup_viewscreen(ship, _live_env)
	_sun_up = sun.global_transform.basis.y
	_space_sun_energy = sun.light_energy
	# The Sun is a body out in the system, so the sky only has its glow
	(_live_env.sky.sky_material as ShaderMaterial).set_shader_parameter("sun_disc_on", 0.0)
	_build_habitat()
	berth_port = BerthPort.new()
	berth_port.name = "BerthPort"
	add_child(berth_port)
	var fv := station_ext.flight_volume
	berth_port.setup(station_ext.spinning_drum, walk_player, habitat, station_ext.berth_markers, func(u: float, z: float) -> float: return fv.ground_height(u, z))
	berth_port.board_requested.connect(func() -> void: _begin_transition("ship", TNGShipInteriorScene.default_boarding_deck()))
	transit_line = TransitLine.new()
	transit_line.name = "TransitLine"
	add_child(transit_line)
	transit_line.setup(station_ext.spinning_drum, walk_player, habitat, _live_env, func(u: float, z: float) -> float: return fv.ground_height(u, z), self)
	_set_walk_mode(false)
	_build_solar_system()
	_build_waypoint_buoys()
	_station_wp_count = waypoints.size()
	_build_orbital_traffic()
	_build_space_dust()
	_build_flight_hud()
	_build_ship_log_modal()
	combat = CombatManager.new()
	add_child(combat)
	combat.setup(self, ship)
	asteroid_field = AsteroidField.new()
	add_child(asteroid_field)
	asteroid_field.setup(self, ship, combat)
	combat.asteroid_field = asteroid_field
	asteroid_field.rebuild(_solar.system, _solar.bodies)
	_add_body_waypoints()

	ship.station = station_ext
	ship.dock_target = pad
	ship.dock_request_override = _request_classic_dock
	ship.launch_override = _classic_launch
	if ship.is_starter_ship:
		# The Starter measures about 34.5 m across, 30 m nose to tail and 16 m tall, with its origin on its belly,
		# so its hull has no ring below the origin and it can settle on the pad.
		station_ext.flight_volume.set_ship_hull(-16.0, 14.0, 17.0, 10.0, 0.0, 0.0, 15.0)
	ship.view_changed.connect(_refresh_view)
	ship.notice.connect(func(text: String) -> void: _show_toast(text, 4.0))

	var starting_docked := GameState.spawn_docked_in_hangar or GameState.spawn_in_ship or GameState.spawn_in_promenade or GameState.launched_from_dock
	if starting_docked and GameState.current_system != StarSystems.HOME and GameState.current_system != "":
		_jump_to(GameState.current_system, true)

	if GameState.spawn_docked_in_hangar:
		GameState.spawn_docked_in_hangar = false
		_begin_docked()
	elif GameState.spawn_in_ship or GameState.spawn_in_promenade:
		# Entry from another scene: the ship is on its pad, and the player is already on foot.
		var to_ship := GameState.spawn_in_ship
		GameState.spawn_in_ship = false
		GameState.spawn_in_promenade = false
		_begin_docked()
		if WALKABLE_INTERIORS:
			if to_ship:
				_perform_transition("ship", 2)
			else:
				_perform_enter_hangar(false)
		# Otherwise stay in the cockpit: the first docked frame opens the station menu
	elif not GameState.pending_flight.is_empty():
		_restore_flight()
	elif GameState.resume_space_coords:
		GameState.resume_space_coords = false
		_set_ship_logical_pos(GameState.saved_space_pos)
		if GameState.saved_space_basis.determinant() > 0.1:
			ship.global_transform.basis = GameState.saved_space_basis
		active_wp_idx = clampi(GameState.saved_space_wp_idx, 0, maxi(0, waypoints.size() - 1))
		ship.gear = HeroShip.FlightGear.IMPULSE
		ship.linear_velocity = Vector3.ZERO
		ship.use_cockpit_cam = true
		_show_toast("RETURNED TO HELM FROM SHIP INTERIOR — ALL SYSTEMS NOMINAL", 3.5)
	elif GameState.launched_from_dock:
		GameState.launched_from_dock = false
		_begin_docked()
		ship.undock()
	else:
		# Scenic orbital vantage overlooking the Fore Solarium Windows, Shoulder Decks & the mail slot
		var vantage := Vector3(4800.0, 1900.0, 20800.0)
		_set_ship_logical_pos(vantage)
		var look_dir := (Vector3(0.0, 400.0, 11800.0) - vantage).normalized()
		ship.global_transform.basis = Basis.looking_at(look_dir, Vector3.UP)
		ship.gear = HeroShip.FlightGear.IMPULSE
		ship.linear_velocity = look_dir * 45.0
		ship.use_cockpit_cam = true
		ship.update_cameras()
		_show_toast("ORBITAL FLIGHT READY — [ARROWS/RMB] STEER · [Z] MOUSE-AIM · [O] CRUISE · [V] VIEW", 5.5)

	_update_region(0.0, true)
	_refresh_view()


## The habitat and promenade, inside the same drum that is seen from space.
func _build_habitat() -> void:
	promenade = PROMENADE_SCENE.instantiate() as Node3D
	habitat = promenade.get_node("ONeillStation") as ONeillStation
	habitat.embedded = true
	habitat.spin_enabled = false  # it turns with the drum it sits in
	_habitat_env = (promenade.get_node("WorldEnvironment") as WorldEnvironment).environment
	_habitat_sun = promenade.get_node("Sun") as DirectionalLight3D
	_habitat_sun_energy = _habitat_sun.light_energy
	for node_name in ["WorldEnvironment", "Player", "PS2PostLayer"]:
		var old := promenade.get_node_or_null(node_name)
		if old != null:
			promenade.remove_child(old)
			old.free()
	promenade.set("player", walk_player)
	promenade.set("ps2_post", ps2_post)
	promenade.connect("transition_requested", _on_zone_transition)
	station_ext.spinning_drum.add_child(promenade)
	promenade.call("set_active", false)

	habitat.show_parked_ship()
	habitat.open_fore_cap()
	# Dock & launch directly from the Oval Starport Plaza landing pad!
	pad = habitat.pad_marker if habitat.pad_marker != null else (station_ext.berth_markers.get("A-1", null) as Marker3D)
	ship.gangway = null
	if habitat.gangway != null:
		habitat.gangway.set_extended(false, true)
	station_ext.flight_volume.heightmap = habitat.heightmap
	station_ext.flight_volume.set_city_boxes(habitat.city_boxes)


func _set_ship_logical_pos(pos: Vector3) -> void:
	_far = false
	_sector_s = 1.0
	sector_root.visible = true
	sector_root.scale = Vector3.ONE
	logical_ship_pos = pos
	sector_root.position = -pos
	_locate_ship()


## Docked on its berth, in the cockpit. The ship stays on the berth until the pilot lifts off.
func _begin_docked() -> void:
	_far = false
	_sector_s = 1.0
	sector_root.visible = true
	sector_root.scale = Vector3.ONE
	if pad == null or not is_instance_valid(pad) or not pad.is_inside_tree():
		pad = habitat.pad_marker if (habitat != null and habitat.pad_marker != null) else (station_ext.berth_markers.get("A-1", null) as Marker3D)
		ship.dock_target = pad
	ship.docked = true
	ship.undock_t = -1.0
	ship.departing = false
	ship.gear = HeroShip.FlightGear.DOCKING
	ship.linear_velocity = Vector3.ZERO
	ship.angular_vel_local = Vector3.ZERO
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	ship.use_cockpit_cam = true
	ship.global_transform.basis = ship.pad_basis()
	sector_root.position -= pad.global_position
	logical_ship_pos = -sector_root.position
	_locate_ship()
	GameState.ship_location_mode = "DOCKED_STATION"
	if habitat.gangway != null:
		habitat.gangway.set_extended(true, true)
	_update_region(0.0, true)


## Helm command: take the pilot's seat on the pad. Nothing moves until the pilot lifts off.
func _take_helm_on_pad() -> void:
	_show_toast("CLEARED FOR DEPARTURE — [W] LIFT OFF | [L] AUTO-LAUNCH | [V] OUTSIDE VIEW", 6.0)


## Walk out of the ship into the sunken Hangar Bay (with elevator up to the Promenade). Only possible on the pad.
func _exit_to_promenade() -> void:
	if not ship.docked:
		_show_toast("NOT DOCKED — SETTLE ON BERTH A-1 TO DISEMBARK ([L] AUTO-DOCK)", 3.5)
		return
	if not WALKABLE_INTERIORS:
		_open_station_menu()
		return
	_enter_hangar_zone(false)


func _enter_hangar_zone(from_elevator: bool = false) -> void:
	if _zone_busy:
		return
	_zone_busy = true
	if from_elevator:
		Sfx.play("elevator_chime", -8.0, 1.0, "UI")
	else:
		Sfx.play("pad_hydraulic", -6.0, 1.0, "UI")
		_show_toast("LOWERING PAD INTO HANGAR BAY 01...", 2.0, "")
	var started := SceneFade.fade_then(get_tree(),
		func() -> void: _perform_enter_hangar(from_elevator),
		func() -> void: _zone_busy = false)
	if not started:
		_perform_enter_hangar(from_elevator)
		_zone_busy = false


func _perform_enter_hangar(from_elevator: bool = false) -> void:
	var hull_id := String(GameState.ship_loadout().get("hull", ShipHulls.STARTER))
	var has_prom := not _uses_classic_dock()
	if _hangar_zone == null or not is_instance_valid(_hangar_zone):
		_hangar_zone = HangarZoneRef.new()
		_hangar_zone.name = "HangarZone"
		_hangar_zone.position = HANGAR_ZONE_OFFSET
		add_child(_hangar_zone)
		_hangar_zone.service_requested.connect(_on_hangar_service_requested)
		_hangar_zone.elevator_requested.connect(_on_hangar_elevator_requested)
		_hangar_zone.launch_requested.connect(_on_hangar_launch_requested)
		_hangar_zone.setup(walk_player, GameState.station_name, hull_id, has_prom, true)
		_isolate_room_node(_hangar_zone, _hangar_zone)
	else:
		_hangar_zone.station_title = GameState.station_name.to_upper()
		_hangar_zone.has_promenade_elevator = has_prom
		_hangar_zone.sync_parked_ship(hull_id)
		_isolate_room_node(_hangar_zone, _hangar_zone)
	ship.pilot_active = false
	walk_player.ladder_count = 0
	walk_player.velocity = Vector3.ZERO
	walk_player.visible = true
	walk_player.jump_enabled = false
	walk_collider.disabled = false
	walk_player.set_physics_process(true)
	walk_player.set_process_unhandled_input(true)
	_activate_zone(Zone.HANGAR)
	_hangar_zone.enter_zone(from_elevator)


func _on_hangar_service_requested(service_id: String) -> void:
	if _hangar_zone != null:
		_hangar_zone.set_process_unhandled_input(false)
	walk_player.set_physics_process(false)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_open_station_menu(service_id)


func _on_hangar_elevator_requested() -> void:
	if _zone_busy:
		return
	_zone_busy = true
	Sfx.play("elevator_chime", -8.0, 1.0, "UI")
	var started := SceneFade.fade_then(get_tree(),
		func() -> void: _perform_enter_promenade_site(),
		func() -> void: _zone_busy = false)
	if not started:
		_perform_enter_promenade_site()
		_zone_busy = false


func _perform_enter_promenade_site() -> void:
	if _site_zone == null or not is_instance_valid(_site_zone):
		_site_zone = SiteZoneRef.new()
		_site_zone.name = "PromenadeSiteZone"
		_site_zone.position = SITE_ZONE_OFFSET
		add_child(_site_zone)
		_site_zone.service_requested.connect(_on_site_service_requested)
		_site_zone.elevator_return_requested.connect(_on_site_elevator_return)
		_site_zone.load_site(PROMENADE_SITE_PATH, walk_player, GameState.station_name + " CONCOURSE", DisplayServer.get_name() != "headless", true)
		_isolate_room_node(_site_zone, _site_zone)
	ship.pilot_active = false
	walk_player.ladder_count = 0
	walk_player.velocity = Vector3.ZERO
	walk_player.visible = true
	walk_player.jump_enabled = false
	walk_collider.disabled = false
	walk_player.set_physics_process(true)
	walk_player.set_process_unhandled_input(true)
	_activate_zone(Zone.SITE)
	_site_zone.enter_zone()


func _on_site_service_requested(service_id: String) -> void:
	if _site_zone != null:
		_site_zone.set_process_unhandled_input(false)
	walk_player.set_physics_process(false)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_open_station_menu(service_id)


func _on_site_elevator_return() -> void:
	_enter_hangar_zone(true)


func _on_hangar_launch_requested() -> void:
	if _zone_busy:
		return
	_zone_busy = true
	var started := SceneFade.fade_then(get_tree(),
		func() -> void: _perform_launch_from_hangar(),
		func() -> void: _zone_busy = false)
	if not started:
		_perform_launch_from_hangar()
		_zone_busy = false


var _launching_from_menu: bool = false


func _perform_launch_from_hangar() -> void:
	if _hangar_zone != null and is_instance_valid(_hangar_zone):
		_hangar_zone.set_active(false)
	if _site_zone != null and is_instance_valid(_site_zone):
		_site_zone.set_active(false)
	walk_player.visible = false
	walk_player.velocity = Vector3.ZERO
	walk_player.ladder_count = 0
	walk_player.jump_enabled = true
	walk_collider.disabled = true
	walk_player.set_physics_process(false)
	walk_player.set_process_unhandled_input(false)
	if walk_player.cam != null:
		walk_player.cam.current = false
	_activate_zone(Zone.FLIGHT)
	ship.pilot_active = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_autosave()
	if _uses_classic_dock():
		_perform_classic_launch()
	else:
		ship.undock(true)


## Station services while docked: market, contracts, outfitter, repairs, pilot rank, and Launch.
func _open_station_menu(initial_tab: String = "") -> void:
	if not ship.docked:
		return
	if _station_menu == null:
		_station_menu = StationMenu.new()
		_station_menu.name = "StationMenu"
		add_child(_station_menu)
		_station_menu.host_sync = func() -> void:
			var hull_id := String(GameState.ship_loadout().get("hull", ShipHulls.STARTER))
			var prev_hull := ship.current_hull_id
			if ship.sync_hull_model(hull_id):
				if prev_hull != hull_id:
					if combat != null:
						combat.sync_turret_mounts()
					if ship.cockpit_holo != null:
						ship.cockpit_holo.setup_viewscreen(ship, _live_env)
			if _zone_kind == Zone.HANGAR or _zone_kind == Zone.SITE:
				if walk_player != null and walk_player.cam != null:
					walk_player.cam.make_current()
			elif _zone_kind == Zone.FLIGHT and prev_hull != hull_id:
				_refresh_view()
			if habitat != null and habitat.has_method("sync_parked_ship_hull"):
				habitat.sync_parked_ship_hull(hull_id)
			if _hangar_zone != null and is_instance_valid(_hangar_zone):
				_hangar_zone.sync_parked_ship(hull_id)
				_isolate_room_node(_hangar_zone, _hangar_zone)
			if ship.ship_refs is Dictionary and not (ship.ship_refs as Dictionary).is_empty():
				HeroShipBuilder.sync_from_game_state(ship.ship_refs)
			_autosave()  # every deal at the station is kept, as Continue opens here
		_station_menu.launch_requested.connect(_launch_from_station_menu)
		_station_menu.quit_to_menu_requested.connect(_quit_to_main_menu)
		_station_menu.closed.connect(func() -> void:
			if _launching_from_menu:
				return
			if _zone_kind == Zone.HANGAR and _hangar_zone != null:
				walk_player.set_physics_process(true)
				_hangar_zone.set_process_unhandled_input(true)
				_hangar_zone._restore_focus()
			elif _zone_kind == Zone.SITE and _site_zone != null:
				walk_player.set_physics_process(true)
				_site_zone.set_process_unhandled_input(true)
				_site_zone._restore_focus()
			else:
				ship.pilot_active = not walking_interior and not _pause_open)
	if _station_menu.is_open:
		return
	ship.pilot_active = false
	_station_menu.open(initial_tab)


func _launch_from_station_menu() -> void:
	_launching_from_menu = true
	if _station_menu != null and _station_menu.is_open:
		_station_menu.close()
	_launching_from_menu = false
	if _zone_kind == Zone.HANGAR or _zone_kind == Zone.SITE:
		if _site_zone != null and is_instance_valid(_site_zone):
			_site_zone.set_active(false)
		_on_hangar_launch_requested()
		return
	ship.pilot_active = true
	_autosave()
	ship.undock(true)  # the autopilot flies the ship all the way out, like Elite's Launch


func station_menu_open() -> bool:
	return _station_menu != null and _station_menu.is_open


## Classic Elite docking for stations whose interior is not built yet (Coriolis, Ring, Outpost): the O'Neill hall and
## pad are only real inside the O'Neill drum, so elsewhere a docking request close in fades straight into the
## station menu, and Launch fades back out to open space just off the station.
const CLASSIC_DOCK_RANGE_M := 25000.0
const CLASSIC_LAUNCH_POS := Vector3(0.0, 0.0, 21500.0)  # off the station's nose, in station coordinates


func _uses_classic_dock() -> bool:
	return _has_station and station_ext != null and station_ext.archetype != "ONEILL"


func _request_classic_dock() -> bool:
	if not _uses_classic_dock():
		return false
	var dist := station_ext.to_station(ship.global_position).length()
	if dist > CLASSIC_DOCK_RANGE_M:
		_show_toast("DOCKING REQUEST DENIED — CLOSE TO WITHIN %d KM OF %s ([N] TARGET · [O] CRUISE)" % [
			int(CLASSIC_DOCK_RANGE_M / 1000.0), GameState.station_name.to_upper()], 4.0, "warn")
		return true
	ship.pilot_active = false
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	_show_toast("DOCKING GRANTED — %s" % GameState.station_name.to_upper(), 2.5, "chime")
	var started := SceneFade.fade_then(get_tree(), func() -> void:
		_begin_docked()
		if WALKABLE_INTERIORS:
			_perform_enter_hangar(false)
		else:
			_refresh_view())
	if not started:
		ship.pilot_active = true
	return true


func _perform_classic_launch() -> void:
	ship.docked = false
	ship.departing = false
	ship.undock_t = -1.0
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	ship.gear = HeroShip.FlightGear.IMPULSE
	ship.angular_vel_local = Vector3.ZERO
	_set_ship_logical_pos(CLASSIC_LAUNCH_POS)
	ship.global_transform.basis = Basis.looking_at(Vector3.BACK, Vector3.UP)  # nose pointing away from the station
	ship.linear_velocity = Vector3.BACK * 60.0
	ship.use_cockpit_cam = true
	ship.pilot_active = true
	GameState.ship_location_mode = "IN_SPACE"
	if habitat != null and habitat.gangway != null:
		habitat.gangway.set_extended(false, true)
	_update_region(0.0, true)
	_refresh_view()
	_show_toast("LAUNCHED FROM %s — [L] REQUEST DOCKING" % GameState.station_name.to_upper(), 4.0, "chime")


func _classic_launch(_fly_out: bool) -> bool:
	if not _uses_classic_dock():
		return false
	if _station_menu != null and _station_menu.is_open:
		_station_menu.close()
	ship.pilot_active = false
	var started := SceneFade.fade_then(get_tree(), _perform_classic_launch)
	if not started:
		_perform_classic_launch()
	return true


## Back to the title screen. Docked, the game is saved first; in flight nothing is, so Continue opens at the last dock.
func _quit_to_main_menu() -> void:
	_autosave()
	SceneFade.change_scene(get_tree(), "res://scenes/MainMenu.tscn")


## Zone switching -----------------------------------------------------------------------------------
## Boarding and leaving the ship is a short fade. The promenade is in the flight sector, beside the ship.
## Only the ship's five decks are kept elsewhere.

func _begin_transition(target: String, arg: int = 0) -> void:
	if _zone_busy:
		return
	# Starter Corvette on the plaza pad: the parked ship is walked in the promenade zone, so the chair and the
	# ramp are in the same world as the flight. No fades here, only camera moves.
	if ship.is_starter_ship and ship.docked:
		if target in ["launch", "hangar", "sit"] and _zone_kind == Zone.PROMENADE:
			_sit_in_starter_ship()
			return
		if target == "promenade" and _zone_kind == Zone.FLIGHT:
			_stand_up_in_starter_ship()
			return
	if _zone_kind == Zone.SHIP and target in ["launch", "flight", "hangar"] and _on_bridge():
		_sit_down()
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
			if ship.docked:
				_enter_zone(Zone.PROMENADE, true)
				if ship.is_starter_ship and arg == 1:
					promenade.call("_board_starter_ship", -6.0)
				elif berth_port != null and ship.at_berth():
					berth_port.put_walker_at_ramp()
		"ship":
			if ship.is_starter_ship and ship.docked:
				_enter_zone(Zone.PROMENADE, true)
				promenade.call("_board_starter_ship", -2.8)
			else:
				_enter_zone(Zone.SHIP, arg)
		"hangar", "launch":
			_take_helm()
			if ship.docked:
				_take_helm_on_pad()
		"flight":
			_take_helm()


## From walking the parked Starter Corvette's cockpit into the pilot's seat, in one camera move, no fade.
## The walk camera glides to the cockpit camera's pose (measured in the parked ship's frame, so the turning drum
## cannot pull it off), then the parked ship is swapped for the flying one, which stands exactly where it was.
const SEAT_GLIDE_S := 0.85
var _seat_glide_cam: Camera3D = null


func _sit_in_starter_ship() -> void:
	var parked := habitat.parked_ship if habitat != null else null
	if parked == null:
		_perform_transition("launch", 0)
		return
	_zone_busy = true
	promenade.call("set_active", false)
	walk_player.set_physics_process(false)
	walk_player.velocity = Vector3.ZERO
	walk_collider.disabled = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var from_cam := walk_player.cam
	_seat_glide_cam = Camera3D.new()
	_seat_glide_cam.name = "SeatGlideCam"
	_seat_glide_cam.fov = from_cam.fov
	_seat_glide_cam.near = from_cam.near
	_seat_glide_cam.far = from_cam.far
	add_child(_seat_glide_cam)
	_seat_glide_cam.global_transform = from_cam.global_transform
	_seat_glide_cam.make_current()
	walk_player.visible = false
	var start_local := parked.global_transform.affine_inverse() * from_cam.global_transform
	var end_local := Transform3D(Basis.IDENTITY, ship.cockpit_base_pos)
	var end_fov := ship.cockpit_cam.fov
	var start_fov := from_cam.fov
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		if _seat_glide_cam == null or not is_instance_valid(parked):
			return
		var e := smoothstep(0.0, 1.0, t)
		_seat_glide_cam.global_transform = parked.global_transform * start_local.interpolate_with(end_local, e)
		_seat_glide_cam.fov = lerpf(start_fov, end_fov, e)
	, 0.0, 1.0, SEAT_GLIDE_S)
	tw.tween_callback(_finish_starter_sit)


func _finish_starter_sit() -> void:
	GameState.ship_location_mode = "DOCKED_STATION"
	ship.use_cockpit_cam = true
	_take_helm()
	ship.pilot_active = true
	ship.cockpit_cam.position = ship.cockpit_base_pos
	ship.update_cameras()
	if _seat_glide_cam != null:
		_seat_glide_cam.queue_free()
		_seat_glide_cam = null
	_zone_busy = false
	_take_helm_on_pad()


## Out of the pilot's seat on the pad: back on foot just aft of the chair, facing the nose. No fade.
func _stand_up_in_starter_ship() -> void:
	_zone_busy = true
	_perform_transition("promenade", 1)
	var parked := habitat.parked_ship if habitat != null else null
	if parked != null:
		var pb := parked.global_transform
		walk_player.global_position = pb * Vector3(0.0, 1.18, -5.6)
		walk_player.velocity = Vector3.ZERO
		walk_player.yaw = _walker_yaw_facing(-pb.basis.z)
		walk_player.pitch = 0.0
	_zone_busy = false


## The walk player's yaw that faces `dir` under cylinder gravity (see PlayerController._apply_orientation).
func _walker_yaw_facing(dir: Vector3) -> float:
	var up := walk_player._get_up_dir()
	var ref := Vector3.FORWARD
	var f := (dir - up * dir.dot(up)).normalized()
	var r := (ref - up * ref.dot(up)).normalized()
	return atan2(up.dot(r.cross(f)), r.dot(f))


## At the helm at once, in the chair. Used behind a fade.
func _take_helm() -> void:
	ship.use_cockpit_cam = true
	_activate_zone(Zone.FLIGHT)
	_set_walk_mode(false)
	if not ship.is_starter_ship and _bridge != null:
		_bridge.sit(false)


func _on_bridge() -> bool:
	var ship_zone := _zones[Zone.SHIP] as Node
	if ship_zone != null and ship_zone.has_method("is_player_on_bridge"):
		return bool(ship_zone.call("is_player_on_bridge"))
	var p := (ship_zone as Node3D).to_local(walk_player.global_position)
	return p.y > 14.6 and walk_player.ladder_count == 0


## From walking the bridge into the captain's chair, in one move of the camera.
func _sit_down() -> void:
	GameState.ship_location_mode = "DOCKED_STATION" if ship.docked else "IN_SPACE"
	_zone_busy = true
	_bridge.sit(true)
	walk_player.visible = false
	walk_player.set_physics_process(false)
	walk_collider.disabled = true
	walk_player.velocity = Vector3.ZERO
	walk_player.zero_g_active = false
	walk_player.ladder_count = 0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ship.use_cockpit_cam = true
	_activate_zone(Zone.FLIGHT)


## Out of the chair to stand beside it. The ship keeps flying if its autopilot is on.
func _stand_up() -> void:
	var hull_id := String(GameState.ship_loadout().get("hull", ShipHulls.STARTER))
	if not ShipHulls.is_walkable_hull(hull_id):
		if ship.docked:
			_open_station_menu()
		else:
			_show_toast("NO WALKABLE INTERIOR ON %s" % String(ShipHulls.get_hull(hull_id)["name"]).to_upper(), 2.5)
		return
	if ship.is_starter_ship:
		if _zone_busy:
			return
		if ship.docked and not walking_interior:
			if WALKABLE_INTERIORS:
				_exit_to_promenade()
			else:
				_open_station_menu()
		else:
			_set_walk_mode(not walking_interior)
		return
	if _zone_busy or _bridge == null or _bridge.is_gliding():
		return
	_zone_busy = true
	GameState.ship_location_mode = "DOCKED_STATION" if ship.docked else "IN_SPACE"
	ship.use_cockpit_cam = true
	var ship_zone := _zones.get(Zone.SHIP, null) as Node
	var bdeck: int = int(ship_zone.call("bridge_deck")) if (ship_zone != null and ship_zone.has_method("bridge_deck")) else 5
	_enter_zone(Zone.SHIP, bdeck)
	walk_player.global_position = (_zones[Zone.SHIP] as Node3D).to_global(_bridge.stand_pos())
	walk_player.yaw = 0.0
	walk_player.pitch = 0.0
	walk_player.rotation = Vector3.ZERO
	walk_player.head.rotation = Vector3.ZERO
	walk_player.set_physics_process(false)
	_bridge.rise()


func _on_glide_done(seated: bool) -> void:
	_zone_busy = false
	if seated:
		ship.pilot_active = true
		ship.update_cameras()
		if ship.docked:
			_take_helm_on_pad()
	else:
		walk_player.set_physics_process(true)


## Put the walk player into a zone: the zone takes over camera, gravity and spawn, the host keeps the walk player.
func _enter_zone(kind: int, arg: Variant) -> void:
	var zone := promenade if kind == Zone.PROMENADE else _ensure_ship_zone()
	walking_interior = false
	ship.pilot_active = false
	if _bridge != null:
		_bridge.release()
	_activate_zone(kind)
	walk_player.custom_up_node = null
	walk_player.zero_g_active = false
	walk_player.ladder_count = 0
	walk_player.velocity = Vector3.ZERO
	walk_player.visible = true
	walk_collider.disabled = false
	walk_player.set_physics_process(true)
	zone.call("enter_zone", bool(arg) if kind == Zone.PROMENADE else arg)


## Build the ship's rooms on first use. Their own environment, player and post layer are replaced by this scene's.
func _ensure_ship_zone() -> Node3D:
	if _zones.has(Zone.SHIP):
		return _zones[Zone.SHIP] as Node3D
	var ship_packed := load(SHIP_SCENE_PATH) as PackedScene
	var zone := ship_packed.instantiate() as Node3D
	zone.position = SHIP_ZONE_OFFSET
	var zone_env := zone.get_node_or_null("WorldEnvironment") as WorldEnvironment
	_zone_envs[Zone.SHIP] = zone_env.environment if zone_env != null else _space_env
	for node_name in ["WorldEnvironment", "Player", "PS2PostLayer"]:
		var old := zone.get_node_or_null(node_name)
		if old != null:
			zone.remove_child(old)
			old.free()
	zone.set("player", walk_player)
	zone.set("ps2_post", ps2_post)
	zone.connect("transition_requested", _on_zone_transition)
	add_child(zone)
	_windows = ShipWindows.new()
	_windows.name = "ShipWindows"
	add_child(_windows)
	var win_cfg: Dictionary = zone.call("windows_config") if zone.has_method("windows_config") else {}
	_windows.setup(zone, ship.ship_model, _live_env, ship.cockpit_cam.far, win_cfg)
	_bridge = BridgeStation.new()
	if zone.has_method("bridge_anchor"):
		_bridge.configure(zone.call("bridge_anchor") as Dictionary)
	zone.add_child(_bridge)
	_bridge.setup(walk_player.cam, ship, _windows, zone.call("starmap") as Node3D, _live_env)
	_bridge.glide_done.connect(_on_glide_done)
	ship.seat_cam = walk_player.cam
	ShipWindows.keep_out_of_room(sun)
	ShipWindows.keep_out_of_room(_habitat_sun)
	for node in walk_player.find_children("*", "VisualInstance3D", true, false):
		(node as VisualInstance3D).layers |= ShipWindows.ROOM_LAYER
	zone.call("set_active", false)
	_zones[Zone.SHIP] = zone
	_isolate_room_node(zone, zone)
	for light in get_tree().root.find_children("*", "Light3D", true, false):
		_isolate_room_node(light as Node, zone)
	_room_isolate_cb = _isolate_room_node.bind(zone)
	get_tree().node_added.connect(_room_isolate_cb)
	return zone


## Keeps the ship's rooms to themselves now that they sit near the sector: their bodies move to the room physics
## layers, and any light outside them (bar the walker's own) stops lighting the room layer.
func _isolate_room_node(node: Node, zone: Node3D) -> void:
	if not is_instance_valid(zone):
		return
	var inside := node == zone or zone.is_ancestor_of(node)
	if inside:
		for n in [node] + node.find_children("*", "CollisionObject3D", true, false):
			if n is CollisionObject3D:
				var co := n as CollisionObject3D
				if co.collision_layer & 1:
					co.collision_layer = (co.collision_layer & ~1) | (1 << ROOM_BODY_BIT)
				if co.collision_mask & 1:
					co.collision_mask = (co.collision_mask & ~1) | (1 << ROOM_BODY_BIT)
				if co.collision_mask & WALKER_LAYER:
					co.collision_mask = (co.collision_mask & ~WALKER_LAYER) | (1 << ROOM_WALKER_BIT)
	elif node is Light3D and not (walk_player != null and walk_player.is_ancestor_of(node)):
		ShipWindows.keep_out_of_room(node as Light3D)


## The walker touches the rooms only while aboard, and the sector only while not.
func _set_walker_in_rooms(aboard: bool) -> void:
	walk_player.collision_layer = (1 << ROOM_WALKER_BIT) if aboard else WALKER_LAYER
	walk_player.collision_mask = (1 << ROOM_BODY_BIT) if aboard else WALKER_MASK


## Disable the flying HeroShip's ClosedHullExteriorCollision while walking the promenade
## (where ParkedStarterShip stands on the pad with its own walkable ramp & interior).
func _set_ship_hull_collision(enabled: bool) -> void:
	if ship == null:
		return
	for cs in ship.find_children("*", "CollisionShape3D", true, false):
		if ship.stern_ramp != null and cs == ship.stern_ramp._door_shape:
			continue
		(cs as CollisionShape3D).disabled = not enabled
	if ship.stern_ramp != null:
		if not enabled and _zone_kind == Zone.PROMENADE:
			ship.stern_ramp._door_shape.disabled = true
		else:
			ship.stern_ramp._apply()


## Flying and walking the promenade share the sector. Walking the ship keeps it running too, because its windows
## look out on it, but the walk camera only draws the rooms.
func _activate_zone(kind: int) -> void:
	promenade.call("set_active", kind == Zone.PROMENADE)
	if habitat != null:
		if kind == Zone.PROMENADE:
			habitat.show_parked_ship()
			if ship != null:
				ship.visible = false
				_set_ship_hull_collision(false)
		else:
			habitat.hide_parked_ship()
			if ship != null:
				ship.visible = true
				_set_ship_hull_collision(true)
	if berth_port != null:
		berth_port.set_active(kind == Zone.PROMENADE)
	if transit_line != null:
		transit_line.set_active(kind == Zone.PROMENADE)
	if kind != Zone.AWAY and _away_zone != null and is_instance_valid(_away_zone):
		_away_zone.set_active(false)
	if kind != Zone.HANGAR and _hangar_zone != null and is_instance_valid(_hangar_zone):
		_hangar_zone.set_active(false)
	if kind != Zone.SITE and _site_zone != null and is_instance_valid(_site_zone):
		_site_zone.set_active(false)
	_zone_kind = kind
	var in_isolated_room := kind == Zone.SHIP or kind == Zone.AWAY or kind == Zone.HANGAR or kind == Zone.SITE
	_set_walker_in_rooms(in_isolated_room)
	hud_layer.visible = kind == Zone.FLIGHT
	var hide_sector := kind == Zone.AWAY or kind == Zone.HANGAR or kind == Zone.SITE
	if sun != null:
		sun.visible = not hide_sector
	if _habitat_sun != null:
		_habitat_sun.visible = not hide_sector
	if ship != null:
		var show_ship := not hide_sector and kind != Zone.PROMENADE
		ship.visible = show_ship
		_set_ship_hull_collision(show_ship)
	if _beowulf_wreck != null and is_instance_valid(_beowulf_wreck):
		_beowulf_wreck.visible = (kind == Zone.FLIGHT)
	_refresh_view()
	_update_region(0.0, true)


## In the cockpit view or on foot in the ship, the camera is in the rooms and the outside comes in through the
## windows and the holo screen. Otherwise it is out in the sector.
func _refresh_view() -> void:
	if _zone_kind == Zone.AWAY:
		ship.seat_cam = null
		ship.chair_frame = false
		if _away_zone != null and _away_zone.away_env != null:
			world_env.environment = _away_zone.away_env
		_radar.visible = false
		return
	if _zone_kind == Zone.HANGAR:
		ship.seat_cam = null
		ship.chair_frame = false
		if _hangar_zone != null and _hangar_zone.hangar_env != null:
			world_env.environment = _hangar_zone.hangar_env
		_radar.visible = false
		return
	if _zone_kind == Zone.SITE:
		ship.seat_cam = null
		ship.chair_frame = false
		if _site_zone != null and _site_zone.site_env != null:
			world_env.environment = _site_zone.site_env
		_radar.visible = false
		return
	if ship.is_starter_ship:
		ship.seat_cam = null
		ship.chair_frame = false
		world_env.environment = _live_env
		_live_env.tonemap_mode = _space_env.tonemap_mode
		_radar.visible = _zone_kind == Zone.FLIGHT and not walking_interior
		ship.update_cameras()
		return
	var seated := _zone_kind == Zone.FLIGHT and ship.use_cockpit_cam
	var in_room := seated or _zone_kind == Zone.SHIP
	var zone := _ensure_ship_zone() if in_room else _zones.get(Zone.SHIP) as Node3D
	if zone != null:
		zone.call("set_active", in_room)
		zone.call("set_seated", seated)
		_bridge.set_shown(seated)
		_windows.set_active(in_room, walk_player.cam)
	if seated:
		walk_player.cam.near = 0.14
		walk_player.cam.far = 4000.0
		if not _bridge.is_seated() and not _bridge.is_gliding():
			_bridge.sit(false)
	ship.chair_frame = seated
	walk_player.set_process_unhandled_input(not seated)  # mouse look and capture belong to walking
	world_env.environment = _zone_envs[Zone.SHIP] as Environment if in_room else _live_env
	# Seen through a window, the outside is tonemapped with the room
	_live_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if in_room else _space_env.tonemap_mode
	_radar.visible = not seated
	ship.update_cameras()


## Station presence -----------------------------------------------------------------------------------

## Work out where the ship is, then blend everything that depends on it: which frame holds still, the light, the
## fog, what is shown, and whether the walking collision is in the world.
func _update_region(delta: float, snap: bool = false) -> void:
	var sp := station_ext.to_station(ship.global_position)
	var vol := station_ext.flight_volume
	var region := vol.region_at(sp)
	ship.region = region
	var habitat_region := region == StationFlightVolume.Region.HABITAT or region == StationFlightVolume.Region.FUNNEL

	var want_lock := 1.0 if habitat_region else 0.0
	var want_light := 1.0 if habitat_region else 0.0
	if region == StationFlightVolume.Region.TUNNEL:
		want_lock = 1.0 - smoothstep(StationPort.BULKHEAD_Z, StationPort.SEAM_Z, sp.z)
		want_light = 1.0 - smoothstep(StationPort.BULKHEAD_Z + 300.0, StationPort.SLOT_BACK_Z - 400.0, sp.z)
		# In the docking hall the hall holds still round the ship, so the pads do not slide away under it
		if StationBerths.in_hall(sp.z):
			want_lock = 1.0

	if berth_port != null and berth_port.light_override >= 0.0 and _zone_kind == Zone.PROMENADE:
		want_light = berth_port.light_override
	if transit_line != null and transit_line.light_override >= 0.0 and _zone_kind == Zone.PROMENADE:
		want_light = transit_line.light_override
	if snap:
		spin_lock = want_lock
		inside_t = want_light
	else:
		spin_lock = move_toward(spin_lock, want_lock, delta * 0.8)
		inside_t = move_toward(inside_t, want_light, delta * 0.8)

	if region != _last_region:
		_on_region_changed(_last_region, region)
		_last_region = region

	# Seen from outside, the habitat only shows through the tunnel
	var r := Vector2(sp.x, sp.y).length()
	var near_slot := sp.z > StationPort.SEAM_Z and sp.z < 24000.0 and r < 250.0 + maxf(0.0, sp.z - StationPort.SLOT_FACE_Z) * 0.12
	var show_habitat := region != StationFlightVolume.Region.SPACE or near_slot
	promenade.visible = show_habitat
	promenade.process_mode = Node.PROCESS_MODE_INHERIT if show_habitat else Node.PROCESS_MODE_DISABLED
	station_ext.set_exterior_visible(not habitat_region)
	station_ext.counterweight_ring.visible = not habitat_region

	# Nobody can walk here unless the ship is on its pad, and the ship's own hull matters only then too
	var walkable := ship.docked and not _pad_settling()
	if walkable != _was_docked or snap:
		_was_docked = walkable
		habitat.set_walk_collision(walkable)
		if habitat.gangway != null:
			habitat.gangway.set_extended(walkable)

	_apply_light()


func _pad_settling() -> bool:
	return pad.global_position.length() > 0.02


func _on_region_changed(from: StationFlightVolume.Region, to: StationFlightVolume.Region) -> void:
	if to == StationFlightVolume.Region.SPACE:
		if from != StationFlightVolume.Region.SPACE:
			ship.departing = false
			GameState.ship_location_mode = "IN_SPACE"
			if ship.autopilot != HeroShip.AutopilotMode.APPROACH_DOCK and ship.gear == HeroShip.FlightGear.DOCKING:
				ship.set_gear(HeroShip.FlightGear.IMPULSE)
			_show_toast("CLEAR OF THE SLOT — WELCOME TO OPEN SPACE", 4.0)
	else:
		if ship.gear == HeroShip.FlightGear.SUPERCRUISE:
			ship.set_gear(HeroShip.FlightGear.IMPULSE)
		if from == StationFlightVolume.Region.SPACE and to == StationFlightVolume.Region.SLOT:
			_show_toast("ENTERING %s — BERTH A-1 IS YOURS, GEAR [1] FOR DOCKING ASSIST" % GameState.station_name.to_upper(), 5.0)


func _apply_light() -> void:
	var t := inside_t
	var up := Basis(Vector3.BACK, _sky_angle()) * _sun_up
	if absf(up.dot(_sun_dir)) > 0.95:
		up = _sol_to_world.y
	sun.global_transform.basis = Basis.looking_at(-_sun_dir, up)
	var shade := 0.0
	for e: Dictionary in _solar.bodies:
		if not e["star"]:
			shade = maxf(shade, SolarNav.eclipse(_sun_dir, e["rel"], e["r"]))
	sun.light_energy = _space_sun_energy * (1.0 - t) * lerpf(1.0, 0.06, shade)
	sun.visible = t < 0.999
	_habitat_sun.light_energy = _habitat_sun_energy * t
	_habitat_sun.visible = t > 0.001
	if t < 0.999:
		station_ext.set_sun_direction(sun.global_transform.basis.z)

	_live_env.sky_rotation = Vector3(0.0, 0.0, _sky_angle())
	# Setting it redraws the sky, so only when it has moved
	var sky_sun := Basis(Vector3.BACK, -_sky_angle()) * _sun_dir
	if sky_sun.distance_to(_sky_sun_dir) > 0.001:
		_sky_sun_dir = sky_sun
		(_live_env.sky.sky_material as ShaderMaterial).set_shader_parameter("sun_dir", sky_sun)
	_live_env.ambient_light_color = _space_env.ambient_light_color.lerp(_habitat_env.ambient_light_color, t)
	_live_env.ambient_light_energy = lerpf(_space_env.ambient_light_energy, _habitat_env.ambient_light_energy, t)
	_live_env.fog_enabled = t > 0.01
	_live_env.fog_mode = _habitat_env.fog_mode
	_live_env.fog_light_color = _habitat_env.fog_light_color
	_live_env.fog_light_energy = _habitat_env.fog_light_energy
	_live_env.fog_sun_scatter = _habitat_env.fog_sun_scatter
	_live_env.fog_density = _habitat_env.fog_density * t
	_live_env.fog_depth_begin = _habitat_env.fog_depth_begin
	_live_env.fog_depth_end = _habitat_env.fog_depth_end
	_live_env.fog_depth_curve = _habitat_env.fog_depth_curve
	_live_env.fog_sky_affect = _habitat_env.fog_sky_affect * t
	if _dust_mmi != null:
		_dust_mmi.visible = _zone_kind == Zone.FLIGHT and t < 0.4


## Waypoint in world space, at its true distance. The dock waypoint follows the trip: out to the slot, in to the slot,
## then the pad.
func _waypoint_world(idx: int) -> Vector3:
	var wp: Dictionary = waypoints[idx]
	if wp.has("body"):
		return _solar.body(wp["body"])["rel"]
	if wp.has("gate"):
		return _gates.gates[int(wp["gate"])]["rel"]
	if wp.has("zone") and asteroid_field != null:
		return asteroid_field.zones[int(wp["zone"])]["rel"]
	if wp.has("quest_sol"):
		return _sol_to_world * (wp["quest_sol"] as Vec3D).minus(_ship_sol)
	if bool(wp.get("is_dock", false)):
		return _dock_nav_point()
	return sector_root.global_transform * (wp["pos"] as Vector3) / _sector_s


## The station from the ship, at its true distance.
func _station_rel() -> Vector3:
	return sector_root.position / _sector_s


func _dock_nav_point() -> Vector3:
	if ship.docked:
		return pad.global_position
	var sp := station_ext.to_station(ship.global_position)
	if ship.region == StationFlightVolume.Region.SPACE:
		return station_ext.axis_point(StationPort.SLOT_FACE_Z) / _sector_s
	if ship.departing:
		return station_ext.axis_point(StationPort.BULKHEAD_Z if sp.z < StationPort.BULKHEAD_Z else StationPort.SLOT_FACE_Z + 60.0)
	if ship.at_berth():
		return pad.global_position
	return pad.global_position if sp.z < StationPort.BULKHEAD_Z else station_ext.axis_point(StationPort.BULKHEAD_Z - 60.0)


func _dock_nav_name() -> Array[String]:
	if ship.docked:
		return ["BERTH RING // BERTH A-1", "A-1"]
	if ship.region == StationFlightVolume.Region.SPACE:
		return ["%s MAIL SLOT" % GameState.station_name.to_upper(), "SLOT"]
	if ship.departing:
		return ["DEPARTURES // MAIL SLOT", "EXIT"]
	return ["BERTH RING // BERTH A-1", "A-1"]


## Where the ship is, for the save file. Empty when it is docked.
func _flight_snapshot() -> Dictionary:
	if ship.docked:
		return {}
	var at := Vector3(_ship_sol.x, _ship_sol.y, _ship_sol.z) if _far else logical_ship_pos
	return {
		"system": GameState.current_system,
		"far": _far,
		"pos": SaveGame.pack_vec(at),
		"basis": SaveGame.pack_basis(ship.global_transform.basis),
		"speed": ship.linear_velocity.length(),
		"wp": active_wp_idx,
	}


## Elite rules: only a docked ship is saved. A jump, a quit or a crash in flight writes nothing, so the next game
## opens at the last dock.
func _autosave() -> void:
	if DisplayServer.get_name() == "headless" and SaveGame.base_dir == "user://":
		return  # test runs must not leave a save for the next real game (unless pointed at a scratch folder)
	if ship == null or not ship.docked:
		return
	SaveGame.save_game(GameState)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and ship != null:
		_autosave()


## Put the ship back where a save left it: in its system, where it was, heading the way it was.
func _restore_flight() -> void:
	var f := GameState.pending_flight
	GameState.pending_flight = {}
	var dest := String(f.get("system", StarSystems.HOME))
	if dest != StarSystems.HOME:
		_jump_to(dest, true)
	GameState.current_system = dest
	var pos := SaveGame.unpack_vec(f.get("pos"))
	if bool(f.get("far", false)):
		_put_ship_at(Vec3D.new(pos.x, pos.y, pos.z))
	else:
		_set_ship_logical_pos(pos)
	var basis := SaveGame.unpack_basis(f.get("basis"))
	if basis.determinant() > 0.1:
		ship.global_transform.basis = basis
	active_wp_idx = clampi(int(f.get("wp", 0)), 0, maxi(0, waypoints.size() - 1))
	ship.gear = HeroShip.FlightGear.IMPULSE
	ship.linear_velocity = -ship.global_transform.basis.z * float(f.get("speed", 0.0))
	ship.use_cockpit_cam = true
	_show_toast("GAME LOADED — WELCOME BACK, PILOT", 3.5)


## The base Sol system. It is a child of this scene, not of SectorRoot: it draws itself around the ship.
func _build_solar_system() -> void:
	if GameState.current_system == "":
		GameState.current_system = StarSystems.HOME
	_stars = StarmapData.load_stars()
	_solar = SolarSystem.new()
	_solar.name = "SolarSystem"
	add_child(_solar)
	_solar.build()
	_solar.set_time_days(OrbitFrame.FROZEN_DAY)
	_gates = JumpGates.new()
	_gates.name = "JumpGates"
	add_child(_gates)
	_gates.build(StarSystems.HOME, _stars)


## The ship is in Sol.
func _in_home() -> bool:
	return String(_solar.system.get("name", StarSystems.HOME)) == StarSystems.HOME


## The body the current system's station orbits (Earth in Sol, primary planet elsewhere, or the star if planetless).
func _station_host_body() -> Dictionary:
	if _in_home():
		return _solar.body("Earth")
	if _station_host_name != "":
		var b := _solar.body(_station_host_name)
		if not b.is_empty():
			return b
	return _solar.bodies[0] if not _solar.bodies.is_empty() else {}


## Host body center in system coordinates (64-bit Vec3D).
func _station_host_sol_pos() -> Vec3D:
	if _in_home():
		return OrbitFrame.earth_sol_pos()
	var b := _station_host_body()
	if b.has("pos"):
		return b["pos"] as Vec3D
	return Vec3D.new()


## Offset from the station to its host body's center, in sector frame.
func _station_host_sector_pos() -> Vector3:
	if _in_home():
		return OrbitFrame.earth_sector_pos()
	var b := _station_host_body()
	var r := float(b.get("r", 1.0e5))
	var alt: float = float(b.get("r", 1.0e5)) * 2.4 if bool(b.get("star", false)) else OrbitFrame.ALTITUDE_M
	return Vector3(0.0, -(r + alt), 0.0)


## Watch for the ship passing through a gate's vortex, and jump when it does.
func _check_gate_crossings() -> void:
	if _jumping:
		return
	var now: Array[Vector3] = []
	for i in _gates.gates.size():
		now.append(_gates.to_gate_local(i, _sol_to_world))
	if _gate_local_prev.size() == now.size():
		for i in now.size():
			if float(_gates.gates[i]["dist"]) < JumpGates.GATE_R_M * 2.0 and JumpGates.crossed_vortex(_gate_local_prev[i], now[i]):
				_gate_local_prev.clear()
				_start_jump(String(_gates.gates[i]["star"]))
				return
	_gate_local_prev = now


## Through the vortex (or FSD hyperspace jump): the screen floods with the far star's colour, the system is
## swapped while it is covered, and it clears on the far side.
func _start_jump(dest: String, via_drive: bool = false) -> void:
	var here := String(_solar.system["name"])
	var dist_ly := StarSystems.distance_ly(_stars, here, dest)
	var drive_pct := GameState.drive_jump_fuel_pct(dist_ly)
	var need: int
	if via_drive:
		var prob := GameState.drive_jump_problem(dest, _stars)
		if prob != "":
			_show_toast("JUMP ABORTED — %s" % prob, 4.0, "warn")
			return
		need = drive_pct
	else:
		var gate_pct := Economy.jump_fuel_pct(dist_ly)
		need = mini(gate_pct, drive_pct) if drive_pct > 0 else gate_pct
		if GameState.fuel_pct < need:
			_show_toast("NOT ENOUGH FUEL FOR %s — NEEDS %d%%, HAVE %d%%" % [StarSystems.system_label(dest).to_upper(), need, GameState.fuel_pct], 4.0, "warn")
			return
	GameState.fuel_pct -= need
	_jumping = true
	var star := StarSystems.find_star(_stars, dest)
	var tint := StarSystems.star_color(String(star.get("spect", "G")))
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	Sfx.play("sc_engage", -3.0, 0.8)
	var layer := CanvasLayer.new()
	layer.name = "JumpLayer"
	layer.layer = 120
	var rect := ColorRect.new()
	rect.color = Color(tint.r * 0.55, tint.g * 0.55, tint.b * 0.55, 0.0)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(rect)
	var lbl := SpaceUI.make_hud_label(28, SpaceUI.COL_AMBER_HI, true)
	var tag := "HYPERSPACE JUMP" if via_drive else "JUMP"
	lbl.text = "%s // %s\n%.2f LY" % [tag, StarSystems.system_label(dest).to_upper(), dist_ly]
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.modulate.a = 0.0
	layer.add_child(lbl)
	add_child(layer)
	var tw := layer.create_tween()
	tw.tween_property(rect, "color:a", 1.0, JUMP_FADE_IN_S)
	tw.parallel().tween_property(lbl, "modulate:a", 1.0, JUMP_FADE_IN_S)
	tw.tween_callback(_jump_to.bind(dest, false, via_drive))
	tw.tween_interval(JUMP_HOLD_S)
	tw.tween_callback(func() -> void: Sfx.play("sc_drop", -3.0))
	tw.tween_property(rect, "color:a", 0.0, JUMP_FADE_OUT_S)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, JUMP_FADE_OUT_S)
	tw.tween_callback(func() -> void:
		layer.queue_free()
		_jumping = false
	)


## Swap to another system and put the ship just out of its gate back to where it came from, heading in.
func _jump_to(dest: String, restoring: bool = false, via_drive: bool = false) -> void:
	var from := String(_solar.system["name"])
	var def := StarSystems.describe(dest, _stars)
	if def.is_empty():
		return
	GameState.current_system = dest
	combat.clear()
	if dest != StarSystems.HOME:
		if _beowulf_wreck != null and is_instance_valid(_beowulf_wreck):
			_beowulf_wreck.queue_free()
			_beowulf_wreck = null
		_beowulf_saucer = null
		_beowulf_beacon_sol = null
		if GameState.quest_stage(BeowulfMaydayQuestRef.QUEST_ID) == BeowulfMaydayQuestRef.STAGE_SAUCER_CONTACT:
			GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_BEACON_ACTIVE)
	if dest != BeowulfMaydayQuestRef.PHASE2_SYSTEM:
		_phase2_outpost_sol = null
	_customs_scanned_this_approach = false
	_customs_scan_t = 0.0
	_customs_scan_dur = 0.0
	if not restoring:
		var day_res := GameState.advance_market_day(1)
		var billed := int(day_res.get("upkeep_billed", 0))
		if billed > 0:
			_show_toast("CREW & HULL UPKEEP DUE: %s CR (PAY IN STATION SERVICES)" % SpaceUI.format_int(GameState.upkeep_overdue), 4.5, "warn")
		else:
			var pax_ready := GameState.ready_passengers_here()
			if not pax_ready.is_empty():
				_show_toast("%d PASSENGER(S) ARRIVED — DOCK TO DISEMBARK & COLLECT FARE" % pax_ready.size(), 4.5, "chime")
	_solar.rebuild(def)
	_solar.set_time_days(OrbitFrame.FROZEN_DAY)
	_gates.rebuild(dest, _stars)
	_gate_local_prev.clear()
	if asteroid_field != null:
		asteroid_field.rebuild(def, _solar.bodies)
	waypoints.resize(_station_wp_count)
	_buoy_nodes.resize(_station_wp_count)
	_add_body_waypoints()
	active_wp_idx = _station_wp_count  # the system's star
	var home := dest == StarSystems.HOME
	var meta: Dictionary = def.get("meta", {})
	_has_station = home or bool(meta.get("inhabited", false))
	_station_host_name = "Earth" if home else String(def.get("station_host", ""))
	if _has_station:
		GameState.station_name = String(meta.get("station_name", "Pacifica Station" if home else "%s Station" % String(def["label"])))
		var arch := "ONEILL" if home else String(meta.get("station_type", "ONEILL"))
		station_ext.set_archetype(arch)
		current_station_theme = StationTheme.for_system(dest, GameState.station_name, arch)
		var want_style: int = int(current_station_theme["style"])
		if habitat != null and habitat.interior_style != want_style:
			habitat.rebuild_interior(want_style, GameState.station_name)
			station_ext.flight_volume.heightmap = habitat.heightmap
			station_ext.flight_volume.set_city_boxes(habitat.city_boxes)
			pad = habitat.pad_marker if habitat.pad_marker != null else (station_ext.berth_markers.get("A-1", null) as Marker3D)
			ship.dock_target = pad
		StationInteriorStyler.apply(station_ext.spinning_drum, habitat, current_station_theme)
	else:
		current_station_theme = {}
		GameState.station_name = ""
		sector_root.visible = false
		sector_root.transform = Transform3D(Basis(Vector3.BACK, _sector_angle), AWAY_STATION)
		_sector_s = 1.0
	var spect := String(def["star"].get("spect", "G"))
	sun.light_color = Color.WHITE if home else Color.WHITE.lerp(StarSystems.star_color(spect), 0.45)
	var back := -1 if via_drive else _gates.gate_to(from)
	var at: Vec3D
	var facing: Vector3
	if back >= 0:
		var arr := _gates.arrival(back)
		at = arr["pos"]
		facing = arr["dir"]
	else:
		at = Vec3D.new().plus(SunRules.jump_in_position(_solar.sun_radius))
		facing = Vector3(-1.0, 0.0, 0.0)
	_put_ship_at(at)
	var dir_w := _sol_to_world * facing
	var up := _sol_to_world * Vector3.UP
	if absf(dir_w.dot(up)) > 0.95:
		up = _sol_to_world * Vector3.BACK
	ship.global_transform.basis = Basis.looking_at(dir_w, up)
	ship.linear_velocity = dir_w * ARRIVE_SPEED
	ship.angular_vel_local = Vector3.ZERO
	_locate_ship()
	GameState.advance_route()
	var next_hop := GameState.next_route_hop()
	GameState.jump_destination = next_hop
	if next_hop != "":
		_target_gate_to(next_hop)
	var is_fr := Frontier.is_frontier(dest)
	var where := "HOME TO SOL" if home else ("FRONTIER // %s" % String(def["label"]).to_upper() if is_fr else "ARRIVED IN %s" % String(def["label"]).to_upper())
	var extra := ""
	if next_hop != "":
		extra = " · ROUTE NEXT: %s ([J] JUMP)" % StarSystems.system_label(next_hop).to_upper()
	elif is_fr:
		extra = " — UNCHARTED ([H] SCAN · [M] MAP)"
	elif _has_station and not home:
		extra = " · BASE: %s ([T] DOCK · [M] MAP)" % GameState.station_name.to_upper()
	else:
		extra = " — [B] TARGETS · [M] GALAXY MAP"
	_show_toast("%s%s" % [where, extra], 5.5, "chime")
	if not restoring:
		# Pirates by government: anarchies are rarely quiet, democracies usually are
		var hostiles := SystemLore.arrival_hostiles(dest, randf(), randf())
		if hostiles > 0:
			combat.spawn_arrival_patrol(hostiles)
		_autosave()


## Far targets (planets, the Sun, gates, resource zones) are cycled with B and only shown on the radar while picked.
static func _is_far_wp(wp: Dictionary) -> bool:
	return wp.has("body") or wp.has("gate") or wp.has("zone") or wp.has("quest_sol")


## How far the world has turned against the stars.
func _sky_angle() -> float:
	return _sector_angle - OrbitFrame.OMEGA * _orbit_t


## Let the station's orbit run. Near the station the world turns with it, so nothing seems to move but the sky.
## Away from it the world stops turning, and the sector is carried round Earth instead.
func _step_orbit(delta: float) -> void:
	if not ORBIT_ENABLED:
		return
	_orbit_t += delta
	if ship.docked:
		return
	var turn := (1.0 - OrbitFrame.frame_lock(_station_rel().length())) * OrbitFrame.OMEGA * delta
	if turn <= 0.0:
		return
	if not _far:
		var host := sector_root.position + Basis(Vector3.BACK, _sector_angle) * _station_host_sector_pos()
		sector_root.position = host + Basis(Vector3.BACK, turn) * (sector_root.position - host)
	_sector_angle = wrapf(_sector_angle + turn, -PI, PI)


## Work out where the ship is in the system and where everything is from it. Near the station that comes from the
## sector. Far off, the sector is put where the station is.
func _locate_ship() -> void:
	_sol_to_world = Basis(Vector3.BACK, _sky_angle()) * OrbitFrame.sol_to_inertial()
	var turn := Basis(Vector3.BACK, _sector_angle)
	if not _far:
		var host := sector_root.position + turn * _station_host_sector_pos()
		_ship_sol = _station_host_sol_pos().plus(_sol_to_world.transposed() * -host)
	_solar.locate(_ship_sol, _sol_to_world)
	_sun_dir = (_solar.bodies[0]["rel"] as Vector3).normalized()
	_gates.locate(_ship_sol, _sol_to_world)
	if asteroid_field != null:
		asteroid_field.locate(_ship_sol, _sol_to_world)
	ship.body_gap_m = _gates.nearest_gap()
	for e: Dictionary in _solar.bodies:
		ship.body_gap_m = minf(ship.body_gap_m, float(e["dist"]) - float(e["r"]))
	if not _far:
		return
	if not _has_station:
		sector_root.visible = false
		return
	var host_body := _station_host_body()
	if host_body.is_empty():
		sector_root.visible = false
		return
	var station_rel := (host_body["rel"] as Vector3) - turn * _station_host_sector_pos()
	var dist := station_rel.length()
	sector_root.visible = dist < STATION_DRAW_M
	_sector_s = _earth_group_scale(dist) if sector_root.visible else 1.0
	sector_root.transform = Transform3D(turn.scaled(Vector3.ONE * _sector_s), station_rel * _sector_s)


## The station is drawn at the same scale as its host body, so the two stay right with each other.
func _earth_group_scale(station_dist: float) -> float:
	var e := _station_host_body()
	if e.is_empty():
		return SolarSystem.render_scale(station_dist + STATION_REACH_M)
	return SolarSystem.render_scale(maxf(SolarSystem.visible_extent(e["dist"], e["r"], bool(e.get("rings", false))), station_dist + STATION_REACH_M))


## Move the ship, and hand its place over between the sector and the Sol frame.
func _move_ship(step: Vector3) -> void:
	if _far:
		_ship_sol.add(_sol_to_world.transposed() * step)
	else:
		sector_root.position -= step


func _update_far() -> void:
	if not _has_station:
		return
	var dist := _station_rel().length()
	if not _far and dist > OrbitFrame.FAR_M:
		_far = true
	elif _far and dist < OrbitFrame.NEAR_M:
		_far = false
		sector_root.visible = true
		sector_root.transform = Transform3D(Basis(Vector3.BACK, _sector_angle), _station_rel())
		_sector_s = 1.0


## Nothing lands on planets: the ship is held off the surface, and its speed into it is taken away.
func _hold_off_planets() -> void:
	for e: Dictionary in _solar.bodies:
		var limit := float(e["r"]) + SolarNav.MIN_ALTITUDE_M
		if float(e["dist"]) >= limit:
			continue
		var out := -(e["rel"] as Vector3).normalized()
		_move_ship(out * (limit - float(e["dist"])))
		var into := ship.linear_velocity.dot(out)
		if into < 0.0:
			ship.linear_velocity -= out * into
			if into < -60.0:
				_show_toast("%s: MINIMUM ALTITUDE" % String(e["name"]).to_upper(), 2.5, "warn")
		_locate_ship()
		return


## Gate frames are solid: a ship that runs into one is pushed back out the way it came, and stopped.
func _hold_off_gates() -> void:
	for i in _gates.gates.size():
		if float(_gates.gates[i]["dist"]) > JumpGates.GATE_R_M + 50.0:
			continue
		var push := JumpGates.frame_push(_gates.to_gate_local(i, _sol_to_world))
		if push == Vector3.ZERO:
			continue
		var gate_to_world := _sol_to_world * (_gates.gates[i]["basis"] as Basis)
		var out := gate_to_world * push
		_move_ship(out)
		var n := out.normalized()
		var into := ship.linear_velocity.dot(n)
		if into < 0.0:
			ship.linear_velocity -= n * into
			if into < -25.0:
				Sfx.play("impact", -2.0, randf_range(0.9, 1.05))
				_show_toast("%s GATE: FRAME CONTACT" % String(_gates.gates[i]["label"]), 2.5, "warn")
		_locate_ship()
		return


## What the cruise autopilot flies round.
func _cruise_obstacles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in _solar.bodies:
		out.append({"pos": e["rel"], "r": float(e["r"]) * (SolarBodies.WARN_R if e["star"] else 1.08)})
	if not _has_station:
		return out
	var axis := Basis(Vector3.BACK, _sector_angle) * Vector3.BACK
	for z: float in [-14000.0, -7000.0, 0.0, 7000.0, 14000.0]:
		out.append({"pos": _station_rel() + axis * z, "r": STATION_AVOID_R_M})
	return out


func _update_cruise_target() -> void:
	if waypoints.is_empty():
		return
	var wp: Dictionary = waypoints[active_wp_idx]
	ship.cruise_target_pos = _waypoint_world(active_wp_idx)
	ship.cruise_stop_m = 0.0
	ship.cruise_obstacles = _cruise_obstacles()
	if wp.has("body"):
		var b := _solar.body(wp["body"])
		ship.cruise_stop_m = SolarNav.stop_distance(b["r"], b["star"], bool(b.get("rings", false)))
		return
	if wp.has("gate"):
		ship.cruise_stop_m = JumpGates.STOP_M
		return
	if wp.has("zone") and asteroid_field != null:
		ship.cruise_stop_m = float(asteroid_field.zones[int(wp["zone"])].get("stop_m", 1600.0))
		return
	if wp.has("quest_sol"):
		ship.cruise_stop_m = BeowulfMaydayQuestRef.BEACON_STOP_M
		return
	# Coming back from far off, stop short of the station and let the pilot or the auto-dock take over
	if _station_rel().length() > HeroShip.AUTO_DOCK_RANGE_M:
		_dock_stop = true
	elif ship.autopilot != HeroShip.AutopilotMode.ORBITAL_CRUISE:
		_dock_stop = false
	if _dock_stop:
		ship.cruise_stop_m = DOCK_STOP_M


## Draw the system around the ship, the Sun's heat, and star fuel scooping.
func _update_solar(delta: float) -> void:
	if _solar == null:
		return
	_solar.spin(delta)
	_gates.spin(delta)
	_gates.draw_view(_sol_to_world)
	_solar.draw_view(_sol_to_world, _station_rel().length() + STATION_REACH_M if _far and sector_root.visible else 0.0)

	# Heat & scooping apply only to a ship out in space. Docked, it is in the station, far from the Sun.
	var in_space := _zone_kind == Zone.FLIGHT and not ship.docked
	var dist: float = _solar.bodies[0]["dist"]
	var state := SunRules.heat_state(dist, _solar.sun_radius) if in_space else SunRules.Heat.SAFE
	if state != _sun_state:
		_sun_state = state
		if state == SunRules.Heat.WARNING:
			_show_toast("SUN HEAT: hull temperature rising. Turn away.", SOL_HULL_BURN_TOAST_S, "warn")
		elif state == SunRules.Heat.BURNING:
			_show_toast("SUN BURN: hull is taking damage. Get out!", SOL_HULL_BURN_TOAST_S, "warn")
	var st := GameState.ship_stats()
	var heat_eff := float(st.get("heat_eff", 1.0))
	var burn := SunRules.effective_burn_dps(dist, _solar.sun_radius, heat_eff) if in_space else 0.0
	if burn > 0.0:
		_sun_burn_acc += burn * delta
		var whole := int(_sun_burn_acc)
		if whole > 0:
			GameState.hull_hp = maxi(0, GameState.hull_hp - whole)
			_sun_burn_acc -= float(whole)

	_scoop_toast_cd = maxf(0.0, _scoop_toast_cd - delta)
	var scoop_tps := float(st.get("scoop_tps", 0.0))
	var spect := String((_solar.system.get("star", {}) as Dictionary).get("spect", "G"))
	var rate := SunRules.scoop_rate_tps(dist, _solar.sun_radius, scoop_tps, spect) if (in_space and GameState.fuel_pct < 100) else 0.0
	_scoop_active = rate > 0.0001
	_scoop_rate_now = rate
	if _scoop_active:
		var cap_t := maxf(0.1, float(st.get("fuel_cap_t", 2.0)))
		_scoop_accum_t += rate * delta
		var one_pct_t := cap_t * 0.01
		if _scoop_accum_t >= one_pct_t:
			var pct_gain := int(_scoop_accum_t / one_pct_t)
			_scoop_accum_t -= float(pct_gain) * one_pct_t
			GameState.fuel_pct = mini(100, GameState.fuel_pct + pct_gain)
			Sfx.play("scoop_tick", -14.0, 1.0 + float(GameState.fuel_pct) * 0.003)
			if GameState.fuel_pct >= 100:
				_show_toast("FUEL SCOOPING COMPLETE — TANK 100%", 3.0, "chime")
				_scoop_accum_t = 0.0
			elif _scoop_toast_cd <= 0.0:
				_scoop_toast_cd = 2.0
				_show_toast("FUEL SCOOPING: +%.2f T/S · FUEL %d%%" % [rate, GameState.fuel_pct], 2.0, "chime")
	else:
		_scoop_accum_t = 0.0


## Engage the Jump Drive to jump to the plotted/locked star system. Only from open space.
func _jump_into_system() -> void:
	if _zone_kind != Zone.FLIGHT or _jumping:
		return
	if ship.docked or ship.region != StationFlightVolume.Region.SPACE:
		_show_toast("Leave the station before engaging the Jump Drive.", 2.5, "warn")
		return
	var dest := GameState.jump_destination if GameState.jump_destination != "" else GameState.next_route_hop()
	if dest == "" or dest == GameState.current_system:
		_show_toast("NO JUMP TARGET — OPEN GALAXY MAP [M] TO PLOT A ROUTE", 3.5)
		return
	_start_jump(dest, true)


## Discovery Scanner ("Honk"): catalogues bodies in range and banks Universal Cartographics survey data.
func _run_discovery_scan() -> void:
	if _zone_kind != Zone.FLIGHT or ship.docked:
		return
	var res := GameState.record_system_scan(_solar.system)
	if not bool(res.get("ok", false)):
		_show_toast(String(res.get("error", "SCAN FAILED")), 3.0, "warn")
		return
	Sfx.play("honk", -5.0, 1.0)
	if bool(res.get("already", false)):
		_show_toast("SYSTEM ALREADY SURVEYED (%d BODIES)" % int(res["bodies"]), 3.0)
	else:
		var tag := "FRONTIER DISCOVERY" if bool(res.get("frontier", false)) else "SYSTEM SURVEYED"
		_show_toast("%s: %d BODIES CATALOGUED (+%d CR DATA)" % [tag, int(res["bodies"]), int(res["value"])], 4.5, "chime")


## Surface Survey Probe: maps the locked planet/moon/comet when in close orbital range.
func _launch_survey_probe() -> void:
	if _zone_kind != Zone.FLIGHT or ship.docked:
		return
	if waypoints.is_empty() or active_wp_idx < 0 or active_wp_idx >= waypoints.size():
		return
	var wp: Dictionary = waypoints[active_wp_idx]
	if not wp.has("body"):
		_show_toast("LOCK A PLANET OR MOON [B] TO LAUNCH SURVEY PROBE", 3.0, "warn")
		return
	var body_name := String(wp["body"])
	var b := _solar.body(body_name)
	if b.is_empty():
		return
	var max_probe_dist := maxf(SolarNav.stop_distance(float(b["r"]), bool(b["star"])) * 2.5, float(b["r"]) * 6.0)
	if float(b["dist"]) > max_probe_dist:
		_show_toast("TOO FAR TO PROBE %s (%s / MAX %s)" % [body_name.to_upper(), SpaceUI.format_dist(float(b["dist"])), SpaceUI.format_dist(max_probe_dist)], 3.5, "warn")
		return
	var res := GameState.record_body_probe(GameState.current_system, body_name, b.get("def", {}))
	if not bool(res.get("ok", false)):
		_show_toast(String(res.get("error", "PROBE FAILED")), 3.0, "warn")
		return
	Sfx.play("probe", -4.0, 1.0)
	_show_toast("PROBE MAPPED %s (+%d CR DATA · %d PROBES LEFT)" % [body_name.to_upper(), int(res["value"]), GameState.probes], 4.0, "chime")


## Put the ship at rest at a place in the Sol frame, far from the station.
func _put_ship_at(sol: Vec3D) -> void:
	_far = true
	_ship_sol = sol
	ship.linear_velocity = Vector3.ZERO
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	ship.set_gear(HeroShip.FlightGear.IMPULSE)
	_locate_ship()


## Planets, moons, dwarf planets, comets, the Sun, jump gates, and resource zones as targets, after the station's own.
func _add_body_waypoints() -> void:
	for e: Dictionary in _solar.bodies:
		var raw := String(e["name"])
		var n := raw.to_upper()
		var def: Dictionary = e.get("def", {})
		var label := n
		var kind := String(def.get("kind", ""))
		if def.has("parent") and raw != "Moon":
			label = "%s // %s MOON" % [n, String(def["parent"]).to_upper()]
		elif kind == "dwarf":
			label = "%s // DWARF PLANET" % n
		elif kind == "comet":
			label = "%s // COMET" % n
		waypoints.append({"name": label, "short": n, "body": raw, "is_dock": false})
		_buoy_nodes.append(null)
	if asteroid_field != null:
		for i in asteroid_field.zones.size():
			var z: Dictionary = asteroid_field.zones[i]
			waypoints.append({"name": String(z["name"]), "short": String(z["short"]), "zone": i, "is_dock": false})
			_buoy_nodes.append(null)
	for i in _gates.gates.size():
		var g: Dictionary = _gates.gates[i]
		var label := String(g["label"])
		waypoints.append({"name": "JUMP GATE // %s" % label, "short": "GATE %s" % label, "gate": i, "is_dock": false})
		_buoy_nodes.append(null)


## Step to the next target of one kind: station points, or bodies.
func _cycle_target(bodies: bool) -> void:
	if not bodies and not _has_station:
		_show_toast("NO STATION IN %s — [B] FOR PLANETS AND GATES" % String(_solar.system["label"]).to_upper(), 3.0, "warn")
		return
	for i in range(1, waypoints.size() + 1):
		var idx := (active_wp_idx + i) % waypoints.size()
		if _is_far_wp(waypoints[idx]) == bodies:
			active_wp_idx = idx
			break
	var text := "NAV TARGET: %s" % String(waypoints[active_wp_idx]["name"])
	if bodies:
		text += "  %s — [O] CRUISE" % SpaceUI.format_dist(_waypoint_world(active_wp_idx).length())
	_show_toast(text, 2.5, "select")


func _cruise_eta() -> float:
	var remaining := ship.cruise_target_pos.length() - ship.cruise_stop_m
	return SolarNav.eta_s(remaining, minf(ship.body_gap_m, ship.station_clearance_m))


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
	# Curated Hero v3 modular fleet traffic around Pacifica Station, scaled by weight class
	# via ShipCreatorCatalog.class_scale() (~34 m Space Shuttle fighters -> ~642 m Enterprise-D battleships):
	# - Mail-slot approach lane (z = 17480..18600): small ships in folded TIE-wing docking stance
	# - Perimeter trade & patrol lanes (z = -3800..14200): Interceptors, Corvettes, Frigates & Destroyers (deployed rings)
	# - Outer high-orbit moorings (orbit_r = 6500..8200): orbit-moored Cruisers (~355 m) & Battleships (~642 m)
	var specs := [
		# --- Mail-Slot Approach & Departure Queue (folded TIE-wings, ~34-40 m Space Shuttle scale) ---
		{
			"cfg": {"hull": "tern", "core": "standard", "drive": "crescent_arc", "livery": "syndicate"},
			"orbit_r": 490.0, "z": 17480.0, "ang": 2.4, "speed": 0.11, "dir": 1.0, "fold": 1.0, "throttle": 0.45,
		},
		{
			"cfg": {"hull": "columbia", "core": "standard", "drive": "twin_swept", "livery": "pacifica"},
			"orbit_r": 540.0, "z": 17750.0, "ang": 0.8, "speed": 0.095, "dir": 1.0, "fold": 1.0, "throttle": 0.40,
		},
		{
			"cfg": {"hull": "puffin", "core": "cargo_pods", "drive": "crescent_arc", "livery": "syndicate"},
			"orbit_r": 640.0, "z": 18150.0, "ang": 3.8, "speed": 0.08, "dir": -1.0, "fold": 1.0, "throttle": 0.35,
		},
		{
			"cfg": {"hull": "apollo", "core": "standard", "drive": "twin_swept", "livery": "coalition"},
			"orbit_r": 780.0, "z": 18600.0, "ang": 5.1, "speed": 0.105, "dir": 1.0, "fold": 1.0, "throttle": 0.65,
		},
		# --- Perimeter Patrol & Trade Lanes (deployed 360° Alcubierre rings, ~39-190 m) ---
		{
			"cfg": {"hull": "bird_of_prey", "core": "standard", "drive": "combat_ring", "livery": "raptor"},
			"orbit_r": 4550.0, "z": 14200.0, "ang": 1.5, "speed": 0.048, "dir": 1.0, "fold": 0.0, "throttle": 0.95,
		},
		{
			"cfg": {"hull": "caspian_explorer", "core": "standard", "drive": "twin_swept", "livery": "pacifica"},
			"orbit_r": 4850.0, "z": 11800.0, "ang": 4.1, "speed": 0.030, "dir": 1.0, "fold": 0.0, "throttle": 0.70,
		},
		{
			"cfg": {"hull": "freighter_prow", "core": "standard", "drive": "triple_heavy", "livery": "coalition"},
			"orbit_r": 5450.0, "z": 9600.0, "ang": 2.9, "speed": 0.020, "dir": -1.0, "fold": 0.0, "throttle": 0.65,
		},
		{
			"cfg": {"hull": "falcon", "core": "standard", "drive": "combat_ring", "livery": "raptor"},
			"orbit_r": 4900.0, "z": 8200.0, "ang": 0.5, "speed": 0.040, "dir": -1.0, "fold": 0.0, "throttle": 0.90,
		},
		{
			"cfg": {"hull": "corellian_trader", "core": "cargo_pods", "drive": "triple_heavy", "livery": "syndicate"},
			"orbit_r": 4700.0, "z": 5200.0, "ang": 0.2, "speed": 0.024, "dir": 1.0, "fold": 0.0, "throttle": 0.60,
		},
		{
			"cfg": {"hull": "challenger", "core": "drone_bay", "drive": "combat_ring", "livery": "coalition"},
			"orbit_r": 4700.0, "z": 1600.0, "ang": 3.4, "speed": 0.038, "dir": 1.0, "fold": 0.0, "throttle": 0.80,
		},
		{
			"cfg": {"hull": "cormorant", "core": "refinery", "drive": "triple_heavy", "livery": "syndicate"},
			"orbit_r": 5500.0, "z": -1200.0, "ang": 5.5, "speed": 0.017, "dir": -1.0, "fold": 0.0, "throttle": 0.55,
		},
		{
			"cfg": {"hull": "gannet", "core": "cargo_pods", "drive": "crescent_arc", "livery": "syndicate"},
			"orbit_r": 5150.0, "z": -3800.0, "ang": 2.3, "speed": 0.022, "dir": -1.0, "fold": 0.0, "throttle": 0.55,
		},
		# --- Orbit-Moored Capital Ships (Cruisers ~355 m, Battleships/Arks ~642 m Enterprise-D scale) ---
		{
			"cfg": {"hull": "horizon", "core": "standard", "drive": "triple_heavy", "livery": "coalition"},
			"orbit_r": 7900.0, "z": 15600.0, "ang": 0.9, "speed": 0.008, "dir": 1.0, "fold": 0.0, "throttle": 0.45,
		},
		{
			"cfg": {"hull": "voyager", "core": "standard", "drive": "twin_swept", "livery": "pacifica"},
			"orbit_r": 6550.0, "z": 13200.0, "ang": 3.1, "speed": 0.012, "dir": -1.0, "fold": 0.0, "throttle": 0.50,
		},
		{
			"cfg": {"hull": "albatross", "core": "standard", "drive": "triple_heavy", "livery": "syndicate"},
			"orbit_r": 6950.0, "z": 400.0, "ang": 1.2, "speed": 0.011, "dir": -1.0, "fold": 0.0, "throttle": 0.45,
		},
		{
			"cfg": {"hull": "eagle", "core": "standard", "drive": "combat_ring", "livery": "raptor"},
			"orbit_r": 6700.0, "z": -5400.0, "ang": 4.6, "speed": 0.012, "dir": 1.0, "fold": 0.0, "throttle": 0.55,
		},
		{
			"cfg": {"hull": "shearwater", "core": "standard", "drive": "triple_heavy", "livery": "syndicate"},
			"orbit_r": 8200.0, "z": 4800.0, "ang": 3.7, "speed": 0.007, "dir": -1.0, "fold": 0.0, "throttle": 0.40,
		},
	]

	for i in specs.size():
		var sp: Dictionary = specs[i]
		var holder := Node3D.new()
		holder.name = "OrbitalTraffic_%d" % i
		var ship_node: Node3D = null
		var family := "coalition"
		var ship_class := "CORVETTE"
		var ship_label := "TRAFFIC"
		var ship_scale := 1.0
		if sp.has("cfg"):
			var cfg: Dictionary = sp["cfg"]
			var hull_id := String(cfg.get("hull", "wedge"))
			var hdef := ShipCreatorCatalog.find_by_id(ShipCreatorCatalog.HULLS, hull_id)
			family = String(hdef.get("family", "coalition"))
			ship_class = String(hdef.get("class", "CORVETTE"))
			ship_label = String(hdef.get("name", "SHIP"))
			ship_scale = float(sp.get("scale", ShipCreatorCatalog.class_scale(hull_id)))
			ship_node = ShipCreatorCatalog.build_ship_node(cfg)
			if ship_node != null:
				# Modular ships are authored upright (+Y nose, -Z dorsal); rotate to Godot flight frame (-Z nose, +Y dorsal)
				ship_node.rotation_degrees = Vector3(90.0, 180.0, 0.0)
				ship_node.scale = Vector3.ONE * ship_scale
				HeroShipBuilder.set_ring_fold(ship_node, float(sp.get("fold", 0.0)))
				holder.add_child(ship_node)
		elif sp.has("design"):
			var ref := String(sp["design"])
			var d := DesignLibrary.load_ref(ref)
			if d.get("grid", null) is Dictionary:
				var grid := BlockGrid.new()
				grid.name = "TrafficGrid"
				grid.collision_enabled = false
				grid.show_markers = false
				grid.mesh_cache_ref = ref
				grid.from_dict(d["grid"] as Dictionary)
				grid.flush()
				grid.rotation_degrees = Vector3(90.0, 180.0, 0.0)
				grid.scale = Vector3.ONE * float(sp.get("scale", 1.0))
				holder.add_child(grid)
		elif sp.has("glb"):
			var packed := load(String(sp["glb"])) as PackedScene
			if packed != null:
				var model := packed.instantiate() as Node3D
				model.scale = Vector3.ONE * float(sp.get("scale", 1.0))
				holder.add_child(model)
		sector_root.add_child(holder)
		_traffic_ships.append({
			"node": holder,
			"ship_node": ship_node,
			"family": family,
			"class": ship_class,
			"scale": ship_scale,
			"label": ship_label,
			"orbit_r": float(sp["orbit_r"]),
			"z": float(sp["z"]),
			"ang": float(sp["ang"]),
			"speed": float(sp["speed"]),
			"dir": float(sp["dir"]),
			"throttle": float(sp.get("throttle", 0.6)),
			"phase": float(i) * 0.43,
		})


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
	_reticle = SpaceUI.FlightReticleOverlay.new()
	hud_layer.add_child(_reticle)

	# --- TOP-LEFT: Sector / Credits / Cargo / Route ---
	var tl_box := VBoxContainer.new()
	tl_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl_box.offset_left = 18
	tl_box.offset_top = 14
	tl_box.add_theme_constant_override("separation", 6)
	tl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(tl_box)

	var sec_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_AMBER,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER_HI,
		12,
		6
	)
	var sec_row := HBoxContainer.new()
	sec_row.add_theme_constant_override("separation", 8)
	sec_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_sector = SpaceUI.make_label(13, SpaceUI.COL_TEXT, true)
	sec_row.add_child(_lbl_sector)
	var dist_pill := SpaceUI.make_badge("0.0 KM", SpaceUI.COL_AMBER, SpaceUI.COL_INK, 11, 6, 1)
	_lbl_dist_pill = dist_pill.get_child(0) as Label
	sec_row.add_child(dist_pill)
	sec_card.add_content(sec_row)
	tl_box.add_child(sec_card)

	var stats_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_CYAN,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER,
		12,
		5
	)
	var stats_col := VBoxContainer.new()
	stats_col.add_theme_constant_override("separation", 2)
	stats_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 10)
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_creds = SpaceUI.make_label(15, SpaceUI.COL_AMBER_HI, true)
	stats_row.add_child(_lbl_creds)
	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(1, 16)
	div.color = SpaceUI.COL_BORDER_HI
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_child(div)
	_lbl_cargo = SpaceUI.make_label(12, SpaceUI.COL_TEXT, true)
	stats_row.add_child(_lbl_cargo)
	stats_col.add_child(stats_row)
	# The long goal, always in view: rank, the next rank and how close it is
	_lbl_rank = SpaceUI.make_label(11, SpaceUI.COL_AMBER, true)
	stats_col.add_child(_lbl_rank)
	_bar_rank = ProgressBar.new()
	_bar_rank.min_value = 0.0
	_bar_rank.max_value = 1.0
	_bar_rank.show_percentage = false
	_bar_rank.custom_minimum_size = Vector2(0, 4)
	_bar_rank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rank_bg := StyleBoxFlat.new()
	rank_bg.bg_color = SpaceUI.COL_TRACK
	var rank_fill := StyleBoxFlat.new()
	rank_fill.bg_color = SpaceUI.COL_AMBER
	_bar_rank.add_theme_stylebox_override("background", rank_bg)
	_bar_rank.add_theme_stylebox_override("fill", rank_fill)
	stats_col.add_child(_bar_rank)
	_lbl_route = SpaceUI.make_label(10, SpaceUI.COL_TEXT_DIM, true)
	stats_col.add_child(_lbl_route)
	stats_card.add_content(stats_col)
	tl_box.add_child(stats_card)

	# --- TOP-CENTER: Target Lock Strip + Bearing Chevron + Toast ---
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
	var target_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_AMBER,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER_HI,
		12,
		5
	)
	var t_row := HBoxContainer.new()
	t_row.add_theme_constant_override("separation", 10)
	t_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_panel = SpaceUI.make_badge("IMPULSE", SpaceUI.COL_AMBER, SpaceUI.COL_INK, 11, 8, 2)
	_badge_label = _badge_panel.get_child(0) as Label
	t_row.add_child(_badge_panel)
	_lbl_target_main = SpaceUI.make_label(13, SpaceUI.COL_TEXT, true)
	t_row.add_child(_lbl_target_main)
	_lbl_target_sub = SpaceUI.make_label(12, SpaceUI.COL_AMBER_HI, true)
	t_row.add_child(_lbl_target_sub)
	target_card.add_content(t_row)
	t_center.add_child(target_card)
	tc_box.add_child(t_center)

	var arr_center := CenterContainer.new()
	arr_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guide_arrow = SpaceUI.GuideArrowWidget.new()
	arr_center.add_child(_guide_arrow)
	tc_box.add_child(arr_center)

	var toast_center := CenterContainer.new()
	toast_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_card = SpaceUI.TacticalPanel.new(
		SpaceUI.COL_GREEN,
		SpaceUI.COL_BG_DARK,
		SpaceUI.COL_GREEN,
		12,
		5
	)
	_toast_card.visible = false
	_lbl_toast = SpaceUI.make_label(11, SpaceUI.COL_GREEN, true)
	_toast_card.add_content(_lbl_toast)
	toast_center.add_child(_toast_card)
	tc_box.add_child(toast_center)

	# --- TOP-RIGHT: Ship Telemetry Stack + Flight Flags ---
	var tr_box := VBoxContainer.new()
	tr_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr_box.offset_right = -18
	tr_box.offset_top = 14
	tr_box.add_theme_constant_override("separation", 6)
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(tr_box)

	var sys_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_CYAN,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER_HI,
		12,
		6,
		"SHIP TELEMETRY"
	)
	var sys_bars := VBoxContainer.new()
	sys_bars.add_theme_constant_override("separation", 3)
	sys_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_hull = SpaceUI.InstrumentBar.new("HULL", 10, SpaceUI.COL_RED, SpaceUI.COL_AMBER, SpaceUI.COL_GREEN)
	_bar_shld = SpaceUI.InstrumentBar.new("SHLD", 10, SpaceUI.COL_RED, SpaceUI.COL_AMBER, SpaceUI.COL_CYAN)
	_bar_cap = SpaceUI.InstrumentBar.new("CAP", 10, SpaceUI.COL_RED, SpaceUI.COL_CORAL, SpaceUI.COL_AMBER_HI)
	_bar_spool = SpaceUI.InstrumentBar.new("WARP", 10, SpaceUI.COL_BORDER, SpaceUI.COL_AMBER, SpaceUI.COL_CYAN)
	sys_bars.add_child(_bar_hull)
	sys_bars.add_child(_bar_shld)
	sys_bars.add_child(_bar_cap)
	sys_bars.add_child(_bar_spool)
	_lbl_pips = SpaceUI.make_label(11, SpaceUI.COL_AMBER_HI, true)
	_lbl_pips.text = "SYS ■■□□  ENG ■■□□  WEP ■■□□"
	sys_bars.add_child(_lbl_pips)
	sys_card.add_content(sys_bars)
	tr_box.add_child(sys_card)

	var flag_wrap := HBoxContainer.new()
	flag_wrap.alignment = BoxContainer.ALIGNMENT_END
	flag_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var flag_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_BORDER_HI,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER,
		10,
		4
	)
	_lbl_flags = SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	flag_card.add_content(_lbl_flags)
	flag_wrap.add_child(flag_card)
	tr_box.add_child(flag_wrap)

	# --- BOTTOM-LEFT: Tactical Orbital Scanner + Controls Strip ---
	var bl_box := VBoxContainer.new()
	bl_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bl_box.offset_left = 18
	bl_box.offset_bottom = -14
	bl_box.add_theme_constant_override("separation", 8)
	bl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(bl_box)

	_radar = SpaceUI.OrbitalRadarWidget.new()
	_radar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bl_box.add_child(_radar)

	var ctl_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_SILVER,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER,
		10,
		4
	)
	_lbl_controls = SpaceUI.make_label(10, SpaceUI.COL_TEXT_DIM, true)
	ctl_card.add_content(_lbl_controls)
	bl_box.add_child(ctl_card)

	# --- BOTTOM-CENTER: Context Action Prompt ---
	var bc_center := CenterContainer.new()
	bc_center.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc_center.offset_bottom = -22
	bc_center.offset_top = -68
	bc_center.offset_left = -260
	bc_center.offset_right = 260
	bc_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bc_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(bc_center)

	_prompt_card = SpaceUI.TacticalPanel.new(
		SpaceUI.COL_GREEN,
		SpaceUI.COL_BG_DARK,
		SpaceUI.COL_GREEN,
		14,
		6
	)
	_prompt_card.visible = false
	var p_row := HBoxContainer.new()
	p_row.add_theme_constant_override("separation", 8)
	p_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p_pill := SpaceUI.make_badge("E", SpaceUI.COL_AMBER, SpaceUI.COL_INK, 12, 8, 2)
	_lbl_prompt_key = p_pill.get_child(0) as Label
	p_row.add_child(p_pill)
	_lbl_prompt_text = SpaceUI.make_label(13, SpaceUI.COL_TEXT, true)
	p_row.add_child(_lbl_prompt_text)
	_prompt_card.add_content(p_row)
	bc_center.add_child(_prompt_card)

	# --- BOTTOM-RIGHT: 3-Gear Orbital Speedo ---
	_speedo = SpaceUI.SpeedoWidget.new()
	_speedo.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speedo.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_speedo.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_speedo.offset_right = -18
	_speedo.offset_bottom = -16
	hud_layer.add_child(_speedo)

	# --- RIGHT, above the speedo: landing pad display, only near the pad ---
	_landing_hud = LandingHud.new()
	_landing_hud.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_landing_hud.offset_left = -240
	_landing_hud.offset_right = -20
	_landing_hud.offset_top = -318
	_landing_hud.offset_bottom = -128
	hud_layer.add_child(_landing_hud)


func _build_ship_log_modal() -> void:
	_log_backdrop = ColorRect.new()
	_log_backdrop.visible = false
	_log_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_log_backdrop.color = Color(0.02, 0.03, 0.06, 0.62)
	_log_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_layer.add_child(_log_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_log_backdrop.add_child(center)

	_log_shell = SpaceUI.TerminalShell.new()
	_log_shell.set_theme_accent(SpaceUI.COL_SILVER, "LOG-03")
	_log_shell.title_label.text = "FLOOR 3 // SHIP LOG & ORBITAL TELEMETRY"
	center.add_child(_log_shell)

	var close_btn := Button.new()
	close_btn.text = "CLOSE LOG [ESC / E]"
	SpaceUI.style_button(close_btn, SpaceUI.COL_SILVER)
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
		SpaceUI.format_int(GameState.credits),
		GameState.total_cargo(),
		GameState.cargo_cap,
		GameState.hull_hp,
		GameState.hull_max,
		GameState.shield_hp,
		GameState.shield_max,
		GameState.fuel_pct,
	]

	var route_lbl := SpaceUI.make_label(14, SpaceUI.COL_AMBER_HI, true)
	route_lbl.text = "PLOTTED COURSE: %s" % GameState.selected_star
	_log_shell.content_box.add_child(route_lbl)

	var active_jobs: Array[String] = []
	for m in GameState.missions:
		if bool(m["accepted"]):
			active_jobs.append("%s (%d Cr)" % [m["title"], m["reward"]])
	var job_lbl := SpaceUI.make_label(13, SpaceUI.COL_CYAN_HI)
	job_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	job_lbl.text = "ACTIVE CONTRACTS: %s" % (" | ".join(active_jobs) if not active_jobs.is_empty() else "None — visit Starport Lounge")
	_log_shell.content_box.add_child(job_lbl)

	var pos_lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT)
	pos_lbl.text = "STATION RELATIVE COORDS: (%.0f, %.0f, %.0f) m — ALL-STOP INTERIOR WALK" % [
		logical_ship_pos.x, logical_ship_pos.y, logical_ship_pos.z
	]
	_log_shell.content_box.add_child(pos_lbl)


func _close_ship_log() -> void:
	_ship_log_open = false
	_log_backdrop.visible = false
	if walking_interior:
		walk_player.set_physics_process(true)


## sound: the UI cue to play with it ("" for none). A repeat of the toast already showing stays quiet.
func _show_toast(msg: String, duration: float = 3.5, sound: String = "chime") -> void:
	if sound != "" and (msg != _toast_text or _toast_timer <= 0.0):
		Sfx.ui(sound, -14.0 if sound == "chime" else -11.0)
	_toast_text = msg
	_toast_timer = duration


## The Starter's living-room portholes exist once the Starter is flown, and show while the player walks its interior.
func _update_living_window() -> void:
	if ship == null or not ship.is_starter_ship or ship.ship_model == null:
		if _living_window != null:
			_living_window.queue_free()
			_living_window = null
		return
	if _living_window != null and _living_window._model != ship.ship_model:
		_living_window.queue_free()
		_living_window = null
	if not walking_interior:
		if _living_window != null:
			_living_window.set_active(false, walk_player.cam)
		return
	if _living_window == null:
		_living_window = StarterLivingWindow.new()
		_living_window.name = "StarterLivingWindow"
		add_child(_living_window)
		_living_window.setup(ship.ship_model, _live_env, ship.cockpit_cam.far)
	_living_window.set_active(true, walk_player.cam)


func _set_walk_mode(enabled: bool) -> void:
	var was_walking := walking_interior
	walking_interior = enabled
	ship.walking_interior = enabled
	ship.pilot_active = not enabled
	walk_player.visible = enabled
	walk_player.set_physics_process(enabled)
	if walk_collider != null:
		walk_collider.disabled = not enabled

	if enabled:
		if ship.is_starter_ship:
			ship.ensure_interior_built()
			if ship.ship_model != null:
				var sint := ship.ship_model.get_node_or_null("ShipInterior")
				if sint != null:
					for co in sint.find_children("*", "CollisionObject3D", true, false):
						(co as CollisionObject3D).collision_layer = 1
			_set_ship_hull_collision(true)
		_last_ship_walk_xf = ship.ship_visual_root.global_transform
		walk_player.custom_up_node = ship.ship_visual_root
		walk_player.zero_g_active = false
		walk_player.ladder_count = 0
		var walk_spawn := Vector3(0.0, 14.65, 0.3)
		if ship.is_starter_ship:
			walk_spawn = ship.ship_model.get_meta("walk_spawn", Vector3(0.0, 4.05, -5.0)) if ship.ship_model != null else Vector3(0.0, 4.05, -5.0)
		walk_player.global_position = ship.ship_visual_root.global_transform * walk_spawn
		walk_player.velocity = Vector3.ZERO
		walk_player.yaw = 0.0
		walk_player.pitch = 0.0
		walk_player.cam.near = 0.15
		walk_player.cam.far = 25000.0
		walk_player.cam.make_current()
		_show_toast("INTERIOR WALK ENGAGED — [G] ZERO-G | [E] HELM OR [U] RESUME FLIGHT", 4.0)
	else:
		if ship.is_starter_ship and _zone_kind == Zone.FLIGHT:
			_set_ship_hull_collision(false)
		walk_player.custom_up_node = null
		walk_player.zero_g_active = false
		walk_player.ladder_count = 0
		walk_player.cam.current = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if was_walking:
			ship.use_cockpit_cam = true
		ship.update_cameras()


func _nearest_interior_station() -> String:
	if not walking_interior:
		return ""
	var local_p := ship.ship_visual_root.global_transform.affine_inverse() * walk_player.global_position
	if ship.is_starter_ship:
		var helm_p: Vector3 = ship.ship_model.get_meta("helm_pos", Vector3(0.0, 4.05, -6.5)) if ship.ship_model != null else Vector3(0.0, 4.05, -6.5)
		if local_p.distance_to(helm_p) <= 3.2:
			return "ship_helm"
		if local_p.distance_to(Vector3(0.0, 1.05, 0.0)) <= 2.8:
			return "ship_log"
		return ""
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


func _target_gate_to(dest_star: String) -> bool:
	var gi := _gates.gate_to(dest_star)
	if gi < 0:
		return false
	for i in waypoints.size():
		var wp: Dictionary = waypoints[i]
		if wp.has("gate") and int(wp["gate"]) == gi:
			active_wp_idx = i
			return true
	return false


func _open_galaxy_map(open_system_directly: bool = false) -> void:
	if _galaxy_map_open:
		return
	_galaxy_map_open = true
	if _galaxy_map_layer == null:
		_galaxy_map_layer = CanvasLayer.new()
		_galaxy_map_layer.name = "GalaxyMapLayer"
		_galaxy_map_layer.layer = 95
		add_child(_galaxy_map_layer)
		_galaxy_map = GalaxyMap.new()
		_galaxy_map.overlay_mode = true
		_galaxy_map.closed.connect(_close_galaxy_map)
		_galaxy_map.route_targeted.connect(_on_galaxy_route_targeted)
		_galaxy_map.drive_jump_targeted.connect(_on_galaxy_drive_jump_targeted)
		_galaxy_map.body_targeted.connect(_on_system_body_targeted)
		_galaxy_map_layer.add_child(_galaxy_map)
	_galaxy_map.set_overlay_active(true)
	_galaxy_map.refresh_from_state()
	if open_system_directly:
		_galaxy_map.open_system_map(GameState.current_system)
	ship.pilot_active = false
	if walking_interior or _zone_kind == Zone.SHIP:
		walk_player.set_physics_process(false)
		walk_player.set_process_unhandled_input(false)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Sfx.ui("select")


func _close_galaxy_map() -> void:
	if not _galaxy_map_open:
		return
	_galaxy_map_open = false
	if _galaxy_map != null:
		_galaxy_map.set_overlay_active(false)
	if not _pause_open:
		if walking_interior or _zone_kind == Zone.SHIP:
			walk_player.set_physics_process(true)
			walk_player.set_process_unhandled_input(true)
			if DisplayServer.get_name() != "headless":
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif _zone_kind == Zone.FLIGHT:
			ship.pilot_active = true
	Sfx.ui("select")


func _exit_tree() -> void:
	if _room_isolate_cb.is_valid() and get_tree() != null and get_tree().node_added.is_connected(_room_isolate_cb):
		get_tree().node_added.disconnect(_room_isolate_cb)
	_room_isolate_cb = Callable()
	ShipToon.clear_caches()
	ShipInteriorMesher.clear_caches()
	ShipCreatorCatalog.clear_caches()
	StudioAvatar.clear_caches()
	CuratedBuildingLib.clear_caches()


func _toggle_pause_menu(open: bool) -> void:
	_pause_open = open
	if open and _pause_layer == null:
		_pause_layer = CanvasLayer.new()
		_pause_layer.name = "PauseOverlay"
		_pause_layer.layer = 96
		add_child(_pause_layer)
		var bg := ColorRect.new()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.color = Color(0.02, 0.03, 0.06, 0.72)
		_pause_layer.add_child(bg)
		var cc := CenterContainer.new()
		cc.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.add_child(cc)
		var shell := SpaceUI.TerminalShell.new()
		shell.set_theme_accent(SpaceUI.COL_CYAN, "SYS-00")
		shell.title_label.text = "FLIGHT DECK // PAUSE & CONTROLS"
		cc.add_child(shell)
		var lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.text = (
			"FLIGHT:  [W/S] Throttle  ·  [A/D] Strafe  ·  [Space/C] Up/Down  ·  [Q/E] Roll  ·  [Arrows] Pitch/Yaw\n"
			+ "         [Z] Mouse Aim  ·  [1/2/3] Gear  ·  [4/5/6/7] Pips (SYS/ENG/WEP/BAL)\n"
			+ "         [O] Cruise  ·  [J] Hyperspace Jump  ·  [M] Galaxy Map  ·  [K] System Map  ·  [I] Mission Log\n"
			+ "         [N/T] Target  ·  [B] Planets/Gates  ·  [L] Auto-Dock  ·  [H] Scan  ·  [P] Probe  ·  [V] Camera\n"
			+ "COMBAT:  [R] Lock Hostile  ·  [X / LMB] Fire  ·  [Y] Seeker Missile  ·  [8/9/0] Chaff/SCB/Sink  ·  [G] Assist\n\n"
			+ "DOCKED:  [E] Enter Hangar  ·  [Y] Station Menu  ·  [L] Auto-Launch\n"
			+ "ON FOOT: [WASD] Move  ·  [E] Interact  ·  [U] Walk Ship / Helm  ·  [G] Zero-G\n"
			+ "AWAY:    [LMB/F] Phaser  ·  [1] Stun  ·  [2] Hypospray  ·  [Space] Wait  ·  [Tab/R] Lock  ·  [F9] Retry"
		)
		shell.content_box.add_child(lbl)
		_pause_resume_btn = Button.new()
		_pause_resume_btn.text = "RESUME [B / ESC]"
		SpaceUI.style_button(_pause_resume_btn, SpaceUI.COL_AMBER, true)
		_pause_resume_btn.pressed.connect(func() -> void: _toggle_pause_menu(false))
		shell.footer_box.add_child(_pause_resume_btn)
		var qlog_btn := Button.new()
		qlog_btn.text = "MISSION LOG [I]"
		SpaceUI.style_button(qlog_btn, SpaceUI.COL_CYAN)
		qlog_btn.pressed.connect(func() -> void:
			_toggle_pause_menu(false)
			_open_quest_log()
		)
		shell.footer_box.add_child(qlog_btn)
		_pause_quit_btn = Button.new()
		SpaceUI.style_button(_pause_quit_btn, SpaceUI.COL_SILVER)
		_pause_quit_btn.pressed.connect(func() -> void:
			if ship.docked or _pause_quit_armed:
				_toggle_pause_menu(false)
				_quit_to_main_menu()
			else:
				# In flight nothing is saved: the second press confirms losing what happened since the last dock
				_pause_quit_armed = true
				_pause_quit_btn.text = "PRESS AGAIN: LOSE PROGRESS SINCE LAST DOCK"
				SpaceUI.style_button(_pause_quit_btn, SpaceUI.COL_RED, true)
		)
		shell.footer_box.add_child(_pause_quit_btn)
		var dock_btn := Button.new()
		dock_btn.text = "EMERGENCY TOW TO STATION"
		SpaceUI.style_button(dock_btn, SpaceUI.COL_AMBER)
		dock_btn.pressed.connect(func() -> void:
			_toggle_pause_menu(false)
			if _zone_kind == Zone.AWAY:
				var summary := {
					"captain_rescued": _away_zone.captain_rescued if _away_zone != null else false,
					"captain_recruited": _away_zone.captain_recruited if _away_zone != null else false,
					"telemetry_logged": _away_zone.telemetry_logged if _away_zone != null else false,
				}
				_perform_return_from_away(summary)
			elif _zone_kind == Zone.HANGAR or _zone_kind == Zone.SITE:
				if _hangar_zone != null and is_instance_valid(_hangar_zone):
					_hangar_zone.set_active(false)
				if _site_zone != null and is_instance_valid(_site_zone):
					_site_zone.set_active(false)
				walk_player.visible = false
				walk_collider.disabled = true
				walk_player.set_physics_process(false)
				_activate_zone(Zone.FLIGHT)
			elif walking_interior:
				_set_walk_mode(false)
			if not ship.docked:
				_begin_docked()
				_refresh_view()
		)
		shell.footer_box.add_child(dock_btn)
	if _pause_layer != null:
		_pause_layer.visible = open
	if open:
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		ship.pilot_active = false
		if _zone_kind != Zone.FLIGHT or walking_interior:
			walk_player.set_physics_process(false)
			walk_player.set_process_unhandled_input(false)
		if _zone_kind == Zone.AWAY and _away_zone != null and _away_zone.combat != null:
			_away_zone.combat.set_physics_process(false)
			_away_zone.combat.set_process_unhandled_input(false)
		elif _zone_kind == Zone.HANGAR and _hangar_zone != null:
			_hangar_zone.set_process_unhandled_input(false)
		elif _zone_kind == Zone.SITE and _site_zone != null:
			_site_zone.set_process_unhandled_input(false)
		_pause_quit_armed = false
		_pause_quit_btn.text = "SAVE + QUIT TO MAIN MENU" if ship.docked else "QUIT TO MAIN MENU"
		SpaceUI.style_button(_pause_quit_btn, SpaceUI.COL_SILVER)
		_pause_resume_btn.grab_focus()
	else:
		if _zone_kind == Zone.AWAY and _away_zone != null:
			walk_player.set_physics_process(true)
			walk_player.set_process_unhandled_input(true)
			if _away_zone.combat != null:
				_away_zone.combat.set_physics_process(true)
				_away_zone.combat.set_process_unhandled_input(true)
				if not _away_zone.combat.dialogue_open:
					_away_zone._restore_player_focus()
			else:
				_away_zone._restore_player_focus()
		elif _zone_kind == Zone.HANGAR and _hangar_zone != null:
			walk_player.set_physics_process(true)
			walk_player.set_process_unhandled_input(true)
			_hangar_zone.set_process_unhandled_input(true)
			_hangar_zone._restore_focus()
		elif _zone_kind == Zone.SITE and _site_zone != null:
			walk_player.set_physics_process(true)
			walk_player.set_process_unhandled_input(true)
			_site_zone.set_process_unhandled_input(true)
			_site_zone._restore_focus()
		elif _zone_kind == Zone.SHIP or _zone_kind == Zone.PROMENADE or walking_interior:
			walk_player.set_physics_process(true)
			walk_player.set_process_unhandled_input(true)
			if DisplayServer.get_name() != "headless":
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			ship.pilot_active = not walking_interior
	Sfx.ui("select")


## Elite rules: losing the ship is losing everything since the last dock. A short wreck screen, then the game picks
## up from the Continue save (or a new commander if there is none).
const DESTROYED_HOLD_S := 3.5
var ship_destroyed := false


func _handle_hull_destroyed() -> void:
	if ship_destroyed:
		return
	ship_destroyed = true
	ship.pilot_active = false
	ship.linear_velocity = Vector3.ZERO
	ship.visible = false
	if walking_interior:
		_set_walk_mode(false)
	Sfx.play("impact", 0.0, 0.6)
	var last := SaveGame.slot_info(0)
	var layer := CanvasLayer.new()
	layer.name = "ShipDestroyed"
	layer.layer = 98
	add_child(layer)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.16, 0.02, 0.03, 0.82)
	layer.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(cc)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	cc.add_child(col)
	var title := SpaceUI.make_label(48, SpaceUI.COL_RED, true)
	title.text = "SHIP DESTROYED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var sub := SpaceUI.make_label(16, SpaceUI.COL_TEXT, true)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.text = ("RESUMING FROM YOUR LAST DOCK: %s" % String(last["station"]).to_upper()) if bool(last["exists"]) else "STARTING A NEW COMMANDER"
	col.add_child(sub)
	get_tree().create_timer(DESTROYED_HOLD_S).timeout.connect(_resume_from_last_dock)


func _resume_from_last_dock() -> void:
	GameState.reset_new_game()
	if not SaveGame.load_slot(GameState, 0):
		GameState.spawn_docked_in_hangar = true
	SceneFade.change_scene(get_tree(), "res://scenes/SpacePlayground.tscn")


func _on_galaxy_route_targeted(next_hop: String) -> void:
	GameState.jump_destination = next_hop
	if _target_gate_to(next_hop):
		_show_toast("ROUTE LOCKED: %s — [O] CRUISE TO GATE · OR [J] HYPERSPACE JUMP" % StarSystems.system_label(next_hop).to_upper(), 4.5, "select")


func _on_galaxy_drive_jump_targeted(next_hop: String) -> void:
	GameState.jump_destination = next_hop
	if _gates.gate_to(next_hop) < 0:
		_show_toast("FSD TARGET LOCKED: %s — PRESS [J] IN OPEN SPACE TO JUMP" % StarSystems.system_label(next_hop).to_upper(), 4.5, "select")


func _on_system_body_targeted(target_kind: String, target_name: String) -> void:
	var needle := target_name.to_lower()
	var matched := -1
	for i in waypoints.size():
		var wp: Dictionary = waypoints[i]
		if target_kind == "station":
			if bool(wp.get("is_dock", false)) or i < _station_wp_count:
				matched = i
				break
		elif wp.has("body") and String(wp["body"]).to_lower() == needle:
			matched = i
			break
		elif String(wp.get("name", "")).to_lower().contains(needle) or String(wp.get("short", "")).to_lower() == needle:
			matched = i
			break
	if matched >= 0:
		active_wp_idx = matched
		_show_toast("NAV TARGET LOCKED: %s — PRESS [O] TO CRUISE" % String(waypoints[matched]["name"]).to_upper(), 4.0, "select")


func _unhandled_input(event: InputEvent) -> void:
	if station_menu_open():
		return  # the station menu takes its own input
	if _hail_ui != null and _hail_ui.is_open:
		return  # the subspace hail modal takes its own input
	if _pause_open and (event.is_action_pressed("ui_cancel") or event.is_action_pressed(GameInput.PAUSE)):
		_toggle_pause_menu(false)
		get_viewport().set_input_as_handled()
		return
	var away_dialogue_open := _zone_kind == Zone.AWAY and _away_zone != null and _away_zone.combat != null and _away_zone.combat.dialogue_open
	if event.is_action_pressed(GameInput.PAUSE) and not _galaxy_map_open and not _ship_log_open and not away_dialogue_open:
		_toggle_pause_menu(true)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(GameInput.STATION_MENU) and ship.docked and _zone_kind == Zone.FLIGHT \
			and not walking_interior and not _pause_open and not _galaxy_map_open and not _ship_log_open:
		_open_station_menu()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton and event.pressed and _zone_kind == Zone.FLIGHT and not ship.docked \
			and not walking_interior and not _pause_open and not _galaxy_map_open and not _ship_log_open:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_DPAD_LEFT:
				if ship.pips.allocate("sys"):
					Sfx.ui("blip")
			JOY_BUTTON_DPAD_UP:
				if ship.pips.allocate("eng"):
					Sfx.ui("blip")
			JOY_BUTTON_DPAD_RIGHT:
				if ship.pips.allocate("wep"):
					Sfx.ui("blip")
			JOY_BUTTON_DPAD_DOWN:
				ship.pips.reset()
				Sfx.ui("blip_down")
			JOY_BUTTON_LEFT_SHOULDER:
				combat.lock_next()
			JOY_BUTTON_RIGHT_SHOULDER:
				if combat.has_method("trigger_missile_fire"):
					combat.call("trigger_missile_fire")
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if _pause_open:
		if event.keycode == KEY_ESCAPE:
			_toggle_pause_menu(false)
			get_viewport().set_input_as_handled()
		return
	if _galaxy_map_open:
		if event.keycode == KEY_ESCAPE:
			_close_galaxy_map()
			get_viewport().set_input_as_handled()
		return
	if _quest_log_open:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_I:
			_close_quest_log()
			get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_I and (_zone_kind == Zone.FLIGHT or _zone_kind == Zone.SHIP) and not _ship_log_open:
		_open_quest_log()
		get_viewport().set_input_as_handled()
		return
	if (event.keycode == KEY_M or event.keycode == KEY_K) and (_zone_kind == Zone.FLIGHT or _zone_kind == Zone.SHIP) and not _ship_log_open:
		_open_galaxy_map(event.keycode == KEY_K)
		get_viewport().set_input_as_handled()
		return
	if _ship_log_open:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_E:
			_close_ship_log()
		return
	if event.keycode == KEY_ESCAPE and not away_dialogue_open:
		_toggle_pause_menu(true)
		get_viewport().set_input_as_handled()
		return
	if _zone_kind != Zone.FLIGHT:
		return  # on foot: the promenade, hangar, site, away zone, and ship handle their own keys

	if walking_interior:
		match event.keycode:
			KEY_U:
				_set_walk_mode(false)
			KEY_E:
				var near := _nearest_interior_station()
				if near == "ship_helm":
					_set_walk_mode(false)
				elif near == "ship_log":
					_open_ship_log()
			KEY_G:
				walk_player.set_zero_g(not walk_player.zero_g_active)
				_show_toast("ZERO-G %s" % ("ENGAGED" if walk_player.zero_g_active else "DISENGAGED"), 2.0)
			KEY_F3:
				if ps2_post != null:
					ps2_post.cycle_preset()
		return

	match event.keycode:
		KEY_N, KEY_T:
			_cycle_target(false)
		KEY_B:
			_cycle_target(true)
		KEY_U:
			_stand_up()
		KEY_E:
			# On the pad, E enters the sunken hangar. In open flight E is a roll key (use ENTER or F to board).
			if ship.docked:
				_exit_to_promenade()
		KEY_ENTER, KEY_F:
			if _can_board_beowulf():
				_enter_away_zone_beowulf()
			elif _can_descend_phase2_outpost():
				_enter_away_zone_outpost()
		KEY_F1:
			if event.ctrl_pressed and event.shift_pressed:
				get_tree().change_scene_to_file("res://scenes/Milestone1Demo.tscn")
		KEY_F3:
			if ps2_post != null:
				ps2_post.cycle_preset()
		KEY_F2, KEY_F4:
			_exit_to_promenade()
		KEY_J:
			_jump_into_system()
		KEY_H:
			_run_discovery_scan()
		KEY_P:
			_launch_survey_probe()
		KEY_R:
			combat.lock_next()
		KEY_G:
			combat.toggle_assist()
		KEY_4:
			if ship.pips.allocate("sys"):
				Sfx.ui("blip")
		KEY_5:
			if ship.pips.allocate("eng"):
				Sfx.ui("blip")
		KEY_6:
			if ship.pips.allocate("wep"):
				Sfx.ui("blip")
		KEY_7:
			ship.pips.reset()
			Sfx.ui("blip_down")
		KEY_8:
			if not ship.docked:
				combat.trigger_chaff()
		KEY_9:
			if not ship.docked:
				combat.trigger_shield_cell()
		KEY_0:
			if not ship.docked:
				combat.trigger_heatsink()
		KEY_Y:
			if not ship.docked:
				combat.trigger_missile_fire()
		KEY_F6:
			if event.ctrl_pressed and event.shift_pressed:
				var ufo_id: String = ShipArchetypes.UFO_IDS[combat.hostiles.size() % ShipArchetypes.UFO_IDS.size()]
				var spawned := combat.spawn_saucer(Vector3(260.0, 90.0, -1800.0), 0, ufo_id)
				_show_toast("HOSTILE %s SPAWNED (TEST)" % spawned.label, 2.0, "warn")
		KEY_F7:
			if event.ctrl_pressed and event.shift_pressed and habitat != null:
				var next_style: int = (habitat.interior_style + 1) % 3
				current_station_theme = StationTheme.for_system(GameState.current_system, GameState.station_name, station_ext.archetype, next_style)
				habitat.rebuild_interior(next_style, GameState.station_name)
				station_ext.flight_volume.heightmap = habitat.heightmap
				station_ext.flight_volume.set_city_boxes(habitat.city_boxes)
				StationInteriorStyler.apply(station_ext.spinning_drum, habitat, current_station_theme)
				_show_toast("STATION STYLE: %s" % String(current_station_theme["style_label"]), 3.5, "chime")


func _physics_process(delta: float) -> void:
	_sync_ship_modules()
	if _zone_kind == Zone.FLIGHT and not ship.docked and GameState.hull_hp <= 0:
		_handle_hull_destroyed()
		return
	if ship.docked and not _saved_docked:
		_autosave()
		var ready := GameState.ready_contracts_here()
		if not ready.is_empty():
			_show_toast("%d CONTRACT(S) READY TO TURN IN AT LOUNGE BBS!" % ready.size(), 5.0, "chime")
		elif not current_station_theme.is_empty():
			_show_toast(String(current_station_theme.get("welcome", "")), 5.5, "chime")
		if not WALKABLE_INTERIORS and _zone_kind == Zone.FLIGHT and not walking_interior:
			_open_station_menu()
	_saved_docked = ship.docked
	if _collision_timer > 0.0:
		_collision_timer = maxf(0.0, _collision_timer - delta)
	_update_living_window()

	if _zone_kind == Zone.SHIP:
		# The autopilot may have landed or left while the crew is on foot
		GameState.ship_location_mode = "DOCKED_STATION" if ship.docked else "IN_SPACE"
	if walking_interior and ship != null and ship.ship_visual_root != null:
		var cur_xf := ship.ship_visual_root.global_transform
		if not cur_xf.is_equal_approx(_last_ship_walk_xf):
			var rel_pos := _last_ship_walk_xf.affine_inverse() * walk_player.global_position
			var rot_delta := cur_xf.basis.orthonormalized() * _last_ship_walk_xf.basis.orthonormalized().inverse()
			walk_player.global_position = cur_xf * rel_pos
			walk_player.velocity = rot_delta * walk_player.velocity
			_last_ship_walk_xf = cur_xf

	# 1. Origin-centered universe translation around HeroShip at (0,0,0)
	_step_orbit(delta)
	var hail_open := _hail_ui != null and _hail_ui.is_open
	if ship.docked:
		# The clamps draw the ship onto its marker, then everything holds still
		var err := pad.global_position
		if err.length() > 0.004:
			var sector_before := sector_root.position
			sector_root.position -= err * (clampf(delta * 5.0, 0.0, 1.0) if err.length() > 0.02 else 1.0)
			# Only Zone.PROMENADE stands in sector_root; isolated zones (HANGAR/SITE/SHIP/AWAY) use fixed offsets
			if walk_player != null and _zone_kind == Zone.PROMENADE:
				walk_player.global_position += sector_root.position - sector_before
		station_ext.spin_enabled = false
	else:
		station_ext.spin_enabled = true
		# Turn the sector against the drum's spin so the habitat holds still around a ship inside it
		_sector_angle = wrapf(_sector_angle - station_ext.spin_rate() * spin_lock * delta, -PI, PI)
		if not _far:
			sector_root.rotation = Vector3(0.0, 0.0, _sector_angle)
		if (_zone_kind == Zone.FLIGHT or _zone_kind == Zone.SHIP) and not hail_open and not _pause_open:
			_move_ship(ship.linear_velocity * delta)
			if not _far:
				_resolve_collision()
	_locate_ship()
	if not ship.docked and (_zone_kind == Zone.FLIGHT or _zone_kind == Zone.SHIP) and not hail_open and not _pause_open:
		_hold_off_planets()
		_hold_off_gates()
		_check_gate_crossings()
		_update_far()
	logical_ship_pos = -_station_rel()

	_update_region(delta)
	if asteroid_field != null:
		asteroid_field.step(delta, _ship_sol, _sol_to_world, _zone_kind == Zone.FLIGHT and not ship.docked and not hail_open and not _pause_open)
	if _zone_kind != Zone.AWAY and not hail_open and not _pause_open:
		combat.step(delta)
		_step_customs_scan(delta)
		_step_beowulf_mayday(delta)
		_step_encounters(delta)
	_step_radio_chatter(delta)

	# 2. Update station clearance & autopilot target in current render coords
	ship.station_clearance_m = _compute_station_clearance(station_ext.to_station(ship.global_position))
	_update_cruise_target()

	# 3. Wrap space dust relative to ship velocity (capped below Nyquist limit to prevent backwards aliasing)
	if _dust_mmi != null and _dust_mmi.multimesh != null:
		var mm := _dust_mmi.multimesh
		var true_spd := ship.linear_velocity.length()
		var dir := ship.linear_velocity / true_spd if true_spd > 0.5 else -ship.global_transform.basis.z
		# Compress supercruise advection logarithmically so particles always stream past from ahead, never backwards
		var vis_spd := true_spd if true_spd <= 180.0 else minf(DUST_MAX_VISUAL_SPEED, 180.0 + 48.0 * log(1.0 + (true_spd - 180.0) / 180.0))
		var dust_vel := dir * vis_spd
		var streak := 0.25 if true_spd <= 0.5 else (1.0 + clampf(log(1.0 + true_spd / 80.0) * 6.5, 0.0, 34.0))
		var dust_up := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
		# scaled_local stretches along local Z (velocity direction), not world Z
		var dust_basis := Basis.looking_at(dir, dust_up).scaled_local(Vector3(1.0, 1.0, streak))
		for i in DUST_COUNT:
			var p := _dust_positions[i] - dust_vel * delta
			p.x = fposmod(p.x + DUST_HALF, DUST_HALF * 2.0) - DUST_HALF
			p.y = fposmod(p.y + DUST_HALF, DUST_HALF * 2.0) - DUST_HALF
			p.z = fposmod(p.z + DUST_HALF, DUST_HALF * 2.0) - DUST_HALF
			_dust_positions[i] = p
			mm.set_instance_transform(i, Transform3D(dust_basis, p))


func _step_radio_chatter(delta: float) -> void:
	if _zone_kind != Zone.FLIGHT or walking_interior or _pause_open or _galaxy_map_open or _ship_log_open or _jumping:
		return
	if _hail_ui != null and _hail_ui.is_open:
		return
	if _radio_chatter == null:
		_radio_chatter = RadioChatterRef.new()
		_radio_chatter.name = "RadioChatter"
		add_child(_radio_chatter)
		_radio_chatter.chatter_received.connect(func(sender: String, line: String) -> void:
			if _toast_timer <= 0.0:
				_show_toast("%s: %s" % [sender, line], 4.2, ""))
	var ctx := "space"
	if ship.autopilot == HeroShip.AutopilotMode.APPROACH_DOCK:
		ctx = "autodock"
	elif _has_station and _station_rel().length() <= 35000.0:
		ctx = "station"
	_radio_chatter.step(delta, ctx)


func _step_encounters(delta: float) -> void:
	if _zone_kind != Zone.FLIGHT or ship.docked or walking_interior or _pause_open or _galaxy_map_open or _ship_log_open or _jumping:
		return
	if ship.autopilot != HeroShip.AutopilotMode.MANUAL:
		return
	if _hail_ui != null and _hail_ui.is_open:
		return
	if not combat.hostiles.is_empty():
		return
	if _has_station and _station_rel().length() < 16000.0:
		return
	_encounter_cd -= delta
	if _encounter_cd <= 0.0:
		_encounter_cd = randf_range(80.0, 125.0)
		trigger_encounter("")


## Trigger a Star Trek / Freelancer subspace hail encounter (random or forced_kind).
func trigger_encounter(forced_kind: String = "") -> void:
	if _hail_ui == null:
		_hail_ui = HailUI.new()
		_hail_ui.name = "HailUI"
		add_child(_hail_ui)
		_hail_ui.choice_picked.connect(_on_hail_choice_picked)
	if _encounter_rng.seed == 0:
		_encounter_rng.randomize()
	_active_encounter = Encounters.roll_encounter(GameState.current_system, GameState.total_cargo(), _encounter_rng, forced_kind)
	ship.pilot_active = false
	Sfx.play("hail", -5.0, 1.0)
	_hail_ui.open(_active_encounter)


func _on_hail_choice_picked(idx: int) -> void:
	ship.pilot_active = not walking_interior and not _pause_open
	if _active_encounter.is_empty():
		return
	if String(_active_encounter.get("kind", "")) == BeowulfMaydayQuestRef.QUEST_ID:
		_active_encounter.clear()
		GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_BEACON_ACTIVE)
		_ensure_beowulf_beacon_waypoint(idx == 0)
		if idx == 0:
			_show_toast("BEOWULF DISTRESS BEACON LOCKED — [O] SUPERCRUISE TO INVESTIGATE", 5.5, "chime")
		else:
			_show_toast("BEOWULF BEACON LOGGED — PRESS [I] MISSION LOG OR [B] TO SELECT ANYTIME", 5.5, "chime")
		return
	if String(_active_encounter.get("kind", "")) == BeowulfMaydayQuestRef.PHASE2_QUEST_ID:
		_active_encounter.clear()
		if idx == 0:
			_on_quest_plot_system(BeowulfMaydayQuestRef.PHASE2_SYSTEM)
		else:
			_show_toast("PHASE 2 LEAD LOGGED — PRESS [I] MISSION LOG TO PLOT ROUTE ANYTIME", 5.0, "chime")
		return
	if String(_active_encounter.get("kind", "")) == BeowulfMaydayQuestRef.PHASE2_QUEST_ID + "_debrief":
		_active_encounter.clear()
		_show_toast("UFO TELEMETRY ARCHIVED — SUBSECTOR OPEN FOR EXPLORATION", 5.0, "chime")
		return
	var res := Encounters.resolve_choice(_active_encounter, idx, GameState)
	_active_encounter.clear()
	var msg := String(res.get("toast", ""))
	if msg != "":
		_show_toast(msg, 4.5, String(res.get("tone", "")))
	var hostiles_n := int(res.get("spawn_hostiles", 0))
	if hostiles_n > 0:
		combat.spawn_arrival_patrol(hostiles_n)
	var salvage: Array = res.get("spawn_salvage", [])
	if not salvage.is_empty() and asteroid_field != null:
		var fwd := -ship.global_transform.basis.z
		for i in salvage.size():
			var off := fwd * (320.0 + float(i) * 45.0) + Vector3(randf_range(-60.0, 60.0), randf_range(-30.0, 30.0), 0.0)
			asteroid_field.spawn_chunk(_ship_sol.plus(_sol_to_world.inverse() * off), String(salvage[i]), Vector3.ZERO)


# --- Quest Log UI & Re-Targeting ---------------------------------------------------------------------------------

func _open_quest_log() -> void:
	if _quest_log_open:
		return
	if _quest_log_ui == null:
		_quest_log_ui = QuestLogUIRef.new()
		_quest_log_ui.name = "QuestLogUI"
		add_child(_quest_log_ui)
		_quest_log_ui.closed.connect(_on_quest_log_closed)
		_quest_log_ui.target_waypoint_requested.connect(_on_quest_target_waypoint)
		_quest_log_ui.plot_system_requested.connect(_on_quest_plot_system)
	_quest_log_open = true
	ship.pilot_active = false
	if walking_interior and walk_player != null:
		walk_player.set_physics_process(false)
		walk_player.set_process_unhandled_input(false)
	_quest_log_ui.open()


func _close_quest_log() -> void:
	if _quest_log_ui != null and _quest_log_ui.is_open:
		_quest_log_ui.close()
	else:
		_on_quest_log_closed()


func _on_quest_log_closed() -> void:
	_quest_log_open = false
	if _zone_kind == Zone.FLIGHT:
		ship.pilot_active = not walking_interior and not _pause_open and not _galaxy_map_open
		if walking_interior and walk_player != null:
			walk_player.set_physics_process(true)
			walk_player.set_process_unhandled_input(true)
			if DisplayServer.get_name() != "headless":
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_quest_target_waypoint(wp_label: String) -> void:
	var needle := wp_label.to_upper()
	for i in waypoints.size():
		var wname := String(waypoints[i].get("name", "")).to_upper()
		if wname == needle or wname.contains(needle):
			active_wp_idx = i
			_show_toast("NAV TARGET LOCKED: %s — [O] SUPERCRUISE" % String(waypoints[i].get("name", wp_label)).to_upper(), 4.5, "chime")
			return
	_show_toast("WAYPOINT NOT IN CURRENT SYSTEM: %s" % wp_label.to_upper(), 3.5, "warn")


func _on_quest_plot_system(dest_system: String) -> void:
	if dest_system == "" or dest_system == GameState.current_system:
		return
	var route := GalaxyNetwork.find_route(GameState.current_system, dest_system)
	var hops: Array = route.get("hops", [])
	var hop_strings: Array[String] = []
	for h in hops:
		hop_strings.append(String(h))
	if hop_strings.size() >= 2:
		GameState.plotted_route = hop_strings
		GameState.jump_destination = hop_strings[1]
		_show_toast("ROUTE PLOTTED -> %s (%d HOP) — PRESS [J] TO JUMP" % [
			StarSystems.system_label(dest_system).to_upper(), hop_strings.size() - 1], 5.5, "chime")
	else:
		GameState.plotted_route = [GameState.current_system, dest_system]
		GameState.jump_destination = dest_system
		_show_toast("DIRECT FSD JUMP LOCKED -> %s — PRESS [J] TO JUMP" % StarSystems.system_label(dest_system).to_upper(), 5.5, "chime")


# --- Beowulf Mayday Quest & Zone.AWAY ----------------------------------------------------------------------------

func _step_beowulf_mayday(delta: float) -> void:
	# Phase 2: Abandoned Listening Outpost in Barnard's Star
	if GameState.current_system == BeowulfMaydayQuestRef.PHASE2_SYSTEM:
		var p2 := GameState.quest_stage(BeowulfMaydayQuestRef.PHASE2_QUEST_ID)
		if p2 == BeowulfMaydayQuestRef.PHASE2_TRAVEL or p2 == BeowulfMaydayQuestRef.PHASE2_AT_OUTPOST:
			if _phase2_outpost_sol == null:
				_ensure_phase2_outpost_waypoint(true)
			if p2 == BeowulfMaydayQuestRef.PHASE2_AT_OUTPOST and _zone_kind == Zone.FLIGHT:
				GameState.set_quest_stage(BeowulfMaydayQuestRef.PHASE2_QUEST_ID, BeowulfMaydayQuestRef.PHASE2_TRAVEL)
		return
	if GameState.current_system != StarSystems.HOME:
		return
	var stage := GameState.quest_stage(BeowulfMaydayQuestRef.QUEST_ID)
	if stage == BeowulfMaydayQuestRef.STAGE_COMPLETED:
		return

	if _beowulf_wreck != null and is_instance_valid(_beowulf_wreck) and _beowulf_beacon_sol != null:
		_beowulf_wreck.position = _sol_to_world * _beowulf_beacon_sol.minus(_ship_sol)
		_beowulf_wreck.rotate_y(delta * 0.04)

	if _zone_kind != Zone.FLIGHT or ship.docked or walking_interior or _pause_open or _galaxy_map_open or _ship_log_open or _jumping:
		return

	if stage == BeowulfMaydayQuestRef.STAGE_NOT_STARTED:
		if DisplayServer.get_name() == "headless":
			return
		if ship.departing or ship.autopilot != HeroShip.AutopilotMode.MANUAL or not combat.hostiles.is_empty():
			return
		if _hail_ui != null and _hail_ui.is_open:
			return
		_beowulf_hail_delay -= delta
		if _beowulf_hail_delay <= 0.0:
			_open_beowulf_distress_hail()
		return

	if _beowulf_beacon_sol == null:
		_ensure_beowulf_beacon_waypoint(false)

	var dist := _ship_sol.minus(_beowulf_beacon_sol).length() if _beowulf_beacon_sol != null else INF
	if stage == BeowulfMaydayQuestRef.STAGE_BOARDED:
		GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_READY_TO_BOARD)
		stage = BeowulfMaydayQuestRef.STAGE_READY_TO_BOARD
	if stage == BeowulfMaydayQuestRef.STAGE_BEACON_ACTIVE and dist <= BeowulfMaydayQuestRef.ENCOUNTER_SPAWN_RANGE_M:
		_spawn_beowulf_wreck_and_saucer()
	elif stage == BeowulfMaydayQuestRef.STAGE_SAUCER_CONTACT:
		if _beowulf_saucer == null or not is_instance_valid(_beowulf_saucer):
			if dist > BeowulfMaydayQuestRef.ENCOUNTER_SPAWN_RANGE_M:
				GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_BEACON_ACTIVE)
			else:
				if _beowulf_wreck == null or not is_instance_valid(_beowulf_wreck):
					_spawn_beowulf_wreck_only()
				_on_beowulf_saucer_ghosted()
		elif _beowulf_wreck == null or not is_instance_valid(_beowulf_wreck):
			_spawn_beowulf_wreck_only()
	elif stage == BeowulfMaydayQuestRef.STAGE_READY_TO_BOARD:
		if _beowulf_wreck == null or not is_instance_valid(_beowulf_wreck):
			_spawn_beowulf_wreck_only()


func _open_beowulf_distress_hail() -> void:
	if _hail_ui == null:
		_hail_ui = HailUI.new()
		_hail_ui.name = "HailUI"
		add_child(_hail_ui)
		_hail_ui.choice_picked.connect(_on_hail_choice_picked)
	_active_encounter = BeowulfMaydayQuestRef.build_distress_hail(GameState.commander_name)
	ship.pilot_active = false
	Sfx.play("hail", -5.0, 1.0)
	_hail_ui.open(_active_encounter)


## Station origin in system coordinates (64-bit Vec3D), in orbit above its host body.
func _station_sol_pos() -> Vec3D:
	return _station_host_sol_pos().plus(_sol_to_world.transposed() * -_station_host_sector_pos())


func _ensure_beowulf_beacon_waypoint(select_it: bool = false) -> void:
	if _beowulf_beacon_sol == null:
		_beowulf_beacon_sol = _station_sol_pos().plus(_sol_to_world.transposed() * BeowulfMaydayQuestRef.BEACON_OFFSET_M)
	var existing_idx := -1
	for i in waypoints.size():
		if waypoints[i].has("quest_sol"):
			waypoints[i]["quest_sol"] = _beowulf_beacon_sol
			existing_idx = i
			break
	if existing_idx == -1:
		waypoints.append({
			"name": "BEOWULF DISTRESS BEACON",
			"short": "BEOWULF",
			"quest_sol": _beowulf_beacon_sol,
			"is_dock": false,
		})
		_buoy_nodes.append(null)
		existing_idx = waypoints.size() - 1
	if select_it:
		active_wp_idx = existing_idx


func _spawn_beowulf_wreck_only() -> void:
	if _beowulf_wreck != null and is_instance_valid(_beowulf_wreck):
		return
	var res := ShipFile.load_path("res://ships/beowulf.ship")
	var hull: Dictionary = res.get("hull", {})
	if hull.is_empty():
		return
	_beowulf_wreck = ShipHullMesher.build_ship_node(hull, {"include_interior": false})
	if _beowulf_wreck != null:
		_beowulf_wreck.name = "AdriftBeowulfWreck"
		_beowulf_wreck.position = _sol_to_world * _beowulf_beacon_sol.minus(_ship_sol)
		add_child(_beowulf_wreck)


func _spawn_beowulf_wreck_and_saucer() -> void:
	_spawn_beowulf_wreck_only()
	GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_SAUCER_CONTACT)
	var ufo_arch := "ufo_bell" if ShipArchetypes.REGISTRY.has("ufo_bell") else "saucer"
	var wreck_rel_w := _sol_to_world * _beowulf_beacon_sol.minus(_ship_sol)
	var anchor_cm := combat._here.plus(wreck_rel_w)
	var s_pos := anchor_cm.plus(Vector3(160.0, 65.0, -180.0))
	_beowulf_saucer = combat.spawn_saucer_at_sol(s_pos, 717, ufo_arch)
	if _beowulf_saucer != null:
		_beowulf_saucer.configure_ghost(anchor_cm)
		_beowulf_saucer.ghosted_out.connect(_on_beowulf_saucer_ghosted)
		combat.target = _beowulf_saucer
	_show_toast("UNIDENTIFIED SAUCER DETECTED OVER ADRIFT BEOWULF!", 5.0, "warn")


func _on_beowulf_saucer_ghosted() -> void:
	if _beowulf_saucer != null and is_instance_valid(_beowulf_saucer):
		combat.despawn_saucer(_beowulf_saucer, true)
	_beowulf_saucer = null
	GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_READY_TO_BOARD)
	_show_toast("SAUCER FLASHED TO HYPERSPACE — CLOSE WITHIN 280M & PRESS [ENTER] OR [F] TO BOARD", 6.0, "chime")


func _can_board_beowulf() -> bool:
	if _zone_kind != Zone.FLIGHT or ship.docked or _beowulf_beacon_sol == null:
		return false
	if GameState.quest_stage(BeowulfMaydayQuestRef.QUEST_ID) != BeowulfMaydayQuestRef.STAGE_READY_TO_BOARD:
		return false
	return _ship_sol.minus(_beowulf_beacon_sol).length() <= BeowulfMaydayQuestRef.BOARDING_RANGE_M


func _ensure_phase2_outpost_waypoint(select_it: bool = false) -> void:
	if _phase2_outpost_sol == null:
		_phase2_outpost_sol = _station_sol_pos().plus(_sol_to_world.transposed() * BeowulfMaydayQuestRef.OUTPOST_BEACON_OFFSET_M)
	var existing_idx := -1
	for i in waypoints.size():
		if waypoints[i].has("phase2_sol"):
			waypoints[i]["quest_sol"] = _phase2_outpost_sol
			existing_idx = i
			break
	if existing_idx == -1:
		waypoints.append({
			"name": BeowulfMaydayQuestRef.PHASE2_WAYPOINT_LABEL,
			"short": "OUTPOST",
			"quest_sol": _phase2_outpost_sol,
			"phase2_sol": true,
			"is_dock": false,
		})
		_buoy_nodes.append(null)
		existing_idx = waypoints.size() - 1
	if select_it:
		active_wp_idx = existing_idx


func _remove_phase2_outpost_waypoint() -> void:
	for i in range(waypoints.size() - 1, -1, -1):
		if waypoints[i].has("phase2_sol"):
			waypoints.remove_at(i)
			if i < _buoy_nodes.size():
				_buoy_nodes.remove_at(i)
			if active_wp_idx >= waypoints.size():
				active_wp_idx = maxi(0, waypoints.size() - 1)
	_phase2_outpost_sol = null


func _can_descend_phase2_outpost() -> bool:
	if _zone_kind != Zone.FLIGHT or ship.docked or walking_interior or _phase2_outpost_sol == null:
		return false
	if GameState.current_system != BeowulfMaydayQuestRef.PHASE2_SYSTEM:
		return false
	var p2 := GameState.quest_stage(BeowulfMaydayQuestRef.PHASE2_QUEST_ID)
	if p2 != BeowulfMaydayQuestRef.PHASE2_TRAVEL and p2 != BeowulfMaydayQuestRef.PHASE2_AT_OUTPOST:
		return false
	return _ship_sol.minus(_phase2_outpost_sol).length() <= BeowulfMaydayQuestRef.OUTPOST_DESCENT_RANGE_M


func _enter_away_zone_outpost() -> void:
	if _zone_busy:
		return
	_zone_busy = true
	var started := SceneFade.fade_then(get_tree(),
		func() -> void: _perform_enter_outpost_away(),
		func() -> void: _zone_busy = false)
	if not started:
		_perform_enter_outpost_away()
		_zone_busy = false


func _perform_enter_outpost_away() -> void:
	if _away_zone != null and is_instance_valid(_away_zone) and _away_zone.mission_kind != "outpost":
		_away_zone.queue_free()
		_away_zone = null
	if _away_zone == null or not is_instance_valid(_away_zone):
		_away_zone = AwayZoneRef.new()
		_away_zone.name = "AwayZone"
		_away_zone.position = AWAY_ZONE_OFFSET
		add_child(_away_zone)
		_away_zone.return_to_flight_requested.connect(_on_away_return_to_flight)
		var roster: Array[Dictionary] = GameState.crew_roster.duplicate(true)
		if roster.is_empty():
			roster.append(BeowulfMaydayQuestRef.build_ensign_member(GameState.commander_name))
		_away_zone.load_outpost_mission(
			BeowulfMaydayQuestRef.phase2_outpost_manifest(),
			walk_player,
			roster,
			1 << ROOM_BODY_BIT,
			true,
			true
		)
		_isolate_room_node(_away_zone, _away_zone)
	GameState.set_quest_stage(BeowulfMaydayQuestRef.PHASE2_QUEST_ID, BeowulfMaydayQuestRef.PHASE2_AT_OUTPOST)
	ship.pilot_active = false
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	ship.gear = HeroShip.FlightGear.IMPULSE
	ship.linear_velocity = Vector3.ZERO
	ship.angular_vel_local = Vector3.ZERO
	walk_player.ladder_count = 0
	walk_player.velocity = Vector3.ZERO
	walk_player.visible = true
	walk_player.jump_enabled = false
	walk_collider.disabled = false
	walk_player.set_physics_process(true)
	walk_player.set_process_unhandled_input(true)
	_activate_zone(Zone.AWAY)
	if _away_zone.combat != null and _away_zone.combat.player_hp <= 0.0:
		_away_zone.retry_mission()
	else:
		_away_zone.enter_zone()


func _open_phase2_hail(payload: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _hail_ui == null:
		_hail_ui = HailUI.new()
		_hail_ui.name = "HailUI"
		add_child(_hail_ui)
		_hail_ui.choice_picked.connect(_on_hail_choice_picked)
	_active_encounter = payload
	ship.pilot_active = false
	Sfx.play("hail", -5.0, 1.0)
	_hail_ui.open(_active_encounter)


func _enter_away_zone_beowulf() -> void:
	if _zone_busy:
		return
	_zone_busy = true
	var started := SceneFade.fade_then(get_tree(),
		func() -> void: _perform_enter_beowulf_away(),
		func() -> void: _zone_busy = false)
	if not started:
		_perform_enter_beowulf_away()
		_zone_busy = false


func _perform_enter_beowulf_away() -> void:
	if _away_zone == null or not is_instance_valid(_away_zone):
		_away_zone = AwayZoneRef.new()
		_away_zone.name = "AwayZone"
		_away_zone.position = AWAY_ZONE_OFFSET
		add_child(_away_zone)
		_away_zone.return_to_flight_requested.connect(_on_away_return_to_flight)
		var res := ShipFile.load_path("res://ships/beowulf.ship")
		var hull: Dictionary = res.get("hull", {})
		var roster: Array[Dictionary] = GameState.crew_roster.duplicate(true)
		if roster.is_empty():
			roster.append(BeowulfMaydayQuestRef.build_ensign_member(GameState.commander_name))
		_away_zone.load_ship_mission(
			hull,
			BeowulfMaydayQuestRef.boarding_manifest(),
			walk_player,
			roster,
			1 << ROOM_BODY_BIT,
			true,
			true
		)
		_isolate_room_node(_away_zone, _away_zone)
	GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_BOARDED)
	ship.pilot_active = false
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	ship.gear = HeroShip.FlightGear.IMPULSE
	ship.linear_velocity = Vector3.ZERO
	ship.angular_vel_local = Vector3.ZERO
	walk_player.ladder_count = 0
	walk_player.velocity = Vector3.ZERO
	walk_player.visible = true
	walk_player.jump_enabled = false
	walk_collider.disabled = false
	walk_player.set_physics_process(true)
	walk_player.set_process_unhandled_input(true)
	_activate_zone(Zone.AWAY)
	if _away_zone.combat != null and _away_zone.combat.player_hp <= 0.0:
		_away_zone.retry_mission()
	else:
		_away_zone.enter_zone()


func _on_away_return_to_flight(summary: Dictionary) -> void:
	if _zone_busy:
		return
	_zone_busy = true
	var started := SceneFade.fade_then(get_tree(),
		func() -> void: _perform_return_from_away(summary),
		func() -> void: _zone_busy = false)
	if not started:
		_perform_return_from_away(summary)
		_zone_busy = false


func _remove_beowulf_beacon_waypoint() -> void:
	for i in range(waypoints.size() - 1, -1, -1):
		if waypoints[i].has("quest_sol"):
			waypoints.remove_at(i)
			if i < _buoy_nodes.size():
				_buoy_nodes.remove_at(i)
			if active_wp_idx >= waypoints.size():
				active_wp_idx = maxi(0, waypoints.size() - 1)
	_beowulf_beacon_sol = null


func _perform_return_from_away(summary: Dictionary) -> void:
	var mkind := String(summary.get("mission_kind", "ship"))
	if mkind == "outpost":
		var p2_done := bool(summary.get("outpost_data_logged", false))
		var p2_bonus := bool(summary.get("outpost_bonus_logged", false))
		if p2_done:
			GameState.set_quest_stage(BeowulfMaydayQuestRef.PHASE2_QUEST_ID, BeowulfMaydayQuestRef.PHASE2_COMPLETED)
			GameState.set_quest_flag(BeowulfMaydayQuestRef.PHASE2_QUEST_ID, "phase2_ufo_data", true)
			var reward := 1800 + (450 if p2_bonus else 0)
			GameState.credits += reward
			GameState.adjust_faction_rep("TERRAN", 15)
			GameState.adjust_faction_rep("ERANI", 12)
			_remove_phase2_outpost_waypoint()
			_show_toast("UFO TELEMETRY VERIFIED: +%s CR BOUNTY CREDITED!" % SpaceUI.format_int(reward), 6.0, "chime")
		else:
			GameState.set_quest_stage(BeowulfMaydayQuestRef.PHASE2_QUEST_ID, BeowulfMaydayQuestRef.PHASE2_TRAVEL)
			_show_toast("RETURNED TO ORBIT — OUTPOST REMAINS AVAILABLE", 4.0)
		if _away_zone != null and is_instance_valid(_away_zone):
			_away_zone.set_active(false)
			if p2_done:
				_away_zone.queue_free()
				_away_zone = null
		walk_player.visible = false
		walk_player.velocity = Vector3.ZERO
		walk_player.ladder_count = 0
		walk_player.jump_enabled = true
		walk_collider.disabled = true
		walk_player.set_physics_process(false)
		_activate_zone(Zone.FLIGHT)
		ship.pilot_active = not _pause_open
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if p2_done:
			_open_phase2_hail(BeowulfMaydayQuestRef.build_phase2_debrief_hail(GameState.commander_name, p2_bonus))
		return

	if bool(summary.get("telemetry_logged", false)):
		GameState.set_quest_flag(BeowulfMaydayQuestRef.QUEST_ID, "saucer_telemetry", true)
	var completed := bool(summary.get("captain_rescued", false))
	if completed:
		GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_COMPLETED)
		if GameState.quest_stage(BeowulfMaydayQuestRef.PHASE2_QUEST_ID) == BeowulfMaydayQuestRef.PHASE2_NOT_STARTED:
			GameState.set_quest_stage(BeowulfMaydayQuestRef.PHASE2_QUEST_ID, BeowulfMaydayQuestRef.PHASE2_TRAVEL)
		GameState.claim_salvage_hull("beowulf")
		if bool(summary.get("captain_recruited", false)):
			GameState.set_quest_flag(BeowulfMaydayQuestRef.QUEST_ID, "captain_recruited", true)
			GameState.recruit_crew_member(BeowulfMaydayQuestRef.build_capt_sato_member())
		if ship.sync_hull_model("beowulf", true):
			if combat != null:
				combat.sync_turret_mounts()
			if ship.cockpit_holo != null:
				ship.cockpit_holo.setup_viewscreen(ship, _live_env)
		if habitat != null and habitat.has_method("sync_parked_ship_hull"):
			habitat.sync_parked_ship_hull("beowulf")
		if _beowulf_wreck != null and is_instance_valid(_beowulf_wreck):
			_beowulf_wreck.queue_free()
			_beowulf_wreck = null
		_remove_beowulf_beacon_waypoint()
		active_wp_idx = 0
		_show_toast("COMMAND TRANSFERRED: BEOWULF — PHASE 2 LEAD UNLOCKED [I] MISSION LOG", 6.5, "chime")
	else:
		GameState.set_quest_stage(BeowulfMaydayQuestRef.QUEST_ID, BeowulfMaydayQuestRef.STAGE_READY_TO_BOARD)
		_show_toast("RETURNED TO SHUTTLE — BEOWULF REMAINS IN RANGE", 4.0)

	if _away_zone != null and is_instance_valid(_away_zone):
		_away_zone.set_active(false)
		if completed:
			_away_zone.queue_free()
			_away_zone = null
	walk_player.visible = false
	walk_player.velocity = Vector3.ZERO
	walk_player.ladder_count = 0
	walk_player.jump_enabled = true
	walk_collider.disabled = true
	walk_player.set_physics_process(false)
	_activate_zone(Zone.FLIGHT)
	ship.pilot_active = not _pause_open
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if completed:
		_open_phase2_hail(BeowulfMaydayQuestRef.build_phase2_lead_hail(GameState.commander_name))


func _step_customs_scan(delta: float) -> void:
	if not _has_station or _zone_kind != Zone.FLIGHT or ship.docked:
		_customs_scan_t = 0.0
		_customs_scan_dur = 0.0
		if ship.docked:
			_customs_scanned_this_approach = false
		return
	var params := Crime.scan_params(GameState.current_system)
	var range_m := float(params["range_m"])
	var chance := float(params["chance"])
	if range_m <= 0.0 or chance <= 0.0:
		_customs_scan_t = 0.0
		return
	var dist := _station_rel().length()
	if dist > range_m * 1.5:
		_customs_scanned_this_approach = false
		_customs_scan_t = 0.0
		_customs_scan_dur = 0.0
		return
	var silent_cool := combat != null and combat.has_method("is_silent_cool") and bool(combat.call("is_silent_cool"))
	if _customs_scan_dur > 0.0:
		if silent_cool or dist > range_m * 1.3:
			_customs_scan_t = 0.0
			_customs_scan_dur = 0.0
			_show_toast("CUSTOMS SCAN BROKEN — SIGNATURE LOST", 2.5, "chime")
			return
		_customs_scan_t += delta
		if _customs_scan_t >= _customs_scan_dur:
			_customs_scan_t = 0.0
			_customs_scan_dur = 0.0
			var illegal := Crime.contraband_in_hold(GameState.current_system, GameState.cargo)
			if illegal.is_empty():
				_show_toast("CUSTOMS SCAN COMPLETE — MANIFEST CLEAR", 3.0)
			else:
				var fine := Crime.compute_fine(GameState.current_system, illegal, GameState.market_day)
				var fac := String(GalaxyNetwork.system_info(GameState.current_system).get("faction", "TERRAN"))
				GameState.add_fine(fac, fine)
				GameState.adjust_faction_rep(fac, -8)
				Sfx.play("warn", -3.0, 0.9)
				_show_toast("CONTRABAND DETECTED — FINED %d CR (%s)" % [fine, fac], 5.0, "warn")
		return
	if not _customs_scanned_this_approach and not silent_cool and not ship.departing and dist <= range_m:
		_customs_scanned_this_approach = true
		if randf() <= chance:
			_customs_scan_dur = float(params["duration_s"])
			_customs_scan_t = 0.0
			Sfx.play("scan_warn", -4.0, 1.0)
			_show_toast("CUSTOMS SCAN DETECTED — %dS (DOCK, BOOST AWAY, OR HEAT SINK [0])" % roundi(_customs_scan_dur), 4.0, "warn")


func _resolve_collision() -> void:
	var to_sta := station_ext.global_transform.basis.orthonormalized().inverse()
	var hit := station_ext.flight_volume.resolve(
		station_ext.to_station(ship.global_position),
		to_sta * ship.global_transform.basis,
		to_sta * ship.linear_velocity,
		station_ext.drum_angle)
	if not bool(hit["hit"]):
		return
	sector_root.position -= to_sta.inverse() * (hit["push"] as Vector3)
	ship.linear_velocity = to_sta.inverse() * (hit["vel"] as Vector3)
	var impact := float(hit["impact"])
	if impact > 25.0:
		ship.autopilot = HeroShip.AutopilotMode.MANUAL
		if _collision_timer <= 0.0:
			_collision_timer = COLLISION_COOLDOWN_S
			var dmg := clampi(roundi(impact * 0.05), 2, 16)
			GameState.apply_hull_damage(dmg)
			HeroShipBuilder.sync_from_game_state(ship.ship_refs)
			Sfx.play("impact", -2.0, randf_range(0.9, 1.05))
			_show_toast("HULL COLLISION (-%d)" % dmg, 2.5, "warn")


func _compute_station_clearance(rel_pos: Vector3) -> float:
	var s := station_ext.station_scale
	var z_clamped := clampf(rel_pos.z, -160.0 * s, 168.0 * s)
	var dz := absf(rel_pos.z - z_clamped)
	var hull_r := 65.5 * s if absf(rel_pos.z) <= 10.5 * s else 42.5 * s
	var dr := maxf(0.0, Vector2(rel_pos.x, rel_pos.y).length() - hull_r)
	if rel_pos.z > 166.5 * s:
		dr = maxf(0.0, dr - 8000.0)  # the slot's approach is kept clear
	return sqrt(dr * dr + dz * dz)


## Fitted modules into the flight model: thrust against the laden mass now, and boost recharge from the
## distributor's engine rate (stock starter = 1.0 for both).
func _sync_ship_modules() -> void:
	if ship == null:
		return
	var st := GameState.ship_stats()
	ship.module_thrust = clampf(float(st["thrust_factor"]), 0.3, 1.8)
	var dist: Dictionary = st.get("dist", {})
	var eng_rate := float(dist.get("eng_rate", STOCK_ENG_RATE))
	ship.boost_recharge_k = ship.pips.boost_recharge_mult(eng_rate) if ship.pips != null else clampf(eng_rate / STOCK_ENG_RATE, 0.5, 2.5)


const STOCK_ENG_RATE := 1.2  # a 1E power distributor's engine rate


func _process(delta: float) -> void:
	# Animate ambient fleet traffic along orbital rings (including nav strobes & Epstein plumes)
	var t_now := Time.get_ticks_msec() * 0.001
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
		var s_node := tr.get("ship_node", null) as Node3D
		if s_node != null:
			ShipCreatorCatalog.animate_ship_details(s_node, t_now + float(tr.get("phase", 0.0)), float(tr.get("throttle", 0.6)))

	_update_solar(delta)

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
	var target_world := _waypoint_world(active_wp_idx)
	var target_name := String(wp["name"])
	var target_short := String(wp["short"])
	if bool(wp.get("is_dock", false)):
		var nav := _dock_nav_name()
		target_name = nav[0]
		target_short = nav[1]
	var target_dist := target_world.length()
	var st_dist := _station_rel().length()
	var dock_world := _dock_nav_point()
	var dock_dist := dock_world.length()

	# Top-Left
	_lbl_sector.text = _sector_label()
	if _has_station:
		_lbl_dist_pill.text = SpaceUI.format_dist(st_dist)
	else:
		_lbl_dist_pill.text = "%.2f LY" % StarSystems.distance_ly(_stars, String(_solar.system["name"]), StarSystems.HOME)
	_lbl_creds.text = "%s CR" % SpaceUI.format_int(GameState.credits)
	_lbl_cargo.text = "CARGO %d/%dT" % [GameState.total_cargo(), GameState.cargo_cap]
	var rp := GameState.rank_progress()
	if String(rp["next"]) == "":
		_lbl_rank.text = "RANK %s" % String(rp["rank"])
	else:
		_lbl_rank.text = "RANK %s  ›  %s IN %d PTS" % [String(rp["rank"]), String(rp["next"]), int(rp["need"]) - int(rp["score"])]
	_bar_rank.value = float(rp["ratio"])
	var next_hop := GameState.next_route_hop()
	if next_hop != "":
		var rem_hops := GameState.plotted_route.size() - 1
		var dest_lbl := StarSystems.system_label(GameState.plotted_route[-1]).to_upper()
		_lbl_route.text = "ROUTE (%d): NEXT %s -> %s  [M]" % [rem_hops, StarSystems.system_label(next_hop).to_upper(), dest_lbl]
	else:
		_lbl_route.text = "COURSE: %s  [M] MAP" % GameState.selected_star.to_upper()

	# Top-Center Target Strip & Guide Chevron
	var badge_sb := _badge_panel.get_theme_stylebox("panel") as StyleBoxFlat
	var mode_txt := ship.get_autopilot_label() if not walking_interior else ("ZERO-G" if walk_player.zero_g_active else "WALK 1G")
	badge_sb.bg_color = ship.get_gear_color() if not walking_interior else SpaceUI.COL_SILVER
	_badge_label.text = mode_txt
	_lbl_target_main.text = target_name
	var closing_ms := 0.0
	if target_dist > 1.0:
		closing_ms = ship.linear_velocity.dot(target_world / target_dist)
	_lbl_target_sub.text = SpaceUI.format_speed(closing_ms, true)
	if target_dist > HeroShip.CRUISE_LONG_M:
		var eta := roundi(_cruise_eta())
		_lbl_target_sub.text += " · ETA %d:%02d" % [eta / 60, eta % 60]

	var inv_ship := ship.global_transform.basis.inverse()
	var local_t := inv_ship * target_world
	if ship.chair_frame:
		local_t = BridgeStation.to_chair(local_t)
	var az_angle := atan2(local_t.x, -local_t.z)
	var on_screen_ahead := local_t.z <= 0.0 and absf(az_angle) < 0.35 and not walking_interior
	_guide_arrow.visible = not on_screen_ahead
	if _guide_arrow.visible:
		_guide_arrow.set_data(az_angle, target_dist, target_short, local_t.z > 0.0)

	# Top-Right Systems Stack
	_bar_hull.set_value(GameState.hull_ratio())
	_bar_shld.set_value(GameState.shield_ratio())
	_bar_cap.set_value(ship.boost_capacitor)
	_bar_spool.set_value(ship.supercruise_spool, "LOCK" if ship.supercruise_spool >= 0.99 else ("%d%%" % roundi(ship.supercruise_spool * 100.0)))
	if _lbl_pips != null and ship.pips != null:
		_lbl_pips.text = ship.pips.summary()
	var cam_tag := "INT" if walking_interior else ("BRIDGE" if ship.use_cockpit_cam else "CHASE")
	var fa_tag := "FA:ON" if ship.flight_assist else "DRIFT"
	var aim_tag := "MOUSE" if ship.mouse_aim_enabled else "KEYS"
	var vid_tag := ps2_post.get_preset_label().to_upper().split(" ")[0] if ps2_post != null else "NATIVE"
	_lbl_flags.text = "%s · %s · %s · F3:%s" % [fa_tag, cam_tag, aim_tag, vid_tag]

	# Bottom-Left Radar (Ship-Local Coords)
	var radar_wps: Array = []
	var radar_idx := -1
	for wi in waypoints.size():
		var w: Dictionary = waypoints[wi]
		if _is_far_wp(w) and wi != active_wp_idx:
			continue  # only the planet being flown to
		if wi == active_wp_idx:
			radar_idx = radar_wps.size()
		radar_wps.append({
			"short": w["short"],
			"rel_pos": inv_ship * _waypoint_world(wi),
		})
	var station_rel := inv_ship * _station_rel()
	var station_axis_rel := inv_ship * Vector3.BACK
	var dock_rel := inv_ship * dock_world
	_radar.set_data(station_rel, station_axis_rel, 32800.0, 4200.0, dock_rel, radar_wps, radar_idx, 28000.0)

	# Bottom-Left Controls Bar
	if walking_interior:
		_lbl_controls.text = "WASD WALK · SHIFT SPRINT · G ZERO-G · CLICK LOOK\nE HELM / LOG · U RESUME FLIGHT · M GALAXY · ESC MOUSE"
	elif ship.docked:
		if WALKABLE_INTERIORS:
			_lbl_controls.text = "W LIFT OFF · L AUTO-LAUNCH · V VIEW · ALT LOOK\nE ENTER HANGAR · Y STATION MENU · F3 VIDEO"
		else:
			_lbl_controls.text = "E / Y STATION SERVICES · L AUTO-LAUNCH · W LIFT OFF\nV VIEW · ALT LOOK · F3 VIDEO"
	else:
		_lbl_controls.text = "W/S THRUST · ARROWS/RMB STEER · Z MOUSE-AIM · N/B TARGET · O CRUISE · L DOCK · M MAP"

	# Bottom-Right Speedo
	_speedo.set_data(
		ship.linear_velocity.length(),
		ship.get_max_gear_speed(),
		ship.get_gear_label(),
		ship.get_gear_color(),
		ship.boost_active,
		ship.supercruise_spool
	)

	ship.sun_dir_world = _sun_dir
	var hull_ratio := float(GameState.hull_hp) / maxf(1.0, float(GameState.hull_max))
	if _prev_shield_hp >= 0 and (GameState.shield_hp < _prev_shield_hp or GameState.hull_hp < _prev_hull_hp):
		var hit_uv := Vector2(randf_range(0.28, 0.72), randf_range(0.32, 0.68))
		ship.notify_damage(GameState.shield_hp < _prev_shield_hp, hull_ratio, hit_uv)
	elif ship.cockpit_rig != null and is_instance_valid(ship.cockpit_rig):
		ship.cockpit_rig.set_hull_ratio(hull_ratio)
	_prev_shield_hp = GameState.shield_hp
	_prev_hull_hp = GameState.hull_hp
	if ship.chair_frame:
		_update_scanner(inv_ship, _bridge.radar)
	var holo := ship.cockpit_holo
	if holo != null:
		# Starter Corvette: holograms on while flying from the seat in the cockpit view; the flat radar steps aside
		holo.want_on = _zone_kind == Zone.FLIGHT and not walking_interior and ship.use_cockpit_cam and ship.pilot_active
		_radar.visible = _zone_kind == Zone.FLIGHT and not walking_interior and not holo.want_on
		if holo.power > 0.0:
			_update_scanner(inv_ship, holo.radar)
			_update_cockpit_pages(holo, target_name, target_dist, closing_ms)

	_landing_hud.update_from(ship)

	# Center Tactical Flight Reticle
	if walking_interior:
		_reticle.visible = false
	else:
		var use_holo_reticle := holo != null and holo.viewscreen_enabled and holo.want_on and holo.power > 0.001 and holo.reticle != null and holo.nose_camera != null
		var marks: SpaceUI.FlightReticleOverlay = holo.reticle if use_holo_reticle else _reticle
		var active_cam: Camera3D = holo.nose_camera if use_holo_reticle else (_windows.outside_camera() if ship.chair_frame else (ship.cockpit_cam if ship.use_cockpit_cam else ship.chase_cam))
		_reticle.visible = not use_holo_reticle
		marks.set_flight_data(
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
		_show_prompt("E", "ENTER SUNKEN HANGAR  ·  [L] AUTO-LAUNCH  ·  [W] LIFT OFF")
	elif ship.autopilot == HeroShip.AutopilotMode.APPROACH_DOCK or ship.autopilot == HeroShip.AutopilotMode.LAUNCH:
		_show_prompt("L", "TAKE MANUAL CONTROL")
	elif ship.undock_t >= 0.0:
		_prompt_card.visible = false
	elif ship.departing:
		_show_prompt("L", "AUTO-LAUNCH TO OPEN SPACE")
	elif ship.near_pad() and ship.gear != HeroShip.FlightGear.DOCKING:
		_show_prompt("1", "DOCKING GEAR FOR LANDING ASSIST")
	elif ship.near_pad():
		_show_prompt("S", "EASE DOWN ONTO THE BERTH")
	elif _can_board_beowulf():
		_show_prompt("ENTER", "DOCK & BOARD FREE TRADER BEOWULF  ([F])")
	elif _can_descend_phase2_outpost():
		_show_prompt("ENTER", "DESCEND TO ABANDONED OUTPOST  ([F])")
	elif _uses_classic_dock() and station_ext.to_station(ship.global_position).length() <= CLASSIC_DOCK_RANGE_M:
		_show_prompt("L", "REQUEST DOCKING — %s" % GameState.station_name.to_upper())
	elif _uses_classic_dock():
		_prompt_card.visible = false
	elif ship.region != StationFlightVolume.Region.SPACE or dock_dist <= 30000.0:
		_show_prompt("L", "AUTO-DOCK — %s" % GameState.station_name.to_upper())
	else:
		_prompt_card.visible = false


## Contacts for a 3D scanner (the bridge's, or the Starter Corvette's cockpit one), in the pilot's axes.
func _update_scanner(inv_ship: Basis, scanner: HoloRadar) -> void:
	var list: Array[Dictionary] = []
	var add := func(world: Vector3, kind: String, col: Color, active: bool = false, label: String = "") -> void:
		list.append({"rel": BridgeStation.to_chair(inv_ship * world), "kind": kind, "color": col, "active": active, "label": label})
	for i in waypoints.size():
		var wp: Dictionary = waypoints[i]
		var dock := bool(wp.get("is_dock", false))
		var active := i == active_wp_idx
		if _is_far_wp(wp) and not active:
			continue
		var at := _waypoint_world(i)
		var tag := "%s  %s" % [_dock_nav_name()[1] if dock else String(wp["short"]), SpaceUI.format_dist(at.length())]
		var col := SpaceUI.COL_GREEN if dock else SpaceUI.COL_CYAN_HI
		add.call(at, "pad" if dock else "nav", SpaceUI.COL_AMBER_HI if active else col, active, tag)
	if ship.region == StationFlightVolume.Region.SPACE and _has_station:
		add.call(_station_rel(), "station", SpaceUI.COL_CORAL)
	for tr in _traffic_ships:
		var node := tr["node"] as Node3D
		if not _far and node != null and node.global_position.length() < HoloRadar.RANGE_M:
			var t_col := SpaceUI.COL_TEXT
			match String(tr.get("family", "coalition")):
				"seabird":
					t_col = SpaceUI.COL_CORAL
				"raptor":
					t_col = SpaceUI.COL_GREEN
			add.call(node.global_position, "ship", t_col)
	scanner.set_contacts(list)


## Readouts for the Starter Corvette's two cockpit holo panels.
func _update_cockpit_pages(holo: StarterCockpitHolo, target_name: String, target_dist: float, closing_ms: float) -> void:
	var nav := holo.nav_page
	var close_col := SpaceUI.COL_GREEN if closing_ms > 1.0 else (SpaceUI.COL_CORAL if closing_ms < -1.0 else SpaceUI.COL_TEXT)
	var rows: Array = [
		{"big": target_name.to_upper(), "col": SpaceUI.COL_AMBER_HI},
		{"k": "RANGE", "v": SpaceUI.format_dist(target_dist)},
		{"k": "CLOSING", "v": SpaceUI.format_speed(closing_ms, true), "col": close_col},
	]
	if target_dist > HeroShip.CRUISE_LONG_M:
		var eta := roundi(_cruise_eta())
		rows.append({"k": "ETA", "v": "%d:%02d" % [eta / 60, eta % 60]})
	rows.append({"gap": true})
	rows.append({"k": "GEAR", "v": ship.get_gear_label(), "col": ship.get_gear_color()})
	rows.append({"k": "AUTOPILOT", "v": ship.get_autopilot_label()})
	var hop := GameState.next_route_hop()
	if hop != "":
		rows.append({"k": "ROUTE", "v": "NEXT %s" % StarSystems.system_label(hop).to_upper(), "col": SpaceUI.COL_CYAN_HI})
	nav.rows = rows
	nav.footer = "N TARGET  B PLANETS  M GALAXY  K SYSTEM"

	var sp := holo.ship_page
	var hull := GameState.hull_ratio()
	var ramp_txt := "OPEN"
	var ramp_col := SpaceUI.COL_CYAN_HI
	if ship.stern_ramp != null:
		if ship.stern_ramp.is_sealed():
			ramp_txt = "SEALED"
			ramp_col = SpaceUI.COL_GREEN
		elif not ship.stern_ramp.is_open():
			ramp_txt = "CYCLING"
			ramp_col = SpaceUI.COL_AMBER_HI
	sp.rows = [
		{"k": "HULL", "bar": hull, "v": "%d%%" % roundi(hull * 100.0), "col": SpaceUI.COL_GREEN if hull > 0.5 else SpaceUI.COL_RED},
		{"k": "SHIELDS", "bar": GameState.shield_ratio(), "v": "%d%%" % roundi(GameState.shield_ratio() * 100.0), "col": SpaceUI.COL_CYAN},
		{"k": "BOOST", "bar": ship.boost_capacitor, "v": "%d%%" % roundi(ship.boost_capacitor * 100.0), "col": SpaceUI.COL_AMBER_HI},
		{"k": "FSD SPOOL", "bar": ship.supercruise_spool, "v": "%d%%" % roundi(ship.supercruise_spool * 100.0), "col": SpaceUI.COL_CYAN_HI},
		{"gap": true},
		{"k": "STERN RAMP", "v": ramp_txt, "col": ramp_col},
		{"k": "ASSIST", "v": "FA ON" if ship.flight_assist else "FA OFF", "col": SpaceUI.COL_TEXT if ship.flight_assist else SpaceUI.COL_CORAL},
		{"k": "CARGO", "v": "%d / %d T" % [GameState.total_cargo(), GameState.cargo_cap]},
	]
	sp.footer = "%s CR" % SpaceUI.format_int(GameState.credits)


func _show_prompt(key: String, text: String) -> void:
	_prompt_card.visible = true
	_lbl_prompt_key.text = key
	_lbl_prompt_text.text = text


func _sector_label() -> String:
	var station_name := GameState.station_name.to_upper()
	match ship.region:
		StationFlightVolume.Region.HABITAT, StationFlightVolume.Region.FUNNEL:
			return "INSIDE // %s" % station_name
		StationFlightVolume.Region.TUNNEL, StationFlightVolume.Region.SLOT:
			return "MAIL SLOT // %s" % station_name
	var near_name := ""
	var near_r := INF
	for e: Dictionary in _solar.bodies:
		var radii := float(e["dist"]) / float(e["r"])
		if radii < near_r:
			near_r = radii
			near_name = String(e["name"]).to_upper()
	var sys := String(_solar.system.get("label", "Sol")).to_upper()
	if asteroid_field != null:
		var az := asteroid_field.active_zone()
		if not az.is_empty():
			return "%s // %s" % [sys, String(az["short"])]
	for g: Dictionary in _gates.gates:
		if float(g["dist"]) < 50000.0:
			return "%s // %s GATE" % [sys, String(g["label"])]
	if _far:
		return "%s // %s" % [sys, near_name if near_r < 40.0 else "DEEP SPACE"]
	return "%s // %s" % [sys, station_name]
