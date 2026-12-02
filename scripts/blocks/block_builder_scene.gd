class_name BlockBuilderScene
extends Node3D

## Playable Blockland / Avorion-style sub-meter (0.5 m) LEGO-bit builder sandbox.
## Supports:
## - Face-snapped ghost brick placement on root grids AND spinning Rotor sub-grids (grid-in-grid)
## - Fly Build camera + Walk Scale mode (Tab) at 1.75 m human height to test TNG interior feel
## - X-axis symmetry mirror (M), 90-degree yaw (R) & tilt (T), material paint swatches (C/V)
## - Blueprint JSON save/load (F5 / F9)

const BLUEPRINT_PATH := "user://block_blueprint.json"
const RAY_DIST := 28.0
const FLY_SPEED := 7.0
const FLY_FAST := 18.0
const WALK_SPEED := 4.2
const GRAVITY := 14.0
const JUMP_VEL := 5.2

var root_grid: BlockGrid
var _cam_pivot: Node3D
var _cam: Camera3D
var _walker: CharacterBody3D
var _walk_cam: Camera3D
var _ghost_mesh: MeshInstance3D
var _ghost_valid_mat: StandardMaterial3D
var _ghost_invalid_mat: StandardMaterial3D

var _walk_mode: bool = false
var _yaw: float = -0.55
var _pitch: float = -0.35
var _dragging_look: bool = false

var _part_idx: int = 0
var _mat_idx: int = 0
var _scale_idx: int = 0
var _rot_y: int = 0
var _tilt_x: int = 0
var _mirror_x: bool = false

var _hover_grid: BlockGrid = null
var _hover_origin: Vector3i = Vector3i.ZERO
var _hover_valid: bool = false
var _hover_brick_id: int = -1
## True while the root grid holds the hero ship's blueprint (F6): F7 fits it to the ship, F8 goes back to stock.
var _editing_hero: bool = false

## Brickadia-style shaping. _size is the next brick's unrotated size in cells (ZERO = the part's own size); [ and ]
## change its height. Dragging with the left button stretches the footprint across the pressed face; Shift-dragging
## a placed brick's face pushes or pulls that face. The maths lives in BlockDrag.
enum Drag { NONE, PLACE, RESIZE }
var _size: Vector3i = Vector3i.ZERO
var _hover_hit_local: Vector3 = Vector3.ZERO
var _hover_normal_local: Vector3 = Vector3.UP
var _drag: Drag = Drag.NONE
var _drag_grid: BlockGrid = null
var _drag_anchor: Vector3i = Vector3i.ZERO
var _drag_axis: int = 1
var _drag_pos: bool = true
var _drag_moved: bool = false
var _drag_click_origin: Vector3i = Vector3i.ZERO
var _drag_box_origin: Vector3i = Vector3i.ZERO
var _drag_box_span: Vector3i = Vector3i.ONE
var _drag_ok: bool = false
var _drag_brick: int = -1
var _drag_p0: Vector3 = Vector3.ZERO
var _drag_start_origin: Vector3i = Vector3i.ZERO
var _drag_start_span: Vector3i = Vector3i.ONE

## Design files (.2kbp, see DesignLibrary). F5 saves the grid as a design, F9 browses designs to open or to place as
## one piece. While a dialog is open the builder ignores its own keys, so typing a name does not build.
var _hud_layer: CanvasLayer
var _ui_open: bool = false
var _design_part: String = ""        # "design:<ref>" while placing a saved design as a piece
var _design_name: String = ""        # name of the design last opened or saved, for the save dialog
var _design_kind: String = "prop"
var _save_panel: PanelContainer
var _save_name: LineEdit
var _save_kind: OptionButton
var _browse_panel: PanelContainer
var _browse_list: ItemList
var _browse_kind: OptionButton
var _browse_info: Label
var _browse_items: Array = []
var _props_panel: PanelContainer
var _props_box: VBoxContainer
var _props_title: Label
var _props_brick: int = -1
var _props_grid: BlockGrid = null
var _props_controls: Dictionary = {}   # prop key -> LineEdit or OptionButton (with its choice list in meta "choices")
var _near_fn: String = ""              # the terminal or seat the walker is next to, for the [E] prompt

# Minimal HUD labels
var _lbl_part: Label
var _lbl_mat: Label
var _swatch_rect: ColorRect
var _lbl_stats: Label
var _lbl_mode: Label
var _lbl_toast: Label
var _toast_t: float = 0.0
var _drydock_bar: HBoxContainer
var _btn_return_fit: Button
var _btn_return_cancel: Button


func _ready() -> void:
	_setup_environment()
	_setup_root_grid()
	_setup_cameras()
	_setup_ghost()
	_setup_hud()
	var gs := get_node_or_null("/root/GameState")
	if gs != null and String(gs.get("builder_mode")) == "hero_ship":
		_load_hero(ShipBlueprint.hero_blueprint())
		_toast("DRY DOCK: EDITING HERO SHIP — [F7] FIT · FIT & RETURN TO FLY")
	else:
		_build_starter_showcase()
	_refresh_hud()


func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.04, 0.08)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.36, 0.46)
	env.ambient_light_energy = 0.85
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 32.0, 0.0)
	sun.light_energy = 1.45
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(30.0, -140.0, 0.0)
	fill.light_energy = 0.45
	fill.light_color = Color(0.55, 0.72, 1.0)
	add_child(fill)


func _setup_root_grid() -> void:
	root_grid = BlockGrid.new()
	root_grid.name = "RootBlockGrid"
	root_grid.grid_name = "SolStarterCraft"
	root_grid.grid_changed.connect(_refresh_hud)
	add_child(root_grid)


func _setup_cameras() -> void:
	_cam_pivot = Node3D.new()
	_cam_pivot.position = Vector3(6.5, 4.8, 7.5)
	add_child(_cam_pivot)

	_cam = Camera3D.new()
	_cam.fov = 68.0
	_cam.near = 0.08
	_cam.far = 4000.0
	_cam_pivot.add_child(_cam)
	_cam.current = true
	_apply_look()

	# Human-scale walker (1.75 m tall, eye at 1.58 m) for testing 0.5 m TNG interiors.
	_walker = CharacterBody3D.new()
	_walker.name = "ScaleWalker"
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.75
	col.shape = cap
	col.position = Vector3(0.0, 0.875, 0.0)
	_walker.add_child(col)

	_walk_cam = Camera3D.new()
	_walk_cam.position = Vector3(0.0, 1.58, 0.0)
	_walk_cam.fov = 72.0
	_walk_cam.near = 0.05
	_walker.add_child(_walk_cam)
	_walker.position = Vector3(0.0, 1.2, 2.5)
	add_child(_walker)
	# Doors slide open for the walker, and for the fly camera so you can fly through them.
	_walker.add_to_group("door_opener")
	_cam_pivot.add_to_group("door_opener")


func _setup_ghost() -> void:
	_ghost_valid_mat = BlockKit.make_ghost_material(true)
	_ghost_invalid_mat = BlockKit.make_ghost_material(false)
	_ghost_mesh = MeshInstance3D.new()
	_ghost_mesh.name = "GhostBrick"
	_ghost_mesh.visible = false
	_ghost_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ghost_mesh)


