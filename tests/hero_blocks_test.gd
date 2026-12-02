extends SceneTree

## Headless check of the hero ship built from kit blocks: the stock designs load and the hull and drive draw them
## in place of the glbs. (The walkable-interior checks went with the interior, cut in the coalition-privateer GDD.)
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/hero_blocks_test.gd

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for ref: String in ["stock/hero_interior_14deck", "stock/hero_interior", "stock/hero_hull", "stock/hero_drive"]:
		var d := DesignLibrary.load_ref(ref)
		var n := ((d.get("grid", {}) as Dictionary).get("bricks", []) as Array).size()
		_check(n > 100, "%s loads (%d pieces)" % [ref, n])

	# --- hull
	HeroShipBuilder.force_block_hull = true
	var ship := (load("res://assets/models/hero_ship.glb") as PackedScene).instantiate() as Node3D
	root.add_child(ship)
	var refs := HeroShipBuilder.setup_ship(ship, null, {"add_landing_gear": true, "add_pad_shadow": false,
		"skip_legacy_interior": true, "closed_exterior_hull": true})
	_check(ship.get_node_or_null("BlockHull") is BlockGrid and ship.get_node_or_null("Alcubierre_BlockDrive") is BlockGrid,
		"hull and drive drawn from blocks")
	var glb_visible := 0
	for n in ship.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var owner_name := String(mi.get_parent().name)
		if mi.is_visible_in_tree() and not owner_name.begins_with("Chunk_") and String(mi.name).begins_with("HeroShip_"):
			glb_visible += 1
	_check(glb_visible == 0, "glb hull meshes hidden (%d still showing)" % glb_visible)
	var drive_glow_used := false
	for n in (ship.get_node("Alcubierre_BlockDrive") as Node).find_children("*", "MeshInstance3D", true, false):
		var mesh := (n as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			if mesh.surface_get_material(s) == refs["drive_glow_mat"]:
				drive_glow_used = true
	_check(drive_glow_used, "engine glow uses the ship's pulsing material")

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
