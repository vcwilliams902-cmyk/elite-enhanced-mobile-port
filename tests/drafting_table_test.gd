extends SceneTree

## Headless verification test for the Dungeon Scrawl-inspired Drafting Table:
## - DraftingDoc geometry tools (Line straight/L-bend/width, Rect filled/hollow, Flood Fill, Mirror, Doors, Pins, Undo/Redo, Resize)
## - Ship (.ship) & Outpost (.site) validation and 3D mesher integration (ShipHullMesher, ShipInteriorMesher, SiteZone)
## - DraftingTableScene + MainMenu entry button smoke test

const DraftingDocRef := preload("res://scripts/authoring/drafting_doc.gd")

var _failures: int = 0


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("FAIL: %s" % msg)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_ship_drafting()
	_test_site_drafting()
	await _test_scene_and_menu()

	if _failures == 0:
		print("PASS: drafting_table_test (all assertions passed)")
		quit(0)
	else:
		printerr("FAIL: drafting_table_test (%d failures)" % _failures)
		quit(1)


func _test_ship_drafting() -> void:
	var doc := DraftingDocRef.new()
	doc.new_ship_template("shuttle")
	_assert(doc.mode == DraftingDocRef.MODE_SHIP, "ship template sets MODE_SHIP")
	_assert(doc.grid_width() == 14 and doc.grid_height() == 7, "shuttle grid is 14x7")

	# Straight line & L-bend corridor tool
	var straight := DraftingDocRef.line_cells(Vector2i(1, 1), Vector2i(5, 1), 1, false)
	_assert(straight.size() == 5, "straight 5-cell line has 5 cells")
	var l_bend := DraftingDocRef.line_cells(Vector2i(2, 1), Vector2i(6, 4), 1, true)
	_assert(l_bend.size() == 8, "L-bend (2,1)->(6,4) has 8 cells (5 horiz + 3 vert)")
	var wide := DraftingDocRef.line_cells(Vector2i(2, 2), Vector2i(4, 2), 2, false)
	_assert(wide.size() == 8, "width-2 line of length 3 spans 4x2 = 8 cells")

	# Hollow & filled rectangles
	var rect_f := DraftingDocRef.rect_cells(Vector2i(1, 1), Vector2i(4, 3), false)
	var rect_h := DraftingDocRef.rect_cells(Vector2i(1, 1), Vector2i(4, 3), true)
	_assert(rect_f.size() == 12, "4x3 filled rect has 12 cells")
	_assert(rect_h.size() == 10, "4x3 hollow rect has 10 border cells")

	# Mirror painting + undo/redo
	var before := doc.get_cell(10, 1)
	var changed := doc.apply_cells([Vector2i(10, 1)], "Q", true, true)
	_assert(changed, "mirror paint reports changed")
	_assert(doc.get_cell(10, 1) == "Q" and doc.get_cell(10, 5) == "Q", "mirror paint sets both port (y=1) and starboard (y=5)")
	_assert(doc.undo(), "undo succeeds")
	_assert(doc.get_cell(10, 1) == before and doc.get_cell(10, 5) == before, "undo restores both mirrored cells")
	_assert(doc.redo(), "redo succeeds")
	_assert(doc.get_cell(10, 1) == "Q" and doc.get_cell(10, 5) == "Q", "redo reapplies both mirrored cells")

	# Multi-deck add/remove & resize
	doc.add_layer(true)
	_assert(doc.layers().size() == 2 and doc.active_layer_idx == 1, "add_layer adds Deck 1")
	_assert(doc.remove_active_layer() and doc.layers().size() == 1, "remove_active_layer returns to 1 deck")

	# Load built-in Beowulf and validate + build real 3D hull & interior
	doc.new_ship_template("beowulf")
	var val := doc.validate()
	_assert((val["errors"] as Array).is_empty(), "beowulf.ship validates cleanly in DraftingDoc")
	var hull_node := ShipHullMesher.build_ship_node(val["hull"])
	_assert(hull_node != null, "ShipHullMesher builds live preview node from DraftingDoc")
	if hull_node != null:
		hull_node.free()
	var int_node := ShipInteriorMesher.build_interior(val["hull"])
	_assert(int_node != null, "ShipInteriorMesher builds live interior preview node from DraftingDoc")
	if int_node != null:
		int_node.free()


func _test_site_drafting() -> void:
	var doc := DraftingDocRef.new()
	doc.new_site_template("listening_post")
	_assert(doc.mode == DraftingDocRef.MODE_SITE, "site template sets MODE_SITE")
	var val := doc.validate()
	_assert((val["errors"] as Array).is_empty(), "listening_post template validates with 0 errors")

	# Place and remove room_key pin
	var before_n := ((doc.data["room_key"] as Dictionary)["npcs"] as Array).size()
	doc.place_site_pin("npc", 4.0, 4.0, "Test Guard")
	var after_n := ((doc.data["room_key"] as Dictionary)["npcs"] as Array).size()
	_assert(after_n == before_n + 1, "place_site_pin appends NPC to room_key")
	_assert(doc.remove_nearest_site_pin(4.0, 4.0), "remove_nearest_site_pin removes placed NPC")
	_assert(((doc.data["room_key"] as Dictionary)["npcs"] as Array).size() == before_n, "NPC count restored after removal")

	# Live SiteZone 3D build from unsaved dict
	var zone := SiteZone.new()
	root.add_child(zone)
	var ok := zone.load_site_data(doc.data, null, "", false, false)
	_assert(ok, "SiteZone.load_site_data builds live 3D outpost from DraftingDoc")
	zone.queue_free()


func _test_scene_and_menu() -> void:
	var dt_scene := load("res://scenes/DraftingTable.tscn") as PackedScene
	_assert(dt_scene != null, "DraftingTable.tscn loads cleanly")
	if dt_scene != null:
		var inst := dt_scene.instantiate()
		root.add_child(inst)
		await process_frame
		_assert(inst.canvas != null and inst.preview_3d != null, "DraftingTableScene builds canvas and 3D preview")
		inst.queue_free()

	var mm_scene := load("res://scenes/MainMenu.tscn") as PackedScene
	_assert(mm_scene != null, "MainMenu.tscn loads cleanly")
	if mm_scene != null:
		var mm := mm_scene.instantiate()
		root.add_child(mm)
		await process_frame
		var found_btn := _find_button_containing(mm, "DRAFTING TABLE")
		# Player-facing block building is cut (GDD scope guardrails); the Drafting Table stays a dev-only scene.
		_assert(not found_btn, "MainMenu has no DRAFTING TABLE button (dev-only tool)")
		mm.queue_free()
		await process_frame


func _find_button_containing(node: Node, needle: String) -> bool:
	if node is Button and (node as Button).text.contains(needle):
		return true
	for c in node.get_children():
		if _find_button_containing(c, needle):
			return true
	return false