func _setup_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud_layer = layer

	# Crosshair dot at center of screen
	var cross := ColorRect.new()
	cross.color = Color(1.0, 0.95, 0.80, 0.85)
	cross.size = Vector2(6, 6)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.offset_left = -3
	cross.offset_top = -3
	cross.offset_right = 3
	cross.offset_bottom = 3
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(cross)

	# Top-left status card
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.14, 0.86)
	style.border_color = Color(0.95, 0.64, 0.24, 0.9)
	style.border_width_left = 4
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 12
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	_lbl_mode = Label.new()
	_lbl_mode.add_theme_color_override("font_color", Color(0.98, 0.72, 0.28))
	vbox.add_child(_lbl_mode)

	_lbl_part = Label.new()
	vbox.add_child(_lbl_part)

	var mat_row := HBoxContainer.new()
	mat_row.add_theme_constant_override("separation", 8)
	vbox.add_child(mat_row)
	_swatch_rect = ColorRect.new()
	_swatch_rect.custom_minimum_size = Vector2(18, 18)
	mat_row.add_child(_swatch_rect)
	_lbl_mat = Label.new()
	mat_row.add_child(_lbl_mat)

	_lbl_stats = Label.new()
	_lbl_stats.add_theme_color_override("font_color", Color(0.72, 0.84, 0.96))
	vbox.add_child(_lbl_stats)

	# Bottom controls strip
	var help := Label.new()
	help.text = "[LMB] Place · [Drag] Stretch · [Shift+Drag] Resize · [ / ] Height · [Bksp] Reset Size · [X] Del · [R/T] Rot/Tilt · [Scroll/1-9] Part · [N] Modules · [P] Settings · [E] Use (walk) · [C/V] Paint · [G] Grid Scale · [M] Mirror · [Tab] Walk/Fly · [F2] TNG · [F4] O'Neill · [F6] Hero Ship · [F7] Fit · [F8] Stock · [F5] Save Design · [F9] Designs · [Shift+F5/F9] Quick Slot"
	help.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.offset_top = -34
	help.offset_bottom = -10
	help.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96, 0.9))
	layer.add_child(help)

	# Bottom-center toast (above controls strip so it never overlaps the top-left card)
	_lbl_toast = Label.new()
	_lbl_toast.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_lbl_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_toast.offset_top = -66
	_lbl_toast.offset_bottom = -40
	_lbl_toast.add_theme_color_override("font_color", Color(0.42, 0.96, 0.72))
	_lbl_toast.visible = false
	layer.add_child(_lbl_toast)

	# Top-right Dry Dock action bar (Fit / Reset / Return to Berth)
	_drydock_bar = HBoxContainer.new()
	_drydock_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_drydock_bar.offset_left = -460
	_drydock_bar.offset_right = -16
	_drydock_bar.offset_top = 16
	_drydock_bar.offset_bottom = 52
	_drydock_bar.alignment = BoxContainer.ALIGNMENT_END
	_drydock_bar.add_theme_constant_override("separation", 8)
	layer.add_child(_drydock_bar)

	var btn_fit := Button.new()
	btn_fit.text = "[F7] FIT SHIP"
	btn_fit.pressed.connect(_fit_hero)
	_drydock_bar.add_child(btn_fit)

	_btn_return_fit = Button.new()
	_btn_return_fit.text = "FIT & RETURN TO BERTH"
	_btn_return_fit.pressed.connect(_fit_and_return)
	_drydock_bar.add_child(_btn_return_fit)

	_btn_return_cancel = Button.new()
	_btn_return_cancel.text = "RETURN"
	_btn_return_cancel.pressed.connect(_return_to_game)
	_drydock_bar.add_child(_btn_return_cancel)

	_setup_design_dialogs(layer)
	_setup_props_dialog(layer)


func _input(event: InputEvent) -> void:
	if _ui_open:
		if event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			_close_dialogs()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_look = mb.pressed
			if not _walk_mode:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed else Input.MOUSE_MODE_VISIBLE
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if not _walk_mode and get_viewport().gui_get_hovered_control() != null:
					return
				_begin_drag(mb.shift_pressed)
			else:
				_end_drag()
		elif mb.pressed:
			if mb.button_index == MOUSE_BUTTON_MIDDLE:
				_try_delete()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_cycle_part(1)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_cycle_part(-1)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_look or _walk_mode:
			_yaw -= mm.relative.x * 0.0045
			_pitch = clampf(_pitch - mm.relative.y * 0.0045, -1.45, 1.45)
			_apply_look()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		match k.keycode:
			KEY_R:
				_rot_y = (_rot_y + 1) % 4
				Sfx.ui("select")
				_refresh_hud()
			KEY_T:
				_tilt_x = (_tilt_x + 1) % 4
				Sfx.ui("select")
				_refresh_hud()
			KEY_C:
				_cycle_mat(1)
			KEY_V:
				_cycle_mat(-1)
			KEY_M:
				_mirror_x = not _mirror_x
				_toast("SYMMETRY MIRROR: %s" % ("ON" if _mirror_x else "OFF"))
				_refresh_hud()
			KEY_G:
				_cycle_scale_tier()
			KEY_X:
				_try_delete()
			KEY_TAB:
				_toggle_walk_mode()
			KEY_F5:
				if k.shift_pressed:
					_save_blueprint()
				else:
					_open_save_dialog()
			KEY_F9:
				if k.shift_pressed:
					_editing_hero = false
					_load_blueprint()
				else:
					_open_browser()
			KEY_F2:
				_editing_hero = false
				_set_scale_tier(0)
				_build_starter_showcase()
				_toast("LOADED 0.5m TNG + ROTOR SHOWCASE")
			KEY_F3:
				_editing_hero = false
				_build_bare_core()
				_toast("CLEARED TO BARE 6x6 CORE PAD (%.1fm GRID)" % root_grid.cell_m)
			KEY_F6:
				_set_scale_tier(1)
				_load_hero(ShipBlueprint.hero_blueprint())
				_toast("EDITING HERO SHIP — [F7] FIT TO SHIP · [F8] BACK TO STOCK")
			KEY_F7:
				_fit_hero()
			KEY_F8:
				if _editing_hero:
					ShipBlueprint.reset_hero()
					_load_hero(ShipBlueprint.default_hero())
					_toast("HERO SHIP BACK TO STOCK (SAVED)")
			KEY_F4:
				_editing_hero = false
				_set_scale_tier(2)
				_build_oneill_showcase()
				_toast("LOADED 25m STATION SCALE O'NEILL CYLINDER")
			KEY_P:
				_open_props_dialog()
			KEY_E:
				if _walk_mode:
					_use_nearby_function()
			KEY_N:
				# Jump between the brick list and the module list.
				var first_mod := BlockKit.PART_ORDER.size()
				_part_idx = 0 if _part_idx >= first_mod else first_mod
				_size = Vector3i.ZERO
				_design_part = ""
				Sfx.ui("select")
				_refresh_hud()
				_toast("MODULES" if _part_idx >= first_mod else "BRICKS")
			KEY_BRACKETRIGHT:
				_change_height(5 if k.shift_pressed else 1)
			KEY_BRACKETLEFT:
				_change_height(-5 if k.shift_pressed else -1)
			KEY_BACKSPACE:
				_size = Vector3i.ZERO
				_toast("BRICK SIZE RESET")
				_refresh_hud()
			KEY_ESCAPE:
				if _drag != Drag.NONE:
					_drag = Drag.NONE
					_toast("DRAG CANCELLED")
				elif _walk_mode:
					_toggle_walk_mode()
			_:
				if k.keycode >= KEY_1 and k.keycode <= KEY_9:
					var idx := k.keycode - KEY_1
					if idx < BlockKit.PART_ORDER.size():
						_part_idx = idx
						_size = Vector3i.ZERO
						_design_part = ""
						Sfx.ui("select")
						_refresh_hud()


