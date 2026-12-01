@tool
class_name StudioAvatar
extends Node3D
## Loads a core (rig, body or heads, hair, animations) plus the wardrobe packs a game ships, and
## dresses the rig from an AvatarDNA. Every part shares the same bone names, so pack meshes are
## re-skinned onto the core skeleton at runtime.
##
## style "ps2" (default): the ps2_kit bodies in models/ps2/ - one rig and core per body type, the
## body is always worn (its Mat_Face region carries the face layers), parts not converted yet
## (fantasy packs, gear, species features, head variants) are skipped. style "classic": the
## original avatar_core.glb kit, everything included. style "pso": the classic kit reshaped toward the
## PSO / Persona 3 field-model look (models/pso/, painted detail in detail/pso/, face_layers_pso/):
## ~6.7 heads, smooth cloth, everything included. Built by NPC Kit/tools/pso_build.py.

const ROOT := "res://addons/studio_avatar/"
const TOON := preload("res://addons/studio_avatar/shaders/avatar_toon.gdshader")
const FACE := preload("res://addons/studio_avatar/shaders/face_compositor.gdshader")
const EMISSIVE := {"Mat_Visor": 0.55}
const GLOSSY_MATS := ["Mat_Metal", "Mat_Leather", "Mat_Shoes", "Mat_Coalition_Gold", "Mat_Visor"]
## ps2 garments pushed out along their normals in the shader (metres), keeping torso over legs over
## body, so skin doesn't show through at deep bends such as sitting.
const PS2_GROW := {"torso": 0.006, "legs": 0.005, "shoes": 0.005}

signal rebuilt

@export var dna: AvatarDNA:
	set(v):
		dna = v
		if is_inside_tree():
			rebuild()
@export var packs: PackedStringArray = AvatarCatalog.ALL_PACKS
@export_enum("ps2", "classic", "pso") var style: String = "ps2"
@export_enum("Idle", "Walk", "Talk", "Run", "Sit", "Wave") var initial_anim: String = "Idle"
## Random DNA on _ready when no dna is set (0 = random seed).
@export var random_seed: int = 0
@export var enable_face_anim: bool = true

static var _mesh_cache: Dictionary = {}  # part name (ps2: "<body>:<part>") -> [Mesh, Skin]
static var _tex_cache: Dictionary = {}

var _core: Node3D
var _core_key := ""
var _skeleton: Skeleton3D
var _anim: AnimationPlayer
var _active: Array[MeshInstance3D] = []
var _face_mat: ShaderMaterial = null
var _expression: String = "neutral"
var _talking: bool = false
var _blink_timer: float = 2.8
var _blink_left: float = 0.0
var _is_blinking: bool = false
var _talk_t: float = 0.0
var _talk_step: int = 0
var _face_rng := RandomNumberGenerator.new()


func _ready() -> void:
	if random_seed != 0:
		_face_rng.seed = random_seed ^ 0x41ce
	else:
		_face_rng.randomize()
	_blink_timer = _face_rng.randf_range(1.8, 4.6)
	if dna == null:
		var rng := RandomNumberGenerator.new()
		if random_seed != 0:
			rng.seed = random_seed
		else:
			rng.randomize()
		if style == "ps2":
			var d := AvatarRandomizer.random(rng, {"packs": AvatarCatalog.PS2_PACKS, "species": "human"})
			ps2_sanitize(d, rng)
			dna = d
		else:
			dna = AvatarRandomizer.random(rng, {"packs": packs})
	else:
		rebuild()
	play(initial_anim)


