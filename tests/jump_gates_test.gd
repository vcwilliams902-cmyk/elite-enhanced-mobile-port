extends SceneTree

## Sol's jump gates: where they are, which way they face, their tints and signs, their solid frame, and a cruise out
## to one from the station.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/jump_gates_test.gd

var failures := 0


func _initialize() -> void:
	_rules()
	_flight()


func _rules() -> void:
	var gates := JumpGates.new()
	root.add_child(gates)
	gates.build()
	_check("two gates", gates.gates.size() == 2, str(gates.gates.size()))
	var stars := StarmapData.load_stars()
	var neptune := SolarBodies.orbit_m(SolarBodies.find("Neptune"))
	for g: Dictionary in gates.gates:
		var label := String(g["label"])
		var p := g["pos"] as Vec3D
		var at := Vector3(p.x, p.y, p.z)
		_check("%s gate is past Neptune" % label, at.length() > neptune * 1.2, "%.1f AU" % (at.length() / SolarBodies.AU_M))
		var star: Dictionary = JumpGates._find_star(stars, String(g["star"]))
		var dir := JumpGates.sol_direction(star["pos"])
		_check("%s gate lies towards its star" % label, at.normalized().angle_to(dir) < 0.001)
		var b := g["basis"] as Basis
		_check("%s gate's entry faces the Sun" % label, b.z.dot(-at.normalized()) > 0.999)
		_check("%s gate is upright" % label, b.y.dot(Vector3.UP) > 0.0)
		var sign := (g["root"] as Node).get_node_or_null("DestinationSign") as Label3D
		_check("%s gate's sign reads its star" % label, sign != null and sign.text == label)
		_check("%s gate has a vortex" % label, g["vortex"] != null)
	var wolf: Dictionary = gates.gates[0]
	var cen: Dictionary = gates.gates[1]
	_check("Wolf 359 is red, Alpha Centauri gold", (wolf["tint"] as Color).g < 0.3 and (cen["tint"] as Color).g > 0.6)
	_check("the two gates are far apart", (wolf["pos"] as Vec3D).minus(cen["pos"]).length() > SolarBodies.AU_M * 20.0)
	# Ecliptic latitude: Wolf 359 sits near the ecliptic, Alpha Centauri well south of it
	var wolf_lat := rad_to_deg(asin(JumpGates.sol_direction(JumpGates._find_star(stars, "Wolf 359")["pos"]).y))
	var cen_lat := rad_to_deg(asin(JumpGates.sol_direction(JumpGates._find_star(stars, "Rigil Kentaurus")["pos"]).y))
	_check("Wolf 359 lies near the ecliptic", absf(wolf_lat) < 5.0, "%.1f deg" % wolf_lat)
	_check("Alpha Centauri lies far south", cen_lat < -35.0, "%.1f deg" % cen_lat)

	# The frame is solid, the opening is not
	_check("through the middle is clear", JumpGates.frame_push(Vector3(0, 0, 5)) == Vector3.ZERO)
	_check("through the opening's edge is clear", JumpGates.frame_push(Vector3(110, 0, 0)) == Vector3.ZERO)
	_check("in front is clear", JumpGates.frame_push(Vector3(160, 0, 40)) == Vector3.ZERO)
	_check("outside the frame is clear", JumpGates.frame_push(Vector3(260, 0, 0)) == Vector3.ZERO)
	var hit := JumpGates.frame_push(Vector3(0, 140, 10))
	_check("into the top beam from the front pushes back out the front", is_equal_approx(hit.z, JumpGates.FRAME_HALF_DEPTH_M - 10.0))
	_check("into a beam from behind pushes out the back", JumpGates.frame_push(Vector3(-150, 0, -6)).z < 0.0)
	gates.queue_free()


func _flight() -> void:
	var pg := (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	var ship := pg.get_node("HeroShip") as HeroShip
	await _wait(30)
	var names: Array[String] = []
	for wp: Dictionary in pg.waypoints:
		if wp.has("gate"):
			names.append(String(wp["short"]))
	_check("gates are nav targets", names == ["GATE WOLF 359", "GATE ALPHA CENTAURI"], str(names))

	# Out to the Wolf 359 gate on the cruise autopilot
	pg._set_ship_logical_pos(Vector3(4800.0, 1900.0, 20800.0))
	ship.linear_velocity = Vector3.ZERO
	for i in pg.waypoints.size():
		if pg.waypoints[i]["short"] == "GATE WOLF 359":
			pg.active_wp_idx = i
	await _wait(2)
	var eta: float = pg._cruise_eta()
	ship.autopilot = HeroShip.AutopilotMode.ORBITAL_CRUISE
	var f := 0
	while ship.autopilot == HeroShip.AutopilotMode.ORBITAL_CRUISE and f < 400 * 60:
		await physics_frame
		f += 1
	var g: Dictionary = pg._gates.gates[0]
	var d := float(g["dist"])
	_check("cruise to the Wolf 359 gate arrives", ship.autopilot == HeroShip.AutopilotMode.MANUAL and d < JumpGates.STOP_M + SolarNav.ARRIVE_M + 500.0,
		"%.0f s, estimate %.0f s, %.1f km from the gate" % [f / 60.0, eta, d / 1000.0])
	var local: Vector3 = pg._gates.to_gate_local(0, pg._sol_to_world)
	_check("and it is on the entry side", local.z > 0.0, "%.0f m" % local.z)
	_check("the gate is drawn full size", (g["root"] as Node3D).visible and is_equal_approx((g["root"] as Node3D).scale.x, 1.0))
	_check("the sector label names the gate", pg._sector_label() == "SOL // WOLF 359 GATE", pg._sector_label())
	var v := g["vortex"] as Node3D
	var a0 := v.rotation.z
	await _wait(30)
	_check("the vortex turns", absf(v.rotation.z - a0) > 0.05)

	# Fly into the top beam: pushed back out, not through
	ship.linear_velocity = Vector3.ZERO
	var gate_to_world: Basis = pg._sol_to_world * (g["basis"] as Basis)
	var ship_local := Vector3(0.0, 140.0, 60.0)
	pg._move_ship(gate_to_world * (ship_local - pg._gates.to_gate_local(0, pg._sol_to_world)))
	pg._locate_ship()
	ship.linear_velocity = gate_to_world * Vector3(0.0, 0.0, -150.0)
	await _wait(90)
	local = pg._gates.to_gate_local(0, pg._sol_to_world)
	_check("the frame stops a ship", local.z >= JumpGates.FRAME_HALF_DEPTH_M - 1.0, "z %.1f m" % local.z)

	# Through the middle: nothing in the way
	ship.linear_velocity = Vector3.ZERO
	pg._move_ship(gate_to_world * (Vector3(0.0, 0.0, 60.0) - local))
	pg._locate_ship()
	ship.linear_velocity = gate_to_world * Vector3(0.0, 0.0, -150.0)
	await _wait(90)
	local = pg._gates.to_gate_local(0, pg._sol_to_world)
	_check("a ship passes through the opening", local.z < -50.0, "z %.1f m" % local.z)

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _wait(n: int) -> void:
	for i in n:
		await physics_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