func _physics_process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0:
			_lbl_toast.visible = false
	if _walk_mode:
		_step_walker(delta)
		_prompt_nearby_function()
	else:
		_step_fly_camera(delta)
	if _ui_open:
		_ghost_mesh.visible = false
		return
	_update_hover_and_ghost()


func _apply_look() -> void:
	if _cam_pivot != null:
		_cam_pivot.rotation = Vector3(_pitch, _yaw, 0.0)
	if _walker != null:
		_walker.rotation.y = _yaw
	if _walk_cam != null:
		_walk_cam.rotation.x = _pitch


func _toggle_walk_mode() -> void:
	_walk_mode = not _walk_mode
	_walk_cam.current = _walk_mode
	_cam.current = not _walk_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _walk_mode else Input.MOUSE_MODE_VISIBLE
	if _walk_mode:
		_walker.velocity = Vector3.ZERO
		_walker.position = Vector3(0.0, 1.0, 2.0)
		_toast("WALK SCALE MODE (1.75 m HUMAN) — [TAB] TO FLY")
	else:
		_toast("FLY BUILD MODE — [RMB] LOOK · [TAB] WALK")
	_refresh_hud()


func _step_fly_camera(delta: float) -> void:
	var dir := Vector3.ZERO
	var b := _cam_pivot.global_transform.basis
	if Input.is_key_pressed(KEY_W):
		dir -= b.z
	if Input.is_key_pressed(KEY_S):
		dir += b.z
	if Input.is_key_pressed(KEY_A):
		dir -= b.x
	if Input.is_key_pressed(KEY_D):
		dir += b.x
	if Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_SPACE):
		dir += Vector3.UP
	if Input.is_key_pressed(KEY_Q):
		dir -= Vector3.UP
	if dir.length_squared() > 0.001:
		var scale_mul := maxf(1.0, root_grid.cell_m / BlockKit.CELL_M)
		var spd := (FLY_FAST if Input.is_key_pressed(KEY_SHIFT) else FLY_SPEED) * scale_mul
		_cam_pivot.position += dir.normalized() * spd * delta


func _step_walker(delta: float) -> void:
	var move := Vector3.ZERO
	var fwd := -_walker.global_transform.basis.z
	var right := _walker.global_transform.basis.x
	if Input.is_key_pressed(KEY_W):
		move += fwd
	if Input.is_key_pressed(KEY_S):
		move -= fwd
	if Input.is_key_pressed(KEY_D):
		move += right
	if Input.is_key_pressed(KEY_A):
		move -= right
	move.y = 0.0
	if move.length_squared() > 0.001:
		move = move.normalized() * WALK_SPEED
	_walker.velocity.x = move.x
	_walker.velocity.z = move.z
	if _walker.is_on_floor():
		if Input.is_key_pressed(KEY_SPACE):
			_walker.velocity.y = JUMP_VEL
	else:
		_walker.velocity.y -= GRAVITY * delta
	_walker.move_and_slide()
	if _walker.position.y < -20.0:
		_walker.position = Vector3(0.0, 2.0, 2.0)
		_walker.velocity = Vector3.ZERO


func _active_camera() -> Camera3D:
	return _walk_cam if _walk_mode else _cam


## The building ray in world space: through the mouse, or the screen centre while looking or walking.
func _build_ray() -> Array:
	var cam := _active_camera()
	var at := get_viewport().get_mouse_position()
	if _walk_mode or _dragging_look:
		at = get_viewport().get_visible_rect().size * 0.5
	return [cam.project_ray_origin(at), cam.project_ray_normal(at)]


func _update_hover_and_ghost() -> void:
	if _drag != Drag.NONE:
		_update_drag()
		return
	var ray := _build_ray()
	var origin: Vector3 = ray[0]
	var dir: Vector3 = ray[1]

	var ray_len := RAY_DIST * maxf(1.0, root_grid.cell_m / BlockKit.CELL_M)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * ray_len)
	query.collision_mask = 1 | (1 << BlockGrid.PICK_LAYER_BIT)
	query.exclude = [_walker.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)

	if hit.is_empty():
		_hover_grid = null
		_hover_brick_id = -1
		_hover_valid = false
		_ghost_mesh.visible = false
		return

	var col: Object = hit["collider"]
	if col == null or not col.has_meta("block_grid"):
		_hover_grid = null
		_hover_brick_id = -1
		_hover_valid = false
		_ghost_mesh.visible = false
		return

	var grid := col.get_meta("block_grid") as BlockGrid
	_hover_grid = grid
	if col.has_meta("brick_id"):
		_hover_brick_id = int(col.get_meta("brick_id"))  # a module's pick body names its module
	else:
		_hover_brick_id = grid.brick_id_at_hit(hit["position"] as Vector3, hit["normal"] as Vector3)
	var inv := grid.global_transform.affine_inverse()
	_hover_hit_local = inv * (hit["position"] as Vector3)
	_hover_normal_local = (inv.basis * (hit["normal"] as Vector3)).normalized()

	var part_id := _current_part_id()
	var part := BlockKit.get_part(part_id)
	var snap := grid.snap_origin_from_hit(hit["position"] as Vector3, hit["normal"] as Vector3, part_id, _rot_y, _tilt_x, _size)
	_hover_origin = snap
	_hover_valid = grid.can_place(snap, part_id, _rot_y, _tilt_x, _size)
	_show_ghost(grid, part, snap, grid.part_span(part_id, _rot_y, _tilt_x, _size), _rot_y, _tilt_x, _hover_valid)


## Draws the ghost brick for `part` filling the box [origin, origin + span) on `grid`.
func _show_ghost(grid: BlockGrid, part: Dictionary, origin: Vector3i, span: Vector3i, rot_y: int, tilt_x: int, ok: bool) -> void:
	var local_center := BlockGrid.brick_center_local(origin, span, grid.cell_m)
	var local_basis := BlockKit.orientation_basis(rot_y, tilt_x)
	# Modules show their footprint box as the ghost.
	var ghost_shape := "cube" if BlockKit.is_module(part) else String(part["shape"])
	var unrot := BlockKit.part_cells(part, grid.cell_m)
	if BlockKit.is_stretchable(part):
		unrot = BlockDrag.unrotated_size(span, rot_y, tilt_x)
	_ghost_mesh.mesh = BlockKit.get_shape_mesh(ghost_shape, unrot, grid.cell_m)
	_ghost_mesh.material_override = _ghost_valid_mat if ok else _ghost_invalid_mat
	_ghost_mesh.global_transform = grid.global_transform * Transform3D(local_basis, local_center)
	_ghost_mesh.visible = true


## Left button down: Shift on a placed brick starts a resize; otherwise a placement that may be dragged out.
func _begin_drag(shift: bool) -> void:
	if _hover_grid == null:
		return
	var da := BlockDrag.dominant_axis(_hover_normal_local)
	_drag_grid = _hover_grid
	_drag_axis = int(da[0])
	_drag_pos = bool(da[1])
	if shift:
		if _hover_brick_id <= 0 or _hover_grid.is_module_brick(_hover_brick_id):
			return
		var rec: Dictionary = _hover_grid.bricks[_hover_brick_id]
		if not BlockKit.is_stretchable(BlockKit.get_part(String(rec["part"]))):
			_toast("THIS PART KEEPS ITS SIZE")
			return
		_drag = Drag.RESIZE
		_drag_brick = _hover_brick_id
		_drag_p0 = _hover_hit_local
		_drag_start_origin = rec["origin"]
		_drag_start_span = rec["span"]
		_update_drag()
		return
	_drag = Drag.PLACE
	_drag_anchor = BlockDrag.anchor_cell(_hover_hit_local, _hover_normal_local, _hover_grid.cell_m)
	_drag_click_origin = _hover_origin
	_drag_moved = false
	_update_drag()


