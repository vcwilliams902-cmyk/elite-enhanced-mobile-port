class_name GalaxyNetwork
extends RefCounted

## The connected jump-gate bubble around Sol (~100-115 real stars within BUBBLE_RADIUS_LY).
## Deduplicates close binary companions into their primary system, assigns deterministic
## factions, security levels, station archetypes and names, builds a symmetric connected
## jump-gate graph (MST + short cross-links), and provides shortest-path route planning.

const BUBBLE_RADIUS_LY := 22.5
const BINARY_MERGE_LY := 0.6
const CROSS_LINK_LY := 8.8
const MAX_GATE_DEGREE := 6

## Canonical display labels for catalog names that aren't what pilots say.
const SYSTEM_LABELS := {
	"Rigil Kentaurus": "Alpha Centauri",
	"Ran": "Epsilon Eridani",
	"52Tau Cet": "Tau Ceti",
	"61    Cyg": "61 Cygni",
	"Eps Ind": "Epsilon Indi",
	"82 G. Eri": "82 Eridani",
	"Gl Gl 65A": "Luyten 726-8",
	"Struve 2398 A": "Struve 2398",
}

const STAR_LABELS := {
	"Rigil Kentaurus": "Alpha Centauri A",
	"Toliman": "Alpha Centauri B",
	"Ran": "Epsilon Eridani",
	"52Tau Cet": "Tau Ceti",
	"61    Cyg": "61 Cygni A",
	"Eps Ind": "Epsilon Indi",
}

## Faction definitions: id -> display name, color, short tag.
const FACTIONS := {
	"TERRAN": {"name": "Terran Union", "short": "TERRAN", "color": Color(0.22, 0.68, 1.0)},
	"CRIMSON": {"name": "Crimson Clades", "short": "CRIMSON", "color": Color(0.95, 0.25, 0.28)},
	"ERANI": {"name": "Erani Enclave", "short": "ERANI", "color": Color(0.68, 0.45, 1.0)},
	"FREEPORT": {"name": "Freeport Syndicate", "short": "FREEPORT", "color": Color(1.0, 0.72, 0.18)},
	"UNCLAIMED": {"name": "Uncharted Frontier", "short": "FRONTIER", "color": Color(0.55, 0.60, 0.68)},
}

## Station exterior archetypes (for inhabited systems).
const STATION_TYPES := {
	"ONEILL": {"name": "O'Neill Cylinder", "short": "O'NEILL"},
	"CORIOLIS": {"name": "Icosahedron (d20)", "short": "D20"},
	"RING": {"name": "Von Braun Ring", "short": "RING"},
	"OUTPOST": {"name": "Zero-G Outpost", "short": "OUTPOST"},
}

## Story-anchored systems so key neighbors always have iconic identity.
const ANCHOR_SYSTEMS := {
	"Sol": {
		"faction": "TERRAN", "security": "HIGH", "inhabited": true,
		"station_type": "ONEILL", "station_name": "Pacifica Station",
	},
	"Rigil Kentaurus": {
		"faction": "TERRAN", "security": "HIGH", "inhabited": true,
		"station_type": "RING", "station_name": "Centauri Gateway",
	},
	"Wolf 359": {
		"faction": "CRIMSON", "security": "LOW", "inhabited": true,
		"station_type": "OUTPOST", "station_name": "Wolf 359 Forge",
	},
	"Sirius": {
		"faction": "TERRAN", "security": "HIGH", "inhabited": true,
		"station_type": "ONEILL", "station_name": "Sirius Exchange",
	},
	"52Tau Cet": {
		"faction": "TERRAN", "security": "HIGH", "inhabited": true,
		"station_type": "RING", "station_name": "Tau Ceti Ring",
	},
	"Ran": {
		"faction": "ERANI", "security": "MEDIUM", "inhabited": true,
		"station_type": "CORIOLIS", "station_name": "Eridani Spire",
	},
	"Barnard's Star": {
		"faction": "FREEPORT", "security": "LOW", "inhabited": true,
		"station_type": "OUTPOST", "station_name": "Barnard's Anchorage",
	},
	"Procyon": {
		"faction": "ERANI", "security": "HIGH", "inhabited": true,
		"station_type": "ONEILL", "station_name": "Procyon Concourse",
	},
	"Altair": {
		"faction": "FREEPORT", "security": "MEDIUM", "inhabited": true,
		"station_type": "CORIOLIS", "station_name": "Altair Freehub",
	},
}

