class_name TradeTerminalUI
extends RefCounted

## Shared Tactical Terminal views for Commodities Markets, BBS Contracts, and System Intel,
## used by both ONeillPromenade and TNGShipInterior so trade UX is identical everywhere.

static var last_feedback: String = ""
static var last_feedback_color: Color = SpaceUI.COL_GREEN


static func _make_row_panel(alt: bool) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = SpaceUI.COL_SURFACE_HI if alt else SpaceUI.COL_SURFACE
	sb.border_color = SpaceUI.COL_BORDER
	sb.border_width_bottom = 1
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	p.add_theme_stylebox_override("panel", sb)
	return p


static func build_market(list: VBoxContainer, is_docked: bool, on_changed: Callable) -> void:
	var sys := GameState.current_system
	var day := GameState.market_day
	var neighbors := StarSystems.links(sys)

	# System market header + pilot rank
	var hdr := SpaceUI.make_label(14, SpaceUI.COL_AMBER_HI, true)
	hdr.text = "%s // %s  ·  %s  ·  DAY %d  ·  RANK: %s" % [
		StarSystems.system_label(sys).to_upper(),
		GameState.station_name.to_upper(),
		Economy.summary(sys),
		day,
		GameState.pilot_rank(),
	]
	list.add_child(hdr)

	var rumor := Economy.market_rumor(sys, day)
	if not rumor.is_empty():
		var r_col := SpaceUI.COL_AMBER_HI if String(rumor["kind"]) == "SURGE" else SpaceUI.COL_GREEN
		var r_lbl := SpaceUI.make_label(12, r_col, false)
		r_lbl.text = "Market Wire: %s" % String(rumor["headline"])
		list.add_child(r_lbl)

	if not is_docked:
		var warn := SpaceUI.make_label(12, SpaceUI.COL_CORAL, true)
		warn.text = "IN-FLIGHT MANIFEST ONLY — DOCK AT A STATION TO BUY, SELL, OR BANK MATERIALS"
		list.add_child(warn)
	elif last_feedback != "":
		var fb := SpaceUI.make_label(12, last_feedback_color, true)
		fb.text = last_feedback
		list.add_child(fb)

	# X4-style Column Header Strip
	var col_hdr := HBoxContainer.new()
	col_hdr.add_theme_constant_override("separation", 8)
	var h_tag := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	h_tag.custom_minimum_size = Vector2(72, 0)
	h_tag.text = "STATUS"
	col_hdr.add_child(h_tag)
	var h_name := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	h_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h_name.text = "COMMODITY / ROUTE INTEL"
	col_hdr.add_child(h_name)
	var h_price := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	h_price.custom_minimum_size = Vector2(96, 0)
	h_price.text = "BUY / SELL"
	col_hdr.add_child(h_price)
	var h_stk := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	h_stk.custom_minimum_size = Vector2(86, 0)
	h_stk.text = "STOCK / HOLD"
	col_hdr.add_child(h_stk)
	var h_act := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
	h_act.custom_minimum_size = Vector2(280, 0)
	h_act.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h_act.text = "TRADE ACTIONS"
	col_hdr.add_child(h_act)
	list.add_child(col_hdr)

	var row_idx := 0
	for item in Economy.COMMODITIES:
		var buy := GameState.buy_price(item)
		var sell := GameState.sell_price(item)
		var held := int(GameState.cargo.get(item, 0))
		var stock := GameState.available_stock(item)
		var illegal := Economy.is_illegal(sys, item)
		var tag := Economy.demand_tag(sys, item)
		var is_raw := Economy.is_raw_material(item)

		var row_panel := _make_row_panel(row_idx % 2 == 1)
		row_idx += 1
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row_panel.add_child(row)

		# Demand / Export / Illegal tag badge
		var tag_text := String(tag["short"])
		var tag_col := SpaceUI.COL_BORDER_HI
		var tag_fg := SpaceUI.COL_TEXT
		if illegal:
			tag_text = "ILLEGAL"
			tag_col = SpaceUI.COL_RED
			tag_fg = SpaceUI.COL_INK
		elif int(tag["kind"]) < 0:
			tag_col = SpaceUI.COL_GREEN
			tag_fg = SpaceUI.COL_INK
		elif int(tag["kind"]) > 0:
			tag_col = SpaceUI.COL_AMBER
			tag_fg = SpaceUI.COL_INK
		var badge := SpaceUI.make_badge(tag_text, tag_col, tag_fg, 10, 6, 2)
		badge.custom_minimum_size = Vector2(72, 0)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(badge)

		# Commodity Name + P/L or Best-Neighbor Route Hint
		var name_col := VBoxContainer.new()
		name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_col.add_theme_constant_override("separation", 1)
		var raw_mark := " [RAW]" if is_raw else ""
		var name_lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT, false)
		name_lbl.text = "%s%s" % [String(item), raw_mark]
		name_col.add_child(name_lbl)

		var sub_text := ""
		var sub_col := SpaceUI.COL_TEXT_DIM
		if held > 0:
			var avg := GameState.avg_cost(item)
			var delta := sell - avg
			var sign_s := "+" if delta >= 0 else ""
			if avg == 0:
				sub_text = "Mined (+%d CR/T)" % sell
				sub_col = SpaceUI.COL_GREEN
			else:
				sub_text = "Avg %d CR (%s%d/T)" % [avg, sign_s, delta]
				sub_col = SpaceUI.COL_GREEN if delta > 0 else (SpaceUI.COL_CORAL if delta < 0 else SpaceUI.COL_TEXT_DIM)
		elif stock > 0 and not illegal:
			var hint := Economy.best_sell_destination(sys, item, day, neighbors)
			if not hint.is_empty() and int(hint["profit"]) >= 8:
				var risk := " [CONTRABAND]" if bool(hint.get("illegal_there", false)) else ""
				sub_text = "Best route: %s (+%d/T)%s" % [String(hint["label"]), int(hint["profit"]), risk]
				sub_col = SpaceUI.COL_CYAN_HI if risk.is_empty() else SpaceUI.COL_CORAL
		if not sub_text.is_empty():
			var sub_lbl := SpaceUI.make_label(11, sub_col, false)
			sub_lbl.text = sub_text
			name_col.add_child(sub_lbl)
		row.add_child(name_col)

		# Buy / Sell Price Column
		var price_lbl := SpaceUI.make_label(13, SpaceUI.COL_AMBER_HI, false)
		price_lbl.custom_minimum_size = Vector2(96, 0)
		price_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		price_lbl.text = "%d / %d CR" % [buy, sell]
		row.add_child(price_lbl)

		# Stock / Held Column
		var stock_str := "BANNED" if illegal else ("%dT" % stock if stock > 0 else "OUT")
		var stk_lbl := SpaceUI.make_label(12, SpaceUI.COL_RED if illegal else SpaceUI.COL_TEXT, false)
		stk_lbl.custom_minimum_size = Vector2(86, 0)
		stk_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		stk_lbl.text = "%s  [%dT]" % [stock_str, held]
		row.add_child(stk_lbl)

		var can_buy := is_docked and not illegal and stock > 0 and GameState.credits >= buy and GameState.free_cargo() > 0
		var can_sell := is_docked and held > 0

		var acts := HBoxContainer.new()
		acts.custom_minimum_size = Vector2(280, 0)
		acts.alignment = BoxContainer.ALIGNMENT_END
		acts.add_theme_constant_override("separation", 4)
		acts.size_flags_vertical = Control.SIZE_SHRINK_CENTER

		# +1 BUY
		var b1 := Button.new()
		b1.text = "+1"
		b1.disabled = not can_buy
		SpaceUI.style_button(b1, SpaceUI.COL_GREEN)
		b1.pressed.connect(func() -> void:
			var n := GameState.buy_cargo(item, 1)
			if n > 0:
				last_feedback = "BOUGHT %dT %s FOR %d CR" % [n, String(item).to_upper(), n * buy]
				last_feedback_color = SpaceUI.COL_GREEN
				Sfx.ui("select")
				on_changed.call()
		)
		acts.add_child(b1)

		# +5 BUY
		var b5 := Button.new()
		b5.text = "+5"
		b5.disabled = not can_buy
		SpaceUI.style_button(b5, SpaceUI.COL_GREEN)
		b5.pressed.connect(func() -> void:
			var n := GameState.buy_cargo(item, 5)
			if n > 0:
				last_feedback = "BOUGHT %dT %s FOR %d CR" % [n, String(item).to_upper(), n * buy]
				last_feedback_color = SpaceUI.COL_GREEN
				Sfx.ui("select")
				on_changed.call()
		)
		acts.add_child(b5)

		# MAX BUY
		var bmax := Button.new()
		bmax.text = "MAX"
		bmax.disabled = not can_buy
		SpaceUI.style_button(bmax, SpaceUI.COL_CYAN)
		bmax.pressed.connect(func() -> void:
			var n := GameState.buy_cargo(item, GameState.free_cargo())
			if n > 0:
				last_feedback = "BOUGHT %dT %s FOR %d CR" % [n, String(item).to_upper(), n * buy]
				last_feedback_color = SpaceUI.COL_CYAN_HI
				Sfx.ui("select")
				on_changed.call()
		)
		acts.add_child(bmax)

		# -1 SELL
		var s1 := Button.new()
		s1.text = "-1"
		s1.disabled = not can_sell
		SpaceUI.style_button(s1, SpaceUI.COL_CORAL)
		s1.pressed.connect(func() -> void:
			var res := GameState.sell_cargo(item, 1)
			if int(res["qty"]) > 0:
				var p := int(res["profit"])
				var ps := ("+%d" % p) if p >= 0 else str(p)
				last_feedback = "SOLD %dT %s FOR %d CR (NET %s CR)" % [int(res["qty"]), String(item).to_upper(), int(res["revenue"]), ps]
				last_feedback_color = SpaceUI.COL_GREEN if p >= 0 else SpaceUI.COL_CORAL
				Sfx.ui("chime")
				on_changed.call()
		)
		acts.add_child(s1)

		# SELL ALL
		var sall := Button.new()
		sall.text = "ALL"
		sall.disabled = not can_sell
		SpaceUI.style_button(sall, SpaceUI.COL_AMBER)
		sall.pressed.connect(func() -> void:
			var res := GameState.sell_cargo(item, held)
			if int(res["qty"]) > 0:
				var p := int(res["profit"])
				var ps := ("+%d" % p) if p >= 0 else str(p)
				last_feedback = "SOLD %dT %s FOR %d CR (NET %s CR)" % [int(res["qty"]), String(item).to_upper(), int(res["revenue"]), ps]
				last_feedback_color = SpaceUI.COL_GREEN if p >= 0 else SpaceUI.COL_CORAL
				Sfx.ui("chime")
				on_changed.call()
		)
		acts.add_child(sall)

		row.add_child(acts)
		list.add_child(row_panel)


