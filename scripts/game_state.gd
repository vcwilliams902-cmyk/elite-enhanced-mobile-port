extends Node

var credits: int = 1000
var cargo_cap: int = 20
var hull_hp: int = 78
var hull_max: int = 100
var shield_hp: int = 60
var shield_max: int = 100
var fuel_pct: int = 86
var station_name: String = "Pacifica Station"
var selected_star: String = "Wolf 359 (7.86 LY — Border Flare)"
var jump_target_id: String = ""  # starmap id of the chosen destination, from the system map
var jump_target_name: String = ""
var current_system: String = "Sol"  # starmap name of the system the ship is in (see StarSystems)
var plotted_route: Array[String] = []  # ordered star names from current_system to final destination
var kills: int = 0  # hostile ships destroyed
var market_day: int = 0  # moves on every jump; prices drift with it (see Economy)
var pending_flight: Dictionary = {}  # a saved place in space, for SpacePlayground to put the ship back at
var ship_blueprint: Dictionary = {}  # the hero ship as built in the block builder (BlockGrid.to_dict); empty = stock
var ship_config: Dictionary = {}     # commissioned Starship Creator config {hull, core, drive, livery}; empty = stock
var builder_mode: String = ""        # "hero_ship" when launched from in-game dry dock
var builder_return_scene: String = "" # scene to return to when leaving BlockBuilder

var cargo: Dictionary = {
	"Food": 2,
	"Textiles": 0,
	"Alloys": 1,
	"Silicates": 0,
	"Core Crystals": 0,
	"Computers": 0,
	"Medical Isotopes": 0,
	"Luxuries": 0,
	"Artifacts": 0,
	"Battle Weapons": 0,
	"Narcotics": 0,
}

## Total credits spent on the tons currently held in cargo[item] (mined goods add 0 cost basis).
var cargo_cost_basis: Dictionary = {
	"Food": 36,
	"Alloys": 75,
}

## Tons already bought from stations today: "system|day|item" -> qty_bought.
var market_bought_today: Dictionary = {}

## Cumulative net trade profit (feeds Elite pilot rank alongside kills and contracts).
var trade_profit_total: int = 0

## Freelancer-style faction standings (-100 to +100).
var faction_rep: Dictionary = {
	"TERRAN": 10,
	"CRIMSON": -5,
	"ERANI": 5,
	"FREEPORT": 0,
}

## Allied / rival spillover when one faction's standing changes.
const FACTION_SPILLOVER := {
	"TERRAN": {"ERANI": 0.35, "FREEPORT": -0.40, "CRIMSON": -0.30},
	"ERANI": {"TERRAN": 0.35, "CRIMSON": -0.25, "FREEPORT": -0.20},
	"CRIMSON": {"TERRAN": -0.35, "ERANI": -0.25, "FREEPORT": 0.25},
	"FREEPORT": {"TERRAN": -0.45, "CRIMSON": 0.25, "ERANI": -0.20},
}

## Persistent build-materials stockpile banked from mined cargo while docked.
var build_materials: Dictionary = {
	"Alloys": 0,
	"Silicates": 0,
	"Core Crystals": 0,
}

## Accepted BBS trade/mining/patrol/courier/vip/smuggle contracts (see Economy.generate_contracts).
var active_contracts: Array[Dictionary] = []
var completed_contracts: int = 0
var hired_crew: Array[String] = []

## Legacy mission list kept for backward compatibility with older saves/tests.
var missions: Array[Dictionary] = [
	{"title": "Coalition Patrol: Wolf 359 Perimeter", "reward": 580, "accepted": false},
	{"title": "DCT Liaison: Earth Curios -> Tau Ceti", "reward": 720, "accepted": false},
	{"title": "Atlantis-Tech: Pre-Dryas Alloy Escort", "reward": 1200, "accepted": false},
]

var parts: Array[Dictionary] = [
	{"name": "Pulse Laser Mk II", "cost": 650, "owned": false, "upgrade_key": "laser", "min_tech": 6},
	{"name": "Shield Booster (+40)", "cost": 520, "owned": false, "upgrade_key": "shield", "min_tech": 7},
	{"name": "Cargo Rack (+10t)", "cost": 400, "owned": false, "upgrade_key": "cargo", "min_tech": 3},
	{"name": "Fuel Scoop", "cost": 350, "owned": false, "upgrade_key": "scoop", "min_tech": 4},
	{"name": "Trade Scanner Mk I", "cost": 480, "owned": false, "upgrade_key": "scanner", "min_tech": 5},
	{"name": "ECM Countermeasure", "cost": 820, "owned": false, "upgrade_key": "ecm", "min_tech": 9},
	{"name": "Military Pulse Laser", "cost": 1650, "owned": false, "upgrade_key": "mil_laser", "min_tech": 12},
]

