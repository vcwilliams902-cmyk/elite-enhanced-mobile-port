class_name ShipInteriorMesher
extends RefCounted

## Procedural PS2/Dreamcast Coalition-style walkable interior & boarding ramp builder for `.ship` deck plans.
##
## Features:
##   - Multi-surface textured geometry using repo PS2 textures + per-vertex corner AO.
##   - 45-degree canted lower kickplates, recessed bulkheads, upper ceiling coves with warm indirect
##     light strips, vertical octagonal structural ribs, and chamfered octagonal doorway arches.
##   - Ribbed dark decking with recessed amber/teal guide strips and coffered beamed ceilings.
##   - Hero room dressing: Bridge (raised dais, terracotta Captain's chair, angled LCARS helm consoles,
##     glowing cyan holo-dome, octagonal forward viewport), Lounge (U-shaped banquette + octagonal table
##     + LCARS wall strip), Cargo Bay, Engineering cores, Stateroom bunks, and climbable ladder shafts.

const WALL_HALF := 0.07
const SLAB_THICK := 0.14
const H_CEIL := 2.68
const DOOR_W := 1.12
const DOOR_H := 2.18

const TEX_DECK := "res://assets/models/interiors/gemini_saucer_3deck_T_RubberDeck.png"
const TEX_CARGO := "res://assets/models/starter_ship_T_SS_CargoDeck.png"
const TEX_CABIN := "res://assets/models/starter_ship_T_SS_CabinLiner.png"
const TEX_STEEL := "res://assets/models/starter_ship_T_SS_BulkSteel.png"
const TEX_LEATHER := "res://assets/models/starter_ship_T_SS_LeatherTerra.png"
const TEX_SCREEN := "res://assets/models/starter_ship_T_V4_Screen.png"
const TEX_HAZARD := "res://assets/models/starter_ship_T_SS_Hazard.png"
const TEX_SBS_PLASTER := "res://assets/textures/SBS Textures/SBS - Tiny Texture Pack 2 - 256x256/256x256/Plaster/Plaster_01-256x256.png"
const TEX_SBS_METAL := "res://assets/textures/SBS Textures/SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_01-256x256.png"
const TEX_SBS_STEEL_ALT := "res://assets/textures/SBS Textures/SBS - Photorealistic Texture Pack 3 - 256x256/256x256/Metal/PTP-Metal_01-256x256.png"
const TEX_SBS_GRATING := "res://assets/textures/SBS Textures/SBS - Tiny Texture Pack 3 - Medium/256x256/Grating/Grating_06-256x256.png"
const TEX_SBS_CLOTH := "res://assets/textures/SBS Textures/SBS - Tiny Texture Pack 3 - Medium/256x256/Cloth/Cloth_01-256x256.png"
const SNAP_KIT_DIR := "res://assets/models/snap_kit/scifi/"
const SNAP_KIT_SHADER := "res://shaders/snap_kit_textured.gdshader"
const COALITION_BRIDGE_GLB := "res://assets/models/interiors/coalition_bridge_3d.glb"

static var _kit_scenes := {}
static var _kit_palette_mats := {}
static var _kit_simple_mats := {}
static var _solid_tex_cache := {}
static var _shared_kit_tex := {}
static var _kit_shader: Shader = null


static func clear_caches() -> void:
	_kit_scenes.clear()
	_kit_palette_mats.clear()
	_kit_simple_mats.clear()
	_solid_tex_cache.clear()
	_shared_kit_tex.clear()
	_kit_shader = null


static func _canonical_kit_tex(tex: Texture2D, bucket: String) -> Texture2D:
	if tex == null:
		return null
	if _shared_kit_tex.has(bucket) and is_instance_valid(_shared_kit_tex[bucket]):
		return _shared_kit_tex[bucket] as Texture2D
	_shared_kit_tex[bucket] = tex
	return tex