static func build_contracts(list: VBoxContainer, on_changed: Callable) -> void:
	var sys := GameState.current_system
	var day := GameState.market_day

	var stats_lbl := SpaceUI.make_label(12, SpaceUI.COL_CYAN_HI, true)
	stats_lbl.text = "ACTIVE CONTRACTS: %d   |   BERTHS: %d/%d   |   COMPLETED: %d   |   SYSTEM: %s" % [
		GameState.active_contracts.size(),
		GameState.used_berths(),
		GameState.passenger_berths(),
		GameState.completed_contracts,
		StarSystems.system_label(sys).to_upper(),
	]
	list.add_child(stats_lbl)

	if last_feedback != "":
		var fb := SpaceUI.make_label(12, last_feedback_color, true)
		fb.text = last_feedback
		list.add_child(fb)

	# 1. Active Contracts section (with TURN IN buttons when eligible)
	if not GameState.active_contracts.is_empty():
		var act_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER_HI, true)
		act_hdr.text = "ACTIVE CONTRACTS"
		list.add_child(act_hdr)

		var a_idx := 0
		for c in GameState.active_contracts.duplicate():
			var cid := String(c.get("id", ""))
			var ready := GameState.can_turn_in_contract(c)
			var progress := _contract_progress_text(c)
			var orig_sys := String(c.get("origin_system", sys))
			var contact_info := NpcPortrait.profile_for_contract(c, orig_sys)

			var row_panel := _make_row_panel(a_idx % 2 == 1)
			a_idx += 1
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			row_panel.add_child(row)

			var portrait := NpcPortrait.new()
			portrait.custom_minimum_size = Vector2(46, 46)
			portrait.set_profile(contact_info["profile"] as Dictionary, String(contact_info["faction"]))
			portrait.set_expression("pleased" if ready else "neutral")
			row.add_child(portrait)

			var info_col := VBoxContainer.new()
			info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info_col.add_theme_constant_override("separation", 2)

			var lbl := SpaceUI.make_label(13, SpaceUI.COL_GREEN if ready else SpaceUI.COL_TEXT, false)
			lbl.text = "%s  (+%d CR)  [%s]" % [String(c.get("title", "")), int(c.get("reward", 0)), progress]
			info_col.add_child(lbl)

			var sub := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
			sub.text = "%s  ·  %s" % [String(contact_info["contact_name"]).to_upper(), String(c.get("client", "PORT AUTHORITY")).to_upper()]
			info_col.add_child(sub)
			row.add_child(info_col)

			if ready:
				var turn_btn := Button.new()
				turn_btn.text = "TURN IN"
				turn_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				SpaceUI.style_button(turn_btn, SpaceUI.COL_GREEN)
				turn_btn.pressed.connect(func() -> void:
					var pay := GameState.turn_in_contract(cid)
					if pay > 0:
						last_feedback = "CONTRACT COMPLETE! PAID +%d CR" % pay
						last_feedback_color = SpaceUI.COL_GREEN
						Sfx.ui("chime")
						on_changed.call()
				)
				row.add_child(turn_btn)

			var drop_btn := Button.new()
			drop_btn.text = "DROP"
			drop_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			SpaceUI.style_button(drop_btn, SpaceUI.COL_BORDER_HI)
			drop_btn.pressed.connect(func() -> void:
				GameState.abandon_contract(cid)
				last_feedback = "CONTRACT ABANDONED"
				last_feedback_color = SpaceUI.COL_CORAL
				on_changed.call()
			)
			row.add_child(drop_btn)
			list.add_child(row_panel)

	# 1b. Boarded Berth Passengers (with DISEMBARK buttons at destination)
	if not GameState.active_passengers.is_empty():
		var pax_act_hdr := SpaceUI.make_label(12, SpaceUI.COL_GREEN, true)
		pax_act_hdr.text = "\nBOARDED PASSENGERS (%d/%d BERTHS OCCUPIED)" % [GameState.used_berths(), GameState.passenger_berths()]
		list.add_child(pax_act_hdr)
		var pa_idx := 0
		for p in GameState.active_passengers.duplicate():
			var pid := String(p.get("id", ""))
			var ready := GameState.can_disembark_passenger(p)
			var dest := StarSystems.system_label(String(p.get("dest_system", "")))
			var row_panel := _make_row_panel(pa_idx % 2 == 1)
			pa_idx += 1
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			row_panel.add_child(row)

			var tier := String(p.get("tier", "MIDDLE"))
			var badge := SpaceUI.make_badge("%s · %dB" % [tier, int(p.get("berths", 1))], SpaceUI.COL_GREEN if ready else SpaceUI.COL_CYAN, SpaceUI.COL_INK, 10, 6, 2)
			badge.custom_minimum_size = Vector2(78, 0)
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(badge)

			var info_col := VBoxContainer.new()
			info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var lbl := SpaceUI.make_label(13, SpaceUI.COL_GREEN if ready else SpaceUI.COL_TEXT, false)
			lbl.text = "%s  (+%d CR)  [%s]" % [String(p.get("title", "")), int(p.get("reward", 0)), "ARRIVED" if ready else "DEST: %s" % dest.to_upper()]
			info_col.add_child(lbl)
			row.add_child(info_col)

			if ready:
				var dis_btn := Button.new()
				dis_btn.text = "DISEMBARK"
				dis_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				SpaceUI.style_button(dis_btn, SpaceUI.COL_GREEN, true)
				dis_btn.pressed.connect(func() -> void:
					var pay := GameState.disembark_passenger(pid)
					if pay > 0:
						last_feedback = "PASSENGER DISEMBARKED! FARE PAID +%d CR" % pay
						last_feedback_color = SpaceUI.COL_GREEN
						Sfx.ui("chime")
						on_changed.call()
				)
				row.add_child(dis_btn)
			list.add_child(row_panel)

	var neighbors := StarSystems.links(sys)

	# 2. Patron Board (SWN / Traveller World-Tag Contracts)
	var patrons := Economy.generate_patron_jobs(sys, day, neighbors)
	if not patrons.is_empty():
		var pat_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER_HI, true)
		pat_hdr.text = "\nPATRON BOARD — WORLD TAG CONTRACTS (%s)" % StarSystems.system_label(sys).to_upper()
		list.add_child(pat_hdr)
		var p_idx := 0
		for pc in patrons:
			var pcid := String(pc.get("id", ""))
			var accepted := GameState.has_contract(pcid)
			var contact_info := NpcPortrait.profile_for_contract(pc, sys)
			var row_panel := _make_row_panel(p_idx % 2 == 1)
			p_idx += 1
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			row_panel.add_child(row)

			var portrait := NpcPortrait.new()
			portrait.custom_minimum_size = Vector2(54, 54)
			portrait.set_profile(contact_info["profile"] as Dictionary, String(contact_info["faction"]))
			portrait.set_expression("neutral")
			row.add_child(portrait)

			var badge := SpaceUI.make_badge("PATRON", SpaceUI.COL_AMBER_HI, SpaceUI.COL_INK, 10, 6, 2)
			badge.custom_minimum_size = Vector2(78, 0)
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(badge)

			var info_col := VBoxContainer.new()
			info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info_col.add_theme_constant_override("separation", 2)
			var lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT, false)
			lbl.text = "%s  (%d CR)" % [String(pc.get("title", "")), int(pc.get("reward", 0))]
			info_col.add_child(lbl)
			var brief_lbl := SpaceUI.make_label(11, SpaceUI.COL_SILVER, false)
			brief_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			brief_lbl.text = "\"%s\" — %s" % [String(pc.get("brief", "")), String(pc.get("client", ""))]
			info_col.add_child(brief_lbl)
			row.add_child(info_col)

			var btn := Button.new()
			btn.text = "ACCEPTED" if accepted else "ACCEPT"
			btn.disabled = accepted
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			SpaceUI.style_button(btn, SpaceUI.COL_AMBER, not accepted)
			btn.pressed.connect(func() -> void:
				if GameState.accept_contract(pc):
					last_feedback = "PATRON CONTRACT ACCEPTED: %s" % String(pc.get("title", ""))
					last_feedback_color = SpaceUI.COL_CYAN_HI
					Sfx.ui("select")
					on_changed.call()
			)
			row.add_child(btn)
			list.add_child(row_panel)

	# 3. Traveller Passenger Berths
	var pax_board := Economy.generate_passengers(sys, day, neighbors)
	if not pax_board.is_empty():
		var pax_hdr := SpaceUI.make_label(12, SpaceUI.COL_CYAN_HI, true)
		pax_hdr.text = "\nPASSENGER BERTHS (%d FREE / %d TOTAL ON HULL)" % [GameState.free_berths(), GameState.passenger_berths()]
		list.add_child(pax_hdr)
		var px_idx := 0
		for px in pax_board:
			var pxid := String(px.get("id", ""))
			var boarded := GameState.has_passenger(pxid)
			var need_b := maxi(1, int(px.get("berths", 1)))
			var can_board := (not boarded) and GameState.free_berths() >= need_b
			var row_panel := _make_row_panel(px_idx % 2 == 1)
			px_idx += 1
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			row_panel.add_child(row)

			var tier := String(px.get("tier", "MIDDLE"))
			var tcol := SpaceUI.COL_AMBER_HI if tier == "HIGH" else (SpaceUI.COL_CYAN if tier == "MIDDLE" else SpaceUI.COL_SILVER)
			var badge := SpaceUI.make_badge("%s · %dB" % [tier, need_b], tcol, SpaceUI.COL_INK, 10, 6, 2)
			badge.custom_minimum_size = Vector2(78, 0)
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(badge)

			var info_col := VBoxContainer.new()
			info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT, false)
			lbl.text = "%s  (%d CR)" % [String(px.get("title", "")), int(px.get("reward", 0))]
			info_col.add_child(lbl)
			row.add_child(info_col)

			var btn := Button.new()
			btn.text = "ABOARD" if boarded else ("BOARD" if can_board else "NO BERTH")
			btn.disabled = not can_board
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			SpaceUI.style_button(btn, SpaceUI.COL_CYAN, can_board)
			btn.pressed.connect(func() -> void:
				if GameState.board_passenger(px):
					last_feedback = "BOARDED: %s (%d BERTH)" % [String(px.get("passenger_name", "")), need_b]
					last_feedback_color = SpaceUI.COL_GREEN
					Sfx.ui("select")
					on_changed.call()
			)
			row.add_child(btn)
			list.add_child(row_panel)

	# 4. Local BBS Available Contracts
	var avail_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER, true)
	avail_hdr.text = "\nLOCAL BBS POSTINGS (%s // DAY %d)" % [GameState.station_name.to_upper(), day]
	list.add_child(avail_hdr)

	var board := Economy.generate_contracts(sys, day, neighbors, true)
	var b_idx := 0
	for c in board:
		var cid := String(c.get("id", ""))
		var accepted := GameState.has_contract(cid)
		var kind := String(c.get("kind", "")).to_upper()
		var contact_info := NpcPortrait.profile_for_contract(c, sys)

		var row_panel := _make_row_panel(b_idx % 2 == 1)
		b_idx += 1
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_panel.add_child(row)

		var portrait := NpcPortrait.new()
		portrait.custom_minimum_size = Vector2(54, 54)
		portrait.set_profile(contact_info["profile"] as Dictionary, String(contact_info["faction"]))
		portrait.set_expression("stern" if (kind == "PATROL" or kind == "SMUGGLE") else "neutral")
		row.add_child(portrait)

		var badge_col := SpaceUI.COL_CYAN
		match kind:
			"DELIVERY":
				badge_col = SpaceUI.COL_AMBER
			"PATROL", "SMUGGLE":
				badge_col = SpaceUI.COL_RED
			"VIP", "COURIER":
				badge_col = SpaceUI.COL_GREEN
		var badge := SpaceUI.make_badge(kind, badge_col, SpaceUI.COL_INK, 10, 6, 2)
		badge.custom_minimum_size = Vector2(78, 0)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(badge)

		var info_col := VBoxContainer.new()
		info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.add_theme_constant_override("separation", 2)

		var lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT, false)
		lbl.text = "%s  (%d CR)" % [String(c.get("title", "")), int(c.get("reward", 0))]
		info_col.add_child(lbl)

		var rep_tag := ""
		var rep_gain := int(c.get("rep_reward", 0))
		if rep_gain > 0:
			rep_tag = "  ·  +%d %s" % [rep_gain, String(c.get("faction", "TERRAN"))]
		var sub := SpaceUI.make_label(11, SpaceUI.COL_TEXT_DIM, true)
		sub.text = "CONTACT: %s  //  %s%s" % [String(contact_info["contact_name"]).to_upper(), String(c.get("client", "PORT AUTHORITY")).to_upper(), rep_tag]
		info_col.add_child(sub)
		row.add_child(info_col)

		var btn := Button.new()
		btn.text = "ACCEPTED" if accepted else "ACCEPT"
		btn.disabled = accepted
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		SpaceUI.style_button(btn, SpaceUI.COL_AMBER, not accepted)
		btn.pressed.connect(func() -> void:
			if GameState.accept_contract(c):
				last_feedback = "ACCEPTED: %s" % String(c.get("title", ""))
				last_feedback_color = SpaceUI.COL_CYAN_HI
				Sfx.ui("select")
				on_changed.call()
		)
		row.add_child(btn)
		list.add_child(row_panel)


