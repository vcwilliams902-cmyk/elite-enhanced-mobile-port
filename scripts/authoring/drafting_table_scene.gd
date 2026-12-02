class_name DraftingTableScene
extends Control

## 2kSpace Drafting Table — unified Dungeon Scrawl-inspired tabletop authoring studio
## for `.ship` (Traveller-style deckplans) and `.site` (bases, outposts, and concourses),
## with live validation and toggleable 3D preview powered by ShipHullMesher, ShipInteriorMesher, and SiteZone.

const MAIN_MENU_SCENE := "res://scenes/MainMenu.tscn"
const DraftingDocRef := preload("res://scripts/authoring/drafting_doc.gd")
const DraftingCanvasRef := preload("res://scripts/authoring/drafting_canvas.gd")
const DraftingPreview3DRef := preload("res://scripts/authoring/drafting_preview_3d.gd")

var doc: DraftingDocRef = DraftingDocRef.new()
var canvas: DraftingCanvasRef = null
var preview_3d: DraftingPreview3DRef = null

var _mode_ship_btn: Button = null
var _mode_site_btn: Button = null
var _doc_title_lbl: Label = null
var _undo_btn: Button = null
var _redo_btn: Button = null
var _preview_btn: Button = null
var _deck_bar: HBoxContainer = null
var _tool_btns: Dictionary = {}
var _tool_opts_box: VBoxContainer = null
var _mirror_btn: Button = null
var _ghost_btn: Button = null
var _palette_box: VBoxContainer = null
var _palette_btns: Dictionary = {}
var _status_chip: Label = null
var _stats_lbl: Label = null
var _checks_box: VBoxContainer = null
var _settings_box: VBoxContainer = null
var _status_bar_lbl: Label = null
var _new_popup: PopupMenu = null
var _open_popup: PopupMenu = null
var _open_paths: Array[String] = []
var _label_dialog: AcceptDialog = null
var _label_input: LineEdit = null
var _label_target_cell: Vector2i = Vector2i(-1, -1)

var _preview_visible: bool = true
var _preview_dirty: bool = false
var _preview_cooldown: float = 0.0
var _last_validation: Dictionary = {}


func _ready() -> void:
	GameInput.ensure_actions()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = SpaceUI.build_theme()

	_build_ui()
	doc.new_ship_template("shuttle")
	canvas.bind_doc(doc)
	_select_tool(DraftingCanvasRef.Tool.LINE)
	_select_char("c")
	_refresh_all(true)


func _process(delta: float) -> void:
	if _preview_dirty and _preview_visible:
		_preview_cooldown -= delta
		if _preview_cooldown <= 0.0:
			_preview_dirty = false
			preview_3d.rebuild(doc, _last_validation)