## Guaranteed canonical gate edges (added before cross-links so core routes always exist).
const CANONICAL_EDGES := [
	["Sol", "Wolf 359"],
	["Sol", "Rigil Kentaurus"],
	["Sol", "Barnard's Star"],
	["Sol", "Sirius"],
]

const STATION_SUFFIXES := {
	"ONEILL": ["Orbital", "Habitat", "Concourse", "Cylinder", "Arcology"],
	"CORIOLIS": ["Exchange", "Dock", "Hub", "Terminal", "Station"],
	"RING": ["Ring", "Wheel", "Gateway", "Torus", "Haven"],
	"OUTPOST": ["Outpost", "Anchorage", "Forge", "Relay", "Depot"],
}

## Cached singleton graph (built lazily from StarmapData).
static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


## Returns the full galaxy dictionary:
##   "systems": Dictionary[star_name -> system_info]
##   "order": Array[String] (star names sorted by distance from Sol)
##   "edges": Array[Array] (unique [a, b] pairs)
##   "links": Dictionary[star_name -> Array[String]]
static func get_galaxy(stars: Array[Dictionary] = [], catalog: Dictionary = {}) -> Dictionary:
	if not _cache.is_empty() and stars.is_empty() and catalog.is_empty():
		return _cache
	var built := build(stars, catalog)
	if stars.is_empty() and catalog.is_empty():
		_cache = built
	return built


static func build(stars: Array[Dictionary] = [], catalog: Dictionary = {}) -> Dictionary:
	if stars.is_empty():
		stars = StarmapData.load_stars()
	if catalog.is_empty():
		catalog = StarmapData.load_planets()

	# 1. Collect stars within bubble radius. Sort anchor stars first, then brightest (lowest absmag)
	# so real primaries like Alpha Centauri A (G2V) always win over dimmer companions like Proxima (M5V).
	var candidates: Array[Dictionary] = []
	for s: Dictionary in stars:
		var pos := s["pos"] as Vector3
		var d := pos.length()
		if d <= BUBBLE_RADIUS_LY:
			candidates.append({
				"star": s, "dist": d,
				"anchor": 0 if ANCHOR_SYSTEMS.has(String(s["name"])) else 1,
				"absmag": float(s.get("absmag", 15.0)),
			})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["anchor"]) != int(b["anchor"]):
			return int(a["anchor"]) < int(b["anchor"])
		if not is_equal_approx(float(a["absmag"]), float(b["absmag"])):
			return float(a["absmag"]) < float(b["absmag"])
		return float(a["dist"]) < float(b["dist"])
	)

	# 2. Deduplicate close binaries (keep brightest/anchor primary, record companions).
	var primaries: Array[Dictionary] = []
	var companions_by_primary: Dictionary = {}
	for c: Dictionary in candidates:
		var s: Dictionary = c["star"]
		var pos := s["pos"] as Vector3
		var merged := false
		for p: Dictionary in primaries:
			var ppos := (p["star"] as Dictionary)["pos"] as Vector3
			if pos.distance_to(ppos) < BINARY_MERGE_LY:
				var pname := String((p["star"] as Dictionary)["name"])
				if not companions_by_primary.has(pname):
					companions_by_primary[pname] = [] as Array[Dictionary]
				(companions_by_primary[pname] as Array[Dictionary]).append(s)
				merged = true
				break
		if not merged:
			primaries.append(c)

	# Sort final primaries by distance from Sol so Sol is always index 0.
	primaries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"])
	)

	# 3. Build system metadata records.
	var systems: Dictionary = {}
	var order: Array[String] = []
	for p: Dictionary in primaries:
		var s: Dictionary = p["star"]
		var name := String(s["name"])
		var planets := StarSystemGen.planets_for(s, catalog.get(String(s["id"]), []))
		var info := _make_system_info(s, float(p["dist"]), planets, companions_by_primary.get(name, []))
		systems[name] = info
		order.append(name)

	# 4. Build connected jump-gate graph (canonical edges + Prim MST + short cross-links).
	var links: Dictionary = {}
	for name in order:
		links[name] = [] as Array[String]
	var edges: Array = []

	for pair in CANONICAL_EDGES:
		var a := String(pair[0])
		var b := String(pair[1])
		if systems.has(a) and systems.has(b):
			_add_edge(links, edges, a, b)

	# Prim's MST from Sol so 100% of systems are reachable.
	var in_tree: Dictionary = {}
	if not order.is_empty():
		in_tree[order[0]] = true
	while in_tree.size() < order.size():
		var best_a := ""
		var best_b := ""
		var best_d := INF
		for a in in_tree.keys():
			var pa := (systems[a]["pos"] as Vector3)
			for b in order:
				if in_tree.has(b):
					continue
				var d := pa.distance_to(systems[b]["pos"] as Vector3)
				if d < best_d:
					best_d = d
					best_a = a
					best_b = b
		if best_b == "":
			break
		_add_edge(links, edges, best_a, best_b)
		in_tree[best_b] = true

	# Add short cross-links for trade loops & route variety, sorted shortest first.
	var potential: Array[Dictionary] = []
	for i in order.size():
		var a := order[i]
		var pa := systems[a]["pos"] as Vector3
		for j in range(i + 1, order.size()):
			var b := order[j]
			if (links[a] as Array).has(b):
				continue
			var d := pa.distance_to(systems[b]["pos"] as Vector3)
			if d <= CROSS_LINK_LY:
				potential.append({"a": a, "b": b, "d": d})
	potential.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["d"]) < float(y["d"]))
	for cand in potential:
		var a := String(cand["a"])
		var b := String(cand["b"])
		if (links[a] as Array).size() < MAX_GATE_DEGREE and (links[b] as Array).size() < MAX_GATE_DEGREE:
			_add_edge(links, edges, a, b)

	# Keep Sol's canonical links first in its link list so tests & UI see Wolf 359 & Alpha Centauri up front.
	if links.has("Sol"):
		var sol_links: Array[String] = links["Sol"]
		var ordered_sol: Array[String] = []
		for pref in ["Wolf 359", "Rigil Kentaurus", "Barnard's Star", "Sirius"]:
			if sol_links.has(pref):
				ordered_sol.append(pref)
		for other in sol_links:
			if not ordered_sol.has(other):
				ordered_sol.append(other)
		links["Sol"] = ordered_sol

	return {"systems": systems, "order": order, "edges": edges, "links": links}


