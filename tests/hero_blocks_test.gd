extends SceneTree

## Headless check of the hero ship built from kit blocks: the three stock designs load, the interior zone and the
## hull draw them in place of the glbs, every deck spawn stands on a floor with room to stand, the lift shaft is open
## between the decks, and the ship windows still find their outer panes (and leave the sickbay partition as glass).
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/hero_blocks_test.gd

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for ref: String in ["stock/hero_interior_14deck", "stock/hero_interior", "stock/hero_hull", "stock/hero_drive"]:
		var d := DesignLibrary.load_ref(ref)
		var n := ((d.get("grid", {}) as Dictionary).get("bricks", []) as Array).size()
		_check(n > 100, "%s loads (%d pieces)" % [ref, n])

	# --- interior zone
	var zone := (load("res://scenes/TNGShipInterior.tscn") as PackedScene).instantiate() as Node3D
	var canvas := zone.get_node_or_null("CanvasLayer")
	if canvas != null:
		zone.remove_child(canvas)
		canvas.free()
	root.add_child(zone)
	await physics_frame
	await physics_frame
	var model := zone.get_node_or_null("TNG_ShipModel")
	_check(model != null and not (model is BlockGrid), "interior zone loads smooth v2 GLB model (non-BlockGrid)")
	var vis_decks := zone.find_children("VIS_Deck*", "MeshInstance3D", true, false)
	var col_bodies := zone.find_children("*", "StaticBody3D", true, false)
	var spawns: Array = zone.call("deck_spawns_array")
	var d_count: int = spawns.size()
	var meta: Dictionary = zone.get("_meta")
	var trek := String(meta.get("orientation", "")) == "trek_horizontal"
	var want_decks := int(meta.get("deck_count", 8))
	var dh := float(meta.get("deck_height_m", 3.75))
	_check(d_count == want_decks, "%d deck spawns loaded (%d)" % [want_decks, d_count])
	_check(vis_decks.size() >= d_count, "VIS_Deck* meshes built (%d)" % vis_decks.size())
	_check(col_bodies.size() >= d_count, "GLB collision bodies built (%d)" % col_bodies.size())
	var space := zone.get_world_3d().direct_space_state
	for i in d_count:
		var p: Vector3 = zone.to_global(spawns[i])
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 0.6))
		var floor_y := float((hit.get("position", p + Vector3.DOWN * 9.0) as Vector3).y)
		_check(not hit.is_empty() and absf(floor_y - (p.y - 0.15)) < 0.2, "deck %d spawn stands on the floor (%.2f under it)" % [i + 1, p.y - floor_y])
		var q := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.28
		cap.height = 1.6
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 0.95)
		_check(space.intersect_shape(q, 4).is_empty(), "deck %d spawn has room to stand" % (i + 1))
	# lift: a ray straight up the shaft from its lowest deck to the top
	var tl_c: Vector2 = zone.call("turbolift_center")
	var lift_y0 := 0.0
	var lift_levels := range(d_count)
	if trek:
		var tb: Dictionary = (meta["turbolift_boxes"] as Array)[1]
		lift_y0 = float(tb["y_min_m"])
		lift_levels = range(int(round(lift_y0 / dh)), int(round(float(tb["y_max_m"]) / dh)) + 1)
	var shaft := zone.to_global(Vector3(tl_c.x, lift_y0 + 0.3, tl_c.y))
	var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(shaft, shaft + Vector3.UP * (dh * float(lift_levels.size() - 1) + 2.5)))
	_check(up.is_empty(), "lift shaft is open from its lowest deck to the top")
	# doorway out of the shaft into each deck at chest height (tower: south; Trek: aft onto the mid spoke)
	var door_dz := 0.5 if not trek else 1.0
	for d in lift_levels:
		var a := zone.to_global(Vector3(tl_c.x, d * dh + 1.2, tl_c.y + door_dz))
		var b := zone.to_global(Vector3(tl_c.x, d * dh + 1.2, tl_c.y + door_dz + 1.8))
		_check(space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b)).is_empty(), "deck %d lift doorway is open" % (d + 1))
	# main_stairs bottom landing & sloped mid-flight ramp have floor/ramp support
	var stair_at := Vector3(1.25, 0.5, -2.5)
	var ramp_at := Vector3(2.80, 1.8, -1.9)
	if trek:
		var sb: Dictionary = meta["main_stairs_box"]
		var x0 := -float(sb["x_max_m"])
		var lv0 := float(((meta["turbolift_boxes"] as Array)[1] as Dictionary)["y_min_m"])
		stair_at = Vector3(x0 + 1.5, lv0 + 0.5, float(sb["z_min_m"]) + 0.7)
		ramp_at = Vector3(x0 + 0.75, lv0 + 1.4, (float(sb["z_min_m"]) + float(sb["z_max_m"])) * 0.5 + 0.4)
	var stair_p := zone.to_global(stair_at)
	var stair_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(stair_p, stair_p + Vector3.DOWN * 1.0))
	_check(not stair_hit.is_empty(), "main_stairs bottom landing has floor below it")
	var ramp_p := zone.to_global(ramp_at)
	var ramp_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(ramp_p, ramp_p + Vector3.DOWN * 1.5))
	_check(not ramp_hit.is_empty() and zone.to_local(ramp_hit.get("position", Vector3.ZERO) as Vector3).y > stair_at.y - 0.25, "main_stairs lowest mid-flight ramp supports walker")

	# --- TNG sliding doors
	var doors_root := zone.get_node_or_null("SlidingDoors")
	var doors := doors_root.get_children() if doors_root != null else []
	_check(doors.size() >= 15, "TNGSlidingDoor instances spawned (%d)" % doors.size())
	if not doors.is_empty():
		var test_door := doors[0] as TNGSlidingDoor
		var opener := Node3D.new()
		opener.add_to_group("door_opener")
		zone.add_child(opener)
		opener.position = test_door.position + Vector3(0.0, 1.0, 0.0)
		for _f in range(25):
			await physics_frame
		_check(test_door.open_fraction() > 0.5, "sliding door opens for nearby door_opener (%.2f)" % test_door.open_fraction())
		zone.remove_child(opener)
		opener.free()

	# --- hull
	HeroShipBuilder.force_block_hull = true
	var ship := (load("res://assets/models/hero_ship.glb") as PackedScene).instantiate() as Node3D
	root.add_child(ship)
	var refs := HeroShipBuilder.setup_ship(ship, null, {"add_landing_gear": true, "add_pad_shadow": false,
		"skip_legacy_interior": true, "closed_exterior_hull": true})
	_check(ship.get_node_or_null("BlockHull") is BlockGrid and ship.get_node_or_null("Alcubierre_BlockDrive") is BlockGrid,
		"hull and drive drawn from blocks")
	var glb_visible := 0
	for n in ship.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var owner_name := String(mi.get_parent().name)
		if mi.is_visible_in_tree() and not owner_name.begins_with("Chunk_") and String(mi.name).begins_with("HeroShip_"):
			glb_visible += 1
	_check(glb_visible == 0, "glb hull meshes hidden (%d still showing)" % glb_visible)
	var drive_glow_used := false
	for n in (ship.get_node("Alcubierre_BlockDrive") as Node).find_children("*", "MeshInstance3D", true, false):
		var mesh := (n as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			if mesh.surface_get_material(s) == refs["drive_glow_mat"]:
				drive_glow_used = true
	_check(drive_glow_used, "engine glow uses the ship's pulsing material")

	# --- windows
	var env := Environment.new()
	var win := ShipWindows.new()
	root.add_child(win)
	win.setup(zone, ship, env, 1000.0, zone.call("windows_config"))
	var panes: Dictionary = win.get("_panes")
	if trek:
		_check(panes.has(5) and panes.has(4) and panes.has(3), "windows found in the bridge dome, the Deck 2 canopy and the Deck 3 window line (%s)" % [panes.keys()])
	else:
		_check(panes.has(8) and panes.has(6) and panes.has(4), "windows found on decks 8, 6 and 4 (%s)" % [panes.keys()])
	var portal_meshes := zone.find_children("Window_*", "MeshInstance3D", true, false).size()
	_check(portal_meshes > 0, "portal panes made (%d)" % portal_meshes)
	var vis_kept := 0
	for n in zone.find_children("VIS_Deck*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.visible and not String(mi.name).contains("TNG_Glass"):
			vis_kept += 1
	_check(vis_kept >= 8, "non-glass VIS_Deck* meshes remain visible (%d)" % vis_kept)

	# --- 5-deck backup toggle check
	var interior_cls: GDScript = load("res://scripts/tng_ship_interior_scene.gd")
	interior_cls.call("set_force_5deck", true)
	var z5 := (load("res://scenes/TNGShipInterior.tscn") as PackedScene).instantiate() as Node3D
	var c5 := z5.get_node_or_null("CanvasLayer")
	if c5 != null:
		z5.remove_child(c5)
		c5.free()
	root.add_child(z5)
	await physics_frame
	_check((z5.call("deck_spawns_array") as Array).size() == 5, "5-deck backup toggle loads 5 deck spawns")
	_check(z5.find_children("VIS_Deck5*", "MeshInstance3D", true, false).size() > 0, "5-deck backup preserves VIS_Deck5 meshes")
	root.remove_child(z5)
	z5.free()
	interior_cls.call("set_force_5deck", false)

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
