extends SceneTree

const ShipHullMesher := preload("res://scripts/ship/ship_hull_mesher.gd")
const HeroShipBuilderRef := preload("res://scripts/hero_ship_builder.gd")

## Headless verification for ShipHullMesher across linnet.ship and beowulf.ship.
## Run: godot --headless --path . --script res://tests/ship_hull_mesher_test.gd

var failures := 0


func _initialize() -> void:
	_test_ship("res://ships/linnet.ship", 20.0)
	_test_ship("res://ships/beowulf.ship", 33.0)
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _test_ship(path: String, min_len_m: float) -> void:
	var res := ShipFile.load_path(path)
	_check("%s loads cleanly" % path, (res["errors"] as Array).is_empty() and (res["warnings"] as Array).is_empty(),
		"errors=%s warnings=%s" % [str(res["errors"]), str(res["warnings"])])
	var hull: Dictionary = res["hull"]
	var node := ShipHullMesher.build_ship_node(hull, {"include_interior": true, "add_boarding_ramp": true, "ramp_drop_m": 0.85})
	_check("%s builds non-null node" % path, node != null)
	if node == null:
		return

	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	_check("%s builds multiple mesh parts (%d)" % [path, meshes.size()], meshes.size() >= 4, str(meshes.size()))

	var hull_mi := node.get_node_or_null("FuselageMesh") as MeshInstance3D
	_check("%s has FuselageMesh" % path, hull_mi != null and hull_mi.mesh != null)
	if hull_mi != null and hull_mi.mesh != null:
		var tris := hull_mi.mesh.get_faces().size() / 3
		_check("%s fuselage has > 200 tris (%d)" % [path, tris], tris > 200, str(tris))

	var bounds: AABB = node.get_meta("bounds", AABB())
	_check("%s bounds length >= %.1fm (got %.2fm)" % [path, min_len_m, bounds.size.z], bounds.size.z >= min_len_m, str(bounds))
	var cockpit: Vector3 = node.get_meta("cockpit_pos", Vector3.ZERO)
	_check("%s cockpit toward bow (z=%.2f < 0)" % [path, cockpit.z], cockpit.z < 0.0 and bounds.has_point(cockpit), str(cockpit))
	_check("%s has AlcubierreWarpRing" % path, node.get_node_or_null("AlcubierreWarpRing") != null)
	var arc := node.find_child("Alcubierre_ArcStarboardTop", true, false) as Node3D
	_check("%s has folding ring arc Alcubierre_ArcStarboardTop" % path, arc != null)
	if arc != null:
		HeroShipBuilderRef.set_ring_fold(node, 1.0)
		_check("%s ring folds to -60 deg" % path, is_equal_approx(arc.rotation_degrees.y, -60.0), str(arc.rotation_degrees))
		HeroShipBuilderRef.set_ring_fold(node, 0.0)
		_check("%s ring unfolds to 0 deg" % path, is_equal_approx(arc.rotation_degrees.y, 0.0), str(arc.rotation_degrees))

	var interior := node.get_node_or_null("ShipInterior")
	_check("%s has ShipInterior" % path, interior != null)
	if interior != null:
		var imesh := interior.get_node_or_null("InteriorMesh") as MeshInstance3D
		_check("%s has InteriorMesh" % path, imesh != null and imesh.mesh != null and imesh.mesh.get_faces().size() > 60)
		var icol := interior.get_node_or_null("InteriorCollider")
		var shapes := icol.find_children("*", "CollisionShape3D", false, false) if icol != null else []
		_check("%s InteriorCollider has > 10 shapes (%d)" % [path, shapes.size()], shapes.size() > 10, str(shapes.size()))
		if path.contains("beowulf"):
			var shafts := interior.find_children("LadderShaft*", "Area3D", false, false)
			_check("%s has vertical LadderShaft Area3D (%d)" % [path, shafts.size()], shafts.size() >= 1, str(shafts.size()))
		_check("%s has walk_spawn & helm_pos metadata" % path, node.has_meta("walk_spawn") and node.has_meta("helm_pos") and node.has_meta("board_spawn") and node.has_meta("interior_bounds"))
	node.free()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
		print("FAIL: %s (%s)" % [label, detail])
	else:
		print("PASS: %s" % label)
