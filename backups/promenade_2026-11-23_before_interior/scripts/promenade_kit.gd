extends RefCounted
## Builds the promenade from assets/models/promenade_kit.glb (made by
## tools/build_promenade_kit_blender.py from the StationSpec layout values).
##
## Same call and result as PromenadeHubGen.build, plus "rail_hook": where a generated rail line
## should join the station spur. Falls back to PromenadeHubGen if the kit cannot be loaded.

const KIT_PATH := "res://assets/models/promenade_kit.glb"
const USE_KIT := true  # false brings back the old procedural hub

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

	_dress(root, seed_val, gangway)

	var y := PromenadeHubGen.DECK_Y
	var stations: Array[Dictionary] = [
		{
			"id": "goods",
			"label": "%s Provisions\n[E] Trade Commodities" % station_name,
			"local_pos": anchor_xform * Vector3(-18.5, y + 0.8, -3.0),
		},
		{
			"id": "parts",
			"label": "Coalition Ship Outfitter\n[E] Ship Outfitting",
			"local_pos": anchor_xform * Vector3(18.5, y + 0.8, -3.0),
		},
		{
			"id": "bar",
			"label": "%s Lounge\n[E] BBS Missions" % station_name,
			"local_pos": anchor_xform * Vector3(-13.5, y + 0.8, 14.5),
		},
		{
			"id": "repair",
			"label": "Coalition Fuel + Repair\n[E] Hull & Shields",
			"local_pos": anchor_xform * Vector3(13.5, y + 0.8, 14.5),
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
static func _dress(root: Node3D, seed_val: int, gangway: BoardingGangway) -> void:
	var y := PromenadeHubGen.DECK_Y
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