static func _add_edge(links: Dictionary, edges: Array, a: String, b: String) -> void:
	if a == b:
		return
	var la: Array = links[a]
	var lb: Array = links[b]
	if la.has(b):
		return
	la.append(b)
	lb.append(a)
	edges.append([a, b])


static func _make_system_info(star: Dictionary, dist_sol: float, planets: Array, companions: Array) -> Dictionary:
	var name := String(star["name"])
	var pos := star["pos"] as Vector3
	var label := clean_label(name)
	var h := absi(hash("sysmeta:" + name))
	var econ := Economy.kind_of(name)

	var faction := ""
	var security := ""
	var inhabited := false
	var station_type := ""
	var station_name := ""
	var tech := 1

	if ANCHOR_SYSTEMS.has(name):
		var a: Dictionary = ANCHOR_SYSTEMS[name]
		faction = String(a["faction"])
		security = String(a["security"])
		inhabited = bool(a["inhabited"])
		station_type = String(a["station_type"])
		station_name = String(a["station_name"])
		tech = SystemLore.tech_level(name, faction, security)
	else:
		# Systems with planets or within 12 LY of Sol are inhabited; outer barren red dwarfs are often frontier.
		inhabited = (not planets.is_empty()) or dist_sol < 11.5 or (h % 10) < 4
		if not inhabited:
			faction = "UNCLAIMED"
			security = "ANARCHY"
			tech = SystemLore.tech_level(name, faction, security)
		else:
			faction = _faction_for_pos(pos, dist_sol, h)
			security = _security_for(faction, dist_sol, h)
			tech = SystemLore.tech_level(name, faction, security)
			station_type = _station_type_for(econ, faction, tech, h)
			var suffixes: Array = STATION_SUFFIXES[station_type]
			station_name = "%s %s" % [label, String(suffixes[(h / 7) % suffixes.size()])]

	return {
		"id": String(star["id"]),
		"name": name,
		"label": label,
		"pos": pos,
		"dist_sol": dist_sol,
		"spect": String(star.get("spect", "")),
		"absmag": float(star.get("absmag", 10.0)),
		"faction": faction,
		"security": security,
		"inhabited": inhabited,
		"station_type": station_type,
		"station_name": station_name,
		"economy": econ,
		"tech_level": tech,
		"planet_count": planets.size(),
		"companions": companions,
	}


static func _faction_for_pos(pos: Vector3, dist_sol: float, h: int) -> String:
	if dist_sol < 9.0 and pos.x > -4.0:
		return "TERRAN"
	if pos.x < -3.5:
		return "CRIMSON" if (h % 5) != 0 else "FREEPORT"
	if pos.y > 1.5 and pos.x >= -3.5:
		return "ERANI" if (h % 5) != 0 else "TERRAN"
	if pos.z < -4.0 or dist_sol > 15.5:
		return "FREEPORT"
	return "TERRAN"


