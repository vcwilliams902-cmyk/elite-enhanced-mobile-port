extends RefCounted
## Builds the promenade from assets/models/promenade_kit.glb (made by
## tools/build_promenade_kit_blender.py from the StationSpec layout values).
##
## Same call and result as PromenadeHubGen.build, plus "rail_hook": where a generated rail line
## should join the station spur. Falls back to PromenadeHubGen if the kit cannot be loaded.

const KIT_PATH := "res://assets/models/promenade_kit.glb"
const USE_KIT := true  # false brings back the old procedural hub
## The block-kit promenade (tools/make_promenade_design.gd -> res://data/blueprints/promenade_bay.2kbp).
## Replaces the authored GLB interior when enabled; falls back to INTERIOR_PATH if missing.
const BLOCK_PROMENADE_REF := "stock/promenade_bay"
const USE_BLOCK_PROMENADE := false  # false brings back the authored GLB promenade (INTERIOR_PATH)
## The enclosed promenade (tools/build_promenade_interior_v2_blender.py): lounge, shop ring, galleries,
## café concourse, Berth A-1 hall and control tower. The kit is built to match it (SPEC "enclosed").
const INTERIOR_PATH := "res://assets/models/promenade_interior.glb"
# Interior meshes are named VIS_<group>_<material>. *Det groups (furniture, props, plants) only show up close;
# the inside of the building goes with the kit's far tier; the shell (roofs, glass, tower) always shows.
const DETAIL_END_M := 150.0
const SHELL_GROUPS := ["Roof", "Concourse", "Hero", "Tower"]

# StationSpec section 7. Distances are measured from the hub centre, so the hub's own radius
# (hero pad edge, 80 + 26 m) is added: the near tier must hold while standing on any pad.
const LOD_NEAR_M := 60.0
const LOD_FAR_M := 400.0
const HUB_RADIUS_M := 106.0
const LOD_MARGIN_M := 6.0


static func build(
	parent: Node3D,
	station_name: String,
	seed_val: int,
	palette: PaletteResource = null,
	anchor_xform: Transform3D = Transform3D.IDENTITY
) -> Dictionary:
	var kit: Node3D = null
	if USE_KIT and ResourceLoader.exists(KIT_PATH):
		var scene := load(KIT_PATH) as PackedScene
		if scene != null:
			kit = scene.instantiate() as Node3D
	if kit == null:
		if USE_KIT:
			push_warning("Promenade kit not available, using the procedural hub")
		return PromenadeHubGen.build(parent, station_name, seed_val, palette, anchor_xform)

	var root := Node3D.new()
	root.name = "PromenadeHub"
	root.transform = anchor_xform
	parent.add_child(root)

	# Materials come from the existing generator: kit slots use the same keys.
	var mb := PromenadeHubGen.MeshBuckets.new()
	PromenadeHubGen._init_materials(mb, station_name, seed_val, PromenadeHubGen._resolve_palette(seed_val, palette))

	# The bridge to the ship moves, so it is built on its own. Its collision in the kit is for when it is out.
	for node in kit.find_children("Gangway__LOD*", "Node3D", true, false):
		node.get_parent().remove_child(node)
		node.free()
	var gangway := BoardingGangway.create(mb.mats)
	root.add_child(gangway)

	var near_end := LOD_NEAR_M + HUB_RADIUS_M
	var far_end := LOD_FAR_M + HUB_RADIUS_M
	_merge_tier(root, kit, "LOD0", mb.mats, 0.0, near_end)
	_merge_tier(root, kit, "LOD1", mb.mats, near_end, far_end)
	_merge_tier(root, kit, "LOD2", mb.mats, far_end, 0.0)

	# What is left of the kit is its collision bodies and the rail hook marker.
	var rail_hook := {}
	var hook := kit.find_child("RAIL_HOOK", true, false) as Node3D
	if hook != null:
		# The marker's +Z is the travel direction (spinward), its origin the deck top on the centreline.
		rail_hook = {"xform": anchor_xform * _xform_to(hook, kit)}
		if hook.has_meta("extras"):
			rail_hook["spec"] = hook.get_meta("extras")
		# Track centreline from the buffer stop to the hook, for the train
		var approach: Array[Vector3] = []
		for k in range(64):
			var m := kit.find_child("RAIL_P%02d" % k, true, false) as Node3D
			if m == null:
				break
			approach.append(anchor_xform * _xform_to(m, kit).origin)
		rail_hook["approach"] = approach
	kit.name = "PromenadeCollision"
	root.add_child(kit)

	var interior_mode := _add_interior(root, PromenadeHubGen._resolve_palette(seed_val, palette), far_end)
	var interior := interior_mode != ""
	var is_block := interior_mode == "block"
	_dress(root, seed_val, gangway, interior, is_block)

	var y := PromenadeHubGen.DECK_Y
	var stations: Array[Dictionary] = [
		{
			"id": "goods",
			"label": "Cosmo Mart\n[E] Trade Commodities",
			"local_pos": anchor_xform * (_ring(17.3, 207.0, y + 0.8) if interior else Vector3(-18.5, y + 0.8, -3.0)),
		},
		{
			"id": "parts",
			"label": "Pacifica Ship Outfitter\n[E] Upgrades & Dry Dock Fabricator",
			"local_pos": anchor_xform * (_ring(17.3, 117.0, y + 0.8) if interior else Vector3(18.5, y + 0.8, -3.0)),
		},
		{
			"id": "bar",
			"label": "Starport Lounge\n[E] BBS Missions",
			"local_pos": anchor_xform * (_ring(4.7, 200.0, y + 1.1) if interior else Vector3(-13.5, y + 0.8, 14.5)),
		},
		{
			"id": "repair",
			"label": "Pacifica Drydock Service\n[E] Repair & Dry Dock Fabricator",
			"local_pos": anchor_xform * (_ring(17.3, 23.0, y + 0.8) if interior else Vector3(13.5, y + 0.8, 14.5)),
		},
		{
			"id": "ship",
			"label": "BERTH A-1 DOCKING COLLAR\n[E] Board 5-Deck Corvette Interior",
			"local_pos": anchor_xform * Vector3(0.0, y + 22.8, 69.0),
			"radius": 6.5,
		},
	]
	return {
		"root": root,
		"stations": stations,
		"rail_hook": rail_hook,
		"gangway": gangway,
		"materials": mb.mats,
	}


