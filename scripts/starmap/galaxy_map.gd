class_name GalaxyMap
extends Control

## Elite Dangerous Universal Cartographics-inspired 3D Galaxy Map + integrated System Map.
## Works both standalone (scenes/SystemMap.tscn) and as a full-screen overlay in SpacePlayground (hotkeys M / K).
##
## Controls:
##   Left-drag        Orbit camera
##   Right/Mid-drag   Pan target on galactic plane (also WASD / Arrow keys)
##   Scroll wheel     Zoom
##   Left-click       Select star (Double-click or [S] opens System Map)
##   C / Home         Center on current system
##   S                Open System Map for selected star
##   M / Escape       Close overlay

signal closed
signal route_targeted(next_hop: String)
signal drive_jump_targeted(next_hop: String)
signal body_targeted(target_kind: String, target_name: String)

enum ColorMode { FACTION, ECONOMY, SPECTRAL }
enum SidebarTab { INFO, NAVIGATION, VIEW, OPTIONS }

const SIDEBAR_W := 326.0
const CLICK_RADIUS_PX := 18.0
const LY_SCALE := 1.0  # 1 unit = 1 light-year in map space

const ED_BG := SpaceUI.COL_BG_DARK
const ED_ORANGE := SpaceUI.COL_AMBER
const ED_ORANGE_DIM := Color(SpaceUI.COL_AMBER, 0.45)
const ED_ORANGE_HI := SpaceUI.COL_AMBER_HI
const ED_CYAN := SpaceUI.COL_CYAN
const ED_TEXT := SpaceUI.COL_TEXT
const ED_DIM := SpaceUI.COL_TEXT_DIM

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
var active_tab: int = SidebarTab.NAVIGATION
var overlay_mode: bool = false  # true when hosted inside SpacePlayground

var fastest_routes: bool = false
var show_bubbles: bool = true
var show_edges: bool = true
var show_grid: bool = true
var show_labels: bool = true

var _yaw: float = -0.65
var _pitch: float = 0.54
var _dist: float = 28.0
var _target: Vector3 = Vector3.ZERO
var _target_goal: Vector3 = Vector3.ZERO

var _galaxy_root: Control
var _hex: HexChart = null
var _system_map_view: SystemMapView
var _viewport_container: SubViewportContainer
var _viewport: SubViewport
var _cam: Camera3D
var _label_overlay: Control
var _star_mmi: MultiMeshInstance3D
var _grid_mi: MeshInstance3D
var _edges_mi: MeshInstance3D
var _edges_mesh: ImmediateMesh
var _route_mesh: ImmediateMesh
var _stems_mesh: ImmediateMesh
var _bubbles_root: Node3D
var _ring_here: MeshInstance3D
var _ring_sel: MeshInstance3D

var _order: Array[String] = []
var _clock_lbl: Label
var _balance_lbl: Label
var _tab_btns: Dictionary = {}
var _sidebar_scroll: ScrollContainer
var _sidebar_content: VBoxContainer
var _search_edit: LineEdit
var _preview_route: Dictionary = {}
var _preview_drive_route: Dictionary = {}

var _press_pos := Vector2.ZERO
var _drag_mode := 0  # 0 none, 1 orbit, 2 pan
var _dragged := false
var _pulse_t := 0.0
var _last_click_time := 0.0
var _last_click_star := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	galaxy = _with_frontier(GalaxyNetwork.get_galaxy())
	_order = galaxy["order"]
	selected_name = GameState.current_system if galaxy["systems"].has(GameState.current_system) else StarSystems.HOME

	_galaxy_root = Control.new()
	_galaxy_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_galaxy_root)

	_build_3d_viewport()
	_build_hex_chart()
	_build_sidebar()

	_system_map_view = SystemMapView.new()
	_system_map_view.visible = false
	_system_map_view.back_to_galaxy.connect(_show_galaxy_view)
	_system_map_view.closed.connect(_request_close)
	_system_map_view.body_targeted.connect(_on_system_body_targeted)
	add_child(_system_map_view)

	_center_on(selected_name, true)
	_select_system(selected_name)
	_sync_viewport_activity()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_viewport_activity()


func set_overlay_active(active: bool) -> void:
	visible = active
	_sync_viewport_activity()
	if not active and _system_map_view != null:
		_system_map_view.release_gpu_resources()


func _sync_viewport_activity() -> void:
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED  # hex chart is the galaxy view (pass F)
	if _system_map_view != null:
		_system_map_view.sync_viewport_activity(visible and _system_map_view.visible)


## The gate network plus the uncharted frontier stars, as display-only entries (no links, so no gate routes).
## A copy: the cached GalaxyNetwork graph is left untouched.
static func _with_frontier(net: Dictionary) -> Dictionary:
	var systems: Dictionary = (net["systems"] as Dictionary).duplicate()
	var order: Array[String] = []
	for n in net["order"]:
		order.append(String(n))
	for s: Dictionary in Frontier.frontier_stars():
		var n := String(s["name"])
		if systems.has(n):
			continue
		systems[n] = Frontier.system_info(n)
		order.append(n)
	return {"systems": systems, "order": order, "edges": net["edges"], "links": net["links"]}


static func _is_uncharted(info: Dictionary) -> bool:
	return bool(info.get("frontier", false))


func refresh_from_state() -> void:
	if galaxy.is_empty():
		return
	_show_galaxy_view()
	var cur := GameState.current_system if galaxy["systems"].has(GameState.current_system) else StarSystems.HOME
	_center_on(cur, true)
	_select_system(cur)
	_rebuild_route_mesh()
	_update_header()


