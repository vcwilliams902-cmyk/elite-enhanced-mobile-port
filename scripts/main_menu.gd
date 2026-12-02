class_name MainMenu
extends Control

## Title screen: Continue (the last dock), New Game, Load Commander, Quit.
## Controller-first like the station menu: D-pad / stick move, A selects, B goes back. Mouse and keys do the same.

const GAME_SCENE := "res://scenes/SpacePlayground.tscn"
const DRAFTING_SCENE := "res://scenes/DraftingTable.tscn"

var _pages: Dictionary = {}     # page name -> VBoxContainer
var _page := ""
var _name_input: LineEdit = null
var _stars: PackedVector3Array = PackedVector3Array()   # x, y, brightness


func _ready() -> void:
	GameInput.ensure_actions()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1984
	for i in 260:
		_stars.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.25, 1.0)))
	_build()
	_show_page("root")


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), SpaceUI.COL_BLACK)
	for s in _stars:
		var c := Color(0.85, 0.9, 1.0, s.z)
		draw_rect(Rect2(Vector2(s.x * size.x, s.y * size.y), Vector2.ONE * (1.0 + s.z)), c)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 96)
	margin.add_theme_constant_override("margin_top", 80)
	margin.add_theme_constant_override("margin_right", 96)
	margin.add_theme_constant_override("margin_bottom", 64)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	margin.add_child(col)

	var title := SpaceUI.make_label(64, SpaceUI.COL_AMBER_HI, true)
	title.text = "2KSPACE"
	col.add_child(title)
	var sub := SpaceUI.make_label(16, SpaceUI.COL_TEXT_DIM, true)
	sub.text = "TRADE  ·  FIGHT  ·  RISE TO ELITE"
	col.add_child(sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 24)
	col.add_child(spacer)

	for page in ["root", "load", "new"]:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 10)
		box.custom_minimum_size = Vector2(560, 0)
		box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(box)
		_pages[page] = box

	var bottom := Control.new()
	bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(bottom)
	var prompts := HBoxContainer.new()
	prompts.add_theme_constant_override("separation", 8)
	prompts.add_child(SpaceUI.make_prompt("A", "SELECT"))
	prompts.add_child(SpaceUI.make_prompt("B", "BACK", func() -> void:
		if _page != "root":
			_show_page("root")))
	col.add_child(prompts)


## Rebuild a page's buttons from the current saves and show it, focusing its first live button.
func _show_page(page: String) -> void:
	_page = page
	for name in _pages:
		var box: VBoxContainer = _pages[name]
		box.visible = name == page
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	var box: VBoxContainer = _pages[page]
	match page:
		"root":
			var last := SaveGame.slot_info(0)
			var cont := _button(box, "CONTINUE", SpaceUI.COL_AMBER, true)
			cont.disabled = not bool(last["exists"])
			cont.pressed.connect(_start_from_slot.bind(0))
			if bool(last["exists"]):
				_caption(box, "Last dock: %s" % _slot_text(last))
			_button(box, "NEW GAME", SpaceUI.COL_AMBER).pressed.connect(_show_page.bind("new"))
			_button(box, "LOAD COMMANDER", SpaceUI.COL_AMBER).pressed.connect(_show_page.bind("load"))
			_button(box, "DRAFTING TABLE  ·  SHIPS & OUTPOSTS", SpaceUI.COL_CYAN).pressed.connect(_open_drafting_table)
			_button(box, "QUIT", SpaceUI.COL_SILVER).pressed.connect(func() -> void: get_tree().quit())
		"load":
			_caption(box, "LOAD COMMANDER")
			for slot in range(0, SaveGame.SLOT_COUNT + 1):
				var info := SaveGame.slot_info(slot)
				var label := "LAST DOCK" if slot == 0 else "SLOT %d" % slot
				var b := _button(box, "%s   %s" % [label, _slot_text(info) if bool(info["exists"]) else "— EMPTY —"], SpaceUI.COL_AMBER)
				b.disabled = not bool(info["exists"])
				b.pressed.connect(_start_from_slot.bind(slot))
			_button(box, "BACK", SpaceUI.COL_SILVER).pressed.connect(_show_page.bind("root"))
		"new":
			_caption(box, "NEW COMMANDER COMMISSION")
			_caption(box, "CALLSIGN / SURNAME (ENSIGN):")
			_name_input = LineEdit.new()
			_name_input.text = "Vance"
			_name_input.placeholder_text = "Enter commander name..."
			_name_input.max_length = 22
			_name_input.custom_minimum_size = Vector2(0, 44)
			_name_input.add_theme_font_override("font", SpaceUI.font_header())
			_name_input.add_theme_font_size_override("font_size", 18)
			_name_input.add_theme_color_override("font_color", SpaceUI.COL_AMBER_HI)
			var nsb := StyleBoxFlat.new()
			nsb.bg_color = SpaceUI.COL_BG_HUD
			nsb.border_color = SpaceUI.COL_AMBER
			nsb.set_border_width_all(2)
			nsb.content_margin_left = 12
			nsb.content_margin_right = 12
			_name_input.add_theme_stylebox_override("normal", nsb)
			_name_input.add_theme_stylebox_override("focus", nsb)
			_name_input.text_submitted.connect(func(t: String) -> void: _start_new(t))
			box.add_child(_name_input)
			if SaveGame.slot_exists(0):
				_caption(box, "Your commander slots are kept. Continue updates on your next dock.")
			_button(box, "LAUNCH INTO SOL", SpaceUI.COL_AMBER, true).pressed.connect(func() -> void:
				_start_new(_name_input.text if _name_input != null else "Vance"))
			_button(box, "BACK", SpaceUI.COL_SILVER).pressed.connect(_show_page.bind("root"))
	_focus_first.call_deferred(box)


func _slot_text(info: Dictionary) -> String:
	# Older saves have no rank or time, so only the parts that are there are shown
	var parts: Array[String] = [String(info["station"]).to_upper(), "%s CR" % SpaceUI.format_int(int(info["credits"]))]
	for key in ["rank", "saved_at"]:
		if String(info[key]) != "":
			parts.append(String(info[key]))
	return "  ·  ".join(parts)


func _button(box: VBoxContainer, text: String, accent: Color, primary: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 44)
	SpaceUI.style_button(b, accent, primary)
	b.add_theme_font_size_override("font_size", 18)
	box.add_child(b)
	return b


func _caption(box: VBoxContainer, text: String) -> void:
	var l := SpaceUI.make_label(14, SpaceUI.COL_TEXT_DIM, false)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = text
	box.add_child(l)


func _focus_first(box: VBoxContainer) -> void:
	for c in box.get_children():
		if c is LineEdit:
			(c as LineEdit).grab_focus()
			(c as LineEdit).select_all()
			return
		if c is Button and not (c as Button).disabled:
			(c as Button).grab_focus()
			return


func _start_from_slot(slot: int) -> void:
	GameState.reset_new_game()
	if not SaveGame.load_slot(GameState, slot):
		_show_page("root")
		return
	SceneFade.change_scene(get_tree(), GAME_SCENE)


func _start_new(commander_name: String = "Vance") -> void:
	GameState.reset_new_game()
	var cleaned := commander_name.strip_edges()
	GameState.commander_name = cleaned if cleaned != "" else "Vance"
	GameState.spawn_docked_in_hangar = false  # start in open orbital flight outside Pacifica Station
	SceneFade.change_scene(get_tree(), GAME_SCENE)


func _open_drafting_table() -> void:
	SceneFade.change_scene(get_tree(), DRAFTING_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _page != "root":
		_show_page("root")
		get_viewport().set_input_as_handled()
