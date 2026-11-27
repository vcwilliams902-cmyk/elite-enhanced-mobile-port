class_name ShipCreatorScene
extends Node3D

## Interactive KSP x Starfield "Pacifica Dry Dock // Modular Fabricator".
## Mix-and-match Aztec Hull Classes, stretch hull proportions (Length/Beam/Depth),
## swap Mission Cores, Retractable Alcubierre Drives, and Fleet Liveries, AND
## drag-and-snap fabricated Aztec pods directly onto the hull with Mirror Symmetry!

var _cfg: Dictionary = ShipCreatorCatalog.default_config()
var _ship_pivot: Node3D
var _ship_node: Node3D
var _cam_pivot: Node3D
var _cam: Camera3D

var _auto_spin: bool = true
var _wings_folded: bool = false
var _fold_t: float = 0.0
var _dragging: bool = false
var _orbit_yaw: float = 2.52
var _orbit_pitch: float = -0.38
var _orbit_dist: float = 64.0

# KSP-style surface-attach state
var _active_part_id: String = ""
var _family_filter: String = "all"
var _family_buttons: Dictionary = {}
var _mirror_sym: bool = true
var _place_rot_y: float = 0.0
var _ghost_root: Node3D
var _ghost_main: Node3D
var _ghost_mirror: Node3D
var _ghost_valid: bool = false
var _ghost_local_pos: Vector3 = Vector3.ZERO
var _part_buttons: Dictionary = {}
var _btn_mirror: Button
var _btn_rot: Button

var _lbl_hull: Label
var _lbl_core: Label
var _lbl_drive: Label
var _lbl_livery: Label
var _lbl_len: Label
var _lbl_beam: Label
var _lbl_depth: Label
var _sld_len: HSlider
var _sld_beam: HSlider
var _sld_depth: HSlider
var _lbl_role: Label
var _lbl_desc: Label
var _lbl_stats: Label
var _lbl_cost: Label
var _lbl_credits: Label
var _btn_commission: Button
var _toast_lbl: Label
var _toast_t: float = 0.0

const PICK_LAYER := 1 << 7  # layer 8 dedicated to Dry Dock hull surface raycasting


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var gs := get_node_or_null("/root/GameState")
	if gs != null and gs.get("ship_config") is Dictionary and not (gs.get("ship_config") as Dictionary).is_empty():
		_cfg = (gs.get("ship_config") as Dictionary).duplicate(true)
	if not _cfg.has("hull_scale"):
		_cfg["hull_scale"] = [1.0, 1.0, 1.0]
	if not _cfg.has("attachments"):
		_cfg["attachments"] = []
	_setup_stage()
	_setup_ui()
	_sync_sliders_from_cfg()
	_rebuild_ship()


func _setup_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.05, 0.11)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.66, 0.88)
	env.ambient_light_energy = 0.78
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, 36.0, 0.0)
	sun.light_energy = 1.65
	sun.light_color = Color(1.0, 0.96, 0.88)
	add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(24.0, -145.0, 0.0)
	rim.light_energy = 0.55
	rim.light_color = Color(0.32, 0.78, 1.0)
	add_child(rim)

	# Sleek glowing dry-dock turntable ring underneath the full 360-deg Alcubierre ring
	var dock_ring := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 19.5
	cyl.bottom_radius = 20.0
	cyl.height = 0.35
	cyl.radial_segments = 48
	dock_ring.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.08, 0.14, 0.24)
	mat.emission_enabled = true
	mat.emission = Color(0.14, 0.52, 0.78)
	mat.emission_energy_multiplier = 0.45
	dock_ring.material_override = mat
	dock_ring.position = Vector3(0.0, -14.2, 0.0)
	add_child(dock_ring)

	_ship_pivot = Node3D.new()
	_ship_pivot.name = "ShipTurntable"
	add_child(_ship_pivot)

	_cam_pivot = Node3D.new()
	_cam_pivot.position = Vector3(0.0, 2.0, 0.0)
	add_child(_cam_pivot)

	_cam = Camera3D.new()
	_cam.fov = 44.0
	_cam.far = 400.0
	_cam_pivot.add_child(_cam)
	_cam.current = true
	_update_camera()


