class_name TNGShipInteriorScene
extends Node3D

## Dedicated 5-Deck Octagonal Star Trek TNG ("Space Hilton") x Expanse ("MCRN Tachi") Ship Interior Scene:
## - Loads Blender-authored `assets/models/ship_interior_tng.glb` (the 5-deck octagonal tower + external Port Turbolift Spine)
## - External Port-side vertical Turbolift & Ladder Spine (X = -5.55m, Y = 0..19.2m) with instant deck-jump & climb
## - Deck 1 (Y = 0.0m): Main Engineering, Pulsing Matter/Antimatter Warp Core & TNG Pool Table Console
## - Deck 2 (Y = 3.8m): Cargo Bay, 6 Commodity Crates, Trade Manifest Console & Starboard Boarding Airlock
## - Deck 3 (Y = 7.6m): Ten-Forward Lounge, Replicator Bar & Ops/BBS Contracts Table
## - Deck 4 (Y = 11.4m): MCRN Tachi Sickbay Biobed + Captain's Quarters & Codex Desk
## - Deck 5 (Y = 15.2m): Star Trek TNG Command Bridge, Wraparound LCARS Banks, Tactical Arch & Helm

const TNG_GLB_PATH := "res://assets/models/ship_interior_tng.glb"
## Bespoke 3-deck concentric saucer interior (2026-11-29): built by tools/build_saucer_interior_blender.py.
const USE_SAUCER_INTERIOR := false  # 2026-11-30: Trek 5-deck layout is the base for v4; saucer kept as the material/light reference
const SAUCER_GLB_PATH := "res://assets/models/interiors/gemini_saucer_3deck.glb"
const SAUCER_META_PATH := "res://data/deckplans/gemini_saucer_interior_meta.json"
## Trek-orientation hero interior (2026-11-29): 5 horizontal decks numbered from the top, built by
## tools/build_trek_interior_blender.py. USE_TREK_INTERIOR = false brings back the old 8-deck tower for comparison.
const USE_TREK_INTERIOR := true
const TREK_GLB_PATH := "res://assets/models/interiors/gemini_trek_5deck.glb"
const TREK_META_PATH := "res://data/deckplans/gemini_trek_interior_meta.json"
const TOWER_GLB_PATH := "res://assets/models/interiors/gemini_corvette_14deck.glb"
## Ship interior v4 (2026-11-30): bespoke rooms in the Okura look, each its own glb with baked vertex light, placed in
## the Trek frame. The Trek glb leaves these rooms empty (meta "v4_rooms"). First room: Ten-Forward.
const USE_V4_ROOMS := true
const V4_ROOM_METAS: Array[String] = ["res://data/deckplans/v4_ten_forward_meta.json", "res://data/deckplans/v4_bridge_meta.json"]
const V4_VERTEX_LIT_SHADER := preload("res://shaders/v4_vertex_lit.gdshader")
const TOWER_META_PATH := "res://data/deckplans/gemini_corvette_interior_meta.json"
const TNG_GLB_14DECK_PATH := SAUCER_GLB_PATH if USE_SAUCER_INTERIOR else (TREK_GLB_PATH if USE_TREK_INTERIOR else TOWER_GLB_PATH)
## Smooth pre-block-kit Blender v2 GLB interior by default (procedural 14-deck GLB, 5-deck ship_interior_tng.glb kept as backup).
const USE_BLOCK_INTERIOR := false
const USE_14DECK_INTERIOR := true
const BLOCK_INTERIOR_REF := "stock/hero_interior"
const BLOCK_INTERIOR_14DECK_REF := "stock/hero_interior_14deck"
const INTERIOR_META_14DECK_PATH := SAUCER_META_PATH if USE_SAUCER_INTERIOR else (TREK_META_PATH if USE_TREK_INTERIOR else TOWER_META_PATH)
## Tests can request the 5-deck backup explicitly via force_5deck.
static var force_glb := false
static var force_5deck := false
const DECK_HEIGHT := 3.8
const SPINE_X := -5.55
const INTERACT_RADIUS := 3.2

var _meta: Dictionary = {}
var _deck_count: int = 5
var _deck_height: float = DECK_HEIGHT

## Five-deck ship interior as a zone of SpacePlayground. The host injects the shared walk player and post
## layer before this node enters the tree, and calls enter_zone / set_active. Moving between zones is a
## transition_requested signal, which the host turns into a fade and a teleport. No scene is changed.
signal transition_requested(target: String, arg: int)

@export var thrust_gravity_enabled: bool = true

@onready var canvas: CanvasLayer = get_node_or_null("CanvasLayer") as CanvasLayer

var player: PlayerController
var ps2_post: PS2PostLayer

var _glb_root: Node3D
var _warp_core_mat: ShaderMaterial
var _warp_light: OmniLight3D
var _holo_starmap: Node3D
var _cargo_crates: Array[Dictionary] = []
var _stations: Array[Dictionary] = []
var _nearby_station: Dictionary = {}
var _active_terminal_id: String = ""
var _pulse_time: float = 0.0
var _seated: bool = false

# Tactical Avionics HUD Widgets
var _loc_card: SpaceUI.TacticalPanel
var _lbl_loc: Label
var _lbl_mode_pill: Label
var _lbl_creds: Label
var _lbl_cargo: Label
var _lbl_jobs: Label
var _bar_hull: SpaceUI.InstrumentBar
var _bar_shld: SpaceUI.InstrumentBar
var _bar_fuel: SpaceUI.InstrumentBar
var _lbl_video: Label
var _prompt_card: SpaceUI.TacticalPanel
var _lbl_prompt_key: Label
var _lbl_prompt_text: Label

var _terminal_backdrop: ColorRect
var _terminal_shell: SpaceUI.TerminalShell


static var _cached_meta_static: Dictionary = {}


