class_name SystemMapView
extends Control

## Elite Dangerous Universal Cartographics-inspired System Map.
## Supports two modes:
##   - MAP: Horizontal schematic tree of stars, asteroid belts, planets, rings, moons, and stations
##          rendered with real 2K equirectangular textures via a 2D sphere-projection shader.
##   - ORRERY: Interactive 3D orbital view with compressed log-scale orbits and live motion.
##
## Controls:
##   MAP mode:    Drag = Pan, Scroll = Zoom, Click = Select body, C = Fit view
##   ORRERY mode: L-Drag = Orbit, R-Drag = Pan, Scroll = Zoom, Click = Select body, C = Reset
##   Both:        B / Backspace = Back to Galaxy Map, Escape / M = Exit

signal back_to_galaxy
signal closed
signal body_targeted(target_kind: String, target_name: String)

enum ViewMode { SCHEMATIC, ORRERY }
enum SidebarTab { SUMMARY, BODY, STATIONS, ZONES }

const SIDEBAR_W := 326.0
const ED_BG := SpaceUI.COL_BG_DARK
const ED_PANEL := SpaceUI.COL_SURFACE
const ED_ORANGE := SpaceUI.COL_AMBER
const ED_ORANGE_DIM := Color(SpaceUI.COL_AMBER, 0.45)
const ED_ORANGE_HI := SpaceUI.COL_AMBER_HI
const ED_CYAN := SpaceUI.COL_CYAN
const ED_TEXT := SpaceUI.COL_TEXT
const ED_DIM := SpaceUI.COL_TEXT_DIM
const ED_LINE := Color(SpaceUI.COL_BORDER_HI, 0.8)

var system_name: String = "Sol"
var system_def: Dictionary = {}
var system_zones: Array[Dictionary] = []
var view_mode: int = ViewMode.SCHEMATIC
var active_tab: int = SidebarTab.SUMMARY

# Schematic layout nodes: Array of Dictionaries:
# {id, kind, name, data, pos (schematic px), radius, parent_id, tex_rect, has_rings, ring_col, ring_alpha, habitable, is_star}
var _nodes: Array[Dictionary] = []
var _links: Array[Dictionary] = []  # {a: Vector2, b: Vector2, col: Color, width: float}
var _selected_id: String = ""

# Schematic camera state
var _pan := Vector2.ZERO
var _zoom := 1.0
var _press_pos := Vector2.ZERO
var _dragging := false
var _dragged := false
var _pulse_t := 0.0

# Schematic UI layers
var _schematic_root: Control
var _bg_canvas: Control
var _bodies_layer: Control
var _fg_canvas: Control
var _body_shader: Shader
var _tex_cache: Dictionary = {}

# Orrery 3D state
var _orrery_root: Control
var _orrery_vp_container: SubViewportContainer
var _orrery_vp: SubViewport
var _orrery_cam: Camera3D
var _orrery_labels: Control
var _orrery_yaw := -0.55
var _orrery_pitch := 0.62
var _orrery_dist := 34.0
var _orrery_target := Vector3.ZERO
var _orrery_drag_mode := 0
var _orrery_dragged := false
var _orrery_press := Vector2.ZERO
var _orrery_items: Array[Dictionary] = []  # {id, name, kind, node: Node3D, orbit_r, speed, phase, parent_idx, radius}
var _orrery_dirty: bool = true

# Sidebar UI refs
var _clock_lbl: Label
var _balance_lbl: Label
var _tab_btns: Dictionary = {}
var _mode_btns: Dictionary = {}
var _sidebar_content: VBoxContainer
var _lock_btn: Button
var _back_btn: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_body_shader = load("res://shaders/system_map_body.gdshader") as Shader
	_build_ui()
	load_system(system_name)


func load_system(star_name: String) -> void:
	system_name = star_name
	system_def = StarSystems.describe(star_name)
	if system_def.is_empty():
		system_def = StarSystems.describe(StarSystems.HOME)
		system_name = StarSystems.HOME
	system_zones = ResourceZones.zones_for_system(system_def)
	_selected_id = "star_main"
	_build_schematic_layout()
	_rebuild_schematic_sprites()
	_orrery_dirty = true
	if view_mode == ViewMode.ORRERY:
		_rebuild_orrery_scene()
		_orrery_dirty = false
	_fit_schematic_view()
	_update_header()
	_refresh_sidebar()
	if _bg_canvas != null:
		_bg_canvas.queue_redraw()
	if _fg_canvas != null:
		_fg_canvas.queue_redraw()


func _build_ui() -> void:
	# Deep black space backing
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.015, 0.018, 0.025, 0.99)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# --- Right Area: Schematic + Orrery views ---
	var main_area := Control.new()
	main_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_area.offset_left = SIDEBAR_W
	main_area.clip_contents = true
	add_child(main_area)

	# Schematic container
	_schematic_root = Control.new()
	_schematic_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_schematic_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_schematic_root.gui_input.connect(_on_schematic_gui_input)
	main_area.add_child(_schematic_root)

	_bg_canvas = Control.new()
	_bg_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_canvas.draw.connect(_draw_schematic_bg)
	_schematic_root.add_child(_bg_canvas)

	_bodies_layer = Control.new()
	_bodies_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bodies_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_schematic_root.add_child(_bodies_layer)

	_fg_canvas = Control.new()
	_fg_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fg_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fg_canvas.draw.connect(_draw_schematic_fg)
	_schematic_root.add_child(_fg_canvas)

	# Orrery container (3D SubViewport)
	_orrery_root = Control.new()
	_orrery_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_orrery_root.visible = false
	main_area.add_child(_orrery_root)

	_orrery_vp_container = SubViewportContainer.new()
	_orrery_vp_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_orrery_vp_container.stretch = true
	_orrery_vp_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_orrery_vp_container.gui_input.connect(_on_orrery_gui_input)
	_orrery_root.add_child(_orrery_vp_container)

	_orrery_vp = SubViewport.new()
	_orrery_vp.own_world_3d = true
	_orrery_vp.transparent_bg = false
	_orrery_vp.msaa_3d = Viewport.MSAA_DISABLED
	_orrery_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_orrery_vp_container.add_child(_orrery_vp)

	_orrery_labels = Control.new()
	_orrery_labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_orrery_labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_orrery_labels.draw.connect(_draw_orrery_labels)
	_orrery_root.add_child(_orrery_labels)

	# Bottom control hint strip
	var hint := SpaceUI.make_hud_label(11, ED_DIM, true)
	hint.text = "DRAG: PAN / ORBIT   ·   SCROLL: ZOOM   ·   CLICK: SELECT BODY   ·   C: FIT VIEW   ·   B: GALAXY MAP   ·   ESC: EXIT"
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 18
	hint.offset_top = -26
	hint.offset_bottom = -6
	main_area.add_child(hint)

	# --- Left Universal Cartographics Sidebar ---
	_build_sidebar()