func _update_camera() -> void:
	_cam_pivot.rotation = Vector3(_orbit_pitch, _orbit_yaw, 0.0)
	_cam.position = Vector3(0.0, 0.0, _orbit_dist)


func _process(delta: float) -> void:
	if _auto_spin and not _dragging and _active_part_id == "" and _ship_pivot != null:
		_ship_pivot.rotate_y(0.32 * delta)
	var target_fold := 1.0 if _wings_folded else 0.0
	if _ship_node != null and absf(_fold_t - target_fold) > 0.001:
		_fold_t = move_toward(_fold_t, target_fold, delta * 1.1)
		HeroShipBuilder.set_ring_fold(_ship_node, _fold_t)
	if _ship_node != null:
		ShipCreatorCatalog.animate_ship_details(_ship_node, Time.get_ticks_msec() * 0.001, 0.25)
	if _active_part_id != "":
		_update_placement_ghost()
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0 and _toast_lbl != null:
			_toast_lbl.visible = false


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and get_viewport().gui_get_hovered_control() != null:
				return
			if mb.pressed and _active_part_id != "":
				if _ghost_valid:
					_commit_snapped_part()
				return
			_dragging = mb.pressed
			if mb.pressed:
				_auto_spin = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed and get_viewport().gui_get_hovered_control() != null:
				return
			_dragging = mb.pressed
			if mb.pressed:
				_auto_spin = false
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_orbit_dist = clampf(_orbit_dist - 3.5, 22.0, 92.0)
			_update_camera()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_orbit_dist = clampf(_orbit_dist + 3.5, 22.0, 92.0)
			_update_camera()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_orbit_yaw -= mm.relative.x * 0.007
		_orbit_pitch = clampf(_orbit_pitch - mm.relative.y * 0.007, -1.25, 0.85)
		_update_camera()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		match (event as InputEventKey).keycode:
			KEY_SPACE:
				_auto_spin = not _auto_spin
			KEY_F:
				_toggle_wings()
			KEY_X:
				_toggle_mirror()
			KEY_R:
				_rotate_part()
			KEY_Z:
				_undo_last_part()
			KEY_ESCAPE:
				if _active_part_id != "":
					_select_snap_part("")
				else:
					_return_to_station()


