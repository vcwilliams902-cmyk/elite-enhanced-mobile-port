class_name HeroShip
extends Node3D

## "Space Apartment" 6DoF Corvette Flight Controller.
## HeroShip stays anchored at (0,0,0) in render space while SpacePlayground shifts
## SectorRoot opposite to linear_velocity, preventing precision jitter at any range.

enum FlightGear { DOCKING, IMPULSE, SUPERCRUISE }
enum AutopilotMode { MANUAL, ORBITAL_CRUISE, APPROACH_DOCK, LAUNCH }

signal view_changed  # cockpit or chase view picked with the V key
signal notice(text: String)  # something the pilot should be told

const BASE_CHASE_FOV := 68.0
const BASE_COCKPIT_FOV := 74.0
const STARTER_SHIP_FILE := "res://ships/linnet.ship"
## Optional test/capture override for the starter .ship path (empty uses STARTER_SHIP_FILE).
static var starter_ship_override: String = ""


static func _load_hull_mesher() -> Script:
	if ResourceLoader.exists("res://scripts/ship/ship_hull_mesher.gd"):
		return load("res://scripts/ship/ship_hull_mesher.gd") as Script
	return null
## 3.8x (2026-11-29, was 1.75): the flown hull now matches the Trek-orientation interior, which was sliced from
## hull_wedge.glb at this scale (~102 m long), so you can walk down the stern ramp at the foot of the real ship.
const SHIP_SCALE := 3.8
const SIZE_K := SHIP_SCALE / 1.75  # everything tuned for the old 1.75x hull grows by this
const BASE_CHASE_POS := Vector3(0.0, 18.0, 56.0) * SIZE_K
const BASE_COCKPIT_POS := Vector3(0.0, 7.25, -28.2) * SIZE_K
const CHASE_PITCH := -0.1396  # matches ChaseCamera in HeroShip.tscn
const LANDING_CAM_POS := Vector3(52.0, -86.0, -22.0)  # over the plaza, about 38 m above the deck
const LANDING_LOOK := Vector3(0.0, 0.0, -14.0)
const TREK_META := "res://data/deckplans/gemini_trek_interior_meta.json"
const WINDOW_GLOW := Color(1.0, 0.80, 0.52)

var linear_velocity: Vector3 = Vector3.ZERO
var angular_vel_local: Vector3 = Vector3.ZERO
var gear: FlightGear = FlightGear.IMPULSE
var flight_assist: bool = true
var autopilot: AutopilotMode = AutopilotMode.MANUAL
var docked: bool = false
var undock_t: float = -1.0  # >= 0 while the ship is lifting off its pad (see _step_undock)
var use_cockpit_cam: bool = true
var pilot_active: bool = true
var seat_cam: Camera3D = null   # the pilot's eyes in the captain's chair, used for the cockpit view when set
## Flying from the chair: the pilot faces the hull's dorsal side with the nose overhead, so right and up are half a
## turn round the nose from the hull's own axes. Steering and strafing are given in the pilot's axes.
var chair_frame: bool = false  # true while the pilot flies from the captain's chair
## The Expanse-tower interior put the chair half a turn round the nose from the hull's flight axes. The Trek-orientation
## interior (2026-11-29) faces the chair down the nose, so the chair and the hull now share axes.
const CHAIR_FLIPPED := false

## Combat assist (set each frame by CombatManager; ZERO means off): the world direction to the locked target, how far
## away it is, and how it is moving. The nose is turned onto it and the ship closes to a standoff range.
var assist_dir: Vector3 = Vector3.ZERO
var assist_range: float = 0.0
var assist_target_vel: Vector3 = Vector3.ZERO

var mouse_aim_enabled: bool = false
var mouse_aim_vec: Vector2 = Vector2.ZERO
var boost_capacitor: float = 1.0
var boost_active: bool = false
var supercruise_spool: float = 0.0
var station_clearance_m: float = 10000.0

var cruise_target_pos: Vector3 = Vector3.ZERO
var cruise_stop_m: float = 0.0  # the cruise autopilot stops this far short of the target
var cruise_obstacles: Array[Dictionary] = []  # what it flies round, see SolarNav.steer
var body_gap_m: float = INF     # distance to the nearest planet's surface
var sc_throttle: float = 0.35   # share of the allowed supercruise speed
var dock_target: Node3D = null  # pad marker: origin of the docked ship, +Y off the deck, +Z away from the plaza
var station: OrbitalStationExterior = null
var region: StationFlightVolume.Region = StationFlightVolume.Region.SPACE
var gangway: BoardingGangway = null  # lift-off waits until it is clear of the ship
var departing: bool = false     # between lift-off and reaching open space: docking is not offered
var landing_assist: bool = false
var landing_view: float = 0.0   # 0 = chase camera behind the ship, 1 = pad camera beside it
var _launch_armed: bool = false
var _auto_launch: bool = false
var _gear_node: Node3D = null
var _ring_fold: float = 1.0  # 1.0 = retracted TIE-wings (docking/station), 0.0 = full 360 Alcubierre ring (space)
var ship_refs: Dictionary = {}
## The ship as a block blueprint (ShipBlueprint): phaser mounts and thrust come from it. Its core module is the hull
## drawn above, so only bricks a player adds are drawn by this grid.
var blueprint_grid: BlockGrid = null
## Impulse and docking acceleration multiplier from the blueprint's thrust / mass (1.0 for the stock ship).
var thrust_scale: float = 1.0
## Set by the flight scene from the fitted modules (GameState.ship_stats): thrusters against laden mass, and how fast
## the distributor refills the boost capacitor. Both are 1.0 for the stock starter.
var module_thrust: float = 1.0
var boost_recharge_k: float = 1.0
var pips := PowerPips.new()

var _cam_lag_offset: Vector3 = Vector3.ZERO
var _cam_lag_roll: float = 0.0
var _landing_view_ready: bool = false
var _prev_local_vel: Vector3 = Vector3.ZERO

## Canopy clarity: 0 = solid tinted glass (chase view), 1 = clear glass (cockpit view).
const CANOPY_BASE_ALPHA_SOLID := 0.82
const CANOPY_FRESNEL_ALPHA_SOLID := 0.96
const CANOPY_BASE_ALPHA_CLEAR := 0.08
const CANOPY_FRESNEL_ALPHA_CLEAR := 0.28

var _canopy_mat: ShaderMaterial = null
var _canopy_clarity: float = 0.0
var is_starter_ship: bool = false
var current_hull_id: String = ShipHulls.STARTER
## Starter Corvette's stern ramp + pressure shutter: sealed whenever the ship is off its pad (StarterSternRamp).
var stern_ramp: StarterSternRamp = null
const CockpitRigRef := preload("res://scripts/ship/cockpit_rig.gd")

## Starter Corvette's cockpit holograms: 3D scanner + NAV / SHIP panels over the console (fed by SpacePlayground).
var cockpit_holo: StarterCockpitHolo = null
## Procedural Elite-style cockpit frame, sun-reactive glass, annunciators, and HOTAS controls.
var cockpit_rig: CockpitRigRef = null
var sun_dir_world: Vector3 = Vector3(0.4, 0.5, -0.76).normalized()
var walking_interior: bool = false
var cockpit_look_yaw: float = 0.0
var cockpit_look_pitch: float = 0.0
var _cockpit_shake_t: float = 0.0
var _damage_shake: float = 0.0
var _ramp_synced := false

## Camera rig, per hull. The legacy numbers are for the 126 m hero; the Starter Corvette is 26 m long.
var cockpit_base_pos: Vector3 = BASE_COCKPIT_POS
## Orbit camera (the outside view, V): drag with the middle mouse button or Alt + mouse, wheel to zoom.
## Angles are in the ship's own frame, so the camera turns with the ship. Yaw 0 is straight behind.
var orbit_target: Vector3 = Vector3.ZERO
var orbit_yaw: float = 0.0
var orbit_pitch: float = -0.32  # negative = above the ship looking down
var orbit_dist: float = 125.0
var orbit_dist_min: float = 50.0
var orbit_dist_max: float = 420.0
var _orbit_idle: float = 99.0  # seconds since the player last moved the orbit camera
const ORBIT_RECENTER_AFTER_S := 4.0

@onready var ship_visual_root: Node3D = $ShipVisualRoot
var ship_model: Node3D = null
var _active_hull_def: Dictionary = {}
var _interior_built: bool = false
@onready var chase_cam: Camera3D = $ChaseCamera
@onready var cockpit_cam: Camera3D = $CockpitCamera


func _ready() -> void:
	var gs := get_node_or_null("/root/GameState")
	var init_hull := String((gs.call("ship_loadout") as Dictionary).get("hull", ShipHulls.STARTER)) if gs != null else ShipHulls.STARTER
	if not sync_hull_model(init_hull, true):
		_setup_legacy_hero_model()
	var audio := ShipAudio.new()
	audio.name = "ShipAudio"
	add_child(audio)
	update_cameras()