static func _get_static_meta() -> Dictionary:
	if _cached_meta_static.is_empty() and FileAccess.file_exists(INTERIOR_META_14DECK_PATH):
		var f := FileAccess.open(INTERIOR_META_14DECK_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_cached_meta_static = parsed as Dictionary
	return _cached_meta_static


static func _meta_int(key: String, fallback: int) -> int:
	var m := _get_static_meta()
	return int(m.get(key, fallback)) if not m.is_empty() else fallback


static func is_14deck_active() -> bool:
	return USE_14DECK_INTERIOR and not force_5deck


static func set_force_5deck(v: bool) -> void:
	force_5deck = v


static func default_boarding_deck() -> int:
	return _meta_int("default_boarding_deck", 4) if is_14deck_active() else 2


static func bridge_deck() -> int:
	return _meta_int("bridge_deck", 8) if is_14deck_active() else 5


static func _v3(arr: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if arr is Array and (arr as Array).size() >= 3:
		var a: Array = arr
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


func _load_14deck_meta() -> void:
	_meta.clear()
	_deck_count = 5
	_deck_height = DECK_HEIGHT
	if not is_14deck_active():
		return
	var f := FileAccess.open(INTERIOR_META_14DECK_PATH, FileAccess.READ)
	if f == null:
		push_warning("14-deck interior meta not found (%s); falling back to 5-deck" % INTERIOR_META_14DECK_PATH)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		_meta = parsed as Dictionary
		_cached_meta_static = _meta
		_deck_count = maxi(1, int(_meta.get("deck_count", 8)))
		_deck_height = float(_meta.get("deck_height_m", 3.75))


func _ready() -> void:
	if get_tree().current_scene == self:
		# Opened on its own: the ship interior is a zone now, so enter through SpacePlayground.
		GameState.spawn_in_ship = true
		get_tree().call_deferred("change_scene_to_file", "res://scenes/SpacePlayground.tscn")
		return
	_load_14deck_meta()
	_instantiate_tng_glb()
	_add_v4_rooms()
	_build_sliding_doors()
	_build_side_lift_spine_area()
	_build_parked_shuttle()
	_build_cargo_crates()
	_build_deck_lighting_and_signs()
	_build_bridge_holo_starmap()
	_build_interior_halos()
	_register_interactive_consoles()
	_sync_ship_systems()
	if canvas != null:
		_build_hud_ui()
		_build_terminal_ui()


## Called by the host when the walk player enters the ship (after the fade has covered the swap).
func enter_zone(deck_num: int) -> void:
	player.cylinder_gravity_enabled = false
	player.custom_up_node = null
	player.cam.near = 0.14
	player.cam.far = 4000.0
	player.cam.make_current()
	player.set_physics_process(true)
	_sync_ship_systems()
	var fallback := default_boarding_deck()
	var d := deck_num if (deck_num >= 1 and deck_num <= _deck_count) else fallback
	_spawn_player_at_deck(d)


## The host shows one zone at a time. An inactive zone is hidden and stops processing (no input, no HUD).
func set_active(active: bool) -> void:
	visible = active
	process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	if canvas != null:
		canvas.visible = active


## The pilot is in the captain's chair: the room stays up around them, without its walking HUD and keys.
func set_seated(seated: bool) -> void:
	_seated = seated
	set_process_unhandled_input(not seated)
	if canvas != null:
		canvas.visible = visible and not seated


func starmap() -> Node3D:
	return _holo_starmap


func set_thrust_gravity(enabled: bool) -> void:
	thrust_gravity_enabled = enabled
	if player != null:
		player.set_zero_g(not enabled)


func _spawn_player_at_deck(deck_num: int) -> void:
	player.velocity = Vector3.ZERO
	player.zero_g_active = false
	if not _meta.is_empty():
		var spawns: Dictionary = _meta.get("deck_spawns", {})
		var key := str(clampi(deck_num, 1, _deck_count))
		var local_14 := _v3(spawns.get(key, null), Vector3(-0.38, 0.15, 0.38))
		player.yaw = 0.0
		player.global_position = to_global(local_14)
		player.pitch = 0.0
		return
	# Deck poses are authored in zone space; the zone itself sits at a fixed offset in the scene.
	var local_p := Vector3(-1.8, 0.15, -1.2)
	match deck_num:
		1:
			local_p = Vector3(-1.8, 0.15, -1.2)
			player.yaw = 0.0
		2:
			# Just inside Starboard Boarding Airlock facing across Cargo Deck toward the Trade Console & Port Lift
			local_p = Vector3(2.8, 3.95, 0.0)
			player.yaw = PI * 0.5
		3:
			local_p = Vector3(-1.2, 7.75, 0.2)
			player.yaw = -PI * 0.5
		4:
			local_p = Vector3(-1.4, 11.55, 0.4)
			player.yaw = 0.0
		5:
			# Behind Captain's Chair on Deck 5 TNG Command Bridge facing forward Helm & Viewscreen (-Z)
			local_p = Vector3(0.0, 15.35, 1.35)
			player.yaw = 0.0
	player.global_position = to_global(local_p)
	player.pitch = 0.0


func _active_block_ref() -> String:
	return BLOCK_INTERIOR_14DECK_REF if not _meta.is_empty() else BLOCK_INTERIOR_REF


func is_player_on_bridge() -> bool:
	if player == null:
		return false
	var y := to_local(player.global_position).y
	var min_y := float(_deck_count - 1) * _deck_height - 0.6
	return y > min_y and player.ladder_count == 0


func bridge_anchor() -> Dictionary:
	if not _meta.is_empty():
		return (_meta.get("bridge_anchor", {}) as Dictionary).duplicate()
	return {}


func windows_config() -> Dictionary:
	if _meta.is_empty():
		return {}
	return {
		"deck_count": _deck_count,
		"deck_height": _deck_height,
		"deck_hull_y": _meta.get("deck_hull_y", []),
		"airlock_deck": int(_meta.get("default_boarding_deck", 6)),
		"airlock_collar_override": false,
		"room_basis": String(_meta.get("room_basis", "")),
		"deck_anchor": _meta.get("deck_anchor", []),
		"all_glass_is_outer": true,
	}


func deck_spawns_array() -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not _meta.is_empty():
		var spawns: Dictionary = _meta.get("deck_spawns", {})
		for d in range(1, _deck_count + 1):
			out.append(_v3(spawns.get(str(d), null), Vector3(0.0, float(d - 1) * _deck_height + 0.15, 0.0)))
	else:
		out = [Vector3(-1.8, 0.15, -1.2), Vector3(2.8, 3.95, 0.0), Vector3(-1.2, 7.75, 0.2), Vector3(-1.4, 11.55, 0.4), Vector3(0.0, 15.35, 1.35)]
	return out


func turbolift_center() -> Vector2:
	if not _meta.is_empty() and _meta.get("turbolift_box", null) is Dictionary:
		var tb: Dictionary = _meta["turbolift_box"]
		return Vector2(0.5 * (float(tb["x_min_m"]) + float(tb["x_max_m"])), 0.5 * (float(tb["z_min_m"]) + float(tb["z_max_m"])))
	return Vector2(-5.55, 0.0)


func _instantiate_tng_glb() -> void:
	_glb_root = get_node_or_null("TNG_ShipModel") as Node3D
	var block_design := {}
	var ref := _active_block_ref()
	if USE_BLOCK_INTERIOR and not force_glb and not (_glb_root is BlockGrid):
		block_design = DesignLibrary.load_ref(ref)
		if not (block_design.get("grid", null) is Dictionary) and ref != BLOCK_INTERIOR_REF:
			ref = BLOCK_INTERIOR_REF
			_meta.clear()
			_deck_count = 5
			_deck_height = DECK_HEIGHT
			block_design = DesignLibrary.load_ref(ref)
		if not (block_design.get("grid", null) is Dictionary):
			push_warning("Block ship interior not available (%s); using the glb" % ref)
			block_design = {}
		elif _glb_root != null:
			# the scene file carries the glb as TNG_ShipModel; the block decks take its place
			remove_child(_glb_root)
			_glb_root.free()
			_glb_root = null
	if block_design.is_empty():
		var want_14_glb := is_14deck_active() and ResourceLoader.exists(TNG_GLB_14DECK_PATH)
		if want_14_glb:
			if _glb_root != null:
				remove_child(_glb_root)
				_glb_root.free()
				_glb_root = null
			var packed14 := load(TNG_GLB_14DECK_PATH) as PackedScene
			if packed14 != null:
				_glb_root = packed14.instantiate() as Node3D
				_glb_root.name = "TNG_ShipModel"
				add_child(_glb_root)
		elif is_14deck_active() and not ResourceLoader.exists(TNG_GLB_14DECK_PATH):
			push_warning("14-deck GLB not found (%s); falling back to 5-deck backup GLB" % TNG_GLB_14DECK_PATH)
			_meta.clear()
			_deck_count = 5
			_deck_height = DECK_HEIGHT
	if _glb_root == null and block_design.is_empty() and ResourceLoader.exists(TNG_GLB_PATH):
		var packed := load(TNG_GLB_PATH) as PackedScene
		if packed != null:
			_glb_root = packed.instantiate() as Node3D
			_glb_root.name = "TNG_ShipModel"
			add_child(_glb_root)
	if _glb_root == null and block_design.is_empty():
		_glb_root = Node3D.new()
		_glb_root.name = "TNG_ShipModel"
		add_child(_glb_root)

	var st_tint := Color(0.28, 0.24, 0.26)
	var rib_panel_tex := PS2MaterialLib.make_panel_texture(Color(0.84, 0.78, 0.70), Color(0.60, 0.54, 0.48), Color(0.46, 0.40, 0.36))
	var locker_wall_tex := PS2TextureGen.make_tng_Lockers_wall_texture(
		Color(0.89, 0.84, 0.77), Color(0.68, 0.62, 0.54), Color(0.92, 0.66, 0.28), 128
	)
	var padded_cyan_tex := PS2TextureGen.make_tng_padded_wall_texture(
		Color(0.24, 0.37, 0.46), Color(0.14, 0.23, 0.30), Color(0.34, 0.49, 0.59), 16, 128
	)
	var carpet_cyan_tex := PS2TextureGen.make_tng_carpet_texture(
		Color(0.17, 0.35, 0.43), Color(0.20, 0.41, 0.50), 128
	)
	var carpet_slate_tex := PS2TextureGen.make_tng_carpet_texture(
		Color(0.45, 0.38, 0.33), Color(0.51, 0.43, 0.38), 128
	)
	var carpet_bridge_tex := PS2TextureGen.make_tng_carpet_texture(
		Color(0.42, 0.17, 0.22), Color(0.48, 0.21, 0.27), 128
	)
	var wood_walnut_tex := PS2TextureGen.make_tng_wood_grain_texture(
		Color(0.58, 0.33, 0.18), Color(0.36, 0.18, 0.09), Color(0.74, 0.48, 0.28), 128
	)
	var door_xbrace_tex := PS2TextureGen.make_tng_door_panel_texture(
		Color(0.74, 0.67, 0.58), Color(0.56, 0.46, 0.38), Color(1.0, 0.78, 0.42), 128
	)
	var grate_tex := PS2MaterialLib.make_grid_texture(Color(0.34, 0.36, 0.40), Color(0.20, 0.22, 0.26), 128, 16)
	var lcars_amber_tex := PS2TextureGen.make_lcars_panel_texture(Color(1.0, 0.64, 0.18), Color(0.32, 0.88, 1.0))
	var lcars_cyan_tex := PS2TextureGen.make_lcars_panel_texture(Color(0.24, 0.86, 1.0), Color(1.0, 0.64, 0.18))
	var lcars_pink_tex := PS2TextureGen.make_lcars_panel_texture(Color(0.96, 0.38, 0.68), Color(0.28, 0.88, 1.0))

	_warp_core_mat = PS2MaterialLib.make_material(
		Color(0.28, 0.88, 1.0), null, Vector2.ONE, Color(0.28, 0.88, 1.0), 2.1, st_tint
	)

	var canopy_mat := ShaderMaterial.new()
	canopy_mat.resource_name = "TNG_Glass"
	canopy_mat.shader = preload("res://shaders/ship_canopy_glass.gdshader")
	canopy_mat.set_shader_parameter("tint_color", Color(0.18, 0.64, 0.90))
	canopy_mat.set_shader_parameter("base_alpha", 0.18)
	canopy_mat.set_shader_parameter("fresnel_alpha", 0.42)
	canopy_mat.set_shader_parameter("glint_strength", 0.48)

	var part_glass_mat := ShaderMaterial.new()
	part_glass_mat.resource_name = "TNG_Partition_Glass"
	part_glass_mat.shader = preload("res://shaders/ship_canopy_glass.gdshader")
	part_glass_mat.set_shader_parameter("tint_color", Color(0.24, 0.64, 0.82))
	part_glass_mat.set_shader_parameter("base_alpha", 0.28)
	part_glass_mat.set_shader_parameter("fresnel_alpha", 0.52)
	part_glass_mat.set_shader_parameter("glint_strength", 0.40)

	var mat_map := {
		"TNG_Beige_Rib": PS2MaterialLib.make_material(Color.WHITE, rib_panel_tex, Vector2(1.0, 1.0), Color.BLACK, 0.0, st_tint),
		"TNG_Cream_Wall": PS2MaterialLib.make_material(Color.WHITE, locker_wall_tex, Vector2(1.0, 1.0), Color.BLACK, 0.0, st_tint),
		"TNG_Slate_Pad": PS2MaterialLib.make_material(Color.WHITE, padded_cyan_tex, Vector2(2.0, 1.0), Color.BLACK, 0.0, st_tint, true),
		"TNG_Carpet_Teal": PS2MaterialLib.make_material(Color.WHITE, carpet_cyan_tex, Vector2(2.0, 2.0), Color.BLACK, 0.0, st_tint, true),
		"TNG_Carpet_Tan": PS2MaterialLib.make_material(Color.WHITE, carpet_slate_tex, Vector2(2.0, 2.0), Color.BLACK, 0.0, st_tint, true),
		"TNG_Carpet_Crimson": PS2MaterialLib.make_material(Color.WHITE, carpet_bridge_tex, Vector2(2.0, 2.0), Color.BLACK, 0.0, st_tint, true),
		"TNG_Door_Amber": PS2MaterialLib.make_material(Color.WHITE, door_xbrace_tex, Vector2(1.0, 1.0), Color(0.16, 0.56, 0.72), 0.35, st_tint, false, 0.0, 0.25),
		"TNG_Wood_Walnut": PS2MaterialLib.make_material(Color.WHITE, wood_walnut_tex, Vector2(2.0, 2.0), Color.BLACK, 0.0, st_tint, true, 0.0, 0.12),
		"TNG_Console_Black": PS2MaterialLib.make_material(Color(0.05, 0.08, 0.13), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.48),
		"TNG_Metal_Dark": PS2MaterialLib.make_material(Color(0.14, 0.22, 0.32), rib_panel_tex, Vector2(1.5, 1.5), Color.BLACK, 0.0, st_tint, false, 0.0, 0.38),
		"TNG_Chrome": PS2MaterialLib.make_material(Color(0.82, 0.90, 0.96), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.84),
		"TNG_Deck_Grate": PS2MaterialLib.make_material(Color(0.80, 0.86, 0.92), grate_tex, Vector2(1.5, 1.5), Color.BLACK, 0.0, st_tint, true),
		"TNG_Bed_Cream": PS2MaterialLib.make_material(Color(0.84, 0.93, 0.98), padded_cyan_tex, Vector2(1.5, 1.5), Color.BLACK, 0.0, st_tint),
		"TNG_Ceiling_Light": PS2MaterialLib.make_material(Color(0.92, 0.98, 1.0), null, Vector2.ONE, Color(0.82, 0.96, 1.0), 1.48, st_tint),
		"TNG_LCARS_Amber": PS2MaterialLib.make_material(Color.WHITE, lcars_amber_tex, Vector2.ONE, Color.WHITE, 1.15, st_tint, false, 1.0),
		"TNG_LCARS_Cyan": PS2MaterialLib.make_material(Color.WHITE, lcars_cyan_tex, Vector2.ONE, Color.WHITE, 1.25, st_tint, false, 1.0),
		"TNG_LCARS_Pink": PS2MaterialLib.make_material(Color.WHITE, lcars_pink_tex, Vector2.ONE, Color.WHITE, 1.15, st_tint, false, 1.0),
		"TNG_Warp_Core_Glow": _warp_core_mat,
		"TNG_Glass": canopy_mat,
		"TNG_Partition_Glass": part_glass_mat,
		# v2 atlases: the texture comes from the glb, soft shading from its vertex colours
		"SI_Paint": PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true),
		"SI_Gloss": PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true, 0.0, 0.30),
		"SI_Detail": PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true),
		"SI_Screen": PS2MaterialLib.make_material(Color(0.35, 0.35, 0.35), null, Vector2.ONE, Color.WHITE, 1.05, st_tint, false, 1.0),
	}

	if not block_design.is_empty():
		canopy_mat.resource_name = "TNG_Glass"   # ShipWindows turns outer glass into live views by this name
		_glb_root = _add_block_interior(block_design, {"neon_core": _warp_core_mat, "pr_glass": canopy_mat})
		return
	_style_and_collide_recursive(_glb_root, mat_map)