# --- UI Construction --------------------------------------------------------------------------------------------

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = SpaceUI.COL_BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	# 1. Top Toolbar
	var top_panel := PanelContainer.new()
	top_panel.add_theme_stylebox_override("panel", SpaceUI.make_panel_style(SpaceUI.COL_AMBER, SpaceUI.COL_SURFACE, 4))
	root.add_child(top_panel)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top_panel.add_child(top)

	var back_btn := _tb_btn("◀ MENU", SpaceUI.COL_SILVER, false, 84)
	back_btn.pressed.connect(func() -> void: SceneFade.change_scene(get_tree(), MAIN_MENU_SCENE))
	top.add_child(back_btn)

	_mode_ship_btn = _tb_btn("SHIP (.ship)", SpaceUI.COL_AMBER, true, 118)
	_mode_ship_btn.pressed.connect(_switch_to_ship_mode)
	top.add_child(_mode_ship_btn)

	_mode_site_btn = _tb_btn("OUTPOST (.site)", SpaceUI.COL_SILVER, false, 136)
	_mode_site_btn.pressed.connect(_switch_to_site_mode)
	top.add_child(_mode_site_btn)

	var new_btn := _tb_btn("NEW ▾", SpaceUI.COL_SILVER, false, 78)
	new_btn.pressed.connect(_show_new_menu.bind(new_btn))
	top.add_child(new_btn)

	var open_btn := _tb_btn("OPEN ▾", SpaceUI.COL_SILVER, false, 82)
	open_btn.pressed.connect(_show_open_menu.bind(open_btn))
	top.add_child(open_btn)

	var save_btn := _tb_btn("SAVE", SpaceUI.COL_CYAN, true, 76)
	save_btn.pressed.connect(_save_current)
	top.add_child(save_btn)

	_undo_btn = _tb_btn("UNDO", SpaceUI.COL_SILVER, false, 68)
	_undo_btn.pressed.connect(_do_undo)
	top.add_child(_undo_btn)

	_redo_btn = _tb_btn("REDO", SpaceUI.COL_SILVER, false, 68)
	_redo_btn.pressed.connect(_do_redo)
	top.add_child(_redo_btn)

	_doc_title_lbl = SpaceUI.make_label(14, SpaceUI.COL_AMBER_HI, true)
	_doc_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_doc_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(_doc_title_lbl)

	_deck_bar = HBoxContainer.new()
	_deck_bar.add_theme_constant_override("separation", 4)
	top.add_child(_deck_bar)

	_preview_btn = _tb_btn("3D PREVIEW", SpaceUI.COL_CYAN, true, 112)
	_preview_btn.pressed.connect(_toggle_preview_3d)
	top.add_child(_preview_btn)

	# 2. Main Body: Left Rail | Center Split (2D + 3D) | Right Inspector
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	root.add_child(body)

	# Left Rail
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(236, 0)
	left_panel.add_theme_stylebox_override("panel", SpaceUI.make_panel_style(SpaceUI.COL_AMBER, SpaceUI.COL_SURFACE, 3))
	body.add_child(left_panel)

	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 8)
	left_panel.add_child(left_col)

	var tools_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER, true)
	tools_hdr.text = "DRAFTING TOOLS"
	left_col.add_child(tools_hdr)

	var tool_grid := GridContainer.new()
	tool_grid.columns = 2
	tool_grid.add_theme_constant_override("h_separation", 4)
	tool_grid.add_theme_constant_override("v_separation", 4)
	left_col.add_child(tool_grid)

	var tool_defs := [
		[DraftingCanvasRef.Tool.LINE, "LINE (L)"],
		[DraftingCanvasRef.Tool.RECT, "RECT (R)"],
		[DraftingCanvasRef.Tool.BRUSH, "BRUSH (P)"],
		[DraftingCanvasRef.Tool.FILL, "FILL (F)"],
		[DraftingCanvasRef.Tool.ERASE, "ERASE (E)"],
		[DraftingCanvasRef.Tool.DOOR, "DOOR (D)"],
		[DraftingCanvasRef.Tool.PIN, "PIN/LBL (K)"],
		[DraftingCanvasRef.Tool.PICK, "PICK (I)"],
	]
	for td in tool_defs:
		var tid := int(td[0])
		var b := _tb_btn(String(td[1]), SpaceUI.COL_SILVER, false, 0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_select_tool.bind(tid))
		tool_grid.add_child(b)
		_tool_btns[tid] = b

	_tool_opts_box = VBoxContainer.new()
	_tool_opts_box.add_theme_constant_override("separation", 4)
	left_col.add_child(_tool_opts_box)

	var tog_row := HBoxContainer.new()
	tog_row.add_theme_constant_override("separation", 4)
	left_col.add_child(tog_row)

	_mirror_btn = _tb_btn("MIRROR (M)", SpaceUI.COL_AMBER, true, 0)
	_mirror_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mirror_btn.pressed.connect(func() -> void:
		canvas.mirror_enabled = not canvas.mirror_enabled
		_sync_toggle_buttons()
		canvas.queue_redraw())
	tog_row.add_child(_mirror_btn)

	_ghost_btn = _tb_btn("GHOST (G)", SpaceUI.COL_CYAN, true, 0)
	_ghost_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ghost_btn.pressed.connect(func() -> void:
		canvas.ghost_deck_enabled = not canvas.ghost_deck_enabled
		_sync_toggle_buttons()
		canvas.queue_redraw())
	tog_row.add_child(_ghost_btn)

	var fit_btn := _tb_btn("FIT GRID TO VIEW (V)", SpaceUI.COL_SILVER, false, 0)
	fit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fit_btn.pressed.connect(func() -> void: canvas.fit_to_view())
	left_col.add_child(fit_btn)

	var pal_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER, true)
	pal_hdr.text = "ROOMS & MODULES (1-9)"
	left_col.add_child(pal_hdr)

	var pal_scroll := ScrollContainer.new()
	pal_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_child(pal_scroll)

	_palette_box = VBoxContainer.new()
	_palette_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_palette_box.add_theme_constant_override("separation", 3)
	pal_scroll.add_child(_palette_box)

	# Center Split (2D Drafting Canvas + Live 3D Preview)
	var split := HSplitContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(split)

	canvas = DraftingCanvasRef.new()
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.size_flags_stretch_ratio = 1.45
	canvas.doc_changed.connect(_on_doc_changed)
	canvas.hover_changed.connect(_on_hover_changed)
	canvas.char_picked.connect(_select_char)
	canvas.label_requested.connect(_open_label_dialog)
	split.add_child(canvas)

	preview_3d = DraftingPreview3DRef.new()
	preview_3d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_3d.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_3d.custom_minimum_size = Vector2(300, 0)
	preview_3d.visible = _preview_visible
	split.add_child(preview_3d)

	# Right Inspector
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(276, 0)
	right_panel.add_theme_stylebox_override("panel", SpaceUI.make_panel_style(SpaceUI.COL_CYAN, SpaceUI.COL_SURFACE, 3))
	body.add_child(right_panel)

	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_child(right_scroll)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 10)
	right_scroll.add_child(right_col)

	var stat_hdr_row := HBoxContainer.new()
	right_col.add_child(stat_hdr_row)
	var stat_hdr := SpaceUI.make_label(12, SpaceUI.COL_CYAN, true)
	stat_hdr.text = "BLUEPRINT STATUS"
	stat_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_hdr_row.add_child(stat_hdr)

	_status_chip = SpaceUI.make_label(12, SpaceUI.COL_CYAN, true)
	_status_chip.text = "READY"
	stat_hdr_row.add_child(_status_chip)

	_stats_lbl = SpaceUI.make_label(13, SpaceUI.COL_BODY, false)
	_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_col.add_child(_stats_lbl)

	var chk_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER, true)
	chk_hdr.text = "CHECKS & WARNINGS"
	right_col.add_child(chk_hdr)

	_checks_box = VBoxContainer.new()
	_checks_box.add_theme_constant_override("separation", 4)
	right_col.add_child(_checks_box)

	var set_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER, true)
	set_hdr.text = "BLUEPRINT SETTINGS"
	right_col.add_child(set_hdr)

	_settings_box = VBoxContainer.new()
	_settings_box.add_theme_constant_override("separation", 6)
	right_col.add_child(_settings_box)

	# 3. Bottom Status Bar
	var bot_panel := PanelContainer.new()
	bot_panel.add_theme_stylebox_override("panel", SpaceUI.make_panel_style(SpaceUI.COL_BORDER, SpaceUI.COL_WELL, 2))
	root.add_child(bot_panel)

	_status_bar_lbl = SpaceUI.make_label(12, SpaceUI.COL_TEXT_DIM, false)
	_status_bar_lbl.text = "LINE tool: drag to draw corridors/spines (Shift toggles Straight / L-bend) · Wheel: zoom · RMB/MMB: pan"
	bot_panel.add_child(_status_bar_lbl)

	# Popups
	_new_popup = PopupMenu.new()
	_new_popup.id_pressed.connect(_on_new_template_selected)
	add_child(_new_popup)

	_open_popup = PopupMenu.new()
	_open_popup.id_pressed.connect(_on_open_file_selected)
	add_child(_open_popup)

	_label_dialog = AcceptDialog.new()
	_label_dialog.title = "Room Label (leave blank to clear)"
	_label_input = LineEdit.new()
	_label_input.custom_minimum_size = Vector2(260, 32)
	_label_dialog.add_child(_label_input)
	_label_dialog.confirmed.connect(func() -> void:
		if _label_target_cell.x >= 0:
			doc.set_ship_label(_label_target_cell.x, _label_target_cell.y, _label_input.text)
			_on_doc_changed())
	add_child(_label_dialog)


