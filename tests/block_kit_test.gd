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
## - Stretched (Brickadia-style) bricks: any size, box-based space, faces hidden by several neighbours, resize,
##   scaled thrust and mass, old and new save formats, micro-grid chunk size
## - Drag maths for shaping bricks with the mouse (BlockDrag): anchors, footprints, face pushes, turns
## - Design files (.2kbp): save, list, load, slugs, designs placed as one piece on other grids (baked geometry,
##   collision, stats, turns), missing designs kept as placeholders, nesting and self-reference, the stock props
## - Blocks that do things: lights, signs, seats, terminals, sliding doors, spawns; settings saved; carried by designs
## - The promenade look: palette and neon paints, bevelled panels, curved walls (footprint, angle range, thickness),
##   print panels from the authored sheets, authored prop modules (footprint, seats, game materials), free yaw
## - Stats & Sol material costs (alloy, silicate, crystal) tally across root + sub-grids
## Run: godot --headless --path <project> --script res://tests/block_kit_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame   # nodes added to root are inside the tree from here on, as in the game (doors need it)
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
	_test_stretch()
	_test_drag_math()
	_test_designs()
	_test_functions()
	_test_promenade_look()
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
	_check("module footprint is not tracked as a brick", g.cell_owner(Vector3i(10, 10, 10)) == -1 and g.module_at_cell(Vector3i(10, 10, 10)) == mid)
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


