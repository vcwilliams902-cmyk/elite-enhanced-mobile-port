class_name DraftingDoc
extends RefCounted

## Unified tabletop drafting document for both `2kspace.ship` (spaceship deckplans) and
## `2kspace.site` (starport promenades, planetary outposts, and enterable bases).
##
## Powers the Dungeon Scrawl-inspired Drafting Table: grid painting, line/corridor strokes,
## room rectangles, flood fill, edge doors, room-key pins, mirror symmetry, multi-deck layers,
## undo/redo, live validation, and JSON load/save compatible with ShipFile and SiteFile.

const MODE_SHIP := "ship"
const MODE_SITE := "site"
const MAX_UNDO := 200

const ShipFileRef := preload("res://scripts/ship/ship_file.gd")
const SiteFileRef := preload("res://scripts/site/site_file.gd")

## Ordered Ship component palette: {ch, name, color, desc, walkable}
const SHIP_PALETTE: Array[Dictionary] = [
	{"ch": "c", "name": "Corridor", "color": Color("#4A5568"), "desc": "Walkway connecting rooms (open to lifts/ladders)", "walkable": true},
	{"ch": "B", "name": "Bridge", "color": Color("#2B6CB0"), "desc": "Command deck (required; exterior gives windows)", "walkable": true},
	{"ch": "R", "name": "Reactor", "color": Color("#D69E2E"), "desc": "Power plant (required)", "walkable": true},
	{"ch": "E", "name": "Engine Room", "color": Color("#DD6B20"), "desc": "Thrusters (required; must touch stern exterior)", "walkable": true},
	{"ch": "J", "name": "Jump Drive", "color": Color("#805AD5"), "desc": "Hyperspace drive for interstellar jumps", "walkable": true},
	{"ch": "F", "name": "Fuel Tank", "color": Color("#B7791F"), "desc": "Reaction mass tank (required; non-walkable)", "walkable": false},
	{"ch": "C", "name": "Cargo Hold", "color": Color("#718096"), "desc": "Walkable freight bay", "walkable": true},
	{"ch": "A", "name": "Airlock", "color": Color("#319795"), "desc": "Boarding hatch (required; must touch exterior)", "walkable": true},
	{"ch": "Q", "name": "Quarters", "color": Color("#38A169"), "desc": "Crew staterooms (4 cells = 1 berth)", "walkable": true},
	{"ch": "L", "name": "Life Support", "color": Color("#2C7A7B"), "desc": "Atmosphere & recyclers (required)", "walkable": true},
	{"ch": "T", "name": "Grav-Lift", "color": Color("#00B5D8"), "desc": "Vertical shaft linking decks", "walkable": true},
	{"ch": "^", "name": "Ladder", "color": Color("#4FD1C5"), "desc": "Climbable vertical hatch linking decks", "walkable": true},
	{"ch": "G", "name": "Galley", "color": Color("#68D391"), "desc": "Mess hall & lounge", "walkable": true},
	{"ch": "M", "name": "Medbay", "color": Color("#F687B3"), "desc": "Sickbay & auto-doc", "walkable": true},
	{"ch": "H", "name": "Shield Gen", "color": Color("#4299E1"), "desc": "Deflector shield generator", "walkable": true},
	{"ch": "P", "name": "Power Dist", "color": Color("#ECC94B"), "desc": "Power distributor (non-walkable)", "walkable": false},
	{"ch": "S", "name": "Sensors", "color": Color("#63B3ED"), "desc": "Sensor array (non-walkable)", "walkable": false},
	{"ch": "W", "name": "Hardpoint", "color": Color("#E53E3E"), "desc": "Weapon mount (must touch exterior)", "walkable": false},
	{"ch": "O", "name": "Fuel Scoop", "color": Color("#ED8936"), "desc": "Bow scoop (must touch bow exterior)", "walkable": false},
	{"ch": "V", "name": "Shuttle Bay", "color": Color("#3182CE"), "desc": "Small craft hangar (must touch exterior)", "walkable": true},
	{"ch": "K", "name": "Probes", "color": Color("#F56565"), "desc": "Probe launcher (must touch exterior)", "walkable": false},
	{"ch": "N", "name": "Scanner", "color": Color("#90CDF4"), "desc": "Survey scanner (non-walkable)", "walkable": false},
	{"ch": "U", "name": "Utility", "color": Color("#A0AEC0"), "desc": "Walkable utility / workshop room", "walkable": true},
	{"ch": "#", "name": "Structure", "color": Color("#2D3748"), "desc": "Solid structural bulkhead / hull fill", "walkable": false},
]

