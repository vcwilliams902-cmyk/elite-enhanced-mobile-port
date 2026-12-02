class_name Economy
extends RefCounted

## What each system makes and wants, and so what a ton of anything costs there. Everything is seeded from the
## system's name, so a market is the same on every launch and in every save. Prices drift with the market day
## (GameState.market_day, which moves on every jump) and react to daily Freelancer-style rumors/spikes.

const COMMODITIES := [
	"Food",
	"Textiles",
	"Alloys",
	"Silicates",
	"Core Crystals",
	"Computers",
	"Medical Isotopes",
	"Luxuries",
	"Artifacts",
	"Battle Weapons",
	"Narcotics",
]

## Raw resources that can be mined in asteroid/ring zones and banked into the build-materials stash at dock.
const RAW_MATERIALS := ["Alloys", "Silicates", "Core Crystals"]

## Base price in credits per ton.
const BASE := {
	"Food": 18,
	"Textiles": 26,
	"Alloys": 75,
	"Silicates": 58,
	"Core Crystals": 195,
	"Computers": 140,
	"Medical Isotopes": 165,
	"Luxuries": 220,
	"Artifacts": 480,
	"Battle Weapons": 290,
	"Narcotics": 340,
}

## Freelancer-style 1-line commodity infocards so pilots can read the trade triangle without spreadsheets.
const COMMODITY_INFO := {
	"Food": "Hydroponic staples. Cheap in Agricultural rings; wanted in Mining & Industrial hubs.",
	"Textiles": "Spun fabrics & civic apparel. Cheap in Tourist/Agricultural hubs; wanted on frontier outposts.",
	"Alloys": "Refined hull metals. Mined in belts or bought at Industrial/Mining hubs; wanted by High-Tech yards.",
	"Silicates": "Optical glass & ring ice minerals. Cheap in Mining belts; prized by High-Tech fabs.",
	"Core Crystals": "Dense reactor lattice crystals. Mined in inner rings; top prices at High-Tech & Enclave hubs.",
	"Computers": "Avionics & helm processors. Exported by High-Tech cores; needed by Agricultural & Mining systems.",
	"Medical Isotopes": "Stabilized pharma tracers. Made in High-Tech & Agricultural worlds; vital in Industrial/Mining hubs.",
	"Luxuries": "Fine spirits, vintage media & art. Cheap in High-Tech cores; booming demand in Tourist arcologies.",
	"Artifacts": "Pre-Dryas relics & xeno curios. Rare finds; Erani Enclave & High-Tech curators pay top credits.",
	"Battle Weapons": "Military-grade sidearms & turret cores. Restricted in Terran/Erani cores; lucrative on the border.",
	"Narcotics": "Unregulated synth-stims. Illegal under Coalition/Corporate law; openly traded in Freeport havens.",
}

## How much a system of each kind makes (-) or wants (+) of a good, in steps of about 17% of the base price.
## A system that makes it sells it cheap. One that wants it pays well.
const KINDS := {
	"Agricultural": {
		"Food": -3, "Textiles": -1, "Alloys": 1, "Silicates": 0, "Core Crystals": 1,
		"Computers": 2, "Medical Isotopes": -1, "Luxuries": 1, "Artifacts": 0,
		"Battle Weapons": 1, "Narcotics": 2,
	},
	"Industrial": {
		"Food": 2, "Textiles": 1, "Alloys": -3, "Silicates": -1, "Core Crystals": 2,
		"Computers": -1, "Medical Isotopes": 2, "Luxuries": 1, "Artifacts": 0,
		"Battle Weapons": -2, "Narcotics": 1,
	},
	"Mining": {
		"Food": 2, "Textiles": 1, "Alloys": -2, "Silicates": -3, "Core Crystals": -2,
		"Computers": 2, "Medical Isotopes": 2, "Luxuries": 1, "Artifacts": 1,
		"Battle Weapons": 1, "Narcotics": 2,
	},
	"High-Tech": {
		"Food": 1, "Textiles": 0, "Alloys": 1, "Silicates": 2, "Core Crystals": 3,
		"Computers": -3, "Medical Isotopes": -2, "Luxuries": -1, "Artifacts": 2,
		"Battle Weapons": 0, "Narcotics": 2,
	},
	"Tourist": {
		"Food": 1, "Textiles": -2, "Alloys": 0, "Silicates": 1, "Core Crystals": 1,
		"Computers": 0, "Medical Isotopes": 0, "Luxuries": 3, "Artifacts": -1,
		"Battle Weapons": 2, "Narcotics": 3,
	},
}
const KIND_NAMES := ["Agricultural", "Industrial", "Mining", "High-Tech", "Tourist"]

