class_name AvatarRandomizer
extends RefCounted
## Generic random characters from whichever packs a game ships. Games layer their own archetype
## rules on top (pick lists, palettes, species), then hand the result to StudioAvatar.

const SKIN: Array[Color] = [Color(0.96, 0.84, 0.76), Color(0.95, 0.81, 0.71), Color(0.89, 0.72, 0.58), Color(0.75, 0.56, 0.42),
	Color(0.55, 0.39, 0.28), Color(0.42, 0.29, 0.21)]
const HAIR: Array[Color] = [Color(0.08, 0.09, 0.13), Color(0.26, 0.16, 0.10), Color(0.48, 0.28, 0.16), Color(0.11, 0.17, 0.36),
	Color(0.64, 0.16, 0.14), Color(0.82, 0.68, 0.34), Color(0.76, 0.80, 0.88), Color(0.52, 0.50, 0.50)]
const PRIMARY: Array[Color] = [Color(0.14, 0.20, 0.34), Color(0.46, 0.12, 0.16), Color(0.62, 0.48, 0.34), Color(0.82, 0.40, 0.12),
	Color(0.10, 0.56, 0.64), Color(0.78, 0.18, 0.42), Color(0.88, 0.72, 0.14), Color(0.24, 0.68, 0.34), Color(0.30, 0.24, 0.52)]
const SECONDARY: Array[Color] = [Color(0.94, 0.94, 0.92), Color(0.88, 0.80, 0.60), Color(0.78, 0.84, 0.92), Color(0.96, 0.86, 0.22),
	Color(0.16, 0.17, 0.22)]
const PANTS: Array[Color] = [Color(0.12, 0.13, 0.18), Color(0.16, 0.26, 0.44), Color(0.28, 0.32, 0.22), Color(0.56, 0.50, 0.38),
	Color(0.36, 0.24, 0.18)]
const SHOES: Array[Color] = [Color(0.12, 0.12, 0.15), Color(0.82, 0.18, 0.16), Color(0.14, 0.32, 0.74), Color(0.42, 0.26, 0.16),
	Color(0.94, 0.94, 0.92)]
const ACCENT: Array[Color] = [Color(0.68, 0.14, 0.16), Color(0.92, 0.62, 0.12), Color(0.14, 0.58, 0.72), Color(0.24, 0.16, 0.14)]
const METAL: Array[Color] = [Color(0.70, 0.72, 0.78), Color(0.80, 0.66, 0.36), Color(0.52, 0.54, 0.60)]
const LEATHER: Array[Color] = [Color(0.42, 0.26, 0.16), Color(0.30, 0.20, 0.14), Color(0.55, 0.36, 0.20)]
const HORN: Array[Color] = [Color(0.86, 0.80, 0.68), Color(0.30, 0.26, 0.30), Color(0.12, 0.11, 0.13), Color(0.46, 0.24, 0.20)]
const GEAR_COLORS: Array[Color] = [Color(0.36, 0.30, 0.22), Color(0.30, 0.34, 0.24), Color(0.46, 0.14, 0.14), Color(0.16, 0.20, 0.32),
	Color(0.14, 0.14, 0.16), Color(0.56, 0.50, 0.40)]
const MARKINGS: Array[Color] = [Color(0.96, 0.93, 0.89), Color(0.86, 0.86, 0.88), Color(0.98, 0.88, 0.80)]
const NOSE: Array[Color] = [Color(0.14, 0.11, 0.13), Color(0.24, 0.18, 0.18)]
const PINK_NOSE: Array[Color] = [Color(0.86, 0.52, 0.56), Color(0.14, 0.11, 0.13)]

## Fur colours: an anthro character's "skin" is its fur, so hands, neck and face all match.
const CAT_FUR: Array[Color] = [Color(0.11, 0.11, 0.13), Color(0.86, 0.52, 0.24), Color(0.56, 0.56, 0.60), Color(0.92, 0.84, 0.70),
	Color(0.50, 0.36, 0.24), Color(0.94, 0.93, 0.90)]
