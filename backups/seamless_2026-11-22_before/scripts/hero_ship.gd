class_name HeroShip
extends Node3D

## "Space Apartment" 6DoF Corvette Flight Controller.
## HeroShip stays anchored at (0,0,0) in render space while SpacePlayground shifts
## SectorRoot opposite to linear_velocity, preventing precision jitter at any range.

enum FlightGear { DOCKING, IMPULSE, SUPERCRUISE }
enum AutopilotMode { MANUAL, ORBITAL_CRUISE, APPROACH_DOCK }

const BASE_CHASE_POS := Vector3(0.0, 18.0, 56.0)
const BASE_COCKPIT_POS := Vector3(0.0, 7.25, -28.2)
const BASE_CHASE_FOV := 68.0
const BASE_COCKPIT_FOV := 74.0
const SHIP_SCALE := 1.75

var linear_velocity: Vector3 = Vector3.ZERO
var angular_vel_local: Vector3 = Vector3.ZERO
var gear: FlightGear = FlightGear.IMPULSE
var flight_assist: bool = true
var autopilot: AutopilotMode = AutopilotMode.MANUAL
var docked: bool = false
var undock_t: float = -1.0  # >= 0 while the ship is leaving its berth (see _step_undock)
var use_cockpit_cam: bool = true
var pilot_active: bool = true

var mouse_aim_enabled: bool = false
var mouse_aim_vec: Vector2 = Vector2.ZERO
var boost_capacitor: float = 1.0
var boost_active: bool = false
var supercruise_spool: float = 0.0
var station_clearance_m: float = 10000.0

var cruise_target_pos: Vector3 = Vector3.ZERO
var dock_target: Node3D = null
var ship_refs: Dictionary = {}

var _cam_lag_offset: Vector3 = Vector3.ZERO
var _cam_lag_roll: float = 0.0
var _prev_local_vel: Vector3 = Vector3.ZERO

## Canopy clarity: 0 = solid tinted glass (chase view), 1 = clear glass (cockpit view).
const CANOPY_BASE_ALPHA_SOLID := 0.82
const CANOPY_FRESNEL_ALPHA_SOLID := 0.96
const CANOPY_BASE_ALPHA_CLEAR := 0.08
const CANOPY_FRESNEL_ALPHA_CLEAR := 0.28

var _canopy_mat: ShaderMaterial = null
var _canopy_clarity: float = 0.0

@onready var ship_visual_root: Node3D = $ShipVisualRoot
@onready var ship_model: Node3D = $ShipVisualRoot/HeroShipModel
@onready var chase_cam: Camera3D = $ChaseCamera
@onready var cockpit_cam: Camera3D = $CockpitCamera


func _ready() -> void:
	# Orient hero_ship.glb (+Y nose, -Z dorsal canopy) into Godot flight coords (-Z nose, +Y dorsal)
	# and scale 1.75x so the exterior Corvette hull encloses the full 5-deck octagonal TNG interior!
	ship_visual_root.transform.basis = Basis(
		Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -1.0),
		Vector3(0.0, -1.0, 0.0)
	).scaled(Vector3.ONE * SHIP_SCALE)
	ship_refs = HeroShipBuilder.setup_ship(ship_model, null, {
		"add_landing_gear": false,
		"airlock_open": false,
		"add_pad_shadow": false,
		"enable_interior_collision": false,
		"skip_legacy_interior": true,
		"closed_exterior_hull": true,
	})
	HeroShipBuilder.sync_from_game_state(ship_refs)
	_canopy_mat = _find_canopy_material(ship_model)
	update_cameras()


func _unhandled_input(event: InputEvent) -> void:
	if not pilot_active:
		return

	if event is InputEventMouseMotion:
		var rmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		if mouse_aim_enabled or rmb:
			mouse_aim_vec = (mouse_aim_vec + event.relative * 0.0042).limit_length(1.0)
		return

	if not (event is InputEventKey and event.pressed and not event.echo):
		return

	# No mode changes while the ship is lifting off the berth; the departure owns the controls.
	if undock_t >= 0.0:
		return

	match event.keycode:
		KEY_F:
			flight_assist = not flight_assist
		KEY_V:
			use_cockpit_cam = not use_cockpit_cam
			update_cameras()
		KEY_M:
			mouse_aim_enabled = not mouse_aim_enabled
			mouse_aim_vec = Vector2.ZERO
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
			if docked:
				undock()
			autopilot = AutopilotMode.MANUAL if autopilot == AutopilotMode.ORBITAL_CRUISE else AutopilotMode.ORBITAL_CRUISE
		KEY_L:
			if docked:
				undock()
			else:
				autopilot = AutopilotMode.MANUAL if autopilot == AutopilotMode.APPROACH_DOCK else AutopilotMode.APPROACH_DOCK