## Systems whose economy is fixed by the story.
const FIXED := {
	"Sol": "Tourist",
	"Rigil Kentaurus": "Agricultural",
	"Wolf 359": "Mining",
	"Sirius": "High-Tech",
	"52Tau Cet": "Agricultural",
	"Ran": "High-Tech",
}

const STEP := 0.17
const DRIFT := 0.09          # the day-to-day wobble, either way
const SPREAD := 0.08         # what the station keeps: you sell for this much under what you buy at
const PRICE_FLOOR := 2


## True if this commodity is a mineable raw resource that can also be banked into build materials.
static func is_raw_material(item: String) -> bool:
	return RAW_MATERIALS.has(item)


## True if this commodity is illegal under the given system's government.
static func is_illegal(system: String, item: String) -> bool:
	return SystemLore.is_illegal(system, item)


## Short Freelancer-style commodity blurb.
static func commodity_info(item: String) -> String:
	return String(COMMODITY_INFO.get(item, ""))


## The kind of economy a system has.
static func kind_of(system: String) -> String:
	if FIXED.has(system):
		return String(FIXED[system])
	return KIND_NAMES[absi(hash("economy:" + system)) % KIND_NAMES.size()]


## Elite-style Technology Level 1 to 15 (derived from economy + government). Gates station outfitting.
static func tech_level(system: String) -> int:
	return SystemLore.tech_level(system)


## Raw supply/demand step (-3 = major export, +3 = major import/demand).
static func demand_step(system: String, item: String) -> int:
	return int(Dictionary(KINDS[kind_of(system)]).get(item, 0))


## Daily Freelancer-style market rumor / price event for a system on a given day (occurs ~45% of days).
## Returns {} if quiet, or {"item", "kind" ("SURGE"/"GLUT"), "mult", "pct", "headline"}.
static func market_rumor(system: String, day: int) -> Dictionary:
	var h := absi(hash("rumor|%s|%d" % [system, day]))
	if h % 11 >= 5:
		return {}
	# Legal goods only for public market wires; keep Sol/Rigil Food baseline steady for core routes.
	var pool: Array[String] = []
	for item in COMMODITIES:
		if is_illegal(system, item):
			continue
		if item == "Food" and (system == "Sol" or system == "Rigil Kentaurus"):
			continue
		pool.append(item)
	if pool.is_empty():
		return {}
	var item := pool[(h / 11) % pool.size()]
	var is_surge := ((h / 97) % 3) != 0  # 2/3 shortages (buy opportunity elsewhere), 1/3 gluts
	var label := StarSystems.system_label(system)
	if is_surge:
		var reasons := ["relay storm delayed freighters", "orbital refit spike", "belt convoy hit by raiders", "civic festival demand"]
		var why := String(reasons[(h / 193) % reasons.size()])
		return {
			"item": item,
			"kind": "SURGE",
			"mult": 1.36,
			"pct": 36,
			"headline": "%s paying +36%% for %s (%s)." % [label, item, why],
		}
	var glut_reasons := ["bumper orbital yield", "bulk hauler offload", "warehouse clearance"]
	var gwhy := String(glut_reasons[(h / 193) % glut_reasons.size()])
	return {
		"item": item,
		"kind": "GLUT",
		"mult": 0.76,
		"pct": -24,
		"headline": "%s discounting %s -24%% (%s)." % [label, item, gwhy],
	}


