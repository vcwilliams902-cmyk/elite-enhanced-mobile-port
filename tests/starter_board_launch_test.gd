extends SceneTree

## Headless check of the Starter Corvette loop: start docked and on foot, board straight to the helm (no walkable
## interior since the coalition-privateer GDD), cockpit holograms, the orbit camera, lift off and
## auto-launch out of the station. Fails if a SceneFade layer appears after boarding.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/starter_board_launch_test.gd

var pg: Node
var ship
var failures := 0
var fades_seen := 0


func _initialize() -> void:
	# This starts on foot in the hangar, which only exists while SpacePlayground.WALKABLE_INTERIORS is on
	var consts: Dictionary = (load("res://scripts/space_playground.gd") as GDScript).get_script_constant_map()
	if not bool(consts.get("WALKABLE_INTERIORS", true)):
		print("SKIP: walkable interiors are off (SpacePlayground.WALKABLE_INTERIORS); docking opens the station menu")
		print("SUMMARY: SKIPPED")
		quit(0)
		return
	root.get_node("GameState").set("spawn_in_promenade", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	ship = pg.get_node("HeroShip")
	_run()


func _run() -> void:
	await _wait(90)
	var zones: Dictionary = (load("res://scripts/space_playground.gd") as GDScript).get_script_constant_map()["Zone"]
	var z0 := int(pg._zone_kind)
	_check("starter ship docked, on foot in the hangar", ship.is_starter_ship and ship.docked and (z0 == int(zones["HANGAR"]) or z0 == int(zones["PROMENADE"])), "zone %d" % z0)

	# Board: no walkable interior any more (coalition-privateer GDD), boarding goes straight to the helm
	pg.call("_begin_transition", "launch", 0)
	await _wait(90)
	_check("seated at the helm", int(pg._zone_kind) == int(zones["FLIGHT"]) and ship.pilot_active and ship.use_cockpit_cam and ship.cockpit_cam.current)
	_check("still docked on the pad after boarding", ship.docked)
	var eye: Vector3 = ship.cockpit_cam.global_position
	var seat: Vector3 = ship.global_transform * ship.cockpit_base_pos
	_check("cockpit eye is in the pilot's seat", eye.distance_to(seat) < 0.2, "%.2f m" % eye.distance_to(seat))
	fades_seen = 0  # boarding fades; everything from the helm out of the station must not

	# Cockpit holograms: 3D scanner and NAV / SHIP panels come up in the seat, the flat radar steps aside
	await _wait(60)
	var holo = ship.cockpit_holo
	_check("cockpit holograms up while seated", holo != null and holo.power > 0.99 and holo.radar.visible, "power %.2f" % (holo.power if holo else -1.0))
	_check("flat 2D radar hidden behind the holo scanner", not pg._radar.visible)
	var shown := 0
	if holo != null:
		for c in holo.radar._contacts:
			if (c["root"] as Node3D).visible:
				shown += 1
	_check("scanner shows contacts", shown > 0, "%d" % shown)
	_check("holo panels have readouts", holo != null and holo.nav_page.rows.size() > 3 and holo.ship_page.rows.size() > 3)
	# Glass canopy: the forward holo viewscreen is off on purpose (StarterCockpitHolo.viewscreen_enabled), so the
	# pilot looks through the glass and the flat 2D reticle stays up
	_check("no holo viewscreen behind the glass canopy", holo != null and not holo.viewscreen_enabled and not holo._screen.visible and holo._view_vp.render_target_update_mode == SubViewport.UPDATE_DISABLED)
	_check("2D reticle shown in the glass cockpit", pg._reticle.visible)

	# Orbit camera
	_tap(KEY_V)
	await _wait(10)
	var d: float = ship.chase_cam.global_position.distance_to(ship.global_transform * ship.orbit_target)
	_check("orbit camera is close to the ship", ship.chase_cam.current and d > 40.0 and d < 65.0, "%.1f m" % d)
	var dist0: float = ship.orbit_dist
	var up_off: float = (ship.chase_cam.global_position - ship.global_position).dot(ship.global_transform.basis.y)
	_check("orbit camera above the deck while docked", up_off > 1.0, "%.1f m" % up_off)
	_check("holograms off in the outside view", holo == null or not holo.want_on)
	_check("2D reticle returns in chase view", pg._reticle.visible)
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	root.push_input(mb)
	await _wait(3)
	_check("wheel zooms in", ship.orbit_dist < dist0 - 1.0, "%.1f -> %.1f" % [dist0, ship.orbit_dist])

	# Lift off and auto-launch out of the station
	_tap(KEY_L)
	var left := false
	var max_alt := 0.0
	var alt0: float = ship.pad_altitude()
	for i in 60 * 150:
		await physics_frame
		if ship.dock_target != null:
			max_alt = maxf(max_alt, ship.pad_altitude())
		if int(ship.region) == 0 and not ship.docked and ship.undock_t < 0.0:
			left = true
			break
	_check("lifted off the pad", max_alt - alt0 > 10.0, "%.0f m" % (max_alt - alt0))
	_check("flew out of the station to open space", left, "region %d" % int(ship.region))

	# Back to the cockpit view in flight
	_tap(KEY_V)
	await _wait(60)
	_check("holograms back on in flight cockpit view", holo != null and holo.power > 0.99 and holo.want_on)

	_check("no fade from the helm out to space", fades_seen == 0, "%d" % fades_seen)
	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _wait(n: int) -> void:
	for i in n:
		await physics_frame


func _key(code: Key, down: bool) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	return ev


func _tap(code: Key) -> void:
	root.push_input(_key(code, true))
	root.push_input(_key(code, false))


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1


func _physics_process(_delta: float) -> bool:
	if root.get_node_or_null("SceneFadeLayer") != null:
		fades_seen += 1
	return false
