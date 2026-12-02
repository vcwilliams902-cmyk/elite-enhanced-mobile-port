extends SceneTree

## Ship modules: the catalog is sound, every hull's stock fit is legal and powered, the stock starter keeps its old
## numbers, fitting pays and refunds, tech level / one-shield / full-hold rules hold, power priorities switch
## modules off, the jump drive's range and fuel behave, and loadouts survive a save (old saves are refunded).
## Run: godot --headless --path <project> --script res://tests/ship_modules_test.gd

var failures := 0


func _initialize() -> void:
	_catalog_and_hulls()
	_starter_numbers()
	_fitting()
	_power_priority()
	_jump_drive()
	_save_round_trip()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _catalog_and_hulls() -> void:
	var ids := ShipModules.all_ids()
	_check("catalog has modules", ids.size() > 200, str(ids.size()))
	var seen := {}
	var dup := false
	for id in ids:
		dup = dup or seen.has(id)
		seen[id] = true
	_check("module ids unique", not dup)
	for hid: String in ShipHulls.ids():
		var lo := ShipLoadout.stock(hid)
		var bad: Array[String] = []
		for key: String in (lo["slots"] as Dictionary).keys():
			var slot := ShipLoadout.slot_info(hid, key)
			if slot.is_empty() or ShipLoadout.fit_problem_in_slot(slot, String(lo["slots"][key])) != "":
				bad.append(key)
		_check("%s stock fits its slots" % hid, bad.is_empty(), str(bad))
		_check("%s normalize keeps stock" % hid, ShipLoadout.normalize(lo)["slots"] == lo["slots"])
		var st := ShipLoadout.stats(lo)
		var off := 0
		for k: String in (st["powered"] as Dictionary).keys():
			if not bool(st["powered"][k]):
				off += 1
		_check("%s stock is fully powered" % hid, bool(st["core_powered"]) and off == 0, "%d off" % off)
		_check("%s stock can jump" % hid, float(st["jump_range_ly"]) > 4.0, str(st["jump_range_ly"]))
	_check("unknown hull mends to starter", String(ShipLoadout.normalize({"hull": "nope"})["hull"]) == ShipHulls.STARTER)


func _starter_numbers() -> void:
	var st := ShipLoadout.stats(ShipLoadout.stock())
	_check("starter cargo 20T", int(st["cargo_cap"]) == 20)
	_check("starter hull 100", int(st["hull_max"]) == 100)
	_check("starter shield 100", int(st["shield_max"]) == 100)
	_check("starter two phasers", (st["weapons"] as Array).size() == 2 and is_equal_approx(float(st["weapons"][0]["dps"]), 17.0))
	_check("starter thrust near 1", float(st["thrust_factor"]) > 0.9 and float(st["thrust_factor"]) < 1.25, str(st["thrust_factor"]))
	var laden := ShipLoadout.stats(ShipLoadout.stock(), 20.0)
	_check("cargo shortens the jump", float(laden["jump_range_ly"]) < float(st["jump_range_ly"]))
	_check("cargo slows the ship", float(laden["thrust_factor"]) < float(st["thrust_factor"]))


func _fresh(gs: Node) -> void:
	gs.set_loadout(ShipLoadout.stock())
	for k in gs.cargo.keys():
		gs.cargo[k] = 0
	gs.cargo_cost_basis.clear()
	gs.credits = 100000
	gs.fuel_pct = 100
	gs.current_system = "Sol"
	gs.hull_hp = gs.hull_max
	gs.shield_hp = gs.shield_max


func _fitting() -> void:
	var gs := root.get_node("GameState")
	_fresh(gs)
	_check("game state starts on stock limits", gs.cargo_cap == 20 and gs.hull_max == 100 and gs.shield_max == 100)
	# Buy a pulse laser over a phaser: pay the price less 90% of the phaser back
	var expect := int(ShipModules.get_module("pulse_laser_1")["cost"]) - roundi(ShipModules.get_module("phaser_1")["cost"] * ShipLoadout.SELL_BACK)
	var before: int = gs.credits
	_check("fit pulse laser", gs.fit_module("hp1", "pulse_laser_1") == "")
	_check("paid the difference", before - gs.credits == expect, "%d vs %d" % [before - gs.credits, expect])
	_check("upgrade key follows modules", gs.is_upgrade_owned("laser"))
	# Bigger cargo rack in the spare size 1 slot
	_check("fit 2T rack in opt6", gs.fit_module("opt6", "cargo_1E") == "" and gs.cargo_cap == 22)
	# Hull plating adds hull now
	gs.fit_module("opt6", "")
	_check("fit plating", gs.fit_module("opt6", "plating_1C") == "")
	_check("plating raises hull and hp", gs.hull_max == 118 and gs.hull_hp == 118, "%d/%d" % [gs.hull_hp, gs.hull_max])
	# Rules
	_check("one shield only", gs.fit_problem("opt4", "shield_2E") == "ONE SHIELD ONLY")
	_check("too big refused", gs.fit_problem("opt5", "cargo_3E") == "TOO BIG")
	_check("core cannot be emptied", gs.fit_problem("thrusters", "") == "CORE SLOT")
	_check("core wrong size refused", gs.fit_problem("thrusters", "thrusters_3E") != "")
	gs.current_system = "Wolf 359"
	_check("tech level gates A grade", gs.fit_problem("thrusters", "thrusters_2A").begins_with("REQ TL"))
	gs.current_system = "Sol"
	gs.cargo["Food"] = 20
	_check("cannot pull a rack from a full hold", gs.fit_problem("opt1", "") == "HOLD TOO FULL")
	gs.cargo["Food"] = 0
	gs.credits = 0
	_check("cannot afford", gs.fit_problem("thrusters", "thrusters_2D") == "CANNOT AFFORD")
	gs.credits = 100000
	# A shield booster adds to the shield
	_check("fit booster", gs.fit_module("ut1", "booster_C") == "" and gs.shield_max == 116, str(gs.shield_max))


