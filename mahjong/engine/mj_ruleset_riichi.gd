extends MjRuleset
## Riichi (riichiRuleset in ruleset.ts): yaku, fu and the dealer payment table. Dai counts as
## riichi. Draws pay nothing (no noten bappu yet).


func _init() -> void:
	name = "Riichi"
	full_hand_wins = true


func _riichi_input(ctx: Dictionary, seat: Dictionary) -> Dictionary:
	var n: int = ctx["playerCount"]
	var melds := []
	for m in seat["melds"]:
		assert(m["type"] in ["pung", "kong", "chow"], "Riichi has no %s melds" % m["type"])
		melds.append({"type": m["type"], "tiles": m["tiles"]})
	return {
		"concealed": ctx["fullHand"],
		"winningTile": ctx["winningTile"],
		"melds": melds,
		"tsumo": ctx["discarder"] == null,
		"riichi": seat["dai"],
		"seatWind": posmod(int(ctx["winner"]) - int(ctx["dealer"]), n),
		"roundWind": ctx["roundWind"],
	}


func can_win(ctx: Dictionary) -> bool:
	return MjRiichi.score(_riichi_input(ctx, ctx["seats"][ctx["winner"]])) != null


func settle_win(ctx: Dictionary) -> Array:
	var seats: Array = ctx["seats"]
	var winner: int = ctx["winner"]
	var score = MjRiichi.score(_riichi_input(ctx, seats[winner]))
	var deltas := seats.map(func(s): return float(s["jokerPenalty"]))
	if score == null:
		return deltas
	var tsumo: bool = ctx["discarder"] == null
	var dealer: int = ctx["dealer"]
	var pay := MjRiichi.payments(score, winner == dealer, tsumo)
	if tsumo:
		for other in int(ctx["playerCount"]):
			if other == winner:
				continue
			var amount: int = pay["tsumoDealer"] if other == dealer else pay["tsumoOther"]
			deltas[winner] += amount
			deltas[other] -= amount
	else:
		deltas[winner] += pay["ron"]
		deltas[int(ctx["discarder"])] -= pay["ron"]
	return deltas


func settle_draw(ctx: Dictionary) -> Array:
	return (ctx["seats"] as Array).map(func(s): return float(s["jokerPenalty"]))