func open_system_map(star_name: String = "") -> void:
	var target_sys := star_name if star_name != "" else selected_name
	if target_sys == "":
		target_sys = GameState.current_system if galaxy["systems"].has(GameState.current_system) else StarSystems.HOME
	if Frontier.is_frontier(target_sys) and not Frontier.has_survey_data(target_sys, GameState.surveyed_systems):
		return  # nothing to show until a probe surveys it
	_galaxy_root.visible = false
	_system_map_view.visible = true
	_system_map_view.load_system(target_sys)
	_sync_viewport_activity()
	Sfx.ui("select")


func _show_galaxy_view() -> void:
	if _system_map_view != null:
		_system_map_view.visible = false
	if _galaxy_root != null:
		_galaxy_root.visible = true
	_sync_viewport_activity()
	_update_header()


func _on_system_body_targeted(target_kind: String, target_name: String) -> void:
	body_targeted.emit(target_kind, target_name)
	if overlay_mode:
		_request_close()


# ---------------------------------------------------------------------------
# 3D Galaxy Viewport (Milky Way Sky + Powerplay Territory Bubbles + Stars)
# ---------------------------------------------------------------------------

## Pass F: the 2D hex subsector chart is the galaxy view. The 3D viewport stays built but idle (not rendered).
func _build_hex_chart() -> void:
	_viewport_container.visible = false
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_hex = HexChart.new()
	_hex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hex.offset_left = SIDEBAR_W
	_hex.color_fn = func(n: String) -> Color: return _star_display_color(galaxy["systems"][n] as Dictionary)
	_hex.set_data(galaxy["systems"], _order)
	_hex.system_picked.connect(_on_hex_picked)
	_galaxy_root.add_child(_hex)


func _build_3d_viewport() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.012, 0.014, 0.022, 0.99)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy_root.add_child(bg)

	_viewport_container = SubViewportContainer.new()
	_viewport_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport_container.offset_left = SIDEBAR_W
	_viewport_container.stretch = true
	_viewport_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_viewport_container.gui_input.connect(_on_viewport_gui_input)
	_galaxy_root.add_child(_viewport_container)

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	_viewport_container.add_child(_viewport)

	var env := Environment.new()
	var sky_shader := load("res://shaders/galaxy_map_sky.gdshader") as Shader
	if sky_shader != null:
		var sky_mat := ShaderMaterial.new()
		sky_mat.shader = sky_shader
		var sky := Sky.new()
		sky.sky_material = sky_mat
		env.background_mode = Environment.BG_SKY
		env.sky = sky
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.012, 0.014, 0.022)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.72, 0.85)
	env.ambient_light_energy = 0.75
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.25
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)

	_cam = Camera3D.new()
	_cam.fov = 48.0
	_cam.near = 0.1
	_cam.far = 260.0
	_viewport.add_child(_cam)

	_build_grid_plane()
	_build_stems_and_edges()
	_build_territory_bubbles()
	_build_star_multimesh()
	_build_beacons()

	_label_overlay = Control.new()
	_label_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label_overlay.offset_left = SIDEBAR_W
	_label_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label_overlay.draw.connect(_draw_labels)
	_galaxy_root.add_child(_label_overlay)

	# Bottom control hint strip
	var hint := SpaceUI.make_hud_label(11, ED_DIM, true)
	hint.text = "L-DRAG: ORBIT   ·   R-DRAG / WASD: PAN   ·   SCROLL: ZOOM   ·   CLICK: SELECT   ·   DBL-CLICK / K: SYSTEM MAP   ·   C: CENTER"
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = SIDEBAR_W + 18
	hint.offset_top = -26
	hint.offset_bottom = -6
	_galaxy_root.add_child(hint)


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
	_grid_mi = MeshInstance3D.new()
	_grid_mi.mesh = im
	_grid_mi.material_override = _unshaded_line_mat(Color.WHITE, true)
	_viewport.add_child(_grid_mi)

	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var ring_col := Color(0.45, 0.34, 0.22, 0.22)
	for r in [5.0, 10.0, 15.0, 20.0, 25.0, 30.0, 35.0]:  # the frontier runs out to ~36 LY
		var segs := 96
		for i in segs:
			var a0 := TAU * float(i) / float(segs)
			var a1 := TAU * float(i + 1) / float(segs)
			im.surface_set_color(ring_col)
			im.surface_add_vertex(Vector3(cos(a0) * r, 0.0, sin(a0) * r))
			im.surface_set_color(ring_col)
			im.surface_add_vertex(Vector3(cos(a1) * r, 0.0, sin(a1) * r))
	var spoke_col := Color(0.40, 0.32, 0.22, 0.14)
	for i in 12:
		var a := TAU * float(i) / 12.0
		im.surface_set_color(spoke_col)
		im.surface_add_vertex(Vector3.ZERO)
		im.surface_set_color(spoke_col)
		im.surface_add_vertex(Vector3(cos(a) * 35.0, 0.0, sin(a) * 35.0))
	im.surface_end()


func _build_stems_and_edges() -> void:
	_stems_mesh = ImmediateMesh.new()
	var stems_mi := MeshInstance3D.new()
	stems_mi.mesh = _stems_mesh
	stems_mi.material_override = _unshaded_line_mat(Color.WHITE, true)
	_viewport.add_child(stems_mi)

	_edges_mesh = ImmediateMesh.new()
	_edges_mi = MeshInstance3D.new()
	_edges_mi.mesh = _edges_mesh
	_edges_mi.material_override = _unshaded_line_mat(Color.WHITE, true)
	_viewport.add_child(_edges_mi)

	_route_mesh = ImmediateMesh.new()
	var route_mi := MeshInstance3D.new()
	route_mi.mesh = _route_mesh
	route_mi.material_override = _unshaded_line_mat(Color.WHITE, false)
	_viewport.add_child(route_mi)

	_rebuild_edges_and_stems()
	_rebuild_route_mesh()


