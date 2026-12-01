extends SceneTree

const ShipHullMesher := preload("res://scripts/ship/ship_hull_mesher.gd")
const HeroShipBuilderRef := preload("res://scripts/hero_ship_builder.gd")

## Captures unfolded/folded studio shots and live in-game SpacePlayground + Starport Plaza shots.
## Run: godot --path . --resolution 1280x720 --script res://tests/beowulf_hull_capture.gd -- <out_dir>

var out_dir := "/home/vivianc/.gemini/antigravity/brain/d8eb4e5e-6789-401c-a216-db7a1c8a5104/beowulf_shots"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func _run() -> void:
	await _capture_studio_shots()
	await _capture_ingame_flight()
	await _capture_ingame_plaza()
	quit(0)


func _capture_studio_shots() -> void:
	var res := ShipFile.load_path("res://ships/beowulf.ship")
	if not (res["errors"] as Array).is_empty():
		push_error("Failed to load beowulf.ship: %s" % str(res["errors"]))
		return

	var stage := Node3D.new()
	stage.name = "CaptureStage"
	root.add_child(stage)

	var ship := ShipHullMesher.build_ship_node(res["hull"], {"fold_t": 0.0})
	stage.add_child(ship)
	var bounds: AABB = ship.get_meta("bounds", AABB())
	var center := bounds.get_center()

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.04, 0.08)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.28, 0.36, 0.52)
	env.ambient_light_energy = 0.45
	we.environment = env
	stage.add_child(we)

	var key_light := DirectionalLight3D.new()
	key_light.light_color = Color(1.0, 0.96, 0.90)
	key_light.light_energy = 1.15
	key_light.shadow_enabled = true
	key_light.look_at_from_position(Vector3(35.0, 32.0, -40.0), Vector3.ZERO)
	stage.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.light_color = Color(0.45, 0.65, 1.0)
	fill_light.light_energy = 0.45
	fill_light.look_at_from_position(Vector3(-30.0, -18.0, 35.0), Vector3.ZERO)
	stage.add_child(fill_light)

	var cam := Camera3D.new()
	cam.fov = 42.0
	cam.near = 0.2
	cam.far = 500.0
	stage.add_child(cam)
	cam.current = true

	var radius := bounds.size.length() * 0.55
	var dist := radius / sin(deg_to_rad(cam.fov * 0.5)) * 0.90
	cam.look_at_from_position(center + Vector3(0.68, 0.34, -0.78).normalized() * dist, center, Vector3.UP)

	# 1. Unfolded rings (0.0)
	HeroShipBuilderRef.set_ring_fold(ship, 0.0)
	await _save_shot("01_beowulf_unfolded_34")

	# 2. Folded TIE-wing docking stance (1.0)
	HeroShipBuilderRef.set_ring_fold(ship, 1.0)
	await _save_shot("02_beowulf_folded_34")

	stage.queue_free()
	await process_frame


func _capture_ingame_flight() -> void:
	var gs := root.get_node_or_null("GameState")
	if gs != null:
		gs.set("spawn_in_promenade", false)
		gs.set("spawn_in_ship", false)
		gs.set("spawn_docked_in_hangar", false)
		gs.set("launched_from_dock", false)

	var pg := (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	for _i in 30:
		await process_frame

	var ship := pg.get_node("HeroShip") as HeroShip
	ship.linear_velocity = Vector3.ZERO
	ship.use_cockpit_cam = false
	ship._ring_fold = 0.0
	HeroShipBuilderRef.set_ring_fold(ship.ship_model, 0.0)
	ship.orbit_yaw = 2.45
	ship.orbit_pitch = -0.32
	ship.orbit_dist = 48.0
	ship._apply_orbit(0.0)
	ship.update_cameras()

	await _save_shot("03_beowulf_ingame_flight")
	pg.queue_free()
	await process_frame
	await process_frame


func _capture_ingame_plaza() -> void:
	var gs := root.get_node_or_null("GameState")
	if gs != null:
		gs.set("spawn_in_promenade", true)

	var pg := (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	for _i in 45:
		await process_frame

	for cl in pg.find_children("*", "CanvasLayer", true, false):
		(cl as CanvasLayer).visible = false

	var hab = pg.get("habitat")
	if hab != null:
		if hab.has_method("show_parked_ship"):
			hab.show_parked_ship()
		var parked: Node3D = hab.get("parked_ship")
		if parked != null:
			var cam := Camera3D.new()
			cam.fov = 52.0
			cam.near = 0.2
			cam.far = 2000.0
			pg.add_child(cam)
			cam.current = true
			var up_dir := parked.global_transform.basis.y.normalized()
			var fwd_dir := -parked.global_transform.basis.z.normalized()
			var right_dir := parked.global_transform.basis.x.normalized()
			var p_pos := parked.global_position + up_dir * 3.5
			var eye := p_pos + fwd_dir * 26.0 + right_dir * 20.0 + up_dir * 12.0
			cam.look_at_from_position(eye, p_pos, up_dir)
	await _save_shot("04_beowulf_ingame_plaza")
	pg.queue_free()


func _save_shot(tag: String) -> void:
	for _i in 6:
		await process_frame
	var path := out_dir.path_join(tag + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	print("Saved: ", path)
