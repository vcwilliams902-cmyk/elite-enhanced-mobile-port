class_name AvatarCatalog
extends RefCounted
## Everything the kit can put on a character: parts from models/parts.json (written by build_kit.py)
## and face layers from face_layers/manifest.json (written by gen_face_layers.py).

const ROOT := "res://addons/studio_avatar/"
const CORE_PACK := "avatar_core"
const ALL_PACKS: PackedStringArray = ["pack_scifi_retro", "pack_contemporary", "pack_medieval", "pack_uniforms", "pack_gear"]
## Genre of each wardrobe pack, matched against gear "tags" so a sci-fi crew member isn't handed a quiver.
const PACK_GENRE := {"pack_medieval": ["fantasy"], "pack_contemporary": ["modern"], "pack_uniforms": ["modern"], "pack_scifi_retro": ["modern"]}

static var _parts: Dictionary = {}
static var _clip_pairs: Dictionary = {}
static var _hat_safe: PackedStringArray = []
static var _hat_blockers: PackedStringArray = []
static var _long_tails: PackedStringArray = []
static var _earless: Dictionary = {}
static var _gear_clashes: Dictionary = {}
static var _palette_hints: Dictionary = {}
static var _face: Dictionary = {}
static var _defaults: Dictionary = {}


static func _ensure() -> void:
	if not _parts.is_empty():
		return
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "models/parts.json"))
	_parts = meta["parts"]
	_clip_pairs = meta["clip_pairs"]
	_hat_safe = PackedStringArray(meta["hat_safe_hair"])
	_hat_blockers = PackedStringArray(meta.get("hat_blockers", []))
	_long_tails = PackedStringArray(meta.get("long_tails", []))
	_earless = meta.get("earless_heads", {})
	_gear_clashes = meta.get("gear_clashes", {})
	_palette_hints = meta.get("palette_hints", {})
	for k: String in meta.get("default_palette", {}):
		var c: Array = meta["default_palette"][k]
		_defaults[k] = Color(c[0], c[1], c[2])
	_face = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "face_layers/manifest.json"))


static func part(name: String) -> Dictionary:
	_ensure()
	return _parts.get(name, {})


static func has_part(name: String) -> bool:
	_ensure()
	return _parts.has(name)


## Part names for a slot ("head", "hair", "hat", "torso", "legs", "shoes", "acc", and the species
## slots "horns", "tusks", "beard", "ears", "tail"), optionally filtered by body ("M"/"F"; unisex parts
## always match) and by the packs a game ships. Earless heads are internal and never listed.
static func parts(slot: String, body: String = "", packs: PackedStringArray = ALL_PACKS) -> PackedStringArray:
	_ensure()
	var out := PackedStringArray()
	for n: String in _parts:
		var p: Dictionary = _parts[n]
		if p["slot"] != slot or p.get("hidden", false):
			continue
		if p["pack"] != CORE_PACK and not packs.has(p["pack"]):
			continue
		if body != "" and p["body"] != "U" and p["body"] != body:
			continue
		out.append(n)
	out.sort()
	return out


## Legs that are tested against this torso in the walk clip test (empty = no restriction known).
static func legs_for(torso: String) -> PackedStringArray:
	_ensure()
	return PackedStringArray(_clip_pairs.get(torso, []))


static func hat_safe_hair() -> PackedStringArray:
	_ensure()
	return _hat_safe


## Outfit parts (torso, legs, shoes) this gear piece would sink into at rest, from the build's fit test.
static func gear_clashes(gear: String) -> PackedStringArray:
	_ensure()
	return PackedStringArray(_gear_clashes.get(gear, []))


## True when a gear piece suits this torso: its pack's genre ("any" suits every pack), or an "only:<Name>" tag
## naming the torso (an air tank belongs on a firefighter, not a school blazer).
static func gear_suits(gear: String, torso: String) -> bool:
	var tags: Array = part(gear).get("tags", ["any"])
	if tags.has("any"):
		return true
	for g in PACK_GENRE.get(pack_of(torso), []):
		if tags.has(g):
			return true
	for t: String in tags:
		if t.begins_with("only:") and t.substr(5) in torso:
			return true
	return false


## Colour pools that make a uniform look right: {key: [Color, ...], "match": {key: other_key}}.
static func palette_hint(torso: String) -> Dictionary:
	_ensure()
	var h: Dictionary = _palette_hints.get(torso, {})
	var out := {}
	for k: String in h:
		if k == "match":
			out[k] = h[k]
		else:
			out[k] = h[k].map(func(c): return Color(c[0], c[1], c[2]))
	return out


## The earless twin of a head, worn under animal ears and fins.
static func earless_head(head: String) -> String:
	_ensure()
	return _earless.get(head, head)


## Horns and upright ears stick out through every hat.
static func blocks_hat(part_name: String) -> bool:
	_ensure()
	return _hat_blockers.has(part_name)


## Tails that reach past the hips (everything but the rabbit puff); they clash with long back hems.
static func is_long_tail(part_name: String) -> bool:
	_ensure()
	return _long_tails.has(part_name)


static func face_options(kind: String) -> PackedStringArray:
	_ensure()
	var v = _face[kind]
	return PackedStringArray(v.keys() if v is Dictionary else v)


static func detail_is_hair_tinted(detail: String) -> bool:
	_ensure()
	return bool(_face["details"].get(detail, {}).get("hair_tint", false))


static func eye_colors() -> Dictionary:
	_ensure()
	var out := {}
	for k: String in _face["eye_colors"]:
		var c: Array = _face["eye_colors"][k]
		out[k] = Color8(int(c[0]), int(c[1]), int(c[2]))
	return out


static func pack_of(name: String) -> String:
	return part(name).get("pack", "")


# ------------------------------------------------------------------ ps2 style
## Packs converted to the ps2_kit bodies (models/ps2/). Fantasy (medieval, gear) and species
## features are not converted yet; the ps2 style skips them.
const PS2_PACKS: PackedStringArray = ["pack_scifi_retro", "pack_contemporary", "pack_uniforms"]
const PS2_SKIP_SLOTS: PackedStringArray = ["head", "horns", "tusks", "beard", "ears", "tail", "muzzle",
		"shoulders", "wrists", "belt", "back", "shins"]
static var _ps2: Dictionary = {}


static func _ensure_ps2() -> void:
	if not _ps2.is_empty():
		return
	var path := ROOT + "models/ps2/parts_ps2.json"
	if FileAccess.file_exists(path):
		_ps2 = JSON.parse_string(FileAccess.get_file_as_string(path))


## True when the part was converted for this body ("M"/"F").
static func ps2_has(name: String, body: String) -> bool:
	_ensure_ps2()
	return _ps2.get(body, {}).has(name)


## GLB holding the part for this body ("core" parts live in ps2_core_<body>.glb).
static func ps2_file(name: String, body: String) -> String:
	_ensure_ps2()
	var src: String = _ps2.get(body, {}).get(name, "")
	if src == "":
		return ""
	return _ps2["files"]["core_" + body] if src == "core" else _ps2["files"][src + "_" + body]


## Converted parts for a slot and body (sorted).
static func ps2_parts(slot: String, body: String) -> PackedStringArray:
	_ensure_ps2()
	var out := PackedStringArray()
	for n: String in _ps2.get(body, {}):
		if part(n).get("slot", "") == slot:
			out.append(n)
	out.sort()
	return out


## Kit default colour for a semantic material key ("primary", "coalition_gold" ...).
static func default_color(key: String) -> Color:
	_ensure()
	return _defaults.get(key, Color.WHITE)
