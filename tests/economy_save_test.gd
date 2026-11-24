extends SceneTree

## Markets and saves: the economy is steady for a given day and system, sells under it buys, rewards a real
## route, and a save written from the ship's state reads back the same.
## Run: godot --headless --path <project> --script res://tests/economy_save_test.gd

var failures := 0


func _initialize() -> void:
	_economy()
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


func _save() -> void:
	var gs = root.get_node("GameState")
	gs.credits = 4321
	gs.cargo["Food"] = 7
	gs.fuel_pct = 41
	gs.current_system = "Wolf 359"
	gs.market_day = 12
	gs.parts[0]["owned"] = true
	gs.missions[1]["accepted"] = true
	var flight := {"system": "Wolf 359", "far": true, "pos": SaveGame.pack_vec(Vector3(1.0e9, -2.0e8, 3.5e7)),
		"basis": SaveGame.pack_basis(Basis.looking_at(Vector3(1, 0, 0), Vector3.UP)), "speed": 120.0, "wp": 2}
	var snap := SaveGame.snapshot(gs, flight)
	var round_trip: Variant = JSON.parse_string(JSON.stringify(snap))
	gs.credits = 1
	gs.cargo["Food"] = 0
	gs.fuel_pct = 100
	gs.current_system = "Sol"
	gs.market_day = 0
	gs.parts[0]["owned"] = false
	gs.missions[1]["accepted"] = false
	_check("save applies", SaveGame.apply(gs, round_trip))
	_check("credits", gs.credits == 4321)
	_check("cargo", int(gs.cargo["Food"]) == 7)
	_check("fuel", gs.fuel_pct == 41)
	_check("system", gs.current_system == "Wolf 359")
	_check("market day", gs.market_day == 12)
	_check("part owned", bool(gs.parts[0]["owned"]) and not bool(gs.parts[1]["owned"]))
	_check("job accepted", bool(gs.missions[1]["accepted"]))
	var f: Dictionary = gs.pending_flight
	_check("flight kept", not f.is_empty() and String(f["system"]) == "Wolf 359" and int(f["wp"]) == 2)
	_check("position kept", SaveGame.unpack_vec(f["pos"]).is_equal_approx(Vector3(1.0e9, -2.0e8, 3.5e7)))
	_check("heading kept", SaveGame.unpack_basis(f["basis"]).x.is_equal_approx(Basis.looking_at(Vector3(1, 0, 0), Vector3.UP).x))
	var docked := SaveGame.snapshot(gs)
	_check("docked save has no flight", bool(docked["docked"]) and (docked["flight"] as Dictionary).is_empty())
	SaveGame.apply(gs, JSON.parse_string(JSON.stringify(docked)))
	_check("docked load opens in the promenade at home", gs.spawn_in_promenade and gs.current_system == "Sol" and gs.pending_flight.is_empty())
	_check("junk is refused", not SaveGame.apply(gs, {"version": 99}))
	gs.spawn_in_promenade = false


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" and not ok else ""])