## Ordered Site / Outpost palette: {ch, name, color, desc, walkable}
const SITE_PALETTE: Array[Dictionary] = [
	{"ch": "P", "name": "Promenade", "color": Color("#8B7355"), "desc": "Main concourse, plaza, or outpost floor", "walkable": true},
	{"ch": "c", "name": "Corridor", "color": Color("#556070"), "desc": "Connecting hallway or pressurized walkway", "walkable": true},
	{"ch": "O", "name": "Observation", "color": Color("#2E86AB"), "desc": "Panoramic glass deck (exterior edges become windows)", "walkable": true},
	{"ch": "C", "name": "Cantina", "color": Color("#C97B2E"), "desc": "Lounge, bar, or crew mess alcove", "walkable": true},
	{"ch": "S", "name": "Shop / Bay", "color": Color("#3E8E68"), "desc": "Exchange, outfitter, or supply depot", "walkable": true},
	{"ch": "E", "name": "Entry / Lift", "color": Color("#38A3A5"), "desc": "Airlock lobby, landing pad entry, or hangar elevator", "walkable": true},
	{"ch": "#", "name": "Pillar / Wall", "color": Color("#2D343E"), "desc": "Planter column or interior structural pillar", "walkable": false},
]

const SITE_THEME_PRESETS: Dictionary = {
	"Coalition Sand": {"floor_color": "#6E5A46", "wall_color": "#B8A68E", "trim_color": "#28303B", "accent_color": "#F0A832", "sky_backdrop": true},
	"Frontier Rust": {"floor_color": "#5C473C", "wall_color": "#A08573", "trim_color": "#2A2422", "accent_color": "#E67E22", "sky_backdrop": true},
	"Cryo Research": {"floor_color": "#455A64", "wall_color": "#CFD8DC", "trim_color": "#1E293B", "accent_color": "#3CE0F0", "sky_backdrop": true},
	"Freeport Neon": {"floor_color": "#383447", "wall_color": "#6B6480", "trim_color": "#1A1826", "accent_color": "#F5A623", "sky_backdrop": false},
}

const SHIP_PAINT_PRESETS: Dictionary = {
	"Coalition Ivory": {"primary": "#D4D2CC", "secondary": "#2E3540", "accent": "#A8322E"},
	"Survey Amber": {"primary": "#D9DDE3", "secondary": "#2A2F39", "accent": "#F5A623"},
	"Naval Slate": {"primary": "#7A8694", "secondary": "#242B35", "accent": "#2EC4B6"},
	"Corsair Crimson": {"primary": "#4A3A3A", "secondary": "#1F1D22", "accent": "#E63946"},
}

var mode: String = MODE_SHIP
var data: Dictionary = {}
var active_layer_idx: int = 0
var source_path: String = ""
var dirty: bool = false

var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _palette_cache: Dictionary = {}


func _init() -> void:
	new_ship_template("shuttle")


# --- Palette Helpers --------------------------------------------------------------------------------------------

func palette() -> Array[Dictionary]:
	return SHIP_PALETTE if mode == MODE_SHIP else SITE_PALETTE


func char_info(ch: String) -> Dictionary:
	var key := "%s:%s" % [mode, ch]
	if _palette_cache.has(key):
		return _palette_cache[key] as Dictionary
	for item: Dictionary in palette():
		if String(item["ch"]) == ch:
			_palette_cache[key] = item
			return item
	return {"ch": ch, "name": "Empty" if ch == "." else ch, "color": Color(0, 0, 0, 0), "desc": "", "walkable": false}


func is_walkable_char(ch: String) -> bool:
	if ch == "." or ch == "#":
		return false
	return bool(char_info(ch).get("walkable", false))


# --- Grid & Layer Accessors -------------------------------------------------------------------------------------

func grid_width() -> int:
	var g: Dictionary = data.get("grid", {})
	if mode == MODE_SHIP:
		return int(g.get("length_cells", 14))
	var rows := active_rows()
	return String(rows[0]).length() if not rows.is_empty() else 16


func grid_height() -> int:
	var g: Dictionary = data.get("grid", {})
	if mode == MODE_SHIP:
		return int(g.get("beam_cells", 7))
	var rows := active_rows()
	return rows.size() if not rows.is_empty() else 12


func cell_meters() -> float:
	var g: Dictionary = data.get("grid", {})
	return float(g.get("cell_m", 1.5 if mode == MODE_SHIP else 2.0))


func layers() -> Array:
	var key := "decks" if mode == MODE_SHIP else "floors"
	if not data.has(key) or not (data[key] is Array):
		data[key] = []
	return data[key] as Array


func active_layer() -> Dictionary:
	var arr := layers()
	if arr.is_empty():
		return {}
	active_layer_idx = clampi(active_layer_idx, 0, arr.size() - 1)
	return arr[active_layer_idx] as Dictionary


