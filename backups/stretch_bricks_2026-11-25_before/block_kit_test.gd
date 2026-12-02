extends SceneTree

## Unit tests for the 0.5 m BlockKit & BlockGrid system:
## - All procedural brick shapes build valid meshes with faces
## - Occupancy & rotation footprint math prevent overlaps and free cells cleanly on delete
## - Rotor parts spawn spinning child BlockGrids (grid-in-grid) that accept their own bricks
## - to_dict() / from_dict() round-trips bricks and nested sub-grids losslessly
## - Chunked merged meshes: hidden faces dropped, cube collision greedy-merged, hit picking, big grids
## - Module blocks (.glb pieces): footprints per grid tier, occupancy, picking, mounts, centring, save/load
## - Hero ship blueprint: hollow core, exact phaser sockets, thrust scale, flight vs builder grids
## - Hero blueprint in GameState and the save (JSON round-trip), validity checks, hull-shaped pick surface
## - Stats & Sol material costs (alloy, silicate, crystal) tally across root + sub-grids
## Run: godot --headless --path <project> --script res://tests/block_kit_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_shapes_and_materials()
	_test_occupancy_and_rotation()
	_test_rotor_subgrid_and_roundtrip()
	_test_scale_tiers()
	_test_chunk_meshing()
	_test_big_grids()
	_test_modules()
	_test_huge_module()
	_test_hero_blueprint()
	_test_hero_blueprint_save()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  PASS  %s%s" % [label, " (%s)" % detail if detail != "" else ""])
	else:
		failures += 1
		print("  FAIL  %s%s" % [label, " (%s)" % detail if detail != "" else ""])


func _test_shapes_and_materials() -> void:
	var shapes := ["cube", "plate", "slope", "corner", "inv_corner", "truss", "cylinder"]
	for s: String in shapes:
		var m := BlockKit.get_shape_mesh(s, Vector3i(2, 1, 1))
		_check("shape mesh '%s' non-empty" % s, m != null and m.get_surface_count() > 0)
	for mid: String in BlockKit.MATERIAL_ORDER:
		var mat := BlockKit.get_material(mid)
		_check("material '%s' builds" % mid, mat != null)


func _test_occupancy_and_rotation() -> void:
	var g := BlockGrid.new()
	root.add_child(g)
	var id1 := g.place_brick(Vector3i(0, 0, 0), "brick_2x1", "hull_white", 0, 0)
	_check("place 2x1 brick", id1 > 0)
	_check("blocks overlapping cell (1,0,0)", not g.can_place(Vector3i(1, 0, 0), "brick_1x1"))
	_check("allows adjacent cell (2,0,0)", g.can_place(Vector3i(2, 0, 0), "brick_1x1"))

	# Rotated 90 deg around Y: 2x1x1 becomes 1x1x2
	var span_rot := BlockKit.rotated_size(Vector3i(2, 1, 1), 1, 0)
	_check("rotated_size 2x1x1 yaw 90 -> 1x1x2", span_rot == Vector3i(1, 1, 2), str(span_rot))
	var id2 := g.place_brick(Vector3i(2, 0, 0), "brick_2x1", "hull_red", 1, 0)
	_check("place rotated 2x1 brick", id2 > 0)
	_check("rotated brick occupies (2,0,1)", not g.can_place(Vector3i(2, 0, 1), "brick_1x1"))

	var removed := g.remove_brick(id1)
	_check("remove brick frees cells", removed and g.can_place(Vector3i(0, 0, 0), "brick_2x1"))
	g.queue_free()


