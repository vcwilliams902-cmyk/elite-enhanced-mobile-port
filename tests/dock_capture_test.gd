extends SceneTree

## Headless check for the Berth A-1 auto-dock capture and timed departure.
## Run: godot --headless --path <project> --script res://tests/dock_capture_test.gd
## Prints one PASS/FAIL summary line per check and exits with code 1 on any failure.

const DOCK_TIMEOUT_FRAMES := 36000

var pg: Node
var ship: HeroShip
var frame := 0
var phase := 0
var failures := 0

var prev_vel := Vector3.ZERO
var prev_basis := Basis.IDENTITY
var max_dv_approach := 0.0
var max_dang_capture := 0.0
var dock_frame := -1
var dock_dist := -1.0
var dock_speed := -1.0
var dock_angle_deg := -1.0

var undock_start_frame := -1
var max_dv_undock := 0.0
var undock_clear_frame := -1
var undock_end_speed := 0.0
var undock_end_angle_deg := 0.0


func _initialize() -> void:
	var scene := load("res://scenes/SpacePlayground.tscn") as PackedScene
	pg = scene.instantiate()
	root.add_child(pg)
	ship = pg.get_node("HeroShip") as HeroShip


func _physics_process(delta: float) -> bool:
	frame += 1
	if frame < 10:
		return false
	if frame == 10:
		ship.autopilot = HeroShip.AutopilotMode.APPROACH_DOCK
		prev_vel = ship.linear_velocity
		prev_basis = ship.global_transform.basis
		phase = 1
		return false

	if phase == 1:
		return _run_approach(delta)
	if phase == 2:
		return _run_undock(delta)
	return false


func _run_approach(delta: float) -> bool:
	var dv := (ship.linear_velocity - prev_vel).length()
	var dang := _angle_deg(prev_basis, ship.global_transform.basis)
	prev_vel = ship.linear_velocity
	prev_basis = ship.global_transform.basis

	var bay := ship.dock_target.global_position
	var dist := (ship.global_position - bay).length()
	if frame % 300 == 0:
		print("progress frame %d dist %.1f speed %.2f autopilot %d" % [frame, dist, ship.linear_velocity.length(), ship.autopilot])
	if dist < 60.0:
		max_dv_approach = maxf(max_dv_approach, dv)
		max_dang_capture = maxf(max_dang_capture, dang)

	if ship.docked:
		dock_frame = frame
		dock_dist = dist
		dock_speed = ship.linear_velocity.length()
		dock_angle_deg = _angle_deg(ship.global_transform.basis, Basis.looking_at(
			-ship.dock_target.global_transform.basis.z.normalized(),
			ship.dock_target.global_transform.basis.y.normalized()).orthonormalized())
		_check("docked within timeout", frame < DOCK_TIMEOUT_FRAMES, "frame %d" % frame)
		_check("capture distance under 0.35 m", dock_dist < 0.35, "%.3f m" % dock_dist)
		_check("capture speed under 0.8 m/s", dock_speed < 0.8, "%.3f m/s" % dock_speed)
		_check("capture heading within 3 deg", dock_angle_deg < 3.0, "%.2f deg" % dock_angle_deg)
		_check("approach speed change smooth (under 8 m/s per tick)", max_dv_approach < 8.0,
			"max %.2f m/s per tick" % max_dv_approach)
		_check("heading change per tick under 1.5 deg near berth", max_dang_capture < 1.5,
			"max %.3f deg per tick" % max_dang_capture)
		prev_vel = ship.linear_velocity
		ship.undock()
		undock_start_frame = frame
		prev_vel = ship.linear_velocity
		prev_basis = ship.global_transform.basis
		phase = 2
		return false

	if frame > DOCK_TIMEOUT_FRAMES:
		_check("docked within timeout", false, "timed out at distance %.1f m" % dist)
		return _finish()
	return false


func _run_undock(delta: float) -> bool:
	var dv := (ship.linear_velocity - prev_vel).length()
	prev_vel = ship.linear_velocity
	prev_basis = ship.global_transform.basis
	max_dv_undock = maxf(max_dv_undock, dv)

	if ship.undock_t < 0.0 and undock_clear_frame < 0:
		undock_clear_frame = frame
		undock_end_speed = ship.linear_velocity.length()
		var out_dir := ship.dock_target.global_transform.basis.z.normalized()
		undock_end_angle_deg = _angle_deg(
			ship.global_transform.basis,
			Basis.looking_at(out_dir, ship.dock_target.global_transform.basis.y.normalized()).orthonormalized())
		var clear_dist := (ship.global_position - ship.dock_target.global_position).length()
		_check("departure ends with ship clear of berth", clear_dist > HeroShip.UNDOCK_CLEAR_M,
			"%.1f m from berth after %.1f s" % [clear_dist, (frame - undock_start_frame) * delta])
		_check("departure ends facing out", undock_end_angle_deg < 3.0, "%.2f deg off" % undock_end_angle_deg)
		_check("departure speed change smooth (under 1 m/s per tick)", max_dv_undock < 1.0,
			"max %.3f m/s per tick" % max_dv_undock)
		_check("not left docked", not ship.docked, "")
		return _finish()

	if frame - undock_start_frame > 6000:
		_check("departure ends with ship clear of berth", false, "still departing after 100 s")
		return _finish()
	return false


func _finish() -> bool:
	print("SUMMARY: %s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures > 0 else 0)
	return true


func _check(label: String, ok: bool, detail: String) -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1


func _angle_deg(a: Basis, b: Basis) -> float:
	var za := a.z.normalized()
	var zb := b.z.normalized()
	return rad_to_deg(acos(clampf(za.dot(zb), -1.0, 1.0)))