func _build_sidebar() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_right = SIDEBAR_W
	var sb := StyleBoxFlat.new()
	sb.bg_color = ED_BG
	sb.border_color = ED_ORANGE_DIM
	sb.border_width_right = 1
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# UC Header row
	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	vbox.add_child(hdr_row)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 0)
	hdr_row.add_child(title_col)

	var uc_top := SpaceUI.make_label(10, ED_DIM, true)
	uc_top.text = "U N I V E R S A L"
	title_col.add_child(uc_top)
	var uc_bot := SpaceUI.make_label(14, ED_TEXT, true)
	uc_bot.text = "CARTOGRAPHICS"
	title_col.add_child(uc_bot)

	var vsep := ColorRect.new()
	vsep.custom_minimum_size = Vector2(1, 28)
	vsep.color = ED_ORANGE
	hdr_row.add_child(vsep)

	_clock_lbl = SpaceUI.make_label(11, ED_ORANGE_HI, true)
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hdr_row.add_child(_clock_lbl)

	# Balance strip
	var bal_row := HBoxContainer.new()
	vbox.add_child(bal_row)
	var bal_k := SpaceUI.make_label(11, ED_DIM, true)
	bal_k.text = "BALANCE"
	bal_k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bal_row.add_child(bal_k)
	_balance_lbl = SpaceUI.make_label(12, ED_TEXT, true)
	_balance_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bal_row.add_child(_balance_lbl)

	vbox.add_child(_make_divider(ED_ORANGE_DIM))

	# 4 ED-style white-block tabs
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 4)
	vbox.add_child(tab_row)
	for pair in [["INFO", SidebarTab.SUMMARY], ["BODY", SidebarTab.BODY], ["PORTS", SidebarTab.STATIONS], ["ZONES", SidebarTab.ZONES]]:
		var btn := Button.new()
		btn.text = String(pair[0])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tab_id := int(pair[1])
		btn.pressed.connect(func() -> void:
			active_tab = tab_id
			_update_tab_styles()
			_refresh_sidebar()
		)
		_tab_btns[tab_id] = btn
		tab_row.add_child(btn)

	vbox.add_child(_make_divider(ED_ORANGE))

	# MAP | ORRERY mode switcher (iconic Image 1 feature)
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	vbox.add_child(mode_row)
	for pair in [["[ MAP ]", ViewMode.SCHEMATIC], ["( ORRERY )", ViewMode.ORRERY]]:
		var mbtn := Button.new()
		mbtn.text = String(pair[0])
		mbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mbtn.custom_minimum_size = Vector2(0, 34)
		var m_id := int(pair[1])
		mbtn.pressed.connect(func() -> void:
			_set_view_mode(m_id)
		)
		_mode_btns[m_id] = mbtn
		mode_row.add_child(mbtn)

	vbox.add_child(_make_divider(ED_ORANGE_DIM))

	# Scrollable body details
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_sidebar_content = VBoxContainer.new()
	_sidebar_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sidebar_content.add_theme_constant_override("separation", 6)
	scroll.add_child(_sidebar_content)

	vbox.add_child(_make_divider(ED_ORANGE_DIM))

	# Action buttons
	_lock_btn = Button.new()
	_lock_btn.text = "LOCK NAV TARGET"
	_style_ed_button(_lock_btn, ED_ORANGE, true)
	_lock_btn.pressed.connect(_on_lock_target_pressed)
	vbox.add_child(_lock_btn)

	_back_btn = Button.new()
	_back_btn.text = "BACK TO GALAXY MAP [B]"
	_style_ed_button(_back_btn, ED_DIM, false)
	_back_btn.pressed.connect(func() -> void: back_to_galaxy.emit())
	vbox.add_child(_back_btn)

	var exit_btn := Button.new()
	exit_btn.text = "EXIT [ESC]"
	_style_ed_button(exit_btn, SpaceUI.COL_RED, false)
	exit_btn.pressed.connect(func() -> void: closed.emit())
	vbox.add_child(exit_btn)

	_update_tab_styles()
	_update_mode_styles()


func _make_divider(col: Color) -> ColorRect:
	var r := ColorRect.new()
	r.custom_minimum_size = Vector2(0, 1)
	r.color = col
	return r


func _style_ed_button(btn: Button, accent: Color, filled: bool) -> void:
	SpaceUI.style_button(btn, accent, filled)
	btn.add_theme_font_size_override("font_size", 12)


func _update_tab_styles() -> void:
	for k in _tab_btns.keys():
		var btn: Button = _tab_btns[k]
		var active := (int(k) == active_tab)
		var sb := StyleBoxFlat.new()
		sb.bg_color = SpaceUI.COL_AMBER if active else SpaceUI.COL_SURFACE
		sb.border_color = Color.WHITE if active else ED_ORANGE_DIM
		sb.set_border_width_all(1)
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_font_size_override("font_size", 11)
		btn.add_theme_color_override("font_color", SpaceUI.COL_INK if active else ED_DIM)
		btn.add_theme_color_override("font_hover_color", SpaceUI.COL_INK if active else ED_TEXT)


func _update_mode_styles() -> void:
	for k in _mode_btns.keys():
		var btn: Button = _mode_btns[k]
		var active := (int(k) == view_mode)
		_style_ed_button(btn, ED_ORANGE if active else ED_DIM, active)


func _set_view_mode(m: int) -> void:
	view_mode = m
	_schematic_root.visible = (view_mode == ViewMode.SCHEMATIC)
	_orrery_root.visible = (view_mode == ViewMode.ORRERY)
	if view_mode == ViewMode.ORRERY and _orrery_dirty:
		_rebuild_orrery_scene()
		_orrery_dirty = false
	sync_viewport_activity(is_visible_in_tree())
	_update_mode_styles()


func sync_viewport_activity(shown: bool) -> void:
	if _orrery_vp != null:
		var on := shown and view_mode == ViewMode.ORRERY and _orrery_root != null and _orrery_root.visible
		_orrery_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED


func release_gpu_resources() -> void:
	if _orrery_vp != null:
		_orrery_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		for c in _orrery_vp.get_children():
			c.queue_free()
	_orrery_items.clear()
	_orrery_cam = null
	_orrery_dirty = true
	if _bodies_layer != null:
		for c in _bodies_layer.get_children():
			c.queue_free()
	_tex_cache.clear()


func _update_header() -> void:
	if _clock_lbl != null:
		var dt := Time.get_time_dict_from_system()
		var day_num := 6 + (GameState.market_day % 24)
		_clock_lbl.text = "%02d:%02d:%02d\n%d MAY 3306" % [int(dt["hour"]), int(dt["minute"]), int(dt["second"]), day_num]
	if _balance_lbl != null:
		_balance_lbl.text = "%d CR" % GameState.credits


# ---------------------------------------------------------------------------
# Schematic Layout Builder (Elite Dangerous horizontal tree)
# ---------------------------------------------------------------------------