func _update_drag() -> void:
	var g := _drag_grid
	if g == null or not is_instance_valid(g):
		_drag = Drag.NONE
		return
	var ray := _build_ray()
	var inv := g.global_transform.affine_inverse()
	var lo: Vector3 = inv * (ray[0] as Vector3)
	var ld: Vector3 = (inv.basis * (ray[1] as Vector3)).normalized()
	if _drag == Drag.PLACE:
		var part_id := _current_part_id()
		var part := BlockKit.get_part(part_id)
		var stretch := BlockKit.is_stretchable(part)
		var cur: Variant = BlockDrag.plane_cell(lo, ld, _drag_anchor, _drag_axis, g.cell_m)
		if stretch and cur != null and cur != _drag_anchor:
			_drag_moved = true
		if _drag_moved and cur != null:
			var depth := g.part_span(part_id, _rot_y, _tilt_x, _size)[_drag_axis]
			var fp := BlockDrag.footprint(_drag_anchor, cur as Vector3i, _drag_axis, _drag_pos, depth)
			_drag_box_origin = fp[0]
			_drag_box_span = fp[1]
		elif not _drag_moved:
			_drag_box_origin = _drag_click_origin
			_drag_box_span = g.part_span(part_id, _rot_y, _tilt_x, _size)
		var unrot := BlockDrag.unrotated_size(_drag_box_span, _rot_y, _tilt_x) if stretch else Vector3i.ZERO
		_drag_ok = g.can_place(_drag_box_origin, part_id, _rot_y, _tilt_x, unrot)
		_show_ghost(g, part, _drag_box_origin, _drag_box_span, _rot_y, _tilt_x, _drag_ok)
		if _drag_moved:
			_show_size_toast(_drag_box_span, g.cell_m)
	elif _drag == Drag.RESIZE:
		if not g.bricks.has(_drag_brick):
			_drag = Drag.NONE
			return
		var rec: Dictionary = g.bricks[_drag_brick]
		var axis_dir := Vector3.ZERO
		axis_dir[_drag_axis] = 1.0 if _drag_pos else -1.0
		var steps := BlockDrag.line_steps(lo, ld, _drag_p0, axis_dir, g.cell_m)
		var box := BlockDrag.push_face(_drag_start_origin, _drag_start_span, _drag_axis, _drag_pos, steps)
		_drag_box_origin = box[0]
		_drag_box_span = box[1]
		var others := g.bricks_in_box(_drag_box_origin, _drag_box_origin + _drag_box_span)
		others.erase(_drag_brick)
		_drag_ok = others.is_empty() and g.box_free_of_modules(_drag_box_origin, _drag_box_span)
		_show_ghost(g, BlockKit.get_part(String(rec["part"])), _drag_box_origin, _drag_box_span,
			int(rec["rot_y"]), int(rec["tilt_x"]), _drag_ok)
		_show_size_toast(_drag_box_span, g.cell_m)


## Left button up: place the dragged-out brick, or commit the resize.
func _end_drag() -> void:
	if _drag == Drag.NONE:
		return
	var mode := _drag
	_update_drag()
	_drag = Drag.NONE
	if not _drag_ok:
		Sfx.ui("blip_down", -8.0)
		return
	if mode == Drag.PLACE:
		_place_box(_drag_grid, _drag_box_origin, _drag_box_span)
	else:
		var rec: Dictionary = _drag_grid.bricks[_drag_brick]
		var unrot := BlockDrag.unrotated_size(_drag_box_span, int(rec["rot_y"]), int(rec["tilt_x"]))
		if _drag_grid.resize_brick(_drag_brick, _drag_box_origin, unrot):
			Sfx.ui("clamp", -10.0)


## Places the current part filling [origin, origin + span) (its own size if it cannot stretch), plus its mirror.
func _place_box(grid: BlockGrid, origin: Vector3i, span: Vector3i) -> void:
	var part_id := _current_part_id()
	var mat_id := _current_mat_id()
	var part := BlockKit.get_part(part_id)
	if String(part.get("role", "")) == ShipBlueprint.CORE_ROLE and ShipBlueprint.core_id(grid) >= 0:
		_toast("THIS SHIP ALREADY HAS A HULL")
		return
	var stretch := BlockKit.is_stretchable(part)
	var unrot := BlockDrag.unrotated_size(span, _rot_y, _tilt_x) if stretch else Vector3i.ZERO
	if grid.place_brick(origin, part_id, mat_id, _rot_y, _tilt_x, true, unrot) <= 0:
		return
	Sfx.ui("clamp", -10.0)
	# Optional X-axis symmetry mirror on the root grid: across the grid's centreline (x = 0 in the parent, so the
	# hero hull's keel when it is loaded), turning sideways-facing parts to face the other side.
	if _mirror_x and grid == root_grid:
		var mirror_rot := (4 - _rot_y) % 4
		var plane_cells := roundi(-2.0 * root_grid.position.x / root_grid.cell_m)
		var mirrored := Vector3i(plane_cells - origin.x - span.x, origin.y, origin.z)
		var m_unrot := BlockDrag.unrotated_size(span, mirror_rot, _tilt_x) if stretch else Vector3i.ZERO
		if mirrored != origin and root_grid.can_place(mirrored, part_id, mirror_rot, _tilt_x, m_unrot):
			root_grid.place_brick(mirrored, part_id, mat_id, mirror_rot, _tilt_x, true, m_unrot)


func _show_size_toast(span: Vector3i, c_m: float) -> void:
	_toast("SIZE %d × %d × %d  (%.1f × %.1f × %.1f m)" % [span.x, span.y, span.z, span.x * c_m, span.y * c_m, span.z * c_m])


## [ and ]: the next brick's height (its own Y), in cells.
func _change_height(step: int) -> void:
	var part := BlockKit.get_part(_current_part_id())
	if not BlockKit.is_stretchable(part):
		_toast("THIS PART KEEPS ITS SIZE")
		return
	var sz := BlockKit.brick_size(part, _size, root_grid.cell_m)
	sz.y = clampi(sz.y + step, 1, BlockKit.MAX_STRETCH)
	_size = sz
	_toast("BRICK HEIGHT %d CELLS (%.2f m)" % [sz.y, sz.y * root_grid.cell_m])
	_refresh_hud()


func _try_delete() -> void:
	if _hover_grid == null or _hover_brick_id <= 0:
		return
	# Keep at least 1 brick on the root grid so the player always has something to snap onto.
	if _hover_grid == root_grid and root_grid.bricks.size() <= 1:
		_toast("CANNOT DELETE LAST CORE BRICK")
		return
	if _editing_hero and _hover_grid == root_grid and _hover_brick_id == ShipBlueprint.core_id(root_grid):
		_toast("THE HULL STAYS — [F8] GOES BACK TO STOCK")
		return
	if _hover_grid.remove_brick(_hover_brick_id):
		Sfx.ui("blip_down")