static func build_interior(hull: Dictionary, opts: Dictionary = {}) -> Node3D:
	var bp: Dictionary = hull.get("blueprint", {})
	var plan: Dictionary = hull.get("plan", {})
	if bp.is_empty() or plan.is_empty():
		return null

	var grid: Dictionary = bp.get("grid", {})
	var cell_m := float(grid.get("cell_m", 1.5))
	var deck_h := float(grid.get("deck_height_m", 3.0))
	var L := int(plan.get("length", 14))
	var Bm := int(plan.get("beam", 7))
	var decks: Dictionary = plan.get("decks", {})
	var regions: Array = plan.get("regions", [])

	var levels: Array = decks.keys()
	levels.sort()
	if levels.is_empty():
		return null

	var min_x := L
	var max_x := -1
	for lv in levels:
		var rows: PackedStringArray = decks[lv]
		for y in Bm:
			for x in L:
				if rows[y][x] != ".":
					min_x = mini(min_x, x)
					max_x = maxi(max_x, x)
	if max_x < min_x:
		return null

	var mid_x := float(min_x + max_x) * 0.5
	var mid_y := float(Bm - 1) * 0.5
	var base_lv := int(levels[0])

	var to_z := func(gx: float) -> float:
		return -(gx - mid_x) * cell_m
	var to_x := func(gy: float) -> float:
		return (gy - mid_y) * cell_m

	var door_sets := {}
	for d: Dictionary in bp.get("decks", []):
		var lv := int(d.get("level", 0))
		var ds := {}
		for dr: Dictionary in d.get("doors", []):
			ds["%d,%d,%s" % [int(dr["x"]), int(dr["y"]), String(dr["dir"])]] = true
		door_sets[lv] = ds

	var root := Node3D.new()
	root.name = "ShipInterior"

	var kit_parent := Node3D.new()
	kit_parent.name = "KitParts"
	root.add_child(kit_parent)

	var buckets := _create_buckets()
	var col_body := StaticBody3D.new()
	col_body.name = "InteriorCollider"
	root.add_child(col_body)

	var add_boarding_ramp := bool(opts.get("add_boarding_ramp", false))
	var ramp_drop_m := float(opts.get("ramp_drop_m", 0.55))
	var hull_half_w_ramp := float(opts.get("hull_half_w_at_ramp", 0.0))
	var lighting_mode := String(opts.get("lighting_mode", "normal"))
	var ramp_built := false

	var int_bounds := AABB()
	var bounds_init := false
	var shaft_areas := {}
	var corner_accum := {}
	var prop_blocked_cells: Array[Vector3i] = []

	# Find forward-most x of Bridge region so we know which edge gets the forward viewport window.
	var bridge_fwd_x := -999
	for r: Dictionary in regions:
		if String(r["ch"]) == "B":
			for c: Vector2i in r["cells"]:
				bridge_fwd_x = maxi(bridge_fwd_x, c.x)

	for lv_idx in levels.size():
		var lv := int(levels[lv_idx])
		var rows: PackedStringArray = decks[lv]
		var deck_y := float(lv - base_lv) * deck_h
		var ds: Dictionary = door_sets.get(lv, {})

		for gy in Bm:
			for gx in L:
				var ch := rows[gy][gx]
				if not _is_walkable(ch):
					continue

				var cx := float(to_x.call(float(gy)))
				var cz := float(to_z.call(float(gx)))
				var cell_aabb := AABB(Vector3(cx - cell_m * 0.5, deck_y, cz - cell_m * 0.5), Vector3(cell_m, deck_h, cell_m))
				if not bounds_init:
					int_bounds = cell_aabb
					bounds_init = true
				else:
					int_bounds = int_bounds.merge(cell_aabb)

				var is_ind := _is_industrial(ch)
				var is_vert := (ch == "T" or ch == "^")
				var has_vert_below := is_vert and decks.has(lv - 1) and (decks[lv - 1] as PackedStringArray)[gy][gx] == ch
				var has_vert_above := is_vert and decks.has(lv + 1) and (decks[lv + 1] as PackedStringArray)[gy][gx] == ch

				# Floor slab + dark ribbed deck + guide strips
				if not has_vert_below:
					_add_floor_tile(buckets, col_body, cx, deck_y, cz, cell_m, ch)

				# Coffered ceiling + transverse beams + recessed light bar
				if not has_vert_above:
					_add_ceiling_tile(buckets, col_body, cx, deck_y, cz, cell_m, is_ind, ch == "c")

				# Vertical ladder rungs & Area3D shaft
				if is_vert and has_vert_above:
					_add_ladder_rungs(buckets, cx, cz, deck_y, deck_h, cell_m)
					var sk := "%d,%d" % [gx, gy]
					if not shaft_areas.has(sk):
						shaft_areas[sk] = true
						_add_ladder_area(root, gx, gy, cx, cz, deck_y, deck_h * 2.0, cell_m)

				# Evaluate 4 horizontal edges around cell (gx, gy).
				# 1) East (+gx -> -Z): edge key (gx, gy, "e")
				var ch_e := _cell_at(decks, L, Bm, lv, gx + 1, gy)
				var edge_e := Vector3(cx, deck_y, cz - cell_m * 0.5)
				if not _open_pair(ch, ch_e):
					if ds.has("%d,%d,e" % [gx, gy]):
						_add_kit_door(kit_parent, col_body, edge_e, false, cell_m, is_ind)
					elif ch == "B" and gx == bridge_fwd_x and not _is_walkable(ch_e):
						_add_bridge_viewport_wall(kit_parent, col_body, edge_e, Vector3(0, 0, 1), cell_m)
					else:
						_add_kit_wall(kit_parent, buckets, edge_e, Vector3(0, 0, 1), cell_m, ch, gx, gy, corner_accum)
						if not _is_walkable(ch_e) or gx < L:
							_add_wall_collider(col_body, edge_e, false, cell_m)

				# 2) West (-gx -> +Z)
				var ch_w := _cell_at(decks, L, Bm, lv, gx - 1, gy)
				var edge_w := Vector3(cx, deck_y, cz + cell_m * 0.5)
				if not _open_pair(ch, ch_w):
					if ds.has("%d,%d,e" % [gx - 1, gy]):
						if not _is_walkable(ch_w):
							_add_kit_door(kit_parent, col_body, edge_w, false, cell_m, is_ind)
					else:
						_add_kit_wall(kit_parent, buckets, edge_w, Vector3(0, 0, -1), cell_m, ch, gx, gy, corner_accum)
						if not _is_walkable(ch_w):
							_add_wall_collider(col_body, edge_w, false, cell_m)

				# 3) South (+gy -> +X): edge key (gx, gy, "s")
				var ch_s := _cell_at(decks, L, Bm, lv, gx, gy + 1)
				var edge_s := Vector3(cx + cell_m * 0.5, deck_y, cz)
				if not _open_pair(ch, ch_s):
					if ds.has("%d,%d,s" % [gx, gy]):
						_add_kit_door(kit_parent, col_body, edge_s, true, cell_m, is_ind)
					elif add_boarding_ramp and not ramp_built and lv == base_lv and ch == "A" and ch_s == ".":
						ramp_built = true
						_add_boarding_ramp(kit_parent, buckets, col_body, edge_s, 1.0, cell_m, ramp_drop_m, hull_half_w_ramp)
					else:
						_add_kit_wall(kit_parent, buckets, edge_s, Vector3(-1, 0, 0), cell_m, ch, gx, gy, corner_accum)
						_add_wall_collider(col_body, edge_s, true, cell_m)

				# 4) North (-gy -> -X)
				var ch_n := _cell_at(decks, L, Bm, lv, gx, gy - 1)
				var edge_n := Vector3(cx - cell_m * 0.5, deck_y, cz)
				if not _open_pair(ch, ch_n):
					if ds.has("%d,%d,s" % [gx, gy - 1]):
						if not _is_walkable(ch_n):
							_add_kit_door(kit_parent, col_body, edge_n, true, cell_m, is_ind)
					elif add_boarding_ramp and not ramp_built and lv == base_lv and ch == "A" and ch_n == ".":
						ramp_built = true
						_add_boarding_ramp(kit_parent, buckets, col_body, edge_n, -1.0, cell_m, ramp_drop_m, hull_half_w_ramp)
					else:
						_add_kit_wall(kit_parent, buckets, edge_n, Vector3(1, 0, 0), cell_m, ch, gx, gy, corner_accum)
						if not _is_walkable(ch_n):
							_add_wall_collider(col_body, edge_n, true, cell_m)

	_commit_corner_pilasters(kit_parent, buckets, corner_accum, cell_m)

	# Room props, hero dressing, lighting, and spawn metadata.
	var walk_spawn := Vector3(0.0, 1.05, 0.0)
	var helm_pos := Vector3(0.0, 1.05, -2.0)
	var bridge_cam_pos := Vector3(0.0, 1.58, -1.6)
	var board_spawn := Vector3(0.0, 1.05, 0.0)
	var lights_added := 0

	for r: Dictionary in regions:
		var ch := String(r["ch"])
		if not _is_walkable(ch):
			continue
		var lv := int(r["deck"])
		var deck_y := float(lv - base_lv) * deck_h
		var c_pt := _region_center(r)
		var rx := float(to_x.call(c_pt.y))
		var rz := float(to_z.call(c_pt.x))

		if ch == "B":
			var b_cells: Array = r["cells"]
			var fwd_c: Vector2i = b_cells[0]
			var aft_c: Vector2i = b_cells[0]
			for bc: Vector2i in b_cells:
				var bc_d := absf(float(bc.y) - mid_y)
				var fwd_d := absf(float(fwd_c.y) - mid_y)
				if bc_d < fwd_d - 0.1 or (is_equal_approx(bc_d, fwd_d) and bc.x > fwd_c.x):
					fwd_c = bc
				var aft_d := absf(float(aft_c.y) - mid_y)
				if bc_d < aft_d - 0.1 or (is_equal_approx(bc_d, aft_d) and bc.x < aft_c.x):
					aft_c = bc
			var fx := float(to_x.call(float(fwd_c.y)))
			var fz := float(to_z.call(float(fwd_c.x)))
			var ax := float(to_x.call(float(aft_c.y)))
			var az := float(to_z.call(float(aft_c.x)))
			helm_pos = Vector3(fx, deck_y + 1.05, fz)
			walk_spawn = Vector3(ax, deck_y + 1.05, az + 0.15)
			var br_z := lerpf(az, fz, 0.50)
			bridge_cam_pos = Vector3(fx, deck_y + 1.58, br_z + 0.30)
			_add_bridge_hero_props(root, kit_parent, buckets, col_body, Vector3(fx, deck_y, fz), Vector3(ax, deck_y, az))
		elif ch == "A" and lv == base_lv:
			board_spawn = Vector3(rx, deck_y + 1.05, rz)
		elif ch == "G":
			_add_lounge_props(kit_parent, col_body, r, to_x, to_z, deck_y, cell_m)
		elif ch == "C":
			_add_cargo_props(buckets, col_body, r, to_x, to_z, deck_y, cell_m, prop_blocked_cells)
		elif ch == "E" or ch == "J" or ch == "R":
			_add_engineering_props(buckets, Vector3(rx, deck_y, rz), ch)
		elif ch == "Q":
			_add_quarters_props(kit_parent, col_body, Vector3(rx, deck_y, rz), rx >= 0.0, cell_m)
		elif ch == "M":
			_add_medbay_props(kit_parent, col_body, Vector3(rx, deck_y, rz))

		if lights_added < 14 and (ch == "B" or ch == "C" or ch == "c" or ch == "E" or ch == "J" or ch == "Q" or ch == "G" or ch == "A"):
			lights_added += 1
			var light := OmniLight3D.new()
			light.name = "RoomLight_%d" % lights_added
			light.position = Vector3(rx, deck_y + H_CEIL - 0.35, rz)
			light.set_meta("room_ch", ch)
			_apply_room_light_mode(light, ch, lighting_mode)
			light.shadow_enabled = false
			root.add_child(light)

	# Commit all material buckets into one multi-surface MeshInstance3D named "InteriorMesh".
	var mi := _commit_buckets(buckets, lighting_mode)
	root.add_child(mi)

	root.set_meta("walk_spawn", walk_spawn)
	root.set_meta("helm_pos", helm_pos)
	root.set_meta("bridge_cam_pos", bridge_cam_pos)
	root.set_meta("board_spawn", board_spawn)
	root.set_meta("interior_bounds", int_bounds)
	root.set_meta("grid_meta", {
		"cell_m": cell_m,
		"deck_h": deck_h,
		"mid_x": mid_x,
		"mid_y": mid_y,
		"base_lv": base_lv,
		"length": L,
		"beam": Bm,
	})
	root.set_meta("prop_blocked_cells", prop_blocked_cells)
	root.set_meta("lighting_mode", lighting_mode)
	return root