func _test_stretch() -> void:
	_check("chunks are 16 cells on the 0.5 m grid", BlockGrid.chunk_cells_for(0.5) == 16)
	_check("chunks are 80 cells (8 m) on the 0.1 m micro grid", BlockGrid.chunk_cells_for(0.1) == 80)
	_check("chunks are 16 cells on the 25 m grid", BlockGrid.chunk_cells_for(25.0) == 16)

	# A 10 m x 4 m x 0.2 m wall on the 0.1 m grid is one brick.
	var g := BlockGrid.new()
	g.cell_m = 0.1
	root.add_child(g)
	var wall := g.place_brick(Vector3i(0, 0, 0), "brick_1x1", "tng_beige", 0, 0, true, Vector3i(100, 40, 2))
	_check("stretched wall placed", wall > 0)
	_check("wall span is 100x40x2", g.bricks[wall]["span"] == Vector3i(100, 40, 2), str(g.bricks[wall]["span"]))
	_check("wall fills its far corner", g.cell_owner(Vector3i(99, 39, 1)) == wall)
	_check("cell past the wall is empty", g.cell_owner(Vector3i(100, 0, 0)) == -1)
	_check("brick inside the wall is blocked", not g.can_place(Vector3i(50, 20, 1), "brick_1x1"))
	_check("brick beside the wall is free", g.can_place(Vector3i(50, 20, 2), "brick_1x1"))
	g.flush()
	_check("wall draws 12 tris and 1 box", int(g.render_stats()["tris"]) == 12 and int(g.render_stats()["boxes"]) == 1, str(g.render_stats()))
	var hit := g.brick_id_at_hit(Vector3(5.0, 4.0, 0.1), Vector3.UP)
	_check("hit on the wall top picks the wall", hit == wall, str(hit))

	# Rotated: yaw 90 swaps the wall's x and z.
	var turned := g.place_brick(Vector3i(0, 0, 10), "brick_1x1", "tng_beige", 1, 0, true, Vector3i(100, 40, 2))
	_check("turned wall span is 2x40x100", turned > 0 and g.bricks[turned]["span"] == Vector3i(2, 40, 100))

	# Resize: grow the first wall taller into free space; growing into the turned wall fails.
	_check("wall grows to 6 m", g.resize_brick(wall, Vector3i(0, 0, 0), Vector3i(100, 60, 2)))
	_check("grown wall fills the new top", g.cell_owner(Vector3i(10, 59, 0)) == wall)
	_check("wall cannot grow into another brick", not g.resize_brick(wall, Vector3i(0, 0, 0), Vector3i(100, 60, 20)))
	_check("failed resize leaves it as it was", g.bricks[wall]["span"] == Vector3i(100, 60, 2))
	_check("wall shrinks back", g.resize_brick(wall, Vector3i(0, 0, 0), Vector3i(10, 10, 2)) and g.cell_owner(Vector3i(50, 5, 0)) == -1)
	g.queue_free()

	# Hidden faces from several neighbours: A's +Z face is covered only by B and C together.
	var h := BlockGrid.new()
	root.add_child(h)
	h.place_brick(Vector3i(0, 0, 0), "brick_1x1", "hull_white", 0, 0, true, Vector3i(4, 4, 1))
	h.place_brick(Vector3i(0, 0, 1), "brick_1x1", "hull_white", 0, 0, true, Vector3i(4, 2, 1))
	h.flush()
	_check("half-covered face still drawn (22 tris)", int(h.render_stats()["tris"]) == 22, str(h.render_stats()))
	h.place_brick(Vector3i(0, 2, 1), "brick_1x1", "hull_red", 0, 0, true, Vector3i(4, 2, 1))
	h.flush()
	_check("face covered by two bricks together is hidden (26 tris)", int(h.render_stats()["tris"]) == 26, str(h.render_stats()))
	var floor_id := h.place_brick(Vector3i(-10, -1, -10), "brick_1x1", "tng_carpet", 0, 0, true, Vector3i(30, 1, 30))
	h.flush()
	_check("big floor under small bricks keeps its top face", floor_id > 0 and int(h.render_stats()["tris"]) == 26 + 12 - 4, str(h.render_stats()))
	h.queue_free()

	# Parts that keep their size, and stats that scale with size.
	var k := BlockGrid.new()
	root.add_child(k)
	var tur := k.place_brick(Vector3i(0, 0, 0), "turret_mount", "hull_slate", 0, 0, true, Vector3i(6, 6, 6))
	_check("turrets ignore stretching", k.bricks[tur]["span"] == Vector3i(2, 1, 2))
	var t1 := k.place_brick(Vector3i(10, 0, 0), "thruster", "glow_blue", 0, 0)
	var base_thrust := float(k.get_stats()["thrust"])
	var base_mass := float(k.get_stats()["mass"])
	k.remove_brick(t1)
	k.place_brick(Vector3i(10, 0, 0), "thruster", "glow_blue", 0, 0, true, Vector3i(2, 2, 4))
	_check("thruster twice as long pushes twice as hard", is_equal_approx(float(k.get_stats()["thrust"]), base_thrust * 2.0), "%.1f vs %.1f" % [float(k.get_stats()["thrust"]), base_thrust])
	_check("and weighs twice as much", is_equal_approx(float(k.get_stats()["mass"]) - 2.5, (base_mass - 2.5) * 2.0))

	# Save formats: stretched bricks write "size", plain ones do not; old (format 1) data still loads.
	k.place_brick(Vector3i(20, 0, 0), "brick_1x1", "hull_white")
	var d := k.to_dict()
	_check("blueprint says format 2", int(d.get("format", 0)) == 2)
	var sized := 0
	var plain := 0
	for e: Dictionary in d["bricks"]:
		if e.has("size"):
			sized += 1
		else:
			plain += 1
	_check("only the stretched brick writes a size", sized == 1 and plain == 2, "%d sized, %d plain" % [sized, plain])
	var k2 := BlockGrid.new()
	root.add_child(k2)
	k2.from_dict(JSON.parse_string(JSON.stringify(d)))
	_check("stretched brick survives JSON", is_equal_approx(float(k2.get_stats()["thrust"]), base_thrust * 2.0))
	var old := {"name": "Old", "cell_m": 0.5, "bricks": [{"part": "brick_2x1", "mat": "hull_red", "origin": [0, 0, 0], "rot_y": 0, "tilt_x": 0}]}
	var k3 := BlockGrid.new()
	root.add_child(k3)
	k3.from_dict(old)
	_check("format 1 blueprint loads at the part's own size", k3.bricks.size() == 1 and k3.bricks[k3.bricks.keys()[0]]["span"] == Vector3i(2, 1, 1))
	k.queue_free()
	k2.queue_free()
	k3.queue_free()

	# Stress on the micro grid: 3000 stretched bricks of mixed sizes.
	var m := BlockGrid.new()
	m.cell_m = 0.1
	root.add_child(m)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var placed := 0
	var t0 := Time.get_ticks_usec()
	for i in 30000:
		var sz := Vector3i(rng.randi_range(1, 40), rng.randi_range(1, 30), rng.randi_range(1, 40))
		var o := Vector3i(rng.randi_range(0, 900), rng.randi_range(0, 60), rng.randi_range(0, 900))
		if m.place_brick(o, "brick_1x1", "hull_white", 0, 0, true, sz) > 0:
			placed += 1
		if placed >= 3000:
			break
	var t1u := Time.get_ticks_usec()
	m.flush()
	var t2 := Time.get_ticks_usec()
	var rs := m.render_stats()
	print("  INFO  micro grid: %d stretched bricks, place %.0f ms, mesh+collision %.0f ms, %s" % [placed, (t1u - t0) / 1000.0, (t2 - t1u) / 1000.0, str(rs)])
	_check("3000 stretched bricks on the micro grid", placed == 3000, str(placed))
	_check("micro grid chunks stay few (8 m chunks)", int(rs["chunks"]) <= 200, str(rs))
	m.queue_free()


