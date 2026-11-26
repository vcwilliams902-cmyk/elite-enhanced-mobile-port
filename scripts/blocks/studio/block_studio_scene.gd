class_name BlockStudioScene
extends Node3D

## Standalone Block Studio: WorldEdit + BrickCAD authoring tool for the 2kSpace BlockKit.
## Shares BlockKit, BlockGrid, BlockDrag, and DesignLibrary directly with the game so builds
## have exact visual, shader, print-panel, module, and walk-scale parity.

enum Tool { PLACE, SELECT, RESIZE, PAINT, WAND, PICK }
enum DragMode { NONE, PLACE, RESIZE }

const RAY_DIST := 64.0
const FLY_SPEED := 9.0
const FLY_FAST := 24.0
const WALK_SPEED := 4.2
const GRAVITY := 14.0
const JUMP_VEL := 5.2

var root_grid: BlockGrid
var history := BlockHistory.new()

# Camera & movement
var _cam_pivot: Node3D
var _cam: Camera3D
var _walker: CharacterBody3D
var _walk_cam: Camera3D
var _walk_mode := false
var _ortho_mode := false
var _ortho_size := 14.0
var _yaw := -0.65
var _pitch := -0.45
var _orbit_pivot := Vector3.ZERO
var _orbit_dist := 14.0
var _rmb_down := false
var _rmb_moved := false
var _mmb_down := false
var _rmb_press_pos := Vector2.ZERO

# Active authoring state
var _tool: Tool = Tool.PLACE
var _part_id: String = "brick_1x1"
var _mat_id: String = "hull_white"
var _scale_idx: int = 0
var _rot_y: int = 0
var _tilt_x: int = 0
var _size: Vector3i = Vector3i.ZERO   # ZERO = part default
var _sym_x := false
var _sym_z := false
var _sym_x_center := 0
var _sym_z_center := 0

# Hover & drag state
var _hover_grid: BlockGrid = null
var _hover_origin := Vector3i.ZERO
var _hover_valid := false
var _hover_brick_id := -1
var _hover_hit_local := Vector3.ZERO
var _hover_normal_local := Vector3.UP

var _drag: DragMode = DragMode.NONE
var _drag_grid: BlockGrid = null
var _drag_anchor := Vector3i.ZERO
var _drag_axis := 1
var _drag_pos := true
var _drag_moved := false
var _drag_click_origin := Vector3i.ZERO
var _drag_box_origin := Vector3i.ZERO
var _drag_box_span := Vector3i.ONE
var _drag_ok := false
var _drag_brick := -1
var _drag_p0 := Vector3.ZERO
var _drag_start_origin := Vector3i.ZERO
var _drag_start_span := Vector3i.ONE

# Selection, Wand Region & Clipboard
var _selected_ids: Dictionary = {}   # brick_id -> true
var _has_pos1 := false
var _has_pos2 := false
var _pos1 := Vector3i.ZERO
var _pos2 := Vector3i.ZERO
var _clipboard: Dictionary = {}
var _paste_mode := false

# Visual guides
var _ghost_mesh: MeshInstance3D
var _ghost_sym_meshes: Array[MeshInstance3D] = []
var _ghost_valid_mat: StandardMaterial3D
var _ghost_invalid_mat: StandardMaterial3D
var _sym_plane_x: MeshInstance3D
var _sym_plane_z: MeshInstance3D
var _region_box: MeshInstance3D
var _select_boxes_root: Node3D
var _paste_ghost: MeshInstance3D
var _floor_grid: MeshInstance3D

# Current design metadata
var _design_name := "Untitled"
var _design_kind := "prop"
var _design_path := ""   # last saved/opened path (optional)

# UI references
var _hud: CanvasLayer
var _tool_buttons: Dictionary = {}
var _btn_undo: Button
var _btn_redo: Button
var _btn_sym_x: Button
var _btn_sym_z: Button
var _btn_ortho: Button
var _btn_walk: Button
var _opt_scale: OptionButton
var _spin_sym_x: SpinBox
var _spin_sym_z: SpinBox

var _search_edit: LineEdit
var _cat_opt: OptionButton
var _part_list: ItemList
var _part_ids_shown: Array[String] = []
var _mat_grid: GridContainer
var _mat_buttons: Dictionary = {}

var _insp_title: Label
var _insp_box: VBoxContainer
var _insp_props_box: VBoxContainer
var _insp_prop_controls: Dictionary = {}
var _stack_count: SpinBox
var _stack_dir: OptionButton
var _lbl_stats: Label

var _cmd_edit: LineEdit
var _lbl_status: Label
var _lbl_coords: Label

var _file_dialog: FileDialog
var _file_dialog_mode := ""   # "open" or "save"
var _design_dialog: PanelContainer
var _design_list: ItemList
var _design_items: Array = []


func _ready() -> void:
	_setup_environment()
	_setup_root_grid()
	_setup_cameras()
	_setup_guides()
	_setup_ui()
	_build_starter_pad()
	_refresh_part_list()
	_refresh_material_swatches()
	_refresh_ui()
	_set_status("Block Studio ready. Press 1-6 for tools, / for WorldEdit commands, Tab to walk.")


# ==============================================================================
# SCENE SETUP
# ==============================================================================

func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.10, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.62, 0.72)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.45
	sun.light_color = Color(1.0, 0.96, 0.90)
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.45
	fill.light_color = Color(0.72, 0.84, 1.0)
	fill.rotation_degrees = Vector3(25.0, -140.0, 0.0)
	add_child(fill)


func _setup_root_grid() -> void:
	root_grid = BlockGrid.new()
	root_grid.grid_name = "StudioGrid"
	root_grid.cell_m = BlockKit.CELL_M
	root_grid.show_markers = true
	add_child(root_grid)
	root_grid.grid_changed.connect(_on_grid_changed)


func _setup_cameras() -> void:
	_cam_pivot = Node3D.new()
	_cam_pivot.position = Vector3(0.0, 4.5, 9.0)
	add_child(_cam_pivot)

	_cam = Camera3D.new()
	_cam.far = 2000.0
	_cam.near = 0.05
	_cam.current = true
	_cam_pivot.add_child(_cam)
	_apply_look()

	# 1.75 m human walker for Tab walk-scale testing
	_walker = CharacterBody3D.new()
	_walker.add_to_group("door_opener")
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.30
	cap.height = 1.75
	col.shape = cap
	col.position = Vector3(0.0, 0.875, 0.0)
	_walker.add_child(col)
	_walk_cam = Camera3D.new()
	_walk_cam.position = Vector3(0.0, 1.62, 0.0)
	_walk_cam.far = 2000.0
	_walker.add_child(_walk_cam)
	_walker.visible = false
	add_child(_walker)


func _setup_guides() -> void:
	_ghost_valid_mat = BlockKit.make_ghost_material(true)
	_ghost_invalid_mat = BlockKit.make_ghost_material(false)

	_ghost_mesh = MeshInstance3D.new()
	_ghost_mesh.visible = false
	add_child(_ghost_mesh)

	for _i in 3:
		var gm := MeshInstance3D.new()
		gm.visible = false
		add_child(gm)
		_ghost_sym_meshes.append(gm)

	# Symmetry planes (X = cyan, Z = amber)
	_sym_plane_x = _make_plane_guide(Color(0.2, 0.85, 1.0, 0.14), Vector3(0.0, 0.0, 0.0), Vector3(0.0, 90.0, 0.0))
	_sym_plane_z = _make_plane_guide(Color(1.0, 0.68, 0.2, 0.14), Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, 0.0))
	add_child(_sym_plane_x)
	add_child(_sym_plane_z)

	# WorldEdit Wand region wireframe box
	_region_box = MeshInstance3D.new()
	_region_box.visible = false
	add_child(_region_box)

	# Selected bricks wireframe container
	_select_boxes_root = Node3D.new()
	add_child(_select_boxes_root)

	# Paste preview bounding box
	_paste_ghost = MeshInstance3D.new()
	_paste_ghost.visible = false
	add_child(_paste_ghost)

	# Subtle reference ground grid at Y = 0
	_floor_grid = _make_reference_grid()
	add_child(_floor_grid)


func _make_plane_guide(col: Color, pos: Vector3, rot_deg: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(32.0, 20.0)
	pm.orientation = PlaneMesh.FACE_Z
	mi.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.visible = false
	return mi


func _make_reference_grid() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.40, 0.52, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	var half := 20
	var step := root_grid.cell_m
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(-half, half + 1):
		var p := float(i) * step
		var ext := float(half) * step
		im.surface_add_vertex(Vector3(p, 0.002, -ext))
		im.surface_add_vertex(Vector3(p, 0.002, ext))
		im.surface_add_vertex(Vector3(-ext, 0.002, p))
		im.surface_add_vertex(Vector3(ext, 0.002, p))
	im.surface_end()
	mi.mesh = im
	return mi


func _make_wire_box(size: Vector3) -> ImmediateMesh:
	var im := ImmediateMesh.new()
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var c := [
		Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz),
		Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz),
	]
	var edges := [
		[0, 1], [1, 2], [2, 3], [3, 0],
		[4, 5], [5, 6], [6, 7], [7, 4],
		[0, 4], [1, 5], [2, 6], [3, 7],
	]
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for e: Array in edges:
		im.surface_add_vertex(c[e[0]])
		im.surface_add_vertex(c[e[1]])
	im.surface_end()
	return im


func _build_starter_pad() -> void:
	root_grid.clear_all()
	history.clear()
	_selected_ids.clear()
	_has_pos1 = false
	_has_pos2 = false
	# Clean 12x1x12 starter floor pad so the user has an immediate surface to build on
	root_grid.place_brick(Vector3i(-6, -1, -6), "brick_1x1", "hull_slate", 0, 0, true, Vector3i(12, 1, 12))
	root_grid.flush()
	_orbit_pivot = Vector3.ZERO
	_refresh_reference_grid()


func _refresh_reference_grid() -> void:
	if _floor_grid != null:
		_floor_grid.queue_free()
	_floor_grid = _make_reference_grid()
	add_child(_floor_grid)


