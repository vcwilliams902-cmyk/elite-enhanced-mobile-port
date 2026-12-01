class_name ShipyardUI
extends RefCounted

## Station Shipyard terminal: trade in the current ship (hull + fitted modules at 90%) for a new hull.
## Built controller-first, matching OutfitterUI and StationMenu.

static var feedback := ""


static func reset() -> void:
	feedback = ""


static func build(list: VBoxContainer, on_changed: Callable) -> void:
	var gs := _gs()
	var lo: Dictionary = gs.call("ship_loadout")
	var cur_id := String(lo["hull"])
	var cur_hull := ShipHulls.get_hull(cur_id)
	var trade_in := roundi(float(ShipLoadout.total_value(lo)) * ShipLoadout.SELL_BACK)

	list.add_child(SpaceUI.make_section_header(
		"CURRENT VESSEL: %s  ·  TRADE-IN VALUE: %s CR" % [String(cur_hull["name"]).to_upper(), SpaceUI.format_int(trade_in)],
		SpaceUI.COL_AMBER, 14))

	if feedback != "":
		var fb := SpaceUI.make_label(13, SpaceUI.COL_GREEN, true)
		fb.text = feedback
		list.add_child(fb)

	for hid_raw in ShipHulls.ids():
		var hid := String(hid_raw)
		var h := ShipHulls.get_hull(hid)
		var stock_lo := ShipLoadout.stock(hid)
		var st := ShipLoadout.stats(stock_lo)
		var req_tl := ShipHulls.min_tech(hid)
		var here := bool(gs.call("hull_available_here", hid))
		var is_cur := (hid == cur_id)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var badge := SpaceUI.make_badge(
			"TL %d" % req_tl,
			SpaceUI.COL_AMBER if is_cur else (SpaceUI.COL_CYAN if here else SpaceUI.COL_BORDER),
			SpaceUI.COL_INK if (is_cur or here) else SpaceUI.COL_CORAL,
			10)
		badge.custom_minimum_size = Vector2(60, 0)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(badge)

		var lbl := SpaceUI.make_label(13, SpaceUI.COL_AMBER_HI if is_cur else (SpaceUI.COL_TEXT if here else SpaceUI.COL_TEXT_DIM), false)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var hps: Array = h.get("hardpoints", [])
		var opt: Array = h.get("optional", [])
		var powered_ok := bool(st["core_powered"]) and float(st["jump_range_ly"]) > 0.0
		var walk_tag := "  ·  WALKABLE" if ShipHulls.is_walkable_hull(hid) else ""
		var power_tag := "" if powered_ok else "  [NEEDS OUT-FIT POWER]"
		lbl.text = "%s  (%s%s%s)\n      CARGO %dT  ·  HULL %d  ·  SHIELD %d  ·  JUMP %.1f LY  ·  %d HP / %d INT / %d UTL" % [
			String(h["name"]).to_upper(), String(h.get("role", "Vessel")), walk_tag, power_tag,
			int(st["cargo_cap"]), int(st["hull_max"]), int(st["shield_max"]), float(st["jump_range_ly"]),
			hps.size(), opt.size(), int(h.get("utility", 0)),
		]
		row.add_child(lbl)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(205, 0)
		var why := String(gs.call("buy_ship_problem", hid))
		var cost := int(gs.call("buy_ship_cost", hid))
		if is_cur:
			btn.text = "CURRENT SHIP"
			btn.disabled = true
			SpaceUI.style_button(btn, SpaceUI.COL_AMBER)
		elif why != "":
			btn.text = why
			btn.disabled = true
			SpaceUI.style_button(btn, SpaceUI.COL_BORDER)
		else:
			btn.text = ("BUY  %s CR" % SpaceUI.format_int(cost)) if cost >= 0 else ("TRADE  +%s CR" % SpaceUI.format_int(-cost))
			SpaceUI.style_button(btn, SpaceUI.COL_GREEN)
		btn.pressed.connect(func() -> void:
			var r := String(gs.call("buy_ship", hid))
			feedback = ("COMMISSIONED %s" % String(h["name"]).to_upper()) if r == "" else r
			Sfx.ui("chime" if r == "" else "warn")
			on_changed.call())
		row.add_child(btn)
		list.add_child(row)


static func _gs() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node("GameState")
