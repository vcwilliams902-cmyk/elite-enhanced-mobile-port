class_name GalaxyMap
extends Control

## Interactive 3D rotatable hologram Galaxy / Jump Gate Map.
## Works both standalone (scenes/SystemMap.tscn) and as a full-screen overlay in SpacePlayground (hotkey M).
##
## Controls:
##   Left-drag        Orbit camera
##   Right/Mid-drag   Pan target on galactic plane (also WASD / Arrow keys)
##   Scroll wheel     Zoom
##   Left-click       Select star
##   C / Home         Center on current system
##   M / Escape       Close overlay

signal closed
signal route_targeted(next_hop: String)

enum ColorMode { FACTION, ECONOMY, SPECTRAL }

const PANEL_W := 340.0
const CLICK_RADIUS_PX := 18.0
const LY_SCALE := 1.0  # 1 unit = 1 light-year in map space

const ECON_COLORS := {
	"Agricultural": Color(0.32, 0.86, 0.45),
	"Industrial": Color(0.95, 0.56, 0.22),
	"Mining": Color(0.86, 0.42, 0.30),
	"High-Tech": Color(0.24, 0.84, 0.98),
	"Tourist": Color(0.96, 0.44, 0.78),
}

var galaxy: Dictionary = {}
var selected_name: String = "Sol"
var color_mode: int = ColorMode.FACTION
var overlay_mode: bool = false  # true when hosted inside SpacePlayground

var _yaw: float = -0.65
var _pitch: float = 0.58
var _dist: float = 26.0
var _target: Vector3 = Vector3.ZERO
var _target_goal: Vector3 = Vector3.ZERO

var _viewport_container: SubViewportContainer
var _viewport: SubViewport
var _cam: Camera3D
var _label_overlay: Control
var _star_mmi: MultiMeshInstance3D
var _edges_mesh: ImmediateMesh
var _route_mesh: ImmediateMesh
var _stems_mesh: ImmediateMesh
var _ring_here: MeshInstance3D
var _ring_sel: MeshInstance3D

var _order: Array[String] = []
var _info_box: VBoxContainer
var _status_lbl: Label
var _mode_btns: Dictionary = {}
var _plot_btn: Button
var _target_btn: Button
var _route_lbl: Label
var _preview_route: Dictionary = {}

var _press_pos := Vector2.ZERO
var _drag_mode := 0  # 0 none, 1 orbit, 2 pan
var _dragged := false
var _pulse_t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	galaxy = GalaxyNetwork.get_galaxy()
	_order = galaxy["order"]
	selected_name = GameState.current_system if galaxy["systems"].has(GameState.current_system) else StarSystems.HOME
	_build_3d_viewport()
	_build_ui()
	_center_on(selected_name, true)
	_select_system(selected_name)


func refresh_from_state() -> void:
	if galaxy.is_empty():
		return
	var cur := GameState.current_system if galaxy["systems"].has(GameState.current_system) else StarSystems.HOME
	_center_on(cur, true)
	_select_system(cur)
	_rebuild_route_mesh()
	_update_status()


func _build_3d_viewport() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.014, 0.022, 0.048, 0.96)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	_viewport_container = SubViewportContainer.new()
	_viewport_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewport_container.offset_right = -PANEL_W
	_viewport_container.stretch = true
	_viewport_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_viewport_container.gui_input.connect(_on_viewport_gui_input)
	add_child(_viewport_container)

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport_container.add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.014, 0.022, 0.048)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.75, 0.95)
	env.ambient_light_energy = 0.8
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.2
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)

	_cam = Camera3D.new()
	_cam.fov = 48.0
	_cam.near = 0.1
	_cam.far = 250.0
	_viewport.add_child(_cam)

	_build_grid_plane()
	_build_stems_and_edges()
	_build_star_multimesh()
	_build_beacons()

	_label_overlay = Control.new()
	_label_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label_overlay.offset_right = -PANEL_W
	_label_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label_overlay.draw.connect(_draw_labels)
	add_child(_label_overlay)


func _map_pos(ly_pos: Vector3) -> Vector3:
	# Galactic catalog (x, y, z) -> 3D map where Y is vertical elevation above the plane.
	return Vector3(ly_pos.x, ly_pos.z, ly_pos.y) * LY_SCALE


