class_name ModularNPC
extends Node3D

## Drawn with the NPC Kit's characters (addons/studio_avatar). AVATAR_STYLE "pso" is the PSO / Persona 3
## field-model kit (approved on the Nell test); "ps2" is the older ps2_kit bodies. The profile below
## stays pure data so portraits and saves agree with the 3D figure; part names are the kit's own.

const AVATAR_STYLE := "pso"

const FACE_OVERLAYS_M: Array[Texture2D] = [
	preload("res://assets/textures/npc_faces/face_m_sharp_blue.png"),
	preload("res://assets/textures/npc_faces/face_m_sharp_brown.png"),
	preload("res://assets/textures/npc_faces/face_m_sharp_green.png"),
	preload("res://assets/textures/npc_faces/face_m_sharp_amber.png"),
	preload("res://assets/textures/npc_faces/face_m_calm_blue.png"),
	preload("res://assets/textures/npc_faces/face_m_calm_brown.png"),
	preload("res://assets/textures/npc_faces/face_m_calm_green.png"),
	preload("res://assets/textures/npc_faces/face_m_calm_amber.png"),
]

const FACE_OVERLAYS_F: Array[Texture2D] = [
	preload("res://assets/textures/npc_faces/face_f_bright_blue.png"),
	preload("res://assets/textures/npc_faces/face_f_bright_brown.png"),
	preload("res://assets/textures/npc_faces/face_f_bright_green.png"),
	preload("res://assets/textures/npc_faces/face_f_bright_amber.png"),
	preload("res://assets/textures/npc_faces/face_f_cool_blue.png"),
	preload("res://assets/textures/npc_faces/face_f_cool_brown.png"),
	preload("res://assets/textures/npc_faces/face_f_cool_green.png"),
	preload("res://assets/textures/npc_faces/face_f_cool_amber.png"),
]

const SKIN_TONES_EARTH: Array[Color] = [
	Color(0.96, 0.84, 0.76),
	Color(0.95, 0.81, 0.71),
	Color(0.89, 0.72, 0.58),
	Color(0.75, 0.56, 0.42),
	Color(0.55, 0.39, 0.28),
]

const SKIN_TONES_DRYAS: Array[Color] = [
	Color(0.98, 0.88, 0.76),
	Color(0.93, 0.78, 0.62),
	Color(0.83, 0.64, 0.46),
	Color(0.70, 0.50, 0.34),
]

const SKIN_TONES_ZETAN: Array[Color] = [
	Color(0.88, 0.90, 0.95),
	Color(0.84, 0.86, 0.92),
	Color(0.78, 0.82, 0.90),
	Color(0.72, 0.76, 0.84),
]

const HAIR_COLORS: Array[Color] = [
	Color(0.08, 0.09, 0.13),  # Ink black
	Color(0.26, 0.16, 0.10),  # Espresso brown
	Color(0.48, 0.28, 0.16),  # Chestnut
	Color(0.11, 0.17, 0.36),  # P3 anime navy-blue
	Color(0.64, 0.16, 0.14),  # Auburn crimson
	Color(0.82, 0.68, 0.34),  # Honey blonde
]

const HAIR_COLORS_DRYAS: Array[Color] = [
	Color(0.92, 0.88, 0.72),  # Platinum blonde
	Color(0.86, 0.72, 0.34),  # Solar gold
	Color(0.11, 0.17, 0.36),  # Deep anime navy
	Color(0.68, 0.18, 0.16),  # Auburn crimson
]

const HAIR_COLORS_ZETAN: Array[Color] = [
	Color(0.08, 0.10, 0.18),  # Void indigo
	Color(0.76, 0.80, 0.88),  # Glacial silver
	Color(0.12, 0.24, 0.54),  # Belter cobalt
	Color(0.42, 0.46, 0.54),  # Cool ash
]

const PRO_PRIMARY: Array[Color] = [
	Color(0.14, 0.20, 0.34),  # 80s slate navy
	Color(0.24, 0.25, 0.28),  # Charcoal suit
	Color(0.62, 0.48, 0.34),  # Camel blazer / trench
	Color(0.46, 0.12, 0.16),  # Burgundy
	Color(0.14, 0.30, 0.24),  # Forest executive
	Color(0.82, 0.40, 0.12),  # SA1 burnt orange
]

