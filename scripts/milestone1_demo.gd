extends Node3D

const PALETTE_A := preload("res://resources/palette_station_a.tres")
const PALETTE_B := preload("res://resources/palette_station_b.tres")

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var ship_interior: ShipInterior = $ShipInterior
@onready var promenade: StationPromenade = $StationPromenade
@onready var player: PlayerController = $Player
@onready var hud_label: Label = $CanvasLayer/HudLabel

var on_promenade: bool = false
var use_palette_b: bool = false


func _ready() -> void:
	promenade.world_env = world_env
	promenade.apply_palette(PALETTE_A)
	player.cam.make_current()
	_move_player_to_ship()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return

	if event.keycode == KEY_TAB:
		on_promenade = not on_promenade
		if on_promenade:
			_move_player_to_promenade()
		else:
			_move_player_to_ship()
	elif event.keycode == KEY_G:
		ship_interior.set_thrust_gravity(not ship_interior.thrust_gravity_enabled)
	elif event.keycode == KEY_K:
		use_palette_b = not use_palette_b
		promenade.apply_palette(PALETTE_B if use_palette_b else PALETTE_A)
	elif event.keycode == KEY_F2:
		get_tree().change_scene_to_file("res://scenes/SpacePlayground.tscn")
	elif event.keycode == KEY_F3:
		GameState.spawn_in_promenade = true  # the promenade is a zone of SpacePlayground now
		get_tree().change_scene_to_file("res://scenes/SpacePlayground.tscn")


func _move_player_to_ship() -> void:
	var sp := ship_interior.get_node("SpawnPoint") as Marker3D
	player.global_position = sp.global_position
	player.velocity = Vector3.ZERO
	player.yaw = 0.0
	player.rotation.y = 0.0


func _move_player_to_promenade() -> void:
	var sp := promenade.get_node("SpawnPoint") as Marker3D
	player.global_position = sp.global_position
	player.velocity = Vector3.ZERO
	player.yaw = 0.0
	player.rotation.y = 0.0


func _process(_delta: float) -> void:
	var loc := "STATION PROMENADE (%s)" % promenade.palette.station_name if on_promenade else "5-FLOOR SHIP INTERIOR"
	var mode := player.get_movement_mode_label()
	hud_label.text = "%s | Mode: %s\nWASD Move | Click/Arrows Look | Space/C Climb or Float | G: Zero-G | Tab: Ship <-> Promenade | K: Palette | F2: Orbital Flight | F3: O'Neill Cylinder" % [loc, mode]
