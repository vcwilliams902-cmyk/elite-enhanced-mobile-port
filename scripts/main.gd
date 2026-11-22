extends Node3D

@onready var station: ONeillStation = $ONeillStation
@onready var ship: SpaceShip = $SpaceShip
@onready var player: PromenadePlayer = $PromenadePlayer
@onready var hud_label: Label = $CanvasLayer/HudLabel

var walking := false


func _ready() -> void:
	player.station = station
	ship.cam.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_P:
		walking = not walking
		if walking:
			player.cam.make_current()
		else:
			ship.cam.make_current()


func _process(_delta: float) -> void:
	var dist := ship.global_position.distance_to(station.global_position)
	if walking:
		hud_label.text = "PROMENADE (WASD Walk | Arrows Look | P: Undock to Ship)"
	else:
		hud_label.text = "BABYLON-3 O'NEILL | %.0f m | W/S Throttle | A/D Strafe | Arrows Pitch/Yaw | Q/E Roll | P: Walk Promenade" % dist
