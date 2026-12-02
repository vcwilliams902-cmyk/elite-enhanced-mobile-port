extends SceneTree

## Headless verification for Step 5B: Traveller / SWN World Cards, HexChart, Patron Board,
## Berth Passengers, Crew & Hull Upkeep Cycle, and SaveGame round-trip.

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS: ", msg)
	else:
		print("  FAIL: ", msg)
		_fails += 1


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # autoloads first: GalaxyMap & TradeTerminalUI reference GameState
	print("=== Traveller / SWN Subsector (Step 5B) Test ===")
	var gs := root.get_node("GameState")
	gs.reset_new_game()

	# 1. Curated 24-star World Cards
	_check(SystemLore.CURATED_WORLDS.size() >= 24, "at least 24 curated subsector worlds (%d)" % SystemLore.CURATED_WORLDS.size())
	var curated_ok := true
	for sys_name: String in SystemLore.CURATED_WORLDS.keys():
		var wc := SystemLore.world_card(sys_name)
		var sp := String(wc.get("starport", ""))
		var tz := String(wc.get("travel_zone", ""))
		var tags: Array = wc.get("tags", [])
		if not (sp in ["A", "B", "C", "D", "E", "X"]) or not (tz in ["GREEN", "AMBER", "RED"]) or tags.size() != 2:
			curated_ok = false
			print("    bad world_card for ", sys_name, ": ", wc)
		if SystemLore.blurb(sys_name).length() < 20:
			curated_ok = false
			print("    missing blurb for ", sys_name)
	_check(curated_ok, "all 24 curated worlds have valid starport, travel zone, 2 tags, and blurb")

	var sol_wc := SystemLore.world_card("Sol")
	_check(String(sol_wc["starport"]) == "A" and bool(sol_wc["gas_giant"]) and String(sol_wc["travel_zone"]) == "GREEN",
		"Sol World Card is Class A, Gas Giant, Green zone")
	var gj_wc := SystemLore.world_card("GJ 1111")
	_check(String(gj_wc["travel_zone"]) == "RED" and String(gj_wc["starport"]) == "E",
		"GJ 1111 World Card is Class E, Red travel zone")

	# Procedural fallback for outer star
	var gnet := GalaxyNetwork.get_galaxy()
	var outer_star := ""
	for n: String in gnet["order"]:
		if not SystemLore.CURATED_WORLDS.has(n):
			outer_star = n
			break
	_check(outer_star != "", "found non-curated outer bubble star (%s)" % outer_star)
	var owc := SystemLore.world_card(outer_star)
	_check((owc["tags"] as Array).size() == 2 and String(owc["uwp_line"]).begins_with("SP-"),
		"procedural World Card fallback produces 2 tags and UWP line")

	# 2. HexChart & GalaxyMap UI
	var gm_script: GDScript = load("res://scripts/starmap/galaxy_map.gd")
	var gm: Control = gm_script.new()
	root.add_child(gm)
	await process_frame
	gm.active_tab = 0  # SidebarTab.INFO
	gm._select_system("Wolf 359")
	await process_frame
	_check(gm._hex != null, "GalaxyMap mounted HexChart")
	_check(HexChart.hex_code(HexChart.SOL_HEX) == "0405", "Sol sits at hex 0405")
	gm.queue_free()
	await process_frame

	# 3. Patron Job Board
	var links := StarSystems.links("Sol")
	var patrons_a := Economy.generate_patron_jobs("Sol", 0, links)
	var patrons_b := Economy.generate_patron_jobs("Sol", 0, links)
	_check(patrons_a.size() == 2, "Sol generates 2 tag-driven Patron jobs")
	_check(String(patrons_a[0]["id"]) == String(patrons_b[0]["id"]), "Patron jobs are deterministic by (system, day)")
	_check(bool(patrons_a[0].get("is_patron", false)) and String(patrons_a[0].get("brief", "")) != "",
		"Patron job carries is_patron flag and brief hook")
	var p0 := patrons_a[0]
	_check(gs.accept_contract(p0), "GameState accepts Patron job cleanly")

	# 4. Traveller Berth Passengers (linnet 1 berth -> beowulf 4 berths)
	gs.set_loadout(ShipLoadout.stock("linnet"))
	_check(gs.passenger_berths() == 1, "starter linnet has 1 passenger berth")
	var pax_list := Economy.generate_passengers("Sol", 0, links)
	_check(pax_list.size() == 3, "Sol generates 3 passenger charters (High/Middle/Basic)")
	var high_pax := pax_list[0]
	var mid_pax := pax_list[1]
	_check(int(high_pax["berths"]) == 2 and int(mid_pax["berths"]) == 1, "High Passage takes 2 berths, Middle takes 1")
	_check(not gs.board_passenger(high_pax), "linnet (1 berth) rejects 2-berth High Passage")
	_check(gs.board_passenger(mid_pax), "linnet boards 1-berth Middle Passage")
	_check(gs.free_berths() == 0, "linnet now has 0 free berths")

	# Upgrade to Beowulf -> 4 berths
	gs.claim_salvage_hull("beowulf")
	_check(gs.passenger_berths() == 4, "Beowulf has 4 passenger berths")
	_check(gs.board_passenger(high_pax), "Beowulf boards 2-berth High Passage")
	_check(gs.used_berths() == 3 and gs.free_berths() == 1, "Beowulf tracks 3 used / 1 free berths")

	# Disembark at destination
	var dest_sys := String(high_pax["dest_system"])
	gs.current_system = dest_sys
	var cr_before := int(gs.credits)
	var fare_paid := int(gs.disembark_passenger(String(high_pax["id"])))
	_check(fare_paid == int(high_pax["reward"]) and int(gs.credits) == cr_before + fare_paid,
		"disembarking High Passage at destination pays fare (%d CR)" % fare_paid)

	# 5. Crew & Hull Upkeep Cycle
	gs.recruit_crew_member({"id": "mara_sato", "name": "Capt. Mara Sato", "hired_label": "Capt. Mara Sato"})
	var uk0: Dictionary = gs.cycle_upkeep_breakdown()
	_check(int(uk0["crew_count"]) >= 1 and int(uk0["cycle_total"]) == 220 + int(uk0["crew_count"]) * 120,
		"Beowulf + Capt. Sato upkeep totals %d CR / cycle" % int(uk0["cycle_total"]))
	for _i in 3:
		var r: Dictionary = gs.advance_market_day(1)
		_check(int(r["upkeep_billed"]) == 0, "no upkeep billed before cycle day 4 (day %d)" % int(r["day"]))
	var r4: Dictionary = gs.advance_market_day(1)
	_check(int(r4["upkeep_billed"]) == int(uk0["cycle_total"]) and int(gs.upkeep_overdue) == int(uk0["cycle_total"]),
		"upkeep billed cleanly on jump day 4 (%d CR)" % int(r4["upkeep_billed"]))

	# 6. SaveGame round-trip
	var snap := SaveGame.snapshot(gs)
	gs.reset_new_game()
	_check(SaveGame.apply(gs, snap), "SaveGame.apply restores Step 5B snapshot")
	_check(gs.active_passengers.size() == 1, "active_passengers persisted across Save/Load")
	_check(int(gs.upkeep_overdue) == int(uk0["cycle_total"]), "upkeep_overdue persisted across Save/Load")

	gs.credits = 5000
	var paid_uk := int(gs.pay_upkeep())
	_check(paid_uk == int(uk0["cycle_total"]) and int(gs.upkeep_overdue) == 0,
		"pay_upkeep clears overdue balance (%d CR paid)" % paid_uk)

	# 7. TradeTerminalUI smoke build (Contracts, Services, Pilot, Intel)
	var tt_script: GDScript = load("res://scripts/trade_terminal_ui.gd")
	var vbox := VBoxContainer.new()
	root.add_child(vbox)
	tt_script.call("build_contracts", vbox, func() -> void: pass)
	tt_script.call("build_services", vbox, func() -> void: pass)
	tt_script.call("build_pilot_status", vbox)
	tt_script.call("build_system_intel", vbox)
	_check(vbox.get_child_count() > 10, "TradeTerminalUI renders Patron, Passenger, Upkeep, and World Card sections")
	vbox.queue_free()

	print("=== RESULT: %d failures ===" % _fails)
	quit(0 if _fails == 0 else 1)