const PRO_SECONDARY: Array[Color] = [
	Color(0.94, 0.94, 0.92),  # Crisp white
	Color(0.88, 0.80, 0.60),  # Cream / tan bolero
	Color(0.78, 0.84, 0.92),  # Powder blue shirt
	Color(0.16, 0.17, 0.22),  # Dark turtleneck
]

const PRO_PANTS: Array[Color] = [
	Color(0.12, 0.13, 0.18),  # Dark slacks
	Color(0.22, 0.24, 0.30),  # Slate grey
	Color(0.46, 0.40, 0.30),  # Khaki / taupe
	Color(0.10, 0.14, 0.24),  # Navy
]

# Street wear keeps its late-90s colour, pulled back a step so it sits beside the division tunics
# instead of reading as toys (PSO / Persona 3 civilians: saturated, never neon).
const STREET_PRIMARY: Array[Color] = [
	Color(0.12, 0.46, 0.52),  # JSR teal, muted
	Color(0.78, 0.38, 0.14),  # Burnt tangerine
	Color(0.18, 0.32, 0.64),  # Cobalt blue
	Color(0.76, 0.62, 0.20),  # Mustard
	Color(0.58, 0.20, 0.34),  # Berry
	Color(0.26, 0.52, 0.32),  # Arcade green, muted
]

const EARTH_CLASH_SECONDARY: Array[Color] = [
	Color(0.88, 0.78, 0.40),  # Sand yellow
	Color(0.74, 0.36, 0.44),  # Dusty rose
	Color(0.42, 0.68, 0.62),  # Sea green
	Color(0.92, 0.92, 0.90),  # Crisp retro white
]

const ZETAN_COOL_PRIMARY: Array[Color] = [
	Color(0.12, 0.42, 0.64),  # Orbital cyan-slate
	Color(0.18, 0.22, 0.42),  # Deep vacuum indigo
	Color(0.26, 0.32, 0.44),  # Gunmetal steel
	Color(0.32, 0.24, 0.52),  # Belter violet-slate
	Color(0.10, 0.54, 0.60),  # Zero-G teal
]

const ZETAN_COOL_SECONDARY: Array[Color] = [
	Color(0.86, 0.92, 0.98),  # Ice silver
	Color(0.68, 0.82, 0.94),  # Frosted cyan
	Color(0.74, 0.78, 0.86),  # Coolant grey
]

const STREET_PANTS: Array[Color] = [
	Color(0.12, 0.13, 0.17),  # Charcoal street
	Color(0.16, 0.26, 0.44),  # 90s denim
	Color(0.28, 0.32, 0.22),  # Cargo olive
	Color(0.56, 0.50, 0.38),  # Khaki
]

const COALITION_DIVISIONS := {
	"coalition_command": Color(0.86, 0.14, 0.16),
	"coalition_ops": Color(0.94, 0.72, 0.12),
	"coalition_science": Color(0.10, 0.56, 0.76),
}

const HAT_SAFE_HAIR_F: Array[String] = ["Hair_Bob", "Hair_Long", "Hair_Curtains"]
const HAT_SAFE_HAIR_M: Array[String] = ["Hair_Curtains", "Hair_Bowl"]

const COALITION_NAVY := Color(0.09, 0.14, 0.28)
const COALITION_GOLD := Color(0.95, 0.78, 0.18)

@export_enum("civilian_pro", "civilian_street", "coalition_command", "coalition_ops", "coalition_science")
var archetype: String = "civilian_pro"

@export_enum("auto", "earthling", "dryas", "zetan_belter")
var species_origin: String = "auto"

@export_enum("random", "male", "female")
var body_type: String = "random"

@export var seed_id: int = 0

@export_enum("Idle", "Walk", "Talk")
var initial_anim: String = "Idle"

## Walking pace in m/s, sets the step rate of the walk cycle.
@export var walk_speed: float = 1.5

