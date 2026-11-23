class_name MjRiichi
extends RefCounted
## Port of Pacific Mahjong src/engine/riichi.ts: Riichi hand scoring for Riichi, Tsumo, Tanyao,
## Yakuhai, Toitoi, Honitsu, Pinfu and Chiitoitsu. No Dora or Yakuman yet.
## input: {concealed: [tile], winningTile, melds: [{type: pung|kong|chow, tiles}], tsumo, riichi,
##         seatWind: 0-3, roundWind: 0-3}
## score: {han, fu, yaku: [String], basic}

const WIND_BASE := 27
const DRAGON_FIRST := 31


static func _is_dragon(k: int) -> bool:
	return k >= DRAGON_FIRST


static func _is_honor(k: int) -> bool:
	return k >= 27


static func _value(k: int) -> int:
	return k % 9 + 1


static func _suit(k: int) -> int:
	return k / 9


static func _term_or_honor(k: int) -> bool:
	return _is_honor(k) or _value(k) == 1 or _value(k) == 9


static func _up100(x: float) -> int:
	return int(ceil(x / 100.0)) * 100


## Basic points before the dealer / non-dealer multiplier. Mangan caps at 2000.
static func basic_points(han: int, fu: int) -> int:
	if han >= 13:
		return 8000
	if han >= 11:
		return 6000
	if han >= 8:
		return 4000
	if han >= 6:
		return 3000
	if han >= 5:
		return 2000
	return mini(fu * int(pow(2, han + 2)), 2000)


static func payments(score: Dictionary, dealer: bool, tsumo: bool) -> Dictionary:
	var basic: int = score["basic"]
	if not tsumo:
		return {"ron": _up100(basic * (6 if dealer else 4)), "tsumoDealer": 0, "tsumoOther": 0}
	return {
		"ron": 0,
		"tsumoDealer": _up100(basic * 2),
		"tsumoOther": _up100(basic * 2) if dealer else _up100(basic),
	}


## Every way to split the counts into sets_needed sets plus a pair: [{pair, sets: [{type, start}]}].
static func _decompositions(counts: Array, sets_needed: int) -> Array:
	var out := []
	var c := counts.duplicate()
	var sets := []
	_walk(c, sets, sets_needed, -1, out)
	return out


static func _walk(c: Array, sets: Array, needed: int, pair: int, out: Array) -> void:
	var i := -1
	for k in c.size():
		if c[k] > 0:
			i = k
			break
	if i == -1:
		if pair != -1 and sets.size() == needed:
			out.append({"pair": pair, "sets": sets.duplicate(true)})
		return
	if sets.size() > needed:
		return
	if pair == -1 and c[i] >= 2:
		c[i] -= 2
		_walk(c, sets, needed, i, out)
		c[i] += 2
	if c[i] >= 3 and sets.size() < needed:
		c[i] -= 3
		sets.append({"type": "pung", "start": i})
		_walk(c, sets, needed, pair, out)
		sets.pop_back()
		c[i] += 3
	if not _is_honor(i) and _value(i) <= 7 and c[i + 1] > 0 and c[i + 2] > 0 and sets.size() < needed:
		c[i] -= 1
		c[i + 1] -= 1
		c[i + 2] -= 1
		sets.append({"type": "chow", "start": i})
		_walk(c, sets, needed, pair, out)
		sets.pop_back()
		c[i] += 1
		c[i + 1] += 1
		c[i + 2] += 1


## The best score for a winning hand, or null when it has no yaku (not a legal win).
static func score(input: Dictionary):
	var melds: Array = input["melds"]
	var concealed: Array = input["concealed"]
	var sets_in_hand := 4 - melds.size()
	if concealed.size() != 3 * sets_in_hand + 2:
		return null
	var counts := []
	counts.resize(34)
	counts.fill(0)
	for t in concealed:
		var k := MjTiles.kind_index(t)
		if k < 0:
			return null
		counts[k] += 1
	var wk := MjTiles.kind_index(input["winningTile"])
	if wk < 0 or counts[wk] == 0:
		return null
	var closed := melds.is_empty()
	var candidates := []
	if closed and counts.count(2) == 7:
		var yaku := ["chiitoitsu"]
		var han := 2
		if input["riichi"]:
			yaku.append("riichi")
			han += 1
		if input["tsumo"]:
			yaku.append("tsumo")
			han += 1
		candidates.append({"han": han, "fu": 25, "yaku": yaku, "basic": basic_points(han, 25)})
	for d in _decompositions(counts, sets_in_hand):
		var s = _score_shape(input, d, closed, wk)
		if s != null:
			candidates.append(s)
	if candidates.is_empty():
		return null
	var best: Dictionary = candidates[0]
	for c in candidates:  # first of the highest (basic, han, fu), like a stable sort
		if c["basic"] > best["basic"] or (c["basic"] == best["basic"] and (c["han"] > best["han"] or (c["han"] == best["han"] and c["fu"] > best["fu"]))):
			best = c
	return best