# ==============================================================================
# DOCKED STUDIO UI
# ==============================================================================

func _setup_ui() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)

	var root_ui := Control.new()
	root_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(root_ui)

	# --- TOP TOOLBAR ---
	var top_panel := _make_panel()
	top_panel.anchor_left = 0.0
	top_panel.anchor_right = 1.0
	top_panel.anchor_top = 0.0
	top_panel.anchor_bottom = 0.0
	top_panel.offset_bottom = 42.0
	root_ui.add_child(top_panel)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 6)
	top_panel.add_child(top_bar)

	_add_btn(top_bar, "New", _on_new_pressed)
	_add_btn(top_bar, "Designs", _open_design_browser)
	_add_btn(top_bar, "Open...", _on_open_file)
	_add_btn(top_bar, "Save", _on_save_file)
	top_bar.add_child(VSeparator.new())

	_btn_undo = _add_btn(top_bar, "Undo", _do_undo)
	_btn_redo = _add_btn(top_bar, "Redo", _do_redo)
	top_bar.add_child(VSeparator.new())

	var tool_defs := [
		[Tool.PLACE, "1 Place"],
		[Tool.SELECT, "2 Select"],
		[Tool.RESIZE, "3 Resize"],
		[Tool.PAINT, "4 Paint"],
		[Tool.WAND, "5 Wand"],
		[Tool.PICK, "6 Pick"],
	]
	for td: Array in tool_defs:
		var t: Tool = td[0]
		var b := _add_btn(top_bar, String(td[1]), func(): _set_tool(t))
		b.toggle_mode = true
		_tool_buttons[t] = b

	top_bar.add_child(VSeparator.new())
	_opt_scale = OptionButton.new()
	for k: String in BlockKit.SCALE_ORDER:
		_opt_scale.add_item(String(BlockKit.SCALE_TIERS[k]["label"]))
	_opt_scale.item_selected.connect(_on_scale_selected)
	top_bar.add_child(_opt_scale)

	top_bar.add_child(VSeparator.new())
	_btn_sym_x = _add_btn(top_bar, "Sym X", func(): _toggle_sym_x())
	_btn_sym_x.toggle_mode = true
	_spin_sym_x = _make_int_spin(-200, 200, 0, func(v: float): _sym_x_center = int(v); _update_sym_planes())
	_spin_sym_x.tooltip_text = "X Symmetry Plane Cell"
	top_bar.add_child(_spin_sym_x)

	_btn_sym_z = _add_btn(top_bar, "Sym Z", func(): _toggle_sym_z())
	_btn_sym_z.toggle_mode = true
	_spin_sym_z = _make_int_spin(-200, 200, 0, func(v: float): _sym_z_center = int(v); _update_sym_planes())
	_spin_sym_z.tooltip_text = "Z Symmetry Plane Cell"
	top_bar.add_child(_spin_sym_z)

	top_bar.add_child(VSeparator.new())
	_btn_ortho = _add_btn(top_bar, "Ortho (5)", _toggle_ortho)
	_btn_ortho.toggle_mode = true
	_btn_walk = _add_btn(top_bar, "Walk (Tab)", _toggle_walk_mode)
	_btn_walk.toggle_mode = true

	# --- LEFT DOCK: PARTS & MATERIALS ---
	var left_panel := _make_panel()
	left_panel.anchor_left = 0.0
	left_panel.anchor_right = 0.0
	left_panel.anchor_top = 0.0
	left_panel.anchor_bottom = 1.0
	left_panel.offset_top = 46.0
	left_panel.offset_bottom = -42.0
	left_panel.offset_right = 240.0
	root_ui.add_child(left_panel)

	var left_vbox := VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_vbox)

	var pal_hdr := Label.new()
	pal_hdr.text = "PARTS PALETTE"
	pal_hdr.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))
	left_vbox.add_child(pal_hdr)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Search parts..."
	_search_edit.text_changed.connect(func(_t: String): _refresh_part_list())
	left_vbox.add_child(_search_edit)

	_cat_opt = OptionButton.new()
	for cat in ["ALL", "HULL", "INTERIOR", "TECH", "FUNCTION", "DECOR", "MODULE", "DESIGNS"]:
		_cat_opt.add_item(cat)
	_cat_opt.item_selected.connect(func(_i: int): _refresh_part_list())
	left_vbox.add_child(_cat_opt)

	_part_list = ItemList.new()
	_part_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_part_list.item_selected.connect(_on_part_selected)
	left_vbox.add_child(_part_list)

	var mat_hdr := Label.new()
	mat_hdr.text = "MATERIALS"
	mat_hdr.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))
	left_vbox.add_child(mat_hdr)

	var mat_scroll := ScrollContainer.new()
	mat_scroll.custom_minimum_size = Vector2(0, 170)
	left_vbox.add_child(mat_scroll)

	_mat_grid = GridContainer.new()
	_mat_grid.columns = 4
	_mat_grid.add_theme_constant_override("h_separation", 4)
	_mat_grid.add_theme_constant_override("v_separation", 4)
	mat_scroll.add_child(_mat_grid)

	# --- RIGHT DOCK: INSPECTOR & WORLDEDIT ---
	var right_panel := _make_panel()
	right_panel.anchor_left = 1.0
	right_panel.anchor_right = 1.0
	right_panel.anchor_top = 0.0
	right_panel.anchor_bottom = 1.0
	right_panel.offset_left = -260.0
	right_panel.offset_top = 46.0
	right_panel.offset_bottom = -42.0
	root_ui.add_child(right_panel)

	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_child(right_scroll)

	var right_vbox := VBoxContainer.new()
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vbox.add_theme_constant_override("separation", 8)
	right_scroll.add_child(right_vbox)

	_insp_title = Label.new()
	_insp_title.text = "INSPECTOR"
	_insp_title.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))
	right_vbox.add_child(_insp_title)

	_insp_box = VBoxContainer.new()
	_insp_box.add_theme_constant_override("separation", 4)
	right_vbox.add_child(_insp_box)

	_insp_props_box = VBoxContainer.new()
	_insp_props_box.add_theme_constant_override("separation", 4)
	right_vbox.add_child(_insp_props_box)

	right_vbox.add_child(HSeparator.new())
	var we_hdr := Label.new()
	we_hdr.text = "WORLDEDIT OPS"
	we_hdr.add_theme_color_override("font_color", Color(1.0, 0.78, 0.42))
	right_vbox.add_child(we_hdr)

	var we_grid := GridContainer.new()
	we_grid.columns = 2
	we_grid.add_theme_constant_override("h_separation", 4)
	we_grid.add_theme_constant_override("v_separation", 4)
	right_vbox.add_child(we_grid)

	_add_btn(we_grid, "Fill", func(): _exec_we_command("//set %s %s" % [_mat_id, _part_id]))
	_add_btn(we_grid, "Walls", func(): _exec_we_command("//walls %s %s" % [_mat_id, _part_id]))
	_add_btn(we_grid, "Paint", func(): _exec_we_command("//paint %s" % _mat_id))
	_add_btn(we_grid, "Hollow", func(): _exec_we_command("//hollow"))
	_add_btn(we_grid, "Clear", func(): _exec_we_command("//clear"))
	_add_btn(we_grid, "Copy", func(): _exec_we_command("//copy"))
	_add_btn(we_grid, "Cut", func(): _exec_we_command("//cut"))
	_add_btn(we_grid, "Paste", func(): _exec_we_command("//paste"))
	_add_btn(we_grid, "Rot 90", func(): _exec_we_command("//rotate 90"))
	_add_btn(we_grid, "Flip X", func(): _exec_we_command("//flip x"))
	_add_btn(we_grid, "Flip Z", func(): _exec_we_command("//flip z"))
	_add_btn(we_grid, "Clear Sel", _clear_selection_and_wand)

	var stack_row := HBoxContainer.new()
	stack_row.add_theme_constant_override("separation", 4)
	right_vbox.add_child(stack_row)
	_stack_count = _make_int_spin(1, 64, 3, func(_v: float): pass)
	stack_row.add_child(_stack_count)
	_stack_dir = OptionButton.new()
	for d in ["+x", "-x", "+y", "-y", "+z", "-z"]:
		_stack_dir.add_item(d)
	stack_row.add_child(_stack_dir)
	_add_btn(stack_row, "Stack", func():
		var dir_tok := _stack_dir.get_item_text(_stack_dir.selected)
		_exec_we_command("//stack %d %s" % [int(_stack_count.value), dir_tok])
	)

	right_vbox.add_child(HSeparator.new())
	_lbl_stats = Label.new()
	_lbl_stats.autowrap_mode = TextServer.AUTOWRAP_WORD
	_lbl_stats.add_theme_font_size_override("font_size", 12)
	right_vbox.add_child(_lbl_stats)

	# --- BOTTOM BAR: WORLDEDIT COMMAND PROMPT + STATUS ---
	var bot_panel := _make_panel()
	bot_panel.anchor_left = 0.0
	bot_panel.anchor_right = 1.0
	bot_panel.anchor_top = 1.0
	bot_panel.anchor_bottom = 1.0
	bot_panel.offset_top = -38.0
	root_ui.add_child(bot_panel)

	var bot_bar := HBoxContainer.new()
	bot_bar.add_theme_constant_override("separation", 8)
	bot_panel.add_child(bot_bar)

	_cmd_edit = LineEdit.new()
	_cmd_edit.custom_minimum_size = Vector2(360, 0)
	_cmd_edit.placeholder_text = "WorldEdit command (press /): //stack 4 +z, //replace a b, //walls, //help"
	_cmd_edit.text_submitted.connect(_on_command_submitted)
	bot_bar.add_child(_cmd_edit)

	_lbl_status = Label.new()
	_lbl_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_status.text = ""
	bot_bar.add_child(_lbl_status)

	_lbl_coords = Label.new()
	_lbl_coords.text = "Cell: (0,0,0)"
	_lbl_coords.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	bot_bar.add_child(_lbl_coords)

	# Native FileDialog for Open/Save .2kbp anywhere
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.filters = PackedStringArray(["*.2kbp ; 2kSpace Blueprint"])
	_file_dialog.current_dir = ProjectSettings.globalize_path(DesignLibrary.STOCK_DIR)
	_file_dialog.file_selected.connect(_on_file_selected)
	_hud.add_child(_file_dialog)

	# Design Library quick browser modal
	_setup_design_browser()


