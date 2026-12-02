extends Node

## Headless presentation mode: 3D scenes subscribe to view_mode_changed and render
## the active view without owning career/mission state.
enum ViewMode { FLIGHT, PROMENADE, OUTPOST_VISTA }

signal view_mode_changed(new_mode: int, context: Dictionary)
signal rank_changed(new_rank: String, old_rank: String)
signal state_changed()

var view_mode: int = ViewMode.FLIGHT
var docked_location_id: String = ""
var docked_context: Dictionary = {}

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
var jump_destination: String = ""  # locked star name for FSD hyperspace jump ([J])
var current_system: String = "Sol"  # starmap name of the system the ship is in (see StarSystems)
var plotted_route: Array[String] = []  # ordered star names from current_system to final destination
var surveyed_systems: Dictionary = {}   # star_name -> {"scanned": true, "bodies": int, "mapped": Array}
var unsold_cartographics: Dictionary = {}  # key -> {"system", "label", "kind", "value"}
var exploration_profit_total: int = 0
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
var fines: Dictionary = {}  # faction_id -> credits owed in unpaid customs/crime fines

## Traveller Berth Passengers & Operating Upkeep Cycle (Step 5B).
const UPKEEP_CYCLE_DAYS := 4
const UPKEEP_PER_CREW := 120
var active_passengers: Array[Dictionary] = []
var upkeep_last_paid_day: int = 0
var upkeep_overdue: int = 0

## Tabletop RPG Commander, Crew & Story Quest state (Step 3).
var commander_name: String = "Vance"
var commander_rank: String = "Ensign"
var owned_hulls: Array[String] = [ShipHulls.STARTER]
var crew_roster: Array[Dictionary] = []
var story_quests: Dictionary = {
	"beowulf_mayday": {
		"stage": "NOT_STARTED",
		"saucer_telemetry": false,
		"captain_recruited": false,
	},
}

## Legacy mission list kept for backward compatibility with older saves/tests.
var missions: Array[Dictionary] = [
	{"title": "Coalition Patrol: Wolf 359 Perimeter", "reward": 580, "accepted": false},
	{"title": "DCT Liaison: Earth Curios -> Tau Ceti", "reward": 720, "accepted": false},
	{"title": "Atlantis-Tech: Pre-Dryas Alloy Escort", "reward": 1200, "accepted": false},
]

## Retired flat upgrade list (before modules). Kept empty so old screens that walk it show nothing.
var parts: Array[Dictionary] = []

## The ship as fitted: {"hull", "slots", "prio"} (see ShipLoadout). Empty means the stock starter.
var loadout: Dictionary = {}
var module_ammo: Dictionary = {}  # slot_key -> remaining ammo (absent = full capacity)
var probes: int = 0  # survey probes aboard (needs a probe launcher; see ShipModules "probes")

var star_routes: Array[String] = [
	"Sol / Pacifica Station (Current Berth)",
	"Alpha Centauri (4.37 LY — Terran Core)",
	"Wolf 359 (7.86 LY — Border Flare)",
	"Sirius (8.60 LY — High-Tech Outpost)",
	"Tau Ceti (11.90 LY — Agricultural Ring)",
	"40 Eridani (16.30 LY — Erani Enclave)",
]

var video_preset: int = 2  # 2 = EMU_2X_960P (was 0 = DREAMCAST_480P, blurry for Label3D); F3 cycles to the others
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
	SpaceUI.apply_global_theme(get_tree().root)
	# Pick up where the player left off. Not in headless runs, so tests start from a clean ship.
	if DisplayServer.get_name() != "headless" and SaveGame.exists():
		SaveGame.load_game(self)
	apply_loadout_limits()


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
		check_rank_promotion()
		state_changed.emit()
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


## Coalition Service Officer rank ladder driven by contracts, exploration, combat, and trade.
## Score = kills x 12 + contracts x 10 + trade profit / 400 + exploration profit / 400.
const RANKS := [
	["ENSIGN", 0],
	["LIEUTENANT JG", 12],
	["LIEUTENANT", 35],
	["LT. COMMANDER", 75],
	["COMMANDER", 140],
	["CAPTAIN", 250],
	["REAR ADMIRAL", 420],
	["ADMIRAL", 650],
]