func _build_schematic_layout() -> void:
	_nodes.clear()
	_links.clear()
	if system_def.is_empty():
		return

	var main_star: Dictionary = system_def["star"]
	var all_bodies: Array = system_def.get("bodies", [])
	var meta: Dictionary = system_def.get("meta", {})
	var station_host := String(system_def.get("station_host", ""))
	var inhabited := bool(meta.get("inhabited", false))
	var station_name := String(meta.get("station_name", "Orbital Station"))

	# Separate companion stars, primary planets/dwarfs, and moons by parent
	var companions: Array[Dictionary] = []
	var primaries: Array[Dictionary] = []
	var moons_by_parent: Dictionary = {}

	for b: Dictionary in all_bodies:
		if bool(b.get("star", false)):
			companions.append(b)
		elif b.has("parent"):
			var p_name := String(b["parent"])
			if not moons_by_parent.has(p_name):
				moons_by_parent[p_name] = []
			(moons_by_parent[p_name] as Array).append(b)
		elif String(b.get("kind", "")) != "comet":
			primaries.append(b)

	# Sort primaries by orbit_au, moons by orbit_km
	primaries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("orbit_au", 0.0)) < float(b.get("orbit_au", 0.0))
	)
	for p_name in moons_by_parent.keys():
		var arr: Array = moons_by_parent[p_name]
		arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("orbit_km", 0.0)) < float(b.get("orbit_km", 0.0))
		)

	# Collect standalone asteroid belts (belt_rock zones)
	var belts: Array[Dictionary] = []
	for z: Dictionary in system_zones:
		if String(z.get("kind", "")) == "belt_rock":
			belts.append(z)
	belts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("orbit_au", 0.0)) < float(b.get("orbit_au", 0.0))
	)

	# Main star placement at origin (x=0, y=0)
	var main_r := 74.0
	var main_col: Color = main_star.get("color", Color(1.0, 0.85, 0.55))
	var norm_star_col := Color(
		clampf(main_col.r / 1.8, 0.45, 1.0),
		clampf(main_col.g / 1.8, 0.30, 1.0),
		clampf(main_col.b / 1.8, 0.20, 1.0)
	)
	_nodes.append({
		"id": "star_main",
		"kind": "star",
		"name": String(main_star.get("name", system_name)),
		"data": main_star,
		"pos": Vector2(0.0, 0.0),
		"radius": main_r,
		"tex": "2k_sun.jpg",
		"tint": norm_star_col,
		"atmo": Color.BLACK,
		"atmo_strength": 0.0,
		"is_star": true,
		"has_rings": false,
		"habitable": false,
	})

	# Merge planets and asteroid belts along the horizontal primary row ordered by orbit_au
	var row_items: Array[Dictionary] = []
	for b: Dictionary in primaries:
		row_items.append({"item_kind": "body", "au": float(b.get("orbit_au", 0.0)), "data": b})
	for z: Dictionary in belts:
		row_items.append({"item_kind": "belt", "au": float(z.get("orbit_au", 2.5)), "data": z})
	row_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["au"]) < float(b["au"])
	)

	var cursor_x := main_r + 74.0
	var prev_x := main_r * 0.78

	for idx in row_items.size():
		var item: Dictionary = row_items[idx]
		if String(item["item_kind"]) == "belt":
			var z: Dictionary = item["data"]
			var bx := cursor_x
			_links.append({"a": Vector2(prev_x, 0.0), "b": Vector2(bx - 16.0, 0.0), "col": ED_LINE, "width": 1.3})
			_nodes.append({
				"id": "zone_" + String(z.get("id", str(idx))),
				"kind": "belt",
				"name": String(z.get("name", "Asteroid Belt")),
				"short": String(z.get("short", "BELT")),
				"data": z,
				"pos": Vector2(bx, 0.0),
				"radius": 22.0,
				"is_star": false,
				"has_rings": false,
				"habitable": false,
			})
			prev_x = bx + 16.0
			cursor_x = bx + 68.0
		else:
			var b: Dictionary = item["data"]
			var bname := String(b.get("name", "Body"))
			var rad := _schematic_radius(b)
			var has_rings := bool(b.get("rings", false))
			var pad_left := rad * (2.15 if has_rings else 1.25) + 18.0
			var px := cursor_x + pad_left * 0.45
			_links.append({"a": Vector2(prev_x, 0.0), "b": Vector2(px - rad, 0.0), "col": ED_LINE, "width": 1.3})

			var ring_col: Color = b.get("ring_tint", Color(0.86, 0.80, 0.70))
			var ring_alpha := float(b.get("ring_alpha", 0.72))
			var is_hab := bool(b.get("habitable", false)) or bname == "Earth"
			var atmo_col: Color = b.get("atmo", Color(0.32, 0.66, 1.0) if is_hab else Color(0.0, 0.0, 0.0))
			var atmo_str := float(b.get("atmo_strength", 0.65 if is_hab else 0.0))

			var body_id := "body_" + bname
			_nodes.append({
				"id": body_id,
				"kind": String(b.get("kind", "rock")),
				"name": bname,
				"data": b,
				"pos": Vector2(px, 0.0),
				"radius": rad,
				"tex": String(b.get("tex", "2k_mars.jpg")),
				"tint": b.get("tint", Color.WHITE),
				"atmo": atmo_col,
				"atmo_strength": atmo_str,
				"is_star": false,
				"has_rings": has_rings,
				"ring_col": ring_col,
				"ring_alpha": ring_alpha,
				"habitable": is_hab,
			})

			# Orbital station attached above/below host planet (like ED station brackets)
			if inhabited and bname == station_host:
				var st_pos := Vector2(px, -(rad + 46.0))
				_links.append({"a": Vector2(px, -rad), "b": st_pos + Vector2(0, 12.0), "col": ED_CYAN * Color(1, 1, 1, 0.75), "width": 1.2})
				_nodes.append({
					"id": "station_main",
					"kind": "station",
					"name": station_name,
					"data": {
						"name": station_name,
						"host": bname,
						"station_type": String(meta.get("station_type", "orbital")),
						"economy": String(meta.get("economy", "Industrial")),
						"faction": String(meta.get("faction", "UNCLAIMED")),
					},
					"pos": st_pos,
					"radius": 14.0,
					"is_star": false,
					"has_rings": false,
					"habitable": false,
				})

			# Moons hanging vertically downward from parent planet
			var m_list: Array = moons_by_parent.get(bname, [])
			if not m_list.is_empty():
				var my := rad + 48.0
				var prev_my := rad
				for mi in m_list.size():
					var m: Dictionary = m_list[mi]
					var mname := String(m.get("name", "Moon"))
					var mr := _schematic_radius(m)
					_links.append({"a": Vector2(px, prev_my), "b": Vector2(px, my - mr), "col": ED_LINE, "width": 1.1})
					var m_hab := bool(m.get("habitable", false))
					_nodes.append({
						"id": "body_" + mname,
						"kind": "moon",
						"name": mname,
						"parent_name": bname,
						"data": m,
						"pos": Vector2(px, my),
						"radius": mr,
						"tex": String(m.get("tex", "2k_mercury.jpg")),
						"tint": m.get("tint", Color.WHITE),
						"atmo": m.get("atmo", Color(0.32, 0.66, 1.0) if m_hab else Color.BLACK),
						"atmo_strength": float(m.get("atmo_strength", 0.55 if m_hab else 0.0)),
						"is_star": false,
						"has_rings": false,
						"habitable": m_hab,
					})
					prev_my = my + mr
					my += mr * 2.0 + 34.0

			prev_x = px + rad
			cursor_x = px + rad * (2.25 if has_rings else 1.35) + 46.0

	# Companion stars stacked below main star with an ED left-side bracket
	if not companions.is_empty():
		var comp_y := 260.0
		var bracket_x := -(main_r + 36.0)
		_links.append({"a": Vector2(-main_r * 0.78, 0.0), "b": Vector2(bracket_x, 0.0), "col": ED_LINE, "width": 1.4})
		for ci in companions.size():
			var cs: Dictionary = companions[ci]
			var cy := comp_y + float(ci) * 190.0
			var cr := 54.0
			var ccol: Color = cs.get("color", Color(1.0, 0.55, 0.35))
			var norm_c := Color(
				clampf(ccol.r / 1.8, 0.45, 1.0),
				clampf(ccol.g / 1.8, 0.25, 1.0),
				clampf(ccol.b / 1.8, 0.18, 1.0)
			)
			_links.append({"a": Vector2(bracket_x, 0.0 if ci == 0 else cy - 190.0), "b": Vector2(bracket_x, cy), "col": ED_LINE, "width": 1.4})
			_links.append({"a": Vector2(bracket_x, cy), "b": Vector2(-cr * 0.78, cy), "col": ED_LINE, "width": 1.4})
			_nodes.append({
				"id": "star_comp_" + str(ci),
				"kind": "star",
				"name": String(cs.get("name", "Companion")),
				"data": cs,
				"pos": Vector2(0.0, cy),
				"radius": cr,
				"tex": "2k_sun.jpg",
				"tint": norm_c,
				"atmo": Color.BLACK,
				"atmo_strength": 0.0,
				"is_star": true,
				"has_rings": false,
				"habitable": false,
			})


