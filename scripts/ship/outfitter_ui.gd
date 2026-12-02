class_name OutfitterUI
extends RefCounted

## The station outfitter, built for a gamepad first. Page one lists every slot of the ship with what is fitted;
## pressing a slot opens page two, the modules that fit it (sorted by kind, size, grade), each showing what the ship
## becomes with it fitted: jump range, power and the slot's own figure. B (or the BACK button) returns to page one.
## Non-core modules also get a power priority button (1 = last to lose power, 5 = first).
##
## build() is called from StationMenu (and the promenade terminal) into a VBoxContainer that it clears first.
## on_changed rebuilds after a purchase keeping focus; on_nav rebuilds with focus at the top (page changes).

static var selected_slot := ""
static var category := ""   # optional slots: which kind of module page two lists
static var feedback := ""


static func reset() -> void:
	selected_slot = ""
	category = ""
	feedback = ""


## True when B should step back to the slot list instead of closing the station menu.
static func can_go_back() -> bool:
	return selected_slot != ""


static func back() -> void:
	selected_slot = ""
	category = ""


static func build(list: VBoxContainer, on_changed: Callable, on_nav: Callable) -> void:
	_summary(list)
	if feedback != "":
		var fb := SpaceUI.make_label(13, SpaceUI.COL_AMBER_HI, true)
		fb.text = feedback
		list.add_child(fb)
	if selected_slot == "":
		_slot_page(list, on_changed, on_nav)
	else:
		_module_page(list, on_changed, on_nav)


# ------------------------------------------------------------------ summary

static func _summary(list: VBoxContainer) -> void:
	var gs := _gs()
	var st: Dictionary = gs.call("ship_stats")
	var hull := ShipHulls.get_hull(String(st["hull"]))
	list.add_child(SpaceUI.make_section_header("%s  ·  %s" % [String(hull["name"]), String(hull["role"])], SpaceUI.COL_CYAN, 15))
	var over := float(st["power_draw"]) > float(st["power_out"]) * 0.98
	var wells := HBoxContainer.new()
	wells.add_theme_constant_override("separation", 8)
	var items := [
		["MASS", "%.1f T" % float(st["mass"]), SpaceUI.COL_TEXT],
		["POWER", "%.2f / %.2f MW" % [float(st["power_draw"]), float(st["power_out"])], SpaceUI.COL_RED if over else SpaceUI.COL_CYAN],
		["JUMP NOW", "%.2f LY" % float(st["jump_range_ly"]), SpaceUI.COL_AMBER],
		["JUMP MAX", "%.2f LY" % float(st["jump_range_full_ly"]), SpaceUI.COL_TEXT],
		["SHIELD", str(int(st["shield_max"])), SpaceUI.COL_CYAN],
		["HULL", str(int(st["hull_max"])), SpaceUI.COL_TEXT],
	]
	for it in items:
		var w := SpaceUI.make_stat_well(String(it[0]), String(it[1]), it[2], Color(0, 0, 0, 0), 15)
		w.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wells.add_child(w)
	list.add_child(wells)
	var off: Array[String] = []
	var powered: Dictionary = st["powered"]
	for key: String in powered.keys():
		if not bool(powered[key]):
			off.append(_slot_label(String(st["hull"]), key))
	if not off.is_empty():
		var warn := SpaceUI.make_label(13, SpaceUI.COL_RED, true)
		warn.text = "NO POWER: %s  —  fit a bigger power plant or lower their priority" % ", ".join(off)
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(warn)


# ------------------------------------------------------------------ page one: slots