func _unshaded_line_mat(col: Color, alpha: bool = true) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = col
	if alpha:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


func _build_grid_plane() -> void:
	var im := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.material_override = _unshaded_line_mat(Color.WHITE, true)
	_viewport.add_child(mi)

	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var ring_col := Color(0.16, 0.40, 0.65, 0.28)
	for r in [5.0, 10.0, 15.0, 20.0, 25.0]:
		var segs := 96
		for i in segs:
			var a0 := TAU * float(i) / float(segs)
			var a1 := TAU * float(i + 1) / float(segs)
			im.surface_set_color(ring_col)
			im.surface_add_vertex(Vector3(cos(a0) * r, 0.0, sin(a0) * r))
			im.surface_set_color(ring_col)
			im.surface_add_vertex(Vector3(cos(a1) * r, 0.0, sin(a1) * r))
	var spoke_col := Color(0.14, 0.34, 0.56, 0.16)
	for i in 12:
		var a := TAU * float(i) / 12.0
		im.surface_set_color(spoke_col)
		im.surface_add_vertex(Vector3.ZERO)
		im.surface_set_color(spoke_col)
		im.surface_add_vertex(Vector3(cos(a) * 25.0, 0.0, sin(a) * 25.0))
	im.surface_end()


func _build_stems_and_edges() -> void:
	_stems_mesh = ImmediateMesh.new()
	var stems_mi := MeshInstance3D.new()
	stems_mi.mesh = _stems_mesh
	stems_mi.material_override = _unshaded_line_mat(Color.WHITE, true)
	_viewport.add_child(stems_mi)

	_edges_mesh = ImmediateMesh.new()
	var edges_mi := MeshInstance3D.new()
	edges_mi.mesh = _edges_mesh
	edges_mi.material_override = _unshaded_line_mat(Color.WHITE, true)
	_viewport.add_child(edges_mi)

	_route_mesh = ImmediateMesh.new()
	var route_mi := MeshInstance3D.new()
	route_mi.mesh = _route_mesh
	route_mi.material_override = _unshaded_line_mat(Color.WHITE, false)
	_viewport.add_child(route_mi)

	_rebuild_edges_and_stems()
	_rebuild_route_mesh()


func _build_star_multimesh() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.48
	sphere.radial_segments = 12
	sphere.rings = 6

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	sphere.material = mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = sphere
	mm.instance_count = _order.size()

	_star_mmi = MultiMeshInstance3D.new()
	_star_mmi.multimesh = mm
	_viewport.add_child(_star_mmi)
	_refresh_star_colors()


func _build_beacons() -> void:
	_ring_here = _make_ring(0.55, Color(0.22, 0.95, 0.98))
	_viewport.add_child(_ring_here)
	_ring_sel = _make_ring(0.75, Color(1.0, 0.88, 0.18))
	_viewport.add_child(_ring_sel)


func _make_ring(radius: float, col: Color) -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.84
	torus.outer_radius = radius
	torus.rings = 24
	torus.ring_segments = 8
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	torus.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	return mi


func _star_display_color(info: Dictionary) -> Color:
	match color_mode:
		ColorMode.FACTION:
			return GalaxyNetwork.faction_color(String(info["faction"]))
		ColorMode.ECONOMY:
			if not bool(info["inhabited"]):
				return Color(0.38, 0.42, 0.48)
			return ECON_COLORS.get(String(info["economy"]), Color(0.7, 0.75, 0.85)) as Color
		_:
			return StarSystems.star_color(String(info["spect"]))


func _refresh_star_colors() -> void:
	if _star_mmi == null:
		return
	var mm := _star_mmi.multimesh
	var systems: Dictionary = galaxy["systems"]
	for i in _order.size():
		var name := _order[i]
		var info: Dictionary = systems[name]
		var p := _map_pos(info["pos"] as Vector3)
		var s := 1.45 if name == "Sol" else (1.15 if bool(info["inhabited"]) else 0.72)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), p))
		mm.set_instance_color(i, _star_display_color(info))
	_rebuild_edges_and_stems()