var _avatar: StudioAvatar
var _walking := false
var _walk_t := 0.0
var _resolved_species: String = "earthling"
var _profile: Dictionary = {}


func get_profile() -> Dictionary:
	return _profile


## Pure-data appearance generator shared by 3D ModularNPC rigs and 2D NpcPortrait renderers.
## Deterministic for any non-zero seed_val; no 3D scene or mesh instantiation required.
static func generate_profile(
	seed_val: int,
	p_archetype: String = "civilian_pro",
	p_species_origin: String = "auto",
	p_body_type: String = "random"
) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	if seed_val != 0:
		rng.seed = seed_val
	else:
		rng.randomize()
	var prof := build_profile_with_rng(rng, p_archetype, p_species_origin, p_body_type)
	prof["seed_id"] = seed_val
	return prof


static func build_profile_with_rng(
	rng: RandomNumberGenerator,
	p_archetype: String = "civilian_pro",
	p_species_origin: String = "auto",
	p_body_type: String = "random"
) -> Dictionary:
	var is_female: bool
	if p_body_type == "male":
		is_female = false
	elif p_body_type == "female":
		is_female = true
	else:
		is_female = rng.randf() < 0.5

	var species: String
	if p_species_origin == "auto":
		var sp_roll := rng.randf()
		if sp_roll < 0.45:
			species = "earthling"
		elif sp_roll < 0.75:
			species = "dryas"
		else:
			species = "zetan_belter"
	else:
		species = p_species_origin

	var palette := _pick_semantic_palette(rng, is_female, species, p_archetype)
	var parts: Array[String] = []
	var accessories: Array[String] = []

	# 1. Head
	parts.append("Head_F_Base" if is_female else "Head_M_Base")

	var hair := ""
	var hat := ""
	# 2. Hair / Hats (stackable Hat_Sunhat/Hat_Beret over Bob/Ponytail or standalone headgear)
	if p_archetype.begins_with("coalition_"):
		var col_hair_f := ["Hair_Bob", "Hair_Ponytail", "Hair_Bun", "Hair_SideBraid", "Hair_Curtains"]
		var col_hair_m := ["Hair_Slicked", "Hair_Curtains", "Hair_Spiky", "Hair_Bowl", "Hair_Swept"]
		hair = String(_pick_static(rng, col_hair_f if is_female else col_hair_m))
		parts.append(hair)
	elif p_archetype == "civilian_pro":
		var pro_hair_f := ["Hair_Bob", "Hair_Long", "Hair_Ponytail", "Hair_Bun", "Hair_SideBraid", "Hair_Curtains"]
		var pro_hair_m := ["Hair_Slicked", "Hair_Curtains", "Hair_Swept", "Hair_Bowl"]
		var wears_sunhat := is_female and rng.randf() < 0.22
		hair = String(_pick_static(rng, HAT_SAFE_HAIR_F if wears_sunhat else (pro_hair_f if is_female else pro_hair_m)))
		parts.append(hair)
		if wears_sunhat:
			hat = "Hat_Sunhat"
			parts.append(hat)
	else:
		var st_hair_f := ["Hair_Bob", "Hair_Ponytail", "Hair_TwinTails", "Hair_Spiky", "Hair_Long"]
		var st_hair_m := ["Hair_Spiky", "Hair_Swept", "Hair_Curtains", "Hair_Bowl", "Hair_Slicked"]
		var hat_roll := rng.randf()
		if hat_roll < 0.18:
			hat = "Hat_BaseballCap"
		elif hat_roll < 0.30 and is_female:
			hat = "Hat_Beret"
		elif hat_roll < 0.38:
			hat = "Hat_Helmet_JSR"
		if hat.is_empty():
			hair = String(_pick_static(rng, st_hair_f if is_female else st_hair_m))
			parts.append(hair)
		else:
			# Only styles with a flat crown fit under a hat
			hair = String(_pick_static(rng, HAT_SAFE_HAIR_F if is_female else HAT_SAFE_HAIR_M))
			parts.append(hair)
			parts.append(hat)

	# 3. Torso + 4. Legs + 5. Shoes + 6. Accessories
	var torso := ""
	if p_archetype.begins_with("coalition_"):
		torso = String(_pick_static(rng, ["Torso_F_Coalition_Duty", "Torso_F_Coalition_Dress"] if is_female else ["Torso_M_Coalition_Duty", "Torso_M_Coalition_Jumpsuit"]))
		parts.append(torso)
		if torso == "Torso_F_Coalition_Dress":
			parts.append("Legs_F_SlenderLegs")
		elif is_female:
			parts.append("Legs_F_FittedTrousers")
		else:
			parts.append("Legs_M_PleatedSlacks")
		parts.append("Shoes_CoalitionBoots")
		if rng.randf() < (0.55 if species == "zetan_belter" else 0.35):
			parts.append("Acc_PADD")
			accessories.append("Acc_PADD")
		if rng.randf() < (0.45 if species == "zetan_belter" else 0.15):
			parts.append("Acc_Glasses_80s")
			accessories.append("Acc_Glasses_80s")
	elif p_archetype == "civilian_pro":
		torso = String(_pick_static(rng, ["Torso_F_PowerBlazer", "Torso_F_BoleroDress"] if is_female else ["Torso_M_PowerSuit", "Torso_M_TrenchCoat"]))
		parts.append(torso)
		if torso == "Torso_F_BoleroDress":
			parts.append("Legs_F_SlenderLegs")
			parts.append(String(_pick_static(rng, ["Shoes_Flats", "Shoes_DressLoafers"])))
		elif is_female:
			parts.append(String(_pick_static(rng, ["Legs_F_PencilSkirt", "Legs_F_FittedTrousers"])))
			parts.append(String(_pick_static(rng, ["Shoes_Flats", "Shoes_DressLoafers"])))
		else:
			parts.append("Legs_M_PleatedSlacks")
			parts.append("Shoes_DressLoafers")
		# professionals never wear the street visor; zetan pros favour glasses instead
		if rng.randf() < (0.45 if species == "zetan_belter" else 0.28):
			parts.append("Acc_Glasses_80s")
			accessories.append("Acc_Glasses_80s")
		if species == "zetan_belter" and rng.randf() < 0.40:
			parts.append("Acc_PADD")
			accessories.append("Acc_PADD")
		elif not is_female and rng.randf() < 0.38:
			parts.append("Acc_Briefcase")
			accessories.append("Acc_Briefcase")
		elif is_female and rng.randf() < 0.35:
			parts.append("Acc_Handbag")
			accessories.append("Acc_Handbag")
	else:
		# civilian_street
		torso = String(_pick_static(rng, ["Torso_F_ModDress", "Torso_F_StreetCrop"] if is_female else ["Torso_M_Windbreaker", "Torso_M_Hoodie"]))
		parts.append(torso)
		if torso == "Torso_F_ModDress":
			parts.append("Legs_F_SlenderLegs")
			parts.append(String(_pick_static(rng, ["Shoes_ChunkySneakers", "Shoes_Flats"])))
		elif is_female:
			parts.append(String(_pick_static(rng, ["Legs_F_BellBottoms", "Legs_F_FittedTrousers"])))
			parts.append("Shoes_ChunkySneakers")
		else:
			parts.append(String(_pick_static(rng, ["Legs_M_BaggyStreet", "Legs_M_Shorts"])))
			parts.append("Shoes_ChunkySneakers")
		var acc_roll := rng.randf()
		if hat != "":
			pass
		elif acc_roll < (0.22 if species == "zetan_belter" else 0.10):  # the block visor is a rare look
			parts.append("Acc_Visor_JSR")
			accessories.append("Acc_Visor_JSR")
		elif acc_roll < 0.65:
			parts.append("Acc_Headphones")
			accessories.append("Acc_Headphones")

	# Species-based height and build proportions
	# Width follows height closely so big anime heads are never stretched
	var h_scale: float
	var w_scale: float
	match species:
		"dryas":
			h_scale = rng.randf_range(1.07, 1.12) if is_female else rng.randf_range(1.09, 1.14)
			w_scale = h_scale * rng.randf_range(0.95, 0.99)
		"zetan_belter":
			h_scale = rng.randf_range(1.03, 1.08) if is_female else rng.randf_range(1.05, 1.10)
			w_scale = h_scale * rng.randf_range(0.92, 0.95)
		_:
			h_scale = rng.randf_range(0.94, 1.00) if is_female else rng.randf_range(0.97, 1.03)
			w_scale = h_scale * rng.randf_range(0.98, 1.04)

	return {
		"seed_id": 0,
		"archetype": p_archetype,
		"species": species,
		"is_female": is_female,
		"hair": hair,
		"hat": hat,
		"torso": torso,
		"accessories": accessories,
		"parts": parts,
		"palette": palette,
		"h_scale": h_scale,
		"w_scale": w_scale,
	}


