class_name StarportPlazaHub
extends RefCounted
## Builds the bespoke Oval Starport Plaza ("Mos Eisley Docking Bay 94" x "Quark's Promenade")
## and parks the unified Hero_Ship_v4 + 3-Room Airline-Cabin Starter Ship directly on its circular pad
## for a seamless walk from the Bridge -> Lounge -> Cargo Bay -> Boarding Ramp -> Promenade.

const PLAZA_GLB := "res://assets/models/starport_plaza.glb"
const PLAZA_META := "res://data/deckplans/starport_plaza_meta.json"
const SHIP_GLB := "res://assets/models/starter_ship.glb"
const STARTER_SHIP_FILE := "res://ships/linnet.ship"
## Optional test/capture override for the parked starter .ship path (empty uses STARTER_SHIP_FILE).
static var starter_ship_override: String = ""
const ShipHullMesherRef := preload("res://scripts/ship/ship_hull_mesher.gd")
const SHIP_META := "res://data/deckplans/starter_ship_meta.json"
const RING_GLB := "res://assets/models/ships/modular/drive_twin_swept.glb"
const V4_SHADER := preload("res://shaders/v4_vertex_lit.gdshader")
const V4_TWOSIDED_SHADER := preload("res://shaders/v4_vertex_lit_twosided.gdshader")


## Attach the telescoping Alcubierre Warp Ring (drive_twin_swept.glb) onto a StarterShip instance.
## fold_t = 1.0 retracts the 4 arcs into TIE-wing docking stance; 0.0 unfolds into the full 360-deg warp ring.
static func attach_alcubierre_rings(ship_root: Node3D, fold_t: float = 1.0) -> void:
	if ship_root == null or not ResourceLoader.exists(RING_GLB):
		return
	var ring_scene := load(RING_GLB) as PackedScene
	if ring_scene == null:
		return
	var ring_inst := ring_scene.instantiate() as Node3D
	ring_inst.name = "StarterAlcubierreRing"
	# Map hero_ship.glb axes (+Y nose, -Z dorsal) -> starter_ship.glb axes (-Z nose, +Y dorsal).
	var ring_basis := Basis(
		Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -1.0),
		Vector3(0.0, -1.0, 0.0)
	).scaled(Vector3.ONE * 0.88)
	ring_inst.transform = Transform3D(ring_basis, Vector3(0.0, 2.2, 2.5))
	ship_root.add_child(ring_inst)
	HeroShipBuilder.set_ring_fold(ship_root, fold_t)


static func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	return parsed if parsed is Dictionary else {}


static func _vec3(arr: Array) -> Vector3:
	if arr.size() < 3:
		return Vector3.ZERO
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))


## Add missing ceiling and forward nose-corner colliders to a StarterShip instance so zero-G and walking stay sealed.
static func add_starter_cabin_colliders(ship_root: Node3D) -> void:
	if ship_root == null or ship_root.get_node_or_null("StarterCabinSealCol") != null:
		return
	var sb := StaticBody3D.new()
	sb.name = "StarterCabinSealCol"
	var boxes := [
		[Vector3(0.0, 3.62, -0.5), Vector3(6.0, 0.25, 20.6)],
		[Vector3(-2.48, 2.35, -10.2), Vector3(0.7, 2.6, 0.9)],
		[Vector3(2.48, 2.35, -10.2), Vector3(0.7, 2.6, 0.9)],
	]
	for b in boxes:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b[1]
		cs.shape = shape
		cs.position = b[0]
		sb.add_child(cs)
	ship_root.add_child(sb)


## Apply the PS2/Dreamcast baked vertex-lighting shader to baked Lit meshes while preserving textures & Closest filtering.
static func _apply_v4_vertex_lit(root: Node, target_mesh_substr: String, light_scale: float, shadow_floor: float = 0.14) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if not mi.name.contains(target_mesh_substr):
			continue
		var mesh := mi.mesh
		if mesh == null:
			continue
		var use_twosided := target_mesh_substr.contains("StarterShip_Interior")
		for s in range(mesh.get_surface_count()):
			var orig := mi.get_active_material(s)
			var sm := ShaderMaterial.new()
			sm.shader = V4_TWOSIDED_SHADER if use_twosided else V4_SHADER
			sm.set_shader_parameter("light_scale", light_scale)
			sm.set_shader_parameter("shadow_tint", Color(0.24, 0.30, 0.44))
			sm.set_shader_parameter("shadow_floor", shadow_floor)
			if orig is BaseMaterial3D:
				var tex := (orig as BaseMaterial3D).albedo_texture
				if tex != null:
					sm.set_shader_parameter("albedo_tex", tex)
			mi.set_surface_override_material(s, sm)


