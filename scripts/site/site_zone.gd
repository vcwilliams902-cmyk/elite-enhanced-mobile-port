class_name SiteZone
extends Node3D

## Procedural 100% GDScript `.site` zone builder & runtime host (used for the Pacifica Promenade
## concourse and future planetary outposts). Zero Blender required.

signal service_requested(service_id: String)
signal elevator_return_requested()

const SiteFileRef := preload("res://scripts/site/site_file.gd")
const TEX_FLOOR := "res://assets/models/interiors/v4_ten_forward_T_V4_Floorboards.png"
const TEX_WALL := "res://assets/models/interiors/gemini_saucer_3deck_T_PlasterWall.png"
const TEX_TRIM := "res://assets/models/stations/zero_g_dock_ring_Metal_05-256x256.png"
const INTERACT_RADIUS := 3.4

var site_data: Dictionary = {}
var site_env: Environment = null
var player: PlayerController = null
var active: bool = false
var station_title: String = "PACIFICA CONCOURSE"

var terminals: Array[Dictionary] = []
var npcs: Array[Node3D] = []
var _nearby_terminal: Dictionary = {}
var _root_geo: Node3D = null
var _hud_layer: CanvasLayer = null
var _hdr_label: Label = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _spawn_local: Vector3 = Vector3.ZERO
var _spawn_yaw: float = 0.0
var _batch: BoxBatch = null
var _bark_panel: PanelContainer = null
var _bark_label: Label = null
var _bark_t: float = 0.0


func load_site(path: String, p_player: PlayerController, p_title: String = "", use_avatars: bool = true, build_hud: bool = true) -> bool:
	var res := SiteFileRef.load_path(path)
	if not (res["errors"] as Array).is_empty():
		push_error("SiteZone: failed to load %s: %s" % [path, str(res["errors"])])
		return false
	return _apply_loaded_site(res["site"] as Dictionary, p_player, p_title, use_avatars, build_hud)


func load_site_data(raw_data: Dictionary, p_player: PlayerController = null, p_title: String = "", use_avatars: bool = false, build_hud: bool = false) -> bool:
	var res := SiteFileRef.from_dict(raw_data, "")
	if not (res["errors"] as Array).is_empty():
		return false
	return _apply_loaded_site(res["site"] as Dictionary, p_player, p_title, use_avatars, build_hud)


func _apply_loaded_site(loaded_site: Dictionary, p_player: PlayerController, p_title: String, use_avatars: bool, build_hud: bool) -> bool:
	site_data = loaded_site
	player = p_player
	var meta: Dictionary = site_data.get("meta", {})
	station_title = p_title.to_upper() if p_title != "" else String(meta.get("name", "STARPORT CONCOURSE")).to_upper()
	_ensure_env()
	_rebuild_geometry(use_avatars)
	if build_hud and _hud_layer == null:
		_build_hud()
	if _hdr_label != null:
		_hdr_label.text = "CONCOURSE DECK // %s" % station_title
	set_active(false)
	return true


func _ensure_env() -> void:
	if site_env != null:
		return
	site_env = Environment.new()
	site_env.background_mode = Environment.BG_COLOR
	site_env.background_color = Color(0.012, 0.018, 0.035)
	site_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	site_env.ambient_light_color = Color(0.26, 0.32, 0.44)
	site_env.ambient_light_energy = 0.28
	site_env.glow_enabled = true
	site_env.glow_intensity = 0.32
	site_env.glow_bloom = 0.08
	site_env.glow_hdr_threshold = 1.05


