extends SceneTree

const BeowulfMaydayQuestRef := preload("res://scripts/quests/beowulf_mayday.gd")
const AwayZoneRef := preload("res://scripts/away/away_zone.gd")
const AwayActorRef := preload("res://scripts/away/away_actor.gd")
const PLAYER_SCENE := preload("res://scenes/Player.tscn")

## Headless verification for Step 3 (Space Approach, Saucer Standoff, Save State & Zone.AWAY):
##   - GameState + SaveGame round-trip for commander_name, commander_rank, owned_hulls, crew_roster, story_quests
##   - BeowulfMaydayQuest distress hail & boarding manifest (with airlock_return)
##   - Saucer "observe_and_ghost" state orbits anchor, fires warning burst, and emits ghosted_out
##   - AwayZone placed at AWAY_ZONE_OFFSET=(0,-3200,0) works via GroundCombat.frame_node offset math
##     and emits return_to_flight_requested with rescue + telemetry summary
## Run: godot --headless --path . --script res://tests/away_step3_test.gd

const SCRATCH := "user://test_saves_step3/"

var failures := 0
var _ghost_seen := false
var _ghost_bursts_seen := 0
var _return_summary: Dictionary = {}


func _initialize() -> void:
	await process_frame
	_test_gamestate_and_save_roundtrip()
	_test_quest_definitions()
	_test_saucer_observe_and_ghost()
	await _test_away_zone_at_offset()
	await _test_space_playground_quest_hooks()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _test_gamestate_and_save_roundtrip() -> void:
	var gs := root.get_node("GameState")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SCRATCH))
	SaveGame.base_dir = SCRATCH

	gs.reset_new_game()
	_check("new game starts as Ensign Vance", gs.commander_rank == "Ensign" and gs.commander_name == "Vance")
	_check("beowulf_mayday starts NOT_STARTED", gs.quest_stage("beowulf_mayday") == "NOT_STARTED")

	gs.commander_name = "Riker"
	gs.set_quest_stage("beowulf_mayday", "COMPLETED")
	gs.set_quest_flag("beowulf_mayday", "saucer_telemetry", true)
	gs.add_owned_hull("beowulf")
	var recruited: bool = gs.recruit_crew_member(BeowulfMaydayQuestRef.build_capt_sato_member())
	_check("recruit_crew_member succeeds once", recruited)
	_check("duplicate recruit is ignored", not gs.recruit_crew_member(BeowulfMaydayQuestRef.build_capt_sato_member()))
	_check("SaveGame writes slot 1", SaveGame.save_slot(gs, 1))

	gs.reset_new_game()
	_check("reset clears owned_hulls and crew_roster", gs.owned_hulls == [ShipHulls.STARTER] and gs.crew_roster.is_empty())
	_check("SaveGame loads slot 1", SaveGame.load_slot(gs, 1))
	_check("commander_name restored", gs.commander_name == "Riker")
	_check("story_quests stage & flag restored", gs.quest_stage("beowulf_mayday") == "COMPLETED" and bool(gs.quest_flag("beowulf_mayday", "saucer_telemetry")))
	_check("owned_hulls includes beowulf", gs.owned_hulls.has("beowulf"), str(gs.owned_hulls))
	_check("crew_roster restored", gs.crew_roster.size() == 1 and String(gs.crew_roster[0]["id"]) == "capt_sato")

	# Clean scratch saves
	var d := DirAccess.open(SCRATCH)
	if d != null:
		for f in d.get_files():
			d.remove(f)


func _test_quest_definitions() -> void:
	var hail := BeowulfMaydayQuestRef.build_distress_hail("Archer")
	_check("distress hail targets commander name", String(hail["body"]).contains("Ensign Archer"))
	_check("distress hail has 2 choices", (hail["choices"] as Array).size() == 2)

	var manifest := BeowulfMaydayQuestRef.boarding_manifest()
	var has_return := false
	for item: Dictionary in manifest.get("interactables", []):
		if String(item.get("id", "")) == "airlock_return":
			has_return = true
	_check("boarding manifest includes airlock_return", has_return)


func _test_saucer_observe_and_ghost() -> void:
	var anchor := Vec3D.new(10000.0, 2000.0, -40000.0)
	var s := Saucer.new()
	s.configure("ufo_bell")
	s.configure_ghost(anchor)
	_ghost_seen = false
	s.ghosted_out.connect(func() -> void: _ghost_seen = true)

	s.sol = anchor.plus(Vector3(260.0, 48.0, 0.0))
	var ship_sol := anchor.plus(Vector3(1600.0, 0.0, 0.0))
	_ghost_bursts_seen = 0
	s.fire.connect(func(_m: Vec3D, _d: Vector3) -> void: _ghost_bursts_seen += 1)

	for _i in 30:
		s.step(0.1, ship_sol, Vector3.ZERO)
	_check("saucer does not ghost early at 1.6 km", not _ghost_seen)
	_check("saucer fires brief warning burst", _ghost_bursts_seen == 1, str(_ghost_bursts_seen))

	# Move close inside 580 m -> should ghost out.
	ship_sol = anchor.plus(Vector3(420.0, 0.0, 0.0))
	s.step(0.1, ship_sol, Vector3.ZERO)
	_check("saucer emits ghosted_out on close approach", _ghost_seen)
	s.free()


