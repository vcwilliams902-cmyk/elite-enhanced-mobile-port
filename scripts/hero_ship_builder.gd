class_name HeroShipBuilder
extends RefCounted

## Reusable 5-deck Hero Ship interior, exterior cutout, canopy glass, hardpoint,
## and lighting builder shared by both ONeillPromenade (parked) and SpacePlayground (flight).

const SHAFT_X := 0.0
const SHAFT_Z := 1.6
const SHAFT_HALF := 0.88

## The hull and drive as kit blocks (tools/make_hero_ship_designs.gd), drawn in hero_ship.glb's own frame in place of
## its meshes. USE_HERO_V2_GLB draws the Blender 5.3 Aztec + Retractable TIE-Wing Hero Ship v2 by default.
const USE_HERO_V2_GLB := true
const HERO_V2_GLB := "res://assets/models/ships/hero_ship_v2.glb"
const USE_BLOCK_HULL := true
const BLOCK_HULL_REF := "stock/hero_hull"
const BLOCK_DRIVE_REF := "stock/hero_drive"
const BLOCK_RINGS_REF := "stock/hero_rings"
const RINGS_SWEEP_DEG := -18.0  # tilts the twin Alcubierre rings forward toward the nose ('<--//-')
## Renders and tests can ask for the glb hull or block-kit hull explicitly.
static var force_glb := false
static var force_block_hull := false

const CUTOUT_HULL_SHADER := preload("res://shaders/ship_hull_cutout.gdshader")
const CANOPY_GLASS_SHADER := preload("res://shaders/ship_canopy_glass.gdshader")

const HIDDEN_GLB_NODES := [
	"Human_Scale_Ref_Interior_Floor2",
	"Floor1_Engineering_Deck",
	"Floor2_Cargo_Deck",
	"Floor3_LivingSpace_Deck",
	"Floor4_Quarters_Deck",
	"Floor5_Bridge_Deck",
	"Floor1_Reactor_Base",
	"Floor1_Reactor_Core",
	"Floor2_CargoCrate_1",
	"Floor2_CargoCrate_2",
	"Floor2_CargoCrate_3",
	"Floor3_Mess_Bench_L",
	"Floor3_Mess_Bench_R",
	"Floor3_Mess_Table",
	"Floor4_Bunk_Port",
	"Floor4_Bunk_Starboard",
	"Floor5_CoPilot_Seat",
	"Floor5_Helm_Console",
	"Floor5_Pilot_Seat",
	"Interior_LiftShaft_Frame",
	"Interior_LiftShaft_CoreGlow",
	"HeroShip_Docking_Collar",
]


