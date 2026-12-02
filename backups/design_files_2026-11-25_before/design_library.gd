class_name DesignLibrary
extends RefCounted

## Saved block designs (.2kbp files): ships, stations, lot builds and props, all in one format.
##
## A .2kbp file is JSON text:
##   {"format": "2kbp", "version": 1, "name", "kind", "cell_m", "bounds": {"origin", "size"} (cells),
##    "stats": {bricks, mass, thrust, materials}, "created", "modified", "grid": BlockGrid.to_dict()}
## Stock designs ship with the game in res://data/blueprints/ (read-only once exported); the player's own go in
## user://blueprints/. A thumbnail <slug>.png may sit next to a file.
##
## A design can be placed inside another grid as ONE piece (a prop in a mall, an engine pack on a ship). Its part id
## is "design:<ref>", where ref is "stock/<slug>" or "user/<slug>". The piece's footprint comes from the design's size
## in metres, so a 0.1 m prop sits on a 0.5 m grid too. Its geometry is baked once per design (hidden faces already
## removed) and merged into the host chunk's mesh, so props cost no extra draw calls.

const FORMAT := "2kbp"
const VERSION := 1
const EXT := ".2kbp"
const STOCK_DIR := "res://data/blueprints"
const USER_DIR := "user://blueprints"
const KINDS := ["prop", "ship", "station", "lot", "part"]
const PART_PREFIX := "design:"
const MAX_NEST := 4

## Folder overrides, so tests can work in a scratch folder.
static var stock_dir := STOCK_DIR
static var user_dir := USER_DIR

static var _design_cache: Dictionary = {}   # ref -> design Dictionary ({} when missing)
static var _bake_cache: Dictionary = {}     # ref -> {"surfaces", "boxes", "stats", "tris"}
static var _baking: Dictionary = {}         # refs being baked right now (stops a design containing itself)


## A design record from a grid. `kind` is one of KINDS.
static func make(grid: BlockGrid, name: String, kind: String = "prop") -> Dictionary:
	var lo := Vector3i(2147483647, 2147483647, 2147483647)
	var hi := Vector3i(-2147483647, -2147483647, -2147483647)
	for id: int in grid.bricks.keys():
		var r: Dictionary = grid.bricks[id]
		var o: Vector3i = r["origin"]
		var h: Vector3i = o + (r["span"] as Vector3i)
		lo = Vector3i(mini(lo.x, o.x), mini(lo.y, o.y), mini(lo.z, o.z))
		hi = Vector3i(maxi(hi.x, h.x), maxi(hi.y, h.y), maxi(hi.z, h.z))
	if grid.bricks.is_empty():
		lo = Vector3i.ZERO
		hi = Vector3i.ONE
	var st := grid.get_stats()
	var now := Time.get_datetime_string_from_system(true)
	return {
		"format": FORMAT,
		"version": VERSION,
		"name": name.strip_edges() if name.strip_edges() != "" else "Untitled",
		"kind": kind if KINDS.has(kind) else "prop",
		"cell_m": grid.cell_m,
		"bounds": {"origin": [lo.x, lo.y, lo.z], "size": [hi.x - lo.x, hi.y - lo.y, hi.z - lo.z]},
		"stats": {
			"bricks": int(st["bricks"]), "mass": float(st["mass"]), "thrust": float(st["thrust"]),
			"materials": st["materials"],
		},
		"created": now,
		"modified": now,
		"grid": grid.to_dict(),
	}


## A file-safe name: lower case letters, digits and underscores.
static func slugify(name: String) -> String:
	var out := ""
	for ch in name.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif not out.ends_with("_"):
			out += "_"
	out = out.trim_prefix("_").trim_suffix("_")
	return out if out != "" else "untitled"


static func _dir_for(source: String) -> String:
	return stock_dir if source == "stock" else user_dir


static func path_for(source: String, slug: String) -> String:
	return "%s/%s%s" % [_dir_for(source), slug, EXT]


## Writes a design to the player's folder (or "stock"). Keeps the original "created" time when overwriting.
## Returns the ref ("user/<slug>"), or "" when it could not be written. `thumb` (optional) is saved beside it.
static func save(design: Dictionary, source: String = "user", thumb: Image = null) -> String:
	var slug := slugify(String(design.get("name", "")))
	var dir := _dir_for(source)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir) if dir.begins_with("user://") or dir.begins_with("res://") else dir)
	var path := path_for(source, slug)
	var d := design.duplicate(true)
	var old := read_file(path)
	if not old.is_empty():
		d["created"] = old.get("created", d.get("created", ""))
	d["modified"] = Time.get_datetime_string_from_system(true)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("design: cannot write %s" % path)
		return ""
	f.store_string(JSON.stringify(d, "\t"))
	f = null
	if thumb != null and not thumb.is_empty():
		thumb.save_png(path.get_basename() + ".png")
	var ref := "%s/%s" % [source, slug]
	forget(ref)
	return ref


