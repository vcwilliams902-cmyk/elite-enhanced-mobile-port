extends SceneTree

const RoomKeySpawnerRef := preload("res://scripts/away/room_key_spawner.gd")
const AwayActorRef := preload("res://scripts/away/away_actor.gd")
const GroundCombatRef := preload("res://scripts/away/ground_combat.gd")
const BeowulfAwaySandboxRef := preload("res://scripts/away/beowulf_away_sandbox.gd")

## Headless verification for Step 1 Combat Sandbox:
##   - ShipInteriorMesher emergency lighting + grid_meta + prop_blocked_cells
##   - RoomKeySpawner coordinates & crate-aware BFS pathfinding on beowulf.ship
##   - ROGUE-FP continuous action-time clock (paused when still, +1 beat per cell_m / action)
##   - Soft lock-on Phaser / Stun Pulse / Hypospray / bolt crawling / clear transition
## Run: godot --headless --path . --script res://tests/away_step1_test.gd

var failures := 0


func _initialize() -> void:
	await process_frame
	_test_emergency_interior_and_spawner()
	await _test_action_time_combat_loop()
	await _test_sandbox_scene_instantiates()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _test_emergency_interior_and_spawner() -> void:
	var res := ShipFile.load_path("res://ships/beowulf.ship")
	_check("beowulf.ship loads cleanly", (res["errors"] as Array).is_empty(), str(res["errors"]))
	var hull: Dictionary = res["hull"]

	var interior := ShipInteriorMesher.build_interior(hull, {"lighting_mode": "emergency"})
	_check("emergency interior builds", interior != null)
	if interior == null:
		return

	_check("lighting_mode meta is emergency", String(interior.get_meta("lighting_mode", "")) == "emergency")
	_check("grid_meta is stored", interior.has_meta("grid_meta"))
	var blocked: Array = interior.get_meta("prop_blocked_cells", [])
	_check("cargo prop_blocked_cells recorded (%d)" % blocked.size(), blocked.size() > 0)

	var lights := interior.find_children("RoomLight_*", "OmniLight3D", false, false)
	_check("emergency room lights created (%d)" % lights.size(), lights.size() > 0)
	if not lights.is_empty():
		var l := lights[0] as OmniLight3D
		_check("emergency light is red/amber tinted", l.light_color.r > l.light_color.b + 0.4, str(l.light_color))

	var spawner := RoomKeySpawnerRef.new(hull, interior)
	var manifest := BeowulfAwaySandboxRef.step1_cargo_manifest()
	var ps: Dictionary = manifest["player_spawn"]
	_check("player spawn cell is walkable", spawner.is_walkable_cell(int(ps["deck"]), int(ps["x"]), int(ps["y"])))

	var bounds: AABB = interior.get_meta("interior_bounds", AABB())
	var p_local := spawner.cell_to_local(int(ps["deck"]), int(ps["x"]), int(ps["y"]), 1.0)
	_check("player spawn inside interior_bounds", bounds.has_point(p_local), str(p_local))

	for e: Dictionary in manifest["enemies"]:
		var ed := int(e["deck"])
		var ex := int(e["x"])
		var ey := int(e["y"])
		_check("enemy %s cell (%d,%d,%d) is walkable & crate-free" % [e["id"], ed, ex, ey], spawner.is_walkable_cell(ed, ex, ey))
		var roundtrip := spawner.local_to_cell(spawner.cell_to_local(ed, ex, ey))
		_check("enemy %s local_to_cell round-trip" % e["id"], roundtrip == Vector3i(ex, ey, ed), str(roundtrip))

	var path := spawner.find_path(Vector3i(13, 2, 0), Vector3i(14, 5, 0))
	_check("BFS finds path from airlock to cargo pirate (%d steps)" % path.size(), not path.is_empty() and path[path.size() - 1] == Vector3i(14, 5, 0), str(path))
	var hits_crate := false
	for step: Vector3i in path:
		if spawner.blocked_cells.has(step):
			hits_crate = true
	_check("BFS path avoids cargo crates", not hits_crate)

	interior.free()