# --- Material Buckets --------------------------------------------------------------------------------------------

static func _create_buckets() -> Dictionary:
	var order := ["deck", "ind_deck", "wall_warm", "wall_ind", "rib_dark", "leather", "screen", "emit_warm", "emit_teal", "hazard"]
	var sts := {}
	for k: String in order:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts[k] = st
	return {"order": order, "sts": sts}


static func _apply_room_light_mode(light: OmniLight3D, ch: String, lighting_mode: String) -> void:
	var base_e := 1.65 if (ch == "B" or ch == "G") else (2.10 if ch == "C" else 1.25)
	if lighting_mode == "emergency":
		light.omni_range = 4.8
		light.light_energy = base_e * 0.56
		if ch == "B" or ch == "G" or ch == "Q" or ch == "M":
			light.light_color = Color(1.0, 0.52, 0.24)
		else:
			light.light_color = Color(1.0, 0.34, 0.18)
	else:
		light.omni_range = 6.2
		light.light_energy = base_e
		if ch == "B":
			light.light_color = Color(0.98, 0.88, 0.74)
		elif ch == "E" or ch == "R" or ch == "C":
			light.light_color = Color(1.0, 0.84, 0.62)
		else:
			light.light_color = Color(1.0, 0.88, 0.70)


static func set_lighting_mode(interior: Node3D, mode: String) -> void:
	if interior == null or not is_instance_valid(interior):
		return
	for child in interior.get_children():
		if child is OmniLight3D and child.name.begins_with("RoomLight_"):
			var ch := String(child.get_meta("room_ch", "c"))
			_apply_room_light_mode(child as OmniLight3D, ch, mode)
	var imesh := interior.get_node_or_null("InteriorMesh") as MeshInstance3D
	if imesh != null:
		var kinds: Array = imesh.get_meta("surface_kinds", [])
		for i in kinds.size():
			var mat := imesh.get_surface_override_material(i) as StandardMaterial3D
			if mat != null:
				_apply_surface_lighting_mode(mat, String(kinds[i]), mode)
	interior.set_meta("lighting_mode", mode)


static func _apply_surface_lighting_mode(m: StandardMaterial3D, kind: String, lighting_mode: String) -> void:
	match kind:
		"screen":
			m.emission_energy_multiplier = 0.22 if lighting_mode == "emergency" else 0.42
		"emit_warm":
			if lighting_mode == "emergency":
				m.albedo_color = Color(1.0, 0.34, 0.16)
				m.emission = Color(1.0, 0.28, 0.14)
				m.emission_energy_multiplier = 1.45
			else:
				m.albedo_color = Color(1.0, 0.84, 0.48)
				m.emission = Color(1.0, 0.78, 0.38)
				m.emission_energy_multiplier = 2.4
		"emit_teal":
			m.emission_energy_multiplier = 0.6 if lighting_mode == "emergency" else 2.5