static func setup_ship(
	ship_inst: Node3D,
	palette: PaletteResource = null,
	options: Dictionary = {}
) -> Dictionary:
	var add_landing_gear: bool = bool(options.get("add_landing_gear", true))
	var airlock_open: bool = bool(options.get("airlock_open", false))
	var add_pad_shadow: bool = bool(options.get("add_pad_shadow", true))
	var enable_col: bool = bool(options.get("enable_interior_collision", false))
	var skip_legacy_interior: bool = bool(options.get("skip_legacy_interior", true))
	var closed_exterior_hull: bool = bool(options.get("closed_exterior_hull", true))

	var st_tint := palette.shadow_tint if palette != null else Color(0.20, 0.28, 0.56)

	var hull_cutout_mat := ShaderMaterial.new()
	hull_cutout_mat.shader = CUTOUT_HULL_SHADER
	hull_cutout_mat.set_shader_parameter("albedo_color", Color(0.86, 0.88, 0.90))
	hull_cutout_mat.set_shader_parameter("shadow_tint", st_tint)
	hull_cutout_mat.set_shader_parameter("glass_reflectivity", 0.55)
	hull_cutout_mat.set_shader_parameter("enable_cutouts", not closed_exterior_hull)

	var spine_cutout_mat := ShaderMaterial.new()
	spine_cutout_mat.shader = CUTOUT_HULL_SHADER
	spine_cutout_mat.set_shader_parameter("albedo_color", Color(0.16, 0.36, 0.76))
	spine_cutout_mat.set_shader_parameter("shadow_tint", st_tint)
	spine_cutout_mat.set_shader_parameter("glass_reflectivity", 0.32)
	spine_cutout_mat.set_shader_parameter("enable_cutouts", not closed_exterior_hull)
	spine_cutout_mat.set_shader_parameter("cut_bridge_spine", not closed_exterior_hull)

	var canopy_mat := ShaderMaterial.new()
	canopy_mat.shader = CANOPY_GLASS_SHADER
	canopy_mat.set_shader_parameter("tint_color", Color(0.12, 0.44, 0.68) if closed_exterior_hull else Color(0.16, 0.56, 0.78))
	canopy_mat.set_shader_parameter("base_alpha", 0.82 if closed_exterior_hull else 0.14)
	canopy_mat.set_shader_parameter("fresnel_alpha", 0.96 if closed_exterior_hull else 0.48)
	canopy_mat.set_shader_parameter("glint_strength", 0.75 if closed_exterior_hull else 0.55)

	var alcubierre_mat := PS2MaterialLib.make_material(
		Color(0.28, 0.88, 1.0), null, Vector2.ONE, Color(0.28, 0.88, 1.0), 1.65, st_tint
	)
	var reactor_mat := PS2MaterialLib.make_material(
		Color(0.28, 0.88, 1.0), null, Vector2.ONE, Color(0.28, 0.88, 1.0), 1.75, st_tint
	)
	var drive_glow_mat := PS2MaterialLib.make_material(
		Color(0.32, 0.86, 1.0), null, Vector2.ONE, Color(0.32, 0.86, 1.0), 1.85, st_tint
	)

	var grate_tex := PS2MaterialLib.make_grid_texture(
		Color(0.32, 0.36, 0.44), Color(0.18, 0.22, 0.30), 128, 16
	)
	var wood_tex := PS2MaterialLib.make_grid_texture(
		Color(0.80, 0.66, 0.50), Color(0.68, 0.54, 0.40), 128, 32
	)
	var panel_tex := PS2MaterialLib.make_panel_texture(
		Color(0.92, 0.93, 0.95), Color(0.66, 0.72, 0.82), Color(0.50, 0.56, 0.68)
	)

	var mat_map := {
		"HS_Hull_Cobalt": PS2MaterialLib.make_material(Color(0.16, 0.36, 0.76), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.32, false, true),
		"HS_Hull_Silver": PS2MaterialLib.make_material(Color(0.86, 0.88, 0.90), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.55, false, true),
		"HS_Alcubierre_Cyan": alcubierre_mat,
		"HS_Dark_Metal": PS2MaterialLib.make_material(Color(0.20, 0.24, 0.32), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.40, false, true),
		"HS_Deck_Grate": PS2MaterialLib.make_material(Color(0.42, 0.46, 0.54), grate_tex, Vector2(3, 3), Color.BLACK, 0.0, st_tint),
		"HS_Accent_Amber": PS2MaterialLib.make_material(Color(0.92, 0.54, 0.16), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.25, false, true),
		"HS_Living_Warm": PS2MaterialLib.make_material(Color(0.84, 0.70, 0.54), wood_tex, Vector2(3, 3), Color.BLACK, 0.0, st_tint, false, 0.0, 0.0, false, true),
		"HS_Canopy_Glass": canopy_mat,
	}

	_apply_ship_mats_recursive(ship_inst, mat_map, hull_cutout_mat, spine_cutout_mat, canopy_mat, reactor_mat, drive_glow_mat)
	if USE_BLOCK_HULL and not force_glb:
		_add_block_hull(ship_inst, canopy_mat, alcubierre_mat, drive_glow_mat)

	if add_landing_gear:
		_build_landing_gear(ship_inst, mat_map["HS_Dark_Metal"], mat_map["HS_Hull_Silver"])

	if add_pad_shadow:
		var sh_xforms: Array[Transform3D] = [
			Transform3D(Basis.IDENTITY.scaled(Vector3(26.0, 1.0, 26.0)), Vector3(0.0, -8.84, 0.0)),
		]
		var sh_alphas: Array[float] = [0.58]
		GlowHaloLib.build_blob_shadows(ship_inst, "ShipPadShadow", sh_xforms, sh_alphas)

	var ship_halos: Array[Dictionary] = [
		{"pos": Vector3(0.0, -8.2, 0.0), "size": 7.2, "color": Color(0.32, 0.86, 1.0, 0.88), "pulse_speed": 2.4, "phase": 0.0},
		{"pos": Vector3(-4.4, -7.2, 0.0), "size": 4.2, "color": Color(0.32, 0.86, 1.0, 0.78), "pulse_speed": 2.4, "phase": 0.5},
		{"pos": Vector3(4.4, -7.2, 0.0), "size": 4.2, "color": Color(0.32, 0.86, 1.0, 0.78), "pulse_speed": 2.4, "phase": 1.0},
		{"pos": Vector3(0.0, -1.0, -12.55), "size": 3.4, "color": Color(0.28, 0.88, 1.0, 0.65), "pulse_speed": 1.6, "phase": 0.2},
		{"pos": Vector3(-10.87, -1.0, 6.28), "size": 3.4, "color": Color(0.28, 0.88, 1.0, 0.65), "pulse_speed": 1.6, "phase": 1.4},
		{"pos": Vector3(10.87, -1.0, 6.28), "size": 3.4, "color": Color(0.28, 0.88, 1.0, 0.65), "pulse_speed": 1.6, "phase": 2.6},
	]
	var halos_node := GlowHaloLib.build_halos(ship_inst, "ShipThrusterHalos", ship_halos)

	var upgrades := _build_ship_upgrade_hardpoints(ship_inst, st_tint)
	if skip_legacy_interior:
		var mat_cobalt: Material = mat_map["HS_Hull_Cobalt"]
		var mat_silver: Material = mat_map["HS_Hull_Silver"]
		var mat_dark: Material = mat_map["HS_Dark_Metal"]
		var mat_amber: Material = mat_map["HS_Accent_Amber"]
		var mat_cyan_glow := PS2MaterialLib.make_material(Color(0.28, 0.90, 1.0), null, Vector2.ONE, Color(0.28, 0.90, 1.0), 1.65, st_tint)
		var mat_amber_glow := PS2MaterialLib.make_material(Color(1.0, 0.68, 0.22), null, Vector2.ONE, Color(1.0, 0.68, 0.22), 1.5, st_tint)
		_build_docking_collar_ring(ship_inst, 3.6, mat_cobalt, mat_silver, mat_dark, mat_amber, mat_cyan_glow)
		if closed_exterior_hull:
			# Solid sealed exterior airlock blast door + glowing amber docking hatch frame + solid hull collision
			_add_part_box(ship_inst, "ExteriorAirlockHatch", Vector3(0.0, 3.6 + 1.43, 5.58), Vector3(3.4, 2.76, 0.24), mat_cobalt)
			_add_part_box(ship_inst, "ExteriorAirlockSeam", Vector3(0.0, 3.6 + 1.43, 5.72), Vector3(0.12, 2.55, 0.08), mat_amber_glow)
			_add_part_box(ship_inst, "ExteriorAirlockCross", Vector3(0.0, 3.6 + 1.43, 5.72), Vector3(3.15, 0.12, 0.08), mat_cyan_glow)
			var ext_col := StaticBody3D.new()
			ext_col.name = "ClosedHullExteriorCollision"
			ship_inst.add_child(ext_col)
			_add_col_box(ext_col, Vector3(0.0, 3.6 + 1.43, 5.55), Vector3(4.2, 3.2, 0.6))
			_add_col_box(ext_col, Vector3(0.0, 6.5, 0.0), Vector3(9.4, 15.0, 9.4))
		return {
			"upgrades": upgrades,
			"reactor_mat": reactor_mat,
			"reactor_light": null,
			"cargo_crates": [],
			"alcubierre_mat": alcubierre_mat,
			"drive_glow_mat": drive_glow_mat,
			"thruster_halos": halos_node,
			"holo_starmap": null,
			"interactables": [],
		}
	var arch_refs := _build_walkable_interior(
		ship_inst, st_tint, mat_map, canopy_mat, panel_tex, airlock_open, enable_col
	)

	var interactables: Array[Dictionary] = [
		{
			"id": "ship_log",
			"label": "SHIP LOG & DCT CODEX\n[E] Open Ship Log",
			"local_pos": Vector3(0.0, 8.2, -1.0),
			"radius": 2.8,
		},
		{
			"id": "ship_helm",
			"label": "BRIDGE HELM CONSOLE\n[E] Course Plotter & Flight",
			"local_pos": Vector3(0.0, 15.3, -1.2),
			"radius": 3.0,
		},
	]

	return {
		"upgrades": upgrades,
		"reactor_mat": reactor_mat,
		"reactor_light": arch_refs["reactor_light"],
		"cargo_crates": arch_refs["cargo_crates"],
		"alcubierre_mat": alcubierre_mat,
		"drive_glow_mat": drive_glow_mat,
		"thruster_halos": halos_node,
		"holo_starmap": arch_refs["holo_starmap"],
		"interactables": interactables,
	}


static func sync_from_game_state(refs: Dictionary) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var gs: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	if gs == null:
		return

	var upgrades: Dictionary = refs.get("upgrades", {})
	for ukey in upgrades.keys():
		var grp := upgrades[ukey] as Node3D
		if grp != null:
			grp.visible = bool(gs.call("is_upgrade_owned", String(ukey)))

	var hull_ratio := float(gs.call("hull_ratio"))
	var shield_ratio := float(gs.call("shield_ratio"))
	var cargo_dict: Dictionary = gs.get("cargo")
	update_ship_systems(refs, hull_ratio, shield_ratio, cargo_dict)


