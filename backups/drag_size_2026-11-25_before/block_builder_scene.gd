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

# Minimal HUD labels
var _lbl_part: Label
var _lbl_mat: Label
var _swatch_rect: ColorRect
var _lbl_stats: Label
var _lbl_mode: Label
var _lbl_toast: Label
var _toast_t: float = 0.0


func _ready() -> void:
	_setup_environment()
	_setup_root_grid()
	_setup_cameras()
	_setup_ghost()
	_setup_hud()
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
	help.text = "[LMB] Place · [X] Del · [R/T] Rot/Tilt · [Scroll/1-9] Part · [N] Modules · [C/V] Paint · [G] Grid Scale · [M] Mirror · [Tab] Walk/Fly · [F2] TNG · [F4] O'Neill · [F6] Hero Ship · [F7] Fit · [F8] Stock · [F5/F9] Save/Load"
	help.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.offset_top = -34
	help.offset_bottom = -10
	help.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96, 0.9))
	layer.add_child(help)

	# Center-top toast
	_lbl_toast = Label.new()
	_lbl_toast.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_lbl_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_toast.offset_top = 18
	_lbl_toast.offset_bottom = 44
	_lbl_toast.add_theme_color_override("font_color", Color(0.42, 0.96, 0.72))
	_lbl_toast.visible = false
	layer.add_child(_lbl_toast)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_look = mb.pressed
			if not _walk_mode:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed else Input.MOUSE_MODE_VISIBLE
		elif mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_try_place()
			elif mb.button_index == MOUSE_BUTTON_MIDDLE:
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
				_save_blueprint()
			KEY_F9:
				_editing_hero = false
				_load_blueprint()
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
			KEY_N:
				# Jump between the brick list and the module list.
				var first_mod := BlockKit.PART_ORDER.size()
				_part_idx = 0 if _part_idx >= first_mod else first_mod
				Sfx.ui("select")
				_refresh_hud()
				_toast("MODULES" if _part_idx >= first_mod else "BRICKS")
			KEY_ESCAPE:
				if _walk_mode:
					_toggle_walk_mode()
			_:
				if k.keycode >= KEY_1 and k.keycode <= KEY_9:
					var idx := k.keycode - KEY_1
					if idx < BlockKit.PART_ORDER.size():
						_part_idx = idx
						Sfx.ui("select")
						_refresh_hud()


func _physics_process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0:
			_lbl_toast.visible = false
	if _walk_mode:
		_step_walker(delta)
	else:
		_step_fly_camera(delta)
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


func _update_hover_and_ghost() -> void:
	var cam := _active_camera()
	var origin: Vector3
	var dir: Vector3
	if _walk_mode or _dragging_look:
		var center := get_viewport().get_visible_rect().size * 0.5
		origin = cam.project_ray_origin(center)
		dir = cam.project_ray_normal(center)
	else:
		var mpos := get_viewport().get_mouse_position()
		origin = cam.project_ray_origin(mpos)
		dir = cam.project_ray_normal(mpos)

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

	var part_id := _current_part_id()
	var part := BlockKit.get_part(part_id)
	var snap := grid.snap_origin_from_hit(hit["position"] as Vector3, hit["normal"] as Vector3, part_id, _rot_y, _tilt_x)
	_hover_origin = snap
	_hover_valid = grid.can_place(snap, part_id, _rot_y, _tilt_x)

	var span := grid.part_span(part_id, _rot_y, _tilt_x)
	var local_center := BlockGrid.brick_center_local(snap, span, grid.cell_m)
	var local_basis := BlockKit.orientation_basis(_rot_y, _tilt_x)

	# Modules show their footprint box as the ghost.
	var ghost_shape := "cube" if BlockKit.is_module(part) else String(part["shape"])
	_ghost_mesh.mesh = BlockKit.get_shape_mesh(ghost_shape, BlockKit.part_cells(part, grid.cell_m), grid.cell_m)
	_ghost_mesh.material_override = _ghost_valid_mat if _hover_valid else _ghost_invalid_mat
	_ghost_mesh.global_transform = grid.global_transform * Transform3D(local_basis, local_center)
	_ghost_mesh.visible = true


func _try_place() -> void:
	if _hover_grid == null or not _hover_valid:
		return
	var part_id := _current_part_id()
	var mat_id := _current_mat_id()
	if String(BlockKit.get_part(part_id).get("role", "")) == ShipBlueprint.CORE_ROLE and ShipBlueprint.core_id(_hover_grid) >= 0:
		_toast("THIS SHIP ALREADY HAS A HULL")
		return
	var id := _hover_grid.place_brick(_hover_origin, part_id, mat_id, _rot_y, _tilt_x)
	if id > 0:
		Sfx.ui("clamp", -10.0)
		# Optional X-axis symmetry mirror on the root grid
		if _mirror_x and _hover_grid == root_grid:
			# Mirror across the grid's centreline (x = 0 in the parent, so the hero hull's keel when it is loaded),
			# turning sideways-facing parts to face the other side.
			var mirror_rot := (4 - _rot_y) % 4
			var span := root_grid.part_span(part_id, mirror_rot, _tilt_x)
			var plane_cells := roundi(-2.0 * root_grid.position.x / root_grid.cell_m)
			var mirrored := Vector3i(plane_cells - _hover_origin.x - span.x, _hover_origin.y, _hover_origin.z)
			if mirrored != _hover_origin and root_grid.can_place(mirrored, part_id, mirror_rot, _tilt_x):
				root_grid.place_brick(mirrored, part_id, mat_id, mirror_rot, _tilt_x)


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
	Sfx.ui("select")
	_refresh_hud()


func _cycle_mat(step: int) -> void:
	var n := BlockKit.MATERIAL_ORDER.size()
	_mat_idx = ((_mat_idx + step) % n + n) % n
	Sfx.ui("select")
	_refresh_hud()


func _current_part_id() -> String:
	return String(BlockKit.all_part_ids()[_part_idx])


func _current_mat_id() -> String:
	return BlockKit.MATERIAL_ORDER[_mat_idx]


func _refresh_hud() -> void:
	if _lbl_part == null:
		return
	var part_id := _current_part_id()
	var part := BlockKit.get_part(part_id)
	var sz: Vector3i = BlockKit.part_cells(part, root_grid.cell_m)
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
