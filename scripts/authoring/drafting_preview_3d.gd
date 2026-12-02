class_name DraftingPreview3D
extends PanelContainer

## Live 3D preview pane for the Drafting Table, powered by the real in-game meshers:
## - Ship mode: ShipHullMesher (outer hull) and ShipInteriorMesher (walkable interior).
## - Site / Outpost mode: SiteZone (procedural concourse/outpost geometry).

const DraftingDocRef := preload("res://scripts/authoring/drafting_doc.gd")
const ShipHullMesherRef := preload("res://scripts/ship/ship_hull_mesher.gd")
const ShipInteriorMesherRef := preload("res://scripts/ship/ship_interior_mesher.gd")
const SiteZoneRef := preload("res://scripts/site/site_zone.gd")

var ship_view_mode: String = "hull"  # "hull" | "interior"

var _svc: SubViewportContainer = null
var _vp: SubViewport = null
var _world_root: Node3D = null
var _model_root: Node3D = null
var _cam_pivot: Node3D = null
var _cam: Camera3D = null
var _status_lbl: Label = null
var _hull_btn: Button = null
var _int_btn: Button = null

var _yaw: float = 0.65
var _pitch: float = -0.42
var _dist: float = 28.0
var _target: Vector3 = Vector3.ZERO
var _orbiting: bool = false
var _panning: bool = false
var _last_doc: DraftingDocRef = null
var _last_validation: Dictionary = {}


func _ready() -> void:
	add_theme_stylebox_override("panel", SpaceUI.make_panel_style(SpaceUI.COL_CYAN, SpaceUI.COL_WELL, 3))
	_build_ui()
	_build_world()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 4)
	add_child(root)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	root.add_child(bar)

	var title := SpaceUI.make_label(13, SpaceUI.COL_CYAN, true)
	title.text = "LIVE 3D PREVIEW"
	bar.add_child(title)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sp)

	_hull_btn = Button.new()
	_hull_btn.text = "HULL"
	_hull_btn.custom_minimum_size = Vector2(68, 26)
	SpaceUI.style_button(_hull_btn, SpaceUI.COL_AMBER, true)
	_hull_btn.add_theme_font_size_override("font_size", 12)
	_hull_btn.pressed.connect(func() -> void:
		ship_view_mode = "hull"
		_sync_mode_buttons()
		if _last_doc != null:
			rebuild(_last_doc, _last_validation))
	bar.add_child(_hull_btn)

	_int_btn = Button.new()
	_int_btn.text = "INTERIOR"
	_int_btn.custom_minimum_size = Vector2(82, 26)
	SpaceUI.style_button(_int_btn, SpaceUI.COL_SILVER, false)
	_int_btn.add_theme_font_size_override("font_size", 12)
	_int_btn.pressed.connect(func() -> void:
		ship_view_mode = "interior"
		_sync_mode_buttons()
		if _last_doc != null:
			rebuild(_last_doc, _last_validation))
	bar.add_child(_int_btn)

	var reset_btn := Button.new()
	reset_btn.text = "RESET CAM"
	reset_btn.custom_minimum_size = Vector2(88, 26)
	SpaceUI.style_button(reset_btn, SpaceUI.COL_SILVER, false)
	reset_btn.add_theme_font_size_override("font_size", 12)
	reset_btn.pressed.connect(reset_camera)
	bar.add_child(reset_btn)

	_svc = SubViewportContainer.new()
	_svc.stretch = true
	_svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_svc.mouse_filter = Control.MOUSE_FILTER_STOP
	_svc.gui_input.connect(_on_viewport_input)
	root.add_child(_svc)

	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_2X
	_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_svc.add_child(_vp)

	_status_lbl = SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, false)
	_status_lbl.text = "LMB drag: orbit  ·  RMB drag: pan  ·  Wheel: zoom"
	root.add_child(_status_lbl)


