extends SceneTree

## Resource gathering zones: Sol hand-crafted zones (Main Asteroid Belt, Saturn Outer Ice, Saturn Core Pocket),
## Saturn ring-plane Vec3D placement, and deterministic auto-generated zones across neighboring star systems.
## Run: godot --headless --path <project> --script res://tests/resource_zones_test.gd

var failures := 0


func _initialize() -> void:
	_sol_zones()
	_galaxy_zones()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _sol_zones() -> void:
	var solar := SolarSystem.new()
	root.add_child(solar)
	solar.build()
	solar.set_time_days(OrbitFrame.FROZEN_DAY)

	var zones := ResourceZones.zones_for_system(solar.system)
	_check("Sol has 6 hand-crafted resource zones", zones.size() == 6, str(zones.size()))

	var saturn := solar.body("Saturn")
	var jupiter := solar.body("Jupiter")
	var halley := solar.body("Halley's Comet")
	_check("Saturn, Jupiter, and Halley's Comet exist in Sol", not saturn.is_empty() and not jupiter.is_empty() and not halley.is_empty())
	var sat_pos := saturn["pos"] as Vec3D
	var sat_r := float(saturn["r"])
	var jup_pos := jupiter["pos"] as Vec3D
	var jup_r := float(jupiter["r"])
	var hal_pos := halley["pos"] as Vec3D

	var found_ice := false
	var found_core := false
	var found_belt := false
	var found_jup_ring := false
	var found_jup_core := false
	var found_halley := false
	for z: Dictionary in zones:
		var pos := ResourceZones.zone_sol_pos(z, solar.bodies)
		if String(z["id"]) == "saturn_rings_ice":
			found_ice = true
			var d := pos.minus(sat_pos).length() / sat_r
			_check("Saturn Outer Ice sits inside Saturn's rings", d > SolarBodies.RING_INNER_R and d < SolarBodies.RING_OUTER_R, "%.2f R" % d)
		elif String(z["id"]) == "saturn_rings_core":
			found_core = true
			var d := pos.minus(sat_pos).length() / sat_r
			_check("Saturn Core Pocket sits inside Saturn's rings", d > SolarBodies.RING_INNER_R and d < SolarBodies.RING_OUTER_R, "%.2f R" % d)
		elif String(z["id"]) == "jupiter_rings_gossamer":
			found_jup_ring = true
			var d := pos.minus(jup_pos).length() / jup_r
			_check("Jupiter Gossamer Field sits inside Jupiter's rings", d > SolarBodies.JUPITER_RING_INNER_R and d < SolarBodies.JUPITER_RING_OUTER_R, "%.2f R" % d)
		elif String(z["id"]) == "jupiter_rings_core":
			found_jup_core = true
			var d := pos.minus(jup_pos).length() / jup_r
			_check("Jupiter Core Vein sits inside Jupiter's rings", d > SolarBodies.JUPITER_RING_INNER_R and d < SolarBodies.JUPITER_RING_OUTER_R, "%.2f R" % d)
		elif String(z["id"]) == "halley_comet_wake":
			found_halley = true
			var off := pos.minus(hal_pos)
			_check("Halley Wake sits in Halley's anti-solar tail", absf(off.length() - 18000.0) < 10.0 and off.x * hal_pos.x + off.y * hal_pos.y + off.z * hal_pos.z > 0.0)
		elif String(z["id"]) == "sol_main_belt":
			found_belt = true
			var au := pos.length() / SolarBodies.AU_M
			_check("Main Asteroid Belt sits between Mars and Jupiter", au > 1.6 and au < 5.0, "%.2f AU" % au)

	_check("All 6 Sol zones found", found_ice and found_core and found_belt and found_jup_ring and found_jup_core and found_halley)
	solar.queue_free()


func _galaxy_zones() -> void:
	var stars := StarmapData.load_stars()
	for sys in ["Wolf 359", "Rigil Kentaurus", "Sirius", "Tau Ceti"]:
		var def := StarSystems.describe(sys, stars)
		var z1 := ResourceZones.zones_for_system(def)
		var z2 := ResourceZones.zones_for_system(def)
		_check("%s generates >= 1 resource zone" % sys, z1.size() >= 1, str(z1.size()))
		_check("%s zones are deterministic" % sys, z1.size() == z2.size() and String(z1[0]["id"]) == String(z2[0]["id"]))
	var wolf_summaries := ResourceZones.map_zone_summaries("Wolf 359", stars)
	_check("Wolf 359 has Galaxy Map zone summaries", not wolf_summaries.is_empty())


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" and not ok else ""])
