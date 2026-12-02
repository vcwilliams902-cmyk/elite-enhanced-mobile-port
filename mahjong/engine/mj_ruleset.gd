class_name MjRuleset
extends RefCounted
## Port of Pacific Mahjong src/engine/ruleset.ts and scoring.ts. A ruleset decides how hands are
## scored and paid, and whether a complete hand is a win. Use MjRuleset.pacific() or .riichi().
##
## Win context: {playerCount, winner, discarder (int or null), dealer, roundWind, fullHand,
##   winningTile, seats: [{melds: [{type, honor, tiles}], bonus, jokerPenalty, dai}], rules}
## Draw context: {playerCount, dealer, seats, rules}

const GOING_OUT_BONUS := 1
const DAI_BONUS := 20
const STOLEN_JOKER_PENALTY := 0.5

var name := ""
## Whether a complete 4-sets-and-a-pair hand wins even when not laid out as a Dai.
var full_hand_wins := false


static func pacific() -> MjRuleset:
	return preload("res://mahjong/engine/mj_ruleset_pacific.gd").new()


static func riichi() -> MjRuleset:
	return preload("res://mahjong/engine/mj_ruleset_riichi.gd").new()


func can_win(_ctx: Dictionary) -> bool:
	return true


## Change in score for each seat.
func settle_win(_ctx: Dictionary) -> Array:
	return []


func settle_draw(_ctx: Dictionary) -> Array:
	return []


# ---------------------------------------------------------------- Pacific scoring table
static func meld_points(type: String, honor: bool) -> float:
	match type:
		"pair":
			return 3.0 if honor else 2.0
		"pung":
			return 6.0 if honor else 4.0
		"kong":
			return 10.0 if honor else 5.0
		"chow":
			return 1.0
		"shuang", "dan":
			return 0.5
	return 0.0


static func bonus_tile_points(tile: String) -> float:
	if MjTiles.is_flower(tile):
		return 1.0
	if MjTiles.is_season(tile):
		return 2.0
	return 0.0


## RULES.md section 10. groups are from MjGroups.decompose, melds are laid face up.
static func pacific_hand_points(melds: Array, groups: Array, bonus_tiles: Array, went_out: bool) -> float:
	var sum := 0.0
	for m in melds:
		sum += meld_points(m["type"], m["honor"])
	for g in groups:
		sum += meld_points(g["type"], MjGroups.is_honor_group(g))
	for t in bonus_tiles:
		sum += bonus_tile_points(t)
	return sum + (GOING_OUT_BONUS if went_out else 0)