func set_gear(new_gear: FlightGear) -> void:
	gear = new_gear
	if gear != FlightGear.SUPERCRUISE:
		supercruise_spool = 0.0


func undock() -> void:
	if not docked:
		return
	docked = false
	autopilot = AutopilotMode.MANUAL
	gear = FlightGear.IMPULSE
	supercruise_spool = 0.0
	# Start from rest: the timed departure in _step_undock takes over from here.
	undock_t = 0.0
	linear_velocity = Vector3.ZERO
	angular_vel_local = Vector3.ZERO


func _process(delta: float) -> void:
	var holo := ship_refs.get("holo_starmap", null) as Node3D
	if holo != null and is_instance_valid(holo):
		holo.rotate_y(delta * 0.45)

	_update_drive_visuals(delta)
	_update_canopy_clarity(delta)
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
		# All-stop smoothly while walking inside the ship
		autopilot = AutopilotMode.MANUAL
		boost_active = false
		supercruise_spool = move_toward(supercruise_spool, 0.0, delta * 2.0)
		angular_vel_local = angular_vel_local.move_toward(Vector3.ZERO, 3.0 * delta)
		linear_velocity = linear_velocity.move_toward(Vector3.ZERO, 240.0 * delta)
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
			global_transform.basis = Basis.looking_at(
				-dock_target.global_transform.basis.z.normalized(),
				dock_target.global_transform.basis.y.normalized()
			).orthonormalized()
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

	if autopilot == AutopilotMode.ORBITAL_CRUISE:
		_step_orbital_cruise(delta)
	elif autopilot == AutopilotMode.APPROACH_DOCK and dock_target != null:
		_step_approach_dock(delta)
	else:
		_step_manual_flight(delta, pitch_in, yaw_in, roll_in, fwd_in, strafe_x, strafe_y)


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
	var pitch_target := _exp_curve(pitch_in) * 1.15
	var yaw_target := _exp_curve(yaw_in) * 1.05
	var roll_target := -_exp_curve(roll_in) * 1.65
	if flight_assist and absf(roll_in) < 0.05:
		roll_target += yaw_target * 0.36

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
		boost_capacitor = minf(1.0, boost_capacitor + delta * 0.14)

	if gear == FlightGear.SUPERCRUISE:
		if fwd_in < -0.5 and linear_velocity.length() < 120.0:
			set_gear(FlightGear.IMPULSE)
		else:
			supercruise_spool = move_toward(supercruise_spool, 1.0, delta * 0.5)
	else:
		supercruise_spool = 0.0

	# 3. 3-Gear Asymmetric "Space Apartment" Thrust & Flight Assist Damping
	var basis := global_transform.basis
	var fwd_dir := -basis.z.normalized()
	var right_dir := basis.x.normalized()
	var up_dir := basis.y.normalized()

	var max_fwd := 550.0
	var fwd_accel := 210.0
	var strafe_accel := 95.0
	var max_strafe := 240.0

	match gear:
		FlightGear.DOCKING:
			max_fwd = 140.0
			fwd_accel = 110.0
			strafe_accel = 80.0
			max_strafe = 95.0
		FlightGear.IMPULSE:
			max_fwd = 1050.0 if boost_active else 550.0
			fwd_accel = 390.0 if boost_active else 210.0
			strafe_accel = 95.0
			max_strafe = 240.0
		FlightGear.SUPERCRUISE:
			# Proximity damping prevents 8 km/s collisions near the station
			var prox_t := clampf((station_clearance_m - 600.0) / 3600.0, 0.0, 1.0)
			var prox_cap := lerpf(420.0, 8000.0, prox_t)
			if supercruise_spool >= 0.99:
				max_fwd = prox_cap
				fwd_accel = 2800.0
				var target_sc := clampf(2600.0 + maxf(0.0, fwd_in) * 5400.0, 420.0, prox_cap)
				if fwd_in < -0.05:
					target_sc = 320.0
				var cur_fwd := linear_velocity.dot(fwd_dir)
				var new_fwd := move_toward(cur_fwd, target_sc, fwd_accel * delta)
				var lat := linear_velocity - fwd_dir * cur_fwd
				lat *= pow(0.92, delta * 60.0)
				linear_velocity = fwd_dir * new_fwd + lat
				return
			else:
				max_fwd = minf(650.0, prox_cap)
				fwd_accel = 260.0

	# Standard Docking / Impulse / Pre-Spool Thrust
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