## Builds the block-kit decks (with collision) and flushes them now, so the zone is whole before the windows and
## the player arrive. Reserved paints get the scene's own materials: the pulsing reactor plasma, the window glass.
## Instances the v4 room glbs into the Trek frame. Lit surfaces get the vertex-lit shader, glows go unshaded, glass
## keeps TNG_Glass for ShipWindows, and "-colonly" meshes came in as static bodies. Each room's runtime lights (for
## the player and crew; the room itself is baked) and its station join the meta before they are built.
func _add_v4_rooms() -> void:
	if not USE_V4_ROOMS or _meta.is_empty() or not _meta.has("v4_rooms"):
		return
	for meta_path in V4_ROOM_METAS:
		if not FileAccess.file_exists(meta_path):
			continue
		var rm: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
		if not (rm is Dictionary):
			continue
		var room: Dictionary = rm
		var glb_path := String(room.get("glb", ""))
		if not ResourceLoader.exists(glb_path):
			push_warning("v4 room glb missing: %s" % glb_path)
			continue
		var packed := load(glb_path) as PackedScene
		if packed == null:
			continue
		var node := packed.instantiate() as Node3D
		node.name = "V4_" + glb_path.get_file().get_basename()
		add_child(node)
		_style_v4_room(node, float(room.get("light_scale", 3.0)))
		for raw_l in room.get("lights", []):
			var ld: Dictionary = raw_l
			(_meta["lights"] as Array).append({"pos": ld["pos"], "range": ld.get("range", 6.0), "energy": ld.get("energy", 1.0),
				"col": [1.0, 0.80, 0.58]})
		if room.get("station", null) is Dictionary:
			(_meta["stations"] as Array).append(room["station"])
		for raw_d in room.get("doors", []):
			_add_v4_door(node, raw_d as Dictionary)


## A v4 door: TNGSlidingDoor supplies the moving bodies and the opening logic, the room's glb the leaf meshes.
func _add_v4_door(room: Node3D, cfg: Dictionary) -> void:
	var door := TNGSlidingDoor.create(cfg)
	add_child(door)
	var leaves: Array = cfg.get("leaves", [])
	var bodies := door.leaf_bodies()
	for i in mini(leaves.size(), bodies.size()):
		var leaf := room.find_child(String(leaves[i]), true, false) as Node3D
		if leaf == null or bodies[i] == null:
			push_warning("v4 door %s: leaf %s missing" % [cfg.get("label", "?"), leaves[i]])
			continue
		var gt := leaf.global_transform
		leaf.get_parent().remove_child(leaf)
		bodies[i].add_child(leaf)
		leaf.global_transform = gt


