class_name SpaceShip
extends CharacterBody3D

@export var max_speed: float = 220.0
@export var accel: float = 160.0
@export var turn_speed: float = 1.6
@export var roll_speed: float = 2.0

@onready var cam: Camera3D = $ShipCamera


func _physics_process(delta: float) -> void:
	if not cam.current:
		return

	var pitch := Input.get_axis("ui_down", "ui_up")
	var yaw := Input.get_axis("ui_right", "ui_left")
	var roll := (1.0 if Input.is_key_pressed(KEY_E) else 0.0) - (1.0 if Input.is_key_pressed(KEY_Q) else 0.0)

	rotate_object_local(Vector3.RIGHT, pitch * turn_speed * delta)
	rotate_object_local(Vector3.UP, yaw * turn_speed * delta)
	rotate_object_local(Vector3.BACK, roll * roll_speed * delta)

	var fwd_input := (1.0 if Input.is_key_pressed(KEY_W) else 0.0) - (1.0 if Input.is_key_pressed(KEY_S) else 0.0)
	var strafe := (1.0 if Input.is_key_pressed(KEY_D) else 0.0) - (1.0 if Input.is_key_pressed(KEY_A) else 0.0)

	var fwd_dir := -global_transform.basis.z
	var right_dir := global_transform.basis.x
	var target_vel := (fwd_dir * fwd_input + right_dir * strafe * 0.5) * max_speed
	velocity = velocity.move_toward(target_vel, accel * delta)
	move_and_slide()
