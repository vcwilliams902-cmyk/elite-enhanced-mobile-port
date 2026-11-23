class_name MjGroups
extends RefCounted
## Port of Pacific Mahjong src/engine/groups.ts.
## A group is {type, naturals: Array[int] (kind indices of the real tiles), jokers: int}.
## Types: pair, pung, kong, chow, shuang (even runs), dan (odd runs).
## rules is {shuangDan: bool}.

const CHOW_STARTS := [1, 2, 3, 4, 5, 6, 7]
const SHUANG_STARTS := [2, 4]
const DAN_STARTS := [1, 3, 5]


static func suit_of(kind: int) -> int:
	return kind / 9


static func value_of(kind: int) -> int:
	return kind % 9 + 1


static func group(type: String, naturals: Array, jokers: int) -> Dictionary:
	return {"type": type, "naturals": naturals, "jokers": jokers}


static func is_honor_group(g: Dictionary) -> bool:
	var n: Array = g["naturals"]
	return n.size() > 0 and MjTiles.is_honor_kind(n[0])


## The meld these tiles form, Jokers wild, or null. Needs at least one real tile.
static func classify_meld(tiles: Array, rules: Dictionary):
	var naturals: Array = []
	var jokers := 0
	for t in tiles:
		if t == MjTiles.JOKER:
			jokers += 1
			continue
		var k := MjTiles.kind_index(t)
		if k < 0:
			return null
		naturals.append(k)
	var n := tiles.size()
	if naturals.is_empty():
		return null
	if naturals.all(func(k): return k == naturals[0]):
		if n == 3:
			return group("pung", naturals, jokers)
		if n == 4:
			return group("kong", naturals, jokers)
		return null
	if n != 3:
		return null
	if naturals.any(func(k): return MjTiles.is_honor_kind(k)):
		return null
	var suit := suit_of(naturals[0])
	if naturals.any(func(k): return suit_of(k) != suit):
		return null
	var patterns := [["chow", CHOW_STARTS, 1]]
	if rules.get("shuangDan", false):
		patterns.append(["shuang", SHUANG_STARTS, 2])
		patterns.append(["dan", DAN_STARTS, 2])
	var values: Array = naturals.map(func(k): return value_of(k))
	var distinct := true
	for i in values.size():
		if values.find(values[i]) != i:
			distinct = false
	for p in patterns:
		var step: int = p[2]
		for start in p[1]:
			var window := [start, start + step, start + 2 * step]
			if distinct and values.all(func(v): return v in window):
				return group(p[0], naturals, jokers)
	return null


## Exactly one pair plus any number of melds, or null.
static func decompose(tiles: Array, rules: Dictionary):
	var counts: Array[int] = []
	counts.resize(34)
	counts.fill(0)
	var jokers := 0
	for t in tiles:
		if t == MjTiles.JOKER:
			jokers += 1
			continue
		var k := MjTiles.kind_index(t)
		if k < 0:
			return null
		counts[k] += 1
	return _solve(counts, jokers, false, rules)


static func _first_positive(c: Array[int]) -> int:
	for i in c.size():
		if c[i] > 0:
			return i
	return -1


## The smallest remaining tile must be in a group, so only groups holding it are tried.
static func _solve(c: Array[int], j: int, pair_used: bool, rules: Dictionary):
	var i := _first_positive(c)
	if i == -1:
		return [] if j == 0 and pair_used else null

	if not pair_used:
		if c[i] >= 2:
			var d := c.duplicate()
			d[i] -= 2
			var r = _solve(d, j, true, rules)
			if r != null:
				return [group("pair", [i, i], 0)] + r
		if c[i] >= 1 and j >= 1:
			var d := c.duplicate()
			d[i] -= 1
			var r = _solve(d, j - 1, true, rules)
			if r != null:
				return [group("pair", [i], 1)] + r

	for size in [3, 4]:
		var nat := mini(c[i], size)
		var need: int = size - nat
		if need > j:
			continue
		var d := c.duplicate()
		d[i] -= nat
		var r = _solve(d, j - need, pair_used, rules)
		if r != null:
			var nats := []
			for _k in nat:
				nats.append(i)
			return [group("pung" if size == 3 else "kong", nats, need)] + r

	var runs := [
		["chow", [0, 1, 2], CHOW_STARTS, 2],
		["shuang", [0, 2, 4], SHUANG_STARTS, 4],
		["dan", [0, 2, 4], DAN_STARTS, 4],
	]
	for run in runs:
		if run[0] != "chow" and not rules.get("shuangDan", false):
			continue
		var offsets: Array = run[1]
		for s in range(maxi(0, i - run[3]), i + 1):
			if not value_of(s) in run[2]:
				continue
			var suit := suit_of(s)
			if offsets.any(func(o): return s + o >= 27 or suit_of(s + o) != suit):
				continue
			var d := c.duplicate()
			var used := []
			var need := 0
			for o in offsets:
				var idx: int = s + o
				if d[idx] > 0:
					d[idx] -= 1
					used.append(idx)
				else:
					need += 1
			if need > j:
				continue
			var r = _solve(d, j - need, pair_used, rules)
			if r != null:
				return [group(run[0], used, need)] + r
	return null


## All k-element combinations of items, in order.
static func combinations(items: Array, k: int) -> Array:
	var out := []
	_walk(items, k, 0, [], out)
	return out


static func _walk(items: Array, k: int, start: int, acc: Array, out: Array) -> void:
	if acc.size() == k:
		out.append(acc.duplicate())
		return
	for i in range(start, items.size()):
		acc.append(items[i])
		_walk(items, k, i + 1, acc, out)
		acc.pop_back()