func _style_v4_room(node: Node, light_scale: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for si in range(mi.mesh.get_surface_count() if mi.mesh != null else 0):
			var orig := mi.mesh.surface_get_material(si)
			if orig == null:
				continue
			var mname := orig.resource_name
			if mname == "TNG_Glass":
				continue
			var base := orig as BaseMaterial3D
			if mname.begins_with("V4_Dyn_"):
				continue  # moving door leaves and faces into other rooms: lit at runtime as imported
			if mname.begins_with("V4_Glow_") and base != null:
				var glow := StandardMaterial3D.new()
				glow.resource_name = mname
				glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				glow.cull_mode = BaseMaterial3D.CULL_DISABLED  # screens and strips are single faces
				var e := base.emission * minf(base.emission_energy_multiplier, 1.6)
				glow.albedo_color = Color(minf(e.r, 1.0), minf(e.g, 1.0), minf(e.b, 1.0))
				var tex := base.albedo_texture if base.albedo_texture != null else base.emission_texture
				if tex != null:   # screens: their picture, at full brightness
					glow.albedo_texture = tex
					glow.albedo_color = Color(1.0, 1.0, 1.0)
				mi.set_surface_override_material(si, glow)
			elif mname.begins_with("V4_") and base != null:
				var sm := ShaderMaterial.new()
				sm.resource_name = mname
				sm.shader = V4_VERTEX_LIT_SHADER
				sm.set_shader_parameter("albedo_tex", base.albedo_texture)
				sm.set_shader_parameter("light_scale", light_scale)
				mi.set_surface_override_material(si, sm)
	for child in node.get_children():
		_style_v4_room(child, light_scale)


func _add_block_interior(design: Dictionary, overrides: Dictionary) -> Node3D:
	var grid := BlockGrid.new()
	grid.name = "TNG_ShipModel"
	grid.show_markers = false
	grid.material_overrides = overrides
	grid.mesh_cache_ref = _active_block_ref()
	grid.from_dict(design["grid"] as Dictionary)
	grid.flush()
	for mi in grid.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grid)
	return grid


func _style_and_collide_recursive(node: Node, mat_map: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var orig := mi.get_active_material(si)
				var mname := orig.resource_name if orig != null else ""
				if mat_map.has(mname):
					if mname.begins_with("SI_") and orig is BaseMaterial3D:
						var sm := mat_map[mname] as ShaderMaterial
						sm.set_shader_parameter("albedo_tex", (orig as BaseMaterial3D).albedo_texture)
						sm.set_shader_parameter("use_texture", true)
					mi.set_surface_override_material(si, mat_map[mname])
		var n := mi.name
		# v2 visuals carry no collision; the glb brings its own simple *-colonly meshes
		var skip_col := (
			n.begins_with("VIS_")
			or "LCARS" in n
			or "Glow" in n
			or "Runner" in n
			or "Ceil" in n
			or "Rung" in n
			or "Strip" in n
			or "Pillow" in n
			or "PadRim" in n
			or "UnderCabinetLight" in n
			or "BunkReadingLight" in n
			or "Curtain" in n
		)
		if not skip_col:
			mi.create_trimesh_collision()
	for child in node.get_children():
		_style_and_collide_recursive(child, mat_map)


func _build_sliding_doors() -> void:
	if _meta.is_empty():
		return
	var container := Node3D.new()
	container.name = "SlidingDoors"
	add_child(container)
	for raw_d in _meta.get("sliding_doors", []):
		if not (raw_d is Dictionary):
			continue
		container.add_child(TNGSlidingDoor.create(raw_d as Dictionary))


func _build_side_lift_spine_area() -> void:
	var total_h := _deck_height * float(_deck_count) + 0.6
	var boxes: Array = []
	if not _meta.is_empty() and _meta.get("turbolift_boxes", null) is Array:
		boxes.append_array(_meta["turbolift_boxes"] as Array)
		boxes.append_array(_meta.get("ladder_boxes", []) as Array)
	elif not _meta.is_empty() and _meta.get("turbolift_box", null) is Dictionary:
		boxes.append(_meta["turbolift_box"])
	if boxes.is_empty():
		boxes.append({"x_min_m": SPINE_X - 0.8, "x_max_m": SPINE_X + 1.5, "z_min_m": -1.15, "z_max_m": 1.15})
	var i := 0
	for raw in boxes:
		if not (raw is Dictionary):
			continue
		var tb: Dictionary = raw
		var x0 := float(tb["x_min_m"])
		var x1 := float(tb["x_max_m"])
		var z0 := float(tb["z_min_m"])
		var z1 := float(tb["z_max_m"])
		var y0 := float(tb.get("y_min_m", 0.0))
		var y1 := float(tb.get("y_max_m", total_h))
		var lift_area := Area3D.new()
		lift_area.name = "LiftClimbArea%d" % i if i > 0 else "PortSideTurboliftArea"
		lift_area.collision_layer = 0
		lift_area.collision_mask = 2
		lift_area.position = Vector3(0.5 * (x0 + x1), 0.5 * (y0 + y1), 0.5 * (z0 + z1))
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(0.9, x1 - x0 - 0.1), maxf(1.0, y1 - y0), maxf(0.9, z1 - z0 - 0.1))
		cs.shape = box
		lift_area.add_child(cs)
		lift_area.body_entered.connect(func(body: Node3D) -> void:
			if body is PlayerController:
				(body as PlayerController).enter_ladder()
		)
		lift_area.body_exited.connect(func(body: Node3D) -> void:
			if body is PlayerController:
				(body as PlayerController).exit_ladder()
		)
		add_child(lift_area)
		i += 1


## The Trek interior's stern bay holds the Ares shuttle (hull_shuttle.glb, native scale).
func _build_parked_shuttle() -> void:
	var ps: Variant = _meta.get("parked_shuttle", null)
	if not (ps is Dictionary):
		return
	var cfg: Dictionary = ps
	var path := String(cfg.get("glb", ""))
	if path == "" or not ResourceLoader.exists(path):
		push_warning("Parked shuttle model not found: %s" % path)
		return
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var shuttle := packed.instantiate() as Node3D
	shuttle.name = "ParkedShuttle"
	# The modular hulls are authored like hero_ship.glb (+Y nose, -Z dorsal), so turn the nose level first, as
	# HeroShip does, then face it where the meta says. Its belly (model +Z 0.95) then sits 0.95 m under its origin.
	var level := Basis(Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3(0.0, -1.0, 0.0))
	var sc := float(cfg.get("scale", 1.0))
	shuttle.transform = Transform3D(Basis(Vector3.UP, float(cfg.get("rot_y", 0.0))) * level.scaled(Vector3.ONE * sc),
		_v3(cfg.get("pos", null)) + Vector3(0.0, 0.97 * sc, 0.0))
	add_child(shuttle)


## Deck keys follow the names on the walls: with the Trek interior Deck 1 is the top (bridge).
func _level_for_deck_key(n: int) -> int:
	if bool(_meta.get("deck_numbers_from_top", false)):
		return _deck_count + 1 - n
	return n


func _build_cargo_crates() -> void:
	var st_tint := Color(0.16, 0.22, 0.44)
	var crate_tex := PS2MaterialLib.make_crate_texture(Color(0.92, 0.62, 0.22), Color(0.18, 0.22, 0.32))
	var specs := [
		{"item": "Food",      "pos": Vector3(-2.4, 3.8 + 0.63, 2.2), "col": Color(0.32, 0.78, 0.42)},
		{"item": "Textiles",  "pos": Vector3(-1.4, 3.8 + 0.63, 2.2), "col": Color(0.26, 0.76, 0.88)},
		{"item": "Alloys",    "pos": Vector3(-0.2, 3.8 + 0.63, 2.4), "col": Color(0.92, 0.58, 0.18)},
		{"item": "Computers", "pos": Vector3(0.8,  3.8 + 0.63, 2.4), "col": Color(0.22, 0.48, 0.92)},
		{"item": "Luxuries",  "pos": Vector3(1.9,  3.8 + 0.63, 2.2), "col": Color(0.92, 0.40, 0.68)},
		{"item": "Artifacts", "pos": Vector3(2.8,  3.8 + 0.63, 2.2), "col": Color(0.68, 0.42, 0.94)},
	]
	if not _meta.is_empty():
		var co := _v3(_meta.get("cargo_crate_origin", null), Vector3(0.25, 11.25, -3.5))
		var offs := [
			Vector3(-1.1, 0.58, 0.4), Vector3(0.0, 0.58, 0.4), Vector3(1.1, 0.58, 0.4),
			Vector3(-1.1, 0.58, 1.5), Vector3(0.0, 0.58, 1.5), Vector3(1.1, 0.58, 1.5),
		]
		for i in mini(specs.size(), offs.size()):
			specs[i]["pos"] = co + offs[i]
	_cargo_crates.clear()
	for sp in specs:
		var mi := MeshInstance3D.new()
		mi.name = "Crate_" + String(sp["item"])
		var b := BoxMesh.new()
		b.size = Vector3(0.95, 1.15, 0.95)
		mi.mesh = b
		mi.position = sp["pos"]
		mi.material_override = PS2MaterialLib.make_material(sp["col"], crate_tex, Vector2.ONE, Color.BLACK, 0.0, st_tint)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_cargo_crates.append({"item": sp["item"], "node": mi})


