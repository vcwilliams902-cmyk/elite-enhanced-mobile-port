class_name PlayerController
extends CharacterBody3D

@export var walk_speed: float = 5.5
@export var sprint_speed: float = 8.5
@export var jump_enabled: bool = false
@export var jump_velocity: float = 4.8
@export var zero_g_accel: float = 12.0
@export var zero_g_damping: float = 2.6
@export var ladder_speed: float = 4.6
@export var mouse_sensitivity: float = 0.0024
@export var key_look_speed: float = 2.0
@export var cylinder_gravity_enabled: bool = false
@export var cylinder_axis_origin: Vector3 = Vector3.ZERO
@export var custom_up_node: Node3D = null

var gravity_amount: float = 9.8
var zero_g_active: bool = false
var ladder_count: int = 0
var yaw: float = 0.0
var pitch: float = 0.0

@onready var head: Node3D = $Head
@onready var cam: Camera3D = $Head/Camera3D


func _ready() -> void:
	yaw = rotation.y
	floor_max_angle = deg_to_rad(56.0)
	add_to_group("door_opener")
	_add_contact_shadow()


func _add_contact_shadow() -> void:
	var sh := MeshInstance3D.new()
	sh.name = "PlayerBlobShadow"
	sh.mesh = GlowHaloLib.make_xz_quad_mesh()
	var mat := ShaderMaterial.new()
	mat.shader = GlowHaloLib.BLOB_SHADER
	mat.set_shader_parameter("base_opacity", 0.65)
	sh.material_override = mat
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sh.position = Vector3(0.0, 0.04, 0.0)
	sh.scale = Vector3(1.10, 1.0, 1.10)
	add_child(sh)


func _unhandled_input(event: InputEvent) -> void:
	if not cam.current:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * mouse_sensitivity
		pitch = clampf(pitch - event.relative.y * mouse_sensitivity, -1.42, 1.42)
		_apply_orientation()


func _apply_orientation() -> void:
	if custom_up_node != null and is_instance_valid(custom_up_node):
		var up_dir := _get_up_dir()
		var ref_fwd := -custom_up_node.global_transform.basis.z
		ref_fwd -= up_dir * ref_fwd.dot(up_dir)
		if ref_fwd.length_squared() < 0.0001:
			ref_fwd = Vector3.FORWARD
		else:
			ref_fwd = ref_fwd.normalized()
		var ref_right := ref_fwd.cross(up_dir).normalized()
		var base_basis := Basis(ref_right, up_dir, -ref_fwd)
		global_transform.basis = base_basis.rotated(up_dir, yaw)
	elif cylinder_gravity_enabled:
		var up_dir := _get_up_dir()
		var ref_fwd := Vector3.FORWARD
		var ref_right := ref_fwd.cross(up_dir).normalized()
		var base_basis := Basis(ref_right, up_dir, -ref_fwd)
		global_transform.basis = base_basis.rotated(up_dir, yaw)
	else:
		rotation.y = yaw
	head.rotation.x = pitch


func _get_up_dir() -> Vector3:
	if custom_up_node != null and is_instance_valid(custom_up_node):
		return custom_up_node.global_transform.basis.y.normalized()
	if not cylinder_gravity_enabled:
		return Vector3.UP
	var radial := Vector3(cylinder_axis_origin.x - global_position.x, cylinder_axis_origin.y - global_position.y, 0.0)
	if radial.length_squared() < 0.0001:
		return Vector3.UP
	return radial.normalized()


