extends SceneTree

## Jump gates and jumps: where Sol's gates are, which way they face, their tints and signs, their solid frame, the
## systems at the far end, a cruise out to the Wolf 359 gate, the jump through it and back, and Alpha Centauri.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/jump_gates_test.gd

var failures := 0


func _initialize() -> void:
	_rules()
	_flight()


func _rules() -> void:
	var gates := JumpGates.new()
	root.add_child(gates)
	gates.build(StarSystems.HOME)
	_check("Sol has jump gates", gates.gates.size() >= 2, str(gates.gates.size()))
	var stars := StarmapData.load_stars()
	var neptune := SolarBodies.orbit_m(SolarBodies.find("Neptune"))
	for g: Dictionary in gates.gates:
		var label := String(g["label"])
		var p := g["pos"] as Vec3D
		var at := Vector3(p.x, p.y, p.z)
		_check("%s gate is past Neptune" % label, at.length() > neptune * 1.2, "%.1f AU" % (at.length() / SolarBodies.AU_M))
		var star: Dictionary = StarSystems.find_star(stars, String(g["star"]))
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
	var wolf_lat := rad_to_deg(asin(JumpGates.sol_direction(StarSystems.find_star(stars, "Wolf 359")["pos"]).y))
	var cen_lat := rad_to_deg(asin(JumpGates.sol_direction(StarSystems.find_star(stars, "Rigil Kentaurus")["pos"]).y))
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

	# Through the vortex
	_check("in the front and out the back crosses", JumpGates.crossed_vortex(Vector3(10, -20, 4), Vector3(10, -20, -3)))
	_check("out the back and in the front does not", not JumpGates.crossed_vortex(Vector3(0, 0, -4), Vector3(0, 0, 3)))
	_check("past the opening does not", not JumpGates.crossed_vortex(Vector3(0, 150, 4), Vector3(0, 150, -3)))
	_check("staying in front does not", not JumpGates.crossed_vortex(Vector3(0, 0, 9), Vector3(0, 0, 2)))

	# The far ends
	var w := StarSystems.describe("Wolf 359", stars)
	_check("Wolf 359 is a small red star", float(w["star"]["radius_m"]) < SolarBodies.SUN_R_M * 0.2 and (w["star"]["color"] as Color).g < (w["star"]["color"] as Color).r * 0.4)
	var a := StarSystems.describe("Rigil Kentaurus", stars)
	_check("Alpha Centauri is called that", a["label"] == "Alpha Centauri" and a["star"]["name"] == "Alpha Centauri A")
	var b_star := false
	for body: Dictionary in a["bodies"]:
		b_star = b_star or (body["name"] == "Alpha Centauri B" and bool(body.get("star", false)))
	_check("Alpha Centauri B goes round A", b_star)
	for sys: Dictionary in [w, a]:
		for body: Dictionary in sys["bodies"]:
			if not bool(body.get("star", false)):
				_check("%s has a texture" % body["name"], ResourceLoader.exists(SolarBodies.TEX_DIR + str(body["tex"])))
	gates.rebuild("Wolf 359", stars)
	var sol_gi := gates.gate_to("Sol")
	_check("Wolf 359 has a gate to Sol", sol_gi >= 0 and gates.gates[sol_gi]["label"] == "SOL")
	var home_dir := JumpGates.sol_direction(-(StarSystems.find_star(stars, "Wolf 359")["pos"] as Vector3))
	var wp := gates.gates[sol_gi]["pos"] as Vec3D
	_check("and it lies towards Sol", Vector3(wp.x, wp.y, wp.z).normalized().angle_to(home_dir) < 0.001)
	var arr := gates.arrival(sol_gi)
	_check("arrivals come out in front of it, heading in", (arr["pos"] as Vec3D).minus(wp).dot(arr["dir"]) > 1000.0 and (arr["dir"] as Vector3).dot(-home_dir) > 0.99)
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
	_check("gates are nav targets", names.has("GATE WOLF 359") and names.has("GATE ALPHA CENTAURI"), str(names))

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
	var rot0 := v.rotation.z
	var a0 := float(g.get("vortex_angle", 0.0))
	await _wait(30)
	_check("the vortex texture turns", absf(float(g.get("vortex_angle", 0.0)) - a0) > 0.05)
	_check("the vortex polygon stays locked to the hex frame", is_equal_approx(v.rotation.z, rot0))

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

	# Through the middle: the jump to Wolf 359
	await _fly_through(pg, ship, 0)
	_check("flying through the vortex starts the jump", pg._jumping)
	await _wait(240)
	_check("the jump is over", not pg._jumping and pg.get_node_or_null("JumpLayer") == null)
	_check("now in Wolf 359", pg._solar.system["name"] == "Wolf 359" and GameState_current(pg) == "Wolf 359")
	_check("its star is drawn", pg._solar.bodies[0]["name"] == "Wolf 359" and pg._solar.bodies[0]["star"])
	var back: int = pg._gates.gate_to("Sol")
	local = pg._gates.to_gate_local(back, pg._sol_to_world)
	_check("came out in front of the gate home", local.z > 1000.0 and Vector2(local.x, local.y).length() < 100.0, str(local))
	_check("heading in, away from it", ship.linear_velocity.dot(-(pg._gates.gates[back]["rel"] as Vector3)) > 0.0)
	_check("facing the way it is going", (-ship.global_transform.basis.z).dot(ship.linear_velocity.normalized()) > 0.99)
	_check("Wolf 359 has its own Outpost base", pg._has_station and pg.station_ext.archetype == "OUTPOST", pg.station_ext.archetype)
	_check("the sector label says where", pg._sector_label() == "WOLF 359 // SOL GATE", pg._sector_label())
	var targets: Array[String] = []
	for wp2: Dictionary in pg.waypoints:
		if pg._is_far_wp(wp2):
			targets.append(String(wp2["short"]))
	_check("targets are this system's", targets[0] == "WOLF 359" and targets.has("GATE SOL") and not targets.has("EARTH"), str(targets))
	var before: int = pg.active_wp_idx
	pg._cycle_target(false)
	_check("can target Wolf 359's station", pg.active_wp_idx != before)
	await _wait(60)
	_check("nothing is near enough to burn", int(root.get_node("GameState").get("hull_hp")) > 0)

	# And home again through Wolf 359's gate
	await _fly_through(pg, ship, back)
	await _wait(240)
	_check("home in Sol", pg._solar.system["name"] == "Sol" and pg._solar.body("Earth").size() > 0)
	local = pg._gates.to_gate_local(pg._gates.gate_to("Wolf 359"), pg._sol_to_world)
	_check("out of Sol's Wolf 359 gate", local.z > 1000.0, str(local))
	for i in pg.waypoints.size():
		if pg.waypoints[i]["short"] == "SLOT":
			pg.active_wp_idx = i
	await _wait(2)
	ship.autopilot = HeroShip.AutopilotMode.ORBITAL_CRUISE
	f = 0
	while ship.autopilot == HeroShip.AutopilotMode.ORBITAL_CRUISE and f < 400 * 60:
		await physics_frame
		f += 1
	_check("cruises back to the station", pg.sector_root.visible and pg._station_rel().length() < 80000.0, "%.0f s, %.1f km" % [f / 60.0, pg._station_rel().length() / 1000.0])

	# Alpha Centauri, straight there
	pg._jump_to("Rigil Kentaurus")
	_check("in Alpha Centauri", pg._sector_label().begins_with("ALPHA CENTAURI //"), pg._sector_label())
	_check("both stars are drawn", pg._solar.body("Alpha Centauri B").get("star", false) == true)
	_check("by its gate home", pg._gates.gates[pg._gates.gate_to("Sol")]["dist"] < 2000.0)
	pg._jump_to("Sol")
	_check("and back", pg._in_home())

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


## Put the ship 60 m in front of gate `i`'s vortex and fly it straight through.
func _fly_through(pg: Node, ship: HeroShip, i: int) -> void:
	ship.linear_velocity = Vector3.ZERO
	ship.autopilot = HeroShip.AutopilotMode.MANUAL
	var g: Dictionary = pg._gates.gates[i]
	var to_world: Basis = pg._sol_to_world * (g["basis"] as Basis)
	pg._move_ship(to_world * (Vector3(0.0, 0.0, 60.0) - pg._gates.to_gate_local(i, pg._sol_to_world)))
	pg._locate_ship()
	pg._gate_local_prev.clear()
	ship.linear_velocity = to_world * Vector3(0.0, 0.0, -150.0)
	var f := 0
	while not pg._jumping and f < 120:
		await physics_frame
		f += 1


func GameState_current(pg: Node) -> String:
	return String(pg.get_node("/root/GameState").get("current_system"))


func _wait(n: int) -> void:
	for i in n:
		await physics_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