func rank_score() -> int:
	return kills * 12 + completed_contracts * 10 + (trade_profit_total / 400) + (exploration_profit_total / 400)


func coalition_rank_index() -> int:
	var score := rank_score()
	var i := 0
	while i + 1 < RANKS.size() and score >= int(RANKS[i + 1][1]):
		i += 1
	return i


func pilot_rank() -> String:
	return String(rank_progress()["rank"])


## Syncs commander_rank with the current rank_score and emits rank_changed on promotion.
## Returns the new rank string if promoted, or "" otherwise.
func check_rank_promotion() -> String:
	var current := pilot_rank()
	if current.to_upper() != commander_rank.to_upper():
		var prev := commander_rank
		commander_rank = current
		rank_changed.emit(current, prev)
		state_changed.emit()
		return current
	return ""


## Headless view-mode transitions: 3D scenes observe view_mode_changed.
func set_view_mode(mode: int, context: Dictionary = {}) -> void:
	view_mode = mode
	docked_context = context.duplicate(true)
	if mode == ViewMode.FLIGHT:
		ship_location_mode = "IN_SPACE"
		docked_location_id = ""
	else:
		ship_location_mode = "DOCKED_STATION"
		docked_location_id = String(context.get("location_id", station_name))
	view_mode_changed.emit(view_mode, docked_context)
	state_changed.emit()


func dock_at_promenade(station_id: String = "") -> void:
	var loc := station_id if station_id != "" else station_name
	station_name = loc
	set_view_mode(ViewMode.PROMENADE, {"location_id": loc, "kind": "promenade"})


func land_at_outpost(outpost_id: String, planet_name: String = "") -> void:
	station_name = outpost_id
	set_view_mode(ViewMode.OUTPOST_VISTA, {
		"location_id": outpost_id,
		"planet_name": planet_name,
		"kind": "outpost_vista",
	})


func launch_to_flight() -> void:
	set_view_mode(ViewMode.FLIGHT, {})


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


## Old upgrade keys (hull decals, hardpoint meshes) read off the fitted modules.
func is_upgrade_owned(key: String) -> bool:
	var slots: Dictionary = ship_loadout()["slots"]
	for k: String in slots.keys():
		var m := ShipModules.get_module(String(slots[k]))
		var kind := String(m.get("kind", ""))
		match key:
			"laser":
				if kind == "pulse_laser" or kind == "mil_laser":
					return true
			"mil_laser":
				if kind == "mil_laser":
					return true
			"shield":
				if kind == "booster":
					return true
			"scoop":
				if kind == "scoop":
					return true
			"scanner":
				if kind == "scanner" and String(m.get("grade", "E")) != "E":
					return true
			"cargo":
				if kind == "cargo" and String(k) not in (ShipLoadout.stock(String(ship_loadout()["hull"]))["slots"] as Dictionary):
					return true
	return false


# ---------------------------------------------------------------- ship modules

var _loadout_rev := 0
var _stats_key := ""
var _stats_cache: Dictionary = {}


## The fitted ship, made stock on first use.
func ship_loadout() -> Dictionary:
	if loadout.is_empty() or not loadout.has("slots"):
		loadout = ShipLoadout.stock()
		_loadout_rev += 1
	return loadout


## Everything the fitted ship adds up to right now, laden with the cargo and fuel aboard (see ShipLoadout.stats).
func ship_stats() -> Dictionary:
	var lo := ship_loadout()
	var key := "%d|%d|%d" % [_loadout_rev, total_cargo(), fuel_pct]
	if key != _stats_key:
		var cap := float(ShipLoadout.stats(lo, 0.0, 0.0)["fuel_cap_t"])
		_stats_cache = ShipLoadout.stats(lo, float(total_cargo()), cap * float(fuel_pct) / 100.0)
		_stats_key = key
	return _stats_cache


func fuel_capacity_t() -> float:
	return float(ship_stats()["fuel_cap_t"])


func fuel_tonnes() -> float:
	return fuel_capacity_t() * float(fuel_pct) / 100.0


## Replace the whole loadout (from a save or a new hull) and bring cargo space, hull and shields in line with it.
func set_loadout(lo: Dictionary) -> void:
	loadout = ShipLoadout.normalize(lo)
	_loadout_rev += 1
	apply_loadout_limits()