func layer_below() -> Dictionary:
	var arr := layers()
	if active_layer_idx <= 0 or active_layer_idx >= arr.size():
		return {}
	return arr[active_layer_idx - 1] as Dictionary


func active_rows() -> Array:
	var ly := active_layer()
	return ly.get("rows", []) as Array if not ly.is_empty() else []


func get_cell(x: int, y: int, layer_idx: int = -1) -> String:
	var arr := layers()
	var idx := active_layer_idx if layer_idx < 0 else layer_idx
	if idx < 0 or idx >= arr.size():
		return "."
	var rows: Array = (arr[idx] as Dictionary).get("rows", [])
	if y < 0 or y >= rows.size():
		return "."
	var row := String(rows[y])
	if x < 0 or x >= row.length():
		return "."
	return row[x]


func set_cell_raw(x: int, y: int, ch: String, layer_idx: int = -1) -> bool:
	var arr := layers()
	var idx := active_layer_idx if layer_idx < 0 else layer_idx
	if idx < 0 or idx >= arr.size():
		return false
	var rows: Array = (arr[idx] as Dictionary).get("rows", [])
	if y < 0 or y >= rows.size():
		return false
	var row := String(rows[y])
	if x < 0 or x >= row.length():
		return false
	if row[x] == ch:
		return false
	rows[y] = row.substr(0, x) + ch + row.substr(x + 1)
	dirty = true
	return true


func mirror_cell(p: Vector2i) -> Vector2i:
	return Vector2i(p.x, grid_height() - 1 - p.y)


# --- Undo / Redo ------------------------------------------------------------------------------------------------

func push_undo() -> void:
	_undo_stack.append({
		"mode": mode,
		"layer": active_layer_idx,
		"data": data.duplicate(true),
	})
	if _undo_stack.size() > MAX_UNDO:
		_undo_stack.pop_front()
	_redo_stack.clear()


func can_undo() -> bool:
	return not _undo_stack.is_empty()


func can_redo() -> bool:
	return not _redo_stack.is_empty()


func undo() -> bool:
	if _undo_stack.is_empty():
		return false
	_redo_stack.append({"mode": mode, "layer": active_layer_idx, "data": data.duplicate(true)})
	var snap: Dictionary = _undo_stack.pop_back()
	mode = String(snap["mode"])
	data = (snap["data"] as Dictionary).duplicate(true)
	active_layer_idx = clampi(int(snap["layer"]), 0, maxi(0, layers().size() - 1))
	dirty = true
	return true


func redo() -> bool:
	if _redo_stack.is_empty():
		return false
	_undo_stack.append({"mode": mode, "layer": active_layer_idx, "data": data.duplicate(true)})
	var snap: Dictionary = _redo_stack.pop_back()
	mode = String(snap["mode"])
	data = (snap["data"] as Dictionary).duplicate(true)
	active_layer_idx = clampi(int(snap["layer"]), 0, maxi(0, layers().size() - 1))
	dirty = true
	return true


# --- Dungeon Scrawl Geometry Generators -------------------------------------------------------------------------

## Straight Bresenham line OR crisp L-shaped corridor (Dungeon Scrawl hallway tool), expanded by width.
static func line_cells(a: Vector2i, b: Vector2i, width: int = 1, l_shape: bool = false) -> Array[Vector2i]:
	var spine: Array[Vector2i] = []
	if l_shape:
		var corner := Vector2i(b.x, a.y) if absi(b.x - a.x) >= absi(b.y - a.y) else Vector2i(a.x, b.y)
		_append_segment(spine, a, corner)
		_append_segment(spine, corner, b)
	else:
		_append_segment(spine, a, b)

	var seen := {}
	var out: Array[Vector2i] = []
	var w := clampi(width, 1, 5)
	var lo := -int(floor(float(w - 1) * 0.5))
	var hi := lo + w - 1
	for p: Vector2i in spine:
		for dy in range(lo, hi + 1):
			for dx in range(lo, hi + 1):
				var q := Vector2i(p.x + dx, p.y + dy)
				if not seen.has(q):
					seen[q] = true
					out.append(q)
	return out


static func _append_segment(out: Array[Vector2i], a: Vector2i, b: Vector2i) -> void:
	var x0 := a.x
	var y0 := a.y
	var x1 := b.x
	var y1 := b.y
	var dx := absi(x1 - x0)
	var sx := 1 if x0 < x1 else -1
	var dy := -absi(y1 - y0)
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	while true:
		out.append(Vector2i(x0, y0))
		if x0 == x1 and y0 == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy


