class_name NpcPortrait
extends Control

## Live 3D Dreamcast / Freelancer-style NPC comms portrait rendered directly from your ModularNPC 3D kit
## inside a lightweight SubViewport (own_world_3d + transparent_bg + telephoto portrait camera + faction rim light),
## layered over a 90s sci-fi cel backdrop with CRT scanlines and tactical comms brackets.
##
## Static BBS portraits use SubViewport.UPDATE_ONCE (zero ongoing GPU cost after frame 1);
## active subspace hails set `live_tx = true` for animated talking comms.

const VIRTUAL_SIZE := 256.0
const VIEWPORT_RES := Vector2i(128, 128)

const FACTION_BACKDROPS := {
	"TERRAN": {
		"top": Color(0.08, 0.24, 0.44),
		"bottom": Color(0.18, 0.54, 0.76),
		"accent": Color(0.32, 0.88, 1.0),
		"rim": Color(0.36, 0.88, 1.0),
	},
	"CRIMSON": {
		"top": Color(0.24, 0.08, 0.10),
		"bottom": Color(0.54, 0.18, 0.16),
		"accent": Color(1.0, 0.52, 0.24),
		"rim": Color(1.0, 0.48, 0.22),
	},
	"ERANI": {
		"top": Color(0.16, 0.10, 0.34),
		"bottom": Color(0.38, 0.24, 0.66),
		"accent": Color(0.56, 0.92, 0.96),
		"rim": Color(0.72, 0.56, 1.0),
	},
	"FREEPORT": {
		"top": Color(0.20, 0.10, 0.24),
		"bottom": Color(0.60, 0.34, 0.14),
		"accent": Color(1.0, 0.78, 0.22),
		"rim": Color(1.0, 0.76, 0.24),
	},
	"UNCLAIMED": {
		"top": Color(0.10, 0.13, 0.19),
		"bottom": Color(0.24, 0.30, 0.40),
		"accent": Color(0.64, 0.74, 0.86),
		"rim": Color(0.68, 0.80, 0.94),
	},
}

const NAMES_EARTH_F := ["Mina", "Rei", "Haruka", "Elena", "Naomi", "Yuki", "Claire", "Sora", "Tessa", "Kana"]
const NAMES_EARTH_M := ["Kenji", "Ren", "Marcus", "Taro", "Dante", "Shin", "Cole", "Koji", "Devon", "Ryo"]
const SURNAMES_EARTH := ["Takahashi", "Vance", "Sato", "Mercer", "Kurosawa", "Lindholm", "Aoki", "Reyes", "Mori", "Chen"]

const NAMES_DRYAS_F := ["Aurelia", "Lyra", "Sera", "Cassia", "Freya", "Valen", "Nadia", "Isolde"]
const NAMES_DRYAS_M := ["Cassian", "Orion", "Lucian", "Kael", "Soren", "Darius", "Alden", "Thane"]
const SURNAMES_DRYAS := ["Solis", "Vesper", "Aurelius", "Halcyon", "Kestrel", "Drakon", "Veyra", "Caldwell"]

const NAMES_ZETAN_F := ["Vex", "Nyx", "Zira", "Kira", "Juno", "Talia", "Echo", "Sable"]
const NAMES_ZETAN_M := ["Jax", "Kaelen", "Corvus", "Riven", "Zane", "Nero", "Silas", "Orin"]
const SURNAMES_ZETAN := ["Voss", "Korr", "Vane", "Oshiro", "Kessler", "Ramos", "Tarek", "Novak"]

var profile: Dictionary = {}
var faction_id: String = "TERRAN"
var expression: String = "neutral"  # "neutral", "pleased", "stern", "hostile"
var comms_frame: bool = true
var show_scanlines: bool = true
var live_tx: bool = false
var _blink_t: float = 0.0

var _vp_container: SubViewportContainer
var _viewport: SubViewport
var _cam: Camera3D
var _rim_light: DirectionalLight3D
var _npc: ModularNPC
var _fg_layer: Control
var _baked_rect: TextureRect
var _bake_gen: int = 0
var _paused: bool = false


func _init() -> void:
	custom_minimum_size = Vector2(96, 96)
	clip_contents = true

	_fg_layer = Control.new()
	_fg_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fg_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fg_layer.draw.connect(_draw_foreground)
	add_child(_fg_layer)