func _power_priority() -> void:
	var gs := root.get_node("GameState")
	_fresh(gs)
	gs.fit_module("hp1", "mil_laser_1")
	gs.fit_module("hp2", "mil_laser_1")
	gs.fit_module("ut1", "booster_A")
	gs.fit_module("ut2", "booster_A")
	gs.fit_module("opt6", "scoop_1A")
	var st: Dictionary = gs.ship_stats()
	var off: Array[String] = []
	for k: String in (st["powered"] as Dictionary).keys():
		if not bool(st["powered"][k]):
			off.append(k)
	_check("overdrawn ship switches modules off", not off.is_empty(), str(st["power_draw"]) + "/" + str(st["power_out"]))
	_check("draw never passes output", float(st["power_draw"]) <= float(st["power_out"]) + 0.001)
	# Push the shield to priority 1 and everything else to 5: the shield must stay on
	for k: String in ["hp1", "hp2", "ut1", "ut2", "opt6", "opt5"]:
		gs.set_slot_priority(k, 5)
	gs.set_slot_priority("opt3", 1)
	st = gs.ship_stats()
	_check("priority 1 shield stays powered", bool(st["powered"]["opt3"]) and int(st["shield_max"]) > 0)
	_check("priority 5 group loses power", not bool(st["powered"]["hp1"]))
	_check("unpowered weapons are idle in combat", ShipLoadout.powered_weapon(st["weapons"], 0).is_empty())
	# A bigger power plant brings them back
	_check("fit 2A power plant", gs.fit_module("power_plant", "power_plant_2A") == "")
	st = gs.ship_stats()
	var still_off := 0
	for k: String in (st["powered"] as Dictionary).keys():
		if not bool(st["powered"][k]):
			still_off += 1
	_check("bigger plant powers more", still_off < off.size(), "%d vs %d" % [still_off, off.size()])


func _jump_drive() -> void:
	var gs := root.get_node("GameState")
	_fresh(gs)
	var r: float = gs.jump_range_ly()
	_check("stock range about 9-10 LY", r > 8.5 and r < 11.0, str(r))
	var wolf: int = gs.drive_jump_fuel_pct(7.86)
	_check("Wolf 359 hop costs a share of the tank", wolf > 5 and wolf < 40, str(wolf))
	_check("past range refused", gs.drive_jump_fuel_pct(r + 0.5) == -1)
	_check("a longer jump costs more", gs.drive_jump_fuel_pct(5.0) < wolf)
	gs.fuel_pct = 10
	_check("little fuel shortens the reach", gs.jump_range_ly() < r)
	gs.fuel_pct = 100
	_check("fit 2A drive", gs.fit_module("jump_drive", "jump_drive_2A") == "")
	_check("2A drive reaches further", gs.jump_range_ly() > r * 1.5, str(gs.jump_range_ly()))
	_check("fuel tonnes follow the tank", is_equal_approx(gs.fuel_tonnes(), 2.0))


func _save_round_trip() -> void:
	var gs := root.get_node("GameState")
	_fresh(gs)
	gs.fit_module("hp2", "pulse_laser_1")
	gs.fit_module("opt6", "probes_1C")
	gs.set_slot_priority("hp2", 3)
	gs.probes = 4
	var snap := SaveGame.snapshot(gs)
	var rt: Variant = JSON.parse_string(JSON.stringify(snap))
	gs.set_loadout(ShipLoadout.stock())
	gs.probes = 0
	_check("save applies", SaveGame.apply(gs, rt))
	var lo: Dictionary = gs.ship_loadout()
	_check("loadout restored", String(lo["slots"].get("hp2", "")) == "pulse_laser_1" and String(lo["slots"].get("opt6", "")) == "probes_1C")
	_check("priority restored", ShipLoadout.priority(lo, "hp2") == 3)
	_check("probes restored", gs.probes == 4)
	# A save from before modules: stock ship, parts paid back
	var old: Dictionary = (rt as Dictionary).duplicate(true)
	old.erase("loadout")
	old["parts_owned"] = ["Fuel Scoop", "Cargo Rack (+10t)"]
	old["credits"] = 1000
	_check("old save applies", SaveGame.apply(gs, old))
	_check("old parts refunded", gs.credits == 1750, str(gs.credits))
	_check("old save gets stock ship", gs.ship_loadout()["slots"] == ShipLoadout.stock()["slots"])
	_fresh(gs)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  ok   ", name)
	else:
		failures += 1
		print("  FAIL ", name, ("  (" + detail + ")") if detail != "" else "")
