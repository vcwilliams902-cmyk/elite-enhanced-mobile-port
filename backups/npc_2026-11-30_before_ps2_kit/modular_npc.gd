class_name ModularNPC
extends Node3D

const NPC_GLB := preload("res://assets/models/npc_modular.glb")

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

const STREET_PRIMARY: Array[Color] = [
	Color(0.10, 0.56, 0.64),  # Electric JSR teal
	Color(0.92, 0.40, 0.10),  # Tangerine orange
	Color(0.14, 0.36, 0.82),  # Cobalt blue
	Color(0.88, 0.72, 0.14),  # Mustard yellow
	Color(0.78, 0.18, 0.42),  # Magenta / berry
	Color(0.24, 0.68, 0.34),  # Arcade green
]

const EARTH_CLASH_SECONDARY: Array[Color] = [
	Color(0.96, 0.86, 0.22),  # Acid yellow
	Color(0.94, 0.24, 0.54),  # Hot magenta
	Color(0.22, 0.86, 0.78),  # Electric mint
	Color(0.96, 0.96, 0.94),  # Crisp retro white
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

var _rig_root: Node3D
var _anim_player: AnimationPlayer
var _meshes: Dictionary = {}  # String part_name -> MeshInstance3D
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
		if species == "zetan_belter" and rng.randf() < 0.45:
			parts.append("Acc_Visor_JSR")
			accessories.append("Acc_Visor_JSR")
		elif rng.randf() < 0.28:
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
		elif acc_roll < (0.52 if species == "zetan_belter" else 0.24):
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
		col_gold = Color(0.82, 0.86, 0.94)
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
		"visor": Color(0.12, 0.85, 0.95),
	}


static func _pick_static(rng: RandomNumberGenerator, items: Array):
	return items[rng.randi_range(0, items.size() - 1)]


func _ready() -> void:
	_instantiate_rig()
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


func _instantiate_rig() -> void:
	if _rig_root != null:
		return
	_rig_root = NPC_GLB.instantiate() as Node3D
	add_child(_rig_root)
	_collect_nodes(_rig_root)


func _collect_nodes(node: Node) -> void:
	if node is MeshInstance3D:
		_meshes[node.name] = node
	elif node is AnimationPlayer and _anim_player == null:
		_anim_player = node
	for child in node.get_children():
		_collect_nodes(child)


func randomize_appearance(rng: RandomNumberGenerator) -> void:
	_profile = build_profile_with_rng(rng, archetype, species_origin, body_type)
	_profile["seed_id"] = seed_id
	_resolved_species = String(_profile["species"])
	var mat_map := _materials_from_palette(_profile["palette"] as Dictionary)
	var active_parts: Array[String] = []
	for p in (_profile["parts"] as Array):
		active_parts.append(String(p))
	apply_preset(active_parts, mat_map)
	var h_scale := float(_profile["h_scale"])
	var w_scale := float(_profile["w_scale"])
	scale = Vector3(w_scale, h_scale, w_scale)


func apply_preset(active_parts: Array[String], material_overrides: Dictionary = {}) -> void:
	_instantiate_rig()
	for part_name: String in _meshes.keys():
		var mesh_inst: MeshInstance3D = _meshes[part_name]
		var is_on := part_name in active_parts
		mesh_inst.visible = is_on
		if not is_on or mesh_inst.mesh == null:
			continue
		for surf_idx in mesh_inst.mesh.get_surface_count():
			var base_mat := mesh_inst.mesh.surface_get_material(surf_idx)
			if base_mat == null:
				continue
			var mat_name := base_mat.resource_name
			if material_overrides.has(mat_name):
				mesh_inst.set_surface_override_material(surf_idx, material_overrides[mat_name])
			else:
				mesh_inst.set_surface_override_material(surf_idx, null)


func play_animation(anim_name: String) -> void:
	_instantiate_rig()
	if _anim_player == null:
		return
	var target := _resolve_anim_name(anim_name)
	if target.is_empty():
		return
	var anim := _anim_player.get_animation(target)
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR
	_anim_player.play(target)