## Filled or hollow rectangle (Dungeon Scrawl room box tool).
static func rect_cells(a: Vector2i, b: Vector2i, hollow: bool = false) -> Array[Vector2i]:
	var x0 := mini(a.x, b.x)
	var x1 := maxi(a.x, b.x)
	var y0 := mini(a.y, b.y)
	var y1 := maxi(a.y, b.y)
	var out: Array[Vector2i] = []
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if not hollow or x == x0 or x == x1 or y == y0 or y == y1:
				out.append(Vector2i(x, y))
	return out


## Paints a list of cells with optional mirror symmetry. Returns true if anything changed.
func apply_cells(cells: Array[Vector2i], ch: String, mirror: bool = false, record_undo: bool = true) -> bool:
	if cells.is_empty():
		return false
	var targets: Array[Vector2i] = []
	var seen := {}
	var w := grid_width()
	var h := grid_height()
	for p: Vector2i in cells:
		if p.x >= 0 and p.x < w and p.y >= 0 and p.y < h:
			if not seen.has(p):
				seen[p] = true
				targets.append(p)
			if mirror:
				var m := mirror_cell(p)
				if m.x >= 0 and m.x < w and m.y >= 0 and m.y < h and not seen.has(m):
					seen[m] = true
					targets.append(m)
	var would_change := false
	for p: Vector2i in targets:
		if get_cell(p.x, p.y) != ch:
			would_change = true
			break
	if not would_change:
		return false
	if record_undo:
		push_undo()
	for p: Vector2i in targets:
		set_cell_raw(p.x, p.y, ch)
	if mode == MODE_SHIP and ch == ".":
		_prune_invalid_doors(active_layer())
	return true


## 4-connected flood fill from start cell.
func flood_fill(start: Vector2i, ch: String, mirror: bool = false) -> bool:
	var w := grid_width()
	var h := grid_height()
	if start.x < 0 or start.x >= w or start.y < 0 or start.y >= h:
		return false
	var target_ch := get_cell(start.x, start.y)
	if target_ch == ch:
		return false
	var stack: Array[Vector2i] = [start]
	var seen := {start: true}
	var cells: Array[Vector2i] = []
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		cells.append(p)
		for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q := p + step
			if q.x >= 0 and q.x < w and q.y >= 0 and q.y < h and not seen.has(q) and get_cell(q.x, q.y) == target_ch:
				seen[q] = true
				stack.append(q)
	return apply_cells(cells, ch, mirror, true)


# --- Ship Doors & Labels ----------------------------------------------------------------------------------------

func toggle_door(x: int, y: int, dir: String, mirror: bool = false) -> bool:
	if mode != MODE_SHIP:
		return false
	var ly := active_layer()
	if ly.is_empty():
		return false
	if dir != "e" and dir != "s":
		return false
	var w := grid_width()
	var h := grid_height()
	if not _door_edge_walkable(x, y, dir):
		return false

	var pairs: Array[Dictionary] = [{"x": x, "y": y, "dir": dir}]
	if mirror:
		var mx := x
		var my := (h - 1 - y) if dir == "e" else (h - 2 - y)
		if (mx != x or my != y) and my >= 0 and my < h and mx >= 0 and mx < w and _door_edge_walkable(mx, my, dir):
			pairs.append({"x": mx, "y": my, "dir": dir})

	push_undo()
	var doors: Array = ly.get("doors", [])
	ly["doors"] = doors
	var existed := _find_door_idx(doors, x, y, dir) >= 0
	for pair: Dictionary in pairs:
		var idx := _find_door_idx(doors, int(pair["x"]), int(pair["y"]), String(pair["dir"]))
		if existed:
			if idx >= 0:
				doors.remove_at(idx)
		else:
			if idx < 0:
				doors.append({"x": int(pair["x"]), "y": int(pair["y"]), "dir": String(pair["dir"])})
	dirty = true
	return true


func _door_edge_walkable(x: int, y: int, dir: String) -> bool:
	var nx := x + (1 if dir == "e" else 0)
	var ny := y + (1 if dir == "s" else 0)
	var a := get_cell(x, y)
	var b := get_cell(nx, ny)
	return is_walkable_char(a) and is_walkable_char(b)


func _find_door_idx(doors: Array, x: int, y: int, dir: String) -> int:
	for i in doors.size():
		var d: Dictionary = doors[i]
		if int(d.get("x", -1)) == x and int(d.get("y", -1)) == y and String(d.get("dir", "")) == dir:
			return i
	return -1


func _prune_invalid_doors(ly: Dictionary) -> void:
	if ly.is_empty() or not ly.has("doors"):
		return
	var doors: Array = ly["doors"]
	for i in range(doors.size() - 1, -1, -1):
		var d: Dictionary = doors[i]
		if not _door_edge_walkable(int(d.get("x", -1)), int(d.get("y", -1)), String(d.get("dir", ""))):
			doors.remove_at(i)


