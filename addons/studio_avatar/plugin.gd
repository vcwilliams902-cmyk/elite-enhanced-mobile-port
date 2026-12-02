@tool
extends EditorPlugin


func _enter_tree() -> void:
	add_custom_type("StudioAvatar", "Node3D", preload("studio_avatar.gd"), null)


func _exit_tree() -> void:
	remove_custom_type("StudioAvatar")