static func _pick_semantic_palette(rng: RandomNumberGenerator, is_female: bool, species: String, p_archetype: String) -> Dictionary:
	var skin_pool: Array[Color] = SKIN_TONES_EARTH
	var hair_pool: Array[Color] = HAIR_COLORS
	if species == "dryas":
		skin_pool = SKIN_TONES_DRYAS
		hair_pool = HAIR_COLORS_DRYAS
	elif species == "zetan_belter":
		skin_pool = SKIN_TONES_ZETAN
		hair_pool = HAIR_COLORS_ZETAN

	var skin_col: Color = _pick_static(rng, skin_pool)
	var face_pool: Array[Texture2D] = FACE_OVERLAYS_F if is_female else FACE_OVERLAYS_M
	var face_idx: int = rng.randi_range(0, face_pool.size() - 1)
	var face_tex: Texture2D = face_pool[face_idx]
	var hair_col: Color = _pick_static(rng, hair_pool)

	var is_pro := p_archetype == "civilian_pro"
	var pri_col: Color
	var sec_col: Color
	var pants_col: Color
	if species == "zetan_belter":
		pri_col = _pick_static(rng, ZETAN_COOL_PRIMARY)
		sec_col = _pick_static(rng, ZETAN_COOL_SECONDARY)
		pants_col = Color(0.11, 0.14, 0.24)
	elif species == "earthling" and not is_pro:
		pri_col = _pick_static(rng, STREET_PRIMARY)
		sec_col = _pick_static(rng, EARTH_CLASH_SECONDARY)
		pants_col = _pick_static(rng, STREET_PANTS)
	else:
		pri_col = _pick_static(rng, PRO_PRIMARY if is_pro else STREET_PRIMARY)
		sec_col = _pick_static(rng, PRO_SECONDARY)
		pants_col = _pick_static(rng, PRO_PANTS if is_pro else STREET_PANTS)

	var shoe_col: Color = Color(0.10, 0.10, 0.12) if is_pro else _pick_static(rng, [Color(0.12, 0.12, 0.15), Color(0.82, 0.18, 0.16), Color(0.14, 0.32, 0.74)])
	var acc_col: Color = _pick_static(rng, [Color(0.68, 0.14, 0.16), Color(0.92, 0.62, 0.12), Color(0.14, 0.58, 0.72), Color(0.24, 0.16, 0.14)])

	var div_col: Color = COALITION_DIVISIONS.get(p_archetype, COALITION_DIVISIONS["coalition_command"])
	var col_navy := COALITION_NAVY
	var col_gold := COALITION_GOLD
	if species == "zetan_belter":
		div_col = div_col.lerp(Color(0.16, 0.52, 0.76), 0.32)
		col_navy = Color(0.07, 0.11, 0.24)
		col_gold = Color(0.66, 0.70, 0.78)  # brushed steel insignia, not white
	elif species == "dryas":
		col_navy = Color(0.10, 0.16, 0.34)
		col_gold = Color(0.98, 0.82, 0.22)

	if not p_archetype.begins_with("coalition_"):
		col_navy = pants_col  # slacks and fitted trousers share the uniform material

	return {
		"skin": skin_col,
		"face_tex": face_tex,
		"face_idx": face_idx,
		"hair": hair_col,
		"primary": pri_col,
		"secondary": sec_col,
		"pants": pants_col,
		"shoes": shoe_col,
		"accent": acc_col,
		"coalition_primary": div_col,
		"coalition_navy": col_navy,
		"coalition_gold": col_gold,
		"visor": Color(0.10, 0.46, 0.56),  # smoked cyan, not a glowing block
	}


