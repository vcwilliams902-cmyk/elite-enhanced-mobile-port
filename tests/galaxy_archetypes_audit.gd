extends SceneTree

## Audits all reachable systems in GalaxyNetwork: verifies orbits, moons, rings, and
## prints the exact archetype & ring-style manifest needed for Step 3 texture generation.
## Run: godot --headless --path <project> --script res://tests/galaxy_archetypes_audit.gd

var failures := 0


func _initialize() -> void:
	var stars := StarmapData.load_stars()
	var catalog := StarmapData.load_planets()
	var gal := GalaxyNetwork.get_galaxy(stars, catalog)
	var order: Array = gal["order"]

	var arch_counts: Dictionary = {}
	var ring_counts: Dictionary = {}
	var sig_counts: Dictionary = {}
	var total_planets := 0
	var total_moons := 0
	var total_hab_planets := 0
	var total_hab_moons := 0
	var total_ringed := 0
	var bad_parents := 0
	var bad_orbits := 0

	for sys_name: String in order:
		if sys_name == StarSystems.HOME:
			continue
		var def := StarSystems.describe(sys_name, stars, catalog)
		var sig := String(def.get("signature", ""))
		sig_counts[sig] = int(sig_counts.get(sig, 0)) + 1

		var bodies: Array = def.get("bodies", [])
		var names: Dictionary = {}
		for b: Dictionary in bodies:
			names[String(b["name"])] = true

		for b: Dictionary in bodies:
			if bool(b.get("star", false)):
				continue
			var arch := String(b.get("archetype", "unknown"))
			arch_counts[arch] = int(arch_counts.get(arch, 0)) + 1
			var is_moon := b.has("parent")
			if is_moon:
				total_moons += 1
				if not names.has(String(b["parent"])):
					bad_parents += 1
				if float(b.get("orbit_km", 0.0)) <= 0.0:
					bad_orbits += 1
				if bool(b.get("habitable", false)):
					total_hab_moons += 1
			else:
				total_planets += 1
				if float(b.get("orbit_au", 0.0)) <= 0.0:
					bad_orbits += 1
				if bool(b.get("habitable", false)):
					total_hab_planets += 1
			if bool(b.get("rings", false)):
				total_ringed += 1
				var rs := String(b.get("ring_style", "unknown"))
				ring_counts[rs] = int(ring_counts.get(rs, 0)) + 1

	_check("reachable non-Sol systems audited", order.size() > 50, "%d systems" % (order.size() - 1))
	_check("all moon parent references valid", bad_parents == 0, "%d invalid" % bad_parents)
	_check("all orbits positive", bad_orbits == 0, "%d invalid" % bad_orbits)
	_check("gas giant moon systems generated", total_moons > 150, "%d moons" % total_moons)
	_check("habitable exomoons generated", total_hab_moons >= 5, "%d habitable moons" % total_hab_moons)

	print("\n=== GALAXY MANIFEST (%d non-Sol systems) ===" % (order.size() - 1))
	print("Planets/Dwarfs/Comets: %d | Moons: %d | Ringed: %d" % [total_planets, total_moons, total_ringed])
	print("Habitable Planets: %d | Habitable Exomoons: %d" % [total_hab_planets, total_hab_moons])

	print("\n--- ARCHETYPES (textures to generate) ---")
	var arch_keys := arch_counts.keys()
	arch_keys.sort()
	for k in arch_keys:
		print("  %-20s : %d" % [String(k), int(arch_counts[k])])

	print("\n--- RING STYLES (radial strips to generate) ---")
	var ring_keys := ring_counts.keys()
	ring_keys.sort()
	for k in ring_keys:
		print("  %-20s : %d" % [String(k), int(ring_counts[k])])

	print("\n--- ANCHOR HERO SYSTEMS ---")
	for anchor in ["Rigil Kentaurus", "52Tau Cet", "Ran", "Sirius", "Procyon", "Barnard's Star", "Wolf 359", "Altair"]:
		if not order.has(anchor):
			continue
		var def := StarSystems.describe(anchor, stars, catalog)
		print("\n[%s] sig=%s | station_host=%s" % [def["label"], def["signature"], def["station_host"]])
		for b: Dictionary in def["bodies"]:
			if bool(b.get("star", false)):
				print("  * STAR  %s (%.2f AU)" % [b["name"], float(b.get("orbit_au", 0.0))])
			elif b.has("parent"):
				var hab := " [CLASS-M MOON]" if bool(b.get("habitable", false)) else ""
				print("      - moon %-22s %-16s r=%.2fE%s" % [b["name"], b.get("archetype", ""), float(b.get("radius_e", 0.0)), hab])
			else:
				var ring := " [RINGS:%s]" % b.get("ring_style", "") if bool(b.get("rings", false)) else ""
				var hab := " [HAB]" if bool(b.get("habitable", false)) else ""
				print("  o %-24s %-16s %.2f AU  r=%.2fE%s%s" % [b["name"], b.get("archetype", ""), float(b.get("orbit_au", 0.0)), float(b.get("radius_e", 0.0)), hab, ring])

	print("\nSUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])
