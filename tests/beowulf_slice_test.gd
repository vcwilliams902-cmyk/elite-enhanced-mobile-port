extends SceneTree

const BeowulfMaydayQuestRef := preload("res://scripts/quests/beowulf_mayday.gd")
const RoomKeySpawnerRef := preload("res://scripts/away/room_key_spawner.gd")
const AwayActorRef := preload("res://scripts/away/away_actor.gd")
const AwayInteractableRef := preload("res://scripts/away/away_interactable.gd")
const GroundCombatRef := preload("res://scripts/away/ground_combat.gd")
const PLAYER_SCENE := preload("res://scenes/Player.tscn")

## Headless end-to-end verification for Step 4 ("Mayday: Free Trader Beowulf" Vertical Slice):
##   - Starter shuttle defaults to linnet.ship while preserving starter_ship_override
##   - ShipInteriorMesher.build_interior() builds cleanly in emergency mode and toggles to normal
##   - RoomKeySpawner places all Beowulf boarding spawns inside interior bounds
##   - AwayActor / GroundCombat shield-before-HP damage, stun, and defeat transitions
##   - Full SpacePlayground handover: Linnet starter -> Beowulf salvage ownership, HeroShip & parked ship swap,
##     Capt. Sato recruitment, wreck/waypoint cleanup, and SaveGame round-trip persistence.
## Run: godot --headless --path . --script res://tests/beowulf_slice_test.gd

const SCRATCH := "user://test_saves_beowulf_slice/"

var failures := 0


func _initialize() -> void:
	await process_frame
	_test_starter_shuttle_and_override()
	_test_emergency_interior_and_spawns()
	await _test_ground_combat_math()
	await _test_end_to_end_handover_and_save()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _test_starter_shuttle_and_override() -> void:
	_check("HeroShip.STARTER_SHIP_FILE points to linnet.ship", HeroShip.STARTER_SHIP_FILE == "res://ships/linnet.ship", HeroShip.STARTER_SHIP_FILE)
	_check("StarportPlazaHub.STARTER_SHIP_FILE points to linnet.ship", StarportPlazaHub.STARTER_SHIP_FILE == "res://ships/linnet.ship", StarportPlazaHub.STARTER_SHIP_FILE)
	_check("ShipHulls recognizes beowulf from ships/beowulf.ship", ShipHulls.has("beowulf"))

	var parked_starter := StarportPlazaHub.build_parked_ship_for_hull(ShipHulls.STARTER, 0.85)
	var parked_beowulf := StarportPlazaHub.build_parked_ship_for_hull("beowulf", 0.85)
	_check("parked starter (Linnet) builds cleanly", parked_starter != null)
	_check("parked Beowulf builds cleanly", parked_beowulf != null)
	if parked_starter != null and parked_beowulf != null:
		var linnet_len: float = (parked_starter.get_meta("bounds", AABB()) as AABB).size.z
		var beo_len: float = (parked_beowulf.get_meta("bounds", AABB()) as AABB).size.z
		_check("Beowulf parked hull is longer than Linnet starter", beo_len > linnet_len + 5.0, "linnet=%.1f beo=%.1f" % [linnet_len, beo_len])
	if parked_starter != null:
		parked_starter.free()
	if parked_beowulf != null:
		parked_beowulf.free()

	# Verify override path works for capture/test scripts without mutating defaults permanently.
	StarportPlazaHub.starter_ship_override = "res://ships/beowulf.ship"
	var parked_override := StarportPlazaHub.build_parked_ship_for_hull(ShipHulls.STARTER, 0.85)
	StarportPlazaHub.starter_ship_override = ""
	var ov_len: float = (parked_override.get_meta("bounds", AABB()) as AABB).size.z if parked_override != null else 0.0
	_check("starter_ship_override builds overridden Beowulf hull", ov_len > 28.0, "len=%.1f" % ov_len)
	if parked_override != null:
		parked_override.free()


