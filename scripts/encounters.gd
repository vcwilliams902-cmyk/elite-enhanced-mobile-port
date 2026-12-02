class_name Encounters
extends RefCounted

## Data-driven Star Trek / Freelancer subspace hail encounters & supercruise events.
## Templates:
##   "pirate_toll"     - Raider interdicts or hails demanding credits/cargo
##   "distress_beacon" - Stranded trader asking for 1t cargo or 10% fuel
##   "patrol_tip"      - Coalition/Enclave patrol sharing a rumor or offering a bounty hunt
##   "salvage_signal"  - Derelict cargo pod field with possible ambush


static func roll_encounter(system: String, cargo_tons: int, rng: RandomNumberGenerator, forced_kind: String = "") -> Dictionary:
	var meta := GalaxyNetwork.system_info(system)
	var fac := String(meta.get("faction", "TERRAN")).to_upper()
	var sec := String(meta.get("security", "MEDIUM")).to_upper()
	var kind := forced_kind
	if kind == "":
		var pool := ["distress_beacon", "patrol_tip", "salvage_signal"]
		if sec == "LOW" or sec == "ANARCHY" or cargo_tons > 0:
			pool.append("pirate_toll")
			if sec == "ANARCHY":
				pool.append("pirate_toll")
		kind = String(pool[rng.randi() % pool.size()])

	var sys_label := StarSystems.system_label(system)
	var seed_val := rng.randi_range(1000, 999999)
	match kind:
		"pirate_toll":
			var toll := maxi(150, roundi(float(maxi(1, cargo_tons)) * 35.0))
			var contact := NpcPortrait.profile_for_contract({"id": "hail_pir_%d" % seed_val, "kind": "smuggle", "client": "Raider Wing", "faction": "FREEPORT"}, system)
			return {
				"kind": "pirate_toll",
				"title": "SUBSPACE HAIL // RAIDER INTERDICTION",
				"sender": String(contact["contact_name"]),
				"faction": "FREEPORT",
				"profile": contact["profile"],
				"expression": "hostile",
				"body": "Cut your drive, captain! Drop %d CR or 2t of cargo in %s space and we let your hull stay in one piece." % [toll, sys_label],
				"toll_cr": toll,
				"system": system,
				"choices": [
					"PAY TOLL (%d CR)" % toll,
					"JETTISON 2T CARGO",
					"DEFY & ENGAGE",
				],
			}
		"distress_beacon":
			var reward := rng.randi_range(350, 620)
			var need_item := "Food" if rng.randi() % 2 == 0 else "Medical Isotopes"
			var contact := NpcPortrait.profile_for_contract({"id": "hail_dis_%d" % seed_val, "kind": "delivery", "client": "Merchant Vessel", "faction": fac}, system)
			return {
				"kind": "distress_beacon",
				"title": "DISTRESS BEACON // STRANDED TRADER",
				"sender": String(contact["contact_name"]),
				"faction": fac,
				"profile": contact["profile"],
				"expression": "stern",
				"body": "Mayday from freighter %s-7! Main injectors blew out near %s — spare 1t %s or 10%% fuel and we'll wire %d CR." % [sys_label.left(3).to_upper(), sys_label, need_item, reward],
				"reward": reward,
				"need_item": need_item,
				"system": system,
				"choices": [
					"SEND ASSISTANCE (1T %s OR 10%% FUEL -> +%d CR)" % [need_item.to_upper(), reward],
					"WISH THEM LUCK & MOVE ON",
					"SALVAGE THEIR HOLD (+2T ALLOYS, -REP)",
				],
			}
		"patrol_tip":
			var bonus := rng.randi_range(220, 380)
			var rumor := Economy.market_rumor(system, 0)
			var tip_line := String(rumor.get("headline", "Raider scouts spotted near the outer belt."))
			var contact := NpcPortrait.profile_for_contract({"id": "hail_pat_%d" % seed_val, "kind": "patrol", "client": "Sector Patrol", "faction": fac}, system)
			return {
				"kind": "patrol_tip",
				"title": "SECTOR PATROL // TACTICAL HAIL",
				"sender": String(contact["contact_name"]),
				"faction": fac,
				"profile": contact["profile"],
				"expression": "neutral",
				"body": "Patrol telemetry confirms %s\nWant a %d CR auxiliary bounty contract on a nearby hostile?" % [tip_line, bonus],
				"bonus": bonus,
				"system": system,
				"choices": [
					"ACCEPT BOUNTY INTERCEPT (+%d CR ON KILL)" % bonus,
					"ACKNOWLEDGE INTEL (+2 %s REP)" % fac,
				],
			}
		_:
			var items := ["Alloys", "Silicates", "Core Crystals"]
			var drop_item := String(items[rng.randi() % items.size()])
			var ambush := rng.randf() < 0.40
			var contact := NpcPortrait.profile_for_contract({"id": "hail_sal_%d" % seed_val, "kind": "mining", "client": "Flight Computer", "faction": fac}, system)
			return {
				"kind": "salvage_signal",
				"title": "SENSOR CONTACT // DERELICT PODS",
				"sender": "SENSORS // NAV",
				"faction": fac,
				"profile": contact["profile"],
				"expression": "neutral",
				"body": "Unclaimed cargo canisters drifting off the %s shipping lane (%s signature detected)." % [sys_label, drop_item],
				"item": drop_item,
				"ambush": ambush,
				"system": system,
				"choices": [
					"DROP TO SCOOP SALVAGE",
					"IGNORE & STAY ON COURSE",
				],
			}