func set_ship_label(x: int, y: int, text: String) -> void:
	if mode != MODE_SHIP:
		return
	var ly := active_layer()
	if ly.is_empty():
		return
	push_undo()
	var labels: Array = ly.get("labels", [])
	ly["labels"] = labels
	var cleaned := text.strip_edges()
	for i in range(labels.size() - 1, -1, -1):
		var lb: Dictionary = labels[i]
		if int(lb.get("x", -1)) == x and int(lb.get("y", -1)) == y:
			if cleaned == "":
				labels.remove_at(i)
				dirty = true
				return
			lb["text"] = cleaned
			dirty = true
			return
	if cleaned != "":
		labels.append({"x": x, "y": y, "text": cleaned})
		dirty = true


# --- Site Room Key Pins -----------------------------------------------------------------------------------------

func place_site_pin(pin_kind: String, gx: float, gy: float, title: String = "") -> void:
	if mode != MODE_SITE:
		return
	push_undo()
	if not data.has("room_key") or not (data["room_key"] is Dictionary):
		data["room_key"] = {"player_spawn": {"x": 1.0, "y": 1.0, "level": 0, "yaw": 0.0}, "interactables": [], "npcs": []}
	var rk: Dictionary = data["room_key"]
	var cx := snappedf(gx, 0.25)
	var cy := snappedf(gy, 0.25)
	match pin_kind:
		"spawn":
			rk["player_spawn"] = {"x": cx, "y": cy, "level": int(active_layer().get("level", 0)), "yaw": 0.0}
		"elevator":
			var ints: Array = rk.get("interactables", [])
			rk["interactables"] = ints
			var t := title.strip_edges() if title.strip_edges() != "" else "HANGAR ELEVATOR"
			ints.append({
				"id": "elevator_hangar",
				"kind": "elevator",
				"title": t,
				"label": "RIDE ELEVATOR TO HANGAR BAY",
				"x": cx,
				"y": cy,
				"yaw": 0.0,
				"accent": "#3CE0F0",
			})
		"kiosk":
			var ints: Array = rk.get("interactables", [])
			rk["interactables"] = ints
			var n := ints.size() + 1
			var t := title.strip_edges() if title.strip_edges() != "" else "TERMINAL %02d" % n
			ints.append({
				"id": "goods" if n % 2 == 1 else "bar",
				"kind": "kiosk",
				"title": t,
				"label": "OPEN %s" % t.to_upper(),
				"x": cx,
				"y": cy,
				"yaw": 0.0,
				"accent": "#F0A832",
			})
		"npc":
			var npcs: Array = rk.get("npcs", [])
			rk["npcs"] = npcs
			var n := npcs.size() + 1
			var t := title.strip_edges() if title.strip_edges() != "" else "Outpost Crew %d" % n
			npcs.append({
				"name": t,
				"x": cx,
				"y": cy,
				"yaw": 0.0,
				"seed": 300 + n * 73,
				"role": "civilian_pro",
				"gender": "female" if n % 2 == 1 else "male",
				"bark": "Welcome to the outpost, Commander.",
			})
	dirty = true


func remove_nearest_site_pin(gx: float, gy: float, max_dist: float = 1.0) -> bool:
	if mode != MODE_SITE or not data.has("room_key"):
		return false
	var rk: Dictionary = data["room_key"]
	var best_arr: Array = []
	var best_idx := -1
	var best_d := max_dist
	for key in ["interactables", "npcs"]:
		var arr: Array = rk.get(key, [])
		for i in arr.size():
			var item: Dictionary = arr[i]
			var d := Vector2(float(item.get("x", -99)), float(item.get("y", -99))).distance_to(Vector2(gx, gy))
			if d < best_d:
				best_d = d
				best_arr = arr
				best_idx = i
	if best_idx >= 0:
		push_undo()
		best_arr.remove_at(best_idx)
		dirty = true
		return true
	return false


# --- Layer & Grid Resize Operations -----------------------------------------------------------------------------

func add_layer(above: bool = true) -> void:
	push_undo()
	var arr := layers()
	var w := grid_width()
	var h := grid_height()
	var empty_rows: Array = []
	var row_str := ".".repeat(w)
	for _y in h:
		empty_rows.append(row_str)
	if above:
		var next_lv := int((arr[arr.size() - 1] as Dictionary).get("level", 0)) + 1 if not arr.is_empty() else 0
		var entry := {"level": next_lv, "name": "Deck %d" % next_lv if mode == MODE_SHIP else "Level %d" % next_lv, "rows": empty_rows}
		if mode == MODE_SHIP:
			entry["doors"] = []
			entry["labels"] = []
		arr.append(entry)
		active_layer_idx = arr.size() - 1
	else:
		for ly: Dictionary in arr:
			ly["level"] = int(ly.get("level", 0)) + 1
		var entry := {"level": 0, "name": "Lower Deck" if mode == MODE_SHIP else "Lower Level", "rows": empty_rows}
		if mode == MODE_SHIP:
			entry["doors"] = []
			entry["labels"] = []
		arr.push_front(entry)
		active_layer_idx = 0
	dirty = true


