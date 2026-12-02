extends SceneTree

## Headless check for the whole loop in one scene: on foot in the hangar bay (its own isolated room) with the ship on
## the habitat pad, board straight into the cockpit (no walkable interior since the coalition-privateer GDD), lift off, fly out of the mail slot to open space, fly back in and
## settle on the pad, disembark into the hangar. Nothing is teleported: the ship flies the whole way.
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
var damage_start := 0
var prev_sp := Vector3.ZERO
var prev_vel := Vector3.ZERO


var skipped := false
var zone_ids: Dictionary = {}


func _initialize() -> void:
	# Starts on foot in the hangar, which only exists while SpacePlayground.WALKABLE_INTERIORS is on
	var consts: Dictionary = (load("res://scripts/space_playground.gd") as GDScript).get_script_constant_map()
	if not bool(consts.get("WALKABLE_INTERIORS", true)):
		print("SKIP: walkable interiors are off (SpacePlayground.WALKABLE_INTERIORS); docking opens the station menu")
		print("SUMMARY: SKIPPED")
		skipped = true
		quit(0)
		return
	zone_ids = consts.get("Zone", {})
	var gs := root.get_node("GameState")
	gs.set("spawn_in_promenade", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	host_id = pg.get_instance_id()
	root.add_child(pg)
	ship = pg.get_node("HeroShip") as HeroShip
	damage_start = int(gs.get("hull_hp")) + int(gs.get("shield_hp"))


func _physics_process(_delta: float) -> bool:
	if skipped:
		return true
	frame += 1
	phase_frame += 1
	match phase:
		0:
			if frame == 30:
				_check("starts on foot", _on_foot() and pg.walk_player.cam.current, "zone %d" % int(pg.get("_zone_kind")))
				_check("ship is docked on its pad", ship.docked and pg.pad.global_position.length() < 0.05, "%.3f m" % pg.pad.global_position.length())
				var spawn_d := _hangar_spawn_dist()
				_check("player stands at the hangar spawn by the ship", spawn_d < 2.0, "%.2f m" % spawn_d)
				var floor_gap := _floor_gap()
				_check("hangar floor holds the player", floor_gap < 3.0, "%.2f m to floor" % floor_gap)
				pg.call("_begin_transition", "launch", 0)
				_next()
		1:
			if phase_frame == 120:
				_check("boards straight into the cockpit", int(pg.get("_zone_kind")) == int(zone_ids.get("FLIGHT", 0)) and ship.use_cockpit_cam)
				_check("boarding puts the pilot on the pad, not in space",
					ship.docked and ship.pilot_active and ship.region == StationFlightVolume.Region.HABITAT and pg.pad.global_position.length() < 0.05, "region %d" % ship.region)
				_check("the station is drawn around the ship", pg.sector_root.visible)
				_next()
		2:
			if phase_frame == 2:
				_key(KEY_W)
				_next()
		3:
			if phase_frame == 2:
				_check("W releases the clamps", not ship.docked and ship.undock_t >= 0.0)
			if ship.undock_t < 0.0 and not ship.docked and phase_frame > 5:
				_check("lift-off hands over control above the pad", ship.autopilot == HeroShip.AutopilotMode.MANUAL and ship.pad_altitude() >= ship.rise_m() - 1.0,
					"%.1f m of %.0f after %.1f s" % [ship.pad_altitude(), ship.rise_m(), phase_frame / 60.0])
				prev_sp = _sp()
				prev_vel = ship.linear_velocity
				_key(KEY_L)
				_next()
			elif phase_frame > 2000:
				return _fail("lift-off never handed over")
		4:
			_track()
			if phase_frame % 300 == 1:
				print("outbound %s region %d ap %d departing %s v %s gear %d" % [str(_sp()), ship.region, ship.autopilot, ship.departing, str(ship.linear_velocity.snapped(Vector3.ONE * 0.1)), ship.gear])
			if ship.region == StationFlightVolume.Region.SPACE and ship.autopilot == HeroShip.AutopilotMode.MANUAL:
				_check("auto-launch reaches open space", true, "%.0f s" % (phase_frame / 60.0))
				_check("route out is habitat, funnel, tunnel, slot, space", regions == [4, 3, 2, 1, 0], str(regions))
				_check("no jump on the way out", max_step < 12.0, "max %.2f m per tick" % max_step)
				_check("no hull damage on the way out", _hp() >= damage_start)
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
				print("inbound %s region %d v %.0f off %s tilt %.1f" % [str(_sp()), ship.region, ship.linear_velocity.length(), str(ship.pad_offset()), ship.pad_tilt_deg()])
			if ship.docked:
				_check("settles on the pad", true, "%.0f s" % (phase_frame / 60.0))
				_check("route in is space, slot, tunnel, funnel, habitat", regions == [0, 1, 2, 3, 4], str(regions))
				_check("no jump on the way in", max_step < 18.0, "max %.2f m per tick" % max_step)
				_check("no hull damage on the way in", _hp() >= damage_start)
				_next()
			elif phase_frame > TIMEOUT_FRAMES:
				return _fail("never docked, at %s region %d" % [str(_sp()), ship.region])
		6:
			if phase_frame == 180:
				_check("settled on the marker", pg.pad.global_position.length() < 0.05, "%.3f m" % pg.pad.global_position.length())
				_check("lying level on the pad", ship.pad_tilt_deg() < 0.5, "%.2f deg" % ship.pad_tilt_deg())
				_key(KEY_E)
				_next()
		7:
			if phase_frame == 120:
				_check("E disembarks into the hangar", _on_foot() and pg.walk_player.cam.current, "zone %d" % int(pg.get("_zone_kind")))
				var spawn_d := _hangar_spawn_dist()
				_check("at the hangar spawn by the ship", spawn_d < 2.5, "%.2f m" % spawn_d)
				_next()
		8:
			if phase_frame == 200:
				var gap := _floor_gap()
				_check("floor holds the player after the trip", gap < 3.0, "%.2f m to floor" % gap)
				_check("still the same scene", is_instance_id_valid(host_id) and instance_from_id(host_id) == pg)
				return _finish()
	return false


## On foot in the docking hall: the hangar zone (or the promenade, which the hall belongs to).
func _on_foot() -> bool:
	var z := int(pg.get("_zone_kind"))
	return z == int(zone_ids.get("HANGAR", -1)) or z == int(zone_ids.get("PROMENADE", -1))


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


func _hangar_spawn_dist() -> float:
	var hz: Node3D = pg.get("_hangar_zone")
	if hz == null:
		return INF
	var sp: Dictionary = hz.call("spawn_local_for", false)
	return pg.walk_player.global_position.distance_to(hz.to_global(sp["pos"] as Vector3))


func _floor_gap() -> float:
	var up: Vector3 = pg.walk_player.call("_get_up_dir")
	var from: Vector3 = pg.walk_player.global_position + up * 1.0
	# The hangar is an isolated room on its own collision bits: cast with what the walker itself collides with
	var q := PhysicsRayQueryParameters3D.create(from, from - up * 60.0, pg.walk_player.collision_mask)
	var hit: Dictionary = pg.get_world_3d().direct_space_state.intersect_ray(q)
	return INF if hit.is_empty() else from.distance_to(hit["position"]) - 1.0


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