func _schematic_radius(b: Dictionary) -> float:
	var kind := String(b.get("kind", "rock"))
	if kind == "moon":
		var re := float(b.get("radius_e", 0.25))
		return clampf(10.0 + re * 12.0, 9.5, 17.5)
	if kind == "dwarf":
		return 11.5
	var rad_e := float(b.get("radius_e", 1.0))
	if kind == "gas":
		return clampf(26.0 + log(maxf(rad_e, 2.0)) * 9.0, 28.0, 46.0)
	return clampf(13.0 + rad_e * 6.5, 12.0, 23.0)


func _load_planet_tex(rel_path: String) -> Texture2D:
	if _tex_cache.has(rel_path):
		return _tex_cache[rel_path] as Texture2D
	var full := SolarBodies.TEX_DIR + rel_path
	var tex := load(full) as Texture2D
	if tex == null:
		tex = load(SolarBodies.TEX_DIR + "2k_mercury.jpg") as Texture2D
	_tex_cache[rel_path] = tex
	return tex


func _rebuild_schematic_sprites() -> void:
	if _bodies_layer == null:
		return
	for c in _bodies_layer.get_children():
		c.queue_free()
	for i in _nodes.size():
		var nd: Dictionary = _nodes[i]
		var kind := String(nd["kind"])
		if kind == "belt" or kind == "station":
			continue
		var tr := TextureRect.new()
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.texture = _load_planet_tex(String(nd.get("tex", "2k_mercury.jpg")))
		if _body_shader != null:
			var sm := ShaderMaterial.new()
			sm.shader = _body_shader
			sm.set_shader_parameter("tint_color", nd.get("tint", Color.WHITE))
			sm.set_shader_parameter("atmo_color", nd.get("atmo", Color.BLACK))
			sm.set_shader_parameter("atmo_strength", float(nd.get("atmo_strength", 0.0)))
			sm.set_shader_parameter("is_star", 1.0 if bool(nd.get("is_star", false)) else 0.0)
			sm.set_shader_parameter("spin_speed", 0.015 if bool(nd.get("is_star", false)) else 0.032)
			sm.set_shader_parameter("phase_offset", float(i) * 1.17)
			tr.material = sm
		_bodies_layer.add_child(tr)
		nd["tex_rect"] = tr
	_sync_schematic_sprite_transforms()


func _fit_schematic_view() -> void:
	if _nodes.is_empty():
		_pan = Vector2.ZERO
		_zoom = 1.0
		return
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for nd: Dictionary in _nodes:
		var p: Vector2 = nd["pos"]
		var r: float = float(nd["radius"]) * 1.4
		min_p.x = minf(min_p.x, p.x - r)
		min_p.y = minf(min_p.y, p.y - r)
		max_p.x = maxf(max_p.x, p.x + r)
		max_p.y = maxf(max_p.y, p.y + r)
	var span := max_p - min_p
	var area_size := _schematic_root.size if _schematic_root != null and _schematic_root.size.x > 64.0 else Vector2(960.0, 680.0)
	var zx := (area_size.x - 110.0) / maxf(span.x, 120.0)
	var zy := (area_size.y - 130.0) / maxf(span.y, 120.0)
	_zoom = clampf(minf(zx, zy), 0.35, 1.35)
	var center_world := (min_p + max_p) * 0.5
	_pan = area_size * 0.5 - center_world * _zoom
	_sync_schematic_sprite_transforms()


func _world_to_screen(wp: Vector2) -> Vector2:
	return wp * _zoom + _pan


func _sync_schematic_sprite_transforms() -> void:
	for nd: Dictionary in _nodes:
		if not nd.has("tex_rect"):
			continue
		var tr: TextureRect = nd["tex_rect"]
		if not is_instance_valid(tr):
			continue
		var sp := _world_to_screen(nd["pos"] as Vector2)
		var r := float(nd["radius"]) * _zoom
		# Stars draw corona outside the photosphere so their quad is 1.38x larger
		var quad_r := r * (1.38 if bool(nd.get("is_star", false)) else 1.06)
		tr.position = sp - Vector2(quad_r, quad_r)
		tr.size = Vector2(quad_r * 2.0, quad_r * 2.0)


# ---------------------------------------------------------------------------
# Schematic Drawing (Grid, Orbital Lines, Rings, Belts, Arcs, Stations, Reticle)
# ---------------------------------------------------------------------------

func _draw_schematic_bg() -> void:
	var sz := _bg_canvas.size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return

	# Subtle Elite Dangerous dark blueprint grid
	var step := 42.0 * _zoom
	while step < 22.0:
		step *= 2.0
	while step > 84.0:
		step *= 0.5
	var ox := fposmod(_pan.x, step)
	var oy := fposmod(_pan.y, step)
	var minor_col := Color(0.28, 0.36, 0.48, 0.08)
	var major_col := Color(0.38, 0.48, 0.62, 0.14)

	var x := ox
	var ix := 0
	while x < sz.x:
		_bg_canvas.draw_line(Vector2(x, 0), Vector2(x, sz.y), major_col if (ix % 4 == 0) else minor_col, 1.0)
		x += step
		ix += 1
	var y := oy
	var iy := 0
	while y < sz.y:
		_bg_canvas.draw_line(Vector2(0, y), Vector2(sz.x, y), major_col if (iy % 4 == 0) else minor_col, 1.0)
		y += step
		iy += 1

	# Sector / System Banner at top center (matching Image 1's "INNER ORION SPUR")
	var font := ThemeDB.fallback_font
	var banner := "INNER ORION SPUR  //  %s SYSTEM" % String(system_def.get("label", system_name)).to_upper()
	_bg_canvas.draw_string(font, Vector2(sz.x * 0.5 - 160.0, 28.0), banner, HORIZONTAL_ALIGNMENT_CENTER, 320.0, 13, Color(0.75, 0.80, 0.88, 0.55))

	# Connecting orbital tree lines
	for ln: Dictionary in _links:
		var a := _world_to_screen(ln["a"] as Vector2)
		var b := _world_to_screen(ln["b"] as Vector2)
		_bg_canvas.draw_line(a, b, ln["col"] as Color, float(ln["width"]), true)

	# Back half of planetary rings (drawn behind the planet TextureRect)
	for nd: Dictionary in _nodes:
		if bool(nd.get("has_rings", false)):
			var sp := _world_to_screen(nd["pos"] as Vector2)
			var r := float(nd["radius"]) * _zoom
			_draw_planet_ring_half(_bg_canvas, sp, r, nd.get("ring_col", Color(0.86, 0.80, 0.70)), float(nd.get("ring_alpha", 0.72)), true)