const WOLF_FUR: Array[Color] = [Color(0.50, 0.54, 0.60), Color(0.30, 0.32, 0.38), Color(0.48, 0.38, 0.28), Color(0.90, 0.90, 0.92),
	Color(0.12, 0.12, 0.14)]
const FOX_FUR: Array[Color] = [Color(0.86, 0.44, 0.16), Color(0.72, 0.30, 0.12), Color(0.94, 0.93, 0.90), Color(0.36, 0.36, 0.40)]
const DOG_FUR: Array[Color] = [Color(0.80, 0.62, 0.36), Color(0.46, 0.30, 0.18), Color(0.14, 0.12, 0.12), Color(0.92, 0.90, 0.86)]
const BEAR_FUR: Array[Color] = [Color(0.36, 0.24, 0.16), Color(0.16, 0.12, 0.10), Color(0.56, 0.40, 0.26), Color(0.94, 0.92, 0.86)]
const RABBIT_FUR: Array[Color] = [Color(0.95, 0.94, 0.92), Color(0.62, 0.48, 0.36), Color(0.60, 0.60, 0.62), Color(0.90, 0.82, 0.68)]

## Face options that only species presets hand out.
const SPECIES_EYES: PackedStringArray = ["slit"]
const SPECIES_DETAILS: PackedStringArray = ["whiskers", "scales", "fur_cheeks", "face_stripes"]
const HAIRY_DETAILS: PackedStringArray = ["stubble", "mustache", "beard"]