## Hub-local point at plan radius r and angle a (degrees from +Z, the hero pad, towards +X).
static func _ring(r: float, a_deg: float, y: float) -> Vector3:
	var a := deg_to_rad(a_deg)
	return Vector3(sin(a) * r, y, cos(a) * r)


## Loads the enclosed promenade (block-kit design when USE_BLOCK_PROMENADE is set, otherwise the authored GLB),
## giving it the game's materials and visibility tiers. Returns "block", "glb", or "" when missing (open plaza).
static func _add_interior(root: Node3D, pal: Dictionary, far_end: float) -> String:
	if USE_BLOCK_PROMENADE and _add_block_interior(root, far_end):
		return "block"
	if not ResourceLoader.exists(INTERIOR_PATH):
		push_warning("Promenade interior not available: %s" % INTERIOR_PATH)
		return ""
	var scene := load(INTERIOR_PATH) as PackedScene
	if scene == null:
		return ""
	var inner := scene.instantiate() as Node3D
	inner.name = "PromenadeInterior"
	var st_tint: Color = pal["shadow_tint"]
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://shaders/ship_canopy_glass.gdshader")
	glass.set_shader_parameter("tint_color", Color(0.30, 0.66, 0.88))
	glass.set_shader_parameter("base_alpha", 0.10)
	glass.set_shader_parameter("fresnel_alpha", 0.36)
	glass.set_shader_parameter("glint_strength", 0.40)
	var wood_tex := PS2TextureGen.make_tng_wood_grain_texture(Color(0.52, 0.32, 0.18), Color(0.32, 0.18, 0.09), Color(0.68, 0.45, 0.27), 128)
	var mat_map := {
		# atlas materials: the texture comes from the glb, soft shading from its vertex colours
		"PR_Paint": PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true),
		"PR_Gloss": PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true, 0.0, 0.30),
		"PR_Detail": PS2MaterialLib.make_material(Color.WHITE, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true),
		"PR_Screen": PS2MaterialLib.make_material(Color(0.35, 0.35, 0.35), null, Vector2.ONE, Color.WHITE, 1.05, st_tint, false, 1.0),
		"PR_Wood": PS2MaterialLib.make_material(Color.WHITE, wood_tex, Vector2(2.0, 2.0), Color.BLACK, 0.0, st_tint, true, 0.0, 0.12),
		"PR_Glass": glass,
	}
	var textured := {}
	var box := AABB(Vector3(-HUB_RADIUS_M, -8.0, -HUB_RADIUS_M), Vector3(HUB_RADIUS_M * 2.0, 48.0, HUB_RADIUS_M * 2.0))
	for node in inner.find_children("VIS_*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for si in range(mi.mesh.get_surface_count()):
			var orig := mi.get_active_material(si)
			var mname := orig.resource_name if orig != null else ""
			if not mat_map.has(mname):
				push_warning("Promenade interior: no material for '%s' on %s" % [mname, mi.name])
				continue
			if mname in ["PR_Paint", "PR_Gloss", "PR_Detail", "PR_Screen"] and not textured.has(mname) and orig is BaseMaterial3D:
				var sm := mat_map[mname] as ShaderMaterial
				sm.set_shader_parameter("albedo_tex", (orig as BaseMaterial3D).albedo_texture)
				sm.set_shader_parameter("use_texture", true)
				textured[mname] = true
			mi.set_surface_override_material(si, mat_map[mname])
		var group := String(mi.name).trim_prefix("VIS_").get_slice("_", 0)
		mi.custom_aabb = box  # distances from the hub centre, like the kit tiers
		if group.ends_with("Det"):
			mi.visibility_range_end = DETAIL_END_M
			mi.visibility_range_end_margin = LOD_MARGIN_M
		elif not SHELL_GROUPS.has(group):
			mi.visibility_range_end = far_end
			mi.visibility_range_end_margin = LOD_MARGIN_M
	root.add_child(inner)
	_add_promenade_sliding_doors(inner)
	return "glb"


## Adds live twin-leaf sliding glass doors at the authored GLB promenade's concourse pad gates and upper gallery
## doorways, matching tools/build_promenade_interior_v2_blender.py without using BlockGrid.
static func _add_promenade_sliding_doors(inner: Node3D) -> void:
	var doors := Node3D.new()
	doors.name = "SlidingDoors"
	inner.add_child(doors)
	var fl := PromenadeHubGen.DECK_Y + 0.012
	for g in range(1, 12):
		var a := 30.0 * float(g)
		doors.add_child(TNGSlidingDoor.create({
			"label": "ConcGate_%d" % g,
			"position": _ring(36.8, a, fl),
			"rotation_y": deg_to_rad(a),
			"width": 3.36,
			"height": 2.96,
			"thickness": 0.14,
			"style": "glass",
			"open_radius": 4.2,
		}))
	var y_up := PromenadeHubGen.DECK_Y + 4.2
	for span: Array in [[10.0, 57.0], [98.0, 136.0], [136.0, 172.0], [172.0, 262.0], [262.0, 316.0], [316.0, 350.0]]:
		var a0 := float(span[0])
		var a1 := float(span[1])
		var nbays := maxi(2, int(round(deg_to_rad(a1 - a0) * 19.6 / 3.2)))
		var door_idx := nbays / 2
		var mid := a0 + (a1 - a0) * (float(door_idx) + 0.5) / float(nbays)
		var bay_arc := deg_to_rad((a1 - a0) / float(nbays))
		var r := 19.6 * cos(bay_arc * 0.5)
		var bay_w := 2.0 * 19.6 * sin(bay_arc * 0.5)
		doors.add_child(TNGSlidingDoor.create({
			"label": "GalleryShop_%d" % int(round(mid)),
			"position": _ring(r, mid, y_up),
			"rotation_y": deg_to_rad(mid),
			"width": minf(2.8, bay_w - 0.26),
			"height": 2.78,
			"thickness": 0.12,
			"style": "glass",
			"open_radius": 3.2,
		}))


## Loads the block-kit promenade design (stock/promenade_bay) into a BlockGrid and flushes it synchronously
## so its collision bodies are ready when ONeillStation collects walk bodies.
static func _add_block_interior(root: Node3D, far_end: float) -> bool:
	var design := DesignLibrary.load_ref(BLOCK_PROMENADE_REF)
	if design.is_empty() or not (design.get("grid", null) is Dictionary):
		push_warning("Block promenade design not available: %s" % BLOCK_PROMENADE_REF)
		return false
	var grid := BlockGrid.new()
	grid.name = "PromenadeInterior"
	grid.show_markers = false
	# Floor top in the design is y = 0; sit 1.2 cm over the kit's plaza deck (matching the authored GLB's FL).
	grid.position = Vector3(0.0, PromenadeHubGen.DECK_Y + 0.012, 0.0)
	grid.mesh_cache_ref = BLOCK_PROMENADE_REF
	grid.from_dict(design["grid"] as Dictionary)
	grid.flush()
	for child in grid.get_children():
		var cname := String(child.name)
		if cname.begins_with("Module_"):
			for n in child.find_children("*", "MeshInstance3D", true, false):
				var mi := n as MeshInstance3D
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visibility_range_end = DETAIL_END_M
				mi.visibility_range_end_margin = LOD_MARGIN_M
		elif cname.begins_with("Chunk_"):
			var mi := child.get_node_or_null("Mesh") as MeshInstance3D
			if mi != null:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif cname.begins_with("Fn_"):
			for n in child.find_children("*", "MeshInstance3D", true, false):
				var mi := n as MeshInstance3D
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visibility_range_end = far_end
				mi.visibility_range_end_margin = LOD_MARGIN_M
	root.add_child(grid)
	return true


## Merges every mesh under `tier` into one mesh per material slot, then frees the originals.
static func _merge_tier(root: Node3D, kit: Node3D, tier: String, mats: Dictionary, begin_m: float, end_m: float) -> void:
	var src := kit.find_child(tier, true, false) as Node3D
	if src == null:
		push_warning("Promenade kit has no %s" % tier)
		return
	var tools := {}
	for node in src.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := _xform_to(mi, kit)
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(s)
			var key := mat.resource_name if mat != null else ""
			if not mats.has(key):
				push_warning("Promenade kit: no material for slot '%s' on %s" % [key, mi.name])
				continue
			if not tools.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[key] = st
			(tools[key] as SurfaceTool).append_from(mi.mesh, s, xf)

	# One shared box, so all materials of a tier switch at the same distance.
	var box := AABB(Vector3(-HUB_RADIUS_M, -8.0, -HUB_RADIUS_M), Vector3(HUB_RADIUS_M * 2.0, 48.0, HUB_RADIUS_M * 2.0))
	for key in tools.keys():
		var out := MeshInstance3D.new()
		out.name = "Kit%s_%s" % [tier, key]
		out.mesh = (tools[key] as SurfaceTool).commit()
		out.material_override = mats[key]
		out.custom_aabb = box
		out.visibility_range_begin = begin_m
		out.visibility_range_end = end_m
		out.visibility_range_begin_margin = LOD_MARGIN_M if begin_m > 0.0 else 0.0
		out.visibility_range_end_margin = LOD_MARGIN_M if end_m > 0.0 else 0.0
		root.add_child(out)
	src.get_parent().remove_child(src)
	src.free()


## Transform of `node` relative to `top`, without either being in the tree.
static func _xform_to(node: Node3D, top: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != top:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Everything the GLB does not carry: glows, blob shadows, parked craft, lights, labels and people.
static func _dress(root: Node3D, seed_val: int, gangway: BoardingGangway, interior := false, is_block := false) -> void:
	var y := PromenadeHubGen.DECK_Y
	if interior:
		_dress_interior(root, seed_val, gangway, is_block)
		return
	var warm := Color(1.0, 0.90, 0.62, 0.80)
	var halos: Array[Dictionary] = []
	var sh_xf: Array[Transform3D] = []
	var sh_a: Array[float] = []

	for i in range(PromenadeHubGen.BRIDGE_COUNT):
		if i == 2:
			continue  # no lamp here: the rail spur passes overhead
		var a := TAU * (float(i) + 0.5) / float(PromenadeHubGen.BRIDGE_COUNT)
		var r := PromenadeHubGen.PLAZA_R - 3.0
		halos.append({"pos": Vector3(sin(a) * r, y + 5.25, cos(a) * r), "size": 2.6, "color": warm, "pulse_speed": 0.0, "phase": 0.0})
	halos.append({"pos": Vector3(24.45, y + 16.4, -3.0), "size": 3.2, "color": Color(0.28, 0.90, 1.0, 0.9), "pulse_speed": 1.9, "phase": 1.1})
	halos.append({"pos": Vector3(17.65, y + 16.5, 19.2), "size": 4.2, "color": Color(1.0, 0.22, 0.14, 0.95), "pulse_speed": 2.4, "phase": 0.4})

	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			sh_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(5.4, 1.0, 5.4)), Vector3(sx * 10.5, y + 0.04, sz * 10.5)))
			sh_a.append(0.36)
			sh_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.6, 1.0, 1.9)), Vector3(sx * 14.2, y + 0.05, sz * 6.4)))
			sh_a.append(0.42)

	PromenadeHubGen._spawn_outer_pad_vehicles(root, sh_xf, sh_a)
	GlowHaloLib.build_halos(root, "PromenadeHalos", halos)
	GlowHaloLib.build_blob_shadows(root, "PromenadeBlobShadows", sh_xf, sh_a)
	PromenadeHubGen._add_storefront_fill_lights(root)
	_add_label(root, "GangwayMouthSign", "BERTH A-1 // CORVETTE ACCESS", Vector3(0.0, y + 4.2 + 2.95, 20.6), 34, Color(0.42, 0.96, 1.0))
	var berth_sign := _add_label(gangway.vestibule(), "AirlockVestibuleSign", "BERTH A-1 // PRESS [E] TO BOARD CORVETTE",
		Vector3(0.0, 2.42, BoardingGangway.ARM_SECTION + BoardingGangway.VESTIBULE_LEN - 0.28), 32, Color(0.38, 0.98, 0.68))
	berth_sign.double_sided = false  # it can be seen from behind, through the ship's portholes
	root.add_child(PromenadeNPCs.create(seed_val))