static func update_ship_systems(
	refs: Dictionary,
	hull_ratio: float,
	shield_ratio: float,
	cargo_dict: Dictionary
) -> void:
	var r_mat := refs.get("reactor_mat", null) as ShaderMaterial
	var r_light := refs.get("reactor_light", null) as OmniLight3D
	var health := clampf(minf(hull_ratio, shield_ratio * 0.6 + 0.4), 0.0, 1.0)
	var col := Color(0.28, 0.88, 1.0)
	var energy := 1.75
	if health < 0.35:
		col = Color(1.0, 0.24, 0.16)
		energy = 1.05
	elif health < 0.72:
		col = Color(1.0, 0.64, 0.22)
		energy = 1.35
	if r_mat != null:
		r_mat.set_shader_parameter("albedo_color", col)
		r_mat.set_shader_parameter("emission_color", col)
		r_mat.set_shader_parameter("emission_energy", energy)
	if r_light != null:
		r_light.light_color = col
		r_light.light_energy = 0.75 + 0.45 * health

	var crates: Array = refs.get("cargo_crates", [])
	for c in crates:
		var item_name: String = String(c["item"])
		var node := c["node"] as Node3D
		if node != null:
			node.visible = int(cargo_dict.get(item_name, 0)) > 0


static func _apply_ship_mats_recursive(
	node: Node,
	mat_map: Dictionary,
	hull_cutout_mat: Material,
	spine_cutout_mat: Material,
	canopy_mat: Material,
	reactor_mat: Material,
	drive_glow_mat: Material
) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for hidden_name: String in HIDDEN_GLB_NODES:
			if hidden_name in mi.name:
				mi.visible = false
				return
		if mi.name == "Floor1_Reactor_Core":
			mi.material_override = reactor_mat
			return
		if mi.name == "HeroShip_Hull":
			mi.material_override = hull_cutout_mat
			return
		if mi.name == "HeroShip_Dorsal_Spine":
			mi.material_override = spine_cutout_mat
			return
		if mi.name == "HeroShip_Bridge_Canopy":
			mi.material_override = canopy_mat
			return
		if ("Drive_Glow" in mi.name) or ("Thruster" in mi.name and "Glow" in mi.name):
			mi.material_override = drive_glow_mat
			return
		if mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var orig := mi.get_active_material(si)
				var mname := orig.resource_name if orig != null else ""
				if mat_map.has(mname):
					mi.set_surface_override_material(si, mat_map[mname])
	for child in node.get_children():
		_apply_ship_mats_recursive(child, mat_map, hull_cutout_mat, spine_cutout_mat, canopy_mat, reactor_mat, drive_glow_mat)


## Hides the glb's meshes and draws the block hull and drive in their place. The glows keep the ship's own pulsing
## materials (reserved paints neon_drive / neon_coil) and the canopy its glass. The drive grid's name starts with
## "Alcubierre_" so the ship windows still see the rings and engines, as they did the glb's.
static func _add_block_hull(ship_inst: Node3D, canopy_mat: Material, alcubierre_mat: Material, drive_glow_mat: Material) -> void:
	# Assemble the modular Blender 5.3 Aztec ship (either default Coalition Wedge or player's Dry Dock refit!)
	var tree := Engine.get_main_loop() as SceneTree
	var gs: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	var custom_cfg: Dictionary = gs.get("ship_config") if (gs != null and gs.get("ship_config") is Dictionary) else {}
	if USE_HERO_V2_GLB and not force_block_hull:
		var cfg := custom_cfg if not custom_cfg.is_empty() else ShipCreatorCatalog.default_config()
		var overrides := {"pr_glass": canopy_mat, "neon_drive": drive_glow_mat, "neon_coil": alcubierre_mat}
		var assembled := ShipCreatorCatalog.build_ship_node(cfg, overrides)
		if assembled != null and assembled.get_child_count() > 0:
			for node in ship_inst.find_children("*", "MeshInstance3D", true, false):
				(node as MeshInstance3D).visible = false
			for child in assembled.get_children():
				assembled.remove_child(child)
				ship_inst.add_child(child)
			assembled.free()
			set_ring_fold(ship_inst, 1.0)  # start retracted in TIE-wing stance on Berth A-1
			return
	var hull := DesignLibrary.load_ref(BLOCK_HULL_REF)
	var drive := DesignLibrary.load_ref(BLOCK_DRIVE_REF)
	if not (hull.get("grid", null) is Dictionary) or not (drive.get("grid", null) is Dictionary):
		push_warning("Block hero hull not available; using the glb")
		return
	for node in ship_inst.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).visible = false
	for spec: Array in [["BlockHull", hull, {"pr_glass": canopy_mat}, BLOCK_HULL_REF],
			["Alcubierre_BlockDrive", drive, {"neon_drive": drive_glow_mat, "neon_coil": alcubierre_mat}, BLOCK_DRIVE_REF]]:
		var grid := BlockGrid.new()
		grid.name = String(spec[0])
		grid.collision_enabled = false   # the ship keeps its simple collision boxes
		grid.show_markers = false
		grid.material_overrides = spec[2]
		grid.mesh_cache_ref = String(spec[3])
		grid.from_dict((spec[1] as Dictionary)["grid"] as Dictionary)
		grid.flush()
		ship_inst.add_child(grid)
	var rings := DesignLibrary.load_ref(BLOCK_RINGS_REF)
	if rings.get("grid", null) is Dictionary:
		var rgrid := BlockGrid.new()
		rgrid.name = "Alcubierre_BlockRings"
		rgrid.collision_enabled = false
		rgrid.show_markers = false
		rgrid.material_overrides = {"neon_drive": drive_glow_mat, "neon_coil": alcubierre_mat}
		rgrid.mesh_cache_ref = BLOCK_RINGS_REF
		rgrid.position = Vector3(0.0, 0.8, 0.0)
		rgrid.rotation_degrees = Vector3(RINGS_SWEEP_DEG, 0.0, 0.0)
		rgrid.from_dict(rings["grid"] as Dictionary)
		rgrid.flush()
		ship_inst.add_child(rgrid)


## Smoothly telescopes Hero Ship v2's Alcubierre warp rings (0.0 = full 360-deg ring, 1.0 = retracted TIE-wings).
static func set_ring_fold(ship_inst: Node3D, fold_t: float) -> void:
	if ship_inst == null:
		return
	var deg := clampf(fold_t, 0.0, 1.0) * 60.0
	var arc_st := ship_inst.find_child("Alcubierre_ArcStarboardTop", true, false) as Node3D
	var arc_sb := ship_inst.find_child("Alcubierre_ArcStarboardBot", true, false) as Node3D
	var arc_pt := ship_inst.find_child("Alcubierre_ArcPortTop", true, false) as Node3D
	var arc_pb := ship_inst.find_child("Alcubierre_ArcPortBot", true, false) as Node3D
	if arc_st != null:
		arc_st.rotation_degrees = Vector3(0.0, -deg, 0.0)
	if arc_sb != null:
		arc_sb.rotation_degrees = Vector3(0.0, deg, 0.0)
	if arc_pt != null:
		arc_pt.rotation_degrees = Vector3(0.0, deg, 0.0)
	if arc_pb != null:
		arc_pb.rotation_degrees = Vector3(0.0, -deg, 0.0)


