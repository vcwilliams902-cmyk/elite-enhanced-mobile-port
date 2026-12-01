extends SceneTree

## Headless checks around the dock: solid walls, hand-flown landing, and auto-dock from behind the station.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/dock_capture_test.gd

const TIMEOUT_FRAMES := 12000
const Region := StationFlightVolume.Region

## name, start (station coords), heading, speed, region it must never leave
var walls := [
	["ground, straight down fast", Vector3(400.0, -2600.0, 3000.0), Vector3(0.0, -1.0, 0.0), 1050.0, Region.HABITAT],
	["sea, shallow angle", Vector3(2600.0, 0.0, -4000.0), Vector3(0.9, 0.1, 0.4), 1050.0, Region.HABITAT],
	["inner bulkhead", Vector3(600.0, 0.0, 14000.0), Vector3(0.0, 0.0, 1.0), 1050.0, Region.FUNNEL],
	["aft end", Vector3(900.0, 300.0, -12000.0), Vector3(0.0, 0.0, -1.0), 1050.0, Region.HABITAT],
	["tunnel wall", Vector3(0.0, 0.0, 15800.0), Vector3(1.0, 0.0, 0.1), 400.0, Region.TUNNEL],
	["slot face from outside", Vector3(150.0, 90.0, 17600.0), Vector3(0.0, 0.0, -1.0), 1050.0, Region.SPACE],
	["hub side from outside", Vector3(900.0, 0.0, 16900.0), Vector3(-1.0, 0.0, 0.0), 1050.0, Region.SPACE],
	["drum side from outside", Vector3(5200.0, 0.0, 6000.0), Vector3(-1.0, 0.0, 0.0), 1050.0, Region.SPACE],
]

var pg: Node
var ship: HeroShip
var frame := 0
var phase := 0
var phase_frame := 0
var wall_i := -1
var wall_hit := false
var wall_left := false
var failures := 0
var damage_start := 0


func _initialize() -> void:
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	ship = pg.get_node("HeroShip") as HeroShip


func _physics_process(_delta: float) -> bool:
	frame += 1
	phase_frame += 1
	if not ship.global_transform.basis.is_finite() or not ship.linear_velocity.is_finite():
		_check("ship state stays finite", false, "phase %d frame %d wall %d" % [phase, phase_frame, wall_i])
		return _finish()
	match phase:
		0:
			if frame > 5:
				_check("city buildings recorded for flight", pg.habitat.city_boxes.size() > 100, "%d boxes" % pg.habitat.city_boxes.size())
				_check_building()
				phase = 1
				_next_wall()
		1:
			var w: Array = walls[wall_i]
			if ship.region != w[4]:
				wall_left = true
			if phase_frame == 240:
				_check("solid: %s" % w[0], not wall_left, "ended at %s region %d" % [str(_sp().round()), ship.region])
				if wall_i + 1 < walls.size():
					_next_wall()
				else:
					_start_hand_landing()
		2:
			if ship.docked:
				_release_keys()
				_check("hand-flown landing is taken by the clamps", true, "%.1f s, steered onto the pad" % (phase_frame / 60.0))
				# Shields recharge from the wall runs, so only a drop counts as damage
				_check("no damage from a hand-flown landing", _hp() >= damage_start,"hull+shield %d -> %d" % [damage_start, _hp()])
				_start_far_dock()
			elif phase_frame > 2400:
				_release_keys()
				_check("hand-flown landing is taken by the clamps", false, "offset %s tilt %.1f" % [str(ship.pad_offset()), ship.pad_tilt_deg()])
				_start_far_dock()
			else:
				_steer_to_pad()
		3:
			if ship.docked:
				_check("auto-dock from behind the station lands on the pad", true, "%.0f s" % (phase_frame / 60.0))
				_check("no damage on the way round", _hp() >= damage_start,"hull+shield %d -> %d" % [damage_start, _hp()])
				return _finish()
			if phase_frame % 900 == 0:
				print("far %d %s off %s ap %d v %.1f" % [phase_frame, str(_sp().round()), str(ship.pad_offset().round()), ship.autopilot, ship.linear_velocity.length()])
			if phase_frame > TIMEOUT_FRAMES:
				_check("auto-dock from behind the station lands on the pad", false, "at %s region %d off %s tilt %.2f v %s ap %d" % [str(_sp()), ship.region, str(ship.pad_offset()), ship.pad_tilt_deg(), str(ship.linear_velocity), ship.autopilot])
				return _finish()
	return false