func _setup_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# Top title banner
	var title := ShibuyaLcarsUI.make_stroked_label(22, ShibuyaLcarsUI.COL_YELLOW, 3)
	title.text = "PACIFICA DRY DOCK // MODULAR FABRICATOR"
	title.position = Vector2(20, 12)
	layer.add_child(title)

	_lbl_credits = ShibuyaLcarsUI.make_stroked_label(16, ShibuyaLcarsUI.COL_CYAN, 2)
	_lbl_credits.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_lbl_credits.offset_left = -300
	_lbl_credits.offset_right = -20
	_lbl_credits.offset_top = 16
	_lbl_credits.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	layer.add_child(_lbl_credits)

	# Left panel: Hull, Proportions, Core/Drive/Livery, and KSP Snap Parts Tray
	var left_panel := _make_panel(Vector2(16, 54), Vector2(322, 578), ShibuyaLcarsUI.COL_CYAN)
	layer.add_child(left_panel)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left_panel.add_child(lv)

	# Manufacturer / Family filter tabs for browsing all 27 authored ships cleanly
	var fam_row := HBoxContainer.new()
	fam_row.add_theme_constant_override("separation", 4)
	lv.add_child(fam_row)
	for fspec: Array in [["all", "ALL (27)"], ["coalition", "COALITION"], ["seabird", "SEA-BIRD"], ["raptor", "RAPTOR"]]:
		var fid := String(fspec[0])
		var fbtn := Button.new()
		fbtn.text = String(fspec[1])
		fbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ShibuyaLcarsUI.style_lcars_button(fbtn, ShibuyaLcarsUI.COL_YELLOW if fid == "all" else ShibuyaLcarsUI.COL_CYAN)
		fbtn.pressed.connect(func() -> void: _set_family_filter(fid))
		fam_row.add_child(fbtn)
		_family_buttons[fid] = fbtn

	_lbl_hull = _add_selector(lv, "1. HULL PROFILE", func(dir: int) -> void: _cycle_hull(dir))

	# Adjustable Fabricator Hull Sliders (Length / Beam / Depth)
	var s_len := _add_slider(lv, "LENGTH", 0.75, 1.45, 1.0, func(_v: float) -> void: _on_hull_sliders_changed())
	_sld_len = s_len[0]; _lbl_len = s_len[1]
	var s_beam := _add_slider(lv, "BEAM", 0.80, 1.35, 1.0, func(_v: float) -> void: _on_hull_sliders_changed())
	_sld_beam = s_beam[0]; _lbl_beam = s_beam[1]
	var s_dep := _add_slider(lv, "DEPTH", 0.80, 1.30, 1.0, func(_v: float) -> void: _on_hull_sliders_changed())
	_sld_depth = s_dep[0]; _lbl_depth = s_dep[1]

	_lbl_core = _add_selector(lv, "2. MISSION CORE", func(dir: int) -> void: _cycle("core", ShipCreatorCatalog.CORES, dir))
	_lbl_drive = _add_selector(lv, "3. ALCUBIERRE DRIVE", func(dir: int) -> void: _cycle("drive", ShipCreatorCatalog.DRIVES, dir))
	_lbl_livery = _add_selector(lv, "4. FLEET LIVERY", func(dir: int) -> void: _cycle("livery", ShipCreatorCatalog.LIVERIES, dir))

	# 5. KSP-Style Fabricate & Snap Parts Tray
	var tray_hdr := ShibuyaLcarsUI.make_stroked_label(12, ShibuyaLcarsUI.COL_YELLOW, 1)
	tray_hdr.text = "5. SNAP PODS ONTO HULL (CLICK TO PLACE)"
	lv.add_child(tray_hdr)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 5)
	lv.add_child(grid)
	for adef: Dictionary in ShipCreatorCatalog.ATTACHMENTS:
		var aid := String(adef["id"])
		var btn := Button.new()
		btn.text = "+ " + String(adef["name"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ShibuyaLcarsUI.style_lcars_button(btn, ShibuyaLcarsUI.COL_CYAN)
		btn.pressed.connect(func() -> void: _select_snap_part(aid))
		grid.add_child(btn)
		_part_buttons[aid] = btn

	var tool_row := HBoxContainer.new()
	tool_row.add_theme_constant_override("separation", 5)
	lv.add_child(tool_row)

	_btn_mirror = Button.new()
	_btn_mirror.text = "[X] SYM: ON"
	_btn_mirror.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ShibuyaLcarsUI.style_lcars_button(_btn_mirror, ShibuyaLcarsUI.COL_EMERALD)
	_btn_mirror.pressed.connect(_toggle_mirror)
	tool_row.add_child(_btn_mirror)

	_btn_rot = Button.new()
	_btn_rot.text = "[R] 0°"
	ShibuyaLcarsUI.style_lcars_button(_btn_rot, ShibuyaLcarsUI.COL_YELLOW)
	_btn_rot.pressed.connect(_rotate_part)
	tool_row.add_child(_btn_rot)

	var btn_undo := Button.new()
	btn_undo.text = "UNDO"
	ShibuyaLcarsUI.style_lcars_button(btn_undo, ShibuyaLcarsUI.COL_PEACH)
	btn_undo.pressed.connect(_undo_last_part)
	tool_row.add_child(btn_undo)

	var btn_clr := Button.new()
	btn_clr.text = "CLR"
	ShibuyaLcarsUI.style_lcars_button(btn_clr, ShibuyaLcarsUI.COL_PEACH)
	btn_clr.pressed.connect(_clear_parts)
	tool_row.add_child(btn_clr)

	var hint := ShibuyaLcarsUI.make_stroked_label(11, Color(0.75, 0.85, 0.96), 1)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.text = "Right-Drag: Orbit · Scroll: Zoom · [Space] Spin · [Esc] Cancel Pod"
	lv.add_child(hint)

	# Right panel: Live Ship Spec & Commission buttons
	var right_panel := _make_panel(Vector2(-342, 54), Vector2(326, 514), ShibuyaLcarsUI.COL_YELLOW, true)
	layer.add_child(right_panel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 9)
	right_panel.add_child(rv)

	_lbl_role = ShibuyaLcarsUI.make_stroked_label(15, ShibuyaLcarsUI.COL_YELLOW, 2)
	_lbl_role.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_lbl_role)

	_lbl_desc = ShibuyaLcarsUI.make_stroked_label(12, ShibuyaLcarsUI.COL_WHITE, 1)
	_lbl_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_lbl_desc)

	_lbl_stats = ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_CYAN_LIGHT, 2)
	rv.add_child(_lbl_stats)

	_lbl_cost = ShibuyaLcarsUI.make_stroked_label(15, ShibuyaLcarsUI.COL_PEACH, 2)
	rv.add_child(_lbl_cost)

	_btn_commission = Button.new()
	_btn_commission.text = "COMMISSION & FLY SHIP"
	ShibuyaLcarsUI.style_lcars_button(_btn_commission, ShibuyaLcarsUI.COL_EMERALD)
	_btn_commission.pressed.connect(_commission_ship)
	rv.add_child(_btn_commission)

	var btn_fold := Button.new()
	btn_fold.text = "[F] FOLD / UNFOLD TIE-WINGS"
	ShibuyaLcarsUI.style_lcars_button(btn_fold, ShibuyaLcarsUI.COL_YELLOW)
	btn_fold.pressed.connect(_toggle_wings)
	rv.add_child(btn_fold)

	var btn_stock := Button.new()
	btn_stock.text = "RESET TO STOCK HERO CORVETTE"
	ShibuyaLcarsUI.style_lcars_button(btn_stock, ShibuyaLcarsUI.COL_CYAN)
	btn_stock.pressed.connect(_reset_to_stock_hero)
	rv.add_child(btn_stock)

	var btn_free := Button.new()
	btn_free.text = "FREE BLOCK BUILDER (CUSTOM BRICKS)"
	ShibuyaLcarsUI.style_lcars_button(btn_free, ShibuyaLcarsUI.COL_CYAN)
	btn_free.pressed.connect(_open_block_builder)
	rv.add_child(btn_free)

	var btn_back := Button.new()
	btn_back.text = "RETURN TO PACIFICA STATION"
	ShibuyaLcarsUI.style_lcars_button(btn_back, ShibuyaLcarsUI.COL_PEACH)
	btn_back.pressed.connect(_return_to_station)
	rv.add_child(btn_back)

	# Bottom toast
	_toast_lbl = ShibuyaLcarsUI.make_stroked_label(15, ShibuyaLcarsUI.COL_EMERALD, 2)
	_toast_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.offset_top = -44
	_toast_lbl.offset_bottom = -12
	_toast_lbl.visible = false
	layer.add_child(_toast_lbl)


