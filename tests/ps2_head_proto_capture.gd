extends SceneTree
## Prototype turnaround + portrait check for the rebuilt anime base head and 4 ribbon hairstyles.
## Run: godot --path . -s tests/ps2_head_proto_capture.gd -> docs/screens/ps2_npcs/

const OUT := "res://docs/screens/ps2_npcs/"


func _initialize() -> void:
	_run.call_deferred()


func _make_npc(seed_val: int, body: String, arch: String, hair: String, with_glasses: bool = false,
		skin_col: Color = Color(-1, 0, 0), hair_col: Color = Color(-1, 0, 0)) -> ModularNPC:
	var npc := ModularNPC.new()
	npc.seed_id = seed_val
	npc.body_type = body
	npc.archetype = arch
	npc.species_origin = "earthling"
	return npc


func _apply_custom_head(npc: ModularNPC, hair: String, with_glasses: bool, skin_col: Color, hair_col: Color, eye_style: String, eye_col: Color) -> void:
	var av := npc.avatar()
	var d := av.dna
	d.hair = hair
	d.hat = ""
	d.eyes = eye_style
	d.eye_color = eye_col
	if with_glasses:
		d.accessories = PackedStringArray(["Acc_Glasses_80s"])
	else:
		d.accessories = PackedStringArray()
	if skin_col.r >= 0.0:
		d.palette["skin"] = skin_col
	if hair_col.r >= 0.0:
		d.palette["hair"] = hair_col
	av.dna = d


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	get_root().size = Vector2i(1600, 900)

	var stage := Node3D.new()
	get_root().add_child(stage)

	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.24, 0.27, 0.34)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.78, 0.82, 0.90)
	env.environment.ambient_light_energy = 0.58
	stage.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, 34, 0)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	stage.add_child(sun)

	var hairs := ["Hair_Bob", "Hair_Curtains", "Hair_Spiky", "Hair_Ponytail"]
	var yaws_deg := [0.0, 38.0, 90.0, -38.0]
	var hair_cols := [
		Color(0.84, 0.68, 0.34),
		Color(0.14, 0.22, 0.48),
		Color(0.66, 0.20, 0.16),
		Color(0.12, 0.13, 0.18),
	]
	var skins := [
		Color(0.95, 0.82, 0.72),
		Color(0.88, 0.90, 0.95),
		Color(0.89, 0.72, 0.58),
		Color(0.96, 0.84, 0.76),
	]

	for row in 2:
		var is_f := row == 0
		var body := "female" if is_f else "male"
		for col in 4:
			var npc := ModularNPC.new()
			npc.seed_id = 6200 + row * 10 + col
			npc.body_type = body
			npc.archetype = "coalition_ops" if (col % 2 == 0) else "coalition_command"
			npc.species_origin = "earthling"
			npc.position = Vector3((col - 1.5) * 0.52, 0.0 if is_f else -0.58, 0.0)
			stage.add_child(npc)
			await process_frame
			_apply_custom_head(
				npc,
				hairs[col],
				col == 1,
				skins[col],
				hair_cols[col],
				"bright" if is_f else "sharp",
				Color(0.18, 0.45, 0.84) if col != 0 else Color(0.75, 0.48, 0.14)
			)
			npc.rotation_degrees.y = yaws_deg[col]
			npc.scale = Vector3.ONE  # keep consistent bust alignment across turnaround row

	var cam := Camera3D.new()
	cam.fov = 26
	stage.add_child(cam)
	cam.position = Vector3(0.0, 1.32, 3.35)
	cam.look_at(Vector3(0.0, 1.32, 0.0))
	cam.current = true

	for f in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "head_turnaround.png"))

	# Prototype portraits shot matching the 4 hairstyles + glasses
	stage.queue_free()
	get_root().size = Vector2i(1500, 320)
	var ui := HBoxContainer.new()
	ui.add_theme_constant_override("separation", 12)
	get_root().add_child(ui)

	var configs := [
		["female", "Hair_Bob", false, Color(0.95, 0.82, 0.72), Color(0.84, 0.68, 0.34), "bright", Color(0.75, 0.48, 0.14)],
		["female", "Hair_Curtains", true, Color(0.88, 0.90, 0.95), Color(0.14, 0.22, 0.48), "cool", Color(0.20, 0.48, 0.88)],
		["male", "Hair_Spiky", false, Color(0.89, 0.72, 0.58), Color(0.66, 0.20, 0.16), "sharp", Color(0.18, 0.48, 0.86)],
		["female", "Hair_Ponytail", false, Color(0.96, 0.84, 0.76), Color(0.12, 0.13, 0.18), "soft", Color(0.18, 0.58, 0.38)],
		["male", "Hair_Curtains", true, Color(0.95, 0.82, 0.72), Color(0.26, 0.16, 0.10), "calm", Color(0.45, 0.28, 0.16)],
	]
	for i in configs.size():
		var cfg: Array = configs[i]
		var prof := ModularNPC.generate_profile(7400 + i, "coalition_command", "earthling", String(cfg[0]))
		prof["hair"] = String(cfg[1])
		prof["hat"] = ""
		var parts: Array = prof["parts"]
		var clean_parts: Array[String] = []
		for p in parts:
			var sp := String(p)
			if sp.begins_with("Hair_") or sp.begins_with("Hat_") or sp == "Acc_Glasses_80s":
				continue
			clean_parts.append(sp)
		clean_parts.append(String(cfg[1]))
		if bool(cfg[2]):
			clean_parts.append("Acc_Glasses_80s")
			prof["accessories"] = ["Acc_Glasses_80s"]
		else:
			prof["accessories"] = []
		prof["parts"] = clean_parts
		prof["palette"]["skin"] = cfg[3]
		prof["palette"]["hair"] = cfg[4]
		var pt := NpcPortrait.new()
		pt.custom_minimum_size = Vector2(290, 290)
		pt.set_profile(prof, "TERRAN")
		ui.add_child(pt)
		await process_frame
		if pt._npc != null and pt._npc.avatar() != null:
			var av := pt._npc.avatar()
			av.dna.eyes = String(cfg[5])
			av.dna.eye_color = cfg[6]
			av.rebuild()

	for f in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "head_proto_portraits.png"))
	print("CAPTURED PROTO")
	quit()
