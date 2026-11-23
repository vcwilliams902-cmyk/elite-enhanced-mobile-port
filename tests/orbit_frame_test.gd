extends SceneTree

## Headless checks on the station orbit frame (scripts/solar/orbit_frame.gd).
## Run: godot --headless --path <project> --script res://tests/orbit_frame_test.gd

var failures := 0


func _initialize() -> void:
	var earth := OrbitFrame.earth_sector_pos()
	var off := Vector3(1.0, 2.0, 3.0)
	var earth_local := Vector3(SolarBodies.AU_M, 0.0, 0.0)  # Earth's place in the solar frame at the frozen day

	# Orbit off: the Sun sits at the given offset, no rotation.
	var t_off := OrbitFrame.sun_sector_transform(false, 123.0, off)
	_check("orbit off keeps the Sun where it was", t_off.origin.is_equal_approx(off))
	_check("orbit off has no rotation", t_off.basis.is_equal_approx(Basis.IDENTITY))

	# Orbit on: Earth stays on the same point in the sector for any time.
	var max_err := 0.0
	var max_sun_dist_err := 0.0
	for i in 24:
		var t := 15.0 * float(i)
		var tr := OrbitFrame.sun_sector_transform(true, t, Vector3.ZERO)
		var earth_now := tr * earth_local
		max_err = maxf(max_err, earth_now.distance_to(earth))
		var sun_to_earth := earth.distance_to(tr.origin)
		max_sun_dist_err = maxf(max_sun_dist_err, absf(sun_to_earth - SolarBodies.AU_M))
	# Vector3 is 32-bit: at ~600 km from the origin one step is a few cm, so allow half a metre of rounding.
	_check("Earth stays fixed while the orbit runs", max_err < 0.5, "%.4f m off" % max_err)
	_check("Sun stays one AU from Earth", max_sun_dist_err < 0.5, "%.4f m off" % max_sun_dist_err)

	# Orbit on: the Sun really moves (swings around Earth), and comes back after one period.
	var a := OrbitFrame.sun_sector_transform(true, 0.0, Vector3.ZERO).origin
	var b := OrbitFrame.sun_sector_transform(true, OrbitFrame.ORBIT_PERIOD_S * 0.25, Vector3.ZERO).origin
	var c := OrbitFrame.sun_sector_transform(true, OrbitFrame.ORBIT_PERIOD_S, Vector3.ZERO).origin
	_check("Sun moves during the orbit", a.distance_to(b) > 1000.0, "%.0f m" % a.distance_to(b))
	_check("Sun is back after one period", a.distance_to(c) < 1.0, "%.3f m" % a.distance_to(c))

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
