extends SceneTree

## Measures the station's world bounds in the playground, for choosing the Earth altitude.
## Run: godot --headless --path <project> --script res://tests/station_extent_probe.gd

func _initialize() -> void:
	var scene := load("res://scenes/SpacePlayground.tscn") as PackedScene
	var root := scene.instantiate()
	get_root().add_child(root)
	# Let the playground finish _ready and place its nodes.
	for i in 3:
		await process_frame
	var station := root.get_node("SectorRoot/OrbitalStationExterior") as Node3D
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in _meshes(station):
		var g := (root.get_node("SectorRoot") as Node3D).global_transform.affine_inverse() * (mi.global_transform * mi.get_aabb())
		if first:
			box = g
			first = false
		else:
			box = box.merge(g)
	print("station sector AABB: pos=%s size=%s centre=%s" % [box.position, box.size, box.get_center()])
	print("sector_root.position = %s" % (root.get_node("SectorRoot") as Node3D).position)
	print("lowest y: %.1f m, highest y: %.1f m" % [box.position.y, box.position.y + box.size.y])
	quit(0)


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_meshes(c))
	return out
