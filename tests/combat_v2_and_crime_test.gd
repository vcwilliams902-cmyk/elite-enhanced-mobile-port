extends SceneTree

## Verifies PowerPips, Combat v2 weapon/utility modules, ammo consumption & rearming, Saucer shields
## & typed damage, Crime contraband/fines, Encounters hail resolution, and SaveGame round-trip.
## Run: godot --headless --path . --script res://tests/combat_v2_and_crime_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_power_pips()
	_test_combat_v2_modules_and_shields()
	_test_crime_and_encounters()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _test_power_pips() -> void:
	var p := PowerPips.new()
	_check("starts balanced 2/2/2", p.sys == 2 and p.eng == 2 and p.wep == 2)
	p.allocate("sys")
	p.allocate("sys")
	_check("allocating sys reaches 4 and sums to 6", p.sys == 4 and p.sys + p.eng + p.wep == 6)
	_check("cannot exceed MAX_PER=4", not p.allocate("sys"))
	_check("4 SYS pips reduce shield damage", p.shield_damage_mult() < 0.70)
	p.reset()
	_check("reset returns 2/2/2", p.sys == 2 and p.eng == 2 and p.wep == 2)


func _test_combat_v2_modules_and_shields() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.credits = 200000
	gs.current_system = "Sol"

	_check("new weapons exist in catalog",
		ShipModules.exists("multicannon_1") and ShipModules.exists("cannon_2") and ShipModules.exists("missile_rack_1"))
	_check("new utilities exist in catalog",
		ShipModules.exists("chaff_I") and ShipModules.exists("heatsink_I") and ShipModules.exists("scb_A"))

	_check("fit multicannon_1", gs.fit_module("hp1", "multicannon_1") == "")
	_check("fit missile_rack_1", gs.fit_module("hp2", "missile_rack_1") == "")
	_check("fit chaff_I", gs.fit_module("ut1", "chaff_I") == "")
	_check("fit scb_E", gs.fit_module("ut2", "scb_E") == "")

	var cap_mc: int = gs.ammo_for_slot("hp1")
	_check("multicannon starts full", cap_mc == 240, str(cap_mc))
	_check("consume_ammo deducts rounds", gs.consume_ammo("hp1", 10) and gs.ammo_for_slot("hp1") == 230)
	_check("restock_cost positive when missing ammo", gs.restock_cost() == 20, str(gs.restock_cost()))

	# Saucer typed damage & shields
	var s_stock := Saucer.new()
	s_stock.configure("saucer")
	_check("default saucer remains unshielded for combat_test", s_stock.max_shield == 0.0)
	s_stock.free()

	var s_heavy := Saucer.new()
	s_heavy.configure("ufo_cigar")
	_check("ufo_cigar has shields", s_heavy.max_shield > 50.0 and s_heavy.shield_hp == s_heavy.max_shield)
	var sh0: float = s_heavy.shield_hp
	s_heavy.damage_typed(20.0, "thermal")
	var thermal_drop := sh0 - s_heavy.shield_hp
	s_heavy.shield_hp = sh0
	s_heavy.damage_typed(20.0, "kinetic")
	var kinetic_drop := sh0 - s_heavy.shield_hp
	_check("thermal damages shields more than kinetic", thermal_drop > kinetic_drop, "%.1f vs %.1f" % [thermal_drop, kinetic_drop])
	s_heavy.shield_hp = 0.0
	var hp0: float = s_heavy.hp
	s_heavy.damage_typed(20.0, "kinetic")
	_check("kinetic damages hull extra (1.35x)", is_equal_approx(hp0 - s_heavy.hp, 27.0))
	s_heavy.free()
	gs.reset_new_game()


func _test_crime_and_encounters() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.credits = 5000
	gs.current_system = "Sol"
	gs.cargo["Narcotics"] = 2

	var illegal := Crime.contraband_in_hold("Sol", gs.cargo)
	_check("Narcotics flagged illegal in Sol", illegal.get("Narcotics", 0) == 2)
	var fine := Crime.compute_fine("Sol", illegal, 0)
	_check("compute_fine positive for contraband", fine > 200, str(fine))
	gs.add_fine("TERRAN", fine)
	_check("total_fines tracks unpaid fine", gs.total_fines() == fine)

	# Save round-trip of fines + module_ammo
	gs.fit_module("ut1", "chaff_I")
	gs.consume_ammo("ut1", 2)
	var snap := SaveGame.snapshot(gs)
	var rt: Variant = JSON.parse_string(JSON.stringify(snap))
	gs.reset_new_game()
	_check("crime & ammo save applies", SaveGame.apply(gs, rt))
	_check("fines restored", gs.total_fines() == fine)
	_check("module_ammo restored", gs.ammo_for_slot("ut1") == 6)
	_check("pay_fines clears fines", gs.pay_fines() == fine and gs.total_fines() == 0)

	# Encounters
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var pir := Encounters.roll_encounter("Wolf 359", 5, rng, "pirate_toll")
	var cr0: int = gs.credits
	var r_pay := Encounters.resolve_choice(pir, 0, gs)
	_check("paying pirate toll deducts credits and spawns 0 hostiles", gs.credits < cr0 and int(r_pay["spawn_hostiles"]) == 0)
	var r_defy := Encounters.resolve_choice(pir, 2, gs)
	_check("defying pirate spawns hostiles", int(r_defy["spawn_hostiles"]) >= 1)

	var sal := Encounters.roll_encounter("Sol", 0, rng, "salvage_signal")
	var r_sal := Encounters.resolve_choice(sal, 0, gs)
	_check("salvage encounter produces salvage drops", (r_sal["spawn_salvage"] as Array).size() >= 2)
	gs.reset_new_game()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