static func _security_for(faction: String, dist_sol: float, h: int) -> String:
	if faction == "TERRAN" and dist_sol < 13.0:
		return "HIGH"
	if faction == "FREEPORT":
		return "ANARCHY" if (h % 3) == 0 else "LOW"
	if faction == "CRIMSON":
		return "LOW" if (h % 2) == 0 else "MEDIUM"
	return "HIGH" if (h % 3) == 0 else "MEDIUM"


static func _station_type_for(econ: String, faction: String, tech: int, h: int) -> String:
	if tech >= 8 and (econ == "High-Tech" or econ == "Tourist"):
		return "ONEILL"
	if econ == "Mining" or faction == "FREEPORT":
		return "OUTPOST" if (h % 3) != 0 else "CORIOLIS"
	if econ == "Agricultural":
		return "RING" if (h % 2) == 0 else "CORIOLIS"
	if econ == "Industrial":
		return "CORIOLIS"
	var pool := ["CORIOLIS", "RING", "OUTPOST"]
	return pool[h % pool.size()]


static func clean_label(star_name: String) -> String:
	if SYSTEM_LABELS.has(star_name):
		return String(SYSTEM_LABELS[star_name])
	# Collapse repeated catalog spaces (e.g. "61    Cyg" -> "61 Cyg")
	var parts := star_name.strip_edges().split(" ", false)
	return " ".join(parts)


static func links_for(star_name: String) -> Array:
	var g := get_galaxy()
	return (g["links"] as Dictionary).get(star_name, [])


static func system_info(star_name: String) -> Dictionary:
	var g := get_galaxy()
	return (g["systems"] as Dictionary).get(star_name, {})


static func faction_color(faction_id: String) -> Color:
	var f: Dictionary = FACTIONS.get(faction_id, FACTIONS["UNCLAIMED"])
	return f["color"] as Color


static func faction_name(faction_id: String) -> String:
	var f: Dictionary = FACTIONS.get(faction_id, FACTIONS["UNCLAIMED"])
	return String(f["name"])


static func station_type_name(type_id: String) -> String:
	if not STATION_TYPES.has(type_id):
		return "None"
	return String(STATION_TYPES[type_id]["name"])


## Shortest jump-gate path between two systems (by total light-years, Dijkstra).
## Returns {"hops": Array[String] (including start and end), "total_ly": float, "total_fuel": int}
## or empty dict if unreachable.
static func find_route(from_star: String, to_star: String, galaxy: Dictionary = {}, fastest: bool = false) -> Dictionary:
	var g := galaxy if not galaxy.is_empty() else get_galaxy()
	var systems: Dictionary = g["systems"]
	var links: Dictionary = g["links"]
	if not systems.has(from_star) or not systems.has(to_star):
		return {}
	if from_star == to_star:
		return {"hops": [from_star], "total_ly": 0.0, "total_fuel": 0}

	var dist: Dictionary = {from_star: 0.0}
	var prev: Dictionary = {}
	var unvisited: Array[String] = []
	for k in systems.keys():
		unvisited.append(String(k))

	while not unvisited.is_empty():
		var best_i := -1
		var best_d := INF
		for i in unvisited.size():
			var d := float(dist.get(unvisited[i], INF))
			if d < best_d:
				best_d = d
				best_i = i
		if best_i < 0 or best_d == INF:
			break
		var u := unvisited[best_i]
		unvisited.remove_at(best_i)
		if u == to_star:
			break
		var pu := systems[u]["pos"] as Vector3
		for v in links.get(u, []):
			var step_ly := pu.distance_to(systems[v]["pos"] as Vector3)
			# Fastest minimizes hop count (with slight LY tiebreaker); economical minimizes fuel/LY.
			var cost := (100.0 + step_ly * 0.1) if fastest else (float(Economy.jump_fuel_pct(step_ly)) + step_ly * 0.05)
			var alt := best_d + cost
			if alt < float(dist.get(v, INF)):
				dist[v] = alt
				prev[v] = u

	if not prev.has(to_star):
		return {}
	var hops: Array[String] = []
	var cur := to_star
	while cur != "":
		hops.push_front(cur)
		cur = String(prev.get(cur, ""))
	var total_ly := 0.0
	var total_fuel := 0
	for i in range(hops.size() - 1):
		var seg := (systems[hops[i]]["pos"] as Vector3).distance_to(systems[hops[i + 1]]["pos"] as Vector3)
		total_ly += seg
		total_fuel += Economy.jump_fuel_pct(seg)
	return {"hops": hops, "total_ly": total_ly, "total_fuel": total_fuel}