## Species presets. Keys (all optional):
##   heads: head-name substring filter    horns/tusks/ears/tail/beard: part pools, *_chance: odds (default 1, beard 0)
##   beard_chance_f: beard odds for F bodies    height/build: [min, max] (build = width / height)
##   palette: colour pools per key        eyes: extra eye shapes, eye_chance    details: {detail: chance}
##   anthro: overrides used when the character rolls anthro (muzzle pool, fur palette, details);
##           fur_hair: true makes ears, tail and hair match the fur most of the time
const SPECIES := {
	"human": {},
	"elf": {"heads": "PointedEar", "height": [0.98, 1.06], "build": [0.94, 0.98]},
	"dwarf": {"beard": ["Beard_Full", "Beard_Braided", "Beard_Forked", "Beard_Short"], "beard_chance": 0.95, "beard_chance_f": 0.15,
		"height": [0.84, 0.89], "build": [1.10, 1.16]},
	"orc": {"tusks": ["Tusks_Small", "Tusks_Large"], "beard": ["Beard_Short", "Beard_Chops"], "beard_chance": 0.25,
		"height": [1.03, 1.10], "build": [1.05, 1.12],
		"palette": {"skin": [Color(0.48, 0.62, 0.36), Color(0.36, 0.50, 0.30), Color(0.56, 0.60, 0.48), Color(0.40, 0.46, 0.42)],
			"horn": [Color(0.90, 0.86, 0.74), Color(0.80, 0.74, 0.60)]}},
	"tiefling": {"horns": ["Horns_Swept", "Horns_Crescent", "Horns_Ram", "Horns_Nubs"], "tail": ["Tail_Devil"], "tail_chance": 0.8,
		"details": {"face_stripes": 0.2},
		"palette": {"skin": [Color(0.76, 0.22, 0.26), Color(0.58, 0.16, 0.24), Color(0.32, 0.40, 0.72), Color(0.52, 0.40, 0.70),
			Color(0.66, 0.52, 0.80)], "horn": [Color(0.30, 0.26, 0.30), Color(0.12, 0.11, 0.13), Color(0.46, 0.24, 0.20)]}},
	"catfolk": {"ears": ["Ears_Cat"], "tail": ["Tail_Cat"], "eyes": ["slit"], "eye_chance": 0.6,
		"details": {"whiskers": 0.6, "fur_cheeks": 0.25},
		"anthro": {"muzzle": ["Muzzle_Cat"], "fur_hair": true, "details": {"whiskers": 0.7, "fur_cheeks": 0.4},
			"palette": {"skin": CAT_FUR, "nose": PINK_NOSE}}},
	"wolffolk": {"ears": ["Ears_Wolf"], "tail": ["Tail_Wolf"], "details": {"fur_cheeks": 0.5}, "height": [1.00, 1.06],
		"anthro": {"muzzle": ["Muzzle_Canine"], "fur_hair": true, "details": {"fur_cheeks": 0.6}, "palette": {"skin": WOLF_FUR}}},
	"foxfolk": {"ears": ["Ears_Fox"], "tail": ["Tail_Fox"], "details": {"fur_cheeks": 0.6, "whiskers": 0.2},
		"palette": {"hair": [Color(0.84, 0.40, 0.14), Color(0.70, 0.30, 0.12), Color(0.92, 0.90, 0.86), Color(0.14, 0.12, 0.14)]},
		"anthro": {"muzzle": ["Muzzle_Fox"], "fur_hair": true, "details": {"fur_cheeks": 0.7}, "palette": {"skin": FOX_FUR}}},
	"rabbitfolk": {"ears": ["Ears_Rabbit"], "tail": ["Tail_Rabbit"], "height": [0.92, 0.98],
		"anthro": {"muzzle": ["Muzzle_Rabbit"], "fur_hair": true, "palette": {"skin": RABBIT_FUR, "nose": PINK_NOSE}}},
	"bearfolk": {"ears": ["Ears_Bear"], "tail": ["Tail_Rabbit"], "tail_chance": 0.5, "height": [1.04, 1.10], "build": [1.08, 1.14],
		"palette": {"hair": [Color(0.30, 0.20, 0.14), Color(0.16, 0.12, 0.10), Color(0.56, 0.40, 0.26)]},
		"anthro": {"muzzle": ["Muzzle_Bear"], "fur_hair": true, "palette": {"skin": BEAR_FUR}}},
	"dogfolk": {"ears": ["Ears_Floppy"], "tail": ["Tail_Wolf"], "details": {"fur_cheeks": 0.3},
		"anthro": {"muzzle": ["Muzzle_Canine"], "fur_hair": true, "details": {"fur_cheeks": 0.4}, "palette": {"skin": DOG_FUR}}},
	"sharkfolk": {"ears": ["Ears_Fin"], "tail": ["Tail_Shark"], "height": [1.00, 1.08],
		"palette": {"skin": [Color(0.40, 0.48, 0.58), Color(0.30, 0.38, 0.50), Color(0.52, 0.60, 0.66)],
			"hair": [Color(0.10, 0.52, 0.86), Color(0.10, 0.70, 0.74), Color(0.12, 0.14, 0.20)]},
		"anthro": {"muzzle": ["Muzzle_Shark"]}},
	"lizardfolk": {"tail": ["Tail_Lizard"], "horns": ["Horns_Nubs"], "horns_chance": 0.3, "eyes": ["slit"], "eye_chance": 0.9,
		"details": {"scales": 0.8},
		"palette": {"skin": [Color(0.40, 0.60, 0.38), Color(0.30, 0.52, 0.50), Color(0.60, 0.62, 0.36), Color(0.56, 0.36, 0.30)]},
		"anthro": {"muzzle": ["Muzzle_Reptile"], "details": {"scales": 0.5}}},
}


static func pick(rng: RandomNumberGenerator, items):
	return items[rng.randi_range(0, items.size() - 1)]


static func species_names() -> PackedStringArray:
	return PackedStringArray(SPECIES.keys())