func _test_rotor_subgrid_and_roundtrip() -> void:
	var g := BlockGrid.new()
	root.add_child(g)
	g.place_brick(Vector3i(0, 0, 0), "lcars_console", "lcars_amber", 0, 0)
	g.place_brick(Vector3i(4, 0, 0), "thruster", "glow_blue", 0, 1)
	var rid := g.place_brick(Vector3i(0, 2, 0), "rotor", "hazard", 0, 0)
	_check("rotor placed", rid > 0)
	var sub: BlockGrid = g.bricks[rid]["subgrid"]
	_check("rotor spawns spinning subgrid", sub != null and sub.is_subgrid and sub.spin_rpm > 0.0)
	var sub_brick := sub.place_brick(Vector3i(1, 0, 0), "truss_2x1", "hull_white", 0, 0)
	_check("can place brick on spinning subgrid", sub_brick > 0)

	var stats_before := g.get_stats()
	_check("stats count subgrid", int(stats_before["subgrids"]) == 1)
	_check("stats count thrust", float(stats_before["thrust"]) >= 40.0)
	var mats: Dictionary = stats_before["materials"]
	_check("stats tally alloy/silicate/crystal", int(mats["alloy"]) > 0 and int(mats["silicate"]) > 0 and int(mats["crystal"]) > 0, str(mats))

	# Serialize & reload into a fresh BlockGrid
	var data := g.to_dict()
	var g2 := BlockGrid.new()
	root.add_child(g2)
	g2.from_dict(data)
	var stats_after := g2.get_stats()
	_check("round-trip preserves brick count", int(stats_after["bricks"]) == int(stats_before["bricks"]), "%d vs %d" % [int(stats_after["bricks"]), int(stats_before["bricks"])])
	_check("round-trip preserves subgrids", int(stats_after["subgrids"]) == int(stats_before["subgrids"]))
	_check("round-trip preserves thrust", is_equal_approx(float(stats_after["thrust"]), float(stats_before["thrust"])))

	g.queue_free()
	g2.queue_free()


func _test_scale_tiers() -> void:
	var station := BlockGrid.new()
	station.cell_m = 25.0
	root.add_child(station)
	var id := station.place_brick(Vector3i(0, 0, 0), "brick_1x1", "hull_white", 0, 0)
	_check("station-scale (25m) brick placed", id > 0)
	var center := station.brick_local_transform(id).origin
	_check("station-scale center at (12.5, 12.5, 12.5)", center.is_equal_approx(Vector3(12.5, 12.5, 12.5)), str(center))
	var saved := station.to_dict()
	var reloaded := BlockGrid.new()
	root.add_child(reloaded)
	reloaded.from_dict(saved)
	_check("round-trip preserves cell_m=25.0", is_equal_approx(reloaded.cell_m, 25.0), str(reloaded.cell_m))
	station.queue_free()
	reloaded.queue_free()


func _test_chunk_meshing() -> void:
	var g := BlockGrid.new()
	root.add_child(g)
	var a := g.place_brick(Vector3i(0, 0, 0), "brick_1x1", "hull_white")
	g.flush()
	_check("one cube draws 12 tris", int(g.render_stats()["tris"]) == 12, str(g.render_stats()))
	var b := g.place_brick(Vector3i(1, 0, 0), "brick_1x1", "hull_red")
	g.flush()
	_check("touching cubes hide shared faces (20 tris)", int(g.render_stats()["tris"]) == 20, str(g.render_stats()))
	_check("two cubes share one chunk node", g.chunk_node_count() == 1)
	_check("touching cubes merge to one collision box", int(g.render_stats()["boxes"]) == 1, str(g.render_stats()))

	var top_hit := g.brick_id_at_hit(Vector3(0.25, 0.5, 0.25), Vector3.UP)
	_check("hit on top of first cube picks it", top_hit == a, str(top_hit))
	var side_hit := g.brick_id_at_hit(Vector3(1.0, 0.25, 0.25), Vector3.RIGHT)
	_check("hit on +X face picks second cube", side_hit == b, str(side_hit))

	g.remove_brick(b)
	g.flush()
	_check("removing a neighbour shows the face again", int(g.render_stats()["tris"]) == 12, str(g.render_stats()))

	g.place_brick(Vector3i(0, 0, 1), "window_2x2", "glass_cyan")
	g.flush()
	_check("glass does not hide the face behind it", int(g.render_stats()["tris"]) >= 24, str(g.render_stats()))

	g.place_brick(Vector3i(20, 0, 0), "brick_1x1", "hull_white")
	g.flush()
	_check("brick past 16 cells opens a second chunk", g.chunk_node_count() == 2, str(g.chunk_node_count()))

	var cube := BlockGrid.new()
	root.add_child(cube)
	for x in 4:
		for y in 4:
			for z in 4:
				cube.place_brick(Vector3i(x, y, z), "brick_1x1", "hull_slate")
	cube.flush()
	var rs := cube.render_stats()
	_check("4x4x4 of bricks is one collision box", int(rs["boxes"]) == 1, str(rs))
	_check("4x4x4 of bricks draws only its skin (192 tris)", int(rs["tris"]) == 192, str(rs))
	g.queue_free()
	cube.queue_free()