func _ready() -> void:
	if profile.is_empty():
		profile = ModularNPC.generate_profile(101, "coalition_command", "earthling", "female")
	if DisplayServer.get_name() != "headless":
		_ensure_3d_stage()
		_rebuild_npc()
	queue_redraw()
	if _fg_layer != null:
		_fg_layer.queue_redraw()


func _process(delta: float) -> void:
	if not live_tx:
		return
	_blink_t += delta
	if fmod(_blink_t, 0.6) < delta and _fg_layer != null:
		_fg_layer.queue_redraw()


func set_profile(p_profile: Dictionary, p_faction_id: String = "") -> void:
	profile = p_profile
	if p_faction_id != "":
		faction_id = p_faction_id.to_upper()
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		_ensure_3d_stage()
		_rebuild_npc()
	queue_redraw()
	if _fg_layer != null:
		_fg_layer.queue_redraw()


func set_expression(p_expression: String) -> void:
	expression = p_expression
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		if _viewport == null:
			_ensure_3d_stage()
			_rebuild_npc()
			return
	if _npc != null:
		_npc.set_expression(expression)
		_npc.play_animation("Talk" if (live_tx or expression == "pleased") else "Idle")
		if _npc.avatar() != null:
			_npc.avatar().enable_face_anim = live_tx
	if _viewport != null and not live_tx and not _paused:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		_bake_gen += 1
		_bake_and_release_stage(_bake_gen)


func set_live_tx(active: bool) -> void:
	live_tx = active
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		if live_tx and _viewport == null:
			_ensure_3d_stage()
			_rebuild_npc()
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if _paused else (SubViewport.UPDATE_ALWAYS if live_tx else SubViewport.UPDATE_ONCE)
	if _npc != null:
		_npc.play_animation("Talk" if live_tx else "Idle")
		if _npc.avatar() != null:
			_npc.avatar().enable_face_anim = live_tx
	if live_tx:
		_bake_gen += 1
	elif not _paused and is_inside_tree() and DisplayServer.get_name() != "headless" and _viewport != null:
		_bake_gen += 1
		_bake_and_release_stage(_bake_gen)
	if _fg_layer != null:
		_fg_layer.queue_redraw()


func set_paused(paused: bool) -> void:
	_paused = paused
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if _paused else (SubViewport.UPDATE_ALWAYS if live_tx else SubViewport.UPDATE_ONCE)


func _ensure_3d_stage() -> void:
	if _baked_rect != null:
		_baked_rect.visible = false
	if _viewport != null:
		return
	_vp_container = SubViewportContainer.new()
	_vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vp_container.stretch = true
	_vp_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_vp_container)
	# Keep _fg_layer (scanlines + comms frame) on top of the 3D viewport
	move_child(_vp_container, 0)

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.size = VIEWPORT_RES
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if _paused else (SubViewport.UPDATE_ALWAYS if live_tx else SubViewport.UPDATE_ONCE)
	_vp_container.add_child(_viewport)

	# Portrait lighting, 3-point Dreamcast/PSO rig: warm key 35 deg off-axis, faction rim from behind-side,
	# and a low fill so the nose, brow and chin planes read instead of going flat (was ambient 0.72 = flat).
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.84, 0.88, 0.96)
	env.ambient_light_energy = 0.22
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.95, 0.88)
	key.light_energy = 1.35
	key.rotation_degrees = Vector3(-24.0, 35.0, 0.0)
	_viewport.add_child(key)

	_rim_light = DirectionalLight3D.new()
	_rim_light.light_energy = 0.95
	_rim_light.rotation_degrees = Vector3(-12.0, -145.0, 0.0)
	_viewport.add_child(_rim_light)

	# Telephoto 85mm-equivalent portrait camera (24 deg FOV = zero wide-angle distortion)
	_cam = Camera3D.new()
	_cam.fov = 24.0
	_cam.near = 0.05
	_cam.far = 10.0
	_viewport.add_child(_cam)