static func _score_shape(input: Dictionary, d: Dictionary, closed: bool, wk: int):
	var yaku := []
	var han := 0
	var dsets: Array = d["sets"]
	var win_in_pair: bool = d["pair"] == wk
	var win_set := -1
	for k in dsets.size():
		var s: Dictionary = dsets[k]
		if (s["start"] == wk) if s["type"] == "pung" else (wk >= s["start"] and wk <= s["start"] + 2):
			win_set = k
			break
	var wait := ""
	var win_pung_open := false
	if win_in_pair and win_set == -1:
		wait = "tanki"
	elif win_set != -1 and dsets[win_set]["type"] == "pung":
		wait = "shanpon"
		win_pung_open = not input["tsumo"]
	elif win_set != -1:
		var st: int = dsets[win_set]["start"]
		if wk == st + 1:
			wait = "kanchan"
		elif wk == st and _value(st) == 7:
			wait = "penchan"
		elif wk == st + 2 and _value(st) == 1:
			wait = "penchan"
		else:
			wait = "ryanmen"
	else:
		return null

	var all_sets := []
	for k in dsets.size():
		var s: Dictionary = dsets[k]
		var st: int = s["start"]
		all_sets.append({
			"type": s["type"],
			"open": s["type"] == "pung" and k == win_set and win_pung_open,
			"tiles": [st, st, st] if s["type"] == "pung" else [st, st + 1, st + 2],
		})
	for m in input["melds"]:
		all_sets.append({"type": m["type"], "open": true, "tiles": (m["tiles"] as Array).map(func(t): return MjTiles.kind_index(t))})

	var pair_kind: int = d["pair"]
	var all_kinds := []
	for s in all_sets:
		all_kinds.append_array(s["tiles"])
	all_kinds.append(pair_kind)
	all_kinds.append(pair_kind)

	var honor_or_terminal := all_kinds.any(func(k): return _term_or_honor(k))
	var suits := {}
	for k in all_kinds:
		if not _is_honor(k):
			suits[_suit(k)] = true
	var has_honor := all_kinds.any(func(k): return _is_honor(k))
	var seat_wind: int = WIND_BASE + int(input["seatWind"])
	var round_wind: int = WIND_BASE + int(input["roundWind"])

	if input["riichi"] and closed:
		yaku.append("riichi")
		han += 1
	if input["tsumo"] and closed:
		yaku.append("tsumo")
		han += 1
	if not honor_or_terminal:
		yaku.append("tanyao")
		han += 1
	if all_sets.all(func(s): return s["type"] != "chow"):
		yaku.append("toitoi")
		han += 2
	if suits.size() == 1 and has_honor:
		yaku.append("honitsu")
		han += 3 if closed else 2
	for s in all_sets:
		if s["type"] == "chow":
			continue
		var k: int = s["tiles"][0]
		if _is_dragon(k):
			yaku.append("yakuhai")
			han += 1
		elif k == seat_wind:
			yaku.append("seat wind")
			han += 1
		elif k == round_wind:
			yaku.append("round wind")
			han += 1
	var pair_yakuhai := _is_dragon(pair_kind) or pair_kind == seat_wind or pair_kind == round_wind
	var pinfu: bool = closed and all_sets.all(func(s): return s["type"] == "chow") and not pair_yakuhai and wait == "ryanmen"
	if pinfu:
		yaku.append("pinfu")
		han += 1
	if han == 0:
		return null

	if pinfu and input["tsumo"]:
		return {"han": han, "fu": 20, "yaku": yaku, "basic": basic_points(han, 20)}
	var fu := 20
	if input["tsumo"]:
		fu += 2
	if not input["tsumo"] and closed:
		fu += 10
	if _is_dragon(pair_kind):
		fu += 2
	if pair_kind == seat_wind:
		fu += 2
	if pair_kind == round_wind:
		fu += 2
	if wait == "tanki" or wait == "kanchan":
		fu += 2
	for s in all_sets:
		if s["type"] == "chow":
			continue
		var v := 2 if s["open"] else 4
		if _term_or_honor(s["tiles"][0]):
			v *= 2
		if s["type"] == "kong":
			v *= 4
		fu += v
	fu = maxi(30, int(ceil(fu / 10.0)) * 10)
	return {"han": han, "fu": fu, "yaku": yaku, "basic": basic_points(han, fu)}