## Sit on a seat whose top is `seat_h` above the NPC's feet, facing +Z, hands on the table in front.
## The rig has no sitting clip, so the legs, hips and arms are posed on the skeleton directly.
func sit(seat_h: float = 0.48) -> void:
	_instantiate_rig()
	if _anim_player != null:
		_anim_player.stop()
	var sk := _rig_root.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null:
		return
	_pose(sk, "Hips", Vector3(0.0, seat_h + 0.10, 0.0))
	for side in ["L", "R"]:
		_pose(sk, "Thigh." + side, Vector3.ZERO, SIT_THIGH)
		_pose(sk, "Shin." + side, Vector3.ZERO, -SIT_THIGH)
		_pose(sk, "UpperArm." + side, Vector3.ZERO, SIT_ARM)
		_pose(sk, "Forearm." + side, Vector3.ZERO, SIT_FOREARM)
	_pose(sk, "Chest", Vector3.ZERO, -0.08)


const SIT_THIGH := -1.5708
const SIT_ARM := 0.5
const SIT_FOREARM := 0.9


## Bend one bone about its own X axis by `pitch` radians from its rest pose, and move it if `pos` is set.
func _pose(sk: Skeleton3D, bone: String, pos: Vector3, pitch: float = 0.0) -> void:
	var i := sk.find_bone(bone)
	if i < 0:
		return
	var rest := sk.get_bone_rest(i)
	if pos != Vector3.ZERO:
		sk.set_bone_pose_position(i, pos)
	if pitch != 0.0:
		sk.set_bone_pose_rotation(i, rest.basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, pitch))


func _resolve_anim_name(anim_name: String) -> String:
	if _anim_player.has_animation(anim_name):
		return anim_name
	for candidate in _anim_player.get_animation_list():
		if candidate.ends_with(anim_name):
			return candidate
	return ""


func _materials_from_palette(pal: Dictionary) -> Dictionary:
	var skin_col: Color = pal["skin"]
	var face_tex: Texture2D = pal["face_tex"]
	var hair_col: Color = pal["hair"]
	var visor_col: Color = pal.get("visor", Color(0.12, 0.85, 0.95))

	var mat_skin := _vc(skin_col)
	var mat_face := PS2MaterialLib.make_material(skin_col, face_tex, Vector2.ONE, Color.BLACK, 0.0, Color(0.20, 0.28, 0.56), true, 0.0, 0.0, true)
	var mat_hair := _vc(hair_col)

	return {
		"Mat_Skin": mat_skin,
		"Mat_Face_M": mat_face,
		"Mat_Face_F": mat_face,
		"Mat_Hair": mat_hair,
		"Mat_Primary": _vc(pal["primary"]),
		"Mat_Secondary": _vc(pal["secondary"]),
		"Mat_Pants": _vc(pal["pants"]),
		"Mat_Shoes": _vc(pal["shoes"]),
		"Mat_Sole": _vc(Color(0.94, 0.94, 0.92)),
		"Mat_Accent": _vc(pal["accent"]),
		"Mat_Coalition_Primary": _vc(pal["coalition_primary"]),
		"Mat_Coalition_Navy": _vc(pal["coalition_navy"]),
		"Mat_Coalition_Black": _vc(Color(0.07, 0.08, 0.11)),
		"Mat_Coalition_Gold": _vc(pal["coalition_gold"]),
		"Mat_Visor": PS2MaterialLib.make_material(visor_col, null, Vector2.ONE, visor_col, 0.35),
	}


func _pick(rng: RandomNumberGenerator, items: Array):
	return _pick_static(rng, items)


## Flat colour with the soft shading painted into the mesh's vertex colours.
func _vc(color: Color) -> ShaderMaterial:
	return PS2MaterialLib.make_material(color, null, Vector2.ONE, Color.BLACK, 0.0, Color(0.20, 0.28, 0.56), true)
