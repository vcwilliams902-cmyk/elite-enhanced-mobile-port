class_name ShipAudio
extends Node

## The ship's sound, driven from HeroShip's flight state. HeroShip adds this as a child.
## It only reads the ship, so the flight code needs no sound calls:
##   loops  - engine core, thrust rumble, turbine whine, supercruise bed
##   events - supercruise charge / engage / drop, boost, clamps, gear and mode beeps
##   fire   - left mouse or gamepad R1 at the helm plays the laser (sound only until combat)

const FIRE_INTERVAL_S := 0.16
const SMOOTH_RATE := 6.0

var ship: HeroShip = null
# The Sfx autoload, looked up at run time: HeroShip (and so this script) is compiled by the
# headless tests before autoload names exist.
var _sfx: Node = null

var _core: AudioStreamPlayer
var _rumble: AudioStreamPlayer
var _whine: AudioStreamPlayer
var _warp: AudioStreamPlayer
var _waltz: AudioStreamPlayer
var _charge: AudioStreamPlayer = null

var _started := false
var _prev_vel := Vector3.ZERO
var _thrust := 0.0
var _muffle := 0.0
var _prev_docked := false
var _prev_gear := 0
var _prev_boost := false
var _prev_assist := true
var _prev_mouse_aim := false
var _prev_autopilot := 0
var _engaged := false
var _trigger_held := false
var _fire_cd := 0.0
var _laser_rng := RandomNumberGenerator.new()


func _ready() -> void:
	ship = get_parent() as HeroShip
	_sfx = get_node_or_null("/root/Sfx")
	if _sfx == null:
		set_process(false)
		return
	_core = _loop("engine_core")
	_rumble = _loop("engine_rumble")
	_whine = _loop("engine_whine")
	_warp = _loop("warp_bed")
	_waltz = _loop("voices_of_spring", "UI")
	_sfx.warm(["laser_0", "laser_1", "laser_2", "laser_3", "sc_charge", "sc_engage", "sc_drop",
		"boost", "clamp", "release", "blip", "blip_down", "select", "radio_squelch", "pad_hydraulic", "elevator_chime"])


func _loop(sound: String, bus_name: String = "Ship") -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = "Loop_" + sound
	var st: AudioStream = _sfx.stream(sound)
	if st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	p.stream = st
	p.bus = bus_name
	p.volume_db = -80.0
	add_child(p)
	p.play()
	return p


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_trigger_held = event.pressed


func _process(delta: float) -> void:
	if ship == null or _sfx == null:
		return
	var k := 1.0 - exp(-delta * SMOOTH_RATE)
	var vel := ship.linear_velocity
	var speed := vel.length()
	var sc := ship.gear == HeroShip.FlightGear.SUPERCRUISE

	if not _started:
		_started = true
		_prev_vel = vel
		_record_state()
		return

	# Thrust: how hard the velocity is changing (this covers the autopilot too), plus turning.
	var accel := (vel - _prev_vel).length() / maxf(delta, 1e-4)
	_prev_vel = vel
	var thrust_target := 0.0 if ship.docked else clampf(accel / 260.0 + ship.angular_vel_local.length() * 0.35, 0.0, 1.0)
	if sc and _engaged:
		thrust_target = 0.0  # the warp bed carries the sound in supercruise
	_thrust = lerpf(_thrust, thrust_target, 1.0 - exp(-delta * 4.0))

	var away_muted := not ship.visible
	var speed_n := clampf(speed / 1200.0, 0.0, 2.0)
	var spool := ship.supercruise_spool
	var boost := 1.0 if ship.boost_active else 0.0

	# Engine core: silent when away from ship (Hangar/Site/Away), quiet idle on pad, pitch climbs with speed and thrust.
	var core_db := -80.0 if away_muted else (-24.0 if ship.docked else lerpf(-15.0, -8.0, _thrust))
	var core_pitch := 0.85 + 0.3 * minf(speed_n, 1.5) + 0.08 * _thrust + 0.25 * spool
	_core.volume_db = lerpf(_core.volume_db, core_db, k)
	_core.pitch_scale = lerpf(_core.pitch_scale, core_pitch, k)

	var rumble_amp := 0.0 if (away_muted or ship.docked) else 0.12 + 0.88 * _thrust
	_rumble.volume_db = lerpf(_rumble.volume_db, linear_to_db(maxf(rumble_amp, 0.0001)) - 7.0, k)
	_rumble.pitch_scale = lerpf(_rumble.pitch_scale, 0.8 + 0.4 * _thrust + 0.2 * boost, k)

	var whine_amp := 0.0 if (away_muted or ship.docked) else 0.04 + 0.4 * minf(speed_n, 1.0) + 0.5 * boost
	if sc:
		whine_amp *= 1.0 - spool
	_whine.volume_db = lerpf(_whine.volume_db, linear_to_db(maxf(whine_amp, 0.0001)) - 15.0, k)
	_whine.pitch_scale = lerpf(_whine.pitch_scale, 0.85 + 0.3 * minf(speed_n, 1.0) + 0.18 * boost, k)

	# Supercruise bed: in with the spool, pitch with speed on a log scale (it spans many decades).
	var warp_amp := (pow(spool, 1.5) if sc else 0.0) if not away_muted else 0.0
	var sc_speed_n := clampf(log(maxf(speed, 320.0) / 320.0) / log(10.0) / 5.0, 0.0, 1.0)
	_warp.volume_db = lerpf(_warp.volume_db, linear_to_db(maxf(warp_amp, 0.0001)) - 5.0, k)
	_warp.pitch_scale = lerpf(_warp.pitch_scale, 0.8 + 0.5 * sc_speed_n, k)

	# Auto-dock waltz ("Voices of Spring"): fades in cleanly during APPROACH_DOCK, just like classic Elite.
	if _waltz != null:
		var docking_music := not away_muted and ship.autopilot == HeroShip.AutopilotMode.APPROACH_DOCK and not ship.docked
		var waltz_db := -11.0 if docking_music else -80.0
		_waltz.volume_db = lerpf(_waltz.volume_db, waltz_db, 1.0 - exp(-delta * 2.5))

	# Walking about inside: hear the drive through the hull.
	_muffle = lerpf(_muffle, 0.0 if ship.pilot_active else 1.0, 1.0 - exp(-delta * 3.0))
	_sfx.set_ship_muffle(_muffle)

	_events()
	_fire(delta)
	_record_state()