func _tb_btn(text: String, accent: Color, primary: bool, min_w: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 30)
	SpaceUI.style_button(b, accent, primary)
	b.add_theme_font_size_override("font_size", 12)
	return b


# --- Mode / Template / File Actions -----------------------------------------------------------------------------

func _switch_to_ship_mode() -> void:
	if doc.mode == DraftingDocRef.MODE_SHIP:
		return
	doc.new_ship_template("shuttle")
	canvas.mirror_enabled = true
	_select_char("c")
	_refresh_all(true)


func _switch_to_site_mode() -> void:
	if doc.mode == DraftingDocRef.MODE_SITE:
		return
	doc.new_site_template("listening_post")
	canvas.mirror_enabled = false
	_select_char("P")
	_refresh_all(true)


func _show_new_menu(btn: Button) -> void:
	_new_popup.clear()
	_new_popup.add_item("Ship: Empty Shuttle (14 x 7)", 0)
	_new_popup.add_item("Ship: Load Linnet Runabout", 1)
	_new_popup.add_item("Ship: Load Beowulf Free Trader", 2)
	_new_popup.add_item("Ship: Empty Frigate (28 x 13, 2 Decks)", 3)
	_new_popup.add_separator()
	_new_popup.add_item("Outpost: Compact Listening Post", 10)
	_new_popup.add_item("Outpost: Load Pacifica Concourse", 11)
	_new_popup.add_item("Outpost: Blank Frontier Grid (16 x 12)", 12)
	var pos := btn.get_screen_position() + Vector2(0, btn.size.y)
	_new_popup.position = Vector2i(pos)
	_new_popup.popup()


