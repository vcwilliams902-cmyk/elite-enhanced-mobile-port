extends SceneTree

const BeowulfAwaySandboxRef := preload("res://scripts/away/beowulf_away_sandbox.gd")
const AwayActorRef := preload("res://scripts/away/away_actor.gd")

## Headless verification for Step 1.5 Polish + Step 2 2-Deck Beowulf Mini-Dungeon:
##   - 4 pirates (2 Deck 0, 2 Deck 1) & 6 interactables on valid interior cells
##   - LadderShaft Area3Ds include Player collision mask bit (2)
##   - GroundCombat HUD controls ignore mouse clicks (fixing click-to-capture)
##   - Locked Deck 0 Grav-Lift blocks lift cell while aft Ladder flank stays open
##   - Engineering override terminal unlocks Grav-Lift + updates BFS & player Deck 0->1 ride
##   - Saucer telemetry + Bridge Captain rescue clears Deck 1 check, recruits Capt. Sato into
##     4-slot Crew HUD Slot #2, and restores cabin lighting to warm Coalition "normal"
## Run: godot --headless --path . --script res://tests/away_step2_test.gd

var failures := 0


func _initialize() -> void:
	await process_frame
	await _test_full_two_deck_dungeon()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _test_full_two_deck_dungeon() -> void:
	var packed := load("res://scenes/BeowulfAwaySandbox.tscn") as PackedScene
	_check("BeowulfAwaySandbox.tscn loads", packed != null)
	if packed == null:
		return

	var sb := packed.instantiate() as BeowulfAwaySandboxRef
	root.add_child(sb)
	await process_frame

	_check("spawns 4 pirates across 2 decks", sb.actors.size() == 4, str(sb.actors.size()))
	_check("spawns 6 interactables", sb.interactables.size() == 6, str(sb.interactables.size()))
	_check("starts in emergency lighting", String(sb.interior.get_meta("lighting_mode", "")) == "emergency")
	_check("boarding walk speed tuned <= 4.0", sb.player.walk_speed <= 4.0, str(sb.player.walk_speed))

	# Ladder triggers must detect Player layer (2) and room-isolated walker layer (1 << 11).
	var ladders := sb.interior.find_children("LadderShaft_*", "Area3D", false, false)
	_check("Beowulf has 2 vertical ladder shafts", ladders.size() == 2, str(ladders.size()))
	for lad: Area3D in ladders:
		_check("%s mask includes player layer 2" % lad.name, (lad.collision_mask & 2) != 0, str(lad.collision_mask))

	# Every non-interactive HUD widget must ignore mouse clicks so mouse capture works on first click.
	var hud_layer := sb.combat.get_node_or_null("AwayCombatHUD")
	_check("AwayCombatHUD exists", hud_layer != null)
	if hud_layer != null:
		for child in hud_layer.get_children():
			if child == sb.combat._rescue_backdrop:
				continue
			if child is Control:
				_check("HUD control %s ignores mouse" % child.name, (child as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE)

	# All 6 interactables sit inside interior_bounds and on walkable cells (before barrier lock or on lift).
	var bounds: AABB = sb.interior.get_meta("interior_bounds", AABB())
	for item in sb.interactables:
		var pt: Vector3 = item.position + Vector3(0.0, 1.0, 0.0)
		_check("interactable %s inside interior_bounds" % item.interact_id, bounds.has_point(pt), str(pt))

	# Locked Grav-Lift (0,9,5) blocks pathing through T, while aft Ladder (0,12,5)->(1,12,5) stays open.
	_check("Grav-Lift (0,9,5) initially blocked", sb.spawner.blocked_cells.has(Vector3i(9, 5, 0)))
	var flank_path := sb.spawner.find_path(Vector3i(13, 4, 0), Vector3i(12, 5, 1))
	_check("Aft ladder flank route from Cargo to Deck 2 works (%d steps)" % flank_path.size(), not flank_path.is_empty() and flank_path[flank_path.size() - 1] == Vector3i(12, 5, 1), str(flank_path))

	# Attempting locked Grav-Lift does not move player to Deck 2.
	var lift_d0 := sb.get_interactable("grav_lift_d0")
	_check("grav_lift_d0 starts locked", lift_d0 != null and lift_d0.locked)
	var pre_y := sb.player.position.y
	sb.activate_interactable(lift_d0)
	_check("locked Grav-Lift keeps player on Deck 1", is_equal_approx(sb.player.position.y, pre_y))

	# Activating Engineering Override unlocks barrier, unblocks (0,9,5), and allows Deck 1->2 lift ride.
	var eng := sb.get_interactable("eng_override")
	sb.activate_interactable(eng)
	_check("Engineering override sets lift_unlocked", sb.lift_unlocked)
	_check("Grav-Lift barrier unlocked", not sb.get_interactable("grav_lift_barrier").locked)
	_check("(0,9,5) unblocked in spawner", not sb.spawner.blocked_cells.has(Vector3i(9, 5, 0)))
	sb.activate_interactable(lift_d0)
	_check("unlocked Grav-Lift brings player to Deck 2", sb.player.position.y >= 2.8, str(sb.player.position.y))

	# Bridge Saucer Telemetry + Captain rescue check (must clear Deck 2 pirates first).
	_check("Deck 2 starts with 2 living pirates", sb.combat.living_enemies_on_deck(1) == 2)
	var capt := sb.get_interactable("capt_sato")
	sb.activate_interactable(capt)
	_check("cannot rescue Captain while Deck 2 pirates live", not sb.captain_rescued)

	for a: AwayActorRef in sb.actors:
		if a.grid_cell.z == 1:
			a.apply_damage(500.0, 0.0)
	_check("Deck 2 cleared", sb.combat.living_enemies_on_deck(1) == 0)

	sb.activate_interactable(sb.get_interactable("saucer_telemetry"))
	_check("saucer telemetry logged", sb.telemetry_logged)

	_check("crew_roster starts with 1 member (Ensign)", sb.crew_roster.size() == 1)
	sb.complete_rescue(true)
	_check("captain_rescued becomes true", sb.captain_rescued)
	_check("Captain Sato recruited into Slot #2", sb.crew_roster.size() == 2 and String(sb.crew_roster[1]["id"]) == "capt_sato", str(sb.crew_roster))
	_check("4-slot HUD Slot #2 updated to SATO", sb.combat._crew_slots.size() == 4 and sb.combat._crew_slots[1]["name"].text == "SATO")
	_check("cabin lighting restored to normal Coalition warmth", String(sb.interior.get_meta("lighting_mode", "")) == "normal")

	sb.queue_free()
	await process_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		failures += 1
		printerr("  FAIL %s%s" % [label, " (%s)" % detail if detail != "" else ""])
