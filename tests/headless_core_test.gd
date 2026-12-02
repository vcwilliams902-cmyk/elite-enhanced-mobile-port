extends SceneTree

## Pure headless test of the Coalition Officer x Privateer core in GameState.
## Zero 3D scenes loaded: verifies ViewMode transitions, Coalition rank ladder
## (Ensign -> Admiral), contract turn-in promotions, cartographics, and combat kills.

var _fails: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		print("PASS: %s%s" % [label, ("  " + detail) if detail != "" else ""])
	else:
		_fails += 1
		print("FAIL: %s%s" % [label, ("  " + detail) if detail != "" else ""])


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var gs: Node = root.get_node("GameState")
	gs.reset_new_game()

	# 1. Starting Coalition Officer identity & view mode
	_check(gs.pilot_rank() == "ENSIGN", "starts as Coalition ENSIGN", gs.pilot_rank())
	_check(gs.coalition_rank_index() == 0, "starts at rank index 0")
	_check(gs.view_mode == gs.ViewMode.FLIGHT, "starts in ViewMode.FLIGHT")

	# 2. Headless ViewMode transitions emit view_mode_changed
	var mode_events: Array = []
	gs.view_mode_changed.connect(func(mode: int, ctx: Dictionary) -> void:
		mode_events.append({"mode": mode, "ctx": ctx})
	)
	gs.dock_at_promenade("Pacifica Station")
	_check(gs.view_mode == gs.ViewMode.PROMENADE, "dock_at_promenade sets ViewMode.PROMENADE")
	_check(gs.docked_location_id == "Pacifica Station", "docked_location_id tracks station")

	gs.land_at_outpost("Barnard Listening Outpost", "Barnard's Star b")
	_check(gs.view_mode == gs.ViewMode.OUTPOST_VISTA, "land_at_outpost sets ViewMode.OUTPOST_VISTA")
	_check(String(gs.docked_context.get("planet_name", "")) == "Barnard's Star b", "outpost context preserves planet_name")

	gs.launch_to_flight()
	_check(gs.view_mode == gs.ViewMode.FLIGHT, "launch_to_flight returns to ViewMode.FLIGHT")
	_check(gs.docked_location_id == "", "docked_location_id clears in flight")
	_check(mode_events.size() == 3, "view_mode_changed emitted 3 times", str(mode_events.size()))

	# 3. Coalition rank promotions via combat kills & contracts
	var promotions: Array[String] = []
	gs.rank_changed.connect(func(new_rank: String, _old_rank: String) -> void:
		promotions.append(new_rank)
	)
	var p1: String = gs.record_kill(450)
	_check(p1 == "LIEUTENANT JG", "first kill promotes ENSIGN -> LIEUTENANT JG", p1)
	_check(gs.commander_rank == "LIEUTENANT JG", "commander_rank synced on promotion", gs.commander_rank)

	# Accept and turn in a patrol contract
	var c := {
		"id": "coalition_patrol_01",
		"kind": "patrol",
		"title": "Coalition Patrol: Clear Raider",
		"dest_system": gs.current_system,
		"kills_needed": 2,
		"kills_start": gs.kills,
		"reward": 1200,
		"faction": "TERRAN",
		"rep_reward": 8,
	}
	_check(gs.accept_contract(c), "accepts Coalition bounty contract")
	gs.record_kill(300)
	gs.record_kill(300)
	var payout: int = gs.turn_in_contract("coalition_patrol_01")
	_check(payout == 1200, "turns in completed contract for 1200 CR", str(payout))
	_check(gs.pilot_rank() == "LIEUTENANT", "kills + contract promote to LIEUTENANT", gs.pilot_rank())
	_check(promotions.size() >= 2, "rank_changed signal fired for promotions", str(promotions))

	# 4. Climb all the way to ADMIRAL
	gs.completed_contracts += 65
	var top: String = gs.check_rank_promotion()
	_check(top == "ADMIRAL" and gs.pilot_rank() == "ADMIRAL", "reaches top Coalition rank ADMIRAL", gs.pilot_rank())
	_check(String(gs.rank_progress()["next"]) == "", "no next rank past ADMIRAL")

	print("SUMMARY: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
