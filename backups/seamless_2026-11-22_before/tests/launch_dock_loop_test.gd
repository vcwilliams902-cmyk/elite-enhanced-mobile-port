extends SceneTree

## Headless check for the full berth loop: lift off from Berth A-1 out of the cradle, then fly back
## in and dock. Run: godot --headless --path <project> --script res://tests/launch_dock_loop_test.gd
## Prints one PASS/FAIL line per check and exits with code 1 on any failure.

const LIFT_TIMEOUT_FRAMES := 6000
const DOCK_TIMEOUT_FRAMES := 36000
const RISE_CHECK_M := 16.0  # matches HeroShip.UNDOCK_RISE_M; must rise this far before heading out

var pg: Node
var ship: HeroShip
var station_ext: Node3D
var frame := 0
var phase := 0
var failures := 0

var bay_pos := Vector3.ZERO
var bay_up := Vector3.UP
var bay_out := Vector3.BACK
var prev_vel := Vector3.ZERO
var max_dv_lift := 0.0
var max_lateral_rise := 0.0
var max_hull_x_in_mouth := 0.0
var max_hull_top_in_mouth := -INF
const HULL_HALF := 23.0       # hull extends this far either side of the ship origin
const MOUTH_HALF_W := 72.0    # open width of the hangar mouth, half
const MOUTH_TOP := 48.0       # lintel underside, above the pad marker
const MOUTH_ZONE_M := 80.0    # hull counts as "at the mouth" this close to the mouth plane
var sideways_before_rise := false
var lift_end_frame := -1
var dock_frame := -1
var dock_dist := -1.0
var dock_speed := -1.0
var dock_angle_deg := -1.0


func _initialize() -> void:
	# Autoloads are not compile-time names in a SceneTree script, so reach GameState through the root.
	var game_state := root.get_node("GameState")
	game_state.set("launched_from_dock", true)
	game_state.set("resume_space_coords", false)
	var scene := load("res://scenes/SpacePlayground.tscn") as PackedScene
	pg = scene.instantiate()
	root.add_child(pg)
	ship = pg.get_node("HeroShip") as HeroShip
	station_ext = pg.get_node("SectorRoot/OrbitalStationExterior") as Node3D


func _physics_process(delta: float) -> bool:
	frame += 1
	if frame == 1:
		# The ship should already be lifting off the marker, not spawned out in space.
		bay_pos = station_ext.get("dock_target").global_position
		var bay_xf: Transform3D = station_ext.get("dock_target").global_transform
		bay_up = bay_xf.basis.y.normalized()
		bay_out = bay_xf.basis.z.normalized()
		_check("lift-off starts on the berth marker", (ship.global_position - bay_pos).length() < 1.0,
			"%.2f m from marker" % (ship.global_position - bay_pos).length())
		_check("lift-off is running at start", ship.undock_t >= 0.0 and not ship.docked,
			"undock_t %.2f docked %s" % [ship.undock_t, str(ship.docked)])
		_check("cockpit view is active for lift-off", ship.use_cockpit_cam and ship.cockpit_cam.current,
			"cockpit %s" % str(ship.cockpit_cam.current))
		prev_vel = ship.linear_velocity
		phase = 1
		return false

	if phase == 1:
		return _run_lift_off(delta)
	if phase == 2:
		return _run_approach()
	return false