func _test_drag_math() -> void:
	_check("normal up is axis 1, positive", BlockDrag.dominant_axis(Vector3(0.1, 0.9, 0.0)) == [1, true])
	_check("normal -X is axis 0, negative", BlockDrag.dominant_axis(Vector3(-1.0, 0.2, 0.1)) == [0, false])
	_check("anchor is the empty cell above a top face",
		BlockDrag.anchor_cell(Vector3(0.25, 0.5, 0.25), Vector3.UP, 0.5) == Vector3i(0, 1, 0))
	_check("anchor is the empty cell beside a -X face",
		BlockDrag.anchor_cell(Vector3(0.0, 0.25, 0.25), Vector3.LEFT, 0.5) == Vector3i(-1, 0, 0))

	var all_back := true
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for ry in 4:
		for tx in 4:
			var base := Vector3i(rng.randi_range(1, 9), rng.randi_range(1, 9), rng.randi_range(1, 9))
			var span := BlockKit.rotated_size(base, ry, tx)
			if BlockDrag.unrotated_size(span, ry, tx) != base:
				all_back = false
	_check("unrotated_size undoes every turn", all_back)

	var fp := BlockDrag.footprint(Vector3i(0, 1, 0), Vector3i(3, 1, -2), 1, true, 2)
	_check("floor drag covers anchor..current, 2 deep upward", fp[0] == Vector3i(0, 1, -2) and fp[1] == Vector3i(4, 2, 3), str(fp))
	var down := BlockDrag.footprint(Vector3i(0, -1, 0), Vector3i(-2, -1, 1), 1, false, 3)
	_check("ceiling drag grows downward", down[0] == Vector3i(-2, -3, 0) and down[1] == Vector3i(3, 3, 2), str(down))
	var wall := BlockDrag.footprint(Vector3i(5, 0, 0), Vector3i(5, 7, 9), 0, true, 1)
	_check("wall-face drag spans y and z, 1 thick in x", wall[0] == Vector3i(5, 0, 0) and wall[1] == Vector3i(1, 8, 10), str(wall))

	var grow := BlockDrag.push_face(Vector3i(0, 0, 0), Vector3i(4, 1, 1), 0, true, 3)
	_check("push +X face out 3", grow[0] == Vector3i(0, 0, 0) and grow[1] == Vector3i(7, 1, 1), str(grow))
	var grow_neg := BlockDrag.push_face(Vector3i(0, 0, 0), Vector3i(4, 1, 1), 0, false, 2)
	_check("push -X face out 2 moves the origin", grow_neg[0] == Vector3i(-2, 0, 0) and grow_neg[1] == Vector3i(6, 1, 1), str(grow_neg))
	var crush := BlockDrag.push_face(Vector3i(0, 0, 0), Vector3i(4, 1, 1), 0, false, -10)
	_check("pulling a face in stops at one cell, far face fixed", crush[0] == Vector3i(3, 0, 0) and crush[1] == Vector3i(1, 1, 1), str(crush))
	var crush_pos := BlockDrag.push_face(Vector3i(0, 0, 0), Vector3i(4, 1, 1), 0, true, -10)
	_check("pulling +X in stops at one cell", crush_pos[1] == Vector3i(1, 1, 1))

	var pc: Variant = BlockDrag.plane_cell(Vector3(5.0, 10.0, 5.0), Vector3.DOWN, Vector3i(0, 1, 0), 1, 0.5)
	_check("ray down meets the anchor layer", pc == Vector3i(10, 1, 10), str(pc))
	_check("ray along the plane gives nothing", BlockDrag.plane_cell(Vector3(0, 0.75, 0), Vector3.RIGHT, Vector3i(0, 1, 0), 1, 0.5) == null)
	_check("ray pointing away gives nothing", BlockDrag.plane_cell(Vector3(0, 10, 0), Vector3.UP, Vector3i(0, 1, 0), 1, 0.5) == null)
	_check("face dragged 3.2 m is 6 cells", BlockDrag.line_steps(Vector3(3.2, 5.0, 0.0), Vector3.DOWN, Vector3.ZERO, Vector3.RIGHT, 0.5) == 6)
	_check("face dragged back is negative", BlockDrag.line_steps(Vector3(-1.1, 5.0, 2.0), Vector3(0, -1, -0.3).normalized(), Vector3.ZERO, Vector3.RIGHT, 0.5) == -2)

	# Through the grid: a dragged floor plate, and a turned slope dragged along a wall, land exactly on their boxes.
	var g := BlockGrid.new()
	root.add_child(g)
	var floor_box := BlockDrag.footprint(Vector3i(0, 0, 0), Vector3i(9, 0, 5), 1, true, 1)
	var fid := g.place_brick(floor_box[0], "plate_2x2", "tng_carpet", 0, 0, true, BlockDrag.unrotated_size(floor_box[1], 0, 0))
	_check("dragged plate fills its box", fid > 0 and g.bricks[fid]["span"] == Vector3i(10, 1, 6), str(g.bricks[fid]["span"] if fid > 0 else ""))
	var ramp_box := BlockDrag.footprint(Vector3i(0, 1, 0), Vector3i(0, 1, 5), 1, true, 3)
	var rid := g.place_brick(ramp_box[0], "slope_1x1", "hull_white", 1, 0, true, BlockDrag.unrotated_size(ramp_box[1], 1, 0))
	_check("turned slope fills its dragged box", rid > 0 and g.bricks[rid]["span"] == ramp_box[1], "%s vs %s" % [str(g.bricks[rid]["span"] if rid > 0 else ""), str(ramp_box[1])])
	var pushed := BlockDrag.push_face(g.bricks[fid]["origin"], g.bricks[fid]["span"], 2, true, 4)
	_check("resize from a face push", g.resize_brick(fid, pushed[0], BlockDrag.unrotated_size(pushed[1], 0, 0)) and g.bricks[fid]["span"] == Vector3i(10, 1, 10))
	g.queue_free()


