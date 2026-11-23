class_name MahjongGame
extends Node
## Plays rounds of the ported engine (MjRound + MjBot) on a MahjongTable: bots act on a timer, the
## human (engine seat 0) discards by tapping and calls through the table's call bar.
## Place it next to a MahjongTable and set `table`; call start() to deal.

signal round_finished(result: Dictionary)
## The player pressed "Leave table" (only shown when leave_button is on).
signal leave_requested

@export var table: MahjongTable
@export_enum("pacific", "riichi") var rules := "pacific"
@export_range(2, 4) var player_count := 4
@export var jokers := true
@export var flowers_seasons := true
@export var shuang_dan := true
## Seconds between bot steps (draws go a bit quicker).
@export var bot_delay := 0.45
## Let bots play the human seat too (for demos, screenshots and an empty table on the promenade).
@export var autoplay := false
## With autoplay, seconds before the next round is dealt automatically.
@export var autoplay_next_round := 4.0
## Show a "Leave table" button (for touch screens, where there is no Esc key).
@export var leave_button := false

const HUMAN := 0
const WINDS := ["E", "S", "W", "N"]
const ROUND_NAMES := ["East", "South", "West", "North"]
const MAX_MELD_BUTTONS := 5

var round: MjRound
var scores: Array = []
var round_number := 0
var dealer := 0

var _seed := 0
var _timer := 0.0
var _stacks := 17
var _draw_order: Array[int] = []
var _sideways: Array = []      # per engine seat: sideways index for each meld (-1 = from hand)
var _dai_index: Array = []
var _drawn: Array = []         # per engine seat: tile drawn this turn, shown apart
var _last_discard: Array = []
var _shown_hand: Array = []    # the human's tiles in display order (drawn tile last)
var _actions: Dictionary = {}  # call-bar label -> Callable
var _callout: Label
var _callout_time := 0.0
var _result_label: Label
var _layer: CanvasLayer
var _ended_time := 0.0


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	_layer = layer
	var leave := Button.new()
	leave.text = "Leave table"
	leave.custom_minimum_size = Vector2(150, 52)
	ShibuyaLcarsUI.style_lcars_button(leave, ShibuyaLcarsUI.COL_PEACH)
	leave.add_theme_font_size_override("font_size", 20)
	leave.position = Vector2(24, 24)
	leave.visible = leave_button
	leave.pressed.connect(func() -> void: leave_requested.emit())
	layer.add_child(leave)
	_callout = ShibuyaLcarsUI.make_stroked_label(64, ShibuyaLcarsUI.COL_YELLOW, 6, Vector2(4, 4))
	_callout.set_anchors_preset(Control.PRESET_CENTER)
	_callout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout.visible = false
	layer.add_child(_callout)
	_result_label = ShibuyaLcarsUI.make_stroked_label(30, ShibuyaLcarsUI.COL_WHITE, 4, Vector2(3, 3))
	_result_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.position.y = 40
	layer.add_child(_result_label)
	table.tile_confirmed.connect(_on_tile_confirmed)
	table.tile_selected.connect(func(_i: int) -> void: _refresh_calls())
	table.call_chosen.connect(_on_call)


## Start a new game (scores reset) and deal the first round.
func start(start_seed := -1) -> void:
	if not is_node_ready():
		await ready  # the overlay labels are built in _ready
	_seed =start_seed if start_seed >= 0 else int(Time.get_unix_time_from_system() * 1000.0) & 0x7FFFFFFF
	scores = []
	scores.resize(player_count)
	scores.fill(25000 if rules == "riichi" else 0)
	round_number = 0
	dealer = 0
	_deal()


func _deal() -> void:
	var deal_seed := _seed + round_number * 7919
	_sideways = []
	_dai_index = []
	_drawn = []
	for i in player_count:
		_sideways.append([])
		_dai_index.append(-1)
		_drawn.append("")
	_last_discard = []
	_result_label.text = ""
	round = MjRound.new({
		"playerCount": player_count, "jokers": jokers and rules == "pacific", "flowersSeasons": flowers_seasons,
		"shuangDan": shuang_dan and rules == "pacific", "seed": deal_seed, "firstPlayer": dealer,
		"roundWind": (round_number / player_count) % 4,
		"ruleset": MjRuleset.riichi() if rules == "riichi" else MjRuleset.pacific(),
		"onEvent": _on_event,
	})
	_build_wall(deal_seed)
	_timer = bot_delay
	table.selected = -1
	_show()
	_refresh_calls()


# ---------------------------------------------------------------- engine seat <-> table seat
## Two players sit across from each other; three leave the left seat empty.
func _table_seat(s: int) -> int:
	return s * 2 if player_count == 2 else s