# ------------------------------------------------------------------ assembly
func _ensure_core() -> void:
	var key := "ps2_" + dna.body_type if style == "ps2" else style
	if _core != null and _core_key == key:
		return
	if _core != null:  # body type changed: the ps2 rigs differ per body
		for m in _active:
			m.free()
		_active.clear()
		_core.free()
	var path := ROOT + ("models/ps2/ps2_core_%s.glb" % dna.body_type if style == "ps2" else _models(style) + "avatar_core.glb")
	_core = (load(path) as PackedScene).instantiate() as Node3D
	_core.name = "AvatarCore"
	_core_key = key
	add_child(_core)
	if style == "ps2":
		# the work file keeps the two rigs side by side (x = +-0.7): stand the rig on the avatar's origin
		for c in _core.get_children():
			if c is Node3D:
				(c as Node3D).position = Vector3.ZERO
	_skeleton = _core.find_child("Skeleton3D", true, false) as Skeleton3D
	_anim = _core.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for n in _skeleton.get_children():  # parts come from the cache instead
		if n is MeshInstance3D:
			if style == "ps2":
				_mesh_cache[dna.body_type + ":" + _ps2_name(n.name)] = [n.mesh, n.skin]
			_skeleton.remove_child(n)
			n.free()


## Work-file node names carry the body: "Torso_M_Police_PS2_M" -> "Torso_M_Police", "BaseBody_M" -> "BaseBody".
static func _ps2_name(node_name: String) -> String:
	if node_name.begins_with("BaseBody"):
		return "BaseBody"
	var i := node_name.rfind("_PS2_")
	return node_name.substr(0, i) if i > 0 else node_name


## Folder of the classic-layout GLBs for a style ("classic" -> models/, "pso" -> models/pso/).
static func _models(st: String) -> String:
	return "models/pso/" if st == "pso" else "models/"


## Cache key of a classic-layout part: classic and pso share part names, so pso keys carry a prefix.
static func _key(part: String, st: String) -> String:
	return "pso:" + part if st == "pso" else part


static func _cache_pack(pack: String, st: String = "classic") -> void:
	var path := ROOT + _models(st) + "%s.glb" % pack
	if not ResourceLoader.exists(path):
		push_warning("StudioAvatar: missing pack " + path)
		return
	var inst := (load(path) as PackedScene).instantiate()
	for m in inst.find_children("*", "MeshInstance3D", true, false):
		_mesh_cache[_key(m.name, st)] = [m.mesh, m.skin]
	inst.free()


static func _cache_ps2_file(file: String, body: String) -> void:
	var path := ROOT + "models/ps2/" + file
	if not ResourceLoader.exists(path):
		push_warning("StudioAvatar: missing " + path)
		return
	var inst := (load(path) as PackedScene).instantiate()
	for m in inst.find_children("*", "MeshInstance3D", true, false):
		_mesh_cache[body + ":" + _ps2_name(m.name)] = [m.mesh, m.skin]
	inst.free()


static func _part_mesh(part: String, st: String = "classic") -> Array:
	var key := _key(part, st)
	if not _mesh_cache.has(key):
		var pack := AvatarCatalog.pack_of(part)
		if pack != "":
			_cache_pack(pack, st)
	return _mesh_cache.get(key, [])


static func _ps2_part_mesh(part: String, body: String) -> Array:
	var key := body + ":" + part
	if not _mesh_cache.has(key):
		var file := AvatarCatalog.ps2_file(part, body)
		if file != "":
			_cache_ps2_file(file, body)
	return _mesh_cache.get(key, [])


## The parts this avatar actually wears in the current style.
func worn_parts() -> PackedStringArray:
	if style != "ps2":
		return dna.parts()
	var out := PackedStringArray(["BaseBody"])
	for p in dna.parts():
		if AvatarCatalog.part(p).get("slot", "") in AvatarCatalog.PS2_SKIP_SLOTS:
			continue
		if not AvatarCatalog.ps2_has(p, dna.body_type):
			push_warning("StudioAvatar: %s is not converted to the ps2 style yet" % p)
			continue
		out.append(p)
	return out


## Make DNA wearable in the ps2 style: unconverted parts are swapped for converted ones of the same
## slot, and species features and gear (not converted yet) are cleared.
static func ps2_sanitize(d: AvatarDNA, rng: RandomNumberGenerator) -> void:
	for slot in ["hair", "torso", "legs", "shoes", "hat"]:
		var cur: String = d.get(slot)
		if cur == "" or AvatarCatalog.ps2_has(cur, d.body_type):
			continue
		var pool := AvatarCatalog.ps2_parts(slot, d.body_type)
		d.set(slot, "" if slot == "hat" or pool.is_empty() else pool[rng.randi() % pool.size()])
	var acc := PackedStringArray()
	for a in d.accessories:
		if AvatarCatalog.ps2_has(a, d.body_type):
			acc.append(a)
	d.accessories = acc
	for f in AvatarDNA.FEATURES:
		d.set(f, "")
	for g in AvatarDNA.GEAR:
		d.set(g, "")