func _rm_tree(dir: String) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for f in da.get_files():
		da.remove(f)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


func _test_designs() -> void:
	var tag := str(Time.get_ticks_usec())
	DesignLibrary.user_dir = "user://_test_blueprints_" + tag
	DesignLibrary.stock_dir = "user://_test_stock_" + tag
	DesignLibrary.forget_all()
	_check("slug from a name", DesignLibrary.slugify("  My Café Table #2 ") == "my_caf_table_2", DesignLibrary.slugify("  My Café Table #2 "))
	_check("empty name gets a slug", DesignLibrary.slugify("!!") == "untitled")

	# A small prop on the 0.1 m grid: a 1.0 x 0.5 x 0.4 m crate with a lid.
	var g := BlockGrid.new()
	g.cell_m = 0.1
	root.add_child(g)
	g.place_brick(Vector3i(0, 0, 0), "brick_1x1", "hazard", 0, 0, true, Vector3i(10, 4, 4))
	g.place_brick(Vector3i(0, 4, 0), "brick_1x1", "hull_white", 0, 0, true, Vector3i(10, 1, 4))
	g.flush()
	var d := DesignLibrary.make(g, "Test Crate", "prop")
	_check("design bounds are 10x5x4 cells", d["bounds"]["size"] == [10, 5, 4], str(d["bounds"]))
	var ref := DesignLibrary.save(d, "user")
	_check("design saves as user/test_crate", ref == "user/test_crate", ref)
	var listed := DesignLibrary.list()
	_check("listing finds it", listed.size() == 1 and listed[0]["ref"] == "user/test_crate" and listed[0]["kind"] == "prop", str(listed))
	_check("listing by another kind skips it", DesignLibrary.list("ship").is_empty())
	var back := DesignLibrary.load_ref("user/test_crate")
	var g2 := BlockGrid.new()
	root.add_child(g2)
	g2.from_dict(back["grid"])
	_check("design loads back brick for brick", g2.bricks.size() == 2 and is_equal_approx(g2.cell_m, 0.1))
	var created := String(back["created"])
	DesignLibrary.save(DesignLibrary.make(g, "Test Crate", "prop"), "user")
	_check("saving again keeps the created time", String(DesignLibrary.load_ref("user/test_crate")["created"]) == created)
	_check("a missing file reads as empty", DesignLibrary.load_ref("user/nope").is_empty())

	# Placed as one piece on a 0.5 m grid: footprint from metres (1.0 x 0.5 x 0.4 m -> 2 x 1 x 1 cells).
	var host := BlockGrid.new()
	root.add_child(host)
	host.place_brick(Vector3i(-4, -1, -4), "brick_1x1", "hull_slate", 0, 0, true, Vector3i(8, 1, 8))
	var pid := DesignLibrary.part_id_for(ref)
	var piece := host.place_brick(Vector3i(0, 0, 0), pid)
	_check("design placed as a piece", piece > 0)
	_check("piece footprint is 2x1x1 on the 0.5 m grid", host.bricks[piece]["span"] == Vector3i(2, 1, 1), str(host.bricks[piece]["span"]))
	_check("piece cannot be stretched", host.part_span(pid, 0, 0, Vector3i(9, 9, 9)) == Vector3i(2, 1, 1))
	host.flush()
	var bk := DesignLibrary.baked(ref)
	_check("baked design has geometry and two boxes", int(bk["tris"]) > 0 and (bk["boxes"] as Array).size() == 2, "%d tris, %d boxes" % [int(bk["tris"]), (bk["boxes"] as Array).size()])
	var rs := host.render_stats()
	_check("host draws the piece in its chunk mesh (floor sits in the next chunk)", rs["chunks"] == 2 and int(rs["tris"]) >= int(bk["tris"]), str(rs))
	_check("piece collision comes from its bricks", int(rs["boxes"]) == 1 + 2, str(rs))
	var st := host.get_stats()
	_check("piece weighs what its bricks weigh", is_equal_approx(float(st["mass"]), float(d["stats"]["mass"]) + 64.0), "%.1f" % float(st["mass"]))
	_check("piece counts as a design in roles", int((st["roles"] as Dictionary).get("design", 0)) == 1)
	var turned := host.place_brick(Vector3i(0, 0, 2), pid, "", 1, 0)
	_check("turned piece swaps its footprint", turned > 0 and host.bricks[turned]["span"] == Vector3i(1, 1, 2))
	# Geometry is centred: the piece's baked box centre sits on the brick centre.
	var centre_ok := true
	for box: Array in bk["boxes"]:
		var o: Vector3 = (box[0] as Transform3D).origin
		centre_ok = centre_ok and absf(o.x) < 0.01 and absf(o.z) < 0.01
	_check("baked design is centred on its footprint", centre_ok)

	# Saving a host keeps the piece's ref and footprint; a missing design becomes a placeholder of the same size.
	var hd := host.to_dict()
	var entry: Dictionary = {}
	for e: Dictionary in hd["bricks"]:
		if String(e["part"]) == pid:
			entry = e
	_check("host saves the piece by ref with its size", not entry.is_empty() and entry.has("size"))
	var missing := hd.duplicate(true)
	for e: Dictionary in missing["bricks"]:
		if String(e["part"]) == pid:
			e["part"] = "design:user/gone_away"
	var h2 := BlockGrid.new()
	root.add_child(h2)
	h2.from_dict(missing)
	var kept := 0
	for id: int in h2.bricks.keys():
		if String(h2.bricks[id]["part"]) == "design:user/gone_away":
			kept += 1
	_check("missing design kept as placeholders", kept == 2 and h2.bricks.size() == 3, "%d kept of %d" % [kept, h2.bricks.size()])
	var again := h2.to_dict()
	var still := 0
	for e: Dictionary in again["bricks"]:
		if String(e["part"]) == "design:user/gone_away" and e.has("size"):
			still += 1
	_check("placeholders save back with their ref and size", still == 2)

	# Nesting: a bigger design holding the crate as a piece; and a design that contains itself is refused safely.
	var outer := BlockGrid.new()
	outer.cell_m = 0.1
	root.add_child(outer)
	outer.place_brick(Vector3i(0, 0, 0), "brick_1x1", "hull_slate", 0, 0, true, Vector3i(30, 1, 30))
	outer.place_brick(Vector3i(5, 1, 5), pid)
	var oref := DesignLibrary.save(DesignLibrary.make(outer, "Crate Stand", "prop"), "user")
	var obk := DesignLibrary.baked(oref)
	_check("nested design bakes its inner piece too", int(obk["tris"]) > int(bk["tris"]) and (obk["boxes"] as Array).size() == 3)
	var loop := DesignLibrary.make(outer, "Loop", "prop")
	(loop["grid"]["bricks"] as Array).append({"part": "design:user/loop", "mat": "", "origin": [20, 1, 20], "rot_y": 0, "tilt_x": 0, "size": [1, 1, 1]})
	var lref := DesignLibrary.save(loop, "user")
	var lbk := DesignLibrary.baked(lref)
	_check("a design containing itself bakes without looping", int(lbk["tris"]) > 0)

	for n in [g, g2, host, h2, outer]:
		(n as Node).queue_free()
	_rm_tree(DesignLibrary.user_dir)
	_rm_tree(DesignLibrary.stock_dir)
	_check("scratch design folders removed", not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(DesignLibrary.user_dir)))

	# The stock props that ship with the game.
	DesignLibrary.stock_dir = DesignLibrary.STOCK_DIR
	DesignLibrary.user_dir = "user://_test_none_" + tag
	DesignLibrary.forget_all()
	var stock := DesignLibrary.list("prop")
	var names := stock.map(func(it: Dictionary) -> String: return String(it["name"]))
	_check("six stock props ship with the game", stock.size() == 6, str(names))
	# Promenade Bay, the promenade rebuilt in blocks (tools/make_promenade_design.gd)
	var prom_d := DesignLibrary.load_ref("stock/promenade_bay")
	_check("Promenade Bay design ships as a station", not prom_d.is_empty() and String(prom_d["kind"]) == "station")
	if not prom_d.is_empty():
		var pg := BlockGrid.new()
		root.add_child(pg)
		var tp := Time.get_ticks_usec()
		pg.from_dict(prom_d["grid"])
		pg.flush()
		var load_ms := (Time.get_ticks_usec() - tp) / 1000.0
		var prs := pg.render_stats()
		print("  INFO  Promenade Bay: %d pieces, loads and meshes in %.0f ms, %s, %d lights" % [pg.bricks.size(), load_ms, str(prs), pg.function_points("light").size()])
		_check("Promenade Bay loads every piece", pg.bricks.size() == (prom_d["grid"]["bricks"] as Array).size(), "%d of %d" % [pg.bricks.size(), (prom_d["grid"]["bricks"] as Array).size()])
		_check("Promenade Bay has its shops: 16 terminals, 16 doors, seats, a player spawn", pg.function_points("terminal").size() == 16 \
			and pg.function_points("door").size() == 16 and pg.function_points("seat").size() >= 60 \
			and pg.function_points("spawn").filter(func(f: Dictionary) -> bool: return String((f["props"] as Dictionary)["who"]) == "player").size() == 1)
		_check("Promenade Bay loads in under 3 s", load_ms < 3000.0, "%.0f ms" % load_ms)
		_check("Promenade Bay collision stays under 6000 boxes", int(prs["boxes"]) < 6000, str(prs["boxes"]))
		pg.queue_free()
	var all_bake := true
	for it: Dictionary in stock:
		all_bake = all_bake and int(DesignLibrary.baked(String(it["ref"]))["tris"]) > 0 and String(it["kind"]) == "prop"
	_check("every stock prop bakes", all_bake)
	var plain := BlockGrid.new()
	root.add_child(plain)
	var bench := plain.place_brick(Vector3i(0, 0, 0), "design:stock/bench")
	_check("stock bench on the 0.5 m grid is 4x2x1 cells", bench > 0 and plain.bricks[bench]["span"] == Vector3i(4, 2, 1), str(plain.bricks[bench]["span"] if bench > 0 else ""))
	plain.queue_free()
	DesignLibrary.user_dir = DesignLibrary.USER_DIR
	DesignLibrary.forget_all()


