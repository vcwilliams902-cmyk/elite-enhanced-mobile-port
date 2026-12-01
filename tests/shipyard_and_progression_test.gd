extends SceneTree

## Verifies Shipyard progression, trade-in math, TL/cargo/credit guards, StationMenu tab order,
## HeroShip hull swapping + CombatManager turret count sync, SaveGame hull round-trip, and crew bonuses.
## Run: godot --headless --path . --script res://tests/shipyard_and_progression_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_shipyard_rules()
	await _test_station_menu_and_hull_swap()
	_test_crew_and_save()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _test_shipyard_rules() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.current_system = "Sol"
	gs.credits = 500000
	gs.cargo["Food"] = 0
	gs.cargo["Alloys"] = 0

	_check("min_tech defined on built-in hulls", ShipHulls.min_tech("wren") == 1 and ShipHulls.min_tech("harrier") == 10)
	_check("wren is walkable, tern is not", ShipHulls.is_walkable_hull("wren") and not ShipHulls.is_walkable_hull("tern"))
	_check("stock_value exceeds bare hull cost", ShipLoadout.stock_value("tern") > int(ShipHulls.get_hull("tern")["cost"]))
	_check("current hull refused", gs.buy_ship_problem("wren") == "CURRENT SHIP")

	# Tech Level gate: Wolf 359 is TL 4, so harrier (TL 10) must be blocked
	gs.current_system = "Wolf 359"
	_check("TL gates harrier at Wolf 359", gs.buy_ship_problem("harrier") == "REQ TL 10", gs.buy_ship_problem("harrier"))
	gs.current_system = "Sol"

	# Cargo hold guard: Wren 20T cannot trade into a Tern (12T stock cargo) while holding 18T
	gs.cargo["Food"] = 18
	_check("hold too full blocks smaller hull", gs.buy_ship_problem("tern") == "HOLD TOO FULL", gs.buy_ship_problem("tern"))
	gs.cargo["Food"] = 0

	# Credit guard
	gs.credits = 100
	_check("cannot afford tern with 100 CR", gs.buy_ship_problem("tern") == "CANNOT AFFORD")

	# Buy Tern -> Magellan -> Harrier progression
	gs.credits = 800000
	var cost_tern: int = gs.buy_ship_cost("tern")
	var cr0: int = gs.credits
	_check("buy tern succeeds", gs.buy_ship("tern") == "")
	_check("tern cost deducted", cr0 - gs.credits == cost_tern)
	_check("hull is tern with 100% hull/shield/fuel", String(gs.ship_loadout()["hull"]) == "tern" and gs.hull_hp == gs.hull_max and gs.fuel_pct == 100)
	_check("buy harrier succeeds", gs.buy_ship("harrier") == "")
	_check("harrier has 5 hardpoints", (ShipHulls.get_hull("harrier")["hardpoints"] as Array).size() == 5)
	gs.reset_new_game()


func _test_station_menu_and_hull_swap() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.credits = 900000
	gs.spawn_docked_in_hangar = true
	var pg: Node = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	for i in 12:
		await process_frame

	var sm = pg.get("_station_menu")
	if sm == null:
		pg.call("_open_station_menu")
		await process_frame
		sm = pg.get("_station_menu")
	var tab_ids: Array = sm.get_script().get_script_constant_map()["TAB_IDS"] if sm != null else []
	_check("StationMenu keeps pilot at index 4 and shipyard at index 5",
		tab_ids.size() > 5 and tab_ids[4] == "pilot" and tab_ids[5] == "shipyard", str(tab_ids))
	if sm != null:
		sm.select_tab(5)
		await process_frame
		_check("StationMenu selects shipyard tab", sm.current_tab() == "shipyard")

	# Commission Harrier (5 hardpoints) and verify HeroShip + CombatManager sync
	_check("buy harrier in scene", gs.buy_ship("harrier") == "")
	_check("HeroShip swaps to harrier model", pg.ship.sync_hull_model("harrier") and pg.ship.current_hull_id == "harrier" and not pg.ship.is_starter_ship)
	pg.combat.sync_turret_mounts()
	_check("CombatManager mounts 5 turrets for harrier", pg.combat.turrets.size() == 5, str(pg.combat.turrets.size()))

	# Swap back to Wren starter
	gs.credits = 500000
	_check("buy wren back", gs.buy_ship("wren") == "")
	_check("HeroShip swaps back to starter", pg.ship.sync_hull_model("wren") and pg.ship.is_starter_ship)
	pg.combat.sync_turret_mounts()
	var wren_expected_mounts := maxi(1, pg.ship.weapon_mounts().size())
	_check("CombatManager restores starter turrets", pg.combat.turrets.size() == wren_expected_mounts, str(pg.combat.turrets.size()))

	pg.queue_free()
	await process_frame
	gs.reset_new_game()


func _test_crew_and_save() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.credits = 900000
	gs.buy_ship("magellan")
	gs.hired_crew.assign(["Lt. Hana Sato (Nav / Helm)", "Chief Mara Vance (Engineering)", "Ens. Kaelen Ryn (Tactical)"])
	var cb: Dictionary = gs.crew_bonuses()
	_check("crew bonuses active for all 3 departments",
		float(cb["agility_mult"]) > 1.05 and float(cb["cool_mult"]) > 1.05 and float(cb["dps_mult"]) > 1.05, str(cb))

	var snap := SaveGame.snapshot(gs)
	var rt: Variant = JSON.parse_string(JSON.stringify(snap))
	gs.reset_new_game()
	_check("non-starter hull save applies", SaveGame.apply(gs, rt))
	_check("magellan hull restored", String(gs.ship_loadout()["hull"]) == "magellan")
	_check("hired crew restored", gs.hired_crew.size() == 3)
	gs.reset_new_game()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