func rebuild() -> void:
	if dna == null:
		return
	_ensure_core()
	_face_mat = null
	for m in _active:
		m.queue_free()
	_active.clear()
	for p in worn_parts():
		var ms: Array
		if style == "ps2":
			ms = _ps2_part_mesh(p, dna.body_type)
		else:
			var pack := AvatarCatalog.pack_of(p)
			if pack != AvatarCatalog.CORE_PACK and not packs.has(pack):
				push_warning("StudioAvatar: %s needs %s, which this game does not ship" % [p, pack])
				continue
			ms = _part_mesh(p, style)
		if ms.is_empty():
			push_warning("StudioAvatar: unknown part " + p)
			continue
		var mi := MeshInstance3D.new()
		mi.name = p
		mi.mesh = ms[0]
		mi.skin = ms[1]
		_skeleton.add_child(mi)
		mi.skeleton = mi.get_path_to(_skeleton)
		_apply_materials(mi)
		_active.append(mi)
	scale = Vector3(dna.width_scale, dna.height_scale, dna.width_scale)
	rebuilt.emit()


# ------------------------------------------------------------------ materials
func _apply_materials(mi: MeshInstance3D) -> void:
	for i in mi.mesh.get_surface_count():
		var base := mi.mesh.surface_get_material(i)
		if base == null:
			continue
		# Blender keeps duplicate materials apart as "Mat_Primary.001": the palette key is the base name
		var n := base.resource_name.get_slice(".", 0)
		if n.begins_with("Mat_BaseBody"):
			n = "Mat_Skin"  # the ps2 body's skin follows the skin colour
		var detail := _detail(mi.name, dna.body_type if style == "ps2" else ("pso" if style == "pso" else ""))
		var m := face_material() if n == "Mat_Face" else _toon(n, base, detail)
		if n == "Mat_Face":
			_face_mat = m
			_apply_face_state()
		elif style == "ps2" and m.shader == TOON:
			m.set_shader_parameter("grow", PS2_GROW.get(AvatarCatalog.part(mi.name).get("slot", ""), 0.0))
		mi.set_surface_override_material(i, m)


## Painted greyscale detail map for one part (detail/<Part>.png, ps2: detail/<body>/<Part>.png),
## or null when the part has none.
static func _detail(part: String, body: String = "") -> Texture2D:
	var key := "detail/" + (body + "/" if body != "" else "") + part
	if not _tex_cache.has(key):
		var path := ROOT + key + ".png"
		_tex_cache[key] = load(path) if ResourceLoader.exists(path) else null
	return _tex_cache[key]


