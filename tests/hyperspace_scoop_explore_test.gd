extends SceneTree

## Verifies Jump Drive routing (bubble + Frontier stars), drive_jump_problem, star fuel scooping,
## Exploration discovery scan + surface probes + Universal Cartographics payout, SystemLore survey unlock,
## and SaveGame round-trip.
## Run: godot --headless --path . --script res://tests/hyperspace_scoop_explore_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_drive_routing()
	_test_fuel_scooping()
	_test_exploration_and_lore()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _test_drive_routing() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.credits = 900000
	gs.buy_ship("magellan")
	gs.fit_module("jump_drive", "jump_drive_5A")
	gs.fuel_pct = 100
	var st: Dictionary = gs.ship_stats()
	var range_ly: float = float(st["jump_range_ly"])
	_check("Magellan 5A reaches > 18 LY", range_ly > 18.0, "%.2f LY" % range_ly)

	var all_g := GalaxyNetwork.all_systems_with_frontier()
	var fr_list := Frontier.frontier_stars()
	var near_fr := String(fr_list[0]["name"])
	var r_fr := GalaxyNetwork.find_drive_route("Sol", near_fr, range_ly, all_g, false, st["jump"], float(st["mass"]), float(st["fuel_cap_t"]))
	var hops: Array = r_fr.get("hops", [])
	_check("drive route reaches frontier star", hops.size() >= 2 and hops[0] == "Sol" and hops[-1] == near_fr, str(hops))
	if hops.size() >= 2:
		gs.current_system = String(hops[hops.size() - 2])
	_check("drive_jump_problem accepts in-range frontier star from launch hop", gs.drive_jump_problem(near_fr) == "", gs.drive_jump_problem(near_fr))

	# Out of range check on stock Wren vs Sirius/Frontier
	gs.reset_new_game()
	var far_fr := String(fr_list[-1]["name"])
	_check("stock Wren out of range for 35 LY frontier star", gs.drive_jump_problem(far_fr).begins_with("OUT OF RANGE"))
	var fr_desc := StarSystems.describe(near_fr)
	_check("StarSystems.describe builds frontier system bodies", not fr_desc.is_empty() and bool(fr_desc["meta"].get("frontier", false)))
	gs.reset_new_game()


func _test_fuel_scooping() -> void:
	_check("G and M stars are scoopable", SunRules.is_scoopable("G2V") and SunRules.is_scoopable("M5V"))
	_check("white/brown dwarfs D/L/T are not scoopable", not SunRules.is_scoopable("DQ9") and not SunRules.is_scoopable("L3"))
	var sr := SolarBodies.SUN_R_M
	_check("no scoop far from star", is_zero_approx(SunRules.scoop_rate_tps(sr * 5.0, sr, 0.25, "G2V")))
	var mid_rate := SunRules.scoop_rate_tps(sr * 2.2, sr, 0.25, "G2V")
	var close_rate := SunRules.scoop_rate_tps(sr * SolarBodies.WARN_R, sr, 0.25, "G2V")
	_check("scoop rate ramps up closer to star", mid_rate > 0.0 and close_rate > mid_rate and is_equal_approx(close_rate, 0.25))
	_check("efficient power plant reduces sun burn dps",
		SunRules.effective_burn_dps(sr * 1.02, sr, 0.4) < SunRules.effective_burn_dps(sr * 1.02, sr, 1.0))


func _test_exploration_and_lore() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.credits = 900000
	gs.buy_ship("magellan")
	gs.probes = 6

	var fr_name := String(Frontier.frontier_stars()[0]["name"])
	var fr_def := StarSystems.describe(fr_name)
	_check("unsurveyed frontier dossier is still stubbed", bool(SystemLore.dossier(fr_name, gs.surveyed_systems).get("uncharted", false)))

	var scan_res: Dictionary = gs.record_system_scan(fr_def)
	_check("system scan succeeds with payout", bool(scan_res["ok"]) and int(scan_res["value"]) > 0 and bool(scan_res["frontier"]))
	_check("repeat system scan pays 0", bool(gs.record_system_scan(fr_def)["already"]) and int(gs.record_system_scan(fr_def)["value"]) == 0)
	_check("surveyed frontier star unlocks SystemLore dossier",
		not bool(SystemLore.dossier(fr_name, gs.surveyed_systems).get("uncharted", false)))

	var body_name := "Survey Target"
	var probe_res: Dictionary = gs.record_body_probe(fr_name, body_name, {"habitable": true})
	_check("probe mapping consumes 1 probe and adds data", bool(probe_res["ok"]) and gs.probes == 5 and int(probe_res["value"]) > 400)
	_check("repeat probe on same body refused", not bool(gs.record_body_probe(fr_name, body_name, {"habitable": true})["ok"]))

	# Save round-trip of exploration state
	var snap := SaveGame.snapshot(gs)
	var rt: Variant = JSON.parse_string(JSON.stringify(snap))
	gs.reset_new_game()
	_check("exploration save applies", SaveGame.apply(gs, rt))
	_check("surveyed_systems and unsold_cartographics restored",
		gs.surveyed_systems.has(fr_name) and gs.unsold_cartographics.size() == 2)

	var cr0: int = gs.credits
	var sold: Dictionary = gs.sell_cartographics()
	_check("sell_cartographics pays credits and increments exploration_profit_total",
		int(sold["count"]) == 2 and int(sold["payout"]) > 0 and gs.credits == cr0 + int(sold["payout"]) and gs.exploration_profit_total == int(sold["payout"]))
	_check("unsold_cartographics cleared after sale", gs.unsold_cartographics.is_empty())
	gs.reset_new_game()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
