class_name MjTiles
extends RefCounted
## Port of Pacific Mahjong src/engine/tiles.ts. Tiles are Strings:
##   p1-p9 pin, b1-b9 bamboo, d1-d9 dot, We Ws Ww Wn winds, Dr Dg Dw dragons,
##   J joker, F1-F4 flowers, S1-S4 seasons.
## Behaviour must match the TypeScript engine exactly: mahjong/tests/run_engine_tests.gd replays
## its shared cases (test/cases/engine_cases.json in Pacific Mahjong).

const JOKER := "J"
const WINDS: Array[String] = ["We", "Ws", "Ww", "Wn"]
const DRAGONS: Array[String] = ["Dr", "Dg", "Dw"]
const M32 := 0xFFFFFFFF

## The 34 tile kinds in index order: pin, bamboo, dot (1-9 each), winds, dragons.
static var KINDS: Array[String] = _make_kinds()


static func _make_kinds() -> Array[String]:
	var out: Array[String] = []
	for suit in ["p", "b", "d"]:
		for n in range(1, 10):
			out.append("%s%d" % [suit, n])
	out.append_array(WINDS)
	out.append_array(DRAGONS)
	return out


## Index in KINDS, or -1 for Jokers, Flowers and Seasons.
static func kind_index(tile: String) -> int:
	return KINDS.find(tile)


static func is_joker(t: String) -> bool:
	return t == JOKER


static func is_flower(t: String) -> bool:
	return t.length() == 2 and t[0] == "F" and t[1] in ["1", "2", "3", "4"]


static func is_season(t: String) -> bool:
	return t.length() == 2 and t[0] == "S" and t[1] in ["1", "2", "3", "4"]


static func is_bonus(t: String) -> bool:
	return is_flower(t) or is_season(t)


static func is_honor_kind(kind: int) -> bool:
	return kind >= 27


## 136 core tiles, plus 4 Jokers and 8 Flowers/Seasons when asked.
static func build_deck(jokers: bool, flowers_seasons: bool) -> Array[String]:
	var deck: Array[String] = []
	for kind in KINDS:
		for i in 4:
			deck.append(kind)
	if jokers:
		for i in 4:
			deck.append(JOKER)
	if flowers_seasons:
		for i in range(1, 5):
			deck.append("F%d" % i)
			deck.append("S%d" % i)
	return deck


## Low 32 bits of a * b, like JavaScript's Math.imul.
static func imul(a: int, b: int) -> int:
	a &= M32
	b &= M32
	return (a * (b & 0xFFFF) + (((a * (b >> 16)) & 0xFFFF) << 16)) & M32


## mulberry32, bit for bit the same as the TypeScript one, so a seed deals the same round.
static func mulberry32(seed: int) -> Callable:
	var state := [seed & M32]
	return func() -> float:
		state[0] = (state[0] + 0x6d2b79f5) & M32
		var t: int = state[0]
		t = imul(t ^ (t >> 15), t | 1)
		t ^= (t + imul(t ^ (t >> 7), t | 61)) & M32
		return float((t ^ (t >> 14)) & M32) / 4294967296.0


static func shuffle(items: Array, rng: Callable) -> Array:
	var a := items.duplicate()
	for i in range(a.size() - 1, 0, -1):
		var j := int(floor(float(rng.call()) * (i + 1)))
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp
	return a
