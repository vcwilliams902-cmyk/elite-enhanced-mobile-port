extends SceneTree

## Headless check of flying from the captain's chair: sitting down and standing up, the holo screen and scanner, that
## the controls match what the pilot sees, and that the autopilot carries on while the crew walks around.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/captain_chair_test.gd

var pg: Node
var ship: HeroShip
var failures := 0


func _initialize() -> void:
	# Walks the ship's bridge to the captain's chair, which only exists while SpacePlayground.WALKABLE_INTERIORS is on
	var consts: Dictionary = (load("res://scripts/space_playground.gd") as GDScript).get_script_constant_map()
	if not bool(consts.get("WALKABLE_INTERIORS", true)):
		print("SKIP: walkable interiors are off (SpacePlayground.WALKABLE_INTERIORS); docking opens the station menu")
		print("SUMMARY: SKIPPED")
		quit(0)
		return
	root.get_node("GameState").set("spawn_in_ship", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	ship = pg.get_node("HeroShip") as HeroShip
	_run()


func _run() -> void:
	await _wait(60)
	pg._zones[2]._spawn_player_at_deck(5)
	# Trek interior (2026-11-29): the lifts open aft of the bridge, so walk up to the chair's standing spot
	var anchor: Dictionary = pg._zones[2].bridge_anchor()
	if anchor.has("stand_pos"):
		var sp: Array = anchor["stand_pos"]
		pg.walk_player.global_position = pg._zones[2].to_global(Vector3(sp[0], sp[1], sp[2]))
	await _wait(30)
	_check("prompt at the chair", String(pg._zones[2]._nearby_station.get("id", "")) == "captain_chair")
	_check("no holograms while standing", pg._bridge.power() < 0.01 and pg._zones[2].starmap().visible)
	_tap(KEY_E)
	await _wait(5)
	_check("sitting down is a glide on the same camera", pg._bridge.is_gliding() and pg.walk_player.cam.current)
	_check("E at the chair does not also leave the ship", int(pg._zone_kind) == 0)
	await _wait(150)
	_check("seated and flying", pg._bridge.is_seated() and ship.pilot_active and ship.chair_frame)
	_check("scanner is on, starmap off", pg._bridge.power() > 0.99 and pg._bridge.radar.visible and not pg._zones[2].starmap().visible)
	_check("windows are live", pg._windows.is_drawing())
	_check("walking HUD is off, flight HUD on", not pg._zones[2].canvas.visible and pg.hud_layer.visible and not pg._radar.visible)
	var nose: Vector3 = -pg._windows.outside_camera().global_transform.basis.z
	_check("window looks along the nose", nose.dot(-ship.global_transform.basis.z) > 0.99)

	# Out in space, with something ahead to steer by
	pg._set_ship_logical_pos(Vector3(1500.0, 2400.0, 24000.0))
	ship.docked = false
	ship.departing = false
	ship.gear = HeroShip.FlightGear.IMPULSE
	ship.global_transform.basis = Basis.looking_at(Vector3(0.0, 0.0, -1.0), Vector3.UP)
	pg._update_region(0.0, true)
	await _wait(10)
	var room_right: Vector3 = pg._windows.deck_to_world(5).basis.x
	var view_up: Vector3 = pg._windows.outside_camera().global_transform.basis.y
	_check("window right is the pilot's right", room_right.dot(pg._windows.outside_camera().global_transform.basis.x) > 0.999)

	var before := _ahead()
	await _hold(KEY_RIGHT, 30)
	_check("steer right swings the view right", _swing(before).x > 0.02, "%.3f" % _swing(before).x)
	await _wait(60)
	before = _ahead()
	await _hold(KEY_UP, 30)
	_check("steer up swings the view up", _swing(before).y > 0.02, "%.3f" % _swing(before).y)
	await _wait(60)
	room_right = pg._windows.deck_to_world(5).basis.x
	view_up = pg._windows.outside_camera().global_transform.basis.y
	ship.linear_velocity = Vector3.ZERO
	await _hold(KEY_D, 30)
	_check("strafe right is the pilot's right", ship.linear_velocity.dot(room_right) > 5.0, "%.1f" % ship.linear_velocity.dot(room_right))
	ship.linear_velocity = Vector3.ZERO
	await _hold(KEY_SPACE, 30)
	_check("strafe up is up in the window", ship.linear_velocity.dot(view_up) > 5.0, "%.1f" % ship.linear_velocity.dot(view_up))

	# The scanner's axes
	var b := ship.global_transform.basis
	_check("scanner: ahead is away from the pilot", HoloRadar.to_disc(BridgeStation.to_chair(Vector3(0, 0, -5000))).z < -0.1)
	var right_rel := BridgeStation.to_chair(b.inverse() * (pg._windows.deck_to_world(5).basis.x * 5000.0))
	_check("scanner: the pilot's right is right", HoloRadar.to_disc(right_rel).x > 0.1)

	# Standing up under manual control brakes to a stop
	ship.linear_velocity = ship.global_transform.basis.z * -200.0
	_tap(KEY_U)
	await _wait(150)
	_check("manual flight brakes when the pilot stands", ship.linear_velocity.length() < 0.1, "%.1f m/s" % ship.linear_velocity.length())
	_tap(KEY_E)
	await _wait(150)
	_check("back in the chair", pg._bridge.is_seated() and ship.pilot_active)

	_tap(KEY_V)
	await _wait(5)
	_check("V shows the ship from outside", ship.chase_cam.current and not ship.chair_frame and not pg._zones[2].visible and not pg._windows.is_drawing() and pg._radar.visible)
	_tap(KEY_V)
	await _wait(5)
	_check("V comes back to the chair", pg.walk_player.cam.current and pg._bridge.is_seated() and ship.chair_frame)

	# Stand up with the autopilot on
	_tap(KEY_L)
	await _wait(120)
	var v0 := ship.linear_velocity.length()
	_tap(KEY_U)
	await _wait(30)
	_check("standing up is a glide", pg._bridge.is_gliding())
	await _wait(120)
	var p0: Vector3 = pg.sector_root.position
	await _wait(60)
	_check("on foot beside the chair", int(pg._zone_kind) == 2 and pg.walk_player.is_physics_processing() and not pg.walk_player.cam.top_level)
	var bridge_floor := float((pg._zones[2].bridge_anchor()["stand_pos"] as Array)[1]) - 0.15
	_check("player stands on the deck", pg.walk_player.is_on_floor() and absf(pg._zones[2].to_local(pg.walk_player.global_position).y - bridge_floor) < 0.2,
		"%.2f" % pg._zones[2].to_local(pg.walk_player.global_position).y)
	_check("autopilot carries on", ship.autopilot == HeroShip.AutopilotMode.APPROACH_DOCK and ship.linear_velocity.length() > 20.0 and v0 > 20.0)
	_check("the sector moves past", p0.distance_to(pg.sector_root.position) > 10.0, "%.0f m in 1 s" % p0.distance_to(pg.sector_root.position))
	var frames := 0
	while not ship.docked and frames < 12000:
		await _wait(60)
		frames += 60
	_check("it lands by itself with the crew on foot", ship.docked, "%d s" % (frames / 60))
	await _wait(600)
	_check("ship lies on its berth", ship.at_berth() and pg.pad.global_position.length() < 0.05)
	_check("ship knows it is docked", String(root.get_node("GameState").get("ship_location_mode")) == "DOCKED_STATION")

	_tap(KEY_E)
	await _wait(150)
	_check("sits down again", pg._bridge.is_seated() and ship.pilot_active)
	_tap(KEY_E)
	await _wait(120)
	_check("E disembarks from the chair down the stern ramp", int(pg._zone_kind) == 1 and not pg.walk_player.cam.top_level and pg.walk_player.cam.current)
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _ahead() -> Vector3:
	return -ship.global_transform.basis.z


## How far the nose has moved from `before`, along the window view's right and up.
func _swing(before: Vector3) -> Vector2:
	var cam: Basis = pg._windows.outside_camera().global_transform.basis
	var d := _ahead() - before
	return Vector2(d.dot(cam.x), d.dot(cam.y))


func _wait(n: int) -> void:
	for i in n:
		await physics_frame


func _tap(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	root.push_input(ev)


func _hold(code: Key, frames: int) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = down
		Input.parse_input_event(ev)
		await _wait(frames if down else 2)


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
