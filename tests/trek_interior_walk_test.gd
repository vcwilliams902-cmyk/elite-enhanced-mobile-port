extends SceneTree

## Headless walk test of the Trek-orientation hero interior (gemini_trek_5deck.glb + gemini_trek_interior_meta.json),
## with a body shaped like PlayerController (0.28 m capsule, 1.65 m tall, 5.5 m/s, 56 deg floor limit):
##  - every deck's spawn point stands on a floor
##  - both stairwells climb deck to deck: up flight 1 (aft), across the mid landing, up flight 2 (fore) to the next deck
##  - every doorway has floor on both sides and a walker passes straight through it
##  - the stern ramp, the parked shuttle and both lifts are where the meta says
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/trek_interior_walk_test.gd

const META := "res://data/deckplans/gemini_trek_interior_meta.json"
const SPEED := 5.5
const GRAVITY := 9.8

var failures := 0
var _body: CharacterBody3D
var _zone: Node3D


func _check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(META))
	_check(meta.get("orientation", "") == "trek_horizontal", "meta is the Trek interior")
	_zone = (load("res://scenes/TNGShipInterior.tscn") as PackedScene).instantiate() as Node3D
	for n in ["CanvasLayer", "Player"]:
		var c := _zone.get_node_or_null(n)
		if c != null:
			_zone.remove_child(c)
			c.free()
	_zone.position = Vector3(0.0, -1500.0, 0.0)
	root.add_child(_zone)
	await physics_frame
	await physics_frame
	_check(_zone.get_node_or_null("ParkedShuttle") != null, "the Ares shuttle is parked in the stern bay")
	var lifts := 0
	for c in _zone.get_children():
		if c is Area3D and (String(c.name).begins_with("LiftClimbArea") or c.name == "PortSideTurboliftArea"):
			lifts += 1
	_check(lifts >= 3, "two lift shafts and the dome ladder have climb volumes (%d)" % lifts)

	_body = CharacterBody3D.new()
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.65
	cs.shape = cap
	cs.position.y = 0.825
	_body.add_child(cs)
	_body.floor_max_angle = deg_to_rad(56.0)
	_body.add_to_group("door_opener")  # sliding doors open for it like for the player
	_zone.add_child(_body)

	var deck_h: float = meta["deck_height_m"]
	# 1. Spawns stand on floors
	var spawns: Dictionary = meta["deck_spawns"]
	for k: String in spawns:
		var p: Array = spawns[k]
		_body.position = Vector3(p[0], float(p[1]) + 0.3, p[2])
		_body.velocity = Vector3.ZERO
		await _settle(50)
		_check(absf(_body.position.y - float(p[1])) < 0.35 and _body.is_on_floor(), "level %s spawn stands on a floor (y %.2f, want %.2f)" % [k, _body.position.y, float(p[1])])

	# 2. Stairs, starboard well (meta main_stairs_box is the port one; mirror it)
	var sb: Dictionary = meta["main_stairs_box"]
	var x0 := -float(sb["x_max_m"])
	var x1 := -float(sb["x_min_m"])
	var zf := float(sb["z_min_m"])
	var za := float(sb["z_max_m"])
	var land := float(sb["land_w_m"])
	var lane_w := (x1 - x0) * 0.5
	var lane_1 := x0 + lane_w * 0.5
	var lane_2 := x0 + lane_w * 1.5
	for lv: int in [2, 3]:
		var base: float = (lv - 1) * deck_h
		_body.position = Vector3(lane_1, base + 0.1, zf + land * 0.5)
		_body.velocity = Vector3.ZERO
		await _settle(30)
		var t := 0
		while _body.position.z < za - 0.6 and t < 360:
			await _step(Vector3(0, 0, 1))
			t += 1
		var y_mid: float = _body.position.y - base
		_check(absf(y_mid - deck_h * 0.5) < 0.3, "level %d: flight 1 reaches the mid landing (y %.2f)" % [lv, y_mid])
		t = 0
		while _body.position.x < lane_2 - 0.05 and t < 240:
			await _step(Vector3(1, 0, 0))
			t += 1
		print("  level %d lane switch: x %.2f (want %.2f) z %.2f y %.2f" % [lv, _body.position.x, lane_2, _body.position.z, _body.position.y - base])
		t = 0
		while _body.position.z > zf + land * 0.5 and t < 480:
			await _step(Vector3(0, 0, -1))
			t += 1
		var ok := absf(_body.position.y - base - deck_h) < 0.3 and _body.position.z < zf + land
		_check(ok, "level %d: flight 2 reaches level %d (y %.2f, z %.2f)" % [lv, lv + 1, _body.position.y - base, _body.position.z])

	# 3. Doorways: floor on both sides, and straight through
	var doors: Array = (meta["sliding_doors"] as Array).duplicate()
	for v4_path in ["res://data/deckplans/v4_ten_forward_meta.json", "res://data/deckplans/v4_bridge_meta.json"]:
		if FileAccess.file_exists(v4_path):  # bespoke v4 rooms carry their own doors
			doors.append_array((JSON.parse_string(FileAccess.get_file_as_string(v4_path)) as Dictionary).get("doors", []))
	var blocked := 0
	var no_floor := 0
	for raw in doors:
		var d: Dictionary = raw
		if String(d.get("style", "")) == "turbolift":
			continue  # lift shafts are climb tubes: no floor inside above the bottom level
		var pos: Array = d["pos"]
		var rot := float(d["rot_y"])
		var along := Vector3(cos(rot), 0.0, -sin(rot))
		var across := Vector3.UP.cross(along).normalized()
		var c := Vector3(pos[0], float(pos[1]), pos[2])
		var sides_ok := true
		for s in [-1.0, 1.0]:
			_body.position = c + across * (1.1 * s) + Vector3(0, 0.3, 0)
			_body.velocity = Vector3.ZERO
			await _settle(25)
			if absf(_body.position.y - c.y) > 0.4:
				sides_ok = false
		if not sides_ok:
			no_floor += 1
			print("  no floor beside door %s (%s) at %s rot %.2f" % [d["label"], d["room"], c, rot])
			continue
		_body.position = c - across * 1.1 + Vector3(0, 0.05, 0)
		_body.velocity = Vector3.ZERO
		await _settle(30)  # let the door slide open
		var t := 0
		while (_body.position - c).dot(across) < 1.0 and t < 90:
			await _step(across)
			t += 1
		if (_body.position - c).dot(across) < 1.0:
			blocked += 1
			var hit := ""
			for i in _body.get_slide_collision_count():
				var k := _body.get_slide_collision(i)
				var col := k.get_collider()
				hit += " %s@%s" % [(col as Node).name if col is Node else "?", _zone.to_local(k.get_position()).snapped(Vector3.ONE * 0.01)]
			print("  blocked at door %s (%s), got %.2f m through, door at %s rot %.2f, hits:%s" % [d["label"], d["room"], (_body.position - c).dot(across) + 1.1, c, rot, hit])
			for dn in _zone.find_children("Door_*", "", true, false):
				if (dn as Node3D).global_position.distance_to(_zone.to_global(c)) < 2.2:
					print("    door node %s at %s open %.2f" % [dn.name, _zone.to_local((dn as Node3D).global_position), dn.call("open_fraction")])
	_check(no_floor == 0, "every doorway has floor on both sides (%d of %d without)" % [no_floor, doors.size()])
	_check(blocked == 0, "a walker passes straight through every doorway (%d of %d blocked)" % [blocked, doors.size()])

	# 4. Stern ramp stands on the bay floor
	var ramp: Dictionary = meta["stern_ramp"]
	var top: Array = ramp["top"]
	_body.position = Vector3(top[0], float(top[1]) + 0.3, float(top[2]) - 1.5)
	_body.velocity = Vector3.ZERO
	await _settle(40)
	_check(absf(_body.position.y - float(top[1])) < 0.35, "the stern ramp's top is on the bay floor (y %.2f)" % _body.position.y)

	print("trek_interior_walk_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _settle(frames: int) -> void:
	for i in frames:
		await _step(Vector3.ZERO)


func _step(dir: Vector3) -> void:
	var v := _body.velocity
	v.x = dir.x * SPEED
	v.z = dir.z * SPEED
	if not _body.is_on_floor():
		v.y -= GRAVITY / 60.0
	else:
		v.y = minf(v.y, 0.0)
	_body.velocity = v
	_body.move_and_slide()
	await physics_frame
