extends SceneTree

## Ship interior v4: Ten-Forward (assets/models/interiors/v4_ten_forward.glb) loaded by TNGShipInterior.
##  - the room is there, its lit surfaces use shaders/v4_vertex_lit.gdshader, glows are unshaded, glass is TNG_Glass
##  - it has collision (the "-colonly" meshes) and its runtime lights and bar station joined the meta
##  - prints the vertex light range as Godot sees it (to tell linear from sRGB-encoded colours)
## Headless: godot --headless --path <project> --script res://tests/v4_lounge_probe.gd
## In a window it also saves screenshots from the four preview cameras:
##   godot --path <project> --resolution 1280x720 --script res://tests/v4_lounge_probe.gd -- <folder>

const ROOM_META := "res://data/deckplans/v4_ten_forward_meta.json"

var failures := 0
var _zone: Node3D


func _check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var rm: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROOM_META))
	_zone = (load("res://scenes/TNGShipInterior.tscn") as PackedScene).instantiate() as Node3D
	for n in ["CanvasLayer", "Player"]:
		var c := _zone.get_node_or_null(n)
		if c != null:
			_zone.remove_child(c)
			c.free()
	root.add_child(_zone)
	await physics_frame
	await physics_frame

	var room := _zone.get_node_or_null("V4_v4_ten_forward") as Node3D
	_check(room != null, "Ten-Forward v4 is in the ship interior")
	if room == null:
		_finish()
		return
	var lit := 0
	var glow := 0
	var glass := 0
	var other: Array[String] = []
	var lo := 9.0
	var hi := 0.0
	var vals: Array[float] = []
	for mi_n in room.find_children("*", "MeshInstance3D", true, false):
		var mi := mi_n as MeshInstance3D
		for si in mi.mesh.get_surface_count():
			var m := mi.get_active_material(si)
			if m is ShaderMaterial and (m as ShaderMaterial).shader.resource_path.ends_with("v4_vertex_lit.gdshader"):
				lit += 1
				var cols: PackedColorArray = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_COLOR]
				for i in range(0, cols.size(), 7):
					var v := maxf(cols[i].r, maxf(cols[i].g, cols[i].b))
					lo = minf(lo, v)
					hi = maxf(hi, v)
					vals.append(v)
			elif m != null and m.resource_name == "TNG_Glass":
				glass += 1
			elif m != null and m.resource_name.begins_with("V4_Dyn_"):
				pass  # runtime-lit by design (door leaves, faces into other rooms)
			elif m is StandardMaterial3D and (m as StandardMaterial3D).shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
				glow += 1
			else:
				other.append(m.resource_name if m != null else "<none>")
	_check(lit >= 10, "lit surfaces use the vertex-lit shader (%d)" % lit)
	_check(glow >= 4, "glow surfaces are unshaded (%d)" % glow)
	_check(glass >= 1, "window glass keeps TNG_Glass for ShipWindows (%d)" % glass)
	_check(other.is_empty(), "no surface left on an imported material %s" % [other])
	vals.sort()
	if not vals.is_empty():
		print("  vertex light: min %.3f  median %.3f  max %.3f  (light_scale %.3f)" % [lo, vals[vals.size() / 2], hi, float(rm["light_scale"])])
	var bodies := room.find_children("*", "StaticBody3D", true, false)
	_check(bodies.size() >= 1, "the room has collision (%d static bodies)" % bodies.size())

	# Stand on the lounge floor and in the pit.
	var space := _zone.get_world_3d().direct_space_state
	for probe: Array in [[Vector3(0.0, 9.0, -42.0), float(rm["lounge_floor_y"]), "lounge floor"],
			[Vector3(0.0, 9.0, -47.0), float(rm["floor_y"]), "pit floor (under the table)"],
			[Vector3(0.0, 9.0, -35.8), float(rm["floor_y"]), "bar walkway"]]:
		var q := PhysicsRayQueryParameters3D.create(probe[0], probe[0] + Vector3.DOWN * 6.0)
		var hit := space.intersect_ray(q)
		var y: float = hit.get("position", Vector3(0, -99, 0)).y
		var want: float = probe[1]
		if String(probe[2]).begins_with("pit"):
			want = want + 0.37  # the lacquer table top is what a ray straight down hits first
		_check(absf(y - want) < 0.06, "%s at y %.2f (want %.2f)" % [probe[2], y, want])

	# The bridge and the bespoke doors (leaf meshes ride the door bodies)
	var bridge := _zone.get_node_or_null("V4_v4_bridge") as Node3D
	_check(bridge != null, "the v4 bridge is in the ship interior")
	var bm: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/deckplans/v4_bridge_meta.json"))
	for d: Dictionary in (rm.get("doors", []) as Array) + (bm.get("doors", []) as Array):
		var door := _zone.get_node_or_null("Door_" + String(d["label"]).validate_node_name())
		var riding := 0
		if door != null:
			for leaf_name in d["leaves"]:
				var leaf := door.find_child(String(leaf_name), true, false)
				if leaf != null and leaf.get_parent() is AnimatableBody3D:
					riding += 1
		_check(door != null and riding == 2, "door %s has its two v4 leaves on its moving bodies" % d["label"])
	var bstat := false
	for s in _zone.get("_stations"):
		if (s as Dictionary).get("id", "") == "captain_chair":
			bstat = true
	_check(bstat, "the captain's chair station is still registered")

	var has_station := false
	for s in _zone.get("_stations"):
		if (s as Dictionary).get("id", "") == "lounge_bbs" and ((s as Dictionary)["pos"] as Vector3).z < -34.0:
			has_station = true
	_check(has_station, "the Ten-Forward bar terminal is registered")

	if DisplayServer.get_name() != "headless":
		await _shots(rm)
	_finish()


func _shots(rm: Dictionary) -> void:
	var out_dir := "user://"
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	var z0 := float(rm["floor_y"])
	var main := float(rm["lounge_floor_y"])
	var cam := Camera3D.new()
	cam.fov = 90.0
	cam.near = 0.05
	_zone.add_child(cam)
	cam.make_current()
	# Blender (x, y, z) -> Godot (x, z, -y); same views as tools/build_v4_lounge_blender.py renders().
	var shots := {
		"godot_a_door": [Vector3(0.0, main + 1.65, -38.2), Vector3(0.0, main + 0.6, -58.0)],
		"godot_b_bow": [Vector3(2.2, main + 1.65, -56.5), Vector3(-3.0, z0 + 0.9, -37.0)],
		"godot_c_pit": [Vector3(-1.6, z0 + 1.15, -45.3), Vector3(9.0, z0 + 1.6, -44.0)],
		"godot_d_bar": [Vector3(6.5, main + 1.6, -38.6), Vector3(3.0, z0 + 1.2, -33.4)],
		"godot_bridge_a_tactical": [Vector3(0.0, 15.65, -23.5), Vector3(0.0, 15.0, -28.6)],
		"godot_bridge_b_corner": [Vector3(4.2, 15.6, -25.6), Vector3(-1.6, 14.9, -23.6)],
		"godot_bridge_c_captain": [Vector3(0.0, 15.36, -26.3), Vector3(0.0, 15.2, -31.0)],
		"godot_bridge_d_aft": [Vector3(3.9, 15.6, -20.3), Vector3(-1.0, 15.2, -18.2)],
	}
	for name: String in shots:
		var p: Array = shots[name]
		cam.position = p[0]
		cam.look_at(p[1], Vector3.UP)
		for i in 8:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
		print("captured ", name)


func _finish() -> void:
	print("v4_lounge_probe: %d failures" % failures)
	quit(1 if failures > 0 else 0)