func _build_world() -> void:
	_world_root = Node3D.new()
	_vp.add_child(_world_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0E121A")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.62, 0.74)
	env.ambient_light_energy = 0.65
	var we := WorldEnvironment.new()
	we.environment = env
	_world_root.add_child(we)

	var key := DirectionalLight3D.new()
	key.light_energy = 1.45
	key.light_color = Color(1.0, 0.96, 0.90)
	key.rotation_degrees = Vector3(-42, 35, 0)
	_world_root.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.55
	fill.light_color = Color(0.65, 0.80, 1.0)
	fill.rotation_degrees = Vector3(24, -145, 0)
	_world_root.add_child(fill)

	_cam_pivot = Node3D.new()
	_world_root.add_child(_cam_pivot)
	_cam = Camera3D.new()
	_cam.near = 0.15
	_cam.far = 500.0
	_cam.fov = 45.0
	_cam_pivot.add_child(_cam)
	_cam.make_current()

	_model_root = Node3D.new()
	_world_root.add_child(_model_root)
	_update_camera()


func _sync_mode_buttons() -> void:
	if _hull_btn == null or _int_btn == null:
		return
	var is_ship := _last_doc == null or _last_doc.mode == DraftingDocRef.MODE_SHIP
	_hull_btn.visible = is_ship
	_int_btn.visible = is_ship
	SpaceUI.style_button(_hull_btn, SpaceUI.COL_AMBER if ship_view_mode == "hull" else SpaceUI.COL_SILVER, ship_view_mode == "hull")
	SpaceUI.style_button(_int_btn, SpaceUI.COL_AMBER if ship_view_mode == "interior" else SpaceUI.COL_SILVER, ship_view_mode == "interior")


func reset_camera() -> void:
	_yaw = 0.65
	_pitch = -0.42
	_target = Vector3.ZERO
	if _last_doc != null:
		var span := maxf(float(_last_doc.grid_width()), float(_last_doc.grid_height())) * _last_doc.cell_meters()
		_dist = clampf(span * 1.45, 10.0, 140.0)
	else:
		_dist = 28.0
	_update_camera()


func rebuild(doc: DraftingDocRef, validation: Dictionary) -> void:
	_last_doc = doc
	_last_validation = validation
	_sync_mode_buttons()
	if _model_root == null:
		return
	for c in _model_root.get_children():
		_model_root.remove_child(c)
		c.queue_free()

	if doc == null:
		return

	if doc.mode == DraftingDocRef.MODE_SHIP:
		var hull: Dictionary = validation.get("hull", {})
		var plan: Dictionary = validation.get("plan", {})
		if hull.is_empty() or int(plan.get("occupied", 0)) == 0:
			_status_lbl.text = "Paint cells on the grid to generate a live 3D ship mesh."
			return
		var node: Node3D = null
		if ship_view_mode == "interior":
			node = ShipInteriorMesherRef.build_interior(hull)
			_status_lbl.text = "ShipInteriorMesher live preview  ·  LMB orbit · RMB pan · Wheel zoom"
		else:
			node = ShipHullMesherRef.build_ship_node(hull)
			_status_lbl.text = "ShipHullMesher live preview  ·  LMB orbit · RMB pan · Wheel zoom"
		if node != null:
			_model_root.add_child(node)
	else:
		var zone: SiteZone = SiteZoneRef.new()
		_model_root.add_child(zone)
		var ok := zone.load_site_data(doc.data, null, "", false, false)
		if ok:
			zone.visible = true
			_status_lbl.text = "SiteZone live preview  ·  LMB orbit · RMB pan · Wheel zoom"
		else:
			zone.queue_free()
			_status_lbl.text = "Paint floor tiles to generate a live 3D base/outpost mesh."


func _update_camera() -> void:
	if _cam_pivot == null or _cam == null:
		return
	_cam_pivot.position = _target
	_cam_pivot.rotation = Vector3(_pitch, _yaw, 0.0)
	_cam.position = Vector3(0.0, 0.0, _dist)


func _on_viewport_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_orbiting = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist = clampf(_dist * 0.88, 4.0, 220.0)
			_update_camera()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist = clampf(_dist * 1.14, 4.0, 220.0)
			_update_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _orbiting:
			_yaw -= mm.relative.x * 0.008
			_pitch = clampf(_pitch - mm.relative.y * 0.008, -1.48, 1.48)
			_update_camera()
		elif _panning:
			var right := _cam_pivot.global_basis.x
			var up := _cam_pivot.global_basis.y
			var scale := _dist * 0.0018
			_target -= right * mm.relative.x * scale
			_target += up * mm.relative.y * scale
			_update_camera()