func _run_lift_off(delta: float) -> bool:
	var dv := (ship.linear_velocity - prev_vel).length()
	prev_vel = ship.linear_velocity
	max_dv_lift = maxf(max_dv_lift, dv)

	# The ship stays at the render origin while the station slides past, so re-read the marker each tick.
	var dock_xf: Transform3D = station_ext.get("dock_target").global_transform
	bay_pos = dock_xf.origin
	bay_up = dock_xf.basis.y.normalized()
	var rel := ship.global_position - bay_pos
	var alt := rel.dot(bay_up)
	# While the hull is in the mouth zone it must fit between the posts and under the lintel.
	bay_out = dock_xf.basis.z.normalized()
	var bay_right := dock_xf.basis.x.normalized()
	if rel.dot(bay_out) < MOUTH_ZONE_M:
		max_hull_x_in_mouth = maxf(max_hull_x_in_mouth, absf(rel.dot(bay_right)) + HULL_HALF)
		max_hull_top_in_mouth = maxf(max_hull_top_in_mouth, alt + HULL_HALF)
	var lateral := (rel - bay_up * alt).length()
	var away_speed := ship.linear_velocity.dot(bay_out)
	if alt < RISE_CHECK_M:
		max_lateral_rise = maxf(max_lateral_rise, lateral)
		if away_speed > 1.0:
			sideways_before_rise = true

	if frame % 300 == 0:
		print("lift frame %d alt %.1f dist %.1f speed %.2f undock_t %.2f" % [
			frame, alt, rel.length(), ship.linear_velocity.length(), ship.undock_t])

	if ship.undock_t < 0.0 and lift_end_frame < 0:
		lift_end_frame = frame
		var clear_dist := rel.length()
		_check("climbs to %d m before heading out" % int(RISE_CHECK_M), not sideways_before_rise,
			"lateral %.2f m during climb" % max_lateral_rise)
		_check("climb stays over the marker (under 2 m drift)", max_lateral_rise < 2.0,
			"max lateral %.2f m" % max_lateral_rise)
		_check("lift-off clears the hub", clear_dist > HeroShip.UNDOCK_CLEAR_M,
			"%.1f m from berth after %.1f s" % [clear_dist, (frame) * delta])
		_check("lift-off speed change smooth (under 1 m/s per tick)", max_dv_lift < 1.0,
			"max %.3f m/s per tick" % max_dv_lift)
		_check("not docked after lift-off", not ship.docked, "")
		_check("manual control returned", ship.autopilot == HeroShip.AutopilotMode.MANUAL, "")
		_check("hull fits the mouth width on lift-off", max_hull_x_in_mouth < MOUTH_HALF_W,
			"max hull x %.1f m of %.0f m" % [max_hull_x_in_mouth, MOUTH_HALF_W])
		_check("hull clears the lintel on lift-off", max_hull_top_in_mouth < MOUTH_TOP,
			"max hull top %.1f m of %.0f m" % [max_hull_top_in_mouth, MOUTH_TOP])
		phase = 2
		ship.autopilot = HeroShip.AutopilotMode.APPROACH_DOCK
		prev_vel = ship.linear_velocity
		return false

	if frame > LIFT_TIMEOUT_FRAMES:
		_check("lift-off completes within timeout", false, "still lifting off after %d frames" % frame)
		return _finish()
	return false


func _run_approach() -> bool:
	var bay := ship.dock_target.global_position
	var dist := (ship.global_position - bay).length()
	if frame % 600 == 0:
		print("dock frame %d dist %.1f speed %.2f" % [frame, dist, ship.linear_velocity.length()])

	if ship.docked:
		dock_frame = frame
		dock_dist = dist
		dock_speed = ship.linear_velocity.length()
		dock_angle_deg = rad_to_deg(acos(clampf(
			(-ship.global_transform.basis.z.normalized()).dot(-ship.dock_target.global_transform.basis.z.normalized()),
			-1.0, 1.0)))
		_check("re-docks after lift-off within timeout", frame < DOCK_TIMEOUT_FRAMES, "frame %d" % frame)
		_check("re-dock capture distance under 0.35 m", dock_dist < 0.35, "%.3f m" % dock_dist)
		_check("re-dock capture speed under 0.8 m/s", dock_speed < 0.8, "%.3f m/s" % dock_speed)
		_check("re-dock heading within 3 deg", dock_angle_deg < 3.0, "%.2f deg" % dock_angle_deg)
		return _finish()

	if frame > DOCK_TIMEOUT_FRAMES:
		_check("re-docks after lift-off within timeout", false, "timed out at distance %.1f m" % dist)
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
