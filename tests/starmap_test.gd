extends SceneTree

## Headless checks on the baked starmap and the earthlike fill.
## Run: godot --headless --path <project> --script res://tests/starmap_test.gd

var failures := 0


func _initialize() -> void:
	var stars := StarmapData.load_stars()
	var planets := StarmapData.load_planets()

	_check("stars loaded", stars.size() > 2000, "%d" % stars.size())
	var sol_found := false
	var too_far := 0
	for s: Dictionary in stars:
		if str(s["id"]) == "0":
			sol_found = true
		if (s["pos"] as Vector3).length() > 80.5:
			too_far += 1
	_check("Sol is in the catalog", sol_found)
	_check("every star within 80 LY", too_far == 0, "%d outside" % too_far)

	var total_real := 0
	for host: String in planets:
		total_real += (planets[host] as Array).size()
	_check("catalog planets loaded", total_real > 100, "%d" % total_real)

	# Fill over the whole map: stars with no catalog planets get some invented worlds, but not all.
	var empty := 0
	var filled := 0
	var generated_bad := 0
	for s: Dictionary in stars:
		var catalog: Array = planets.get(str(s["id"]), [])
		var out := StarSystemGen.planets_for(s, catalog)
		if not catalog.is_empty():
			_check_same_count(s, catalog, out)
			continue
		empty += 1
		if not out.is_empty():
			filled += 1
		for p: Dictionary in out:
			if not bool(p["generated"]) or float(p["orbsmax_au"]) <= 0.0 or float(p["eqt"]) <= 0.0:
				generated_bad += 1
	var frac := float(filled) / maxf(empty, 1)
	_check("generated worlds are tagged and sane", generated_bad == 0, "%d bad" % generated_bad)
	_check("fill is partial, not all or nothing", frac > 0.1 and frac < 0.8, "%.2f of %d empty systems" % [frac, empty])

	# Same star, same result, every time.
	var probe: Dictionary = stars[1]
	var a := StarSystemGen.planets_for(probe, [])
	var b := StarSystemGen.planets_for(probe, [])
	_check("same star gives same planets", str(a) == str(b))

	# Knob at zero means catalog only.
	StarSystemGen.fill_scale = 0.0
	var none := 0
	for s: Dictionary in stars:
		if not StarSystemGen.planets_for(s, []).is_empty():
			none += 1
	StarSystemGen.fill_scale = 1.0
	_check("fill_scale 0 invents nothing", none == 0, "%d" % none)

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _check_same_count(star: Dictionary, catalog: Array, out: Array[Dictionary]) -> void:
	var ok := out.size() == catalog.size()
	for p: Dictionary in out:
		if bool(p["generated"]):
			ok = false
	_check("%s keeps its catalog planets only" % star["name"], ok)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])
