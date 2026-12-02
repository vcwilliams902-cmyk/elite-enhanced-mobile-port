extends SceneTree

## Headless walk test of the hero interior's main companionway, with a body shaped and driven like PlayerController
## (0.28 m capsule, 1.65 m tall, 5.5 m/s, 56 deg floor limit): up flight 1, across the mid landing, up flight 2 onto
## the next deck; pushing sideways on a flight must stay inside its lane (rails are solid); the walker can't get under
## the upper flight; standing on a flight doesn't jitter. Run once with the zone where SpacePlayground puts it and once
## at the old 72 km spot, to show what 32-bit positions do out there.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/ship_stairs_walk_test.gd

const OLD_FAR_OFFSET := Vector3(0.0, -40000.0, 60000.0)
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
	var cls: GDScript = load("res://scripts/tng_ship_interior_scene.gd")
	if bool(cls.get("USE_TREK_INTERIOR")):
		# The tower interior this walks is retired behind USE_TREK_INTERIOR; tests/trek_interior_walk_test.gd climbs the
		# Trek stairwells instead.
		print("SKIPPED: tower interior retired (USE_TREK_INTERIOR); see trek_interior_walk_test")
		print("ship_stairs_walk_test: 0 failures")
		quit(0)
		return
	var near_offset: Vector3 = load("res://scripts/space_playground.gd").get("SHIP_ZONE_OFFSET")
	if near_offset == null:
		near_offset = Vector3(0.0, -1500.0, 0.0)
	var near := await _walk(near_offset, "zone offset %s" % near_offset, true)
	var far := await _walk(OLD_FAR_OFFSET, "old 72 km offset", false)
	print("stand-still jitter: near %.4f m, old far %.4f m" % [near, far])
	print("ship_stairs_walk_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


## Returns the vertical jitter measured while standing on flight 1.
func _walk(offset: Vector3, label: String, strict: bool) -> float:
	_zone = (load("res://scenes/TNGShipInterior.tscn") as PackedScene).instantiate() as Node3D
	for n in ["CanvasLayer", "Player"]:
		var c := _zone.get_node_or_null(n)
		if c != null:
			_zone.remove_child(c)
			c.free()
	_zone.position = offset
	root.add_child(_zone)
	await physics_frame
	await physics_frame
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/deckplans/gemini_corvette_interior_meta.json"))
	var box: Dictionary = meta["main_stairs_box"]
	var x0: float = box["x_min_m"]
	var x1: float = box["x_max_m"]
	var z0: float = box["z_min_m"]   # Godot z (= -Blender y)
	var z1: float = box["z_max_m"]
	var land: float = box["land_w_m"]
	var lane_w := (z1 - z0) * 0.5
	var lane_s := z1 - lane_w * 0.5     # flight 1 (Blender south lane = Godot larger z)
	var lane_n := z0 + lane_w * 0.5     # flight 2
	var x_f0 := x0 + land
	var deck_h: float = meta["deck_height_m"]

	_body = CharacterBody3D.new()
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.65
	cs.shape = cap
	cs.position.y = 0.825
	_body.add_child(cs)
	_body.floor_max_angle = deg_to_rad(56.0)
	_zone.add_child(_body)
	var decks: int = int(meta["deck_count"])
	for d in range(1, decks if strict else 2):
		var base := (d - 1) * deck_h
		_body.position = Vector3(x0 + 0.45, base + 0.05, lane_s)
		_body.velocity = Vector3.ZERO
		await _settle(20)
		# Flight 1 to the mid landing
		var max_off := 0.0
		var t := 0
		while _body.position.x < x1 - 0.55 and t < 360:
			await _step(Vector3(1, 0, 0))
			if _body.position.x > x_f0 + 0.2:
				max_off = maxf(max_off, absf(_body.position.z - lane_s))
			t += 1
		var y_mid := _body.position.y - base
		_check(absf(y_mid - deck_h * 0.5) < 0.25, "%s deck %d: flight 1 reaches the mid landing (y %.2f)" % [label, d, y_mid])
		_check(max_off < 0.2, "%s deck %d: stays in its lane on flight 1 (drift %.2f m)" % [label, d, max_off])
		# Across the landing and up flight 2 onto the next deck
		t = 0
		while _body.position.z > lane_n + 0.05 and t < 240:
			await _step(Vector3(0, 0, -1))
			t += 1
		t = 0
		while _body.position.x > x0 + 0.5 and t < 480:
			await _step(Vector3(-1, 0, 0))
			t += 1
		var ok := absf(_body.position.y - base - deck_h) < 0.25 and _body.position.x < x_f0
		if not ok:
			for i in _body.get_slide_collision_count():
				var k := _body.get_slide_collision(i)
				print("  contact %s at %s normal %s" % [(k.get_collider() as Node).name if k.get_collider() is Node else "?", _zone.to_local(k.get_position()), k.get_normal()])
		_check(ok, "%s deck %d: flight 2 reaches deck %d (y %.2f, x %.2f)" % [label, d, d + 1, _body.position.y - base, _body.position.x])

	# Sideways into the rail from the middle of flight 1: must stay in the lane
	_body.position = Vector3((x_f0 + x1) * 0.5 - 0.5, deck_h * 0.25 + 0.2, lane_s)
	_body.velocity = Vector3.ZERO
	await _settle(30)
	var y0 := _body.position.y
	for i in 90:
		await _step(Vector3(0, 0, -1))
	_check(_body.position.z > lane_s - lane_w * 0.5 + 0.2, "%s: rail stops a sideways push on flight 1 (z %.2f, lane edge %.2f)" % [label, _body.position.z, lane_s - lane_w * 0.5])
	for i in 90:
		await _step(Vector3(0, 0, 1))

	# Can't walk in under flight 2 from the bottom landing
	_body.position = Vector3(x0 + 0.4, 0.05, lane_n)
	_body.velocity = Vector3.ZERO
	await _settle(10)
	for i in 120:
		await _step(Vector3(1, 0, 0))
	_check(_body.position.x < x_f0 + 0.05 or _body.position.y > 0.3, "%s: no walking in under flight 2 (x %.2f)" % [label, _body.position.x])

	# Standing still on flight 1: how much does the body bob?
	_body.position = Vector3((x_f0 + x1) * 0.5, deck_h * 0.25 + 0.2, lane_s)
	_body.velocity = Vector3.ZERO
	await _settle(40)
	var lo := INF
	var hi := -INF
	for i in 120:
		await _step(Vector3.ZERO)
		lo = minf(lo, _body.position.y)
		hi = maxf(hi, _body.position.y)
	var jitter := hi - lo
	if strict:
		_check(jitter < 0.002, "%s: standing on the stairs is steady (%.4f m)" % [label, jitter])
	_zone.queue_free()
	await process_frame
	return jitter


func _settle(frames: int) -> void:
	for i in frames:
		await _step(Vector3.ZERO)


func _step(dir: Vector3) -> void:
	var v_up := _body.velocity.y
	if _body.is_on_floor():
		v_up = 0.0
	else:
		v_up -= GRAVITY / 60.0
	_body.velocity = dir * SPEED + Vector3.UP * v_up
	_body.move_and_slide()
	await physics_frame