func _fn_count(g: BlockGrid, role: String) -> int:
	return g.function_points(role).size()


func _test_functions() -> void:
	var g := BlockGrid.new()
	root.add_child(g)
	g.place_brick(Vector3i(-10, -1, -10), "brick_1x1", "tng_carpet", 0, 0, true, Vector3i(20, 1, 20))

	# Light: a real OmniLight3D, sized by the panel, gone when the panel is removed.
	var lid := g.place_brick(Vector3i(0, 6, 0), "light_panel", "glow_light", 0, 0, true, Vector3i(4, 1, 2))
	var lnode := g.function_node(lid)
	var light: OmniLight3D = null
	if lnode != null:
		for ch in lnode.get_children():
			if ch is OmniLight3D:
				light = ch
	_check("light panel makes a light", light != null)
	_check("light reaches further for a bigger panel", light != null and light.omni_range > 3.0, str(light.omni_range if light else 0))
	g.set_brick_props(lid, {"color": "red", "energy": "bright"})
	var light2: OmniLight3D = null
	for ch in g.function_node(lid).get_children():
		if ch is OmniLight3D:
			light2 = ch
	_check("light settings change its colour and strength", light2 != null and light2.light_color.r > 0.9 and light2.light_color.g < 0.5 and light2.light_energy > 2.0)
	g.remove_brick(lid)
	_check("removing the panel removes its light", g.function_node(lid) == null and _fn_count(g, "light") == 0)

	# Sign: Label3D with the text, on the front face; settings save and load.
	var sid := g.place_brick(Vector3i(-4, 2, 4), "sign_panel", "hull_slate", 0, 0, true, Vector3i(8, 2, 1))
	g.set_brick_props(sid, {"text": "NAGAI HARBOR", "color": "blue"})
	var label: Label3D = null
	for ch in g.function_node(sid).get_children():
		if ch is Label3D:
			label = ch
	_check("sign shows its text", label != null and label.text == "NAGAI HARBOR")
	_check("sign text fits the panel width", label != null and label.pixel_size * 64.0 * 0.62 * 12.0 <= 8 * 0.5 * 0.91)

	# Seats: one sitting spot per 0.6 m.
	g.place_brick(Vector3i(-8, 0, -6), "seat", "tng_wood", 0, 0, true, Vector3i(4, 1, 1))
	_check("a 2 m seat has 3 sitting spots", _fn_count(g, "seat") == 3, str(_fn_count(g, "seat")))

	# Terminal with a service.
	var tid := g.place_brick(Vector3i(6, 0, -6), "terminal", "lcars_amber")
	_check("terminal defaults to trade", _fn_count(g, "terminal") == 1 and String((g.function_points("terminal")[0]["props"] as Dictionary)["service"]) == "trade")
	g.set_brick_props(tid, {"service": "shipyard"})
	_check("terminal service can change", String((g.function_points("terminal")[0]["props"] as Dictionary)["service"]) == "shipyard")

	# Spawn: a point on the floor, not drawn in the game.
	g.place_brick(Vector3i(2, 0, 2), "spawn", "glow_blue")
	var sp: Array = g.function_points("spawn")
	_check("spawn point sits on the floor", sp.size() == 1 and absf((sp[0]["transform"] as Transform3D).origin.y) < 0.01, str(sp))

	# Door: its own moving body; not in the chunk mesh or collision; hides nothing behind it; slides open near an opener.
	g.flush()
	var before := g.render_stats()
	var did := g.place_brick(Vector3i(-2, 0, -9), "door", "hull_slate", 0, 0, true, Vector3i(4, 6, 1))
	g.flush()
	var after := g.render_stats()
	_check("door is not drawn in the chunk mesh", int(after["tris"]) == int(before["tris"]), "%d vs %d" % [int(after["tris"]), int(before["tris"])])
	_check("door is not in the chunk collision", int(after["boxes"]) == int(before["boxes"]))
	var body: AnimatableBody3D = null
	for ch in g.function_node(did).get_children():
		if ch is AnimatableBody3D:
			body = ch
	_check("door has its own moving body", body != null)
	var closed_at := body.position if body else Vector3.ZERO
	var opener := Node3D.new()
	opener.add_to_group("door_opener")
	root.add_child(opener)
	opener.global_position = g.global_transform * (g.function_node(did).transform * closed_at) + Vector3(0, 0, -1.5)
	for i in 30:
		g.step_doors(0.05)
	_check("door slides open when someone comes near", body != null and body.position.distance_to(closed_at) > 1.5, str(body.position.distance_to(closed_at) if body else 0))
	opener.global_position += Vector3(0, 0, -20)
	for i in 30:
		g.step_doors(0.05)
	_check("door closes again", body != null and body.position.distance_to(closed_at) < 0.01)
	var door_pts: Array = g.function_points("door")
	_check("door point stays where the door closes", door_pts.size() == 1 and (door_pts[0]["transform"] as Transform3D).origin.distance_to(g.function_node(did).transform * closed_at) < 0.01)

	# Settings survive save and load; unchanged settings are not written.
	var d := g.to_dict()
	var with_props := 0
	for e: Dictionary in d["bricks"]:
		if e.has("props"):
			with_props += 1
	_check("only changed settings are saved", with_props == 2, str(with_props))
	var g2 := BlockGrid.new()
	root.add_child(g2)
	g2.from_dict(JSON.parse_string(JSON.stringify(d)))
	var signs: Array = g2.function_points("sign")
	_check("sign text survives save and load", signs.size() == 1 and String((signs[0]["props"] as Dictionary)["text"]) == "NAGAI HARBOR")
	_check("all working blocks come back", _fn_count(g2, "seat") == 3 and _fn_count(g2, "terminal") == 1 and _fn_count(g2, "door") == 1 and _fn_count(g2, "spawn") == 1)

	# In the game spawns are not drawn.
	var game := BlockGrid.new()
	game.show_markers = false
	root.add_child(game)
	game.place_brick(Vector3i(0, 0, 0), "spawn", "glow_blue")
	game.flush()
	_check("spawn is invisible with markers off, but still a point", int(game.render_stats()["tris"]) == 0 and _fn_count(game, "spawn") == 1)

	# Designs carry their working blocks: the stock lamp post lights, the kiosk has a shop terminal, the shop front
	# has a door, a sign and a light, and the bench has three seats.
	DesignLibrary.forget_all()
	var host := BlockGrid.new()
	root.add_child(host)
	host.place_brick(Vector3i(0, 0, 0), "design:stock/lamp_post")
	host.place_brick(Vector3i(4, 0, 0), "design:stock/kiosk_counter")
	host.place_brick(Vector3i(0, 0, 6), "design:stock/shop_front")
	host.place_brick(Vector3i(12, 0, 0), "design:stock/bench")
	_check("placed lamp post and shop front give two lights", _fn_count(host, "light") == 2, str(_fn_count(host, "light")))
	_check("placed kiosk gives a shop terminal", _fn_count(host, "terminal") == 1 and String((host.function_points("terminal")[0]["props"] as Dictionary)["service"]) == "shop")
	_check("placed shop front gives a door and a SHOP sign", _fn_count(host, "door") == 1 and String((host.function_points("sign")[0]["props"] as Dictionary)["text"]) == "SHOP")
	_check("placed bench gives three seats", _fn_count(host, "seat") == 3)
	host.remove_brick(host.bricks.keys()[0])
	_check("removing a placed design removes its working blocks", _fn_count(host, "light") == 1)
	for n in [g, g2, game, host, opener]:
		(n as Node).queue_free()