func _make_panel(pos: Vector2, sz: Vector2, accent: Color, anchor_right: bool = false) -> PanelContainer:
	var p := PanelContainer.new()
	if anchor_right:
		p.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		p.offset_left = pos.x
		p.offset_right = pos.x + sz.x
		p.offset_top = pos.y
		p.offset_bottom = pos.y + sz.y
	else:
		p.position = pos
		p.custom_minimum_size = sz
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.08, 0.14, 0.88)
	sb.border_color = accent
	sb.border_width_left = 4
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_right = 8
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", sb)
	return p


func _add_selector(parent: VBoxContainer, heading: String, on_step: Callable) -> Label:
	var hdr := ShibuyaLcarsUI.make_stroked_label(11, ShibuyaLcarsUI.COL_YELLOW, 1)
	hdr.text = heading
	parent.add_child(hdr)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var b_prev := Button.new()
	b_prev.text = " < "
	ShibuyaLcarsUI.style_lcars_button(b_prev, ShibuyaLcarsUI.COL_CYAN)
	b_prev.pressed.connect(func() -> void: on_step.call(-1))
	row.add_child(b_prev)

	var lbl := ShibuyaLcarsUI.make_stroked_label(13, ShibuyaLcarsUI.COL_WHITE, 2)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(lbl)

	var b_next := Button.new()
	b_next.text = " > "
	ShibuyaLcarsUI.style_lcars_button(b_next, ShibuyaLcarsUI.COL_CYAN)
	b_next.pressed.connect(func() -> void: on_step.call(1))
	row.add_child(b_next)
	parent.add_child(row)
	return lbl


