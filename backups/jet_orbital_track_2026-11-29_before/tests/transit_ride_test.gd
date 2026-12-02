extends SceneTree

## Headless check of the walk-on JET ORBITAL densha (2026-11-29): step into the car at the docking hall station, it
## closes its doors and leaves on its own; you are standing in the running car the whole ride (on its floor, able to
## walk), its windows run off the route camera; at the promenade the doors open and you are standing in the car
## parked at the promenade platform, with platform outside the door; then all the way back.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/transit_ride_test.gd

var pg: Node
var line: TransitLine
var frame := 0
var phase := 0
var phase_frame := 0
var failures := 0
var min_y := INF
var max_y := -INF
var max_cam_step := 0.0
var prev_cam := Vector3.ZERO


func _initialize() -> void:
	root.get_node("GameState").set("spawn_in_promenade", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)


func _physics_process(_delta: float) -> bool:
	frame += 1
	phase_frame += 1
	if line == null:
		line = pg.transit_line
	var w: PlayerController = pg.walk_player
	match phase:
		0:
			if frame == 60:
				_check("the hall car stands at its platform with doors open", line.hall_car.visible and line.hall_car.doors_open_fraction() > 0.99)
				_check("the promenade car stands at its platform", line.prom_car.visible and line.prom_car.get_parent().name == "StationRail")
				var outside := line.hall_car.global_transform * Vector3(-(TransitCar.HALF_W + 1.2), 0.3, 0.0)
				w.global_position = outside
				w.velocity = Vector3.ZERO
			if frame == 120:
				_check("hall platform floor outside the car door", _floor_gap() < 3.0, "%.2f m" % _floor_gap())
				w.global_position = line.hall_car.global_transform * Vector3(0.0, 0.3, 2.5)
				w.velocity = Vector3.ZERO
				_next()
		1:
			if phase_frame == 30:
				_check("standing in the parked car", line.hall_car.contains(w.global_position) and absf(line.hall_car.to_local(w.global_position).y) < 0.3)
			if line.is_riding() and line.get("_state") == "riding":
				_check("the car leaves on its own after a moment", phase_frame < 60 * 7, "%.1f s" % (phase_frame / 60.0))
				_check("rider is in the running car, same place in the cabin", line.zone_car.contains(w.global_position))
				_check("the hall car has gone from its platform", not line.hall_car.visible)
				prev_cam = (line.get("_cam") as Camera3D).global_position
				_next()
			elif phase_frame > 60 * 10:
				return _fail("the car never left the hall")
		2:
			if line.get("_state") == "riding":
				var c: Vector3 = (line.get("_cam") as Camera3D).global_position
				if c.distance_to(prev_cam) > 20.0:
					print("  big step %.1f m at %.2f of the ride (phase frame %d)" % [c.distance_to(prev_cam), line.progress(), phase_frame])
				max_cam_step = maxf(max_cam_step, c.distance_to(prev_cam))
				prev_cam = c
				var y := line.zone_car.to_local(w.global_position).y
				min_y = minf(min_y, y)
				max_y = maxf(max_y, y)
			if phase_frame == 300:
				# Walk about inside: push along the car for a second
				w.global_position = line.zone_car.global_transform * Vector3(0.0, 0.2, -4.0)
			if line.get("_state") == "idle":
				_check("ride to the promenade takes about 30 s", absf(phase_frame / 60.0 - 31.0) < 2.5, "%.1f s" % (phase_frame / 60.0))
				_check("rider stays on the running car's floor", min_y > -0.3 and max_y < 0.6, "y %.2f..%.2f" % [min_y, max_y])
				_check("window view never jumps", max_cam_step < 25.0, "max %.1f m per tick" % max_cam_step)
				_next()
			elif phase_frame > 60 * 40:
				return _fail("the ride never ended")
		3:
			if phase_frame == 30:
				_check("doors open at the promenade", line.prom_car.doors_open_fraction() > 0.99)
				_check("rider is in the promenade car", line.prom_car.contains(w.global_position))
				_check("walker camera is live", w.cam.current and w.visible)
				_check("habitat is lit at the promenade", float(pg.get("inside_t")) > 0.9, "%.2f" % float(pg.get("inside_t")))
				var gaps := []
				for sx: float in [-1.0, 1.0]:
					w.global_position = line.prom_car.global_transform * Vector3(sx * (TransitCar.HALF_W + 1.2), 0.4, 0.0)
					w.velocity = Vector3.ZERO
					gaps.append(_floor_gap())
				_check("platform floor outside a door at the promenade", minf(gaps[0], gaps[1]) < 3.0, "left %.2f right %.2f" % [gaps[0], gaps[1]])
				# Back aboard for the return
				w.global_position = line.prom_car.global_transform * Vector3(0.0, 0.3, -2.5)
				w.velocity = Vector3.ZERO
				_next()
		4:
			if line.get("_state") == "riding":
				_next()
			elif phase_frame > 60 * 16:
				return _fail("the car never left the promenade")
		5:
			if line.get("_state") == "idle":
				_check("back at the hall in the hall car", line.hall_car.contains(w.global_position) and line.hall_car.visible)
				_next()
			elif phase_frame > 60 * 40:
				return _fail("the ride back never ended")
		6:
			if phase_frame == 30:
				w.global_position = line.hall_car.global_transform * Vector3(-(TransitCar.HALF_W + 1.2), 0.3, 0.0)
				w.velocity = Vector3.ZERO
			if phase_frame == 60:
				_check("walk off onto the hall platform", _floor_gap() < 3.0 and not line.hall_car.contains(w.global_position), "%.2f m" % _floor_gap())
				return _finish()
	return false


func _floor_gap() -> float:
	var w: PlayerController = pg.walk_player
	var up: Vector3 = w.call("_get_up_dir")
	var from: Vector3 = w.global_position + up * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, from - up * 60.0, 1)
	var hit: Dictionary = pg.get_world_3d().direct_space_state.intersect_ray(q)
	return INF if hit.is_empty() else from.distance_to(hit["position"]) - 1.0


func _next() -> void:
	phase += 1
	phase_frame = 0


func _fail(msg: String) -> bool:
	_check(msg, false)
	return _finish()


func _finish() -> bool:
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
	return true


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
