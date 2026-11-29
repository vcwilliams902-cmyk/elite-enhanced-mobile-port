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
	_check("Sol has 3 hand-crafted resource zones", zones.size() == 3, str(zones.size()))

	var saturn := solar.body("Saturn")
	_check("Saturn exists in Sol", not saturn.is_empty())
	var sat_pos := saturn["pos"] as Vec3D
	var sat_r := float(saturn["r"])

	var found_ice := false
	var found_core := false
	var found_belt := false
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
		elif String(z["id"]) == "sol_main_belt":
			found_belt = true
			var au := pos.length() / SolarBodies.AU_M
			_check("Main Asteroid Belt sits between Mars and Jupiter", au > 1.6 and au < 5.0, "%.2f AU" % au)

	_check("All 3 Sol zones found", found_ice and found_core and found_belt)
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