## Shared System Intel, Newsfeed & Pilot Dossier view.
static func build_system_intel(list: VBoxContainer) -> void:
	var sys := GameState.current_system
	var day := GameState.market_day
	var d := SystemLore.dossier(sys)
	var neighbors := StarSystems.links(sys)

	var hdr := SpaceUI.make_label(15, SpaceUI.COL_AMBER_HI, true)
	hdr.text = "%s // %s" % [String(d["label"]).to_upper(), String(d["station_name"]).to_upper()]
	list.add_child(hdr)

	var stats := SpaceUI.make_label(12, SpaceUI.COL_CYAN_HI, true)
	stats.text = "%s  ·  %s  ·  TECH LEVEL %d  ·  POP %s  ·  GDP %s" % [
		String(d["economy"]).to_upper(),
		String(d["government"]).to_upper(),
		int(d["tech_level"]),
		String(d["population"]).to_upper(),
		String(d["gdp"]).to_upper(),
	]
	list.add_child(stats)

	var wc: Dictionary = d.get("world_card", SystemLore.world_card(sys))
	var wc_lbl := SpaceUI.make_label(12, SpaceUI.COL_AMBER_HI, true)
	var tag_names: PackedStringArray = []
	for td in wc.get("tags", []):
		tag_names.append(String((td as Dictionary).get("name", "")).to_upper())
	wc_lbl.text = "WORLD CARD: %s  ·  TAGS: %s" % [String(wc.get("uwp_line", "")), ", ".join(tag_names)]
	list.add_child(wc_lbl)

	var blurb_lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT, false)
	blurb_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb_lbl.text = String(d["blurb"])
	list.add_child(blurb_lbl)

	var illegal: Array = d["illegal_goods"]
	var law_lbl := SpaceUI.make_label(12, SpaceUI.COL_RED if not illegal.is_empty() else SpaceUI.COL_GREEN, true)
	if illegal.is_empty():
		law_lbl.text = "CUSTOMS: OPEN MANIFEST (NO PROHIBITED GOODS)"
	else:
		law_lbl.text = "CUSTOMS (%s SCANS) — PROHIBITED: %s" % [String(d["scan_risk"]), ", ".join(illegal).to_upper()]
	list.add_child(law_lbl)

	# Routes out of here, with the danger of each destination (pirates by government)
	var risk_parts: Array[String] = []
	for nb in neighbors:
		risk_parts.append("%s %s" % [StarSystems.system_label(String(nb)).to_upper(), SystemLore.pirate_risk_label(String(nb))])
	if not risk_parts.is_empty():
		var risk_lbl := SpaceUI.make_label(12, SpaceUI.COL_CORAL, true)
		risk_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		risk_lbl.text = "PIRATE RISK NEXT DOOR:  " + "  ·  ".join(risk_parts)
		list.add_child(risk_lbl)

	# Live News & Market Rumors
	var news_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER, true)
	news_hdr.text = "\nSUBSPACE NEWSWIRE (DAY %d)" % day
	list.add_child(news_hdr)
	for line in SystemLore.news_feed(sys, day, neighbors):
		var nl := SpaceUI.make_label(12, SpaceUI.COL_SILVER, false)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.text = "• " + line
		list.add_child(nl)

	# Pilot Rank & Faction Standings
	var rep_hdr := SpaceUI.make_label(12, SpaceUI.COL_AMBER_HI, true)
	rep_hdr.text = "\nPILOT RANK: %s  (KILLS %d · CONTRACTS %d · TRADE PROFIT %d CR)" % [
		GameState.pilot_rank(),
		GameState.kills,
		GameState.completed_contracts,
		GameState.trade_profit_total,
	]
	list.add_child(rep_hdr)

	var standings_parts: Array[String] = []
	for fid in ["TERRAN", "ERANI", "CRIMSON", "FREEPORT"]:
		var val := int(GameState.faction_rep.get(fid, 0))
		var sign_s := "+" if val >= 0 else ""
		standings_parts.append("%s: %s (%s%d)" % [fid, GameState.faction_standing_label(fid), sign_s, val])
	var rep_lbl := SpaceUI.make_label(12, SpaceUI.COL_TEXT, true)
	rep_lbl.text = "  |  ".join(standings_parts)
	list.add_child(rep_lbl)


