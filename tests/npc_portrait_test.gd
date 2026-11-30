extends SceneTree

## Verifies ModularNPC pure-data profile generation and 90s anime NpcPortrait wiring.
## Run: godot --headless --path <project> --script res://tests/npc_portrait_test.gd

var failures := 0


func _initialize() -> void:
	_profile_determinism()
	_species_and_archetype_coverage()
	_contract_portraits()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _profile_determinism() -> void:
	var a := ModularNPC.generate_profile(4201, "coalition_command", "auto", "random")
	var b := ModularNPC.generate_profile(4201, "coalition_command", "auto", "random")
	_check("same seed yields same species", a["species"] == b["species"])
	_check("same seed yields same hair", a["hair"] == b["hair"])
	_check("same seed yields same torso", a["torso"] == b["torso"])
	_check("same seed yields same face_tex", a["palette"]["face_tex"] == b["palette"]["face_tex"])
	_check("same seed yields same skin color", a["palette"]["skin"] == b["palette"]["skin"])
	_check("face_tex is loaded Texture2D", a["palette"]["face_tex"] is Texture2D)

	var name_a := NpcPortrait.generate_name(4201, a)
	var name_b := NpcPortrait.generate_name(4201, b)
	_check("generated NPC name is deterministic", name_a == name_b and name_a.length() > 3, name_a)
	_check("coalition_command gets rank prefix", name_a.begins_with("Cmdr. ") or name_a.begins_with("Lt. ") or name_a.begins_with("Capt. "), name_a)


func _species_and_archetype_coverage() -> void:
	for sp in ["earthling", "dryas", "zetan_belter"]:
		for arch in ["civilian_pro", "civilian_street", "coalition_command", "coalition_ops", "coalition_science"]:
			for body in ["male", "female"]:
				var seed_val := absi(hash(sp + "|" + arch + "|" + body)) + 1
				var prof := ModularNPC.generate_profile(seed_val, arch, sp, body)
				_check("%s/%s/%s has hair" % [sp, arch, body], String(prof.get("hair", "")) != "")
				_check("%s/%s/%s has torso" % [sp, arch, body], String(prof.get("torso", "")) != "")
				var p := NpcPortrait.from_seed(seed_val, arch, sp, body, "TERRAN", Vector2(96, 96))
				_check("%s/%s/%s portrait created" % [sp, arch, body], p != null and not p.profile.is_empty())
				p.free()


func _contract_portraits() -> void:
	for sys in ["Sol", "Wolf 359", "Rigil Kentaurus", "Ran"]:
		var board := Economy.generate_contracts(sys, 0, StarSystems.links(sys))
		for c in board:
			var info := NpcPortrait.profile_for_contract(c, sys)
			_check("%s contract has contact name" % sys, String(info.get("contact_name", "")).length() > 3)
			_check("%s contract has faction" % sys, NpcPortrait.FACTION_BACKDROPS.has(String(info.get("faction", ""))))
			var p := NpcPortrait.from_contract(c, sys, Vector2(56, 56))
			_check("%s contract portrait created" % sys, p != null and p.custom_minimum_size == Vector2(56, 56))
			p.free()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  PASS: %s" % label)
	else:
		failures += 1
		print("  FAIL: %s%s" % [label, (" — " + detail) if detail != "" else ""])