func _build_deck_lighting_and_signs() -> void:
	if not _meta.is_empty():
		var wpos := _v3(_meta.get("warp_core_pos", null), Vector3(-1.0, 2.0, -2.0))
		var core_omni := OmniLight3D.new()
		core_omni.name = "WarpCoreLight"
		core_omni.position = wpos
		core_omni.light_color = Color(0.32, 0.88, 1.0)
		core_omni.light_energy = 1.65
		core_omni.omni_range = 13.0
		core_omni.shadow_enabled = false
		add_child(core_omni)
		_warp_light = core_omni

		var idx := 0
		for raw_l in _meta.get("lights", []):
			if not (raw_l is Dictionary):
				continue
			var ld: Dictionary = raw_l
			var omni := OmniLight3D.new()
			omni.name = "DeckLight_%d" % idx
			omni.position = _v3(ld.get("pos", null), Vector3.ZERO)
			if ld.get("col", null) is Array and (ld["col"] as Array).size() >= 3:
				var c_arr: Array = ld["col"]
				omni.light_color = Color(float(c_arr[0]), float(c_arr[1]), float(c_arr[2]))
			else:
				var is_cool := String(ld.get("color", "warm")) == "cool"
				omni.light_color = Color(0.80, 0.92, 1.0) if is_cool else Color(1.0, 0.91, 0.80)
			omni.light_energy = float(ld.get("energy", 1.30))
			omni.omni_range = float(ld.get("range", 18.0))
			omni.shadow_enabled = false
			add_child(omni)
			idx += 1
		return

	var deck_lights := [
		{"name": "WarpCoreLight", "pos": Vector3(0.0, 1.85, 2.4),  "col": Color(0.32, 0.88, 1.0), "energy": 1.65, "range": 11.0},
		{"name": "EngPoolLight",  "pos": Vector3(0.0, 2.8, -1.3),  "col": Color(1.0, 0.92, 0.82), "energy": 1.15, "range": 10.0},
		{"name": "Deck2Light",    "pos": Vector3(0.0, 6.6, 0.0),   "col": Color(1.0, 0.94, 0.84), "energy": 1.25, "range": 12.0},
		{"name": "Deck3Light",    "pos": Vector3(0.0, 10.4, 0.0),  "col": Color(1.0, 0.88, 0.76), "energy": 1.25, "range": 12.0},
		{"name": "Deck4Light",    "pos": Vector3(0.0, 14.2, 0.0),  "col": Color(1.0, 0.90, 0.80), "energy": 1.20, "range": 11.0},
		{"name": "Deck5Light",    "pos": Vector3(0.0, 18.0, 0.0),  "col": Color(1.0, 0.93, 0.86), "energy": 1.35, "range": 12.0},
	]
	for dl in deck_lights:
		var omni := OmniLight3D.new()
		omni.name = String(dl["name"])
		omni.position = dl["pos"]
		omni.light_color = dl["col"]
		omni.light_energy = float(dl["energy"])
		omni.omni_range = float(dl["range"])
		omni.shadow_enabled = false
		add_child(omni)
		if dl["name"] == "WarpCoreLight":
			_warp_light = omni


func _build_bridge_holo_starmap() -> void:
	var st_tint := Color(0.16, 0.22, 0.44)
	var mat_cyan := PS2MaterialLib.make_material(Color(0.28, 0.90, 1.0), null, Vector2.ONE, Color(0.28, 0.90, 1.0), 1.8, st_tint)
	var mat_amber := PS2MaterialLib.make_material(Color(1.0, 0.68, 0.22), null, Vector2.ONE, Color(1.0, 0.68, 0.22), 1.7, st_tint)
	var mat_pink := PS2MaterialLib.make_material(Color(0.95, 0.36, 0.68), null, Vector2.ONE, Color(0.95, 0.36, 0.68), 1.7, st_tint)

	_holo_starmap = Node3D.new()
	_holo_starmap.name = "BridgeHoloStarmap"
	var map_pos := Vector3(0.0, 15.2 + 1.32, -1.48)
	if not _meta.is_empty():
		var ba: Dictionary = _meta.get("bridge_anchor", {})
		map_pos = _v3(ba.get("starmap_pos", null), map_pos)
	_holo_starmap.position = map_pos
	add_child(_holo_starmap)

	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.45
	torus.rings = 18
	torus.ring_segments = 6
	ring.mesh = torus
	ring.material_override = mat_cyan
	ring.rotation.x = 0.22
	_holo_starmap.add_child(ring)

	var star_pts := [
		{"pos": Vector3(0.0, 0.0, 0.0), "mat": mat_amber, "r": 0.075},
		{"pos": Vector3(0.22, 0.06, -0.16), "mat": mat_cyan, "r": 0.038},
		{"pos": Vector3(-0.28, 0.14, 0.12), "mat": mat_pink, "r": 0.042},
		{"pos": Vector3(0.30, -0.06, 0.24), "mat": mat_cyan, "r": 0.036},
		{"pos": Vector3(-0.18, -0.08, -0.28), "mat": mat_amber, "r": 0.036},
	]
	for sp in star_pts:
		var pip := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = float(sp["r"])
		s.height = float(sp["r"]) * 2.0
		s.radial_segments = 8
		s.rings = 4
		pip.mesh = s
		pip.position = sp["pos"]
		pip.material_override = sp["mat"]
		_holo_starmap.add_child(pip)


func _build_interior_halos() -> void:
	var core_halo_pos := Vector3(0.0, 1.85, 2.5)
	if not _meta.is_empty():
		core_halo_pos = _v3(_meta.get("warp_core_pos", null), Vector3(-1.0, 2.5, -2.0))
	var halos: Array[Dictionary] = [
		{"pos": core_halo_pos, "size": 3.4, "color": Color(0.28, 0.90, 1.0, 0.85), "pulse_speed": 2.4, "phase": 0.0},
	]
	GlowHaloLib.build_halos(self, "ShipInteriorHalos", halos)
	# The starmap's glow goes with it when the scanner takes its place
	var map_halo: Array[Dictionary] = [
		{"pos": Vector3.ZERO, "size": 1.8, "color": Color(0.28, 0.90, 1.0, 0.65), "pulse_speed": 1.5, "phase": 0.8},
	]
	GlowHaloLib.build_halos(_holo_starmap, "StarmapHalo", map_halo)


func _register_interactive_consoles() -> void:
	if not _meta.is_empty():
		_stations.clear()
		for raw_s in _meta.get("stations", []):
			if not (raw_s is Dictionary):
				continue
			var sd: Dictionary = raw_s
			var sid := String(sd.get("id", ""))
			_stations.append({
				"id": sid,
				"label": _airlock_prompt_label() if sid == "airlock_exit" else String(sd.get("label", "")),
				"pos": _v3(sd.get("pos", null), Vector3.ZERO),
				"radius": float(sd.get("radius", INTERACT_RADIUS)),
			})
		return

	_stations = [
		{
			"id": "captain_chair",
			"label": "CAPTAIN'S CHAIR\n[E] Take the Helm",
			"pos": Vector3(0.0, 15.5, 0.40),
			"radius": 1.45,
		},
		{
			"id": "eng_pool",
			"label": "ENGINEERING SITUATION TABLE\n[E] Warp Core, Repairs & Outfitting",
			"pos": Vector3(0.0, 1.0, -1.35),
			"radius": 2.8,
		},
		{
			"id": "airlock_exit",
			"label": _airlock_prompt_label(),
			"pos": Vector3(4.8, 3.8 + 1.2, 0.0),
			"radius": 2.8,
		},
		{
			"id": "cargo_trade",
			"label": "CARGO BAY MANIFEST CONSOLE\n[E] Commodities Market & Hold",
			"pos": Vector3(-1.8, 3.8 + 1.0, -2.5),
			"radius": 2.8,
		},
		{
			"id": "lounge_bbs",
			"label": "TEN-FORWARD OPS & BBS TABLE\n[E] Coalition Contracts & Replicator",
			"pos": Vector3(1.35, 7.6 + 1.0, -0.4),
			"radius": 2.8,
		},
		{
			"id": "capt_codex",
			"label": "CAPTAIN'S DESK & SICKBAY LOG\n[E] Ship Log, Crew & DCT Codex",
			"pos": Vector3(1.95, 11.4 + 1.0, -1.85),
			"radius": 2.8,
		},
		{
			"id": "bridge_helm",
			"label": "BRIDGE CONN & OPS CONSOLE\n[E] Star Chart, Course Plotter & Launch",
			"pos": Vector3(0.0, 15.2 + 1.0, -1.48),
			"radius": 3.0,
		},
		{
			"id": "bridge_aft_lcars",
			"label": "BRIDGE MASTER SYSTEMS WALL\n[E] Ship Systems & Hardpoint Outfitting",
			"pos": Vector3(0.0, 15.2 + 1.2, 3.1),
			"radius": 2.6,
		},
	]
	for di in range(1, 6):
		var y_d := float(di - 1) * DECK_HEIGHT
		_stations.append({
			"id": "turbolift",
			"label": "PORT TURBOLIFT & LADDER SPINE (DECK %d)\n[E] Select Deck  |  [1-5] Quick Jump" % di,
			"pos": Vector3(-4.5, y_d + 1.2, 0.0),
			"radius": 2.3,
		})