func _draw_schematic_fg() -> void:
	var font := ThemeDB.fallback_font
	for nd: Dictionary in _nodes:
		var sp := _world_to_screen(nd["pos"] as Vector2)
		var r := float(nd["radius"]) * _zoom
		var kind := String(nd["kind"])
		var is_sel := (String(nd["id"]) == _selected_id)

		# Front half of planetary rings (drawn in front of the sphere!)
		if bool(nd.get("has_rings", false)):
			_draw_planet_ring_half(_fg_canvas, sp, r, nd.get("ring_col", Color(0.86, 0.80, 0.70)), float(nd.get("ring_alpha", 0.72)), false)

		# Habitable / Landable cyan crescent arc (Image 1 signature detail)
		if bool(nd.get("habitable", false)):
			var arc_r := r + maxf(5.0, 6.0 * _zoom)
			_fg_canvas.draw_arc(sp, arc_r, PI * 0.62, PI * 1.42, 24, ED_CYAN, maxf(1.8, 2.2 * _zoom), true)
			# Small settlement tick on the arc
			var tick_a := PI * 1.02
			var p0 := sp + Vector2(cos(tick_a), sin(tick_a)) * arc_r
			var p1 := sp + Vector2(cos(tick_a), sin(tick_a)) * (arc_r + 5.0 * _zoom)
			_fg_canvas.draw_line(p0, p1, ED_CYAN, 1.6, true)

		# Asteroid belt vertical cluster glyph (Image 1 signature detail)
		if kind == "belt":
			_draw_asteroid_belt_glyph(_fg_canvas, sp, _zoom, is_sel)

		# Orbital Station octagonal Coriolis icon
		if kind == "station":
			_draw_station_glyph(_fg_canvas, sp, maxf(9.0, 12.0 * _zoom), is_sel)

		# Crisp labels for major bodies or selected body
		if is_sel or kind == "star" or kind == "station" or (_zoom >= 0.65 and kind != "moon") or _zoom >= 0.92:
			var lbl := String(nd.get("short", nd["name"]))
			lbl = lbl.to_upper() if kind == "star" else _short_label(lbl)
			var col := ED_ORANGE_HI if is_sel else (ED_CYAN if kind == "station" else Color(0.76, 0.82, 0.90, 0.78))
			var y_off := -(r + 10.0) if kind == "station" else (r + (maxf(10.0, 12.0 * _zoom) + 18.0 if is_sel else 15.0))
			if kind == "belt":
				y_off = 56.0  # below the asteroid glyph (it reaches +46), not across its bottom rocks
			if kind == "moon":
				_fg_canvas.draw_string(font, sp + Vector2(r + 8.0, 4.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
			else:
				_fg_canvas.draw_string(font, sp + Vector2(-70.0, y_off), lbl, HORIZONTAL_ALIGNMENT_CENTER, 140.0, 11 if is_sel else 10, col)

		# Rotating Elite Dangerous segmented circular selection reticle
		if is_sel:
			var rr := r + maxf(10.0, 12.0 * _zoom)
			for seg in 4:
				var a0 := _pulse_t * 0.85 + float(seg) * (PI * 0.5) + 0.16
				var a1 := a0 + (PI * 0.5) - 0.32
				_fg_canvas.draw_arc(sp, rr, a0, a1, 14, ED_ORANGE_HI, 2.0, true)


## Body name without the system's name in front ("Epsilon Eridani C" -> "C"), Elite style; the selected body's
## full name is in the sidebar.
func _short_label(body_name: String) -> String:
	var up := body_name.to_upper()
	for prefix in [StarSystems.system_label(system_name), system_name]:
		var sys_up := String(prefix).to_upper() + " "
		if up.begins_with(sys_up) and up.length() > sys_up.length():
			return up.substr(sys_up.length())
	return up


func _draw_planet_ring_half(canvas: Control, center: Vector2, r: float, col: Color, alpha: float, back_half: bool) -> void:
	var tilt := -0.26
	var ct := cos(tilt)
	var st := sin(tilt)
	var a_start := PI if back_half else 0.0
	var a_end := TAU if back_half else PI
	var segs := 28
	# Draw 3 concentric translucent ring bands for depth
	for band: float in [1.42, 1.72, 2.04]:
		var rx := r * band
		var ry := r * band * 0.28
		var pts := PackedVector2Array()
		for i in range(segs + 1):
			var t := float(i) / float(segs)
			var ang := lerpf(a_start, a_end, t)
			var lx := cos(ang) * rx
			var ly := sin(ang) * ry
			pts.append(center + Vector2(lx * ct - ly * st, lx * st + ly * ct))
		var band_a := alpha * (0.65 if band < 1.8 else 0.38)
		canvas.draw_polyline(pts, Color(col.r, col.g, col.b, band_a), maxf(1.5, r * 0.14), true)


func _draw_asteroid_belt_glyph(canvas: Control, center: Vector2, zoom: float, selected: bool) -> void:
	var col := ED_ORANGE_HI if selected else Color(0.76, 0.72, 0.64, 0.88)
	var offsets := [
		Vector2(0, -44), Vector2(-7, -30), Vector2(6, -18), Vector2(-4, -6),
		Vector2(5, 8), Vector2(-6, 20), Vector2(4, 34), Vector2(-2, 46),
		Vector2(9, -4), Vector2(-9, 10),
	]
	var sizes := [3.2, 4.4, 2.8, 5.0, 3.8, 4.6, 3.0, 2.6, 2.4, 2.5]
	for i in offsets.size():
		var p := center + (offsets[i] as Vector2) * zoom
		var s := float(sizes[i]) * zoom
		var poly := PackedVector2Array([
			p + Vector2(-s, -s * 0.3),
			p + Vector2(-s * 0.2, -s),
			p + Vector2(s * 0.9, -s * 0.5),
			p + Vector2(s * 0.7, s * 0.8),
			p + Vector2(-s * 0.6, s * 0.7),
		])
		canvas.draw_colored_polygon(poly, col)


func _draw_station_glyph(canvas: Control, center: Vector2, r: float, selected: bool) -> void:
	var col := ED_ORANGE_HI if selected else ED_CYAN
	var pts := PackedVector2Array()
	for i in 8:
		var a := TAU * float(i) / 8.0 + PI / 8.0
		pts.append(center + Vector2(cos(a), sin(a)) * r)
	canvas.draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.22))
	pts.append(pts[0])
	canvas.draw_polyline(pts, col, 1.8, true)
	# Docking slot line in the center
	canvas.draw_line(center + Vector2(-r * 0.42, 0), center + Vector2(r * 0.42, 0), col, 1.6, true)


# ---------------------------------------------------------------------------
# 3D Orrery Builder
# ---------------------------------------------------------------------------