func _rebuild_edges_and_stems() -> void:
	var systems: Dictionary = galaxy["systems"]
	var edges: Array = galaxy["edges"]

	_stems_mesh.clear_surfaces()
	_stems_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for name in _order:
		var info: Dictionary = systems[name]
		var p := _map_pos(info["pos"] as Vector3)
		var c := _star_display_color(info)
		var top_col := Color(c.r, c.g, c.b, 0.34)
		var bot_col := Color(c.r, c.g, c.b, 0.08)
		_stems_mesh.surface_set_color(top_col)
		_stems_mesh.surface_add_vertex(p)
		_stems_mesh.surface_set_color(bot_col)
		_stems_mesh.surface_add_vertex(Vector3(p.x, 0.0, p.z))
	_stems_mesh.surface_end()

	_edges_mesh.clear_surfaces()
	_edges_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for pair in edges:
		var a := String(pair[0])
		var b := String(pair[1])
		var pa := _map_pos(systems[a]["pos"] as Vector3)
		var pb := _map_pos(systems[b]["pos"] as Vector3)
		var hot := (a == selected_name or b == selected_name)
		var col := Color(0.32, 0.90, 1.0, 0.85) if hot else Color(0.20, 0.50, 0.78, 0.28)
		_edges_mesh.surface_set_color(col)
		_edges_mesh.surface_add_vertex(pa)
		_edges_mesh.surface_set_color(col)
		_edges_mesh.surface_add_vertex(pb)
	_edges_mesh.surface_end()


func _rebuild_route_mesh() -> void:
	_route_mesh.clear_surfaces()
	var hops: Array = _preview_route.get("hops", GameState.plotted_route)
	if hops.size() < 2:
		return
	var systems: Dictionary = galaxy["systems"]
	_route_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var col := Color(1.0, 0.88, 0.16, 1.0)
	for i in range(hops.size() - 1):
		var a := String(hops[i])
		var b := String(hops[i + 1])
		if not systems.has(a) or not systems.has(b):
			continue
		var pa := _map_pos(systems[a]["pos"] as Vector3)
		var pb := _map_pos(systems[b]["pos"] as Vector3)
		_route_mesh.surface_set_color(col)
		_route_mesh.surface_add_vertex(pa)
		_route_mesh.surface_set_color(col)
		_route_mesh.surface_add_vertex(pb)
		# Slight offset lines so the route reads thicker in GLES/Mobile
		var off := Vector3(0.0, 0.04, 0.0)
		_route_mesh.surface_set_color(col)
		_route_mesh.surface_add_vertex(pa + off)
		_route_mesh.surface_set_color(col)
		_route_mesh.surface_add_vertex(pb + off)
	_route_mesh.surface_end()


