class_name MjRound
extends RefCounted
## Port of Pacific Mahjong src/engine/round.ts: one round of Pacific Mahjong (or another ruleset).
##
## config (same keys as RoundConfig): playerCount 2-4, jokers, flowersSeasons, shuangDan,
##   ruleset (MjRuleset, default Pacific), roundWind 0-3, firstPlayer, seed, onEvent (Callable).
## onEvent gets the same events as the TypeScript RoundEvent, as Dictionaries:
##   {type: draw, seat, tile, replacement}  {type: bonus, seat, tile}  {type: discard, seat, tile, auto}
##   {type: meld, seat, meld, tiles}  {type: claim, seat, claim, tile, from}  {type: dai, seat, tile}
##   {type: win, result}  {type: draw-game, result}
## Actions return "" on success or an error message (the TypeScript engine throws instead).
## A claim is {type: mahjong|kong|pung|chow, handTiles: [tile]}.

const SETS_PER_HAND := 4
const CLAIM_RANK := {"mahjong": 0, "kong": 1, "pung": 1, "chow": 2}

var config: Dictionary
var rules: Dictionary
var ruleset: MjRuleset
## [{hand, melds: [{type, honor, tiles}], bonus, dai, jokerPenalty}]
var seats: Array = []
var discard_piles: Array = []
## draw | act | discard | claim | ended
var phase := "discard"
var current := 0
## The player drew a Joker that must be used in a meld right away.
var must_play_joker := false
## {outcome: win|draw, winner, discarder, dai, deltas} once ended, else null.
var result = null

var _wall: Array = []
var _last_discard = null  # {tile, by}
var _pending: Array = []
var _responses: Dictionary = {}
var _last_drawn = null
var _emit: Callable


func _init(cfg: Dictionary) -> void:
	_emit = cfg.get("onEvent", Callable())
	config = cfg.duplicate()
	config.erase("onEvent")
	if not config.has("firstPlayer"):
		config["firstPlayer"] = 0
	if not config.has("seed"):
		config["seed"] = int(Time.get_unix_time_from_system() * 1000.0)
	if not config.has("ruleset"):
		config["ruleset"] = MjRuleset.pacific()
	if not config.has("roundWind"):
		config["roundWind"] = 0
	rules = {"shuangDan": bool(config["shuangDan"])}
	ruleset = config["ruleset"]
	var n: int = config["playerCount"]
	for i in n:
		seats.append({"hand": [], "melds": [], "bonus": [], "dai": false, "jokerPenalty": 0.0})
		discard_piles.append([])
	_wall = MjTiles.shuffle(MjTiles.build_deck(config["jokers"], config["flowersSeasons"]), MjTiles.mulberry32(int(config["seed"])))
	var first: int = config["firstPlayer"]
	for r in 13:
		for k in n:
			var seat := (first + k) % n
			var t = _take_from_wall(seat)
			if t != null:
				seats[seat]["hand"].append(t)
	var extra = _take_from_wall(first)
	if extra != null:
		seats[first]["hand"].append(extra)
	current = first
	phase = "discard"


func _event(e: Dictionary) -> void:
	if _emit.is_valid():
		_emit.call(e)


func wall_remaining() -> int:
	return _wall.size()


func last_discard_tile():
	return _last_discard["tile"] if _last_discard != null else null


## Seats that must answer the current discard.
func awaiting_claim_from() -> Array:
	return _pending.duplicate()


# ---------------------------------------------------------------- player actions
## Draw for the current player. Ends the round if the wall is empty.
func draw() -> String:
	if phase != "draw":
		return "Expected phase \"draw\", got \"%s\"" % phase
	var p := current
	var seat: Dictionary = seats[p]
	var t = _take_from_wall(p)
	if t == null:
		_finish_draw()
		return ""
	seat["hand"].append(t)
	_last_drawn = t
	phase = "act"
	must_play_joker = false
	_event({"type": "draw", "seat": p, "tile": t, "replacement": false})
	if seat["dai"]:
		# A player in Dai may only win. Otherwise the drawn tile goes out automatically.
		if _is_winning_hand(p, seat["hand"], t, null):
			return ""
		return _discard_tile(p, t, true)
	if t == MjTiles.JOKER:
		if _is_winning_hand(p, seat["hand"], t, null):
			return ""
		if (seat["melds"] as Array).size() < SETS_PER_HAND and meld_options(seat["hand"]).any(func(m): return MjTiles.JOKER in m):
			must_play_joker = true
			return ""
		return _discard_tile(p, t, true)
	return ""