## opts: body ("M"/"F"/""), packs, hat_chance, acc_chance, detail_chance, height_range, palette overrides
## (Dictionary of arrays), species (a SPECIES key, default "human") or species_pool (pick one at random),
## anthro (true = always the full-animal variant where a species has one) or anthro_chance (default 0),
## gear_chance (odds per gear slot, default 0.2 when the game ships pack_gear).
static func random(rng: RandomNumberGenerator, opts: Dictionary = {}) -> AvatarDNA:
	var packs: PackedStringArray = opts.get("packs", AvatarCatalog.ALL_PACKS)
	var sp_name: String = opts.get("species", "")
	if sp_name == "" and opts.has("species_pool"):
		sp_name = pick(rng, opts["species_pool"])
	var sp: Dictionary = SPECIES.get(sp_name, {})
	var anthro: bool = opts.get("anthro", false) or rng.randf() < float(opts.get("anthro_chance", 0.0))
	sp = resolve(sp, anthro)
	var a := AvatarDNA.new()
	a.body_type = opts.get("body", "") if opts.get("body", "") != "" else ("F" if rng.randf() < 0.5 else "M")
	var b := a.body_type
	var heads := AvatarCatalog.parts("head", b, packs)
	if sp.has("heads"):
		heads = PackedStringArray(Array(heads).filter(func(n): return sp["heads"] in n))
	a.head = pick(rng, heads)
	apply_species(rng, a, sp)
	var long_tail := a.tail != "" and AvatarCatalog.is_long_tail(a.tail)
	var torsos := AvatarCatalog.parts("torso", b, packs)
	if long_tail and not _no_long_back(torsos).is_empty():
		torsos = _no_long_back(torsos)
	a.torso = pick(rng, torsos)
	var legs := AvatarCatalog.legs_for(a.torso)
	if legs.is_empty():
		var pool := AvatarCatalog.parts("legs", b, packs)
		var same := PackedStringArray(Array(pool).filter(func(n): return AvatarCatalog.pack_of(n) == AvatarCatalog.pack_of(a.torso)))
		legs = same if not same.is_empty() else pool
	if long_tail and not _no_long_back(legs).is_empty():
		legs = _no_long_back(legs)
	a.legs = pick(rng, legs)
	var shoes := AvatarCatalog.parts("shoes", "", PackedStringArray([AvatarCatalog.pack_of(a.torso)]))
	a.shoes = pick(rng, shoes if not shoes.is_empty() else AvatarCatalog.parts("shoes", "", packs))
	var tp := PackedStringArray([AvatarCatalog.pack_of(a.torso)])
	var hat_ok := not (AvatarCatalog.blocks_hat(a.horns) or AvatarCatalog.blocks_hat(a.ears))
	if hat_ok and rng.randf() < float(opts.get("hat_chance", 0.25)):
		var hats := AvatarCatalog.parts("hat", "", tp)
		if not hats.is_empty():
			a.hat = pick(rng, hats)
	if packs.has("pack_gear"):
		roll_gear(rng, a, packs, float(opts.get("gear_chance", 0.2)))
	var hair_pool := AvatarCatalog.hat_safe_hair() if a.hat != "" else AvatarCatalog.parts("hair")
	a.hair = pick(rng, hair_pool)
	if rng.randf() < float(opts.get("acc_chance", 0.35)):
		var accs := AvatarCatalog.parts("acc", "", tp)
		if not accs.is_empty():
			a.accessories = PackedStringArray([pick(rng, accs)])
	var eyes := Array(AvatarCatalog.face_options("eyes")).filter(func(e): return not SPECIES_EYES.has(e))
	a.eyes = pick(rng, sp["eyes"]) if sp.has("eyes") and rng.randf() < float(sp.get("eye_chance", 1.0)) else pick(rng, eyes)
	a.brows = pick(rng, AvatarCatalog.face_options("brows"))
	a.nose = pick(rng, AvatarCatalog.face_options("noses"))
	a.mouth = pick(rng, AvatarCatalog.face_options("mouths"))
	var details := PackedStringArray()
	var sp_details: Dictionary = sp.get("details", {})
	for d in AvatarCatalog.face_options("details"):
		if SPECIES_DETAILS.has(d) and not sp_details.has(d):
			continue
		if HAIRY_DETAILS.has(d) and (b == "F" or a.beard != ""):
			continue
		if rng.randf() < float(sp_details.get(d, opts.get("detail_chance", 0.10))):
			details.append(d)
	while details.size() > 4:
		details.remove_at(rng.randi_range(0, details.size() - 1))
	a.face_details = details
	a.eye_color = pick(rng, AvatarCatalog.eye_colors().values())
	a.eye_offset_y = rng.randi_range(-3, -1) if a.muzzle != "" else rng.randi_range(-2, 2)  # + is down, into the snout
	a.eye_spacing = rng.randi_range(-2, 2)
	a.mouth_offset_y = rng.randi_range(-1, 2)
	var default_h := Vector2(0.95, 1.03) if b == "M" else Vector2(0.93, 1.00)
	if sp.has("height"):
		default_h = Vector2(sp["height"][0], sp["height"][1]) * (1.0 if b == "M" else 0.97)
	var hr: Vector2 = opts.get("height_range", default_h)
	a.height_scale = rng.randf_range(hr.x, hr.y)
	var build: Array = sp.get("build", [0.97, 1.03])
	a.width_scale = a.height_scale * rng.randf_range(build[0], build[1])
	var pools: Dictionary = {"skin": SKIN, "hair": HAIR, "primary": PRIMARY, "secondary": SECONDARY, "pants": PANTS,
		"shoes": SHOES, "accent": ACCENT, "metal": METAL, "leather": LEATHER, "horn": HORN, "markings": MARKINGS, "gear": GEAR_COLORS}
	var hint := AvatarCatalog.palette_hint(a.torso)
	var ties: Dictionary = hint.get("match", {})
	hint.erase("match")
	pools.merge(hint, true)
	pools.merge(sp.get("palette", {}), true)
	pools.merge(opts.get("palette", {}), true)
	pools["nose"] = pools.get("nose", NOSE)
	var pal := {}
	for k: String in pools:
		pal[k] = pick(rng, pools[k])
	if sp.get("fur_hair", false) and rng.randf() < 0.6:
		pal["hair"] = pal["skin"]
	for k: String in ties:
		pal[k] = pal[ties[k]]
	a.palette = pal
	return a