## Station-scale stress: a 25 m grid drum ring and a solid deck slab. Logs timings for the Retroid budget.
func _test_big_grids() -> void:
	var drum := BlockGrid.new()
	drum.cell_m = 25.0
	root.add_child(drum)
	var t0 := Time.get_ticks_usec()
	var placed := 0
	var radius := 60.0
	var cells_seen := {}
	for zi in 24:
		for k in 1440:
			var ang := TAU * float(k) / 1440.0
			var c := Vector3i(roundi(cos(ang) * radius), roundi(sin(ang) * radius), zi)
			if cells_seen.has(c):
				continue
			cells_seen[c] = true
			if drum.place_brick(c, "brick_1x1", "hull_white" if zi % 6 != 0 else "glass_cyan") > 0:
				placed += 1
	var t1 := Time.get_ticks_usec()
	drum.flush()
	var t2 := Time.get_ticks_usec()
	var rs := drum.render_stats()
	print("  INFO  drum ring: %d bricks, place %.0f ms, mesh+collision %.0f ms, %s" % [placed, (t1 - t0) / 1000.0, (t2 - t1) / 1000.0, str(rs)])
	_check("drum ring has thousands of bricks", placed > 5000, str(placed))
	_check("drum ring draws in few chunk nodes", int(rs["chunks"]) <= 96, str(rs))
	_check("drum ring collision uses fewer boxes than bricks", int(rs["boxes"]) < placed, str(rs))

	var deck := BlockGrid.new()
	root.add_child(deck)
	t0 = Time.get_ticks_usec()
	for x in 64:
		for z in 64:
			for y in 2:
				deck.place_brick(Vector3i(x, y, z), "brick_1x1", "tng_carpet")
	t1 = Time.get_ticks_usec()
	deck.flush()
	t2 = Time.get_ticks_usec()
	rs = deck.render_stats()
	print("  INFO  deck slab: 8192 bricks, place %.0f ms, mesh+collision %.0f ms, %s" % [(t1 - t0) / 1000.0, (t2 - t1) / 1000.0, str(rs)])
	_check("deck slab is 16 chunk nodes", int(rs["chunks"]) == 16, str(rs))
	_check("deck slab collision merges to one box per chunk", int(rs["boxes"]) == 16, str(rs))
	_check("deck slab draws far fewer tris than 12 per brick", int(rs["tris"]) < 8192 * 3, str(rs))
	drum.queue_free()
	deck.queue_free()


