extends SceneTree
## ModularNPC on the NPC Kit's ps2 characters: every archetype/species/body dresses fully,
## the profile's parts are what is worn, and walking and sitting pose the rig.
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
	var thigh := sk.find_bone("Thigh.L")
	var a := sk.get_bone_pose_rotation(thigh)
	w._process(0.2)
	var b := sk.get_bone_pose_rotation(thigh)
	w._process(0.2)
	var c := sk.get_bone_pose_rotation(thigh)
	check(not a.is_equal_approx(b) or not b.is_equal_approx(c), "walk swings the thigh")
	var foot_y := 9.0  # the planted foot over a cycle: the lower foot is never far off the floor
	var worst := 0.0
	for f in 20:
		w._process(0.05)
		var lo := minf(sk.get_bone_global_pose(sk.find_bone("Foot.L")).origin.y, sk.get_bone_global_pose(sk.find_bone("Foot.R")).origin.y)
		foot_y = minf(foot_y, lo)
		worst = maxf(worst, lo)
	check(worst < 0.2, "a foot stays down through the walk (lowest %.2f, worst %.2f)" % [foot_y, worst])
	w.sit(0.48)
	var hips_y := sk.get_bone_global_pose(sk.find_bone("Hips")).origin.y
	check(absf(hips_y - 0.58) < 0.05, "sitting hips at seat height (%.2f)" % hips_y)
	var knee := sk.get_bone_global_pose(sk.find_bone("Shin.L")).origin
	check(knee.z > 0.25, "sitting knees forward (%.2f)" % knee.z)
	print("walk foot y %.3f, sit hips y %.3f, knee %s" % [foot_y, hips_y, knee])

	if fails == 0:
		print("PS2 NPC TEST PASS (%d NPCs)" % n)
	else:
		printerr("PS2 NPC TEST FAILED: ", fails)
	quit(1 if fails else 0)