## Cargo space, hull and shield strength come from the modules. Adding plating or a stronger shield adds to what
## the ship has now; taking it away cuts what is left down to the new maximum.
func apply_loadout_limits() -> void:
	_stats_key = ""
	var st := ship_stats()
	cargo_cap = int(st["cargo_cap"])
	var new_hull := int(st["hull_max"])
	if new_hull > hull_max:
		hull_hp += new_hull - hull_max
	hull_max = new_hull
	hull_hp = clampi(hull_hp, 0, hull_max)
	var new_shield := int(st["shield_max"])
	if new_shield > shield_max:
		shield_hp += new_shield - shield_max
	shield_max = new_shield
	shield_hp = clampi(shield_hp, 0, shield_max)
	probes = mini(probes, int(st["probe_cap"]))


## True if the outfitter here stocks this module (system tech level).
func module_available_here(module_id: String) -> bool:
	var m := ShipModules.get_module(module_id)
	return not m.is_empty() and Economy.tech_level(current_system) >= int(m["min_tech"])


## What fitting `module_id` in `key` costs after the old module is bought back ("" empties the slot).
func fit_cost(key: String, module_id: String) -> int:
	var old_id := String((ship_loadout()["slots"] as Dictionary).get(key, ""))
	var price := int(ShipModules.get_module(module_id).get("cost", 0)) if module_id != "" else 0
	var back := roundi(float(ShipModules.get_module(old_id).get("cost", 0)) * ShipLoadout.SELL_BACK) if old_id != "" else 0
	return price - back


## Why `module_id` cannot be fitted in `key` here and now, or "" if it can.
func fit_problem(key: String, module_id: String) -> String:
	var lo := ship_loadout()
	var info := ShipLoadout.slot_info(String(lo["hull"]), key)
	if info.is_empty():
		return "NO SUCH SLOT"
	if module_id == "":
		if String(info["slot"]) == "core":
			return "CORE SLOT"
		if not (lo["slots"] as Dictionary).has(key):
			return "EMPTY"
	else:
		if String((lo["slots"] as Dictionary).get(key, "")) == module_id:
			return "FITTED"
		if not module_available_here(module_id):
			return "REQ TL %d" % int(ShipModules.get_module(module_id).get("min_tech", 1))
		var p := ShipLoadout.fit_problem(lo, key, module_id)
		if p != "":
			return p
	var after := ShipLoadout.with_module(lo, key, module_id)
	var st := ShipLoadout.stats(after)
	if total_cargo() > int(st["cargo_cap"]):
		return "HOLD TOO FULL"
	if fit_cost(key, module_id) > credits:
		return "CANNOT AFFORD"
	return ""


## Fit (or with "" remove) a module, paying the difference. Returns "" on success, else why not.
func fit_module(key: String, module_id: String) -> String:
	var p := fit_problem(key, module_id)
	if p != "":
		return p
	credits -= fit_cost(key, module_id)
	loadout = ShipLoadout.with_module(ship_loadout(), key, module_id)
	module_ammo.erase(key)
	_loadout_rev += 1
	apply_loadout_limits()
	return ""


## Power priority of a non-core slot, 1 (first on) .. 5 (first off).
func set_slot_priority(key: String, prio: int) -> void:
	var lo := ship_loadout()
	if not (lo["slots"] as Dictionary).has(key) or String(ShipLoadout.slot_info(String(lo["hull"]), key).get("slot", "core")) == "core":
		return
	lo["prio"][key] = clampi(prio, ShipLoadout.PRIO_MIN, ShipLoadout.PRIO_MAX)
	_loadout_rev += 1
	apply_loadout_limits()


## Net cost to trade in the current ship (hull + modules at SELL_BACK) for a stock `hull_id`.
## Passive crew bonuses derived from hired department officers.
func crew_bonuses() -> Dictionary:
	var agility_mult := 1.0
	var spool_mult := 1.0
	var cool_mult := 1.0
	var shield_regen_mult := 1.0
	var dps_mult := 1.0
	var scan_bonus := 1.0
	for c_raw in hired_crew:
		var c := String(c_raw)
		if c.contains("Nav") or c.contains("Helm"):
			agility_mult = 1.08
			spool_mult = 1.15
		elif c.contains("Engineering"):
			cool_mult = 1.12
			shield_regen_mult = 1.12
		elif c.contains("Tactical"):
			dps_mult = 1.10
			scan_bonus = 1.15
	return {
		"agility_mult": agility_mult,
		"spool_mult": spool_mult,
		"cool_mult": cool_mult,
		"shield_regen_mult": shield_regen_mult,
		"dps_mult": dps_mult,
		"scan_bonus": scan_bonus,
	}