## Spawn station-themed trees on the 9 exported turf planter slots (Pacifica palms, Neon cypress, Foundry planters).
static func _spawn_themed_trees(parent: Node3D, tree_slots: Array, style: int) -> void:
	var trees_root := Node3D.new()
	trees_root.name = "ThemedTrees"
	parent.add_child(trees_root)

	var mat_trunk := StandardMaterial3D.new()
	mat_trunk.albedo_color = Color(0.38, 0.25, 0.15)
	mat_trunk.roughness = 0.92

	var mat_leaf := StandardMaterial3D.new()
	if style == StationTheme.Style.COMMERCIAL_NEON:
		mat_leaf.albedo_color = Color(0.14, 0.42, 0.36)
	elif style == StationTheme.Style.INDUSTRIAL_FOUNDRY:
		mat_leaf.albedo_color = Color(0.46, 0.42, 0.22)
	else:
		mat_leaf.albedo_color = Color(0.20, 0.56, 0.24)  # Pacifica Hiroshi Nagai lush palm green
	mat_leaf.roughness = 0.88

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.14
	trunk_mesh.bottom_radius = 0.24
	trunk_mesh.height = 3.2
	trunk_mesh.radial_segments = 8
	trunk_mesh.material = mat_trunk

	var frond_mesh := BoxMesh.new()
	frond_mesh.size = Vector3(0.55, 0.12, 2.2)
	frond_mesh.material = mat_leaf

	var cypress_mesh := CylinderMesh.new()
	cypress_mesh.top_radius = 0.12
	cypress_mesh.bottom_radius = 0.95
	cypress_mesh.height = 3.6
	cypress_mesh.radial_segments = 10
	cypress_mesh.material = mat_leaf

	for i in range(tree_slots.size()):
		var slot: Dictionary = tree_slots[i]
		var pos := _vec3(slot.get("pos", [0, 0, 0]))
		var sc: float = float(slot.get("scale", 1.0))
		var t_node := Node3D.new()
		t_node.name = "Tree_%02d" % i
		t_node.position = pos
		t_node.scale = Vector3.ONE * sc
		trees_root.add_child(t_node)

		if style == StationTheme.Style.COMMERCIAL_NEON:
			var tr := MeshInstance3D.new()
			tr.mesh = trunk_mesh
			tr.position = Vector3(0, 1.0, 0)
			tr.scale = Vector3(0.8, 0.65, 0.8)
			t_node.add_child(tr)
			var cy := MeshInstance3D.new()
			cy.mesh = cypress_mesh
			cy.position = Vector3(0, 2.8, 0)
			t_node.add_child(cy)
		else:
			# Pacifica / Hiroshi Nagai stylized palm tree (curved trunk + 6 radiating arched fronds)
			var tr := MeshInstance3D.new()
			tr.mesh = trunk_mesh
			tr.position = Vector3(0, 1.55, 0)
			tr.rotation.z = 0.08 * (1.0 if (i % 2 == 0) else -1.0)
			t_node.add_child(tr)
			var crown := Node3D.new()
			crown.position = Vector3(0.14 * (-1.0 if (i % 2 == 0) else 1.0), 3.1, 0)
			t_node.add_child(crown)
			for f in range(6):
				var ang := f * (TAU / 6.0) + float(i) * 0.45
				var fr := MeshInstance3D.new()
				fr.mesh = frond_mesh
				fr.rotation.y = ang
				fr.rotation.x = 0.36
				fr.position = Vector3(sin(ang) * 0.95, 0.0, cos(ang) * 0.95)
				crown.add_child(fr)


## Spawn physical cargo crates on the 6 Cargo Bay pallets of the parked Starter Ship matching GameState.total_cargo().
static func sync_cargo_crates(ship_root: Node3D, cargo_slots: Array) -> void:
	if ship_root == null:
		return
	var holder := ship_root.get_node_or_null("PhysicalCargoCrates") as Node3D
	if holder == null:
		holder = Node3D.new()
		holder.name = "PhysicalCargoCrates"
		ship_root.add_child(holder)
	for c in holder.get_children():
		c.queue_free()

	# Looked up at runtime, not by name: tests compile this script before the GameState autoload exists
	var gs := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GameState")
	var total: int = int(gs.call("total_cargo")) if gs != null else 0
	var crate_count := clampi(int(ceil(float(total) / 4.0)), 0, cargo_slots.size())
	if crate_count == 0 and total > 0:
		crate_count = 1

	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(1.05, 0.92, 1.05)
	var colors := [
		Color(0.76, 0.42, 0.16),  # warm alloy crate
		Color(0.24, 0.56, 0.62),  # silicate container
		Color(0.68, 0.58, 0.22),  # commodity crate
	]
	for i in range(crate_count):
		var slot: Dictionary = cargo_slots[i]
		var pos := _vec3(slot.get("pos", [0, 0, 0]))
		var mi := MeshInstance3D.new()
		mi.name = "CargoCrate_%d" % i
		mi.mesh = box_mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = colors[i % colors.size()]
		mat.roughness = 0.72
		mi.material_override = mat
		mi.position = pos + Vector3(0, 0.46, 0)
		holder.add_child(mi)