## Rebuild the flown exterior model to match `hull_id` (starter .ship, custom .ship, or ShipCreatorCatalog GLB).
func sync_hull_model(hull_id: String, force: bool = false) -> bool:
	var target_id := hull_id if hull_id != "" else ShipHulls.STARTER
	if not force and target_id == current_hull_id and ship_model != null and is_instance_valid(ship_model):
		return true
	var hull := ShipHulls.get_hull(target_id)
	var new_model: Node3D = null
	var walkable_proc := false
	var hull_def_for_interior: Dictionary = {}
	var creator_id := String(hull.get("creator_id", ""))
	var starter_file := starter_ship_override if starter_ship_override != "" else STARTER_SHIP_FILE
	if target_id == ShipHulls.STARTER and FileAccess.file_exists(starter_file):
		var ship_res := ShipFile.load_path(starter_file)
		if (ship_res["errors"] as Array).is_empty():
			var mesher := _load_hull_mesher()
			if mesher != null:
				hull_def_for_interior = ship_res["hull"] as Dictionary
				new_model = mesher.call("build_ship_node", hull_def_for_interior, {"fold_t": 1.0, "skip_turret_domes": true, "include_interior": false})
				walkable_proc = new_model != null
	elif String(hull.get("source", "")) == "file":
		var mesher := _load_hull_mesher()
		if mesher != null:
			hull_def_for_interior = hull
			new_model = mesher.call("build_ship_node", hull, {"fold_t": 1.0, "skip_turret_domes": true, "include_interior": false})
			walkable_proc = new_model != null
	elif creator_id != "":
		new_model = ShipCreatorCatalog.build_ship_node({"hull": creator_id, "core": "standard", "drive": "twin_swept", "livery": "coalition"})
	if new_model == null:
		return false

	current_hull_id = target_id
	_active_hull_def = hull_def_for_interior
	_interior_built = false
	if ship_model != null and is_instance_valid(ship_model):
		if ship_model.get_parent() != null:
			ship_model.get_parent().remove_child(ship_model)
		ship_model.queue_free()
	ship_refs.clear()
	_canopy_mat = null
	_gear_node = null
	cockpit_holo = null
	if cockpit_rig != null and is_instance_valid(cockpit_rig):
		if cockpit_rig.get_parent() != null:
			cockpit_rig.get_parent().remove_child(cockpit_rig)
		cockpit_rig.queue_free()
	cockpit_rig = null
	ship_model = new_model
	ship_visual_root.transform = Transform3D.IDENTITY

	if walkable_proc:
		is_starter_ship = true
		ship_model.name = "StarterShipModel" if target_id == ShipHulls.STARTER else ("ProcShip_%s" % target_id)
		ship_visual_root.add_child(ship_model)
		ensure_interior_built()
		var bounds: AABB = ship_model.get_meta("bounds", AABB())
		var cockpit: Vector3 = ship_model.get_meta("cockpit_pos", Vector3(0.0, 4.6, -5.5))
		if ship_model.has_meta("bridge_cam_pos"):
			cockpit_base_pos = ship_model.get_meta("bridge_cam_pos") as Vector3
		else:
			cockpit_base_pos = Vector3(cockpit.x, cockpit.y, cockpit.z)
		cockpit_cam.position = cockpit_base_pos
		cockpit_cam.fov = 76.0
		cockpit_cam.near = 0.08
		# Attach the 3D holographic radar, curved outside viewscreen, and flanking NAV/SHIP panels in the Bridge.
		cockpit_holo = StarterCockpitHolo.new()
		cockpit_holo.position = cockpit_base_pos - Vector3(0.0, 2.22, -7.15)
		cockpit_holo.nose_cam_local = Vector3(
			0.0,
			(bounds.end.y + 0.45) - cockpit_holo.position.y,
			(cockpit_base_pos.z - 0.55) - cockpit_holo.position.z
		)
		ship_model.add_child(cockpit_holo)
		cockpit_holo.setup_viewscreen(self)
		cockpit_rig = CockpitRigRef.new(CockpitRigRef.preset_for_hull(target_id, hull))
		cockpit_rig.position = cockpit_base_pos
		ship_model.add_child(cockpit_rig)
		cockpit_holo.align_to_rig.call_deferred(cockpit_rig)
		orbit_target = bounds.get_center()
		orbit_dist = 52.0
		orbit_dist_min = 20.0
		orbit_dist_max = 220.0
		chase_cam.near = 0.2
		_apply_orbit(0.0)
	else:
		is_starter_ship = false
		ship_model.name = "HullModel_%s" % target_id
		var cls_scale := ShipCreatorCatalog.class_scale(creator_id)
		ship_model.rotation_degrees = Vector3(90.0, 180.0, 0.0)
		ship_model.scale = Vector3.ONE * cls_scale
		HeroShipBuilder.set_ring_fold(ship_model, _ring_fold)
		ship_visual_root.add_child(ship_model)
		var hp_count := (hull.get("hardpoints", []) as Array).size()
		ship_model.set_meta("weapon_mounts", _procedural_mounts(hp_count, cls_scale))
		cockpit_base_pos = Vector3(0.0, 2.2 * cls_scale, -5.0 * cls_scale)
		cockpit_cam.position = cockpit_base_pos
		cockpit_cam.fov = BASE_COCKPIT_FOV
		cockpit_cam.near = 0.08
		cockpit_rig = CockpitRigRef.new(CockpitRigRef.preset_for_hull(target_id, hull))
		cockpit_rig.position = cockpit_base_pos
		ship_visual_root.add_child(cockpit_rig)
		orbit_target = Vector3.ZERO
		orbit_dist = clampf(48.0 * cls_scale, 48.0, 240.0)
		orbit_dist_min = maxf(24.0, orbit_dist * 0.4)
		orbit_dist_max = maxf(180.0, orbit_dist * 3.0)
		chase_cam.near = 0.4
		_apply_orbit(0.0)
	update_cameras()
	return true


func ensure_interior_built() -> void:
	if _interior_built or not is_starter_ship or _active_hull_def.is_empty() or ship_model == null or not is_instance_valid(ship_model):
		return
	_interior_built = true
	var interior := ShipInteriorMesher.build_interior(_active_hull_def, {"fold_t": 1.0, "skip_turret_domes": true, "include_interior": true})
	if interior != null:
		# Disable interior physics bodies on the flown HeroShip so only the visual bridge renders in cockpit view.
		for co in interior.find_children("*", "CollisionObject3D", true, false):
			var cobj := co as CollisionObject3D
			cobj.collision_layer = 0
			cobj.collision_mask = 0
		ship_model.add_child(interior)
		for meta_key: String in ["walk_spawn", "helm_pos", "bridge_cam_pos", "board_spawn", "interior_bounds"]:
			if interior.has_meta(meta_key):
				ship_model.set_meta(meta_key, interior.get_meta(meta_key))


static func _procedural_mounts(count: int, cls_scale: float) -> Array:
	var presets := [
		{"name": "PhaserPort", "pos": Vector3(-5.2, 0.5, -3.5) * cls_scale, "yaw_deg": 28.0},
		{"name": "PhaserStarboard", "pos": Vector3(5.2, 0.5, -3.5) * cls_scale, "yaw_deg": -28.0},
		{"name": "PhaserPortAux", "pos": Vector3(-7.0, 0.3, 1.0) * cls_scale, "yaw_deg": 42.0},
		{"name": "PhaserStarboardAux", "pos": Vector3(7.0, 0.3, 1.0) * cls_scale, "yaw_deg": -42.0},
		{"name": "PhaserDorsal", "pos": Vector3(0.0, 1.8, -4.5) * cls_scale, "yaw_deg": 0.0},
	]
	var out: Array = []
	var m_scale := clampf(cls_scale * 0.42, 0.65, 1.6)
	for i in maxi(1, count):
		var base: Dictionary = (presets[i % presets.size()] as Dictionary).duplicate()
		if i >= presets.size():
			base["name"] = "PhaserMount%d" % (i + 1)
		base["scale"] = m_scale
		out.append(base)
	return out


func _setup_legacy_hero_model() -> void:
	current_hull_id = ShipHulls.STARTER
	if ship_model == null or not is_instance_valid(ship_model):
		var packed := load("res://assets/models/hero_ship.glb") as PackedScene
		if packed != null:
			ship_model = packed.instantiate() as Node3D
			ship_model.name = "HeroShipModel"
			ship_visual_root.add_child(ship_model)
	# Legacy hero_ship.glb fallback (5-deck octagonal TNG interior)
	# Orient hero_ship.glb (+Y nose, -Z dorsal canopy) into Godot flight coords (-Z nose, +Y dorsal)
	# and scale 1.75x so the exterior Corvette hull encloses the full 5-deck octagonal TNG interior!
	ship_visual_root.transform.basis = Basis(
		Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -1.0),
		Vector3(0.0, -1.0, 0.0)
	).scaled(Vector3.ONE * SHIP_SCALE)
	ship_refs = HeroShipBuilder.setup_ship(ship_model, null, {
		"add_landing_gear": true,
		"airlock_open": false,
		"add_pad_shadow": false,
		"enable_interior_collision": false,
		"skip_legacy_interior": true,
		"closed_exterior_hull": true,
	})
	HeroShipBuilder.sync_from_game_state(ship_refs)
	ShipToon.apply(ship_model)  # anime cel shading + ink outline; F10 flips back to the old look to compare
	_add_window_panes()
	_canopy_mat = _find_canopy_material(ship_model)
	_gear_node = ship_model.get_node_or_null("LandingGear") as Node3D
	load_blueprint(ShipBlueprint.hero_blueprint())


