extends SceneTree

## Headless checks on the Sol system rules and bodies.
## Run: godot --headless --path <project> --script res://tests/solar_system_test.gd

var failures := 0


func _initialize() -> void:
	var sun_r := SolarBodies.SUN_R_M

	# Heat bands
	_check("inside burn radius burns", SunRules.heat_state(0.5 * sun_r, sun_r) == SunRules.Heat.BURNING)
	_check("at surface burns", SunRules.heat_state(1.0 * sun_r, sun_r) == SunRules.Heat.BURNING)
	_check("between burn and warn is hot", SunRules.heat_state(2.0 * sun_r, sun_r) == SunRules.Heat.WARNING)
	_check("beyond warn is safe", SunRules.heat_state(3.5 * sun_r, sun_r) == SunRules.Heat.SAFE)
	_check("burn damage only inside burn radius", SunRules.burn_dps(1.1 * sun_r, sun_r) > 0.0 and SunRules.burn_dps(2.0 * sun_r, sun_r) == 0.0)
	_check("heat fraction 0 when safe", is_equal_approx(SunRules.heat_fraction(4.0 * sun_r, sun_r), 0.0))
	_check("heat fraction 1 when burning", is_equal_approx(SunRules.heat_fraction(0.5 * sun_r, sun_r), 1.0))
	var mid := SunRules.heat_fraction(2.1 * sun_r, sun_r)
	_check("heat fraction rises smoothly", mid > 0.0 and mid < 1.0, "%.3f" % mid)

	# Jump arrival must be safe and on the star's side, not inside it.
	var arrive := SunRules.jump_in_position(sun_r)
	_check("jump arrival is outside the warn band", SunRules.heat_state(arrive.length(), sun_r) == SunRules.Heat.SAFE)
	_check("jump arrival is not at the centre", arrive.length() > sun_r)

	# Bodies
	var names: Array[String] = []
	var last_orbit := 0.0
	for b: Dictionary in SolarBodies.BODIES:
		names.append(str(b["name"]))
		var orbit := SolarBodies.orbit_m(b)
		_check("%s orbits further out than the last body" % b["name"], orbit > last_orbit)
		last_orbit = orbit
		_check("%s has a texture file" % b["name"], FileAccess.file_exists(SolarBodies.TEX_DIR + str(b["tex"])) or ResourceLoader.exists(SolarBodies.TEX_DIR + str(b["tex"])))
	_check("eight planets", names.size() == 8, str(names))

	var saturn := SolarBodies.find("Saturn")
	_check("Saturn has rings", saturn.get("rings", false))
	_check("Saturn is a gas giant", saturn["kind"] == "gas")
	_check("Jupiter, Saturn, Uranus, Neptune are gas giants", ["Jupiter", "Saturn", "Uranus", "Neptune"].all(
		func(n: String) -> bool: return SolarBodies.find(n)["kind"] == "gas"))
	_check("Earth is the size reference", is_equal_approx(SolarBodies.radius_m(SolarBodies.find("Earth")), SolarBodies.EARTH_R_M))
	_check("Saturn rings reach outside the planet", SolarBodies.RING_OUTER_R > SolarBodies.RING_INNER_R and SolarBodies.RING_INNER_R > 1.0)

	if failures == 0:
		print("solar_system tests: all passed")
	else:
		print("solar_system tests: %d failed" % failures)
	quit(failures)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		print("  FAIL", label, " ", detail)
