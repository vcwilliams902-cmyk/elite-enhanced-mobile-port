extends Node3D

## Standalone viewer for the Sol system (scenes/SolarSystem.tscn). The playground uses SolarSystem directly.
## Keys: WASD/QE fly, Shift boosts, mouse looks (click to capture, Esc releases),
## J jumps in (drops you at the arrival point), T changes orbital speed.

const TIME_SCALES := [0.0, 1.0, 10.0, 100.0]  # days per second
const MOUSE_SENS := 0.002
const FLY_SPEED := 400.0  # m/s; the system is a few km across near the Sun
const BOOST := 5.0

var _time_idx: int = 1
var _cam: Camera3D
var _yaw: float = 0.0
var _pitch: float = 0.0
var _hull: float = 100.0
var _label: Label
var _system: SolarSystem
var _days: float = 0.0


func _ready() -> void:
	_system = SolarSystem.new()
	add_child(_system)
	_build_camera()
	_build_hud()
	_cam.position = SunRules.jump_in_position(_system.sun_radius) + Vector3(0.0, 0.0, 800.0)
	_look_at_sun()


func _process(delta: float) -> void:
	_days += float(TIME_SCALES[_time_idx]) * delta
	_system.set_time_days(_days)
	_system.spin(delta)
	_fly(delta)
	_apply_sun(delta)
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * MOUSE_SENS
		_pitch = clampf(_pitch - mm.relative.y * MOUSE_SENS, -1.5, 1.5)
		_cam.basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif event.keycode == KEY_J:
			_jump_in()
		elif event.keycode == KEY_T:
			_time_idx = (_time_idx + 1) % TIME_SCALES.size()


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "FlyCam"
	_cam.far = 20000000.0
	_cam.near = 0.5
	add_child(_cam)
	_cam.make_current()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(16, 16)
	layer.add_child(_label)


func _look_at_sun() -> void:
	_cam.look_at(Vector3.ZERO, Vector3.UP)
	_yaw = _cam.rotation.y
	_pitch = _cam.rotation.x


func _fly(delta: float) -> void:
	var dir := Vector3.ZERO
	var basis := _cam.global_transform.basis
	if Input.is_key_pressed(KEY_W): dir -= basis.z
	if Input.is_key_pressed(KEY_S): dir += basis.z
	if Input.is_key_pressed(KEY_A): dir -= basis.x
	if Input.is_key_pressed(KEY_D): dir += basis.x
	if Input.is_key_pressed(KEY_E): dir += Vector3.UP
	if Input.is_key_pressed(KEY_Q): dir -= Vector3.UP
	if dir == Vector3.ZERO:
		return
	var speed := FLY_SPEED * (BOOST if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	_cam.global_position += dir.normalized() * speed * delta


func _jump_in() -> void:
	_cam.global_position = SunRules.jump_in_position(_system.sun_radius)
	_look_at_sun()


func _apply_sun(delta: float) -> void:
	var dist := _cam.global_position.length()
	_hull = maxf(0.0, _hull - SunRules.burn_dps(dist, _system.sun_radius) * delta)


func _update_hud() -> void:
	var dist := _cam.global_position.length()
	var state := SunRules.state_name(SunRules.heat_state(dist, _system.sun_radius))
	_label.text = "SOL SYSTEM\nDistance to Sun: %.0f m (%.1f Sun radii)\nSun: %s   Hull: %d%%\nOrbits: %s days/s\n\nWASD/QE fly, Shift boost, mouse look, J jump in, T speed, Esc release" % [
		dist, dist / _system.sun_radius, state, int(_hull), str(TIME_SCALES[_time_idx])]
