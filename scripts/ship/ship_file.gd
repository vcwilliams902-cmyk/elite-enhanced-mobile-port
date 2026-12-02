class_name ShipFile
extends RefCounted

## Reads `.ship` deck-plan files (format "2kspace.ship" v1) and turns them into hulls ShipHulls can fly.
##
## The format and its rules are written down in docs/ship_designer_prompt.md; tools/validate_ship.py checks the
## same rules outside the game. Keep all three in step.
##
## Where ships come from, later folders replacing earlier ones by meta.id:
##   res://ships/            ships that come with the game
##   <game folder>/ships/    next to the exported game (mods), not used when running from the editor
##   user://ships/           the player's own folder (mods)
## A file with errors is skipped and its errors are printed.
##
## A loaded hull is a normal ShipHulls dictionary plus "source" ("file"), "path", "blueprint" (the parsed file,
## for the interior and hull builders) and "plan" (regions and modules worked out from the grid).

const FORMAT := "2kspace.ship"
const VERSION := 1
const EXT := "ship"

## char -> [id, walkable, module kind ("" for none), outside rule ("" / "aft" / "fore" / "any" / "any_warn")]
const CATALOG := {
	".": ["empty", false, "", ""],
	"#": ["structure", false, "", ""],
	"c": ["corridor", true, "", ""],
	"T": ["lift", true, "", ""],
	"^": ["ladder", true, "", ""],
	"B": ["bridge", true, "", "any_warn"],
	"S": ["sensors", false, "sensors", ""],
	"R": ["reactor", true, "power_plant", ""],
	"P": ["power_distributor", false, "power_dist", ""],
	"E": ["engine_room", true, "thrusters", "aft"],
	"J": ["jump_drive", true, "jump_drive", ""],
	"L": ["life_support", true, "life_support", ""],
	"F": ["fuel_tank", false, "fuel_tank", ""],
	"C": ["cargo_hold", true, "cargo", ""],
	"H": ["shield_generator", true, "shield", ""],
	"O": ["fuel_scoop", false, "scoop", "fore"],
	"K": ["probe_launcher", false, "probes", "any"],
	"N": ["survey_scanner", false, "scanner", ""],
	"W": ["hardpoint", false, "hardpoint", "any"],
	"A": ["airlock", true, "", "any"],
	"V": ["shuttle_bay", true, "", "any"],
	"Q": ["crew_quarters", true, "", ""],
	"M": ["medbay", true, "", ""],
	"G": ["galley", true, "", ""],
	"U": ["utility", true, "", ""],
}
const OPEN := ["c", "T", "^"]
const VERTICAL := ["T", "^"]
const REQUIRED := {"B": "bridge", "R": "reactor", "E": "engine room", "A": "airlock", "L": "life support", "F": "fuel tank"}
const OPTIONAL_CORE := {
	"J": "No jump drive: this ship can't leave its system.",
	"P": "No power distributor: the game fits a size 1 one in the bridge.",
	"S": "No sensors: the game fits a size 1 set in the bridge.",
}
const HULL_STYLES := ["streamlined", "wedge", "cylinder", "saucer", "box", "dispersed"]
const DRIVES := ["warp_ring", "none"]
const STEPS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const MAX_CELLS := 1024

## Hull numbers from the plan, tuned so a Wren-sized plan (~80 occupied cells, ~21 m) lands near the Wren.
const MASS_PER_CELL := 0.25      # tonnes of structure per occupied cell
const HULL_PER_CELL := 1.25      # hull points per occupied cell
const COST_PER_CELL := 50.0      # credits per occupied cell, before modules
const CELLS_PER_UTILITY := 40    # one utility mount per this many occupied cells
const CELLS_PER_BERTH := 4

static var _hulls: Dictionary = {}       # id -> hull dictionary
static var _reports: Dictionary = {}     # path -> {errors, warnings}
static var _loaded := false