## A species preset with its anthro overrides folded in (palettes and details merge key by key).
static func resolve(sp: Dictionary, anthro: bool) -> Dictionary:
	if not anthro or not sp.has("anthro"):
		var plain := sp.duplicate()
		plain.erase("anthro")
		return plain
	var out := sp.duplicate(true)
	var an: Dictionary = out["anthro"]
	out.erase("anthro")
	for k: String in an:
		if an[k] is Dictionary and out.get(k) is Dictionary:
			(out[k] as Dictionary).merge(an[k], true)
		else:
			out[k] = an[k]
	return out


static func has_anthro(sp_name: String) -> bool:
	return SPECIES.get(sp_name, {}).has("anthro")


## Roll a species' horns, tusks, ears, tail and beard onto a DNA (clears the ones the species lacks).
static func apply_species(rng: RandomNumberGenerator, a: AvatarDNA, sp: Dictionary) -> void:
	for k in ["horns", "tusks", "ears", "tail", "muzzle"]:
		a.set(k, "")
		if sp.has(k) and rng.randf() < float(sp.get(k + "_chance", 1.0)):
			a.set(k, pick(rng, sp[k]))
	a.beard = ""
	var bc := float(sp.get("beard_chance_f" if a.body_type == "F" else "beard_chance", 0.0))
	if sp.has("beard") and rng.randf() < bc:
		a.beard = pick(rng, sp["beard"])


## Fill each gear slot with odds `chance`: same body type, a genre that suits the outfit's pack, nothing that
## sinks into the torso, legs or shoes, and no cloak over a long tail.
static func roll_gear(rng: RandomNumberGenerator, a: AvatarDNA, packs: PackedStringArray, chance: float) -> void:
	var worn := [a.torso, a.legs, a.shoes]
	for slot in AvatarDNA.GEAR:
		a.set(slot, "")
		if rng.randf() >= chance:
			continue
		var pool := Array(AvatarCatalog.parts(slot, a.body_type, packs)).filter(func(g): return _gear_ok(g, worn, a))
		if not pool.is_empty():
			a.set(slot, pick(rng, pool))


static func _gear_ok(g: String, worn: Array, a: AvatarDNA) -> bool:
	if not AvatarCatalog.gear_suits(g, a.torso):
		return false
	for p in AvatarCatalog.gear_clashes(g):
		if worn.has(p):
			return false
	return not (a.tail != "" and AvatarCatalog.is_long_tail(a.tail) and AvatarCatalog.part(g).get("long_back", false))


static func _no_long_back(names: PackedStringArray) -> PackedStringArray:
	return PackedStringArray(Array(names).filter(func(n): return not AvatarCatalog.part(n).get("long_back", false)))
