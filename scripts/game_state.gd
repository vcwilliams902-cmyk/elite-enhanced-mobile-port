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
	"Computers": 0,
	"Luxuries": 0,
	"Artifacts": 0,
}

var missions: Array[Dictionary] = [
	{"title": "Coalition Patrol: Wolf 359 Perimeter", "reward": 580, "accepted": false},
	{"title": "DCT Liaison: Earth Curios -> Tau Ceti", "reward": 720, "accepted": false},
	{"title": "Atlantis-Tech: Pre-Dryas Alloy Escort", "reward": 1200, "accepted": false},
]

var parts: Array[Dictionary] = [
	{"name": "Pulse Laser Mk II", "cost": 650, "owned": false, "upgrade_key": "laser"},
	{"name": "Shield Booster (+40)", "cost": 520, "owned": false, "upgrade_key": "shield"},
	{"name": "Cargo Rack (+10t)", "cost": 400, "owned": false, "upgrade_key": "cargo"},
	{"name": "Fuel Scoop", "cost": 350, "owned": false, "upgrade_key": "scoop"},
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


func active_mission_count() -> int:
	var count := 0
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
		hull_hp = maxi(5, hull_hp - rem)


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