func _build_ui() -> void:
	# Top bar over the 3D viewport
	var top := PanelContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_right = -PANEL_W
	top.offset_bottom = 48.0
	var top_sb := StyleBoxFlat.new()
	top_sb.bg_color = SpaceUI.COL_BG_DARK
	top_sb.border_color = SpaceUI.COL_AMBER
	top_sb.border_width_bottom = 2
	top_sb.content_margin_left = 14
	top_sb.content_margin_right = 14
	top_sb.content_margin_top = 6
	top_sb.content_margin_bottom = 6
	top.add_theme_stylebox_override("panel", top_sb)
	add_child(top)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	top.add_child(hbox)

	var title := SpaceUI.make_label(16, SpaceUI.COL_AMBER_HI, true)
	title.text = "GALAXY JUMP MAP // %d SYSTEMS" % _order.size()
	hbox.add_child(title)

	_status_lbl = SpaceUI.make_label(12, SpaceUI.COL_CYAN_HI, true)
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(_status_lbl)

	for pair in [["FACTION", ColorMode.FACTION], ["ECONOMY", ColorMode.ECONOMY], ["SPECTRAL", ColorMode.SPECTRAL]]:
		var b := Button.new()
		b.text = String(pair[0])
		var m := int(pair[1])
		SpaceUI.style_button(b, SpaceUI.COL_CYAN, m == color_mode)
		b.pressed.connect(func() -> void:
			color_mode = m
			for k in _mode_btns.keys():
				SpaceUI.style_button(_mode_btns[k], SpaceUI.COL_CYAN, int(k) == color_mode)
			_refresh_star_colors()
			_label_overlay.queue_redraw()
		)
		_mode_btns[m] = b
		hbox.add_child(b)

	var center_btn := Button.new()
	center_btn.text = "HERE [C]"
	SpaceUI.style_button(center_btn, SpaceUI.COL_AMBER)
	center_btn.pressed.connect(func() -> void:
		var cur := GameState.current_system if galaxy["systems"].has(GameState.current_system) else StarSystems.HOME
		_center_on(cur, false)
		_select_system(cur)
	)
	hbox.add_child(center_btn)

	var close_btn := Button.new()
	close_btn.text = "CLOSE [M]"
	SpaceUI.style_button(close_btn, SpaceUI.COL_RED)
	close_btn.pressed.connect(_request_close)
	hbox.add_child(close_btn)

	# Bottom hint strip
	var hint := SpaceUI.make_hud_label(11, SpaceUI.COL_TEXT_DIM, true)
	hint.text = "L-DRAG: ORBIT  ·  R-DRAG / WASD: PAN  ·  SCROLL: ZOOM  ·  CLICK: SELECT STAR  ·  C: CENTER"
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 14
	hint.offset_top = -26
	hint.offset_bottom = -6
	add_child(hint)

	# Right inspector panel
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -PANEL_W
	var psb := StyleBoxFlat.new()
	psb.bg_color = SpaceUI.COL_BG_DARK
	psb.border_color = SpaceUI.COL_AMBER
	psb.border_width_left = 3
	psb.content_margin_left = 14
	psb.content_margin_right = 14
	psb.content_margin_top = 12
	psb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", psb)
	add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)

	_info_box = VBoxContainer.new()
	_info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_info_box)

	_route_lbl = SpaceUI.make_label(12, SpaceUI.COL_AMBER_HI)
	_route_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(_route_lbl)

	_plot_btn = Button.new()
	_plot_btn.text = "PLOT JUMP ROUTE"
	SpaceUI.style_button(_plot_btn, SpaceUI.COL_AMBER, true)
	_plot_btn.pressed.connect(_on_plot_pressed)
	outer.add_child(_plot_btn)

	_target_btn = Button.new()
	_target_btn.text = "LOCK NEXT GATE & FLY"
	SpaceUI.style_button(_target_btn, SpaceUI.COL_GREEN, true)
	_target_btn.pressed.connect(_on_target_gate_pressed)
	outer.add_child(_target_btn)

	_update_status()


func _update_status() -> void:
	if _status_lbl == null:
		return
	var cur := StarSystems.system_label(GameState.current_system).to_upper()
	_status_lbl.text = "LOC: %s  |  FUEL: %d%%" % [cur, GameState.fuel_pct]


func _center_on(star_name: String, instant: bool) -> void:
	var systems: Dictionary = galaxy["systems"]
	if not systems.has(star_name):
		return
	var p := _map_pos(systems[star_name]["pos"] as Vector3)
	_target_goal = p
	if instant:
		_target = p