static func _pick_static(rng: RandomNumberGenerator, items: Array):
	return items[rng.randi_range(0, items.size() - 1)]


func _ready() -> void:
	_add_contact_shadow()
	var rng := RandomNumberGenerator.new()
	if seed_id != 0:
		rng.seed = seed_id
	else:
		rng.randomize()
	randomize_appearance(rng)
	play_animation(initial_anim)


func _add_contact_shadow() -> void:
	var sh := MeshInstance3D.new()
	sh.name = "ContactBlobShadow"
	sh.mesh = GlowHaloLib.make_xz_quad_mesh()
	var mat := ShaderMaterial.new()
	mat.shader = GlowHaloLib.BLOB_SHADER
	mat.set_shader_parameter("base_opacity", 0.72)
	sh.material_override = mat
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sh.position = Vector3(0.0, 0.045, 0.0)
	sh.scale = Vector3(1.18, 1.0, 1.18)
	add_child(sh)


func randomize_appearance(rng: RandomNumberGenerator) -> void:
	_profile = build_profile_with_rng(rng, archetype, species_origin, body_type)
	_profile["seed_id"] = seed_id
	_resolved_species = String(_profile["species"])
	_dress(dna_from_profile(_profile))
	var h_scale := float(_profile["h_scale"])
	var w_scale := float(_profile["w_scale"])
	scale = Vector3(w_scale, h_scale, w_scale)


