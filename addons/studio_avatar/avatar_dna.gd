class_name AvatarDNA
extends Resource
## A whole character as a tiny, game-independent record: parts, face and palette.
## Copy it between games with to_code()/from_code(); each game adds its own randomizer presets on top.

const VERSION := 2
const CODE_PREFIX := "SA1:"

@export_enum("M", "F") var body_type: String = "M"
@export_range(0.8, 1.25, 0.01) var height_scale: float = 1.0
@export_range(0.8, 1.25, 0.01) var width_scale: float = 1.0

@export_group("Parts")
@export var head: String = "Head_M_Base"
@export var hair: String = "Hair_Slicked"
@export var hat: String = ""
@export var torso: String = "Torso_M_Tee"
@export var legs: String = "Legs_M_Jeans"
@export var shoes: String = "Shoes_CanvasSneakers"
@export var accessories: PackedStringArray = []

@export_group("Gear")
## Layered equipment from pack_gear, one piece per slot ("" for none): Shoulders_*, Wrists_*, Belt_*, Back_*, Shins_*.
@export var shoulders: String = ""
@export var wrists: String = ""
@export var belt: String = ""
@export var back: String = ""
@export var shins: String = ""

@export_group("Species")
## Species features, each "" for none. Ears swap the head for its earless twin automatically.
@export var horns: String = ""
@export var tusks: String = ""
@export var beard: String = ""
@export var ears: String = ""
@export var tail: String = ""
## A snout over the lower face; hides the drawn nose and mouth.
@export var muzzle: String = ""

@export_group("Face")
@export var eyes: String = "bright"
@export var brows: String = "neutral"
@export var nose: String = "tick"
@export var mouth: String = "smile"
@export var face_details: PackedStringArray = []
@export var eye_color: Color = Color8(52, 112, 208)
@export_range(-4, 4, 1) var eye_offset_y: int = 0
@export_range(-4, 4, 1) var eye_spacing: int = 0
@export_range(-4, 4, 1) var mouth_offset_y: int = 0

@export_group("Palette")
## Semantic material colours: skin, hair, primary, secondary, pants, shoes, accent, plus any pack
## extras (metal, leather, coalition_primary ...). Missing keys keep the pack's default colour.
@export var palette: Dictionary = {
	"skin": Color(0.95, 0.81, 0.71), "hair": Color(0.26, 0.16, 0.10), "primary": Color(0.10, 0.50, 0.60),
	"secondary": Color(0.93, 0.92, 0.89), "pants": Color(0.20, 0.25, 0.42), "shoes": Color(0.75, 0.20, 0.17),
	"accent": Color(0.92, 0.40, 0.14),
}


const FEATURES: PackedStringArray = ["horns", "tusks", "beard", "ears", "tail", "muzzle"]
const GEAR: PackedStringArray = ["shoulders", "wrists", "belt", "back", "shins"]


## The head mesh actually worn: the earless twin of the chosen head when the DNA has ears.
func worn_head() -> String:
	return AvatarCatalog.earless_head(head) if ears != "" else head


func parts() -> PackedStringArray:
	var out := PackedStringArray()
	for p in [worn_head(), hair, hat, torso, legs, shoes, horns, tusks, beard, ears, tail, muzzle, shoulders, wrists, belt, back, shins]:
		if p != "":
			out.append(p)
	out.append_array(accessories)
	return out


## Short notes on choices that fight each other (the randomizer never makes these; the creator shows them).
func conflicts() -> PackedStringArray:
	var out := PackedStringArray()
	if hat != "":
		for f in [horns, ears]:
			if f != "" and AvatarCatalog.blocks_hat(f):
				out.append("%s pokes through %s" % [f, hat])
	if muzzle != "" and tusks != "":
		out.append("%s hides inside %s" % [tusks, muzzle])
	for g in [shoulders, wrists, belt, back, shins]:
		for p in AvatarCatalog.gear_clashes(g):
			if p in [torso, legs, shoes]:
				out.append("%s sinks into %s" % [g, p])
	if tail != "" and AvatarCatalog.is_long_tail(tail):
		for p in [torso, legs, back]:
			if AvatarCatalog.part(p).get("long_back", false):
				out.append("%s's back hem cuts through %s" % [p, tail])
	return out