func _cycle_part(step: int) -> void:
	var n := BlockKit.all_part_ids().size()
	_part_idx = ((_part_idx + step) % n + n) % n
	_size = Vector3i.ZERO
	_design_part = ""
	Sfx.ui("select")
	_refresh_hud()


func _cycle_mat(step: int) -> void:
	var n := BlockKit.all_material_ids().size()
	_mat_idx = ((_mat_idx + step) % n + n) % n
	Sfx.ui("select")
	_refresh_hud()


func _current_part_id() -> String:
	if _design_part != "":
		return _design_part
	return String(BlockKit.all_part_ids()[_part_idx])


func _current_mat_id() -> String:
	return String(BlockKit.all_material_ids()[_mat_idx])


func _refresh_hud() -> void:
	if _lbl_part == null:
		return
	if _drydock_bar != null:
		var gs := get_node_or_null("/root/GameState")
		var has_ret := gs != null and String(gs.get("builder_return_scene")) != ""
		_drydock_bar.visible = _editing_hero or has_ret
		if _btn_return_fit != null:
			_btn_return_fit.visible = has_ret and _editing_hero
		if _btn_return_cancel != null:
			_btn_return_cancel.visible = has_ret
	var part_id := _current_part_id()
	var part := BlockKit.get_part(part_id)
	var sz: Vector3i = BlockKit.brick_size(part, _size, root_grid.cell_m)
	var mat_id := _current_mat_id()
	var mat_def := BlockKit.get_material_def(mat_id)
	var stats := root_grid.get_stats()
	var mats: Dictionary = stats["materials"]

	var cell := root_grid.cell_m
	var tier_key: String = BlockKit.SCALE_ORDER[_scale_idx]
	var tier_label: String = String(BlockKit.SCALE_TIERS[tier_key]["label"])
	_lbl_mode.text = "BLOCK KIT  ·  GRID %s  ·  %s  ·  MIRROR %s" % [
		tier_label,
		"WALK (1.75m)" if _walk_mode else "FLY BUILD",
		"ON" if _mirror_x else "OFF",
	]
	if _editing_hero:
		_lbl_mode.text += "  ·  HERO SHIP: %d PHASERS · THRUST x%.2f  ·  [F7] FIT · [F8] STOCK" % [
			ShipBlueprint.weapon_mounts(root_grid).size(), ShipBlueprint.thrust_scale(root_grid)]
	_lbl_part.text = "PART [%d/%d]: %s  (%.1f×%.1f×%.1f m)  ROT %d° / TILT %d°" % [
		_part_idx + 1, BlockKit.all_part_ids().size(),
		String(part["label"]),
		sz.x * cell, sz.y * cell, sz.z * cell,
		_rot_y * 90, _tilt_x * 90,
	]
	_swatch_rect.color = Color(mat_def["color"])
	_lbl_mat.text = "PAINT: %s  (%s)" % [String(mat_def["label"]), String(mat_def["resource"]).to_upper()]
	var rs := root_grid.render_stats()
	_lbl_stats.text = "BRICKS: %d  ·  SUB-GRIDS: %d  ·  MASS: %.0f  ·  THRUST: %.0f  |  ALLOY %d · SILICATE %d · CRYSTAL %d  |  CHUNKS %d · TRIS %d · BOXES %d" % [
		int(stats["bricks"]), int(stats["subgrids"]), float(stats["mass"]), float(stats["thrust"]),
		int(mats.get("alloy", 0)), int(mats.get("silicate", 0)), int(mats.get("crystal", 0)),
		int(rs["chunks"]), int(rs["tris"]), int(rs["boxes"]),
	]


func _toast(msg: String) -> void:
	_lbl_toast.text = msg
	_lbl_toast.visible = true
	_toast_t = 2.8


func _save_blueprint() -> void:
	var json_text := JSON.stringify(root_grid.to_dict(), "\t")
	var f := FileAccess.open(BLUEPRINT_PATH, FileAccess.WRITE)
	if f == null:
		_toast("SAVE FAILED")
		return
	f.store_string(json_text)
	f.close()
	_toast("BLUEPRINT SAVED (%d BRICKS)" % int(root_grid.get_stats()["bricks"]))


func _setup_design_dialogs(layer: CanvasLayer) -> void:
	var make_panel := func() -> PanelContainer:
		var p := PanelContainer.new()
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.06, 0.08, 0.13, 0.95)
		st.border_color = Color(0.95, 0.64, 0.24, 0.95)
		st.set_border_width_all(2)
		st.set_corner_radius_all(6)
		st.set_content_margin_all(14)
		p.add_theme_stylebox_override("panel", st)
		p.visible = false
		layer.add_child(p)
		return p

	# Save dialog
	_save_panel = make_panel.call()
	_save_panel.custom_minimum_size = Vector2(440, 0)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 10)
	_save_panel.add_child(sv)
	var st_lbl := Label.new()
	st_lbl.text = "SAVE DESIGN (.2kbp)"
	st_lbl.add_theme_color_override("font_color", Color(0.98, 0.72, 0.28))
	sv.add_child(st_lbl)
	_save_name = LineEdit.new()
	_save_name.placeholder_text = "Design name"
	_save_name.text_submitted.connect(func(_t: String) -> void: _do_save_design())
	sv.add_child(_save_name)
	_save_kind = OptionButton.new()
	for kd: String in DesignLibrary.KINDS:
		_save_kind.add_item(kd.to_upper())
	sv.add_child(_save_kind)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 8)
	sv.add_child(srow)
	var sbtn := Button.new()
	sbtn.text = "SAVE"
	sbtn.pressed.connect(_do_save_design)
	srow.add_child(sbtn)
	var scancel := Button.new()
	scancel.text = "CANCEL  [Esc]"
	scancel.pressed.connect(_close_dialogs)
	srow.add_child(scancel)

	# Browser
	_browse_panel = make_panel.call()
	_browse_panel.custom_minimum_size = Vector2(640, 460)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 8)
	_browse_panel.add_child(bv)
	var brow := HBoxContainer.new()
	bv.add_child(brow)
	var bt := Label.new()
	bt.text = "DESIGNS"
	bt.add_theme_color_override("font_color", Color(0.98, 0.72, 0.28))
	bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brow.add_child(bt)
	_browse_kind = OptionButton.new()
	_browse_kind.add_item("ALL KINDS")
	for kd: String in DesignLibrary.KINDS:
		_browse_kind.add_item(kd.to_upper())
	_browse_kind.item_selected.connect(func(_i: int) -> void: _refresh_browser())
	brow.add_child(_browse_kind)
	_browse_list = ItemList.new()
	_browse_list.custom_minimum_size = Vector2(600, 320)
	_browse_list.fixed_icon_size = Vector2i(96, 54)
	_browse_list.item_selected.connect(func(i: int) -> void: _show_browse_info(i))
	_browse_list.item_activated.connect(func(_i: int) -> void: _browser_open())
	bv.add_child(_browse_list)
	_browse_info = Label.new()
	_browse_info.text = ""
	_browse_info.add_theme_color_override("font_color", Color(0.72, 0.84, 0.96))
	bv.add_child(_browse_info)
	var bbtns := HBoxContainer.new()
	bbtns.add_theme_constant_override("separation", 8)
	bv.add_child(bbtns)
	for spec: Array in [["OPEN TO EDIT", _browser_open], ["PLACE AS PIECE", _browser_place], ["CLOSE  [Esc]", _close_dialogs]]:
		var b := Button.new()
		b.text = String(spec[0])
		b.pressed.connect(spec[1] as Callable)
		bbtns.add_child(b)