func _events() -> void:
	var sc := ship.gear == HeroShip.FlightGear.SUPERCRUISE
	var was_sc := _prev_gear == HeroShip.FlightGear.SUPERCRUISE

	if sc and not was_sc:
		_engaged = false
		_charge = _sfx.play("sc_charge", -4.0)
	elif sc and not _engaged and ship.supercruise_spool >= 0.99:
		_engaged = true
		_stop_charge()
		_sfx.play("sc_engage", -1.0)
	elif was_sc and not sc:
		_stop_charge()
		_sfx.play("sc_drop" if _engaged else "blip_down", -3.0 if _engaged else -12.0)
		_engaged = false
	elif int(ship.gear) != _prev_gear:
		_sfx.ui("blip")

	if ship.boost_active and not _prev_boost:
		_sfx.play("boost", -6.0)

	if ship.docked and not _prev_docked:
		_sfx.play("clamp", -2.0)
	elif _prev_docked and not ship.docked:
		_sfx.play("release", -4.0)

	if ship.flight_assist != _prev_assist:
		_sfx.ui("blip" if ship.flight_assist else "blip_down")
	if ship.mouse_aim_enabled != _prev_mouse_aim:
		_sfx.ui("select")
	if int(ship.autopilot) != _prev_autopilot:
		_sfx.ui("blip_down" if ship.autopilot == HeroShip.AutopilotMode.MANUAL else "blip")


func _fire(delta: float) -> void:
	_fire_cd = maxf(0.0, _fire_cd - delta)
	var pad_trigger := false
	if not Input.get_connected_joypads().is_empty():
		pad_trigger = Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER)
	var held := _trigger_held or pad_trigger
	if not held or _fire_cd > 0.0 or not ship.pilot_active or ship.docked or ship.undock_t >= 0.0:
		return
	_fire_cd = FIRE_INTERVAL_S
	_sfx.play("laser_%d" % _laser_rng.randi_range(0, 3), -7.0, _laser_rng.randf_range(0.94, 1.06))


func _stop_charge() -> void:
	if _charge != null and _charge.stream == _sfx.stream("sc_charge"):
		_charge.stop()
	_charge = null


func _record_state() -> void:
	_prev_docked = ship.docked
	_prev_gear = int(ship.gear)
	_prev_boost = ship.boost_active
	_prev_assist = ship.flight_assist
	_prev_mouse_aim = ship.mouse_aim_enabled
	_prev_autopilot = int(ship.autopilot)
