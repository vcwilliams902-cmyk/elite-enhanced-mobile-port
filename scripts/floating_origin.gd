class_name FloatingOrigin
extends Node

@export var max_distance_m: float = 3000.0
@export var tracked_ship_path: NodePath

var total_offset: Vector3 = Vector3.ZERO
var shift_count: int = 0


func _physics_process(_delta: float) -> void:
	var ship := get_node_or_null(tracked_ship_path) as Node3D
	if ship == null:
		return

	var pos := ship.global_position
	if pos.length() > max_distance_m:
		var shift := -pos
		total_offset += pos
		shift_count += 1
		var world_root := get_parent()
		for child in world_root.get_children():
			if child is Node3D:
				(child as Node3D).global_position += shift
