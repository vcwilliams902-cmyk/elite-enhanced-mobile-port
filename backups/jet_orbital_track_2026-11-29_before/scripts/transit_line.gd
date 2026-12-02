class_name TransitLine
extends Node

## JET ORBITAL line (2026-11-29): a walk-on densha between the docking hall station (beside pad A-1) and the
## promenade's train platform, about 30 s, with no fades.
##
## Two real cars (TransitCar) stand at the two stations with their doors open. Walk aboard and, after a moment (or
## press E), the chime plays and the doors close. Behind the closed doors the rider is moved, at the same spot in the
## cabin, into an identical copy of the car parked far from the station; that copy's windows show the outside from a
## camera that runs the real route (StationTransit._route) with the rider's eye, so the station, the funnel and the
## land go by while you walk about. At the far end the doors open and the rider is moved back, again at the same spot,
## into the real car standing at that platform, and walks off. The departed car reappears once the trip is over.

signal ride_started(to_promenade: bool)
signal ride_finished(to_promenade: bool)

const RIDE_S := 30.0
const DWELL_S := 3.0             # inside a parked car this long and it leaves (E leaves at once)
const ZONE_POS := Vector3(0.0, -3000.0, 0.0)
const CAR_LAYER := 1 << 14       # render layer of the running copy, hidden from its own window camera
const HALL_GAP := 0.2            # platform edge to car side
const StationRail := preload("res://scripts/station_rail.gd")

var drum: Node3D
var walker: PlayerController
var habitat: ONeillStation
var live_env: Environment
var ground := Callable()
var light_override := -1.0       # read by SpacePlayground, like BerthPort's
var hall_car: TransitCar
var prom_car: TransitCar
var zone_car: TransitCar
var _viewport: SubViewport
var _cam: Camera3D
var _portal: ShaderMaterial
var _curve := Curve3D.new()
var _len := 0.0
var _t := 0.0
var _state := "idle"             # idle | closing | riding | opening
var _to_promenade := true
var _inside_t := 0.0
var _seen := false
var _layer: CanvasLayer
var _label: Label
var _active := false


func setup(p_drum: Node3D, p_walker: PlayerController, p_habitat: ONeillStation, p_env: Environment, p_ground: Callable, host: Node) -> void:
	drum = p_drum
	walker = p_walker
	habitat = p_habitat
	live_env = p_env
	ground = p_ground
	process_priority = 900  # after the walker moves, before the windows draw

	# Docking hall station: the car stands beside the platform on A-1's apron, front toward the habitat (-Z)
	hall_car = TransitCar.make(Color(0.10, 0.62, 0.36))
	hall_car.name = "JetOrbitalCar_Hall"
	drum.add_child(hall_car)
	var p := StationBerths.transit_platform()
	var d := Vector3(p.x, p.y, 0.0).normalized()
	var t := Vector3(-d.y, d.x, 0.0)
	hall_car.transform = Transform3D(Basis(t, -d, Vector3.BACK), d * StationBerths.HALL_R + t * (4.5 + HALL_GAP + TransitCar.HALF_W) + Vector3(0.0, 0.0, p.z))
	hall_car.set_route_text("FOR PROMENADE BAY")
	hall_car.set_doors(true, true)

	# Promenade station: the car takes the local shuttle's place at the promenade platform, front to the buffers
	var rail := habitat.find_child("StationRail", true, false) if habitat != null else null
	prom_car = TransitCar.make(Color(0.10, 0.62, 0.36))
	prom_car.name = "JetOrbitalCar_Promenade"
	if rail != null:
		for c in rail.get("_cars"):
			(c as Node3D).visible = false
		rail.set_process(false)
		var centre: float = StationRail.STOP_GAP + TransitCar.LEN * 0.5
		var p0: Vector3 = rail.call("_sample", centre - 3.2)
		var p1: Vector3 = rail.call("_sample", centre + 3.2)
		var fr: Transform3D = StationRail._frame((p0 + p1) * 0.5, (p1 - p0).normalized())
		var b: Basis = StationRail._basis(fr)
		rail.add_child(prom_car)
		prom_car.transform = Transform3D(b, fr.origin + b.y * float(StationRail.PLAT_TOP))
	else:
		push_warning("JET ORBITAL: no StationRail at the promenade; the promenade car stands at the spawn")
		habitat.add_child(prom_car)
		prom_car.global_transform = habitat.get_promenade_spawn_transform()
	prom_car.set_route_text("FOR DOCKING HALL")
	prom_car.set_doors(true, true)

	# The running copy, far below everything, and its windows' camera
	var zone := Node3D.new()
	zone.name = "TransitZone"
	host.add_child(zone)
	zone.global_position = ZONE_POS
	zone_car = TransitCar.make(Color(0.10, 0.62, 0.36))
	zone_car.name = "JetOrbitalCar_Running"
	zone.add_child(zone_car)
	zone_car.set_render_layer(CAR_LAYER)
	zone_car.visible = false
	_viewport = SubViewport.new()
	_viewport.name = "TransitWindowView"
	_viewport.use_hdr_2d = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = Vector2i(64, 64)
	add_child(_viewport)
	_cam = Camera3D.new()
	_cam.near = 0.3
	_cam.far = 30000.0
	_cam.environment = live_env
	_cam.cull_mask = ((1 << 20) - 1) & ~CAR_LAYER & ~ShipWindows.ROOM_LAYER
	_viewport.add_child(_cam)
	_cam.current = true
	_portal = ShaderMaterial.new()
	_portal.shader = preload("res://shaders/ship_window_portal.gdshader")
	_portal.set_shader_parameter("outside_tex", _viewport.get_texture())
	_portal.set_shader_parameter("outside_on", 1.0)
	_portal.set_shader_parameter("glass_tint", Color(0.55, 0.75, 0.88))
	zone_car.set_window_material(_portal)

	_layer = CanvasLayer.new()
	_layer.layer = 41
	add_child(_layer)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(1.0, 0.70, 0.20))
	_label.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.10))
	_label.add_theme_constant_override("outline_size", 8)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.anchor_right = 1.0
	_label.anchor_top = 0.84
	_label.anchor_bottom = 0.84
	_label.visible = false
	_layer.add_child(_label)