static func _slot_page(list: VBoxContainer, on_changed: Callable, on_nav: Callable) -> void:
	var gs := _gs()
	var lo: Dictionary = gs.call("ship_loadout")
	var st: Dictionary = gs.call("ship_stats")
	var hull_id := String(lo["hull"])
	var last_group := ""
	for s in ShipLoadout.slot_list(hull_id):
		var key := String(s["key"])
		var group := String(s["slot"])
		if group != last_group:
			last_group = group
			list.add_child(SpaceUI.make_section_header({"core": "CORE INTERNALS", "optional": "OPTIONAL INTERNALS", "hardpoint": "HARDPOINTS", "utility": "UTILITY MOUNTS"}[group], SpaceUI.COL_AMBER, 12))
		var mid := String((lo["slots"] as Dictionary).get(key, ""))
		var m := ShipModules.get_module(mid)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var badge := SpaceUI.make_badge(_size_tag(s), SpaceUI.COL_CYAN, SpaceUI.COL_INK, 11)
		badge.custom_minimum_size = Vector2(84, 0)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(badge)
		var on := bool((st["powered"] as Dictionary).get(key, true))
		var lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT if mid != "" else SpaceUI.COL_TEXT_DIM, false)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = ("%s   %s" % [String(m["name"]), describe(mid)]) if mid != "" else "— empty —"
		if mid != "" and not on:
			lbl.text += "   [NO POWER]"
			lbl.add_theme_color_override("font_color", SpaceUI.COL_RED)
		row.add_child(lbl)
		if mid != "" and group != "core" and float(m.get("power", 0.0)) > 0.0:
			var pr := ShipLoadout.priority(lo, key)
			var pbtn := Button.new()
			pbtn.text = "PRIO %d" % pr
			pbtn.custom_minimum_size = Vector2(84, 0)
			SpaceUI.style_button(pbtn, SpaceUI.COL_SILVER)
			pbtn.pressed.connect(func() -> void:
				gs.call("set_slot_priority", key, pr % ShipLoadout.PRIO_MAX + 1)
				feedback = ""
				on_changed.call())
			row.add_child(pbtn)
		var btn := Button.new()
		btn.text = "CHANGE" if mid != "" else "FIT"
		btn.custom_minimum_size = Vector2(110, 0)
		SpaceUI.style_button(btn, SpaceUI.COL_CYAN)
		btn.pressed.connect(func() -> void:
			selected_slot = key
			category = String(m.get("kind", "")) if group == "optional" else ""
			feedback = ""
			on_nav.call())
		row.add_child(btn)
		list.add_child(row)


# ------------------------------------------------------------------ page two: modules for one slot