func slot_max_ammo(key: String) -> int:
	var mid := String((ship_loadout()["slots"] as Dictionary).get(key, ""))
	if mid == "":
		return 0
	var m := ShipModules.get_module(mid)
	return int((m.get("stats", {}) as Dictionary).get("ammo", 0))


func ammo_for_slot(key: String) -> int:
	var cap := slot_max_ammo(key)
	if cap <= 0:
		return 0
	if not module_ammo.has(key):
		return cap
	return clampi(int(module_ammo[key]), 0, cap)


func consume_ammo(key: String, qty: int = 1) -> bool:
	var cap := slot_max_ammo(key)
	if cap <= 0:
		return true
	var cur := ammo_for_slot(key)
	if cur < qty:
		return false
	module_ammo[key] = cur - qty
	return true


func restock_cost() -> int:
	var slots: Dictionary = ship_loadout()["slots"]
	var total := 0
	for key: String in slots.keys():
		var cap := slot_max_ammo(key)
		if cap <= 0:
			continue
		var missing := cap - ammo_for_slot(key)
		if missing <= 0:
			continue
		var m := ShipModules.get_module(String(slots[key]))
		var kind := String(m.get("kind", ""))
		var per := 2
		if kind == "missile_rack":
			per = 40
		elif kind in ["chaff", "heatsink", "scb"]:
			per = 25
		total += missing * per
	return total


func restock_ammo() -> int:
	var cost := restock_cost()
	module_ammo.clear()
	return cost


func buy_ship_cost(hull_id: String) -> int:
	var trade_in := roundi(float(ShipLoadout.total_value(ship_loadout())) * ShipLoadout.SELL_BACK)
	return ShipLoadout.stock_value(hull_id) - trade_in


## True if the shipyard in this system stocks `hull_id` (system Tech Level).
func hull_available_here(hull_id: String) -> bool:
	return ShipHulls.has(hull_id) and Economy.tech_level(current_system) >= ShipHulls.min_tech(hull_id)


## Why `hull_id` cannot be bought here and now, or "" if it can.
func buy_ship_problem(hull_id: String) -> String:
	if not ShipHulls.has(hull_id):
		return "UNKNOWN HULL"
	if String(ship_loadout()["hull"]) == hull_id:
		return "CURRENT SHIP"
	if not hull_available_here(hull_id):
		return "REQ TL %d" % ShipHulls.min_tech(hull_id)
	var st := ShipLoadout.stats(ShipLoadout.stock(hull_id))
	if total_cargo() > int(st["cargo_cap"]):
		return "HOLD TOO FULL"
	if buy_ship_cost(hull_id) > credits:
		return "CANNOT AFFORD"
	return ""


## Trade in the current ship for a stock `hull_id`. Returns "" on success, else why not.
func buy_ship(hull_id: String) -> String:
	var p := buy_ship_problem(hull_id)
	if p != "":
		return p
	credits -= buy_ship_cost(hull_id)
	add_owned_hull(hull_id)
	set_loadout(ShipLoadout.stock(hull_id))
	hull_hp = hull_max
	shield_hp = shield_max
	fuel_pct = 100
	if has_method("restock_ammo"):
		call("restock_ammo")
	return ""


## Jump drive: how far one jump reaches now, laden as the ship is.
func jump_range_ly() -> float:
	return float(ship_stats()["jump_range_ly"])


## Fuel a drive jump of `ly` burns, as a share of the tank (rounded up), or -1 past the drive's reach.
func drive_jump_fuel_pct(ly: float) -> int:
	var st := ship_stats()
	var t := ShipLoadout.jump_fuel_t(st["jump"], float(st["mass"]), ly)
	if t < 0.0:
		return -1
	return clampi(ceili(t / maxf(0.001, float(st["fuel_cap_t"])) * 100.0 - 0.0001), 1, 100)