static func _contract_progress_text(c: Dictionary) -> String:
	var kind := String(c.get("kind", ""))
	if kind == "mining" or kind == "delivery" or kind == "smuggle":
		var item := String(c.get("item", ""))
		var qty := int(c.get("qty", 0))
		var held := int(GameState.cargo.get(item, 0))
		var dest := String(c.get("dest_system", ""))
		if held >= qty and (dest == "" or dest == GameState.current_system):
			return "READY!"
		if held >= qty:
			return "DELIVER -> %s" % StarSystems.system_label(dest).to_upper()
		return "%d/%dT %s" % [held, qty, item.to_upper()]
	if kind == "courier" or kind == "vip":
		var dest := String(c.get("dest_system", ""))
		if dest == GameState.current_system:
			return "READY!"
		return "TRAVEL -> %s" % StarSystems.system_label(dest).to_upper()
	if kind == "patrol":
		var need := int(c.get("kills_needed", 0))
		var done := maxi(0, GameState.kills - int(c.get("kills_start", 0)))
		return "READY!" if done >= need else "%d/%d KILLS" % [done, need]
	return "ACTIVE"


## Outfitter: the module outfitter (OutfitterUI). on_changed runs after a purchase and on page changes.
static func build_outfitter(list: VBoxContainer, on_changed: Callable) -> void:
	OutfitterUI.build(list, on_changed, on_changed)


