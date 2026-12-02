extends SceneTree

## Headless checks on the Sol system rules and bodies.
## Run: godot --headless --path <project> --script res://tests/solar_system_test.gd

var failures := 0


func _initialize() -> void:
	var sun_r := SolarBodies.SUN_R_M

	# Heat bands
	_check("inside burn radius burns", SunRules.heat_state(0.5 * sun_r, sun_r) == SunRules.Heat.BURNING)
	_check("at surface burns", SunRules.heat_state(1.0 * sun_r, sun_r) == SunRules.Heat.BURNING)
	_check("between burn and warn is hot", SunRules.heat_state(1.10 * sun_r, sun_r) == SunRules.Heat.WARNING)
	_check("beyond warn is safe", SunRules.heat_state(1.18 * sun_r, sun_r) == SunRules.Heat.SAFE)
	_check("burn damage only inside burn radius", SunRules.burn_dps(1.03 * sun_r, sun_r) > 0.0 and SunRules.burn_dps(1.10 * sun_r, sun_r) == 0.0)
	_check("heat fraction 0 when safe", is_equal_approx(SunRules.heat_fraction(1.18 * sun_r, sun_r), 0.0))
	_check("heat fraction 1 when burning", is_equal_approx(SunRules.heat_fraction(0.5 * sun_r, sun_r), 1.0))
	var mid := SunRules.heat_fraction(1.10 * sun_r, sun_r)
	_check("heat fraction rises smoothly", mid > 0.0 and mid < 1.0, "%.3f" % mid)

	# Jump arrival must be safe and on the star's side, not inside it.
	var arrive := SunRules.jump_in_position(sun_r)
	_check("jump arrival is outside the warn band", SunRules.heat_state(arrive.length(), sun_r) == SunRules.Heat.SAFE)
	_check("jump arrival is not at the centre", arrive.length() > sun_r)

	# One scale for everything
	var planets := 0
	var moons := 0
	var dwarfs := 0
	var comets := 0
	var last_orbit := 0.0
	for b: Dictionary in SolarBodies.BODIES:
		_check("%s has a texture file" % b["name"], ResourceLoader.exists(SolarBodies.TEX_DIR + str(b["tex"])))
		var kind := String(b.get("kind", ""))
		if b.has("parent"):
			moons += 1
			continue
		if kind == "dwarf":
			dwarfs += 1
			continue
		if kind == "comet":
			comets += 1
			continue
		planets += 1
		var orbit := SolarBodies.orbit_m(b)
		_check("%s orbits further out than the last planet" % b["name"], orbit > last_orbit)
		last_orbit = orbit
	_check("eight major planets", planets == 8, str(planets))
	_check("major moons populated (>= 10)", moons >= 10, str(moons))
	_check("dwarf planets populated (>= 3)", dwarfs >= 3, str(dwarfs))
	_check("well-known comets populated (>= 3)", comets >= 3, str(comets))
	var au_km := SolarBodies.AU_M / 1000.0
	_check("1 AU is about 14,959,787 km", absf(au_km - 14959787.0) < 1000.0, "%.0f km" % au_km)
	_check("Sun and orbits share Earth's scale", absf(sun_r / SolarBodies.EARTH_R_M - 695700.0 / 6371.0) < 0.01)
	var sun_deg := rad_to_deg(2.0 * asin(sun_r / SolarBodies.AU_M))
	_check("Sun looks its real size from Earth", absf(sun_deg - 0.533) < 0.005, "%.3f deg" % sun_deg)
	var earth := SolarBodies.position(SolarBodies.find("Earth"), 0.0)
	var moon := SolarBodies.position(SolarBodies.find("Moon"), 0.0)
	_check("Moon is 4,140 km from Earth", absf(moon.minus(earth).length() / 1000.0 - 4140.0) < 20.0, "%.1f km" % (moon.minus(earth).length() / 1000.0))
	var saturn_def := SolarBodies.find("Saturn")
	var saturn_pos := SolarBodies.position(saturn_def, 0.0)
	var saturn_normal := Basis(Vector3.BACK, deg_to_rad(float(saturn_def["tilt_deg"]))) * Vector3.UP
	for m_name: String in ["Enceladus", "Rhea", "Titan"]:
		var m_pos := SolarBodies.position(SolarBodies.find(m_name), 0.0)
		var off_plane := absf(m_pos.minus(saturn_pos).dot(saturn_normal)) / m_pos.minus(saturn_pos).length()
		_check("%s orbits in Saturn's ring plane" % m_name, off_plane < 1e-5, "%.6f" % off_plane)
	var neptune := SolarBodies.position(SolarBodies.find("Neptune"), 0.0)
	var near_neptune := neptune.plus(Vector3(1.0, 0.0, 0.0))
	_check("a metre is still a metre at Neptune", absf(near_neptune.minus(neptune).x - 1.0) < 0.01, "%.4f" % near_neptune.minus(neptune).x)
	for b: Dictionary in SolarBodies.BODIES:
		if b["name"] in ["Earth", "Moon"]:
			continue
		var d := SolarBodies.position(b, 0.0).minus(earth).length()
		_check("%s is a point in Earth's sky" % b["name"], rad_to_deg(2.0 * asin(SolarBodies.radius_m(b) / d)) < 0.02)

	# Drawing far things nearer and smaller
	var last := 0.0
	for km: float in [10.0, 169.0, 170.0, 171.0, 500.0, 5000.0, 2.0e5, 3.0e6, 2.1e7]:
		var ext := km * 1000.0
		var drawn := ext * SolarSystem.render_scale(ext)
		_check("%.0f km draws inside the far plane, in order" % km, drawn <= SolarSystem.SHELL_M and drawn >= last, "%.3f km" % (drawn / 1000.0))
		last = drawn
	_check("no pop where the copy takes over", absf(SolarSystem.render_scale(SolarSystem.REAL_M) - SolarSystem.render_scale(SolarSystem.REAL_M + 1.0)) < 1e-4)
	_check("far planets show a glint, near ones do not", SolarSystem.glint_strength(0.017) == 1.0 and SolarSystem.glint_strength(2.0) == 0.0)

	# Drawn size and direction match the true ones, for every body, from near Earth
	var sys := SolarSystem.new()
	root.add_child(sys)
	sys.build()
	var here := earth.plus(Vector3(0.0, -OrbitFrame.earth_sector_pos().y, 0.0))
	sys.locate(here, Basis.IDENTITY)
	sys.draw_view(Basis.IDENTITY)
	for e: Dictionary in sys.bodies:
		var node := e["root"] as Node3D
		var ratio := (node.transform.basis.x.length() / node.position.length()) / (float(e["r"]) / float(e["dist"]))
		_check("%s is drawn at its true apparent size and place" % e["name"],
			absf(ratio - 1.0) < 1e-3 and node.position.normalized().dot((e["rel"] as Vector3).normalized()) > 0.99999, "%.6f" % ratio)

	# Supercruise trips, flown with the autopilot's own law
	# Limits for Sol at 1:10 (2026-11-29): bodies and stop distances are ten times what they were
	for trip: Array in [["Moon", 90.0], ["Mars", 150.0], ["Neptune", 220.0]]:
		var r := _fly(here, trip[0])
		_check("%s trip arrives in time without touching anything" % trip[0], r["arrived"] and r["t"] < float(trip[1]) and r["min_gap"] > 0.0,
			"%.0f s, closest surface %.0f m, estimate %.0f s" % [r["t"], r["min_gap"], r["eta"]])
	# The long way round: Earth between the ship and the target
	var mars := SolarBodies.position(SolarBodies.find("Mars"), 0.0)
	# Start in the station's orbit on the far side of Earth (40 km from the centre is inside Earth at 1:10)
	var behind := earth.plus(-mars.minus(earth).normalized() * (SolarBodies.EARTH_R_M + OrbitFrame.ALTITUDE_M))
	var round_trip := _fly(behind, "Mars")
	_check("flies round Earth when it is in the way", round_trip["arrived"] and round_trip["min_gap"] > 1000.0,
		"%.0f s, closest surface %.0f m" % [round_trip["t"], round_trip["min_gap"]])

	_check("Sun hidden behind a planet", SolarNav.eclipse(Vector3.DOWN, Vector3(0, -40000, 0), 30000.0) > 0.99)
	_check("Sun in the clear", SolarNav.eclipse(Vector3.UP, Vector3(0, -40000, 0), 30000.0) < 0.01)

	# Rings, moons, dwarf planets, comets and kinds
	var saturn := SolarBodies.find("Saturn")
	var jupiter := SolarBodies.find("Jupiter")
	_check("Saturn has rings", saturn.get("rings", false))
	_check("Jupiter has gossamer rings", jupiter.get("rings", false))
	_check("Saturn is a gas giant", saturn["kind"] == "gas")
	_check("Jupiter, Saturn, Uranus, Neptune are gas giants", ["Jupiter", "Saturn", "Uranus", "Neptune"].all(
		func(n: String) -> bool: return SolarBodies.find(n)["kind"] == "gas"))
	_check("Galilean moons orbit Jupiter", ["Io", "Europa", "Ganymede", "Callisto"].all(
		func(n: String) -> bool: return String(SolarBodies.find(n).get("parent", "")) == "Jupiter"))
	_check("Saturnian moons orbit Saturn", ["Enceladus", "Rhea", "Titan"].all(
		func(n: String) -> bool: return String(SolarBodies.find(n).get("parent", "")) == "Saturn"))
	_check("Triton orbits Neptune", String(SolarBodies.find("Triton").get("parent", "")) == "Neptune")
	_check("Charon orbits Pluto", String(SolarBodies.find("Charon").get("parent", "")) == "Pluto")
	var halley_pos := SolarBodies.position(SolarBodies.find("Halley's Comet"), 0.0)
	var halley_au := halley_pos.length() / SolarBodies.AU_M
	_check("Halley's Comet is active in the inner/mid system", halley_au > 0.6 and halley_au < 4.5, "%.2f AU" % halley_au)
	_check("Halley's Comet has an inclined 3D orbit", absf(halley_pos.y) > 1000.0, "%.0f m" % halley_pos.y)
	var halley_entry := sys.body("Halley's Comet")
	_check("Halley's Comet has a rendered tail node", halley_entry.get("comet_tail", null) != null)
	_check("Earth is the size reference", is_equal_approx(SolarBodies.radius_m(SolarBodies.find("Earth")), SolarBodies.EARTH_R_M))
	_check("Saturn rings reach outside the planet", SolarBodies.RING_OUTER_R > SolarBodies.RING_INNER_R and SolarBodies.RING_INNER_R > 1.0)
	_check("Jupiter rings reach outside the planet", SolarBodies.ring_outer_r(jupiter) > SolarBodies.ring_inner_r(jupiter) and SolarBodies.ring_inner_r(jupiter) > 1.0)

	if failures == 0:
		print("solar_system tests: all passed")
	else:
		print("solar_system tests: %d failed" % failures)
	quit(failures)