## Dressing for the enclosed promenade: its signs and lights are in the model, so only the pad craft,
## a beacon halo on the tower, a few fill lights and the people are added here.
static func _dress_interior(root: Node3D, seed_val: int, gangway: BoardingGangway, is_block := false) -> void:
	var y := PromenadeHubGen.DECK_Y
	var sh_xf: Array[Transform3D] = []
	var sh_a: Array[float] = []
	PromenadeHubGen._spawn_outer_pad_vehicles(root, sh_xf, sh_a)
	GlowHaloLib.build_blob_shadows(root, "PromenadeBlobShadows", sh_xf, sh_a)
	var halos: Array[Dictionary] = [
		{"pos": _ring(24.6, 24.0, y + 28.3), "size": 3.0, "color": Color(1.0, 0.55, 0.16, 0.95), "pulse_speed": 2.2, "phase": 0.4},
		{"pos": Vector3(0.0, y + 10.4, 0.0), "size": 6.4, "color": Color(1.0, 0.84, 0.62, 0.48), "pulse_speed": 0.0, "phase": 0.0},
		# Warm TNG concourse skylight pendant halos
		{"pos": _ring(24.0, 120.0, y + 8.6), "size": 3.4, "color": Color(1.0, 0.88, 0.68, 0.50), "pulse_speed": 0.0, "phase": 0.0},
		{"pos": _ring(24.0, 210.0, y + 8.6), "size": 3.4, "color": Color(1.0, 0.88, 0.68, 0.50), "pulse_speed": 0.0, "phase": 0.0},
		{"pos": _ring(24.0, 300.0, y + 8.6), "size": 3.4, "color": Color(1.0, 0.88, 0.68, 0.50), "pulse_speed": 0.0, "phase": 0.0},
		# Berth A-1 gantry amber work-flood & cyan approach guide beacons
		{"pos": Vector3(-5.2, y + 14.2, 34.0), "size": 3.0, "color": Color(1.0, 0.72, 0.28, 0.82), "pulse_speed": 0.0, "phase": 0.0},
		{"pos": Vector3( 5.2, y + 14.2, 34.0), "size": 3.0, "color": Color(1.0, 0.72, 0.28, 0.82), "pulse_speed": 0.0, "phase": 0.0},
		{"pos": Vector3(-3.8, y + 15.6, 56.0), "size": 2.4, "color": Color(0.28, 0.90, 1.0, 0.85), "pulse_speed": 1.8, "phase": 0.0},
		{"pos": Vector3( 3.8, y + 15.6, 56.0), "size": 2.4, "color": Color(0.28, 0.90, 1.0, 0.85), "pulse_speed": 1.8, "phase": 0.6},
	]
	GlowHaloLib.build_halos(root, "PromenadeHalos", halos)
	# Eight at most: the mobile renderer lights a mesh with up to eight omni lights.
	# Warm TNG lounge/concourse key lights + raking amber Berth A-1 gantry floodlights to pop Aztec ship normals!
	var lights := [
		{"name": "Light_LoungeHigh", "pos": Vector3(0.0, y + 7.4, 0.0), "col": Color(1.0, 0.84, 0.64), "range": 18.0, "energy": 1.35},
		{"name": "Light_BerthHall", "pos": Vector3(0.0, y + 9.2, 27.0), "col": Color(0.92, 0.96, 1.0), "range": 18.0, "energy": 1.20},
		{"name": "Light_GangwayMid", "pos": Vector3(0.0, y + 12.2, 42.0), "col": Color(0.78, 0.94, 1.0), "range": 18.0, "energy": 1.25},
		{"name": "Light_BerthGantryFlood", "pos": Vector3(0.0, y + 18.5, 62.0), "col": Color(1.0, 0.78, 0.44), "range": 34.0, "energy": 1.85},
	]
	if not is_block:
		lights.append_array([
			{"name": "Light_LoungeBar", "pos": Vector3(0.0, y + 2.8, 0.0), "col": Color(1.0, 0.74, 0.84), "range": 9.0, "energy": 1.0},
			{"name": "Light_CosmoMart", "pos": _ring(19.8, 207.0, y + 3.0), "col": Color(0.90, 1.0, 0.94), "range": 9.0, "energy": 1.0},
			{"name": "Light_Outfitter", "pos": _ring(19.8, 117.0, y + 3.0), "col": Color(0.84, 0.95, 1.0), "range": 9.0, "energy": 1.0},
			{"name": "Light_Drydock", "pos": _ring(19.8, 23.0, y + 3.0), "col": Color(1.0, 0.86, 0.62), "range": 9.0, "energy": 1.0},
		])
	for ld in lights:
		var omni := OmniLight3D.new()
		omni.name = String(ld["name"])
		omni.position = ld["pos"]
		omni.light_color = ld["col"]
		omni.light_energy = float(ld.get("energy", 1.0))
		omni.omni_range = float(ld["range"])
		omni.shadow_enabled = false
		root.add_child(omni)
	var berth_sign := _add_label(gangway.vestibule(), "AirlockVestibuleSign", "BERTH A-1 // PRESS [E] TO BOARD CORVETTE",
		Vector3(0.0, 2.42, BoardingGangway.ARM_SECTION + BoardingGangway.VESTIBULE_LEN - 0.28), 32, Color(0.38, 0.98, 0.68))
	berth_sign.double_sided = false
	root.add_child(PromenadeNPCs.create(seed_val, true, is_block))