func remove_active_layer() -> bool:
	var arr := layers()
	if arr.size() <= 1:
		return false
	push_undo()
	arr.remove_at(active_layer_idx)
	for i in arr.size():
		(arr[i] as Dictionary)["level"] = i
	active_layer_idx = clampi(active_layer_idx, 0, arr.size() - 1)
	dirty = true
	return true


func resize_grid(new_w: int, new_h: int) -> void:
	new_w = clampi(new_w, 4, 64)
	new_h = clampi(new_h, 4, 48)
	var old_w := grid_width()
	var old_h := grid_height()
	if new_w == old_w and new_h == old_h:
		return
	push_undo()
	var dx := int(floor(float(new_w - old_w) * 0.5))
	var dy := int(floor(float(new_h - old_h) * 0.5))
	for ly: Dictionary in layers():
		var old_rows: Array = ly.get("rows", [])
		var next_rows: Array = []
		for ny in new_h:
			var oy := ny - dy
			var line := ""
			for nx in new_w:
				var ox := nx - dx
				if oy >= 0 and oy < old_rows.size():
					var orow := String(old_rows[oy])
					if ox >= 0 and ox < orow.length():
						line += orow[ox]
					else:
						line += "."
				else:
					line += "."
			next_rows.append(line)
		ly["rows"] = next_rows
		if mode == MODE_SHIP:
			if ly.has("doors"):
				var ndoors: Array = []
				for d: Dictionary in ly["doors"]:
					var dnx := int(d.get("x", 0)) + dx
					var dny := int(d.get("y", 0)) + dy
					if dnx >= 0 and dnx < new_w and dny >= 0 and dny < new_h:
						ndoors.append({"x": dnx, "y": dny, "dir": String(d.get("dir", "e"))})
				ly["doors"] = ndoors
			if ly.has("labels"):
				var nlabels: Array = []
				for lb: Dictionary in ly["labels"]:
					var lnx := int(lb.get("x", 0)) + dx
					var lny := int(lb.get("y", 0)) + dy
					if lnx >= 0 and lnx < new_w and lny >= 0 and lny < new_h:
						nlabels.append({"x": lnx, "y": lny, "text": String(lb.get("text", ""))})
				ly["labels"] = nlabels
	if mode == MODE_SHIP:
		data["grid"]["length_cells"] = new_w
		data["grid"]["beam_cells"] = new_h
	dirty = true


# --- Validation -------------------------------------------------------------------------------------------------

## Returns {"errors": Array[String], "warnings": Array[String], "plan": Dictionary, "hull": Dictionary, "stats": Dictionary}
func validate() -> Dictionary:
	if mode == MODE_SHIP:
		var res := ShipFileRef.check(data)
		var hull := {}
		if (res["errors"] as Array).is_empty():
			hull = ShipFileRef.to_hull(data, res["plan"])
		elif not (res["plan"] as Dictionary).is_empty():
			# Build a preview-only hull dictionary even while the user is still drafting!
			hull = {
				"id": String(data.get("meta", {}).get("id", "draft")),
				"name": String(data.get("meta", {}).get("name", "Draft Ship")),
				"blueprint": data,
				"plan": res["plan"],
			}
		res["hull"] = hull
		return res

	# Site validation
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var parsed := SiteFileRef.from_dict(data, source_path)
	for e in parsed["errors"]:
		errors.append(String(e))
	var walkable_count := 0
	var obs_count := 0
	for ly: Dictionary in layers():
		for r in ly.get("rows", []):
			var rs := String(r)
			for i in rs.length():
				var ch := rs[i]
				if SiteFileRef.WALKABLE.has(ch):
					walkable_count += 1
				if ch == "O":
					obs_count += 1
	if walkable_count == 0:
		errors.append("Draw at least one walkable floor tile (Promenade, Corridor, Entry, etc.)")
	var rk: Dictionary = data.get("room_key", {})
	var spawn: Dictionary = rk.get("player_spawn", {})
	if spawn.is_empty():
		warnings.append("No player_spawn pin set (use Pin tool -> Spawn)")
	else:
		var sx := int(round(float(spawn.get("x", -1))))
		var sy := int(round(float(spawn.get("y", -1))))
		if not SiteFileRef.WALKABLE.has(get_cell(sx, sy, 0)):
			warnings.append("Player spawn (%d,%d) is not on a walkable tile" % [sx, sy])
	var ints: Array = rk.get("interactables", [])
	var npcs: Array = rk.get("npcs", [])
	return {
		"errors": errors,
		"warnings": warnings,
		"site": parsed["site"],
		"stats": {
			"walkable": walkable_count,
			"observation": obs_count,
			"interactables": ints.size(),
			"npcs": npcs.size(),
			"width_m": float(grid_width()) * cell_meters(),
			"height_m": float(grid_height()) * cell_meters(),
		},
	}