## Wear exactly these kit parts (hair, hat, torso, legs, shoes, Acc_*), keeping the current colours.
func apply_preset(active_parts: Array[String], _material_overrides: Dictionary = {}) -> void:
	var d := dna_from_profile(_profile) if not _profile.is_empty() else AvatarDNA.new()
	d.hair = ""
	d.hat = ""
	var acc := PackedStringArray()
	for p in active_parts:
		var slot: String = AvatarCatalog.part(p).get("slot", "")
		if slot == "acc":
			acc.append(p)
		elif slot in ["hair", "hat", "torso", "legs", "shoes"]:
			d.set(slot, p)
	d.accessories = acc
	_dress(d)


## The kit character for a profile: same parts, the palette as semantic colour keys, and the face
## (eye shape and colour) from the profile's face_idx so portraits and the figure match.
static func dna_from_profile(prof: Dictionary) -> AvatarDNA:
	var d := AvatarDNA.new()
	var female := bool(prof.get("is_female", false))
	d.body_type = "F" if female else "M"
	# ps2 bodies carry their own head; the pso kit wears a head part (rounder faces now and then)
	d.head = "" if AVATAR_STYLE == "ps2" else ("Head_%s_%s" % [d.body_type, "Round" if hash(int(prof.get("seed_id", 0))) % 5 == 0 else "Base"])
	d.hair = String(prof.get("hair", ""))
	d.hat = String(prof.get("hat", ""))
	d.torso = ""
	d.legs = ""
	d.shoes = ""
	var acc := PackedStringArray()
	for p in (prof.get("parts", []) as Array):
		var slot: String = AvatarCatalog.part(String(p)).get("slot", "")
		match slot:
			"torso", "legs", "shoes":
				d.set(slot, String(p))
			"acc":
				acc.append(String(p))
	d.accessories = acc

	var pal: Dictionary = prof.get("palette", {})
	var out := {}
	for k in ["skin", "hair", "primary", "secondary", "pants", "shoes", "accent", "coalition_primary",
			"coalition_navy", "coalition_gold", "visor"]:
		if pal.has(k):
			out[k] = pal[k]
	out["coalition_black"] = Color(0.07, 0.08, 0.11)
	out["sole"] = Color(0.94, 0.94, 0.92)
	d.palette = out

	# face_idx 0-7: two eye shapes per body (first four, last four) by four eye colours
	var idx := int(pal.get("face_idx", 0))
	var shapes := ["bright", "cool"] if female else ["sharp", "calm"]
	d.eyes = shapes[clampi(idx / 4, 0, 1)]
	d.eye_color = AvatarCatalog.eye_colors().get(["blue", "brown", "green", "amber"][idx % 4], d.eye_color)
	# the rest of the face from its own stream, so older profiles keep their parts and colours
	var frng := RandomNumberGenerator.new()
	frng.seed = hash(int(prof.get("seed_id", 0))) ^ 0x5eed
	d.brows = _pick_static(frng, ["neutral", "arched", "straight", "thin"] if female else ["neutral", "thick", "straight", "furrowed"])
	d.nose = _pick_static(frng, ["tick", "button", "dot"] if female else ["tick", "bridge", "angular"])
	d.mouth = _pick_static(frng, ["smile", "neutral", "smirk"] if not String(prof.get("archetype", "")).begins_with("coalition_") else ["neutral", "stoic", "smile"])
	d.mouth_offset_y = frng.randi_range(0, 1)
	if not female and frng.randf() < 0.15:
		d.face_details = PackedStringArray(["stubble"])
	elif frng.randf() < 0.15:
		d.face_details = PackedStringArray(["freckles" if female else "eye_creases"])
	return d