func _select_system(star_name: String) -> void:
	var systems: Dictionary = galaxy["systems"]
	if not systems.has(star_name):
		return
	selected_name = star_name
	var info: Dictionary = systems[star_name]
	var cur_name := GameState.current_system if systems.has(GameState.current_system) else StarSystems.HOME
	_preview_route = GalaxyNetwork.find_route(cur_name, star_name, galaxy)

	for c in _info_box.get_children():
		c.queue_free()

	var hdr := SpaceUI.make_label(20, SpaceUI.COL_AMBER_HI, true)
	hdr.text = String(info["label"]).to_upper()
	_info_box.add_child(hdr)

	var fcol := GalaxyNetwork.faction_color(String(info["faction"]))
	var gov := SystemLore.government_info(star_name)
	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", 6)
	badge_row.add_child(SpaceUI.make_badge(GalaxyNetwork.faction_name(String(info["faction"])), fcol, SpaceUI.COL_INK, 11))
	badge_row.add_child(SpaceUI.make_badge(String(gov["short"]), SpaceUI.COL_CYAN, SpaceUI.COL_INK, 11))
	badge_row.add_child(SpaceUI.make_badge("SEC: " + String(info["security"]), SpaceUI.COL_SURFACE_HI, SpaceUI.COL_TEXT, 11))
	_info_box.add_child(badge_row)

	var cur_pos := systems[cur_name]["pos"] as Vector3
	var dist_here := cur_pos.distance_to(info["pos"] as Vector3)
	var pop := SystemLore.population_info(star_name)
	var meta_lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT)
	meta_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var lines := PackedStringArray([
		"CLASS: %s   |   SOL: %.2f LY" % [String(info["spect"]) if String(info["spect"]) != "" else "M?", float(info["dist_sol"])],
		"DIST FROM HERE: %.2f LY" % dist_here,
		"PLANETS: %d   |   COMPANIONS: %d" % [int(info["planet_count"]), (info["companions"] as Array).size()],
	])
	if bool(info["inhabited"]):
		var tl := Economy.tech_level(star_name)
		var illegal := SystemLore.illegal_goods(star_name)
		lines.append("ECONOMY: %s (TL %d)   |   GOV: %s" % [String(info["economy"]).to_upper(), tl, String(gov["name"]).to_upper()])
		lines.append("POP: %s   |   GDP: %s" % [String(pop["pop_text"]).to_upper(), String(pop["gdp_text"]).to_upper()])
		lines.append("BASE: %s (%s)" % [String(info["station_name"]).to_upper(), GalaxyNetwork.station_type_name(String(info["station_type"])).to_upper()])
		lines.append("PROHIBITED: %s" % (", ".join(illegal).to_upper() if not illegal.is_empty() else "NONE (OPEN PORT)"))
		var exps := Economy.exports_of(star_name)
		var imps := Economy.imports_of(star_name)
		if not exps.is_empty():
			lines.append("CHEAP EXPORTS: %s" % ", ".join(exps.slice(0, 3)).to_upper())
		if not imps.is_empty():
			lines.append("HIGH DEMAND: %s" % ", ".join(imps.slice(0, 3)).to_upper())
	else:
		lines.append("STATUS: UNINHABITED FRONTIER (NO BASE)")
	meta_lbl.text = "\n".join(lines)
	_info_box.add_child(meta_lbl)

	# Curated Anchor / Goat-Soup System Lore + Active Market Rumor
	var blurb_lbl := SpaceUI.make_label(12, SpaceUI.COL_SILVER)
	blurb_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb_lbl.text = "\n" + SystemLore.blurb(star_name)
	_info_box.add_child(blurb_lbl)

	if bool(info["inhabited"]):
		var rumor := Economy.market_rumor(star_name, GameState.market_day)
		if not rumor.is_empty():
			var r_col := SpaceUI.COL_AMBER_HI if String(rumor["kind"]) == "SURGE" else SpaceUI.COL_GREEN
			var r_lbl := SpaceUI.make_label(12, r_col, true)
			r_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			r_lbl.text = "MARKET WIRE: %s" % String(rumor["headline"]).to_upper()
			_info_box.add_child(r_lbl)

	# Trade route profit hints from current system (and for cargo currently in hold)
	if bool(info["inhabited"]) and star_name != cur_name:
		var day := GameState.market_day
		var trade_lines := PackedStringArray()
		for item in Economy.COMMODITIES:
			var held := int(GameState.cargo.get(item, 0))
			if held > 0:
				var sell_there := Economy.sell_price(star_name, item, day)
				var avg := GameState.avg_cost(item)
				var net := sell_there - avg
				if net > 0:
					trade_lines.append("HOLD %dT %s -> +%d CR/T HERE" % [held, String(item).to_upper(), net])
		var best := Economy.best_trades(cur_name, star_name, day, 2)
		for row: Dictionary in best:
			trade_lines.append("BUY %s (%d) -> SELL %d (+%d CR/T)" % [
				String(row["item"]).to_upper(),
				int(row["buy"]),
				int(row["sell"]),
				int(row["profit"]),
			])
		if not trade_lines.is_empty():
			var tr_hdr := SpaceUI.make_label(12, SpaceUI.COL_GREEN, true)
			tr_hdr.text = "\nTRADE INTEL (FROM %s):" % StarSystems.system_label(cur_name).to_upper()
			_info_box.add_child(tr_hdr)
			var tr_lbl := SpaceUI.make_label(12, SpaceUI.COL_TEXT)
			tr_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			tr_lbl.text = "\n".join(trade_lines)
			_info_box.add_child(tr_lbl)

	# Resource gathering zones in this system
	var zone_lines := ResourceZones.map_zone_summaries(star_name)
	if not zone_lines.is_empty():
		var rz_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER_HI, true)
		rz_hdr.text = "\nRESOURCE ZONES:"
		_info_box.add_child(rz_hdr)
		var rz_lbl := SpaceUI.make_label(12, SpaceUI.COL_TEXT)
		rz_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rz_lbl.text = "\n".join(zone_lines)
		_info_box.add_child(rz_lbl)

	# Direct jump gate links
	var gates_hdr := SpaceUI.make_label(12, SpaceUI.COL_CYAN_HI, true)
	gates_hdr.text = "\nDIRECT JUMP GATES:"
	_info_box.add_child(gates_hdr)
	var neighbor_list: Array = (galaxy["links"] as Dictionary).get(star_name, [])
	for nb in neighbor_list:
		var nb_name := String(nb)
		var seg_ly := (info["pos"] as Vector3).distance_to(systems[nb_name]["pos"] as Vector3)
		var btn := Button.new()
		btn.text = "%s  (%.1f LY · %d%% FUEL)" % [StarSystems.system_label(nb_name).to_upper(), seg_ly, Economy.jump_fuel_pct(seg_ly)]
		SpaceUI.style_button(btn, SpaceUI.COL_CYAN)
		btn.pressed.connect(func() -> void:
			_center_on(nb_name, false)
			_select_system(nb_name)
		)
		_info_box.add_child(btn)

	# Route readout
	var hops: Array = _preview_route.get("hops", [])
	if star_name == cur_name:
		_route_lbl.text = "CURRENT LOCATION"
		_plot_btn.disabled = true
		_target_btn.disabled = GameState.next_route_hop() == ""
	elif hops.size() >= 2:
		var hop_labels: PackedStringArray = []
		for h in hops:
			hop_labels.append(StarSystems.system_label(String(h)).to_upper())
		var fuel := int(_preview_route["total_fuel"])
		var ly := float(_preview_route["total_ly"])
		var warn := "  [LOW FUEL!]" if fuel > GameState.fuel_pct else ""
		_route_lbl.text = "ROUTE (%d HOPS · %.1f LY · %d%% FUEL%s):\n%s" % [
			hops.size() - 1, ly, fuel, warn, " -> ".join(hop_labels)
		]
		_route_lbl.add_theme_color_override("font_color", SpaceUI.COL_RED if fuel > GameState.fuel_pct else SpaceUI.COL_AMBER_HI)
		_plot_btn.disabled = false
		_target_btn.disabled = false
	else:
		_route_lbl.text = "NO GATE ROUTE AVAILABLE"
		_plot_btn.disabled = true
		_target_btn.disabled = true

	_rebuild_edges_and_stems()
	_rebuild_route_mesh()
	_label_overlay.queue_redraw()