static func _commit_buckets(buckets: Dictionary, lighting_mode: String = "normal") -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var mats: Array[Material] = []
	var surface_kinds: Array[String] = []
	var order: Array = buckets["order"]
	var sts: Dictionary = buckets["sts"]
	for k: String in order:
		var st: SurfaceTool = sts[k]
		var arr := st.commit_to_arrays()
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null or (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mats.append(_make_material(k, lighting_mode))
		surface_kinds.append(String(k))

	var mi := MeshInstance3D.new()
	mi.name = "InteriorMesh"
	mi.mesh = mesh
	mi.set_meta("surface_kinds", surface_kinds)
	for i in mats.size():
		mi.set_surface_override_material(i, mats[i])
	return mi


static func _make_material(kind: String, lighting_mode: String = "normal") -> Material:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	match kind:
		"deck":
			m.albedo_texture = _load_tex(TEX_DECK)
			m.roughness = 0.84
			m.metallic = 0.14
		"ind_deck":
			m.albedo_texture = _load_tex(TEX_SBS_GRATING)
			m.roughness = 0.80
			m.metallic = 0.28
		"wall_warm":
			m.albedo_texture = _load_tex(TEX_SBS_PLASTER)
			m.roughness = 0.86
			m.metallic = 0.04
		"wall_ind":
			m.albedo_texture = _load_tex(TEX_SBS_METAL)
			m.roughness = 0.82
			m.metallic = 0.22
		"rib_dark":
			m.albedo_texture = _load_tex(TEX_SBS_STEEL_ALT)
			m.roughness = 0.82
			m.metallic = 0.22
		"leather":
			m.albedo_texture = _load_tex(TEX_SBS_CLOTH)
			m.roughness = 0.88
			m.metallic = 0.02
		"hazard":
			m.albedo_texture = _load_tex(TEX_HAZARD)
			m.roughness = 0.82
			m.metallic = 0.12
		"screen":
			var stex := _load_tex(TEX_SCREEN)
			m.albedo_texture = stex
			m.albedo_color = Color(0.82, 0.80, 0.76)
			m.roughness = 0.35
			m.emission_enabled = true
			m.emission = Color(0.68, 0.64, 0.60)
			m.emission_texture = stex
			m.emission_energy_multiplier = 0.22 if lighting_mode == "emergency" else 0.42
		"emit_warm":
			if lighting_mode == "emergency":
				m.albedo_color = Color(1.0, 0.34, 0.16)
				m.emission_enabled = true
				m.emission = Color(1.0, 0.28, 0.14)
				m.emission_energy_multiplier = 1.45
			else:
				m.albedo_color = Color(1.0, 0.84, 0.48)
				m.emission_enabled = true
				m.emission = Color(1.0, 0.78, 0.38)
				m.emission_energy_multiplier = 2.4
		"emit_teal":
			m.albedo_color = Color(0.26, 0.92, 0.88)
			m.emission_enabled = true
			m.emission = Color(0.22, 0.86, 0.84)
			m.emission_energy_multiplier = 0.6 if lighting_mode == "emergency" else 2.5
	return m


static func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


# --- Architectural Builders --------------------------------------------------------------------------------------

static func _add_floor_tile(buckets: Dictionary, col_body: StaticBody3D, cx: float, deck_y: float, cz: float, cell_m: float, ch: String) -> void:
	var is_ind := _is_industrial(ch)
	var st_deck: SurfaceTool = buckets["sts"]["ind_deck" if is_ind else "deck"]
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(cell_m, SLAB_THICK, cell_m)
	cs.shape = box
	cs.position = Vector3(cx, deck_y - SLAB_THICK * 0.5, cz)
	col_body.add_child(cs)

	var h := cell_m * 0.5
	var col := Color(0.46, 0.50, 0.54) if is_ind else Color(0.28, 0.30, 0.35)
	_emit_quad_ao(
		st_deck,
		Vector3(cx - h, deck_y, cz - h), Vector3(cx + h, deck_y, cz - h),
		Vector3(cx + h, deck_y, cz + h), Vector3(cx - h, deck_y, cz + h),
		Vector3.UP, col, 0.82, 0.82, 0.82, 0.82, 1.35 if is_ind else 0.85
	)

	# Recessed amber/teal deck guide strip along corridors and Bridge
	if ch == "c" or ch == "T" or ch == "^":
		var st_warm: SurfaceTool = buckets["sts"]["emit_warm"]
		var st_teal: SurfaceTool = buckets["sts"]["emit_teal"]
		_emit_box_st(st_warm, Transform3D(Basis.IDENTITY, Vector3(cx - h + 0.14, deck_y + 0.008, cz)), Vector3(0.06, 0.015, cell_m * 0.88), Color.WHITE)
		_emit_box_st(st_teal, Transform3D(Basis.IDENTITY, Vector3(cx + h - 0.14, deck_y + 0.008, cz)), Vector3(0.06, 0.015, cell_m * 0.88), Color.WHITE)
	elif ch == "A":
		_emit_box_st(buckets["sts"]["hazard"], Transform3D(Basis.IDENTITY, Vector3(cx, deck_y + 0.008, cz)), Vector3(cell_m * 0.88, 0.015, 0.22), Color.WHITE)


static func _add_ceiling_tile(buckets: Dictionary, col_body: StaticBody3D, cx: float, deck_y: float, cz: float, cell_m: float, is_ind: bool, is_corridor: bool) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(cell_m, SLAB_THICK, cell_m)
	cs.shape = box
	cs.position = Vector3(cx, deck_y + H_CEIL + SLAB_THICK * 0.5, cz)
	col_body.add_child(cs)

	var h := cell_m * 0.5
	var y_c := deck_y + H_CEIL
	var st_ceil: SurfaceTool = buckets["sts"]["wall_ind" if is_ind else "wall_warm"]
	var col := Color(0.46, 0.48, 0.52) if is_ind else Color(0.84, 0.72, 0.56)
	_emit_quad_ao(
		st_ceil,
		Vector3(cx - h, y_c, cz + h), Vector3(cx + h, y_c, cz + h),
		Vector3(cx + h, y_c, cz - h), Vector3(cx - h, y_c, cz - h),
		Vector3.DOWN, col, 0.78, 0.78, 0.78, 0.78, 0.65
	)

	# Transverse coffered ceiling beam + glowing light trough
	var st_rib: SurfaceTool = buckets["sts"]["rib_dark" if is_ind else "wall_warm"]
	var beam_col := Color(0.24, 0.27, 0.32) if is_ind else Color(0.66, 0.54, 0.42)
	_emit_box_st(st_rib, Transform3D(Basis.IDENTITY, Vector3(cx, y_c - 0.05, cz - h + 0.07)), Vector3(cell_m, 0.10, 0.14), beam_col)
	if is_corridor or (int(roundf(cx + cz)) % 2 == 0):
		_emit_box_st(buckets["sts"]["emit_warm"], Transform3D(Basis.IDENTITY, Vector3(cx, y_c - 0.015, cz)), Vector3(cell_m * 0.52, 0.03, 0.18), Color.WHITE)


## Canted Coalition bulkhead wall facing `in_dir` (into the room) with kickplate, cove light, and corner ribs.
static func _add_canted_wall(buckets: Dictionary, edge_center: Vector3, in_dir: Vector3, cell_m: float, is_ind: bool) -> void:
	var n := in_dir.normalized()
	var tangent := Vector3.UP.cross(n).normalized()
	var hw := cell_m * 0.5
	var y0 := edge_center.y

	var st_wall: SurfaceTool = buckets["sts"]["wall_ind" if is_ind else "wall_warm"]
	var st_rib: SurfaceTool = buckets["sts"]["rib_dark"]
	var st_warm: SurfaceTool = buckets["sts"]["emit_warm"]

	var wcol := Color(0.48, 0.51, 0.56) if is_ind else Color(0.86, 0.74, 0.58)
	var kcol := Color(0.32, 0.35, 0.40) if is_ind else Color(0.68, 0.56, 0.44)
	var rcol := Color(0.20, 0.23, 0.28) if is_ind else Color(0.26, 0.28, 0.33)

	var p_base := edge_center + n * WALL_HALF
	# 1) Dark floor baseboard (0.0 -> 0.10 m)
	_emit_wall_strip(st_rib, p_base, tangent, hw, y0, 0.0, 0.10, 0.18, 0.18, rcol, 0.55, 0.65)
	# 2) Lower 45-deg canted kickplate (0.10 -> 0.44 m)
	_emit_wall_strip(st_wall, p_base, tangent, hw, y0, 0.10, 0.44, 0.18, 0.02, kcol, 0.65, 0.88)
	# 3) Main recessed bulkhead wall panel (0.44 -> 2.16 m)
	_emit_wall_strip(st_wall, p_base, tangent, hw, y0, 0.44, 2.16, 0.02, 0.02, wcol, 0.86, 0.98)
	# 4) Indirect warm cove light strip (2.16 -> 2.24 m)
	_emit_wall_strip(st_warm, p_base, tangent, hw * 0.92, y0, 2.16, 2.24, 0.01, 0.01, Color.WHITE, 1.0, 1.0)
	# 5) Upper 45-deg canted ceiling cove (2.24 -> 2.68 m)
	_emit_wall_strip(st_wall, p_base, tangent, hw, y0, 2.24, H_CEIL, 0.02, 0.22, wcol, 0.92, 0.62)

	# Vertical structural rib pillar at cell edge (one side per cell, spans full wall height)
	var rib_pos := p_base - tangent * (hw - 0.06) + n * 0.07 + Vector3(0.0, H_CEIL * 0.5, 0.0)
	var rib_basis := Basis(tangent, Vector3.UP, n)
	_emit_box_st(st_rib, Transform3D(rib_basis, rib_pos), Vector3(0.12, H_CEIL, 0.14), rcol)


static func _emit_wall_strip(
	st: SurfaceTool,
	p_base: Vector3,
	tangent: Vector3,
	hw: float,
	y0: float,
	ya: float,
	yb: float,
	in_a: float,
	in_b: float,
	col: Color,
	ao_a: float,
	ao_b: float
) -> void:
	var n_dir := tangent.cross(Vector3.UP).normalized()
	# Note: p_base already sits on the wall face; in_dir is -n_dir? Let's compute face normal directly from corners!
	var a := p_base - tangent * hw + Vector3(0.0, ya, 0.0) + (p_base - p_base) # placeholder fixed below
	var in_vec := Vector3.UP.cross(tangent).normalized()
	# Check direction: caller passed p_base = edge_center + n * WALL_HALF, and tangent = UP.cross(n),
	# so tangent.cross(UP) = (UP.cross(n)).cross(UP) = n!
	var n := tangent.cross(Vector3.UP).normalized()
	a = p_base - tangent * hw + n * in_a + Vector3(0.0, ya, 0.0)
	var b := p_base + tangent * hw + n * in_a + Vector3(0.0, ya, 0.0)
	var c := p_base + tangent * hw + n * in_b + Vector3(0.0, yb, 0.0)
	var d := p_base - tangent * hw + n * in_b + Vector3(0.0, yb, 0.0)
	var face_n := (c - a).cross(b - a).normalized()
	if face_n.dot(n) < 0.0:
		face_n = -face_n
	_emit_quad_ao(st, a, b, c, d, face_n, col, ao_a, ao_a, ao_b, ao_b, 0.65)


static func _add_wall_collider(col_body: StaticBody3D, edge_center: Vector3, along_z: bool, cell_m: float) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(WALL_HALF * 2.0, H_CEIL, cell_m) if along_z else Vector3(cell_m, H_CEIL, WALL_HALF * 2.0)
	cs.shape = box
	cs.position = edge_center + Vector3(0.0, H_CEIL * 0.5, 0.0)
	col_body.add_child(cs)


## Chamfered doorway colliders + sculpted TNG doorway kit mesh (open center, no collider blocking).
static func _add_kit_door(kit_parent: Node3D, col_body: StaticBody3D, edge_center: Vector3, along_z: bool, cell_m: float, is_ind: bool) -> void:
	var side_len := maxf(0.10, (cell_m - DOOR_W) * 0.5)
	var off := (DOOR_W + side_len) * 0.5
	var lintel_h := maxf(0.2, H_CEIL - DOOR_H)
	var thick := WALL_HALF * 2.6

	for s_dir: float in [-1.0, 1.0]:
		var jamb_pos := edge_center + (Vector3(0.0, DOOR_H * 0.5, off * s_dir) if along_z else Vector3(off * s_dir, DOOR_H * 0.5, 0.0))
		var jamb_sz := Vector3(thick, DOOR_H, side_len) if along_z else Vector3(side_len, DOOR_H, thick)
		_add_box_collider(col_body, Transform3D(Basis.IDENTITY, jamb_pos), jamb_sz)

	var lintel_pos := edge_center + Vector3(0.0, DOOR_H + lintel_h * 0.5, 0.0)
	var lintel_sz := Vector3(thick, lintel_h, cell_m) if along_z else Vector3(cell_m, lintel_h, thick)
	_add_box_collider(col_body, Transform3D(Basis.IDENTITY, lintel_pos), lintel_sz)

	var yaw := PI * 0.5 if along_z else 0.0
	var sc := Vector3(cell_m / 2.0, H_CEIL / 3.32, 0.72)
	_spawn_kit(kit_parent, "wall_door_tng_2m", edge_center, yaw, sc, is_ind)


## Forward Bridge viewport using wall_window_2m kit piece (open center so stars/space read clearly).
static func _add_bridge_viewport_wall(kit_parent: Node3D, col_body: StaticBody3D, edge_center: Vector3, in_dir: Vector3, cell_m: float) -> void:
	var thick := WALL_HALF * 2.8
	# Lower bulkhead sill (0.0 -> 0.96 m) + upper header (2.24 -> 2.68 m) colliders only
	_add_box_collider(col_body, Transform3D(Basis.IDENTITY, edge_center + Vector3(0.0, 0.48, 0.0)), Vector3(cell_m, 0.96, thick))
	_add_box_collider(col_body, Transform3D(Basis.IDENTITY, edge_center + Vector3(0.0, 2.46, 0.0)), Vector3(cell_m, 0.44, thick))
	var yaw := atan2(-in_dir.x, -in_dir.z)
	var sc := Vector3(cell_m / 2.0, H_CEIL / 3.32, 0.72)
	var win_node := _spawn_kit(kit_parent, "wall_window_2m", edge_center + in_dir * 0.02, yaw, sc, false)
	if win_node != null:
		# Replace milky glass panes with ultra-clear subtle viewport glazing so space reads deep black.
		var clear_glass := StandardMaterial3D.new()
		clear_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		clear_glass.albedo_color = Color(0.55, 0.85, 0.95, 0.05)
		clear_glass.roughness = 0.08
		clear_glass.metallic = 0.1
		clear_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
		for mi in win_node.find_children("*", "MeshInstance3D", true, false):
			var mesh_inst := mi as MeshInstance3D
			if mesh_inst.mesh == null:
				continue
			for s in mesh_inst.mesh.get_surface_count():
				var smat := mesh_inst.get_active_material(s)
				var is_glass := mesh_inst.name.to_lower().contains("glass") or mesh_inst.name.to_lower().contains("window")
				if not is_glass and smat is BaseMaterial3D:
					var bm := smat as BaseMaterial3D
					is_glass = bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or bm.albedo_color.a < 0.95
				if is_glass:
					mesh_inst.set_surface_override_material(s, clear_glass)


## Builds an open airlock doorway vestibule + flush walkable boarding ramp out through the outer hull flank.
static func _add_boarding_ramp(
	kit_parent: Node3D,
	buckets: Dictionary,
	col_body: StaticBody3D,
	edge_center: Vector3,
	out_sign: float,
	cell_m: float,
	ramp_drop_m: float,
	hull_half_w: float
) -> void:
	_add_kit_door(kit_parent, col_body, edge_center, true, cell_m, true)

	var st_rib: SurfaceTool = buckets["sts"]["rib_dark"]
	var st_deck: SurfaceTool = buckets["sts"]["deck"]
	var st_warm: SurfaceTool = buckets["sts"]["emit_warm"]
	var rcol := Color(0.22, 0.25, 0.30)

	var vest_len := maxf(1.65, hull_half_w - absf(edge_center.x) + 0.45) if hull_half_w > 0.0 else 1.85
	var vest_cx := edge_center.x + out_sign * (vest_len * 0.5)
	for z_off: float in [-0.72, 0.72]:
		_emit_box_st(st_rib, Transform3D(Basis.IDENTITY, Vector3(vest_cx, edge_center.y + 1.15, edge_center.z + z_off)), Vector3(vest_len, 2.3, 0.18), rcol)
	_emit_box_st(st_rib, Transform3D(Basis.IDENTITY, Vector3(vest_cx, edge_center.y + 2.35, edge_center.z)), Vector3(vest_len, 0.20, 1.62), rcol)

	var plat_x := edge_center.x + out_sign * (vest_len * 0.5)
	_emit_box_both(st_deck, col_body, Transform3D(Basis.IDENTITY, Vector3(plat_x, edge_center.y - 0.07, edge_center.z)), Vector3(vest_len, 0.14, 1.85), Color(0.32, 0.35, 0.40))

	var run_x := 3.6
	var drop_y := maxf(0.35, ramp_drop_m)
	var ramp_len := sqrt(run_x * run_x + drop_y * drop_y)
	var ramp_ang := atan2(drop_y, run_x) * (-out_sign)
	var start_x := edge_center.x + out_sign * vest_len
	var mid_x := start_x + out_sign * (run_x * 0.5)
	var mid_y := edge_center.y - drop_y * 0.5 - 0.07
	var ramp_xf := Transform3D(Basis(Vector3.FORWARD, ramp_ang), Vector3(mid_x, mid_y, edge_center.z))

	_emit_box_both(st_deck, col_body, ramp_xf, Vector3(ramp_len, 0.14, 2.1), Color(0.34, 0.38, 0.42))
	for rail_z: float in [-0.98, 0.98]:
		var rail_xf := Transform3D(Basis(Vector3.FORWARD, ramp_ang), Vector3(mid_x, mid_y + 0.45, edge_center.z + rail_z))
		_emit_box_st(st_warm, rail_xf, Vector3(ramp_len, 0.07, 0.07), Color.WHITE)


static func _add_ladder_rungs(buckets: Dictionary, cx: float, cz: float, deck_y: float, deck_h: float, cell_m: float) -> void:
	var st_rib: SurfaceTool = buckets["sts"]["rib_dark"]
	var st_warm: SurfaceTool = buckets["sts"]["emit_warm"]
	var x_rail := cx - cell_m * 0.38
	for side_z: float in [-0.26, 0.26]:
		_emit_box_st(st_rib, Transform3D(Basis.IDENTITY, Vector3(x_rail, deck_y + deck_h * 0.6, cz + side_z)), Vector3(0.06, deck_h * 1.15, 0.06), Color(0.24, 0.28, 0.34))
	var steps := int(deck_h / 0.32)
	for i in steps:
		_emit_box_st(st_warm, Transform3D(Basis.IDENTITY, Vector3(x_rail, deck_y + 0.28 + float(i) * 0.32, cz)), Vector3(0.05, 0.05, 0.52), Color.WHITE)


static func _add_ladder_area(root: Node3D, gx: int, gy: int, cx: float, cz: float, deck_y: float, height: float, cell_m: float) -> void:
	var area := Area3D.new()
	area.name = "LadderShaft_%d_%d" % [gx, gy]
	area.collision_layer = 0
	area.collision_mask = 1 | 2 | (1 << 11)
	area.position = Vector3(cx, deck_y + height * 0.5, cz)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(cell_m * 0.85, height, cell_m * 0.85)
	cs.shape = box
	area.add_child(cs)
	area.body_entered.connect(func(body: Node) -> void:
		if body.has_method("enter_ladder"):
			body.enter_ladder()
	)
	area.body_exited.connect(func(body: Node) -> void:
		if body.has_method("exit_ladder"):
			body.exit_ladder()
	)
	root.add_child(area)


# --- Hero Coalition Room Dressing --------------------------------------------------------------------------------

static func _add_bridge_hero_props(root: Node3D, kit_parent: Node3D, buckets: Dictionary, col_body: StaticBody3D, fwd_c: Vector3, aft_c: Vector3) -> void:
	var st_teal: SurfaceTool = buckets["sts"]["emit_teal"]
	var bridge_pos := Vector3(fwd_c.x, fwd_c.y, lerpf(aft_c.z, fwd_c.z, 0.50))
	var sc := Vector3(0.86, 0.90, 0.80)

	var bscene: PackedScene = _kit_scenes.get("__coalition_bridge", null)
	if bscene == null and ResourceLoader.exists(COALITION_BRIDGE_GLB):
		bscene = load(COALITION_BRIDGE_GLB) as PackedScene
		if bscene != null:
			_kit_scenes["__coalition_bridge"] = bscene

	if bscene != null:
		var src := bscene.instantiate() as Node3D
		if src != null:
			var holder := Node3D.new()
			holder.name = "CoalitionBridgeFurn"
			holder.position = bridge_pos
			holder.scale = sc
			kit_parent.add_child(holder)

			var keep_names := ["Command_Dais", "Captain_Chair", "Console_Helm", "Console_Ops", "Radar_Pedestal", "Radar_Grid", "Radar_Dome"]
			for nname: String in keep_names:
				var node := src.find_child(nname, true, false)
				if node != null:
					var dup := node.duplicate() as Node3D
					if dup != null:
						if nname == "Radar_Dome":
							dup.name = "BridgeHoloDome"
						_apply_coalition_bridge_sbs(dup)
						holder.add_child(dup)
			src.queue_free()

			# Vertical holo data stalks above the Coalition radar pedestal
			var ped_world := bridge_pos + Vector3(0.0, 0.0, -1.55 * sc.z)
			for hx: float in [-0.11, 0.0, 0.12]:
				var hh := 0.40 if is_zero_approx(hx) else 0.26
				_emit_box_st(st_teal, Transform3D(Basis.IDENTITY, ped_world + Vector3(hx, 0.96 * sc.y + hh * 0.5, hx * 0.35)), Vector3(0.024, hh, 0.024), Color.WHITE)

			# Walkable / blocking colliders aligned to the extracted Coalition bridge furniture
			_add_box_collider(col_body, Transform3D(Basis.IDENTITY, bridge_pos + Vector3(0.0, 0.08 * sc.y, 0.45 * sc.z)), Vector3(2.3 * sc.x, 0.16 * sc.y, 2.1 * sc.z))
			_add_box_collider(col_body, Transform3D(Basis.IDENTITY, bridge_pos + Vector3(0.0, 0.65 * sc.y, 0.60 * sc.z)), Vector3(0.65 * sc.x, 1.1 * sc.y, 0.65 * sc.z))
			_add_box_collider(col_body, Transform3D(Basis.IDENTITY, ped_world + Vector3(0.0, 0.48 * sc.y, 0.0)), Vector3(0.66 * sc.x, 0.96 * sc.y, 0.66 * sc.z))
			for side: float in [-1.0, 1.0]:
				var c_w := bridge_pos + Vector3(side * 0.85 * sc.x, 0.46 * sc.y, -1.40 * sc.z)
				_add_box_collider(col_body, Transform3D(Basis(Vector3.UP, -side * deg_to_rad(12.0)), c_w), Vector3(1.0 * sc.x, 0.92 * sc.y, 0.68 * sc.z))
			return

	# Fallback procedural bridge if coalition_bridge_3d.glb is unavailable
	var st_rib: SurfaceTool = buckets["sts"]["rib_dark"]
	var st_warm: SurfaceTool = buckets["sts"]["wall_warm"]
	var st_lth: SurfaceTool = buckets["sts"]["leather"]
	var dais_c := Vector3(fwd_c.x, fwd_c.y, lerpf(aft_c.z, fwd_c.z, 0.45))
	_emit_box_both(st_rib, col_body, Transform3D(Basis.IDENTITY, dais_c + Vector3(0.0, 0.08, 0.0)), Vector3(1.55, 0.16, 1.45), Color(0.20, 0.23, 0.28))
	_emit_box_st(st_warm, Transform3D(Basis.IDENTITY, dais_c + Vector3(0.0, 0.17, 0.0)), Vector3(1.38, 0.03, 1.28), Color(0.76, 0.64, 0.48))
	_emit_box_st(st_lth, Transform3D(Basis.IDENTITY, dais_c + Vector3(0.0, 0.54, 0.05)), Vector3(0.62, 0.40, 0.58), Color(0.76, 0.38, 0.24))


static func _add_lounge_props(kit_parent: Node3D, col_body: StaticBody3D, region: Dictionary, to_x: Callable, to_z: Callable, deck_y: float, cell_m: float) -> void:
	var cells: Array = region["cells"]
	if cells.size() < 2:
		return
	var c_pt := _region_center(region)
	var cx := float(to_x.call(c_pt.y))
	var cz := float(to_z.call(c_pt.x))
	var side := 1.0 if cx >= 0.0 else -1.0

	# Galley unit against the outer bulkhead facing inward
	var gx_pos := Vector3(cx + side * (cell_m * 0.74), deck_y, cz)
	var g_in := Vector3(-side, 0.0, 0.0)
	var g_yaw := atan2(-g_in.x, -g_in.z)
	_spawn_kit(kit_parent, "galley_wall", gx_pos, g_yaw, Vector3(0.62, 0.78, 0.70), false)
	_add_box_collider(col_body, Transform3D(Basis(Vector3.UP, g_yaw), gx_pos + Vector3(0.0, 0.95, 0.0)), Vector3(2.05, 1.9, 0.56))

	# Bar counter facing across the lounge
	var bx_pos := Vector3(cx - side * 0.10, deck_y, cz + 0.30)
	var b_in := Vector3(side, 0.0, 0.0)
	var b_yaw := atan2(-b_in.x, -b_in.z)
	_spawn_kit(kit_parent, "bar_unit", bx_pos, b_yaw, Vector3(0.46, 0.74, 0.52), false)
	_add_box_collider(col_body, Transform3D(Basis(Vector3.UP, b_yaw), bx_pos + Vector3(0.0, 0.55, 0.0)), Vector3(1.85, 1.1, 0.75))


static func _add_cargo_props(buckets: Dictionary, col_body: StaticBody3D, region: Dictionary, to_x: Callable, to_z: Callable, deck_y: float, cell_m: float, prop_blocked_cells: Array[Vector3i] = []) -> void:
	var cells: Array = region["cells"]
	if cells.size() < 4:
		return
	var lv := int(region.get("deck", 0))
	var st_ind: SurfaceTool = buckets["sts"]["wall_ind"]
	var st_rib: SurfaceTool = buckets["sts"]["rib_dark"]
	var st_haz: SurfaceTool = buckets["sts"]["hazard"]
	var placed := 0
	for c: Vector2i in cells:
		if (c.x + c.y) % 5 != 0 or placed >= 4:
			continue
		var wx := float(to_x.call(float(c.y)))
		var wz := float(to_z.call(float(c.x)))
		if absf(wx) < cell_m * 0.8:
			continue
		placed += 1
		prop_blocked_cells.append(Vector3i(c.x, c.y, lv))
		var crate_col := Color(0.68, 0.56, 0.38) if placed % 2 == 0 else Color(0.46, 0.52, 0.58)
		_emit_box_both(st_ind, col_body, Transform3D(Basis.IDENTITY, Vector3(wx, deck_y + 0.44, wz)), Vector3(0.92, 0.88, 0.92), crate_col)
		_emit_box_st(st_rib, Transform3D(Basis.IDENTITY, Vector3(wx, deck_y + 0.44, wz)), Vector3(0.96, 0.16, 0.96), Color(0.20, 0.23, 0.28))
		_emit_box_st(st_haz, Transform3D(Basis.IDENTITY, Vector3(wx, deck_y + 0.89, wz)), Vector3(0.74, 0.04, 0.20), Color.WHITE)


static func _add_engineering_props(buckets: Dictionary, center: Vector3, ch: String) -> void:
	var st_rib: SurfaceTool = buckets["sts"]["rib_dark"]
	var st_emit: SurfaceTool = buckets["sts"]["emit_teal" if ch == "J" else "emit_warm"]
	_emit_box_st(st_rib, Transform3D(Basis.IDENTITY, center + Vector3(0.0, 1.05, 0.0)), Vector3(0.84, 2.1, 0.84), Color(0.22, 0.25, 0.30))
	for ry: float in [0.55, 1.05, 1.55]:
		_emit_box_st(st_emit, Transform3D(Basis.IDENTITY, center + Vector3(0.0, ry, 0.0)), Vector3(0.90, 0.14, 0.90), Color.WHITE)


static func _add_quarters_props(kit_parent: Node3D, col_body: StaticBody3D, center: Vector3, on_starboard: bool, cell_m: float) -> void:
	var side := 1.0 if on_starboard else -1.0
	var b_pos := center + Vector3(side * (cell_m * 0.34), 0.0, 0.0)
	var b_in := Vector3(-side, 0.0, 0.0)
	var yaw := atan2(-b_in.x, -b_in.z)
	_spawn_kit(kit_parent, "bunk_unit", b_pos, yaw, Vector3(0.66, 0.74, 0.66), false)
	_add_box_collider(col_body, Transform3D(Basis(Vector3.UP, yaw), b_pos + Vector3(0.0, 0.65, 0.0)), Vector3(1.55, 1.3, 0.95))


static func _add_medbay_props(kit_parent: Node3D, col_body: StaticBody3D, center: Vector3) -> void:
	_spawn_kit(kit_parent, "biobed", center, 0.0, Vector3(0.64, 0.74, 0.64), false)
	_add_box_collider(col_body, Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.50, 0.0)), Vector3(1.0, 1.0, 1.5))