func _build_wall(deal_seed: int) -> void:
	var total := round.wall_remaining() + _dealt_count()
	_stacks = maxi(17, ceili(total / 8.0))
	var slots := 4 * _stacks * 2
	var start := deal_seed % (4 * _stacks)
	_draw_order.clear()
	for k in 4 * _stacks:
		var stack := posmod(start - k, 4 * _stacks)
		_draw_order.append(stack * 2 + 1)
		_draw_order.append(stack * 2)
	_draw_order.resize(total)  # spare slots at the end of a short wall stay empty
	assert(_draw_order.size() <= slots)


func _dealt_count() -> int:
	var n := 0
	for s in round.seats:
		n += (s["hand"] as Array).size() + (s["bonus"] as Array).size()
	return n


# ---------------------------------------------------------------- events
func _on_event(e: Dictionary) -> void:
	var seat: int = e.get("seat", -1)
	match e["type"]:
		"draw":
			_drawn[seat] = e["tile"]
			if seat == HUMAN:
				table.selected = -1
		"discard":
			_drawn[seat] = ""
			_last_discard = [seat, (round.discard_piles[seat] as Array).size() - 1]
		"meld":
			_sideways[seat].append(-1)
			_drawn[seat] = ""
		"claim":
			_last_discard = []
			if e["claim"] != "mahjong":
				_sideways[seat].append(3 if e["claim"] == "kong" else 2)
			_say({"mahjong": "Mahjong!", "kong": "Kong!", "pung": "Pung!", "chow": "Chow!"}[e["claim"]])
		"dai":
			_dai_index[seat] = (round.discard_piles[seat] as Array).size()
			_say("Dai!")
		"win", "draw-game":
			_finish(e["result"])


func _say(text: String) -> void:
	_callout.text = text
	_callout.visible = true
	_callout_time = 1.1


func _finish(result: Dictionary) -> void:
	var deltas: Array = result["deltas"]
	for i in player_count:
		scores[i] += deltas[i]
	if result["outcome"] == "win":
		var who := "You win" if int(result["winner"]) == HUMAN and not autoplay else "Seat %d wins" % int(result["winner"])
		var how := "self-drawn" if result["discarder"] == null else "on seat %d's discard" % int(result["discarder"])
		var gain: float = deltas[int(result["winner"])]
		_result_label.text = "%s %s  (+%s)" % [who, how, str(snappedf(gain, 0.5)).trim_suffix(".0")]
		if result["discarder"] == null:
			_say("Tsumo!" if rules == "riichi" else "Mahjong!")
	else:
		_result_label.text = "Wall empty: draw"
	round_finished.emit(result)


# ---------------------------------------------------------------- loop
func _process(delta: float) -> void:
	if _callout_time > 0.0:
		_callout_time -= delta
		_callout.visible = _callout_time > 0.0
	if round == null:
		return
	if round.phase == "ended":
		if autoplay:
			_ended_time += delta
			if _ended_time >= autoplay_next_round:
				_next_round()
		return
	_ended_time = 0.0
	if not autoplay and MjBot.needs_human(round, HUMAN):
		return
	_timer -= delta
	if _timer > 0.0:
		return
	var was := round.phase
	MjBot.step(round, -1 if autoplay else HUMAN)
	_timer = bot_delay * (0.4 if was == "draw" else 1.0)
	_show()
	_refresh_calls()


func _show() -> void:
	var seats := []
	for i in 4:
		seats.append({})
	for s in player_count:
		var seat: Dictionary = round.seats[s]
		var hand: Array = (seat["hand"] as Array).duplicate()
		var drawn: String = _drawn[s]
		if drawn != "" and drawn in hand and round.current == s and round.phase in ["act", "discard"]:
			hand.erase(drawn)
		else:
			drawn = ""
		hand.sort_custom(func(a, b): return _sort_key(a) < _sort_key(b))
		if s == HUMAN:
			_shown_hand = hand + ([drawn] if drawn != "" else [])
		var melds := []
		for k in (seat["melds"] as Array).size():
			var side: int = _sideways[s][k] if k < _sideways[s].size() else -1
			melds.append({"tiles": seat["melds"][k]["tiles"], "sideways": side})
		seats[_table_seat(s)] = {
			"hand": hand, "drawn": drawn, "melds": melds, "pond": round.discard_piles[s],
			"riichi_index": _dai_index[s], "open": round.phase == "ended",
		}
	var present := []
	present.resize(4 * _stacks * 2)
	present.fill(false)
	var taken := _draw_order.size() - round.wall_remaining()
	for k in range(taken, _draw_order.size()):
		present[_draw_order[k]] = true
	var console_seats := []
	for i in 4:
		console_seats.append({})
	for s in player_count:
		console_seats[_table_seat(s)] = {"wind": WINDS[posmod(s - dealer, player_count)], "score": scores[s]}
	var last := []
	if _last_discard.size() == 2 and round.phase == "claim":
		last = [_table_seat(_last_discard[0]), _last_discard[1]]
	table.show_state({
		"seats": seats,
		"wall": {"stacks": _stacks, "present": present},
		"last_discard": last,
		"console": {
			"round": "%s %d" % [ROUND_NAMES[(round_number / player_count) % 4], round_number % player_count + 1],
			"left": round.wall_remaining(), "turn": _table_seat(round.current), "seats": console_seats,
		},
	})


