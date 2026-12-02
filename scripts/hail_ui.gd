class_name HailUI
extends CanvasLayer

## Controller-first subspace hail modal with live NpcPortrait and 2-3 choice buttons.

signal choice_picked(idx: int)

var is_open := false
var _shell: SpaceUI.TerminalShell
var _portrait: NpcPortrait
var _sender_lbl: Label
var _body_lbl: Label
var _buttons: Array[Button] = []


func _ready() -> void:
	layer = 92
	_build()
	visible = false


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.06, 0.68)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(cc)

	_shell = SpaceUI.TerminalShell.new()
	_shell.custom_minimum_size = Vector2(680, 340)
	cc.add_child(_shell)
	_shell.status_label.visible = false

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	_shell.content_box.add_child(top)

	_portrait = NpcPortrait.new()
	_portrait.custom_minimum_size = Vector2(112, 112)
	_portrait.set_paused(true)
	top.add_child(_portrait)

	var msg_col := VBoxContainer.new()
	msg_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	msg_col.add_theme_constant_override("separation", 6)
	top.add_child(msg_col)

	_sender_lbl = SpaceUI.make_label(14, SpaceUI.COL_AMBER_HI, true)
	msg_col.add_child(_sender_lbl)

	_body_lbl = SpaceUI.make_label(14, SpaceUI.COL_TEXT, false)
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_col.add_child(_body_lbl)

	_shell.footer_box.add_child(SpaceUI.make_prompt("1-3 / " + SpaceUI.glyph("A"), "SELECT RESPONSE"))


func open(enc: Dictionary) -> void:
	is_open = true
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var fac := String(enc.get("faction", "TERRAN"))
	var accent := GalaxyNetwork.faction_color(fac)
	_shell.set_theme_accent(accent, "SUBSPACE // %s" % fac)
	_shell.title_label.text = String(enc.get("title", "INCOMING HAIL"))
	_shell.subtitle_label.text = "%s SECTOR" % StarSystems.system_label(String(enc.get("system", GameState.current_system))).to_upper()
	_sender_lbl.text = "FROM: %s" % String(enc.get("sender", "UNKNOWN")).to_upper()
	_body_lbl.text = String(enc.get("body", ""))
	if enc.has("profile") and enc["profile"] is Dictionary:
		_portrait.set_profile(enc["profile"] as Dictionary, fac)
	_portrait.set_expression(String(enc.get("expression", "neutral")))
	_portrait.set_live_tx(true)
	_portrait.set_paused(false)

	for b in _buttons:
		b.queue_free()
	_buttons.clear()
	var choices: Array = enc.get("choices", [])
	for i in choices.size():
		var btn := Button.new()
		btn.text = "[%d]  %s" % [i + 1, String(choices[i])]
		SpaceUI.style_button(btn, SpaceUI.COL_AMBER if i == 0 else SpaceUI.COL_CYAN, i == 0)
		btn.pressed.connect(_pick.bind(i))
		_shell.content_box.add_child(btn)
		_buttons.append(btn)
	if not _buttons.is_empty():
		_buttons[0].grab_focus.call_deferred()


func _pick(idx: int) -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	if _portrait != null:
		_portrait.set_live_tx(false)
		_portrait.set_paused(true)
	choice_picked.emit(idx)


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_1 and _buttons.size() >= 1:
			_pick(0)
			get_viewport().set_input_as_handled()
		elif kc == KEY_2 and _buttons.size() >= 2:
			_pick(1)
			get_viewport().set_input_as_handled()
		elif kc == KEY_3 and _buttons.size() >= 3:
			_pick(2)
			get_viewport().set_input_as_handled()
		elif kc == KEY_ESCAPE and not _buttons.is_empty():
			_pick(_buttons.size() - 1)
			get_viewport().set_input_as_handled()
