extends SceneTree

## Markets, unified cargo/build-materials, contracts, and saves:
## the economy is steady for a given day and system, sells under it buys, rewards a real route,
## tracks cost basis / profit, banks mined materials, completes contracts, and preserves non-Sol docked saves.
## Run: godot --headless --path <project> --script res://tests/economy_save_test.gd

var failures := 0


func _initialize() -> void:
	_economy()
	_unified_hold_and_contracts()
	_save()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _economy() -> void:
	for sys in ["Sol", "Wolf 359", "Rigil Kentaurus", "Sirius", "Tau Ceti"]:
		for item in Economy.COMMODITIES:
			_check("%s %s repeats" % [sys, item], Economy.mid_price(sys, item, 3) == Economy.mid_price(sys, item, 3))
			_check("%s %s sells under it buys" % [sys, item], Economy.sell_price(sys, item, 3) < Economy.buy_price(sys, item, 3))
	var moved := 0
	for d in 10:
		if Economy.mid_price("Sol", "Food", d) != Economy.mid_price("Sol", "Food", d + 1):
			moved += 1
	_check("prices drift from day to day", moved >= 5, str(moved))
	# A farm world makes Food, Sol (Tourist) wants it: buying at Alpha Centauri and selling at Sol must pay
	var gain := 0
	for d in 20:
		if Economy.sell_price("Sol", "Food", d) > Economy.buy_price("Rigil Kentaurus", "Food", d):
			gain += 1
	_check("food from the farm world pays at Sol", gain >= 18, "%d of 20 days" % gain)
	_check("a hop to Wolf 359 costs fuel", Economy.jump_fuel_pct(7.86) > 0 and Economy.jump_fuel_pct(7.86) < 50)
	_check("raw materials identified", Economy.is_raw_material("Alloys") and Economy.is_raw_material("Silicates") and Economy.is_raw_material("Core Crystals") and not Economy.is_raw_material("Food"))
	var trades := Economy.best_trades("Rigil Kentaurus", "Sol", 0, 3)
	_check("best_trades finds profitable route", not trades.is_empty() and int(trades[0]["profit"]) > 0)


func _unified_hold_and_contracts() -> void:
	var gs = root.get_node("GameState")
	gs.credits = 2000
	gs.cargo_cap = 20
	for k in gs.cargo.keys():
		gs.cargo[k] = 0
	gs.cargo_cost_basis.clear()
	for mk in gs.build_materials.keys():
		gs.build_materials[mk] = 0
	gs.active_contracts.clear()
	gs.current_system = "Rigil Kentaurus"
	gs.market_day = 0

	var bought: int = gs.buy_cargo("Food", 5)
	_check("bulk buy 5 Food", bought == 5 and int(gs.cargo["Food"]) == 5)
	_check("cost basis matches buy price", gs.avg_cost("Food") == gs.buy_price("Food"))

	# Fly to Sol and sell for profit
	gs.current_system = "Sol"
	var sale: Dictionary = gs.sell_cargo("Food", 5)
	_check("sell 5 Food at Sol profitable", int(sale["qty"]) == 5 and int(sale["profit"]) > 0)
	_check("hold empty after sell", int(gs.cargo["Food"]) == 0)

	# Mine raw Silicates into unified hold, then bank part and sell part
	var mined: int = gs.add_mined_cargo("Silicates", 4)
	_check("mined Silicates added to unified hold", mined == 4 and int(gs.cargo["Silicates"]) == 4 and gs.avg_cost("Silicates") == 0)
	var banked: int = gs.bank_material("Silicates", 2)
	_check("banked 2t Silicates into build_materials", banked == 2 and int(gs.cargo["Silicates"]) == 2 and int(gs.build_materials["Silicates"]) == 2)

	# Mining contract generation & turn-in
	var board := Economy.generate_contracts("Sol", 0, StarSystems.links("Sol"))
	_check("BBS generates 3 contracts", board.size() == 3)
	var mine_c: Dictionary = board[0]
	var need_item := String(mine_c["item"])
	var need_qty := int(mine_c["qty"])
	_check("accept mining contract", gs.accept_contract(mine_c))
	gs.add_mined_cargo(need_item, need_qty)
	_check("contract ready to turn in", gs.can_turn_in_contract(mine_c))
	var before_cr: int = gs.credits
	var paid: int = gs.turn_in_contract(String(mine_c["id"]))
	_check("contract pays out and clears", paid == int(mine_c["reward"]) and gs.credits == before_cr + paid and gs.active_contracts.is_empty())


func _save() -> void:
	var gs = root.get_node("GameState")
	gs.credits = 4321
	gs.cargo["Food"] = 7
	gs.cargo["Core Crystals"] = 2
	gs.build_materials["Silicates"] = 5
	gs.fuel_pct = 41
	gs.current_system = "Wolf 359"
	gs.station_name = "Wolf 359 Forge"
	gs.market_day = 12
	gs.set_loadout(ShipLoadout.stock())
	gs.credits = 4321
	gs.loadout = ShipLoadout.with_module(gs.ship_loadout(), "ut1", "booster_E")
	gs.missions[1]["accepted"] = true
	var flight := {"system": "Wolf 359", "far": true, "pos": SaveGame.pack_vec(Vector3(1.0e9, -2.0e8, 3.5e7)),
		"basis": SaveGame.pack_basis(Basis.looking_at(Vector3(1, 0, 0), Vector3.UP)), "speed": 120.0, "wp": 2}
	var snap := SaveGame.snapshot(gs, flight)
	var round_trip: Variant = JSON.parse_string(JSON.stringify(snap))
	gs.credits = 1
	gs.cargo["Food"] = 0
	gs.cargo["Core Crystals"] = 0
	gs.build_materials["Silicates"] = 0
	gs.fuel_pct = 100
	gs.current_system = "Sol"
	gs.station_name = "Pacifica Station"
	gs.market_day = 0
	gs.set_loadout(ShipLoadout.stock())
	gs.missions[1]["accepted"] = false
	_check("save applies", SaveGame.apply(gs, round_trip))
	_check("credits", gs.credits == 4321)
	_check("cargo", int(gs.cargo["Food"]) == 7 and int(gs.cargo["Core Crystals"]) == 2)
	_check("build materials", int(gs.build_materials["Silicates"]) == 5)
	_check("fuel", gs.fuel_pct == 41)
	_check("system", gs.current_system == "Wolf 359")
	_check("station name", gs.station_name == "Wolf 359 Forge")
	_check("market day", gs.market_day == 12)
	_check("fitted module kept", String(gs.ship_loadout()["slots"].get("ut1", "")) == "booster_E")
	_check("job accepted", bool(gs.missions[1]["accepted"]))
	# Elite rules: a save made in flight (older saves) opens docked at that system's station, not out in space
	_check("in-flight save opens docked", gs.pending_flight.is_empty() and gs.spawn_in_promenade and gs.ship_location_mode == "DOCKED_STATION")
	var docked := SaveGame.snapshot(gs)
	_check("docked save has no flight", bool(docked["docked"]) and (docked["flight"] as Dictionary).is_empty())
	SaveGame.apply(gs, JSON.parse_string(JSON.stringify(docked)))
	_check("docked load preserves Wolf 359 station", gs.spawn_in_promenade and gs.current_system == "Wolf 359" and gs.station_name == "Wolf 359 Forge" and gs.pending_flight.is_empty())
	_check("junk is refused", not SaveGame.apply(gs, {"version": 99}))
	gs.spawn_in_promenade = false


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" and not ok else ""])