func _rebuild_orrery_scene() -> void:
	if _orrery_vp == null:
		return
	for c in _orrery_vp.get_children():
		c.queue_free()
	_orrery_items.clear()

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.014, 0.017, 0.024)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.62, 0.75)
	env.ambient_light_energy = 0.55
	env.glow_enabled = true
	env.glow_intensity = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	_orrery_vp.add_child(we)

	_orrery_cam = Camera3D.new()
	_orrery_cam.fov = 46.0
	_orrery_cam.near = 0.1
	_orrery_cam.far = 300.0
	_orrery_vp.add_child(_orrery_cam)

	var sun_light := OmniLight3D.new()
	sun_light.light_energy = 2.6
	sun_light.omni_range = 160.0
	sun_light.omni_attenuation = 0.25
	_orrery_vp.add_child(sun_light)

	# Orbit lines mesh
	var orbit_im := ImmediateMesh.new()
	var orbit_mi := MeshInstance3D.new()
	orbit_mi.mesh = orbit_im
	var orbit_mat := StandardMaterial3D.new()
	orbit_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	orbit_mat.vertex_color_use_as_albedo = true
	orbit_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	orbit_mi.material_override = orbit_mat
	_orrery_vp.add_child(orbit_mi)

	orbit_im.surface_begin(Mesh.PRIMITIVE_LINES)

	var parent_lookup: Dictionary = {}
	var planet_slot := 0
	for nd: Dictionary in _nodes:
		var kind := String(nd["kind"])
		var id := String(nd["id"])
		var bname := String(nd["name"])
		if kind == "station" or kind == "belt":
			continue

		if kind == "star" and id == "star_main":
			var mesh := SphereMesh.new()
			mesh.radius = 1.65
			mesh.height = 3.30
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_texture = _load_planet_tex("2k_sun.jpg")
			var tc: Color = nd.get("tint", Color(1.0, 0.82, 0.45))
			mat.albedo_color = tc * 1.45
			mesh.material = mat
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			_orrery_vp.add_child(mi)
			_orrery_items.append({"id": id, "name": bname, "kind": kind, "node": mi, "orbit_r": 0.0, "speed": 0.0, "phase": 0.0, "parent_idx": -1, "radius": 1.65})
		elif kind == "moon":
			var p_name := String(nd.get("parent_name", ""))
			if not parent_lookup.has(p_name):
				continue
			var p_idx := int(parent_lookup[p_name])
			var p_rad := float(_orrery_items[p_idx]["radius"])
			var m_orbit := p_rad + 0.85 + float(absi(hash(bname)) % 10) * 0.12
			var mesh := SphereMesh.new()
			mesh.radius = 0.22
			mesh.height = 0.44
			var mat := StandardMaterial3D.new()
			mat.albedo_texture = _load_planet_tex(String(nd.get("tex", "2k_mercury.jpg")))
			mat.albedo_color = nd.get("tint", Color.WHITE)
			mesh.material = mat
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			_orrery_vp.add_child(mi)
			_orrery_items.append({
				"id": id, "name": bname, "kind": kind, "node": mi,
				"orbit_r": m_orbit, "speed": 0.9 + float(absi(hash(bname)) % 5) * 0.2,
				"phase": float(absi(hash(bname)) % 360) * 0.01745,
				"parent_idx": p_idx, "radius": 0.22,
			})
		else:
			planet_slot += 1
			var orbit_r := 3.8 + float(planet_slot) * 2.55
			var rad_3d := 0.95 if kind == "gas" else (1.1 if kind == "star" else 0.52)
			var mesh := SphereMesh.new()
			mesh.radius = rad_3d
			mesh.height = rad_3d * 2.0
			var mat := StandardMaterial3D.new()
			if kind == "star":
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_texture = _load_planet_tex(String(nd.get("tex", "2k_mars.jpg")))
			mat.albedo_color = nd.get("tint", Color.WHITE)
			mesh.material = mat
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			_orrery_vp.add_child(mi)

			if bool(nd.get("has_rings", false)):
				var torus := TorusMesh.new()
				torus.inner_radius = rad_3d * 1.35
				torus.outer_radius = rad_3d * 2.15
				torus.rings = 32
				torus.ring_segments = 6
				var rmat := StandardMaterial3D.new()
				rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				var rc: Color = nd.get("ring_col", Color(0.86, 0.80, 0.70))
				rmat.albedo_color = Color(rc.r, rc.g, rc.b, 0.45)
				torus.material = rmat
				var rmi := MeshInstance3D.new()
				rmi.mesh = torus
				rmi.scale = Vector3(1.0, 0.06, 1.0)
				rmi.rotation_degrees.z = 16.0
				mi.add_child(rmi)

			var b_data: Dictionary = nd["data"]
			var lon := deg_to_rad(float(b_data.get("lon_deg", float(planet_slot) * 57.0)))
			var idx_added := _orrery_items.size()
			parent_lookup[bname] = idx_added
			_orrery_items.append({
				"id": id, "name": bname, "kind": kind, "node": mi,
				"orbit_r": orbit_r, "speed": 0.24 / sqrt(maxf(orbit_r * 0.25, 0.5)),
				"phase": lon, "parent_idx": -1, "radius": rad_3d,
			})

			# Draw elliptical/circular orbit ring
			var segs := 80
			var ocol := ED_ORANGE_DIM if id == _selected_id else Color(0.28, 0.48, 0.72, 0.34)
			for si in segs:
				var a0 := TAU * float(si) / float(segs)
				var a1 := TAU * float(si + 1) / float(segs)
				orbit_im.surface_set_color(ocol)
				orbit_im.surface_add_vertex(Vector3(cos(a0) * orbit_r, 0.0, sin(a0) * orbit_r))
				orbit_im.surface_set_color(ocol)
				orbit_im.surface_add_vertex(Vector3(cos(a1) * orbit_r, 0.0, sin(a1) * orbit_r))

	orbit_im.surface_end()
	_orrery_target = Vector3.ZERO
	_orrery_dist = _orrery_fit_dist()


## Far enough back that the outermost orbit fits the view (the viewport is wide, so width rarely binds).
func _orrery_fit_dist() -> float:
	var max_r := 6.0
	for item: Dictionary in _orrery_items:
		if int(item.get("parent_idx", -1)) < 0:
			max_r = maxf(max_r, float(item["orbit_r"]) + float(item["radius"]))
	var aspect := 1.6
	if _orrery_vp_container != null and _orrery_vp_container.size.y > 1.0:
		aspect = _orrery_vp_container.size.x / _orrery_vp_container.size.y
	var half_v := deg_to_rad(_orrery_cam.fov if _orrery_cam != null else 46.0) * 0.5
	var tan_h := tan(half_v) * aspect
	# Seen from the default pitch the ring is squashed vertically to sin(pitch); keep 12% margin.
	var need_h := max_r / tan_h
	var need_v := max_r * sin(0.62) / tan(half_v) + max_r * cos(0.62) * 0.5
	return clampf(maxf(need_h, need_v) * 1.12 + max_r * 0.35, 14.0, 120.0)


func _draw_orrery_labels() -> void:
	if _orrery_cam == null or not _orrery_root.visible:
		return
	var font := ThemeDB.fallback_font
	for item: Dictionary in _orrery_items:
		var node: Node3D = item["node"]
		if not is_instance_valid(node):
			continue
		var wp := node.global_position
		if _orrery_cam.is_position_behind(wp):
			continue
		var sp := _orrery_cam.unproject_position(wp)
		var is_sel := (String(item["id"]) == _selected_id)
		if String(item["kind"]) == "moon" and not is_sel and _orrery_dist > 28.0:
			continue
		var col := ED_ORANGE_HI if is_sel else Color(0.76, 0.84, 0.94, 0.78)
		# The body's on-screen radius, so the label and ring sit clear of big bodies like the star
		var edge := _orrery_cam.unproject_position(wp + _orrery_cam.global_transform.basis.x * float(item["radius"]))
		var pr := maxf(6.0, sp.distance_to(edge))
		_orrery_labels.draw_string(font, sp + Vector2(pr + 6.0, 4.0), _short_label(String(item["name"])), HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if is_sel else 10, col)
		if is_sel:
			_orrery_labels.draw_arc(sp, pr + 8.0, 0.0, TAU, 32, ED_ORANGE_HI, 1.8, true)


