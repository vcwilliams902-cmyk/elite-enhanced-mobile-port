extends SceneTree

## Verifies GalaxyNetwork: bubble size (~80-120 systems), deduplicated binaries, symmetric connected
## jump-gate graph, factions, station archetypes/names, uninhabited frontier stars, and Dijkstra route planning.
## Run: godot --headless --path <project> --script res://tests/galaxy_network_test.gd

var failures := 0


func _initialize() -> void:
	var g := GalaxyNetwork.get_galaxy()
	var systems: Dictionary = g["systems"]
	var order: Array = g["order"]
	var links: Dictionary = g["links"]

	_check("bubble has 80-130 systems", order.size() >= 80 and order.size() <= 130, str(order.size()))
	_check("Sol is first", order.size() > 0 and order[0] == "Sol")

	for iconic in ["Sol", "Rigil Kentaurus", "Wolf 359", "Sirius", "52Tau Cet", "Ran", "Procyon", "Barnard's Star", "Altair"]:
		_check("contains %s" % iconic, systems.has(iconic))

	# Symmetry & no self-loops
	var sym_ok := true
	var self_ok := true
	for a in order:
		for b in links[a]:
			if a == b:
				self_ok = false
			if not (links[b] as Array).has(a):
				sym_ok = false
	_check("all gate links are symmetric", sym_ok)
	_check("no self-loops", self_ok)

	# 100% connected from Sol (BFS)
	var seen := {"Sol": true}
	var queue: Array[String] = ["Sol"]
	while not queue.is_empty():
		var u := String(queue.pop_front())
		for v in links[u]:
			if not seen.has(v):
				seen[v] = true
				queue.append(String(v))
	_check("every system is reachable from Sol", seen.size() == order.size(), "%d/%d" % [seen.size(), order.size()])

	# Factions, inhabited bases, and uninhabited frontier variety
	var factions_seen := {}
	var station_types_seen := {}
	var inhabited_count := 0
	var frontier_count := 0
	for name in order:
		var info: Dictionary = systems[name]
		factions_seen[info["faction"]] = true
		if bool(info["inhabited"]):
			inhabited_count += 1
			station_types_seen[info["station_type"]] = true
			_check("%s has station name" % name, String(info["station_name"]) != "")
		else:
			frontier_count += 1
	_check("all 4 factions + unclaimed exist", factions_seen.size() >= 4, str(factions_seen.keys()))
	_check("all 4 station archetypes appear", station_types_seen.size() == 4, str(station_types_seen.keys()))
	_check("mix of inhabited bases and frontier stars", inhabited_count > 40 and frontier_count > 10,
		"inhabited=%d frontier=%d" % [inhabited_count, frontier_count])

	# Route planner
	var route := GalaxyNetwork.find_route("Sol", "Altair", g)
	var hops: Array = route.get("hops", [])
	_check("finds multi-hop route Sol -> Altair", hops.size() >= 2 and hops[0] == "Sol" and hops[-1] == "Altair", str(hops))
	_check("route has positive LY and fuel", float(route.get("total_ly", 0.0)) >= 16.0 and int(route.get("total_fuel", 0)) > 0)

	# StarSystems.describe includes metadata
	var ac := StarSystems.describe("Rigil Kentaurus")
	_check("Alpha Centauri has station metadata", bool(ac["meta"]["inhabited"]) and String(ac["meta"]["station_type"]) == "RING")

	print("galaxy_network_test: %d failures (%d systems, %d edges, %d bases, %d frontier)" % [
		failures, order.size(), (g["edges"] as Array).size(), inhabited_count, frontier_count
	])
	quit(0 if failures == 0 else 1)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  PASS: %s%s" % [label, " (%s)" % detail if detail != "" else ""])
	else:
		failures += 1
		printerr("  FAIL: %s%s" % [label, " (%s)" % detail if detail != "" else ""])