## Finite daily stock (in tons) available to BUY at a station before player purchases today.
## Illegal goods are not stocked on the open exchange (0t), though smugglers can still sell them.
static func daily_stock(system: String, item: String, day: int) -> int:
	if is_illegal(system, item):
		return 0
	var step := demand_step(system, item)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("stock|%s|%s|%d" % [system, item, day])
	var base_qty: int
	if step <= -2:
		base_qty = rng.randi_range(22, 44)
	elif step == -1:
		base_qty = rng.randi_range(12, 26)
	elif step == 0:
		base_qty = rng.randi_range(6, 15)
	elif step == 1:
		base_qty = rng.randi_range(2, 8)
	else:
		base_qty = rng.randi_range(0, 4)
	var rumor := market_rumor(system, day)
	if not rumor.is_empty() and String(rumor["item"]) == item:
		if String(rumor["kind"]) == "SURGE":
			base_qty = maxi(0, base_qty / 3)
		else:
			base_qty += 14
	return base_qty


## Short UI tag for how a system prices an item relative to galactic base.
## kind: -1 = cheap export, 0 = average, +1 = high demand.
static func demand_tag(system: String, item: String) -> Dictionary:
	var step := demand_step(system, item)
	var pct := roundi(float(step) * STEP * 100.0)
	if step <= -2:
		return {"label": "EXPORT %d%%" % pct, "short": "EXPORT", "kind": -1, "pct": pct}
	if step >= 2:
		return {"label": "DEMAND +%d%%" % pct, "short": "DEMAND", "kind": 1, "pct": pct}
	if step == -1:
		return {"label": "SURPLUS %d%%" % pct, "short": "LOW", "kind": -1, "pct": pct}
	if step == 1:
		return {"label": "WANTED +%d%%" % pct, "short": "HIGH", "kind": 1, "pct": pct}
	return {"label": "AVG", "short": "AVG", "kind": 0, "pct": 0}


## Commodities this system produces cheaply (step <= -1), cheapest first.
static func exports_of(system: String) -> Array[String]:
	var out: Array[String] = []
	for item in COMMODITIES:
		if not is_illegal(system, item) and demand_step(system, item) <= -1:
			out.append(item)
	out.sort_custom(func(a: String, b: String) -> bool: return demand_step(system, a) < demand_step(system, b))
	return out


## Commodities this system pays a premium for (step >= 1), highest demand first.
static func imports_of(system: String) -> Array[String]:
	var out: Array[String] = []
	for item in COMMODITIES:
		if not is_illegal(system, item) and demand_step(system, item) >= 1:
			out.append(item)
	out.sort_custom(func(a: String, b: String) -> bool: return demand_step(system, a) > demand_step(system, b))
	return out


## Best profitable trade goods buying at from_system and selling at to_system on a given market day.
static func best_trades(from_system: String, to_system: String, day: int, limit: int = 3) -> Array[Dictionary]:
	if from_system == to_system:
		return []
	var rows: Array[Dictionary] = []
	for item in COMMODITIES:
		if is_illegal(from_system, item):
			continue
		var buy := buy_price(from_system, item, day)
		var sell := sell_price(to_system, item, day)
		var profit := sell - buy
		if profit > 0:
			rows.append({"item": item, "buy": buy, "sell": sell, "profit": profit})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["profit"]) > int(b["profit"]))
	if rows.size() > limit:
		rows.resize(limit)
	return rows


## Best linked neighbor to sell `item` bought at `from_system` today (Freelancer-style route hint).
static func best_sell_destination(from_system: String, item: String, day: int, neighbor_systems: Array = []) -> Dictionary:
	var neighbors := neighbor_systems if not neighbor_systems.is_empty() else StarSystems.links(from_system)
	var buy := buy_price(from_system, item, day)
	var best: Dictionary = {}
	var best_profit := 0
	for nb in neighbors:
		var ns := String(nb)
		if ns == from_system:
			continue
		var sell := sell_price(ns, item, day)
		var profit := sell - buy
		if profit > best_profit:
			best_profit = profit
			best = {
				"system": ns,
				"label": StarSystems.system_label(ns),
				"sell": sell,
				"profit": profit,
				"illegal_there": is_illegal(ns, item),
			}
	return best


## Mid price of a good in a system on a market day, before the station's cut.
static func mid_price(system: String, item: String, day: int) -> int:
	var base := float(BASE.get(item, 10))
	var step := float(demand_step(system, item))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s|%d" % [system, item, day])
	var wobble := rng.randf_range(-DRIFT, DRIFT)
	var price := base * (1.0 + step * STEP + wobble)
	# Contraband black-market risk premium when selling into strict systems.
	if is_illegal(system, item):
		price *= 1.28
	var rumor := market_rumor(system, day)
	if not rumor.is_empty() and String(rumor["item"]) == item:
		price *= float(rumor["mult"])
	return maxi(PRICE_FLOOR, roundi(price))