func _build_territory_bubbles() -> void:
	_bubbles_root = Node3D.new()
	_bubbles_root.name = "TerritoryBubbles"
	_viewport.add_child(_bubbles_root)

	var bubble_shader := load("res://shaders/galaxy_territory_bubble.gdshader") as Shader
	var systems: Dictionary = galaxy["systems"]
	var by_faction: Dictionary = {}
	for name in _order:
		var info: Dictionary = systems[name]
		var fid := String(info["faction"])
		if fid == "UNCLAIMED" or not bool(info["inhabited"]):
			continue
		if not by_faction.has(fid):
			by_faction[fid] = []
		(by_faction[fid] as Array).append(info)

	for fid in by_faction.keys():
		var list: Array = by_faction[fid]
		var fcol := GalaxyNetwork.faction_color(String(fid))
		var sphere := SphereMesh.new()
		sphere.radius = 2.2
		sphere.height = 4.4
		sphere.radial_segments = 18
		sphere.rings = 10
		if bubble_shader != null:
			var sm := ShaderMaterial.new()
			sm.shader = bubble_shader
			sm.set_shader_parameter("bubble_color", fcol)
			sm.set_shader_parameter("fill_alpha", 0.018)
			sm.set_shader_parameter("rim_alpha", 0.13)
			sm.set_shader_parameter("rim_power", 2.4)
			sphere.material = sm
		else:
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(fcol.r, fcol.g, fcol.b, 0.14)
			sphere.material = mat

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = sphere
		mm.instance_count = list.size()
		for i in list.size():
			var info: Dictionary = list[i]
			var p := _map_pos(info["pos"] as Vector3)
			var sc := 1.22 if GalaxyNetwork.ANCHOR_SYSTEMS.has(String(info["name"])) else 0.95
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), p))

		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		_bubbles_root.add_child(mmi)

	_sync_layer_visibility()


func _sync_layer_visibility() -> void:
	if _bubbles_root != null:
		_bubbles_root.visible = show_bubbles and (color_mode == ColorMode.FACTION)
	if _edges_mi != null:
		_edges_mi.visible = show_edges
	if _grid_mi != null:
		_grid_mi.visible = show_grid


func _build_star_multimesh() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.26
	sphere.height = 0.52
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
	_ring_here = _make_ring(0.58, ED_CYAN)
	_viewport.add_child(_ring_here)
	_ring_sel = _make_ring(0.82, ED_ORANGE_HI)
	_viewport.add_child(_ring_sel)


func _make_ring(radius: float, col: Color) -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.85
	torus.outer_radius = radius
	torus.rings = 28
	torus.ring_segments = 8
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	torus.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	return mi


func _star_display_color(info: Dictionary) -> Color:
	if _is_uncharted(info):
		var grey := GalaxyNetwork.faction_color(Frontier.FACTION_ID) * 0.55
		if color_mode == ColorMode.SPECTRAL:
			return StarSystems.star_color(String(info["spect"])).lerp(grey, 0.5) * 0.7
		return grey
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
		var s := 1.48 if name == "Sol" else (1.16 if bool(info["inhabited"]) else 0.72)
		if _is_uncharted(info):
			s = 0.5
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), p))
		mm.set_instance_color(i, _star_display_color(info) * 1.25)
	_rebuild_edges_and_stems()
	_sync_layer_visibility()


func _rebuild_edges_and_stems() -> void:
	var systems: Dictionary = galaxy["systems"]
	var edges: Array = galaxy["edges"]

	_stems_mesh.clear_surfaces()
	_stems_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for name in _order:
		var info: Dictionary = systems[name]
		var p := _map_pos(info["pos"] as Vector3)
		var c := _star_display_color(info)
		var stem_a := 0.14 if _is_uncharted(info) else 0.30
		var top_col := Color(c.r, c.g, c.b, stem_a)
		var bot_col := Color(c.r, c.g, c.b, stem_a * 0.2)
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
		var col := Color(1.0, 0.68, 0.28, 0.82) if hot else Color(0.32, 0.48, 0.68, 0.22)
		_edges_mesh.surface_set_color(col)
		_edges_mesh.surface_add_vertex(pa)
		_edges_mesh.surface_set_color(col)
		_edges_mesh.surface_add_vertex(pb)
	_edges_mesh.surface_end()


func _rebuild_route_mesh() -> void:
	_route_mesh.clear_surfaces()
	var active := _preview_route if not _preview_route.is_empty() else _preview_drive_route
	var hops: Array = active.get("hops", GameState.plotted_route)
	if hops.size() < 2:
		return
	var systems: Dictionary = galaxy["systems"]
	_route_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var col := Color(0.28, 0.90, 1.0, 1.0) if active.is_empty() else Color(1.0, 0.72, 0.18, 1.0)
	for i in range(hops.size() - 1):
		var a := String(hops[i])
		var b := String(hops[i + 1])
		if not systems.has(a) or not systems.has(b):
			continue
		var pa := _map_pos(systems[a]["pos"] as Vector3)
		var pb := _map_pos(systems[b]["pos"] as Vector3)
		for off in [Vector3.ZERO, Vector3(0.0, 0.04, 0.0), Vector3(0.04, 0.0, 0.0)]:
			_route_mesh.surface_set_color(col)
			_route_mesh.surface_add_vertex(pa + off)
			_route_mesh.surface_set_color(col)
			_route_mesh.surface_add_vertex(pb + off)
	_route_mesh.surface_end()


# ---------------------------------------------------------------------------
# Left Universal Cartographics Sidebar (Elite Dangerous Image 2 style)
# ---------------------------------------------------------------------------