func _test_promenade_look() -> void:
	# Paints from the promenade palette: flat colour, no seams; neon glows.
	var cream := BlockKit.get_material_def("pr_cream_lt")
	_check("palette paint pr_cream_lt is flat cream", String(cream.get("pattern", "")) == "solid" and (cream["color"] as Color).is_equal_approx(Color("ece4d2")))
	_check("neon paints glow", float(BlockKit.get_material_def("neon_cyan").get("emission_energy", 0.0)) > 1.0)
	_check("all paints include the palette", BlockKit.all_material_ids().has("pr_navy") and BlockKit.all_material_ids().has("neon_pink"))
	_check("palette paint builds a material", BlockKit.get_material("pr_teal") != null)

	# Bevelled panel: chamfered box (6 faces + 12 strips + 8 corners = 44 tris).
	var bev := BlockKit.get_shape_mesh("bevel", Vector3i(4, 4, 4), 0.5)
	var bev_tris: int = (bev.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	_check("bevelled panel has 44 triangles", bev_tris == 44, str(bev_tris))
	var outward := true
	var arr := bev.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in range(0, vs.size(), 3):
		var n := (vs[i + 1] - vs[i]).cross(vs[i + 2] - vs[i])
		var c := (vs[i] + vs[i + 1] + vs[i + 2]) / 3.0
		outward = outward and n.dot(c) > 0.0
	_check("bevelled panel faces all point outward", outward)

	# Curved wall: a ring of four quarters leaves its middle free; thickness and angle ranges change its cells.
	var g := BlockGrid.new()
	g.cell_m = 0.1
	root.add_child(g)
	var ring_ids := []
	for q: Array in [[Vector3i(0, 0, 0), 0], [Vector3i(-80, 0, 0), 3], [Vector3i(-80, 0, -80), 2], [Vector3i(0, 0, -80), 1]]:
		ring_ids.append(g.place_brick(q[0], "arc_wall", "pr_glass", q[1], 0, true, Vector3i(80, 10, 80)))
	_check("four curved quarters make a ring", not ring_ids.has(-1), str(ring_ids))
	_check("the ring's middle is free", g.can_place(Vector3i(-5, 0, -5), "brick_1x1", 0, 0, Vector3i(10, 10, 10)))
	_check("a brick on the ring is blocked", not g.can_place(Vector3i(79, 0, 0), "brick_1x1"))
	_check("just inside the ring is free", g.can_place(Vector3i(70, 0, 0), "brick_1x1"))
	_check("ring's corner cells are free (it curves away)", g.can_place(Vector3i(75, 0, 75), "brick_1x1"))
	var r0: int = ring_ids[0]
	_check("thicken a quarter to a quarter disc", g.set_brick_props(r0, {"thick": 80}) and not g.can_place(Vector3i(10, 0, 10), "brick_1x1"))
	_check("narrow its angle to leave an opening", g.set_brick_props(r0, {"thick": 2, "from": 20.0, "to": 70.0}) and g.can_place(Vector3i(79, 0, 2), "brick_1x1") and not g.can_place(Vector3i(55, 0, 55), "brick_1x1"))
	g.flush()
	_check("curved walls mesh", int(g.render_stats()["tris"]) > 100)

	# Free yaw: a sign panel turned 30 degrees takes up its turned box and is drawn turned.
	var yid := g.place_brick(Vector3i(200, 0, 0), "brick_1x1", "pr_navy", 0, 0, true, Vector3i(40, 10, 2), {"yaw": 30.0})
	_check("yawed brick placed", yid > 0)
	_check("yawed brick spans its turned box", yid > 0 and g.bricks[yid]["span"] == Vector3i(36, 10, 22), str(g.bricks[yid]["span"] if yid > 0 else ""))
	_check("yawed brick is drawn turned", yid > 0 and is_equal_approx(g.brick_local_transform(yid).basis.get_euler().y, deg_to_rad(30.0)))
	_check("yaw survives save and load", yid > 0 and is_equal_approx(float((g.to_dict()["bricks"] as Array).filter(func(e: Dictionary) -> bool: return e.has("props") and (e["props"] as Dictionary).has("yaw"))[0]["props"]["yaw"]), 30.0))

	# Print panel: its front shows a cell of the sign sheet.
	_check("print cells load from the promenade sheets", BlockKit.print_cells("screen").has("sign_berth0") and BlockKit.print_cells("detail").has("locker"))
	var uv := BlockKit.print_uv("screen", "sign_berth0")
	_check("Berth 0 sign cell maps to its UV rect", uv.position.is_equal_approx(Vector2(0.5, 0.3125)) and uv.size.is_equal_approx(Vector2(0.25, 0.0625)), str(uv))
	var pid := g.place_brick(Vector3i(300, 0, 0), "print_panel", "pr_black", 0, 0, true, Vector3i(40, 5, 1), {"sheet": "screen", "cell": "sign_berth0"})
	g.flush()
	_check("print panel placed with its cell", pid > 0 and String((g.bricks[pid]["props"] as Dictionary)["cell"]) == "sign_berth0")
	_check("print sheet material exists", BlockKit.get_material("print_screen") != null)

	# Authored prop modules: grid-snapped footprint, seats, the game's promenade materials.
	var stool := BlockKit.get_part("prop_stool")
	_check("bar stool is a 4x8x4 prop on the 0.1 m grid", BlockKit.part_cells(stool, 0.1) == Vector3i(4, 8, 4), str(BlockKit.part_cells(stool, 0.1)))
	var palm := BlockKit.get_part("prop_palm")
	_check("a palm only takes its trunk's cells", BlockKit.part_cells(palm, 0.5) == Vector3i(2, 13, 2), str(BlockKit.part_cells(palm, 0.5)))
	var h := BlockGrid.new()
	h.cell_m = 0.1
	root.add_child(h)
	var sid := h.place_brick(Vector3i(0, 0, 0), "prop_cafe_set")
	_check("cafe set placed", sid > 0)
	_check("cafe set has four seats", h.function_points("seat").size() == 4, str(h.function_points("seat").size()))
	var model: Node = h.module_node(sid).get_node_or_null("Model") if sid > 0 else null
	var remapped := 0
	if model != null:
		for mi in model.find_children("*", "MeshInstance3D", true, false):
			for si in (mi as MeshInstance3D).mesh.get_surface_count():
				if (mi as MeshInstance3D).get_surface_override_material(si) is ShaderMaterial:
					remapped += 1
	_check("prop uses the game's promenade materials", remapped > 0, "%d surfaces" % remapped)
	var turned := h.place_brick(Vector3i(40, 0, 0), "prop_palm_planter", "", 0, 0, true, Vector3i.ZERO, {"yaw": 25.0})
	_check("props can take a free yaw too", turned > 0 and is_equal_approx(h.brick_local_transform(turned).basis.get_euler().y, deg_to_rad(25.0)))
	h.remove_brick(sid)
	_check("removing a prop removes its seats", h.function_points("seat").is_empty())
	g.queue_free()
	h.queue_free()