func enter_zone() -> void:
	set_active(true)
	if player != null:
		player.cylinder_gravity_enabled = false
		player.custom_up_node = null
		player.set_zero_g(false)
		player.jump_enabled = false
		player.ladder_count = 0
		player.walk_speed = 5.0
		player.sprint_speed = 7.8
		player.velocity = Vector3.ZERO
		player.global_position = to_global(_spawn_local) if is_inside_tree() else _spawn_local
		player.yaw = _spawn_yaw
		player.pitch = 0.0
		player.rotation.y = player.yaw
		if player.head != null:
			player.head.rotation.x = 0.0
		if player.cam != null:
			player.cam.near = 0.14
			player.cam.far = 4000.0
			player.cam.make_current()
	_restore_focus()
	call_deferred("_restore_focus")


func _restore_focus() -> void:
	if not active:
		return
	if is_inside_tree() and get_viewport() != null:
		get_viewport().gui_release_focus()
	if player != null and player.cam != null:
		player.cam.make_current()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_active(on: bool) -> void:
	active = on
	visible = on
	set_physics_process(on)
	set_process_unhandled_input(on)
	if _hud_layer != null:
		_hud_layer.visible = on
	if not on:
		_nearby_terminal = {}


func _physics_process(_delta: float) -> void:
	if _bark_t > 0.0:
		_bark_t -= _delta
		if _bark_t <= 0.0 and _bark_panel != null:
			_bark_panel.visible = false
	if not active or player == null:
		return
	var p_local := to_local(player.global_position) if (is_inside_tree() and player.is_inside_tree()) else player.position
	var best: Dictionary = {}
	var best_d := INTERACT_RADIUS
	for t: Dictionary in terminals:
		var d := p_local.distance_to(t["pos"] as Vector3)
		if d < best_d:
			best_d = d
			best = t
	_nearby_terminal = best
	if _prompt_panel != null and _prompt_label != null:
		if not _nearby_terminal.is_empty():
			_prompt_panel.visible = true
			_prompt_label.text = "[E] %s" % String(_nearby_terminal["label"])
		else:
			_prompt_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_E and not _nearby_terminal.is_empty():
			if _nearby_terminal.has("bark"):
				_show_bark(String(_nearby_terminal["name"]), String(_nearby_terminal["bark"]))
			else:
				activate_terminal(String(_nearby_terminal["id"]))
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if DisplayServer.get_name() != "headless" and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_restore_focus()


func activate_terminal(tid: String) -> void:
	if tid == "elevator_hangar":
		elevator_return_requested.emit()
	else:
		service_requested.emit(tid)


# --- Procedural .site Mesher ------------------------------------------------------------------------------------