## Puts a dialog in the middle of the screen at its real size (anchors alone would hang it off the centre).
func _center_panel(p: Control) -> void:
	p.reset_size()
	var sz := p.get_combined_minimum_size()
	p.size = sz
	p.position = ((get_viewport().get_visible_rect().size - sz) * 0.5).round()


func _set_ui_open(open: bool) -> void:
	_ui_open = open
	_drag = Drag.NONE
	if open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif _walk_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _close_dialogs() -> void:
	_save_panel.visible = false
	_browse_panel.visible = false
	_props_panel.visible = false
	_set_ui_open(false)


func _open_save_dialog() -> void:
	_close_dialogs()
	var kind := "ship" if _editing_hero else _design_kind
	_save_name.text = _design_name if _design_name != "" else ("My Ship" if _editing_hero else "")
	_save_kind.select(maxi(0, DesignLibrary.KINDS.find(kind)))
	_save_panel.visible = true
	_center_panel(_save_panel)
	_set_ui_open(true)
	_save_name.grab_focus()
	_save_name.select_all()


func _do_save_design() -> void:
	var name := _save_name.text.strip_edges()
	if name == "":
		_toast("NAME THE DESIGN FIRST")
		return
	var kind: String = DesignLibrary.KINDS[_save_kind.selected]
	_close_dialogs()
	# Thumbnail: one frame with the HUD and ghost hidden.
	_hud_layer.visible = false
	_ghost_mesh.visible = false
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_hud_layer.visible = true
	if img != null and not img.is_empty():
		img.resize(320, 180, Image.INTERPOLATE_BILINEAR)
	var ref := DesignLibrary.save(DesignLibrary.make(root_grid, name, kind), "user", img)
	if ref == "":
		_toast("SAVE FAILED")
		return
	_design_name = name
	_design_kind = kind
	Sfx.ui("clamp", -6.0)
	_toast("SAVED %s (%s) — %s" % [name.to_upper(), kind.to_upper(), DesignLibrary.path_for("user", ref.get_slice("/", 1))])


func _open_browser() -> void:
	_close_dialogs()
	_browse_panel.visible = true
	_set_ui_open(true)
	_refresh_browser()
	_center_panel(_browse_panel)


func _refresh_browser() -> void:
	var kind := "" if _browse_kind.selected <= 0 else String(DesignLibrary.KINDS[_browse_kind.selected - 1])
	_browse_items = DesignLibrary.list(kind)
	_browse_list.clear()
	for it: Dictionary in _browse_items:
		var icon: Texture2D = null
		var tp := String(it["thumb"])
		if tp != "":
			var im := Image.load_from_file(ProjectSettings.globalize_path(tp))
			if im != null and not im.is_empty():
				icon = ImageTexture.create_from_image(im)
		var label := "%s   [%s · %s · %d bricks · %.1fm grid]" % [it["name"], String(it["kind"]).to_upper(),
			"STOCK" if it["source"] == "stock" else "MINE", int(it["bricks"]), float(it["cell_m"])]
		_browse_list.add_item(label, icon)
	_browse_info.text = "%d designs · double-click opens · stock designs are read-only (save a copy under a new name)" % _browse_items.size() \
		if not _browse_items.is_empty() else "No designs yet — build something and press F5."


func _show_browse_info(i: int) -> void:
	if i < 0 or i >= _browse_items.size():
		return
	var it: Dictionary = _browse_items[i]
	_browse_info.text = "%s  ·  %s" % [it["name"], it["ref"]]


func _selected_design() -> Dictionary:
	var sel := _browse_list.get_selected_items()
	if sel.is_empty():
		_toast("PICK A DESIGN FIRST")
		return {}
	return _browse_items[sel[0]]


## Open a design for editing: it replaces what is on the grid. A ship with one hull can then be fitted with F7.
func _browser_open() -> void:
	var it := _selected_design()
	if it.is_empty():
		return
	var d := DesignLibrary.load_ref(String(it["ref"]))
	if d.is_empty():
		_toast("COULD NOT READ %s" % it["ref"])
		return
	_close_dialogs()
	var grid_d: Dictionary = d["grid"]
	var c := float(d.get("cell_m", 0.5))
	for i in BlockKit.SCALE_ORDER.size():
		if is_equal_approx(float(BlockKit.SCALE_TIERS[BlockKit.SCALE_ORDER[i]]["cell_m"]), c):
			_set_scale_tier(i)
	root_grid.from_dict(grid_d)
	root_grid.position = Vector3.ZERO
	_editing_hero = ShipBlueprint.is_valid_hero(grid_d)
	if _editing_hero:
		ShipBlueprint.align_to_core(root_grid)
	_design_name = String(d.get("name", ""))
	_design_kind = String(d.get("kind", "prop"))
	_design_part = ""
	_refresh_hud()
	_toast("OPENED %s%s" % [_design_name.to_upper(), " — [F7] FITS IT TO THE HERO SHIP" if _editing_hero else ""])


## Pick a design as the thing to place: it goes down as one piece, sized by its own bounds.
func _browser_place() -> void:
	var it := _selected_design()
	if it.is_empty():
		return
	_close_dialogs()
	_design_part = DesignLibrary.part_id_for(String(it["ref"]))
	_size = Vector3i.ZERO
	_refresh_hud()
	_toast("PLACING %s AS ONE PIECE — SCROLL OR 1-9 FOR BRICKS AGAIN" % String(it["name"]).to_upper())


