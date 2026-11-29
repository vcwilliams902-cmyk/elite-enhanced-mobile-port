extends SceneTree

## Prints the flown hero ship's visible extents in its own flight axes (-Z nose, +Y dorsal), to size the flight
## volume's hull points (StationFlightVolume NOSE / TAIL / RING_R / RING_RY) and the berths. Not a pass/fail test.
## Run: godot --headless --path <project> --script res://tests/ship_size_probe.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var ship := (load("res://scenes/HeroShip.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(ship)
	for i in 5:
		await process_frame
	var inv := ship.global_transform.affine_inverse()
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var n := 0
	for mi in ship.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.is_visible_in_tree() or m.mesh == null:
			continue
		var ab := m.get_aabb()
		for k in 8:
			var p := inv * (m.global_transform * ab.get_endpoint(k))
			lo = lo.min(p)
			hi = hi.max(p)
		n += 1
	print("ship meshes %d  extents min %s  max %s  size %s" % [n, lo, hi, hi - lo])
	var rows: Array = []
	for mi in ship.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.is_visible_in_tree() or m.mesh == null:
			continue
		var ab := m.get_aabb()
		var l2 := Vector3.INF
		var h2 := -Vector3.INF
		for k in 8:
			var p := inv * (m.global_transform * ab.get_endpoint(k))
			l2 = l2.min(p)
			h2 = h2.max(p)
		rows.append([maxf(maxf(absf(l2.x), absf(h2.x)), maxf(absf(l2.y), absf(h2.y))), str(m.get_path()).get_file(), l2, h2])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	for r in rows.slice(0, 14):
		print("  %-40s min %s max %s" % [r[1], r[2], r[3]])
	quit(0)
