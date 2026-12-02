extends SceneTree

## Headless check of the Starter Corvette loop with no fades: start on the promenade, walk up the stern ramp to the
## cockpit, sit in the pilot's chair (camera glide), stand up and sit again, the orbit camera, lift off and auto-launch
## out of the station. Fails if a SceneFade layer ever appears.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/starter_board_launch_test.gd

var pg: Node
var ship
var failures := 0
var fades_seen := 0


func _initialize() -> void:
	# This walks the promenade and the boarding ramp, which only exist while SpacePlayground.WALKABLE_INTERIORS is on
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
	var parked: Node3D = pg.habitat.parked_ship
	_check("starter ship on the pad, on foot in the promenade", ship.is_starter_ship and ship.docked and int(pg._zone_kind) == 1 and parked != null and parked.visible)
	var dpos: float = ship.global_position.distance_to(parked.global_position)
	var drot: float = Quaternion(ship.global_transform.basis.orthonormalized()).angle_to(Quaternion(parked.global_transform.basis.orthonormalized()))
	_check("flying ship stands exactly where the parked one is", dpos < 0.05 and drot < 0.002, "%.3f m, %.4f rad" % [dpos, drot])

	# Walk up the stern ramp and through the cabin to the chair
	var pb: Transform3D = parked.global_transform
	pg.walk_player.global_position = pb * Vector3(0.0, 0.35, 17.0)
	pg.walk_player.velocity = Vector3.ZERO
	await _wait(5)
	pg.walk_player.yaw = pg._walker_yaw_facing(-pb.basis.z)
	pg.walk_player.pitch = 0.0
	await _wait(2)
	var fwd: Vector3 = -pg.walk_player.global_transform.basis.z
	_check("walker faces the nose", fwd.dot(-pb.basis.z) > 0.95, "%.3f" % fwd.dot(-pb.basis.z))
	var ev := _key(KEY_W, true)
	Input.parse_input_event(ev)
	var reached := false
	for i in 60 * 20:
		await physics_frame
		var lp: Vector3 = parked.global_transform.affine_inverse() * pg.walk_player.global_position
		if lp.z < -6.0:
			reached = true
			break
	Input.parse_input_event(_key(KEY_W, false))
	await _wait(20)
	var lp2: Vector3 = parked.global_transform.affine_inverse() * pg.walk_player.global_position
	_check("walked up the ramp into the cockpit", reached and lp2.y > 0.8 and absf(lp2.x) < 3.0, "local %s" % lp2)
	_check("chair prompt shows", String(pg.promenade.nearby_station.get("id", "")) == "ship_helm", String(pg.promenade.nearby_station.get("id", "")))

	# Sit down
	_tap(KEY_E)
	await _wait(10)
	_check("sitting is a glide, not a fade", pg._seat_glide_cam != null and pg._seat_glide_cam.current)
	await _wait(60)
	_check("seated at the helm", int(pg._zone_kind) == 0 and ship.pilot_active and ship.use_cockpit_cam and ship.cockpit_cam.current)
	_check("parked copy swapped for the flying ship", not parked.visible and ship.visible)
	var eye: Vector3 = ship.cockpit_cam.global_position
	var seat: Vector3 = ship.global_transform * ship.cockpit_base_pos
	_check("cockpit eye is in the pilot's seat", eye.distance_to(seat) < 0.2, "%.2f m" % eye.distance_to(seat))

	# Stand up and sit back down, still no fade
	_tap(KEY_U)
	await _wait(10)
	var lp3: Vector3 = parked.global_transform.affine_inverse() * pg.walk_player.global_position
	_check("standing up leaves you in the cockpit on foot", int(pg._zone_kind) == 1 and parked.visible and lp3.z < -4.0 and lp3.z > -7.5, "local %s" % lp3)
	await _wait(10)
	_tap(KEY_E)
	await _wait(80)
	_check("seated again", int(pg._zone_kind) == 0 and ship.pilot_active)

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
	_check("holoscreen forward viewer active while seated", holo != null and holo._screen != null and holo._screen.visible and holo._view_vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS and holo.nose_camera != null)
	_check("nose camera positioned ahead of ship nose", holo != null and holo.nose_camera != null and (ship.global_transform.affine_inverse() * holo.nose_camera.global_position).z < -16.1)
	_check("2D reticle yields to holoscreen reticle in cockpit", not pg._reticle.visible)

	# Orbit camera
	_tap(KEY_V)
	await _wait(10)
	var d: float = ship.chase_cam.global_position.distance_to(ship.global_transform * ship.orbit_target)
	_check("orbit camera is close to the ship", ship.chase_cam.current and d > 25.0 and d < 45.0, "%.1f m" % d)
	var up_off: float = (ship.chase_cam.global_position - ship.global_position).dot(ship.global_transform.basis.y)
	_check("orbit camera above the deck while docked", up_off > 1.0, "%.1f m" % up_off)
	_check("holograms off in the outside view", holo == null or not holo.want_on)
	_check("2D reticle returns in chase view", pg._reticle.visible)
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	root.push_input(mb)
	await _wait(3)
	_check("wheel zooms in", ship.orbit_dist < 34.0, "%.1f" % ship.orbit_dist)

	# Stern ramp: down and open on the pad, cut out of the merged interior mesh onto its hinge
	var ramp = ship.stern_ramp
	_check("stern ramp is its own mesh", ramp != null and ramp._ramp_mesh.mesh != null and ramp._ramp_mesh.mesh.get_surface_count() > 0)
	_check("stern ramp open while docked", ramp != null and ramp.is_open())

	# Lift off and auto-launch out of the station
	_tap(KEY_L)
	var left := false
	var max_alt := 0.0
	var alt_at_seal := -1.0
	var alt0: float = ship.pad_altitude()
	var pos0: Vector3 = ship.global_position
	var moved := 0.0
	var sealed_before_rise := true
	for i in 60 * 150:
		await physics_frame
		if ship.dock_target != null:
			max_alt = maxf(max_alt, ship.pad_altitude())
		moved = maxf(moved, ship.global_position.distance_to(pos0))
		if ramp != null:
			if alt_at_seal < 0.0 and ramp.is_sealed():
				alt_at_seal = moved
			if moved > 1.0 and not ramp.is_sealed():
				sealed_before_rise = false
		if int(ship.region) == 0 and not ship.docked and ship.undock_t < 0.0:
			left = true
			break
	_check("lifted off the pad", max_alt - alt0 > 10.0, "%.0f m" % (max_alt - alt0))
	_check("flew out of the station to open space", left, "region %d" % int(ship.region))
	_check("stern ramp sealed before the ship rose off the pad", sealed_before_rise and alt_at_seal >= 0.0 and alt_at_seal < 1.0, "moved %.2f m when sealed" % alt_at_seal)
	_check("stern shutter collider on in flight", ramp != null and not ramp._door_shape.disabled)

	# Stand up in flight and get back into the pilot seat via [E] at helm and via [U]
	_tap(KEY_V)
	await _wait(60)
	_check("holoscreen back on in flight cockpit view", holo != null and holo.power > 0.99 and holo._screen.visible)
	_tap(KEY_U)
	await _wait(10)
	_check("standing up in flight engages interior walk", pg.walking_interior and not ship.pilot_active and pg.walk_player.cam.current)
	_check("helm prompt active after standing up in flight", pg._nearest_interior_station() == "ship_helm")
	_tap(KEY_E)
	await _wait(10)
	_check("pressing E at helm returns to pilot seat in flight", not pg.walking_interior and ship.pilot_active and ship.use_cockpit_cam and ship.cockpit_cam.current)
	_check("stern shutter collider stays on after re-seating in flight", ramp != null and not ramp._door_shape.disabled)
	_tap(KEY_U)
	await _wait(5)
	_tap(KEY_G)
	await _wait(5)
	_check("G toggles zero-G while walking in flight", pg.walking_interior and pg.walk_player.zero_g_active)
	_tap(KEY_U)
	await _wait(10)
	_check("pressing U returns to pilot seat in flight", not pg.walking_interior and ship.pilot_active and ship.cockpit_cam.current and not pg.walk_player.zero_g_active)

	_check("no fade at any point", fades_seen == 0, "%d" % fades_seen)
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