func _build_sidebar() -> void:
	# Coalition house panel (chamfered obsidian, amber anchor), not the old square Elite-orange frame.
	var panel := SpaceUI.make_panel(SpaceUI.COL_AMBER, ED_BG)
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_right = SIDEBAR_W
	_galaxy_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# UC Header
	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	vbox.add_child(hdr_row)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 0)
	hdr_row.add_child(title_col)

	var uc_top := SpaceUI.make_label(10, ED_DIM, true)
	uc_top.text = "COALITION"
	title_col.add_child(uc_top)
	var uc_bot := SpaceUI.make_label(14, ED_TEXT, true)
	uc_bot.text = "ASTROGRAPHY"
	title_col.add_child(uc_bot)

	var vsep := ColorRect.new()
	vsep.custom_minimum_size = Vector2(1, 28)
	vsep.color = ED_ORANGE
	hdr_row.add_child(vsep)

	_clock_lbl = SpaceUI.make_label(11, ED_ORANGE_HI, true)
	_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hdr_row.add_child(_clock_lbl)

	# Balance readout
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

	# 4 ED white-block tabs: INFO | NAVIGATION | VIEW | OPTIONS
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 4)
	vbox.add_child(tab_row)
	for pair in [["INFO", SidebarTab.INFO], ["NAV", SidebarTab.NAVIGATION], ["VIEW", SidebarTab.VIEW], ["OPT", SidebarTab.OPTIONS]]:
		var btn := Button.new()
		btn.text = String(pair[0])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tid := int(pair[1])
		btn.pressed.connect(func() -> void:
			active_tab = tid
			_update_tab_styles()
			_rebuild_sidebar_content()
		)
		_tab_btns[tid] = btn
		tab_row.add_child(btn)

	vbox.add_child(_make_divider(ED_ORANGE))

	# Scrollable tab body
	_sidebar_scroll = ScrollContainer.new()
	_sidebar_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_sidebar_scroll)

	_sidebar_content = VBoxContainer.new()
	_sidebar_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sidebar_content.add_theme_constant_override("separation", 7)
	_sidebar_scroll.add_child(_sidebar_content)

	vbox.add_child(_make_divider(ED_ORANGE_DIM))

	# Persistent quick System Map + Exit buttons at bottom
	var sys_btn := Button.new()
	sys_btn.text = "OPEN SYSTEM MAP [K]"
	_style_ed_button(sys_btn, ED_CYAN, true)
	sys_btn.pressed.connect(func() -> void: open_system_map(selected_name))
	vbox.add_child(sys_btn)

	var exit_btn := Button.new()
	exit_btn.text = "EXIT [ESC]"
	_style_ed_button(exit_btn, SpaceUI.COL_RED, false)
	exit_btn.pressed.connect(_request_close)
	vbox.add_child(exit_btn)

	_update_tab_styles()
	_update_header()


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


func _update_header() -> void:
	if _clock_lbl != null:
		var dt := Time.get_time_dict_from_system()
		_clock_lbl.text = "%02d:%02d:%02d" % [int(dt["hour"]), int(dt["minute"]), int(dt["second"])]
	if _balance_lbl != null:
		_balance_lbl.text = "%d CR" % GameState.credits


func _add_section(title: String) -> void:
	var lbl := SpaceUI.make_label(11, ED_ORANGE_HI, true)
	lbl.text = title
	_sidebar_content.add_child(lbl)
	_sidebar_content.add_child(_make_divider(ED_ORANGE_DIM))


func _add_kv(k: String, v: String, v_col: Color = ED_TEXT) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var kl := SpaceUI.make_label(11, ED_DIM, true)
	kl.text = k
	kl.custom_minimum_size = Vector2(108, 0)
	row.add_child(kl)
	var vl := SpaceUI.make_label(11, v_col, true)
	vl.text = v
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(vl)
	_sidebar_content.add_child(row)


