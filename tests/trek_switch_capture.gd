extends SceneTree

## Brief screenshot window for the 2026-11-29 Trek switch: docking hall, the JET ORBITAL densha and the promenade.
## Not a pass or fail test.
## Run in a window: godot --path <project> --resolution 1280x720 --script res://tests/trek_switch_capture.gd -- <folder>

var pg: Node
var out_dir := "user://"
var frame := 0
var step := 0
var wait := 0
var cam: Camera3D
var chase: Camera3D
var ride_i := 0
var ride_wait := 0
## Shots during the ride to the promenade, by ride time: [t, name, chase-camera offset in the car's frame or null for
## the view out of the window]. The car frame is x right, y up, -z forward.
var ride_shots := [
	[5.6, "train_ride_tunnel", null],
	[10.0, "train_ride_funnel", null],
	[11.4, "train_on_track_funnel", [Vector3(38.0, 30.0, 95.0), Vector3(0.0, -4.0, -20.0)]],
	[18.6, "train_on_track_viaduct_sea", [Vector3(60.0, 28.0, 75.0), Vector3(0.0, -30.0, -60.0)]],
	[20.5, "train_ride_land", null],
	[22.6, "train_on_track_over_land", [Vector3(-45.0, 22.0, 80.0), Vector3(0.0, -6.0, -40.0)]],
]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	root.get_node("GameState").set("spawn_in_promenade", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)


func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("captured ", name)


## Turn the walker to look along a world direction (cylinder gravity or not).
func _face(w: PlayerController, dir: Vector3, pitch: float = 0.0) -> void:
	var up: Vector3 = w._get_up_dir()
	var f := (dir - up * dir.dot(up)).normalized()
	if w.cylinder_gravity_enabled:
		w.yaw = atan2(Vector3.FORWARD.cross(f).dot(up), Vector3.FORWARD.dot(f))
	else:
		w.yaw = atan2(-f.x, -f.z)
	w.pitch = pitch
	w._apply_orientation()


func _process(_delta: float) -> bool:
	frame += 1
	if wait > 0:
		wait -= 1
		return false
	var w: PlayerController = pg.walk_player
	var line: TransitLine = pg.transit_line
	var drum: Node3D = pg.station_ext.spinning_drum
	match step:
		0:
			if frame < 90:
				return false
			cam = Camera3D.new()
			cam.far = 30000.0
			cam.fov = 62.0
			drum.add_child(cam)
			cam.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 16050.0))
			cam.make_current()
			wait = 30
			step = 1
		1:
			_shot("hall_from_bore")
			var foot: Vector3 = drum.global_transform.affine_inverse() * pg.berth_port.ramp_foot_world()
			var up := -Vector3(foot.x, foot.y, 0.0).normalized()
			# Aft of A-1 but inside the hall (its aft wall is at StationBerths.HALL_Z0; further back only shows that wall)
			var eye := foot + up * 70.0 + Vector3(0, 0, -150.0)
			cam.transform = Transform3D(Basis.looking_at(foot + Vector3(0, 0, 40.0) - eye, up), eye)
			wait = 30
			step = 2
		2:
			_shot("hall_pad_a1_and_station")
			# The line leaving the platform along the hall floor for its tunnel in the aft wall
			var hc := line.hall_car.transform
			var hup := hc.basis.y
			var eye2 := hc.origin + hup * 14.0 + hc.basis.x * 9.0 + Vector3(0, 0, 40.0)
			var door := hc.origin + Vector3(0, 0, StationBerths.HALL_Z0 - hc.origin.z) + hup * 3.0
			cam.transform = Transform3D(Basis.looking_at(door - eye2, hup), eye2)
			wait = 30
			step = 20
		20:
			_shot("train_hall_track_portal")
			cam.queue_free()
			w.cam.make_current()
			var car := line.hall_car
			w.global_position = car.global_transform * Vector3(-(TransitCar.HALF_W + 6.0), 0.3, 7.0)
			w.velocity = Vector3.ZERO
			_face(w, car.global_position - w.global_position, 0.05)
			wait = 40
			step = 3
		3:
			_shot("train_hall_platform")
			var car2 := line.hall_car
			w.global_position = car2.global_transform * Vector3(0.6, 0.3, 6.0)
			w.velocity = Vector3.ZERO
			_face(w, car2.global_transform.basis * Vector3(-0.15, 0.0, -1.0), 0.0)
			wait = 40
			step = 4
		4:
			_shot("train_interior_parked")
			line.depart_now(true)
			step = 5
		5:
			if line.get("_state") == "riding":
				_face(w, line.zone_car.global_transform.basis * Vector3(1.0, 0.0, -0.35), -0.05)
				chase = Camera3D.new()
				chase.far = 30000.0
				chase.fov = 60.0
				line.run_car.add_child(chase)
				step = 6
		6:
			if ride_wait > 0:
				ride_wait -= 1
				if ride_wait == 0:
					var sh: Array = ride_shots[ride_i]
					_shot(sh[1])
					var tr: TransitTrack = line.track
					var dd := tr.distance_at(float(line.get("_t")), true)
					var lp := tr.sample(dd)
					print("  at d %.0f kind %d z %.0f height %.0f" % [dd, tr.kind_at(dd), lp.z, StationFlightVolume.FLOOR_R - Vector2(lp.x, lp.y).length()])
					w.cam.make_current()
					ride_i += 1
			elif ride_i >= ride_shots.size():
				chase.queue_free()
				step = 8
			elif float(line.get("_t")) >= float(ride_shots[ride_i][0]):
				var sh: Array = ride_shots[ride_i]
				if sh[2] == null:
					w.cam.make_current()
				else:
					var eye: Vector3 = sh[2][0]
					var look: Vector3 = sh[2][1]
					chase.transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
					chase.make_current()
				ride_wait = 2
		8:
			if line.get("_state") == "idle":
				_face(w, line.prom_car.global_transform.basis * Vector3(-1.0, 0.0, 0.2), 0.0)
				wait = 30
				step = 9
		9:
			_shot("train_promenade_doors_open")
			var pc := line.prom_car
			w.global_position = pc.global_transform * Vector3(-(TransitCar.HALF_W + 5.0), 0.4, 8.0)
			w.velocity = Vector3.ZERO
			_face(w, pc.global_position - w.global_position, 0.05)
			wait = 40
			step = 10
		10:
			_shot("train_promenade_platform")
			var cls: GDScript = load("res://scripts/tng_ship_interior_scene.gd")
			pg.call("_begin_transition", "ship", cls.call("default_boarding_deck"))
			wait = 150
			step = 11
		11:
			var zone0: Node3D = pg._zones[2]
			var meta: Dictionary = zone0.get("_meta")
			var asp: Array = meta.get("airlock_spawn", [0, 3.65, 19])
			w.global_position = zone0.to_global(Vector3(asp[0], asp[1], asp[2]))
			w.yaw = 0.0
			w.pitch = -0.08
			w._apply_orientation()
			wait = 40
			step = 12
		12:
			_shot("ship_stern_bay_shuttle")
			quit(0)
			return true
	if frame > 7000:
		print("capture timed out at step ", step)
		quit(1)
		return true
	return false
