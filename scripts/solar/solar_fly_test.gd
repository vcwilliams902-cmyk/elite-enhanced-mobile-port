extends Node3D

## Standalone viewer for the Sol system (scenes/SolarSystem.tscn). The playground uses SolarSystem directly.
## Keys: WASD/QE fly at a speed set by the nearest surface, Shift is four times that, mouse looks (click to capture,
## Esc releases), 1-9 and 0 go to a body, J jumps in (drops you at the arrival point), T changes orbital speed.

const TIME_SCALES := [0.0, 1.0, 10.0, 100.0]  # days per second
const MOUSE_SENS := 0.002

var _time_idx: int = 0
var _cam: Camera3D
var _pos := Vec3D.new()
var _yaw: float = 0.0
var _pitch: float = 0.0
var _hull: float = 100.0
var _label: Label
var _system: SolarSystem
var _days: float = 0.0


func _ready() -> void:
	_system = SolarSystem.new()
	add_child(_system)
	_system.build()
	_build_camera()
	_build_hud()
	_jump_in()


func _process(delta: float) -> void:
	_days += float(TIME_SCALES[_time_idx]) * delta
	_system.set_time_days(_days)
	_system.spin(delta)
	_fly(delta)
	_system.locate(_pos, Basis.IDENTITY)
	_system.draw_view(Basis.IDENTITY)
	_hull = maxf(0.0, _hull - SunRules.burn_dps(_pos.length(), _system.sun_radius) * delta)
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
		elif event.keycode >= KEY_0 and event.keycode <= KEY_9:
			visit(int(event.keycode - KEY_0))


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "FlyCam"
	_cam.far = 250000.0
	_cam.near = 0.5
	add_child(_cam)
	_cam.make_current()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(16, 16)
	layer.add_child(_label)


## Stop on the sunlit side of a body (0 is the Sun), looking at it.
func visit(idx: int) -> void:
	var e := _system.bodies[clampi(idx, 0, _system.bodies.size() - 1)]
	var p := e["pos"] as Vec3D
	var stop := SolarNav.stop_distance(e["r"], idx == 0)
	var out := Vector3(0.6, 0.25, 0.7) if idx == 0 else (Vector3(-p.x, -p.y, -p.z).normalized() + Vector3(0.2, 0.35, 0.2)).normalized()
	_pos = p.plus(out.normalized() * stop)
	_look_along(-out)


func _look_along(dir: Vector3) -> void:
	_cam.basis = Basis.looking_at(dir, Vector3.UP)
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
	_pos.add(dir.normalized() * SolarNav.body_cap(_gap()) * (4.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0) * delta)


func _gap() -> float:
	var gap := INF
	for e: Dictionary in _system.bodies:
		gap = minf(gap, (e["pos"] as Vec3D).minus(_pos).length() - float(e["r"]))
	return gap


func _jump_in() -> void:
	_pos = Vec3D.new().plus(SunRules.jump_in_position(_system.sun_radius))
	_look_along(Vector3.LEFT)


func _update_hud() -> void:
	var dist := _pos.length()
	var state := SunRules.state_name(SunRules.heat_state(dist, _system.sun_radius))
	_label.text = "SOL SYSTEM 1:212\nSun: %s (%.1f radii)  %s   Hull: %d%%\nNearest surface: %s\nOrbits: %s days/s\n\nWASD/QE fly, Shift faster, mouse look, 0-9 go to a body, J jump in, T speed, Esc release" % [
		ShibuyaLcarsUI.format_dist(dist), dist / _system.sun_radius, state, int(_hull),
		ShibuyaLcarsUI.format_dist(_gap()), str(TIME_SCALES[_time_idx])]
