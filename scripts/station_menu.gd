class_name StationMenu
extends CanvasLayer

## The docked station screen, Elite style: Market, Contracts, Outfitter, Services and Pilot, then Launch.
## Built controller-first: the D-pad / left stick move focus between buttons, A selects, B closes, LB / RB change
## tab and Y launches. The mouse and keyboard drive the same actions (click, arrows, Enter, Esc, Q / E, L).

signal launch_requested
signal closed
signal quit_to_menu_requested

## Run after anything is bought or sold, so the host can update the ship (visible hardpoints, damage look).
var host_sync: Callable = Callable()
var is_open := false

var _shell: SpaceUI.TerminalShell
var _tab_buttons: Array[Button] = []
var _tab_idx := 0
var _launch_btn: Button
var _close_btn: Button

const TAB_IDS := ["market", "contracts", "outfitter", "services", "pilot", "commander"]
const TAB_NAMES := ["MARKET", "CONTRACTS", "OUTFITTER", "SERVICES", "PILOT", "COMMANDER"]
const TAB_CODES := ["TRD-24", "BBS-09", "OUT-02", "SVC-04", "LOG-03", "CMD-01"]

var _confirm_slot := 0          # a filled slot pressed once; the second press overwrites it
var _save_feedback := ""


func _ready() -> void:
	layer = 90
	GameInput.ensure_actions()
	_build()
	visible = false


func open() -> void:
	is_open = true
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh(true)


func close() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func select_tab(i: int) -> void:
	_tab_idx = posmod(i, TAB_IDS.size())
	_confirm_slot = 0
	_save_feedback = ""
	_refresh(true)


func current_tab() -> String:
	return TAB_IDS[_tab_idx]


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.06, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(cc)

	_shell = SpaceUI.TerminalShell.new()
	_shell.custom_minimum_size = Vector2(980, 600)
	cc.add_child(_shell)

	# Tab strip above the status line. Tabs are not focus stops: LB / RB (Q / E) or a click change them,
	# so the D-pad only ever walks the buttons of the page you are on.
	var body := _shell.status_label.get_parent() as VBoxContainer
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	var lb := SpaceUI.make_label(12, SpaceUI.COL_TEXT_DIM, true)
	lb.text = "LB"
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tabs.add_child(lb)
	for i in TAB_IDS.size():
		var b := Button.new()
		b.text = TAB_NAMES[i]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(132, 30)
		b.pressed.connect(select_tab.bind(i))
		tabs.add_child(b)
		_tab_buttons.append(b)
	var rb := SpaceUI.make_label(12, SpaceUI.COL_TEXT_DIM, true)
	rb.text = "RB"
	rb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tabs.add_child(rb)
	body.add_child(tabs)
	body.move_child(tabs, 0)

	# Keep the focused row in view when the D-pad walks a long list
	var scroll := _shell.content_box.get_parent() as ScrollContainer
	if scroll != null:
		scroll.follow_focus = true

	var hint := SpaceUI.make_label(12, SpaceUI.COL_TEXT_DIM, true)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.text = "A / ENTER SELECT  ·  LB RB / Q E TABS  ·  B / ESC CLOSE  ·  Y / L LAUNCH"
	_shell.footer_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_shell.footer_box.add_child(hint)

	_close_btn = Button.new()
	_close_btn.text = "CLOSE  [B]"
	SpaceUI.style_button(_close_btn, SpaceUI.COL_SILVER)
	_close_btn.pressed.connect(close)
	_shell.footer_box.add_child(_close_btn)

	_launch_btn = Button.new()
	_launch_btn.text = "LAUNCH  [Y]"
	_launch_btn.custom_minimum_size = Vector2(150, 0)
	SpaceUI.style_button(_launch_btn, SpaceUI.COL_GREEN, true)
	_launch_btn.pressed.connect(func() -> void: launch_requested.emit())
	_shell.footer_box.add_child(_launch_btn)


func _changed() -> void:
	if host_sync.is_valid():
		host_sync.call()
	_refresh(false)


func _refresh(reset_focus: bool) -> void:
	var list := _shell.content_box
	var keep := -1
	if not reset_focus:
		var f := _shell.get_viewport().gui_get_focus_owner()
		if f != null and list.is_ancestor_of(f):
			keep = _focusables(false).find(f)
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()

	var rp := GameState.rank_progress()
	_shell.status_label.text = "CR %s  ·  CARGO %d/%dt  ·  HULL %d/%d  ·  SHLD %d/%d  ·  FUEL %d%%  ·  RANK %s" % [
		SpaceUI.format_int(GameState.credits),
		GameState.total_cargo(),
		GameState.cargo_cap,
		GameState.hull_hp,
		GameState.hull_max,
		GameState.shield_hp,
		GameState.shield_max,
		GameState.fuel_pct,
		String(rp["rank"]),
	]

	var accent: Color = [SpaceUI.COL_GREEN, SpaceUI.COL_AMBER, SpaceUI.COL_CYAN, SpaceUI.COL_CORAL, SpaceUI.COL_SILVER, SpaceUI.COL_AMBER_HI][_tab_idx]
	_shell.set_theme_accent(accent, TAB_CODES[_tab_idx])
	for i in _tab_buttons.size():
		SpaceUI.style_button(_tab_buttons[i], accent if i == _tab_idx else SpaceUI.COL_BORDER, i == _tab_idx)

	var station := GameState.station_name.to_upper()
	match TAB_IDS[_tab_idx]:
		"market":
			_shell.title_label.text = "COMMODITIES // %s EXCHANGE" % station
			TradeTerminalUI.build_market(list, true, _changed)
		"contracts":
			_shell.title_label.text = "BULLETIN BOARD // %s" % station
			TradeTerminalUI.build_contracts(list, _changed)
		"outfitter":
			_shell.title_label.text = "SHIP OUTFITTER  //  TECH LEVEL %d" % Economy.tech_level(GameState.current_system)
			TradeTerminalUI.build_outfitter(list, _changed)
		"services":
			_shell.title_label.text = "FUEL + REPAIR // %s" % station
			TradeTerminalUI.build_services(list, _changed)
		"pilot":
			_shell.title_label.text = "PILOT // RANK + SYSTEM INTEL"
			TradeTerminalUI.build_pilot_status(list)
			TradeTerminalUI.build_system_intel(list)
		"commander":
			_shell.title_label.text = "COMMANDER // SAVE + QUIT"
			_build_commander(list)
	_restore_focus.call_deferred(keep)


