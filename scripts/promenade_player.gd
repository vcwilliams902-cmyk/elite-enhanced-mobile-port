class_name PromenadePlayer
extends Node3D

@export var walk_speed: float = 12.0
@export var look_speed: float = 1.8

@onready var cam: Camera3D = $PromenadeCamera
var station: ONeillStation
var prom_u: float = InteriorGen.PROM_U_CENTER
var prom_z: float = InteriorGen.PROM_Z_CENTER + 0.25
var yaw: float = 0.0
var pitch: float = 0.10


func _physics_process(delta: float) -> void:
	if not cam.current or station == null:
		return

	if Input.is_key_pressed(KEY_LEFT):
		yaw += look_speed * delta
	if Input.is_key_pressed(KEY_RIGHT):
		yaw -= look_speed * delta
	if Input.is_key_pressed(KEY_UP):
		pitch = minf(pitch + look_speed * delta, 1.35)
	if Input.is_key_pressed(KEY_DOWN):
		pitch = maxf(pitch - look_speed * delta, -1.1)

	var fwd_in := (1.0 if Input.is_key_pressed(KEY_W) else 0.0) - (1.0 if Input.is_key_pressed(KEY_S) else 0.0)
	var side_in := (1.0 if Input.is_key_pressed(KEY_D) else 0.0) - (1.0 if Input.is_key_pressed(KEY_A) else 0.0)
	var sy := sin(yaw)
	var cy := cos(yaw)

	prom_z += (cy * fwd_in - sy * side_in) * (walk_speed * delta / station.station_scale)
	prom_u += (sy * fwd_in + cy * side_in) * (walk_speed * delta / (34.0 * station.station_scale))

	var pose := station.promenade_world_pose(prom_u, prom_z, 1.7)
	prom_u = pose["u"]
	prom_z = pose["z"]

	var eye: Vector3 = pose["pos"]
	var up_dir: Vector3 = pose["up"]
	var right_dir: Vector3 = pose["right"]
	var fwd_z: Vector3 = pose["fwd_z"]

	var horiz := (fwd_z * cy + right_dir * sy).normalized()
	var look_dir := (horiz * cos(pitch) + up_dir * sin(pitch)).normalized()
	cam.global_position = eye
	cam.look_at(eye + look_dir * 20.0, up_dir)