static func _build_landing_gear(ship_inst: Node3D, leg_mat: Material, foot_mat: Material) -> void:
	var gear_root := Node3D.new()
	gear_root.name = "LandingGear"
	ship_inst.add_child(gear_root)
	for i in range(3):
		var a := float(i) * TAU / 3.0 + PI * 0.5
		var top_p := Vector3(cos(a) * 4.8, -4.6, sin(a) * 4.8)
		var bot_p := Vector3(cos(a) * 8.4, -8.85, sin(a) * 8.4)
		var mid := (top_p + bot_p) * 0.5
		var leg := MeshInstance3D.new()
		leg.name = "LandingStrut_%d" % i
		var box := BoxMesh.new()
		box.size = Vector3(0.65, top_p.distance_to(bot_p), 0.85)
		leg.mesh = box
		leg.material_override = leg_mat
		var up_axis := (top_p - bot_p).normalized()
		var side_axis := up_axis.cross(Vector3.UP).normalized()
		if side_axis.length_squared() < 0.01:
			side_axis = Vector3.RIGHT
		var fwd_axis := side_axis.cross(up_axis).normalized()
		leg.transform = Transform3D(Basis(side_axis, up_axis, fwd_axis), mid)
		gear_root.add_child(leg)

		var foot := MeshInstance3D.new()
		foot.name = "LandingPadFoot_%d" % i
		var fbox := BoxMesh.new()
		fbox.size = Vector3(2.2, 0.45, 2.2)
		foot.mesh = fbox
		foot.material_override = foot_mat
		foot.position = bot_p + Vector3(0.0, 0.15, 0.0)
		gear_root.add_child(foot)