func _airlock_prompt_label() -> String:
	if _meta.has("stern_ramp"):
		if GameState.ship_location_mode == "IN_SPACE":
			return "STERN RAMP SEALED (IN FLIGHT)\n[E] Return to Orbital Flight"
		return "STERN RAMP // BERTH A-1\n[E] Walk Down to the %s Berth Ring" % GameState.station_name
	if GameState.ship_location_mode == "IN_SPACE":
		return "STARBOARD AIRLOCK SEALED (IN ORBIT)\n[E] Return to Orbital Flight"
	return "STARBOARD AIRLOCK // BERTH A-1\n[E] Step Out to %s Promenade" % GameState.station_name


func _sync_ship_systems() -> void:
	var hr := GameState.hull_ratio()
	var sr := GameState.shield_ratio()
	var health := clampf(minf(hr, sr * 0.6 + 0.4), 0.0, 1.0)
	var col := Color(0.28, 0.88, 1.0)
	if health < 0.35:
		col = Color(1.0, 0.24, 0.16)
	elif health < 0.72:
		col = Color(1.0, 0.64, 0.22)
	if _warp_core_mat != null:
		_warp_core_mat.set_shader_parameter("albedo_color", col)
		_warp_core_mat.set_shader_parameter("emission_color", col)
	if _warp_light != null:
		_warp_light.light_color = col

	for c in _cargo_crates:
		var item_name := String(c["item"])
		var node := c["node"] as Node3D
		if node != null:
			node.visible = int(GameState.cargo.get(item_name, 0)) > 0

	for st in _stations:
		if st["id"] == "airlock_exit":
			st["label"] = _airlock_prompt_label()


func _current_deck_number() -> int:
	var y := to_local(player.global_position).y
	if not _meta.is_empty():
		return clampi(floori((y + 0.3) / _deck_height) + 1, 1, _deck_count)
	if y < 3.2:
		return 1
	if y < 7.0:
		return 2
	if y < 10.8:
		return 3
	if y < 14.6:
		return 4
	return 5


func _current_location_label() -> String:
	var mode_tag := "BERTH A-1" if GameState.ship_location_mode == "DOCKED_STATION" else "ORBIT"
	var d := _current_deck_number()
	if not _meta.is_empty():
		var titles: Dictionary = _meta.get("deck_titles", {})
		var t := String(titles.get(str(d), "DECK %02d" % d))
		return "%s [%s]" % [t, mode_tag]
	match d:
		1:
			return "DECK 1: MAIN ENGINEERING [%s]" % mode_tag
		2:
			return "DECK 2: CARGO & AIRLOCK [%s]" % mode_tag
		3:
			return "DECK 3: TEN-FORWARD LOUNGE [%s]" % mode_tag
		4:
			return "DECK 4: SICKBAY & QUARTERS [%s]" % mode_tag
		_:
			return "DECK 5: COMMAND BRIDGE [%s]" % mode_tag


func _build_hud_ui() -> void:
	var tl_box := VBoxContainer.new()
	tl_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl_box.offset_left = 18
	tl_box.offset_top = 14
	tl_box.add_theme_constant_override("separation", 6)
	tl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(tl_box)

	_loc_card = SpaceUI.TacticalPanel.new(
		SpaceUI.COL_AMBER,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER_HI,
		12,
		6
	)
	var loc_row := HBoxContainer.new()
	loc_row.add_theme_constant_override("separation", 8)
	loc_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_loc = SpaceUI.make_label(13, SpaceUI.COL_TEXT, true)
	loc_row.add_child(_lbl_loc)
	var mode_pill := SpaceUI.make_badge("1.0G", SpaceUI.COL_AMBER, SpaceUI.COL_INK, 10, 6, 1)
	_lbl_mode_pill = mode_pill.get_child(0) as Label
	loc_row.add_child(mode_pill)
	_loc_card.add_content(loc_row)
	tl_box.add_child(_loc_card)

	var stats_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_CYAN,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER,
		12,
		5
	)
	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 10)
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_creds = SpaceUI.make_label(15, SpaceUI.COL_AMBER_HI, true)
	stats_row.add_child(_lbl_creds)
	var div1 := ColorRect.new()
	div1.custom_minimum_size = Vector2(1, 16)
	div1.color = SpaceUI.COL_BORDER_HI
	div1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_child(div1)
	_lbl_cargo = SpaceUI.make_label(12, SpaceUI.COL_TEXT, true)
	stats_row.add_child(_lbl_cargo)
	var div2 := ColorRect.new()
	div2.custom_minimum_size = Vector2(1, 16)
	div2.color = SpaceUI.COL_BORDER_HI
	div2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_child(div2)
	_lbl_jobs = SpaceUI.make_label(12, SpaceUI.COL_CYAN_HI, true)
	stats_row.add_child(_lbl_jobs)
	stats_card.add_content(stats_row)
	tl_box.add_child(stats_card)

	var tr_box := VBoxContainer.new()
	tr_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr_box.offset_right = -18
	tr_box.offset_top = 14
	tr_box.add_theme_constant_override("separation", 6)
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(tr_box)

	var sys_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_CYAN,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER_HI,
		12,
		6,
		"SHIP SYSTEMS"
	)
	var sys_bars := VBoxContainer.new()
	sys_bars.add_theme_constant_override("separation", 3)
	sys_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_hull = SpaceUI.InstrumentBar.new("HULL", 10, SpaceUI.COL_RED, SpaceUI.COL_AMBER, SpaceUI.COL_GREEN)
	_bar_shld = SpaceUI.InstrumentBar.new("SHLD", 10, SpaceUI.COL_RED, SpaceUI.COL_AMBER, SpaceUI.COL_CYAN)
	_bar_fuel = SpaceUI.InstrumentBar.new("FUEL", 10, SpaceUI.COL_RED, SpaceUI.COL_CORAL, SpaceUI.COL_AMBER_HI)
	sys_bars.add_child(_bar_hull)
	sys_bars.add_child(_bar_shld)
	sys_bars.add_child(_bar_fuel)
	sys_card.add_content(sys_bars)
	tr_box.add_child(sys_card)

	var vid_wrap := HBoxContainer.new()
	vid_wrap.alignment = BoxContainer.ALIGNMENT_END
	vid_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vid_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_BORDER_HI,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER,
		10,
		4
	)
	_lbl_video = SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	vid_card.add_content(_lbl_video)
	vid_wrap.add_child(vid_card)
	tr_box.add_child(vid_wrap)

	var bc_center := CenterContainer.new()
	bc_center.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc_center.offset_bottom = -22
	bc_center.offset_top = -68
	bc_center.offset_left = -280
	bc_center.offset_right = 280
	bc_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bc_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(bc_center)

	_prompt_card = SpaceUI.TacticalPanel.new(
		SpaceUI.COL_GREEN,
		SpaceUI.COL_BG_DARK,
		SpaceUI.COL_GREEN,
		14,
		6
	)
	_prompt_card.visible = false
	var p_row := HBoxContainer.new()
	p_row.add_theme_constant_override("separation", 8)
	p_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var key_pill := SpaceUI.make_badge("E", SpaceUI.COL_AMBER, SpaceUI.COL_INK, 12, 8, 2)
	_lbl_prompt_key = key_pill.get_child(0) as Label
	p_row.add_child(key_pill)
	_lbl_prompt_text = SpaceUI.make_label(13, SpaceUI.COL_TEXT, true)
	p_row.add_child(_lbl_prompt_text)
	_prompt_card.add_content(p_row)
	bc_center.add_child(_prompt_card)

	var bl_card := SpaceUI.TacticalPanel.new(
		SpaceUI.COL_SILVER,
		SpaceUI.COL_BG_HUD,
		SpaceUI.COL_BORDER,
		10,
		4
	)
	bl_card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bl_card.offset_left = 18
	bl_card.offset_bottom = -14
	var lbl_ctrl := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	var deck_hint := "1-9 / [/] DECKS" if not _meta.is_empty() else "1-5 DECK JUMP"
	lbl_ctrl.text = "WASD MOVE · SPACE/C TURBOLIFT · %s · G ZERO-G · E CONSOLE · F2 EXIT/ORBIT · F3 VIDEO" % deck_hint
	bl_card.add_content(lbl_ctrl)
	canvas.add_child(bl_card)