## Why a Jump Drive hyperspace jump to `dest` cannot fire right now, or "" if ready.
func drive_jump_problem(dest: String, stars: Array[Dictionary] = []) -> String:
	if dest == "" or dest == current_system:
		return "NO JUMP TARGET"
	var st := ship_stats()
	if (st["jump"] as Dictionary).is_empty():
		return "JUMP DRIVE UNPOWERED"
	var list := stars if not stars.is_empty() else StarmapData.load_stars()
	var ly := StarSystems.distance_ly(list, current_system, dest)
	if ly <= 0.0:
		return "UNKNOWN DESTINATION"
	var reach := float(st["jump_range_ly"])
	if ly > reach + 0.001:
		return "OUT OF RANGE (%.1f / %.1f LY)" % [ly, reach]
	var need := drive_jump_fuel_pct(ly)
	if need < 0:
		return "OUT OF RANGE (%.1f / %.1f LY)" % [ly, reach]
	if fuel_pct < need:
		return "INSUFFICIENT FUEL (%d%% / %d%%)" % [fuel_pct, need]
	return ""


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


## Perform a system-wide discovery scan ("honk"). Returns {"ok", "already", "bodies", "value", "frontier", "error"}.
func record_system_scan(system_def: Dictionary) -> Dictionary:
	var sys_name := String(system_def.get("name", current_system))
	var scan_ls := int(ship_stats().get("scan_ls", 0))
	if scan_ls <= 0:
		return {"ok": false, "error": "NO SURVEY SCANNER FITTED"}
	var is_fr := Frontier.is_frontier(sys_name)
	var res := Exploration.system_scan_value(system_def, is_fr, scan_ls)
	var prev: Dictionary = surveyed_systems.get(sys_name, {}) if surveyed_systems.get(sys_name, {}) is Dictionary else {}
	var already := bool(prev.get("scanned", false))
	var mapped: Array = (prev.get("mapped", []) as Array).duplicate()
	surveyed_systems[sys_name] = {
		"scanned": true,
		"bodies": maxi(int(prev.get("bodies", 0)), int(res["bodies"])),
		"mapped": mapped,
	}
	var key := "scan|%s" % sys_name
	var added_val := 0
	if not already and not unsold_cartographics.has(key):
		var bonus := float(crew_bonuses().get("scan_bonus", 1.0)) if has_method("crew_bonuses") else 1.0
		added_val = roundi(float(res["value"]) * bonus)
		unsold_cartographics[key] = {
			"system": sys_name,
			"label": "%s SYSTEM SCAN" % StarSystems.system_label(sys_name).to_upper(),
			"kind": "scan",
			"value": added_val,
		}
	return {"ok": true, "already": already, "bodies": int(res["bodies"]), "value": added_val, "frontier": is_fr}


## Launch a survey probe onto a celestial body. Returns {"ok", "already", "value", "error"}.
func record_body_probe(system_name: String, body_name: String, body_def: Dictionary) -> Dictionary:
	var cap := int(ship_stats().get("probe_cap", 0))
	if cap <= 0:
		return {"ok": false, "error": "NO PROBE LAUNCHER FITTED"}
	if probes <= 0:
		return {"ok": false, "error": "NO SURVEY PROBES LEFT — RESTOCK AT STATION"}
	var prev: Dictionary = surveyed_systems.get(system_name, {}) if surveyed_systems.get(system_name, {}) is Dictionary else {}
	var mapped: Array = (prev.get("mapped", []) as Array).duplicate()
	if mapped.has(body_name):
		return {"ok": false, "already": true, "error": "%s ALREADY MAPPED" % body_name.to_upper()}
	probes -= 1
	mapped.append(body_name)
	surveyed_systems[system_name] = {
		"scanned": bool(prev.get("scanned", false)),
		"bodies": int(prev.get("bodies", 0)),
		"mapped": mapped,
	}
	var is_fr := Frontier.is_frontier(system_name)
	var bonus := float(crew_bonuses().get("scan_bonus", 1.0)) if has_method("crew_bonuses") else 1.0
	var val := roundi(float(Exploration.body_probe_value(body_def, is_fr)) * bonus)
	var key := "probe|%s|%s" % [system_name, body_name]
	unsold_cartographics[key] = {
		"system": system_name,
		"label": "%s // %s PROBE" % [StarSystems.system_label(system_name).to_upper(), body_name.to_upper()],
		"kind": "probe",
		"value": val,
	}
	return {"ok": true, "already": false, "value": val}