func _on_new_template_selected(id: int) -> void:
	match id:
		0: doc.new_ship_template("shuttle")
		1: doc.new_ship_template("linnet")
		2: doc.new_ship_template("beowulf")
		3: doc.new_ship_template("frigate")
		10: doc.new_site_template("listening_post")
		11: doc.new_site_template("pacifica")
		12: doc.new_site_template("empty")
	canvas.mirror_enabled = (doc.mode == DraftingDocRef.MODE_SHIP)
	_select_char("c" if doc.mode == DraftingDocRef.MODE_SHIP else "P")
	_refresh_all(true)


func _show_open_menu(btn: Button) -> void:
	_open_popup.clear()
	_open_paths.clear()
	var list := DraftingDocRef.list_files(doc.mode)
	if list.is_empty():
		_open_popup.add_item("(No saved files found)", -1)
		_open_popup.set_item_disabled(0, true)
	else:
		for i in list.size():
			_open_paths.append(String(list[i]["path"]))
			_open_popup.add_item(String(list[i]["label"]), i)
	var pos := btn.get_screen_position() + Vector2(0, btn.size.y)
	_open_popup.position = Vector2i(pos)
	_open_popup.popup()


func _on_open_file_selected(id: int) -> void:
	if id < 0 or id >= _open_paths.size():
		return
	var err := doc.load_file(_open_paths[id])
	if err != "":
		_status_bar_lbl.text = "OPEN FAILED: %s" % err
		return
	canvas.mirror_enabled = (doc.mode == DraftingDocRef.MODE_SHIP)
	_select_char("c" if doc.mode == DraftingDocRef.MODE_SHIP else "P")
	_refresh_all(true)
	_status_bar_lbl.text = "Opened %s" % _open_paths[id]


func _save_current() -> void:
	var res := doc.save_to_user()
	if bool(res["ok"]):
		_status_bar_lbl.text = "SAVED: %s  (ready in-game)" % String(res["path"])
		_refresh_header()
	else:
		_status_bar_lbl.text = "SAVE ERROR: %s" % String(res["error"])


func _do_undo() -> void:
	if doc.undo():
		_refresh_all(false)


func _do_redo() -> void:
	if doc.redo():
		_refresh_all(false)


func _toggle_preview_3d() -> void:
	_preview_visible = not _preview_visible
	preview_3d.visible = _preview_visible
	SpaceUI.style_button(_preview_btn, SpaceUI.COL_CYAN if _preview_visible else SpaceUI.COL_SILVER, _preview_visible)
	if _preview_visible:
		preview_3d.rebuild(doc, _last_validation)
		preview_3d.reset_camera()


# --- Tool & Palette Selection -----------------------------------------------------------------------------------

func _select_tool(tid: int) -> void:
	if tid == DraftingCanvasRef.Tool.DOOR and doc.mode != DraftingDocRef.MODE_SHIP:
		return
	canvas.active_tool = tid
	for k in _tool_btns:
		var b: Button = _tool_btns[k]
		var active := (int(k) == tid)
		SpaceUI.style_button(b, SpaceUI.COL_AMBER if active else SpaceUI.COL_SILVER, active)
	_rebuild_tool_options()
	canvas.queue_redraw()