var star_routes: Array[String] = [
	"Sol / Pacifica Station (Current Berth)",
	"Alpha Centauri (4.37 LY — Terran Core)",
	"Wolf 359 (7.86 LY — Border Flare)",
	"Sirius (8.60 LY — High-Tech Outpost)",
	"Tau Ceti (11.90 LY — Agricultural Ring)",
	"40 Eridani (16.30 LY — Erani Enclave)",
]

var video_preset: int = 0
var spawn_in_ship: bool = false  # entry flags for SpacePlayground: start on foot with the ship docked on its pad
var spawn_in_promenade: bool = false
var spawn_at_berth: bool = false
var spawn_ship_deck: int = 6
var launched_from_dock: bool = false
var spawn_docked_in_hangar: bool = false  # space scene starts in the cockpit with the ship docked on Pad 0
var ship_location_mode: String = "DOCKED_STATION"  # "DOCKED_STATION" or "IN_SPACE"
var saved_space_pos: Vector3 = Vector3(4800.0, 1900.0, 20800.0)
var saved_space_basis: Basis = Basis.IDENTITY
var saved_space_wp_idx: int = 0
var resume_space_coords: bool = false


## Settings that belong to the player, not to a commander: a new game keeps them.
const KEEP_ON_NEW_GAME := ["video_preset"]