## Lit panes on the outside of the hull, one per window bay of the Trek interior (2026-11-29), so the window line
## seen from outside is where the rooms really have windows. Each pane is in the meta as plan x, height above its
## deck's floor and plan z, already on the hull skin; plan x is model x, plan z is -model y, up is -model z.
func _add_window_panes() -> void:
	if not FileAccess.file_exists(TREK_META):
		return
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(TREK_META))
	if not (meta is Dictionary):
		return
	var anchors: Array = (meta as Dictionary).get("deck_anchor", [])
	var panes: Array = (meta as Dictionary).get("hull_panes", [])
	if panes.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 0
	for pane: Dictionary in panes:
		var lv := int(pane.get("level", 0))
		var pts: Array = pane.get("pts", [])
		if lv < 1 or lv > anchors.size() or pts.size() != 4:
			continue
		var a: Array = anchors[lv - 1]
		var floor_z := float(a[2])
		var v: Array[Vector3] = []
		for q: Array in pts:
			v.append(Vector3(float(q[0]) / SHIP_SCALE, -float(q[2]) / SHIP_SCALE, floor_z - float(q[1]) / SHIP_SCALE))
		for i: int in [0, 1, 3, 0, 3, 2]:  # low a, low b, high a, high b
			st.add_vertex(v[i])
		n += 1
	if n == 0:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = WINDOW_GLOW
	var mi := MeshInstance3D.new()
	mi.name = "WindowPanes"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ship_model.add_child(mi)


## Fits the ship from a blueprint: rebuilds its block grid, thrust and (via CombatManager) phaser mounts.
func load_blueprint(data: Dictionary) -> void:
	if blueprint_grid != null and is_instance_valid(blueprint_grid):
		remove_child(blueprint_grid)
		blueprint_grid.free()
	blueprint_grid = ShipBlueprint.build_grid(data, true)
	add_child(blueprint_grid)
	thrust_scale = ShipBlueprint.thrust_scale(blueprint_grid)


## Phaser mounts in the ship frame, from the blueprint: [{"name", "pos", "yaw_deg"}].
func weapon_mounts() -> Array:
	if ship_model != null and ship_model.has_meta("weapon_mounts"):
		return ship_model.get_meta("weapon_mounts")
	if blueprint_grid == null:
		return []
	return ShipBlueprint.weapon_mounts(blueprint_grid)


func _unhandled_input(event: InputEvent) -> void:
	if not pilot_active:
		return

	if not use_cockpit_cam and event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var k := 0.9 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.9
			orbit_dist = clampf(orbit_dist * k, orbit_dist_min, orbit_dist_max)
			_orbit_idle = 0.0
			return
	if event is InputEventMouseMotion \
			and (Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) or Input.is_key_pressed(KEY_ALT)):
		var rel := (event as InputEventMouseMotion).relative
		if use_cockpit_cam:
			cockpit_look_yaw = clampf(cockpit_look_yaw - rel.x * 0.0045, -0.95, 0.95)
			cockpit_look_pitch = clampf(cockpit_look_pitch - rel.y * 0.0042, -0.48, 0.55)
		else:
			orbit_yaw = wrapf(orbit_yaw - rel.x * 0.006, -PI, PI)
			orbit_pitch = clampf(orbit_pitch - rel.y * 0.005, -1.45, 1.2)
			_orbit_idle = 0.0
		return
	if event is InputEventMouseMotion:
		var rmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		if mouse_aim_enabled or rmb:
			mouse_aim_vec = (mouse_aim_vec + event.relative * 0.0042).limit_length(1.0)
		return

	if not (event is InputEventKey and event.pressed and not event.echo):
		return

	if event.keycode == KEY_F10:
		var on := not ShipToon.is_enabled(ship_model)
		ShipToon.set_enabled(ship_model, on)
		notice.emit("SHIP LOOK: ANIME CEL + INK" if on else "SHIP LOOK: ORIGINAL")
		return
	if event.keycode == KEY_V:
		use_cockpit_cam = not use_cockpit_cam
		update_cameras()
		view_changed.emit()
		return
	# No mode changes while the ship is lifting off the pad; the departure owns the controls.
	if undock_t >= 0.0:
		return
	if docked:
		match event.keycode:
			KEY_W, KEY_SPACE:
				undock()
			KEY_L, KEY_O:
				undock(true)
		return

	match event.keycode:
		KEY_F:
			flight_assist = not flight_assist
		KEY_Z:  # X fires the phasers (CombatManager.wants_fire), M opens the galaxy map
			mouse_aim_enabled = not mouse_aim_enabled
			mouse_aim_vec = Vector2.ZERO
			notice.emit("MOUSE AIM: ON" if mouse_aim_enabled else "MOUSE AIM: OFF")
		KEY_1:
			set_gear(FlightGear.DOCKING)
		KEY_2:
			set_gear(FlightGear.IMPULSE)
		KEY_3:
			set_gear(FlightGear.SUPERCRUISE)
		KEY_TAB:
			var gears: Array[FlightGear] = [FlightGear.DOCKING, FlightGear.IMPULSE, FlightGear.SUPERCRUISE]
			set_gear(gears[(int(gear) + 1) % gears.size()])
		KEY_O:
			if region != StationFlightVolume.Region.SPACE:
				return
			autopilot = AutopilotMode.MANUAL if autopilot == AutopilotMode.ORBITAL_CRUISE else AutopilotMode.ORBITAL_CRUISE
		KEY_L:
			toggle_auto_dock()


## Stations without a flyable interior dock and launch Elite style, through a fade instead of a flight. The host
## sets these; each returns true when it has handled the request.
var dock_request_override: Callable = Callable()
var launch_override: Callable = Callable()


## Departing: L flies the rest of the way out. Otherwise L flies the approach and lands.
func toggle_auto_dock() -> void:
	if not departing and not docked and dock_request_override.is_valid() and bool(dock_request_override.call()):
		return
	if autopilot == AutopilotMode.LAUNCH or autopilot == AutopilotMode.APPROACH_DOCK:
		autopilot = AutopilotMode.MANUAL
	elif departing:
		autopilot = AutopilotMode.LAUNCH
	elif station != null and station.to_station(global_position).length() > AUTO_DOCK_RANGE_M:
		notice.emit("TOO FAR TO AUTO-DOCK. TARGET THE SLOT [N] AND CRUISE [O]")
	else:
		autopilot = AutopilotMode.APPROACH_DOCK
		_set_gear_for_station()


func _set_gear_for_station() -> void:
	if gear == FlightGear.SUPERCRUISE:
		set_gear(FlightGear.IMPULSE)


func set_gear(new_gear: FlightGear) -> void:
	if new_gear == FlightGear.SUPERCRUISE and region != StationFlightVolume.Region.SPACE:
		return  # no warp inside the station
	if new_gear == FlightGear.SUPERCRUISE and gear != FlightGear.SUPERCRUISE:
		sc_throttle = 0.35
	gear = new_gear
	if gear != FlightGear.SUPERCRUISE:
		supercruise_spool = 0.0


## Release the clamps and lift off the pad. With fly_out, the autopilot takes the ship all the way to open space.
func undock(fly_out: bool = false) -> void:
	if not docked:
		return
	if launch_override.is_valid() and bool(launch_override.call(fly_out)):
		return
	docked = false
	departing = true
	_auto_launch = fly_out
	autopilot = AutopilotMode.MANUAL
	gear = FlightGear.DOCKING  # hovers hands-off once it is clear of the pad
	supercruise_spool = 0.0
	# Start from rest: the timed lift-off in _step_undock takes over from here.
	undock_t = 0.0
	linear_velocity = Vector3.ZERO
	angular_vel_local = Vector3.ZERO


## Heading of a docked ship. On a berth (StationBerths) the marker's basis is the ship's own: belly on the floor,
## nose out toward the slot. On the old promenade pad it stood on its drive, nose at the station axis.
func pad_basis() -> Basis:
	var pad := dock_target.global_transform.basis.orthonormalized()
	if is_starter_ship or at_berth():
		return pad
	return Basis.looking_at(pad.y, pad.z).orthonormalized()


func at_berth() -> bool:
	return dock_target != null and dock_target.has_meta("berth")


## Height of the approach hover over the pad, and how far a launch rises before flying out.
func route_alt() -> float:
	return BERTH_HOVER_M if at_berth() else ROUTE_ALT_M


func rise_m() -> float:
	return BERTH_RISE_M if at_berth() else UNDOCK_RISE_M


func pad_altitude() -> float:
	return (global_position - dock_target.global_position).dot(dock_target.global_transform.basis.y.normalized())