func _rebuild_geometry(use_avatars: bool) -> void:
	if _root_geo != null and is_instance_valid(_root_geo):
		remove_child(_root_geo)
		_root_geo.queue_free()
	terminals.clear()
	npcs.clear()

	_root_geo = Node3D.new()
	_root_geo.name = "SiteGeometry"
	add_child(_root_geo)

	var col := StaticBody3D.new()
	col.name = "SiteCollision"
	_root_geo.add_child(col)

	var g: Dictionary = site_data["grid"]
	var cell_m := float(g["cell_m"])
	var floor_h := float(g["floor_height_m"])
	var w := int(g["width_cells"])
	var h := int(g["height_cells"])
	var theme: Dictionary = site_data.get("theme", {})
	_batch = BoxBatch.new()

	var mat_floor := _make_mat(Color.from_string(String(theme.get("floor_color", "#6E5A46")), Color(0.45, 0.36, 0.28)), 0.72, 0.08, TEX_FLOOR, 0.35)
	var mat_obs_floor := _make_mat(Color(0.24, 0.28, 0.34), 0.58, 0.22, TEX_TRIM, 0.35)
	var mat_wall := _make_mat(Color.from_string(String(theme.get("wall_color", "#B8A68E")), Color(0.72, 0.65, 0.56)), 0.78, 0.06, TEX_WALL, 0.28)
	var mat_trim := _make_mat(Color.from_string(String(theme.get("trim_color", "#28303B")), Color(0.18, 0.21, 0.26)), 0.62, 0.32, TEX_TRIM, 0.35)
	var mat_foliage := _make_mat(Color(0.22, 0.52, 0.30), 0.82, 0.02)
	var mat_emit_warm := _make_emit_mat(Color(1.0, 0.88, 0.66), 2.1)
	var mat_emit_cyan := _make_emit_mat(Color(0.28, 0.88, 0.96), 1.9)
	var mat_glass := StandardMaterial3D.new()
	mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_glass.albedo_color = Color(0.55, 0.82, 0.95, 0.07)
	mat_glass.roughness = 0.08

	# 1. Build floor tiles, ceilings, planter pillars, exterior walls, and Observation panoramic windows
	for gy in h:
		for gx in w:
			var ch := SiteFileRef.cell_char(site_data, 0, gx, gy)
			if ch == ".":
				continue
			var cpos := SiteFileRef.cell_to_local(site_data, float(gx), float(gy), 0, 0.0)
			if ch == "#":
				# Warm Coalition planter pillar
				_add_box(_root_geo, col, cpos + Vector3(0.0, 0.45, 0.0), Vector3(cell_m * 0.82, 0.9, cell_m * 0.82), mat_trim, true)
				_add_box(_root_geo, null, cpos + Vector3(0.0, 1.15, 0.0), Vector3(cell_m * 0.62, 0.6, cell_m * 0.62), mat_foliage, false)
				_add_box(_root_geo, null, cpos + Vector3(0.0, 0.92, 0.0), Vector3(cell_m * 0.84, 0.08, cell_m * 0.84), mat_emit_warm, false)
				_add_box(_root_geo, col, cpos + Vector3(0.0, -0.2, 0.0), Vector3(cell_m, 0.4, cell_m), mat_floor, true)
				_add_box(_root_geo, null, cpos + Vector3(0.0, floor_h + 0.15, 0.0), Vector3(cell_m, 0.3, cell_m), mat_trim, false)
				continue

			var fmat := mat_obs_floor if ch == "O" else mat_floor
			_add_box(_root_geo, col, cpos + Vector3(0.0, -0.2, 0.0), Vector3(cell_m, 0.4, cell_m), fmat, true)
			_add_box(_root_geo, null, cpos + Vector3(0.0, floor_h + 0.15, 0.0), Vector3(cell_m, 0.3, cell_m), mat_wall, false)
			if (gx + gy) % 4 == 0:
				_add_box(_root_geo, null, cpos + Vector3(0.0, floor_h - 0.06, 0.0), Vector3(cell_m * 0.72, 0.08, 0.24), mat_emit_warm, false)

			# Exterior perimeter walls (or crystal-clear panoramic viewport on Observation cells)
			for dir_info: Array in [
				[0, -1, Vector3(0.0, 0.0, -cell_m * 0.5), Vector3(cell_m, floor_h, 0.24)],
				[0, 1, Vector3(0.0, 0.0, cell_m * 0.5), Vector3(cell_m, floor_h, 0.24)],
				[-1, 0, Vector3(-cell_m * 0.5, 0.0, 0.0), Vector3(0.24, floor_h, cell_m)],
				[1, 0, Vector3(cell_m * 0.5, 0.0, 0.0), Vector3(0.24, floor_h, cell_m)],
			]:
				var nx := gx + int(dir_info[0])
				var ny := gy + int(dir_info[1])
				if SiteFileRef.cell_char(site_data, 0, nx, ny) != ".":
					continue
				var edge_off: Vector3 = dir_info[2]
				var wall_sz: Vector3 = dir_info[3]
				if ch == "O" and int(dir_info[1]) == -1:
					# Panoramic observation viewport: low sill + top lintel + ultra-clear glass
					var sill_sz := Vector3(wall_sz.x, 0.78, wall_sz.z)
					var top_sz := Vector3(wall_sz.x, 0.65, wall_sz.z)
					_add_box(_root_geo, col, cpos + edge_off + Vector3(0.0, 0.39, 0.0), sill_sz, mat_trim, true)
					_add_box(_root_geo, col, cpos + edge_off + Vector3(0.0, floor_h - 0.325, 0.0), top_sz, mat_trim, true)
					_add_box(_root_geo, col, cpos + edge_off + Vector3(0.0, floor_h * 0.5, 0.0), Vector3(wall_sz.x, floor_h - 1.4, 0.08), mat_glass, true)
				else:
					_add_box(_root_geo, col, cpos + edge_off + Vector3(0.0, floor_h * 0.5, 0.0), wall_sz, mat_wall, true)
					_add_box(_root_geo, null, cpos + edge_off + Vector3(0.0, 0.22, 0.0), Vector3(wall_sz.x * 1.02, 0.44, wall_sz.z * 1.02), mat_trim, false)

	# 2. Panoramic Orbital Vista outside the North Observation Deck (real 2K Earth + atmosphere halo)
	if bool(theme.get("sky_backdrop", false)):
		var earth := MeshInstance3D.new()
		var esph := SphereMesh.new()
		esph.radius = 48.0
		esph.height = 96.0
		esph.radial_segments = 48
		esph.rings = 24
		earth.mesh = esph
		var emat := StandardMaterial3D.new()
		var etex := load("res://assets/textures/planets/2k_earth_daymap.jpg") as Texture2D
		if etex != null:
			emat.albedo_texture = etex
			emat.emission_enabled = true
			emat.emission_texture = etex
			emat.emission = Color(0.88, 0.94, 1.0)
			emat.emission_energy_multiplier = 0.72
		else:
			emat.albedo_color = Color(0.24, 0.54, 0.92)
			emat.emission_enabled = true
			emat.emission = Color(0.24, 0.54, 0.92)
			emat.emission_energy_multiplier = 0.65
		emat.roughness = 0.85
		earth.material_override = emat
		earth.position = Vector3(14.0, -34.0, -95.0)
		earth.rotation_degrees = Vector3(16.0, -42.0, 12.0)
		_root_geo.add_child(earth)

		var atmo := MeshInstance3D.new()
		var asph := SphereMesh.new()
		asph.radius = 49.4
		asph.height = 98.8
		atmo.mesh = asph
		var amat := StandardMaterial3D.new()
		amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		amat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		amat.albedo_color = Color(0.28, 0.68, 1.0, 0.14)
		atmo.material_override = amat
		atmo.position = earth.position
		_root_geo.add_child(atmo)
		_build_starfield()

	# 3. Warm Concourse Lights
	for lpos: Vector3 in [
		Vector3(0.0, floor_h - 0.6, -4.0),
		Vector3(-10.0, floor_h - 0.6, 0.0),
		Vector3(10.0, floor_h - 0.6, 0.0),
		Vector3(0.0, floor_h - 0.6, 6.0),
	]:
		var l := OmniLight3D.new()
		l.position = lpos
		l.light_color = Color(1.0, 0.92, 0.78)
		l.light_energy = 2.0
		l.omni_range = 24.0
		l.shadow_enabled = false
		_root_geo.add_child(l)

	# 4. RoomKey: player spawn, kiosks/elevator, and ambient PSO-style NPCs
	var rk: Dictionary = site_data.get("room_key", {})
	var ps: Dictionary = rk.get("player_spawn", {"x": 7.5, "y": 7.5, "level": 0, "yaw": 0.0})
	_spawn_local = SiteFileRef.cell_to_local(site_data, float(ps.get("x", 7.5)), float(ps.get("y", 7.5)), int(ps.get("level", 0)), 0.12)
	_spawn_yaw = float(ps.get("yaw", 0.0))

	for item: Dictionary in rk.get("interactables", []):
		var ipos := SiteFileRef.cell_to_local(site_data, float(item.get("x", 0.0)), float(item.get("y", 0.0)), 0, 0.0)
		var iyaw := float(item.get("yaw", 0.0))
		var accent := Color.from_string(String(item.get("accent", "#3CE0F0")), SpaceUI.COL_CYAN)
		var title := String(item.get("title", "TERMINAL"))
		var kind := String(item.get("kind", "kiosk"))
		if kind == "elevator":
			_add_box(_root_geo, col, ipos + Vector3(0.0, 2.0, 0.35), Vector3(3.4, 3.8, 0.4), mat_trim, true)
			_add_box(_root_geo, null, ipos + Vector3(0.0, 3.95, 0.05), Vector3(3.2, 0.14, 0.14), mat_emit_cyan, false)
			var elbl := Label3D.new()
			elbl.text = "%s\n[E] TO HANGAR BAY" % title
			elbl.font_size = 38
			elbl.pixel_size = 0.0085
			elbl.modulate = accent
			elbl.position = ipos + Vector3(0.0, 3.45, -0.15)
			elbl.rotation.y = PI
			_root_geo.add_child(elbl)
		else:
			var kh := Node3D.new()
			kh.position = ipos
			kh.rotation.y = iyaw
			_root_geo.add_child(kh)
			_add_box(kh, null, Vector3(0.0, 0.6, 0.0), Vector3(2.0, 1.2, 0.85), mat_trim, false)
			_add_box(kh, null, Vector3(0.0, 1.38, 0.12), Vector3(1.65, 0.65, 0.12), BoxBatch.screen_material(accent, 1.7), false)
			var klbl := Label3D.new()
			klbl.text = title
			klbl.font_size = 36
			klbl.pixel_size = 0.008
			klbl.modulate = accent
			klbl.position = Vector3(0.0, 2.15, 0.15)
			kh.add_child(klbl)
		terminals.append({
			"id": String(item.get("id", "kiosk")),
			"label": String(item.get("label", title)),
			"pos": ipos + Vector3(0.0, 1.0, 0.0),
			"accent": accent,
		})

	if use_avatars:
		for ncfg: Dictionary in rk.get("npcs", []):
			var npos := SiteFileRef.cell_to_local(site_data, float(ncfg.get("x", 5.0)), float(ncfg.get("y", 4.0)), 0, 0.0)
			var npc := ModularNPC.new()
			npc.seed_id = int(ncfg.get("seed", 301))
			npc.archetype = String(ncfg.get("role", "civilian_pro"))
			npc.body_type = String(ncfg.get("gender", "male"))
			npc.initial_anim = "Idle"
			npc.position = npos
			npc.rotation.y = float(ncfg.get("yaw", 0.0))
			_root_geo.add_child(npc)
			npcs.append(npc)
			if ncfg.has("bark"):
				terminals.append({
					"id": "bark_%d" % npcs.size(),
					"label": "SPEAK TO %s" % String(ncfg.get("name", "CREW")).to_upper(),
					"pos": npos + Vector3(0.0, 1.0, 0.0),
					"accent": SpaceUI.COL_CYAN,
					"name": String(ncfg.get("name", "CREW")),
					"bark": String(ncfg["bark"]),
				})
	_flush_batch()