func _setup_props_dialog(layer: CanvasLayer) -> void:
	_props_panel = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.06, 0.08, 0.13, 0.95)
	st.border_color = Color(0.42, 0.96, 0.72, 0.95)
	st.set_border_width_all(2)
	st.set_corner_radius_all(6)
	st.set_content_margin_all(14)
	_props_panel.add_theme_stylebox_override("panel", st)
	_props_panel.custom_minimum_size = Vector2(380, 0)
	_props_panel.visible = false
	layer.add_child(_props_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_props_panel.add_child(v)
	_props_title = Label.new()
	_props_title.add_theme_color_override("font_color", Color(0.42, 0.96, 0.72))
	v.add_child(_props_title)
	_props_box = VBoxContainer.new()
	_props_box.add_theme_constant_override("separation", 6)
	v.add_child(_props_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var ok := Button.new()
	ok.text = "APPLY"
	ok.pressed.connect(_apply_props)
	row.add_child(ok)
	var cancel := Button.new()
	cancel.text = "CANCEL  [Esc]"
	cancel.pressed.connect(_close_dialogs)
	row.add_child(cancel)


## The choices a setting offers, or [] for free text.
static func _prop_choices(role: String, key: String) -> Array:
	match key:
		"color":
			return (BlockKit.LIGHT_COLORS if role == "light" else BlockKit.SIGN_COLORS).keys()
		"energy":
			return BlockKit.LIGHT_ENERGY.keys()
		"service":
			return BlockKit.TERMINAL_SERVICES
		"who":
			return BlockKit.SPAWN_WHO
		"sheet":
			return BlockKit.PRINT_SHEETS.keys()
		"cell":
			# The current sheet's cells; after changing the sheet, apply and press P again for its list.
			return []
	return []


## P: edit the settings of the block under the cursor (sign text, light colour, terminal service, spawn type).
func _open_props_dialog() -> void:
	if _hover_grid == null or _hover_brick_id <= 0 or _hover_grid.is_module_brick(_hover_brick_id):
		_toast("POINT AT A SIGN, LIGHT, TERMINAL OR SPAWN AND PRESS [P]")
		return
	var rec: Dictionary = _hover_grid.bricks[_hover_brick_id]
	var part := BlockKit.get_part(String(rec["part"]))
	var role := BlockKit.function_role(part)
	if bool(part.get("print", false)):
		role = "print"
	var props: Dictionary = rec.get("props", {})
	if props.is_empty():
		_toast("%s HAS NO SETTINGS" % String(part.get("label", "THIS BLOCK")))
		return
	_close_dialogs()
	_props_grid = _hover_grid
	_props_brick = _hover_brick_id
	_props_title.text = "%s SETTINGS" % String(part.get("label", role)).to_upper()
	for ch in _props_box.get_children():
		ch.queue_free()
	_props_controls.clear()
	for key: String in props.keys():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var lbl := Label.new()
		lbl.text = key.to_upper()
		lbl.custom_minimum_size = Vector2(90, 0)
		row.add_child(lbl)
		var choices := _prop_choices(role, key)
		if key == "cell":
			choices = BlockKit.print_cells(String(props.get("sheet", "screen"))).keys()
			choices.sort()
		if choices.is_empty():
			var le := LineEdit.new()
			le.text = String(props[key])
			le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			le.text_submitted.connect(func(_t: String) -> void: _apply_props())
			row.add_child(le)
			_props_controls[key] = le
		else:
			var ob := OptionButton.new()
			for cval: Variant in choices:
				ob.add_item(String(cval).to_upper())
			ob.select(maxi(0, choices.find(String(props[key]))))
			ob.set_meta("choices", choices)
			ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(ob)
			_props_controls[key] = ob
		_props_box.add_child(row)
	_props_panel.visible = true
	_set_ui_open(true)
	_center_panel(_props_panel)
	for key: String in _props_controls.keys():
		if _props_controls[key] is LineEdit:
			(_props_controls[key] as LineEdit).grab_focus()
			(_props_controls[key] as LineEdit).select_all()
			break


func _apply_props() -> void:
	if _props_grid == null or not _props_grid.bricks.has(_props_brick):
		_close_dialogs()
		return
	var props := {}
	for key: String in _props_controls.keys():
		var ctl: Control = _props_controls[key]
		if ctl is LineEdit:
			props[key] = (ctl as LineEdit).text
		else:
			var choices: Array = ctl.get_meta("choices")
			props[key] = String(choices[(ctl as OptionButton).selected])
	_props_grid.set_brick_props(_props_brick, props)
	_close_dialogs()
	Sfx.ui("clamp", -8.0)
	_toast("SETTINGS APPLIED")


## The terminal or seat within reach of the walker on the root grid: {"role", "props", "dist"} or {}.
func _nearby_function() -> Dictionary:
	var best := {}
	var best_d := 2.4
	var here := _walker.global_position
	for fp: Dictionary in root_grid.function_points():
		var r := String(fp["role"])
		if r != "terminal" and r != "seat":
			continue
		var at := root_grid.global_transform * (fp["transform"] as Transform3D).origin
		var d := at.distance_to(here)
		if d < best_d:
			best_d = d
			best = {"role": r, "props": fp["props"], "dist": d}
	return best


func _prompt_nearby_function() -> void:
	var near := _nearby_function()
	var key := "" if near.is_empty() else "%s:%s" % [near["role"], String((near["props"] as Dictionary).get("service", ""))]
	if key == _near_fn:
		return
	_near_fn = key
	if near.is_empty():
		return
	if String(near["role"]) == "terminal":
		_toast("[E] USE %s TERMINAL" % String((near["props"] as Dictionary).get("service", "trade")).to_upper())
	else:
		_toast("[E] SIT")


## E in walk mode: the game's screens hook in here later; for now the builder says what would open.
func _use_nearby_function() -> void:
	var near := _nearby_function()
	if near.is_empty():
		return
	if String(near["role"]) == "terminal":
		var svc := String((near["props"] as Dictionary).get("service", "trade"))
		_toast("%s TERMINAL — opens the station's %s screen in the game" % [svc.to_upper(), svc])
	else:
		_toast("YOU SIT DOWN (a seat spot NPCs can use too)")
	Sfx.ui("select")


func _load_hero(data: Dictionary) -> void:
	_set_scale_tier(1)
	root_grid.from_dict(data)
	ShipBlueprint.align_to_core(root_grid)
	_editing_hero = true
	_cam_pivot.position = Vector3(60.0, 35.0, 70.0)
	_apply_look()
	_refresh_hud()


## F7: the hero ship flies this blueprint from now on (written into the save).
func _fit_hero() -> void:
	if not _editing_hero:
		_toast("PRESS [F6] TO EDIT THE HERO SHIP FIRST")
		return
	var data := root_grid.to_dict()
	if not ShipBlueprint.store_hero(data):
		_toast("NOT A FLYABLE SHIP — IT NEEDS EXACTLY ONE HULL")
		return
	Sfx.ui("clamp", -6.0)
	_toast("FITTED TO HERO SHIP: %d PHASERS · THRUST x%.2f (SAVED)" % [
		ShipBlueprint.weapon_mounts(root_grid).size(), ShipBlueprint.thrust_scale(root_grid)])


func _fit_and_return() -> void:
	if _editing_hero:
		var data := root_grid.to_dict()
		if not ShipBlueprint.store_hero(data):
			_toast("NOT A FLYABLE SHIP — IT NEEDS EXACTLY ONE HULL")
			return
		Sfx.ui("clamp", -6.0)
	_return_to_game()


func _return_to_game() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs == null:
		return
	var ret := String(gs.get("builder_return_scene"))
	gs.set("builder_mode", "")
	gs.set("builder_return_scene", "")
	if ret != "":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().change_scene_to_file(ret)


func _load_blueprint() -> void:
	if not FileAccess.file_exists(BLUEPRINT_PATH):
		_toast("NO SAVED BLUEPRINT YET (PRESS F5)")
		return
	var f := FileAccess.open(BLUEPRINT_PATH, FileAccess.READ)
	if f == null:
		_toast("LOAD FAILED")
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		root_grid.from_dict(parsed as Dictionary)
		_toast("BLUEPRINT LOADED (%d BRICKS)" % int(root_grid.get_stats()["bricks"]))
	else:
		_toast("INVALID BLUEPRINT FILE")


func _build_bare_core() -> void:
	root_grid.clear_all()
	root_grid.position = Vector3.ZERO
	root_grid.place_brick(Vector3i(-3, 0, -3), "docking_pad", "hull_slate", 0, 0)


## Builds a compact Star Trek TNG bridge bay + sloped Crimson/White exterior hull + spinning Rotor sub-grid
## so you can immediately feel the 0.5 m sub-meter scale (walkable with Tab) and snap new bricks onto it.
func _build_starter_showcase() -> void:
	root_grid.clear_all()
	# Deck floor (10x10 cells = 5.0m x 5.0m TNG carpet floor)
	for gx in range(-4, 6, 2):
		for gz in range(-4, 6, 2):
			root_grid.place_brick(Vector3i(gx, 0, gz), "plate_2x2", "tng_carpet", 0, 0)

	# Forward wraparound LCARS consoles (0.5 m sub-meter detail, 1.0 m tall)
	root_grid.place_brick(Vector3i(-2, 1, -3), "lcars_console", "lcars_amber", 0, 0)
	root_grid.place_brick(Vector3i( 0, 1, -3), "lcars_console", "lcars_amber", 0, 0)
	root_grid.place_brick(Vector3i( 2, 1, -3), "lcars_console", "lcars_amber", 0, 0)

	# Captain's wooden bridge rail behind consoles
	root_grid.place_brick(Vector3i(-2, 1, 1), "beam_4x1", "tng_wood", 0, 0)

	# Forward viewport windows (2x2 cells = 1m x 1m) + TNG beige side bulkheads (2m tall)
	root_grid.place_brick(Vector3i(-2, 2, -4), "window_2x2", "glass_cyan", 0, 0)
	root_grid.place_brick(Vector3i( 0, 2, -4), "window_2x2", "glass_cyan", 0, 0)
	root_grid.place_brick(Vector3i( 2, 2, -4), "window_2x2", "glass_cyan", 0, 0)

	root_grid.place_brick(Vector3i(-4, 1, -3), "wall_2x4", "tng_beige", 1, 0)
	root_grid.place_brick(Vector3i(-4, 1, -1), "wall_2x4", "tng_beige", 1, 0)
	root_grid.place_brick(Vector3i( 5, 1, -3), "wall_2x4", "tng_beige", 1, 0)
	root_grid.place_brick(Vector3i( 5, 1, -1), "wall_2x4", "tng_beige", 1, 0)

	# Exterior Space Engineers / Avorion sloped armor cowling on the flanks & nose
	root_grid.place_brick(Vector3i(-5, 1, -3), "slope_2x1", "hull_red", 1, 0)
	root_grid.place_brick(Vector3i(-5, 1, -1), "slope_2x1", "hull_white", 1, 0)
	root_grid.place_brick(Vector3i( 6, 1, -3), "slope_2x1", "hull_red", 3, 0)
	root_grid.place_brick(Vector3i( 6, 1, -1), "slope_2x1", "hull_white", 3, 0)
	root_grid.place_brick(Vector3i(-2, 1, -5), "slope_2x1", "hull_red", 2, 0)
	root_grid.place_brick(Vector3i( 0, 1, -5), "slope_2x1", "hull_white", 2, 0)
	root_grid.place_brick(Vector3i( 2, 1, -5), "slope_2x1", "hull_red", 2, 0)

	# Rear twin thrusters + phaser turret on deck
	root_grid.place_brick(Vector3i(-3, 1, 5), "thruster", "glow_blue", 0, 1)
	root_grid.place_brick(Vector3i( 3, 1, 5), "thruster", "glow_blue", 0, 1)
	root_grid.place_brick(Vector3i( 3, 1, 2), "turret_mount", "hull_slate", 0, 0)

	# Roof truss bridge + Grid-in-Grid Spinning Rotor with rotating radar arms!
	root_grid.place_brick(Vector3i(-1, 5, -1), "truss_2x1", "hull_slate", 0, 0)
	var rotor_id := root_grid.place_brick(Vector3i(-1, 6, -1), "rotor", "hazard", 0, 0)
	if rotor_id > 0:
		var sub: BlockGrid = root_grid.bricks[rotor_id]["subgrid"]
		if sub != null:
			sub.place_brick(Vector3i(-3, 0, 0), "truss_2x1", "hull_white", 0, 0)
			sub.place_brick(Vector3i( 1, 0, 0), "truss_2x1", "hull_white", 0, 0)
			sub.place_brick(Vector3i(-3, 1, 0), "pillar_1x2", "glow_blue", 0, 0)
			sub.place_brick(Vector3i( 2, 1, 0), "pillar_1x2", "glow_blue", 0, 0)


func _cycle_scale_tier() -> void:
	var next := (_scale_idx + 1) % BlockKit.SCALE_ORDER.size()
	_set_scale_tier(next)
	if next == 2:
		_build_oneill_showcase()
	else:
		_build_starter_showcase()
	var tier_key: String = BlockKit.SCALE_ORDER[_scale_idx]
	_toast("GRID SCALE: %s" % String(BlockKit.SCALE_TIERS[tier_key]["label"]))


func _set_scale_tier(idx: int) -> void:
	_scale_idx = clampi(idx, 0, BlockKit.SCALE_ORDER.size() - 1)
	var tier_key: String = BlockKit.SCALE_ORDER[_scale_idx]
	var new_cell: float = float(BlockKit.SCALE_TIERS[tier_key]["cell_m"])
	root_grid.cell_m = new_cell
	_size = Vector3i.ZERO
	root_grid.position = Vector3.ZERO  # the hero ship blueprint moves the grid to centre its hull
	var mul := new_cell / BlockKit.CELL_M
	_cam_pivot.position = Vector3(6.5, 4.8, 7.5) * mul
	_yaw = -0.55
	_pitch = -0.35
	_apply_look()
	_refresh_hud()


## Demonstrates building an O'Neill Cylinder megastructure out of the exact same BlockKit shapes
## scaled up to 25 m per cell, with a spinning cylindrical habitat mounted on a central rotor.
func _build_oneill_showcase() -> void:
	root_grid.clear_all()
	root_grid.grid_name = "ONeillStation"
	# Non-rotating docking hub core + endcap trusses
	root_grid.place_brick(Vector3i(-3, 0, -3), "docking_pad", "hazard", 0, 0)
	root_grid.place_brick(Vector3i(-1, 1, -1), "truss_2x1", "hull_slate", 0, 0)
	root_grid.place_brick(Vector3i(-1, 2, -1), "truss_2x1", "hull_slate", 0, 0)
	# Spinning habitat drum mounted on a central rotor (1.5 RPM)
	var rid := root_grid.place_brick(Vector3i(-1, 3, -1), "rotor", "hull_white", 0, 0, false)
	if rid > 0:
		var drum: BlockGrid = root_grid.bricks[rid]["subgrid"]
		if drum != null:
			drum.spin_rpm = 1.5
			# Octagonal O'Neill cylinder ring built from bricks, slopes & cyan viewport strips
			for layer_y in [0, 2, 4]:
				drum.place_brick(Vector3i(-2, layer_y, -4), "beam_4x1", "hull_white", 0, 0)
				drum.place_brick(Vector3i(-2, layer_y,  3), "beam_4x1", "hull_white", 0, 0)
				drum.place_brick(Vector3i(-4, layer_y, -2), "beam_4x1", "hull_white", 1, 0)
				drum.place_brick(Vector3i( 3, layer_y, -2), "beam_4x1", "hull_white", 1, 0)
				drum.place_brick(Vector3i(-3, layer_y, -3), "slope_1x1", "hull_red", 2, 0)
				drum.place_brick(Vector3i( 2, layer_y, -3), "slope_1x1", "hull_red", 3, 0)
				drum.place_brick(Vector3i(-3, layer_y,  2), "slope_1x1", "hull_red", 1, 0)
				drum.place_brick(Vector3i( 2, layer_y,  2), "slope_1x1", "hull_red", 0, 0)
			# Sol-lit glass window bands between hull rings
			drum.place_brick(Vector3i(-1, 1, -4), "window_2x2", "glass_cyan", 0, 0)
			drum.place_brick(Vector3i(-1, 1,  3), "window_2x2", "glass_cyan", 0, 0)
			drum.place_brick(Vector3i(-4, 1, -1), "window_2x2", "glass_cyan", 1, 0)
			drum.place_brick(Vector3i( 3, 1, -1), "window_2x2", "glass_cyan", 1, 0)