## Offset from the pad centre in pad axes: x spinward, y height, z away from the plaza.
func pad_offset() -> Vector3:
	return dock_target.global_transform.basis.orthonormalized().inverse() * (global_position - dock_target.global_position)


func near_pad() -> bool:
	if dock_target == null:
		return false
	if at_berth():
		if region != StationFlightVolume.Region.TUNNEL:
			return false
		var o := pad_offset()
		return absf(o.y) < 420.0 and Vector2(o.x, o.z).length() < 260.0
	if region != StationFlightVolume.Region.HABITAT:
		return false
	var off := pad_offset()
	return absf(off.y) < 320.0 and Vector2(off.x, off.z).length() < 220.0


func pad_tilt_deg() -> float:
	if is_starter_ship or at_berth():
		var q := Quaternion(global_transform.basis.orthonormalized())
		return rad_to_deg(q.angle_to(Quaternion(pad_basis())))
	var up := dock_target.global_transform.basis.y.normalized()
	return rad_to_deg(acos(clampf((-global_transform.basis.z.normalized()).dot(up), -1.0, 1.0)))


func _process(delta: float) -> void:
	if stern_ramp != null:
		# Sealed from the moment the clamps let go until the ship is back down on a pad
		var want_sealed := not docked or undock_t >= 0.0
		stern_ramp.set_sealed(want_sealed, not _ramp_synced)
		_ramp_synced = true
	var holo := ship_refs.get("holo_starmap", null) as Node3D
	if holo != null and is_instance_valid(holo):
		holo.rotate_y(delta * 0.45)

	_update_drive_visuals(delta)
	_update_canopy_clarity(delta)
	if _gear_node != null:
		_gear_node.visible = not at_berth() and (docked or undock_t >= 0.0 or (near_pad() and gear == FlightGear.DOCKING) or (near_pad() and autopilot == AutopilotMode.APPROACH_DOCK))
	var want_fold := 1.0 if (docked or gear == FlightGear.DOCKING or region != StationFlightVolume.Region.SPACE) else 0.0
	if absf(_ring_fold - want_fold) > 0.001:
		_ring_fold = move_toward(_ring_fold, want_fold, delta * 0.85)
		HeroShipBuilder.set_ring_fold(ship_model, _ring_fold)
	if ship_model != null:
		var spd := linear_velocity.length()
		var thr := 0.15 if docked else clampf(spd / 220.0 + (0.85 if gear == FlightGear.SUPERCRUISE else (0.55 if boost_active else 0.0)), 0.18, 2.2)
		ShipCreatorCatalog.animate_ship_details(ship_model, Time.get_ticks_msec() * 0.001, thr)
	if pilot_active:
		_update_camera_inertia(delta)


func _find_canopy_material(node: Node) -> ShaderMaterial:
	if node is MeshInstance3D and node.name == "HeroShip_Bridge_Canopy":
		return (node as MeshInstance3D).material_override as ShaderMaterial
	for child in node.get_children():
		var found := _find_canopy_material(child)
		if found != null:
			return found
	return null


## Ease the canopy between solid tinted glass (chase) and clear glass (cockpit), so the
## cockpit view is not washed in blue.
func _update_canopy_clarity(delta: float) -> void:
	if _canopy_mat == null:
		return
	var target := 1.0 if use_cockpit_cam else 0.0
	_canopy_clarity = move_toward(_canopy_clarity, target, clampf(delta * 4.0, 0.0, 1.0))
	_canopy_mat.set_shader_parameter("base_alpha", lerpf(CANOPY_BASE_ALPHA_SOLID, CANOPY_BASE_ALPHA_CLEAR, _canopy_clarity))
	_canopy_mat.set_shader_parameter("fresnel_alpha", lerpf(CANOPY_FRESNEL_ALPHA_SOLID, CANOPY_FRESNEL_ALPHA_CLEAR, _canopy_clarity))


func _physics_process(delta: float) -> void:
	if not pilot_active:
		# Nobody at the helm: the autopilot carries on, anything else brakes to a stop
		boost_active = false
		if docked:
			linear_velocity = Vector3.ZERO
			angular_vel_local = Vector3.ZERO
			return
		if undock_t >= 0.0:
			_step_undock(delta)
			return
		if _step_autopilot(delta):
			return
		supercruise_spool = move_toward(supercruise_spool, 0.0, delta * 2.0)
		angular_vel_local = angular_vel_local.move_toward(Vector3.ZERO, 3.0 * delta)
		linear_velocity = linear_velocity.move_toward(Vector3.ZERO, maxf(240.0, linear_velocity.length() * 1.5) * delta)
		return

	if undock_t >= 0.0:
		_step_undock(delta)
		return

	if docked:
		linear_velocity = Vector3.ZERO
		angular_vel_local = Vector3.ZERO
		boost_active = false
		supercruise_spool = 0.0
		if dock_target != null:
			# Ease the last couple of degrees instead of snapping
			global_transform.basis = global_transform.basis.orthonormalized().slerp(pad_basis(), clampf(delta * 5.0, 0.0, 1.0)).orthonormalized()
		_poll_gamepad_launch()
		return

	var rmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if not mouse_aim_enabled and not rmb:
		mouse_aim_vec = mouse_aim_vec.move_toward(Vector2.ZERO, 4.5 * delta)

	# Gather keyboard + mouse-aim + gamepad axes
	var pitch_in := (1.0 if Input.is_key_pressed(KEY_UP) else 0.0) - (1.0 if Input.is_key_pressed(KEY_DOWN) else 0.0)
	var yaw_in := (1.0 if Input.is_key_pressed(KEY_LEFT) else 0.0) - (1.0 if Input.is_key_pressed(KEY_RIGHT) else 0.0)
	var roll_in := (1.0 if Input.is_key_pressed(KEY_E) else 0.0) - (1.0 if Input.is_key_pressed(KEY_Q) else 0.0)
	var fwd_in := (1.0 if Input.is_key_pressed(KEY_W) else 0.0) - (1.0 if Input.is_key_pressed(KEY_S) else 0.0)
	var strafe_x := (1.0 if Input.is_key_pressed(KEY_D) else 0.0) - (1.0 if Input.is_key_pressed(KEY_A) else 0.0)
	var strafe_y := (1.0 if Input.is_key_pressed(KEY_SPACE) else 0.0) - (1.0 if (Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_CTRL)) else 0.0)

	if mouse_aim_enabled or rmb:
		var m_len := mouse_aim_vec.length()
		if m_len > 0.06:
			var scaled := mouse_aim_vec * ((m_len - 0.06) / 0.94) / m_len
			yaw_in = clampf(yaw_in - scaled.x, -1.0, 1.0)
			pitch_in = clampf(pitch_in - scaled.y, -1.0, 1.0)

	# Optional gamepad polling (Retroid Pocket 6 / controller)
	if Input.get_connected_joypads().size() > 0:
		var j_pitch := _deadzone(-Input.get_joy_axis(0, JOY_AXIS_LEFT_Y), 0.14)
		var j_roll := _deadzone(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), 0.14)
		var j_yaw := _deadzone(-Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), 0.14)
		var j_vert := _deadzone(-Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y), 0.14)
		var j_fwd := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
		pitch_in = clampf(pitch_in + j_pitch, -1.0, 1.0)
		roll_in = clampf(roll_in + j_roll, -1.0, 1.0)
		yaw_in = clampf(yaw_in + j_yaw, -1.0, 1.0)
		strafe_y = clampf(strafe_y + j_vert, -1.0, 1.0)
		if absf(j_fwd) > 0.08:
			fwd_in = clampf(fwd_in + j_fwd, -1.0, 1.0)

	var any_manual := (
		absf(pitch_in) > 0.02 or absf(yaw_in) > 0.02 or absf(roll_in) > 0.02
		or absf(fwd_in) > 0.02 or absf(strafe_x) > 0.02 or absf(strafe_y) > 0.02
	)
	if any_manual and autopilot != AutopilotMode.MANUAL:
		autopilot = AutopilotMode.MANUAL
		sc_throttle = clampf(linear_velocity.length() / supercruise_cap(), 0.0, 1.0)

	if chair_frame and CHAIR_FLIPPED:
		pitch_in = -pitch_in
		yaw_in = -yaw_in
		strafe_x = -strafe_x
		strafe_y = -strafe_y

	if not _step_autopilot(delta):
		var assisting := assist_dir != Vector3.ZERO and gear != FlightGear.SUPERCRUISE
		if assisting:
			var aimed := _assist_inputs(pitch_in, yaw_in)
			pitch_in = aimed.x
			yaw_in = aimed.y
		_step_manual_flight(delta, pitch_in, yaw_in, roll_in, fwd_in, strafe_x, strafe_y)
		if assisting:
			_step_pursuit(delta, fwd_in, strafe_x, strafe_y)
		_step_landing_assist(delta, absf(pitch_in) + absf(yaw_in) + absf(roll_in) > 0.05)