static func _sort_key(code: String) -> int:
	var k := MjTiles.kind_index(code)
	if k >= 0:
		return k
	return 100 if code == MjTiles.JOKER else 200 + code.unicode_at(0) * 10 + code.unicode_at(1)


# ---------------------------------------------------------------- human actions
func _refresh_calls() -> void:
	_actions.clear()
	if round == null:
		table.set_calls([])
		return
	if round.phase == "ended":
		_actions["Next round"] = _next_round
	elif not autoplay and round.phase == "claim" and HUMAN in round.awaiting_claim_from():
		var tile: String = round.last_discard_tile()
		var seen := {}
		for c in round.find_claims(HUMAN, tile):
			var label := _claim_label(c, tile)
			if seen.has(label) or seen.size() >= MAX_MELD_BUTTONS:
				continue
			seen[label] = true
			_actions[label] = _respond.bind(c)
		_actions["Pass"] = _respond.bind(null)
	elif not autoplay and round.current == HUMAN and round.phase in ["act", "discard"]:
		if round.can_go_out(HUMAN):
			_actions["Mahjong"] = func() -> void: _act(round.mahjong())
		if round.phase == "act":
			var hand: Array = round.seats[HUMAN]["hand"]
			var seen := {}
			for o in round.meld_options(hand):
				if (o as Array).size() >= hand.size() or (round.must_play_joker and not MjTiles.JOKER in o):
					continue
				var g = MjGroups.classify_meld(o, round.rules)
				var label := "%s %s" % [String(g["type"]).capitalize(), " ".join(_sorted(o))]
				if seen.has(label) or seen.size() >= MAX_MELD_BUTTONS:
					continue
				seen[label] = true
				_actions[label] = _meld.bind(o, g["type"] == "kong")
			var dai_tile := _selected_tile()
			if dai_tile != "" and (round.seats[HUMAN]["melds"] as Array).is_empty() and not round.must_play_joker:
				var after: Array = (hand as Array).duplicate()
				after.erase(dai_tile)
				if not round.waiting_tiles(after, 0).is_empty():
					_actions["Dai (%s)" % dai_tile] = func() -> void: _act(round.call_dai(dai_tile))
	if round.phase != "ended":
		var must_joker: bool = not autoplay and round.current == HUMAN and round.must_play_joker
		_result_label.text = "You drew a Joker: play it in a meld" if must_joker else ""
	table.set_calls(_actions.keys())


func _claim_label(c: Dictionary, tile: String) -> String:
	if c["type"] == "mahjong":
		return "Mahjong"
	return "%s %s" % [String(c["type"]).capitalize(), " ".join(_sorted((c["handTiles"] as Array) + [tile]))]


func _sorted(tiles: Array) -> Array:
	var t := tiles.duplicate()
	t.sort_custom(func(a, b): return _sort_key(a) < _sort_key(b))
	return t


func _selected_tile() -> String:
	var i := table.selected
	return String(_shown_hand[i]) if i >= 0 and i < _shown_hand.size() else ""


func _on_call(label: String) -> void:
	if _actions.has(label):
		(_actions[label] as Callable).call()


func _respond(claim) -> void:
	_act(round.respond(HUMAN, claim))


func _meld(tiles: Array, is_kong: bool) -> void:
	_act(round.kong(tiles) if is_kong else round.meld(tiles))


func _on_tile_confirmed(index: int) -> void:
	if autoplay or round == null or round.current != HUMAN or not round.phase in ["act", "discard"]:
		return
	if index < 0 or index >= _shown_hand.size():
		return
	_act(round.discard(_shown_hand[index]))


func _act(err: String) -> void:
	if err != "":
		_say(err)
	table.selected = -1
	_timer = bot_delay
	_show()
	_refresh_calls()


func _next_round() -> void:
	var r: Dictionary = round.result
	# The dealer keeps the deal after winning; otherwise it passes on.
	if not (r["outcome"] == "win" and int(r["winner"]) == dealer):
		dealer = (dealer + 1) % player_count
		round_number += 1
	_seed += 1
	_deal()


## Show or hide everything this game draws on screen (call-outs, result line, call bar).
func set_overlay(on: bool) -> void:
	if not is_node_ready():
		await ready
	_layer.visible = on
	table.set_overlay(on)