func _rebuild_npc() -> void:
	if _viewport == null:
		return
	if _npc != null:
		_npc.queue_free()
		_npc = null

	var bg: Dictionary = FACTION_BACKDROPS.get(faction_id, FACTION_BACKDROPS["TERRAN"])
	if _rim_light != null:
		_rim_light.light_color = bg["rim"] as Color

	_npc = ModularNPC.new()
	_npc.seed_id = int(profile.get("seed_id", 101))
	_npc.archetype = String(profile.get("archetype", "civilian_pro"))
	_npc.species_origin = String(profile.get("species", "earthling"))
	_npc.body_type = "female" if bool(profile.get("is_female", false)) else "male"
	_npc.initial_anim = "Talk" if live_tx else "Idle"
	_viewport.add_child(_npc)
	_npc.set_expression(expression)

	# Hide ground contact shadow inside portrait bust viewport
	var sh := _npc.get_node_or_null("ContactBlobShadow")
	if sh != null:
		sh.visible = false

	# Frame head & shoulders cleanly, accounting for species height scaling
	var h_scale := float(profile.get("h_scale", 1.0))
	var head_y := 1.67 * h_scale
	var av := _npc.avatar()
	if av != null:
		av.enable_face_anim = live_tx
	if av != null and av.skeleton() != null:
		var sk := av.skeleton()
		var hb := sk.find_bone("Head")
		if hb >= 0:  # frame on the real head: the base of the Head bone plus half a head
			head_y = (sk.get_bone_global_rest(hb).origin.y + 0.11) * _npc.scale.y
	_cam.position = Vector3(0.11, head_y + 0.01, 1.34)
	_cam.look_at(Vector3(0.0, head_y - 0.04, 0.0), Vector3.UP)

	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if _paused else (SubViewport.UPDATE_ALWAYS if live_tx else SubViewport.UPDATE_ONCE)
	_bake_gen += 1
	if not live_tx and not _paused and is_inside_tree() and DisplayServer.get_name() != "headless":
		_bake_and_release_stage(_bake_gen)