func discard(tile: String) -> String:
	if phase != "act" and phase != "discard":
		return "Cannot discard during phase \"%s\"" % phase
	if seats[current]["dai"]:
		return "A player in Dai discards automatically"
	if must_play_joker:
		return "The drawn Joker must be played in a meld"
	return _discard_tile(current, tile)


## Lay a pung, chow, shuang or dan from the hand; the player must then discard. Kongs use kong().
func meld(tiles: Array) -> String:
	var err := _require_act(tiles)
	if err != "":
		return err
	var g = MjGroups.classify_meld(tiles, rules)
	if g == null or g["type"] == "kong":
		return "Not a valid meld of 3 tiles"
	if (seats[current]["hand"] as Array).size() - tiles.size() < 1:
		return "A meld must leave a tile in hand to discard"
	err = _commit_meld(current, tiles, tiles)
	if err != "":
		return err
	_event({"type": "meld", "seat": current, "meld": g["type"], "tiles": tiles.duplicate()})
	phase = "discard"
	return ""


## Lay a Kong from the hand; draws a replacement, then the player must discard.
func kong(tiles: Array) -> String:
	var err := _require_act(tiles)
	if err != "":
		return err
	var g = MjGroups.classify_meld(tiles, rules)
	if g == null or g["type"] != "kong":
		return "Not a valid Kong"
	err = _commit_meld(current, tiles, tiles)
	if err != "":
		return err
	_event({"type": "meld", "seat": current, "meld": "kong", "tiles": tiles.duplicate()})
	must_play_joker = false
	var replacement = _take_from_wall(current)
	if replacement == null:
		_finish_draw()
		return ""
	seats[current]["hand"].append(replacement)
	_event({"type": "draw", "seat": current, "tile": replacement, "replacement": true})
	phase = "discard"
	return ""


func _winning_tile(seat: Dictionary):
	var hand: Array = seat["hand"]
	if _last_drawn != null and _last_drawn in hand:
		return _last_drawn
	return hand.back() if not hand.is_empty() else null


## Whether seat p can declare Mahjong now, under the round's ruleset.
func can_go_out(p: int) -> bool:
	var seat: Dictionary = seats[p]
	var tile = _winning_tile(seat)
	return tile != null and _is_winning_hand(p, seat["hand"], tile, null)


func mahjong() -> String:
	if phase != "act" and phase != "discard":
		return "Cannot call Mahjong during phase \"%s\"" % phase
	var seat: Dictionary = seats[current]
	var tile = _winning_tile(seat)
	if tile == null or not _is_winning_hand(current, seat["hand"], tile, null):
		return "Hand is not complete"
	_complete_win(current, (seat["hand"] as Array).duplicate(), null, tile)
	return ""


## Call Dai: discard tile so the rest is one tile from a full hand; then auto-discard until a win.
func call_dai(tile: String) -> String:
	var err := _require_act([])
	if err != "":
		return err
	var seat: Dictionary = seats[current]
	if not (seat["melds"] as Array).is_empty():
		return "Dai can only be called on a closed hand"
	if must_play_joker:
		return "The drawn Joker must be played first"
	var after = _remove_all(seat["hand"], [tile])
	if after == null:
		return "Tile is not in hand"
	if waiting_tiles(after, (seat["melds"] as Array).size()).is_empty():
		return "Hand is not one tile from winning"
	seat["dai"] = true
	_event({"type": "dai", "seat": current, "tile": tile})
	return _discard_tile(current, tile)


## Tiles that would complete a full hand from hand (a 13-tile Dai wait).
func waiting_tiles(hand: Array, declared_melds := 0) -> Array:
	var candidates: Array = MjTiles.KINDS.duplicate()
	if config["jokers"]:
		candidates.append(MjTiles.JOKER)
	return candidates.filter(func(t): return _completes_hand(hand + [t], declared_melds))


func _completes_hand(hand: Array, declared_melds: int) -> bool:
	var groups = MjGroups.decompose(hand, rules)
	return groups != null and (groups as Array).size() - 1 + declared_melds == SETS_PER_HAND


