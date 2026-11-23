extends SceneTree

## Brief screenshot window for the true-scale Sol system. Not a pass or fail test.
## Run in a window, not headless: godot --path <project> --script res://tests/solar_capture.gd -- <folder>

var pg: Node
var ship: HeroShip
var out_dir := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	ship = pg.get_node("HeroShip") as HeroShip
	_run()


func _run() -> void:
	await _wait(90)
	ship.linear_velocity = Vector3.ZERO
	await _shot("01_start_chase")
	_face(pg._solar.body("Earth")["rel"])
	await _shot("02_earth_from_station")
	_face(pg._sun_dir * 1000.0)
	await _shot("03_sun_from_station")
	# Planets as points: look a little below them, so the ship is out of the way
	for n: String in ["Venus", "Jupiter"]:
		var dir := (pg._solar.body(n)["rel"] as Vector3).normalized()
		_face(dir.rotated(dir.cross(Vector3.UP).normalized(), deg_to_rad(-25.0)))
		await _shot("03_glint_" + n.to_lower())
	for km: float in [60.0, 110.0, 200.0, 600.0]:
		_around_earth(km)
		await _shot("04_earth_and_station_%03dkm" % int(km))
	for n: String in ["Moon", "Venus", "Jupiter", "Saturn", "Neptune", "Sun"]:
		_visit(n)
		await _shot("05_" + n.to_lower())
	# Closer in to Jupiter, where the copy turns into the real body
	_visit("Jupiter", 1.2)
	await _shot("06_jupiter_low")
	_visit("Saturn", 12.0)
	await _shot("07_saturn_12_radii")
	# The bridge, on the way to Mars
	pg._set_ship_logical_pos(Vector3(4800.0, 1900.0, 20800.0))
	for i in pg.waypoints.size():
		if pg.waypoints[i]["short"] == "MARS":
			pg.active_wp_idx = i
	ship.use_cockpit_cam = true
	pg._take_helm()
	pg._refresh_view()
	await _wait(10)
	ship.autopilot = HeroShip.AutopilotMode.ORBITAL_CRUISE
	await _wait(60 * 25)
	await _save("08_bridge_to_mars")
	quit(0)


func _around_earth(km: float) -> void:
	var earth := pg._solar.body("Earth")["pos"] as Vec3D
	pg._put_ship_at(earth.plus(Vector3(0.35, 0.25, 0.9).normalized() * km * 1000.0))
	_face(pg._solar.body("Earth")["rel"])


func _visit(n: String, radii: float = 0.0) -> void:
	var e: Dictionary = pg._solar.body(n)
	var p := e["pos"] as Vec3D
	var out := Vector3(0.6, 0.25, 0.7) if n == "Sun" else Vector3(-p.x, -p.y, -p.z).normalized() + Vector3(0.5, 0.35, 0.3)
	var dist: float = float(e["r"]) * radii if radii > 0.0 else SolarNav.stop_distance(e["r"], n == "Sun")
	pg._put_ship_at(p.plus(out.normalized() * dist))
	_face(pg._solar.body(n)["rel"])


func _face(dir: Vector3) -> void:
	ship.global_transform.basis = Basis.looking_at(dir.normalized(), Vector3.UP if absf(dir.normalized().y) < 0.95 else Vector3.BACK)


func _shot(name: String) -> void:
	await _wait(40)
	await _save(name)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))


func _wait(n: int) -> void:
	for i in n:
		await physics_frame