func _bake_and_release_stage(gen: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await get_tree().process_frame
	if not is_inside_tree() or gen != _bake_gen or live_tx or _paused or _viewport == null:
		return
	await RenderingServer.frame_post_draw
	if not is_inside_tree() or gen != _bake_gen or live_tx or _paused or _viewport == null:
		return
	var vp_tex := _viewport.get_texture()
	var img := vp_tex.get_image() if vp_tex != null else null
	if img != null and not img.is_empty():
		if _baked_rect == null:
			_baked_rect = TextureRect.new()
			_baked_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_baked_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			_baked_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			_baked_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
			add_child(_baked_rect)
			move_child(_baked_rect, 0)
		_baked_rect.texture = ImageTexture.create_from_image(img)
		_baked_rect.visible = true
	_teardown_3d_stage()


func _teardown_3d_stage() -> void:
	if _vp_container != null:
		_vp_container.queue_free()
		_vp_container = null
	_viewport = null
	_cam = null
	_rim_light = null
	_npc = null


## Build a portrait Control directly from a seed and ModularNPC parameters.
static func from_seed(
	seed_val: int,
	archetype: String = "civilian_pro",
	species_origin: String = "auto",
	body_type: String = "random",
	p_faction_id: String = "TERRAN",
	portrait_size: Vector2 = Vector2(96, 96)
) -> NpcPortrait:
	var p := NpcPortrait.new()
	p.custom_minimum_size = portrait_size
	p.set_profile(ModularNPC.generate_profile(seed_val, archetype, species_origin, body_type), p_faction_id)
	return p


## Build a portrait Control matching an already-spawned 3D ModularNPC instance.
static func from_npc(npc: ModularNPC, p_faction_id: String = "TERRAN", portrait_size: Vector2 = Vector2(96, 96)) -> NpcPortrait:
	var p := NpcPortrait.new()
	p.custom_minimum_size = portrait_size
	p.set_profile(npc.get_profile(), p_faction_id)
	return p


## Build a deterministic portrait Control for a BBS contract dictionary.
static func from_contract(contract: Dictionary, system_name: String, portrait_size: Vector2 = Vector2(64, 64)) -> NpcPortrait:
	var info := profile_for_contract(contract, system_name)
	var p := NpcPortrait.new()
	p.custom_minimum_size = portrait_size
	p.set_profile(info["profile"] as Dictionary, String(info["faction"]))
	return p


## Pure-data contract contact generator (profile + display name + faction) for BBS cards and hails.
static func profile_for_contract(contract: Dictionary, system_name: String) -> Dictionary:
	var cid := String(contract.get("id", "bbs_default"))
	var client := String(contract.get("client", "Port Authority"))
	var kind := String(contract.get("kind", "delivery"))
	var seed_val := absi(hash("npc_contact|" + cid + "|" + client))
	if seed_val == 0:
		seed_val = 104729

	var sys_meta := GalaxyNetwork.system_info(system_name)
	var fac := String(contract.get("faction", sys_meta.get("faction", "TERRAN"))).to_upper()

	var archetype := "civilian_pro"
	if kind == "patrol":
		archetype = "coalition_command" if fac == "TERRAN" else "coalition_ops"
	elif kind == "mining" or kind == "smuggle":
		archetype = "civilian_street" if (seed_val % 3 != 0) else "coalition_ops"
	elif kind == "vip":
		archetype = "civilian_pro"
	else:
		match seed_val % 4:
			0:
				archetype = "civilian_pro"
			1:
				archetype = "coalition_science"
			2:
				archetype = "civilian_street"
			_:
				archetype = "civilian_pro"

	var species := "auto"
	if fac == "ERANI" and (seed_val % 3 != 0):
		species = "dryas"
	elif (fac == "CRIMSON" or fac == "FREEPORT") and (seed_val % 2 == 0):
		species = "zetan_belter"

	var prof := ModularNPC.generate_profile(seed_val, archetype, species, "random")
	return {
		"seed": seed_val,
		"faction": fac,
		"profile": prof,
		"contact_name": generate_name(seed_val, prof),
	}


## Deterministic 90s space-opera character name matching species, body type, and archetype.
static func generate_name(seed_val: int, prof: Dictionary) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash("npc_name|" + str(seed_val)))
	var is_f := bool(prof.get("is_female", false))
	var sp := String(prof.get("species", "earthling"))
	var arch := String(prof.get("archetype", "civilian_pro"))

	var first_pool: Array = NAMES_EARTH_F if is_f else NAMES_EARTH_M
	var last_pool: Array = SURNAMES_EARTH
	if sp == "dryas":
		first_pool = NAMES_DRYAS_F if is_f else NAMES_DRYAS_M
		last_pool = SURNAMES_DRYAS
	elif sp == "zetan_belter":
		first_pool = NAMES_ZETAN_F if is_f else NAMES_ZETAN_M
		last_pool = SURNAMES_ZETAN

	var first := String(first_pool[rng.randi() % first_pool.size()])
	var last := String(last_pool[rng.randi() % last_pool.size()])
	var prefix := ""
	match arch:
		"coalition_command":
			prefix = ["Cmdr. ", "Lt. ", "Capt. "][rng.randi() % 3]
		"coalition_ops":
			prefix = ["Chief ", "Ens. ", "Ops "][rng.randi() % 3]
		"coalition_science":
			prefix = ["Dr. ", "Spec. ", "Lt. "][rng.randi() % 3]
	return prefix + first + " " + last


