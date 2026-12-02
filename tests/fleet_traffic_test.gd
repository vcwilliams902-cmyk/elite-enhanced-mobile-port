extends SceneTree

## Verifies that all 27 polished Hero v3 modular ship hulls, cores, drives, and attachments
## load cleanly via ShipCreatorCatalog, that SpacePlayground spawns the modular fleet as
## orbital traffic around Pacifica Station, and that ShipArchetypes human/raptor ships build.

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		printerr("FAIL: ", msg)
	else:
		print("PASS: ", msg)


func _count_meshes(node: Node) -> int:
	var n := 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		n += 1
	for ch in node.get_children():
		n += _count_meshes(ch)
	return n


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# 1. Verify all 27 hulls build cleanly with valid meshes
	_check(ShipCreatorCatalog.HULLS.size() == 27, "ShipCreatorCatalog has 27 hulls (got %d)" % ShipCreatorCatalog.HULLS.size())
	var bad_hulls: Array[String] = []
	for h: Dictionary in ShipCreatorCatalog.HULLS:
		var hid := String(h["id"])
		var liv := "coalition"
		match String(h.get("family", "coalition")):
			"seabird":
				liv = "syndicate"
			"raptor":
				liv = "raptor"
		var ship_node := ShipCreatorCatalog.build_ship_node({
			"hull": hid,
			"core": "standard",
			"drive": "twin_swept",
			"livery": liv,
		})
		if ship_node == null or _count_meshes(ship_node) < 2:
			bad_hulls.append(hid)
		if ship_node != null:
			ship_node.free()
	_check(bad_hulls.is_empty(), "All 27 modular hulls instantiate with meshes (bad: %s)" % str(bad_hulls))

	# 2. Verify all 4 drives & 4 cores
	for d: Dictionary in ShipCreatorCatalog.DRIVES:
		var did := String(d["id"])
		var n := ShipCreatorCatalog.build_ship_node({"hull": "wedge", "core": "standard", "drive": did, "livery": "coalition"})
		_check(n != null and _count_meshes(n) >= 2, "Drive '%s' builds cleanly" % did)
		if n != null:
			HeroShipBuilder.set_ring_fold(n, 0.0)
			HeroShipBuilder.set_ring_fold(n, 1.0)
			n.free()

	for c: Dictionary in ShipCreatorCatalog.CORES:
		var cid := String(c["id"])
		var n := ShipCreatorCatalog.build_ship_node({"hull": "corellian_trader", "core": cid, "drive": "triple_heavy", "livery": "syndicate"})
		_check(n != null and _count_meshes(n) >= 2, "Core '%s' builds cleanly" % cid)
		if n != null:
			n.free()

	# 3. Verify ShipArchetypes human/raptor modular ships
	for aid: String in ShipArchetypes.HUMAN_IDS:
		var def := ShipArchetypes.get_def(aid)
		_check(def.has("ship_config"), "ShipArchetypes '%s' has modular ship_config" % aid)
		var cfg: Dictionary = def.get("ship_config", {})
		var n := ShipCreatorCatalog.build_ship_node(cfg)
		_check(n != null and _count_meshes(n) >= 2, "ShipArchetypes '%s' modular ship builds" % aid)
		if n != null:
			n.free()

	# 4. Verify SpacePlayground orbital traffic around Pacifica Station
	var pg_scene := load("res://scenes/SpacePlayground.tscn") as PackedScene
	_check(pg_scene != null, "SpacePlayground.tscn loads")
	if pg_scene != null:
		var pg := pg_scene.instantiate()
		root.add_child(pg)
		await process_frame
		await process_frame
		var traffic: Array = pg.get("_traffic_ships")
		_check(traffic.size() >= 12, "SpacePlayground spawned %d orbital traffic ships" % traffic.size())
		var families := {}
		var valid_models := 0
		for tr in traffic:
			var sn := tr.get("ship_node", null) as Node3D
			if sn != null and _count_meshes(sn) >= 2:
				valid_models += 1
			families[String(tr.get("family", ""))] = true
		_check(valid_models == traffic.size(), "All %d/%d traffic ships have valid modular meshes" % [valid_models, traffic.size()])
		_check(families.has("coalition") and families.has("seabird") and families.has("raptor"),
			"Orbital traffic spans all 3 families (got %s)" % str(families.keys()))
		var min_s := 999.0
		var max_s := 0.0
		for tr in traffic:
			var sc := float(tr.get("scale", 0.0))
			min_s = minf(min_s, sc)
			max_s = maxf(max_s, sc)
		_check(min_s <= 1.60 and max_s >= 18.0,
			"Traffic class scaling spans Space Shuttle (%.2fx) to Enterprise-D Battleship (%.2fx)" % [min_s, max_s])
		# Step one more frame to exercise strobe/plume animation
		await process_frame
		pg.queue_free()
		await process_frame

	if _fails == 0:
		print("ALL FLEET TRAFFIC TESTS PASSED")
	else:
		printerr("%d TEST(S) FAILED" % _fails)
	quit(0 if _fails == 0 else 1)
