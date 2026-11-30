extends SceneTree

## Headless checks on the station orbit frame (scripts/solar/orbit_frame.gd).
## Run: godot --headless --path <project> --script res://tests/orbit_frame_test.gd

var failures := 0


func _initialize() -> void:
	var earth := OrbitFrame.earth_sector_pos()
	var earth_sol := OrbitFrame.earth_sol_pos()
	var to_sun := Vector3(-earth_sol.x, -earth_sol.y, -earth_sol.z).normalized()

	var k := OrbitFrame.sol_to_inertial()
	_check("Sol to sector is a plain rotation", k.is_conformal() and absf(k.determinant() - 1.0) < 1e-4)
	_check("the Sun starts where the light always came from", (OrbitFrame.sol_to_sector(0.0) * to_sun).angle_to(OrbitFrame.SUN_DIR_0) < 0.001)
	var quarter := OrbitFrame.sol_to_sector(OrbitFrame.ORBIT_PERIOD_S * 0.25) * to_sun
	_check("the Sun goes round during the orbit", quarter.angle_to(OrbitFrame.SUN_DIR_0) > 0.5)
	_check("and is back after one lap", (OrbitFrame.sol_to_sector(OrbitFrame.ORBIT_PERIOD_S) * to_sun).angle_to(OrbitFrame.SUN_DIR_0) < 0.001)
	var dark := 0
	for i in int(OrbitFrame.ORBIT_PERIOD_S):
		if SolarNav.eclipse(OrbitFrame.sol_to_sector(float(i)) * to_sun, earth, SolarBodies.EARTH_R_M) > 0.5:
			dark += 1
	_check("the station is in sunlight all the way round", dark == 0, "%d s dark" % dark)
	var earth_deg := rad_to_deg(2.0 * asin(SolarBodies.EARTH_R_M / earth.length()))
	_check("Earth fills the view from the station in LEO", earth_deg > 95.0 and earth_deg < 125.0, "%.1f deg" % earth_deg)
	var kepler := TAU * sqrt(pow(earth.length(), 3.0) / (9.81 * SolarBodies.EARTH_R_M * SolarBodies.EARTH_R_M))
	_check("the lap time suits the height", absf(kepler - OrbitFrame.ORBIT_PERIOD_S) < 2.0, "%.0f s" % kepler)

	_check("the ship rides with the station near it", is_equal_approx(OrbitFrame.frame_lock(0.0), 1.0))
	_check("and not at all before the Sol frame takes over", is_equal_approx(OrbitFrame.frame_lock(OrbitFrame.NEAR_M), 0.0))
	# Where the station is drawn, Earth stays 1:1 inside REAL_M and well inside the far shell.
	var ext := maxf(SolarSystem.visible_extent(OrbitFrame.FAR_M + earth.length(), SolarBodies.EARTH_R_M, false), OrbitFrame.FAR_M + 20000.0)
	_check("Earth stays 1:1 while the sector leads", SolarSystem.render_scale(ext) == 1.0, "%.1f km" % (ext / 1000.0))
	_check("Earth fits inside the far shell while the sector leads", ext * SolarSystem.render_scale(ext) <= SolarSystem.SHELL_M)
	_check("Earth dwarfs the station in diameter", SolarBodies.EARTH_R_M * 2.0 > OrbitFrame.STATION_HALF_LENGTH_M * 2.0 * 10.0)

	# Earth lies below the station, on the surface plus the altitude.
	_check("Earth centre is below the station", earth.y < 0.0)
	_check("Earth centre is altitude plus radius from the station", is_equal_approx(earth.length() - SolarBodies.EARTH_R_M, OrbitFrame.ALTITUDE_M))

	# The station must stay clear of the ground. The lowest part of the drum runs along the bottom line
	# (y = -STATION_RADIUS_M) for the full length, so check that line at both ends and in the middle.
	var r_e := SolarBodies.EARTH_R_M
	var worst := INF
	for z: float in [-OrbitFrame.STATION_HALF_LENGTH_M, 0.0, OrbitFrame.STATION_HALF_LENGTH_M]:
		var p := Vector3(0.0, -OrbitFrame.STATION_RADIUS_M, z)
		worst = minf(worst, p.distance_to(earth) - r_e)
	_check("station clears the ground by the minimum", worst >= OrbitFrame.MIN_CLEARANCE_M, "%.0f m clear" % worst)

	if failures == 0:
		print("orbit_frame tests: all passed")
	else:
		print("orbit_frame tests: %d failed" % failures)
	quit(failures)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		print("  FAIL", label, " ", detail)