## Build the parked walkable .ship for `hull_id` (uses `.ship` file hulls directly, or starter shuttle for default).
static func build_parked_ship_for_hull(hull_id: String = "", pad_lift_y: float = 0.85) -> Node3D:
	var hull_def: Dictionary = {}
	if hull_id != "" and hull_id != ShipHulls.STARTER:
		var h := ShipHulls.get_hull(hull_id)
		if String(h.get("source", "")) == "file":
			hull_def = h
	if hull_def.is_empty():
		var starter_file := starter_ship_override if starter_ship_override != "" else STARTER_SHIP_FILE
		if FileAccess.file_exists(starter_file):
			var ship_res := ShipFile.load_path(starter_file)
			if (ship_res["errors"] as Array).is_empty():
				hull_def = ship_res["hull"] as Dictionary
	if hull_def.is_empty():
		return null
	var node: Node3D = ShipHullMesherRef.build_ship_node(hull_def, {
		"fold_t": 1.0,
		"include_interior": true,
		"add_boarding_ramp": true,
		"ramp_drop_m": pad_lift_y,
		"lighting_mode": "normal",
	})
	if node != null:
		node.set_meta("hull_id", hull_id if hull_id != "" else ShipHulls.STARTER)
	return node


## Pass F polish, at runtime so the GLB is untouched: a gradient horizon dome instead of the flat sky void, and
## warm recessed backwalls with a dim amber lamp at each shop, so the counters stop sitting on #000000.
static func _polish_plaza(root: Node3D, plaza_meta: Dictionary) -> void:
	var dome := MeshInstance3D.new()
	dome.name = "HorizonDome"
	var sph := SphereMesh.new()
	sph.radius = 320.0
	sph.height = 640.0
	sph.radial_segments = 32
	sph.rings = 16
	dome.mesh = sph
	var dm := ShaderMaterial.new()
	dm.shader = preload("res://shaders/horizon_dome.gdshader")
	dome.material_override = dm
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(dome)

	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.34, 0.21, 0.12)
	wall_mat.roughness = 0.9
	wall_mat.emission_enabled = true
	wall_mat.emission = Color(1.0, 0.6, 0.28)
	wall_mat.emission_energy_multiplier = 0.18
	for st: Dictionary in plaza_meta.get("stations", []):
		var p := _vec3(st.get("pos", [0.0, 0.0, 0.0]))
		var out := Vector3(p.x, 0.0, p.z).normalized()
		if out.length_squared() < 0.01:
			continue
		var wall := MeshInstance3D.new()
		wall.name = "ShopBackwall_%s" % String(st.get("id", "shop"))
		var bm := BoxMesh.new()
		bm.size = Vector3(3.8, 3.0, 0.25)
		wall.mesh = bm
		wall.material_override = wall_mat
		wall.position = Vector3(p.x, 1.5, p.z) + out * 2.2
		wall.rotation.y = atan2(out.x, out.z)  # thin side faces the shop, 'out' is the normal
		root.add_child(wall)
		var lamp := OmniLight3D.new()
		lamp.name = "ShopFill_%s" % String(st.get("id", "shop"))
		lamp.position = Vector3(p.x, 2.4, p.z) + out * 0.6
		lamp.light_color = Color(1.0, 0.74, 0.42)
		lamp.light_energy = 0.7
		lamp.omni_range = 7.0
		lamp.shadow_enabled = false
		root.add_child(lamp)