func _test_away_zone_at_offset() -> void:
	var res := ShipFile.load_path("res://ships/beowulf.ship")
	var hull: Dictionary = res["hull"]
	var player := PLAYER_SCENE.instantiate() as PlayerController
	player.cylinder_gravity_enabled = false
	root.add_child(player)

	var az := AwayZoneRef.new()
	az.position = Vector3(0.0, -3200.0, 0.0)
	root.add_child(az)
	await process_frame

	_return_summary = {}
	az.return_to_flight_requested.connect(func(sum: Dictionary) -> void: _return_summary = sum)

	var roster: Array[Dictionary] = [BeowulfMaydayQuestRef.build_ensign_member("Vance")]
	az.load_ship_mission(hull, BeowulfMaydayQuestRef.boarding_manifest(), player, roster, 1, false, false)
	az.enter_zone()

	_check("AwayZone spawns player near offset y=-3200", is_equal_approx(player.global_position.y, -3200.0 + 0.08), str(player.global_position))
	_check("AwayZone starts on deck 0 in GroundCombat frame_node", az.combat.current_player_deck() == 0, str(az.combat.current_player_deck()))

	# Override lift & ride to Deck 2.
	az.activate_interactable(az.get_interactable("eng_override"))
	_check("eng_override unlocks lift in AwayZone", az.lift_unlocked)
	az.activate_interactable(az.get_interactable("grav_lift_d0"))
	_check("grav lift moves player to Deck 2 in global offset space", player.global_position.y >= -3200.0 + 2.8, str(player.global_position))
	_check("GroundCombat reads Deck 1 (index 1) after lift", az.combat.current_player_deck() == 1, str(az.combat.current_player_deck()))

	# Clear Deck 2 pirates, download telemetry, rescue Captain, and return via airlock.
	for a: AwayActorRef in az.actors:
		if a.grid_cell.z == 1:
			a.apply_damage(500.0, 0.0)
	az.activate_interactable(az.get_interactable("saucer_telemetry"))
	az.complete_rescue(true)
	_check("AwayZone restores normal lighting after rescue", String(az.interior.get_meta("lighting_mode", "")) == "normal")

	az.activate_interactable(az.get_interactable("airlock_return"))
	_check("airlock_return emits summary", bool(_return_summary.get("captain_rescued", false)) and bool(_return_summary.get("captain_recruited", false)) and bool(_return_summary.get("telemetry_logged", false)), str(_return_summary))

	az.set_active(false)
	_check("leaving AwayZone restores default walk_speed", is_equal_approx(player.walk_speed, 5.5))

	az.queue_free()
	player.queue_free()
	await process_frame


func _test_space_playground_quest_hooks() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	var packed := load("res://scenes/SpacePlayground.tscn") as PackedScene
	_check("SpacePlayground.tscn loads cleanly", packed != null)
	if packed == null:
		return
	var pg := packed.instantiate()
	root.add_child(pg)
	await process_frame
	await process_frame

	pg.call("_open_beowulf_distress_hail")
	_check("distress hail opens HailUI", pg.get("_hail_ui") != null and bool(pg.get("_hail_ui").is_open))
	pg.call("_on_hail_choice_picked", 0)
	_check("picking choice 0 activates BEACON_ACTIVE", gs.quest_stage("beowulf_mayday") == "BEACON_ACTIVE")

	var wps: Array = pg.get("waypoints")
	var found_wp := false
	for wp: Dictionary in wps:
		if wp.has("quest_sol"):
			found_wp = true
	_check("BEOWULF waypoint added to SpacePlayground", found_wp)

	pg.call("_spawn_beowulf_wreck_and_saucer")
	_check("adrift Beowulf wreck spawned", pg.get("_beowulf_wreck") != null)
	_check("ghost saucer spawned in combat", pg.get("_beowulf_saucer") != null)
	pg.call("_on_beowulf_saucer_ghosted")
	_check("ghosted saucer advances stage to READY_TO_BOARD", gs.quest_stage("beowulf_mayday") == "READY_TO_BOARD")

	pg.queue_free()
	await process_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		failures += 1
		printerr("  FAIL %s%s" % [label, " (%s)" % detail if detail != "" else ""])