func _setup_design_browser() -> void:
	_design_dialog = _make_panel()
	_design_dialog.visible = false
	_design_dialog.anchor_left = 0.5
	_design_dialog.anchor_right = 0.5
	_design_dialog.anchor_top = 0.5
	_design_dialog.anchor_bottom = 0.5
	_design_dialog.offset_left = -220.0
	_design_dialog.offset_right = 220.0
	_design_dialog.offset_top = -200.0
	_design_dialog.offset_bottom = 200.0
	_hud.add_child(_design_dialog)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_design_dialog.add_child(vb)

	var title := Label.new()
	title.text = "DESIGN LIBRARY (.2kbp)"
	title.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))
	vb.add_child(title)

	_design_list = ItemList.new()
	_design_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(_design_list)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	vb.add_child(btns)
	_add_btn(btns, "Open to Edit", _on_design_open)
	_add_btn(btns, "Place as Piece", _on_design_place)
	_add_btn(btns, "Close", func(): _design_dialog.visible = false)


func _make_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.12, 0.16, 0.92)
	sb.border_color = Color(0.24, 0.30, 0.40, 0.9)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(6)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _add_btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _make_int_spin(min_v: int, max_v: int, val: int, cb: Callable) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = min_v
	sp.max_value = max_v
	sp.step = 1
	sp.value = val
	sp.custom_minimum_size = Vector2(64, 0)
	sp.value_changed.connect(cb)
	return sp


func _refresh_part_list() -> void:
	_part_list.clear()
	_part_ids_shown.clear()
	var query := _search_edit.text.strip_edges().to_lower()
	var cat := _cat_opt.get_item_text(_cat_opt.selected) if _cat_opt.selected >= 0 else "ALL"

	if cat == "DESIGNS":
		for item: Dictionary in DesignLibrary.list():
			var pid := DesignLibrary.PART_PREFIX + String(item["ref"])
			var lbl := "%s (%s)" % [String(item["name"]), String(item["kind"])]
			if query != "" and not lbl.to_lower().contains(query):
				continue
			_part_ids_shown.append(pid)
			_part_list.add_item(lbl)
		return

	for pid: String in BlockKit.all_part_ids():
		var p := BlockKit.get_part(pid)
		var pcat := String(p.get("category", "HULL"))
		if cat != "ALL" and pcat != cat:
			continue
		var lbl := String(p.get("label", pid))
		if query != "" and not lbl.to_lower().contains(query) and not pid.to_lower().contains(query):
			continue
		_part_ids_shown.append(pid)
		_part_list.add_item("%s" % lbl)
		if pid == _part_id:
			_part_list.select(_part_ids_shown.size() - 1)


func _refresh_material_swatches() -> void:
	for c in _mat_grid.get_children():
		c.queue_free()
	_mat_buttons.clear()
	for mid: String in BlockKit.all_material_ids():
		var mdef := BlockKit.get_material_def(mid)
		var col: Color = mdef.get("color", Color.WHITE)
		var b := Button.new()
		b.custom_minimum_size = Vector2(48, 28)
		b.tooltip_text = "%s (%s)" % [String(mdef.get("label", mid)), mid]
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_border_width_all(2)
		sb.border_color = Color.WHITE if mid == _mat_id else Color(0.15, 0.17, 0.22)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.pressed.connect(func(): _select_material(mid))
		_mat_grid.add_child(b)
		_mat_buttons[mid] = b


func _select_material(mid: String) -> void:
	_mat_id = mid
	_refresh_material_swatches()
	_set_status("Material: %s" % mid)


func _on_part_selected(idx: int) -> void:
	if idx < 0 or idx >= _part_ids_shown.size():
		return
	_part_id = _part_ids_shown[idx]
	_size = Vector3i.ZERO
	_set_tool(Tool.PLACE)
	var p := BlockKit.get_part(_part_id)
	if String(p.get("mat", "")) != "":
		_mat_id = String(p["mat"])
		_refresh_material_swatches()
	_set_status("Part: %s" % String(p.get("label", _part_id)))


func _set_tool(t: Tool) -> void:
	_tool = t
	_paste_mode = false
	_paste_ghost.visible = false
	_drag = DragMode.NONE
	_refresh_ui()


func _refresh_ui() -> void:
	for t: Tool in _tool_buttons.keys():
		(_tool_buttons[t] as Button).set_pressed_no_signal(t == _tool)
	_btn_undo.disabled = not history.can_undo()
	_btn_redo.disabled = not history.can_redo()
	_btn_undo.tooltip_text = "Undo: %s" % history.undo_label() if history.can_undo() else "Nothing to undo"
	_btn_redo.tooltip_text = "Redo: %s" % history.redo_label() if history.can_redo() else "Nothing to redo"
	_btn_sym_x.set_pressed_no_signal(_sym_x)
	_btn_sym_z.set_pressed_no_signal(_sym_z)
	_btn_ortho.set_pressed_no_signal(_ortho_mode)
	_btn_walk.set_pressed_no_signal(_walk_mode)
	_update_sym_planes()
	_refresh_inspector()
	_refresh_stats()


func _refresh_stats() -> void:
	var st := root_grid.get_stats()
	var mats: Dictionary = st.get("materials", {})
	_lbl_stats.text = "Design: %s (%.2fm)\nBricks: %d | Mass: %.1f | Thrust: %.0f\nAlloy: %d | Silicate: %d | Crystal: %d" % [
		_design_name, root_grid.cell_m,
		int(st["bricks"]), float(st["mass"]), float(st["thrust"]),
		int(mats.get("alloy", 0)), int(mats.get("silicate", 0)), int(mats.get("crystal", 0)),
	]


func _refresh_inspector() -> void:
	for c in _insp_box.get_children():
		c.queue_free()
	for c in _insp_props_box.get_children():
		c.queue_free()
	_insp_prop_controls.clear()

	if _has_pos1 and _has_pos2:
		var rb := BlockOps.region_bounds(_pos1, _pos2)
		var lo: Vector3i = rb[0]
		var hi: Vector3i = rb[1]
		var sz := hi - lo
		var lbl := Label.new()
		lbl.text = "Wand Region: %dx%dx%d cells\n(%.2fx%.2fx%.2fm)\nOrigin: (%d,%d,%d)" % [
			sz.x, sz.y, sz.z,
			sz.x * root_grid.cell_m, sz.y * root_grid.cell_m, sz.z * root_grid.cell_m,
			lo.x, lo.y, lo.z,
		]
		lbl.add_theme_font_size_override("font_size", 12)
		_insp_box.add_child(lbl)

	if _selected_ids.is_empty():
		_insp_title.text = "INSPECTOR (None)"
		return

	if _selected_ids.size() > 1:
		_insp_title.text = "INSPECTOR (%d bricks)" % _selected_ids.size()
		var lbl := Label.new()
		lbl.text = "Use Arrows/PgUp/PgDn to nudge,\nDel to delete, Ctrl+C to copy."
		lbl.add_theme_font_size_override("font_size", 12)
		_insp_box.add_child(lbl)
		return

	var bid := int(_selected_ids.keys()[0])
	if not root_grid.bricks.has(bid):
		_selected_ids.erase(bid)
		return
	var r: Dictionary = root_grid.bricks[bid]
	var part := BlockKit.get_part(String(r["part"]))
	_insp_title.text = "BRICK #%d: %s" % [bid, String(part.get("label", r["part"]))]

	var o: Vector3i = r["origin"]
	var sz: Vector3i = r["size"]
	var info := Label.new()
	info.text = "Mat: %s\nOrigin: (%d, %d, %d)\nSize: %dx%dx%d | RotY: %d | TiltX: %d" % [
		String(r["mat"]), o.x, o.y, o.z, sz.x, sz.y, sz.z, int(r["rot_y"]), int(r["tilt_x"]),
	]
	info.add_theme_font_size_override("font_size", 12)
	_insp_box.add_child(info)

	# Dynamic props editor for function bricks, arc_wall, print_panel
	var props: Dictionary = BlockKit.merged_props(part, r.get("props", {}) as Dictionary)
	if not props.is_empty():
		for k: String in props.keys():
			var row := HBoxContainer.new()
			var kl := Label.new()
			kl.text = k
			kl.custom_minimum_size = Vector2(64, 0)
			row.add_child(kl)
			var choices := _prop_choices(part, k, props)
			if not choices.is_empty():
				var opt := OptionButton.new()
				opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				for idx in choices.size():
					opt.add_item(String(choices[idx]))
					if String(choices[idx]) == String(props[k]):
						opt.select(idx)
				opt.set_meta("choices", choices)
				row.add_child(opt)
				_insp_prop_controls[k] = opt
			else:
				var le := LineEdit.new()
				le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				le.text = String(props[k])
				row.add_child(le)
				_insp_prop_controls[k] = le
			_insp_props_box.add_child(row)
		_add_btn(_insp_props_box, "Apply Props", func(): _apply_inspector_props(bid))


func _prop_choices(part: Dictionary, key: String, props: Dictionary) -> Array:
	if bool(part.get("print", false)):
		if key == "sheet":
			return ["screen", "detail"]
		if key == "cell":
			return BlockKit.print_cells(String(props.get("sheet", "screen"))).keys()
	match String(part.get("role", "")):
		"light":
			if key == "color": return BlockKit.LIGHT_COLORS.keys()
			if key == "energy": return BlockKit.LIGHT_ENERGY.keys()
		"sign":
			if key == "color": return BlockKit.SIGN_COLORS.keys()
		"terminal":
			if key == "service": return BlockKit.TERMINAL_SERVICES
		"spawn":
			if key == "who": return BlockKit.SPAWN_WHO
	return []