static func build(
	parent: Node3D,
	station_name: String,
	_seed_val: int,
	_palette: PaletteResource = null,
	anchor_xform: Transform3D = Transform3D.IDENTITY,
	style: int = StationTheme.Style.FRUTIGER_TOKYO
) -> Dictionary:
	var plaza_meta := _load_json(PLAZA_META)
	var ship_meta := _load_json(SHIP_META)

	var root := Node3D.new()
	root.name = "PromenadeHub"
	root.transform = anchor_xform
	parent.add_child(root)

	# 1. Instantiate Oval Starport Plaza GLB
	if ResourceLoader.exists(PLAZA_GLB):
		var plaza_scene := load(PLAZA_GLB) as PackedScene
		if plaza_scene != null:
			var plaza_inst := plaza_scene.instantiate() as Node3D
			plaza_inst.name = "StarportPlaza"
			root.add_child(plaza_inst)
			var lscale: float = float(plaza_meta.get("light_scale", 2.15))
			_apply_v4_vertex_lit(plaza_inst, "StarportPlaza_Lit", lscale, 0.18)
			_polish_plaza(root, plaza_meta)

	# 2. Spawn station-themed trees on the 9 turf planter slots
	_spawn_themed_trees(root, plaza_meta.get("tree_slots", []), style)

	# 3. Park the player's active walkable .ship (Linnet starter shuttle, or earned Beowulf / custom .ship) on the pad!
	#    Oriented with -Z nose West (-X) and +Z stern Boarding Ramp East (+X) onto the promenade.
	var pad_info: Dictionary = plaza_meta.get("ship_pad", {})
	var pad_pos := _vec3(pad_info.get("pos", [-24.5, 0.08, 1.5]))
	var active_hull_id := ""
	if parent != null and parent.is_inside_tree():
		var gs := parent.get_node_or_null("/root/GameState")
		if gs != null and gs.has_method("ship_loadout"):
			active_hull_id = String((gs.call("ship_loadout") as Dictionary).get("hull", ""))
	var pad_lift_y := 0.85
	var parked_ship: Node3D = build_parked_ship_for_hull(active_hull_id, pad_lift_y)
	if parked_ship != null:
		parked_ship.name = "ParkedStarterShip"
		parked_ship.position = pad_pos + Vector3(0.0, pad_lift_y, 0.0)
		parked_ship.rotation.y = PI * 0.5  # -Z nose -> -X (west), +Z stern -> +X (east onto walkway)
		root.add_child(parked_ship)

	# 4. Build interactive station list (in hull_pivot local coordinates = anchor_xform * plaza_local)
	var id_map := {
		"fuel_repair": {"id": "repair", "label": "[E] Fuel & Repair Bay"},
		"outfitter": {"id": "parts", "label": "[E] Ship Outfitter"},
		"market": {"id": "goods", "label": "[E] Commodity Market"},
		"bbs_bar": {"id": "bar", "label": "[E] Starport Cantina & BBS"},
		"recruitment": {"id": "recruit", "label": "[E] Crew Recruitment"},
		"shipyard": {"id": "shipyard", "label": "[E] Shipyard Showroom"},
	}
	var stations: Array[Dictionary] = []
	for s in plaza_meta.get("stations", []):
		var raw_id := String(s.get("id", ""))
		var mapped: Dictionary = id_map.get(raw_id, {"id": raw_id, "label": "[E] " + String(s.get("label", raw_id))})
		var local_p := anchor_xform * _vec3(s.get("pos", [0, 0, 0]))
		stations.append({
			"id": mapped["id"],
			"label": mapped["label"],
			"local_pos": local_p,
			"radius": float(s.get("radius", 4.5)),
		})

	# Add the Boarding Ramp prompt at the stern + Pilot Chair inside the Bridge of the parked ship.
	if parked_ship != null:
		var ship_to_hull := anchor_xform * parked_ship.transform
		# No "board" prompt at the ramp foot: you walk up the stern ramp yourself (2026-11-30).
		var pilot_local: Vector3 = parked_ship.get_meta("helm_pos", _vec3(ship_meta.get("pilot_seat", {}).get("pos", [0.0, 1.05, -7.45])))
		stations.append({
			"id": "ship_helm",
			"label": "[E] Sit in the Pilot's Chair",
			"local_pos": ship_to_hull * pilot_local,
			"radius": 3.2,
		})

	# Wire the JET ORBITAL / StationRail hook outside the East Tram Gate (heading spinward +X)
	# so the train platform sits cleanly beside the Tram Gate instead of falling back onto player_spawn.
	var tram_info: Dictionary = plaza_meta.get("tram_gate", {})
	var tram_pos := _vec3(tram_info.get("pos", [32.0, 0.0, 1.8]))
	var hook_local_pos := Vector3(maxf(tram_pos.x + 10.0, 42.0), 0.45, tram_pos.z)
	# StationRail.plan() uses hook_xform.basis.z as the outward track direction (spinward = plaza +X).
	var hook_local_basis := Basis(Vector3.BACK, Vector3.UP, Vector3.RIGHT)
	var rail_hook := {
		"xform": anchor_xform * Transform3D(hook_local_basis, hook_local_pos),
	}

	# Player spawn transform just east of the stern boarding ramp foot (clear of FlushBoardingRampCol at x=-10.0)
	var spawn_local := _vec3(plaza_meta.get("player_spawn", {}).get("pos", [-9.2, 0.15, 1.5]))
	spawn_local.x = maxf(spawn_local.x, -9.2)
	var spawn_xform := Transform3D(anchor_xform.basis, anchor_xform * (spawn_local + Vector3(0, 0.25, 0)))

	return {
		"root": root,
		"stations": stations,
		"parked_ship": parked_ship,
		"ship_upgrades": {},
		"ship_interior_refs": {"cargo_slots": ship_meta.get("cargo_slots", [])},
		"gangway": null,
		"rail_hook": rail_hook,
		"materials": {},
		"spawn_xform": spawn_xform,
	}