# --- Templates --------------------------------------------------------------------------------------------------

func new_ship_template(kind: String) -> void:
	_undo_stack.clear()
	_redo_stack.clear()
	mode = MODE_SHIP
	source_path = ""
	active_layer_idx = 0
	dirty = false

	if kind == "linnet" and FileAccess.file_exists("res://ships/linnet.ship"):
		load_file("res://ships/linnet.ship")
		return
	if kind == "beowulf" and FileAccess.file_exists("res://ships/beowulf.ship"):
		load_file("res://ships/beowulf.ship")
		return

	var w := 14 if kind == "shuttle" else 28
	var h := 7 if kind == "shuttle" else 13
	var deck_count := 1 if kind == "shuttle" else 2
	var decks: Array = []
	for d in deck_count:
		var rows: Array = []
		for _y in h:
			rows.append(".".repeat(w))
		decks.append({
			"level": d,
			"name": "Main Deck" if d == 0 else "Upper Deck",
			"rows": rows,
			"doors": [],
			"labels": [],
		})
	data = {
		"format": ShipFileRef.FORMAT,
		"version": ShipFileRef.VERSION,
		"meta": {
			"id": "custom_%s" % kind,
			"name": "Custom Shuttle" if kind == "shuttle" else "Custom Frigate",
			"role": "Light courier" if kind == "shuttle" else "Multi-deck cruiser",
			"designer": "Commander",
			"description": "Drafted on the 2kSpace Drafting Table.",
		},
		"grid": {
			"cell_m": 1.5,
			"deck_height_m": 3.0,
			"length_cells": w,
			"beam_cells": h,
		},
		"hull": {
			"style": "streamlined",
			"padding_cells": 0.5,
			"bow_taper": 0.65,
			"stern_taper": 0.2,
			"drive": "warp_ring",
			"paint": (SHIP_PAINT_PRESETS["Coalition Ivory"] as Dictionary).duplicate(),
		},
		"decks": decks,
		"editor": {"symmetry": "mirror"},
	}
	if kind == "shuttle":
		# Seed a tiny playable core spine so the user immediately sees the Dungeon Scrawl auto-walls & 3D hull
		data["decks"][0]["rows"] = [
			"..............",
			"..FFF.........",
			"..EERCC.......",
			"..EEcccBB.....",
			"..EERCC.......",
			"..FFFAA.......",
			"..............",
		]
		# Add life support and doors
		data["decks"][0]["rows"][2] = "..EERLLCC....."
		data["decks"][0]["rows"][4] = "..EERLLCC....."
		data["decks"][0]["doors"] = [
			{"x": 4, "y": 2, "dir": "s"},
			{"x": 4, "y": 3, "dir": "s"},
			{"x": 6, "y": 3, "dir": "e"},
			{"x": 5, "y": 4, "dir": "s"},
		]