# --- Snap Kit GLB Instancing & Material Helpers ------------------------------------------------------------------

static func _add_kit_wall(
	kit_parent: Node3D,
	buckets: Dictionary,
	edge_center: Vector3,
	in_dir: Vector3,
	cell_m: float,
	ch: String,
	gx: int,
	gy: int,
	corner_accum: Dictionary
) -> void:
	var n := in_dir.normalized()
	var tangent := Vector3.UP.cross(n).normalized()
	var is_ind := _is_industrial(ch)
	var yaw := atan2(-n.x, -n.z)
	var sc := Vector3(cell_m / 2.0, H_CEIL / 3.32, 0.68)
	var pos := edge_center + n * 0.02

	var pid := "wall_panel_2m"
	if is_ind:
		pid = "wall_pipes_2m" if (gx + gy) % 2 == 0 else "wall_locker_2m"
	elif ch == "B" or ch == "G":
		pid = "wall_screen_2m" if (gx + gy) % 2 == 0 else "wall_pad_2m"
	elif ch == "c" or ch == "T" or ch == "^":
		pid = "wall_pad_2m" if (gx + gy) % 2 == 0 else "wall_panel_2m"
	elif ch == "Q" or ch == "M":
		pid = "wall_screen_2m" if (gx + gy) % 3 == 0 else "wall_panel_2m"

	_spawn_kit(kit_parent, pid, pos, yaw, sc, is_ind)

	# Upper soffit backplate seals void space behind sloped overhead lockers & coves
	var st_rib: SurfaceTool = buckets["sts"]["wall_ind" if is_ind else "wall_warm"]
	var back_col := Color(0.28, 0.31, 0.35) if is_ind else Color(0.52, 0.46, 0.40)
	var back_basis := Basis(tangent, Vector3.UP, n)
	_emit_box_st(st_rib, Transform3D(back_basis, edge_center + n * 0.015 + Vector3(0.0, 2.00 + (H_CEIL - 2.00) * 0.5, 0.0)), Vector3(cell_m, H_CEIL - 2.00, 0.05), back_col)

	# Defer rib vs corner placement until all wall normals per vertex are known
	var hw := cell_m * 0.5
	for end_sign: float in [-1.0, 1.0]:
		var end_pt := edge_center + tangent * (hw * end_sign)
		var ckey := "%d,%d,%d" % [roundi(end_pt.x * 50.0), roundi(end_pt.y * 50.0), roundi(end_pt.z * 50.0)]
		if not corner_accum.has(ckey):
			corner_accum[ckey] = {"pos": end_pt, "normals": [], "is_ind": is_ind}
		var centry: Dictionary = corner_accum[ckey]
		if is_ind:
			centry["is_ind"] = true
		var nlist: Array = centry["normals"]
		var has_n := false
		for en: Vector3 in nlist:
			if en.distance_squared_to(n) < 0.01:
				has_n = true
				break
		if not has_n:
			nlist.append(n)