func _test_action_time_combat_loop() -> void:
	var res := ShipFile.load_path("res://ships/beowulf.ship")
	var hull: Dictionary = res["hull"]
	var interior := ShipInteriorMesher.build_interior(hull, {"lighting_mode": "emergency"})
	var spawner := RoomKeySpawnerRef.new(hull, interior)

	var host := Node3D.new()
	root.add_child(host)
	host.add_child(interior)

	var player := Node3D.new()
	host.add_child(player)
	var actors_root := Node3D.new()
	host.add_child(actors_root)

	var spawned := spawner.spawn_sandbox_manifest(actors_root, BeowulfAwaySandboxRef.step1_cargo_manifest(), false)
	player.position = spawned["player_spawn"] as Vector3
	var actors: Array = []
	for a: AwayActorRef in spawned["actors"]:
		actors.append(a)

	var combat := GroundCombatRef.new()
	host.add_child(combat)
	await process_frame
	combat.setup(player, spawner, interior, actors, false)

	# Step through the airlock doorway into Cargo Hold (13, 4) where both pirates are in open LOS.
	player.position += Vector3(spawner.cell_m * 2.0, 0.0, 0.0)
	actors[0].state = AwayActorRef.State.ENGAGE
	actors[0].fire_charge = 0.85
	combat.step_manual(0.0, 0.0)
	_check("tactical_active turns on when enemy alerted", combat.tactical_active)
	var t0 := combat.turn_count
	combat.step_manual(0.0, 0.0)
	_check("standing still freezes turn_count (ROGUE-FP pause)", is_equal_approx(combat.turn_count, t0), "t0=%.3f t1=%.3f" % [t0, combat.turn_count])

	# Walking one full cell_m (1.5 m) advances 1.0 turn beat and triggers pirate bolt.
	player.position += Vector3(spawner.cell_m, 0.0, 0.0)
	combat.step_manual(spawner.cell_m, 0.0)
	_check("walking 1 cell advances turn_count by 1.0", is_equal_approx(combat.turn_count, t0 + 1.0), str(combat.turn_count))
	_check("pirate fires crawling bolt during action beat", combat.bolts.size() >= 1, str(combat.bolts.size()))

	var bolt_pos_0 := combat.bolts[0]["pos"] as Vector3 if not combat.bolts.is_empty() else Vector3.ZERO
	combat.step_manual(0.0, 0.0)
	var bolt_pos_still := combat.bolts[0]["pos"] as Vector3 if not combat.bolts.is_empty() else Vector3.ZERO
	_check("crawling bolt freezes when player stands still", bolt_pos_0.is_equal_approx(bolt_pos_still))

	combat.step_manual(0.5, 0.0)
	if not combat.bolts.is_empty():
		var bolt_pos_moved := combat.bolts[0]["pos"] as Vector3
		_check("crawling bolt moves when player steps", bolt_pos_moved.distance_to(bolt_pos_0) > 0.1)

	# Test stun pulse + phaser damage ordering (shield first, then HP) and takedown.
	combat.locked_target = actors[0]
	var stun_res := combat.fire_stun_pulse()
	_check("stun pulse succeeds", bool(stun_res.get("ok", false)), str(stun_res))
	_check("stun pulse drains shield first", is_equal_approx(actors[0].shield, 0.0) and is_equal_approx(actors[0].hp, 50.0), "shd=%.1f hp=%.1f" % [actors[0].shield, actors[0].hp])
	_check("target enters STUNNED state", actors[0].state == AwayActorRef.State.STUNNED)
	combat.step_manual(0.0, 0.0)

	# Down both pirates with phasers (passing an action beat between shots).
	combat.fire_phaser()
	combat.step_manual(0.0, 0.0)
	combat.fire_phaser()
	combat.step_manual(0.0, 0.0)
	combat.fire_phaser()
	combat.step_manual(0.0, 0.0)
	_check("pirate 1 downed after 3 phasers", not actors[0].is_alive(), "hp=%.1f" % actors[0].hp)

	combat.locked_target = actors[1]
	for _i in 6:
		if not actors[1].is_alive():
			break
		combat.player_energy = 100.0
		combat.fire_phaser()
		combat.step_manual(0.0, 0.0)
	_check("pirate 2 downed", not actors[1].is_alive(), "hp=%.1f" % actors[1].hp)
	_check("tactical_active drops back to real-time when room cleared", not combat.tactical_active)

	# Test player damage + hypospray heal (reset from any bolts taken during skirmish).
	combat.player_shield = combat.player_max_shield
	combat.player_hp = combat.player_max_hp
	combat.apply_player_damage(70.0)
	_check("player damage drains 50 shield + 20 HP", is_equal_approx(combat.player_shield, 0.0) and is_equal_approx(combat.player_hp, 80.0), "shd=%.1f hp=%.1f" % [combat.player_shield, combat.player_hp])
	var hypo := combat.use_hypospray()
	_check("hypospray heals player HP", bool(hypo.get("ok", false)) and is_equal_approx(combat.player_hp, 100.0), str(combat.player_hp))

	host.queue_free()
	await process_frame


func _test_sandbox_scene_instantiates() -> void:
	var packed := load("res://scenes/BeowulfAwaySandbox.tscn") as PackedScene
	_check("BeowulfAwaySandbox.tscn loads", packed != null)
	if packed == null:
		return
	var sb := packed.instantiate() as BeowulfAwaySandboxRef
	root.add_child(sb)
	await process_frame
	_check("sandbox instantiates 4 pirates", sb.actors.size() == 4, str(sb.actors.size()))
	_check("sandbox initializes GroundCombat", sb.combat != null)
	sb.reset_skirmish(false, false)
	_check("sandbox reset_skirmish keeps 4 pirates", sb.actors.size() == 4)
	sb.queue_free()
	await process_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		failures += 1
		printerr("  FAIL %s%s" % [label, " (%s)" % detail if detail != "" else ""])
