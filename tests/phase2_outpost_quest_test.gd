extends SceneTree

## End-to-end headless verification of QuestLogUI + Beowulf Phase 2 ("Signal in the Static"):
## Phase 1 handover -> Phase 2 unlock -> QuestLogUI route plot to Barnard's Star ->
## Outpost orbital waypoint -> OutpostKit planetary AwayZone descent -> UFO telemetry download ->
## Orbit return, bounty payout, and SaveGame persistence.

const BeowulfQuest := preload("res://scripts/quests/beowulf_mayday.gd")

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS: ", msg)
	else:
		print("  FAIL: ", msg)
		_fails += 1


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	print("=== Phase 2 Outpost Quest & QuestLogUI Test ===")
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.spawn_in_promenade = false
	gs.spawn_in_ship = false
	gs.spawn_docked_in_hangar = false

	var sp_scene: PackedScene = load("res://scenes/SpacePlayground.tscn")
	var sp := sp_scene.instantiate()
	root.add_child(sp)
	for _i in 3:
		await process_frame

	# 1. Complete Phase 1 -> unlocks Phase 2 (TRAVEL_TO_OUTPOST)
	sp._perform_return_from_away({
		"mission_kind": "ship",
		"captain_rescued": true,
		"captain_recruited": true,
		"telemetry_logged": true,
	})
	_check(gs.quest_stage(BeowulfQuest.QUEST_ID) == BeowulfQuest.STAGE_COMPLETED, "Phase 1 marked COMPLETED")
	_check(gs.quest_stage(BeowulfQuest.PHASE2_QUEST_ID) == BeowulfQuest.PHASE2_TRAVEL, "Phase 2 unlocked (TRAVEL_TO_OUTPOST)")

	# 2. QuestLogUI opens & plots jump route to Barnard's Star
	sp._open_quest_log()
	await process_frame
	_check(sp._quest_log_open and sp._quest_log_ui != null, "QuestLogUI opens cleanly")
	var entries := BeowulfQuest.quest_entries(gs)
	_check(entries.size() == 2 and String(entries[1]["target_system"]) == BeowulfQuest.PHASE2_SYSTEM,
		"QuestLog lists Phase 1 (done) and Phase 2 (Barnard's Star)")
	sp._on_quest_plot_system(BeowulfQuest.PHASE2_SYSTEM)
	_check(gs.jump_destination == BeowulfQuest.PHASE2_SYSTEM, "QuestLog route plotter locks Barnard's Star")
	sp._close_quest_log()

	# 3. Jump to Barnard's Star -> Outpost waypoint spawns & re-targetable
	sp._jump_to(BeowulfQuest.PHASE2_SYSTEM, false)
	await process_frame
	sp._step_beowulf_mayday(0.1)
	_check(gs.current_system == BeowulfQuest.PHASE2_SYSTEM, "jumped to Barnard's Star")
	_check(sp._phase2_outpost_sol != null, "Abandoned Listening Outpost orbital waypoint created")
	sp._on_quest_target_waypoint(BeowulfQuest.PHASE2_WAYPOINT_LABEL)
	_check(String(sp.waypoints[sp.active_wp_idx]["name"]) == BeowulfQuest.PHASE2_WAYPOINT_LABEL,
		"QuestLog TARGET WAYPOINT locks ABANDONED LISTENING OUTPOST")

	# 4. Close within descent range & descend into OutpostKit Zone.AWAY
	sp._ship_sol = sp._phase2_outpost_sol.plus(Vector3(300.0, 0.0, 0.0))
	sp.ship.docked = false
	_check(sp._can_descend_phase2_outpost(), "descent prompt active within 2.2 km of outpost")
	sp._perform_enter_outpost_away()
	await process_frame
	_check(sp._zone_kind == sp.Zone.AWAY and sp._away_zone != null, "entered Zone.AWAY planetary outpost")
	_check(sp._away_zone.mission_kind == "outpost", "AwayZone running in outpost mode")
	_check(sp._away_zone.actors.size() == 3, "3 Freeport Scavengers spawned at outpost")
	_check(sp._away_zone.interactables.size() == 3, "3 outpost interactables spawned")

	# 5. Pull optional ground relay + main 2nd-story UFO telemetry array
	var relay: Variant = sp._away_zone.get_interactable("outpost_relay_log")
	var ufo_arr: Variant = sp._away_zone.get_interactable("outpost_ufo_array")
	_check(relay != null and ufo_arr != null, "relay and UFO array interactables found")
	sp._away_zone.activate_interactable(relay)
	sp._away_zone.activate_interactable(ufo_arr)
	_check(sp._away_zone.outpost_bonus_logged and sp._away_zone.outpost_data_logged,
		"both relay wake log and encrypted UFO telemetry downloaded")

	# 6. Return to orbit -> completes Phase 2, pays +2,250 CR, persists across Save/Load
	var cr_before := int(gs.credits)
	sp._perform_return_from_away({
		"mission_kind": "outpost",
		"outpost_data_logged": true,
		"outpost_bonus_logged": true,
	})
	await process_frame
	_check(gs.quest_stage(BeowulfQuest.PHASE2_QUEST_ID) == BeowulfQuest.PHASE2_COMPLETED, "Phase 2 marked COMPLETED")
	_check(bool(gs.quest_flag(BeowulfQuest.PHASE2_QUEST_ID, "phase2_ufo_data", false)), "phase2_ufo_data flag saved")
	_check(int(gs.credits) == cr_before + 2250, "Phase 2 bounty + relay bonus paid (+2,250 CR)")
	_check(sp._phase2_outpost_sol == null, "outpost waypoint cleared after completion")

	var snap := SaveGame.snapshot(gs)
	gs.reset_new_game()
	_check(SaveGame.apply(gs, snap), "SaveGame restores post-Phase-2 state")
	_check(gs.quest_stage(BeowulfQuest.PHASE2_QUEST_ID) == BeowulfQuest.PHASE2_COMPLETED, "Phase 2 stage persists across Save/Load")

	sp.queue_free()
	await process_frame
	print("=== RESULT: %d failures ===" % _fails)
	quit(0 if _fails == 0 else 1)