static func _module_page(list: VBoxContainer, on_changed: Callable, on_nav: Callable) -> void:
	var gs := _gs()
	var lo: Dictionary = gs.call("ship_loadout")
	var hull_id := String(lo["hull"])
	var slot := ShipLoadout.slot_info(hull_id, selected_slot)
	if slot.is_empty():
		back()
		_slot_page(list, on_changed, on_nav)
		return
	var fitted := String((lo["slots"] as Dictionary).get(selected_slot, ""))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	var back_btn := Button.new()
	back_btn.text = "◀ BACK  [B]"
	SpaceUI.style_button(back_btn, SpaceUI.COL_SILVER)
	back_btn.pressed.connect(func() -> void:
		back()
		feedback = ""
		on_nav.call())
	top.add_child(back_btn)
	var title := SpaceUI.make_label(14, SpaceUI.COL_CYAN_HI, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.text = "%s  %s  ·  FITTED: %s" % [_slot_label(hull_id, selected_slot), _size_tag(slot), ShipModules.display_name(fitted) if fitted != "" else "NOTHING"]
	top.add_child(title)
	if fitted != "" and String(slot["slot"]) != "core":
		var rm := Button.new()
		var back_cr := -int(gs.call("fit_cost", selected_slot, ""))
		var why := String(gs.call("fit_problem", selected_slot, ""))
		rm.text = "REMOVE  +%s CR" % SpaceUI.format_int(back_cr) if why == "" else "REMOVE: %s" % why
		rm.disabled = why != ""
		SpaceUI.style_button(rm, SpaceUI.COL_CORAL)
		rm.pressed.connect(func() -> void:
			var r := String(gs.call("fit_module", selected_slot, ""))
			feedback = "REMOVED" if r == "" else r
			on_changed.call())
		top.add_child(rm)
	list.add_child(top)

	var all := ShipLoadout.candidates(hull_id, selected_slot)
	# Optional slots hold many kinds: a row of kind buttons picks which to list
	if String(slot["slot"]) == "optional":
		var kinds: Array[String] = []
		for id in all:
			var k := String(ShipModules.get_module(id)["kind"])
			if not kinds.has(k):
				kinds.append(k)
		if category == "" or not kinds.has(category):
			category = kinds[0] if not kinds.is_empty() else ""
		var krow := HFlowContainer.new()  # wraps, so many kinds never push the window wider
		krow.add_theme_constant_override("h_separation", 6)
		krow.add_theme_constant_override("v_separation", 6)
		for k in kinds:
			var kb := Button.new()
			kb.text = String(ShipModules.OPTIONAL_NAMES[k]).to_upper()
			SpaceUI.style_button(kb, SpaceUI.COL_AMBER if k == category else SpaceUI.COL_BORDER, k == category)
			kb.pressed.connect(func() -> void:
				category = k
				on_changed.call())
			krow.add_child(kb)
		list.add_child(krow)
		var filtered: Array[String] = []
		for id in all:
			if String(ShipModules.get_module(id)["kind"]) == category:
				filtered.append(id)
		all = filtered

	var cur: Dictionary = gs.call("ship_stats")
	var cargo_t := float(int(gs.call("total_cargo")))
	for id in all:
		var m := ShipModules.get_module(id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var here := bool(gs.call("module_available_here", id))
		var tl := SpaceUI.make_badge("TL %d" % int(m["min_tech"]), SpaceUI.COL_CYAN if here else SpaceUI.COL_BORDER, SpaceUI.COL_INK if here else SpaceUI.COL_CORAL, 10)
		tl.custom_minimum_size = Vector2(60, 0)
		tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(tl)
		var lbl := SpaceUI.make_label(13, SpaceUI.COL_TEXT if here else SpaceUI.COL_TEXT_DIM, false)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var trial := ShipLoadout.stats(ShipLoadout.with_module(lo, selected_slot, id), cargo_t)
		lbl.text = "%s   %s\n      %.1fT  ·  %.2f MW  ·  → JUMP %.2f LY  ·  POWER %.2f/%.2f%s" % [
			String(m["name"]), describe(id), float(m["mass"]), float(m["power"]),
			float(trial["jump_range_ly"]), float(trial["power_draw"]), float(trial["power_out"]),
			_delta_note(cur, trial)]
		row.add_child(lbl)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(190, 0)
		var why := String(gs.call("fit_problem", selected_slot, id))
		var cost := int(gs.call("fit_cost", selected_slot, id))
		if id == fitted:
			btn.text = "FITTED"
			btn.disabled = true
		elif why != "":
			btn.text = why
			btn.disabled = true
		else:
			btn.text = ("BUY  %s CR" % SpaceUI.format_int(cost)) if cost >= 0 else ("SWAP  +%s CR" % SpaceUI.format_int(-cost))
		SpaceUI.style_button(btn, SpaceUI.COL_GREEN if why == "" and id != fitted else SpaceUI.COL_BORDER)
		btn.pressed.connect(func() -> void:
			var r := String(gs.call("fit_module", selected_slot, id))
			feedback = ("FITTED %s" % String(m["name"]).to_upper()) if r == "" else r
			on_changed.call())
		row.add_child(btn)
		list.add_child(row)


# ------------------------------------------------------------------ text

## A module's headline figure: "8T", "100 SHIELD · 3.6/S", "OUTPUT 4.84 MW", "17 DPS · 1.8 KM".
static func describe(id: String) -> String:
	var m := ShipModules.get_module(id)
	if m.is_empty():
		return ""
	var st: Dictionary = m["stats"]
	match String(m["kind"]):
		"power_plant":
			return "OUTPUT %.2f MW" % float(st["output"])
		"thrusters":
			return "THRUST %d%%  ·  BUILT FOR %dT" % [roundi(float(st["perf"]) * 100.0), roundi(float(st["opt_mass"]))]
		"jump_drive":
			return "BUILT FOR %dT  ·  %.2fT FUEL/JUMP" % [roundi(float(st["opt_mass"])), float(st["max_fuel"])]
		"life_support":
			return "%d S OXYGEN" % int(st["oxygen_s"])
		"power_dist":
			return "WEP %.1f  ENG %.1f  SYS %.1f" % [float(st["wep_rate"]), float(st["eng_rate"]), float(st["sys_rate"])]
		"sensors":
			return "%.1f KM" % (float(st["range"]) / 1000.0)
		"fuel_tank", "fuel":
			return "%dT FUEL" % roundi(float(st["fuel_t"]))
		"cargo":
			return "%dT" % int(st["cargo_t"])
		"shield":
			return "%d SHIELD  ·  %.1f/S" % [int(st["shield"]), float(st["regen"])]
		"scoop":
			return "%.3f T/S" % float(st["scoop_tps"])
		"plating":
			return "+%d HULL" % int(st["hull"])
		"scanner":
			return "%d LS" % int(st["scan_ls"])
		"probes":
			return "%d PROBES" % int(st["probe_cap"])
		"booster":
			return "+%d%% SHIELD" % roundi(float(st["shield_pct"]) * 100.0)
		"chaff":
			return "%d CHAFF · %.0fS SCRAMBLE" % [int(st["ammo"]), float(st["duration_s"])]
		"heatsink":
			return "%d SINKS · ZERO HEAT" % int(st["ammo"])
		"scb":
			return "%d CELLS · +%d%% SHIELD" % [int(st["ammo"]), roundi(float(st["restore_pct"]) * 100.0)]
	if String(m["slot"]) == "hardpoint":
		var dtype := String(st.get("dmg_type", "thermal")).to_upper()
		var ammo := int(st.get("ammo", 0))
		var ammo_tag := ("  ·  %d AMMO" % ammo) if ammo > 0 else ""
		return "%d DPS  ·  %.1f KM  ·  %s%s" % [roundi(float(st["dps"])), float(st["range"]) / 1000.0, dtype, ammo_tag]
	return ""


static func _delta_note(cur: Dictionary, trial: Dictionary) -> String:
	var notes: Array[String] = []
	for k: String in ["cargo_cap", "shield_max", "hull_max"]:
		var d := int(trial[k]) - int(cur[k])
		if d != 0:
			notes.append("%s%d %s" % ["+" if d > 0 else "", d, {"cargo_cap": "T", "shield_max": "SHIELD", "hull_max": "HULL"}[k]])
	var off := 0
	for k: String in (trial["powered"] as Dictionary).keys():
		if not bool(trial["powered"][k]):
			off += 1
	if off > 0:
		notes.append("%d WITHOUT POWER" % off)
	return ("  ·  " + "  ·  ".join(notes)) if not notes.is_empty() else ""


static func _size_tag(slot: Dictionary) -> String:
	match String(slot["slot"]):
		"hardpoint":
			return ["", "SMALL", "MEDIUM", "LARGE", "HUGE"][int(slot["size"])]
		"utility":
			return "UTILITY"
	return "SIZE %d" % int(slot["size"])


static func _slot_label(hull_id: String, key: String) -> String:
	var s := ShipLoadout.slot_info(hull_id, key)
	if String(s.get("slot", "")) == "core":
		return String(ShipModules.CORE_NAMES[key]).to_upper()
	if key.begins_with("opt"):
		return "INTERNAL %s" % key.substr(3)
	if key.begins_with("hp"):
		return "HARDPOINT %s" % key.substr(2)
	if key.begins_with("ut"):
		return "UTILITY %s" % key.substr(2)
	return key.to_upper()


static func _gs() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node("GameState")
