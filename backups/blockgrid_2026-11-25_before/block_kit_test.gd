extends SceneTree

## Unit tests for the 0.5 m BlockKit & BlockGrid system:
## - All procedural brick shapes build valid meshes with faces
## - Occupancy & rotation footprint math prevent overlaps and free cells cleanly on delete
## - Rotor parts spawn spinning child BlockGrids (grid-in-grid) that accept their own bricks
## - to_dict() / from_dict() round-trips bricks and nested sub-grids losslessly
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
	var node: Node3D = station.bricks[id]["node"]
	_check("station-scale center at (12.5, 12.5, 12.5)", node.position.is_equal_approx(Vector3(12.5, 12.5, 12.5)), str(node.position))
	var saved := station.to_dict()
	var reloaded := BlockGrid.new()
	root.add_child(reloaded)
	reloaded.from_dict(saved)
	_check("round-trip preserves cell_m=25.0", is_equal_approx(reloaded.cell_m, 25.0), str(reloaded.cell_m))
	station.queue_free()
	reloaded.queue_free()
