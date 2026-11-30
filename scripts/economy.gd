class_name Economy
extends RefCounted

## What each system makes and wants, and so what a ton of anything costs there. Everything is seeded from the
## system's name, so a market is the same on every launch and in every save. Prices drift with the market day
## (GameState.market_day, which moves on every jump), so a route that paid last week may not today.

const COMMODITIES := ["Food", "Textiles", "Alloys", "Silicates", "Core Crystals", "Computers", "Luxuries", "Artifacts"]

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
	"Luxuries": 220,
	"Artifacts": 480,
}

## How much a system of each kind makes (-) or wants (+) of a good, in steps of about 17% of the base price.
## A system that makes it sells it cheap. One that wants it pays well.
const KINDS := {
	"Agricultural": {"Food": -3, "Textiles": -1, "Alloys": 1, "Silicates": 0, "Core Crystals": 1, "Computers": 2, "Luxuries": 1, "Artifacts": 0},
	"Industrial": {"Food": 2, "Textiles": 1, "Alloys": -3, "Silicates": -1, "Core Crystals": 2, "Computers": -1, "Luxuries": 1, "Artifacts": 0},
	"Mining": {"Food": 2, "Textiles": 1, "Alloys": -2, "Silicates": -3, "Core Crystals": -2, "Computers": 2, "Luxuries": 1, "Artifacts": 1},
	"High-Tech": {"Food": 1, "Textiles": 0, "Alloys": 1, "Silicates": 2, "Core Crystals": 3, "Computers": -3, "Luxuries": -1, "Artifacts": 1},
	"Tourist": {"Food": 1, "Textiles": -2, "Alloys": 0, "Silicates": 1, "Core Crystals": 1, "Computers": 0, "Luxuries": 3, "Artifacts": -1},
}
const KIND_NAMES := ["Agricultural", "Industrial", "Mining", "High-Tech", "Tourist"]

## Systems whose economy is fixed by the story.
const FIXED := {
	"Sol": "Tourist",
	"Rigil Kentaurus": "Agricultural",
	"Wolf 359": "Mining",
}

const STEP := 0.17
const DRIFT := 0.09          # the day-to-day wobble, either way
const SPREAD := 0.08         # what the station keeps: you sell for this much under what you buy at
const PRICE_FLOOR := 2


## True if this commodity is a mineable raw resource that can also be banked into build materials.
static func is_raw_material(item: String) -> bool:
	return RAW_MATERIALS.has(item)


## The kind of economy a system has.
static func kind_of(system: String) -> String:
	if FIXED.has(system):
		return String(FIXED[system])
	return KIND_NAMES[absi(hash("economy:" + system)) % KIND_NAMES.size()]


## Technology level 1 to 10. Sets which equipment a station stocks, once there is any to stock.
static func tech_level(system: String) -> int:
	if system == "Sol":
		return 9
	return 1 + absi(hash("tech:" + system)) % 10


## Raw supply/demand step (-3 = major export, +3 = major import/demand).
static func demand_step(system: String, item: String) -> int:
	return int(Dictionary(KINDS[kind_of(system)]).get(item, 0))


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
		if demand_step(system, item) <= -1:
			out.append(item)
	out.sort_custom(func(a: String, b: String) -> bool: return demand_step(system, a) < demand_step(system, b))
	return out


## Commodities this system pays a premium for (step >= 1), highest demand first.
static func imports_of(system: String) -> Array[String]:
	var out: Array[String] = []
	for item in COMMODITIES:
		if demand_step(system, item) >= 1:
			out.append(item)
	out.sort_custom(func(a: String, b: String) -> bool: return demand_step(system, a) > demand_step(system, b))
	return out


## Best profitable trade goods buying at from_system and selling at to_system on a given market day.
static func best_trades(from_system: String, to_system: String, day: int, limit: int = 3) -> Array[Dictionary]:
	if from_system == to_system:
		return []
	var rows: Array[Dictionary] = []
	for item in COMMODITIES:
		var buy := buy_price(from_system, item, day)
		var sell := sell_price(to_system, item, day)
		var profit := sell - buy
		if profit > 0:
			rows.append({"item": item, "buy": buy, "sell": sell, "profit": profit})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["profit"]) > int(b["profit"]))
	if rows.size() > limit:
		rows.resize(limit)
	return rows


## Mid price of a good in a system on a market day, before the station's cut.
static func mid_price(system: String, item: String, day: int) -> int:
	var base := float(BASE.get(item, 10))
	var step := float(demand_step(system, item))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s|%d" % [system, item, day])
	var wobble := rng.randf_range(-DRIFT, DRIFT)
	return maxi(PRICE_FLOOR, roundi(base * (1.0 + step * STEP + wobble)))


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
	return "%s  ·  TECH %d" % [kind_of(system).to_upper(), tech_level(system)]


## Deterministic BBS contracts posted at a station on a given market day.
## Kinds:
##   "mining"   - mine/supply raw resources to this station
##   "delivery" - haul a commodity to a nearby inhabited station
##   "patrol"   - destroy hostiles and claim bounty at any station
static func generate_contracts(system: String, day: int, neighbor_systems: Array = []) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("bbs|%s|%d" % [system, day])
	var theme := StationTheme.for_system(system)
	var clients: Array = theme.get("clients", ["Port Authority"])
	var prefixes: Dictionary = theme.get("mission_prefix", {})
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
	var del_item := String(trades[0]["item"]) if not trades.is_empty() else String(COMMODITIES[rng.randi() % COMMODITIES.size()])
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
		"kills_needed": kills_needed,
		"origin_system": system,
		"dest_system": "",
		"reward": patrol_reward,
	})

	return out
