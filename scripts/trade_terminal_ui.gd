class_name TradeTerminalUI
extends RefCounted

## Shared LCARS terminal views for Commodities Markets and BBS Contracts,
## used by both ONeillPromenade and TNGShipInterior so trade UX is identical everywhere.

static var last_feedback: String = ""
static var last_feedback_color: Color = ShibuyaLcarsUI.COL_EMERALD


static func build_market(list: VBoxContainer, is_docked: bool, on_changed: Callable) -> void:
	var sys := GameState.current_system
	var day := GameState.market_day

	# System market header + build materials stash summary
	var hdr := ShibuyaLcarsUI.make_stroked_label(13, ShibuyaLcarsUI.COL_CYAN_LIGHT, 2)
	hdr.text = "%s // %s  ·  %s  ·  DAY %d" % [
		StarSystems.system_label(sys).to_upper(),
		GameState.station_name.to_upper(),
		Economy.summary(sys),
		day,
	]
	list.add_child(hdr)

	var stash_lbl := ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_LAVENDER, true)
	stash_lbl.text = "BUILD STASH:  ALLOYS %dT  ·  SILICATES %dT  ·  CORE CRYSTALS %dT" % [
		int(GameState.build_materials.get("Alloys", 0)),
		int(GameState.build_materials.get("Silicates", 0)),
		int(GameState.build_materials.get("Core Crystals", 0)),
	]
	list.add_child(stash_lbl)

	if not is_docked:
		var warn := ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_PEACH, true)
		warn.text = "IN-FLIGHT MANIFEST ONLY — DOCK AT A STATION TO BUY, SELL, OR BANK MATERIALS"
		list.add_child(warn)
	elif last_feedback != "":
		var fb := ShibuyaLcarsUI.make_label(12, last_feedback_color, true)
		fb.text = last_feedback
		list.add_child(fb)

	for item in Economy.COMMODITIES:
		var buy := GameState.buy_price(item)
		var sell := GameState.sell_price(item)
		var held := int(GameState.cargo.get(item, 0))
		var tag := Economy.demand_tag(sys, item)
		var is_raw := Economy.is_raw_material(item)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		# Demand / Export pill badge
		var tag_col := ShibuyaLcarsUI.COL_ZINC_700
		var tag_fg := ShibuyaLcarsUI.COL_WHITE
		if int(tag["kind"]) < 0:
			tag_col = ShibuyaLcarsUI.COL_EMERALD
			tag_fg = ShibuyaLcarsUI.COL_BLACK
		elif int(tag["kind"]) > 0:
			tag_col = ShibuyaLcarsUI.COL_YELLOW
			tag_fg = ShibuyaLcarsUI.COL_BLACK
		var badge := ShibuyaLcarsUI.make_pill_badge(String(tag["short"]), tag_col, tag_fg, 10)
		badge.custom_minimum_size = Vector2(64, 0)
		row.add_child(badge)

		# Commodity info + P/L if held
		var lbl := ShibuyaLcarsUI.make_stroked_label(13, ShibuyaLcarsUI.COL_WHITE, 2)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var raw_mark := " [RAW]" if is_raw else ""
		var text := "%s%s  B:%d / S:%d CR  [%dT]" % [String(item).to_upper(), raw_mark, buy, sell, held]
		if held > 0:
			var avg := GameState.avg_cost(item)
			var delta := sell - avg
			var sign_s := "+" if delta >= 0 else ""
			if avg == 0:
				text += "  MINED (+%d/T)" % sell
			else:
				text += "  AVG %d (%s%d/T)" % [avg, sign_s, delta]
			if delta > 0:
				lbl.add_theme_color_override("font_color", ShibuyaLcarsUI.COL_EMERALD)
			elif delta < 0:
				lbl.add_theme_color_override("font_color", ShibuyaLcarsUI.COL_PEACH)
		lbl.text = text
		row.add_child(lbl)

		var can_buy := is_docked and GameState.credits >= buy and GameState.free_cargo() > 0
		var can_sell := is_docked and held > 0

		# +1 BUY
		var b1 := Button.new()
		b1.text = "+1"
		b1.disabled = not can_buy
		ShibuyaLcarsUI.style_lcars_button(b1, ShibuyaLcarsUI.COL_EMERALD)
		b1.pressed.connect(func() -> void:
			var n := GameState.buy_cargo(item, 1)
			if n > 0:
				last_feedback = "BOUGHT %dT %s FOR %d CR" % [n, String(item).to_upper(), n * buy]
				last_feedback_color = ShibuyaLcarsUI.COL_EMERALD
				Sfx.ui("select")
				on_changed.call()
		)
		row.add_child(b1)

		# +5 BUY
		var b5 := Button.new()
		b5.text = "+5"
		b5.disabled = not can_buy
		ShibuyaLcarsUI.style_lcars_button(b5, ShibuyaLcarsUI.COL_EMERALD)
		b5.pressed.connect(func() -> void:
			var n := GameState.buy_cargo(item, 5)
			if n > 0:
				last_feedback = "BOUGHT %dT %s FOR %d CR" % [n, String(item).to_upper(), n * buy]
				last_feedback_color = ShibuyaLcarsUI.COL_EMERALD
				Sfx.ui("select")
				on_changed.call()
		)
		row.add_child(b5)

		# MAX BUY
		var bmax := Button.new()
		bmax.text = "MAX"
		bmax.disabled = not can_buy
		ShibuyaLcarsUI.style_lcars_button(bmax, ShibuyaLcarsUI.COL_CYAN)
		bmax.pressed.connect(func() -> void:
			var n := GameState.buy_cargo(item, GameState.free_cargo())
			if n > 0:
				last_feedback = "BOUGHT %dT %s FOR %d CR" % [n, String(item).to_upper(), n * buy]
				last_feedback_color = ShibuyaLcarsUI.COL_CYAN_LIGHT
				Sfx.ui("select")
				on_changed.call()
		)
		row.add_child(bmax)

		# -1 SELL
		var s1 := Button.new()
		s1.text = "-1"
		s1.disabled = not can_sell
		ShibuyaLcarsUI.style_lcars_button(s1, ShibuyaLcarsUI.COL_PEACH)
		s1.pressed.connect(func() -> void:
			var res := GameState.sell_cargo(item, 1)
			if int(res["qty"]) > 0:
				var p := int(res["profit"])
				var ps := ("+%d" % p) if p >= 0 else str(p)
				last_feedback = "SOLD %dT %s FOR %d CR (NET %s CR)" % [int(res["qty"]), String(item).to_upper(), int(res["revenue"]), ps]
				last_feedback_color = ShibuyaLcarsUI.COL_EMERALD if p >= 0 else ShibuyaLcarsUI.COL_PEACH
				Sfx.ui("chime")
				on_changed.call()
		)
		row.add_child(s1)

		# SELL ALL
		var sall := Button.new()
		sall.text = "ALL"
		sall.disabled = not can_sell
		ShibuyaLcarsUI.style_lcars_button(sall, ShibuyaLcarsUI.COL_YELLOW)
		sall.pressed.connect(func() -> void:
			var res := GameState.sell_cargo(item, held)
			if int(res["qty"]) > 0:
				var p := int(res["profit"])
				var ps := ("+%d" % p) if p >= 0 else str(p)
				last_feedback = "SOLD %dT %s FOR %d CR (NET %s CR)" % [int(res["qty"]), String(item).to_upper(), int(res["revenue"]), ps]
				last_feedback_color = ShibuyaLcarsUI.COL_EMERALD if p >= 0 else ShibuyaLcarsUI.COL_PEACH
				Sfx.ui("chime")
				on_changed.call()
		)
		row.add_child(sall)

		# BANK raw material into build_materials stash
		if is_raw:
			var bank_btn := Button.new()
			bank_btn.text = "BANK"
			bank_btn.disabled = not can_sell
			ShibuyaLcarsUI.style_lcars_button(bank_btn, ShibuyaLcarsUI.COL_LAVENDER)
			bank_btn.pressed.connect(func() -> void:
				var n := GameState.bank_material(item, held)
				if n > 0:
					last_feedback = "BANKED %dT %s INTO BUILD STASH (TOTAL: %dT)" % [n, String(item).to_upper(), int(GameState.build_materials[item])]
					last_feedback_color = ShibuyaLcarsUI.COL_LAVENDER
					Sfx.ui("chime")
					on_changed.call()
			)
			row.add_child(bank_btn)

		list.add_child(row)