const FUEL_CR_PER_T := 100  # the stock 2T tank fills for 200 CR, as before modules
const PROBE_CR := 150

## Repair, recharge and refuel at station prices.
static func build_services(list: VBoxContainer, on_changed: Callable) -> void:
	var hull_cost := (GameState.hull_max - GameState.hull_hp) * 4
	var hull_btn := Button.new()
	hull_btn.text = "REPAIR HULL TO 100%%  (%d CR)" % hull_cost
	hull_btn.disabled = GameState.hull_hp >= GameState.hull_max or GameState.credits < hull_cost
	SpaceUI.style_button(hull_btn, SpaceUI.COL_CORAL)
	hull_btn.pressed.connect(func() -> void:
		GameState.credits -= hull_cost
		GameState.hull_hp = GameState.hull_max
		on_changed.call()
	)
	list.add_child(hull_btn)

	var shield_cost := (GameState.shield_max - GameState.shield_hp) * 2
	var shield_btn := Button.new()
	shield_btn.text = "RECHARGE SHIELDS TO 100%%  (%d CR)" % shield_cost
	shield_btn.disabled = GameState.shield_hp >= GameState.shield_max or GameState.credits < shield_cost
	SpaceUI.style_button(shield_btn, SpaceUI.COL_CYAN)
	shield_btn.pressed.connect(func() -> void:
		GameState.credits -= shield_cost
		GameState.shield_hp = GameState.shield_max
		on_changed.call()
	)
	list.add_child(shield_btn)

	var fuel_cost := ceili(float(100 - GameState.fuel_pct) / 100.0 * GameState.fuel_capacity_t() * FUEL_CR_PER_T)
	var fuel_btn := Button.new()
	fuel_btn.text = "REFUEL %.1fT TO FULL  (%d CR)" % [float(100 - GameState.fuel_pct) / 100.0 * GameState.fuel_capacity_t(), fuel_cost]
	fuel_btn.disabled = GameState.fuel_pct >= 100 or GameState.credits < fuel_cost
	SpaceUI.style_button(fuel_btn, SpaceUI.COL_AMBER)
	fuel_btn.pressed.connect(func() -> void:
		GameState.credits -= fuel_cost
		GameState.fuel_pct = 100
		on_changed.call()
	)
	list.add_child(fuel_btn)

	var cap := int(GameState.ship_stats()["probe_cap"])
	if cap > 0:
		var need := cap - GameState.probes
		var probe_cost := need * PROBE_CR
		var probe_btn := Button.new()
		probe_btn.text = "RESTOCK SURVEY PROBES %d/%d  (%d CR)" % [GameState.probes, cap, probe_cost]
		probe_btn.disabled = need <= 0 or GameState.credits < probe_cost
		SpaceUI.style_button(probe_btn, SpaceUI.COL_GREEN)
		probe_btn.pressed.connect(func() -> void:
			GameState.credits -= probe_cost
			GameState.probes = cap
			on_changed.call()
		)
		list.add_child(probe_btn)

	var cart_count := GameState.unsold_cartographics.size()
	if cart_count > 0:
		var cart_val := Exploration.total_unsold_value(GameState.unsold_cartographics)
		var cart_btn := Button.new()
		cart_btn.text = "UNIVERSAL CARTOGRAPHICS: SELL %d SURVEY(S)  (+%s CR)" % [cart_count, SpaceUI.format_int(cart_val)]
		SpaceUI.style_button(cart_btn, SpaceUI.COL_AMBER, true)
		cart_btn.pressed.connect(func() -> void:
			var res := GameState.sell_cartographics()
			if int(res["payout"]) > 0:
				last_feedback = "CARTOGRAPHICS SOLD: %d RECORDS (+%s CR)" % [int(res["count"]), SpaceUI.format_int(int(res["payout"]))]
				last_feedback_color = SpaceUI.COL_GREEN
				Sfx.ui("chime")
				on_changed.call()
		)
		list.add_child(cart_btn)

	var total_owed := GameState.total_fines()
	if total_owed > 0:
		var fine_btn := Button.new()
		fine_btn.text = "PAY OUTSTANDING FINES  (%s CR)" % SpaceUI.format_int(total_owed)
		fine_btn.disabled = GameState.credits < total_owed
		SpaceUI.style_button(fine_btn, SpaceUI.COL_RED, true)
		fine_btn.pressed.connect(func() -> void:
			var paid := GameState.pay_fines()
			if paid > 0:
				last_feedback = "ALL FINES CLEARED (%s CR PAID)" % SpaceUI.format_int(paid)
				last_feedback_color = SpaceUI.COL_GREEN
				Sfx.ui("chime")
				on_changed.call()
		)
		list.add_child(fine_btn)

	var rearm_cost := GameState.restock_cost()
	if rearm_cost > 0:
		var rearm_btn := Button.new()
		rearm_btn.text = "REARM WEAPONS & COUNTERMEASURES  (%s CR)" % SpaceUI.format_int(rearm_cost)
		rearm_btn.disabled = GameState.credits < rearm_cost
		SpaceUI.style_button(rearm_btn, SpaceUI.COL_AMBER)
		rearm_btn.pressed.connect(func() -> void:
			var cost := GameState.restock_cost()
			if cost > 0 and GameState.credits >= cost:
				GameState.credits -= cost
				GameState.restock_ammo()
				last_feedback = "ALL ORDNANCE & COUNTERMEASURES REARMED (-%s CR)" % SpaceUI.format_int(cost)
				last_feedback_color = SpaceUI.COL_GREEN
				Sfx.ui("chime")
				on_changed.call()
		)
		list.add_child(rearm_btn)

	# Traveller Crew & Hull Operating Upkeep Cycle
	var uk := GameState.cycle_upkeep_breakdown()
	var uk_info := SpaceUI.make_label(12, SpaceUI.COL_TEXT_DIM, true)
	uk_info.text = "\nOPERATING UPKEEP: %s CR / %d JUMPS (HULL %d CR + %d CREW × %d CR)  ·  NEXT DUE IN %d JUMPS" % [
		SpaceUI.format_int(int(uk["cycle_total"])),
		GameState.UPKEEP_CYCLE_DAYS,
		int(uk["hull_cost"]),
		int(uk["crew_count"]),
		GameState.UPKEEP_PER_CREW,
		int(uk["days_until_due"]),
	]
	list.add_child(uk_info)
	if int(uk["overdue"]) > 0:
		var uk_btn := Button.new()
		uk_btn.text = "PAY CREW & HULL UPKEEP DUE  (%s CR)" % SpaceUI.format_int(int(uk["overdue"]))
		uk_btn.disabled = GameState.credits < int(uk["overdue"])
		SpaceUI.style_button(uk_btn, SpaceUI.COL_AMBER_HI, true)
		uk_btn.pressed.connect(func() -> void:
			var paid := GameState.pay_upkeep()
			if paid > 0:
				last_feedback = "CREW & HULL UPKEEP PAID (-%s CR)" % SpaceUI.format_int(paid)
				last_feedback_color = SpaceUI.COL_GREEN
				Sfx.ui("chime")
				on_changed.call()
		)
		list.add_child(uk_btn)