## A fresh commander: every variable back to the value it starts with, read off a new instance of this script.
func reset_new_game() -> void:
	var fresh: Object = (get_script() as GDScript).new()
	for p in get_property_list():
		if not (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var prop := String(p["name"])
		if prop in KEEP_ON_NEW_GAME:
			continue
		var v: Variant = fresh.get(prop)
		if v is Array or v is Dictionary:
			v = v.duplicate(true)
		set(prop, v)
	fresh.free()


func _ready() -> void:
	# Pick up where the player left off. Not in headless runs, so tests start from a clean ship.
	if DisplayServer.get_name() != "headless" and SaveGame.exists():
		SaveGame.load_game(self)


## Price to buy a ton here, now.
func buy_price(item: String) -> int:
	return Economy.buy_price(current_system, item, market_day)


## What a ton fetches here, now.
func sell_price(item: String) -> int:
	return Economy.sell_price(current_system, item, market_day)


func total_cargo() -> int:
	var sum := 0
	for k in cargo.keys():
		sum += int(cargo[k])
	return sum


func free_cargo() -> int:
	return maxi(0, cargo_cap - total_cargo())


## Average purchase cost per ton currently held (0 if mined or empty).
func avg_cost(item: String) -> int:
	var held := int(cargo.get(item, 0))
	if held <= 0:
		return 0
	return roundi(float(cargo_cost_basis.get(item, 0)) / float(held))


## Remaining station stock (in tons) available to buy today at current_system.
func available_stock(item: String) -> int:
	var base_stock := Economy.daily_stock(current_system, item, market_day)
	var key := "%s|%d|%s" % [current_system, market_day, item]
	var bought := int(market_bought_today.get(key, 0))
	return maxi(0, base_stock - bought)


## Buy up to `qty` tons of `item` at current system's price, respecting finite daily station stock.
## Returns actual tons bought.
func buy_cargo(item: String, qty: int) -> int:
	if qty <= 0 or not cargo.has(item):
		return 0
	var unit := buy_price(item)
	if unit <= 0:
		return 0
	var stock := available_stock(item)
	if stock <= 0:
		return 0
	var max_afford := credits / unit
	var actual := mini(qty, mini(stock, mini(max_afford, free_cargo())))
	if actual <= 0:
		return 0
	var spent := actual * unit
	credits -= spent
	cargo[item] = int(cargo[item]) + actual
	cargo_cost_basis[item] = int(cargo_cost_basis.get(item, 0)) + spent
	var key := "%s|%d|%s" % [current_system, market_day, item]
	market_bought_today[key] = int(market_bought_today.get(key, 0)) + actual
	return actual


## Sell up to `qty` tons of `item` at current system's price.
## Returns {"qty": actual, "revenue": rev, "profit": rev - basis_removed}.
func sell_cargo(item: String, qty: int) -> Dictionary:
	var held := int(cargo.get(item, 0))
	var actual := mini(maxi(0, qty), held)
	if actual <= 0:
		return {"qty": 0, "revenue": 0, "profit": 0}
	var unit := sell_price(item)
	var rev := actual * unit
	var basis := int(cargo_cost_basis.get(item, 0))
	var basis_removed := basis if actual >= held else roundi(float(basis) * float(actual) / float(held))
	var profit := rev - basis_removed
	credits += rev
	if profit > 0:
		trade_profit_total += profit
	cargo[item] = held - actual
	cargo_cost_basis[item] = maxi(0, basis - basis_removed)
	return {"qty": actual, "revenue": rev, "profit": profit}


## Add mined/scooped resources into the unified cargo hold (0 credit cost basis). Returns actual tons added.
func add_mined_cargo(item: String, qty: int) -> int:
	if qty <= 0:
		return 0
	if not cargo.has(item):
		cargo[item] = 0
	var actual := mini(qty, free_cargo())
	if actual <= 0:
		return 0
	cargo[item] = int(cargo[item]) + actual
	return actual


## Bank raw mined materials from the ship's cargo hold into the persistent build-materials stockpile.
## Returns actual tons banked.
func bank_material(item: String, qty: int) -> int:
	if not Economy.is_raw_material(item):
		return 0
	var held := int(cargo.get(item, 0))
	var actual := mini(maxi(0, qty), held)
	if actual <= 0:
		return 0
	var basis := int(cargo_cost_basis.get(item, 0))
	var basis_removed := basis if actual >= held else roundi(float(basis) * float(actual) / float(held))
	cargo[item] = held - actual
	cargo_cost_basis[item] = maxi(0, basis - basis_removed)
	build_materials[item] = int(build_materials.get(item, 0)) + actual
	return actual


func has_contract(contract_id: String) -> bool:
	for c in active_contracts:
		if String(c.get("id", "")) == contract_id:
			return true
	return false


func accept_contract(contract: Dictionary) -> bool:
	var cid := String(contract.get("id", ""))
	if cid == "" or has_contract(cid):
		return false
	var copy := contract.duplicate(true)
	if String(copy.get("kind", "")) == "patrol":
		copy["kills_start"] = kills
	active_contracts.append(copy)
	return true


func abandon_contract(contract_id: String) -> void:
	for i in range(active_contracts.size() - 1, -1, -1):
		if String(active_contracts[i].get("id", "")) == contract_id:
			active_contracts.remove_at(i)
			return


## True if `contract` can be turned in right now at `current_system`.
func can_turn_in_contract(contract: Dictionary) -> bool:
	var kind := String(contract.get("kind", ""))
	var dest := String(contract.get("dest_system", ""))
	if dest != "" and dest != current_system:
		return false
	if kind == "mining" or kind == "delivery" or kind == "smuggle":
		var item := String(contract.get("item", ""))
		var qty := int(contract.get("qty", 0))
		return qty > 0 and int(cargo.get(item, 0)) >= qty
	if kind == "courier" or kind == "vip":
		return dest != "" and dest == current_system
	if kind == "patrol":
		var need := int(contract.get("kills_needed", 0))
		var start := int(contract.get("kills_start", 0))
		return need > 0 and (kills - start) >= need
	return false


## Turn in an eligible active contract: deducts delivered cargo (if any), pays credits, awards faction rep, clears.
func turn_in_contract(contract_id: String) -> int:
	for i in active_contracts.size():
		var c := active_contracts[i]
		if String(c.get("id", "")) != contract_id:
			continue
		if not can_turn_in_contract(c):
			return 0
		var kind := String(c.get("kind", ""))
		if kind == "mining" or kind == "delivery" or kind == "smuggle":
			var item := String(c.get("item", ""))
			var qty := int(c.get("qty", 0))
			var held := int(cargo.get(item, 0))
			var basis := int(cargo_cost_basis.get(item, 0))
			var basis_removed := basis if qty >= held else roundi(float(basis) * float(qty) / float(maxi(1, held)))
			cargo[item] = maxi(0, held - qty)
			cargo_cost_basis[item] = maxi(0, basis - basis_removed)
		var reward := int(c.get("reward", 0))
		credits += reward
		completed_contracts += 1
		var fac := String(c.get("faction", ""))
		var rep_gain := int(c.get("rep_reward", 0))
		if fac != "" and rep_gain != 0:
			adjust_faction_rep(fac, rep_gain)
		active_contracts.remove_at(i)
		return reward
	return 0


## Adjust standing with `faction_id` (-100..+100) and apply Freelancer-style allied/rival spillover.
func adjust_faction_rep(faction_id: String, delta: int) -> void:
	var fid := faction_id.to_upper()
	if not faction_rep.has(fid) or delta == 0:
		return
	faction_rep[fid] = clampi(int(faction_rep[fid]) + delta, -100, 100)
	var spill: Dictionary = FACTION_SPILLOVER.get(fid, {})
	for other_id: String in spill.keys():
		if not faction_rep.has(other_id):
			continue
		var s_delta := roundi(float(delta) * float(spill[other_id]))
		if s_delta != 0:
			faction_rep[other_id] = clampi(int(faction_rep[other_id]) + s_delta, -100, 100)


func faction_standing_label(faction_id: String) -> String:
	var val := int(faction_rep.get(faction_id.to_upper(), 0))
	if val >= 50:
		return "ALLIED"
	if val >= 15:
		return "FRIENDLY"
	if val <= -50:
		return "HOSTILE"
	if val <= -15:
		return "UNFRIENDLY"
	return "NEUTRAL"


## Classic Elite pilot rank driven by combat kills, completed contracts, and net trade profit.
## Elite's ladder: [rank, score needed]. Score = kills x 12 + contracts x 10 + trade profit / 400.
const RANKS := [
	["HARMLESS", 0],
	["MOSTLY HARMLESS", 8],
	["POOR", 24],
	["AVERAGE", 55],
	["COMPETENT", 110],
	["DANGEROUS", 210],
	["DEADLY", 360],
	["ELITE", 600],
]


func rank_score() -> int:
	return kills * 12 + completed_contracts * 10 + (trade_profit_total / 400)


func pilot_rank() -> String:
	return String(rank_progress()["rank"])


## Current rank, the next one and how far along the pilot is: {rank, next, score, floor, need, ratio}.
## next is "" and ratio 1.0 at ELITE.
func rank_progress() -> Dictionary:
	var score := rank_score()
	var i := 0
	while i + 1 < RANKS.size() and score >= int(RANKS[i + 1][1]):
		i += 1
	var floor_score := int(RANKS[i][1])
	if i + 1 >= RANKS.size():
		return {"rank": RANKS[i][0], "next": "", "score": score, "floor": floor_score, "need": floor_score, "ratio": 1.0}
	var need := int(RANKS[i + 1][1])
	return {
		"rank": RANKS[i][0],
		"next": RANKS[i + 1][0],
		"score": score,
		"floor": floor_score,
		"need": need,
		"ratio": clampf(float(score - floor_score) / float(need - floor_score), 0.0, 1.0),
	}


## True if `part` is stocked by the current system's Tech Level.
func is_part_available_here(part: Dictionary) -> bool:
	var min_tl := int(part.get("min_tech", 1))
	return Economy.tech_level(current_system) >= min_tl


func ready_contracts_here() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in active_contracts:
		if can_turn_in_contract(c):
			out.append(c)
	return out


func active_mission_count() -> int:
	var count := active_contracts.size()
	for m in missions:
		if bool(m.get("accepted", false)):
			count += 1
	return count


func is_upgrade_owned(key: String) -> bool:
	for p in parts:
		if String(p.get("upgrade_key", "")) == key and bool(p.get("owned", false)):
			return true
	return false


func hull_ratio() -> float:
	return clampf(float(hull_hp) / float(maxi(1, hull_max)), 0.0, 1.0)


func shield_ratio() -> float:
	return clampf(float(shield_hp) / float(maxi(1, shield_max)), 0.0, 1.0)


func apply_hull_damage(amount: int) -> void:
	if amount <= 0:
		return
	var rem := amount
	if shield_hp > 0:
		var absorbed := mini(shield_hp, rem)
		shield_hp -= absorbed
		rem -= absorbed
	if rem > 0:
		hull_hp = maxi(0, hull_hp - rem)


## The next jump-gate destination along plotted_route from current_system, or "".
func next_route_hop() -> String:
	if plotted_route.size() < 2:
		return ""
	var idx := plotted_route.find(current_system)
	if idx < 0 or idx >= plotted_route.size() - 1:
		return ""
	return plotted_route[idx + 1]


## Trim completed hops once the ship arrives in current_system; clears route on final arrival.
func advance_route() -> void:
	var idx := plotted_route.find(current_system)
	if idx < 0:
		plotted_route.clear()
		return
	if idx >= plotted_route.size() - 1:
		plotted_route.clear()
		return
	if idx > 0:
		plotted_route = plotted_route.slice(idx)
