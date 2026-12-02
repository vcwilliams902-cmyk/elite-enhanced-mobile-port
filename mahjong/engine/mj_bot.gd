class_name MjBot
extends RefCounted
## Port of Pacific Mahjong src/game/bot.ts and flow.ts. A simple policy: go out when possible, take
## Mahjong or melds on a discard, lay melds from hand, else discard the least connected tile.

const CLAIM_PRIORITY := ["mahjong", "kong", "pung", "chow"]


## How useful a tile is to keep; higher is better. (A tile counts its own copy too, as in bot.ts.)
static func keep_value(hand: Array, tile: String) -> float:
	var kind := MjTiles.kind_index(tile)
	if kind < 0:
		return 0.0  # Jokers, Flowers and Seasons go first
	var value := 0.0
	for other in hand:
		if other == tile:
			value += 3.0
	if kind < 27:
		var suit := kind / 9
		for other in hand:
			var k := MjTiles.kind_index(other)
			if k < 0 or k >= 27 or k / 9 != suit or k == kind:
				continue
			var gap := absi(k - kind)
			if gap == 1:
				value += 1.0
			elif gap == 2:
				value += 0.5
	return value


static func choose_discard(hand: Array) -> String:
	var best: String = hand[0]
	var best_value := INF
	for tile in hand:
		var v := keep_value(hand, tile)
		if v < best_value:
			best = tile
			best_value = v
	return best


## Mahjong if offered, else the strongest meld, else null (pass).
static func choose_claim(round: MjRound, seat: int, tile: String):
	var claims := round.find_claims(seat, tile)
	for type in CLAIM_PRIORITY:
		for c in claims:
			if c["type"] == type:
				return c
	return null


## A meld to lay from hand before discarding: kong, then pung, then chow (first of each found).
static func choose_meld_from_hand(round: MjRound, seat: int):
	var s: Dictionary = round.seats[seat]
	var hand: Array = s["hand"]
	if (s["melds"] as Array).size() >= 4:
		return null
	var best = null
	var best_rank := 3
	for o in round.meld_options(hand):
		if (o as Array).size() >= hand.size():
			continue
		var g = MjGroups.classify_meld(o, round.rules)
		var t: String = g["type"] if g != null else ""
		var rank := 0 if t == "kong" else 1 if t == "pung" else 2 if t == "chow" else 3
		if rank < best_rank:
			best = o
			best_rank = rank
	return best


## True when the round waits for human to act, or has ended.
static func needs_human(round: MjRound, human: int) -> bool:
	match round.phase:
		"ended":
			return true
		"draw":
			return false
		"claim":
			return human in round.awaiting_claim_from()
	return round.current == human


## One automatic step: draw, answer a discard for pending bots, or let the current bot act.
## Never acts for human (pass -1 to let bots play every seat).
static func step(round: MjRound, human: int) -> void:
	match round.phase:
		"draw":
			round.draw()
		"claim":
			var tile = round.last_discard_tile()
			if tile == null:
				return
			for p in round.awaiting_claim_from():
				if p == human or round.phase != "claim":
					continue
				round.respond(p, choose_claim(round, p, tile))
		"act", "discard":
			var p := round.current
			if p == human:
				return
			if round.can_go_out(p):
				round.mahjong()
				return
			if round.phase == "act":
				var m = choose_meld_from_hand(round, p)
				if m != null:
					var g = MjGroups.classify_meld(m, round.rules)
					if g != null and g["type"] == "kong":
						round.kong(m)
					else:
						round.meld(m)
					return
			round.discard(choose_discard(round.seats[p]["hand"]))