func _select_char(ch: String) -> void:
	canvas.active_char = ch
	for k in _palette_btns:
		var b: Button = _palette_btns[k]
		var active := (String(k) == ch)
		SpaceUI.style_button(b, SpaceUI.COL_AMBER if active else SpaceUI.COL_SILVER, active)


func _sync_toggle_buttons() -> void:
	SpaceUI.style_button(_mirror_btn, SpaceUI.COL_AMBER if canvas.mirror_enabled else SpaceUI.COL_SILVER, canvas.mirror_enabled)
	SpaceUI.style_button(_ghost_btn, SpaceUI.COL_CYAN if canvas.ghost_deck_enabled else SpaceUI.COL_SILVER, canvas.ghost_deck_enabled)


func _rebuild_tool_options() -> void:
	for c in _tool_opts_box.get_children():
		_tool_opts_box.remove_child(c)
		c.queue_free()

	if canvas.active_tool == DraftingCanvasRef.Tool.LINE:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_tool_opts_box.add_child(row)
		var wlbl := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
		wlbl.text = "WIDTH:"
		row.add_child(wlbl)
		for wv in [1, 2, 3]:
			var wb := _tb_btn(str(wv), SpaceUI.COL_AMBER if canvas.line_width == wv else SpaceUI.COL_SILVER, canvas.line_width == wv, 32)
			wb.pressed.connect(func() -> void:
				canvas.line_width = wv
				_rebuild_tool_options())
			row.add_child(wb)
		var lbtn := _tb_btn("L-BEND" if canvas.line_l_shape else "STRAIGHT", SpaceUI.COL_CYAN, true, 0)
		lbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbtn.pressed.connect(func() -> void:
			canvas.line_l_shape = not canvas.line_l_shape
			_rebuild_tool_options())
		row.add_child(lbtn)
	elif canvas.active_tool == DraftingCanvasRef.Tool.PIN and doc.mode == DraftingDocRef.MODE_SITE:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 3)
		_tool_opts_box.add_child(row)
		for pk in [["spawn", "SPAWN"], ["kiosk", "KIOSK"], ["elevator", "LIFT"], ["npc", "NPC"]]:
			var kind := String(pk[0])
			var pb := _tb_btn(String(pk[1]), SpaceUI.COL_CYAN if canvas.active_pin_kind == kind else SpaceUI.COL_SILVER, canvas.active_pin_kind == kind, 0)
			pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pb.pressed.connect(func() -> void:
				canvas.active_pin_kind = kind
				_rebuild_tool_options())
			row.add_child(pb)
		var hint := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, false)
		hint.text = "LMB: place pin · RMB: remove nearest pin"
		_tool_opts_box.add_child(hint)