static func _commit_corner_pilasters(kit_parent: Node3D, buckets: Dictionary, corner_accum: Dictionary, cell_m: float) -> void:
	var quads_done := {}
	var seams_done := {}
	for ckey: String in corner_accum:
		var entry: Dictionary = corner_accum[ckey]
		var vpos: Vector3 = entry["pos"]
		var nlist: Array = entry["normals"]
		var is_ind: bool = bool(entry["is_ind"])
		var has_perp := false

		for i in nlist.size():
			var na: Vector3 = nlist[i]
			for j in range(i + 1, nlist.size()):
				var nb: Vector3 = nlist[j]
				if absf(na.dot(nb)) < 0.2:
					has_perp = true
					var s := (na + nb).normalized()
					var sx := 1 if s.x >= 0.0 else -1
					var sz := 1 if s.z >= 0.0 else -1
					var qkey := "%s|%d,%d" % [ckey, sx, sz]
					if quads_done.has(qkey):
						continue
					quads_done[qkey] = true
					# Seal diagonal corner pocket with slim matching-grain pilaster + sculpted rib_corner_16dir
					var st_col: SurfaceTool = buckets["sts"]["wall_ind" if is_ind else "wall_warm"]
					var pcol := Color(0.38, 0.40, 0.44) if is_ind else Color(0.62, 0.54, 0.46)
					var p_center := vpos + Vector3(float(sx) * 0.14, H_CEIL * 0.5, float(sz) * 0.14)
					_emit_box_st(st_col, Transform3D(Basis.IDENTITY, p_center), Vector3(0.30, H_CEIL, 0.30), pcol)
					var cyaw := atan2(-s.x, -s.z)
					_spawn_kit(kit_parent, "rib_corner_16dir", vpos + Vector3(float(sx) * 0.03, 0.0, float(sz) * 0.03), cyaw, Vector3(0.82, H_CEIL / 3.32, 0.68), is_ind)

		if not has_perp:
			for n: Vector3 in nlist:
				var skey := "%s|%d,%d" % [ckey, roundi(n.x * 10.0), roundi(n.z * 10.0)]
				if seams_done.has(skey):
					continue
				seams_done[skey] = true
				var syaw := atan2(-n.x, -n.z)
				_spawn_kit(kit_parent, "rib_std", vpos + n * 0.02, syaw, Vector3(maxf(0.84, cell_m / 2.0 * 1.15), H_CEIL / 3.32, 0.68), is_ind)