func _build_terminal_ui() -> void:
	_terminal_backdrop = ColorRect.new()
	_terminal_backdrop.visible = false
	_terminal_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_terminal_backdrop.color = Color(0.02, 0.03, 0.06, 0.62)
	_terminal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.add_child(_terminal_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_terminal_backdrop.add_child(center)

	_terminal_shell = SpaceUI.TerminalShell.new()
	center.add_child(_terminal_shell)

	var close_btn := Button.new()
	close_btn.text = "CLOSE TERMINAL [ESC / E]"
	SpaceUI.style_button(close_btn, SpaceUI.COL_RED, true)
	close_btn.pressed.connect(_close_terminal)
	_terminal_shell.footer_box.add_child(close_btn)


func _open_terminal(station_id: String) -> void:
	if station_id == "airlock_exit":
		_exit_ship_via_airlock()
		return
	if station_id == "captain_chair":
		_launch_or_pilot_space()
		return
	_active_terminal_id = station_id
	_terminal_backdrop.visible = true
	player.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh_terminal()


func _close_terminal() -> void:
	_active_terminal_id = ""
	_terminal_backdrop.visible = false
	player.set_physics_process(true)
	_sync_ship_systems()


func _exit_ship_via_airlock() -> void:
	if GameState.ship_location_mode == "IN_SPACE":
		transition_requested.emit("flight", 0)
	else:
		transition_requested.emit("promenade", 0)


func _launch_or_pilot_space() -> void:
	if _active_terminal_id != "":
		_close_terminal()
	if GameState.ship_location_mode == "DOCKED_STATION":
		transition_requested.emit("launch", 0)
	else:
		transition_requested.emit("flight", 0)


func _add_repair_and_outfitting_controls(list: VBoxContainer) -> void:
	var hull_cost := (GameState.hull_max - GameState.hull_hp) * 4
	var hull_btn := Button.new()
	hull_btn.text = "REPAIR HULL INTEGRITY TO 100%%  (%d CR)" % hull_cost
	hull_btn.disabled = GameState.hull_hp >= GameState.hull_max or GameState.credits < hull_cost
	SpaceUI.style_button(hull_btn, SpaceUI.COL_CORAL)
	hull_btn.pressed.connect(func() -> void:
		GameState.credits -= hull_cost
		GameState.hull_hp = GameState.hull_max
		_sync_ship_systems()
		_refresh_terminal()
	)
	list.add_child(hull_btn)

	var shield_cost := (GameState.shield_max - GameState.shield_hp) * 2
	var shield_btn := Button.new()
	shield_btn.text = "RECHARGE DEFLECTOR SHIELDS TO 100%%  (%d CR)" % shield_cost
	shield_btn.disabled = GameState.shield_hp >= GameState.shield_max or GameState.credits < shield_cost
	SpaceUI.style_button(shield_btn, SpaceUI.COL_CYAN)
	shield_btn.pressed.connect(func() -> void:
		GameState.credits -= shield_cost
		GameState.shield_hp = GameState.shield_max
		_sync_ship_systems()
		_refresh_terminal()
	)
	list.add_child(shield_btn)

	var fuel_cost := (100 - GameState.fuel_pct) * 2
	var fuel_btn := Button.new()
	fuel_btn.text = "REPLENISH DEUTERIUM / REACTION MASS TO 100%%  (%d CR)" % fuel_cost
	fuel_btn.disabled = GameState.fuel_pct >= 100 or GameState.credits < fuel_cost
	SpaceUI.style_button(fuel_btn, SpaceUI.COL_AMBER)
	fuel_btn.pressed.connect(func() -> void:
		GameState.credits -= fuel_cost
		GameState.fuel_pct = 100
		_refresh_terminal()
	)
	list.add_child(fuel_btn)

	var cur_tl := Economy.tech_level(GameState.current_system)
	var is_docked := GameState.ship_location_mode == "DOCKED_STATION"
	var hdr := SpaceUI.make_label(13, SpaceUI.COL_CYAN_HI, true)
	hdr.text = "CORVETTE HARDPOINT OUTFITTING (STATION TECH LEVEL %d):" % cur_tl if is_docked else "CORVETTE HARDPOINT MANIFEST (DOCK TO INSTALL):"
	list.add_child(hdr)

	for p in GameState.parts:
		var min_tl := int(p.get("min_tech", 1))
		var stocked := is_docked and GameState.is_part_available_here(p)
		var owned := bool(p["owned"])

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var tl_col := SpaceUI.COL_CYAN if stocked else SpaceUI.COL_BORDER
		var tl_fg := SpaceUI.COL_INK if stocked else SpaceUI.COL_CORAL
		var tl_badge := SpaceUI.make_badge("TL %d" % min_tl, tl_col, tl_fg, 10)
		tl_badge.custom_minimum_size = Vector2(52, 0)
		row.add_child(tl_badge)

		var lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT if (owned or stocked) else SpaceUI.COL_TEXT_DIM)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "%s  (%d CR)" % [p["name"], p["cost"]]
		row.add_child(lbl)

		var btn := Button.new()
		if owned:
			btn.text = "INSTALLED"
		elif not is_docked:
			btn.text = "DOCK REQ"
		elif not stocked:
			btn.text = "REQ TL %d" % min_tl
		else:
			btn.text = "INSTALL"
		btn.disabled = owned or (not stocked) or GameState.credits < int(p["cost"])
		SpaceUI.style_button(btn, SpaceUI.COL_CYAN if stocked else SpaceUI.COL_BORDER)
		btn.pressed.connect(func() -> void:
			GameState.credits -= int(p["cost"])
			p["owned"] = true
			if String(p["name"]).begins_with("Cargo"):
				GameState.cargo_cap += 10
			elif String(p["name"]).begins_with("Shield"):
				GameState.shield_max += 40
				GameState.shield_hp = GameState.shield_max
			_sync_ship_systems()
			_refresh_terminal()
		)
		row.add_child(btn)
		list.add_child(row)