## Building boxes for ships flying in the habitat (StationFlightVolume city format: u0, u1, z0, z1, top),
## for the enclosed promenade: the ring, the Berth A-1 hall and the control tower.
static func flight_boxes(u_c: float, z_c_m: float, deck_h_m: float, hub_r_m: float) -> Array[PackedFloat32Array]:
	var out: Array[PackedFloat32Array] = []
	if not USE_BLOCK_PROMENADE and not ResourceLoader.exists(INTERIOR_PATH):
		return out
	var t := _ring(24.6, 24.0, 0.0)
	for b: Array in [[-37.6, 37.6, -37.6, 37.6, 9.9], [-6.8, 6.8, 17.0, 37.0, 16.9], [t.x - 5.3, t.x + 5.3, t.z - 5.3, t.z + 5.3, 28.6]]:
		out.append(PackedFloat32Array([u_c + float(b[0]) / hub_r_m, u_c + float(b[1]) / hub_r_m,
			z_c_m + float(b[2]), z_c_m + float(b[3]), deck_h_m + float(b[4])]))
	return out


static func _add_label(root: Node3D, label_name: String, text: String, pos: Vector3, font_size: int, col: Color) -> Label3D:
	var lbl := Label3D.new()
	lbl.name = label_name
	lbl.text = text
	lbl.position = pos
	lbl.rotation.y = PI
	lbl.font_size = font_size
	lbl.pixel_size = 0.0085
	lbl.outline_size = 6
	lbl.modulate = col
	root.add_child(lbl)
	return lbl