## What a ton costs you to buy.
static func buy_price(system: String, item: String, day: int) -> int:
	return maxi(PRICE_FLOOR, roundi(mid_price(system, item, day) * (1.0 + SPREAD * 0.5)))


## What a ton fetches. Always under the buy price in the same place, so shuffling goods on the spot loses money.
static func sell_price(system: String, item: String, day: int) -> int:
	var cut := roundi(mid_price(system, item, day) * (1.0 - SPREAD * 0.5))
	return maxi(1, mini(cut, buy_price(system, item, day) - 1))


## Fuel a jump of this length uses, in percent of a full tank. A full tank is about 33 light years of jumps.
const FUEL_PCT_PER_LY := 3.0


static func jump_fuel_pct(distance_ly: float) -> int:
	return maxi(1, ceili(distance_ly * FUEL_PCT_PER_LY))


## One line for a system's market, for the nav screen and the terminal header.
static func summary(system: String) -> String:
	var gov := SystemLore.government_info(system)
	return "%s  ·  %s  ·  TL %d" % [kind_of(system).to_upper(), String(gov["short"]), tech_level(system)]


## Deterministic BBS contracts posted at a station on a given market day.
## Kinds:
##   "mining"   - mine/supply raw resources to this station
##   "delivery" - haul a commodity to a nearby inhabited station
##   "patrol"   - destroy hostiles and claim bounty at any station
##   (when include_special = true, appends a 4th Frontier: Elite II style job):
##   "courier"  - zero-mass diplomatic/data pouch jump delivery
##   "vip"      - passenger charter to a nearby hub
##   "smuggle"  - high-risk contraband run (low-sec / Freeport systems)
static func generate_contracts(system: String, day: int, neighbor_systems: Array = [], include_special: bool = false) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("bbs|%s|%d" % [system, day])
	var theme := StationTheme.for_system(system)
	var clients: Array = theme.get("clients", ["Port Authority"])
	var prefixes: Dictionary = theme.get("mission_prefix", {})
	var sys_meta := GalaxyNetwork.system_info(system)
	var faction := String(sys_meta.get("faction", "TERRAN")).to_upper()
	var out: Array[Dictionary] = []

	# 1. Local Mining Supply Contract (always available so resource gathering pays off immediately)
	var raw_idx := rng.randi() % RAW_MATERIALS.size()
	var raw_item := String(RAW_MATERIALS[raw_idx])
	var raw_qty := rng.randi_range(2, 4) if raw_item == "Core Crystals" else rng.randi_range(3, 6)
	var raw_unit := sell_price(system, raw_item, day)
	var raw_reward := roundi(float(raw_unit * raw_qty) * 1.55) + 180
	var mine_prefix := String(prefixes.get("mining", "Mining Supply"))
	out.append({
		"id": "mine|%s|%d|%s" % [system, day, raw_item],
		"kind": "mining",
		"title": "%s: %dt %s -> %s" % [mine_prefix, raw_qty, raw_item, StarSystems.system_label(system)],
		"client": String(clients[rng.randi() % clients.size()]),
		"station_style": String(theme["style_id"]),
		"faction": faction,
		"rep_reward": 6,
		"item": raw_item,
		"qty": raw_qty,
		"origin_system": system,
		"dest_system": system,
		"reward": raw_reward,
	})

	# 2. Inter-System Trade Delivery Contract (pick an inhabited neighbor, fallback to Sol/Rigil/Wolf)
	var dest_candidates: Array[String] = []
	for n in neighbor_systems:
		var ns := String(n)
		if ns != system and bool(GalaxyNetwork.system_info(ns).get("inhabited", false)):
			dest_candidates.append(ns)
	if dest_candidates.is_empty():
		for fallback in ["Rigil Kentaurus", "Wolf 359", "Sirius", "Tau Ceti", "Sol"]:
			if fallback != system:
				dest_candidates.append(fallback)
	var dest := dest_candidates[rng.randi() % dest_candidates.size()]
	var trades := best_trades(system, dest, day, 3)
	var del_item := String(trades[0]["item"]) if not trades.is_empty() else String(COMMODITIES[rng.randi() % 8])
	var del_qty := rng.randi_range(2, 5)
	var del_unit := sell_price(dest, del_item, day)
	var del_reward := roundi(float(del_unit * del_qty) * 1.45) + 260
	var del_prefix := String(prefixes.get("delivery", "Trade Haul"))
	out.append({
		"id": "deliv|%s|%s|%d|%s" % [system, dest, day, del_item],
		"kind": "delivery",
		"title": "%s: %dt %s -> %s" % [del_prefix, del_qty, del_item, StarSystems.system_label(dest)],
		"client": String(clients[rng.randi() % clients.size()]),
		"station_style": String(theme["style_id"]),
		"faction": faction,
		"rep_reward": 8,
		"item": del_item,
		"qty": del_qty,
		"origin_system": system,
		"dest_system": dest,
		"reward": del_reward,
	})

	# 3. Patrol / Security Contract (clear hostiles in asteroid pockets or border lanes)
	var kills_needed := rng.randi_range(2, 4)
	var patrol_reward := kills_needed * 280 + 160
	var pat_prefix := String(prefixes.get("patrol", "Sector Security"))
	out.append({
		"id": "patrol|%s|%d" % [system, day],
		"kind": "patrol",
		"title": "%s: Eliminate %d Hostiles" % [pat_prefix, kills_needed],
		"client": String(clients[rng.randi() % clients.size()]),
		"station_style": String(theme["style_id"]),
		"faction": faction,
		"rep_reward": 12,
		"kills_needed": kills_needed,
		"origin_system": system,
		"dest_system": "",
		"reward": patrol_reward,
	})

	if include_special:
		var sp_dest := dest_candidates[(rng.randi() + 1) % dest_candidates.size()]
		var gov_id := SystemLore.government_id(system)
		if (gov_id == "FREEPORT_ANARCHY" or gov_id == "CLAN_HOLD") and (rng.randi() % 2 == 0):
			var sm_item := "Narcotics" if gov_id == "FREEPORT_ANARCHY" else "Battle Weapons"
			var sm_qty := rng.randi_range(2, 4)
			var sm_reward := roundi(float(sell_price(sp_dest, sm_item, day) * sm_qty) * 1.75) + 420
			out.append({
				"id": "smug|%s|%s|%d" % [system, sp_dest, day],
				"kind": "smuggle",
				"title": "Off-Manifest Run: %dt %s -> %s" % [sm_qty, sm_item, StarSystems.system_label(sp_dest)],
				"client": "Syndicate Fixer",
				"station_style": String(theme["style_id"]),
				"faction": "FREEPORT",
				"rep_reward": 14,
				"item": sm_item,
				"qty": sm_qty,
				"origin_system": system,
				"dest_system": sp_dest,
				"reward": sm_reward,
			})
		elif rng.randi() % 2 == 0:
			var vip_reward := rng.randi_range(420, 780)
			out.append({
				"id": "vip|%s|%s|%d" % [system, sp_dest, day],
				"kind": "vip",
				"title": "VIP Charter: Passage to %s" % StarSystems.system_label(sp_dest),
				"client": String(clients[rng.randi() % clients.size()]),
				"station_style": String(theme["style_id"]),
				"faction": faction,
				"rep_reward": 10,
				"origin_system": system,
				"dest_system": sp_dest,
				"reward": vip_reward,
			})
		else:
			var cour_reward := rng.randi_range(340, 620)
			out.append({
				"id": "cour|%s|%s|%d" % [system, sp_dest, day],
				"kind": "courier",
				"title": "Urgent Data Courier -> %s" % StarSystems.system_label(sp_dest),
				"client": String(clients[rng.randi() % clients.size()]),
				"station_style": String(theme["style_id"]),
				"faction": faction,
				"rep_reward": 9,
				"origin_system": system,
				"dest_system": sp_dest,
				"reward": cour_reward,
			})

	return out