static func _add_part_box(
	parent: Node3D,
	p_name: String,
	pos: Vector3,
	size: Vector3,
	mat: Material,
	rot_x: float = 0.0
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = p_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	mi.rotation.x = rot_x
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_col_box(col_body: StaticBody3D, pos: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	col_body.add_child(cs)


static func _add_arch_box(
	vis_parent: Node3D,
	col_body: StaticBody3D,
	p_name: String,
	pos: Vector3,
	size: Vector3,
	mat: Material,
	with_col: bool = true
) -> MeshInstance3D:
	var mi := _add_part_box(vis_parent, p_name, pos, size, mat)
	if with_col and col_body != null:
		_add_col_box(col_body, pos, size)
	return mi


static func _add_deck_sign(parent: Node3D, p_name: String, pos: Vector3, txt: String, rot_y: float = 0.0) -> void:
	var lbl := Label3D.new()
	lbl.name = p_name
	lbl.text = txt
	lbl.position = pos
	lbl.rotation.y = rot_y
	lbl.font_size = 32
	lbl.pixel_size = 0.0085
	lbl.outline_size = 6
	lbl.modulate = Color(0.95, 0.98, 1.0)
	parent.add_child(lbl)


static func _build_ship_upgrade_hardpoints(ship_inst: Node3D, st_tint: Color) -> Dictionary:
	var mat_chrome := PS2MaterialLib.make_material(Color(0.84, 0.88, 0.92), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.78)
	var mat_cobalt := PS2MaterialLib.make_material(Color(0.16, 0.36, 0.76), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.35)
	var mat_amber := PS2MaterialLib.make_material(Color(0.92, 0.54, 0.16), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.25)
	var mat_cyan_glow := PS2MaterialLib.make_material(Color(0.32, 0.92, 1.0), null, Vector2.ONE, Color(0.32, 0.92, 1.0), 1.9, st_tint)
	var mat_amber_glow := PS2MaterialLib.make_material(Color(1.0, 0.70, 0.24), null, Vector2.ONE, Color(1.0, 0.70, 0.24), 1.8, st_tint)

	var root := Node3D.new()
	root.name = "ShipUpgradeHardpoints"
	ship_inst.add_child(root)

	var laser_grp := Node3D.new()
	laser_grp.name = "Upgrade_Laser"
	laser_grp.visible = false
	for sx: float in [-1.0, 1.0]:
		_add_part_box(laser_grp, "LaserPod", Vector3(sx * 7.2, 10.6, -2.0), Vector3(1.8, 3.0, 1.8), mat_cobalt)
		_add_part_box(laser_grp, "LaserBarrelL", Vector3(sx * 7.6, 13.0, -2.2), Vector3(0.35, 3.4, 0.35), mat_chrome)
		_add_part_box(laser_grp, "LaserBarrelR", Vector3(sx * 6.8, 13.0, -2.2), Vector3(0.35, 3.4, 0.35), mat_chrome)
		_add_part_box(laser_grp, "LaserTipL", Vector3(sx * 7.6, 14.8, -2.2), Vector3(0.38, 0.5, 0.38), mat_cyan_glow)
		_add_part_box(laser_grp, "LaserTipR", Vector3(sx * 6.8, 14.8, -2.2), Vector3(0.38, 0.5, 0.38), mat_cyan_glow)
	root.add_child(laser_grp)

	var shield_grp := Node3D.new()
	shield_grp.name = "Upgrade_Shield"
	shield_grp.visible = false
	for i in range(3):
		var a := float(i) * TAU / 3.0 - PI * 0.5
		var p := Vector3(cos(a) * 13.1, 1.2, sin(a) * 13.1)
		var pod := _add_part_box(shield_grp, "ShieldPod_%d" % i, p, Vector3(1.6, 3.8, 2.0), mat_chrome)
		pod.rotation.y = -a
		var em := _add_part_box(shield_grp, "ShieldEmitter_%d" % i, p + Vector3(cos(a) * 0.9, 0.0, sin(a) * 0.9), Vector3(0.6, 2.8, 1.4), mat_amber_glow)
		em.rotation.y = -a
	root.add_child(shield_grp)

	var cargo_grp := Node3D.new()
	cargo_grp.name = "Upgrade_Cargo"
	cargo_grp.visible = false
	for sx: float in [-1.0, 1.0]:
		_add_part_box(cargo_grp, "CargoPod", Vector3(sx * 7.8, 4.0, 2.2), Vector3(2.4, 5.2, 2.8), mat_amber)
		_add_part_box(cargo_grp, "CargoStrapTop", Vector3(sx * 7.8, 5.6, 2.2), Vector3(2.6, 0.6, 3.0), mat_cobalt)
		_add_part_box(cargo_grp, "CargoStrapBot", Vector3(sx * 7.8, 2.4, 2.2), Vector3(2.6, 0.6, 3.0), mat_cobalt)
	root.add_child(cargo_grp)

	var scoop_grp := Node3D.new()
	scoop_grp.name = "Upgrade_Scoop"
	scoop_grp.visible = false
	_add_part_box(scoop_grp, "ScoopCowl", Vector3(0.0, 21.0, -1.9), Vector3(3.0, 4.0, 1.5), mat_chrome, -0.22)
	_add_part_box(scoop_grp, "ScoopTrim", Vector3(0.0, 23.0, -2.1), Vector3(3.4, 0.65, 1.7), mat_amber, -0.22)
	_add_part_box(scoop_grp, "ScoopPlasma", Vector3(0.0, 22.3, -2.4), Vector3(2.3, 1.4, 0.45), mat_cyan_glow, -0.22)
	root.add_child(scoop_grp)

	return {
		"laser": laser_grp,
		"shield": shield_grp,
		"cargo": cargo_grp,
		"scoop": scoop_grp,
	}


static func _build_walkable_interior(
	ship_inst: Node3D,
	st_tint: Color,
	mat_map: Dictionary,
	canopy_mat: Material,
	panel_tex: Texture2D,
	airlock_open: bool,
	enable_col: bool
) -> Dictionary:
	var arch_root := Node3D.new()
	arch_root.name = "ShipInteriorArch"
	ship_inst.add_child(arch_root)

	var col_body: StaticBody3D = null
	if enable_col:
		col_body = StaticBody3D.new()
		col_body.name = "ShipInteriorCollision"
		ship_inst.add_child(col_body)

	var mat_grate: Material = mat_map["HS_Deck_Grate"]
	var mat_warm: Material = mat_map["HS_Living_Warm"]
	var mat_dark: Material = mat_map["HS_Dark_Metal"]
	var mat_cobalt: Material = mat_map["HS_Hull_Cobalt"]
	var mat_amber: Material = mat_map["HS_Accent_Amber"]
	var mat_silver: Material = mat_map["HS_Hull_Silver"]
	var mat_wall_clean := PS2MaterialLib.make_material(Color(0.92, 0.93, 0.96), panel_tex, Vector2(2, 1), Color.BLACK, 0.0, st_tint)
	var mat_wall_eng := PS2MaterialLib.make_material(Color(0.26, 0.30, 0.38), panel_tex, Vector2(2, 1), Color.BLACK, 0.0, st_tint)
	var mat_wall_warm := PS2MaterialLib.make_material(Color(0.88, 0.79, 0.68), panel_tex, Vector2(2, 1), Color.BLACK, 0.0, st_tint)
	var mat_cyan_glow := PS2MaterialLib.make_material(Color(0.28, 0.90, 1.0), null, Vector2.ONE, Color(0.28, 0.90, 1.0), 1.65, st_tint)
	var mat_amber_glow := PS2MaterialLib.make_material(Color(1.0, 0.68, 0.22), null, Vector2.ONE, Color(1.0, 0.68, 0.22), 1.5, st_tint)
	var mat_pink_glow := PS2MaterialLib.make_material(Color(0.95, 0.34, 0.68), null, Vector2.ONE, Color(0.95, 0.34, 0.68), 1.4, st_tint)
	var mat_foliage := PS2MaterialLib.make_material(Color(0.18, 0.64, 0.44), null, Vector2.ONE, Color.BLACK, 0.0, st_tint)

	# 1. Holed Floor Slabs & Perimeter Bulkhead Layout
	var decks := [
		{"name": "F1", "y": 0.0, "w": 10.6, "d": 9.2, "hole": false, "mat": mat_grate, "wall": mat_wall_eng, "door_s": false, "win": "none"},
		{"name": "F2", "y": 3.6, "w": 9.2, "d": 8.2, "hole": true, "mat": mat_grate, "wall": mat_wall_clean, "door_s": true, "win": "none"},
		{"name": "F3", "y": 7.2, "w": 7.8, "d": 7.0, "hole": true, "mat": mat_warm, "wall": mat_wall_warm, "door_s": false, "win": "living"},
		{"name": "F4", "y": 10.8, "w": 6.2, "d": 5.6, "hole": true, "mat": mat_warm, "wall": mat_wall_warm, "door_s": false, "win": "quarters"},
		{"name": "F5", "y": 14.4, "w": 4.6, "d": 4.4, "hole": true, "mat": mat_grate, "wall": mat_dark, "door_s": false, "win": "bridge"},
	]

	for dk in decks:
		var dname: String = String(dk["name"])
		var y: float = float(dk["y"])
		var w: float = float(dk["w"])
		var d: float = float(dk["d"])
		var hw := w * 0.5
		var hd := d * 0.5
		var th := 0.22
		var fmat: Material = dk["mat"]
		var wmat: Material = dk["wall"]

		if not bool(dk["hole"]):
			_add_arch_box(arch_root, col_body, dname + "_Floor", Vector3(0.0, y, 0.0), Vector3(w, th, d), fmat, true)
		else:
			var h_min_z := SHAFT_Z - SHAFT_HALF
			var h_max_z := SHAFT_Z + SHAFT_HALF
			var front_d := h_min_z + hd
			if front_d > 0.05:
				_add_arch_box(arch_root, col_body, dname + "_FloorF", Vector3(0.0, y, -hd + front_d * 0.5), Vector3(w, th, front_d), fmat, true)
			var back_d := hd - h_max_z
			if back_d > 0.05:
				_add_arch_box(arch_root, col_body, dname + "_FloorB", Vector3(0.0, y, h_max_z + back_d * 0.5), Vector3(w, th, back_d), fmat, true)
			var side_w := hw - SHAFT_HALF
			var h_len := minf(SHAFT_HALF * 2.0, hd - h_min_z)
			if side_w > 0.05 and h_len > 0.05:
				var hz_mid := h_min_z + h_len * 0.5
				_add_arch_box(arch_root, col_body, dname + "_FloorL", Vector3(-SHAFT_HALF - side_w * 0.5, y, hz_mid), Vector3(side_w, th, h_len), fmat, true)
				_add_arch_box(arch_root, col_body, dname + "_FloorR", Vector3(SHAFT_HALF + side_w * 0.5, y, hz_mid), Vector3(side_w, th, h_len), fmat, true)

			# Safety rails around lift shaft cutout (left, right, rear; front -Z open, and F2 rear +Z open to Airlock)
			var ry := y + 0.52
			_add_arch_box(arch_root, col_body, dname + "_ShaftRailL", Vector3(-SHAFT_HALF - 0.04, ry, SHAFT_Z), Vector3(0.08, 0.86, SHAFT_HALF * 2.0), mat_amber, false)
			_add_arch_box(arch_root, col_body, dname + "_ShaftRailR", Vector3(SHAFT_HALF + 0.04, ry, SHAFT_Z), Vector3(0.08, 0.86, SHAFT_HALF * 2.0), mat_amber, false)
			if dname != "F2":
				_add_arch_box(arch_root, col_body, dname + "_ShaftRailB", Vector3(0.0, ry, SHAFT_Z + SHAFT_HALF + 0.04), Vector3(SHAFT_HALF * 2.0, 0.86, 0.08), mat_amber, false)

		# Perimeter bulkheads (3.4m wall height)
		var wall_cy := y + 1.8
		var win_mode: String = String(dk["win"])
		if win_mode == "bridge":
			# Bridge: low front/side sills + canopy ribs + solid aft bulkhead
			_add_arch_box(arch_root, col_body, "F5_SillN", Vector3(0.0, y + 0.48, -hd), Vector3(w, 0.86, 0.20), mat_dark, true)
			_add_arch_box(arch_root, col_body, "F5_SillW", Vector3(-hw, y + 0.48, 0.0), Vector3(0.20, 0.86, d), mat_dark, true)
			_add_arch_box(arch_root, col_body, "F5_SillE", Vector3(hw, y + 0.48, 0.0), Vector3(0.20, 0.86, d), mat_dark, true)
			_add_arch_box(arch_root, col_body, "F5_WallS", Vector3(0.0, wall_cy, hd), Vector3(w, 3.4, 0.22), mat_wall_clean, true)
			# Invisible upper glass boundary colliders so player doesn't walk off bridge sills
			if col_body != null:
				_add_col_box(col_body, Vector3(0.0, y + 2.2, -hd), Vector3(w, 2.4, 0.24))
				_add_col_box(col_body, Vector3(-hw, y + 2.2, 0.0), Vector3(0.24, 2.4, d))
				_add_col_box(col_body, Vector3(hw, y + 2.2, 0.0), Vector3(0.24, 2.4, d))
			# Bridge canopy frame struts
			for sx: float in [-1.0, 1.0]:
				_add_arch_box(arch_root, null, "F5_Strut", Vector3(sx * 1.95, y + 2.1, -hd), Vector3(0.14, 2.7, 0.16), mat_dark, false)
			_add_arch_box(arch_root, col_body, "F5_Roof", Vector3(0.0, 18.0, 0.2), Vector3(w, 0.24, d), mat_dark, true)
		else:
			# Front -Z wall (leave forward viewport strip on Floor 3/4)
			_add_arch_box(arch_root, col_body, dname + "_WallN", Vector3(0.0, wall_cy, -hd - 0.10), Vector3(w, 3.4, 0.20), wmat, true)

			# Side walls (Port -X, Starboard +X)
			if win_mode == "living" or win_mode == "quarters":
				var wz0 := -2.4 if win_mode == "living" else -1.9
				var wz1 := 1.0 if win_mode == "living" else 0.6
				var wy0 := y + (0.90 if win_mode == "living" else 0.90)
				var wy1 := y + (2.55 if win_mode == "living" else 2.10)
				var win_len := wz1 - wz0
				var win_h := wy1 - wy0
				for sx: float in [-1.0, 1.0]:
					var wx := sx * (hw + 0.04)
					var tag := "L" if sx < 0.0 else "R"
					# Fore & aft piers flanking the window cutout
					var f_len := wz0 - (-hd)
					if f_len > 0.05:
						_add_arch_box(arch_root, col_body, dname + "_Wall" + tag + "F", Vector3(wx, wall_cy, -hd + f_len * 0.5), Vector3(0.22, 3.4, f_len), wmat, true)
					var b_len := hd - wz1
					if b_len > 0.05:
						_add_arch_box(arch_root, col_body, dname + "_Wall" + tag + "B", Vector3(wx, wall_cy, wz1 + b_len * 0.5), Vector3(0.22, 3.4, b_len), wmat, true)
					# Sill below window & header above window
					var sill_h := wy0 - y
					_add_arch_box(arch_root, col_body, dname + "_Sill" + tag, Vector3(wx, y + sill_h * 0.5, (wz0 + wz1) * 0.5), Vector3(0.22, sill_h, win_len), wmat, true)
					var head_h := (y + 3.4) - wy1
					_add_arch_box(arch_root, col_body, dname + "_Head" + tag, Vector3(wx, wy1 + head_h * 0.5, (wz0 + wz1) * 0.5), Vector3(0.22, head_h, win_len), wmat, true)
					# Transparent window glass pane + physical window barrier
					_add_arch_box(arch_root, col_body, dname + "_Glass" + tag, Vector3(wx, (wy0 + wy1) * 0.5, (wz0 + wz1) * 0.5), Vector3(0.06, win_h, win_len), canopy_mat, true)
			else:
				_add_arch_box(arch_root, col_body, dname + "_WallW", Vector3(-hw - 0.10, wall_cy, 0.0), Vector3(0.20, 3.4, d), wmat, true)
				_add_arch_box(arch_root, col_body, dname + "_WallE", Vector3(hw + 0.10, wall_cy, 0.0), Vector3(0.20, 3.4, d), wmat, true)

			# Rear +Z wall (with 3.4m Airlock Tunnel opening on Floor 2)
			if bool(dk["door_s"]):
				var door_w := 3.4
				var wing_w := (w - door_w) * 0.5
				if wing_w > 0.08:
					_add_arch_box(arch_root, col_body, "F2_WallSL", Vector3(-hw + wing_w * 0.5, wall_cy, hd + 0.10), Vector3(wing_w, 3.4, 0.22), wmat, true)
					_add_arch_box(arch_root, col_body, "F2_WallSR", Vector3(hw - wing_w * 0.5, wall_cy, hd + 0.10), Vector3(wing_w, 3.4, 0.22), wmat, true)
				# Door header above 2.75m airlock frame
				_add_arch_box(arch_root, col_body, "F2_AirlockHeader", Vector3(0.0, y + 3.12, hd + 0.10), Vector3(door_w, 0.66, 0.22), mat_cobalt, true)
				# Hollow 1.75m Airlock Tunnel + Exterior Docking Collar (z = 4.10 .. 5.86)
				_add_arch_box(arch_root, col_body, "AirlockTunnelFloor", Vector3(0.0, y, 4.98), Vector3(3.4, 0.22, 1.76), mat_grate, true)
				_add_arch_box(arch_root, col_body, "AirlockTunnelRoof", Vector3(0.0, y + 2.86, 4.98), Vector3(3.6, 0.22, 1.76), mat_dark, true)
				_add_arch_box(arch_root, col_body, "AirlockTunnelL", Vector3(-1.75, y + 1.43, 4.98), Vector3(0.20, 2.86, 1.76), mat_amber, true)
				_add_arch_box(arch_root, col_body, "AirlockTunnelR", Vector3(1.75, y + 1.43, 4.98), Vector3(0.20, 2.86, 1.76), mat_amber, true)
				_build_docking_collar_ring(arch_root, y, mat_cobalt, mat_silver, mat_dark, mat_amber, mat_cyan_glow)
				if not airlock_open:
					_add_arch_box(arch_root, col_body, "AirlockBlastDoor", Vector3(0.0, y + 1.43, 4.35), Vector3(3.3, 2.68, 0.18), mat_cobalt, true)
					_add_arch_box(arch_root, null, "AirlockSealStrip", Vector3(0.0, y + 1.43, 4.24), Vector3(3.1, 0.12, 0.06), mat_amber_glow, false)
					_add_deck_sign(arch_root, "AirlockSealedSign", Vector3(0.0, y + 2.35, 4.20), "AIRLOCK SEALED // ORBIT", PI)
				else:
					_add_deck_sign(arch_root, "AirlockOpenSign", Vector3(0.0, y + 2.35, 4.20), "BERTH A-1 AIRLOCK // OPEN", PI)
			else:
				_add_arch_box(arch_root, col_body, dname + "_WallS", Vector3(0.0, wall_cy, hd + 0.10), Vector3(w, 3.4, 0.20), wmat, true)

	# 2. Hollow Open Mag-Lift / Ladder Shaft (Floors 1..5)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_add_part_box(arch_root, "ShaftCol", Vector3(sx * 0.84, 9.0, SHAFT_Z + sz * 0.84), Vector3(0.10, 18.0, 0.10), mat_silver)
	var rung_y := 0.45
	var rung_i := 0
	while rung_y < 17.6:
		# Place ladder rungs on port (-X) shaft wall so both -Z (decks) and +Z (F2 airlock) stay unobstructed
		_add_part_box(arch_root, "ShaftRung_%d" % rung_i, Vector3(-SHAFT_HALF + 0.06, rung_y, SHAFT_Z), Vector3(0.06, 0.06, 1.10), mat_amber)
		rung_y += 0.45
		rung_i += 1

	if col_body != null:
		var lift_area := Area3D.new()
		lift_area.name = "ShipLiftShaftArea"
		lift_area.collision_layer = 0
		lift_area.collision_mask = 2
		lift_area.position = Vector3(SHAFT_X, 9.0, SHAFT_Z)
		var lcs := CollisionShape3D.new()
		var lbox := BoxShape3D.new()
		lbox.size = Vector3(1.70, 18.2, 1.70)
		lcs.shape = lbox
		lift_area.add_child(lcs)
		lift_area.body_entered.connect(func(body: Node3D) -> void:
			if body is PlayerController:
				(body as PlayerController).enter_ladder()
		)
		lift_area.body_exited.connect(func(body: Node3D) -> void:
			if body is PlayerController:
				(body as PlayerController).exit_ladder()
		)
		ship_inst.add_child(lift_area)

	# 3. Deck-by-Deck Architectural Dressing & Colliders
	# Floor 1 — Engineering
	_add_deck_sign(arch_root, "Sign_F1", Vector3(0.0, 2.85, 4.42), "01 // ENGINEERING", PI)
	_add_arch_box(arch_root, col_body, "F1_Manifold_L", Vector3(-3.8, 1.15, -1.6), Vector3(1.1, 2.1, 3.4), mat_amber, true)
	_add_arch_box(arch_root, col_body, "F1_Manifold_R", Vector3(3.8, 1.15, -1.6), Vector3(1.1, 2.1, 3.4), mat_amber, true)
	_add_part_box(arch_root, "F1_EngStripL", Vector3(-3.2, 3.2, 0.0), Vector3(0.16, 0.08, 6.4), mat_cyan_glow)
	_add_part_box(arch_root, "F1_EngStripR", Vector3(3.2, 3.2, 0.0), Vector3(0.16, 0.08, 6.4), mat_cyan_glow)
	if col_body != null:
		_add_col_box(col_body, Vector3(0.0, 1.7, -1.2), Vector3(2.8, 3.2, 2.8))

	# Floor 2 — Cargo Bay (6 color-coded commodity crates)
	_add_deck_sign(arch_root, "Sign_F2", Vector3(-2.6, 6.45, 3.92), "02 // CARGO BAY", PI)
	_add_part_box(arch_root, "F2_CraneRail", Vector3(0.0, 6.85, -1.2), Vector3(8.4, 0.18, 0.24), mat_amber)
	var crate_specs := [
		{"item": "Food", "node_name": "Floor2_CargoCrate_1", "pos": Vector3(-2.8, 4.4, -1.4), "col": Color(0.32, 0.78, 0.42)},
		{"item": "Textiles", "node_name": "Floor2_CargoCrate_2", "pos": Vector3(-2.8, 4.4, 0.4), "col": Color(0.26, 0.76, 0.88)},
		{"item": "Alloys", "node_name": "Floor2_CargoCrate_3", "pos": Vector3(2.8, 4.4, -1.2), "col": Color(0.92, 0.58, 0.18)},
		{"item": "Computers", "node_name": "Floor2_CargoCrate_4", "pos": Vector3(2.8, 4.4, 0.5), "col": Color(0.22, 0.48, 0.92)},
		{"item": "Luxuries", "node_name": "Floor2_CargoCrate_5", "pos": Vector3(-1.3, 4.4, -2.5), "col": Color(0.92, 0.40, 0.68)},
		{"item": "Artifacts", "node_name": "Floor2_CargoCrate_6", "pos": Vector3(1.3, 4.4, -2.5), "col": Color(0.68, 0.42, 0.94)},
	]
	var cargo_crates: Array[Dictionary] = []
	for sp in crate_specs:
		var item_name: String = String(sp["item"])
		var nname: String = String(sp["node_name"])
		var c_mat := PS2MaterialLib.make_material(sp["col"], null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.15, false, true)
		var existing := ship_inst.get_node_or_null(nname) as MeshInstance3D
		if existing != null:
			existing.material_override = c_mat
			cargo_crates.append({"item": item_name, "node": existing})
		else:
			var mi := _add_part_box(arch_root, nname, sp["pos"], Vector3(1.35, 1.35, 1.35), c_mat)
			cargo_crates.append({"item": item_name, "node": mi})

	# Floor 3 — Living Space (Mess table, Codex terminal, Kitchenette, Nagai planter)
	_add_deck_sign(arch_root, "Sign_F3", Vector3(0.0, 10.05, 3.32), "03 // LIVING SPACE", PI)
	_add_part_box(arch_root, "F3_CodexTerminal", Vector3(0.0, 8.22, -1.0), Vector3(0.75, 0.18, 0.48), mat_cyan_glow)
	_add_arch_box(arch_root, col_body, "F3_KitchenCounter", Vector3(2.8, 7.72, -2.1), Vector3(1.0, 0.95, 2.2), mat_amber, true)
	_add_part_box(arch_root, "F3_KitchenSynth", Vector3(3.15, 8.55, -2.1), Vector3(0.28, 0.65, 1.2), mat_pink_glow)
	_add_arch_box(arch_root, col_body, "F3_Planter", Vector3(-2.9, 7.62, -2.6), Vector3(0.75, 0.70, 0.75), mat_wall_clean, true)
	_add_part_box(arch_root, "F3_PlantLeaves", Vector3(-2.9, 8.32, -2.6), Vector3(1.05, 0.85, 1.05), mat_foliage)
	if col_body != null:
		_add_col_box(col_body, Vector3(0.0, 7.8, -1.0), Vector3(3.2, 1.0, 1.4))

	# Floor 4 — Crew Quarters (Bunks, Bedside strips, Lockers)
	_add_deck_sign(arch_root, "Sign_F4", Vector3(0.0, 13.65, 2.62), "04 // QUARTERS", PI)
	_add_part_box(arch_root, "F4_BedStripL", Vector3(-2.85, 12.15, -0.8), Vector3(0.10, 0.10, 1.9), mat_amber_glow)
	_add_part_box(arch_root, "F4_BedStripR", Vector3(2.85, 12.15, -0.8), Vector3(0.10, 0.10, 1.9), mat_amber_glow)
	_add_arch_box(arch_root, col_body, "F4_Locker", Vector3(0.0, 11.95, -2.4), Vector3(2.2, 2.1, 0.65), mat_cobalt, true)
	if col_body != null:
		_add_col_box(col_body, Vector3(-2.1, 11.4, -0.8), Vector3(1.2, 1.0, 2.3))
		_add_col_box(col_body, Vector3(2.1, 11.4, -0.8), Vector3(1.2, 1.0, 2.3))

	# Floor 5 — Bridge (Helm multi-screen strips + Miniature 3D Holo-Starmap Projector)
	_add_deck_sign(arch_root, "Sign_F5", Vector3(0.0, 17.15, 2.02), "05 // BRIDGE", PI)
	_add_part_box(arch_root, "F5_HelmScreenC", Vector3(0.0, 15.72, -1.45), Vector3(1.1, 0.28, 0.10), mat_cyan_glow, -0.35)
	_add_part_box(arch_root, "F5_HelmScreenL", Vector3(-0.92, 15.72, -1.42), Vector3(0.58, 0.24, 0.10), mat_amber_glow, -0.35)
	_add_part_box(arch_root, "F5_HelmScreenR", Vector3(0.92, 15.72, -1.42), Vector3(0.58, 0.24, 0.10), mat_pink_glow, -0.35)
	if col_body != null:
		_add_col_box(col_body, Vector3(0.0, 15.1, -1.35), Vector3(2.9, 1.2, 1.1))

	var holo := _build_holo_starmap(arch_root, mat_cyan_glow, mat_amber_glow, mat_pink_glow)

	# 4. Warm/Cool Interior Fill Lights per Deck
	var deck_lights := [
		{"name": "DeckLight_1", "pos": Vector3(0.0, 2.6, 0.0), "col": Color(0.55, 0.92, 1.0), "energy": 1.15},
		{"name": "DeckLight_2", "pos": Vector3(0.0, 6.2, 0.0), "col": Color(1.0, 0.94, 0.84), "energy": 0.95},
		{"name": "DeckLight_3", "pos": Vector3(0.0, 9.8, 0.0), "col": Color(1.0, 0.86, 0.68), "energy": 0.95},
		{"name": "DeckLight_4", "pos": Vector3(0.0, 13.4, 0.0), "col": Color(1.0, 0.86, 0.68), "energy": 0.85},
		{"name": "DeckLight_5", "pos": Vector3(0.0, 16.8, -0.4), "col": Color(0.84, 0.94, 1.0), "energy": 0.95},
	]
	var reactor_light: OmniLight3D = null
	for dl in deck_lights:
		var omni := OmniLight3D.new()
		omni.name = String(dl["name"])
		omni.position = dl["pos"]
		omni.light_color = dl["col"]
		omni.light_energy = float(dl["energy"])
		omni.omni_range = 9.5
		omni.shadow_enabled = false
		ship_inst.add_child(omni)
		if dl["name"] == "DeckLight_1":
			reactor_light = omni

	return {
		"reactor_light": reactor_light,
		"cargo_crates": cargo_crates,
		"holo_starmap": holo,
	}


static func _build_docking_collar_ring(
	parent: Node3D,
	y_floor: float,
	mat_cobalt: Material,
	mat_silver: Material,
	mat_dark: Material,
	mat_amber: Material,
	mat_cyan_glow: Material
) -> void:
	var collar := Node3D.new()
	collar.name = "HeroShip_Docking_Collar"
	parent.add_child(collar)

	# Structural cobalt/silver collar flange ring framing the 3.4m x 2.86m airlock tunnel (z = 5.64 .. 5.86)
	_add_part_box(collar, "CollarFlangeTop", Vector3(0.0, y_floor + 3.04, 5.68), Vector3(4.20, 0.28, 0.36), mat_cobalt)
	_add_part_box(collar, "CollarFlangeBot", Vector3(0.0, y_floor - 0.14, 5.68), Vector3(4.20, 0.24, 0.36), mat_cobalt)
	for sx: float in [-1.0, 1.0]:
		var tag := "L" if sx < 0.0 else "R"
		_add_part_box(collar, "CollarFlangeSide_" + tag, Vector3(sx * 1.96, y_floor + 1.43, 5.68), Vector3(0.28, 3.08, 0.36), mat_cobalt)
		_add_part_box(collar, "CollarRimSide_" + tag, Vector3(sx * 2.08, y_floor + 1.43, 5.76), Vector3(0.14, 3.24, 0.18), mat_silver)
		_add_part_box(collar, "CollarClampBot_" + tag, Vector3(sx * 2.04, y_floor + 0.72, 5.42), Vector3(0.24, 0.32, 0.48), mat_amber)
		_add_part_box(collar, "CollarClampTop_" + tag, Vector3(sx * 2.04, y_floor + 2.14, 5.42), Vector3(0.24, 0.32, 0.48), mat_amber)
		_add_part_box(collar, "CollarGlowSide_" + tag, Vector3(sx * 1.80, y_floor + 1.43, 5.82), Vector3(0.08, 2.66, 0.08), mat_cyan_glow)
	_add_part_box(collar, "CollarRimTop", Vector3(0.0, y_floor + 3.16, 5.76), Vector3(4.30, 0.14, 0.18), mat_silver)
	_add_part_box(collar, "CollarRimBot", Vector3(0.0, y_floor - 0.24, 5.76), Vector3(4.30, 0.14, 0.18), mat_silver)
	_add_part_box(collar, "CollarGlowTop", Vector3(0.0, y_floor + 2.74, 5.82), Vector3(3.40, 0.08, 0.08), mat_cyan_glow)

	# Ribbed dark-metal pressure bellows seal rings along tunnel exterior (z = 4.75, 5.20)
	for bi: int in range(2):
		var bz := 4.75 + float(bi) * 0.45
		_add_part_box(collar, "BellowsTop_%d" % bi, Vector3(0.0, y_floor + 2.98, bz), Vector3(3.96, 0.16, 0.18), mat_dark)
		_add_part_box(collar, "BellowsBot_%d" % bi, Vector3(0.0, y_floor - 0.12, bz), Vector3(3.96, 0.16, 0.18), mat_dark)
		for sx: float in [-1.0, 1.0]:
			_add_part_box(collar, "BellowsSide_%d_%d" % [bi, int(sx)], Vector3(sx * 1.90, y_floor + 1.43, bz), Vector3(0.16, 2.98, 0.18), mat_dark)


static func _build_holo_starmap(
	parent: Node3D,
	mat_cyan: Material,
	mat_amber: Material,
	mat_pink: Material
) -> Node3D:
	var holo := Node3D.new()
	holo.name = "HoloStarmap"
	holo.position = Vector3(0.0, 16.12, -1.35)
	parent.add_child(holo)

	var sol := MeshInstance3D.new()
	sol.name = "HoloSol"
	var sph := SphereMesh.new()
	sph.radius = 0.065
	sph.height = 0.13
	sph.radial_segments = 8
	sph.rings = 4
	sol.mesh = sph
	sol.material_override = mat_amber
	holo.add_child(sol)

	var ring := MeshInstance3D.new()
	ring.name = "HoloRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.34
	torus.outer_radius = 0.37
	torus.rings = 16
	torus.ring_segments = 6
	ring.mesh = torus
	ring.material_override = mat_cyan
	ring.rotation.x = 0.25
	holo.add_child(ring)

	var star_offsets := [
		{"pos": Vector3(0.18, 0.05, -0.14), "mat": mat_cyan},
		{"pos": Vector3(-0.26, 0.12, 0.10), "mat": mat_pink},   # Wolf 359
		{"pos": Vector3(0.28, -0.06, 0.22), "mat": mat_cyan},
		{"pos": Vector3(-0.15, -0.08, -0.26), "mat": mat_amber},
		{"pos": Vector3(0.08, 0.18, 0.24), "mat": mat_cyan},
	]
	for si in star_offsets.size():
		var pip := MeshInstance3D.new()
		pip.name = "HoloStar_%d" % si
		var ps := SphereMesh.new()
		ps.radius = 0.032
		ps.height = 0.064
		ps.radial_segments = 6
		ps.rings = 3
		pip.mesh = ps
		pip.position = star_offsets[si]["pos"]
		pip.material_override = star_offsets[si]["mat"]
		holo.add_child(pip)

	return holo