func _on_plot_pressed() -> void:
	var hops: Array = _preview_route.get("hops", [])
	if hops.size() < 2:
		return
	var typed: Array[String] = []
	for h in hops:
		typed.append(String(h))
	GameState.plotted_route = typed
	GameState.jump_target_name = StarSystems.system_label(selected_name)
	_route_lbl.text += "\n[ROUTE PLOTTED]"
	_rebuild_route_mesh()


func _on_target_gate_pressed() -> void:
	var hops: Array = _preview_route.get("hops", [])
	if hops.size() >= 2:
		_on_plot_pressed()
	var next_hop := GameState.next_route_hop()
	if next_hop != "":
		route_targeted.emit(next_hop)
		if overlay_mode:
			_request_close()


func _request_close() -> void:
	closed.emit()


func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_t += delta
	# Keyboard pan
	var pan_in := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pan_in.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		pan_in.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		pan_in.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		pan_in.x += 1.0
	if pan_in.length_squared() > 0.0:
		var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
		var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
		_target_goal += (right * pan_in.x - fwd * pan_in.y).normalized() * (_dist * 0.65 * delta)

	_target = _target.lerp(_target_goal, minf(1.0, delta * 10.0))
	var cp := cos(_pitch)
	var cam_off := Vector3(sin(_yaw) * cp, sin(_pitch), cos(_yaw) * cp) * _dist
	_cam.position = _target + cam_off
	_cam.look_at(_target, Vector3.UP)

	var systems: Dictionary = galaxy["systems"]
	var cur := GameState.current_system if systems.has(GameState.current_system) else StarSystems.HOME
	if systems.has(cur):
		_ring_here.position = _map_pos(systems[cur]["pos"] as Vector3)
		_ring_here.rotation.y = _pulse_t * 1.4
		var s := 1.0 + 0.12 * sin(_pulse_t * 4.0)
		_ring_here.scale = Vector3.ONE * s
	if systems.has(selected_name):
		_ring_sel.position = _map_pos(systems[selected_name]["pos"] as Vector3)
		_ring_sel.rotation.y = -_pulse_t * 1.8
		_ring_sel.rotation.x = 0.4

	_label_overlay.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_M:
			get_viewport().set_input_as_handled()
			_request_close()
		elif event.keycode == KEY_C or event.keycode == KEY_HOME:
			var cur := GameState.current_system if galaxy["systems"].has(GameState.current_system) else StarSystems.HOME
			_center_on(cur, false)
			_select_system(cur)
			get_viewport().set_input_as_handled()