func _rebuild_sidebar_content() -> void:
	if _sidebar_content == null or galaxy.is_empty():
		return
	for c in _sidebar_content.get_children():
		c.queue_free()
	_search_edit = null

	var systems: Dictionary = galaxy["systems"]
	var cur_name := GameState.current_system if systems.has(GameState.current_system) else StarSystems.HOME
	var info: Dictionary = systems.get(selected_name, systems[cur_name])

	match active_tab:
		SidebarTab.NAVIGATION:
			_add_section("SEARCH")
			var srow := HBoxContainer.new()
			srow.add_theme_constant_override("separation", 4)
			_sidebar_content.add_child(srow)
			_search_edit = LineEdit.new()
			_search_edit.placeholder_text = "ENTER SYSTEM NAME"
			_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var esb := StyleBoxFlat.new()
			esb.bg_color = SpaceUI.COL_WELL
			esb.border_color = ED_TEXT
			esb.set_border_width_all(1)
			esb.content_margin_left = 8
			esb.content_margin_right = 8
			_search_edit.add_theme_stylebox_override("normal", esb)
			_search_edit.add_theme_stylebox_override("focus", esb)
			_search_edit.add_theme_font_size_override("font_size", 11)
			_search_edit.add_theme_color_override("font_color", ED_TEXT)
			_search_edit.text_submitted.connect(_on_search_submitted)
			srow.add_child(_search_edit)

			var go_btn := Button.new()
			go_btn.text = ">"
			_style_ed_button(go_btn, ED_ORANGE, false)
			for st_name in ["normal", "hover", "focus", "pressed", "disabled"]:
				var gsb := go_btn.get_theme_stylebox(st_name) as StyleBoxFlat
				if gsb != null:
					gsb.content_margin_left = 8
					gsb.content_margin_right = 8
			go_btn.pressed.connect(func() -> void: _on_search_submitted(_search_edit.text))
			srow.add_child(go_btn)

			_add_section("ROUTE")
			_add_kv("CURRENT LOC", StarSystems.system_label(cur_name).to_upper(), ED_CYAN)
			_add_kv("SELECTED LOC", String(info["label"]).to_upper(), ED_ORANGE_HI)
			var nav_wc := SystemLore.world_card(selected_name)
			var nav_hex := HexChart.hex_code(HexChart.hex_of_pos(info["pos"] as Vector3))
			var nav_tz := String(nav_wc.get("travel_zone", "GREEN"))
			var nav_tz_col := SpaceUI.COL_RED if nav_tz == "RED" else (ED_ORANGE_HI if nav_tz == "AMBER" else SpaceUI.COL_GREEN)
			_add_kv("WORLD CARD", "HEX %s · %s" % [nav_hex, String(nav_wc.get("uwp_line", ""))], nav_tz_col)

			_add_section("JUMP DATA")
			var eco_btn := Button.new()
			eco_btn.text = ("%s ECONOMICAL ROUTES" % ("[■]" if not fastest_routes else "[ ]"))
			_style_ed_button(eco_btn, ED_ORANGE if not fastest_routes else ED_DIM, not fastest_routes)
			eco_btn.pressed.connect(func() -> void:
				fastest_routes = false
				_select_system(selected_name)
			)
			_sidebar_content.add_child(eco_btn)

			var fast_btn := Button.new()
			fast_btn.text = ("%s FASTEST ROUTES" % ("[■]" if fastest_routes else "[ ]"))
			_style_ed_button(fast_btn, ED_ORANGE if fastest_routes else ED_DIM, fastest_routes)
			fast_btn.pressed.connect(func() -> void:
				fastest_routes = true
				_select_system(selected_name)
			)
			_sidebar_content.add_child(fast_btn)

			var cargo_used := 0
			for v in GameState.cargo.values():
				cargo_used += int(v)
			_add_kv("CARGO MASS", "%d / %d TONNES" % [cargo_used, GameState.cargo_cap])
			_add_kv("JUMP RANGE", "%.2f LY" % GameState.jump_range_ly(), ED_CYAN)
			_add_kv("FUEL RESERVE", "%d%%" % GameState.fuel_pct, ED_ORANGE_HI if GameState.fuel_pct > 25 else SpaceUI.COL_RED)

			# Route readout & action buttons (gate route, or FSD drive route when uncharted/direct)
			var shown_route: Dictionary = _preview_drive_route if (not _preview_drive_route.is_empty() and (_preview_route.is_empty() or _is_uncharted(info))) else _preview_route
			if shown_route.is_empty():
				shown_route = _preview_drive_route
			var hops: Array = shown_route.get("hops", [])
			var route_lbl := SpaceUI.make_label(11, ED_ORANGE_HI, true)
			route_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var can_plot := false
			var can_lock := false
			if selected_name == cur_name:
				route_lbl.text = "CURRENT SYSTEM LOCATION"
				can_lock = GameState.next_route_hop() != ""
			elif hops.size() >= 2:
				var hop_labels: PackedStringArray = []
				for h in hops:
					hop_labels.append(StarSystems.system_label(String(h)).to_upper())
				var fuel := int(shown_route["total_fuel"])
				var ly := float(shown_route["total_ly"])
				var mode_tag := " [FSD]" if bool(shown_route.get("requires_drive", false)) else ""
				var warn := " [LOW FUEL]" if fuel > GameState.fuel_pct else ""
				route_lbl.text = "%d HOPS · %.1f LY · %d%% FUEL%s%s\n%s" % [hops.size() - 1, ly, fuel, mode_tag, warn, " -> ".join(hop_labels)]
				if fuel > GameState.fuel_pct:
					route_lbl.add_theme_color_override("font_color", SpaceUI.COL_RED)
				can_plot = true
				can_lock = true
			elif _is_uncharted(info):
				route_lbl.text = "UNCHARTED SYSTEM - OUT OF FSD RANGE (MAX %.1f LY)" % GameState.jump_range_ly()
			else:
				route_lbl.text = "NO GATE ROUTE AVAILABLE"
			_sidebar_content.add_child(route_lbl)

			var plot_btn := Button.new()
			plot_btn.text = "PLOT JUMP ROUTE"
			plot_btn.disabled = not can_plot
			_style_ed_button(plot_btn, ED_ORANGE, true)
			plot_btn.pressed.connect(_on_plot_pressed)
			_sidebar_content.add_child(plot_btn)

			var target_btn := Button.new()
			target_btn.text = "LOCK NEXT JUMP & FLY"
			target_btn.disabled = not can_lock
			_style_ed_button(target_btn, SpaceUI.COL_GREEN, true)
			target_btn.pressed.connect(_on_target_gate_pressed)
			_sidebar_content.add_child(target_btn)

			_add_section("DIRECT JUMP GATES")
			var neighbor_list: Array = (galaxy["links"] as Dictionary).get(selected_name, [])
			for nb in neighbor_list:
				var nb_name := String(nb)
				var seg_ly := (info["pos"] as Vector3).distance_to(systems[nb_name]["pos"] as Vector3)
				var btn := Button.new()
				btn.text = "%s  (%.1f LY · %d%% · PIRATES %s)" % [StarSystems.system_label(nb_name).to_upper(), seg_ly,
				Economy.jump_fuel_pct(seg_ly), SystemLore.pirate_risk_label(nb_name)]
				_style_ed_button(btn, ED_DIM, false)
				btn.pressed.connect(func() -> void:
					_center_on(nb_name, false)
					_select_system(nb_name)
				)
				_sidebar_content.add_child(btn)

		SidebarTab.INFO:
			if _is_uncharted(info) and not Frontier.has_survey_data(selected_name, GameState.surveyed_systems):
				_add_uncharted_info(info, systems[cur_name]["pos"] as Vector3)
				return
			var wc := SystemLore.world_card(selected_name)
			var hex_str := HexChart.hex_code(HexChart.hex_of_pos(info["pos"] as Vector3))
			_add_section("%s  //  HEX %s" % [String(info["label"]).to_upper(), hex_str])
			var fcol := GalaxyNetwork.faction_color(String(info["faction"]))
			var gov := SystemLore.government_info(selected_name)
			var pop := SystemLore.population_info(selected_name)
			var cur_pos := systems[cur_name]["pos"] as Vector3
			var dist_here := cur_pos.distance_to(info["pos"] as Vector3)

			var sp_info: Dictionary = wc.get("starport_info", {})
			var tzone := String(wc.get("travel_zone", "GREEN"))
			var tz_col := SpaceUI.COL_RED if tzone == "RED" else (ED_ORANGE_HI if tzone == "AMBER" else SpaceUI.COL_GREEN)
			_add_kv("STARPORT", String(sp_info.get("label", "Class C")).to_upper(), ED_ORANGE_HI)
			_add_kv("LAW LEVEL", "%d — %s" % [int(wc.get("law_level", 4)), String(wc.get("law_label", "MODERATE"))])
			_add_kv("TRAVEL ZONE", tzone, tz_col)
			_add_kv("GAS GIANT", "YES (FUEL SCOOPING)" if bool(wc.get("gas_giant", false)) else "NONE", ED_CYAN if bool(wc.get("gas_giant", false)) else ED_DIM)

			var wc_tags: Array = wc.get("tags", [])
			if not wc_tags.is_empty():
				var tag_row := HBoxContainer.new()
				tag_row.add_theme_constant_override("separation", 6)
				for td in wc_tags:
					var badge := SpaceUI.make_badge(String((td as Dictionary).get("name", "")).to_upper(), SpaceUI.COL_AMBER, SpaceUI.COL_INK, 10, 6, 2)
					tag_row.add_child(badge)
				_sidebar_content.add_child(tag_row)
				for td in wc_tags:
					var td_lbl := SpaceUI.make_label(11, ED_DIM)
					td_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					td_lbl.text = "• %s: %s" % [String((td as Dictionary).get("name", "")), String((td as Dictionary).get("desc", ""))]
					_sidebar_content.add_child(td_lbl)
			_sidebar_content.add_child(_make_divider(ED_ORANGE_DIM))

			_add_kv("ALLEGIANCE", GalaxyNetwork.faction_name(String(info["faction"])).to_upper(), fcol)
			_add_kv("GOVERNMENT", String(gov["name"]).to_upper())
			_add_kv("SECURITY", String(info["security"]).to_upper())
			_add_kv("STAR CLASS", "%s (%.2f LY)" % [String(info["spect"]) if String(info["spect"]) != "" else "M?", dist_here])
			var body_count := int(info["planet_count"])
			if _is_uncharted(info) and GameState.surveyed_systems.has(selected_name):
				body_count = int((GameState.surveyed_systems[selected_name] as Dictionary).get("bodies", 0))
			_add_kv("BODIES", "%d PLANETS · %d COMP" % [body_count, (info["companions"] as Array).size()])
			if bool(info["inhabited"]):
				var tl := Economy.tech_level(selected_name)
				var illegal := SystemLore.illegal_goods(selected_name)
				_add_kv("ECONOMY", "%s (TL %d)" % [String(info["economy"]).to_upper(), tl])
				_add_kv("POPULATION", String(pop["pop_text"]).to_upper())
				_add_kv("STARPORT", String(info["station_name"]).to_upper(), ED_CYAN)
				_add_kv("PROHIBITED", ", ".join(illegal).to_upper() if not illegal.is_empty() else "NONE")
			else:
				_add_kv("STATUS", "SURVEYED FRONTIER" if Frontier.has_survey_data(selected_name, GameState.surveyed_systems) else "UNINHABITED FRONTIER")

			_sidebar_content.add_child(_make_divider(ED_ORANGE_DIM))
			var blurb := SpaceUI.make_label(11, ED_DIM)
			blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			blurb.text = SystemLore.blurb(selected_name, GameState.surveyed_systems)
			_sidebar_content.add_child(blurb)

			if bool(info["inhabited"]):
				var rumor := Economy.market_rumor(selected_name, GameState.market_day)
				if not rumor.is_empty():
					var r_lbl := SpaceUI.make_label(11, ED_ORANGE_HI, true)
					r_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					r_lbl.text = "WIRE: " + String(rumor["headline"]).to_upper()
					_sidebar_content.add_child(r_lbl)

			if bool(info["inhabited"]) and selected_name != cur_name:
				var day := GameState.market_day
				var trade_lines := PackedStringArray()
				for item in Economy.COMMODITIES:
					var held := int(GameState.cargo.get(item, 0))
					if held > 0:
						var net := Economy.sell_price(selected_name, item, day) - GameState.avg_cost(item)
						if net > 0:
							trade_lines.append("HOLD %dT %s -> +%d CR/T" % [held, String(item).to_upper(), net])
				for row: Dictionary in Economy.best_trades(cur_name, selected_name, day, 2):
					trade_lines.append("BUY %s (%d) -> %d (+%d/T)" % [String(row["item"]).to_upper(), int(row["buy"]), int(row["sell"]), int(row["profit"])])
				if not trade_lines.is_empty():
					_add_section("TRADE INTEL")
					var tr_lbl := SpaceUI.make_label(11, SpaceUI.COL_GREEN)
					tr_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					tr_lbl.text = "\n".join(trade_lines)
					_sidebar_content.add_child(tr_lbl)

			var zone_lines := ResourceZones.map_zone_summaries(selected_name)
			if not zone_lines.is_empty():
				_add_section("RESOURCE ZONES")
				var rz_lbl := SpaceUI.make_label(11, ED_TEXT)
				rz_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				rz_lbl.text = "\n".join(zone_lines)
				_sidebar_content.add_child(rz_lbl)

		SidebarTab.VIEW:
			_add_section("MAP CONFIGURATION")
			for pair in [["POWERPLAY / FACTION", ColorMode.FACTION], ["ECONOMY TYPE", ColorMode.ECONOMY], ["SPECTRAL CLASS", ColorMode.SPECTRAL]]:
				var m := int(pair[1])
				var b := Button.new()
				b.text = ("%s %s" % ["[■]" if color_mode == m else "[ ]", String(pair[0])])
				_style_ed_button(b, ED_ORANGE if color_mode == m else ED_DIM, color_mode == m)
				b.pressed.connect(func() -> void:
					color_mode = m
					_refresh_star_colors()
					_rebuild_sidebar_content()
					_label_overlay.queue_redraw()
				)
				_sidebar_content.add_child(b)

			_add_section("OVERLAY LAYERS")
			_add_toggle_btn("TERRITORY BUBBLES", show_bubbles, func() -> void:
				show_bubbles = not show_bubbles
				_sync_layer_visibility()
				_rebuild_sidebar_content()
			)
			_add_toggle_btn("JUMP GATE WEB", show_edges, func() -> void:
				show_edges = not show_edges
				_sync_layer_visibility()
				_rebuild_sidebar_content()
			)
			_add_toggle_btn("GALACTIC GRID", show_grid, func() -> void:
				show_grid = not show_grid
				_sync_layer_visibility()
				_rebuild_sidebar_content()
			)
			_add_toggle_btn("SYSTEM LABELS", show_labels, func() -> void:
				show_labels = not show_labels
				_label_overlay.queue_redraw()
				_rebuild_sidebar_content()
			)

		SidebarTab.OPTIONS:
			_add_section("NAVIGATION SHORTCUTS")
			var c_cur := Button.new()
			c_cur.text = "CENTER ON CURRENT SYSTEM [C]"
			_style_ed_button(c_cur, ED_ORANGE, false)
			c_cur.pressed.connect(func() -> void:
				_center_on(cur_name, false)
				_select_system(cur_name)
			)
			_sidebar_content.add_child(c_cur)

			var c_sol := Button.new()
			c_sol.text = "CENTER ON SOL"
			_style_ed_button(c_sol, ED_DIM, false)
			c_sol.pressed.connect(func() -> void:
				_center_on(StarSystems.HOME, false)
				_select_system(StarSystems.HOME)
			)
			_sidebar_content.add_child(c_sol)

			var r_cam := Button.new()
			r_cam.text = "RESET CAMERA ANGLE"
			_style_ed_button(r_cam, ED_DIM, false)
			r_cam.pressed.connect(func() -> void:
				_yaw = -0.65
				_pitch = 0.54
				_dist = 28.0
			)
			_sidebar_content.add_child(r_cam)


