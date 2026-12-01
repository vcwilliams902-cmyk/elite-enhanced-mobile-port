class_name Frontier
extends RefCounted

## The uncharted frontier: exactly FRONTIER_COUNT real catalog stars (data/starmap/stars.csv) just beyond the
## gate-linked bubble around Sol. They have no station, faction, market or gates. A future jump drive reaches them
## and probes survey them (you see the star, its name and spectral class, but nothing about its planets until then).
##
## Picked in code at first use and cached: catalog stars outside GalaxyNetwork.BUBBLE_RADIUS_LY, close binaries
## merged into their brightest member the same way GalaxyNetwork does (BINARY_MERGE_LY), companions of bubble
## systems dropped, then the nearest FRONTIER_COUNT to Sol kept.
##
## Survey state lives in the save (built later). Functions that care take a Dictionary of surveyed star names.

const FRONTIER_COUNT := 255
const STATUS_TEXT := "UNCHARTED - NO SURVEY DATA"
const FACTION_ID := "UNCLAIMED"

static var _stars: Array[Dictionary] = []
static var _by_name: Dictionary = {}


static func clear_cache() -> void:
	_stars.clear()
	_by_name.clear()


## The frontier stars, nearest to Sol first. Each entry: id, name, label, pos (light-years), dist_sol, spect, absmag.
static func frontier_stars() -> Array[Dictionary]:
	_ensure()
	return _stars


static func frontier_names() -> Array[String]:
	_ensure()
	var out: Array[String] = []
	for s: Dictionary in _stars:
		out.append(String(s["name"]))
	return out


static func is_frontier(star_name: String) -> bool:
	_ensure()
	return _by_name.has(star_name)


## Charted = one of the curated, gate-linked bubble systems. A frontier star counts as charted once surveyed.
static func is_charted(star_name: String, surveyed: Dictionary = {}) -> bool:
	if (GalaxyNetwork.get_galaxy()["systems"] as Dictionary).has(star_name):
		return true
	return is_frontier(star_name) and surveyed.has(star_name)


## Whether planet and lore data may be shown for this star. Hook for the probe survey state kept in the save.
static func has_survey_data(star_name: String, surveyed: Dictionary = {}) -> bool:
	if not is_frontier(star_name):
		return true
	return surveyed.has(star_name)


## The frontier star's catalog entry, or {} if it is not a frontier star.
static func star(star_name: String) -> Dictionary:
	_ensure()
	return _by_name.get(star_name, {})


## A map record shaped like GalaxyNetwork system info, holding only what a telescope can tell: name, place, class.
static func system_info(star_name: String) -> Dictionary:
	var s := star(star_name)
	if s.is_empty():
		return {}
	return {
		"id": String(s["id"]),
		"name": star_name,
		"label": String(s["label"]),
		"pos": s["pos"],
		"dist_sol": float(s["dist_sol"]),
		"spect": String(s["spect"]),
		"absmag": float(s["absmag"]),
		"faction": FACTION_ID,
		"security": "UNKNOWN",
		"inhabited": false,
		"station_type": "",
		"station_name": "",
		"economy": "",
		"tech_level": 0,
		"planet_count": 0,
		"companions": [],
		"frontier": true,
	}


static func _ensure() -> void:
	if not _stars.is_empty():
		return
	_build()


static func _build() -> void:
	var stars := StarmapData.load_stars()
	var charted: Dictionary = GalaxyNetwork.get_galaxy()["systems"]
	var radius := GalaxyNetwork.BUBBLE_RADIUS_LY
	var merge := GalaxyNetwork.BINARY_MERGE_LY

	# Spatial hash of every catalog star inside the bubble (curated primaries and their companions).
	var inside := {}
	var candidates: Array[Dictionary] = []
	for s: Dictionary in stars:
		var pos := s["pos"] as Vector3
		var d := pos.length()
		if d <= radius:
			_hash_add(inside, pos, merge)
		elif String(s["id"]) != "0" and not charted.has(String(s["name"])):
			candidates.append({"star": s, "dist": d, "absmag": float(s.get("absmag", 15.0)), "id": int(String(s["id"]))})

	# Brightest first so the real primary keeps the system name (as GalaxyNetwork does), then nearest, then id.
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["absmag"]), float(b["absmag"])):
			return float(a["absmag"]) < float(b["absmag"])
		if float(a["dist"]) != float(b["dist"]):
			return float(a["dist"]) < float(b["dist"])
		return int(a["id"]) < int(b["id"])
	)

	var kept_hash := {}
	var kept: Array[Dictionary] = []
	var kept_names := {}
	for c: Dictionary in candidates:
		var s: Dictionary = c["star"]
		var pos := s["pos"] as Vector3
		var name := String(s["name"])
		if kept_names.has(name):
			continue
		if _hash_near(inside, pos, merge) or _hash_near(kept_hash, pos, merge):
			continue  # companion of a bubble system or of a brighter frontier star
		_hash_add(kept_hash, pos, merge)
		kept_names[name] = true
		kept.append(c)

	kept.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if float(a["dist"]) != float(b["dist"]):
			return float(a["dist"]) < float(b["dist"])
		return int(a["id"]) < int(b["id"])
	)

	var out: Array[Dictionary] = []
	var by_name := {}
	for i in mini(FRONTIER_COUNT, kept.size()):
		var s: Dictionary = kept[i]["star"]
		var name := String(s["name"])
		var rec := {
			"id": String(s["id"]),
			"name": name,
			"label": GalaxyNetwork.clean_label(name),
			"pos": s["pos"],
			"dist_sol": float(kept[i]["dist"]),
			"spect": String(s["spect"]),
			"absmag": float(s.get("absmag", 0.0)),
		}
		out.append(rec)
		by_name[name] = rec
	_stars = out
	_by_name = by_name


static func _cell(pos: Vector3, size: float) -> Vector3i:
	return Vector3i(floori(pos.x / size), floori(pos.y / size), floori(pos.z / size))


static func _hash_add(grid: Dictionary, pos: Vector3, size: float) -> void:
	var k := _cell(pos, size)
	if not grid.has(k):
		grid[k] = []
	(grid[k] as Array).append(pos)


static func _hash_near(grid: Dictionary, pos: Vector3, size: float) -> bool:
	var k := _cell(pos, size)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				var cell: Variant = grid.get(k + Vector3i(dx, dy, dz))
				if cell == null:
					continue
				for p: Vector3 in cell:
					if pos.distance_to(p) < size:
						return true
	return false