func _rebuild_palette() -> void:
	for c in _palette_box.get_children():
		_palette_box.remove_child(c)
		c.queue_free()
	_palette_btns.clear()

	var pal := doc.palette()
	for i in pal.size():
		var item: Dictionary = pal[i]
		var ch := String(item["ch"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_palette_box.add_child(row)

		var swatch := ColorRect.new()
		swatch.color = item["color"] as Color
		swatch.custom_minimum_size = Vector2(18, 24)
		row.add_child(swatch)

		var hotkey := "%d " % (i + 1) if i < 9 else ""
		var b := _tb_btn("%s[%s] %s" % [hotkey, ch, String(item["name"]).to_upper()], SpaceUI.COL_SILVER, false, 0)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = String(item["desc"])
		b.pressed.connect(_select_char.bind(ch))
		row.add_child(b)
		_palette_btns[ch] = b

	_select_char(canvas.active_char)


# --- Refresh & Sync ---------------------------------------------------------------------------------------------

func _on_doc_changed() -> void:
	_refresh_header()
	_refresh_validation()
	if _preview_visible:
		_preview_dirty = true
		_preview_cooldown = 0.16


func _refresh_all(refit_view: bool) -> void:
	SpaceUI.style_button(_mode_ship_btn, SpaceUI.COL_AMBER if doc.mode == DraftingDocRef.MODE_SHIP else SpaceUI.COL_SILVER, doc.mode == DraftingDocRef.MODE_SHIP)
	SpaceUI.style_button(_mode_site_btn, SpaceUI.COL_AMBER if doc.mode == DraftingDocRef.MODE_SITE else SpaceUI.COL_SILVER, doc.mode == DraftingDocRef.MODE_SITE)
	if _tool_btns.has(DraftingCanvasRef.Tool.DOOR):
		(_tool_btns[DraftingCanvasRef.Tool.DOOR] as Button).disabled = (doc.mode != DraftingDocRef.MODE_SHIP)
	if doc.mode != DraftingDocRef.MODE_SHIP and canvas.active_tool == DraftingCanvasRef.Tool.DOOR:
		_select_tool(DraftingCanvasRef.Tool.LINE)
	_sync_toggle_buttons()
	_rebuild_palette()
	_rebuild_tool_options()
	_rebuild_deck_tabs()
	_rebuild_settings_panel()
	_refresh_header()
	_refresh_validation()
	if refit_view:
		canvas.fit_to_view()
	else:
		canvas.queue_redraw()
	if _preview_visible:
		preview_3d.rebuild(doc, _last_validation)
		if refit_view:
			preview_3d.reset_camera()


func _refresh_header() -> void:
	var meta: Dictionary = doc.data.get("meta", {})
	var nm := String(meta.get("name", "Untitled")).to_upper()
	var mark := " *" if doc.dirty else ""
	_doc_title_lbl.text = "%s%s  (%dx%d)" % [nm, mark, doc.grid_width(), doc.grid_height()]
	_undo_btn.disabled = not doc.can_undo()
	_redo_btn.disabled = not doc.can_redo()


func _rebuild_deck_tabs() -> void:
	for c in _deck_bar.get_children():
		_deck_bar.remove_child(c)
		c.queue_free()
	var arr := doc.layers()
	var prefix := "D" if doc.mode == DraftingDocRef.MODE_SHIP else "L"
	for i in arr.size():
		var lv := int((arr[i] as Dictionary).get("level", i))
		var active := (i == doc.active_layer_idx)
		var b := _tb_btn("%s%d" % [prefix, lv], SpaceUI.COL_AMBER if active else SpaceUI.COL_SILVER, active, 42)
		b.pressed.connect(func() -> void:
			doc.active_layer_idx = i
			_rebuild_deck_tabs()
			canvas.queue_redraw())
		_deck_bar.add_child(b)
	var add_b := _tb_btn("+", SpaceUI.COL_CYAN, false, 30)
	add_b.tooltip_text = "Add Deck / Floor Above"
	add_b.pressed.connect(func() -> void:
		doc.add_layer(true)
		_refresh_all(false))
	_deck_bar.add_child(add_b)
	if arr.size() > 1:
		var del_b := _tb_btn("−", SpaceUI.COL_RED, false, 30)
		del_b.tooltip_text = "Remove Active Deck / Floor"
		del_b.pressed.connect(func() -> void:
			if doc.remove_active_layer():
				_refresh_all(false))
		_deck_bar.add_child(del_b)


func _refresh_validation() -> void:
	_last_validation = doc.validate()
	var errs: Array = _last_validation.get("errors", [])
	var warns: Array = _last_validation.get("warnings", [])

	if errs.is_empty():
		_status_chip.text = "READY"
		_status_chip.add_theme_color_override("font_color", SpaceUI.COL_CYAN)
	else:
		_status_chip.text = "%d ERRORS" % errs.size()
		_status_chip.add_theme_color_override("font_color", SpaceUI.COL_RED)

	if doc.mode == DraftingDocRef.MODE_SHIP:
		var plan: Dictionary = _last_validation.get("plan", {})
		var mods: Array = plan.get("modules", [])
		var mod_lines: Array[String] = []
		for m: Dictionary in mods:
			mod_lines.append("  • %s (S%d, %dc)" % [String(m["kind"]).replace("_", " "), int(m["size"]), int(m["cells"])])
		var occ := int(plan.get("occupied", 0))
		_stats_lbl.text = "Size: %.1fm × %.1fm × %.1fm\nCells: %d  ·  Est. Mass: %.1ft\nCrew Berths: %d  ·  Decks: %d%s" % [
			float(plan.get("length_m", 0.0)),
			float(plan.get("beam_m", 0.0)),
			float(plan.get("height_m", 0.0)),
			occ,
			float(occ) * ShipFile.MASS_PER_CELL,
			int(plan.get("berths", 0)),
			doc.layers().size(),
			("\nModules:\n" + "\n".join(mod_lines)) if not mod_lines.is_empty() else "",
		]
	else:
		var st: Dictionary = _last_validation.get("stats", {})
		_stats_lbl.text = "Footprint: %.1fm × %.1fm\nWalkable Tiles: %d  ·  Obs Glass: %d\nTerminals/Lifts: %d  ·  NPCs: %d" % [
			float(st.get("width_m", 0.0)),
			float(st.get("height_m", 0.0)),
			int(st.get("walkable", 0)),
			int(st.get("observation", 0)),
			int(st.get("interactables", 0)),
			int(st.get("npcs", 0)),
		]

	for c in _checks_box.get_children():
		_checks_box.remove_child(c)
		c.queue_free()
	if errs.is_empty() and warns.is_empty():
		var ok := SpaceUI.make_label(12, SpaceUI.COL_CYAN, false)
		ok.text = "✓ All structural & gameplay checks passed."
		ok.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_checks_box.add_child(ok)
	else:
		for e in errs:
			var l := SpaceUI.make_label(12, SpaceUI.COL_RED, false)
			l.text = "✕ %s" % String(e)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_checks_box.add_child(l)
		for w in warns:
			var l := SpaceUI.make_label(12, SpaceUI.COL_CORAL, false)
			l.text = "⚠ %s" % String(w)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_checks_box.add_child(l)


func _rebuild_settings_panel() -> void:
	for c in _settings_box.get_children():
		_settings_box.remove_child(c)
		c.queue_free()

	var meta: Dictionary = doc.data.get("meta", {})
	_add_text_field("ID (filename)", String(meta.get("id", "")), func(t: String) -> void:
		doc.data["meta"]["id"] = t.strip_edges().to_lower()
		doc.dirty = true
		_on_doc_changed())
	_add_text_field("DISPLAY NAME", String(meta.get("name", "")), func(t: String) -> void:
		doc.data["meta"]["name"] = t
		doc.dirty = true
		_on_doc_changed())

	# Grid Resize Row
	var g_row := HBoxContainer.new()
	g_row.add_theme_constant_override("separation", 4)
	_settings_box.add_child(g_row)
	var sp_w := SpinBox.new()
	sp_w.min_value = 4
	sp_w.max_value = 64
	sp_w.value = doc.grid_width()
	sp_w.prefix = "W:"
	sp_w.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g_row.add_child(sp_w)
	var sp_h := SpinBox.new()
	sp_h.min_value = 4
	sp_h.max_value = 48
	sp_h.value = doc.grid_height()
	sp_h.prefix = "H:"
	sp_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g_row.add_child(sp_h)
	var rbtn := _tb_btn("RESIZE", SpaceUI.COL_SILVER, false, 68)
	rbtn.pressed.connect(func() -> void:
		doc.resize_grid(int(sp_w.value), int(sp_h.value))
		_refresh_all(true))
	g_row.add_child(rbtn)

	if doc.mode == DraftingDocRef.MODE_SHIP:
		var hull: Dictionary = doc.data.get("hull", {})
		var style_opt := OptionButton.new()
		var cur_style := String(hull.get("style", "streamlined"))
		for i in ShipFile.HULL_STYLES.size():
			style_opt.add_item(String(ShipFile.HULL_STYLES[i]).to_upper(), i)
			if String(ShipFile.HULL_STYLES[i]) == cur_style:
				style_opt.selected = i
		style_opt.item_selected.connect(func(idx: int) -> void:
			doc.push_undo()
			doc.data["hull"]["style"] = ShipFile.HULL_STYLES[idx]
			doc.dirty = true
			_on_doc_changed())
		_add_labeled_control("HULL SILHOUETTE", style_opt)

		var drive_opt := OptionButton.new()
		var cur_drive := String(hull.get("drive", "warp_ring"))
		for i in ShipFile.DRIVES.size():
			drive_opt.add_item(String(ShipFile.DRIVES[i]).to_upper(), i)
			if String(ShipFile.DRIVES[i]) == cur_drive:
				drive_opt.selected = i
		drive_opt.item_selected.connect(func(idx: int) -> void:
			doc.push_undo()
			doc.data["hull"]["drive"] = ShipFile.DRIVES[idx]
			doc.dirty = true
			_on_doc_changed())
		_add_labeled_control("DRIVE RING", drive_opt)

		var paint_opt := OptionButton.new()
		var pnames := DraftingDocRef.SHIP_PAINT_PRESETS.keys()
		for i in pnames.size():
			paint_opt.add_item(String(pnames[i]), i)
		paint_opt.item_selected.connect(func(idx: int) -> void:
			doc.push_undo()
			doc.data["hull"]["paint"] = (DraftingDocRef.SHIP_PAINT_PRESETS[pnames[idx]] as Dictionary).duplicate()
			doc.dirty = true
			_on_doc_changed())
		_add_labeled_control("HULL LIVERY", paint_opt)
	else:
		var theme_opt := OptionButton.new()
		var tnames := DraftingDocRef.SITE_THEME_PRESETS.keys()
		for i in tnames.size():
			theme_opt.add_item(String(tnames[i]), i)
		theme_opt.item_selected.connect(func(idx: int) -> void:
			doc.push_undo()
			doc.data["theme"] = (DraftingDocRef.SITE_THEME_PRESETS[tnames[idx]] as Dictionary).duplicate()
			doc.dirty = true
			_on_doc_changed())
		_add_labeled_control("OUTPOST THEME", theme_opt)


func _add_text_field(label_txt: String, initial: String, on_change: Callable) -> void:
	var le := LineEdit.new()
	le.text = initial
	le.text_changed.connect(on_change)
	_add_labeled_control(label_txt, le)


func _add_labeled_control(label_txt: String, ctrl: Control) -> void:
	var l := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	l.text = label_txt
	_settings_box.add_child(l)
	_settings_box.add_child(ctrl)


func _open_label_dialog(cell: Vector2i, existing: String) -> void:
	_label_target_cell = cell
	_label_input.text = existing
	_label_dialog.popup_centered()
	_label_input.grab_focus()
	_label_input.select_all()


func _on_hover_changed(info: Dictionary) -> void:
	if not bool(info.get("in_bounds", false)):
		return
	var c: Vector2i = info["cell"]
	var tool_hint := "Drag to draw"
	match canvas.active_tool:
		DraftingCanvasRef.Tool.LINE: tool_hint = "LINE: drag corridor/spine (Shift toggles L-bend/Straight)"
		DraftingCanvasRef.Tool.RECT: tool_hint = "RECT: drag room box (Shift = hollow outline)"
		DraftingCanvasRef.Tool.DOOR: tool_hint = "DOOR: click any wall edge between walkable rooms"
		DraftingCanvasRef.Tool.PIN: tool_hint = "PIN: click to place (RMB removes site pin)"
	_status_bar_lbl.text = "Cell (%d, %d)  ·  [%s] %s  ·  %s" % [c.x, c.y, String(info["ch"]), String(info["name"]), tool_hint]


# --- Keyboard Shortcuts -----------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var kev := event as InputEventKey
	if not kev.pressed or kev.echo:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit:
		return

	if kev.ctrl_pressed:
		if kev.keycode == KEY_Z:
			if kev.shift_pressed:
				_do_redo()
			else:
				_do_undo()
			get_viewport().set_input_as_handled()
			return
		if kev.keycode == KEY_Y:
			_do_redo()
			get_viewport().set_input_as_handled()
			return
		if kev.keycode == KEY_S:
			_save_current()
			get_viewport().set_input_as_handled()
			return

	match kev.keycode:
		KEY_L: _select_tool(DraftingCanvasRef.Tool.LINE)
		KEY_R: _select_tool(DraftingCanvasRef.Tool.RECT)
		KEY_P: _select_tool(DraftingCanvasRef.Tool.BRUSH)
		KEY_F: _select_tool(DraftingCanvasRef.Tool.FILL)
		KEY_E: _select_tool(DraftingCanvasRef.Tool.ERASE)
		KEY_D: _select_tool(DraftingCanvasRef.Tool.DOOR)
		KEY_K: _select_tool(DraftingCanvasRef.Tool.PIN)
		KEY_I: _select_tool(DraftingCanvasRef.Tool.PICK)
		KEY_M:
			canvas.mirror_enabled = not canvas.mirror_enabled
			_sync_toggle_buttons()
			canvas.queue_redraw()
		KEY_G:
			canvas.ghost_deck_enabled = not canvas.ghost_deck_enabled
			_sync_toggle_buttons()
			canvas.queue_redraw()
		KEY_V:
			canvas.fit_to_view()
		KEY_ESCAPE:
			SceneFade.change_scene(get_tree(), MAIN_MENU_SCENE)
		_:
			if kev.keycode >= KEY_1 and kev.keycode <= KEY_9:
				var idx := kev.keycode - KEY_1
				var pal := doc.palette()
				if idx < pal.size():
					_select_char(String(pal[idx]["ch"]))