## Every hull loaded from .ship files, by id. Loads the folders the first time.
static func hulls() -> Dictionary:
	if not _loaded:
		reload()
	return _hulls


## Errors and warnings per file from the last load: {path: {"errors": [...], "warnings": [...]}}.
static func reports() -> Dictionary:
	if not _loaded:
		reload()
	return _reports


static func search_dirs() -> Array[String]:
	var dirs: Array[String] = ["res://ships"]
	if not OS.has_feature("editor"):
		dirs.append(OS.get_executable_path().get_base_dir().path_join("ships"))
	dirs.append("user://ships")
	return dirs


## Reads every folder again. Built-in hulls in ShipHulls.HULLS can't be replaced by a file.
static func reload() -> void:
	_loaded = true
	_hulls = {}
	_reports = {}
	for dir in search_dirs():
		for path in _ship_paths(dir):
			var res := load_path(path)
			_reports[path] = {"errors": res["errors"], "warnings": res["warnings"]}
			if not (res["errors"] as Array).is_empty():
				push_warning("%s not loaded:\n  %s" % [path, "\n  ".join(res["errors"])])
				continue
			var hull: Dictionary = res["hull"]
			var id := String(hull["id"])
			if ShipHulls.HULLS.has(id):
				push_warning("%s: id \"%s\" belongs to a built-in hull, skipped" % [path, id])
				continue
			_hulls[id] = hull