## Sell all pending survey & probe data at Universal Cartographics. Returns {"count", "payout"}.
func sell_cartographics() -> Dictionary:
	var count := unsold_cartographics.size()
	if count <= 0:
		return {"count": 0, "payout": 0}
	var payout := Exploration.total_unsold_value(unsold_cartographics)
	credits += payout
	exploration_profit_total += payout
	unsold_cartographics.clear()
	check_rank_promotion()
	state_changed.emit()
	return {"count": count, "payout": payout}


func record_kill(bounty: int = 0) -> String:
	kills += 1
	if bounty > 0:
		credits += bounty
	var promoted := check_rank_promotion()
	state_changed.emit()
	return promoted


func add_fine(faction_id: String, amount: int) -> void:
	if amount <= 0:
		return
	var fid := faction_id.to_upper()
	if fid == "":
		fid = "TERRAN"
	fines[fid] = int(fines.get(fid, 0)) + amount


func total_fines() -> int:
	var sum := 0
	for v in fines.values():
		sum += int(v)
	return sum


## Pay off all fines (or only `faction_id` when given). Returns total paid, or 0 if unaffordable / none.
func pay_fines(faction_id: String = "") -> int:
	if faction_id != "":
		var fid := faction_id.to_upper()
		var owed := int(fines.get(fid, 0))
		if owed <= 0 or credits < owed:
			return 0
		credits -= owed
		fines.erase(fid)
		return owed
	var total := total_fines()
	if total <= 0 or credits < total:
		return 0
	credits -= total
	fines.clear()
	return total


func quest_stage(quest_id: String) -> String:
	var q: Variant = story_quests.get(quest_id, {})
	if q is Dictionary:
		return String((q as Dictionary).get("stage", "NOT_STARTED"))
	return "NOT_STARTED"


func set_quest_stage(quest_id: String, stage: String) -> void:
	if not (story_quests.get(quest_id) is Dictionary):
		story_quests[quest_id] = {}
	(story_quests[quest_id] as Dictionary)["stage"] = stage


func quest_flag(quest_id: String, key: String, default_val: Variant = false) -> Variant:
	var q: Variant = story_quests.get(quest_id, {})
	if q is Dictionary:
		return (q as Dictionary).get(key, default_val)
	return default_val


func set_quest_flag(quest_id: String, key: String, value: Variant) -> void:
	if not (story_quests.get(quest_id) is Dictionary):
		story_quests[quest_id] = {}
	(story_quests[quest_id] as Dictionary)[key] = value


func add_owned_hull(hull_id: String) -> void:
	if hull_id == "" or owned_hulls.has(hull_id):
		return
	owned_hulls.append(hull_id)


## Award a hull via legal salvage / quest handover and switch the commander's active loadout to it.
func claim_salvage_hull(hull_id: String) -> bool:
	if hull_id == "" or not ShipHulls.has(hull_id):
		return false
	var prev_cargo := total_cargo()
	add_owned_hull(hull_id)
	set_loadout(ShipLoadout.stock(hull_id))
	if prev_cargo > cargo_cap:
		cargo_cap = prev_cargo
	hull_hp = hull_max
	shield_hp = shield_max
	fuel_pct = 100
	if has_method("restock_ammo"):
		call("restock_ammo")
	return true


func recruit_crew_member(member: Dictionary) -> bool:
	var mid := String(member.get("id", ""))
	if mid == "":
		return false
	for existing: Dictionary in crew_roster:
		if String(existing.get("id", "")) == mid:
			return false
	crew_roster.append(member.duplicate(true))
	var tag := String(member.get("hired_label", member.get("name", mid)))
	if tag != "" and not hired_crew.has(tag):
		hired_crew.append(tag)
	return true


# ---------------------------------------------------------------------------
# Traveller Berth Passengers & Crew / Hull Operating Upkeep (Step 5B)
# ---------------------------------------------------------------------------

## Passenger stateroom berths available on the active hull.
func passenger_berths() -> int:
	var lo := ship_loadout()
	var hid := String(lo.get("hull", ShipHulls.STARTER))
	match hid:
		"linnet":
			return 1
		"wren", "sidewinder":
			return 2
		"beowulf":
			return 4
		"cobra", "viper", "adder":
			return 3
		"hauler", "type6", "keelback":
			return 4
		"asp", "python", "krait":
			return 6
	var h := ShipHulls.get_hull(hid)
	var hull_base := int(h.get("hull_max", 100))
	return clampi(int(hull_base / 50), 1, 8)


