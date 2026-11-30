class_name NpcArmRelax
extends SkeletonModifier3D
## The ps2 rig's Idle and Talk clips hold the arms about 45 degrees out from the body. This lowers
## both upper arms toward the sides after the animation is applied (and after walk/sit posing).
## Each bend is about the skeleton's forward axis (Z) in the arm's parent frame, so bone rolls
## don't matter.

@export var angle: float = 0.62


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	for side in ["L", "R"]:
		var i := sk.find_bone("UpperArm." + side)
		if i < 0:
			continue
		var parent := sk.get_bone_parent(i)
		var axis := Vector3.FORWARD
		if parent >= 0:
			axis = (sk.get_bone_global_rest(parent).basis.inverse() * Vector3.BACK).normalized()
		# the left arm sits on +X: lowering it turns it one way about Z, the right arm the other
		var hand_x := sk.get_bone_global_rest(i).origin.x
		var a := -angle if hand_x > 0.0 else angle
		sk.set_bone_pose_rotation(i, Quaternion(axis, a) * sk.get_bone_pose_rotation(i))