## Apply the pilot's choice to `gs` (GameState) and return scene actions:
## {"toast": String, "tone": String, "spawn_hostiles": int, "spawn_salvage": Array[String]}
static func resolve_choice(enc: Dictionary, choice_idx: int, gs: Node) -> Dictionary:
	var kind := String(enc.get("kind", ""))
	var sys := String(enc.get("system", gs.current_system))
	var fac := String(enc.get("faction", "TERRAN"))
	if fac == "UNCLAIMED" or fac == "":
		fac = "TERRAN"
	match kind:
		"pirate_toll":
			var toll := int(enc.get("toll_cr", 150))
			if choice_idx == 0:
				if int(gs.credits) >= toll:
					gs.credits -= toll
					return {"toast": "PAID RAIDER TOLL (-%d CR) — STANDING DOWN" % toll, "tone": "", "spawn_hostiles": 0, "spawn_salvage": []}
				return {"toast": "INSUFFICIENT CREDITS — RAIDERS OPENING FIRE!", "tone": "warn", "spawn_hostiles": 1, "spawn_salvage": []}
			if choice_idx == 1:
				var dropped := 0
				for item in gs.cargo.keys():
					var held := int(gs.cargo[item])
					if held > 0:
						var take := mini(held, 2 - dropped)
						gs.cargo[item] = held - take
						dropped += take
						if dropped >= 2:
							break
				if dropped > 0:
					return {"toast": "JETTISONED %dT CARGO — RAIDERS DEPART" % dropped, "tone": "", "spawn_hostiles": 0, "spawn_salvage": []}
				return {"toast": "HOLD EMPTY — RAIDERS ATTACKING ANYWAY!", "tone": "warn", "spawn_hostiles": 1, "spawn_salvage": []}
			return {"toast": "WEAPONS FREE — RAIDER WING INBOUND!", "tone": "warn", "spawn_hostiles": 2 if String(GalaxyNetwork.system_info(sys).get("security", "")) == "ANARCHY" else 1, "spawn_salvage": []}

		"distress_beacon":
			var reward := int(enc.get("reward", 400))
			var need_item := String(enc.get("need_item", "Food"))
			if choice_idx == 0:
				if int(gs.cargo.get(need_item, 0)) >= 1:
					gs.cargo[need_item] = int(gs.cargo[need_item]) - 1
					gs.credits += reward
					gs.call("adjust_faction_rep", fac, 10)
					return {"toast": "TRANSFERRED 1T %s — PAID +%d CR (+10 %s)" % [need_item.to_upper(), reward, fac], "tone": "chime", "spawn_hostiles": 0, "spawn_salvage": []}
				if int(gs.fuel_pct) > 18:
					gs.fuel_pct -= 10
					gs.credits += reward
					gs.call("adjust_faction_rep", fac, 8)
					return {"toast": "TRANSFERRED 10%% FUEL — PAID +%d CR (+8 %s)" % [reward, fac], "tone": "chime", "spawn_hostiles": 0, "spawn_salvage": []}
				return {"toast": "NO SPARE %s OR FUEL TO TRANSFER" % need_item.to_upper(), "tone": "warn", "spawn_hostiles": 0, "spawn_salvage": []}
			if choice_idx == 2:
				gs.call("add_mined_cargo", "Alloys", 2)
				gs.call("adjust_faction_rep", "TERRAN", -12)
				return {"toast": "LOOTED WRECK (+2T ALLOYS · -12 TERRAN REP)", "tone": "warn", "spawn_hostiles": 0, "spawn_salvage": []}
			return {"toast": "CLOSED DISTRESS CHANNEL", "tone": "", "spawn_hostiles": 0, "spawn_salvage": []}

		"patrol_tip":
			if choice_idx == 0:
				var bonus := int(enc.get("bonus", 250))
				gs.credits += bonus
				gs.call("adjust_faction_rep", fac, 4)
				return {"toast": "INTERCEPT DISPATCHED (+%d CR RETAINER) — HOSTILE AHEAD" % bonus, "tone": "chime", "spawn_hostiles": 1, "spawn_salvage": []}
			gs.call("adjust_faction_rep", fac, 2)
			return {"toast": "PATROL INTEL LOGGED (+2 %s REP)" % fac, "tone": "chime", "spawn_hostiles": 0, "spawn_salvage": []}

		"salvage_signal":
			if choice_idx == 0:
				var item := String(enc.get("item", "Alloys"))
				var drops: Array[String] = [item, item, "Silicates" if item != "Silicates" else "Alloys"]
				var hostiles := 1 if bool(enc.get("ambush", false)) else 0
				var msg := "SALVAGE PODS ON SCANNER — FLY CLOSE TO SCOOP" + (" (AMBUSH!)" if hostiles > 0 else "")
				return {"toast": msg, "tone": "warn" if hostiles > 0 else "chime", "spawn_hostiles": hostiles, "spawn_salvage": drops}
			return {"toast": "IGNORED DERELICT SIGNAL", "tone": "", "spawn_hostiles": 0, "spawn_salvage": []}

	return {"toast": "", "tone": "", "spawn_hostiles": 0, "spawn_salvage": []}