## Save slots (saving is only possible here, docked) and the way back to the main menu.
func _build_commander(list: VBoxContainer) -> void:
	var note := SpaceUI.make_label(13, SpaceUI.COL_TEXT_DIM, false)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.text = "Saving is only possible while docked. Continue on the main menu always opens at your last dock: if you quit or crash in flight, everything since that dock is lost."
	list.add_child(note)

	if _save_feedback != "":
		var fb := SpaceUI.make_label(14, SpaceUI.COL_GREEN, true)
		fb.text = _save_feedback
		list.add_child(fb)

	for slot in range(1, SaveGame.SLOT_COUNT + 1):
		var info := SaveGame.slot_info(slot)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var lbl := SpaceUI.make_label(14, SpaceUI.COL_TEXT, true)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if bool(info["exists"]):
			var parts: Array[String] = [String(info["station"]).to_upper(), "%s CR" % SpaceUI.format_int(int(info["credits"]))]
			for key in ["rank", "saved_at"]:
				if String(info[key]) != "":
					parts.append(String(info[key]))
			lbl.text = "SLOT %d   %s" % [slot, "  ·  ".join(parts)]
		else:
			lbl.text = "SLOT %d   — EMPTY —" % slot
			lbl.add_theme_color_override("font_color", SpaceUI.COL_TEXT_DIM)
		row.add_child(lbl)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(240, 0)
		if _confirm_slot == slot:
			btn.text = "PRESS AGAIN TO OVERWRITE"
			SpaceUI.style_button(btn, SpaceUI.COL_RED, true)
		else:
			btn.text = "OVERWRITE SLOT %d" % slot if bool(info["exists"]) else "SAVE TO SLOT %d" % slot
			SpaceUI.style_button(btn, SpaceUI.COL_AMBER, not bool(info["exists"]))
		btn.pressed.connect(_on_slot_pressed.bind(slot, bool(info["exists"])))
		row.add_child(btn)
		list.add_child(row)

	var quit_btn := Button.new()
	quit_btn.text = "SAVE + QUIT TO MAIN MENU"
	SpaceUI.style_button(quit_btn, SpaceUI.COL_SILVER)
	quit_btn.pressed.connect(func() -> void: quit_to_menu_requested.emit())
	list.add_child(quit_btn)


func _on_slot_pressed(slot: int, filled: bool) -> void:
	if filled and _confirm_slot != slot:
		_confirm_slot = slot
		_save_feedback = ""
		_refresh(false)
		return
	_confirm_slot = 0
	_save_feedback = ("SAVED TO SLOT %d" % slot) if SaveGame.save_slot(GameState, slot) else ("COULD NOT WRITE SLOT %d" % slot)
	_refresh(false)


## Buttons on the current page, top to bottom. With enabled_only, the ones that can actually be pressed.
func _focusables(enabled_only: bool) -> Array[Control]:
	var out: Array[Control] = []
	for n in _shell.content_box.find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		if b.focus_mode == Control.FOCUS_NONE or not b.is_visible_in_tree():
			continue
		if enabled_only and b.disabled:
			continue
		out.append(b)
	return out


func _restore_focus(keep: int) -> void:
	if not is_open:
		return
	var all := _focusables(false)
	if keep >= 0 and not all.is_empty():
		all[clampi(keep, 0, all.size() - 1)].grab_focus()
		return
	var live := _focusables(true)
	if not live.is_empty():
		live[0].grab_focus()
	else:
		_launch_btn.grab_focus()
	# A fresh page starts at its header. Queued after follow_focus's own scroll, so it wins.
	_scroll_to_top.call_deferred()


func _scroll_to_top() -> void:
	var scroll := _shell.content_box.get_parent() as ScrollContainer
	if scroll != null:
		scroll.scroll_vertical = 0


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
	elif event.is_action_pressed(GameInput.TAB_PREV):
		select_tab(_tab_idx - 1)
	elif event.is_action_pressed(GameInput.TAB_NEXT):
		select_tab(_tab_idx + 1)
	elif event.is_action_pressed(GameInput.STATION_MENU) \
			or (event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_L):
		launch_requested.emit()
	else:
		return
	get_viewport().set_input_as_handled()