## On foot in the station (the promenade zone) is when the cars can be boarded.
func set_active(active: bool) -> void:
	_active = active
	if not active and _state == "idle":
		_label.visible = false


func is_riding() -> bool:
	return _state != "idle"


func progress() -> float:
	return clampf(_t / RIDE_S, 0.0, 1.0)


func depart_now(to_promenade: bool) -> void:
	if _state != "idle":
		return
	_to_promenade = to_promenade
	var car := hall_car if to_promenade else prom_car
	car.set_doors(false)
	_state = "closing"
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null:
		sfx.call("play", "chime", -6.0)


func skip() -> void:
	if _state == "riding" and _seen:
		_t = RIDE_S


func _process(delta: float) -> void:
	match _state:
		"idle":
			_idle(delta)
		"closing":
			var car := hall_car if _to_promenade else prom_car
			_label.visible = true
			_label.text = "DOORS CLOSING  //  JET ORBITAL"
			if car.doors_open_fraction() <= 0.001:
				_begin_ride(car)
		"riding":
			_t = minf(RIDE_S, _t + delta)
			_label.visible = _seen
			_label.text = "JET ORBITAL  //  [SPACE] SKIP"
			_place_view()
			if _t >= RIDE_S:
				zone_car.set_doors(true)
				_state = "opening"
		"opening":
			_place_view()
			if zone_car.doors_open_fraction() >= 0.999:
				_end_ride()


func _idle(delta: float) -> void:
	if not _active or walker == null or not walker.visible:
		_label.visible = false
		_inside_t = 0.0
		return
	var in_hall := hall_car.visible and hall_car.contains(walker.global_position)
	var in_prom := prom_car.visible and prom_car.contains(walker.global_position)
	if in_hall or in_prom:
		_inside_t += delta
		_label.visible = true
		_label.text = "JET ORBITAL TO %s  //  DEPARTS IN %d  [E] GO NOW" % ["PROMENADE BAY" if in_hall else "THE DOCKING HALL", ceili(maxf(0.0, DWELL_S - _inside_t))]
		if _inside_t >= DWELL_S:
			depart_now(in_hall)
	else:
		_inside_t = 0.0
		_label.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if _state == "riding" and event.keycode == KEY_SPACE:
		skip()
		get_viewport().set_input_as_handled()
	elif _state == "idle" and _inside_t > 0.0 and event.keycode == KEY_E:
		depart_now(hall_car.contains(walker.global_position))
		get_viewport().set_input_as_handled()