func _toon(mat_name: String, base: Material, detail: Texture2D = null) -> ShaderMaterial:
	var key := mat_name.trim_prefix("Mat_").to_lower()
	var col: Color = dna.palette.get(key, AvatarCatalog.default_color(key))
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo_color", col)
	if detail != null:
		m.set_shader_parameter("detail_tex", detail)
		m.set_shader_parameter("use_detail", true)
	if mat_name == "Mat_Skin":
		m.set_shader_parameter("shading_mode", 1)
		m.set_shader_parameter("wrap_amount", 0.65)
		m.set_shader_parameter("shadow_band_threshold", -0.05)
		m.set_shader_parameter("shadow_band_softness", 0.38)
		m.set_shader_parameter("shadow_tint", Color(0.92, 0.68, 0.66))
		m.set_shader_parameter("shadow_floor", 0.54)
		m.set_shader_parameter("sun_strength", 0.74)
		m.set_shader_parameter("sss_strength", 0.16)
		m.set_shader_parameter("rim_strength", 0.08)
		m.set_shader_parameter("rim_power", 3.6)
		m.set_shader_parameter("spec_strength", 0.0)
		m.set_shader_parameter("detail_strength", 0.40)
	elif mat_name == "Mat_Hair":
		m.set_shader_parameter("shading_mode", 2)
		m.set_shader_parameter("wrap_amount", 0.42)
		m.set_shader_parameter("shadow_band_threshold", 0.04)
		m.set_shader_parameter("shadow_band_softness", 0.24)
		m.set_shader_parameter("shadow_tint", Color(0.42, 0.46, 0.68))
		m.set_shader_parameter("shadow_floor", 0.40)
		m.set_shader_parameter("sun_strength", 0.85)
		m.set_shader_parameter("rim_strength", 0.14)
		m.set_shader_parameter("rim_power", 3.0)
		m.set_shader_parameter("spec_strength", 0.20)
		m.set_shader_parameter("spec_shininess", 28.0)
		m.set_shader_parameter("hair_band_shift", 0.16)
		m.set_shader_parameter("detail_strength", 0.90)
	elif mat_name in GLOSSY_MATS:
		m.set_shader_parameter("shading_mode", 3)
		m.set_shader_parameter("wrap_amount", 0.28)
		m.set_shader_parameter("shadow_band_threshold", 0.06)
		m.set_shader_parameter("shadow_band_softness", 0.20)
		m.set_shader_parameter("shadow_tint", Color(0.36, 0.44, 0.68))
		m.set_shader_parameter("shadow_floor", 0.34)
		m.set_shader_parameter("sun_strength", 0.86)
		m.set_shader_parameter("rim_strength", 0.16)
		m.set_shader_parameter("rim_power", 2.8)
		m.set_shader_parameter("spec_strength", 0.18)
		m.set_shader_parameter("spec_shininess", 32.0)
		m.set_shader_parameter("detail_strength", 0.90)
	else:
		m.set_shader_parameter("shading_mode", 0)
		m.set_shader_parameter("wrap_amount", 0.42)
		m.set_shader_parameter("shadow_band_threshold", 0.05)
		m.set_shader_parameter("shadow_band_softness", 0.26)
		m.set_shader_parameter("shadow_tint", Color(0.40, 0.46, 0.70))
		m.set_shader_parameter("shadow_floor", 0.38)
		m.set_shader_parameter("sun_strength", 0.85)
		m.set_shader_parameter("rim_strength", 0.08)
		m.set_shader_parameter("rim_power", 3.6)
		m.set_shader_parameter("spec_strength", 0.0)
		m.set_shader_parameter("detail_strength", 0.95)
	if EMISSIVE.has(mat_name):
		m.set_shader_parameter("emission_color", col)
		m.set_shader_parameter("emission_energy", EMISSIVE[mat_name])
	return m


static func _tex(rel: String, st: String = "classic") -> Texture2D:
	if rel == "":
		return null
	var folder := "face_layers_pso/" if st == "pso" else "face_layers/"
	var key := folder + rel
	if not _tex_cache.has(key):
		var path := ROOT + folder + rel + ".png"
		if not ResourceLoader.exists(path):
			path = ROOT + "face_layers/" + rel + ".png"
		_tex_cache[key] = load(path) if ResourceLoader.exists(path) else null
	return _tex_cache[key]


func face_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FACE
	var skin: Color = dna.palette.get("skin", Color(0.95, 0.81, 0.71))
	var hair: Color = dna.palette.get("hair", Color(0.26, 0.16, 0.10))
	m.set_shader_parameter("skin_color", skin)
	m.set_shader_parameter("eye_color", dna.eye_color)
	m.set_shader_parameter("brow_color", hair * 0.7)
	for part in ["base", "iris", "top"]:
		m.set_shader_parameter("eye_" + part, _tex("eyes/%s_%s" % [dna.eyes, part], style))
	m.set_shader_parameter("brows", _tex("brows/" + dna.brows, style))
	var snout := dna.muzzle != ""  # a muzzle carries its own nose and mouth line
	m.set_shader_parameter("nose", null if snout else _tex("noses/" + dna.nose, style))
	m.set_shader_parameter("mouth", null if snout else _tex("mouths/" + dna.mouth, style))
	for i in 4:
		var d := dna.face_details[i] if i < dna.face_details.size() else ""
		m.set_shader_parameter("detail_%d" % i, _tex("details/" + d, style) if d != "" else null)
		var tint := Color(hair.r, hair.g, hair.b, 1.0) if d != "" and AvatarCatalog.detail_is_hair_tinted(d) else Color.WHITE
		tint.a = 1.0 if d != "" else 0.0
		m.set_shader_parameter("detail_tint_%d" % i, tint)
	m.set_shader_parameter("eye_spacing", float(dna.eye_spacing))
	m.set_shader_parameter("eye_offset_y", float(dna.eye_offset_y))
	m.set_shader_parameter("mouth_offset_y", float(dna.mouth_offset_y))
	return m