const PATRON_FIRST_NAMES := [
	"Helena", "Marcus", "Taro", "Nadia", "Corvin", "Sora", "Darius", "Mei-Ling",
	"Tomasz", "Inez", "Gideon", "Amina", "Kieran", "Yuki", "Bram", "Leila",
]
const PATRON_LAST_NAMES := [
	"Voss", "Kowalski", "Sato", "Al-Mansoor", "Chen", "Lindqvist", "Okafor", "Reyes",
	"Nakamura", "Halvorsen", "Moreau", "Petrov", "castellano", "Bauer", "Takahashi", "Solis",
]
const PASSENGER_ROLES := {
	"HIGH": ["Coalition Envoy", "Charter Executive", "Enclave Scholar", "Ring-Yard Inspector"],
	"MIDDLE": ["Survey Botanist", "Trade Factor", "Med-Tech Specialist", "Avionics Engineer"],
	"BASIC": ["Belt Prospector", "Transit Colonist", "Off-Duty Deckhand", "Courier Runner"],
}


static func _inhabited_destinations(system: String, neighbor_systems: Array) -> Array[String]:
	var dest_candidates: Array[String] = []
	for n in neighbor_systems:
		var ns := String(n)
		if ns != system and bool(GalaxyNetwork.system_info(ns).get("inhabited", false)):
			dest_candidates.append(ns)
	if dest_candidates.is_empty():
		for fallback in ["Rigil Kentaurus", "Wolf 359", "Sirius", "52Tau Cet", "Barnard's Star", "Sol"]:
			if fallback != system:
				dest_candidates.append(fallback)
	return dest_candidates