func _draw() -> void:
	# 90s Sci-Fi Faction Backdrop sits cleanly behind the transparent 3D SubViewport
	var sx := size.x / VIRTUAL_SIZE
	var sy := size.y / VIRTUAL_SIZE
	var uniform := minf(sx, sy)
	var offset := (size - Vector2(VIRTUAL_SIZE, VIRTUAL_SIZE) * uniform) * 0.5
	draw_set_transform(offset, 0.0, Vector2(uniform, uniform))

	var arch := String(profile.get("archetype", "civilian_pro"))
	var bg: Dictionary = FACTION_BACKDROPS.get(faction_id, FACTION_BACKDROPS["TERRAN"])
	_draw_backdrop(bg, arch)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_foreground() -> void:
	var sx := _fg_layer.size.x / VIRTUAL_SIZE
	var sy := _fg_layer.size.y / VIRTUAL_SIZE
	var uniform := minf(sx, sy)
	var offset := (_fg_layer.size - Vector2(VIRTUAL_SIZE, VIRTUAL_SIZE) * uniform) * 0.5
	_fg_layer.draw_set_transform(offset, 0.0, Vector2(uniform, uniform))

	var bg: Dictionary = FACTION_BACKDROPS.get(faction_id, FACTION_BACKDROPS["TERRAN"])
	if show_scanlines:
		_draw_scanlines(_fg_layer)
	if comms_frame:
		_draw_comms_frame(_fg_layer, bg["accent"])

	_fg_layer.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_backdrop(bg: Dictionary, arch: String) -> void:
	var top_c: Color = bg["top"]
	var bot_c: Color = bg["bottom"]
	var acc_c: Color = bg["accent"]

	var bands := 8
	var bh := VIRTUAL_SIZE / float(bands)
	for i in bands:
		var t := float(i) / float(bands - 1)
		draw_rect(Rect2(0.0, i * bh, VIRTUAL_SIZE, bh + 1.0), top_c.lerp(bot_c, t))

	var stripe_col := Color(acc_c.r, acc_c.g, acc_c.b, 0.12)
	for s in [-48.0, 24.0, 112.0, 184.0]:
		var poly := PackedVector2Array([
			Vector2(s, 0.0),
			Vector2(s + 28.0, 0.0),
			Vector2(s - 44.0, VIRTUAL_SIZE),
			Vector2(s - 72.0, VIRTUAL_SIZE),
		])
		draw_colored_polygon(poly, stripe_col)

	draw_arc(Vector2(128.0, 110.0), 92.0, 0.0, TAU, 36, Color(acc_c.r, acc_c.g, acc_c.b, 0.22), 2.4, true)
	draw_arc(Vector2(128.0, 110.0), 72.0, -PI * 0.8, PI * 0.2, 24, Color(1.0, 1.0, 1.0, 0.14), 1.8, true)

	if arch.begins_with("coalition_"):
		for r in 3:
			draw_rect(Rect2(204.0, 24.0 + r * 12.0, 32.0 - r * 6.0, 4.5), Color(acc_c.r, acc_c.g, acc_c.b, 0.42))


func _draw_scanlines(canvas: Control) -> void:
	var line_col := Color(0.0, 0.0, 0.0, 0.09)
	var y := 2.0
	while y < VIRTUAL_SIZE:
		canvas.draw_line(Vector2(0.0, y), Vector2(VIRTUAL_SIZE, y), line_col, 1.5)
		y += 5.0


func _draw_comms_frame(canvas: Control, accent: Color) -> void:
	var border := Color(accent.r, accent.g, accent.b, 0.85)
	canvas.draw_rect(Rect2(2.0, 2.0, VIRTUAL_SIZE - 4.0, VIRTUAL_SIZE - 4.0), Color(0.06, 0.08, 0.12, 0.65), false, 3.0)
	var b := 22.0
	canvas.draw_line(Vector2(4.0, 4.0), Vector2(4.0 + b, 4.0), border, 4.0)
	canvas.draw_line(Vector2(4.0, 4.0), Vector2(4.0, 4.0 + b), border, 4.0)
	canvas.draw_line(Vector2(VIRTUAL_SIZE - 4.0, 4.0), Vector2(VIRTUAL_SIZE - 4.0 - b, 4.0), border, 4.0)
	canvas.draw_line(Vector2(VIRTUAL_SIZE - 4.0, 4.0), Vector2(VIRTUAL_SIZE - 4.0, 4.0 + b), border, 4.0)
	canvas.draw_line(Vector2(4.0, VIRTUAL_SIZE - 4.0), Vector2(4.0 + b, VIRTUAL_SIZE - 4.0), border, 4.0)
	canvas.draw_line(Vector2(4.0, VIRTUAL_SIZE - 4.0), Vector2(4.0, VIRTUAL_SIZE - 4.0 - b), border, 4.0)
	canvas.draw_line(Vector2(VIRTUAL_SIZE - 4.0, VIRTUAL_SIZE - 4.0), Vector2(VIRTUAL_SIZE - 4.0 - b, VIRTUAL_SIZE - 4.0), border, 4.0)
	canvas.draw_line(Vector2(VIRTUAL_SIZE - 4.0, VIRTUAL_SIZE - 4.0), Vector2(VIRTUAL_SIZE - 4.0, VIRTUAL_SIZE - 4.0 - b), border, 4.0)

	if live_tx:
		var pulse_on := fmod(_blink_t, 1.2) < 0.7
		var dot_col := Color(0.20, 0.96, 0.56) if pulse_on else Color(0.14, 0.36, 0.24)
		canvas.draw_circle(Vector2(22.0, 22.0), 6.0, dot_col)