func _add_slider(parent: VBoxContainer, title: String, mn: float, mx: float, val: float, on_change: Callable) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lbl := ShibuyaLcarsUI.make_stroked_label(11, ShibuyaLcarsUI.COL_CYAN_LIGHT, 1)
	lbl.custom_minimum_size = Vector2(92, 0)
	lbl.text = "%s %.2fx" % [title, val]
	row.add_child(lbl)

	var sld := HSlider.new()
	sld.min_value = mn
	sld.max_value = mx
	sld.step = 0.05
	sld.value = val
	sld.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sld.value_changed.connect(func(v: float) -> void:
		lbl.text = "%s %.2fx" % [title, v]
		on_change.call(v)
	)
	row.add_child(sld)
	parent.add_child(row)
	return [sld, lbl]


func _sync_sliders_from_cfg() -> void:
	var hs: Array = _cfg.get("hull_scale", [1.0, 1.0, 1.0])
	if hs.size() >= 3:
		_sld_beam.set_value_no_signal(float(hs[0]))
		_sld_len.set_value_no_signal(float(hs[1]))
		_sld_depth.set_value_no_signal(float(hs[2]))
		_lbl_beam.text = "BEAM %.2fx" % float(hs[0])
		_lbl_len.text = "LENGTH %.2fx" % float(hs[1])
		_lbl_depth.text = "DEPTH %.2fx" % float(hs[2])


func _on_hull_sliders_changed() -> void:
	_cfg["hull_scale"] = [_sld_beam.value, _sld_len.value, _sld_depth.value]
	_rebuild_ship()


func _set_family_filter(fid: String) -> void:
	_family_filter = fid
	for k: String in _family_buttons.keys():
		var b: Button = _family_buttons[k]
		ShibuyaLcarsUI.style_lcars_button(b, ShibuyaLcarsUI.COL_YELLOW if k == fid else ShibuyaLcarsUI.COL_CYAN)
	var list := _filtered_hulls()
	if not list.is_empty():
		var cur := String(_cfg.get("hull", "wedge"))
		var found := false
		for h: Dictionary in list:
			if String(h["id"]) == cur:
				found = true
				break
		if not found:
			_cfg["hull"] = String((list[0] as Dictionary)["id"])
			_rebuild_ship()


func _filtered_hulls() -> Array:
	if _family_filter == "all":
		return ShipCreatorCatalog.HULLS
	var out: Array = []
	for h: Dictionary in ShipCreatorCatalog.HULLS:
		if String(h.get("family", "")) == _family_filter:
			out.append(h)
	return out if not out.is_empty() else ShipCreatorCatalog.HULLS


func _cycle_hull(dir: int) -> void:
	_cycle("hull", _filtered_hulls(), dir)


