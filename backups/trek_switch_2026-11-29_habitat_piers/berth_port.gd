class_name BerthPort
extends Node

## On foot around a docked ship (2026-11-29): the gantry at the foot of the stern ramp, berth A-1's terminal deck and
## the JET ORBITAL platforms at both ends of the transit. SpacePlayground owns the zones; this node only adds the
## berth-ring prompts (board the ship, ride to the promenade, ride back) and runs the ride.
##
## Walking here uses the promenade zone as it is: the walker has cylinder gravity round the station axis, and the berth
## piers are static bodies in the drum (StationBerths), so "down" is away from the axis, as on the promenade.

signal board_requested
signal ride_started(to_promenade: bool)
signal ride_finished(to_promenade: bool)

const NEAR_RAMP_M := 5.0
const NEAR_PLATFORM_M := 6.0
const SEEN_KEY := "transit_seen"

var drum: Node3D
var walker: PlayerController
var habitat: ONeillStation
var markers: Dictionary = {}
var berth_id := "A-1"
var light_override := -1.0     # read by SpacePlayground: >= 0 forces the habitat-light blend while on foot / riding
var ground := Callable()       # land height over the floor at (u, z), for the train's clearance
var _ride: StationTransit
var _layer: CanvasLayer
var _label: Label
var _near := ""
var _active := false
var _seen := false


func setup(p_drum: Node3D, p_walker: PlayerController, p_habitat: ONeillStation, p_markers: Dictionary, p_ground: Callable = Callable()) -> void:
	ground = p_ground
	drum = p_drum
	walker = p_walker
	habitat = p_habitat
	markers = p_markers
	_layer = CanvasLayer.new()
	_layer.layer = 40
	add_child(_layer)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.40))
	_label.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.10))
	_label.add_theme_constant_override("outline_size", 8)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.anchor_left = 0.0
	_label.anchor_right = 1.0
	_label.anchor_top = 0.78
	_label.anchor_bottom = 0.78
	_label.visible = false
	_layer.add_child(_label)


## Whether the walker is on foot in the station (the promenade zone), which is when these prompts apply.
func set_active(active: bool) -> void:
	_active = active
	if not active:
		_label.visible = false


func is_riding() -> bool:
	return _ride != null


## World positions ---------------------------------------------------------------------------------------------
func _world(local: Vector3) -> Vector3:
	return drum.global_transform * local


func ramp_foot_world() -> Vector3:
	return _world(StationBerths.ramp_foot(StationBerths.berth(berth_id)))


func platform_world() -> Vector3:
	return _world(StationBerths.transit_platform())


func promenade_platform_world() -> Vector3:
	if habitat == null or habitat.rail_hook.is_empty():
		return habitat.get_promenade_spawn_transform().origin if habitat != null else Vector3.ZERO
	var xf: Transform3D = habitat.hull_pivot.global_transform * (habitat.rail_hook["xform"] as Transform3D)
	return xf.origin


## Put the walker down standing at a floor point (feet there), facing down the station axis toward the habitat.
func put_walker_at(world: Vector3, yaw: float = 0.0) -> void:
	var up := walker._get_up_dir() if walker.cylinder_gravity_enabled else Vector3.UP
	walker.global_position = world + up * 0.35
	walker.velocity = Vector3.ZERO
	walker.yaw = yaw
	walker.pitch = 0.0
	walker._apply_orientation()


func put_walker_at_ramp() -> void:
	put_walker_at(ramp_foot_world())
	light_override = -1.0


## Prompts and keys ---------------------------------------------------------------------------------------------
func _process(_delta: float) -> void:
	if _ride != null:
		light_override = 1.0  # the whole ride is inside the habitat
		_label.visible = _seen
		_label.text = StationTransit.SKIP_HINT if _seen else ""
		return
	if not _active or walker == null or not walker.visible:
		_near = ""
		_label.visible = false
		return
	var wp := walker.global_position
	# On foot in the habitat (far from the axis) the habitat lights the scene, whatever the ship's region
	light_override = -1.0  # berths and promenade are both in the habitat: its own light applies
	_near = ""
	if wp.distance_to(ramp_foot_world()) < NEAR_RAMP_M:
		_near = "board"
	elif wp.distance_to(platform_world()) < NEAR_PLATFORM_M:
		_near = "ride_in"
	elif wp.distance_to(promenade_platform_world()) < NEAR_PLATFORM_M:
		_near = "ride_out"
	_label.visible = _near != ""
	match _near:
		"board":
			_label.text = "[E] WALK UP THE STERN RAMP // BERTH %s" % berth_id
		"ride_in":
			_label.text = "[E] JET ORBITAL TO PROMENADE BAY"
		"ride_out":
			_label.text = "[E] JET ORBITAL TO THE BERTH RING"


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if _ride != null:
		if event.keycode == KEY_SPACE:
			_ride.skip()
			get_viewport().set_input_as_handled()
		return
	if not _active or _near == "":
		return
	if event.keycode != KEY_E:
		return
	get_viewport().set_input_as_handled()
	match _near:
		"board":
			board_requested.emit()
		"ride_in":
			start_ride(true)
		"ride_out":
			start_ride(false)


## The ride ------------------------------------------------------------------------------------------------------
func start_ride(to_promenade: bool) -> void:
	if _ride != null:
		return
	var inv := drum.global_transform.affine_inverse()
	var a := inv * platform_world()
	var b := inv * promenade_platform_world()
	_ride = StationTransit.new()
	_ride.name = "JetOrbitalRide"
	drum.add_child(_ride)
	_ride.setup(a, b, to_promenade, _seen, ground)
	_ride.finished.connect(_on_ride_finished)
	walker.set_physics_process(false)
	walker.visible = false
	_label.visible = false
	_ride.start()
	ride_started.emit(to_promenade)


func _on_ride_finished(to_promenade: bool) -> void:
	_seen = true
	var ride := _ride
	_ride = null
	walker.visible = true
	walker.set_physics_process(true)
	walker.cam.make_current()
	if to_promenade:
		put_walker_at(promenade_platform_world())
		light_override = 1.0
	else:
		put_walker_at(platform_world())
		light_override = -1.0
	if ride != null:
		ride.queue_free()
	ride_finished.emit(to_promenade)
