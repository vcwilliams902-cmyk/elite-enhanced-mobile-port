class_name StarmapData
extends RefCounted

## Reads the baked starmap files in data/starmap/ (see tools/build_starmap_data.py).
## Stars come back as dictionaries with position in light-years from Sol.
## Planets come back grouped by host star id.

const STARS_PATH := "res://data/starmap/stars.csv"
const PLANETS_PATH := "res://data/starmap/planets.csv"


static func load_stars(path: String = STARS_PATH) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in _rows(path):
		out.append({
			"id": row["id"],
			"name": _clean_name(String(row["name"])),
			"pos": Vector3(float(row["x"]), float(row["y"]), float(row["z"])),
			"spect": row["spect"],
			"mag": float(row["mag"]) if row["mag"] != "" else 99.0,
			"absmag": float(row["absmag"]) if row["absmag"] != "" else 0.0,
		})
	return out


## The catalog doubles its Gliese prefixes ("Gl GJ 3001", "Gl Gl 4B"). Shown as the proper designations instead:
## "GJ 3001" and "Gl 4B" (visual polish pass F).
static func _clean_name(n: String) -> String:
	if n.begins_with("Gl GJ "):
		return "GJ " + n.substr(6)
	if n.begins_with("Gl Gl "):
		return "Gl " + n.substr(6)
	return n


static func load_planets(path: String = PLANETS_PATH) -> Dictionary:
	var by_host: Dictionary = {}
	for row in _rows(path):
		var planet := {
			"name": row["name"],
			"orbsmax_au": _f(row["orbsmax_au"]),
			"period_d": _f(row["period_d"]),
			"rade": _f(row["rade"]),
			"bmasse": _f(row["bmasse"]),
			"eqt": _f(row["eqt"]),
			"disc_year": int(row["disc_year"]) if row["disc_year"] != "" else 0,
			"generated": false,
			"source": "catalog",
		}
		var host: String = row["host_id"]
		if not by_host.has(host):
			by_host[host] = [] as Array[Dictionary]
		(by_host[host] as Array[Dictionary]).append(planet)
	return by_host


static func _f(text: String) -> float:
	return float(text) if text != "" else -1.0


static func _rows(path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("starmap: cannot open %s" % path)
		return out
	var header: PackedStringArray = file.get_csv_line()
	while not file.eof_reached():
		var line: PackedStringArray = file.get_csv_line()
		if line.size() < header.size():
			continue
		var row := {}
		for i in header.size():
			row[header[i]] = line[i]
		out.append(row)
	return out