func to_dict() -> Dictionary:
	var pal := {}
	for k: String in palette:
		pal[k] = (palette[k] as Color).to_html(false)
	return {
		"v": VERSION, "body": body_type, "h": snappedf(height_scale, 0.01), "w": snappedf(width_scale, 0.01),
		"head": head, "hair": hair, "hat": hat, "torso": torso, "legs": legs, "shoes": shoes, "acc": Array(accessories),
		"feat": _features(),
		"gear": _slots(GEAR),
		"face": {"eyes": eyes, "brows": brows, "nose": nose, "mouth": mouth, "details": Array(face_details),
			"eye_color": eye_color.to_html(false), "eye_y": eye_offset_y, "eye_sp": eye_spacing, "mouth_y": mouth_offset_y},
		"pal": pal,
	}


func _features() -> Dictionary:
	return _slots(FEATURES)


func _slots(keys: PackedStringArray) -> Dictionary:
	var f := {}
	for k in keys:
		if get(k) != "":
			f[k] = get(k)
	return f


static func from_dict(d: Dictionary) -> AvatarDNA:
	var a := AvatarDNA.new()
	a.body_type = d.get("body", "M")
	a.height_scale = d.get("h", 1.0)
	a.width_scale = d.get("w", 1.0)
	for k in ["head", "hair", "hat", "torso", "legs", "shoes"]:
		a.set(k, d.get(k, a.get(k)))
	a.accessories = PackedStringArray(d.get("acc", []))
	var ft: Dictionary = d.get("feat", {})  # absent in version 1 codes: plain humans
	for k in FEATURES:
		a.set(k, ft.get(k, ""))
	var gr: Dictionary = d.get("gear", {})
	for k in GEAR:
		a.set(k, gr.get(k, ""))
	var f: Dictionary = d.get("face", {})
	a.eyes = f.get("eyes", a.eyes)
	a.brows = f.get("brows", a.brows)
	a.nose = f.get("nose", a.nose)
	a.mouth = f.get("mouth", a.mouth)
	a.face_details = PackedStringArray(f.get("details", []))
	a.eye_color = Color.html(f.get("eye_color", a.eye_color.to_html(false)))
	a.eye_offset_y = int(f.get("eye_y", 0))
	a.eye_spacing = int(f.get("eye_sp", 0))
	a.mouth_offset_y = int(f.get("mouth_y", 0))
	var pal := {}
	for k: String in d.get("pal", {}):
		pal[k] = Color.html(d["pal"][k])
	if not pal.is_empty():
		a.palette = pal
	return a


## Short shareable string: "SA1:" + base64(deflate(json)).
func to_code() -> String:
	var raw := JSON.stringify(to_dict()).to_utf8_buffer()
	return CODE_PREFIX + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))


static func from_code(code: String) -> AvatarDNA:
	code = code.strip_edges()
	if not code.begins_with(CODE_PREFIX):
		var d = JSON.parse_string(code)  # plain JSON is accepted too
		return from_dict(d) if d is Dictionary else null
	var packed := Marshalls.base64_to_raw(code.substr(CODE_PREFIX.length()))
	var raw := packed.decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	var d = JSON.parse_string(raw.get_string_from_utf8())
	return from_dict(d) if d is Dictionary else null


## Parts this DNA asks for that the given packs don't provide.
func missing_parts(packs: PackedStringArray = AvatarCatalog.ALL_PACKS) -> PackedStringArray:
	var out := PackedStringArray()
	for p in parts():
		var pk := AvatarCatalog.pack_of(p)
		if pk == "" or (pk != AvatarCatalog.CORE_PACK and not packs.has(pk)):
			out.append(p)
	return out