## Frontier star: only what the catalog says (name, class, distance). Planets and lore wait for a survey.
func _add_uncharted_info(info: Dictionary, cur_pos: Vector3) -> void:
	_add_section(String(info["label"]).to_upper())
	var grey := GalaxyNetwork.faction_color(Frontier.FACTION_ID)
	_add_kv("ALLEGIANCE", GalaxyNetwork.faction_name(Frontier.FACTION_ID).to_upper(), grey)
	var spect := String(info["spect"])
	_add_kv("STAR CLASS", "%s (%.2f LY)" % [spect if spect != "" else "?", cur_pos.distance_to(info["pos"] as Vector3)])
	_add_kv("FROM SOL", "%.1f LY" % float(info["dist_sol"]))
	_add_kv("STATUS", Frontier.STATUS_TEXT, grey)
	_sidebar_content.add_child(_make_divider(ED_ORANGE_DIM))
	var note := SpaceUI.make_label(11, ED_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.text = SystemLore.blurb(selected_name)
	_sidebar_content.add_child(note)


func _add_toggle_btn(label: String, state: bool, cb: Callable) -> void:
	var b := Button.new()
	b.text = "%s %s" % ["[■]" if state else "[ ]", label]
	_style_ed_button(b, ED_CYAN if state else ED_DIM, state)
	b.pressed.connect(cb)
	_sidebar_content.add_child(b)


func _on_search_submitted(query: String) -> void:
	var q := query.strip_edges().to_lower()
	if q == "":
		return
	var systems: Dictionary = galaxy["systems"]
	var exact := ""
	var partial := ""
	for name in _order:
		var lbl := String(systems[name]["label"]).to_lower()
		var raw := name.to_lower()
		if lbl == q or raw == q:
			exact = name
			break
		if partial == "" and (lbl.contains(q) or raw.contains(q)):
			partial = name
	var found := exact if exact != "" else partial
	if found != "":
		_center_on(found, false)
		_select_system(found)
		Sfx.ui("select")


func _center_on(star_name: String, instant: bool) -> void:
	var systems: Dictionary = galaxy["systems"]
	if not systems.has(star_name):
		return
	if _hex != null:
		_hex.center_on(star_name)
	var p := _map_pos(systems[star_name]["pos"] as Vector3)
	_target_goal = p
	if instant:
		_target = p


func _select_system(star_name: String) -> void:
	var systems: Dictionary = galaxy["systems"]
	if not systems.has(star_name):
		return
	selected_name = star_name
	var cur_name := GameState.current_system if systems.has(GameState.current_system) else StarSystems.HOME
	_preview_route = GalaxyNetwork.find_route(cur_name, star_name, galaxy, fastest_routes)
	var st := GameState.ship_stats()
	_preview_drive_route = GalaxyNetwork.find_drive_route(
		cur_name, star_name, float(st["jump_range_ly"]), galaxy, fastest_routes,
		st["jump"], float(st["mass"]), float(st["fuel_cap_t"])
	)
	_sync_hex(cur_name, float(st["jump_range_ly"]))
	_rebuild_sidebar_content()
	_rebuild_edges_and_stems()
	_rebuild_route_mesh()
	_label_overlay.queue_redraw()


func _sync_hex(cur_name: String, jump_ly: float) -> void:
	if _hex == null:
		return
	var active := _preview_route if not _preview_route.is_empty() else _preview_drive_route
	_hex.set_state(selected_name, cur_name, jump_ly, active.get("hops", []))


## Hex click: a second click on the same star within 0.38 s opens its System Map.
func _on_hex_picked(star_name: String) -> void:
	var now := Time.get_ticks_msec() * 0.001
	if star_name == _last_click_star and (now - _last_click_time) < 0.38:
		_select_system(star_name)
		open_system_map(star_name)
		_last_click_star = ""
		return
	_last_click_star = star_name
	_last_click_time = now
	_select_system(star_name)
	Sfx.ui("select")


func _on_plot_pressed() -> void:
	var active := _preview_route if not _preview_route.is_empty() else _preview_drive_route
	var hops: Array = active.get("hops", [])
	if hops.size() < 2:
		return
	var typed: Array[String] = []
	for h in hops:
		typed.append(String(h))
	GameState.plotted_route = typed
	GameState.jump_target_name = StarSystems.system_label(selected_name)
	GameState.jump_destination = GameState.next_route_hop()
	_rebuild_route_mesh()
	Sfx.ui("select")


func _on_target_gate_pressed() -> void:
	var active := _preview_route if not _preview_route.is_empty() else _preview_drive_route
	var hops: Array = active.get("hops", [])
	if hops.size() >= 2:
		_on_plot_pressed()
	var next_hop := GameState.next_route_hop()
	if next_hop != "":
		GameState.jump_destination = next_hop
		route_targeted.emit(next_hop)
		drive_jump_targeted.emit(next_hop)
		if overlay_mode:
			_request_close()


func _request_close() -> void:
	closed.emit()


func _process(delta: float) -> void:
	if not visible or not _galaxy_root.visible:
		return
	_pulse_t += delta
	_update_header()

	# Keyboard pan (skip when typing in search box)
	var typing := (_search_edit != null and is_instance_valid(_search_edit) and _search_edit.has_focus())
	if not typing:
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
	if not visible or not _galaxy_root.visible:
		return
	var typing := (_search_edit != null and is_instance_valid(_search_edit) and _search_edit.has_focus())
	# Arrows / D-pad walk the hex cursor: up/down = N/S, right/left = NE/NW. Landing on a star selects it.
	if _hex != null and not typing:
		var dir := ""
		if event.is_action_pressed("ui_up"):
			dir = "N"
		elif event.is_action_pressed("ui_down"):
			dir = "S"
		elif event.is_action_pressed("ui_right"):
			dir = "NE"
		elif event.is_action_pressed("ui_left"):
			dir = "NW"
		if dir != "":
			var pick := _hex.move_cursor(dir)
			if pick != "":
				_select_system(pick)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_request_close()
		elif not typing and event.keycode == KEY_M:
			get_viewport().set_input_as_handled()
			_request_close()
		elif not typing and (event.keycode == KEY_C or event.keycode == KEY_HOME):
			var cur := GameState.current_system if galaxy["systems"].has(GameState.current_system) else StarSystems.HOME
			_center_on(cur, false)
			_select_system(cur)
			get_viewport().set_input_as_handled()
		elif not typing and event.keycode == KEY_K:
			get_viewport().set_input_as_handled()
			open_system_map(selected_name)


func _on_viewport_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_dist = clampf(_dist * 0.88, 4.0, 72.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_dist = clampf(_dist * 1.14, 4.0, 72.0)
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
		var now := Time.get_ticks_msec() * 0.001
		if best_name == _last_click_star and (now - _last_click_time) < 0.38:
			_select_system(best_name)
			open_system_map(best_name)
			_last_click_star = ""
			return
		_last_click_star = best_name
		_last_click_time = now
		_select_system(best_name)
		Sfx.ui("select")


func _draw_labels() -> void:
	if _cam == null or galaxy.is_empty() or not show_labels:
		return
	var font := ThemeDB.fallback_font
	var systems: Dictionary = galaxy["systems"]
	var cur := GameState.current_system
	var route_hops: Array = _preview_route.get("hops", GameState.plotted_route)

	for name in _order:
		var info: Dictionary = systems[name]
		var is_special := (name == selected_name or name == cur or route_hops.has(name) or GalaxyNetwork.ANCHOR_SYSTEMS.has(name))
		var uncharted := _is_uncharted(info)
		var wp := _map_pos(info["pos"] as Vector3)
		if _cam.is_position_behind(wp):
			continue
		var cam_d := _cam.position.distance_to(wp)
		if not is_special and cam_d > (12.0 if uncharted else 18.0):
			continue
		var sp := _cam.unproject_position(wp)
		if sp.x < 4.0 or sp.x > _label_overlay.size.x - 4.0 or sp.y < 14.0 or sp.y > _label_overlay.size.y - 28.0:
			continue
		var text := String(info["label"]).to_upper()
		var col := Color(0.82, 0.86, 0.92, 0.72)
		var fsize := 10
		if uncharted:
			text = "%s  %s" % [text, String(info["spect"])]
			col = Color(0.55, 0.60, 0.68, 0.55)
			fsize = 9
		if name == selected_name:
			col = ED_ORANGE_HI
			fsize = 13
		elif name == cur:
			col = ED_CYAN
			fsize = 13
			text = "* " + text
		elif route_hops.has(name):
			col = Color(1.0, 0.88, 0.35, 0.95)
			fsize = 12
		var lx := 9.0
		if name == selected_name or name == cur:
			var ring_r := 0.9 if name == selected_name else 0.66
			var edge := _cam.unproject_position(wp + _cam.global_transform.basis.x * ring_r)
			lx = maxf(lx, sp.distance_to(edge) + 6.0)
		_label_overlay.draw_string(font, sp + Vector2(lx, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)