func _cycle(key: String, list: Array, dir: int) -> void:
	var cur := String(_cfg.get(key, ""))
	var idx := 0
	for i in list.size():
		if String((list[i] as Dictionary)["id"]) == cur:
			idx = i
			break
	idx = (idx + dir + list.size()) % list.size()
	_cfg[key] = String((list[idx] as Dictionary)["id"])
	if has_node("/root/Sfx"):
		get_node("/root/Sfx").call("ui", "select")
	_rebuild_ship()


# ==================================================================
# KSP-Style Surface Snap & Hologram Ghost
# ==================================================================

func _select_snap_part(part_id: String) -> void:
	_active_part_id = "" if _active_part_id == part_id else part_id
	for aid: String in _part_buttons.keys():
		var btn: Button = _part_buttons[aid]
		var col := ShibuyaLcarsUI.COL_YELLOW if aid == _active_part_id else ShibuyaLcarsUI.COL_CYAN
		ShibuyaLcarsUI.style_lcars_button(btn, col)
	if _active_part_id != "":
		_auto_spin = false
		_rebuild_ghost()
		var adef := ShipCreatorCatalog.find_by_id(ShipCreatorCatalog.ATTACHMENTS, _active_part_id)
		_toast("SNAP MODE: %s — CLICK HULL TO FABRICATE ([X] SYM · [R] ROT)" % String(adef["name"]))
	else:
		_clear_ghost()


func _clear_ghost() -> void:
	if _ghost_root != null:
		_ghost_root.queue_free()
		_ghost_root = null
		_ghost_main = null
		_ghost_mirror = null
	_ghost_valid = false


func _rebuild_ghost() -> void:
	_clear_ghost()
	if _active_part_id == "" or _ship_node == null:
		return
	var adef := ShipCreatorCatalog.find_by_id(ShipCreatorCatalog.ATTACHMENTS, _active_part_id)
	var apath := ShipCreatorCatalog.MODULAR_DIR + String(adef.get("glb", ""))
	if not ResourceLoader.exists(apath):
		return
	var packed := load(apath) as PackedScene
	if packed == null:
		return
	_ghost_root = Node3D.new()
	_ghost_root.name = "SnapGhost"
	_ship_node.add_child(_ghost_root)

	var holo_mat := StandardMaterial3D.new()
	holo_mat.albedo_color = Color(0.28, 0.92, 1.0, 0.55)
	holo_mat.emission_enabled = true
	holo_mat.emission = Color(0.24, 0.88, 1.0)
	holo_mat.emission_energy_multiplier = 1.4
	holo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_ghost_main = packed.instantiate() as Node3D
	_apply_mat_all(_ghost_main, holo_mat)
	_ghost_root.add_child(_ghost_main)

	_ghost_mirror = packed.instantiate() as Node3D
	_apply_mat_all(_ghost_mirror, holo_mat)
	_ghost_root.add_child(_ghost_mirror)
	_ghost_root.visible = false


func _apply_mat_all(n: Node, mat: Material) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).material_override = mat
	for ch in n.get_children():
		_apply_mat_all(ch, mat)