## Steering that turns the nose onto the combat target. The pilot's own stick wins: the more they push, the less the
## assist adds. Returns the pitch and yaw inputs to fly (x = pitch, y = yaw).
func _assist_inputs(pitch_in: float, yaw_in: float) -> Vector2:
	var local := global_transform.basis.inverse() * assist_dir
	var yaw_err := atan2(local.x, -local.z)    # positive: the target is to the right
	var pitch_err := atan2(local.y, -local.z)  # positive: the target is above
	var weight := clampf(1.0 - maxf(absf(pitch_in), absf(yaw_in)) * 1.6, 0.0, 1.0)
	# the stick has a response curve (see _exp_curve), so ask for the input that gives the rate wanted
	var yaw_cmd := clampf(yaw_err * 2.4, -1.0, 1.0)
	var pitch_cmd := clampf(pitch_err * 2.4, -1.0, 1.0)
	yaw_cmd = signf(yaw_cmd) * pow(absf(yaw_cmd), 1.0 / 1.65)
	pitch_cmd = signf(pitch_cmd) * pow(absf(pitch_cmd), 1.0 / 1.65)
	return Vector2(clampf(pitch_in + pitch_cmd * weight, -1.0, 1.0), clampf(yaw_in - yaw_cmd * weight, -1.0, 1.0))


const ASSIST_STANDOFF_M := 320.0
const ASSIST_ACCEL := 440.0


## Close to the standoff range and match the target's speed, unless the pilot is on the throttle or strafing.
func _step_pursuit(delta: float, fwd_in: float, strafe_x: float, strafe_y: float) -> void:
	if absf(fwd_in) > 0.02 or absf(strafe_x) > 0.02 or absf(strafe_y) > 0.02 or boost_active:
		return
	var closing := clampf((assist_range - ASSIST_STANDOFF_M) * 0.7, -120.0, 500.0)
	var want := assist_target_vel + assist_dir * closing
	linear_velocity = linear_velocity.move_toward(want, ASSIST_ACCEL * delta)


## Returns false when the ship is under manual control.
func _step_autopilot(delta: float) -> bool:
	if autopilot == AutopilotMode.ORBITAL_CRUISE:
		_step_orbital_cruise(delta)
	elif autopilot == AutopilotMode.APPROACH_DOCK and dock_target != null and station != null:
		_step_approach_dock(delta)
	elif autopilot == AutopilotMode.LAUNCH and dock_target != null and station != null:
		_step_auto_launch(delta)
	else:
		return false
	return true


## Gamepad lift-off: pull the right trigger, but only after it has been let go since docking.
func _poll_gamepad_launch() -> void:
	if Input.get_connected_joypads().is_empty():
		return
	var pull := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT)
	if pull < 0.1:
		_launch_armed = true
	elif pull > 0.6 and _launch_armed:
		_launch_armed = false
		undock()


func _deadzone(val: float, dz: float) -> float:
	if absf(val) < dz:
		return 0.0
	return signf(val) * ((absf(val) - dz) / (1.0 - dz))


func _exp_curve(val: float, exp_pow: float = 1.65) -> float:
	if absf(val) < 0.001:
		return 0.0
	return signf(val) * pow(absf(val), exp_pow)


func _step_manual_flight(
	delta: float,
	pitch_in: float,
	yaw_in: float,
	roll_in: float,
	fwd_in: float,
	strafe_x: float,
	strafe_y: float
) -> void:
	# 1. Crisp Freelancer-style rotational response with auto-bank roll
	var gs := get_node_or_null("/root/GameState")
	var cb: Dictionary = gs.call("crew_bonuses") if (gs != null and gs.has_method("crew_bonuses")) else {}
	var agil_k := float(cb.get("agility_mult", 1.0))
	var spool_k := float(cb.get("spool_mult", 1.0))
	var pitch_target := _exp_curve(pitch_in) * 1.15 * agil_k
	var yaw_target := _exp_curve(yaw_in) * 1.05 * agil_k
	var roll_target := -_exp_curve(roll_in) * 1.65 * agil_k
	if flight_assist and absf(roll_in) < 0.05:
		roll_target += yaw_target * (-0.36 if chair_frame and CHAIR_FLIPPED else 0.36)

	angular_vel_local.x = move_toward(angular_vel_local.x, pitch_target, 3.6 * delta)
	angular_vel_local.y = move_toward(angular_vel_local.y, yaw_target, 3.4 * delta)
	angular_vel_local.z = move_toward(angular_vel_local.z, roll_target, 4.4 * delta)

	if angular_vel_local.length_squared() > 1e-6:
		var b := global_transform.basis
		b = b.rotated(b.x.normalized(), angular_vel_local.x * delta)
		b = b.rotated(b.y.normalized(), angular_vel_local.y * delta)
		b = b.rotated(b.z.normalized(), angular_vel_local.z * delta)
		global_transform.basis = b.orthonormalized()

	# 2. Boost capacitor & Alcubierre Supercruise spool
	var wants_boost := Input.is_key_pressed(KEY_SHIFT) and gear != FlightGear.SUPERCRUISE and fwd_in >= 0.0
	boost_active = wants_boost and boost_capacitor > 0.04
	if boost_active:
		boost_capacitor = maxf(0.0, boost_capacitor - delta * 0.24)
	else:
		boost_capacitor = minf(1.0, boost_capacitor + delta * 0.14 * boost_recharge_k)

	if gear == FlightGear.SUPERCRUISE:
		# The throttle stays where it is put: W raises it, S lowers it, and holding S at the bottom drops out
		sc_throttle = clampf(sc_throttle + fwd_in * 0.6 * delta, 0.0, 1.0)
		if fwd_in < -0.5 and sc_throttle <= 0.0 and linear_velocity.length() < 500.0:
			set_gear(FlightGear.IMPULSE)
		else:
			supercruise_spool = move_toward(supercruise_spool, 1.0, delta * 0.5 * spool_k)
	else:
		supercruise_spool = 0.0

	# 3. 3-Gear Asymmetric "Space Apartment" Thrust & Flight Assist Damping
	var basis := global_transform.basis
	var fwd_dir := -basis.z.normalized()
	var right_dir := basis.x.normalized()
	var up_dir := basis.y.normalized()

	var max_fwd := 1200.0
	var fwd_accel := 420.0
	var strafe_accel := 95.0
	var max_strafe := 240.0

	match gear:
		FlightGear.DOCKING:
			max_fwd = 140.0
			fwd_accel = 110.0
			strafe_accel = 80.0
			max_strafe = 95.0
		FlightGear.IMPULSE:
			var eng_k := pips.speed_mult()
			max_fwd = (2400.0 if boost_active else 1200.0) * eng_k
			fwd_accel = (780.0 if boost_active else 420.0) * eng_k
			strafe_accel = 95.0 * eng_k
			max_strafe = 240.0 * eng_k
		FlightGear.SUPERCRUISE:
			# Speed goes by how close things are: slow near the station and planets, very fast in between
			var cap := supercruise_cap()
			if supercruise_spool >= 0.99:
				max_fwd = cap
				var target_sc := maxf(320.0, cap * sc_throttle)
				fwd_accel = 2800.0 + 1.5 * maxf(linear_velocity.length(), target_sc * 0.25)
				var cur_fwd := linear_velocity.dot(fwd_dir)
				var new_fwd := move_toward(cur_fwd, target_sc, fwd_accel * delta)
				var lat := linear_velocity - fwd_dir * cur_fwd
				lat *= pow(0.92, delta * 60.0)
				linear_velocity = fwd_dir * new_fwd + lat
				return
			else:
				max_fwd = minf(650.0, cap)
				fwd_accel = 260.0

	# Standard Docking / Impulse / Pre-Spool Thrust (scaled by the blueprint's thrust / mass)
	fwd_accel *= thrust_scale * module_thrust
	strafe_accel *= thrust_scale * module_thrust
	var accel_vec := Vector3.ZERO
	if absf(fwd_in) > 0.01:
		var thrust_mul := 1.0 if fwd_in > 0.0 else 0.72
		accel_vec += fwd_dir * (fwd_in * fwd_accel * thrust_mul)
	elif boost_active:
		accel_vec += fwd_dir * fwd_accel

	accel_vec += (right_dir * strafe_x + up_dir * strafe_y) * strafe_accel
	linear_velocity += accel_vec * delta

	if flight_assist:
		# Subtle Newtonian-Lite 5-deck damping (0.985 per 60Hz tick)
		var damp := pow(0.985, delta * 60.0)
		if gear == FlightGear.DOCKING and absf(fwd_in) < 0.02 and absf(strafe_x) < 0.02 and absf(strafe_y) < 0.02:
			damp = pow(0.945, delta * 60.0)
		linear_velocity *= damp
		# Bleed cross-axis lateral drift slightly faster when not actively strafing
		var along_fwd := fwd_dir * linear_velocity.dot(fwd_dir)
		var lateral := linear_velocity - along_fwd
		if absf(strafe_x) < 0.05 and absf(strafe_y) < 0.05:
			lateral *= pow(0.968, delta * 60.0)
		if lateral.length() > max_strafe:
			lateral = lateral.normalized() * max_strafe
		var fwd_spd := clampf(linear_velocity.dot(fwd_dir), -max_fwd * 0.6, max_fwd)
		linear_velocity = fwd_dir * fwd_spd + lateral
	else:
		if linear_velocity.length() > max_fwd:
			linear_velocity = linear_velocity.normalized() * max_fwd