## Hand tile combinations that form a legal meld (3 tiles, or a 4-tile Kong).
func meld_options(hand: Array) -> Array:
	var out := []
	for combo in MjGroups.combinations(hand, 3):
		if MjGroups.classify_meld(combo, rules) != null:
			out.append(combo)
	for combo in MjGroups.combinations(hand, 4):
		var g = MjGroups.classify_meld(combo, rules)
		if g != null and g["type"] == "kong":
			out.append(combo)
	return out


## Every legal claim p can make on tile.
func find_claims(p: int, tile: String) -> Array:
	if phase != "claim":
		return []
	var hand: Array = seats[p]["hand"]
	var candidates := [{"type": "mahjong", "handTiles": []}]
	for c in MjGroups.combinations(hand, 2):
		candidates.append({"type": "pung", "handTiles": c})
		candidates.append({"type": "chow", "handTiles": c})
	for c in MjGroups.combinations(hand, 3):
		candidates.append({"type": "kong", "handTiles": c})
	return candidates.filter(func(claim): return _validate_claim(p, claim, tile))


## Answer the last discard; pass null to pass.
func respond(p: int, claim) -> String:
	if phase != "claim":
		return "No discard is waiting for a claim"
	if not p in _pending:
		return "Seat %d has no claim to answer" % p
	if claim != null:
		if not _validate_claim(p, claim, _last_discard["tile"]):
			return "Invalid claim"
		_responses[p] = claim
	_pending.erase(p)
	if _pending.is_empty():
		_resolve_claims()
	return ""


# ---------------------------------------------------------------- internal
static func _remove_all(hand: Array, tiles: Array):
	var rest := hand.duplicate()
	for t in tiles:
		var idx := rest.find(t)
		if idx == -1:
			return null
		rest.remove_at(idx)
	return rest


func _require_act(tiles: Array) -> String:
	if phase != "act":
		return "Cannot act during phase \"%s\"" % phase
	if seats[current]["dai"]:
		return "A player in Dai can only call Mahjong"
	if must_play_joker and not MjTiles.JOKER in tiles:
		return "The drawn Joker must be played in this meld"
	return ""


func _take_from_wall(seat: int):
	while not _wall.is_empty():
		var t: String = _wall.pop_back()
		if MjTiles.is_bonus(t):
			seats[seat]["bonus"].append(t)
			_event({"type": "bonus", "seat": seat, "tile": t})
		else:
			return t
	return null


func _commit_meld(p: int, meld_tiles: Array, from_hand: Array) -> String:
	var seat: Dictionary = seats[p]
	if (seat["melds"] as Array).size() >= SETS_PER_HAND:
		return "A hand holds at most 4 sets"
	var rest = _remove_all(seat["hand"], from_hand)
	if rest == null:
		return "Meld tiles are not all in hand"
	var g = MjGroups.classify_meld(meld_tiles, rules)
	if g == null:
		return "Not a valid meld"
	seat["hand"] = rest
	seat["melds"].append({"type": g["type"], "honor": MjGroups.is_honor_group(g), "tiles": meld_tiles.duplicate()})
	must_play_joker = false
	return ""


func _discard_tile(p: int, tile: String, auto := false) -> String:
	var seat: Dictionary = seats[p]
	var rest = _remove_all(seat["hand"], [tile])
	if rest == null:
		return "Tile is not in hand"
	seat["hand"] = rest
	discard_piles[p].append(tile)
	_event({"type": "discard", "seat": p, "tile": tile, "auto": auto})
	_last_discard = {"tile": tile, "by": p}
	_responses.clear()
	_pending.clear()
	phase = "claim"
	must_play_joker = false
	for o in _others(p):
		if not find_claims(o, tile).is_empty():
			_pending.append(o)
	if _pending.is_empty():
		_advance_turn()
	return ""


func _resolve_claims() -> void:
	var tile: String = _last_discard["tile"]
	var by: int = _last_discard["by"]
	var best_seat := -1
	var best: Dictionary = {}
	for seat in _others(by):
		if not _responses.has(seat):
			continue
		var claim: Dictionary = _responses[seat]
		if best_seat == -1 or CLAIM_RANK[claim["type"]] < CLAIM_RANK[best["type"]]:
			best_seat = seat
			best = claim
	if best_seat == -1:
		_advance_turn()
		return
	_event({"type": "claim", "seat": best_seat, "claim": best["type"], "tile": tile, "from": by})
	var sitter: Dictionary = seats[best_seat]
	if best["type"] == "mahjong":
		discard_piles[by].pop_back()
		sitter["hand"].append(tile)
		_complete_win(best_seat, (sitter["hand"] as Array).duplicate(), by, tile)
		return
	discard_piles[by].pop_back()
	var meld_tiles: Array = (best["handTiles"] as Array) + [tile]
	if tile == MjTiles.JOKER:
		sitter["jokerPenalty"] -= MjRuleset.STOLEN_JOKER_PENALTY
	_commit_meld(best_seat, meld_tiles, best["handTiles"])
	current = best_seat
	_responses.clear()
	if best["type"] == "kong":
		var replacement = _take_from_wall(best_seat)
		if replacement == null:
			_finish_draw()
			return
		sitter["hand"].append(replacement)
		_event({"type": "draw", "seat": best_seat, "tile": replacement, "replacement": true})
	phase = "discard"


