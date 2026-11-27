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
	for ref: String in ["stock/hero_interior", "stock/hero_hull", "stock/hero_drive"]:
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
	_check(model is BlockGrid, "interior zone draws the block decks")
	_check(zone.find_children("*", "MeshInstance3D", true, false).all(func(m: Node) -> bool: return not String(m.get_parent().name).begins_with("VIS_")),
		"no glb deck meshes left in the zone")
	var space := zone.get_world_3d().direct_space_state
	var spawns := [Vector3(-1.8, 0.15, -1.2), Vector3(2.8, 3.95, 0.0), Vector3(-1.2, 7.75, 0.2), Vector3(-1.4, 11.55, 0.4), Vector3(0.0, 15.35, 1.35)]
	for i in spawns.size():
		var p: Vector3 = zone.to_global(spawns[i])
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 0.6))
		var floor_y := float((hit.get("position", p + Vector3.DOWN * 9.0) as Vector3).y)
		_check(not hit.is_empty() and absf(floor_y - (p.y - 0.15)) < 0.2, "deck %d spawn stands on the floor (%.2f under it)" % [i + 1, p.y - floor_y])
		var q := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.3
		cap.height = 1.6
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 0.95)
		_check(space.intersect_shape(q, 4).is_empty(), "deck %d spawn has room to stand" % (i + 1))
	# lift: a ray straight up the shaft, beside the ladder, from deck 1 to the top
	var shaft := zone.to_global(Vector3(-5.55, 0.3, 0.0))
	var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(shaft, shaft + Vector3.UP * 18.6))
	_check(up.is_empty(), "lift shaft is open from deck 1 to the top")
	# doorway from the shaft into each deck at chest height
	for d in 5:
		var a := zone.to_global(Vector3(-5.3, d * 3.8 + 1.2, 0.0))
		var b := zone.to_global(Vector3(-3.6, d * 3.8 + 1.2, 0.0))
		_check(space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b)).is_empty(), "deck %d lift doorway is open" % (d + 1))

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
	win.setup(zone, ship, env, 1000.0)
	var panes: Dictionary = win.get("_panes")
	_check(panes.has(3) and panes.has(4) and panes.has(5), "windows found on decks 3, 4 and 5 (%s)" % [panes.keys()])
	var portal_meshes := zone.find_children("Window_*", "MeshInstance3D", true, false).size()
	_check(portal_meshes > 0, "portal panes made (%d)" % portal_meshes)
	var walls_kept := 0
	for n in model.find_children("Mesh", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).visible and (n as MeshInstance3D).mesh.get_surface_count() > 1:
			walls_kept += 1
	_check(walls_kept > 10, "chunks with glass keep their other surfaces (%d multi-surface chunks visible)" % walls_kept)

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
