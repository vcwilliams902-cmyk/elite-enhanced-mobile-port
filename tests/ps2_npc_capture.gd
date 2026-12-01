extends SceneTree
## Review shot for the ps2 NPCs: a lineup of archetypes, walkers mid-stride, two seated, and comms
## portraits. Needs a window: godot --path . -s tests/ps2_npc_capture.gd  -> docs/screens/ps2_npcs/

const OUT := "res://docs/screens/ps2_npcs/"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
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

	var archs := ["civilian_pro", "civilian_street", "coalition_command", "coalition_ops", "coalition_science"]
	var species := ["earthling", "dryas", "zetan_belter"]
	var i := 0
	for row in 2:
		for col in 6:
			var npc := ModularNPC.new()
			npc.archetype = archs[i % archs.size()]
			npc.species_origin = species[i % species.size()]
			npc.body_type = "female" if (i % 2) else "male"
			npc.seed_id = 5100 + i
			npc.initial_anim = "Walk" if row == 1 and col < 3 else "Idle"
			npc.position = Vector3((col - 2.5) * 0.95, 0, -row * 1.4)
			stage.add_child(npc)
			i += 1
	# two seated at a stool height of 0.48
	for s in 2:
		var stool := MeshInstance3D.new()
		var cy := CylinderMesh.new()
		cy.top_radius = 0.2
		cy.bottom_radius = 0.2
		cy.height = 0.48
		stool.mesh = cy
		stool.position = Vector3(3.6 + s * 0.9, 0.24, -0.2)
		stage.add_child(stool)
		var npc := ModularNPC.new()
		npc.seed_id = 7100 + s
		npc.archetype = "civilian_street" if s else "coalition_ops"
		npc.position = Vector3(3.6 + s * 0.9, 0, -0.2 - 0.03)
		stage.add_child(npc)
		await process_frame
		npc.sit(0.48)

	var cam := Camera3D.new()
	cam.fov = 40
	stage.add_child(cam)
	cam.position = Vector3(0.6, 1.5, 5.6)
	cam.look_at(Vector3(0.6, 0.85, -0.6))
	cam.current = true
	for f in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "lineup.png"))

	# close-up of the front-row center pair (male + female)
	cam.fov = 30
	cam.position = Vector3(0.0, 1.48, 1.55)
	cam.look_at(Vector3(0.0, 1.42, 0.0))
	for f in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "closeup.png"))
	cam.fov = 40

	# side view of the walkers mid-stride, everyone else hidden
	for c in stage.get_children():
		if c is ModularNPC and not (c as ModularNPC).initial_anim == "Walk":
			c.visible = false
	cam.position = Vector3(1.2, 0.95, 1.6)
	cam.look_at(Vector3(-1.4, 0.8, -1.4))
	for f in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "walk_side.png"))

	# the seated pair from the front
	for c in stage.get_children():
		if c is ModularNPC:
			c.visible = c.position.x > 3.0
	cam.position = Vector3(4.05, 1.0, 1.8)
	cam.look_at(Vector3(4.05, 0.7, -0.2))
	for f in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "seated.png"))

	# comms portraits, the way the HUD builds them
	stage.queue_free()
	var ui := HBoxContainer.new()
	get_root().add_child(ui)
	for s in 5:
		var p := NpcPortrait.from_seed(300 + s * 17, archs[s], species[s % 3], "random", "TERRAN", Vector2(300, 300))
		ui.add_child(p)
	for f in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "portraits.png"))
	print("CAPTURED")
	quit()