func _refresh_terminal() -> void:
	var list := _terminal_shell.content_box
	for c in list.get_children():
		c.queue_free()

	var loc_state := ("DOCKED @ " + GameState.station_name.to_upper()) if GameState.ship_location_mode == "DOCKED_STATION" else "IN ORBITAL FLIGHT"
	_terminal_shell.status_label.text = "%s  |  CR %s  |  CARGO %d/%dt  |  HULL %d/%d  |  SHLD %d/%d  |  FUEL %d%%" % [
		loc_state,
		SpaceUI.format_int(GameState.credits),
		GameState.total_cargo(),
		GameState.cargo_cap,
		GameState.hull_hp,
		GameState.hull_max,
		GameState.shield_hp,
		GameState.shield_max,
		GameState.fuel_pct,
	]

	match _active_terminal_id:
		"eng_pool", "bridge_aft_lcars":
			_terminal_shell.set_theme_accent(SpaceUI.COL_CYAN, "ENG-01")
			_terminal_shell.title_label.text = "MAIN ENGINEERING // WARP CORE & OUTFITTING"
			_add_repair_and_outfitting_controls(list)

		"cargo_trade":
			_terminal_shell.set_theme_accent(SpaceUI.COL_GREEN, "TRD-02")
			_terminal_shell.title_label.text = "DECK 2 // CARGO MANIFEST & COMMODITIES LINK"
			var is_docked := GameState.ship_location_mode == "DOCKED_STATION"
			TradeTerminalUI.build_market(list, is_docked, func() -> void:
				_sync_ship_systems()
				_refresh_terminal()
			)

		"lounge_bbs":
			_terminal_shell.set_theme_accent(SpaceUI.COL_AMBER, "OPS-03")
			_terminal_shell.title_label.text = "DECK 3 // TEN-FORWARD SUBSPACE BBS & CONTRACTS"
			TradeTerminalUI.build_contracts(list, func() -> void:
				_sync_ship_systems()
				_refresh_terminal()
			)

		"capt_codex":
			var codex_deck := _current_deck_number()
			_terminal_shell.set_theme_accent(SpaceUI.COL_SILVER, "LOG-%02d" % codex_deck)
			_terminal_shell.title_label.text = "DECK %d // CAPTAIN'S READY DESK & SYSTEM INTEL" % codex_deck
			TradeTerminalUI.build_system_intel(list)

			var installed_names: Array[String] = []
			for p in GameState.parts:
				if bool(p["owned"]):
					installed_names.append(String(p["name"]))
			var upg_lbl := SpaceUI.make_label(13, SpaceUI.COL_CYAN_HI)
			upg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var default_hull := "Gemini-Class 14-Deck Vertical Corvette" if not _meta.is_empty() else "Stock 5-Deck Coalition Corvette"
			upg_lbl.text = "\nINSTALLED HARDPOINTS: %s" % (", ".join(installed_names) if not installed_names.is_empty() else default_hull)
			list.add_child(upg_lbl)

			var lore_lbl := SpaceUI.make_label(12, SpaceUI.COL_TEXT, false)
			lore_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var ship_desc := ("%d-Deck Gemini-Class Vertical Corvette (%s)" % [_deck_count, String(_meta.get("registry", "CS-04"))]) if not _meta.is_empty() else "5-Deck Coalition Corvette"
			lore_lbl.text = "VESSEL: %s  |  STATUS: %s" % [ship_desc, loc_state]
			list.add_child(lore_lbl)

		"bridge_helm":
			var bdeck := bridge_deck()
			_terminal_shell.set_theme_accent(SpaceUI.COL_AMBER, "NAV-%02d" % bdeck)
			_terminal_shell.title_label.text = "DECK %d // COMMAND BRIDGE CONN & COURSE PLOTTER" % bdeck
			var course_lbl := SpaceUI.make_label(14, SpaceUI.COL_AMBER_HI, true)
			course_lbl.text = "PLOTTED NAVIGATION COURSE: %s" % GameState.selected_star
			list.add_child(course_lbl)

			for sr in GameState.star_routes:
				var route_btn := Button.new()
				var selected := sr == GameState.selected_star
				route_btn.text = ("[LOCKED] " + sr) if selected else sr
				SpaceUI.style_button(route_btn, SpaceUI.COL_CYAN, selected)
				route_btn.pressed.connect(func() -> void:
					GameState.selected_star = sr
					_refresh_terminal()
				)
				list.add_child(route_btn)

			var launch_btn := Button.new()
			if GameState.ship_location_mode == "DOCKED_STATION":
				launch_btn.text = "ENGAGE IMPULSE DRIVE — UNDOCK FROM BERTH A-1 TO SPACE"
			else:
				launch_btn.text = "TAKE THE CONN — RETURN TO ORBITAL HELM VIEW"
			SpaceUI.style_button(launch_btn, SpaceUI.COL_GREEN, true)
			launch_btn.pressed.connect(_launch_or_pilot_space)
			list.add_child(launch_btn)

			if GameState.ship_location_mode == "DOCKED_STATION":
				var prom_btn := Button.new()
				prom_btn.text = "DISEMBARK VIA STARBOARD AIRLOCK -> %s PROMENADE" % GameState.station_name.to_upper()
				SpaceUI.style_button(prom_btn, SpaceUI.COL_CORAL)
				prom_btn.pressed.connect(func() -> void:
					_close_terminal()
					_exit_ship_via_airlock()
				)
				list.add_child(prom_btn)

		"turbolift":
			_terminal_shell.set_theme_accent(SpaceUI.COL_AMBER, "LFT-00")
			_terminal_shell.title_label.text = "PORT TURBOLIFT SPINE // DECK DIRECTORY"
			var cur_d := _current_deck_number()
			if not _meta.is_empty():
				var titles: Dictionary = _meta.get("deck_titles", {})
				var grid_ui := GridContainer.new()
				grid_ui.columns = 2
				grid_ui.add_theme_constant_override("h_separation", 8)
				grid_ui.add_theme_constant_override("v_separation", 6)
				# Order top-down in two columns: left = Decks 14..8, right = Decks 7..1
				var half := ceili(float(_deck_count) / 2.0)
				for r in range(half):
					for c in range(2):
						var dnum := _deck_count - r - (c * half)
						if dnum < 1:
							grid_ui.add_child(Control.new())
							continue
						var dtxt := String(titles.get(str(dnum), "DECK %02d" % dnum))
						var btn := Button.new()
						btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
						btn.text = ("[HERE] " + dtxt) if dnum == cur_d else dtxt
						SpaceUI.style_button(btn, SpaceUI.COL_AMBER if dnum == cur_d else SpaceUI.COL_CYAN, dnum == cur_d)
						var target_d := dnum
						btn.pressed.connect(func() -> void:
							_close_terminal()
							_spawn_player_at_deck(target_d)
						)
						grid_ui.add_child(btn)
				list.add_child(grid_ui)
			else:
				var deck_titles := [
					[1, "DECK 1 // MAIN ENGINEERING & WARP CORE"],
					[2, "DECK 2 // CARGO HOLD & STARBOARD AIRLOCK"],
					[3, "DECK 3 // TEN-FORWARD LOUNGE & SUBSPACE BBS"],
					[4, "DECK 4 // SICKBAY & CAPTAIN'S STATEROOM"],
					[5, "DECK 5 // COMMAND BRIDGE & HELM CONN"],
				]
				for dt in deck_titles:
					var dnum: int = int(dt[0])
					var dtxt: String = String(dt[1])
					var btn := Button.new()
					btn.text = ("[CURRENT] " + dtxt) if dnum == cur_d else dtxt
					SpaceUI.style_button(btn, SpaceUI.COL_AMBER if dnum == cur_d else SpaceUI.COL_CYAN, dnum == cur_d)
					btn.pressed.connect(func() -> void:
						_close_terminal()
						_spawn_player_at_deck(dnum)
					)
					list.add_child(btn)


func _unhandled_input(event: InputEvent) -> void:
	if player == null:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if _active_terminal_id != "":
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_E:
			_close_terminal()
		return

	match event.keycode:
		KEY_E:
			if not _nearby_station.is_empty():
				get_viewport().set_input_as_handled()
				_open_terminal(String(_nearby_station["id"]))
		KEY_G:
			player.set_zero_g(not player.zero_g_active)
		KEY_1:
			_spawn_player_at_deck(_level_for_deck_key(1))
		KEY_2:
			_spawn_player_at_deck(_level_for_deck_key(2))
		KEY_3:
			_spawn_player_at_deck(_level_for_deck_key(3))
		KEY_4:
			_spawn_player_at_deck(_level_for_deck_key(4))
		KEY_5:
			_spawn_player_at_deck(_level_for_deck_key(5))
		KEY_6:
			if _deck_count >= 6:
				_spawn_player_at_deck(_level_for_deck_key(6))
		KEY_7:
			if _deck_count >= 7:
				_spawn_player_at_deck(_level_for_deck_key(7))
		KEY_8:
			if _deck_count >= 8:
				_spawn_player_at_deck(_level_for_deck_key(8))
		KEY_9:
			if _deck_count >= 9:
				_spawn_player_at_deck(_level_for_deck_key(9))
		KEY_BRACKETRIGHT:
			_spawn_player_at_deck(mini(_deck_count, _current_deck_number() + 1))
		KEY_BRACKETLEFT:
			_spawn_player_at_deck(maxi(1, _current_deck_number() - 1))
		KEY_F2:
			_exit_ship_via_airlock()
		KEY_F3:
			if ps2_post != null:
				ps2_post.cycle_preset()


func _process(delta: float) -> void:
	_pulse_time += delta
	if _holo_starmap != null:
		_holo_starmap.rotate_y(delta * 0.48)
	if _warp_core_mat != null:
		var pulse := 1.85 + 0.55 * sin(_pulse_time * 3.4)
		_warp_core_mat.set_shader_parameter("emission_energy", pulse)
	if player == null or _seated:
		return

	_nearby_station = {}
	var best_dist := INF
	for s in _stations:
		var pos: Vector3 = s["pos"]
		var max_r: float = float(s.get("radius", INTERACT_RADIUS))
		var d := to_local(player.global_position).distance_to(pos)
		if d <= max_r and d < best_dist:
			best_dist = d
			_nearby_station = s

	if _lbl_loc != null:
		_lbl_loc.text = _current_location_label()
		_lbl_mode_pill.text = "TURBOLIFT" if player.ladder_count > 0 else ("ZERO-G" if player.zero_g_active else "1.0G")
		_lbl_creds.text = "%s CR" % SpaceUI.format_int(GameState.credits)
		_lbl_cargo.text = "CARGO %d/%dT" % [GameState.total_cargo(), GameState.cargo_cap]
		_lbl_jobs.text = "JOBS %d" % GameState.active_mission_count()
		_bar_hull.set_value(GameState.hull_ratio())
		_bar_shld.set_value(GameState.shield_ratio())
		_bar_fuel.set_value(float(GameState.fuel_pct) / 100.0)
		var res_label := ps2_post.get_preset_label() if ps2_post != null else "Native"
		_lbl_video.text = "VIDEO [F3]: %s" % res_label.to_upper()

	if _prompt_card != null:
		if _nearby_station.is_empty():
			_prompt_card.visible = false
		else:
			_prompt_card.visible = true
			var txt := String(_nearby_station["label"]).replace("[E] ", "").replace("\n", " — ")
			_lbl_prompt_key.text = "E"
			_lbl_prompt_text.text = txt.to_upper()