func _apply_inspector_props(bid: int) -> void:
	if not root_grid.bricks.has(bid):
		return
	var r: Dictionary = root_grid.bricks[bid]
	var before := BlockHistory.snapshot(r)
	var new_props: Dictionary = (r.get("props", {}) as Dictionary).duplicate(true)
	for k: String in _insp_prop_controls.keys():
		var ctrl: Control = _insp_prop_controls[k]
		if ctrl is OptionButton:
			var ob := ctrl as OptionButton
			var choices: Array = ob.get_meta("choices")
			if ob.selected >= 0 and ob.selected < choices.size():
				new_props[k] = choices[ob.selected]
		elif ctrl is LineEdit:
			var txt := (ctrl as LineEdit).text.strip_edges()
			if typeof(before["props"].get(k, "")) == TYPE_INT:
				new_props[k] = int(txt)
			elif typeof(before["props"].get(k, "")) == TYPE_FLOAT:
				new_props[k] = float(txt)
			else:
				new_props[k] = txt
	if root_grid.set_brick_props(bid, new_props):
		var after := BlockHistory.snapshot(root_grid.bricks[bid])
		history.begin("Edit Props")
		history.record_modify(before, after)
		history.commit()
		root_grid.flush()
		_refresh_ui()
		_set_status("Updated brick #%d props" % bid)


func _set_status(msg: String) -> void:
	if _lbl_status != null:
		_lbl_status.text = msg


func _on_grid_changed() -> void:
	_refresh_stats()
	_refresh_selection_visuals()


# ==============================================================================
# INPUT & CAMERA
# ==============================================================================

func _ui_typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


func _pointer_over_ui() -> bool:
	return get_viewport().gui_get_hovered_control() != null


func _input(event: InputEvent) -> void:
	# Quick slash to focus WorldEdit command bar
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.keycode == KEY_SLASH and not _ui_typing():
			_cmd_edit.grab_focus()
			_cmd_edit.text = "//"
			_cmd_edit.caret_column = 2
			get_viewport().set_input_as_handled()
			return
		if k.keycode == KEY_ESCAPE:
			if _ui_typing():
				_cmd_edit.release_focus()
				_search_edit.release_focus()
			elif _design_dialog.visible:
				_design_dialog.visible = false
			elif _paste_mode:
				_paste_mode = false
				_paste_ghost.visible = false
				_set_status("Paste cancelled")
			else:
				_selected_ids.clear()
				_refresh_selection_visuals()
				_refresh_inspector()
			return

	if _ui_typing() or _design_dialog.visible or _file_dialog.visible:
		return

	# Walk-mode mouse look
	if _walk_mode:
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var mm := event as InputEventMouseMotion
			_yaw -= mm.relative.x * 0.004
			_pitch = clampf(_pitch - mm.relative.y * 0.004, -1.45, 1.45)
			_apply_look()
			return
		if event is InputEventKey and event.pressed and not event.echo:
			if (event as InputEventKey).keycode == KEY_TAB:
				_toggle_walk_mode()
			return
		return

	# Camera & Mouse buttons
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed and not _pointer_over_ui():
				_rmb_down = true
				_rmb_moved = false
				_rmb_press_pos = mb.position
			elif not mb.pressed:
				var was_click := _rmb_down and not _rmb_moved
				_rmb_down = false
				if was_click and _tool == Tool.WAND and not _pointer_over_ui():
					_wand_set_pos(2)
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed and not _pointer_over_ui():
				_mmb_down = true
			elif not mb.pressed:
				_mmb_down = false
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and not _pointer_over_ui():
			_zoom_camera(-1.0)
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and not _pointer_over_ui():
			_zoom_camera(1.0)
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and not _pointer_over_ui():
				_on_left_press(mb)
			elif not mb.pressed and _drag != DragMode.NONE:
				_end_drag()
			return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _rmb_down:
			if mm.position.distance_to(_rmb_press_pos) > 4.0:
				_rmb_moved = true
			_yaw -= mm.relative.x * 0.005
			_pitch = clampf(_pitch - mm.relative.y * 0.005, -1.48, 1.48)
			_apply_look()
		elif _mmb_down:
			if mm.shift_pressed:
				# Pan pivot
				var pan_scale := _orbit_dist * 0.0022
				var right := _cam_pivot.global_transform.basis.x
				var up := _cam_pivot.global_transform.basis.y
				var delta := (-right * mm.relative.x + up * mm.relative.y) * pan_scale
				_cam_pivot.position += delta
				_orbit_pivot += delta
			else:
				# Orbit around _orbit_pivot
				_yaw -= mm.relative.x * 0.006
				_pitch = clampf(_pitch - mm.relative.y * 0.006, -1.48, 1.48)
				_apply_orbit()
		return

	# Keyboard shortcuts
	if event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event as InputEventKey)


func _handle_key(k: InputEventKey) -> void:
	if k.ctrl_pressed:
		match k.keycode:
			KEY_Z:
				if k.shift_pressed: _do_redo()
				else: _do_undo()
				return
			KEY_Y:
				_do_redo()
				return
			KEY_C:
				_exec_we_command("//copy")
				return
			KEY_X:
				_exec_we_command("//cut")
				return
			KEY_V:
				_exec_we_command("//paste")
				return
			KEY_D:
				_duplicate_selection()
				return
			KEY_S:
				_on_save_file()
				return

	match k.keycode:
		KEY_1: _set_tool(Tool.PLACE)
		KEY_2: _set_tool(Tool.SELECT)
		KEY_3: _set_tool(Tool.RESIZE)
		KEY_4: _set_tool(Tool.PAINT)
		KEY_5: _set_tool(Tool.WAND)
		KEY_6, KEY_I: _set_tool(Tool.PICK)
		KEY_TAB: _toggle_walk_mode()
		KEY_M: _toggle_sym_x()
		KEY_N: _toggle_sym_z()
		KEY_R:
			if _paste_mode:
				_clipboard = BlockOps.transform_clipboard(_clipboard, 1)
				_set_status("Clipboard rotated 90 deg")
			else:
				_rot_y = (_rot_y + 1) % 4
				_set_status("Rot Y: %d deg" % (_rot_y * 90))
		KEY_T:
			_tilt_x = (_tilt_x + 1) % 4
			_set_status("Tilt X: %d deg" % (_tilt_x * 90))
		KEY_H:
			if _paste_mode:
				_clipboard = BlockOps.transform_clipboard(_clipboard, 0, true, false)
				_set_status("Clipboard flipped X")
		KEY_J:
			if _paste_mode:
				_clipboard = BlockOps.transform_clipboard(_clipboard, 0, false, true)
				_set_status("Clipboard flipped Z")
		KEY_BRACKETLEFT: _change_height(-1)
		KEY_BRACKETRIGHT: _change_height(1)
		KEY_DELETE, KEY_BACKSPACE: _delete_selected_or_hovered()
		KEY_X: _delete_hovered()
		KEY_F: _frame_focus()
		KEY_KP_5: _toggle_ortho()
		KEY_KP_1: _snap_view(0.0, 0.0, "Front")
		KEY_KP_3: _snap_view(-PI * 0.5, 0.0, "Right")
		KEY_KP_7: _snap_view(0.0, -1.55, "Top")
		KEY_LEFT: _nudge_selection(Vector3i(-1, 0, 0) * (4 if k.shift_pressed else 1))
		KEY_RIGHT: _nudge_selection(Vector3i(1, 0, 0) * (4 if k.shift_pressed else 1))
		KEY_UP: _nudge_selection(Vector3i(0, 0, -1) * (4 if k.shift_pressed else 1))
		KEY_DOWN: _nudge_selection(Vector3i(0, 0, 1) * (4 if k.shift_pressed else 1))
		KEY_PAGEUP: _nudge_selection(Vector3i(0, 1, 0) * (4 if k.shift_pressed else 1))
		KEY_PAGEDOWN: _nudge_selection(Vector3i(0, -1, 0) * (4 if k.shift_pressed else 1))


func _physics_process(delta: float) -> void:
	if _walk_mode:
		_step_walker(delta)
		return
	if not _ui_typing():
		_step_fly_camera(delta)
	if _drag != DragMode.NONE:
		_update_drag()
	else:
		_update_hover()


func _step_fly_camera(delta: float) -> void:
	var dir := Vector3.ZERO
	var basis := _cam_pivot.global_transform.basis
	if Input.is_key_pressed(KEY_W): dir -= basis.z
	if Input.is_key_pressed(KEY_S): dir += basis.z
	if Input.is_key_pressed(KEY_A): dir -= basis.x
	if Input.is_key_pressed(KEY_D): dir += basis.x
	if Input.is_key_pressed(KEY_E): dir += Vector3.UP
	if Input.is_key_pressed(KEY_Q): dir -= Vector3.UP
	if dir.length_squared() > 0.001:
		var spd := FLY_FAST if Input.is_key_pressed(KEY_SHIFT) else FLY_SPEED
		var step := dir.normalized() * spd * delta
		_cam_pivot.position += step
		_orbit_pivot += step


func _step_walker(delta: float) -> void:
	var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): move += fwd
	if Input.is_key_pressed(KEY_S): move -= fwd
	if Input.is_key_pressed(KEY_D): move += right
	if Input.is_key_pressed(KEY_A): move -= right
	if move.length_squared() > 0.001:
		move = move.normalized() * WALK_SPEED
	_walker.velocity.x = move.x
	_walker.velocity.z = move.z
	if not _walker.is_on_floor():
		_walker.velocity.y -= GRAVITY * delta
	elif Input.is_key_pressed(KEY_SPACE):
		_walker.velocity.y = JUMP_VEL
	_walker.move_and_slide()


func _apply_look() -> void:
	if _walk_mode:
		_walker.rotation.y = _yaw
		_walk_cam.rotation.x = _pitch
	else:
		_cam_pivot.rotation = Vector3(_pitch, _yaw, 0.0)