func used_berths() -> int:
	var used := 0
	for p: Dictionary in active_passengers:
		used += maxi(1, int(p.get("berths", 1)))
	return used


func free_berths() -> int:
	return maxi(0, passenger_berths() - used_berths())


func has_passenger(pax_id: String) -> bool:
	for p: Dictionary in active_passengers:
		if String(p.get("id", "")) == pax_id:
			return true
	return false


func board_passenger(pax: Dictionary) -> bool:
	var pid := String(pax.get("id", ""))
	var need := maxi(1, int(pax.get("berths", 1)))
	if pid == "" or has_passenger(pid) or free_berths() < need:
		return false
	active_passengers.append(pax.duplicate(true))
	return true


func can_disembark_passenger(pax: Dictionary) -> bool:
	var dest := String(pax.get("dest_system", ""))
	return dest != "" and dest == current_system


func ready_passengers_here() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: Dictionary in active_passengers:
		if can_disembark_passenger(p):
			out.append(p)
	return out


func disembark_passenger(pax_id: String) -> int:
	for i in active_passengers.size():
		var p := active_passengers[i]
		if String(p.get("id", "")) != pax_id:
			continue
		if not can_disembark_passenger(p):
			return 0
		var pay := int(p.get("reward", 0))
		credits += pay
		trade_profit_total += pay
		var fac := String(p.get("faction", ""))
		var rep_gain := int(p.get("rep_reward", 0))
		if fac != "" and rep_gain != 0:
			adjust_faction_rep(fac, rep_gain)
		active_passengers.remove_at(i)
		return pay
	return 0


func crew_count() -> int:
	return maxi(crew_roster.size(), hired_crew.size())


func hull_cycle_upkeep() -> int:
	var lo := ship_loadout()
	var hid := String(lo.get("hull", ShipHulls.STARTER))
	match hid:
		"linnet":
			return 80
		"beowulf":
			return 220
	return clampi(roundi(float(hull_max) * 1.4), 80, 480)


func cycle_upkeep_breakdown() -> Dictionary:
	var c_cnt := crew_count()
	var c_cost := c_cnt * UPKEEP_PER_CREW
	var h_cost := hull_cycle_upkeep()
	var total := c_cost + h_cost
	var since_paid := maxi(0, market_day - upkeep_last_paid_day)
	var rem := UPKEEP_CYCLE_DAYS - (since_paid % UPKEEP_CYCLE_DAYS)
	if since_paid > 0 and since_paid % UPKEEP_CYCLE_DAYS == 0:
		rem = UPKEEP_CYCLE_DAYS
	return {
		"crew_count": c_cnt,
		"crew_cost": c_cost,
		"hull_cost": h_cost,
		"cycle_total": total,
		"days_until_due": rem,
		"overdue": upkeep_overdue,
	}


## Advance market_day by `days` (on jump) and bill crew/hull operating upkeep every UPKEEP_CYCLE_DAYS.
func advance_market_day(days: int = 1) -> Dictionary:
	var step := maxi(1, days)
	var prev_cycles := int(maxi(0, market_day - upkeep_last_paid_day) / UPKEEP_CYCLE_DAYS)
	market_day += step
	var new_cycles := int(maxi(0, market_day - upkeep_last_paid_day) / UPKEEP_CYCLE_DAYS)
	var cycles_crossed := maxi(0, new_cycles - prev_cycles)
	var billed := 0
	if cycles_crossed > 0:
		var bd := cycle_upkeep_breakdown()
		billed = int(bd["cycle_total"]) * cycles_crossed
		upkeep_overdue += billed
	return {
		"day": market_day,
		"cycles_crossed": cycles_crossed,
		"upkeep_billed": billed,
		"overdue": upkeep_overdue,
	}


## Pay outstanding crew & hull operating upkeep. Returns credits paid (0 if none or insufficient funds).
func pay_upkeep() -> int:
	if upkeep_overdue <= 0 or credits < upkeep_overdue:
		return 0
	var paid := upkeep_overdue
	credits -= paid
	upkeep_overdue = 0
	upkeep_last_paid_day = market_day
	return paid
