class_name SiteFile
extends RefCounted

## Loader & validator for `2kspace.site` v1 tabletop authoring files (starport promenades,
## planetary outposts, and enterable concourses built on a shared ASCII grid + RoomKey).

const FORMAT_ID := "2kspace.site"
const WALKABLE := {
	"P": true,  # Promenade / Plaza
	"C": true,  # Cantina / Lounge
	"S": true,  # Shop / Exchange
	"O": true,  # Observation Deck (panoramic windows on exterior edges)
	"E": true,  # Elevator / Entry Lobby
	"c": true,  # Corridor
}


static func load_path(path: String) -> Dictionary:
	var out := {"site": {}, "errors": []}
	if not FileAccess.file_exists(path):
		(out["errors"] as Array).append("file not found: %s" % path)
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		(out["errors"] as Array).append("cannot open: %s" % path)
		return out
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		(out["errors"] as Array).append("invalid JSON in %s" % path)
		return out
	return from_dict(parsed as Dictionary, path)


static func from_dict(data: Dictionary, source_path: String = "") -> Dictionary:
	var out := {"site": {}, "errors": []}
	if String(data.get("format", "")) != FORMAT_ID:
		(out["errors"] as Array).append("expected format '%s'" % FORMAT_ID)
		return out
	var floors: Array = data.get("floors", [])
	if floors.is_empty():
		(out["errors"] as Array).append("no floors defined")
		return out
	var grid: Dictionary = data.get("grid", {})
	var cell_m := float(grid.get("cell_m", 2.0))
	var floor_h := float(grid.get("floor_height_m", 4.0))
	var rows0: Array = (floors[0] as Dictionary).get("rows", [])
	var height_cells := rows0.size()
	var width_cells := String(rows0[0]).length() if height_cells > 0 else 0
	if width_cells <= 0 or height_cells <= 0:
		(out["errors"] as Array).append("empty floor grid")
		return out
	out["site"] = {
		"meta": data.get("meta", {}),
		"grid": {
			"cell_m": cell_m,
			"floor_height_m": floor_h,
			"width_cells": width_cells,
			"height_cells": height_cells,
		},
		"theme": data.get("theme", {}),
		"floors": floors,
		"room_key": data.get("room_key", {}),
		"source_path": source_path,
	}
	return out


static func cell_char(site: Dictionary, level: int, gx: int, gy: int) -> String:
	var floors: Array = site.get("floors", [])
	for fl: Dictionary in floors:
		if int(fl.get("level", 0)) == level:
			var rows: Array = fl.get("rows", [])
			if gy < 0 or gy >= rows.size():
				return "."
			var row := String(rows[gy])
			if gx < 0 or gx >= row.length():
				return "."
			return row[gx]
	return "."


static func is_walkable(site: Dictionary, level: int, gx: int, gy: int) -> bool:
	return WALKABLE.has(cell_char(site, level, gx, gy))


static func cell_to_local(site: Dictionary, gx: float, gy: float, level: int = 0, y_offset: float = 0.0) -> Vector3:
	var g: Dictionary = site.get("grid", {})
	var cell_m := float(g.get("cell_m", 2.0))
	var floor_h := float(g.get("floor_height_m", 4.0))
	var w := float(g.get("width_cells", 1))
	var h := float(g.get("height_cells", 1))
	var wx := (gx - (w - 1.0) * 0.5) * cell_m
	var wz := (gy - (h - 1.0) * 0.5) * cell_m
	return Vector3(wx, float(level) * floor_h + y_offset, wz)