## Galaxy graph extended with the 255 Frontier stars (display & drive-routing; no gate edges added).
static func all_systems_with_frontier() -> Dictionary:
	var net := get_galaxy()
	var systems: Dictionary = (net["systems"] as Dictionary).duplicate()
	var order: Array[String] = []
	for n in net["order"]:
		order.append(String(n))
	for s: Dictionary in Frontier.frontier_stars():
		var n := String(s["name"])
		if systems.has(n):
			continue
		systems[n] = Frontier.system_info(n)
		order.append(n)
	return {"systems": systems, "order": order, "edges": net["edges"], "links": net["links"]}


## Jump-drive Dijkstra route across bubble + Frontier stars. Any two stars within `max_range_ly` (or joined by
## a direct jump gate) can be hopped directly. Returns {"hops", "total_ly", "total_fuel", "requires_drive"} or {}.
static func find_drive_route(
	from_star: String,
	to_star: String,
	max_range_ly: float,
	galaxy: Dictionary = {},
	fastest: bool = false,
	jump_drive: Dictionary = {},
	ship_mass: float = 40.0,
	fuel_cap_t: float = 2.0
) -> Dictionary:
	var g := galaxy if not galaxy.is_empty() else all_systems_with_frontier()
	var systems: Dictionary = g["systems"]
	var links: Dictionary = g.get("links", {})
	if not systems.has(from_star) or not systems.has(to_star):
		return {}
	if from_star == to_star:
		return {"hops": [from_star], "total_ly": 0.0, "total_fuel": 0, "requires_drive": false}

	var keys: Array[String] = []
	for k in systems.keys():
		keys.append(String(k))
	var dist: Dictionary = {from_star: 0.0}
	var prev: Dictionary = {}
	var unvisited: Array[String] = keys.duplicate()

	while not unvisited.is_empty():
		var best_i := -1
		var best_d := INF
		for i in unvisited.size():
			var d := float(dist.get(unvisited[i], INF))
			if d < best_d:
				best_d = d
				best_i = i
		if best_i < 0 or best_d == INF:
			break
		var u := unvisited[best_i]
		unvisited.remove_at(best_i)
		if u == to_star:
			break
		var pu := systems[u]["pos"] as Vector3
		var u_links: Array = links.get(u, [])
		for v in keys:
			if v == u or not unvisited.has(v):
				continue
			var step_ly := pu.distance_to(systems[v]["pos"] as Vector3)
			var is_gate := u_links.has(v)
			if step_ly > max_range_ly + 0.001 and not is_gate:
				continue
			var fuel_pct := _drive_hop_fuel_pct(step_ly, jump_drive, ship_mass, fuel_cap_t)
			if fuel_pct < 0 and is_gate:
				fuel_pct = Economy.jump_fuel_pct(step_ly)
			if fuel_pct < 0:
				continue
			var cost := (100.0 + step_ly * 0.1) if fastest else (float(fuel_pct) + step_ly * 0.05)
			var alt := best_d + cost
			if alt < float(dist.get(v, INF)):
				dist[v] = alt
				prev[v] = u

	if not prev.has(to_star):
		return {}
	var hops: Array[String] = []
	var cur := to_star
	while cur != "":
		hops.push_front(cur)
		cur = String(prev.get(cur, ""))
	var total_ly := 0.0
	var total_fuel := 0
	var requires_drive := false
	for i in range(hops.size() - 1):
		var a := hops[i]
		var b := hops[i + 1]
		var seg := (systems[a]["pos"] as Vector3).distance_to(systems[b]["pos"] as Vector3)
		total_ly += seg
		var is_gate := (links.get(a, []) as Array).has(b)
		if not is_gate:
			requires_drive = true
		var fp := _drive_hop_fuel_pct(seg, jump_drive, ship_mass, fuel_cap_t)
		total_fuel += fp if fp >= 0 else Economy.jump_fuel_pct(seg)
	return {"hops": hops, "total_ly": total_ly, "total_fuel": total_fuel, "requires_drive": requires_drive}


static func _drive_hop_fuel_pct(ly: float, jump_drive: Dictionary, ship_mass: float, fuel_cap_t: float) -> int:
	if jump_drive.is_empty():
		return Economy.jump_fuel_pct(ly)
	var t := ShipLoadout.jump_fuel_t(jump_drive, ship_mass, ly)
	if t < 0.0:
		return -1
	return clampi(ceili(t / maxf(0.001, fuel_cap_t) * 100.0 - 0.0001), 1, 100)