func _test_emergency_interior_and_spawns() -> void:
	var res := ShipFile.load_path("res://ships/beowulf.ship")
	_check("beowulf.ship loads without errors", (res["errors"] as Array).is_empty(), str(res["errors"]))
	var hull: Dictionary = res["hull"]
	var interior := ShipInteriorMesher.build_interior(hull, {"lighting_mode": "emergency"})
	_check("ShipInteriorMesher emergency build succeeds", interior != null)
	if interior == null:
		return

	_check("interior metadata starts in emergency lighting", String(interior.get_meta("lighting_mode", "")) == "emergency")
	var null_meshes := 0
	var mesh_count := 0
	for n in interior.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mesh_count += 1
		if mi.mesh == null:
			null_meshes += 1
	_check("emergency interior has meshes and zero null meshes", mesh_count > 10 and null_meshes == 0, "meshes=%d null=%d" % [mesh_count, null_meshes])

	ShipInteriorMesher.set_lighting_mode(interior, "normal")
	_check("set_lighting_mode switches interior to normal", String(interior.get_meta("lighting_mode", "")) == "normal")

	var spawner := RoomKeySpawnerRef.new(hull, interior)
	var holder := Node3D.new()
	var spawned := spawner.spawn_sandbox_manifest(holder, BeowulfMaydayQuestRef.boarding_manifest(), false)
	var ib: AABB = (interior.get_meta("interior_bounds", AABB()) as AABB).grow(1.5)
	var p_spawn: Vector3 = spawned["player_spawn"]
	_check("player boarding spawn inside Beowulf interior bounds", ib.has_point(p_spawn), "%s not in %s" % [str(p_spawn), str(ib)])

	var actors_out := 0
	for a: AwayActorRef in spawned["actors"]:
		if not ib.has_point(a.position):
			actors_out += 1
	_check("all spawned pirates inside Beowulf interior bounds", actors_out == 0 and (spawned["actors"] as Array).size() >= 4, "out=%d total=%d" % [actors_out, (spawned["actors"] as Array).size()])

	var items_out := 0
	for item: AwayInteractableRef in spawned.get("interactables", []):
		if not ib.has_point(item.position):
			items_out += 1
	_check("all spawned interactables inside Beowulf interior bounds", items_out == 0 and (spawned.get("interactables", []) as Array).size() >= 5, "out=%d" % items_out)

	# Cover AI scoring check: a cell adjacent to a crate facing the threat outscores an open cell
	var crate_cell := Vector3i.ZERO
	for c: Vector3i in spawner.blocked_cells.keys():
		if c.z == 0:
			crate_cell = c
			break
	if crate_cell != Vector3i.ZERO:
		var cover_adj := Vector3i.ZERO
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var cand := Vector3i(crate_cell.x + d.x, crate_cell.y + d.y, 0)
			if spawner.is_walkable_cell(0, cand.x, cand.y):
				cover_adj = cand
				break
		if cover_adj != Vector3i.ZERO:
			var threat := Vector3i(crate_cell.x + (crate_cell.x - cover_adj.x) * 2, crate_cell.y + (crate_cell.y - cover_adj.y) * 2, 0)
			var c_score := spawner.cover_score(cover_adj, threat)
			_check("crate-adjacent cell scores high as cover", c_score >= 3.0, "score=%.2f" % c_score)
			var picked := spawner.find_cover_cell(cover_adj, threat, 4.5, {}, 4)
			_check("find_cover_cell returns valid walkable cell", spawner.is_walkable_cell(picked.z, picked.x, picked.y), str(picked))

	holder.free()
	interior.free()


func _test_ground_combat_math() -> void:
	var res := ShipFile.load_path("res://ships/beowulf.ship")
	var hull: Dictionary = res["hull"]
	var interior := ShipInteriorMesher.build_interior(hull, {"lighting_mode": "emergency"})
	var spawner := RoomKeySpawnerRef.new(hull, interior)
	var holder := Node3D.new()
	var spawned := spawner.spawn_sandbox_manifest(holder, BeowulfMaydayQuestRef.boarding_manifest(), false)

	var player := PLAYER_SCENE.instantiate() as PlayerController
	player.cylinder_gravity_enabled = false
	root.add_child(player)
	root.add_child(interior)
	root.add_child(holder)

	var gc := GroundCombatRef.new()
	root.add_child(gc)
	var actors: Array = spawned["actors"]
	gc.setup(player, spawner, interior, actors, false, spawned.get("interactables", []))
	await process_frame

	var target: AwayActorRef = actors[0]
	var init_shield := target.shield
	var init_hp := target.hp
	target.apply_damage(10.0, 0.0)
	_check("shield absorbs damage before HP", target.shield < init_shield and is_equal_approx(target.hp, init_hp), "sh=%.1f hp=%.1f" % [target.shield, target.hp])

	target.apply_damage(5.0, 2.0)
	_check("stun duration transitions actor to STUNNED", target.state == AwayActorRef.State.STUNNED)

	target.apply_damage(500.0, 0.0)
	_check("lethal damage transitions actor to DOWNED", target.state == AwayActorRef.State.DOWNED and not target.is_alive())

	gc.queue_free()
	holder.queue_free()
	interior.queue_free()
	player.queue_free()
	await process_frame


