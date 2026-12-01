extends SceneTree

const ShipHullMesher := preload("res://scripts/ship/ship_hull_mesher.gd")

## Captures Coalition-style interior angles (Bridge, Galley/Lounge, Cargo Bay) of the Beowulf.
## Run: godot --rendering-driver opengl3 --path . --resolution 1280x720 --script res://tests/beowulf_interior_capture.gd -- <out_dir>

var out_dir := "/home/vivianc/.gemini/antigravity/brain/d8eb4e5e-6789-401c-a216-db7a1c8a5104/beowulf_shots"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)

	var res := ShipFile.load_path("res://ships/beowulf.ship")
	if not (res["errors"] as Array).is_empty():
		quit(1)
		return

	var stage := Node3D.new()
	stage.name = "InteriorStage"
	root.add_child(stage)

	var ship := ShipHullMesher.build_ship_node(res["hull"], {
		"fold_t": 0.0,
		"include_interior": true,
		"add_boarding_ramp": true,
		"ramp_drop_m": 0.85,
	})
	stage.add_child(ship)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.03, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.28, 0.24, 0.20)
	env.ambient_light_energy = 0.35
	we.environment = env
	stage.add_child(we)

	# Distant star dots outside the Bridge viewport so space reads clearly through the window
	var star_st := SurfaceTool.new()
	star_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for _i in 120:
		var sx := rng.randf_range(-40.0, 40.0)
		var sy := rng.randf_range(-10.0, 30.0)
		var sz := rng.randf_range(-85.0, -50.0)
		var r := rng.randf_range(0.08, 0.16)
		star_st.add_vertex(Vector3(sx - r, sy - r, sz))
		star_st.add_vertex(Vector3(sx + r, sy - r, sz))
		star_st.add_vertex(Vector3(sx, sy + r, sz))
	var smi := MeshInstance3D.new()
	smi.mesh = star_st.commit()
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(0.92, 0.96, 1.0)
	smi.material_override = smat
	stage.add_child(smi)

	var cam := Camera3D.new()
	cam.fov = 74.0
	cam.near = 0.10
	cam.far = 300.0
	stage.add_child(cam)
	cam.current = true

	_run(ship, cam)


func _run(ship: Node3D, cam: Camera3D) -> void:
	# 1. Deck 1 Bridge looking forward from behind the Captain's chair over the consoles & holo dome
	var helm_pos: Vector3 = ship.get_meta("helm_pos", Vector3(0.0, 4.05, -5.25))
	cam.look_at_from_position(helm_pos + Vector3(0.0, 0.85, 2.05), helm_pos + Vector3(0.0, 0.20, -2.5), Vector3.UP)
	await _save_shot("05_beowulf_interior_bridge")

	# 2. Deck 1 Galley/Lounge (port G region at x=10..11, y=3..4 -> wx=-3.0..-1.5, wz=-1.5..0.0)
	cam.look_at_from_position(Vector3(-1.15, 4.55, -1.65), Vector3(-2.85, 3.75, 0.05), Vector3.UP)
	await _save_shot("06_beowulf_interior_lounge")

	# 3. Deck 0 Cargo Bay looking aft-port across crates and canted ribs
	cam.look_at_from_position(Vector3(3.2, 1.85, -0.5), Vector3(-2.5, 1.15, 2.5), Vector3.UP)
	await _save_shot("07_beowulf_interior_cargo")
	quit(0)


func _save_shot(tag: String) -> void:
	for _i in 6:
		await process_frame
	var path := out_dir.path_join(tag + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	print("Saved: ", path)