func _on_viewport_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_dist = clampf(_dist * 0.88, 4.0, 68.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_dist = clampf(_dist * 1.14, 4.0, 68.0)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_pos = mb.position
				_drag_mode = 1
				_dragged = false
			else:
				if not _dragged:
					_pick_star_at(mb.position)
				_drag_mode = 0
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_drag_mode = 2 if mb.pressed else 0
	elif event is InputEventMouseMotion and _drag_mode != 0:
		var mm := event as InputEventMouseMotion
		if _drag_mode == 1:
			if mm.position.distance_to(_press_pos) > 4.0:
				_dragged = true
			if _dragged:
				_yaw -= mm.relative.x * 0.007
				_pitch = clampf(_pitch + mm.relative.y * 0.007, -1.35, 1.35)
		elif _drag_mode == 2:
			var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
			var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
			var scale_pan := _dist * 0.0018
			_target_goal -= right * (mm.relative.x * scale_pan)
			_target_goal += fwd * (mm.relative.y * scale_pan)


func _pick_star_at(screen_pos: Vector2) -> void:
	var systems: Dictionary = galaxy["systems"]
	var best_name := ""
	var best_d := CLICK_RADIUS_PX
	for name in _order:
		var wp := _map_pos(systems[name]["pos"] as Vector3)
		if _cam.is_position_behind(wp):
			continue
		var sp := _cam.unproject_position(wp)
		var d := sp.distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best_name = name
	if best_name != "":
		_select_system(best_name)


func _draw_labels() -> void:
	if _cam == null or galaxy.is_empty():
		return
	var font := ThemeDB.fallback_font
	var systems: Dictionary = galaxy["systems"]
	var cur := GameState.current_system
	var route_hops: Array = _preview_route.get("hops", GameState.plotted_route)

	for name in _order:
		var info: Dictionary = systems[name]
		var is_special := (name == selected_name or name == cur or route_hops.has(name) or GalaxyNetwork.ANCHOR_SYSTEMS.has(name))
		var wp := _map_pos(info["pos"] as Vector3)
		if _cam.is_position_behind(wp):
			continue
		var cam_d := _cam.position.distance_to(wp)
		if not is_special and cam_d > 16.0:
			continue
		var sp := _cam.unproject_position(wp)
		if sp.x < 4.0 or sp.x > _label_overlay.size.x - 4.0 or sp.y < 52.0 or sp.y > _label_overlay.size.y - 28.0:
			continue
		var text := String(info["label"]).to_upper()
		var col := Color(0.75, 0.85, 0.96, 0.72)
		var fsize := 11
		if name == selected_name:
			col = SpaceUI.COL_AMBER_HI
			fsize = 13
		elif name == cur:
			col = SpaceUI.COL_CYAN_HI
			fsize = 13
			text = "* " + text
		elif route_hops.has(name):
			col = Color(1.0, 0.92, 0.45, 0.95)
			fsize = 12
		_label_overlay.draw_string(font, sp + Vector2(8.0, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)