func _test_end_to_end_handover_and_save() -> void:
	var gs := root.get_node("GameState")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SCRATCH))
	SaveGame.base_dir = SCRATCH
	gs.reset_new_game()

	var packed := load("res://scenes/SpacePlayground.tscn") as PackedScene
	_check("SpacePlayground.tscn loads cleanly", packed != null)
	if packed == null:
		return
	var pg := packed.instantiate()
	root.add_child(pg)
	await process_frame
	await process_frame

	# 1. Fresh commander starts in the compact starter shuttle (Linnet exterior under ShipHulls.STARTER).
	var ship: HeroShip = pg.get("ship") as HeroShip
	_check("new game HeroShip starts on starter hull", ship != null and ship.current_hull_id == ShipHulls.STARTER, ship.current_hull_id if ship != null else "null")
	var starter_len: float = (ship.ship_model.get_meta("bounds", AABB()) as AABB).size.z if (ship != null and ship.ship_model != null) else 0.0
	_check("starter HeroShip builds compact Linnet (~28m)", starter_len > 20.0 and starter_len < 32.0, "len=%.1f" % starter_len)
	var starter_ib: AABB = (ship.ship_model.get_meta("interior_bounds", AABB()) as AABB).grow(0.5)
	_check("cockpit camera sits inside Bridge room (not above hull)", starter_ib.has_point(ship.cockpit_base_pos), "%s not in %s" % [str(ship.cockpit_base_pos), str(starter_ib)])
	var starter_int: Node3D = ship.ship_model.get_node_or_null("ShipInterior") as Node3D
	ship.use_cockpit_cam = true
	ship.update_cameras()
	_check("CockpitRig visible and ShipInterior hidden in seated cockpit view", ship.cockpit_rig != null and ship.cockpit_rig.visible and starter_int != null and not starter_int.visible)
	_check("StarterCockpitHolo attached in Bridge view", ship.cockpit_holo != null and ship.cockpit_holo.radar != null)
	var hull_mi: Node3D = ship.ship_model.get_node_or_null("FuselageMesh") as Node3D
	_check("outer FuselageMesh stays visible outside the Bridge", hull_mi != null and hull_mi.visible)
	ship.use_cockpit_cam = false
	ship.update_cameras()
	_check("ShipInterior hidden in exterior Chase view", starter_int != null and not starter_int.visible)

	# 2. Progress quest through distress hail -> wreck & saucer -> saucer ghost -> boarding ready.
	pg.call("_open_beowulf_distress_hail")
	pg.call("_on_hail_choice_picked", 0)
	_check("distress hail sets BEACON_ACTIVE", gs.quest_stage("beowulf_mayday") == BeowulfMaydayQuestRef.STAGE_BEACON_ACTIVE)
	var beacon_sol: Vec3D = pg.get("_beowulf_beacon_sol") as Vec3D
	var earth_sol: Vec3D = OrbitFrame.earth_sol_pos()
	var earth_clearance := beacon_sol.minus(earth_sol).length() - float(pg.call("_station_host_sector_pos").length()) if beacon_sol != null else -999999.0
	_check("Beowulf beacon is in clear orbit above Earth (not inside Earth)", earth_clearance > -5000.0 and beacon_sol.minus(pg.call("_station_sol_pos") as Vec3D).length() < 80000.0, "alt_delta=%.1fm" % earth_clearance)
	pg.call("_spawn_beowulf_wreck_and_saucer")
	_check("wreck spawns in space", pg.get("_beowulf_wreck") != null)
	pg.call("_on_beowulf_saucer_ghosted")
	_check("saucer ghosting advances to READY_TO_BOARD", gs.quest_stage("beowulf_mayday") == BeowulfMaydayQuestRef.STAGE_READY_TO_BOARD)

	# Verify bottom-center prompt card shows [E] DOCK & BOARD when within boarding range
	pg.set("_ship_sol", beacon_sol.plus(Vector3(0.0, 0.0, 60.0)))
	pg.call("_update_flight_hud")
	var pcard: Control = pg.get("_prompt_card") as Control
	var plbl: Label = pg.get("_lbl_prompt_text") as Label
	_check("boarding prompt card visible at 60m", pcard != null and pcard.visible and plbl != null and plbl.text.contains("DOCK & BOARD"))

	# 2b. Actually board into Zone.AWAY inside SpacePlayground and verify walk_player + F9 retry work!
	pg.call("_perform_enter_beowulf_away")
	await process_frame
	var walker: PlayerController = pg.get("walk_player") as PlayerController
	var wcol: CollisionShape3D = pg.get("walk_collider") as CollisionShape3D
	var az: Node = pg.get("_away_zone")
	_check("entering Zone.AWAY sets STAGE_BOARDED", gs.quest_stage("beowulf_mayday") == BeowulfMaydayQuestRef.STAGE_BOARDED)
	_check("Zone.AWAY enables walk_player physics & collider", walker != null and walker.visible and walker.is_physics_processing() and wcol != null and not wcol.disabled)
	_check("Zone.AWAY activates walk_player camera", walker != null and walker.cam != null and walker.cam.current)
	_check("Zone.AWAY activates AwayZone", az != null and bool(az.get("active")))
	if az != null and az.has_method("retry_mission"):
		az.call("retry_mission")
		await process_frame
		_check("AwayZone F9 retry keeps walk_player active & camera current", walker.is_physics_processing() and walker.cam.current and bool(az.get("active")))

	# 3. Complete rescue & return from AwayZone -> transfers command of Beowulf & recruits Capt. Sato.
	pg.call("_perform_return_from_away", {
		"captain_rescued": true,
		"captain_recruited": true,
		"telemetry_logged": true,
	})
	await process_frame

	_check("returning to flight disables walk_player collider & physics", walker != null and not walker.visible and not walker.is_physics_processing() and wcol != null and wcol.disabled)

	_check("quest stage becomes COMPLETED", gs.quest_stage("beowulf_mayday") == BeowulfMaydayQuestRef.STAGE_COMPLETED)
	_check("saucer_telemetry flag recorded", bool(gs.quest_flag("beowulf_mayday", "saucer_telemetry")))
	_check("owned_hulls includes beowulf", gs.owned_hulls.has("beowulf"), str(gs.owned_hulls))
	_check("active loadout switched to beowulf", String(gs.ship_loadout().get("hull", "")) == "beowulf", str(gs.ship_loadout().get("hull", "")))
	_check("HeroShip rebuilt as beowulf", ship.current_hull_id == "beowulf", ship.current_hull_id)
	var beo_len: float = (ship.ship_model.get_meta("bounds", AABB()) as AABB).size.z if ship.ship_model != null else 0.0
	_check("HeroShip Beowulf exterior is larger than Linnet starter", beo_len > starter_len + 5.0, "starter=%.1f beo=%.1f" % [starter_len, beo_len])
	_check("Capt. Sato recruited into crew_roster", gs.crew_roster.size() == 1 and String(gs.crew_roster[0]["id"]) == "capt_sato")
	_check("adrift Beowulf wreck cleaned up", pg.get("_beowulf_wreck") == null)

	var has_beacon_wp := false
	for wp: Dictionary in pg.get("waypoints"):
		if wp.has("quest_sol"):
			has_beacon_wp = true
	_check("distress beacon waypoint removed after completion", not has_beacon_wp)

	# 4. Save & reload persistence check.
	_check("SaveGame saves post-handover state", SaveGame.save_slot(gs, 1))
	gs.reset_new_game()
	_check("reset returns to starter hull", String(gs.ship_loadout().get("hull", "")) == ShipHulls.STARTER)
	_check("SaveGame reloads post-handover state", SaveGame.load_slot(gs, 1))
	_check("reloaded loadout stays beowulf", String(gs.ship_loadout().get("hull", "")) == "beowulf")
	_check("reloaded crew_roster keeps Capt. Sato", gs.crew_roster.size() == 1 and String(gs.crew_roster[0]["id"]) == "capt_sato")
	_check("reloaded quest stage stays COMPLETED", gs.quest_stage("beowulf_mayday") == BeowulfMaydayQuestRef.STAGE_COMPLETED)

	pg.queue_free()
	await process_frame

	var d := DirAccess.open(SCRATCH)
	if d != null:
		for f in d.get_files():
			d.remove(f)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  PASS: %s" % label)
	else:
		failures += 1
		print("  FAIL: %s%s" % [label, (" — " + detail) if detail != "" else ""])