func _apply_orbit() -> void:
	var b := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	_cam_pivot.position = _orbit_pivot + b.z * _orbit_dist
	_cam_pivot.rotation = Vector3(_pitch, _yaw, 0.0)


func _zoom_camera(dir: float) -> void:
	if _ortho_mode:
		_ortho_size = clampf(_ortho_size * (1.15 if dir > 0.0 else 0.87), 1.0, 400.0)
		_cam.size = _ortho_size
	else:
		_orbit_dist = clampf(_orbit_dist * (1.15 if dir > 0.0 else 0.87), 1.0, 400.0)
		_cam_pivot.position += _cam_pivot.global_transform.basis.z * (dir * maxf(0.4, _orbit_dist * 0.12))


func _toggle_ortho() -> void:
	_ortho_mode = not _ortho_mode
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL if _ortho_mode else Camera3D.PROJECTION_PERSPECTIVE
	_cam.size = _ortho_size
	_refresh_ui()


func _snap_view(yaw: float, pitch: float, label: String) -> void:
	_yaw = yaw
	_pitch = pitch
	_apply_orbit()
	_set_status("View: %s" % label)


func _frame_focus() -> void:
	if not _selected_ids.is_empty():
		var b := BlockOps.bricks_bounds(root_grid, _selected_ids.keys())
		var lo: Vector3i = b[0]
		var hi: Vector3i = b[1]
		_orbit_pivot = root_grid.to_global((Vector3(lo + hi) * 0.5) * root_grid.cell_m)
		_orbit_dist = maxf(4.0, Vector3(hi - lo).length() * root_grid.cell_m * 1.4)
	elif _has_pos1 and _has_pos2:
		var rb := BlockOps.region_bounds(_pos1, _pos2)
		var lo: Vector3i = rb[0]
		var hi: Vector3i = rb[1]
		_orbit_pivot = root_grid.to_global((Vector3(lo + hi) * 0.5) * root_grid.cell_m)
		_orbit_dist = maxf(4.0, Vector3(hi - lo).length() * root_grid.cell_m * 1.4)
	else:
		_orbit_pivot = Vector3.ZERO
		_orbit_dist = 14.0
	_apply_orbit()


func _toggle_walk_mode() -> void:
	_walk_mode = not _walk_mode
	if _walk_mode:
		_walker.position = Vector3(_cam_pivot.position.x, maxf(0.2, _cam_pivot.position.y), _cam_pivot.position.z)
		_walker.velocity = Vector3.ZERO
		_walker.visible = true
		_walk_cam.current = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_ghost_mesh.visible = false
		_hide_sym_ghosts()
		_set_status("Walk mode (1.75 m). Press Tab to return to Studio.")
	else:
		_walker.visible = false
		_cam.current = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_set_status("Studio mode.")
	_refresh_ui()


# ==============================================================================
# RAYCASTING, HOVER & TOOLS
# ==============================================================================

func _cursor_ray() -> Array:
	var mp := get_viewport().get_mouse_position()
	return [_cam.project_ray_origin(mp), _cam.project_ray_normal(mp)]


func _update_hover() -> void:
	_hover_grid = null
	_hover_brick_id = -1
	_hover_valid = false
	_ghost_mesh.visible = false
	_hide_sym_ghosts()
	_paste_ghost.visible = false

	if _pointer_over_ui():
		return

	var ray := _cursor_ray()
	var ro: Vector3 = ray[0]
	var rd: Vector3 = ray[1]
	var query := PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_DIST)
	query.collision_mask = 0xFFFFFFFF
	var hit := get_world_3d().direct_space_state.intersect_ray(query)

	if not hit.is_empty():
		var col_node: Node = hit["collider"]
		var grid := _grid_from_collider(col_node)
		if grid != null:
			_hover_grid = grid
			var hit_w: Vector3 = hit["position"]
			var norm_w: Vector3 = hit["normal"]
			_hover_hit_local = grid.to_local(hit_w)
			_hover_normal_local = (grid.global_transform.basis.inverse() * norm_w).normalized()
			_hover_brick_id = grid.brick_id_at_hit(hit_w, norm_w)
			_hover_origin = grid.snap_origin_from_hit(hit_w, norm_w, _part_id, _rot_y, _tilt_x, _size)
	else:
		# Ground plane fallback at Y = 0
		if absf(rd.y) > 0.001:
			var t := -ro.y / rd.y
			if t > 0.0 and t < RAY_DIST:
				_hover_grid = root_grid
				var wp := ro + rd * t
				_hover_hit_local = root_grid.to_local(wp)
				_hover_normal_local = Vector3.UP
				var c := Vector3i(
					floori(_hover_hit_local.x / root_grid.cell_m),
					0,
					floori(_hover_hit_local.z / root_grid.cell_m)
				)
				_hover_origin = c

	if _hover_grid == null:
		return

	_lbl_coords.text = "Cell: (%d, %d, %d) | Brick: %s" % [
		_hover_origin.x, _hover_origin.y, _hover_origin.z,
		"#%d" % _hover_brick_id if _hover_brick_id != -1 else "-"
	]

	if _paste_mode and not _clipboard.is_empty():
		var sz: Vector3i = _clipboard["size"]
		var ext := Vector3(sz) * _hover_grid.cell_m
		_paste_ghost.mesh = _make_wire_box(ext)
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color(0.3, 1.0, 0.55)
		pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_paste_ghost.material_override = pmat
		_paste_ghost.global_position = _hover_grid.to_global(BlockGrid.brick_center_local(_hover_origin, sz, _hover_grid.cell_m))
		_paste_ghost.visible = true
		return

	if _tool == Tool.PLACE:
		var part := BlockKit.get_part(_part_id)
		var base := BlockKit.brick_size(part, _size, _hover_grid.cell_m)
		var span := BlockKit.span_of(base, _rot_y, _tilt_x)
		_hover_valid = _hover_grid.can_place(_hover_origin, _part_id, _rot_y, _tilt_x, _size)
		_show_ghost(_hover_grid, part, _hover_origin, span, _rot_y, _tilt_x, _hover_valid)


func _show_ghost(grid: BlockGrid, part: Dictionary, origin: Vector3i, span: Vector3i, ry: int, tx: int, ok: bool) -> void:
	var unrot := BlockDrag.unrotated_size(span, ry, tx)
	var shape := String(part.get("shape", "cube"))
	var mesh: Mesh = BlockKit.get_shape_mesh(shape, unrot, grid.cell_m) if not BlockKit.is_module(part) \
		else BlockKit.get_shape_mesh("cube", unrot, grid.cell_m)
	_ghost_mesh.mesh = mesh
	_ghost_mesh.material_override = _ghost_valid_mat if ok else _ghost_invalid_mat
	_ghost_mesh.global_transform = grid.global_transform * Transform3D(
		BlockKit.orientation_basis(ry, tx),
		BlockGrid.brick_center_local(origin, span, grid.cell_m)
	)
	_ghost_mesh.visible = true

	# Show mirrored ghost previews
	_hide_sym_ghosts()
	var mirrors := _mirrored_placements(origin, span, ry)
	for i in mini(mirrors.size(), _ghost_sym_meshes.size()):
		var m: Dictionary = mirrors[i]
		var mo: Vector3i = m["origin"]
		var mry: int = int(m["rot_y"])
		var mspan: Vector3i = m["span"]
		var mok := grid.can_place(mo, _part_id, mry, tx, unrot)
		var gm := _ghost_sym_meshes[i]
		gm.mesh = mesh
		gm.material_override = _ghost_valid_mat if mok else _ghost_invalid_mat
		gm.global_transform = grid.global_transform * Transform3D(
			BlockKit.orientation_basis(mry, tx),
			BlockGrid.brick_center_local(mo, mspan, grid.cell_m)
		)
		gm.visible = true


func _hide_sym_ghosts() -> void:
	for gm in _ghost_sym_meshes:
		gm.visible = false


func _mirrored_placements(origin: Vector3i, span: Vector3i, ry: int) -> Array:
	var out: Array = []
	if _sym_x:
		var mx := BlockOps.mirror_origin(origin, span, 0, _sym_x_center)
		if mx != origin:
			out.append({"origin": mx, "span": span, "rot_y": BlockOps.mirror_rot_y(ry, 0)})
	if _sym_z:
		var mz := BlockOps.mirror_origin(origin, span, 2, _sym_z_center)
		if mz != origin:
			out.append({"origin": mz, "span": span, "rot_y": BlockOps.mirror_rot_y(ry, 2)})
	if _sym_x and _sym_z:
		var mxz := BlockOps.mirror_origin(BlockOps.mirror_origin(origin, span, 0, _sym_x_center), span, 2, _sym_z_center)
		if mxz != origin:
			out.append({"origin": mxz, "span": span, "rot_y": BlockOps.mirror_rot_y(BlockOps.mirror_rot_y(ry, 0), 2)})
	return out


func _grid_from_collider(node: Node) -> BlockGrid:
	var cur := node
	while cur != null:
		if cur is BlockGrid:
			return cur as BlockGrid
		cur = cur.get_parent()
	return null


func _on_left_press(mb: InputEventMouseButton) -> void:
	if _hover_grid == null:
		return

	# Alt+Click in any tool = Eyedropper
	if mb.alt_pressed or _tool == Tool.PICK:
		_eyedrop_hovered()
		return

	# Paste preview stamp
	if _paste_mode and not _clipboard.is_empty():
		var placed := BlockOps.paste_clipboard(_hover_grid, _clipboard, _hover_origin, history, false, "Paste")
		_set_status("Pasted %d brick(s)" % placed.size())
		if not mb.shift_pressed:
			_paste_mode = false
			_paste_ghost.visible = false
		_refresh_ui()
		return

	match _tool:
		Tool.PLACE:
			_begin_place_drag()
		Tool.SELECT:
			_select_hovered(mb.shift_pressed)
		Tool.RESIZE:
			_begin_resize_drag()
		Tool.PAINT:
			_paint_hovered()
		Tool.WAND:
			_wand_set_pos(1)