func _dress(d: AvatarDNA) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_id
	if AVATAR_STYLE == "ps2":
		StudioAvatar.ps2_sanitize(d, rng)
	if _avatar == null:
		_avatar = StudioAvatar.new()
		_avatar.name = "Avatar"
		_avatar.style = AVATAR_STYLE
		_avatar.packs = AvatarCatalog.PS2_PACKS  # sci-fi, contemporary, uniforms: the game's wardrobe
		_avatar.dna = d  # set before entering the tree, so its _ready builds once
		add_child(_avatar)
		if AVATAR_STYLE == "ps2":  # the pso clips already hold the arms down and keep the kit's head size
			var relax := NpcArmRelax.new()
			relax.name = "ArmRelax"
			_avatar.skeleton().add_child(relax)
	else:
		_avatar.dna = d


func avatar() -> StudioAvatar:
	return _avatar


func set_expression(expr: String) -> void:
	if _avatar != null:
		_avatar.set_expression(expr)


func play_animation(anim_name: String) -> void:
	if _avatar == null:
		return
	if AVATAR_STYLE == "pso":  # real clips: Idle, Walk, Talk, Run, Sit, Wave
		_walking = false
		set_process(false)
		_avatar.position.y = 0.0
		if anim_name == "Walk":
			_avatar.set_talking(false)
		_avatar.play(anim_name)
		var ap: AnimationPlayer = _avatar.get("_anim")
		if ap != null:  # the Walk clip covers WALK_STRIDE metres a second
			ap.speed_scale = walk_speed / WALK_STRIDE if anim_name == "Walk" else 1.0
		return
	_walking = anim_name == "Walk"
	if _walking:
		_avatar.set_talking(false)
		var ap: AnimationPlayer = _avatar.get("_anim")
		if ap != null:
			ap.stop()
		_walk_t = randf()  # walkers spawned together don't step in sync
		set_process(true)
	else:
		_rest_pose()
		_avatar.play(anim_name)
	var relax := _avatar.skeleton().get_node_or_null("ArmRelax") as NpcArmRelax
	if relax != null:
		relax.active = true
		relax.relax_arms = true
		set_process(false)


# ------------------------------------------------------------------ posing
## The ps2 rig ships Idle and Talk only, so walking and sitting are posed on the skeleton here.
## Every bend is about the skeleton's side axis (X), measured in the bone's parent frame, so it
## does not depend on bone rolls. Negative angles swing a limb forward (+Z, the way NPCs face).
const WALK_STRIDE := 1.45  # metres per full cycle (two steps)
const SIT_THIGH := -1.5708
const SIT_ARM := -0.5
const SIT_FOREARM := -1.25