## Reads and checks a .2kbp file. {} when missing or not a design.
static func read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not parsed is Dictionary:
		return {}
	var d: Dictionary = parsed
	if String(d.get("format", "")) != FORMAT or not d.get("grid", null) is Dictionary:
		return {}
	return d


## The design a ref names ("stock/<slug>" or "user/<slug>"), cached. {} when missing.
static func load_ref(ref: String) -> Dictionary:
	if _design_cache.has(ref):
		return _design_cache[ref]
	var parts := ref.split("/", false, 1)
	var d := {}
	if parts.size() == 2 and (parts[0] == "stock" or parts[0] == "user"):
		d = read_file(path_for(parts[0], parts[1]))
	_design_cache[ref] = d
	return d


## Drop cached copies of a design (after it is saved again).
static func forget(ref: String) -> void:
	_design_cache.erase(ref)
	_bake_cache.erase(ref)


static func forget_all() -> void:
	_design_cache.clear()
	_bake_cache.clear()


## Every design on disk, stock first then the player's, each {"ref", "source", "slug", "name", "kind", "cell_m",
## "bricks", "thumb" (path or "")}. `kind` "" lists all kinds.
static func list(kind: String = "") -> Array:
	var out: Array = []
	for source: String in ["stock", "user"]:
		var dir := _dir_for(source)
		var da := DirAccess.open(dir)
		if da == null:
			continue
		var names: Array = []
		for fname in da.get_files():
			if fname.ends_with(EXT):
				names.append(fname)
		names.sort()
		for fname: String in names:
			var slug := fname.trim_suffix(EXT)
			var d := read_file("%s/%s" % [dir, fname])
			if d.is_empty() or (kind != "" and String(d.get("kind", "")) != kind):
				continue
			var thumb := "%s/%s.png" % [dir, slug]
			out.append({
				"ref": "%s/%s" % [source, slug], "source": source, "slug": slug,
				"name": String(d.get("name", slug)), "kind": String(d.get("kind", "prop")),
				"cell_m": float(d.get("cell_m", 0.5)), "bricks": int((d.get("stats", {}) as Dictionary).get("bricks", 0)),
				"thumb": thumb if FileAccess.file_exists(thumb) else "",
			})
	return out


static func is_design_part(part_id: String) -> bool:
	return part_id.begins_with(PART_PREFIX)


static func part_id_for(ref: String) -> String:
	return PART_PREFIX + ref


## The part a placed design acts as: a fixed-size piece sized by the design's bounds in metres.
## A missing design gives a placeholder (hazard box, 1 cell unless the host stored a size) so layouts are kept.
static func part_for(part_id: String) -> Dictionary:
	var ref := part_id.trim_prefix(PART_PREFIX)
	var d := load_ref(ref)
	if d.is_empty():
		return {
			"label": "MISSING DESIGN %s" % ref, "category": "DESIGN", "shape": "cube", "size": Vector3i.ONE,
			"mat": "hazard", "mass": 1.0, "stretch": false, "missing": true, "design_ref": ref,
		}
	var b: Dictionary = d.get("bounds", {})
	var sz: Array = b.get("size", [1, 1, 1])
	var c := float(d.get("cell_m", 0.5))
	var st: Dictionary = d.get("stats", {})
	return {
		"label": String(d.get("name", ref)).to_upper(), "category": "DESIGN", "shape": "design",
		"size_m": Vector3(float(sz[0]), float(sz[1]), float(sz[2])) * c,
		"mat": "hull_white", "mass": float(st.get("mass", 1.0)), "thrust": float(st.get("thrust", 0.0)),
		"stretch": false, "design_ref": ref,
	}


## The design's geometry and collision, centred on its bounds, in metres: {"surfaces": mat -> [verts, normals, uvs],
## "boxes": [[Transform3D, Vector3 size]], "tris": int}. Baked once per design; nested designs bake recursively.
static func baked(ref: String) -> Dictionary:
	if _bake_cache.has(ref):
		return _bake_cache[ref]
	var empty := {"surfaces": {}, "boxes": [], "tris": 0}
	var d := load_ref(ref)
	if d.is_empty() or _baking.has(ref) or _baking.size() >= MAX_NEST:
		return empty
	_baking[ref] = true
	var g := BlockGrid.new()
	g.render_modules = false
	g.from_dict(d["grid"] as Dictionary)
	var b: Dictionary = d.get("bounds", {})
	var bo: Array = b.get("origin", [0, 0, 0])
	var bs: Array = b.get("size", [1, 1, 1])
	var centre := (Vector3(float(bo[0]), float(bo[1]), float(bo[2])) + Vector3(float(bs[0]), float(bs[1]), float(bs[2])) * 0.5) * g.cell_m
	var out := g.bake(Transform3D(Basis.IDENTITY, -centre))
	g.free()
	_baking.erase(ref)
	_bake_cache[ref] = out
	return out