func _begin_place_drag() -> void:
	var part := BlockKit.get_part(_part_id)
	if not BlockKit.is_stretchable(part):
		_place_with_symmetry(_hover_grid, _hover_origin, _hover_grid.part_span(_part_id, _rot_y, _tilt_x))
		return
	var dom := BlockDrag.dominant_axis(_hover_normal_local)
	_drag = DragMode.PLACE
	_drag_grid = _hover_grid
	_drag_axis = int(dom[0])
	_drag_pos = bool(dom[1])
	_drag_anchor = BlockDrag.anchor_cell(_hover_hit_local, _hover_normal_local, _hover_grid.cell_m)
	_drag_moved = false
	_drag_click_origin = _hover_origin
	var base := BlockKit.brick_size(part, _size, _hover_grid.cell_m)
	_drag_box_span = BlockKit.span_of(base, _rot_y, _tilt_x)
	_drag_box_origin = _hover_origin
	_drag_ok = _hover_valid


func _begin_resize_drag() -> void:
	if _hover_brick_id == -1 or _hover_grid.is_module_brick(_hover_brick_id):
		return
	var rec: Dictionary = _hover_grid.bricks[_hover_brick_id]
	var part := BlockKit.get_part(String(rec["part"]))
	if not BlockKit.is_stretchable(part):
		_set_status("This part cannot be resized.")
		return
	var dom := BlockDrag.dominant_axis(_hover_normal_local)
	_drag = DragMode.RESIZE
	_drag_grid = _hover_grid
	_drag_brick = _hover_brick_id
	_drag_axis = int(dom[0])
	_drag_pos = bool(dom[1])
	_drag_p0 = _hover_hit_local
	_drag_start_origin = rec["origin"]
	_drag_start_span = rec["span"]
	_drag_box_origin = _drag_start_origin
	_drag_box_span = _drag_start_span
	_drag_ok = true


func _update_drag() -> void:
	if _drag_grid == null:
		_drag = DragMode.NONE
		return
	var ray := _cursor_ray()
	var inv := _drag_grid.global_transform.affine_inverse()
	var ro := inv * (ray[0] as Vector3)
	var rd := (inv.basis * (ray[1] as Vector3)).normalized()

	if _drag == DragMode.PLACE:
		var cell: Variant = BlockDrag.plane_cell(ro, rd, _drag_anchor, _drag_axis, _drag_grid.cell_m)
		if cell == null:
			return
		var c := cell as Vector3i
		if c != _drag_anchor:
			_drag_moved = true
		var part := BlockKit.get_part(_part_id)
		var base := BlockKit.brick_size(part, _size, _drag_grid.cell_m)
		var default_span := BlockKit.span_of(base, _rot_y, _tilt_x)
		if _drag_moved:
			var fp := BlockDrag.footprint(_drag_anchor, c, _drag_axis, _drag_pos, default_span[_drag_axis])
			_drag_box_origin = fp[0]
			_drag_box_span = fp[1]
		else:
			_drag_box_origin = _drag_click_origin
			_drag_box_span = default_span
		var unrot := BlockDrag.unrotated_size(_drag_box_span, _rot_y, _tilt_x)
		_drag_ok = _drag_grid.can_place(_drag_box_origin, _part_id, _rot_y, _tilt_x, unrot)
		_show_ghost(_drag_grid, part, _drag_box_origin, _drag_box_span, _rot_y, _tilt_x, _drag_ok)
		_lbl_coords.text = "Size: %dx%dx%d (%.2fx%.2fx%.2fm)" % [
			_drag_box_span.x, _drag_box_span.y, _drag_box_span.z,
			_drag_box_span.x * _drag_grid.cell_m, _drag_box_span.y * _drag_grid.cell_m, _drag_box_span.z * _drag_grid.cell_m,
		]
	elif _drag == DragMode.RESIZE:
		if not _drag_grid.bricks.has(_drag_brick):
			_drag = DragMode.NONE
			return
		var axis_dir := Vector3.ZERO
		axis_dir[_drag_axis] = 1.0 if _drag_pos else -1.0
		var steps := BlockDrag.line_steps(ro, rd, _drag_p0, axis_dir, _drag_grid.cell_m)
		var res := BlockDrag.push_face(_drag_start_origin, _drag_start_span, _drag_axis, _drag_pos, steps)
		_drag_box_origin = res[0]
		_drag_box_span = res[1]
		var rec: Dictionary = _drag_grid.bricks[_drag_brick]
		var part := BlockKit.get_part(String(rec["part"]))
		_show_ghost(_drag_grid, part, _drag_box_origin, _drag_box_span, int(rec["rot_y"]), int(rec["tilt_x"]), true)
		_lbl_coords.text = "Resize: %dx%dx%d (%.2fx%.2fx%.2fm)" % [
			_drag_box_span.x, _drag_box_span.y, _drag_box_span.z,
			_drag_box_span.x * _drag_grid.cell_m, _drag_box_span.y * _drag_grid.cell_m, _drag_box_span.z * _drag_grid.cell_m,
		]


func _end_drag() -> void:
	if _drag == DragMode.PLACE and _drag_grid != null:
		_place_with_symmetry(_drag_grid, _drag_box_origin, _drag_box_span)
	elif _drag == DragMode.RESIZE and _drag_grid != null and _drag_grid.bricks.has(_drag_brick):
		var rec: Dictionary = _drag_grid.bricks[_drag_brick]
		if _drag_box_origin != _drag_start_origin or _drag_box_span != _drag_start_span:
			var before := BlockHistory.snapshot(rec)
			var unrot := BlockDrag.unrotated_size(_drag_box_span, int(rec["rot_y"]), int(rec["tilt_x"]))
			if _drag_grid.resize_brick(_drag_brick, _drag_box_origin, unrot):
				var after := BlockHistory.snapshot(_drag_grid.bricks[_drag_brick])
				history.begin("Resize Brick")
				history.record_modify(before, after)
				history.commit()
				_drag_grid.flush()
				_set_status("Resized brick #%d to %dx%dx%d" % [_drag_brick, _drag_box_span.x, _drag_box_span.y, _drag_box_span.z])
				_refresh_ui()
			else:
				_set_status("Resize blocked by neighbouring brick.")
	_drag = DragMode.NONE
	_ghost_mesh.visible = false
	_hide_sym_ghosts()


func _place_with_symmetry(grid: BlockGrid, origin: Vector3i, span: Vector3i) -> void:
	var unrot := BlockDrag.unrotated_size(span, _rot_y, _tilt_x)
	history.begin("Place %s" % _part_id)
	var placed := 0
	var id := grid.place_brick(origin, _part_id, _mat_id, _rot_y, _tilt_x, true, unrot)
	if id != -1:
		history.record_add(grid.bricks[id])
		placed += 1
	for m: Dictionary in _mirrored_placements(origin, span, _rot_y):
		var mid := grid.place_brick(m["origin"] as Vector3i, _part_id, _mat_id, int(m["rot_y"]), _tilt_x, true, unrot)
		if mid != -1:
			history.record_add(grid.bricks[mid])
			placed += 1
	grid.flush()
	history.commit()
	if placed > 0:
		_set_status("Placed %d brick(s)" % placed)
		_refresh_ui()


func _select_hovered(additive: bool) -> void:
	if not additive:
		_selected_ids.clear()
	if _hover_brick_id != -1:
		if additive and _selected_ids.has(_hover_brick_id):
			_selected_ids.erase(_hover_brick_id)
		else:
			_selected_ids[_hover_brick_id] = true
	_refresh_selection_visuals()
	_refresh_inspector()


func _paint_hovered() -> void:
	if _hover_grid == null or _hover_brick_id == -1:
		return
	var targets: Array = [_hover_brick_id]
	var rec: Dictionary = _hover_grid.bricks[_hover_brick_id]
	var o: Vector3i = rec["origin"]
	var sp: Vector3i = rec["span"]
	for m: Dictionary in _mirrored_placements(o, sp, int(rec["rot_y"])):
		var mo: Vector3i = m["origin"]
		var mid := _hover_grid.cell_owner(mo)
		if mid != -1 and not targets.has(mid):
			targets.append(mid)
	var changed := BlockOps.paint_bricks(_hover_grid, targets, _mat_id, "", history)
	if changed > 0:
		_set_status("Painted %d brick(s) -> %s" % [changed, _mat_id])
		_refresh_ui()


func _eyedrop_hovered() -> void:
	if _hover_grid == null or _hover_brick_id == -1:
		return
	var r: Dictionary = _hover_grid.bricks[_hover_brick_id]
	_part_id = String(r["part"])
	_mat_id = String(r["mat"])
	_rot_y = int(r["rot_y"])
	_tilt_x = int(r["tilt_x"])
	_size = r["size"] as Vector3i
	_set_tool(Tool.PLACE)
	_refresh_part_list()
	_refresh_material_swatches()
	_set_status("Picked %s (%s, %dx%dx%d)" % [_part_id, _mat_id, _size.x, _size.y, _size.z])


func _wand_set_pos(which: int) -> void:
	if _hover_grid == null:
		return
	var cell := _hover_origin
	if _hover_brick_id != -1:
		# Pick the hit brick's cell inside the surface
		var p := _hover_hit_local - _hover_normal_local * (_hover_grid.cell_m * 0.25)
		cell = Vector3i(floori(p.x / _hover_grid.cell_m), floori(p.y / _hover_grid.cell_m), floori(p.z / _hover_grid.cell_m))
	if which == 1:
		_pos1 = cell
		_has_pos1 = true
		_set_status("Pos1 set to (%d, %d, %d)" % [cell.x, cell.y, cell.z])
	else:
		_pos2 = cell
		_has_pos2 = true
		_set_status("Pos2 set to (%d, %d, %d)" % [cell.x, cell.y, cell.z])
	_refresh_region_visual()
	_refresh_inspector()


func _change_height(step: int) -> void:
	var part := BlockKit.get_part(_part_id)
	var cur := BlockKit.brick_size(part, _size, root_grid.cell_m)
	cur.y = maxi(1, cur.y + step)
	_size = cur
	_set_status("Height: %d cells (%.2fm)" % [cur.y, cur.y * root_grid.cell_m])