## Supercruise speed allowed here, from how near the station and the nearest planet are.
func supercruise_cap() -> float:
	return minf(SolarNav.station_cap(station_clearance_m), SolarNav.body_cap(body_gap_m))


## Fly to the target and stop cruise_stop_m short of it. Short hops are flown on impulse. Long ones spool up to
## supercruise, and the speed falls off again on the way in.
func _step_orbital_cruise(delta: float) -> void:
	var to_target := cruise_target_pos - global_position
	var remaining := to_target.length() - cruise_stop_m
	var speed := linear_velocity.length()
	if remaining < (SolarNav.ARRIVE_M if cruise_stop_m > 0.0 else 420.0):
		if gear == FlightGear.SUPERCRUISE:
			set_gear(FlightGear.IMPULSE)
		linear_velocity = linear_velocity.move_toward(Vector3.ZERO, maxf(240.0, speed * 1.5) * delta)
		if linear_velocity.length() < 12.0:
			autopilot = AutopilotMode.MANUAL
			if cruise_stop_m > 0.0:
				notice.emit("ARRIVED")
		return

	var desired_dir := SolarNav.steer(to_target, cruise_obstacles)
	_steer_forward_toward(desired_dir, global_transform.basis.y.normalized(), delta, 2.0)

	if remaining > CRUISE_LONG_M and gear != FlightGear.SUPERCRUISE:
		set_gear(FlightGear.SUPERCRUISE)
	elif remaining < CRUISE_SHORT_M and gear == FlightGear.SUPERCRUISE:
		set_gear(FlightGear.IMPULSE)
	supercruise_spool = move_toward(supercruise_spool, 1.0, delta * 0.5) if gear == FlightGear.SUPERCRUISE else 0.0

	var desired_spd := clampf(remaining * 0.45, 80.0, 2800.0)
	var aligned := (-global_transform.basis.z.normalized()).dot(desired_dir) > 0.94
	if supercruise_spool >= 0.99 and aligned:
		desired_spd = maxf(320.0, minf(remaining * SolarNav.CRUISE_RATE, supercruise_cap()))
	if station_clearance_m < 1400.0:
		desired_spd = minf(desired_spd, 420.0)
	desired_spd = minf(desired_spd, supercruise_cap())
	linear_velocity = linear_velocity.move_toward(desired_dir * desired_spd, (640.0 + 1.5 * maxf(speed, desired_spd * 0.25)) * delta)


const CRUISE_LONG_M := 60000.0   # further than this is flown in supercruise
const CRUISE_SHORT_M := 20000.0  # and it drops out this close to its stopping place

## Autopilot capture: this close to the pad marker, this slow and this square to it.
const DOCK_CAPTURE_DIST_M := 0.6
const DOCK_CAPTURE_SPEED := 2.0
const DOCK_CAPTURE_TILT_DEG := 3.0
## Manual touchdown is more forgiving: the clamps pull the ship the rest of the way.
const LAND_ALT_M := 2.0
const LAND_LATERAL_M := 30.0
const LAND_SPEED := 9.0
const LAND_TILT_DEG := 14.0
## Lift-off from the pad
const UNDOCK_SPOOL_S := 2.5
const UNDOCK_RISE_M := 34.0
const UNDOCK_RISE_SPEED := 14.0
const UNDOCK_ACCEL := 9.0
const UNDOCK_TIMEOUT_S := 20.0
## Autopilot route, in station metres along the axis
const ROUTE_ALT_M := 420.0        # height over the pad where the route turns
const BERTH_HOVER_M := 300.0      # docking hall pads: hover this far over the pad (halfway to the axis) while turning nose-out
const BERTH_RISE_M := 260.0       # docking hall pads: lift-off climbs this far toward the axis before flying out
const ROUTE_FUNNEL_Z := 14100.0   # on the axis, in front of the tunnel mouth
const ROUTE_OUTSIDE_Z := 18300.0  # on the axis, in front of the slot
const ROUTE_CLEAR_Z := 17650.0    # far enough out to hand back control
const ROUTE_CLEAR_R := 7200.0     # outside the counterweight ring
const AUTO_DOCK_RANGE_M := 60000.0
const SPEED_TUNNEL := 170.0
const SPEED_HABITAT := 420.0
const SPEED_SPACE := 900.0


## Timed lift-off: the drives spool while the clamps hold, then the ship climbs straight up off the pad and
## hands over, hovering. Nothing is loaded or faded: the same ship, in the same station, starts moving.
func _step_undock(delta: float) -> void:
	if dock_target == null:
		undock_t = -1.0
		return
	undock_t += delta
	var up := dock_target.global_transform.basis.y.normalized()
	global_transform.basis = global_transform.basis.orthonormalized().slerp(pad_basis(), clampf(delta * 4.0, 0.0, 1.0)).orthonormalized()
	if undock_t < UNDOCK_SPOOL_S or (gangway != null and not gangway.is_clear()) \
			or (stern_ramp != null and not stern_ramp.is_sealed()):
		undock_t = minf(undock_t, UNDOCK_SPOOL_S)
		linear_velocity = linear_velocity.move_toward(Vector3.ZERO, UNDOCK_ACCEL * delta)
		return
	linear_velocity = linear_velocity.move_toward(up * UNDOCK_RISE_SPEED, UNDOCK_ACCEL * delta)
	if pad_altitude() >= rise_m() or undock_t > UNDOCK_TIMEOUT_S:
		undock_t = -1.0
		if _auto_launch:
			_auto_launch = false
			autopilot = AutopilotMode.LAUNCH


func _fly_to(target: Vector3, speed: float, accel: float, delta: float) -> void:
	var to := target - global_position
	var dist := maxf(0.01, to.length())
	linear_velocity = linear_velocity.move_toward(to / dist * minf(speed, dist * 1.2 + 0.4), accel * delta)


## Fly along the axis: pull onto the centre line while moving forward at `speed`, matching the rotating mail slot's roll.
func _fly_axis(dir_z: float, speed: float, delta: float) -> void:
	var axis := station.global_transform.basis.z.normalized() * dir_z
	var sp := station.to_station(global_position)
	var off := station.global_transform.basis * Vector3(sp.x, sp.y, 0.0)
	linear_velocity = linear_velocity.move_toward(axis * speed - off.limit_length(60.0) * 0.8, 130.0 * delta)
	var slot_up := station.spinning_drum.global_transform.basis.y.normalized() if station.spinning_drum != null else station.global_transform.basis.y.normalized()
	_steer_forward_toward(axis, slot_up, delta, 1.8)


func _step_auto_launch(delta: float) -> void:
	var sp := station.to_station(global_position)
	var r := Vector2(sp.x, sp.y).length()
	match region:
		StationFlightVolume.Region.SPACE:
			if sp.z > ROUTE_CLEAR_Z or sp.z < StationPort.SLOT_FACE_Z:
				autopilot = AutopilotMode.MANUAL
				gear = FlightGear.IMPULSE
				return
			_fly_axis(1.0, 220.0, delta)
		StationFlightVolume.Region.SLOT, StationFlightVolume.Region.TUNNEL:
			if at_berth() and StationBerths.in_hall(sp.z) and r > 6.0:
				# Off a pad: back to the axis and match the slot's roll before heading out through the letterbox
				var slot_up := station.spinning_drum.global_transform.basis.y.normalized() if station.spinning_drum != null else station.global_transform.basis.y.normalized()
				_fly_to(station.axis_point(sp.z), clampf(r * 0.5, 6.0, 90.0), 50.0, delta)
				_steer_forward_toward(station.global_transform.basis.z.normalized(), slot_up, delta, 1.4)
				return
			_fly_axis(1.0, SPEED_TUNNEL, delta)
		_:
			if sp.z > ROUTE_FUNNEL_Z - 120.0 and r < 110.0:
				_fly_axis(1.0, SPEED_TUNNEL, delta)
				return
			var off := pad_offset()
			var up := dock_target.global_transform.basis.y.normalized()
			if off.y < ROUTE_ALT_M and Vector2(off.x, off.z).length() < 400.0:
				# Climb clear of the city, starting to lean toward the exit near the top
				var lean := clampf((off.y - 180.0) / (ROUTE_ALT_M - 180.0), 0.0, 1.0)
				var exit_dir := (station.axis_point(ROUTE_FUNNEL_Z) - global_position).normalized()
				var dir := up.lerp(exit_dir, lean).normalized()
				_steer_forward_toward(dir, station.global_transform.basis.z.normalized(), delta, 1.2)
				linear_velocity = linear_velocity.move_toward(dir * lerpf(40.0, 130.0, clampf(off.y / ROUTE_ALT_M, 0.0, 1.0)), 30.0 * delta)
				return
			gear = FlightGear.IMPULSE
			var target := station.axis_point(ROUTE_FUNNEL_Z)
			_fly_to(target, clampf((target - global_position).length() * 0.3 + 60.0, 60.0, SPEED_HABITAT), 90.0, delta)
			_steer_forward_toward(linear_velocity.normalized() if linear_velocity.length() > 5.0 else up, global_transform.basis.y.normalized(), delta, 1.4)


