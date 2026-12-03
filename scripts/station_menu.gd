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

const BACKDROP_ALPHA := 0.78

var _shell: SpaceUI.TerminalShell
var _backdrop: ColorRect
var _tab_buttons: Array[Button] = []
var _tab_idx := 0
var _launch_btn: Button
var _close_btn: Button

const TAB_IDS := ["market", "contracts", "outfitter", "services", "pilot", "shipyard", "commander"]
const TAB_NAMES := ["MARKET", "CONTRACTS", "OUTFITTER", "SERVICES", "PILOT", "SHIPYARD", "COMMANDER"]
const TAB_CODES := ["TRD-24", "BBS-09", "OUT-02", "SVC-04", "LOG-03", "YRD-01", "CMD-01"]

var _confirm_slot := 0          # a filled slot pressed once; the second press overwrites it
var _credits_well: PanelContainer
var _wells := {}                 # stat id -> value Label (cargo, hull, shield, fuel, jump, rank)
var _prompts: HBoxContainer
var _save_feedback := ""


func _ready() -> void:
	layer = 90
	GameInput.ensure_actions()
	_build()
	visible = false


func open(initial_tab: String = "") -> void:
	OutfitterUI.reset()
	ShipyardUI.reset()
	if initial_tab != "":
		var mapped := initial_tab
		match initial_tab:
			"goods": mapped = "market"
			"bar": mapped = "contracts"
			"parts": mapped = "outfitter"
			"repair": mapped = "services"
			"recruit": mapped = "pilot"
		var idx := TAB_IDS.find(mapped)
		if idx >= 0:
			_tab_idx = idx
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
	OutfitterUI.reset()
	ShipyardUI.reset()
	_confirm_slot = 0
	_save_feedback = ""
	_refresh(true)


func current_tab() -> String:
	return TAB_IDS[_tab_idx]


## How much the full-screen dim behind the terminal hides the scene. The Outpost Vista lowers it so the pad shows.
func set_backdrop_alpha(a: float) -> void:
	if _backdrop != null:
		_backdrop.color.a = clampf(a, 0.0, 1.0)


func _build() -> void:
	var backdrop := ColorRect.new()
	_backdrop = backdrop
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.06, BACKDROP_ALPHA)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(cc)

	_shell = SpaceUI.TerminalShell.new()
	_shell.custom_minimum_size = Vector2(980, 600)
	cc.add_child(_shell)

	# Credits block at the right end of the top rail
	_credits_well = SpaceUI.make_stat_well("COALITION CREDITS", "0 CR", SpaceUI.COL_AMBER, SpaceUI.COL_AMBER, 20)
	_shell.rail_right.add_child(_credits_well)

	# Tab strip above the stats. Tabs are not focus stops: LB / RB (Q / E) or a click change them,
	# so the D-pad only ever walks the buttons of the page you are on.
	var body := _shell.status_label.get_parent() as VBoxContainer
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	tabs.add_child(SpaceUI.make_prompt("LB", "", func() -> void: select_tab(_tab_idx - 1)))
	for i in TAB_IDS.size():
		var b := Button.new()
		b.text = TAB_NAMES[i]
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 34)
		b.pressed.connect(select_tab.bind(i))
		tabs.add_child(b)
		_tab_buttons.append(b)
	tabs.add_child(SpaceUI.make_prompt("RB", "", func() -> void: select_tab(_tab_idx + 1)))
	body.add_child(tabs)
	body.move_child(tabs, 0)

	# Ship stats as inset wells, in place of a long status line
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 8)
	for id: String in ["cargo", "hull", "shield", "fuel", "jump", "rank"]:
		var well := SpaceUI.make_stat_well(String(STAT_NAMES[id]), "-", SpaceUI.COL_TEXT, Color(0, 0, 0, 0), 15)
		well.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stats.add_child(well)
		_wells[id] = well.get_meta("value")
	body.add_child(stats)
	body.move_child(stats, 1)
	_shell.status_label.visible = false

	# Keep the focused row in view when the D-pad walks a long list
	var scroll := _shell.content_box.get_parent() as ScrollContainer
	if scroll != null:
		scroll.follow_focus = true

	# Bottom rail: prompt pills (clickable), then the one primary action
	_shell.footer_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_prompts = HBoxContainer.new()
	_prompts.add_theme_constant_override("separation", 8)
	_prompts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shell.footer_box.add_child(_prompts)
	_prompts.add_child(SpaceUI.make_prompt("A", "SELECT"))
	_prompts.add_child(SpaceUI.make_prompt("B", "BACK / CLOSE", _on_back))
	_prompts.add_child(SpaceUI.make_prompt("LB", SpaceUI.glyph("RB") + "  TABS"))

	_close_btn = Button.new()
	_close_btn.visible = false  # B / the pill close the menu; kept for callers that look for it
	_close_btn.pressed.connect(close)
	_shell.footer_box.add_child(_close_btn)

	_launch_btn = Button.new()
	_launch_btn.text = "LAUNCH  [%s]" % SpaceUI.glyph("Y")
	_launch_btn.custom_minimum_size = Vector2(170, 0)
	SpaceUI.style_button(_launch_btn, SpaceUI.COL_AMBER, true)
	_launch_btn.pressed.connect(func() -> void: launch_requested.emit())
	_shell.footer_box.add_child(_launch_btn)