func _step_orbital_cruise(delta: float) -> void:
	var to_target := cruise_target_pos - global_position
	var dist := to_target.length()
	if dist < 420.0:
		linear_velocity = linear_velocity.move_toward(Vector3.ZERO, 240.0 * delta)
		if linear_velocity.length() < 12.0:
			autopilot = AutopilotMode.MANUAL
		return

	var desired_dir := to_target / dist
	_steer_forward_toward(desired_dir, global_transform.basis.y.normalized(), delta, 2.0)

	var desired_spd := clampf(dist * 0.45, 80.0, 2800.0)
	if station_clearance_m < 1400.0:
		desired_spd = minf(desired_spd, 420.0)
	var desired_vel := desired_dir * desired_spd
	linear_velocity = linear_velocity.move_toward(desired_vel, 640.0 * delta)


## Capture: the ship must be this close to the berth marker, this slow and this square to it before it locks on.
const DOCK_CAPTURE_DIST_M := 0.35
const DOCK_CAPTURE_SPEED := 0.8
const DOCK_ALIGN_DOT := 0.9990  # about 2.6 degrees
## Lift-off from the hangar pad: spool and turn to face the mouth, rise just enough to clear the
## floor guides, then fly out through the mouth. The hangar mouth is ~108 m tall, so 16 m is safe.
const UNDOCK_SPOOL_S := 2.5      # engines light and the nose comes round to face out
const UNDOCK_RISE_M := 16.0      # lift this far off the pad before heading out
const UNDOCK_RISE_SPEED := 6.0
const UNDOCK_RISE_ACCEL := 10.0
const UNDOCK_SPEED := 38.0
const UNDOCK_ACCEL := 30.0
const UNDOCK_CLEAR_M := 200.0
const UNDOCK_TIMEOUT_S := 45.0


func _step_approach_dock(delta: float) -> void:
	var bay_pos := dock_target.global_position
	var bay_out := dock_target.global_transform.basis.z.normalized()
	var bay_up := dock_target.global_transform.basis.y.normalized()
	var bay_in := -bay_out

	var rel := global_position - bay_pos
	var axial := rel.dot(bay_out)
	var lateral_dist := (rel - bay_out * axial).length()
	var dist := rel.length()

	# Lock on only once the ship has eased to a stop on the marker and faces into the bay.
	var aligned := global_transform.basis.z.normalized().dot(bay_out) > DOCK_ALIGN_DOT
	if dist < DOCK_CAPTURE_DIST_M and linear_velocity.length() < DOCK_CAPTURE_SPEED and aligned:
		docked = true
		autopilot = AutopilotMode.MANUAL
		gear = FlightGear.DOCKING
		linear_velocity = Vector3.ZERO
		angular_vel_local = Vector3.ZERO
		return

	# In the corridor once in front of the bay mouth. Testing at the old 40 m edge made the ship
	# flip between "go in" and "back out" and hover there, so the edge is now at the mouth itself.
	var in_corridor := axial > -2.0 and lateral_dist < 150.0
	var nav_pt := bay_pos if in_corridor else (bay_pos + bay_out * 540.0)
	var to_nav := nav_pt - global_position
	var nav_dist := maxf(0.1, to_nav.length())
	var move_dir := to_nav / nav_dist

	var look_dir := bay_in if in_corridor and dist < 460.0 else move_dir
	var target_up := bay_up if in_corridor else global_transform.basis.y.normalized()
	_steer_forward_toward(look_dir, target_up, delta, 2.6)

	# Speed falls with distance, so the ship settles onto the marker instead of stopping dead.
	# The floor is low so the final approach does not stall short of the capture distance.
	var floor_spd := 1.0 if in_corridor else 12.0
	var target_spd := clampf(nav_dist * 0.48, floor_spd, 180.0 if in_corridor else 950.0)
	linear_velocity = linear_velocity.move_toward(move_dir * target_spd, 380.0 * delta)