func _physics_process(delta: float) -> void:
	if not cam.current:
		return

	# Arrow key look fallback for quick testing without mouse capture
	var key_yaw := (1.0 if Input.is_key_pressed(KEY_LEFT) else 0.0) - (1.0 if Input.is_key_pressed(KEY_RIGHT) else 0.0)
	var key_pitch := (1.0 if Input.is_key_pressed(KEY_UP) else 0.0) - (1.0 if Input.is_key_pressed(KEY_DOWN) else 0.0)
	if key_yaw != 0.0 or key_pitch != 0.0:
		yaw += key_yaw * key_look_speed * delta
		pitch = clampf(pitch + key_pitch * key_look_speed * delta, -1.42, 1.42)
	_apply_orientation()

	var up_dir := _get_up_dir()
	up_direction = up_dir

	var fwd_in := (1.0 if Input.is_key_pressed(KEY_W) else 0.0) - (1.0 if Input.is_key_pressed(KEY_S) else 0.0)
	var side_in := (1.0 if Input.is_key_pressed(KEY_D) else 0.0) - (1.0 if Input.is_key_pressed(KEY_A) else 0.0)
	var up_in := (1.0 if Input.is_key_pressed(KEY_SPACE) else 0.0) - (1.0 if (Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_CTRL)) else 0.0)

	if zero_g_active:
		var wish_dir := (-head.global_transform.basis.z * fwd_in + head.global_transform.basis.x * side_in + up_dir * up_in)
		if wish_dir.length_squared() > 0.001:
			wish_dir = wish_dir.normalized()
		velocity += wish_dir * zero_g_accel * delta
		velocity = velocity.lerp(Vector3.ZERO, clampf(zero_g_damping * delta, 0.0, 1.0))
	elif ladder_count > 0:
		var basis := global_transform.basis
		var horiz := (-basis.z * fwd_in + basis.x * side_in)
		horiz -= up_dir * horiz.dot(up_dir)
		if horiz.length_squared() > 0.001:
			horiz = horiz.normalized()
		var climb := up_in
		if climb == 0.0 and fwd_in != 0.0 and absf(pitch) > 0.65:
			climb = fwd_in * signf(pitch)
		var step_assist := 0.65 if (climb == 0.0 and horiz.length_squared() > 0.01) else 0.0
		velocity = horiz * (walk_speed * 0.65) + up_dir * (climb * ladder_speed + step_assist)
	else:
		var speed := sprint_speed if Input.is_key_pressed(KEY_SHIFT) else walk_speed
		var basis := global_transform.basis
		var wish := (-basis.z * fwd_in + basis.x * side_in)
		wish -= up_dir * wish.dot(up_dir)
		if wish.length_squared() > 0.001:
			wish = wish.normalized()
		var v_up := velocity.dot(up_dir)
		if is_on_floor():
			if jump_enabled and Input.is_key_pressed(KEY_SPACE):
				v_up = jump_velocity
			else:
				v_up = 0.0
		else:
			v_up -= gravity_amount * delta
		velocity = wish * speed + up_dir * v_up

	var pre_pos := global_position
	var was_on_floor := is_on_floor()
	move_and_slide()

	# Smooth auto-step-up (up to 0.28 m) when walking into low lips, curbs, or ramp edges.
	if not zero_g_active and ladder_count == 0 and was_on_floor and is_on_wall():
		var horiz_wish := (-global_transform.basis.z * fwd_in + global_transform.basis.x * side_in)
		horiz_wish -= up_dir * horiz_wish.dot(up_dir)
		if horiz_wish.length_squared() > 0.01:
			var step_dir := horiz_wish.normalized()
			var step_h := 0.28
			var step_fwd := step_dir * maxf(0.18, walk_speed * delta * 1.5)
			var xf := global_transform
			if not test_move(xf, up_dir * step_h):
				xf.origin += up_dir * step_h
				if not test_move(xf, step_fwd):
					xf.origin += step_fwd
					var down := KinematicCollision3D.new()
					if test_move(xf, -up_dir * (step_h + 0.06), down):
						global_position = xf.origin + down.get_travel()
					else:
						global_position = pre_pos
						move_and_slide()


func set_zero_g(enabled: bool) -> void:
	zero_g_active = enabled


func enter_ladder() -> void:
	ladder_count += 1


func exit_ladder() -> void:
	ladder_count = maxi(0, ladder_count - 1)


func get_movement_mode_label() -> String:
	if zero_g_active:
		return "ZERO-G FLOAT (Engines Cut)"
	if ladder_count > 0:
		return "LADDER SHAFT"
	return "THRUST GRAVITY (1.0 G)"