const STAT_NAMES := {"cargo": "CARGO HOLD", "hull": "HULL", "shield": "SHIELDS", "fuel": "FUEL", "jump": "JUMP RANGE", "rank": "RANK"}
## Badge colour and code per tab: amber for money and people, teal for the ship's systems.
const TAB_ACCENTS := ["amber", "amber", "teal", "teal", "amber", "amber", "silver"]


func _on_back() -> void:
	if current_tab() == "outfitter" and OutfitterUI.can_go_back():
		OutfitterUI.back()
		_refresh(true)
	else:
		close()


func _set_well(id: String, text: String, col: Color) -> void:
	var l := _wells.get(id) as Label
	if l != null:
		l.text = text
		l.add_theme_color_override("font_color", col)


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
	(_credits_well.get_meta("value") as Label).text = "%s CR" % SpaceUI.format_int(GameState.credits)
	var st := GameState.ship_stats()
	_set_well("cargo", "%d / %d T" % [GameState.total_cargo(), GameState.cargo_cap], SpaceUI.COL_CYAN)
	_set_well("hull", "%d / %d" % [GameState.hull_hp, GameState.hull_max], SpaceUI.COL_TEXT if GameState.hull_ratio() > 0.5 else SpaceUI.COL_RED)
	_set_well("shield", "%d / %d" % [GameState.shield_hp, GameState.shield_max], SpaceUI.COL_CYAN)
	_set_well("fuel", "%d%%  ·  %.1f T" % [GameState.fuel_pct, GameState.fuel_tonnes()], SpaceUI.COL_AMBER if GameState.fuel_pct > 25 else SpaceUI.COL_RED)
	_set_well("jump", "%.2f LY" % float(st["jump_range_ly"]), SpaceUI.COL_TEXT)
	_set_well("rank", String(rp["rank"]), SpaceUI.COL_AMBER)

	var accent: Color = {"amber": SpaceUI.COL_AMBER, "teal": SpaceUI.COL_CYAN, "silver": SpaceUI.COL_SILVER}[TAB_ACCENTS[_tab_idx]]
	_shell.set_theme_accent(accent, "DOCKED  //  %s" % TAB_CODES[_tab_idx])
	for i in _tab_buttons.size():
		SpaceUI.style_button(_tab_buttons[i], SpaceUI.COL_AMBER if i == _tab_idx else SpaceUI.COL_BORDER_HI, i == _tab_idx)

	var station := GameState.station_name.to_upper()
	var sys_label := StarSystems.system_label(GameState.current_system).to_upper()
	_shell.title_label.text = station
	match TAB_IDS[_tab_idx]:
		"market":
			_shell.subtitle_label.text = "%s  ·  COMMODITIES EXCHANGE" % sys_label
			TradeTerminalUI.build_market(list, true, _changed)
		"contracts":
			_shell.subtitle_label.text = "%s  ·  BULLETIN BOARD" % sys_label
			TradeTerminalUI.build_contracts(list, _changed)
		"outfitter":
			_shell.subtitle_label.text = "%s  ·  SHIP OUTFITTER  ·  TECH LEVEL %d" % [sys_label, Economy.tech_level(GameState.current_system)]
			OutfitterUI.build(list, _changed, func() -> void: _refresh(true))
		"services":
			_shell.subtitle_label.text = "%s  ·  FUEL, REPAIR + SUPPLIES" % sys_label
			TradeTerminalUI.build_services(list, _changed)
		"pilot":
			_shell.subtitle_label.text = "%s  ·  PILOT RANK + SYSTEM INTEL" % sys_label
			TradeTerminalUI.build_pilot_status(list)
			TradeTerminalUI.build_system_intel(list)
		"shipyard":
			_shell.subtitle_label.text = "%s  ·  SHIPYARD  ·  TECH LEVEL %d" % [sys_label, Economy.tech_level(GameState.current_system)]
			ShipyardUI.build(list, _changed)
		"commander":
			_shell.subtitle_label.text = "%s  ·  COMMANDER LOG: SAVE + QUIT" % sys_label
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
			SpaceUI.style_button(btn, SpaceUI.COL_AMBER)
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
		_on_back()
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
