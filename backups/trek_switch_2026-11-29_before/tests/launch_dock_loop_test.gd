extends SceneTree

## Headless check for the whole loop in one scene: on foot on the promenade, board, lift off Pad 0, fly out of the
## mail slot to open space, fly back in and land on Pad 0, get out.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/launch_dock_loop_test.gd

const TIMEOUT_FRAMES := 30000

var pg: Node
var ship: HeroShip
var host_id := 0
var frame := 0
var phase := 0
var phase_frame := 0
var failures := 0
var regions: Array[int] = []
var max_step := 0.0
var max_dv := 0.0
var max_spin_err := 0.0
var damage_start := 0
var prev_sp := Vector3.ZERO
var prev_vel := Vector3.ZERO
var prev_drum_angle := 0.0


func _initialize() -> void:
	var gs := root.get_node("GameState")
	gs.set("spawn_in_promenade", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	host_id = pg.get_instance_id()
	root.add_child(pg)
	ship = pg.get_node("HeroShip") as HeroShip
	damage_start = int(gs.get("hull_hp")) + int(gs.get("shield_hp"))


func _physics_process(_delta: float) -> bool:
	frame += 1
	phase_frame += 1
	match phase:
		0:
			if frame == 30:
				_check("starts on foot on the promenade", int(pg.get("_zone_kind")) == 1 and pg.walk_player.cam.current)
				_check("ship is docked on the pad", ship.docked and pg.pad.global_position.length() < 0.05, "%.3f m" % pg.pad.global_position.length())
				var floor_gap := _floor_gap()
				_check("promenade floor holds the player", floor_gap < 3.0, "%.2f m to floor" % floor_gap)
				_check("player is inside the station drum", pg.station_ext.spinning_drum.is_ancestor_of(pg.habitat))
				_check("bridge is out to the docked ship", pg.habitat.gangway.is_out() and absf(pg.habitat.gangway.tip_z() - 70.0) < 0.01)
				_check("walk line onto the bridge is open", not _mouth_blocked())
				var cls: GDScript = load("res://scripts/tng_ship_interior_scene.gd")
				pg.call("_begin_transition", "ship", cls.call("bridge_deck"))
				_next()
		1:
			if phase_frame == 90:
				_check("boards the ship", int(pg.get("_zone_kind")) == 2)
				_check("bridge windows show the outside", pg._windows.is_drawing() and pg.sector_root.visible and pg.promenade.visible)
				var eye_off: float = pg._windows.outside_camera().global_position.distance_to(ship.ship_model.global_transform * Vector3(-0.22, 14.84, 0.22))
				_check("outside view stands in the hull's bridge", eye_off < 1.8, "%.2f m" % eye_off)
				pg._zones[2].emit_signal("transition_requested", "launch", 0)
				_next()
		2:
			if phase_frame == 120:
				_check("bridge launch puts the pilot on the pad, not in space",
					ship.docked and ship.pilot_active and ship.region == StationFlightVolume.Region.HABITAT and pg.pad.global_position.length() < 0.05)
				_check("pilot is in the captain's chair", pg._bridge.is_seated() and pg.walk_player.cam.current and pg._bridge.power() > 0.99)
				_check("windows are live from the chair", pg._windows.is_drawing())
				_key(KEY_W)
				_next()
		3:
			if phase_frame == 2:
				_check("W releases the clamps", not ship.docked and ship.undock_t >= 0.0)
			if ship.pad_altitude() > 0.1 and not pg.habitat.gangway.is_clear():
				return _fail("ship lifted before the bridge was clear")
			if ship.undock_t < 0.0 and not ship.docked and phase_frame > 5:
				_check("lift-off hands over control above the pad", ship.autopilot == HeroShip.AutopilotMode.MANUAL and ship.pad_altitude() > 30.0,
					"%.1f m after %.1f s" % [ship.pad_altitude(), phase_frame / 60.0])
				prev_sp = _sp()
				prev_vel = ship.linear_velocity
				_key(KEY_L)
				_next()
			elif phase_frame > 2000:
				return _fail("lift-off never handed over")
		4:
			_track()
			if ship.region == StationFlightVolume.Region.SPACE and ship.autopilot == HeroShip.AutopilotMode.MANUAL:
				_check("auto-launch reaches open space", true, "%.0f s" % (phase_frame / 60.0))
				_check("route out is habitat, funnel, tunnel, slot, space", regions == [4, 3, 2, 1, 0], str(regions))
				_check("no jump on the way out", max_step < 12.0, "max %.2f m per tick" % max_step)
				_check("no hull damage on the way out", _hp() >= damage_start)  # shields may regenerate on a long flight
				_check("habitat stays still around the ship inside", max_spin_err < 0.0005, "%.5f rad" % max_spin_err)
				_check("stars hold still outside", float(pg.get("spin_lock")) < 0.001)
				_check("bridge is stowed", pg.habitat.gangway.is_stowed())
				regions.clear()
				max_step = 0.0
				max_dv = 0.0
				_key(KEY_L)
				_next()
			elif phase_frame > TIMEOUT_FRAMES:
				return _fail("never reached space, at %s region %d" % [str(_sp()), ship.region])
		5:
			_track()
			if phase_frame % 1800 == 0:
				print("inbound %s region %d v %.0f" % [str(_sp()), ship.region, ship.linear_velocity.length()])
			if ship.docked:
				_check("lands on Pad 0", true, "%.0f s" % (phase_frame / 60.0))
				_check("route in is space, slot, tunnel, funnel, habitat", regions == [0, 1, 2, 3, 4], str(regions))
				_check("no jump on the way in", max_step < 18.0, "max %.2f m per tick" % max_step)
				_check("no hull damage on the way in", _hp() >= damage_start)
				_next()
			elif phase_frame > TIMEOUT_FRAMES:
				return _fail("never landed, at %s region %d" % [str(_sp()), ship.region])
		6:
			if phase_frame == 60:
				_check("bridge comes out only after landing", not pg.habitat.gangway.is_out() and pg.habitat.gangway.head_t > 0.0, "head %.2f" % pg.habitat.gangway.head_t)
				_check("shutter holds the walk line until then", _mouth_blocked())
			if phase_frame == 180:
				_check("settled on the marker", pg.pad.global_position.length() < 0.05, "%.3f m" % pg.pad.global_position.length())
				_check("standing upright", ship.pad_tilt_deg() < 0.5, "%.2f deg" % ship.pad_tilt_deg())
				_key(KEY_E)
				_next()
		7:
			if phase_frame == 120:
				_check("E steps out onto the promenade", int(pg.get("_zone_kind")) == 1 and pg.walk_player.cam.current)
				_next()
		8:
			if phase_frame == 400:
				_check("bridge is out again", pg.habitat.gangway.is_out() and not _mouth_blocked())
				var gap := _floor_gap()
				_check("floor holds the player after the trip", gap < 3.0, "%.2f m to floor" % gap)
				_check("still the same scene", is_instance_id_valid(host_id) and instance_from_id(host_id) == pg)
				return _finish()
	return false


func _next() -> void:
	phase += 1
	phase_frame = 0


func _hp() -> int:
	var gs := root.get_node("GameState")
	return int(gs.get("hull_hp")) + int(gs.get("shield_hp"))


func _sp() -> Vector3:
	return pg.station_ext.to_station(ship.global_position)


func _track() -> void:
	if regions.is_empty() or regions[-1] != ship.region:
		regions.append(ship.region)
	# Distance moved over the ground, in world axes, should be the velocity and nothing else
	var sp := _sp()
	max_step = maxf(max_step, absf(sp.z - prev_sp.z))
	prev_sp = sp
	var drum := wrapf(pg.sector_root.rotation.z + pg.station_ext.spinning_drum.rotation.z, -PI, PI)
	if ship.region == StationFlightVolume.Region.HABITAT and phase_frame > 120 and float(pg.get("spin_lock")) > 0.9999:
		max_spin_err = maxf(max_spin_err, absf(wrapf(drum - prev_drum_angle, -PI, PI)))
	prev_drum_angle = drum


func _floor_gap() -> float:
	var up: Vector3 = pg.walk_player.call("_get_up_dir")
	var from: Vector3 = pg.walk_player.global_position + up * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, from - up * 60.0, 1)
	var hit: Dictionary = pg.get_world_3d().direct_space_state.intersect_ray(q)
	return INF if hit.is_empty() else from.distance_to(hit["position"]) - 1.0


func _mouth_blocked() -> bool:
	var hub: Transform3D = pg.habitat.gangway.global_transform
	var q := PhysicsRayQueryParameters3D.create(hub * Vector3(0.0, 5.9, 19.5), hub * Vector3(0.0, 5.9, 22.0), 1)
	return not pg.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	root.push_input(ev)


func _fail(msg: String) -> bool:
	_check(msg, false)
	return _finish()


func _finish() -> bool:
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
	return true


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