func _process(delta: float) -> void:
	if not _walking or _avatar == null:
		return
	_walk_t += delta * walk_speed / WALK_STRIDE
	var sk := _avatar.skeleton()
	if sk == null:
		return
	var ph := _walk_t * TAU
	for side in ["L", "R"]:
		var s := sin(ph) if side == "L" else sin(ph + PI)
		var lift := maxf(0.0, cos(ph if side == "L" else ph + PI))  # knee bends while the leg swings forward
		_bend(sk, "Thigh." + side, -0.42 * s)
		_bend(sk, "Shin." + side, 0.15 + 0.75 * lift)
		_bend(sk, "Foot." + side, -0.2 * lift)
		_bend(sk, "UpperArm." + side, 0.36 * s)
		_bend(sk, "Forearm." + side, -0.35 - 0.15 * maxf(0.0, -s))
	var hips := sk.find_bone("Hips")
	if hips >= 0:
		var rest := sk.get_bone_rest(hips)
		sk.set_bone_pose_position(hips, rest.origin + Vector3(0.0, -0.018 + 0.018 * absf(cos(ph)), 0.0))
		sk.set_bone_pose_rotation(hips, rest.basis.get_rotation_quaternion() * Quaternion(Vector3.UP, 0.07 * sin(ph)))
	_bend(sk, "Chest", 0.04)


## Sit on a seat whose top is `seat_h` above the NPC's feet, facing +Z, hands on the table in front.
func sit(seat_h: float = 0.48) -> void:
	if _avatar == null:
		return
	if AVATAR_STYLE == "pso":  # the Sit clip is authored for a 0.48 m seat
		_walking = false
		set_process(false)
		_avatar.set_talking(false)
		_avatar.play("Sit")
		_avatar.position.y = seat_h - 0.48
		return
	_walking = false
	_avatar.set_talking(false)
	set_process(false)
	var ap: AnimationPlayer = _avatar.get("_anim")
	if ap != null:
		ap.stop()
	var sk := _avatar.skeleton()
	if sk == null:
		return
	var relax := sk.get_node_or_null("ArmRelax") as NpcArmRelax
	if relax != null:
		relax.active = true
		relax.relax_arms = false  # the arms are posed in full here, keep PSO head_scale active
	var hips := sk.find_bone("Hips")
	if hips >= 0:
		sk.set_bone_pose_position(hips, Vector3(0.0, seat_h + 0.10, 0.0))
	for side in ["L", "R"]:
		_bend(sk, "Thigh." + side, SIT_THIGH)
		_bend(sk, "Shin." + side, -SIT_THIGH)
		# arm: lowered to the side, swung forward, turned in; then the elbow bends toward the table
		var out := 1.0 if sk.get_bone_global_rest(sk.find_bone("UpperArm." + side)).origin.x > 0.0 else -1.0
		_turn(sk, "UpperArm." + side, [[Vector3.BACK, -0.62 * out], [Vector3.RIGHT, SIT_ARM], [Vector3.UP, -0.32 * out]])
		_turn(sk, "Forearm." + side, [[Vector3.RIGHT, SIT_FOREARM]], true)
	_bend(sk, "Chest", 0.08)


func _rest_pose() -> void:
	var sk := _avatar.skeleton() if _avatar else null
	if sk != null:
		sk.reset_bone_poses()


## Rotate a bone by `angle` about the skeleton's X axis, from its rest pose.
func _bend(sk: Skeleton3D, bone: String, angle: float) -> void:
	_turn(sk, bone, [[Vector3.RIGHT, angle]])


## Rotate a bone from its rest pose by a list of [skeleton-space axis, angle], applied in order.
## The axes are read in the parent's rest frame, or its current pose with `posed_parent`.
func _turn(sk: Skeleton3D, bone: String, turns: Array, posed_parent: bool = false) -> void:
	var i := sk.find_bone(bone)
	if i < 0:
		return
	var parent := sk.get_bone_parent(i)
	var frame := Basis.IDENTITY
	if parent >= 0:
		frame = (sk.get_bone_global_pose(parent) if posed_parent else sk.get_bone_global_rest(parent)).basis.orthonormalized().inverse()
	var q := sk.get_bone_rest(i).basis.get_rotation_quaternion()
	for t in turns:
		q = Quaternion((frame * (t[0] as Vector3)).normalized(), float(t[1])) * q
	sk.set_bone_pose_rotation(i, q)