func _place(station_pos: Vector3, heading: Vector3, speed: float) -> void:
	ship.docked = false
	ship.departing = false
	ship.undock_t = -1.0
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	ship.gear = HeroShip.FlightGear.IMPULSE
	var b: Basis = pg.sector_root.global_transform.basis
	pg.sector_root.position = -(b * station_pos)
	var dir := (b * heading).normalized()
	ship.global_transform.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT)
	ship.linear_velocity = dir * speed
	ship.angular_vel_local = Vector3.ZERO
	pg.call("_update_region", 0.0, true)


func _next_wall() -> void:
	wall_i += 1
	wall_left = false
	phase_frame = 0
	var w: Array = walls[wall_i]
	_place(w[1], w[2], w[3])
	ship.flight_assist = false


## Fly level at the side of the tallest nearby tower and check that the ship is stopped outside it.
func _check_building() -> void:
	var best: PackedFloat32Array
	for b: PackedFloat32Array in pg.habitat.city_boxes:
		if (best.is_empty() or b[4] > best[4]) and b[1] - b[0] > 0.004:
			best = b
	var vol: StationFlightVolume = pg.station_ext.flight_volume
	var u := 0.5 * (best[0] + best[1])
	var r := 3560.0 - (best[4] - 30.0)
	var p := Vector3(r * cos(u), r * sin(u), best[2] - 160.0)
	var up := Vector3(-cos(u), -sin(u), 0.0)
	var vel := Vector3(0.0, 0.0, 400.0)
	var hits := 0
	var deepest := -INF
	for i in 120:
		p += vel / 60.0
		var hit: Dictionary = vol.resolve(p, Basis.looking_at(Vector3.BACK, up), vel, 0.0)
		if bool(hit["hit"]):
			hits += 1
			p += hit["push"]
			vel = hit["vel"]
		deepest = maxf(deepest, p.z - best[2])
	# The clearance scales with the flown ship's hull (63 m sphere for the big hull, 15 m for the Starter)
	_check("buildings are solid", hits > 0 and deepest < -0.5 * vol.hull_sphere_r, "closest %.1f m, %d contacts, hull sphere %.0f m" % [deepest, hits, vol.hull_sphere_r])


func _start_hand_landing() -> void:
	phase = 2
	phase_frame = 0
	ship.flight_assist = true
	var pad_xf: Transform3D = pg.station_ext.global_transform.affine_inverse() * pg.pad.global_transform
	_place(pad_xf * Vector3(6.0, 140.0, -4.0), pad_xf.basis.y, 0.0)
	ship.rotate_object_local(Vector3.RIGHT, deg_to_rad(12.0))
	ship.gear = HeroShip.FlightGear.DOCKING
	damage_start = _hp()


## Fly the ship like a pilot would: strafe and thrust toward the pad, and only sink once it is over the pad.
var _held: Dictionary = {}


func _set_key(code: Key, down: bool) -> void:
	if bool(_held.get(code, false)) != down:
		_held[code] = down
		_key(code, down)


func _release_keys() -> void:
	for code: Key in _held.keys():
		_set_key(code, false)


func _steer_to_pad() -> void:
	var d: Vector3 = pg.pad.global_position - ship.global_position
	var b := ship.global_transform.basis.orthonormalized()
	var right := d.dot(b.x)
	var up := d.dot(b.y)
	var fwd := d.dot(-b.z)
	var lateral := Vector2(right, fwd).length()
	_set_key(KEY_D, right > 1.0)
	_set_key(KEY_A, right < -1.0)
	_set_key(KEY_W, fwd > 1.0)
	_set_key(KEY_S, fwd < -1.0)
	_set_key(KEY_C, lateral < 15.0 and up < -1.0)
	_set_key(KEY_SPACE, up > 3.0)


func _start_far_dock() -> void:
	phase = 3
	phase_frame = 0
	_place(Vector3(-2500.0, 1500.0, -21000.0), Vector3(0.0, 0.0, 1.0), 0.0)
	damage_start = _hp()
	ship.autopilot = HeroShip.AutopilotMode.APPROACH_DOCK


func _hp() -> int:
	var gs := root.get_node("GameState")
	return int(gs.get("hull_hp")) + int(gs.get("shield_hp"))


func _sp() -> Vector3:
	return pg.station_ext.to_station(ship.global_position)


func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _finish() -> bool:
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
	return true


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