func new_site_template(kind: String) -> void:
	_undo_stack.clear()
	_redo_stack.clear()
	mode = MODE_SITE
	source_path = ""
	active_layer_idx = 0
	dirty = false

	if kind == "pacifica" and FileAccess.file_exists("res://sites/pacifica_promenade.site"):
		load_file("res://sites/pacifica_promenade.site")
		return

	if kind == "listening_post":
		data = {
			"format": SiteFileRef.FORMAT_ID,
			"version": 1,
			"meta": {
				"id": "frontier_outpost",
				"name": "Frontier Listening Post",
				"kind": "planetary_outpost",
				"description": "Compact tabletop outpost with panoramic ops deck, cantina, and airlock lobby.",
			},
			"grid": {"cell_m": 2.0, "floor_height_m": 4.0},
			"theme": (SITE_THEME_PRESETS["Frontier Rust"] as Dictionary).duplicate(),
			"floors": [{
				"level": 0,
				"name": "Main Compound",
				"rows": [
					"...OOOOOOOO...",
					"..OOPPPPPPOO..",
					".CCPP#PP#PPSS.",
					".CCPPPPPPPPSS.",
					".CCPPPPPPPPSS.",
					"..PPccccccPP..",
					".....cccc.....",
					"....EEEEEE....",
					"....EEEEEE....",
					"..............",
				],
			}],
			"room_key": {
				"player_spawn": {"x": 6.5, "y": 7.5, "level": 0, "yaw": 0.0},
				"interactables": [
					{"id": "elevator_hangar", "kind": "elevator", "title": "AIRLOCK EXIT", "label": "RETURN TO LANDING PAD", "x": 6.5, "y": 8.4, "yaw": 0.0, "accent": "#3CE0F0"},
					{"id": "bar", "kind": "kiosk", "title": "OUTPOST MESS", "label": "OPEN OUTPOST MESS & CONTRACTS", "x": 1.5, "y": 3.5, "yaw": 1.57, "accent": "#F0A832"},
					{"id": "goods", "kind": "kiosk", "title": "SUPPLY TERMINAL", "label": "OPEN SUPPLY EXCHANGE", "x": 11.5, "y": 3.5, "yaw": -1.57, "accent": "#52D88A"},
				],
				"npcs": [
					{"name": "Station Chief", "x": 6.5, "y": 2.5, "yaw": 3.14, "seed": 412, "role": "coalition_ops", "gender": "female", "bark": "Quiet watch tonight. Sensors are clear out to the outer ring."},
				],
			},
		}
		return

	# Blank outpost grid
	var w := 16
	var h := 12
	var rows: Array = []
	for _y in h:
		rows.append(".".repeat(w))
	data = {
		"format": SiteFileRef.FORMAT_ID,
		"version": 1,
		"meta": {
			"id": "custom_outpost",
			"name": "Custom Outpost",
			"kind": "planetary_outpost",
			"description": "Drafted on the 2kSpace Drafting Table.",
		},
		"grid": {"cell_m": 2.0, "floor_height_m": 4.0},
		"theme": (SITE_THEME_PRESETS["Coalition Sand"] as Dictionary).duplicate(),
		"floors": [{"level": 0, "name": "Ground Level", "rows": rows}],
		"room_key": {
			"player_spawn": {"x": 7.5, "y": 6.0, "level": 0, "yaw": 0.0},
			"interactables": [],
			"npcs": [],
		},
	}


# --- File Load / Save -------------------------------------------------------------------------------------------

func load_file(path: String) -> String:
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return "Could not read file: %s" % path
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return "File is not valid JSON: %s" % path
	var d := parsed as Dictionary
	var fmt := String(d.get("format", ""))
	if fmt == ShipFileRef.FORMAT:
		mode = MODE_SHIP
	elif fmt == SiteFileRef.FORMAT_ID:
		mode = MODE_SITE
	else:
		return "Unknown format '%s' (expected 2kspace.ship or 2kspace.site)" % fmt
	_undo_stack.clear()
	_redo_stack.clear()
	data = d
	source_path = path
	active_layer_idx = 0
	dirty = false
	return ""


func save_to_user() -> Dictionary:
	var meta: Dictionary = data.get("meta", {})
	var raw_id := String(meta.get("id", "custom")).strip_edges().to_lower()
	var clean_id := ""
	for i in raw_id.length():
		var c := raw_id[i]
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_":
			clean_id += c
		elif c == " " or c == "-":
			clean_id += "_"
	if clean_id == "":
		clean_id = "custom_ship" if mode == MODE_SHIP else "custom_site"
	meta["id"] = clean_id
	data["meta"] = meta

	var dir_path := "user://ships" if mode == MODE_SHIP else "user://sites"
	var ext := "ship" if mode == MODE_SHIP else "site"
	DirAccess.make_dir_recursive_absolute(dir_path)
	var out_path := "%s/%s.%s" % [dir_path, clean_id, ext]
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "path": out_path, "error": "Failed to open %s for writing" % out_path}
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	source_path = out_path
	dirty = false
	if mode == MODE_SHIP:
		ShipFileRef.reload()
	return {"ok": true, "path": out_path, "error": ""}


static func list_files(for_mode: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ext := "ship" if for_mode == MODE_SHIP else "site"
	var dirs := ["res://ships", "user://ships"] if for_mode == MODE_SHIP else ["res://sites", "user://sites"]
	for dir_path: String in dirs:
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		var files: Array[String] = []
		for fname in d.get_files():
			if fname.get_extension().to_lower() == ext:
				files.append(fname)
		files.sort()
		for fname in files:
			var full := dir_path.path_join(fname)
			out.append({
				"path": full,
				"label": "%s  [%s]" % [fname.get_basename().to_upper(), "BUILT-IN" if dir_path.begins_with("res://") else "USER"],
			})
	return out