## Traveller / SWN Patron Job Board: generates 2 tag-driven contracts shaped by the system's 2 World Tags,
## Law Level, and Travel Zone. Compatible with GameState.accept_contract / turn_in_contract.
static func generate_patron_jobs(system: String, day: int, neighbor_systems: Array = []) -> Array[Dictionary]:
	var wc := SystemLore.world_card(system)
	var tags: Array = wc.get("tags", [])
	if tags.is_empty():
		return []
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash("patron|%s|%d" % [system, day]))
	var theme := StationTheme.for_system(system)
	var sys_meta := GalaxyNetwork.system_info(system)
	var faction := String(sys_meta.get("faction", "TERRAN")).to_upper()
	var tzone := String(wc.get("travel_zone", "GREEN"))
	var zone_mult := 1.40 if tzone == "RED" else (1.20 if tzone == "AMBER" else 1.0)
	var dests := _inhabited_destinations(system, neighbor_systems)
	var out: Array[Dictionary] = []

	for idx in mini(2, tags.size()):
		var td: Dictionary = tags[idx]
		var tag_id := String(td.get("id", ""))
		var tag_name := String(td.get("name", "Frontier"))
		var kind := String(td.get("job_kind", "courier"))
		var role := String(td.get("patron_role", "Local Patron"))
		var hook := String(td.get("hook", "Priority local charter."))
		var pname := "%s %s" % [
			String(PATRON_FIRST_NAMES[rng.randi() % PATRON_FIRST_NAMES.size()]),
			String(PATRON_LAST_NAMES[rng.randi() % PATRON_LAST_NAMES.size()]).capitalize(),
		]
		var dest := dests[(rng.randi() + idx) % dests.size()]
		var c: Dictionary = {
			"id": "patron|%s|%d|%s" % [system, day, tag_id],
			"kind": kind,
			"is_patron": true,
			"patron_name": pname,
			"patron_role": role,
			"world_tag": tag_name,
			"brief": hook,
			"client": "%s (%s)" % [pname, role],
			"station_style": String(theme["style_id"]),
			"faction": "FREEPORT" if kind == "smuggle" else faction,
			"rep_reward": 12,
			"origin_system": system,
			"dest_system": dest,
		}
		match kind:
			"mining":
				var raw_item := String(RAW_MATERIALS[rng.randi() % RAW_MATERIALS.size()])
				var raw_qty := rng.randi_range(2, 4) if raw_item == "Core Crystals" else rng.randi_range(3, 5)
				var raw_rew := roundi(float(sell_price(system, raw_item, day) * raw_qty * 1.65 + 240) * zone_mult)
				c["item"] = raw_item
				c["qty"] = raw_qty
				c["dest_system"] = system
				c["reward"] = raw_rew
				c["title"] = "[%s] Source %dt %s" % [tag_name, raw_qty, raw_item]
			"delivery":
				var trades := best_trades(system, dest, day, 3)
				var del_item := String(trades[0]["item"]) if not trades.is_empty() else "Medical Isotopes"
				var del_qty := rng.randi_range(2, 4)
				var del_rew := roundi(float(sell_price(dest, del_item, day) * del_qty * 1.55 + 310) * zone_mult)
				c["item"] = del_item
				c["qty"] = del_qty
				c["reward"] = del_rew
				c["title"] = "[%s] Haul %dt %s -> %s" % [tag_name, del_qty, del_item, StarSystems.system_label(dest)]
			"smuggle":
				var sm_item := "Narcotics" if rng.randi() % 2 == 0 else "Battle Weapons"
				var sm_qty := rng.randi_range(2, 3)
				var sm_rew := roundi(float(sell_price(dest, sm_item, day) * sm_qty * 1.85 + 460) * zone_mult)
				c["item"] = sm_item
				c["qty"] = sm_qty
				c["rep_reward"] = 15
				c["reward"] = sm_rew
				c["title"] = "[%s] Off-Manifest %dt %s -> %s" % [tag_name, sm_qty, sm_item, StarSystems.system_label(dest)]
			"patrol":
				var kills_need := rng.randi_range(2, 4)
				c["kills_needed"] = kills_need
				c["dest_system"] = ""
				c["rep_reward"] = 14
				c["reward"] = roundi(float(kills_need * 320 + 220) * zone_mult)
				c["title"] = "[%s] Clear %d Hostile Contacts" % [tag_name, kills_need]
			_:
				c["kind"] = "courier"
				c["reward"] = roundi(float(rng.randi_range(420, 740)) * zone_mult)
				c["title"] = "[%s] Sealed Dispatch -> %s" % [tag_name, StarSystems.system_label(dest)]
		out.append(c)
	return out