func _add_box(parent: Node3D, col: StaticBody3D, pos: Vector3, sz: Vector3, mat: Material, with_col: bool) -> void:
	# Structural boxes on the zone root are merged into one batched mesh (see _flush_batch); others stay as nodes.
	if parent == _root_geo and _batch != null:
		_batch.add_box(pos, sz, mat, not _is_emissive(mat))
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		mi.position = pos
		mi.material_override = mat
		parent.add_child(mi)
	if with_col and col != null:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		cs.position = pos
		col.add_child(cs)


## Merge the structural boxes gathered this rebuild into one mesh under the zone root.
func _flush_batch() -> void:
	if _batch == null:
		return
	var mi := _batch.build("SiteStructure")
	if mi != null:
		_root_geo.add_child(mi)
	_batch = null


func _is_emissive(mat: Material) -> bool:
	return mat is StandardMaterial3D and (mat as StandardMaterial3D).emission_enabled


## Distant starfield seen through the observation windows: unshaded points on a big sphere.
func _build_starfield() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2121
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_POINTS)
	for i in 420:
		var dir := Vector3(rng.randfn(0.0, 1.0), rng.randfn(0.0, 1.0), rng.randfn(0.0, 1.0)).normalized()
		var b := rng.randf_range(0.35, 1.0)
		st.set_color(Color(b * 0.92, b * 0.96, b))
		st.add_vertex(dir * 380.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.use_point_size = true
	mat.point_size = 2.0
	var mi := MeshInstance3D.new()
	mi.name = "Starfield"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root_geo.add_child(mi)


## Hold-E bark: a short in-world line from a concourse NPC, shown for a few seconds.
func _show_bark(speaker: String, line: String) -> void:
	if _bark_label == null:
		return
	_bark_label.text = "%s:  \"%s\"" % [speaker, line]
	_bark_panel.visible = true
	_bark_t = 4.5


func _make_mat(col: Color, rough: float, metal: float, tex_path: String = "", uv_scale: float = 0.3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if tex_path != "" and ResourceLoader.exists(tex_path):
		var tex := load(tex_path) as Texture2D
		if tex != null:
			m.albedo_texture = tex
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * uv_scale
	return m


func _make_emit_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.3
	return m


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "SiteHUD"
	add_child(_hud_layer)

	var top := PanelContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top.offset_left = 18
	top.offset_top = 14
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = SpaceUI.COL_BG_HUD
	tstyle.border_color = SpaceUI.COL_CYAN
	tstyle.set_border_width_all(2)
	tstyle.border_width_left = 5
	tstyle.set_content_margin_all(8)
	top.add_theme_stylebox_override("panel", tstyle)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(top)

	_hdr_label = SpaceUI.make_label(13, SpaceUI.COL_CYAN_HI, true)
	_hdr_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_hdr_label)

	var bc := CenterContainer.new()
	bc.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc.offset_bottom = -28
	bc.offset_top = -76
	bc.offset_left = -280
	bc.offset_right = 280
	bc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(bc)

	_prompt_panel = PanelContainer.new()
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = SpaceUI.COL_BG_DARK
	pstyle.border_color = SpaceUI.COL_AMBER
	pstyle.set_border_width_all(2)
	pstyle.set_content_margin_all(10)
	_prompt_panel.add_theme_stylebox_override("panel", pstyle)
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.visible = false
	bc.add_child(_prompt_panel)

	_prompt_label = SpaceUI.make_label(14, SpaceUI.COL_TEXT, true)
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_child(_prompt_label)

	var ctrl := SpaceUI.make_label(11, SpaceUI.COL_BODY)
	ctrl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	ctrl.offset_left = 18
	ctrl.offset_bottom = -14
	ctrl.offset_top = -34
	ctrl.text = "WASD WALK · SHIFT SPRINT · E INTERACT · ESC PAUSE"
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(ctrl)

	_bark_panel = PanelContainer.new()
	_bark_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_bark_panel.offset_left = -300
	_bark_panel.offset_right = 300
	_bark_panel.offset_top = 86
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = SpaceUI.COL_BG_DARK
	bstyle.border_color = SpaceUI.COL_CYAN
	bstyle.set_border_width_all(2)
	bstyle.border_width_left = 5
	bstyle.set_content_margin_all(10)
	_bark_panel.add_theme_stylebox_override("panel", bstyle)
	_bark_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bark_panel.visible = false
	_hud_layer.add_child(_bark_panel)
	_bark_label = SpaceUI.make_label(13, SpaceUI.COL_TEXT)
	_bark_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bark_label.custom_minimum_size = Vector2(560, 0)
	_bark_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bark_panel.add_child(_bark_label)
