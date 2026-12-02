extends SceneTree

## Headless check of the true-scale system in the flight scene: the ship holds still by the station, flies to the Moon
## and Jupiter on the cruise autopilot, and comes back to the station.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/solar_flight_test.gd

var pg: Node
var ship: HeroShip
var failures := 0


func _initialize() -> void:
	# Full shields, so their recharge does not read as a change in "no damage" checks
	root.get_node("GameState").set("shield_hp", int(root.get_node("GameState").get("shield_max")))
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	ship = pg.get_node("HeroShip") as HeroShip
	_run()


func _run() -> void:
	await _wait(30)
	ship.linear_velocity = Vector3.ZERO
	var st0: Vector3 = pg._station_rel()
	var earth0: Vector3 = pg._solar.body("Earth")["rel"]
	var sky0: float = pg._sky_angle()
	await _wait(120)
	var st_d: float = st0.distance_to(pg._station_rel())
	var e_d: float = earth0.distance_to(pg._solar.body("Earth")["rel"])
	_check("beside the station, it and Earth hold still", st_d < 1.0 and e_d < 1.0, "%.3f m, %.3f m" % [st_d, e_d])
	_check("and the sky goes round", absf(wrapf(pg._sky_angle() - sky0, -PI, PI) + OrbitFrame.OMEGA * 2.0) < 0.002)
	_check("light comes from the Sun", pg.sun.global_transform.basis.z.angle_to((pg._solar.body("Sun")["rel"] as Vector3).normalized()) < 0.001)
	_check("placeholder planet and moon are gone", pg.sector_root.get_node_or_null("DistantPlanet") == null and pg.sector_root.get_node_or_null("DistantMoon") == null)

	# From the same spot to everything, with the station and Earth in the way of some of them
	for n: String in ["SUN", "MERCURY", "VENUS", "MARS", "SATURN", "URANUS", "NEPTUNE"]:
		pg._set_ship_logical_pos(Vector3(4800.0, 1900.0, 20800.0))
		ship.linear_velocity = Vector3.ZERO
		await _cruise_to(n, 260)  # Saturn from low orbit goes round Earth first: about 224 s at 1:10
	pg._set_ship_logical_pos(Vector3(-9000.0, 4000.0, -3000.0))
	ship.linear_velocity = Vector3.ZERO
	await _cruise_to("MOON", 120)
	# At 1:10 the cruise stops at the Moon's stop distance (about 437 km from its centre, ~46 degrees across)
	var moon: Dictionary = pg._solar.body("Moon")
	_check("Moon fills the view", float(moon["dist"]) < SolarNav.stop_distance(float(moon["r"]), false) + SolarNav.ARRIVE_M + 1000.0,
		"%.0f km" % (float(moon["dist"]) / 1000.0))
	await _cruise_to("JUPITER", 240)
	var j: Vector3 = pg._solar.body("Jupiter")["rel"]
	await _wait(120)
	var j_d: float = j.distance_to(pg._solar.body("Jupiter")["rel"])
	_check("at rest by Jupiter, Jupiter holds still", j_d < 400.0, "%.1f m in 2 s" % j_d)
	_check("station is not drawn from here", not pg.sector_root.visible)

	# Home again
	await _cruise_to("SLOT", 400)
	_check("back with the station", not pg._far and pg.sector_root.visible and pg.sector_root.scale.is_equal_approx(Vector3.ONE), "%.1f km" % (pg._station_rel().length() / 1000.0))
	ship.toggle_auto_dock()
	_check("auto-dock takes it from here", ship.autopilot == HeroShip.AutopilotMode.APPROACH_DOCK)
	var f := 0
	while not ship.docked and f < 16000:
		await _wait(60)
		f += 60
	_check("docks", ship.docked, "%d s" % (f / 60))
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _cruise_to(short: String, limit_s: int) -> void:
	for i in pg.waypoints.size():
		if pg.waypoints[i]["short"] == short:
			pg.active_wp_idx = i
	await _wait(2)
	var eta: float = pg._cruise_eta()
	ship.autopilot = HeroShip.AutopilotMode.ORBITAL_CRUISE
	var f := 0
	var min_gap := INF
	var top := 0.0
	var hull0 := int(root.get_node("GameState").get("hull_hp")) + int(root.get_node("GameState").get("shield_hp"))
	while ship.autopilot == HeroShip.AutopilotMode.ORBITAL_CRUISE and f < limit_s * 60:
		await physics_frame
		f += 1
		min_gap = minf(min_gap, ship.body_gap_m)
		top = maxf(top, ship.linear_velocity.length())
	_check("cruise to %s arrives" % short, ship.autopilot == HeroShip.AutopilotMode.MANUAL and min_gap > SolarNav.MIN_ALTITUDE_M + 50.0 and int(root.get_node("GameState").get("hull_hp")) + int(root.get_node("GameState").get("shield_hp")) == hull0,
		"%.0f s, estimate %.0f s, top %s, closest surface %.1f km, left %s" % [f / 60.0, eta, SpaceUI.format_speed(top), min_gap / 1000.0,
		SpaceUI.format_dist(ship.cruise_target_pos.length() - ship.cruise_stop_m)])


func _wait(n: int) -> void:
	for i in n:
		await physics_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