## Timed lift-off from the berth cradle, in three stages. The ship spools on the marker with its
## nose turned out, climbs straight up off the marker, then heads out and releases manual control
## once it is clear of the hub. Uses the same frame as the approach.
func _step_undock(delta: float) -> void:
	if dock_target == null:
		undock_t = -1.0
		return
	undock_t += delta
	var bay_pos := dock_target.global_position
	var bay_up := dock_target.global_transform.basis.y.normalized()
	var away := dock_target.global_transform.basis.z.normalized()
	var out_basis := Basis.looking_at(away, bay_up).orthonormalized()
	var alt := (global_position - bay_pos).dot(bay_up)

	if undock_t < UNDOCK_SPOOL_S:
		# Hold on the marker while the engines light and the nose comes round to face out.
		global_transform.basis = global_transform.basis.orthonormalized().slerp(out_basis, clampf(delta * 2.2, 0.0, 1.0)).orthonormalized()
		linear_velocity = linear_velocity.move_toward(Vector3.ZERO, UNDOCK_ACCEL * delta)
	elif alt < UNDOCK_RISE_M:
		# Climb straight up, so the hull does not drift sideways across the berth frame.
		global_transform.basis = out_basis
		linear_velocity = linear_velocity.move_toward(bay_up * UNDOCK_RISE_SPEED, UNDOCK_RISE_ACCEL * delta)
	else:
		global_transform.basis = out_basis
		linear_velocity = linear_velocity.move_toward(away * UNDOCK_SPEED, UNDOCK_ACCEL * delta)

	var clear := (global_position - bay_pos).length() > UNDOCK_CLEAR_M
	if clear or undock_t > UNDOCK_TIMEOUT_S:
		undock_t = -1.0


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
		cockpit_cam.position = BASE_COCKPIT_POS + _cam_lag_offset * 0.45
		cockpit_cam.rotation.z = _cam_lag_roll * 0.7
	if chase_cam != null:
		chase_cam.position = BASE_CHASE_POS + Vector3(_cam_lag_offset.x * 3.8, _cam_lag_offset.y * 3.0, _cam_lag_offset.z * 4.8)
		chase_cam.rotation.z = _cam_lag_roll


func update_cameras() -> void:
	if not pilot_active:
		return
	if chase_cam != null and cockpit_cam != null:
		cockpit_cam.current = use_cockpit_cam
		chase_cam.current = not use_cockpit_cam


func get_max_gear_speed() -> float:
	match gear:
		FlightGear.DOCKING:
			return 140.0
		FlightGear.IMPULSE:
			return 1050.0 if boost_active else 550.0
		FlightGear.SUPERCRUISE:
			return 8000.0
	return 550.0


func get_gear_label() -> String:
	if docked:
		return "DOCKED"
	if undock_t >= 0.0:
		return "DEPARTING"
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
		return ShibuyaLcarsUI.COL_EMERALD
	match gear:
		FlightGear.DOCKING:
			return ShibuyaLcarsUI.COL_EMERALD
		FlightGear.IMPULSE:
			return ShibuyaLcarsUI.COL_PINK if boost_active else ShibuyaLcarsUI.COL_CYAN
		FlightGear.SUPERCRUISE:
			return ShibuyaLcarsUI.COL_YELLOW if supercruise_spool < 0.99 else ShibuyaLcarsUI.COL_CYAN_LIGHT
	return ShibuyaLcarsUI.COL_CYAN


func get_autopilot_label() -> String:
	if docked:
		return "DOCKED"
	match autopilot:
		AutopilotMode.ORBITAL_CRUISE:
			return "CRUISE"
		AutopilotMode.APPROACH_DOCK:
			return "AUTO-DOCK"
		_:
			return get_gear_label()