# ---------------------------------------------------------------------------
# Sidebar Info Rendering
# ---------------------------------------------------------------------------

func _find_node(id: String) -> Dictionary:
	for nd: Dictionary in _nodes:
		if String(nd["id"]) == id:
			return nd
	return {}


func _select_node(id: String, switch_to_body_tab: bool = true) -> void:
	_selected_id = id
	if switch_to_body_tab:
		active_tab = SidebarTab.BODY
		_update_tab_styles()
	_refresh_sidebar()
	_bg_canvas.queue_redraw()
	_fg_canvas.queue_redraw()
	_orrery_labels.queue_redraw()


func _refresh_sidebar() -> void:
	if _sidebar_content == null or system_def.is_empty():
		return
	for c in _sidebar_content.get_children():
		c.queue_free()

	var meta: Dictionary = system_def.get("meta", {})
	var is_current_sys := (system_name == GameState.current_system)
	var sel_nd := _find_node(_selected_id)

	match active_tab:
		SidebarTab.SUMMARY:
			_add_section_header(String(system_def.get("label", system_name)).to_upper())
			var f_id := String(meta.get("faction", "UNCLAIMED"))
			var f_col := GalaxyNetwork.faction_color(f_id)
			var gov := SystemLore.government_info(system_name)
			var pop := SystemLore.population_info(system_name)

			_add_kv("ALLEGIANCE", GalaxyNetwork.faction_name(f_id).to_upper(), f_col)
			_add_kv("GOVERNMENT", String(gov["name"]).to_upper())
			_add_kv("SECURITY", String(meta.get("security", "LOW")).to_upper())
			if bool(meta.get("inhabited", false)):
				_add_kv("POPULATION", String(pop["pop_text"]).to_upper())
				_add_kv("ECONOMY", "%s (TL %d)" % [String(meta.get("economy", "")).to_upper(), Economy.tech_level(system_name)])
				_add_kv("STARPORT", String(meta.get("station_name", "")).to_upper(), ED_CYAN)
				var illegal := SystemLore.illegal_goods(system_name)
				_add_kv("PROHIBITED", ", ".join(illegal).to_upper() if not illegal.is_empty() else "NONE")
			else:
				_add_kv("STATUS", "UNINHABITED FRONTIER")
			_add_kv("BODIES", "%d CATALOGUED" % _nodes.size())

			_sidebar_content.add_child(_make_divider(ED_ORANGE_DIM))
			var lore := SpaceUI.make_label(11, ED_DIM)
			lore.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lore.text = SystemLore.blurb(system_name, GameState.surveyed_systems)
			_sidebar_content.add_child(lore)

			if bool(meta.get("inhabited", false)):
				var rumor := Economy.market_rumor(system_name, GameState.market_day)
				if not rumor.is_empty():
					var r_lbl := SpaceUI.make_label(11, ED_ORANGE_HI, true)
					r_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					r_lbl.text = "WIRE: " + String(rumor["headline"]).to_upper()
					_sidebar_content.add_child(r_lbl)

		SidebarTab.BODY:
			if sel_nd.is_empty():
				_add_section_header("SELECT A BODY")
			else:
				_add_section_header(String(sel_nd["name"]).to_upper())
				var kind := String(sel_nd["kind"])
				var d: Dictionary = sel_nd["data"]
				if kind == "star":
					_add_kv("CLASS", "STELLAR BODY (%s)" % String(d.get("spect", "G2V")))
					var r_sun := float(d.get("radius_m", SolarBodies.SUN_R_M)) / SolarBodies.SUN_R_M
					_add_kv("SOLAR RADIUS", "%.2f R☉" % r_sun)
					if d.has("orbit_au"):
						_add_kv("SEPARATION", "%.2f AU" % float(d["orbit_au"]))
					_add_kv("HAZARD", "CORONAL HEAT ZONE", ED_ORANGE_HI)
				elif kind == "station":
					_add_kv("TYPE", GalaxyNetwork.station_type_name(String(d.get("station_type", "orbital"))).to_upper(), ED_CYAN)
					_add_kv("ORBITING", String(d.get("host", "")).to_upper())
					_add_kv("ECONOMY", String(d.get("economy", "")).to_upper())
					_add_kv("SERVICES", "MARKET · REFUEL · REPAIR · SHIPYARD")
				elif kind == "belt":
					_add_kv("TYPE", "ASTEROID BELT CLUSTER", ED_ORANGE_HI)
					_add_kv("ORBIT", "%.2f AU" % float(d.get("orbit_au", 0.0)))
					_add_kv("PRIMARY ORE", String(d.get("primary", "Alloys")).to_upper())
					_add_kv("SECONDARY", String(d.get("secondary", "Silicates")).to_upper())
					_add_kv("RISK LEVEL", String(d.get("risk", "LOW")).to_upper())
				else:
					var arch := String(d.get("archetype", kind)).replace("_", " ").to_upper()
					_add_kv("CLASSIFICATION", arch)
					var re := float(d.get("radius_e", 1.0))
					_add_kv("RADIUS", "%.2f R⊕ (%.0f KM)" % [re, re * SolarBodies.REAL_EARTH_R_KM])
					if d.has("parent"):
						_add_kv("PARENT BODY", String(d["parent"]).to_upper())
						_add_kv("ORBIT DIST", "%.0f KM" % float(d.get("orbit_km", 0.0)))
					else:
						_add_kv("SEMI-MAJOR AXIS", "%.3f AU" % float(d.get("orbit_au", 0.0)))
					_add_kv("ORBITAL PERIOD", "%.1f DAYS" % absf(float(d.get("period_d", 365.0))))
					_add_kv("AXIAL TILT", "%.1f°" % float(d.get("tilt_deg", 0.0)))
					if bool(sel_nd.get("habitable", false)):
						_add_kv("BIOSPHERE", "CLASS-M HABITABLE", ED_CYAN)
					if bool(sel_nd.get("has_rings", false)):
						_add_kv("RING SYSTEM", "PLANETARY RING BELT", ED_ORANGE_HI)

					# Any ring resource zones orbiting this body
					for z: Dictionary in system_zones:
						if String(z.get("host_body", "")) == String(sel_nd["name"]):
							_add_kv("RING ZONE", "%s (%s)" % [String(z["short"]).to_upper(), String(z["risk"]).to_upper()], ED_ORANGE_HI)

		SidebarTab.STATIONS:
			_add_section_header("STATIONS & JUMP GATES")
			if bool(meta.get("inhabited", false)):
				var b := Button.new()
				b.text = "PORT: %s" % String(meta.get("station_name", "Station")).to_upper()
				_style_ed_button(b, ED_CYAN, false)
				b.pressed.connect(func() -> void: _select_node("station_main"))
				_sidebar_content.add_child(b)
			else:
				_add_kv("STATIONS", "NONE IN SYSTEM")
			_sidebar_content.add_child(_make_divider(ED_ORANGE_DIM))
			var links: Array = GalaxyNetwork.links_for(system_name)
			for nb in links:
				_add_kv("JUMP GATE", StarSystems.system_label(String(nb)).to_upper(), ED_ORANGE_HI)

		SidebarTab.ZONES:
			_add_section_header("RESOURCE ZONES")
			if system_zones.is_empty():
				_add_kv("STATUS", "NO SURVEYED ZONES")
			else:
				for z: Dictionary in system_zones:
					var b := Button.new()
					b.text = "%s  [%s · %s]" % [String(z["short"]).to_upper(), String(z["primary"]).to_upper(), String(z["risk"]).to_upper()]
					_style_ed_button(b, ED_ORANGE, false)
					var z_id := "zone_" + String(z.get("id", ""))
					var host := String(z.get("host_body", ""))
					b.pressed.connect(func() -> void:
						if not _find_node(z_id).is_empty():
							_select_node(z_id)
						elif host != "":
							_select_node("body_" + host)
					)
					_sidebar_content.add_child(b)

	# Update Lock Nav Target button
	if _lock_btn != null:
		if not is_current_sys:
			_lock_btn.disabled = true
			_lock_btn.text = "REMOTE SYSTEM (JUMP TO LOCK)"
		elif sel_nd.is_empty():
			_lock_btn.disabled = true
			_lock_btn.text = "SELECT BODY TO LOCK"
		else:
			_lock_btn.disabled = false
			_lock_btn.text = "LOCK NAV: %s" % String(sel_nd["name"]).to_upper()


