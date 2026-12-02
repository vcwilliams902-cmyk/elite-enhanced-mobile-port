class_name NpcArmRelax
extends SkeletonModifier3D
## The ps2 rig's Idle and Talk clips hold the arms about 45 degrees out from the body. This lowers
## both upper arms toward the sides after the animation is applied (and after walk/sit posing),
## and applies the PSO-proportioned head scale so head, hair, hats, and eyewear scale together.

@export var angle: float = 0.62
@export var relax_arms: bool = true
@export var head_scale: float = 1.18


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var hi := sk.find_bone("Head")
	if hi >= 0 and not is_equal_approx(head_scale, 1.0):
		sk.set_bone_pose_scale(hi, Vector3.ONE * head_scale)
	if not relax_arms:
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
