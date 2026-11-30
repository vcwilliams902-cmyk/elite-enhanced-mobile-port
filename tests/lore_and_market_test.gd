extends SceneTree

## Verifies SystemLore (governments, derived tech levels, illegal goods, Goat-Soup blurbs, newsfeed),
## upgraded Economy (finite stock, contraband, rumors, route hints, FE2 special contracts),
## and GameState/SaveGame (faction rep spillover, Elite pilot rank, stock tracking, tech-gated parts).
## Run: godot --headless --path <project> --script res://tests/lore_and_market_test.gd

var failures := 0


func _initialize() -> void:
	_lore_and_governments()
	_market_stock_and_legality()
	_faction_rep_rank_and_special_contracts()
	_save_round_trip()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _lore_and_governments() -> void:
	_check("Sol is Coalition Democracy", SystemLore.government_id("Sol") == "COALITION_DEMOCRACY")
	_check("Barnard's Star is Freeport", SystemLore.government_id("Barnard's Star") == "FREEPORT_ANARCHY")
	_check("Wolf 359 is Clan Hold", SystemLore.government_id("Wolf 359") == "CLAN_HOLD")
	_check("Sol TL > Wolf 359 TL", SystemLore.tech_level("Sol") > SystemLore.tech_level("Wolf 359"))
	_check("Narcotics illegal in Sol", SystemLore.is_illegal("Sol", "Narcotics"))
	_check("Narcotics legal in Barnard's Star", not SystemLore.is_illegal("Barnard's Star", "Narcotics"))
	_check("Battle Weapons legal in Wolf 359", not SystemLore.is_illegal("Wolf 359", "Battle Weapons"))

	var sol_blurb := SystemLore.blurb("Sol")
	_check("Sol has curated anchor lore", sol_blurb.find("Pacifica Station") >= 0)
	var soup_a := SystemLore.blurb("Luyten 726-8")
	var soup_b := SystemLore.blurb("Luyten 726-8")
	_check("Goat-Soup lore is deterministic and non-empty", soup_a == soup_b and soup_a.length() > 40, soup_a)

	var feed := SystemLore.news_feed("Sol", 2, StarSystems.links("Sol"))
	_check("Newsfeed returns local/neighbor dispatches", feed.size() >= 2, str(feed.size()))


func _market_stock_and_legality() -> void:
	var gs = root.get_node("GameState")
	gs.credits = 5000
	gs.cargo_cap = 30
	for k in gs.cargo.keys():
		gs.cargo[k] = 0
	gs.cargo_cost_basis.clear()
	gs.market_bought_today.clear()
	gs.current_system = "Sol"
	gs.market_day = 1

	_check("Illegal goods have 0 stock in Sol", gs.available_stock("Narcotics") == 0)
	_check("Cannot buy illegal Narcotics in Sol", gs.buy_cargo("Narcotics", 1) == 0)

	gs.current_system = "Rigil Kentaurus"
	var initial_stock: int = gs.available_stock("Food")
	_check("Agricultural world has healthy Food stock", initial_stock >= 12, str(initial_stock))
	var bought: int = gs.buy_cargo("Food", 5)
	_check("Buying Food depletes daily station stock", bought == 5 and gs.available_stock("Food") == initial_stock - 5)

	var hint := Economy.best_sell_destination("Rigil Kentaurus", "Food", 1, ["Sol", "Wolf 359"])
	_check("Route hint finds profitable neighbor for Food", not hint.is_empty() and int(hint["profit"]) > 0)

	# Tech-level gating on outfitting parts
	gs.current_system = "Wolf 359"
	var mil_laser := {}
	for p in gs.parts:
		if String(p.get("upgrade_key", "")) == "mil_laser":
			mil_laser = p
	_check("Military Pulse Laser unavailable at low-TL Wolf 359", not mil_laser.is_empty() and not gs.is_part_available_here(mil_laser))
	gs.current_system = "Sol"
	_check("Military Pulse Laser available at TL 12 Sol", gs.is_part_available_here(mil_laser))


func _faction_rep_rank_and_special_contracts() -> void:
	var gs = root.get_node("GameState")
	gs.kills = 0
	gs.completed_contracts = 0
	gs.trade_profit_total = 0
	gs.active_contracts.clear()
	gs.faction_rep = {"TERRAN": 0, "CRIMSON": 0, "ERANI": 0, "FREEPORT": 0}
	_check("Fresh pilot rank is HARMLESS", gs.pilot_rank() == "HARMLESS")

	gs.adjust_faction_rep("TERRAN", 20)
	_check("Terran rep increases", int(gs.faction_rep["TERRAN"]) == 20 and gs.faction_standing_label("TERRAN") == "FRIENDLY")
	_check("Freelancer spillover boosts Erani and lowers Freeport", int(gs.faction_rep["ERANI"]) > 0 and int(gs.faction_rep["FREEPORT"]) < 0)

	# 4th special FE2 contract when include_special = true
	var board := Economy.generate_contracts("Sol", 0, ["Rigil Kentaurus", "Wolf 359", "Sirius"], true)
	_check("BBS with include_special generates 4 contracts", board.size() == 4)
	var sp: Dictionary = board[3]
	var sp_kind := String(sp.get("kind", ""))
	_check("4th contract is courier/vip/smuggle", sp_kind in ["courier", "vip", "smuggle"], sp_kind)
	if sp_kind == "courier" or sp_kind == "vip":
		gs.current_system = "Sol"
		_check("Accept special contract", gs.accept_contract(sp))
		_check("Cannot turn in before arriving at dest", not gs.can_turn_in_contract(sp))
		gs.current_system = String(sp["dest_system"])
		_check("Ready to turn in on arrival", gs.can_turn_in_contract(sp))
		var pay: int = gs.turn_in_contract(String(sp["id"]))
		_check("Special contract pays out", pay == int(sp["reward"]))


func _save_round_trip() -> void:
	var gs = root.get_node("GameState")
	gs.trade_profit_total = 4800
	gs.faction_rep["TERRAN"] = 42
	gs.faction_rep["FREEPORT"] = -18
	gs.market_bought_today["Sol|1|Textiles"] = 6
	var snap := SaveGame.snapshot(gs, {})
	var parsed: Variant = JSON.parse_string(JSON.stringify(snap))
	gs.trade_profit_total = 0
	gs.faction_rep["TERRAN"] = 0
	gs.faction_rep["FREEPORT"] = 0
	gs.market_bought_today.clear()
	_check("Save applies cleanly", SaveGame.apply(gs, parsed))
	_check("trade_profit_total restored", gs.trade_profit_total == 4800)
	_check("faction_rep restored", int(gs.faction_rep["TERRAN"]) == 42 and int(gs.faction_rep["FREEPORT"]) == -18)
	_check("market_bought_today restored", int(gs.market_bought_today.get("Sol|1|Textiles", 0)) == 6)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  PASS: %s" % label)
	else:
		failures += 1
		print("  FAIL: %s%s" % [label, (" — " + detail) if detail != "" else ""])
