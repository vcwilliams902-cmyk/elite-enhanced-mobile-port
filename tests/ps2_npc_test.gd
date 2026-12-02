extends SceneTree
## ModularNPC on the NPC Kit's characters (ModularNPC.AVATAR_STYLE: "pso" clips, or the ps2 bodies posed
## in code): every archetype/species/body dresses fully, the profile's parts are what is worn, and
## walking and sitting pose the rig.
## godot --headless --path . -s tests/ps2_npc_test.gd

var fails := 0


func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		printerr("FAIL: ", msg)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var n := 0
	for arch in ["civilian_pro", "civilian_street", "coalition_command", "coalition_ops", "coalition_science"]:
		for sp in ["earthling", "dryas", "zetan_belter"]:
			for body in ["male", "female"]:
				for k in 4:
					n += 1
					var npc := ModularNPC.new()
					npc.archetype = arch
					npc.species_origin = sp
					npc.body_type = body
					npc.seed_id = 9000 + n
					root.add_child(npc)
					await process_frame
					var av := npc.avatar()
					var tag := "%s/%s/%s #%d" % [arch, sp, body, k]
					check(av != null, tag + " has an avatar")
					if av == null:
						continue
					var prof := npc.get_profile()
					var worn := av.worn_parts()
					for p in (prof["parts"] as Array):
						if String(p).begins_with("Head_"):
							continue
						check(worn.has(String(p)), "%s wears %s %s" % [tag, p, worn])
					var meshes := av.skeleton().get_children().filter(func(c): return c is MeshInstance3D)
					check(meshes.size() == worn.size(), "%s %d meshes for %s" % [tag, meshes.size(), worn])
					check(av.dna.body_type == ("F" if prof["is_female"] else "M"), tag + " body matches")
					npc.free()

	# walking moves the legs, sitting lowers the hips
	var w := ModularNPC.new()
	w.seed_id = 77
	w.initial_anim = "Walk"
	root.add_child(w)
	await process_frame
	var sk := w.avatar().skeleton()
	var ap: AnimationPlayer = w.avatar().get("_anim")
	var step := func(dt: float) -> void:  # pso: the clip drives the rig; ps2: ModularNPC poses it
		if ModularNPC.AVATAR_STYLE == "pso":
			ap.advance(dt)
		else:
			w._process(dt)
		sk.force_update_all_bone_transforms()
	var thigh := sk.find_bone("Thigh.L")
	step.call(0.0)
	var a := sk.get_bone_pose_rotation(thigh)
	step.call(0.2)
	var b := sk.get_bone_pose_rotation(thigh)
	step.call(0.2)
	var c := sk.get_bone_pose_rotation(thigh)
	check(not a.is_equal_approx(b) or not b.is_equal_approx(c), "walk swings the thigh")
	var foot_y := 9.0  # the planted foot over a cycle: the lower foot is never far off the floor
	var worst := 0.0
	for f in 20:
		step.call(0.05)
		var lo := minf(sk.get_bone_global_pose(sk.find_bone("Foot.L")).origin.y, sk.get_bone_global_pose(sk.find_bone("Foot.R")).origin.y)
		foot_y = minf(foot_y, lo)
		worst = maxf(worst, lo)
	check(worst < 0.2, "a foot stays down through the walk (lowest %.2f, worst %.2f)" % [foot_y, worst])
	w.sit(0.48)
	if ModularNPC.AVATAR_STYLE == "pso":  # the clip change lands on the next frames
		await create_timer(0.6).timeout
	sk.force_update_all_bone_transforms()
	var hips_y := sk.get_bone_global_pose(sk.find_bone("Hips")).origin.y + w.avatar().position.y
	check(absf(hips_y - 0.58) < 0.05, "sitting hips at seat height (%.2f)" % hips_y)
	var knee := sk.get_bone_global_pose(sk.find_bone("Shin.L")).origin
	check(knee.z > 0.25, "sitting knees forward (%.2f)" % knee.z)
	print("walk foot y %.3f, sit hips y %.3f, knee %s" % [foot_y, hips_y, knee])

	# PSU / Persona 4 shader routing and PS2 face animation / expressions
	var av := w.avatar()
	var seen_modes := {}
	var face_mat: ShaderMaterial = null
	for child in av.skeleton().get_children():
		if not (child is MeshInstance3D):
			continue
		var mi := child as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_surface_override_material(i) as ShaderMaterial
			if mat == null:
				continue
			if mat.shader == StudioAvatar.FACE:
				face_mat = mat
			elif mat.shader == StudioAvatar.TOON:
				var sm := int(mat.get_shader_parameter("shading_mode"))
				seen_modes[sm] = true
	check(seen_modes.has(1), "skin shading_mode == 1 assigned")
	check(seen_modes.has(2), "hair shading_mode == 2 assigned")
	check(seen_modes.has(3), "glossy/shoes shading_mode == 3 assigned")
	check(face_mat != null, "face ShaderMaterial active")
	if face_mat != null:
		av.enable_face_anim = true
		for expr in ["pleased", "stern", "hostile", "neutral"]:
			w.set_expression(expr)
			check(face_mat.get_shader_parameter("mouth") != null, "expression %s sets mouth tex" % expr)
			check(face_mat.get_shader_parameter("brows") != null, "expression %s sets brows tex" % expr)
		var closed_mouth = face_mat.get_shader_parameter("mouth")
		av.set_talking(true)
		av._process(0.14)
		av._process(0.14)
		var open_mouth = face_mat.get_shader_parameter("mouth")
		check(open_mouth != null and open_mouth != closed_mouth, "talking lip-flap swaps mouth texture")
		av.set_talking(false)
		var open_eye = face_mat.get_shader_parameter("eye_top")
		av._blink_timer = 0.01
		av._process(0.05)
		var blink_eye = face_mat.get_shader_parameter("eye_top")
		check(blink_eye != null and blink_eye != open_eye, "blink swaps eye_top texture")
		av._process(0.15)
		check(face_mat.get_shader_parameter("eye_top") == open_eye, "blink restores open eye_top texture")

	if fails == 0:
		print("PS2 NPC TEST PASS (%d NPCs)" % n)
	else:
		printerr("PS2 NPC TEST FAILED: ", fails)
	quit(1 if fails else 0)
