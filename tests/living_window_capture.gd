extends SceneTree

## Screenshot of the Starter's living-room porthole with Saturn beyond it. Not a pass or fail test.
## Run in a window, not headless: godot --path <project> --script res://tests/living_window_capture.gd -- <folder>

var pg: Node
var ship
var out_dir := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	ship = pg.get_node("HeroShip")
	_run()


func _run() -> void:
	await _wait(90)
	# Put the Starter out near Saturn, a dozen radii away, facing it
	var e: Dictionary = pg._solar.body("Saturn")
	var p := e["pos"] as Vec3D
	var out := Vector3(-p.x, -p.y, -p.z).normalized() + Vector3(0.5, 0.35, 0.3)
	pg._put_ship_at(p.plus(out.normalized() * float(e["r"]) * 3.0))
	await _wait(5)
	var to_saturn := (pg._solar.body("Saturn")["rel"] as Vector3).normalized()
	# Model -X (the port wall, where the pane is) points at Saturn: the pane looks straight out at it
	var col_x := -to_saturn
	var col_y := Vector3.UP - col_x * Vector3.UP.dot(col_x)
	if col_y.length() < 0.01:
		col_y = Vector3.BACK
	col_y = col_y.normalized()
	var col_z := col_x.cross(col_y).normalized()
	ship.linear_velocity = Vector3.ZERO
	ship.global_transform.basis = Basis(col_x, col_y, col_z)
	pg._set_walk_mode(true)
	await _wait(10)
	var ship_xf: Transform3D = ship.ship_visual_root.global_transform
	pg.walk_player.global_position = ship_xf * Vector3(-1.2, 1.6, -0.9)
	pg.walk_player.velocity = Vector3.ZERO
	pg.walk_player.yaw = pg._walker_yaw_facing(ship_xf.basis * Vector3.LEFT)
	pg.walk_player.pitch = 0.0
	await _wait(60)
	await _save("living_window_saturn")
	quit(0)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))


func _wait(n: int) -> void:
	for i in n:
		await physics_frame