func _step_approach_dock(delta: float) -> void:
	var sp := station.to_station(global_position)
	var r := Vector2(sp.x, sp.y).length()
	match region:
		StationFlightVolume.Region.SPACE:
			_step_approach_outside(sp, r, delta)
		StationFlightVolume.Region.SLOT, StationFlightVolume.Region.TUNNEL:
			if at_berth() and sp.z < StationBerths.HALL_Z1 + 40.0:
				_step_approach_pad(delta)  # in the docking hall: over to the pad, turn, settle
			else:
				_fly_axis(-1.0, SPEED_TUNNEL * (0.7 if at_berth() else 1.0), delta)
		StationFlightVolume.Region.FUNNEL:
			if sp.z > ROUTE_FUNNEL_Z:
				_fly_axis(-1.0, SPEED_TUNNEL, delta)
			else:
				_step_approach_pad(delta)
		_:
			_step_approach_pad(delta)


func _step_approach_outside(sp: Vector3, r: float, delta: float) -> void:
	var past_face := sp.z - StationPort.SLOT_FACE_Z
	# Lined up in front of the slot: go in
	if past_face > 0.0 and r < 14.0 + past_face * 0.08:
		_fly_axis(-1.0, clampf(past_face * 0.30 + 60.0, 110.0, 320.0), delta)
		return
	var target := station.axis_point(ROUTE_OUTSIDE_Z)
	if past_face < 400.0:
		# Beside or behind the station: go round it, well outside the counterweight ring
		var out := Vector3(sp.x, sp.y, 0.0).normalized() if r > 1.0 else Vector3.UP
		if r < ROUTE_CLEAR_R - 400.0 and past_face < 0.0:
			target = station.global_transform * (out * ROUTE_CLEAR_R + Vector3(0.0, 0.0, sp.z))
		else:
			target = station.global_transform * (out * maxf(r, 900.0) + Vector3(0.0, 0.0, ROUTE_OUTSIDE_Z))
	var dist := (target - global_position).length()
	_fly_to(target, clampf(dist * 0.4 + 10.0, 20.0, SPEED_SPACE), 320.0, delta)
	var look := linear_velocity.normalized() if linear_velocity.length() > 20.0 and dist > 250.0 else -station.global_transform.basis.z.normalized()
	_steer_forward_toward(look, station.global_transform.basis.y.normalized(), delta, 1.8)


func _step_approach_pad(delta: float) -> void:
	var pad := dock_target.global_position
	var pb := dock_target.global_transform.basis.orthonormalized()
	var off := pad_offset()
	var lateral := Vector2(off.x, off.z).length()
	if lateral > 90.0 or off.y > route_alt() + 60.0:
		var target := pad + pb.y * route_alt()
		var dist := (target - global_position).length()
		_fly_to(target, clampf(dist * 0.28 + 12.0, 20.0, SPEED_HABITAT), 80.0, delta)
		# Nose along the path, then up the pad's axis for the tail-first landing
		if dist > 900.0 and linear_velocity.length() > 10.0:
			_steer_forward_toward(linear_velocity.normalized(), global_transform.basis.y.normalized(), delta, 1.0)
		else:
			_slerp_to_pad(delta, 0.9)
		return

	gear = FlightGear.DOCKING
	_slerp_to_pad(delta, 1.6)
	var want := -(pb.x * off.x + pb.z * off.z) * 0.6
	want = want.limit_length(24.0)
	var settled := lateral < 4.0 + off.y * 0.04 and pad_tilt_deg() < 6.0
	var sink := clampf(off.y * 0.22, 0.9, 38.0) if settled else (clampf(off.y * 0.22, 0.0, 10.0) if off.y > 120.0 else 0.0)
	linear_velocity = linear_velocity.move_toward(want - pb.y * sink, 34.0 * delta)
	if (pad - global_position).length() < DOCK_CAPTURE_DIST_M and linear_velocity.length() < DOCK_CAPTURE_SPEED and pad_tilt_deg() < DOCK_CAPTURE_TILT_DEG:
		_capture()


func _slerp_to_pad(delta: float, rate: float) -> void:
	global_transform.basis = global_transform.basis.orthonormalized().slerp(pad_basis(), clampf(rate * delta, 0.0, 1.0)).orthonormalized()
	angular_vel_local = angular_vel_local.move_toward(Vector3.ZERO, 5.0 * delta)


## Manual landing help, in DOCKING gear over the pad: with the stick centred the ship swings upright, and a slow
## touchdown inside the circle is taken by the clamps.
func _step_landing_assist(delta: float, steering: bool) -> void:
	landing_assist = false
	if dock_target == null or not near_pad():
		return
	var off := pad_offset()
	var sink := -linear_velocity.dot(dock_target.global_transform.basis.y.normalized())
	var back_down := off.y > UNDOCK_RISE_M * 0.5 and sink > 2.0
	if at_berth():
		# Near the axis the turning berth makes a hovering ship seem to sink; only a real descent counts
		back_down = off.y < rise_m() * 0.6 and sink > 6.0
	if departing and gear == FlightGear.DOCKING and back_down:
		departing = false  # coming back down to the pad
	if gear == FlightGear.DOCKING and not departing:
		landing_assist = true
		if not steering:
			_slerp_to_pad(delta, 1.1)
		# Cap the sink rate by height, so holding reverse still ends in a soft touchdown
		var cap := clampf(off.y * 0.3 + 2.5, 2.5, 60.0)
		if sink > cap and Vector2(off.x, off.z).length() < 60.0:
			linear_velocity += dock_target.global_transform.basis.y.normalized() * (sink - cap)
	if not departing and off.y < LAND_ALT_M and Vector2(off.x, off.z).length() < LAND_LATERAL_M \
			and linear_velocity.length() < LAND_SPEED and pad_tilt_deg() < LAND_TILT_DEG:
		_capture()


func _capture() -> void:
	docked = true
	departing = false
	landing_assist = false
	autopilot = AutopilotMode.MANUAL
	gear = FlightGear.DOCKING
	linear_velocity = Vector3.ZERO
	angular_vel_local = Vector3.ZERO
	_launch_armed = false


func _steer_forward_toward(desired_fwd: Vector3, desired_up: Vector3, delta: float, turn_rate: float) -> void:
	var fwd := desired_fwd.normalized()
	var up := desired_up.normalized()
	if absf(fwd.dot(up)) > 0.96:
		up = global_transform.basis.x.cross(fwd).normalized()
		if up.length_squared() < 0.01:
			up = Vector3.UP
	var target_basis := Basis.looking_at(fwd, up).orthonormalized()
	var cur_basis := global_transform.basis.orthonormalized()
	global_transform.basis = cur_basis.slerp(target_basis, clampf(turn_rate * delta, 0.0, 1.0)).orthonormalized()
	angular_vel_local = angular_vel_local.move_toward(Vector3.ZERO, 5.0 * delta)


func _update_drive_visuals(delta: float) -> void:
	var spd := linear_velocity.length()
	var sc_factor := clampf((spd - 600.0) / 3500.0, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)

	var alc_mat := ship_refs.get("alcubierre_mat", null) as ShaderMaterial
	if alc_mat != null:
		var e := 1.65 + (0.6 + 0.5 * pulse) * supercruise_spool + 1.1 * sc_factor
		alc_mat.set_shader_parameter("emission_energy", e)

	var drv_mat := ship_refs.get("drive_glow_mat", null) as ShaderMaterial
	if drv_mat != null:
		# Drives light up over the spool stage of a lift-off.
		var spool := clampf(undock_t / UNDOCK_SPOOL_S, 0.0, 1.0) if undock_t >= 0.0 else 0.0
		var de := 1.6 + clampf(spd / 450.0, 0.0, 1.4) + (1.2 if boost_active else 0.0) + 1.1 * sc_factor + 1.8 * spool
		drv_mat.set_shader_parameter("emission_energy", de)

	var target_fov_cockpit := BASE_COCKPIT_FOV + (5.5 if boost_active else 0.0) + 18.0 * sc_factor
	var target_fov_chase := BASE_CHASE_FOV + (5.0 if boost_active else 0.0) + 16.0 * sc_factor
	if cockpit_cam != null:
		cockpit_cam.fov = lerpf(cockpit_cam.fov, target_fov_cockpit, clampf(delta * 4.5, 0.0, 1.0))
	if chase_cam != null:
		chase_cam.fov = lerpf(chase_cam.fov, target_fov_chase, clampf(delta * 4.5, 0.0, 1.0))


func notify_damage(shield_hit: bool, hull_ratio: float, hit_uv: Vector2 = Vector2(0.5, 0.5)) -> void:
	_damage_shake = maxf(_damage_shake, 0.011 if not shield_hit else 0.006)
	if cockpit_rig != null and is_instance_valid(cockpit_rig):
		if shield_hit:
			cockpit_rig.trigger_shield_hit(1.0, hit_uv)
		cockpit_rig.set_hull_ratio(hull_ratio)