func _delete_hovered() -> void:
	if _hover_grid == null or _hover_brick_id == -1:
		return
	var rec: Dictionary = _hover_grid.bricks[_hover_brick_id]
	var o: Vector3i = rec["origin"]
	var sp: Vector3i = rec["span"]
	history.begin("Delete Brick")
	history.record_remove(rec)
	_hover_grid.remove_brick(_hover_brick_id)
	for m: Dictionary in _mirrored_placements(o, sp, int(rec["rot_y"])):
		var mid := _hover_grid.cell_owner(m["origin"] as Vector3i)
		if mid != -1 and _hover_grid.bricks.has(mid):
			history.record_remove(_hover_grid.bricks[mid])
			_hover_grid.remove_brick(mid)
	_hover_grid.flush()
	history.commit()
	_selected_ids.erase(_hover_brick_id)
	_refresh_selection_visuals()
	_refresh_ui()
	_set_status("Deleted brick")


func _delete_selected_or_hovered() -> void:
	if not _selected_ids.is_empty():
		history.begin("Delete %d Brick(s)" % _selected_ids.size())
		var count := 0
		for id in _selected_ids.keys():
			var bid := int(id)
			if root_grid.bricks.has(bid):
				history.record_remove(root_grid.bricks[bid])
				root_grid.remove_brick(bid)
				count += 1
		root_grid.flush()
		history.commit()
		_selected_ids.clear()
		_refresh_selection_visuals()
		_refresh_ui()
		_set_status("Deleted %d brick(s)" % count)
	else:
		_delete_hovered()


func _nudge_selection(delta: Vector3i) -> void:
	if _selected_ids.is_empty():
		return
	var moved := BlockOps.move_bricks(root_grid, _selected_ids.keys(), delta, history)
	if moved.is_empty():
		_set_status("Move blocked.")
		return
	_selected_ids.clear()
	for id: int in moved:
		_selected_ids[id] = true
	_refresh_selection_visuals()
	_refresh_ui()
	_set_status("Moved %d brick(s) by (%d,%d,%d)" % [moved.size(), delta.x, delta.y, delta.z])


func _duplicate_selection() -> void:
	var ids := _active_target_ids()
	if ids.is_empty():
		_set_status("Select brick(s) or a Wand region first.")
		return
	_clipboard = BlockOps.copy_bricks(root_grid, ids)
	_paste_mode = true
	_set_status("Duplicate ready: click to stamp (R rotate, H/J flip, Esc cancel)")


# ==============================================================================
# SYMMETRY & VISUAL GUIDES
# ==============================================================================

func _toggle_sym_x() -> void:
	_sym_x = not _sym_x
	_refresh_ui()


func _toggle_sym_z() -> void:
	_sym_z = not _sym_z
	_refresh_ui()


func _update_sym_planes() -> void:
	if _sym_plane_x != null:
		_sym_plane_x.visible = _sym_x
		_sym_plane_x.position = Vector3(float(_sym_x_center) * root_grid.cell_m, 4.0, 0.0)
	if _sym_plane_z != null:
		_sym_plane_z.visible = _sym_z
		_sym_plane_z.position = Vector3(0.0, 4.0, float(_sym_z_center) * root_grid.cell_m)


func _refresh_region_visual() -> void:
	if not (_has_pos1 and _has_pos2):
		_region_box.visible = false
		return
	var rb := BlockOps.region_bounds(_pos1, _pos2)
	var lo: Vector3i = rb[0]
	var hi: Vector3i = rb[1]
	var sz := hi - lo
	var ext := Vector3(sz) * root_grid.cell_m + Vector3.ONE * 0.02
	_region_box.mesh = _make_wire_box(ext)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.78, 0.2)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_region_box.material_override = mat
	_region_box.global_position = root_grid.to_global(BlockGrid.brick_center_local(lo, sz, root_grid.cell_m))
	_region_box.visible = true


func _refresh_selection_visuals() -> void:
	for c in _select_boxes_root.get_children():
		c.queue_free()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.30, 0.85, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for id in _selected_ids.keys():
		var bid := int(id)
		if not root_grid.bricks.has(bid):
			continue
		var r: Dictionary = root_grid.bricks[bid]
		var sp: Vector3i = r["span"]
		var mi := MeshInstance3D.new()
		mi.mesh = _make_wire_box(Vector3(sp) * root_grid.cell_m + Vector3.ONE * 0.015)
		mi.material_override = mat
		mi.global_position = root_grid.to_global(BlockGrid.brick_center_local(r["origin"] as Vector3i, sp, root_grid.cell_m))
		_select_boxes_root.add_child(mi)


func _clear_selection_and_wand() -> void:
	_selected_ids.clear()
	_has_pos1 = false
	_has_pos2 = false
	_refresh_region_visual()
	_refresh_selection_visuals()
	_refresh_inspector()
	_set_status("Cleared selection and wand region.")


# ==============================================================================
# WORLDEDIT COMMANDS & UNDO/REDO
# ==============================================================================

func _active_target_ids() -> Array[int]:
	if not _selected_ids.is_empty():
		var out: Array[int] = []
		for k in _selected_ids.keys():
			if root_grid.bricks.has(int(k)):
				out.append(int(k))
		return out
	if _has_pos1 and _has_pos2:
		var rb := BlockOps.region_bounds(_pos1, _pos2)
		return BlockOps.bricks_in_region(root_grid, rb[0] as Vector3i, rb[1] as Vector3i)
	return []


func _camera_cardinal_dir() -> Vector3i:
	var fwd := -_cam_pivot.global_transform.basis.z
	var dom := BlockDrag.dominant_axis(fwd)
	var v := Vector3i.ZERO
	v[int(dom[0])] = 1 if bool(dom[1]) else -1
	return v


func _on_command_submitted(text: String) -> void:
	_cmd_edit.release_focus()
	_cmd_edit.text = ""
	_exec_we_command(text)