func _add_section_header(text: String) -> void:
	var lbl := SpaceUI.make_label(14, ED_ORANGE_HI, true)
	lbl.text = text
	_sidebar_content.add_child(lbl)
	_sidebar_content.add_child(_make_divider(ED_ORANGE))


func _add_kv(k: String, v: String, v_col: Color = ED_TEXT) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var kl := SpaceUI.make_label(11, ED_DIM, true)
	kl.text = k + ":"
	kl.custom_minimum_size = Vector2(114, 0)
	row.add_child(kl)
	var vl := SpaceUI.make_label(11, v_col, true)
	vl.text = v
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(vl)
	_sidebar_content.add_child(row)


func _on_lock_target_pressed() -> void:
	var sel_nd := _find_node(_selected_id)
	if sel_nd.is_empty():
		return
	body_targeted.emit(String(sel_nd["kind"]), String(sel_nd["name"]))


# ---------------------------------------------------------------------------
# Input & Animation Loop
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_t += delta
	_update_header()

	if view_mode == ViewMode.SCHEMATIC:
		_fg_canvas.queue_redraw()
	else:
		# Animate Orrery orbits
		for i in _orrery_items.size():
			var item: Dictionary = _orrery_items[i]
			var node: Node3D = item["node"]
			if not is_instance_valid(node):
				continue
			var r := float(item["orbit_r"])
			if r > 0.01:
				var ang := float(item["phase"]) + _pulse_t * float(item["speed"])
				var base_pos := Vector3.ZERO
				var p_idx := int(item["parent_idx"])
				if p_idx >= 0 and p_idx < _orrery_items.size():
					var p_node: Node3D = _orrery_items[p_idx]["node"]
					if is_instance_valid(p_node):
						base_pos = p_node.position
				node.position = base_pos + Vector3(cos(ang) * r, 0.0, sin(ang) * r)
			node.rotation.y += delta * 0.35

		if _orrery_cam != null:
			var cp := cos(_orrery_pitch)
			var off := Vector3(sin(_orrery_yaw) * cp, sin(_orrery_pitch), cos(_orrery_yaw) * cp) * _orrery_dist
			_orrery_cam.position = _orrery_target + off
			_orrery_cam.look_at(_orrery_target, Vector3.UP)
		_orrery_labels.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE, KEY_M:
				get_viewport().set_input_as_handled()
				closed.emit()
			KEY_B, KEY_BACKSPACE:
				get_viewport().set_input_as_handled()
				back_to_galaxy.emit()
			KEY_C, KEY_HOME:
				get_viewport().set_input_as_handled()
				if view_mode == ViewMode.SCHEMATIC:
					_fit_schematic_view()
					_bg_canvas.queue_redraw()
					_fg_canvas.queue_redraw()
				else:
					_orrery_target = Vector3.ZERO
					_orrery_yaw = -0.55
					_orrery_pitch = 0.62
					_orrery_dist = _orrery_fit_dist()


func _on_schematic_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.12)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 0.89)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_pos = mb.position
				_dragging = true
				_dragged = false
			else:
				if not _dragged:
					_pick_schematic_at(mb.position)
				_dragging = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
			_dragged = true
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		if mm.position.distance_to(_press_pos) > 4.0:
			_dragged = true
		if _dragged:
			_pan += mm.relative
			_sync_schematic_sprite_transforms()
			_bg_canvas.queue_redraw()
			_fg_canvas.queue_redraw()


func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var old_zoom := _zoom
	_zoom = clampf(_zoom * factor, 0.28, 2.4)
	var world_pt := (screen_pos - _pan) / old_zoom
	_pan = screen_pos - world_pt * _zoom
	_sync_schematic_sprite_transforms()
	_bg_canvas.queue_redraw()
	_fg_canvas.queue_redraw()


func _pick_schematic_at(screen_pos: Vector2) -> void:
	var best_id := ""
	var best_d := INF
	for nd: Dictionary in _nodes:
		var sp := _world_to_screen(nd["pos"] as Vector2)
		var r := maxf(float(nd["radius"]) * _zoom + 10.0, 22.0)
		var d := sp.distance_to(screen_pos)
		if d <= r and d < best_d:
			best_d = d
			best_id = String(nd["id"])
	if best_id != "":
		_select_node(best_id, true)
		Sfx.ui("select")


func _on_orrery_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_orrery_dist = clampf(_orrery_dist * 0.88, 6.0, 120.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_orrery_dist = clampf(_orrery_dist * 1.14, 6.0, 120.0)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_orrery_press = mb.position
				_orrery_drag_mode = 1
				_orrery_dragged = false
			else:
				if not _orrery_dragged:
					_pick_orrery_at(mb.position)
				_orrery_drag_mode = 0
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_orrery_drag_mode = 2 if mb.pressed else 0
	elif event is InputEventMouseMotion and _orrery_drag_mode != 0:
		var mm := event as InputEventMouseMotion
		if _orrery_drag_mode == 1:
			if mm.position.distance_to(_orrery_press) > 4.0:
				_orrery_dragged = true
			if _orrery_dragged:
				_orrery_yaw -= mm.relative.x * 0.007
				_orrery_pitch = clampf(_orrery_pitch + mm.relative.y * 0.007, 0.08, 1.48)
		elif _orrery_drag_mode == 2:
			var fwd := Vector3(-sin(_orrery_yaw), 0.0, -cos(_orrery_yaw))
			var right := Vector3(cos(_orrery_yaw), 0.0, -sin(_orrery_yaw))
			var sc := _orrery_dist * 0.0018
			_orrery_target -= right * (mm.relative.x * sc)
			_orrery_target += fwd * (mm.relative.y * sc)


func _pick_orrery_at(screen_pos: Vector2) -> void:
	if _orrery_cam == null:
		return
	var best_id := ""
	var best_d := 24.0
	for item: Dictionary in _orrery_items:
		var node: Node3D = item["node"]
		if not is_instance_valid(node):
			continue
		var wp := node.global_position
		if _orrery_cam.is_position_behind(wp):
			continue
		var sp := _orrery_cam.unproject_position(wp)
		var d := sp.distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best_id = String(item["id"])
	if best_id != "":
		_select_node(best_id, true)
		Sfx.ui("select")