func _update_placement_ghost() -> void:
	if _ghost_root == null or _ship_node == null or _cam == null:
		return
	if get_viewport().gui_get_hovered_control() != null:
		_ghost_root.visible = false
		_ghost_valid = false
		return
	var mpos := get_viewport().get_mouse_position()
	var from := _cam.project_ray_origin(mpos)
	var to := from + _cam.project_ray_normal(mpos) * 240.0
	var q := PhysicsRayQueryParameters3D.create(from, to, PICK_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		_ghost_root.visible = false
		_ghost_valid = false
		return
	var hit_world: Vector3 = hit["position"]
	var lp := _ship_node.to_local(hit_world)
	lp = Vector3(snappedf(lp.x, 0.5), snappedf(lp.y, 0.5), snappedf(lp.z, 0.5))
	_ghost_local_pos = lp
	_ghost_valid = true
	_ghost_root.visible = true
	_ghost_main.position = lp
	_ghost_main.rotation_degrees = Vector3(0.0, _place_rot_y, 0.0)
	_ghost_mirror.visible = _mirror_sym and absf(lp.x) > 0.35
	_ghost_mirror.position = Vector3(-lp.x, lp.y, lp.z)
	_ghost_mirror.rotation_degrees = Vector3(0.0, -_place_rot_y, 0.0)


func _commit_snapped_part() -> void:
	var atts: Array = _cfg.get("attachments", [])
	atts.append({
		"id": _active_part_id,
		"pos": [_ghost_local_pos.x, _ghost_local_pos.y, _ghost_local_pos.z],
		"rot_y": _place_rot_y,
		"scale": 1.0,
		"mirror": _mirror_sym and absf(_ghost_local_pos.x) > 0.35,
	})
	_cfg["attachments"] = atts
	if has_node("/root/Sfx"):
		get_node("/root/Sfx").call("ui", "clamp", -7.0)
	_rebuild_ship()


func _toggle_mirror() -> void:
	_mirror_sym = not _mirror_sym
	_btn_mirror.text = "[X] SYM: ON" if _mirror_sym else "[X] SYM: OFF"
	ShibuyaLcarsUI.style_lcars_button(_btn_mirror, ShibuyaLcarsUI.COL_EMERALD if _mirror_sym else ShibuyaLcarsUI.COL_PEACH)


func _rotate_part() -> void:
	_place_rot_y = fmod(_place_rot_y + 45.0, 360.0)
	_btn_rot.text = "[R] %d°" % roundi(_place_rot_y)


func _undo_last_part() -> void:
	var atts: Array = _cfg.get("attachments", [])
	if atts.is_empty():
		return
	atts.pop_back()
	_cfg["attachments"] = atts
	_rebuild_ship()
	_toast("REMOVED LAST FABRICATED POD")


func _clear_parts() -> void:
	_cfg["attachments"] = []
	_rebuild_ship()
	_toast("CLEARED ALL SNAPPED PODS")


func _attach_hull_pick_colliders(ship_root: Node3D) -> void:
	var hull_node := ship_root.get_node_or_null("ModularHull")
	if hull_node == null:
		hull_node = ship_root
	for node in hull_node.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var sb := StaticBody3D.new()
		sb.collision_layer = PICK_LAYER
		sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = mi.mesh.create_trimesh_shape()
		sb.add_child(cs)
		mi.add_child(sb)


func _rebuild_ship() -> void:
	_clear_ghost()
	if _ship_node != null:
		_ship_node.queue_free()
	_ship_node = ShipCreatorCatalog.build_ship_node(_cfg)
	# Display nose-forward (-Z) & dorsal-up (+Y) on the dry dock turntable so silhouettes read cleanly!
	_ship_node.rotation_degrees = Vector3(90.0, 180.0, 0.0)
	_ship_pivot.add_child(_ship_node)
	HeroShipBuilder.set_ring_fold(_ship_node, _fold_t)
	_attach_hull_pick_colliders(_ship_node)
	if _active_part_id != "":
		_rebuild_ghost()

	var h := ShipCreatorCatalog.find_by_id(ShipCreatorCatalog.HULLS, String(_cfg["hull"]))
	var c := ShipCreatorCatalog.find_by_id(ShipCreatorCatalog.CORES, String(_cfg["core"]))
	var d := ShipCreatorCatalog.find_by_id(ShipCreatorCatalog.DRIVES, String(_cfg["drive"]))
	var l := ShipCreatorCatalog.find_by_id(ShipCreatorCatalog.LIVERIES, String(_cfg["livery"]))
	var st := ShipCreatorCatalog.compute_stats(_cfg)
	var att_count := (_cfg.get("attachments", []) as Array).size()

	_lbl_hull.text = String(h["name"])
	_lbl_core.text = String(c["name"])
	_lbl_drive.text = String(d["name"])
	_lbl_livery.text = String(l["name"])
	_lbl_role.text = "%s // %s (%s · %s)" % [
		String(h["name"]),
		String(h.get("class", "CORVETTE")),
		String(st["role"]).to_upper(),
		String(h.get("dock", "MAIL-SLOT")),
	]
	_lbl_desc.text = "%s\n%s" % [String(h["desc"]), String(c["desc"])]
	_lbl_stats.text = (
		"HULL INTEGRITY:  %d\n" % int(st["hull"]) +
		"LENGTH:          %d m\n" % int(st.get("length_m", 70)) +
		"SHIELD CAPACITY: %d\n" % int(st["shield"]) +
		"CARGO HOLD:      %dt\n" % int(st["cargo"]) +
		"AGILITY RATING:  x%.2f\n" % float(st["agility"]) +
		"HARDPOINTS:      %d\n" % int(st["hardpoints"]) +
		"DRONE / WINGMEN: %d SLOTS\n" % int(st["drones"]) +
		"SNAPPED PODS:    %d GROUPS" % att_count
	)
	var gs := get_node_or_null("/root/GameState")
	var creds := int(gs.get("credits")) if gs != null else 1000
	_lbl_credits.text = "CREDITS: %s CR" % ShibuyaLcarsUI.format_int(creds)
	_lbl_cost.text = "FABRICATION COST: %s CR" % ShibuyaLcarsUI.format_int(int(st["cost"]))


func _commission_ship() -> void:
	var gs := get_node_or_null("/root/GameState")
	var st := ShipCreatorCatalog.compute_stats(_cfg)
	if gs != null:
		gs.set("ship_config", _cfg.duplicate(true))
		gs.set("hull_max", int(st["hull"]))
		gs.set("hull_hp", int(st["hull"]))
		gs.set("shield_max", int(st["shield"]))
		gs.set("shield_hp", int(st["shield"]))
		gs.set("cargo_cap", int(st["cargo"]))
		SaveGame.save_game(gs)
	if has_node("/root/Sfx"):
		get_node("/root/Sfx").call("ui", "clamp", -6.0)
	_toast("FABRICATED %s — RETURNING TO BERTH A-1" % _lbl_hull.text)
	_return_to_station()


func _open_block_builder() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs != null:
		gs.set("builder_mode", "hero_ship")
		gs.set("builder_return_scene", "res://scenes/SpacePlayground.tscn")
	get_tree().change_scene_to_file("res://scenes/BlockBuilder.tscn")


func _return_to_station() -> void:
	var gs := get_node_or_null("/root/GameState")
	var ret := "res://scenes/SpacePlayground.tscn"
	if gs != null:
		var saved_ret := String(gs.get("builder_return_scene"))
		if saved_ret != "":
			ret = saved_ret
		gs.set("builder_mode", "")
		gs.set("builder_return_scene", "")
		gs.set("spawn_in_promenade", true)
		gs.set("spawn_at_berth", true)
	get_tree().change_scene_to_file(ret)


func _toggle_wings() -> void:
	_wings_folded = not _wings_folded
	if has_node("/root/Sfx"):
		get_node("/root/Sfx").call("ui", "clamp", -8.0)
	_toast("TIE-WING DOCKING STANCE" if _wings_folded else "360° ALCUBIERRE WARP RING")


func _reset_to_stock_hero() -> void:
	_select_snap_part("")
	_cfg = ShipCreatorCatalog.default_config()
	_sync_sliders_from_cfg()
	_rebuild_ship()
	if has_node("/root/Sfx"):
		get_node("/root/Sfx").call("ui", "select")
	_toast("RESTORED STOCK COALITION AZTEC WEDGE — CLICK COMMISSION TO APPLY")


func _toast(msg: String) -> void:
	_toast_lbl.text = msg
	_toast_lbl.visible = true
	_toast_t = 3.0