func _exec_we_command(raw: String) -> void:
	var parsed := BlockOps.parse_command(raw)
	var cmd := String(parsed["cmd"])
	var args: PackedStringArray = parsed["args"]
	if cmd == "":
		return

	match cmd:
		"help":
			_set_status("Commands: //set //walls //paint //replace //hollow //clear //copy //cut //paste //rotate //flip //stack //move //expand //sym //undo //redo")
		"undo":
			_do_undo()
		"redo":
			_do_redo()
		"clear", "del":
			if _has_pos1 and _has_pos2:
				var rb := BlockOps.region_bounds(_pos1, _pos2)
				var n := BlockOps.clear_region(root_grid, rb[0] as Vector3i, rb[1] as Vector3i, history)
				_set_status("Cleared %d brick(s)" % n)
			else:
				_delete_selected_or_hovered()
			_refresh_ui()
		"set", "fill":
			if not (_has_pos1 and _has_pos2):
				_set_status("Set a Wand region (Tool 5) first.")
				return
			var mat := _mat_id
			var part := _part_id
			if args.size() >= 1:
				if BlockKit.all_material_ids().has(args[0]):
					mat = args[0]
				elif BlockKit.all_part_ids().has(args[0]):
					part = args[0]
			if args.size() >= 2:
				if BlockKit.all_part_ids().has(args[1]):
					part = args[1]
				elif BlockKit.all_material_ids().has(args[1]):
					mat = args[1]
			var rb := BlockOps.region_bounds(_pos1, _pos2)
			var n := BlockOps.fill_region(root_grid, rb[0] as Vector3i, rb[1] as Vector3i, part, mat, _rot_y, _tilt_x, history, true)
			_set_status("Filled region with %d %s (%s)" % [n, part, mat])
			_refresh_ui()
		"walls":
			if not (_has_pos1 and _has_pos2):
				_set_status("Set a Wand region (Tool 5) first.")
				return
			var mat := args[0] if args.size() >= 1 and BlockKit.all_material_ids().has(args[0]) else _mat_id
			var part := args[1] if args.size() >= 2 and BlockKit.all_part_ids().has(args[1]) else _part_id
			var thick := int(args[2]) if args.size() >= 3 else 1
			var rb := BlockOps.region_bounds(_pos1, _pos2)
			var n := BlockOps.walls_region(root_grid, rb[0] as Vector3i, rb[1] as Vector3i, part, mat, thick, history)
			_set_status("Built %d wall brick(s)" % n)
			_refresh_ui()
		"hollow":
			if not (_has_pos1 and _has_pos2):
				_set_status("Set a Wand region (Tool 5) first.")
				return
			var thick := int(args[0]) if args.size() >= 1 else 1
			var rb := BlockOps.region_bounds(_pos1, _pos2)
			var n := BlockOps.hollow_region(root_grid, rb[0] as Vector3i, rb[1] as Vector3i, thick, history)
			_set_status("Hollowed %d interior brick(s)" % n)
			_refresh_ui()
		"paint":
			var mat := args[0] if args.size() >= 1 else _mat_id
			var ids := _active_target_ids()
			if ids.is_empty():
				_set_status("Select brick(s) or a Wand region first.")
				return
			var n := BlockOps.paint_bricks(root_grid, ids, mat, "", history)
			_set_status("Painted %d brick(s) -> %s" % [n, mat])
			_refresh_ui()
		"replace":
			if args.size() < 2:
				_set_status("Usage: //replace <from_mat> <to_mat>")
				return
			var ids := _active_target_ids()
			if ids.is_empty():
				ids = []
				for k in root_grid.bricks.keys():
					ids.append(int(k))
			var n := BlockOps.paint_bricks(root_grid, ids, args[1], args[0], history)
			_set_status("Replaced %d brick(s): %s -> %s" % [n, args[0], args[1]])
			_refresh_ui()
		"copy":
			if not _selected_ids.is_empty():
				_clipboard = BlockOps.copy_bricks(root_grid, _selected_ids.keys())
			elif _has_pos1 and _has_pos2:
				var rb := BlockOps.region_bounds(_pos1, _pos2)
				_clipboard = BlockOps.copy_region(root_grid, rb[0] as Vector3i, rb[1] as Vector3i)
			else:
				_set_status("Nothing selected to copy.")
				return
			_set_status("Copied %d brick(s) to clipboard" % (_clipboard["bricks"] as Array).size())
		"cut":
			if not _selected_ids.is_empty():
				_clipboard = BlockOps.copy_bricks(root_grid, _selected_ids.keys())
				_delete_selected_or_hovered()
			elif _has_pos1 and _has_pos2:
				var rb := BlockOps.region_bounds(_pos1, _pos2)
				_clipboard = BlockOps.copy_region(root_grid, rb[0] as Vector3i, rb[1] as Vector3i)
				BlockOps.clear_region(root_grid, rb[0] as Vector3i, rb[1] as Vector3i, history)
				_refresh_ui()
			else:
				_set_status("Nothing selected to cut.")
				return
			_set_status("Cut %d brick(s) to clipboard" % (_clipboard["bricks"] as Array).size())
		"paste":
			if _clipboard.is_empty():
				_set_status("Clipboard is empty. Use //copy first.")
				return
			if args.size() >= 1 and args[0] == "here":
				var placed := BlockOps.paste_clipboard(root_grid, _clipboard, _hover_origin, history, true)
				_set_status("Pasted %d brick(s)" % placed.size())
				_refresh_ui()
			else:
				_paste_mode = true
				_set_status("Paste mode: click to stamp (R rotate, H/J flip, Shift+click multi-stamp, Esc cancel)")
		"rotate", "rot":
			if _clipboard.is_empty():
				_exec_we_command("//copy")
			if _clipboard.is_empty():
				return
			var deg := int(args[0]) if args.size() >= 1 else 90
			var steps := roundi(float(deg) / 90.0)
			_clipboard = BlockOps.transform_clipboard(_clipboard, steps)
			_paste_mode = true
			_set_status("Clipboard rotated %d deg (click to paste)" % deg)
		"flip":
			if _clipboard.is_empty():
				_exec_we_command("//copy")
			if _clipboard.is_empty():
				return
			var axis := args[0].to_lower() if args.size() >= 1 else "x"
			_clipboard = BlockOps.transform_clipboard(_clipboard, 0, axis == "x", axis == "z")
			_paste_mode = true
			_set_status("Clipboard flipped %s (click to paste)" % axis.to_upper())
		"stack":
			var ids := _active_target_ids()
			if ids.is_empty():
				_set_status("Select brick(s) or a Wand region to stack.")
				return
			var cnt := int(args[0]) if args.size() >= 1 else 1
			var dir := BlockOps.parse_dir(args[1], _camera_cardinal_dir()) if args.size() >= 2 else _camera_cardinal_dir()
			var gap := int(args[2]) if args.size() >= 3 else 0
			var placed := BlockOps.stack_bricks(root_grid, ids, cnt, dir, history, gap)
			_set_status("Stacked x%d -> %d new brick(s)" % [cnt, placed.size()])
			_refresh_ui()
		"move":
			var ids := _active_target_ids()
			if ids.is_empty():
				_set_status("Select brick(s) or a Wand region to move.")
				return
			var delta := Vector3i.ZERO
			if args.size() >= 3:
				delta = Vector3i(int(args[0]), int(args[1]), int(args[2]))
			elif args.size() >= 1:
				var n := int(args[0])
				var dir := BlockOps.parse_dir(args[1], _camera_cardinal_dir()) if args.size() >= 2 else _camera_cardinal_dir()
				delta = dir * n
			var moved := BlockOps.move_bricks(root_grid, ids, delta, history)
			if not moved.is_empty():
				_selected_ids.clear()
				for id: int in moved:
					_selected_ids[id] = true
				_refresh_selection_visuals()
				_set_status("Moved %d brick(s)" % moved.size())
				_refresh_ui()
			else:
				_set_status("Move blocked.")
		"expand":
			if not (_has_pos1 and _has_pos2):
				_set_status("Set a Wand region first.")
				return
			var n := int(args[0]) if args.size() >= 1 else 1
			var dir := BlockOps.parse_dir(args[1], _camera_cardinal_dir()) if args.size() >= 2 else _camera_cardinal_dir()
			var rb := BlockOps.region_bounds(_pos1, _pos2)
			var lo: Vector3i = rb[0]
			var hi: Vector3i = rb[1]
			if dir.x > 0: hi.x += n
			elif dir.x < 0: lo.x -= n
			if dir.y > 0: hi.y += n
			elif dir.y < 0: lo.y -= n
			if dir.z > 0: hi.z += n
			elif dir.z < 0: lo.z -= n
			_pos1 = lo
			_pos2 = hi - Vector3i.ONE
			_refresh_region_visual()
			_refresh_inspector()
			_set_status("Expanded region by %d" % n)
		"sym":
			var mode := args[0].to_lower() if args.size() >= 1 else "x"
			if mode == "off":
				_sym_x = false
				_sym_z = false
			elif mode == "x":
				_sym_x = not _sym_x
				if args.size() >= 2: _sym_x_center = int(args[1]); _spin_sym_x.value = _sym_x_center
			elif mode == "z":
				_sym_z = not _sym_z
				if args.size() >= 2: _sym_z_center = int(args[1]); _spin_sym_z.value = _sym_z_center
			_refresh_ui()
		_:
			_set_status("Unknown command: //%s (try //help)" % cmd)


func _do_undo() -> void:
	var lbl := history.undo(root_grid)
	if lbl != "":
		_selected_ids.clear()
		_refresh_selection_visuals()
		_refresh_ui()
		_set_status("Undo: %s" % lbl)


func _do_redo() -> void:
	var lbl := history.redo(root_grid)
	if lbl != "":
		_selected_ids.clear()
		_refresh_selection_visuals()
		_refresh_ui()
		_set_status("Redo: %s" % lbl)


# ==============================================================================
# FILE & DESIGN LIBRARY I/O
# ==============================================================================

func _on_scale_selected(idx: int) -> void:
	if idx < 0 or idx >= BlockKit.SCALE_ORDER.size():
		return
	_scale_idx = idx
	var key: String = BlockKit.SCALE_ORDER[idx]
	root_grid.cell_m = float(BlockKit.SCALE_TIERS[key]["cell_m"])
	_build_starter_pad()
	_refresh_ui()
	_set_status("Grid scale: %s" % String(BlockKit.SCALE_TIERS[key]["label"]))


func _on_new_pressed() -> void:
	_design_name = "Untitled"
	_design_path = ""
	_build_starter_pad()
	_refresh_ui()
	_set_status("New design started.")


func _on_open_file() -> void:
	_file_dialog_mode = "open"
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.title = "Open Blueprint (.2kbp)"
	_file_dialog.popup_centered(Vector2i(720, 480))


func _on_save_file() -> void:
	_file_dialog_mode = "save"
	_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_file_dialog.title = "Save Blueprint (.2kbp)"
	_file_dialog.current_file = DesignLibrary.slugify(_design_name) + DesignLibrary.EXT
	_file_dialog.popup_centered(Vector2i(720, 480))


func _on_file_selected(path: String) -> void:
	if _file_dialog_mode == "open":
		var d := DesignLibrary.read_file(path)
		if d.is_empty():
			_set_status("Could not read blueprint: %s" % path)
			return
		_load_design_dict(d, path)
	elif _file_dialog_mode == "save":
		var save_path := path if path.ends_with(DesignLibrary.EXT) else path + DesignLibrary.EXT
		var base_name := save_path.get_file().get_basename().replace("_", " ").capitalize()
		_design_name = base_name
		_design_path = save_path
		var d := DesignLibrary.make(root_grid, _design_name, _design_kind)
		var f := FileAccess.open(save_path, FileAccess.WRITE)
		if f == null:
			_set_status("Failed to write %s" % save_path)
			return
		f.store_string(JSON.stringify(d, "\t"))
		f = null
		_refresh_stats()
		_set_status("Saved %s (%d bricks)" % [save_path.get_file(), root_grid.bricks.size()])


func _load_design_dict(d: Dictionary, path: String = "") -> void:
	_design_name = String(d.get("name", "Untitled"))
	_design_kind = String(d.get("kind", "prop"))
	_design_path = path
	root_grid.from_dict(d["grid"] as Dictionary)
	root_grid.flush()
	history.clear()
	_selected_ids.clear()
	_has_pos1 = false
	_has_pos2 = false
	# Sync scale selector
	for i in BlockKit.SCALE_ORDER.size():
		var k: String = BlockKit.SCALE_ORDER[i]
		if is_equal_approx(float(BlockKit.SCALE_TIERS[k]["cell_m"]), root_grid.cell_m):
			_scale_idx = i
			_opt_scale.select(i)
			break
	_refresh_reference_grid()
	_refresh_region_visual()
	_refresh_selection_visuals()
	_refresh_ui()
	_set_status("Loaded '%s' (%d bricks)" % [_design_name, root_grid.bricks.size()])


func _open_design_browser() -> void:
	_design_items = DesignLibrary.list()
	_design_list.clear()
	for it: Dictionary in _design_items:
		_design_list.add_item("[%s] %s (%s)" % [String(it["source"]), String(it["name"]), String(it["kind"])])
	_design_dialog.visible = true


func _on_design_open() -> void:
	var sel := _design_list.get_selected_items()
	if sel.is_empty():
		return
	var it: Dictionary = _design_items[sel[0]]
	var d := DesignLibrary.load_ref(String(it["ref"]))
	if not d.is_empty():
		_load_design_dict(d)
	_design_dialog.visible = false


func _on_design_place() -> void:
	var sel := _design_list.get_selected_items()
	if sel.is_empty():
		return
	var it: Dictionary = _design_items[sel[0]]
	_part_id = DesignLibrary.PART_PREFIX + String(it["ref"])
	_size = Vector3i.ZERO
	_set_tool(Tool.PLACE)
	_design_dialog.visible = false
	_set_status("Placing design: %s" % String(it["name"]))
