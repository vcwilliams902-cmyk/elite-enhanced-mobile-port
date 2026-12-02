extends MjRuleset
## Pacific Mahjong, the house ruleset (pacificRuleset in ruleset.ts).


func _init() -> void:
	name = "Pacific Mahjong"
	full_hand_wins = false


func can_win(_ctx: Dictionary) -> bool:
	return true


func settle_win(ctx: Dictionary) -> Array:
	var seats: Array = ctx["seats"]
	var winner: int = ctx["winner"]
	var seat: Dictionary = seats[winner]
	var groups = MjGroups.decompose(ctx["fullHand"], ctx["rules"])
	var hand_points := MjRuleset.pacific_hand_points(seat["melds"], groups, seat["bonus"], true)
	var deltas := seats.map(func(s): return float(s["jokerPenalty"]))
	for other in int(ctx["playerCount"]):
		if other == winner:
			continue
		var multiplier := 2.0 if ctx["discarder"] != null and other == int(ctx["discarder"]) else 1.0
		var pay: float = multiplier * (hand_points + (MjRuleset.DAI_BONUS if seat["dai"] else 0))
		deltas[winner] += pay
		deltas[other] -= pay
	return deltas


func settle_draw(ctx: Dictionary) -> Array:
	return (ctx["seats"] as Array).map(func(s): return MjRuleset.pacific_hand_points(s["melds"], [], s["bonus"], false) + float(s["jokerPenalty"]))