## Traveller Berth Passengers: High (2 berths, premium fare), Middle (1 berth), and Basic (1 berth) charters.
static func generate_passengers(system: String, day: int, neighbor_systems: Array = []) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash("pax|%s|%d" % [system, day]))
	var sys_meta := GalaxyNetwork.system_info(system)
	var faction := String(sys_meta.get("faction", "TERRAN")).to_upper()
	var wc := SystemLore.world_card(system)
	var dests := _inhabited_destinations(system, neighbor_systems)
	var tiers := [
		{"tier": "HIGH", "berths": 2, "base": 680, "rep": 6},
		{"tier": "MIDDLE", "berths": 1, "base": 360, "rep": 4},
		{"tier": "BASIC", "berths": 1, "base": 210, "rep": 2},
	]
	var out: Array[Dictionary] = []
	var sp := String(wc.get("starport", "C"))
	var sp_mult := 1.15 if (sp == "A" or sp == "B") else 1.0
	for i in tiers.size():
		var t: Dictionary = tiers[i]
		var tier_id := String(t["tier"])
		var dest := dests[(rng.randi() + i) % dests.size()]
		var roles: Array = PASSENGER_ROLES[tier_id]
		var role := String(roles[rng.randi() % roles.size()])
		var pname := "%s %s" % [
			String(PATRON_FIRST_NAMES[rng.randi() % PATRON_FIRST_NAMES.size()]),
			String(PATRON_LAST_NAMES[rng.randi() % PATRON_LAST_NAMES.size()]).capitalize(),
		]
		var fare := roundi(float(int(t["base"]) + rng.randi_range(0, 140)) * sp_mult)
		out.append({
			"id": "pax|%s|%s|%d|%d" % [system, dest, day, i],
			"kind": "passenger",
			"tier": tier_id,
			"berths": int(t["berths"]),
			"passenger_name": pname,
			"passenger_role": role,
			"title": "%s Passage: %s (%s) -> %s" % [tier_id.capitalize(), pname, role, StarSystems.system_label(dest)],
			"origin_system": system,
			"dest_system": dest,
			"reward": fare,
			"faction": faction,
			"rep_reward": int(t["rep"]),
		})
	return out