# ------------------------------------------------------------------ face anim
func set_expression(expr: String) -> void:
	_expression = expr
	_apply_face_state()


func set_talking(active: bool) -> void:
	_talking = active
	_talk_t = 0.0
	_talk_step = 0
	_apply_face_state()


func _apply_face_state() -> void:
	if _face_mat == null or dna == null:
		return
	var eyes_name := dna.eyes
	var brows_name := dna.brows
	var mouth_name := dna.mouth
	match _expression:
		"pleased":
			mouth_name = "grin" if dna.mouth == "smile" else "smile"
		"stern":
			brows_name = "furrowed"
			mouth_name = "stoic"
		"hostile":
			brows_name = "furrowed"
			mouth_name = "frown"
			eyes_name = "stern" if dna.eyes != "slit" else "slit"

	if _is_blinking and _tex("eyes/_blink_top", style) != null:
		_face_mat.set_shader_parameter("eye_base", _tex("eyes/_blink_base", style))
		_face_mat.set_shader_parameter("eye_iris", _tex("eyes/_blink_iris", style))
		_face_mat.set_shader_parameter("eye_top", _tex("eyes/_blink_top", style))
	else:
		for part in ["base", "iris", "top"]:
			_face_mat.set_shader_parameter("eye_" + part, _tex("eyes/%s_%s" % [eyes_name, part], style))

	_face_mat.set_shader_parameter("brows", _tex("brows/" + brows_name, style))
	if dna.muzzle != "":
		_face_mat.set_shader_parameter("mouth", null)
	elif _talking:
		var talk_mouth := mouth_name
		if _talk_step % 7 == 6:
			talk_mouth = mouth_name
		else:
			var step_idx := _talk_step % 4
			if step_idx == 1 or step_idx == 3:
				talk_mouth = "_talk_half" if _tex("mouths/_talk_half", style) != null else mouth_name
			elif step_idx == 2:
				talk_mouth = "open"
		_face_mat.set_shader_parameter("mouth", _tex("mouths/" + talk_mouth, style))
	else:
		_face_mat.set_shader_parameter("mouth", _tex("mouths/" + mouth_name, style))


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not enable_face_anim or _face_mat == null or dna == null:
		return
	var dirty := false
	if _is_blinking:
		_blink_left -= delta
		if _blink_left <= 0.0:
			_is_blinking = false
			_blink_timer = 0.18 if _face_rng.randf() < 0.15 else _face_rng.randf_range(2.6, 5.4)
			dirty = true
	else:
		_blink_timer -= delta
		if _blink_timer <= 0.0:
			_is_blinking = true
			_blink_left = 0.11
			dirty = true

	if _talking:
		_talk_t += delta
		if _talk_t >= 0.13:
			_talk_t -= 0.13
			_talk_step += 1
			dirty = true

	if dirty:
		_apply_face_state()


# ------------------------------------------------------------------ animation
func play(anim_name: String, blend: float = 0.15) -> void:
	if _anim == null:
		set_talking(false)
		return
	if not _anim.has_animation(anim_name):
		# the ps2 cores ship Idle and Talk only so far: anything else falls back to Idle
		if not _anim.has_animation("Idle"):
			set_talking(false)
			return
		anim_name = "Idle"
	_anim.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
	_anim.play(anim_name, blend)
	set_talking(anim_name == "Talk")


func animations() -> PackedStringArray:
	return _anim.get_animation_list() if _anim else PackedStringArray()


func skeleton() -> Skeleton3D:
	return _skeleton


static func clear_caches() -> void:
	_mesh_cache.clear()
	_tex_cache.clear()