## Merged mesh AABB of everything under `node`, in `node`'s parent space.
func _visual_aabb(node: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [[node, node.transform]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var box := xf * (n as MeshInstance3D).get_aabb()
			out = box if first else out.merge(box)
			first = false
		for c in n.get_children():
			if c is Node3D:
				stack.append([c, xf * (c as Node3D).transform])
	return out


func _test_modules() -> void:
	var decks := BlockKit.get_part("mod_ship_decks")
	_check("ship core is a module", BlockKit.is_module(decks))
	_check("ship core footprint on 0.5 m grid is 25x39x22", BlockKit.part_cells(decks, 0.5) == Vector3i(25, 39, 22), str(BlockKit.part_cells(decks, 0.5)))
	_check("ship core footprint on 2.5 m grid is 5x8x5", BlockKit.part_cells(decks, 2.5) == Vector3i(5, 8, 5), str(BlockKit.part_cells(decks, 2.5)))
	for mid: String in BlockKit.MODULE_ORDER:
		var path := String(BlockKit.get_part(mid)["scene"])
		_check("module '%s' model exists" % mid, ResourceLoader.exists(path), path)

	var g := BlockGrid.new()
	root.add_child(g)
	var floor_id := g.place_brick(Vector3i(0, -1, 0), "brick_1x1", "hull_slate")
	var mid := g.place_brick(Vector3i(0, 0, 0), "mod_ship_decks")
	_check("place ship core module", mid > 0 and g.is_module_brick(mid))
	_check("module footprint is not written cell by cell", g.cells.size() == 1, str(g.cells.size()))
	_check("brick inside module footprint is blocked", not g.can_place(Vector3i(10, 10, 10), "brick_1x1"))
	_check("brick just outside footprint is free", g.can_place(Vector3i(25, 0, 0), "brick_1x1"))
	_check("module over a brick is blocked", not g.can_place(Vector3i(-5, -3, -5), "mod_konbini"))
	_check("hit inside footprint picks the module", g.brick_id_at_hit(Vector3(5.0, 19.5, 5.0), Vector3.UP) == mid)
	_check("hit on the floor brick still picks it", g.brick_id_at_hit(Vector3(0.25, 0.0, 0.25), Vector3.UP) == floor_id)

	var node := g.module_node(mid)
	_check("module instanced its model", node != null and node.get_node_or_null("Model") != null)
	var pick: StaticBody3D = node.get_node_or_null("PickBox") if node != null else null
	_check("pick box is on the build-ray layer only", pick != null and pick.collision_layer == (1 << BlockGrid.PICK_LAYER_BIT))
	if node != null and node.get_node_or_null("Model") != null:
		var box := _visual_aabb(node.get_node("Model") as Node3D)
		var want := Vector3(25, 39, 22) * 0.5 * 0.5
		var got := box.get_center()
		_check("model is centred in its footprint", got.distance_to(Vector3.ZERO) < 0.2, "center %s, footprint half %s" % [str(got), str(want)])
		_check("model fits inside its footprint", box.size.x <= 12.5 + 0.05 and box.size.y <= 19.5 + 0.05 and box.size.z <= 11.0 + 0.05, str(box.size))

	var st := g.get_stats()
	_check("stats count modules", int(st["modules"]) == 1, str(st))
	_check("stats list ship_core role", int((st["roles"] as Dictionary).get("ship_core", 0)) == 1)
	_check("module cost lands in materials", int((st["materials"] as Dictionary)["alloy"]) >= 120, str(st["materials"]))

	var span_r := g.part_span("mod_konbini", 1, 0)
	_check("rotated konbini swaps x and z", span_r == Vector3i(24, 12, 32), str(span_r))

	var data := g.to_dict()
	var g2 := BlockGrid.new()
	root.add_child(g2)
	g2.from_dict(data)
	_check("module survives save/load", int(g2.get_stats()["modules"]) == 1)

	_check("remove module", g.remove_brick(mid))
	_check("removing module frees its footprint", g.can_place(Vector3i(10, 10, 10), "brick_1x1"))

	var gate_grid := BlockGrid.new()
	gate_grid.cell_m = 25.0
	root.add_child(gate_grid)
	var gid := gate_grid.place_brick(Vector3i(0, 0, 0), "mod_jump_gate")
	var mounts := gate_grid.get_module_mounts(gid)
	var names := mounts.map(func(m: Dictionary) -> String: return String(m["name"]))
	_check("jump gate exposes its markers as mounts", names.has("Marker_Approach") and names.has("Marker_Exit"), str(names))
	g.queue_free()
	g2.queue_free()
	gate_grid.queue_free()


## The O'Neill hull at true size on the 25 m station grid: 520 x 1312 x 448 cells, placed as one box.
func _test_huge_module() -> void:
	var g := BlockGrid.new()
	g.cell_m = 25.0
	root.add_child(g)
	var t0 := Time.get_ticks_usec()
	var oid := g.place_brick(Vector3i(-260, -656, -224), "mod_oneill_hull")
	var t1 := Time.get_ticks_usec()
	_check("O'Neill hull footprint is 520x1312x448 cells", g.part_span("mod_oneill_hull") == Vector3i(520, 1312, 448), str(g.part_span("mod_oneill_hull")))
	_check("O'Neill hull placed", oid > 0)
	_check("O'Neill hull placed fast (< 500 ms)", (t1 - t0) < 500000, "%.0f ms" % ((t1 - t0) / 1000.0))
	_check("brick inside hull is blocked", not g.can_place(Vector3i(0, 0, 0), "brick_1x1"))
	var dock := g.place_brick(Vector3i(-3, 656, -3), "docking_pad", "hazard")
	_check("dock pad snaps on the hull's fore face", dock > 0)
	g.flush()
	_check("brick next to the hull still meshes", g.chunk_node_count() == 1)
	g.queue_free()


func _test_hero_blueprint() -> void:
	var data := ShipBlueprint.default_hero()
	_check("stock hero blueprint is on the 2.5 m grid", is_equal_approx(float(data["cell_m"]), 2.5))
	_check("stock hero blueprint = core + 2 turret bricks", (data["bricks"] as Array).size() == 3, str((data["bricks"] as Array).size()))

	var fly := ShipBlueprint.build_grid(data, true)
	root.add_child(fly)
	fly.flush()
	var mounts := ShipBlueprint.weapon_mounts(fly)
	_check("stock blueprint gives two phaser mounts", mounts.size() == 2, str(mounts))
	# Today's fixed mounts (CombatManager.MOUNTS; copied here because --script runs have no Sfx autoload).
	var stock_mounts := [
		{"name": "PhaserPort", "pos": Vector3(-13.2, 0.8, -8.0), "yaw_deg": 38.0},
		{"name": "PhaserStarboard", "pos": Vector3(13.2, 0.8, -8.0), "yaw_deg": -38.0},
	]
	for want: Dictionary in stock_mounts:
		var got: Dictionary = {}
		for m: Dictionary in mounts:
			if String(m["name"]) == String(want["name"]):
				got = m
		var ok := not got.is_empty() \
			and (got["pos"] as Vector3).distance_to(want["pos"] as Vector3) < 0.01 \
			and absf(float(got["yaw_deg"]) - float(want["yaw_deg"])) < 0.5
		_check("%s mount matches today's ship" % String(want["name"]), ok, str(got))
	_check("stock blueprint flies at thrust scale 1.0", is_equal_approx(ShipBlueprint.thrust_scale(fly), 1.0), str(ShipBlueprint.thrust_scale(fly)))
	var rs := fly.render_stats()
	_check("flight grid draws nothing for the stock ship", int(rs["tris"]) == 0, str(rs))
	_check("flight grid has no collision", int(rs["boxes"]) == 0, str(rs))
	var core := ShipBlueprint.core_id(fly)
	_check("flight grid does not load the hull model", fly.module_node(core).get_node_or_null("Model") == null)

	# Hollow core: bricks may go inside its bounding box, against the real hull; modules may not.
	_check("brick fits inside the hollow hull box", fly.can_place(Vector3i(0, 0, 0), "brick_1x1"))
	_check("solid module cannot overlap the hull", not fly.can_place(Vector3i(-2, -2, -4), "mod_konbini"))

	# More thrust, faster; more mass, slower.
	fly.place_brick(Vector3i(-2, -2, 6), "thruster", "glow_blue", 0, 1)
	fly.place_brick(Vector3i(0, -2, 6), "thruster", "glow_blue", 0, 1)
	var faster := ShipBlueprint.thrust_scale(fly)
	_check("added thrusters raise thrust scale", faster > 1.0, str(faster))
	for i in 60:
		fly.place_brick(Vector3i(-15 + i % 30, 12 + i / 30, 0), "brick_1x1", "hull_white")
	var after_mass := ShipBlueprint.thrust_scale(fly)
	_check("added armour lowers thrust scale", after_mass < faster, "%.3f -> %.3f" % [faster, after_mass])
	fly.flush()
	_check("added bricks are drawn in flight", int(fly.render_stats()["tris"]) > 0)

	# A turret brick outside the sockets: nose-facing aims dead ahead; port-facing splays 38 degrees.
	var nose_id := fly.place_brick(Vector3i(-1, 6, -14), "turret_mount", "hull_slate", 0, 0)
	var port_id := fly.place_brick(Vector3i(-12, 0, 0), "turret_mount", "hull_slate", 1, 0)
	var extra := ShipBlueprint.weapon_mounts(fly)
	var by_name := {}
	for m: Dictionary in extra:
		by_name[String(m["name"])] = m
	_check("nose turret aims ahead", by_name.has("Turret_%d" % nose_id) and absf(float(by_name["Turret_%d" % nose_id]["yaw_deg"])) < 0.5)
	_check("port turret splays 38 degrees", by_name.has("Turret_%d" % port_id) and absf(float(by_name["Turret_%d" % port_id]["yaw_deg"]) - 38.0) < 0.5)

	# Save/load keeps the mounts.
	var again := ShipBlueprint.build_grid(fly.to_dict(), true)
	root.add_child(again)
	_check("blueprint round-trip keeps all mounts", ShipBlueprint.weapon_mounts(again).size() == extra.size())

	# Builder view: hull model shown, turret bricks drawn, pick box present.
	var shown := ShipBlueprint.build_grid(data, false)
	root.add_child(shown)
	shown.flush()
	var core2 := ShipBlueprint.core_id(shown)
	_check("builder grid shows the hull model", shown.module_node(core2).get_node_or_null("Model") != null)
	_check("builder grid draws the turret bricks", int(shown.render_stats()["tris"]) > 0)
	fly.queue_free()
	again.queue_free()
	shown.queue_free()


func _test_hero_blueprint_save() -> void:
	var stock := ShipBlueprint.default_hero()
	_check("stock blueprint is a valid hero", ShipBlueprint.is_valid_hero(stock))
	var no_core := stock.duplicate(true)
	(no_core["bricks"] as Array).remove_at(0)
	_check("blueprint without a hull is refused", not ShipBlueprint.is_valid_hero(no_core))
	var wrong_cell := stock.duplicate(true)
	wrong_cell["cell_m"] = 0.5
	_check("blueprint on the wrong grid is refused", not ShipBlueprint.is_valid_hero(wrong_cell))
	var two_cores := stock.duplicate(true)
	(two_cores["bricks"] as Array).append((stock["bricks"] as Array)[0])
	_check("blueprint with two hulls is refused", not ShipBlueprint.is_valid_hero(two_cores))

	var gs := root.get_node_or_null("GameState")
	_check("GameState autoload is there", gs != null)
	if gs == null:
		return
	# A player-built ship: stock plus a nose turret and two thrusters.
	var g := ShipBlueprint.build_grid(stock, false)
	root.add_child(g)
	g.place_brick(Vector3i(-1, 6, -14), "turret_mount", "hull_slate", 0, 0)
	g.place_brick(Vector3i(-2, -2, 6), "thruster", "glow_blue", 0, 1)
	g.place_brick(Vector3i(0, -2, 6), "thruster", "glow_blue", 0, 1)
	var built := g.to_dict()
	_check("refuses to fit a broken blueprint", not ShipBlueprint.store_hero(no_core, false))
	_check("fits the player's blueprint", ShipBlueprint.store_hero(built, false))
	var flown := ShipBlueprint.build_grid(ShipBlueprint.hero_blueprint(), true)
	root.add_child(flown)
	_check("hero ship now flies three phasers", ShipBlueprint.weapon_mounts(flown).size() == 3, str(ShipBlueprint.weapon_mounts(flown).size()))
	_check("hero ship now flies faster", ShipBlueprint.thrust_scale(flown) > 1.0, str(ShipBlueprint.thrust_scale(flown)))

	# Through the save file format (JSON text), without writing the file.
	var text := JSON.stringify(SaveGame.snapshot(gs))
	gs.set("ship_blueprint", {})
	var parsed: Variant = JSON.parse_string(text)
	var applied := parsed is Dictionary and SaveGame.apply(gs, parsed as Dictionary)
	_check("save with a blueprint applies", applied)
	var reloaded := ShipBlueprint.build_grid(ShipBlueprint.hero_blueprint(), true)
	root.add_child(reloaded)
	_check("blueprint survives the save format", ShipBlueprint.weapon_mounts(reloaded).size() == 3 \
		and is_equal_approx(ShipBlueprint.thrust_scale(reloaded), ShipBlueprint.thrust_scale(flown)))
	var old_save := SaveGame.snapshot(gs)
	old_save.erase("ship_blueprint")
	SaveGame.apply(gs, old_save)
	var stock_again := ShipBlueprint.build_grid(ShipBlueprint.hero_blueprint(), true)
	_check("an older save without a blueprint flies the stock ship", ShipBlueprint.weapon_mounts(stock_again).size() == 2)
	stock_again.free()

	gs.set("ship_blueprint", no_core)
	_check("a broken saved blueprint falls back to stock", ShipBlueprint.is_valid_hero(ShipBlueprint.hero_blueprint()))
	ShipBlueprint.reset_hero(false)
	_check("reset goes back to stock", (gs.get("ship_blueprint") as Dictionary).is_empty())

	# Builder view: the hollow hull's pick body is the hull's own surface, not a box.
	var core := ShipBlueprint.core_id(g)
	var pick: StaticBody3D = g.module_node(core).get_node_or_null("PickBox")
	var concave := 0
	if pick != null:
		for owner_id in pick.get_shape_owners():
			for i in pick.shape_owner_get_shape_count(owner_id):
				if pick.shape_owner_get_shape(owner_id, i) is ConcavePolygonShape3D:
					concave += 1
	_check("hollow hull picks on its real surface", concave > 0, "%d concave shapes" % concave)
	g.queue_free()
	flown.queue_free()
	reloaded.queue_free()
