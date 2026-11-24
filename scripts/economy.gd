class_name Economy
extends RefCounted

## What each system makes and wants, and so what a ton of anything costs there. Everything is seeded from the
## system's name, so a market is the same on every launch and in every save. Prices drift with the market day
## (GameState.market_day, which moves on every jump), so a route that paid last week may not today.

const COMMODITIES := ["Food", "Textiles", "Alloys", "Computers", "Luxuries", "Artifacts"]

## Base price in credits per ton.
const BASE := {"Food": 18, "Textiles": 26, "Alloys": 75, "Computers": 140, "Luxuries": 220, "Artifacts": 480}

## How much a system of each kind makes (-) or wants (+) of a good, in steps of about 17% of the base price.
## A system that makes it sells it cheap. One that wants it pays well.
const KINDS := {
	"Agricultural": {"Food": -3, "Textiles": -1, "Alloys": 1, "Computers": 2, "Luxuries": 1, "Artifacts": 0},
	"Industrial": {"Food": 2, "Textiles": 1, "Alloys": -3, "Computers": -1, "Luxuries": 1, "Artifacts": 0},
	"Mining": {"Food": 2, "Textiles": 1, "Alloys": -2, "Computers": 2, "Luxuries": 1, "Artifacts": 1},
	"High-Tech": {"Food": 1, "Textiles": 0, "Alloys": 1, "Computers": -3, "Luxuries": -1, "Artifacts": 0},
	"Tourist": {"Food": 1, "Textiles": -2, "Alloys": 0, "Computers": 0, "Luxuries": 3, "Artifacts": -1},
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


## Mid price of a good in a system on a market day, before the station's cut.
static func mid_price(system: String, item: String, day: int) -> int:
	var base := float(BASE.get(item, 10))
	var step := float(Dictionary(KINDS[kind_of(system)]).get(item, 0))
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
