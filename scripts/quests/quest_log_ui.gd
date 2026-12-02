class_name QuestLogUI
extends CanvasLayer

## Coalition Mission & Operations Log overlay ([I] in flight).
## Displays Coalition Service Commission standing, Active Patron/BBS Contracts, and Boarded Passengers,
## with one-click TARGET WAYPOINT (same system) and PLOT JUMP ROUTE (inter-system) re-targeting.

signal closed
signal target_waypoint_requested(waypoint_label: String)
signal plot_system_requested(system_name: String)

var is_open: bool = false
var _shell: SpaceUI.TerminalShell = null
var _list: VBoxContainer = null
var _feedback_lbl: Label = null


func _ready() -> void:
	layer = 92
	_build()
	visible = false


func open() -> void:
	is_open = true
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	refresh()


func close() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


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
	_shell.custom_minimum_size = Vector2(780, 440)
	cc.add_child(_shell)
	_shell.title_label.text = "COALITION MISSION & QUEST LOG"
	_shell.subtitle_label.text = "ACTIVE OPERATIONS  ·  NAV WAYPOINTS & JUMP ROUTING"
	_shell.code_label.text = "OPS-07"

	_feedback_lbl = SpaceUI.make_label(12, SpaceUI.COL_CYAN_HI, true)
	_feedback_lbl.text = "SELECT ANY STORY LEAD, CONTRACT, OR PASSENGER TO RE-TARGET NAV OR PLOT A JUMP ROUTE."
	_shell.content_box.add_child(_feedback_lbl)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	_shell.content_box.add_child(_list)

	var close_btn := Button.new()
	close_btn.text = "CLOSE LOG [ESC / I]"
	SpaceUI.style_button(close_btn, SpaceUI.COL_AMBER, true)
	close_btn.pressed.connect(close)
	_shell.footer_box.add_child(close_btn)


func _make_card(alt: bool) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = SpaceUI.COL_SURFACE_HI if alt else SpaceUI.COL_SURFACE
	sb.border_color = SpaceUI.COL_BORDER
	sb.border_width_bottom = 1
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	return p


func refresh() -> void:
	if _list == null:
		return
	for ch in _list.get_children():
		ch.queue_free()

	var gs := get_node_or_null("/root/GameState")
	if gs == null:
		return
	var cur_sys := String(gs.get("current_system"))
	_shell.status_label.text = "CURRENT SYSTEM: %s   ·   ACTIVE CONTRACTS: %d   ·   PASSENGERS: %d" % [
		StarSystems.system_label(cur_sys).to_upper(),
		(gs.get("active_contracts") as Array).size(),
		(gs.get("active_passengers") as Array).size(),
	]

	# 1. Coalition Service Standing Orders
	var s_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER_HI, true)
	s_hdr.text = "COALITION SERVICE COMMISSION"
	_list.add_child(s_hdr)

	var rp: Dictionary = gs.call("rank_progress")
	var rank_str := String(rp.get("rank", "ENSIGN"))
	var next_rank := String(rp.get("next", ""))
	var pts_left := maxi(0, int(rp.get("need", 0)) - int(rp.get("score", 0)))
	var cmd_name := String(gs.get("commander_name"))

	var comm_card := _make_card(false)
	var comm_row := HBoxContainer.new()
	comm_row.add_theme_constant_override("separation", 10)
	comm_card.add_child(comm_row)
	var comm_badge := SpaceUI.make_badge(rank_str, SpaceUI.COL_AMBER_HI, SpaceUI.COL_INK, 10, 6, 2)
	comm_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	comm_row.add_child(comm_badge)
	var comm_col := VBoxContainer.new()
	comm_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var comm_title := SpaceUI.make_label(13, SpaceUI.COL_TEXT, true)
	comm_title.text = "%s %s  ·  OPEN-ENDED FRONTIER CHARTER" % [rank_str, cmd_name.to_upper()]
	comm_col.add_child(comm_title)
	var comm_desc := SpaceUI.make_label(11, SpaceUI.COL_SILVER, false)
	comm_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if next_rank != "":
		comm_desc.text = "Standing orders: run contracts, catalog systems, and investigate saucer anomalies. %d pts to %s." % [pts_left, next_rank]
	else:
		comm_desc.text = "Highest Coalition rank achieved. Command authority across the entire subsector."
	comm_col.add_child(comm_desc)
	comm_row.add_child(comm_col)
	_list.add_child(comm_card)

	# 2. Active Patron & BBS Contracts
	var contracts: Array = gs.get("active_contracts") as Array
	if not contracts.is_empty():
		var c_hdr := SpaceUI.make_label(12, SpaceUI.COL_CYAN_HI, true)
		c_hdr.text = "\nACTIVE CONTRACTS (%d)" % contracts.size()
		_list.add_child(c_hdr)
		var c_idx := 0
		for c_raw in contracts:
			if not (c_raw is Dictionary):
				continue
			var c := c_raw as Dictionary
			var card := _make_card(c_idx % 2 == 1)
			c_idx += 1
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			card.add_child(row)

			var col := VBoxContainer.new()
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var lbl := SpaceUI.make_label(12, SpaceUI.COL_TEXT, false)
			lbl.text = "%s  (+%d CR)" % [String(c.get("title", "")), int(c.get("reward", 0))]
			col.add_child(lbl)
			row.add_child(col)

			var dest := String(c.get("dest_system", ""))
			if dest != "" and dest != cur_sys:
				var btn := Button.new()
				btn.text = "PLOT -> %s" % StarSystems.system_label(dest).to_upper()
				btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				SpaceUI.style_button(btn, SpaceUI.COL_AMBER)
				btn.pressed.connect(func() -> void:
					plot_system_requested.emit(dest)
					close()
				)
				row.add_child(btn)
			elif dest == cur_sys:
				var btn := Button.new()
				btn.text = "TARGET STATION"
				btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				SpaceUI.style_button(btn, SpaceUI.COL_GREEN)
				btn.pressed.connect(func() -> void:
					target_waypoint_requested.emit(String(gs.get("station_name")))
					close()
				)
				row.add_child(btn)
			_list.add_child(card)

	# 3. Boarded Berth Passengers
	var pax_list: Array = gs.get("active_passengers") as Array
	if not pax_list.is_empty():
		var p_hdr := SpaceUI.make_label(12, SpaceUI.COL_GREEN, true)
		p_hdr.text = "\nBOARDED PASSENGERS (%d)" % pax_list.size()
		_list.add_child(p_hdr)
		var p_idx := 0
		for p_raw in pax_list:
			if not (p_raw is Dictionary):
				continue
			var p := p_raw as Dictionary
			var card := _make_card(p_idx % 2 == 1)
			p_idx += 1
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			card.add_child(row)

			var col := VBoxContainer.new()
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var lbl := SpaceUI.make_label(12, SpaceUI.COL_TEXT, false)
			lbl.text = "%s  (+%d CR)" % [String(p.get("title", "")), int(p.get("reward", 0))]
			col.add_child(lbl)
			row.add_child(col)

			var dest := String(p.get("dest_system", ""))
			if dest != "" and dest != cur_sys:
				var btn := Button.new()
				btn.text = "PLOT -> %s" % StarSystems.system_label(dest).to_upper()
				btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				SpaceUI.style_button(btn, SpaceUI.COL_CYAN)
				btn.pressed.connect(func() -> void:
					plot_system_requested.emit(dest)
					close()
				)
				row.add_child(btn)
			_list.add_child(card)


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE or kc == KEY_I:
			get_viewport().set_input_as_handled()
			close()