static func build_contracts(list: VBoxContainer, on_changed: Callable) -> void:
	var sys := GameState.current_system
	var day := GameState.market_day

	var stats_lbl := ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_CYAN_LIGHT, true)
	stats_lbl.text = "ACTIVE CONTRACTS: %d   |   COMPLETED: %d   |   SYSTEM: %s" % [
		GameState.active_contracts.size(),
		GameState.completed_contracts,
		StarSystems.system_label(sys).to_upper(),
	]
	list.add_child(stats_lbl)

	if last_feedback != "":
		var fb := ShibuyaLcarsUI.make_label(12, last_feedback_color, true)
		fb.text = last_feedback
		list.add_child(fb)

	# 1. Active Contracts section (with TURN IN buttons when eligible)
	if not GameState.active_contracts.is_empty():
		var act_hdr := ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_YELLOW, true)
		act_hdr.text = "ACTIVE CONTRACTS:"
		list.add_child(act_hdr)

		for c in GameState.active_contracts.duplicate():
			var cid := String(c.get("id", ""))
			var ready := GameState.can_turn_in_contract(c)
			var progress := _contract_progress_text(c)

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)

			var lbl := ShibuyaLcarsUI.make_stroked_label(13, ShibuyaLcarsUI.COL_EMERALD if ready else ShibuyaLcarsUI.COL_WHITE, 2)
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.text = "%s  (+%d CR)  [%s]" % [String(c.get("title", "")), int(c.get("reward", 0)), progress]
			row.add_child(lbl)

			if ready:
				var turn_btn := Button.new()
				turn_btn.text = "TURN IN"
				ShibuyaLcarsUI.style_lcars_button(turn_btn, ShibuyaLcarsUI.COL_EMERALD)
				turn_btn.pressed.connect(func() -> void:
					var pay := GameState.turn_in_contract(cid)
					if pay > 0:
						last_feedback = "CONTRACT COMPLETE! PAID +%d CR" % pay
						last_feedback_color = ShibuyaLcarsUI.COL_EMERALD
						Sfx.ui("chime")
						on_changed.call()
				)
				row.add_child(turn_btn)

			var drop_btn := Button.new()
			drop_btn.text = "DROP"
			ShibuyaLcarsUI.style_lcars_button(drop_btn, ShibuyaLcarsUI.COL_ZINC_700)
			drop_btn.pressed.connect(func() -> void:
				GameState.abandon_contract(cid)
				last_feedback = "CONTRACT ABANDONED"
				last_feedback_color = ShibuyaLcarsUI.COL_PEACH
				on_changed.call()
			)
			row.add_child(drop_btn)
			list.add_child(row)

	# 2. Local BBS Available Contracts
	var avail_hdr := ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_PINK, true)
	avail_hdr.text = "\nLOCAL BBS POSTINGS (%s // DAY %d):" % [GameState.station_name.to_upper(), day]
	list.add_child(avail_hdr)

	var neighbors := StarSystems.links(sys)
	var board := Economy.generate_contracts(sys, day, neighbors)
	for c in board:
		var cid := String(c.get("id", ""))
		var accepted := GameState.has_contract(cid)
		var kind := String(c.get("kind", "")).to_upper()

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var badge_col := ShibuyaLcarsUI.COL_CYAN if kind == "MINING" else (ShibuyaLcarsUI.COL_YELLOW if kind == "DELIVERY" else ShibuyaLcarsUI.COL_PINK)
		var badge := ShibuyaLcarsUI.make_pill_badge(kind, badge_col, ShibuyaLcarsUI.COL_BLACK, 10)
		badge.custom_minimum_size = Vector2(72, 0)
		row.add_child(badge)

		var lbl := ShibuyaLcarsUI.make_stroked_label(13, ShibuyaLcarsUI.COL_WHITE, 2)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "%s  (%d CR)" % [String(c.get("title", "")), int(c.get("reward", 0))]
		row.add_child(lbl)

		var btn := Button.new()
		btn.text = "ACCEPTED" if accepted else "ACCEPT"
		btn.disabled = accepted
		ShibuyaLcarsUI.style_lcars_button(btn, ShibuyaLcarsUI.COL_PINK)
		btn.pressed.connect(func() -> void:
			if GameState.accept_contract(c):
				last_feedback = "ACCEPTED: %s" % String(c.get("title", ""))
				last_feedback_color = ShibuyaLcarsUI.COL_CYAN_LIGHT
				Sfx.ui("select")
				on_changed.call()
		)
		row.add_child(btn)
		list.add_child(row)


static func _contract_progress_text(c: Dictionary) -> String:
	var kind := String(c.get("kind", ""))
	if kind == "mining" or kind == "delivery":
		var item := String(c.get("item", ""))
		var qty := int(c.get("qty", 0))
		var held := int(GameState.cargo.get(item, 0))
		var dest := String(c.get("dest_system", ""))
		if held >= qty and (dest == "" or dest == GameState.current_system):
			return "READY!"
		if held >= qty:
			return "DELIVER -> %s" % StarSystems.system_label(dest).to_upper()
		return "%d/%dT %s" % [held, qty, item.to_upper()]
	if kind == "patrol":
		var need := int(c.get("kills_needed", 0))
		var done := maxi(0, GameState.kills - int(c.get("kills_start", 0)))
		return "READY!" if done >= need else "%d/%d KILLS" % [done, need]
	return "ACTIVE"