## Pilot rank with progress to the next one, then the installed hardpoints.
static func build_pilot_status(list: VBoxContainer) -> void:
	var rp := GameState.rank_progress()
	var rank_lbl := SpaceUI.make_label(22, SpaceUI.COL_AMBER_HI, true)
	rank_lbl.text = "RANK: %s" % String(rp["rank"])
	list.add_child(rank_lbl)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = float(rp["ratio"])
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	var bg := StyleBoxFlat.new()
	bg.bg_color = SpaceUI.COL_TRACK
	var fill := StyleBoxFlat.new()
	fill.bg_color = SpaceUI.COL_AMBER
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	list.add_child(bar)

	var next_lbl := SpaceUI.make_label(14, SpaceUI.COL_TEXT, true)
	if String(rp["next"]) == "":
		next_lbl.text = "TOP OF THE LADDER"
	else:
		next_lbl.text = "NEXT: %s  —  %d MORE POINTS" % [String(rp["next"]), int(rp["need"]) - int(rp["score"])]
	list.add_child(next_lbl)

	var how := SpaceUI.make_label(12, SpaceUI.COL_TEXT_DIM, false)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	how.text = "Points: 12 per kill · 10 per contract · 1 per 400 CR trade/exploration profit.\nKills %d · Contracts %d · Trade %s CR · Survey %s CR (%d systems)" % [
		GameState.kills, GameState.completed_contracts, SpaceUI.format_int(GameState.trade_profit_total),
		SpaceUI.format_int(GameState.exploration_profit_total), GameState.surveyed_systems.size()]
	list.add_child(how)

	var st := GameState.ship_stats()
	var weapon_names: Array[String] = []
	for w: Dictionary in st["weapons"]:
		weapon_names.append(ShipModules.display_name(String(w["id"])))
	var upg_lbl := SpaceUI.make_label(13, SpaceUI.COL_CYAN_HI)
	upg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	upg_lbl.text = "\n%s  ·  JUMP %.2f LY  ·  BERTHS %d/%d  ·  WEAPONS: %s" % [
		String(ShipHulls.get_hull(String(st["hull"]))["name"]).to_upper(),
		float(st["jump_range_ly"]),
		GameState.used_berths(),
		GameState.passenger_berths(),
		", ".join(weapon_names) if not weapon_names.is_empty() else "NONE",
	]
	list.add_child(upg_lbl)

	if not GameState.hired_crew.is_empty():
		var crew_lbl := SpaceUI.make_label(12, SpaceUI.COL_GREEN, false)
		crew_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		crew_lbl.text = "CREW ABOARD: %s  (Active Nav/Eng/Tac bonuses applied)" % ", ".join(GameState.hired_crew)
		list.add_child(crew_lbl)

	var uk := GameState.cycle_upkeep_breakdown()
	var uk_lbl := SpaceUI.make_label(12, SpaceUI.COL_RED if int(uk["overdue"]) > 0 else SpaceUI.COL_TEXT_DIM, true)
	if int(uk["overdue"]) > 0:
		uk_lbl.text = "UPKEEP OVERDUE: %s CR  (Pay in Station Services · %s CR / %d jumps)" % [
			SpaceUI.format_int(int(uk["overdue"])), SpaceUI.format_int(int(uk["cycle_total"])), GameState.UPKEEP_CYCLE_DAYS]
	else:
		uk_lbl.text = "OPERATING UPKEEP: %s CR / %d jumps  ·  Next due in %d jumps" % [
			SpaceUI.format_int(int(uk["cycle_total"])), GameState.UPKEEP_CYCLE_DAYS, int(uk["days_until_due"])]
	list.add_child(uk_lbl)