func _advance_turn() -> void:
	current = (int(_last_discard["by"]) + 1) % seats.size()
	_last_discard = null
	_pending.clear()
	_responses.clear()
	phase = "draw"


func _others(p: int) -> Array:
	var n := seats.size()
	var out := []
	for i in n - 1:
		out.append((p + 1 + i) % n)
	return out


func _validate_claim(p: int, claim: Dictionary, tile: String) -> bool:
	var seat: Dictionary = seats[p]
	var n := seats.size()
	var type: String = claim["type"]
	if seat["dai"] and type != "mahjong":
		return false
	if type != "mahjong" and (seat["melds"] as Array).size() >= SETS_PER_HAND:
		return false
	if type == "mahjong":
		return _is_winning_hand(p, (seat["hand"] as Array) + [tile], tile, _last_discard["by"])
	var hand_tiles: Array = claim["handTiles"]
	var need := 3 if type == "kong" else 2
	if hand_tiles.size() != need:
		return false
	if _remove_all(seat["hand"], hand_tiles) == null:
		return false
	if type != "kong" and (seat["hand"] as Array).size() - need < 1:
		return false
	var g = MjGroups.classify_meld(hand_tiles + [tile], rules)
	if g == null:
		return false
	if type == "kong":
		return g["type"] == "kong"
	if type == "pung":
		return g["type"] == "pung"
	if g["type"] != "chow":
		return false
	# Chow only from the player just before p.
	var from: int = _last_discard["by"]
	return n == 2 or from == posmod(p - 1, n)


## Pacific: a normal win leaves only the pair in hand. Rulesets with full_hand_wins accept a
## complete hand. The ruleset has the final say (e.g. a yaku is needed).
func _is_winning_hand(p: int, hand: Array, winning_tile: String, discarder) -> bool:
	var seat: Dictionary = seats[p]
	var declared: int = (seat["melds"] as Array).size()
	var shape_ok: bool
	if seat["dai"] or ruleset.full_hand_wins:
		shape_ok = _completes_hand(hand, declared)
	else:
		shape_ok = hand.size() == 2 and _completes_hand(hand, declared)
	if not shape_ok:
		return false
	return ruleset.can_win(_win_context(p, hand, winning_tile, discarder))


func _seat_results() -> Array:
	return seats.map(func(s): return {"melds": s["melds"], "bonus": s["bonus"], "jokerPenalty": s["jokerPenalty"], "dai": s["dai"]})


func _win_context(winner: int, full_hand: Array, winning_tile: String, discarder) -> Dictionary:
	return {
		"playerCount": seats.size(),
		"winner": winner,
		"discarder": discarder,
		"dealer": config["firstPlayer"],
		"roundWind": config["roundWind"],
		"fullHand": full_hand,
		"winningTile": winning_tile,
		"seats": _seat_results(),
		"rules": rules,
	}


func _complete_win(winner: int, full_hand: Array, discarder, winning_tile: String) -> void:
	var deltas := ruleset.settle_win(_win_context(winner, full_hand, winning_tile, discarder))
	result = {"outcome": "win", "winner": winner, "discarder": discarder, "dai": seats[winner]["dai"], "deltas": deltas}
	phase = "ended"
	_event({"type": "win", "result": result})


func _finish_draw() -> void:
	var deltas := ruleset.settle_draw({
		"playerCount": seats.size(),
		"dealer": config["firstPlayer"],
		"seats": _seat_results(),
		"rules": rules,
	})
	result = {"outcome": "draw", "winner": null, "discarder": null, "dai": false, "deltas": deltas}
	phase = "ended"
	_event({"type": "draw-game", "result": result})
