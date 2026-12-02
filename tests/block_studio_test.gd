extends SceneTree

## Unit tests for BlockStudio's pure logic:
## - BlockHistory: transactional Undo / Redo for add, remove, modify, and bulk WorldEdit ops
## - BlockOps: region bounds, fill, walls, hollow, clear, paint/replace, copy/paste, rotate/flip
##   clipboard, stack, move, X/Z symmetry math, and WorldEdit command parsing
## Run: godot --headless --path <project> --script res://tests/block_studio_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_symmetry_math()
	_test_command_parser()
	_test_history_and_ops()
	_test_clipboard_transform_and_stack()
	if failures == 0:
		print("PASS: block_studio_test (all assertions passed)")
		quit(0)
	else:
		printerr("FAIL: block_studio_test (%d failures)" % failures)
		quit(1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		printerr("  FAIL: %s" % msg)


func _make_grid() -> BlockGrid:
	var g := BlockGrid.new()
	g.cell_m = 0.5
	root.add_child(g)
	return g


func _test_symmetry_math() -> void:
	# Mirror a 2x1x1 brick at x=1 across x=0 -> x = 0 - 1 - 2 = -3
	var mo := BlockOps.mirror_origin(Vector3i(1, 0, 2), Vector3i(2, 1, 1), 0, 0)
	_check(mo == Vector3i(-3, 0, 2), "X mirror origin across 0: got %s" % str(mo))
	# Mirror across x=4: 2*4 - 1 - 2 = 5
	var mo4 := BlockOps.mirror_origin(Vector3i(1, 0, 2), Vector3i(2, 1, 1), 0, 4)
	_check(mo4 == Vector3i(5, 0, 2), "X mirror origin across 4: got %s" % str(mo4))
	# Yaw mirroring
	_check(BlockOps.mirror_rot_y(1, 0) == 3, "X mirror yaw 1 -> 3")
	_check(BlockOps.mirror_rot_y(0, 0) == 0, "X mirror yaw 0 -> 0")
	_check(BlockOps.mirror_rot_y(0, 2) == 2, "Z mirror yaw 0 -> 2")
	_check(BlockOps.mirror_rot_y(1, 2) == 1, "Z mirror yaw 1 -> 1")


func _test_command_parser() -> void:
	var p := BlockOps.parse_command("//stack 5 +z 1")
	_check(p["cmd"] == "stack", "cmd == stack")
	_check((p["args"] as PackedStringArray).size() == 3, "stack has 3 args")
	_check(BlockOps.parse_dir("+z") == Vector3i(0, 0, 1), "parse_dir +z")
	_check(BlockOps.parse_dir("west") == Vector3i(-1, 0, 0), "parse_dir west")
	_check(BlockOps.parse_dir("up") == Vector3i(0, 1, 0), "parse_dir up")


func _test_history_and_ops() -> void:
	var g := _make_grid()
	var h := BlockHistory.new()

	# Fill a 6x3x6 region -> should place 1 stretched brick
	var rb := BlockOps.region_bounds(Vector3i(0, 0, 0), Vector3i(5, 2, 5))
	var n_fill := BlockOps.fill_region(g, rb[0], rb[1], "brick_1x1", "hull_white", 0, 0, h, true)
	_check(n_fill == 1 and g.bricks.size() == 1, "fill_region stretches into 1 brick")

	# Paint / Replace material
	var n_rep := BlockOps.replace_material(g, rb[0], rb[1], "hull_white", "tng_beige", h)
	_check(n_rep == 1, "replace_material changed 1 brick")
	var only_id: int = g.bricks.keys()[0]
	_check(String(g.bricks[only_id]["mat"]) == "tng_beige", "material updated to tng_beige")

	# Undo replace -> back to hull_white
	h.undo(g)
	only_id = g.bricks.keys()[0]
	_check(String(g.bricks[only_id]["mat"]) == "hull_white", "undo restored hull_white")

	# Redo replace -> tng_beige
	h.redo(g)
	only_id = g.bricks.keys()[0]
	_check(String(g.bricks[only_id]["mat"]) == "tng_beige", "redo restored tng_beige")

	# Walls -> 4 perimeter bricks
	var n_walls := BlockOps.walls_region(g, rb[0], rb[1], "brick_1x1", "hull_red", 1, h)
	_check(n_walls == 4 and g.bricks.size() == 4, "walls_region builds 4 perimeter bricks")

	# Undo walls -> back to 1 brick
	h.undo(g)
	_check(g.bricks.size() == 1, "undo walls restored single filled brick")

	# Clear region
	var n_clr := BlockOps.clear_region(g, rb[0], rb[1], h)
	_check(n_clr == 1 and g.bricks.is_empty(), "clear_region emptied grid")
	h.undo(g)
	_check(g.bricks.size() == 1, "undo clear restored brick")

	g.queue_free()


func _test_clipboard_transform_and_stack() -> void:
	var g := _make_grid()
	var h := BlockHistory.new()

	var id1 := g.place_brick(Vector3i(0, 0, 0), "slope_1x1", "hull_red", 0, 0, true, Vector3i(2, 1, 1))
	g.flush()
	_check(id1 != -1, "placed starter slope")

	# Stack 3 times along +X
	var stacked := BlockOps.stack_bricks(g, [id1], 3, Vector3i(1, 0, 0), h, 0)
	_check(stacked.size() == 3 and g.bricks.size() == 4, "stack x3 created 3 new bricks (4 total)")

	# Undo stack -> back to 1 brick
	h.undo(g)
	_check(g.bricks.size() == 1, "undo stack returned to 1 brick")

	# Copy + rotate 90 + paste
	var remaining_id: int = g.bricks.keys()[0]
	var clip := BlockOps.copy_bricks(g, [remaining_id])
	var rot_clip := BlockOps.transform_clipboard(clip, 1, false, false)
	_check((rot_clip["size"] as Vector3i) == Vector3i(1, 1, 2), "rotated clipboard swaps X/Z size")
	var pasted := BlockOps.paste_clipboard(g, rot_clip, Vector3i(5, 0, 0), h, false)
	_check(pasted.size() == 1 and g.bricks.size() == 2, "pasted rotated brick")

	# Move brick
	var moved := BlockOps.move_bricks(g, pasted, Vector3i(0, 2, 0), h)
	_check(moved.size() == 1, "moved 1 brick up by 2")
	_check((g.bricks[moved[0]]["origin"] as Vector3i) == Vector3i(5, 2, 0), "moved brick origin is (5,2,0)")

	# Undo move -> back to (5,0,0)
	h.undo(g)
	var found_at_500 := false
	for bid: int in g.bricks.keys():
		if (g.bricks[bid]["origin"] as Vector3i) == Vector3i(5, 0, 0):
			found_at_500 = true
	_check(found_at_500, "undo move returned brick to (5,0,0)")

	g.queue_free()