func _update_camera_inertia(delta: float) -> void:
	var local_vel := global_transform.basis.inverse() * linear_velocity
	var local_accel := (local_vel - _prev_local_vel) / maxf(delta, 0.001)
	_prev_local_vel = local_vel

	var accel_off := Vector3(
		clampf(-local_accel.x * 0.0012, -0.25, 0.25),
		clampf(-local_accel.y * 0.0012, -0.20, 0.20),
		clampf(-local_accel.z * 0.0015, -0.35, 0.45)
	)
	var rot_off := Vector3(
		clampf(-angular_vel_local.y * 0.14, -0.20, 0.20),
		clampf(angular_vel_local.x * 0.12, -0.18, 0.18),
		0.0
	)
	var target_off := accel_off + rot_off
	_cam_lag_offset = _cam_lag_offset.lerp(target_off, clampf(delta * 7.5, 0.0, 1.0))
	_cam_lag_roll = lerpf(_cam_lag_roll, clampf(-angular_vel_local.y * 0.045, -0.09, 0.09), clampf(delta * 6.0, 0.0, 1.0))

	if cockpit_cam != null:
		_cockpit_shake_t += delta * 42.0
		_damage_shake = maxf(0.0, _damage_shake - delta * 0.025)
		var rattle := _damage_shake
		if boost_active:
			rattle = maxf(rattle, 0.0038)
		elif supercruise_spool > 0.05:
			rattle = maxf(rattle, 0.0028 * supercruise_spool)
		elif local_accel.length() > 35.0:
			rattle = maxf(rattle, clampf((local_accel.length() - 35.0) * 0.00004, 0.0, 0.0025))
		var shake_off := Vector3(sin(_cockpit_shake_t * 1.3), cos(_cockpit_shake_t * 1.9), 0.0) * rattle
		cockpit_cam.position = cockpit_base_pos + _cam_lag_offset * (0.14 if is_starter_ship else 0.45) + shake_off
		var freelooking := Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) or Input.is_key_pressed(KEY_ALT)
		if not freelooking:
			cockpit_look_yaw = lerpf(cockpit_look_yaw, 0.0, clampf(delta * 6.5, 0.0, 1.0))
			cockpit_look_pitch = lerpf(cockpit_look_pitch, 0.0, clampf(delta * 6.5, 0.0, 1.0))
		var look_yaw := cockpit_look_yaw + clampf(angular_vel_local.y * 0.032, -0.045, 0.045)
		var look_pitch := cockpit_look_pitch + clampf(angular_vel_local.x * 0.028, -0.04, 0.04)
		cockpit_cam.rotation.x = lerpf(cockpit_cam.rotation.x, look_pitch, clampf(delta * 10.0, 0.0, 1.0))
		cockpit_cam.rotation.y = lerpf(cockpit_cam.rotation.y, look_yaw, clampf(delta * 10.0, 0.0, 1.0))
		cockpit_cam.rotation.z = _cam_lag_roll * 0.75
	if cockpit_rig != null and is_instance_valid(cockpit_rig) and cockpit_rig.visible:
		cockpit_rig.update_from_ship(self, delta, sun_dir_world)
	if chase_cam != null:
		_apply_orbit(delta)
		if is_starter_ship:
			return
		# Near the ground the chase position is under the deck (the ship stands on its drive), so ease round to
		# a camera over the plaza that sees the ship and the pad.
		var want_landing := 0.0
		if dock_target != null and region == StationFlightVolume.Region.HABITAT and near_pad():
			want_landing = (1.0 - smoothstep(110.0, 310.0, pad_altitude())) * smoothstep(0.35, 0.8, cos(deg_to_rad(pad_tilt_deg())))
		landing_view = move_toward(landing_view, want_landing, delta * 0.6) if _landing_view_ready else want_landing
		_landing_view_ready = true
		var chase := chase_cam.transform
		if landing_view > 0.001:
			var pad_cam := Transform3D(Basis.looking_at(LANDING_LOOK - LANDING_CAM_POS, Vector3.FORWARD), LANDING_CAM_POS)
			chase = chase.interpolate_with(pad_cam, smoothstep(0.0, 1.0, landing_view))
		chase_cam.transform = chase


## Place the orbit camera round orbit_target in ship space. When the player leaves it alone for a few seconds
## while the ship is moving, it swings back behind the ship. Sitting on the pad it never dips under the deck.
func _apply_orbit(delta: float) -> void:
	_orbit_idle += delta
	if _orbit_idle > ORBIT_RECENTER_AFTER_S and not docked and linear_velocity.length() > 25.0:
		var k := clampf(delta * 0.9, 0.0, 1.0)
		orbit_yaw = lerp_angle(orbit_yaw, 0.0, k)
		orbit_pitch = lerpf(orbit_pitch, -0.32, k)
	var pitch := orbit_pitch
	if docked or undock_t >= 0.0:
		pitch = minf(pitch, -0.06)
	var arm := Basis(Vector3.UP, orbit_yaw) * Basis(Vector3.RIGHT, pitch)
	var lag_k := orbit_dist / 34.0 * (0.35 if is_starter_ship else 1.0)
	var lag := Vector3(_cam_lag_offset.x * 3.8, _cam_lag_offset.y * 3.0, _cam_lag_offset.z * 4.8) * lag_k
	var pos := orbit_target + arm * Vector3(0.0, 0.0, orbit_dist) + lag
	var look := Basis.looking_at(orbit_target - pos, arm.y)
	chase_cam.transform = Transform3D(look * Basis(Vector3.BACK, _cam_lag_roll), pos)


func camera_lag() -> Vector3:
	return _cam_lag_offset


func camera_lag_roll() -> float:
	return _cam_lag_roll


func update_cameras() -> void:
	_sync_bridge_shell_visibility()
	if not pilot_active:
		return
	if chase_cam != null and cockpit_cam != null:
		var eyes := seat_cam if seat_cam != null else cockpit_cam
		if use_cockpit_cam:
			eyes.make_current()
		else:
			eyes.current = false
		chase_cam.current = not use_cockpit_cam


## In direct-view cockpit mode, show CockpitRig + CockpitHolo over the exterior bow while hiding
## the overlapping ShipInterior bridge walls and canopy cap; show ShipInterior only while walking on foot.
func _sync_bridge_shell_visibility() -> void:
	var direct_cockpit := use_cockpit_cam and seat_cam == null and not walking_interior
	if cockpit_rig != null and is_instance_valid(cockpit_rig):
		cockpit_rig.visible = direct_cockpit
	if not is_starter_ship or ship_model == null or not is_instance_valid(ship_model):
		return
	var interior := ship_model.get_node_or_null("ShipInterior") as Node3D
	if interior == null:
		return
	var show_bridge := use_cockpit_cam
	interior.visible = walking_interior or (show_bridge and cockpit_rig == null)
	for ch in ship_model.get_children():
		if ch == interior or ch == cockpit_holo or ch == cockpit_rig:
			continue
		if ch is Node3D:
			var n := String(ch.name)
			if n == "BridgeCanopyFrame" or n == "SuperstructureWindows":
				(ch as Node3D).visible = not show_bridge
			else:
				(ch as Node3D).visible = true


func get_max_gear_speed() -> float:
	match gear:
		FlightGear.DOCKING:
			return 140.0
		FlightGear.IMPULSE:
			return (2400.0 if boost_active else 1200.0) * pips.speed_mult()
		FlightGear.SUPERCRUISE:
			return supercruise_cap()
	return 1200.0


func get_gear_label() -> String:
	if docked:
		return "DOCKED"
	if undock_t >= 0.0:
		return "LIFT-OFF"
	match gear:
		FlightGear.DOCKING:
			return "DOCKING"
		FlightGear.IMPULSE:
			return "BOOST!" if boost_active else "IMPULSE"
		FlightGear.SUPERCRUISE:
			return "SUPERCRUISE" if supercruise_spool >= 0.99 else "SPOOLING"
	return "IMPULSE"


func get_gear_color() -> Color:
	if docked:
		return SpaceUI.COL_GREEN
	match gear:
		FlightGear.DOCKING:
			return SpaceUI.COL_GREEN
		FlightGear.IMPULSE:
			return SpaceUI.COL_RED if boost_active else SpaceUI.COL_AMBER
		FlightGear.SUPERCRUISE:
			return SpaceUI.COL_AMBER_HI if supercruise_spool < 0.99 else SpaceUI.COL_CYAN
	return SpaceUI.COL_AMBER


func get_autopilot_label() -> String:
	if docked:
		return "DOCKED"
	match autopilot:
		AutopilotMode.ORBITAL_CRUISE:
			return "CRUISE"
		AutopilotMode.APPROACH_DOCK:
			return "AUTO-DOCK"
		AutopilotMode.LAUNCH:
			return "AUTO-LAUNCH"
		_:
			return get_gear_label()