static func _ship_paths(dir: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.get_extension().to_lower() == EXT:
			out.append(dir.path_join(f))
	out.sort()
	return out


## Reads one file. Returns {"errors", "warnings", "hull"} (hull is empty when there are errors).
static func load_path(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text == "" and FileAccess.get_open_error() != OK:
		return {"errors": ["can't open the file"], "warnings": [], "hull": {}}
	var res := parse_text(text)
	if not (res["hull"] as Dictionary).is_empty():
		res["hull"]["path"] = path
	return res


static func parse_text(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"errors": ["not valid JSON (line %d: %s)" % [json.get_error_line(), json.get_error_message()]], "warnings": [], "hull": {}}
	if not (json.data is Dictionary):
		return {"errors": ["the file must hold one JSON object"], "warnings": [], "hull": {}}
	return from_data(json.data)


## Checks a parsed .ship and builds its hull. Returns {"errors", "warnings", "hull", "plan"}.
static func from_data(data: Dictionary) -> Dictionary:
	var res := check(data)
	res["hull"] = {}
	if (res["errors"] as Array).is_empty():
		res["hull"] = to_hull(data, res["plan"])
	return res


# --- Checks ------------------------------------------------------------------------------------------------------

## The rules from the spec. Returns {"errors": [String], "warnings": [String], "plan": {...}}.
## plan: {length, beam, decks{level: rows}, regions[{deck, ch, cells[Vector2i]}], modules[{kind, size, cells}],
##        occupied, berths, length_m, beam_m, height_m}
static func check(data: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var out := {"errors": errors, "warnings": warnings, "plan": {}}
	if String(data.get("format", "")) != FORMAT:
		errors.append("format must be \"%s\"" % FORMAT)
	if not _is_int(data.get("version")) or int(data.get("version")) != VERSION:
		errors.append("version must be %d" % VERSION)
	var meta: Dictionary = data.get("meta", {}) if data.get("meta", {}) is Dictionary else {}
	var id := String(meta.get("id", ""))
	if not _valid_id(id):
		errors.append("meta.id must be lower case letters, digits and underscores")
	if String(meta.get("name", "")).strip_edges() == "":
		errors.append("meta.name is empty")
	var grid: Dictionary = data.get("grid", {}) if data.get("grid", {}) is Dictionary else {}
	var gl = grid.get("length_cells")
	var gb = grid.get("beam_cells")
	if not (_is_int(gl) and _is_int(gb) and int(gl) >= 1 and int(gb) >= 1 and int(gl) <= MAX_CELLS and int(gb) <= MAX_CELLS):
		errors.append("grid.length_cells and grid.beam_cells must be whole numbers 1..%d" % MAX_CELLS)
		return out
	var L := int(gl)
	var Bm := int(gb)
	var hull: Dictionary = data.get("hull", {}) if data.get("hull", {}) is Dictionary else {}
	if not HULL_STYLES.has(String(hull.get("style", ""))):
		errors.append("hull.style must be one of %s" % ", ".join(HULL_STYLES))
	if not DRIVES.has(String(hull.get("drive", "none"))):
		errors.append("hull.drive must be one of %s" % ", ".join(DRIVES))

	var decks: Array = data.get("decks", []) if data.get("decks", []) is Array else []
	if decks.is_empty():
		errors.append("no decks")
		return out
	var levels: Array[int] = []
	var grids := {}  # level -> PackedStringArray rows
	for d in decks:
		if not (d is Dictionary) or not _is_int(d.get("level")):
			errors.append("every deck needs a whole-number level")
			return out
		var lv := int(d["level"])
		levels.append(lv)
		var rows: Array = d.get("rows", []) if d.get("rows", []) is Array else []
		var ok := rows.size() == Bm
		for r in rows:
			ok = ok and r is String and (r as String).length() == L
		if not ok:
			errors.append("deck %d: needs %d rows of %d characters" % [lv, Bm, L])
			continue
		var packed := PackedStringArray()
		for y in Bm:
			var r := String(rows[y])
			for x in L:
				if not CATALOG.has(r[x]):
					errors.append("deck %d (%d,%d): unknown character '%s'" % [lv, x, y, r[x]])
			packed.append(r)
		grids[lv] = packed
	levels.sort()
	for i in levels.size():
		if levels[i] != levels[0] + i:
			errors.append("deck levels must be unique whole numbers with no gaps")
			break
	if not errors.is_empty():
		return out

	# Exterior: empty cells joined to the grid edge (everything outside the grid counts too).
	var exterior := {}  # level -> {Vector2i: true}
	for lv: int in grids.keys():
		var rows: PackedStringArray = grids[lv]
		var ext := {}
		var stack: Array[Vector2i] = []
		for y in Bm:
			for x in L:
				if (x == 0 or y == 0 or x == L - 1 or y == Bm - 1) and rows[y][x] == ".":
					stack.append(Vector2i(x, y))
		while not stack.is_empty():
			var p: Vector2i = stack.pop_back()
			if ext.has(p):
				continue
			ext[p] = true
			for s: Vector2i in STEPS:
				var q := p + s
				if _cell(grids, L, Bm, lv, q) == "." and not ext.has(q):
					stack.append(q)
		exterior[lv] = ext
		var holes := 0
		for y in Bm:
			for x in L:
				if rows[y][x] == "." and not ext.has(Vector2i(x, y)):
					holes += 1
		if holes > 0:
			warnings.append("deck %d: %d enclosed empty cells will be filled as structure" % [lv, holes])

	# Regions: same character, 4-connected, per deck.
	var regions: Array[Dictionary] = []
	var seen := {}
	for lv: int in levels:
		var rows: PackedStringArray = grids[lv]
		for y in Bm:
			for x in L:
				var ch := rows[y][x]
				var key := Vector3i(x, y, lv)
				if ch == "." or ch == "#" or seen.has(key):
					continue
				var cells: Array[Vector2i] = []
				var stack: Array[Vector2i] = [Vector2i(x, y)]
				seen[key] = true
				while not stack.is_empty():
					var p: Vector2i = stack.pop_back()
					cells.append(p)
					for s: Vector2i in STEPS:
						var q := p + s
						var qk := Vector3i(q.x, q.y, lv)
						if _cell(grids, L, Bm, lv, q) == ch and not seen.has(qk):
							seen[qk] = true
							stack.append(q)
				regions.append({"deck": lv, "ch": ch, "cells": cells})

	for r in regions:
		var info: Array = CATALOG[r["ch"]]
		var rule := String(info[3])
		if rule == "":
			continue
		var lv := int(r["deck"])
		var first: Vector2i = r["cells"][0]
		var where := "deck %d %s at (%d,%d)" % [lv, info[0], first.x, first.y]
		var touches := false
		for c: Vector2i in r["cells"]:
			match rule:
				"aft":
					touches = touches or _is_ext(exterior, L, Bm, lv, c + Vector2i(-1, 0))
				"fore":
					touches = touches or _is_ext(exterior, L, Bm, lv, c + Vector2i(1, 0))
				_:
					for s: Vector2i in STEPS:
						touches = touches or _is_ext(exterior, L, Bm, lv, c + s)
		if touches:
			continue
		match rule:
			"aft":
				errors.append("%s: must touch the hull at the stern (empty space aft of it)" % where)
			"fore":
				errors.append("%s: must touch the hull at the bow" % where)
			"any":
				errors.append("%s: must touch the outside of the hull" % where)
			_:
				warnings.append("%s: has no windows (viewscreen only)" % where)

	# Walkable graph: same character, open-to-open, doors, and lifts/ladders between decks.
	var links := {}  # Vector3i -> {Vector3i: true}
	for lv: int in levels:
		var rows: PackedStringArray = grids[lv]
		for y in Bm:
			for x in L:
				var ch := rows[y][x]
				if not bool(CATALOG[ch][1]):
					continue
				var a := Vector3i(x, y, lv)
				if not links.has(a):
					links[a] = {}
				for s: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
					var o := _cell(grids, L, Bm, lv, Vector2i(x, y) + s)
					if o != "" and bool(CATALOG[o][1]) and (o == ch or (OPEN.has(ch) and OPEN.has(o))):
						_link(links, a, Vector3i(x + s.x, y + s.y, lv))
				if VERTICAL.has(ch):
					var up := _cell(grids, L, Bm, lv + 1, Vector2i(x, y))
					var down := _cell(grids, L, Bm, lv - 1, Vector2i(x, y))
					if up == ch:
						_link(links, a, Vector3i(x, y, lv + 1))
					if up != ch and down != ch and levels.size() > 1:
						errors.append("deck %d %s at (%d,%d): needs the same cell on the deck above or below" % [lv, CATALOG[ch][0], x, y])
	for d in decks:
		var lv := int(d["level"])
		var doors: Array = d.get("doors", []) if d.get("doors", []) is Array else []
		for i in doors.size():
			var door = doors[i]
			if not (door is Dictionary) or not _is_int(door.get("x")) or not _is_int(door.get("y")):
				errors.append("deck %d door %d: needs whole-number x and y" % [lv, i])
				continue
			var dr := String(door.get("dir", ""))
			if dr != "e" and dr != "s":
				errors.append("deck %d door %d: dir must be \"e\" or \"s\"" % [lv, i])
				continue
			var p := Vector2i(int(door["x"]), int(door["y"]))
			var q := p + (Vector2i(1, 0) if dr == "e" else Vector2i(0, 1))
			var a := _cell(grids, L, Bm, lv, p)
			var b := _cell(grids, L, Bm, lv, q)
			if a == "" or b == "" or not bool(CATALOG[a][1]) or not bool(CATALOG[b][1]):
				errors.append("deck %d door at (%d,%d,%s): must sit between two walkable cells" % [lv, p.x, p.y, dr])
			elif a == b or (OPEN.has(a) and OPEN.has(b)):
				warnings.append("deck %d door at (%d,%d,%s): both sides are already open to each other" % [lv, p.x, p.y, dr])
			else:
				_link(links, Vector3i(p.x, p.y, lv), Vector3i(q.x, q.y, lv))
		var labels: Array = d.get("labels", []) if d.get("labels", []) is Array else []
		for lab in labels:
			if not (lab is Dictionary) or _cell(grids, L, Bm, lv, Vector2i(int(lab.get("x", -1)), int(lab.get("y", -1)))) == "":
				errors.append("deck %d label: outside the grid" % lv)

	var present := {}
	for r in regions:
		present[r["ch"]] = true
	for ch: String in REQUIRED.keys():
		if not present.has(ch):
			errors.append("ship has no %s" % REQUIRED[ch])
	for ch: String in OPTIONAL_CORE.keys():
		if not present.has(ch):
			warnings.append(OPTIONAL_CORE[ch])

	var reached := {}
	var stack: Array[Vector3i] = []
	for k: Vector3i in links.keys():
		if _cell(grids, L, Bm, k.z, Vector2i(k.x, k.y)) == "A":
			reached[k] = true
			stack.append(k)
	while not stack.is_empty():
		var k: Vector3i = stack.pop_back()
		for q: Vector3i in (links[k] as Dictionary).keys():
			if not reached.has(q):
				reached[q] = true
				stack.append(q)
	if not reached.is_empty():  # no airlock is already its own error
		for r in regions:
			var first: Vector2i = r["cells"][0]
			if bool(CATALOG[r["ch"]][1]) and not reached.has(Vector3i(first.x, first.y, int(r["deck"]))):
				errors.append("deck %d %s at (%d,%d): can't be reached from an airlock (add a door)" % [r["deck"], CATALOG[r["ch"]][0], first.x, first.y])

	# Modules: core kinds summed over the ship, everything else one per region.
	var modules: Array[Dictionary] = []
	var core_cells := {}
	var berth_cells := 0
	for r in regions:
		var kind := String(CATALOG[r["ch"]][2])
		var n := (r["cells"] as Array).size()
		if r["ch"] == "Q":
			berth_cells += n
		if kind == "":
			continue
		if ShipModules.CORE_KINDS.has(kind):
			core_cells[kind] = int(core_cells.get(kind, 0)) + n
		elif kind == "hardpoint":
			modules.append({"kind": kind, "size": hardpoint_size(n), "cells": n})
		else:
			modules.append({"kind": kind, "size": module_size(n), "cells": n})
	var core: Array[Dictionary] = []
	for kind: String in ShipModules.CORE_KINDS:
		if core_cells.has(kind):
			core.append({"kind": kind, "size": module_size(int(core_cells[kind])), "cells": int(core_cells[kind])})
	core.append_array(modules)

	var occupied := 0
	var min_x := L
	var max_x := -1
	var min_y := Bm
	var max_y := -1
	for lv: int in levels:
		var rows: PackedStringArray = grids[lv]
		for y in Bm:
			for x in L:
				if rows[y][x] != ".":
					occupied += 1
					min_x = mini(min_x, x)
					max_x = maxi(max_x, x)
					min_y = mini(min_y, y)
					max_y = maxi(max_y, y)
	var cell_m := float(grid.get("cell_m", 1.5))
	out["plan"] = {
		"length": L, "beam": Bm, "decks": grids, "regions": regions, "modules": core,
		"occupied": occupied, "berths": berth_cells / CELLS_PER_BERTH,
		"length_m": maxf(0.0, max_x - min_x + 1) * cell_m,
		"beam_m": maxf(0.0, max_y - min_y + 1) * cell_m,
		"height_m": levels.size() * float(grid.get("deck_height_m", 3.0)),
	}
	return out


static func module_size(cells: int) -> int:
	if cells <= 3:
		return 1
	if cells <= 7:
		return 2
	if cells <= 15:
		return 3
	if cells <= 31:
		return 4
	if cells <= 63:
		return 5
	return 6


static func hardpoint_size(cells: int) -> int:
	if cells <= 1:
		return 1
	if cells == 2:
		return 2
	if cells <= 4:
		return 3
	return 4


# --- Hull --------------------------------------------------------------------------------------------------------

## A ShipHulls-style hull from a checked file. Painted rooms set the slot sizes; the stock fit is E grade in every
## slot that has a room for it (C grade fuel, phasers on the hardpoints, one shield generator).
static func to_hull(data: Dictionary, plan: Dictionary) -> Dictionary:
	var meta: Dictionary = data["meta"]
	var core := {}
	for kind: String in ShipModules.CORE_KINDS:
		core[kind] = 1
	var optional: Array[int] = []
	var hardpoints: Array[int] = []
	var stock := {}
	var has_shield := false
	for m: Dictionary in plan["modules"]:
		var kind := String(m["kind"])
		var size := int(m["size"])
		if ShipModules.CORE_KINDS.has(kind):
			core[kind] = size
		elif kind == "hardpoint":
			hardpoints.append(size)
			stock["hp%d" % hardpoints.size()] = ShipModules.weapon_id("phaser", size)
		else:
			optional.append(size)
			var key := "opt%d" % optional.size()
			match kind:
				"cargo":
					stock[key] = ShipModules.optional_id("cargo", size, "E")
				"shield":
					if not has_shield:
						stock[key] = ShipModules.optional_id("shield", size, "E")
						has_shield = true
				"scoop":
					stock[key] = ShipModules.optional_id("scoop", size, "E")
				"probes", "scanner":
					stock[key] = ShipModules.optional_id(kind, mini(size, 3), "E")
	# Ensure a .ship hull's stock E-grade reactor can power its own stock loadout.
	var stock_draw := 0.0
	for kind: String in ShipModules.CORE_KINDS:
		var g := "C" if kind == "fuel_tank" else "E"
		stock_draw += float(ShipModules.get_module(ShipModules.core_id(kind, int(core[kind]), g)).get("power", 0.0))
	for k: String in stock.keys():
		stock_draw += float(ShipModules.get_module(String(stock[k])).get("power", 0.0))
	while int(core["power_plant"]) < 6:
		var pp := ShipModules.get_module(ShipModules.core_id("power_plant", int(core["power_plant"]), "E"))
		if float((pp.get("stats", {}) as Dictionary).get("output", 0.0)) + 0.0001 >= stock_draw:
			break
		core["power_plant"] = int(core["power_plant"]) + 1
	var occupied := int(plan["occupied"])
	return {
		"id": String(meta["id"]),
		"name": String(meta["name"]),
		"role": String(meta.get("role", "")),
		"creator_id": "",
		"cost": roundi(occupied * COST_PER_CELL),
		"mass": snappedf(occupied * MASS_PER_CELL, 0.1),
		"hull": maxi(20, roundi(occupied * HULL_PER_CELL)),
		"agility": snappedf(clampf(1.2 - 0.01 * float(plan["length_m"]), 0.4, 1.3), 0.01),
		"core": core,
		"optional": optional,
		"hardpoints": hardpoints,
		"utility": maxi(1, occupied / CELLS_PER_UTILITY),
		"stock": stock,
		"berths": int(plan["berths"]),
		"source": "file",
		"blueprint": data,
		"plan": plan,
	}


# --- Helpers -----------------------------------------------------------------------------------------------------

static func _cell(grids: Dictionary, L: int, Bm: int, lv: int, p: Vector2i) -> String:
	if not grids.has(lv) or p.x < 0 or p.y < 0 or p.x >= L or p.y >= Bm:
		return ""
	return (grids[lv] as PackedStringArray)[p.y][p.x]


static func _is_ext(exterior: Dictionary, L: int, Bm: int, lv: int, p: Vector2i) -> bool:
	if p.x < 0 or p.y < 0 or p.x >= L or p.y >= Bm:
		return true
	return (exterior[lv] as Dictionary).has(p)


static func _link(links: Dictionary, a: Vector3i, b: Vector3i) -> void:
	if not links.has(a):
		links[a] = {}
	if not links.has(b):
		links[b] = {}
	links[a][b] = true
	links[b][a] = true


static func _is_int(v) -> bool:
	return (v is int) or (v is float and is_equal_approx(v, roundf(v)))


static func _valid_id(id: String) -> bool:
	if id == "":
		return false
	for ch in id:
		if not ((ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_"):
			return false
	return true
