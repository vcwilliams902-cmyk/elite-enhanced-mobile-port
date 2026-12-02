extends SceneTree
## Replays Pacific Mahjong's shared engine cases (engine_cases.json, copied from that repo's
## test/cases/) against the GDScript port in mahjong/engine, and fails on any difference.
##
##   godot --headless --path . --script res://mahjong/tests/run_engine_tests.gd
##
## Refresh the cases after changing the TypeScript engine: there, `npm run cases`, then copy
## test/cases/engine_cases.json here.

const CASES := "res://mahjong/tests/engine_cases.json"
const MAX_REPORTS := 12

var failures := 0
var checked := 0


func _initialize() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	if typeof(data) != TYPE_DICTIONARY:
		printerr("cannot read ", CASES)
		quit(1)
		return
	_section("rng", data["rng"], _check_rng)
	_section("classify", data["classify"], _check_classify)
	_section("decompose", data["decompose"], _check_decompose)
	_section("waits", data["waits"], _check_waits)
	_section("riichi", data["riichi"]["hands"], _check_riichi)
	_section("basicPoints", data["riichi"]["basic"], func(c): _expect(c[2], MjRiichi.basic_points(int(c[0]), int(c[1])), "basic %s" % [c]))
	_section("rounds", data["rounds"], _check_round)
	print("%d checks, %d failures" % [checked, failures])
	quit(1 if failures > 0 else 0)


func _section(name: String, cases: Array, fn: Callable) -> void:
	var before := failures
	for c in cases:
		fn.call(c)
	print("%-12s %4d cases  %s" % [name, cases.size(), "ok" if failures == before else "%d FAILED" % (failures - before)])


func _expect(expected, actual, where: String) -> bool:
	checked += 1
	var diff := _diff(expected, actual, "")
	if diff == "":
		return true
	failures += 1
	if failures <= MAX_REPORTS:
		printerr("MISMATCH ", where, diff)
	return false


## "" when actual matches expected (numbers approximately; only expected's keys are checked).
static func _diff(e, a, path: String) -> String:
	if e == null or a == null:
		return "" if e == null and a == null else "\n  at %s: expected %s, got %s" % [path, e, a]
	if typeof(e) in [TYPE_FLOAT, TYPE_INT] and typeof(a) in [TYPE_FLOAT, TYPE_INT]:
		return "" if is_equal_approx(float(e), float(a)) else "\n  at %s: expected %s, got %s" % [path, e, a]
	if e is Array and a is Array:
		if e.size() != a.size():
			return "\n  at %s: expected %s, got %s" % [path, e, a]
		for i in e.size():
			var d := _diff(e[i], a[i], "%s[%d]" % [path, i])
			if d != "":
				return d
		return ""
	if e is Dictionary and a is Dictionary:
		for k in e:
			if not a.has(k):
				return "\n  at %s.%s: missing (expected %s)" % [path, k, e[k]]
			var d := _diff(e[k], a[k], "%s.%s" % [path, k])
			if d != "":
				return d
		return ""
	if typeof(e) == TYPE_STRING and typeof(a) in [TYPE_STRING, TYPE_STRING_NAME]:
		return "" if String(e) == String(a) else "\n  at %s: expected %s, got %s" % [path, e, a]
	return "" if typeof(e) == typeof(a) and e == a else "\n  at %s: expected %s (%s), got %s (%s)" % [path, e, type_string(typeof(e)), a, type_string(typeof(a))]


func _check_rng(c: Dictionary) -> void:
	var r := MjTiles.mulberry32(int(c["seed"]))
	var vals := []
	for i in (c["values"] as Array).size():
		vals.append(r.call())
	_expect(c["values"], vals, "rng seed %d" % c["seed"])
	var shuffled := MjTiles.shuffle(MjTiles.build_deck(true, true), MjTiles.mulberry32(int(c["seed"])))
	_expect(c["shuffled"], shuffled, "shuffle seed %d" % c["seed"])


func _check_classify(c: Dictionary) -> void:
	_expect(c["result"], MjGroups.classify_meld(c["tiles"], {"shuangDan": c["shuangDan"]}), "classify %s sd=%s" % [c["tiles"], c["shuangDan"]])


func _check_decompose(c: Dictionary) -> void:
	_expect(c["result"], MjGroups.decompose(c["tiles"], {"shuangDan": c["shuangDan"]}), "decompose %s sd=%s" % [c["tiles"], c["shuangDan"]])


func _check_waits(c: Dictionary) -> void:
	var round := MjRound.new({"playerCount": 4, "jokers": c["jokers"], "flowersSeasons": false, "shuangDan": c["shuangDan"], "seed": 1})
	_expect(c["result"], round.waiting_tiles(c["hand"], int(c["declared"])), "waits %s" % [c["hand"]])


func _check_riichi(c: Dictionary) -> void:
	var input: Dictionary = c["input"]
	input["seatWind"] = int(input["seatWind"])
	input["roundWind"] = int(input["roundWind"])
	var score = MjRiichi.score(input)
	if not _expect(c["result"], score, "riichi %s" % [input]) or score == null:
		return
	var pays := []
	for dealer in [false, true]:
		for tsumo in [false, true]:
			pays.append(MjRiichi.payments(score, dealer, tsumo))
	_expect(c["payments"], pays, "payments %s" % [input])


func _round_state(r: MjRound, full: bool) -> Dictionary:
	var s := {
		"phase": r.phase,
		"current": r.current,
		"wall": r.wall_remaining(),
		"mustPlayJoker": r.must_play_joker,
		"pending": r.awaiting_claim_from(),
	}
	if full:
		var seats := []
		for i in r.seats.size():
			var seat: Dictionary = r.seats[i]
			seats.append({
				"hand": seat["hand"], "melds": seat["melds"], "bonus": seat["bonus"],
				"dai": seat["dai"], "penalty": seat["jokerPenalty"], "pond": r.discard_piles[i],
			})
		s["seats"] = seats
		s["result"] = r.result
	return s


func _check_round(c: Dictionary) -> void:
	var cfg: Dictionary = (c["config"] as Dictionary).duplicate()
	for k in ["playerCount", "seed", "firstPlayer", "roundWind"]:
		cfg[k] = int(cfg[k])
	cfg["ruleset"] = MjRuleset.riichi() if c["rules"] == "riichi" else MjRuleset.pacific()
	var events := []
	cfg["onEvent"] = func(e: Dictionary) -> void: events.append(e)
	var r := MjRound.new(cfg)
	var steps: Array = c["steps"]
	var label := "round %s seed %d" % [c["rules"], cfg["seed"]]
	for i in steps.size():
		if i > 0:
			events.clear()
			MjBot.step(r, -1)
		var step: Dictionary = steps[i]
		var ok := _expect(step["events"], events, "%s step %d events" % [label, i])
		ok = _expect(step["state"], _round_state(r, (step["state"] as Dictionary).has("seats")), "%s step %d state" % [label, i]) and ok
		if not ok:
			return  # later steps only repeat the first difference
	_expect(true, r.phase == "ended", "%s ended" % label)
