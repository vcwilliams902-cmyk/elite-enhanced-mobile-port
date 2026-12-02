extends SceneTree
## Nell (PSO/P3 style test) in Godot next to the current ps2_kit NPCs.
## Needs a window: godot --path . -s tests/nell_pso_capture.gd  -> docs/screens/nell_pso/godot_*.png
## Builds its own stage; never loads the game or the save.

const OUT := "res://docs/screens/nell_pso/"
const NELL := "res://assets/models/nell_pso/nell_pso.glb"


func _initialize() -> void:
	_run.call_deferred()


func _nell(anim: String, seek := 0.0) -> Node3D:
	var n: Node3D = (load(NELL) as PackedScene).instantiate()
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s)
			if mat is StandardMaterial3D:
				var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				sm.vertex_color_use_as_albedo = true   # baked PS2 light lives in the vertex colour
				sm.vertex_color_is_srgb = false
				m.set_surface_override_material(s, sm)
	var ap := n.find_children("*", "AnimationPlayer", true, false)
	if ap.size() > 0:
		var p := ap[0] as AnimationPlayer
		print("NELL anims: ", p.get_animation_list())
		if p.has_animation(anim):
			p.get_animation(anim).loop_mode = Animation.LOOP_LINEAR
			p.play(anim)
			p.seek(seek, true)
	return n


func _shot(name: String) -> void:
	for f in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + name))


func _run() -> void:
	get_root().size = Vector2i(1600, 900)
	var stage := Node3D.new()
	get_root().add_child(stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.32, 0.36, 0.42)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.8, 0.84, 0.92)
	env.environment.ambient_light_energy = 0.6
	stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	stage.add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	floor_mi.mesh = pm
	stage.add_child(floor_mi)

	# lineup: two current NPCs each side of Nell, same light, same floor
	var archs := ["civilian_pro", "coalition_ops", "coalition_science", "civilian_street"]
	var xs := [-1.9, -0.95, 0.95, 1.9]
	for i in 4:
		var npc := ModularNPC.new()
		npc.archetype = archs[i]
		npc.body_type = "female" if i % 2 == 0 else "male"
		npc.seed_id = 5100 + i
		npc.position = Vector3(xs[i], 0, 0)
		stage.add_child(npc)
	var nell := _nell("Idle")
	stage.add_child(nell)

	var cam := Camera3D.new()
	cam.fov = 40
	stage.add_child(cam)
	cam.current = true
	cam.position = Vector3(0, 1.3, 5.2)
	cam.look_at(Vector3(0, 0.85, 0))
	await _shot("godot_lineup.png")

	# close: Nell's face and upper body
	cam.fov = 30
	cam.position = Vector3(0.25, 1.5, 1.2)
	cam.look_at(Vector3(0, 1.4, 0))
	await _shot("godot_closeup.png")

	# walk: two Nells mid-stride (different phases), side-on, everyone else hidden
	for c in stage.get_children():
		if c is ModularNPC or c == nell:
			c.visible = false
	for k in 2:
		var w := _nell("Walk", 0.12 + k * 0.5)
		w.position = Vector3(-0.5 + k * 1.0, 0, -0.5)
		w.rotation_degrees.y = -90
		stage.add_child(w)
	cam.fov = 40
	cam.position = Vector3(0, 0.95, 3.2)
	cam.look_at(Vector3(0, 0.8, -0.5))
	await _shot("godot_walk.png")

	# 3/4 hero shot of the idle Nell alone
	for c in stage.get_children():
		if c != nell and c is Node3D and not (c is Camera3D or c is DirectionalLight3D or c is MeshInstance3D or c is WorldEnvironment):
			c.visible = false
	nell.visible = true
	cam.fov = 35
	cam.position = Vector3(1.4, 1.2, 2.4)
	cam.look_at(Vector3(0, 0.85, 0))
	await _shot("godot_threequarter.png")
	print("CAPTURED")
	quit()