## Fly from `from` to a body: the cruise autopilot's steering and speed, 60 steps a second.
func _fly(from: Vec3D, target: String) -> Dictionary:
	var bodies: Array[Dictionary] = [{"pos": Vec3D.new(), "r": SolarBodies.SUN_R_M, "name": "Sun"}]
	for b: Dictionary in SolarBodies.BODIES:
		bodies.append({"pos": SolarBodies.position(b, 0.0), "r": SolarBodies.radius_m(b), "name": b["name"]})
	var goal := SolarBodies.position(SolarBodies.find(target), 0.0)
	var stop := SolarNav.stop_distance(SolarBodies.radius_m(SolarBodies.find(target)), false)
	var ship := from.plus(Vector3.ZERO)
	var vel := Vector3.ZERO
	var min_gap := INF
	var eta := -1.0
	for i in 60 * 400:
		var gap := INF
		var obstacles: Array[Dictionary] = []
		for b: Dictionary in bodies:
			var rel := (b["pos"] as Vec3D).minus(ship)
			gap = minf(gap, rel.length() - float(b["r"]))
			obstacles.append({"pos": rel, "r": float(b["r"]) * (SolarBodies.WARN_R if b["name"] == "Sun" else 1.08)})
		min_gap = minf(min_gap, gap)
		var to := goal.minus(ship)
		var remaining := to.length() - stop
		if eta < 0.0:
			eta = SolarNav.eta_s(remaining, gap)
		if remaining < SolarNav.ARRIVE_M:
			return {"arrived": true, "t": i / 60.0, "min_gap": min_gap, "eta": eta}
		var spd := minf(maxf(320.0, remaining * SolarNav.CRUISE_RATE), SolarNav.body_cap(gap))
		vel = vel.move_toward(SolarNav.steer(to, obstacles) * spd, (640.0 + 1.5 * maxf(vel.length(), spd * 0.25)) / 60.0)
		ship.add(vel / 60.0)
	return {"arrived": false, "t": 400.0, "min_gap": min_gap, "eta": eta}


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		print("  FAIL  ", label, " ", detail)