static func _apply_coalition_bridge_sbs(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(i)
				if mat is StandardMaterial3D:
					var smat := mat as StandardMaterial3D
					if smat.emission_enabled or smat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
						continue
					if _kit_shader == null and ResourceLoader.exists(SNAP_KIT_SHADER):
						_kit_shader = load(SNAP_KIT_SHADER) as Shader
					if _kit_shader == null:
						continue
					var pal := _get_solid_tex(smat.albedo_color)
					var shmat := ShaderMaterial.new()
					shmat.shader = _kit_shader
					shmat.set_shader_parameter("palette_tex", pal)
					var use_metal := smat.albedo_color.get_luminance() < 0.16
					shmat.set_shader_parameter("grain_tex", _load_tex(TEX_SBS_METAL if use_metal else TEX_SBS_PLASTER))
					shmat.set_shader_parameter("grain_scale", 1.25)
					shmat.set_shader_parameter("grain_strength", 0.52 if use_metal else 0.42)
					shmat.set_shader_parameter("roughness_val", smat.roughness)
					shmat.set_shader_parameter("metallic_val", smat.metallic)
					shmat.set_shader_parameter("tint", Color.WHITE)
					mi.set_surface_override_material(i, shmat)
	for child in node.get_children():
		_apply_coalition_bridge_sbs(child)


static func _get_solid_tex(col: Color) -> Texture2D:
	var key := col.to_html(false)
	if _solid_tex_cache.has(key):
		return _solid_tex_cache[key] as Texture2D
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(col)
	var tex := ImageTexture.create_from_image(img)
	_solid_tex_cache[key] = tex
	return tex


static func _spawn_kit(kit_parent: Node3D, piece_id: String, pos: Vector3, yaw: float, sc: Vector3, is_ind: bool) -> Node3D:
	var ps: PackedScene = _kit_scenes.get(piece_id, null)
	if ps == null:
		var path := SNAP_KIT_DIR + piece_id + ".glb"
		if not ResourceLoader.exists(path):
			return null
		ps = load(path) as PackedScene
		if ps == null:
			return null
		_kit_scenes[piece_id] = ps

	var inst := ps.instantiate() as Node3D
	if inst == null:
		return null
	inst.position = pos
	inst.rotation = Vector3(0.0, yaw, 0.0)
	inst.scale = sc
	_strip_colliders(inst)
	_apply_kit_materials(inst, is_ind)
	kit_parent.add_child(inst)
	return inst


static func _strip_colliders(node: Node) -> void:
	for child in node.get_children():
		if child is StaticBody3D or child is CollisionShape3D:
			node.remove_child(child)
			child.queue_free()
		else:
			_strip_colliders(child)


static func _apply_kit_materials(node: Node, is_ind: bool) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var scount := mi.mesh.get_surface_count()
			for i in scount:
				var mat := mi.get_active_material(i)
				if mat is StandardMaterial3D:
					var smat := mat as StandardMaterial3D
					if smat.albedo_texture == null:
						continue
					var tpath := smat.albedo_texture.resource_path
					if tpath.contains("ShipPalette"):
						var pal_tex := _canonical_kit_tex(smat.albedo_texture, "palette")
						var pmat := _get_kit_palette_material(pal_tex, is_ind, "palette")
						if pmat != null:
							mi.set_surface_override_material(i, pmat)
					elif tpath.contains("ShipScreens"):
						var scr_tex := _canonical_kit_tex(smat.albedo_texture, "screens")
						var emat := _get_kit_simple_material(scr_tex, true, "screens")
						mi.set_surface_override_material(i, emat)
					elif tpath.contains("ShipDetail"):
						var det_tex := _canonical_kit_tex(smat.albedo_texture, "detail")
						var dmat := _get_kit_simple_material(det_tex, false, "detail")
						mi.set_surface_override_material(i, dmat)
					else:
						var dmat := _get_kit_simple_material(smat.albedo_texture, false)
						mi.set_surface_override_material(i, dmat)
	for child in node.get_children():
		_apply_kit_materials(child, is_ind)


static func _get_kit_palette_material(pal_tex: Texture2D, is_ind: bool, cache_prefix: String = "") -> Material:
	var id_part := cache_prefix if cache_prefix != "" else pal_tex.resource_path
	var key := "%s|%s|sbs" % [id_part, "ind" if is_ind else "liv"]
	if _kit_palette_mats.has(key):
		return _kit_palette_mats[key] as Material
	if _kit_shader == null and ResourceLoader.exists(SNAP_KIT_SHADER):
		_kit_shader = load(SNAP_KIT_SHADER) as Shader
	if _kit_shader == null:
		return null
	var shmat := ShaderMaterial.new()
	shmat.shader = _kit_shader
	shmat.set_shader_parameter("palette_tex", pal_tex)
	shmat.set_shader_parameter("grain_tex", _load_tex(TEX_SBS_METAL if is_ind else TEX_SBS_PLASTER))
	shmat.set_shader_parameter("grain_scale", 1.25)
	shmat.set_shader_parameter("grain_strength", 0.62 if is_ind else 0.48)
	shmat.set_shader_parameter("roughness_val", 0.58 if is_ind else 0.68)
	shmat.set_shader_parameter("metallic_val", 0.28 if is_ind else 0.10)
	shmat.set_shader_parameter("tint", Color(0.84, 0.87, 0.92) if is_ind else Color(1.0, 0.95, 0.88))
	_kit_palette_mats[key] = shmat
	return shmat


static func _get_kit_simple_material(tex: Texture2D, is_screen: bool, cache_prefix: String = "") -> Material:
	var id_part := cache_prefix if cache_prefix != "" else tex.resource_path
	var key := "%s|%s|v2" % [id_part, "scr" if is_screen else "det"]
	if _kit_simple_mats.has(key):
		return _kit_simple_mats[key] as Material
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	if is_screen:
		m.albedo_color = Color(0.76, 0.80, 0.84)
		m.roughness = 0.35
		m.emission_enabled = true
		m.emission = Color(0.68, 0.72, 0.76)
		m.emission_texture = tex
		m.emission_energy_multiplier = 0.36
	else:
		m.roughness = 0.62
		m.metallic = 0.16
	_kit_simple_mats[key] = m
	return m


static func _add_box_collider(col_body: StaticBody3D, xform: Transform3D, size: Vector3) -> void:
	if col_body == null:
		return
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.transform = xform
	col_body.add_child(cs)


# --- Low-level Mesh & AO Helpers ---------------------------------------------------------------------------------

static func _emit_box_both(st: SurfaceTool, col_body: StaticBody3D, xform: Transform3D, size: Vector3, col: Color) -> void:
	if col_body != null:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		cs.shape = box
		cs.transform = xform
		col_body.add_child(cs)
	_emit_box_st(st, xform, size, col)


static func _emit_box_st(st: SurfaceTool, xform: Transform3D, size: Vector3, col: Color) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var corners := [
		xform * Vector3(-hx, -hy, -hz), # 0
		xform * Vector3(hx, -hy, -hz),  # 1
		xform * Vector3(hx, hy, -hz),   # 2
		xform * Vector3(-hx, hy, -hz),  # 3
		xform * Vector3(-hx, -hy, hz),  # 4
		xform * Vector3(hx, -hy, hz),   # 5
		xform * Vector3(hx, hy, hz),    # 6
		xform * Vector3(-hx, hy, hz),   # 7
	]
	var faces := [
		[0, 1, 2, 3, -(xform.basis.z)], # -Z
		[5, 4, 7, 6, xform.basis.z],    # +Z
		[4, 0, 3, 7, -(xform.basis.x)], # -X
		[1, 5, 6, 2, xform.basis.x],    # +X
		[3, 2, 6, 7, xform.basis.y],    # +Y
		[4, 5, 1, 0, -(xform.basis.y)], # -Y
	]
	for f: Array in faces:
		var a: Vector3 = corners[int(f[0])]
		var b: Vector3 = corners[int(f[1])]
		var c: Vector3 = corners[int(f[2])]
		var d: Vector3 = corners[int(f[3])]
		var n: Vector3 = (f[4] as Vector3).normalized()
		_emit_quad_ao(st, a, b, c, d, n, col, 0.88, 0.88, 0.98, 0.98, 0.75)


static func _emit_quad_ao(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	n: Vector3,
	col: Color,
	ao_a: float,
	ao_b: float,
	ao_c: float,
	ao_d: float,
	uv_scale: float
) -> void:
	var ca := col * ao_a
	var cb := col * ao_b
	var cc := col * ao_c
	var cd := col * ao_d
	var uv_a := _proj_uv(a, n, uv_scale)
	var uv_b := _proj_uv(b, n, uv_scale)
	var uv_c := _proj_uv(c, n, uv_scale)
	var uv_d := _proj_uv(d, n, uv_scale)

	if (c - a).cross(b - a).dot(n) < 0.0:
		_emit_v(st, a, n, ca, uv_a)
		_emit_v(st, d, n, cd, uv_d)
		_emit_v(st, c, n, cc, uv_c)
		_emit_v(st, a, n, ca, uv_a)
		_emit_v(st, c, n, cc, uv_c)
		_emit_v(st, b, n, cb, uv_b)
	else:
		_emit_v(st, a, n, ca, uv_a)
		_emit_v(st, b, n, cb, uv_b)
		_emit_v(st, c, n, cc, uv_c)
		_emit_v(st, a, n, ca, uv_a)
		_emit_v(st, c, n, cc, uv_c)
		_emit_v(st, d, n, cd, uv_d)


static func _emit_v(st: SurfaceTool, v: Vector3, n: Vector3, col: Color, uv: Vector2) -> void:
	st.set_normal(n)
	st.set_color(col)
	st.set_uv(uv)
	st.add_vertex(v)


static func _proj_uv(v: Vector3, n: Vector3, scale: float) -> Vector2:
	var an := n.abs()
	if an.y >= an.x and an.y >= an.z:
		return Vector2(v.x, v.z) * scale
	if an.x >= an.z:
		return Vector2(v.z, v.y) * scale
	return Vector2(v.x, v.y) * scale


static func _is_walkable(ch: String) -> bool:
	if ch == "" or not ShipFile.CATALOG.has(ch):
		return false
	return bool(ShipFile.CATALOG[ch][1])


static func _is_industrial(ch: String) -> bool:
	return ch == "C" or ch == "E" or ch == "J" or ch == "R" or ch == "L" or ch == "H" or ch == "A"


static func _open_pair(a: String, b: String) -> bool:
	if not _is_walkable(b):
		return false
	return a == b or (ShipFile.OPEN.has(a) and ShipFile.OPEN.has(b))


static func _cell_at(decks: Dictionary, L: int, Bm: int, lv: int, gx: int, gy: int) -> String:
	if not decks.has(lv) or gx < 0 or gy < 0 or gx >= L or gy >= Bm:
		return "."
	return (decks[lv] as PackedStringArray)[gy][gx]


static func _region_center(r: Dictionary) -> Vector2:
	var cells: Array = r["cells"]
	var sum := Vector2.ZERO
	for c: Vector2i in cells:
		sum += Vector2(c)
	return sum / maxf(1.0, float(cells.size()))