## The ride ----------------------------------------------------------------------------------------------------
func _begin_ride(from_car: TransitCar) -> void:
	# Route in drum-local coordinates, from the hall car to the promenade car, arriving front-first into the buffers
	var inv := drum.global_transform.affine_inverse()
	var a := inv * hall_car.global_position
	var b_xf := inv * prom_car.global_transform
	var b := b_xf.origin
	var pts := StationTransit._route(a, b, ground)
	pts.resize(pts.size() - 3)
	var b_back := b_xf.basis.z.normalized()   # the promenade car's rear: the side the line comes in from
	var b_up := b_xf.basis.y.normalized()
	pts.append(b + b_back * 160.0 + b_up * 30.0)
	pts.append(b + b_back * 50.0 + b_up * 2.0)
	pts.append(b + b_back * 12.0)
	pts.append(b)
	if not _to_promenade:
		pts.reverse()
	_curve.clear_points()
	_curve.bake_interval = 2.0
	for i in pts.size():
		var p: Vector3 = pts[i]
		var tan := (pts[mini(pts.size() - 1, i + 1)] - pts[maxi(0, i - 1)]) * 0.2
		_curve.add_point(p, -tan, tan)
	_len = _curve.get_baked_length()
	_t = 0.0
	# Into the running copy, at the same place in the cabin
	zone_car.set_doors(false, true)
	zone_car.set_route_text(from_car.route_text)
	zone_car.visible = true
	_move_walker(from_car, zone_car, false)
	from_car.visible = false
	_place_view()  # before the first draw, so the windows never show a stale frame
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	light_override = 1.0
	_state = "riding"
	ride_started.emit(_to_promenade)


## The car's pose along the route: eased at both platforms, front along the line (rear first coming back).
func _car_pose() -> Transform3D:
	var u := _t / RIDE_S
	var s := clampf(u * 0.82 + smoothstep(0.0, 1.0, u) * 0.18, 0.0, 1.0)
	var off := s * _len
	var p := _curve.sample_baked(off, true)
	var ahead := _curve.sample_baked(minf(_len, off + 8.0), true)
	var behind := _curve.sample_baked(maxf(0.0, off - 8.0), true)
	var fwd := (ahead - behind)
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized() * (1.0 if _to_promenade else -1.0)
	var up := StationTransit._up_at(p)
	if absf(fwd.dot(up)) > 0.97:
		up = fwd.cross(Vector3.RIGHT).normalized()
	var basis := Basis.looking_at(fwd, up)
	return drum.global_transform * Transform3D(basis, p)


func _place_view() -> void:
	var main := get_viewport()
	var want := Vector2i((Vector2(get_tree().root.size) * main.scaling_3d_scale).round()).max(Vector2i(16, 16))
	if _viewport.size != want:
		_viewport.size = want
	_cam.fov = walker.cam.fov
	var pose := _car_pose()
	# End poses match the parked cars exactly, so the swap back is invisible
	if _t >= RIDE_S:
		pose = (prom_car if _to_promenade else hall_car).global_transform
	_cam.global_transform = pose * (zone_car.global_transform.affine_inverse() * walker.cam.global_transform)


func _end_ride() -> void:
	var dest := prom_car if _to_promenade else hall_car
	dest.visible = true
	dest.set_doors(true, true)
	_move_walker(zone_car, dest, true)
	zone_car.visible = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	hall_car.visible = true
	prom_car.visible = true
	hall_car.set_doors(true, true)
	prom_car.set_doors(true, true)
	_seen = true
	_state = "idle"
	_inside_t = -6.0  # give the rider time to walk off before the car would leave again
	light_override = 1.0 if _to_promenade else -1.0
	_label.visible = false
	ride_finished.emit(_to_promenade)


## Move the walker from one car to the other at the same place and heading in the cabin.
func _move_walker(from_car: TransitCar, to_car: TransitCar, cylinder: bool) -> void:
	var rel := from_car.global_transform.affine_inverse() * walker.global_transform
	var fwd_local := rel.basis * Vector3.FORWARD
	walker.cylinder_gravity_enabled = cylinder
	walker.custom_up_node = null
	walker.velocity = Vector3.ZERO
	walker.global_position = to_car.global_transform * rel.origin
	var fwd_world := (to_car.global_transform.basis * fwd_local).normalized()
	if cylinder:
		var up: Vector3 = walker._get_up_dir()
		var f := (fwd_world - up * fwd_world.dot(up)).normalized()
		walker.yaw = atan2(Vector3.FORWARD.cross(f).dot(up), Vector3.FORWARD.dot(f))
	else:
		walker.yaw = atan2(-fwd_world.x, -fwd_world.z)
	walker._apply_orientation()
