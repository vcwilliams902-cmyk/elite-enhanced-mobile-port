class_name ShipHullMesher
extends RefCounted

## Procedural 3D outer-hull mesher for `.ship` deck-plan files (no Blender required).
##
## Converts a ShipFile hull dictionary into a faceted hard-surface Node3D in Godot flight
## coordinates (-Z bow, +Z stern, +Y dorsal, +X starboard), using a two-tier loft:
##   1. Main lower fuselage (Deck 0) with rounded chines, blunt nose radome, and flank stripe.
##   2. Stepped dorsal superstructure (Deck 1+) with sloped bridge glacis, recessed viewport,
##      and cabin window strips.
##   3. Shrouded aft engine cowlings (streamlined) or swept wings (wedge), recessed stern
##      thrusters, hemispherical turret domes, circular iris airlocks, and Alcubierre warp ring.

const PROC_HULL_SHADER_PATH := "res://shaders/ship_proc_hull.gdshader"
const FOLDING_RING_GLB := "res://assets/models/ships/modular/drive_twin_swept.glb"
const HeroShipBuilderRef := preload("res://scripts/hero_ship_builder.gd")
const ShipInteriorMesherRef := preload("res://scripts/ship/ship_interior_mesher.gd")


static func build_ship_node(hull: Dictionary, opts: Dictionary = {}) -> Node3D:
	var bp: Dictionary = hull.get("blueprint", {})
	var plan: Dictionary = hull.get("plan", {})
	if bp.is_empty() or plan.is_empty():
		return null

	var meta: Dictionary = bp.get("meta", {})
	var grid: Dictionary = bp.get("grid", {})
	var hull_cfg: Dictionary = bp.get("hull", {})
	var paint: Dictionary = hull_cfg.get("paint", {})

	var id := String(meta.get("id", hull.get("id", "proc_ship")))
	var cell_m := float(grid.get("cell_m", 1.5))
	var deck_h := float(grid.get("deck_height_m", 3.0))
	var L := int(plan.get("length", 14))
	var Bm := int(plan.get("beam", 7))
	var decks: Dictionary = plan.get("decks", {})
	var regions: Array = plan.get("regions", [])

	var style := String(hull_cfg.get("style", "streamlined"))
	var pad_m := clampf(float(hull_cfg.get("padding_cells", 0.5)), 0.25, 2.0) * cell_m
	var bow_taper := clampf(float(hull_cfg.get("bow_taper", 0.6)), 0.0, 1.0)
	var stern_taper := clampf(float(hull_cfg.get("stern_taper", 0.2)), 0.0, 1.0)
	var drive_type := String(hull_cfg.get("drive", "warp_ring"))

	var c_primary := Color.html(String(paint.get("primary", "#D4D2CC")))
	var c_secondary := Color.html(String(paint.get("secondary", "#2E3540")))
	var c_accent := Color.html(String(paint.get("accent", "#A8322E")))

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
	var occ_len_m := float(max_x - min_x + 1) * cell_m

	var to_z := func(gx: float) -> float:
		return -(gx - mid_x) * cell_m
	var to_x := func(gy: float) -> float:
		return (gy - mid_y) * cell_m

	var cols_n := max_x - min_x + 1
	var raw_w_main := PackedFloat32Array()
	var raw_w_sup := PackedFloat32Array()
	var raw_y_bot := PackedFloat32Array()
	var raw_y_top_main := PackedFloat32Array()
	var raw_y_top_sup := PackedFloat32Array()
	raw_w_main.resize(cols_n)
	raw_w_sup.resize(cols_n)
	raw_y_bot.resize(cols_n)
	raw_y_top_main.resize(cols_n)
	raw_y_top_sup.resize(cols_n)

	var base_lv := int(levels[0])
	var has_superstructure := levels.size() > 1

	for i in cols_n:
		var gx := min_x + i
		var half_w := 0.0
		var sup_w := 0.0
		var max_sup_lv := base_lv
		for lv in levels:
			var rows: PackedStringArray = decks[lv]
			var lv_w := 0.0
			var has_cell := false
			for gy in Bm:
				if rows[gy][gx] != ".":
					has_cell = true
					var edge_dist := (absf(float(gy) - mid_y) + 0.5) * cell_m
					lv_w = maxf(lv_w, edge_dist)
			if has_cell:
				half_w = maxf(half_w, lv_w)
				if int(lv) > base_lv:
					sup_w = maxf(sup_w, lv_w)
					max_sup_lv = maxi(max_sup_lv, int(lv))
		if half_w <= 0.0:
			half_w = cell_m * 0.75
		raw_w_main[i] = half_w + pad_m
		raw_w_sup[i] = (sup_w + pad_m * 0.65) if sup_w > 0.0 else 0.0
		raw_y_bot[i] = -0.35
		raw_y_top_main[i] = deck_h - 0.06
		raw_y_top_sup[i] = float(max_sup_lv - base_lv + 1) * deck_h + 0.28 if sup_w > 0.0 else 0.0

	# Fairing pass on the main hull width so 1-cell grid steps become smooth curves.
	var w_main := raw_w_main.duplicate()
	for i in cols_n:
		if raw_w_sup[i] > 0.0:
			w_main[i] = maxf(w_main[i], raw_w_sup[i] * 1.18)
	for _pass in 5:
		var wm2 := w_main.duplicate()
		for i in cols_n:
			var prev_i := maxi(0, i - 1)
			var next_i := mini(cols_n - 1, i + 1)
			var min_floor := maxf(raw_w_main[i], raw_w_sup[i] * 1.18 if raw_w_sup[i] > 0.0 else 0.0)
			wm2[i] = maxf(min_floor, w_main[prev_i] * 0.28 + w_main[i] * 0.44 + w_main[next_i] * 0.28)
		w_main = wm2

	if cols_n >= 3 and stern_taper > 0.01:
		var aft_k := clampf(stern_taper * 0.35, 0.0, 0.22)
		w_main[0] = maxf(raw_w_main[0] * 0.94, w_main[0] * (1.0 - aft_k))

	# Build longitudinal stations for Deck 0 main fuselage (stern -> bow).
	var stations: Array[Dictionary] = []
	var z_stern_edge := float(to_z.call(float(min_x) - 0.5))
	var stern_ext := clampf(cell_m * 0.85, 0.9, 1.5)
	var st_scale := 1.0 - stern_taper * 0.22
	stations.append({
		"z": z_stern_edge + stern_ext,
		"w_main": maxf(1.2, w_main[0] * st_scale * 0.92),
		"y_bot": raw_y_bot[0] + 0.20,
		"y_top": raw_y_top_main[0] - 0.25,
		"zone": "stern_tip",
	})
	stations.append({
		"z": z_stern_edge + stern_ext * 0.32,
		"w_main": w_main[0] * (1.0 - stern_taper * 0.08),
		"y_bot": raw_y_bot[0] + 0.05,
		"y_top": raw_y_top_main[0] - 0.05,
		"zone": "body",
	})

	for i in cols_n:
		var gx := min_x + i
		stations.append({
			"z": float(to_z.call(float(gx))),
			"w_main": w_main[i],
			"y_bot": raw_y_bot[i],
			"y_top": raw_y_top_main[i],
			"zone": "body",
		})

	# Blunt rounded-cone prow & radome cap ahead of x = max_x.
	var last_i := cols_n - 1
	var z_bow_edge := float(to_z.call(float(max_x) + 0.5))
	var prow_len := maxf(4.2, occ_len_m * (0.14 + 0.11 * bow_taper))
	var bow_w0 := w_main[last_i]
	var bow_yb0 := raw_y_bot[last_i]
	var bow_yt0 := raw_y_top_main[last_i]
	var bow_yc := lerpf(bow_yb0, bow_yt0, 0.45)

	var prow_steps := [
		[0.24, 0.84, 0.90, "prow"],
		[0.52, 0.62, 0.74, "prow"],
		[0.72, 0.46, 0.60, "collar"],
		[0.88, 0.34, 0.46, "nose_cap"],
		[1.00, 0.16, 0.24, "nose_cap"],
	]
	for ps: Array in prow_steps:
		var t := float(ps[0])
		var wt := lerpf(1.0, float(ps[1]), 0.45 + 0.55 * bow_taper)
		var ht := lerpf(1.0, float(ps[2]), 0.45 + 0.55 * bow_taper)
		stations.append({
			"z": z_bow_edge - prow_len * t,
			"w_main": maxf(0.55, bow_w0 * wt),
			"y_bot": lerpf(bow_yc, bow_yb0, ht),
			"y_top": lerpf(bow_yc, bow_yt0, ht),
			"zone": String(ps[3]),
		})

	var root := Node3D.new()
	root.name = "ProcShip_" + id
	var hull_mat := _make_hull_material()

	var ramp_cut_z := 0.0
	var ramp_cut_side := 0.0
	var ramp_half_w := 0.0
	if bool(opts.get("add_boarding_ramp", false)):
		for r: Dictionary in regions:
			if String(r["ch"]) == "A" and int(r["deck"]) == base_lv:
				var ac := _region_center(r)
				ramp_cut_z = float(to_z.call(ac.x))
				ramp_cut_side = 1.0 if float(to_x.call(ac.y)) >= 0.0 else -1.0
				ramp_half_w = float(_sample_station(stations, ramp_cut_z)["w_main"])
				break

	# 1) Main Deck 0 fuselage mesh.
	var hull_st := SurfaceTool.new()
	hull_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rings: Array = []
	for s in stations:
		rings.append(_station_ring(s, style))

	# Smooth vertex normals for the curved prow, collar and nose cap (flat per-quad shading faceted the radome).
	var ring_n: Array = _ring_normals(rings, stations)

	for s_idx in range(stations.size() - 1):
		var r0: Array = rings[s_idx]
		var r1: Array = rings[s_idx + 1]
		var z_mid := (float(stations[s_idx]["z"]) + float(stations[s_idx + 1]["z"])) * 0.5
		var yc_mid := (float(stations[s_idx]["y_bot"]) + float(stations[s_idx]["y_top"])) * 0.5
		var zone := String(stations[s_idx + 1]["zone"])
		var n_pts := r0.size()
		for p in n_pts:
			if ramp_cut_side != 0.0 and absf(z_mid - ramp_cut_z) <= 0.72:
				if (ramp_cut_side < 0.0 and (p == 7 or p == 8)) or (ramp_cut_side > 0.0 and (p == 2 or p == 3)):
					continue
			var np := (p + 1) % n_pts
			var a: Vector3 = r0[p]
			var b: Vector3 = r1[p]
			var c: Vector3 = r1[np]
			var d: Vector3 = r0[np]
			var col := _quad_paint(p, zone, c_primary, c_secondary, c_accent)
			var mid_pt := (a + b + c + d) * 0.25
			var hint := Vector3(mid_pt.x, mid_pt.y - yc_mid, mid_pt.z - z_mid)
			if zone == "prow" or zone == "collar" or zone == "nose_cap":
				var nr0: Array = ring_n[s_idx]
				var nr1: Array = ring_n[s_idx + 1]
				_push_quad_smooth(hull_st, a, b, c, d, nr0[p], nr1[p], nr1[np], nr0[np], col, hint)
			else:
				_push_quad_outward(hull_st, a, b, c, d, col, hint)

	_cap_ring(hull_st, rings[0], true, c_secondary)
	_cap_ring(hull_st, rings[rings.size() - 1], false, c_secondary)

	# Forward nose sensor/bay recessed detail on Deck 0 prow
	if style == "streamlined" or style == "wedge":
		_add_nose_bay_detail(hull_st, stations, z_bow_edge, prow_len, c_secondary)

	# 2) Stepped Dorsal Superstructure (Deck 1+) with sloped bridge glacis & cabin windows.
	var sup_bounds := {}
	if has_superstructure:
		sup_bounds = _add_dorsal_superstructure(
			root, hull_st, raw_w_sup, raw_y_top_sup, raw_y_top_main, min_x, to_z,
			c_primary, c_secondary, c_accent, hull_mat
		)

	# 3) Curved Aft Engine Cowlings (streamlined) or Swept Wings (wedge).
	var cowl_extent_w := 0.0
	if style == "streamlined":
		cowl_extent_w = _add_aft_engine_cowlings(root, hull_st, stations, c_primary, c_secondary, c_accent)
	elif style == "wedge":
		_add_swept_wings(hull_st, stations, occ_len_m, c_primary, c_secondary, c_accent, root)

	# 4) Circular Iris-Valve Airlocks & Sensor Blisters.
	var skip_first_collar := bool(opts.get("add_boarding_ramp", false))
	for r: Dictionary in regions:
		var ch := String(r["ch"])
		if ch == "A":
			if skip_first_collar and int(r["deck"]) == base_lv:
				skip_first_collar = false
				continue
			_add_airlock_collar(hull_st, r, stations, to_x, to_z, float(int(r["deck"]) - base_lv) * deck_h, cell_m, c_secondary, c_accent)
		elif ch == "S" and int(r["deck"]) == base_lv:
			_add_sensor_blister(hull_st, r, stations, to_x, to_z, c_secondary, c_accent)

	var hull_mi := MeshInstance3D.new()
	hull_mi.name = "FuselageMesh"
	hull_mi.mesh = hull_st.commit()
	hull_mi.material_override = hull_mat
	root.add_child(hull_mi)

	# 5) Stern thruster pods, bridge cockpit metadata, hemispherical turrets, and Alcubierre warp ring.
	_add_thruster_pods(root, regions, stations, to_x, to_z, base_lv, deck_h, cell_m, c_secondary, hull_mat)
	var cockpit_pos := _resolve_cockpit_and_single_canopy(
		root, regions, stations, sup_bounds, to_x, to_z, base_lv, deck_h, c_secondary, c_accent, hull_mat
	)
	_add_hardpoint_turrets(
		root, regions, stations, sup_bounds, to_x, to_z, base_lv, deck_h,
		c_primary, c_secondary, c_accent, hull_mat, bool(opts.get("skip_turret_domes", false))
	)

	if drive_type == "warp_ring":
		var fold_t := float(opts.get("fold_t", 0.0))
		_add_alcubierre_warp_ring(root, stations, occ_len_m, cowl_extent_w, fold_t, c_primary, c_secondary, c_accent, hull_mat)

	if bool(opts.get("include_interior", false)):
		var int_opts := opts.duplicate()
		if ramp_half_w > 0.0:
			int_opts["hull_half_w_at_ramp"] = ramp_half_w
		var interior := ShipInteriorMesherRef.build_interior(hull, int_opts)
		if interior != null:
			root.add_child(interior)
			for meta_key: String in ["walk_spawn", "helm_pos", "board_spawn", "interior_bounds"]:
				if interior.has_meta(meta_key):
					root.set_meta(meta_key, interior.get_meta(meta_key))

	var bounds := _compute_bounds(root)
	root.set_meta("cockpit_pos", cockpit_pos)
	root.set_meta("bounds", bounds)
	root.set_meta("length_m", bounds.size.z)
	root.set_meta("beam_m", bounds.size.x)
	root.set_meta("height_m", bounds.size.y)
	return root


static func _make_hull_material() -> Material:
	if ResourceLoader.exists(PROC_HULL_SHADER_PATH):
		var sm := ShaderMaterial.new()
		sm.shader = load(PROC_HULL_SHADER_PATH)
		return sm
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.55
	mat.metallic = 0.25
	return mat


## 14-point rounded-chine main fuselage profile (curved belly, distinct flank stripe, flat dorsal deck).
static func _station_ring(s: Dictionary, style: String) -> Array[Vector3]:
	var z := float(s["z"])
	var wm := float(s["w_main"])
	var yb := float(s["y_bot"])
	var yt := float(s["y_top"])
	var ht := maxf(0.4, yt - yb)

	var w_deck := wm * 0.93
	var w_shoulder := wm * 0.98
	var w_waist_hi := wm * 0.99
	var w_waist_lo := wm
	var w_chine := wm * 0.82
	var w_belly := wm * 0.46

	var y_shoulder := yt - ht * 0.08
	var y_whi := yb + ht * 0.56
	var y_wlo := yb + ht * 0.34
	var y_chine := yb + ht * 0.14

	if style == "wedge":
		w_deck = wm * 0.34
		w_shoulder = wm * 0.68
		w_chine = wm * 0.88
		y_whi = yb + ht * 0.48
		y_wlo = yb + ht * 0.28
	elif style == "cylinder":
		w_deck = wm * 0.40
		w_shoulder = wm * 0.78
		w_chine = wm * 0.78
		w_belly = wm * 0.40
		y_whi = yb + ht * 0.64
		y_wlo = yb + ht * 0.36
	elif style == "box":
		w_deck = wm * 0.86
		w_shoulder = wm * 0.97
		w_chine = wm * 0.96
		w_belly = wm * 0.86
		y_shoulder = yt - ht * 0.06
		y_chine = yb + ht * 0.06
	elif style == "saucer":
		w_deck = wm * 0.38
		w_shoulder = wm * 0.74
		w_chine = wm * 0.74
		w_belly = wm * 0.38

	return [
		Vector3(w_deck, yt, z),           # 0  dorsal deck R
		Vector3(w_shoulder, y_shoulder, z), # 1  shoulder bevel R
		Vector3(w_waist_hi, y_whi, z),    # 2  upper waist R
		Vector3(w_waist_lo, y_wlo, z),    # 3  lower waist R (stripe)
		Vector3(w_chine, y_chine, z),     # 4  lower chine R
		Vector3(w_belly, yb, z),          # 5  belly R
		Vector3(-w_belly, yb, z),         # 6  belly L
		Vector3(-w_chine, y_chine, z),    # 7  lower chine L
		Vector3(-w_waist_lo, y_wlo, z),   # 8  lower waist L (stripe)
		Vector3(-w_waist_hi, y_whi, z),   # 9  upper waist L
		Vector3(-w_shoulder, y_shoulder, z), # 10 shoulder bevel L
		Vector3(-w_deck, yt, z),          # 11 dorsal deck L
	]


static func _quad_paint(edge_idx: int, zone: String, c_pri: Color, c_sec: Color, c_acc: Color) -> Color:
	if zone == "nose_cap" or zone == "stern_tip":
		return c_sec
	if zone == "collar":
		return c_sec.darkened(0.28)
	# Continuous horizontal crimson flank stripe (edges 2 and 8: between y_whi and y_wlo)
	if edge_idx == 2 or edge_idx == 8:
		return c_acc
	# Subtle darker ventral belly
	if edge_idx == 5:
		return c_sec.lerp(c_pri, 0.25)
	return c_pri


## Recessed forward sensor/landing bay panel on the Deck 0 dorsal nose slope.
static func _add_nose_bay_detail(st: SurfaceTool, stations: Array[Dictionary], z_bow_edge: float, prow_len: float, c_sec: Color) -> void:
	var z_bay := z_bow_edge - prow_len * 0.36
	var s := _sample_station(stations, z_bay)
	var bw := float(s["w_main"]) * 0.42
	var by := float(s["y_top"]) - 0.14
	_add_chamfer_box(st, Vector3(0.0, by, z_bay), Vector3(bw, 0.32, prow_len * 0.34), c_sec.darkened(0.18))
	_add_chamfer_box(st, Vector3(0.0, by + 0.08, z_bay + 0.1), Vector3(bw * 0.70, 0.26, prow_len * 0.24), c_sec.darkened(0.42))


## Builds the stepped Deck 1+ dorsal superstructure with sloped bridge glacis, recessed viewport, and cabin windows.
static func _add_dorsal_superstructure(
	root: Node3D,
	hull_st: SurfaceTool,
	raw_w_sup: PackedFloat32Array,
	raw_y_top_sup: PackedFloat32Array,
	raw_y_top_main: PackedFloat32Array,
	min_x: int,
	to_z: Callable,
	c_pri: Color,
	c_sec: Color,
	c_acc: Color,
	hull_mat: Material
) -> Dictionary:
	var cols_n := raw_w_sup.size()
	var sup_min_i := cols_n
	var sup_max_i := -1
	for i in cols_n:
		if raw_w_sup[i] > 0.0:
			sup_min_i = mini(sup_min_i, i)
			sup_max_i = maxi(sup_max_i, i)
	if sup_max_i < sup_min_i:
		return {}

	var sup_w := raw_w_sup.duplicate()
	for i in range(sup_min_i, sup_max_i + 1):
		var prev_i := maxi(sup_min_i, i - 1)
		var next_i := mini(sup_max_i, i + 1)
		sup_w[i] = maxf(raw_w_sup[i], maxf(raw_w_sup[prev_i], raw_w_sup[next_i]) * 0.96) + 0.25

	var sup_stations: Array[Dictionary] = []
	var z_aft_body := float(to_z.call(float(min_x + sup_min_i) - 0.55))
	var z_fwd_body := float(to_z.call(float(min_x + sup_max_i) + 0.55))

	var y_deck_anchor := raw_y_top_main[sup_min_i] - 0.14
	var y_roof := raw_y_top_sup[sup_max_i]

	# Aft sloped bulkhead ramp
	sup_stations.append({
		"z": z_aft_body + 1.8,
		"w": sup_w[sup_min_i] * 0.96,
		"yb": y_deck_anchor,
		"yt": y_deck_anchor + 0.55,
		"zone": "aft_slope",
	})

	for i in range(sup_min_i, sup_max_i + 1):
		var z_i := float(to_z.call(float(min_x + i)))
		var is_aft_band := (i <= sup_min_i + 2)
		sup_stations.append({
			"z": z_i,
			"w": sup_w[i],
			"yb": raw_y_top_main[i] - 0.14,
			"yt": raw_y_top_sup[i],
			"zone": "aft_stripe" if is_aft_band else "cabin",
		})

	# Forward 38-deg sloped bridge glacis descending onto Deck 0 ahead of the Bridge front wall
	var glacis_len := maxf(3.6, (y_roof - y_deck_anchor) * 1.35)
	var z_glacis_mid := z_fwd_body - glacis_len * 0.50
	var z_glacis_end := z_fwd_body - glacis_len
	var w_fwd := sup_w[sup_max_i]
	sup_stations.append({
		"z": z_fwd_body,
		"w": w_fwd,
		"yb": y_deck_anchor,
		"yt": y_roof,
		"zone": "glacis",
	})
	sup_stations.append({
		"z": z_glacis_mid,
		"w": w_fwd * 0.96,
		"yb": y_deck_anchor,
		"yt": lerpf(y_roof, y_deck_anchor + 0.45, 0.50),
		"zone": "glacis",
	})
	sup_stations.append({
		"z": z_glacis_end,
		"w": w_fwd * 0.88,
		"yb": y_deck_anchor,
		"yt": y_deck_anchor + 0.10,
		"zone": "glacis",
	})

	var rings: Array = []
	for s in sup_stations:
		var z := float(s["z"])
		var w := float(s["w"])
		var yb := float(s["yb"])
		var yt := float(s["yt"])
		var w_top := w * 0.88
		var w_base := w
		var y_bevel := lerpf(yb, yt, 0.86)
		rings.append([
			Vector3(w_top, yt, z),
			Vector3(w_base * 0.96, y_bevel, z),
			Vector3(w_base, yb, z),
			Vector3(-w_base, yb, z),
			Vector3(-w_base * 0.96, y_bevel, z),
			Vector3(-w_top, yt, z),
		])

	for s_idx in range(sup_stations.size() - 1):
		var r0: Array = rings[s_idx]
		var r1: Array = rings[s_idx + 1]
		var z_mid := (float(sup_stations[s_idx]["z"]) + float(sup_stations[s_idx + 1]["z"])) * 0.5
		var yc_mid := (float(sup_stations[s_idx]["yb"]) + float(sup_stations[s_idx]["yt"])) * 0.5
		var zone := String(sup_stations[s_idx + 1]["zone"])
		for p in r0.size():
			if p == 2:
				continue  # never emit bottom ceiling sheet down into Deck 0
			var np := (p + 1) % r0.size()
			var col := c_pri
			if zone == "aft_stripe" and (p == 5 or p == 0 or p == 1 or p == 4):
				col = c_acc
			elif zone == "aft_slope":
				col = c_sec
			var mid_pt: Vector3 = (r0[p] + r1[p] + r1[np] + r0[np]) * 0.25
			var hint := Vector3(mid_pt.x, mid_pt.y - yc_mid, mid_pt.z - z_mid)
			_push_quad_outward(hull_st, r0[p], r1[p], r1[np], r0[np], col, hint)

	_cap_ring(hull_st, rings[0], true, c_sec)
	_cap_ring(hull_st, rings[rings.size() - 1], false, c_sec)

	# Recessed dark bridge viewport built flush into the forward sloped glacis
	var glass_st := SurfaceTool.new()
	glass_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var gv_w_top := w_fwd * 0.44
	var gv_w_bot := w_fwd * 0.40
	var gv_z0 := z_fwd_body - glacis_len * 0.16
	var gv_z1 := z_fwd_body - glacis_len * 0.74
	var gv_y0 := lerpf(y_roof, y_deck_anchor + 0.32, 0.16)
	var gv_y1 := lerpf(y_roof, y_deck_anchor + 0.32, 0.74)
	var glacis_n := Vector3(0.0, gv_z0 - gv_z1, -(gv_y0 - gv_y1)).normalized()
	var bz_pad := 0.24
	var bw_pad := 0.28
	var b00 := Vector3(-(gv_w_top + bw_pad), gv_y0 + 0.10, gv_z0 + bz_pad) + glacis_n * 0.04
	var b10 := Vector3(gv_w_top + bw_pad, gv_y0 + 0.10, gv_z0 + bz_pad) + glacis_n * 0.04
	var b11 := Vector3(gv_w_bot + bw_pad, gv_y1 - 0.10, gv_z1 - bz_pad) + glacis_n * 0.04
	var b01 := Vector3(-(gv_w_bot + bw_pad), gv_y1 - 0.10, gv_z1 - bz_pad) + glacis_n * 0.04
	_push_quad_outward(hull_st, b00, b10, b11, b01, c_sec, glacis_n)
	var g_off := glacis_n * 0.07
	_push_quad_outward(
		glass_st,
		Vector3(-gv_w_top, gv_y0, gv_z0) + g_off,
		Vector3(gv_w_top, gv_y0, gv_z0) + g_off,
		Vector3(gv_w_bot, gv_y1, gv_z1) + g_off,
		Vector3(-gv_w_bot, gv_y1, gv_z1) + g_off,
		Color(0.08, 0.14, 0.20),
		glacis_n
	)

	# Dark recessed cabin window strips along both upper side walls of Deck 1
	var win_z_start := z_aft_body + 0.3
	var win_z_end := z_fwd_body + 0.6
	var win_count := maxi(3, int(absf(win_z_start - win_z_end) / 1.45))
	for wi in win_count:
		var wz := lerpf(win_z_start, win_z_end, (float(wi) + 0.5) / float(win_count))
		var s_w := _sample_sup_station(sup_stations, wz)
		var wx := float(s_w["w"]) * 0.90
		var wy := lerpf(float(s_w["yb"]), float(s_w["yt"]), 0.72)
		for side: float in [-1.0, 1.0]:
			_add_chamfer_box(glass_st, Vector3(wx * side, wy, wz), Vector3(0.28, 0.42, 0.78), Color(0.08, 0.14, 0.20))

	var gmi := MeshInstance3D.new()
	gmi.name = "SuperstructureWindows"
	gmi.mesh = glass_st.commit()
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.09, 0.16, 0.24)
	gmat.metallic = 0.70
	gmat.roughness = 0.16
	gmat.emission_enabled = true
	gmat.emission = Color(0.06, 0.14, 0.22)
	gmat.emission_energy_multiplier = 0.45
	gmi.material_override = gmat
	root.add_child(gmi)

	return {
		"z_aft": z_aft_body + 1.5,
		"z_fwd": z_fwd_body,
		"y_roof": y_roof,
		"w": w_fwd,
		"stations": sup_stations,
	}


static func _sample_sup_station(sup_stations: Array[Dictionary], z: float) -> Dictionary:
	if z >= float(sup_stations[0]["z"]):
		return sup_stations[0]
	for i in range(sup_stations.size() - 1):
		var z0 := float(sup_stations[i]["z"])
		var z1 := float(sup_stations[i + 1]["z"])
		if z <= z0 and z >= z1:
			var t := (z0 - z) / maxf(0.001, z0 - z1)
			return {
				"z": z,
				"w": lerpf(float(sup_stations[i]["w"]), float(sup_stations[i + 1]["w"]), t),
				"yb": lerpf(float(sup_stations[i]["yb"]), float(sup_stations[i + 1]["yb"]), t),
				"yt": lerpf(float(sup_stations[i]["yt"]), float(sup_stations[i + 1]["yt"]), t),
			}
	return sup_stations[sup_stations.size() - 1]


## Canon Beowulf curved/arched side engine cowlings hugging the mid-aft flanks.
static func _add_aft_engine_cowlings(
	root: Node3D,
	st: SurfaceTool,
	stations: Array[Dictionary],
	c_pri: Color,
	c_sec: Color,
	c_acc: Color
) -> float:
	var z_aft := float(stations[0]["z"])
	var z_fwd := float(stations[stations.size() - 1]["z"])
	var z_front := lerpf(z_aft, z_fwd, 0.36)
	var z_mid := lerpf(z_aft, z_fwd, 0.22)
	var z_back := lerpf(z_aft, z_fwd, 0.08)

	var max_w := 0.0
	for s in stations:
		max_w = maxf(max_w, float(s["w_main"]))

	var s_f := _sample_station(stations, z_front)
	var s_m := _sample_station(stations, z_mid)
	var s_b := _sample_station(stations, z_back)

	var cowl_outer_w := max_w + 1.85
	var y_top := float(s_m["y_top"]) - 0.08
	var y_bot := float(s_m["y_bot"]) + 0.32
	var y_c := (y_top + y_bot) * 0.5
	var r_y := (y_top - y_bot) * 0.52

	# 4 longitudinal slices per cowling (front lip -> front-mid -> rear-mid -> tapered rear)
	var z_slices := [z_front, lerpf(z_front, z_mid, 0.55), z_mid, z_back]
	var x_flare := [0.92, 1.0, 0.98, 0.84]
	var r_scale := [0.95, 1.02, 1.0, 0.86]

	const ARC_STEPS := 7
	for side: float in [-1.0, 1.0]:
		var outer_grid: Array = []
		var inner_grid: Array = []
		for si in z_slices.size():
			var zs := float(z_slices[si])
			var ss := _sample_station(stations, zs)
			var x_in := float(ss["w_main"]) * 0.80 * side
			var x_out := cowl_outer_w * float(x_flare[si]) * side
			var o_row: Array[Vector3] = []
			var i_row: Array[Vector3] = []
			for ai in ARC_STEPS:
				var u := float(ai) / float(ARC_STEPS - 1)
				var ang := lerpf(PI * 0.44, -PI * 0.44, u)  # top arch down to lower chine
				var ca := cos(ang)
				var sa := sin(ang)
				var xo := lerpf(x_in, x_out, pow(ca, 0.65))
				var xi := lerpf(x_in * 0.95, x_out - 0.55 * side, pow(ca, 0.65))
				var yo := y_c + sa * r_y * float(r_scale[si])
				var yi := y_c + sa * (r_y * float(r_scale[si]) - 0.42)
				o_row.append(Vector3(xo, yo, zs))
				i_row.append(Vector3(xi, yi, zs))
			outer_grid.append(o_row)
			inner_grid.append(i_row)

		# Outer curved shroud + crimson stripe band on slice 1..2 (smooth grid normals, not per-facet)
		var outer_n: Array = _grid_normals(outer_grid, y_c)
		for si in range(z_slices.size() - 1):
			var col_slice := c_acc if si == 1 else c_pri
			var o0: Array = outer_grid[si]
			var o1: Array = outer_grid[si + 1]
			var i0: Array = inner_grid[si]
			var i1: Array = inner_grid[si + 1]
			for ai in range(ARC_STEPS - 1):
				var mid_o: Vector3 = (o0[ai] + o1[ai] + o1[ai + 1] + o0[ai + 1]) * 0.25
				var on: Array = outer_n[si]
				var on1: Array = outer_n[si + 1]
				_push_quad_smooth(st, o0[ai], o1[ai], o1[ai + 1], o0[ai + 1],
					on[ai], on1[ai], on1[ai + 1], on[ai + 1], col_slice, mid_o - Vector3(0.0, y_c, mid_o.z))
				var mid_i: Vector3 = (i0[ai] + i1[ai] + i1[ai + 1] + i0[ai + 1]) * 0.25
				_push_quad_outward(st, i0[ai], i1[ai], i1[ai + 1], i0[ai + 1], c_sec.darkened(0.25), Vector3(0.0, y_c, mid_i.z) - mid_i)

			# Top and bottom edges closing outer to inner
			_push_quad_outward(st, o0[0], o1[0], i1[0], i0[0], c_sec, Vector3.UP)
			_push_quad_outward(st, o0[ARC_STEPS - 1], o1[ARC_STEPS - 1], i1[ARC_STEPS - 1], i0[ARC_STEPS - 1], c_sec, Vector3.DOWN)

		# Front intake lip & recessed dark intake grille
		var of0: Array = outer_grid[0]
		var if0: Array = inner_grid[0]
		var ob0: Array = outer_grid[z_slices.size() - 1]
		var ib0: Array = inner_grid[z_slices.size() - 1]
		for ai in range(ARC_STEPS - 1):
			_push_quad_outward(st, of0[ai], of0[ai + 1], if0[ai + 1], if0[ai], c_sec, Vector3.FORWARD)
			_push_quad_outward(st, ob0[ai], ob0[ai + 1], ib0[ai + 1], ib0[ai], c_sec, Vector3.BACK)
			# Dark recessed grille face inside front intake
			_push_quad_outward(st, Vector3(float(s_f["w_main"]) * 0.82 * side, if0[ai].y, z_front + 0.45),
				Vector3(float(s_f["w_main"]) * 0.82 * side, if0[ai + 1].y, z_front + 0.45),
				if0[ai + 1] + Vector3(0, 0, 0.45), if0[ai] + Vector3(0, 0, 0.45),
				c_sec.darkened(0.45), Vector3.FORWARD)

		# Glowing port (red) / starboard (green) navigation beacon on outer aft cowling flank
		var nav := MeshInstance3D.new()
		nav.name = "NavLight_%s" % ("R" if side > 0.0 else "L")
		var sm := SphereMesh.new()
		sm.radius = 0.22
		sm.height = 0.44
		nav.mesh = sm
		nav.position = Vector3((cowl_outer_w - 0.12) * side, y_c - 0.15, lerpf(z_mid, z_back, 0.35))
		var nmat := StandardMaterial3D.new()
		var ncol := Color(0.2, 1.0, 0.45) if side > 0.0 else Color(1.0, 0.20, 0.18)
		nmat.albedo_color = ncol
		nmat.emission_enabled = true
		nmat.emission = ncol
		nmat.emission_energy_multiplier = 3.2
		nav.material_override = nmat
		root.add_child(nav)

	return cowl_outer_w


## Swept, beveled airfoil stub-wings (used for `wedge` style hulls).
static func _add_swept_wings(
	st: SurfaceTool,
	stations: Array[Dictionary],
	occ_len_m: float,
	c_pri: Color,
	c_sec: Color,
	c_acc: Color,
	root: Node3D
) -> void:
	var z_aft := float(stations[0]["z"])
	var z_fwd := float(stations[stations.size() - 1]["z"])
	var root_z_le := lerpf(z_aft, z_fwd, 0.44)
	var root_z_te := lerpf(z_aft, z_fwd, 0.10)
	var s_le := _sample_station(stations, root_z_le)
	var s_te := _sample_station(stations, root_z_te)

	var max_w := 0.0
	for s in stations:
		max_w = maxf(max_w, float(s["w_main"]))

	var root_x := minf(float(s_le["w_main"]), float(s_te["w_main"])) * 0.84
	var wing_span := maxf(4.6, max_w * 0.85)
	var tip_x := root_x + wing_span
	var sweep_z := wing_span * 0.56
	var tip_z_le := root_z_le + sweep_z
	var tip_z_te := tip_z_le + maxf(2.0, (root_z_te - root_z_le) * 0.36)

	var root_y := lerpf(float(s_te["y_bot"]), float(s_te["y_top"]), 0.34)
	var tip_y := root_y - 0.38
	var thick_root := 0.54
	var thick_tip := 0.18

	for side: float in [-1.0, 1.0]:
		var rx := root_x * side
		var tx := tip_x * side
		var mid_y := (root_y + tip_y) * 0.5
		var root_z_mid := lerpf(root_z_le, root_z_te, 0.38)
		var tip_z_mid := lerpf(tip_z_le, tip_z_te, 0.38)

		var r_prof: Array[Vector3] = [
			Vector3(rx, root_y, root_z_le),
			Vector3(rx, root_y + thick_root, root_z_mid),
			Vector3(rx, root_y + thick_root * 0.45, root_z_te - 0.35),
			Vector3(rx, root_y, root_z_te),
			Vector3(rx, root_y - thick_root * 0.35, root_z_te - 0.35),
			Vector3(rx, root_y - thick_root * 0.65, root_z_mid),
		]
		var t_prof: Array[Vector3] = [
			Vector3(tx, tip_y, tip_z_le),
			Vector3(tx, tip_y + thick_tip, tip_z_mid),
			Vector3(tx, tip_y + thick_tip * 0.45, tip_z_te - 0.15),
			Vector3(tx, tip_y, tip_z_te),
			Vector3(tx, tip_y - thick_tip * 0.35, tip_z_te - 0.15),
			Vector3(tx, tip_y - thick_tip * 0.65, tip_z_mid),
		]
		for i in r_prof.size():
			var ni := (i + 1) % r_prof.size()
			var col := c_sec if (i == 0 or i == 5) else (c_acc if i == 2 else c_pri)
			var mid_q := (r_prof[i] + t_prof[i] + t_prof[ni] + r_prof[ni]) * 0.25
			var hint := Vector3(0.0, mid_q.y - mid_y, mid_q.z - lerpf(root_z_mid, tip_z_mid, 0.5))
			_push_quad_outward(st, r_prof[i], t_prof[i], t_prof[ni], r_prof[ni], col, hint)
		_cap_ring(st, t_prof, false, c_acc)


## Circular armored iris-valve airlock collar on the lower-mid flank.
static func _add_airlock_collar(
	st: SurfaceTool,
	region: Dictionary,
	stations: Array[Dictionary],
	to_x: Callable,
	to_z: Callable,
	deck_y: float,
	_cell_m: float,
	c_sec: Color,
	_c_acc: Color
) -> void:
	var c_pt := _region_center(region)
	var wx := float(to_x.call(c_pt.y))
	var wz := float(to_z.call(c_pt.x))
	var s := _sample_station(stations, wz)
	var side := 1.0 if wx >= 0.0 else -1.0
	var hull_x := float(s["w_main"]) * 0.90 * side
	var wy := deck_y + 1.15
	_add_disc_collar(st, Vector3(hull_x, wy, wz), Vector3(side, -0.15, 0.0).normalized(), 0.92, 0.36, c_sec, c_sec.lightened(0.28))


static func _add_sensor_blister(
	st: SurfaceTool,
	region: Dictionary,
	stations: Array[Dictionary],
	to_x: Callable,
	to_z: Callable,
	c_sec: Color,
	_c_acc: Color
) -> void:
	var c_pt := _region_center(region)
	var wx := float(to_x.call(c_pt.y))
	var wz := float(to_z.call(c_pt.x))
	var s := _sample_station(stations, wz)
	var side := 1.0 if wx >= 0.0 else -1.0
	var hull_x := float(s["w_main"]) * 0.72 * side
	var wy := float(s["y_top"]) - 0.16
	_add_chamfer_box(st, Vector3(hull_x, wy, wz), Vector3(0.55, 0.28, 1.35), c_sec)


static func _add_thruster_pods(
	root: Node3D,
	regions: Array,
	stations: Array[Dictionary],
	to_x: Callable,
	to_z: Callable,
	base_lv: int,
	deck_h: float,
	cell_m: float,
	c_sec: Color,
	hull_mat: Material
) -> void:
	var pod_st := SurfaceTool.new()
	pod_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(0.35, 0.82, 1.0)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(0.30, 0.78, 1.0)
	glow_mat.emission_energy_multiplier = 3.2

	var z_stern := float(stations[0]["z"])
	var has_pods := false
	for r: Dictionary in regions:
		if String(r["ch"]) != "E":
			continue
		has_pods = true
		var cells: Array = r["cells"]
		var min_gy := 9999.0
		var max_gy := -9999.0
		for c: Vector2i in cells:
			min_gy = minf(min_gy, float(c.y))
			max_gy = maxf(max_gy, float(c.y))
		var c_pt := _region_center(r)
		var wx := float(to_x.call(c_pt.y))
		var wz := float(to_z.call(c_pt.x))
		var wy := float(int(r["deck"]) - base_lv) * deck_h + deck_h * 0.45
		var pod_w := maxf(1.8, (max_gy - min_gy + 1.0) * cell_m * 0.88)
		var s := _sample_station(stations, z_stern)
		wx = clampf(wx, -float(s["w_main"]) * 0.68, float(s["w_main"]) * 0.68)

		_add_chamfer_box(pod_st, Vector3(wx, wy, lerpf(wz, z_stern, 0.68)), Vector3(pod_w, 1.75, maxf(2.4, z_stern - wz + 0.6)), c_sec)

		var bell_offsets := [-pod_w * 0.24, pod_w * 0.24] if pod_w >= 2.2 else [0.0]
		for bx: float in bell_offsets:
			var center := Vector3(wx + bx, wy, z_stern + 0.45)
			_add_thruster_bell(pod_st, center, 0.64, 0.84, 1.05, c_sec.darkened(0.25))

			var core := MeshInstance3D.new()
			core.name = "ThrusterCore"
			var cm := CylinderMesh.new()
			cm.top_radius = 0.40
			cm.bottom_radius = 0.46
			cm.height = 0.35
			cm.radial_segments = 12
			core.mesh = cm
			core.rotation.x = PI * 0.5
			core.position = center + Vector3(0.0, 0.0, 0.22)
			core.material_override = glow_mat
			root.add_child(core)

	if has_pods:
		var mi := MeshInstance3D.new()
		mi.name = "ThrusterPods"
		mi.mesh = pod_st.commit()
		mi.material_override = hull_mat
		root.add_child(mi)


## Computes cockpit camera position inside Bridge `B` and only adds a standalone canopy on single-deck ships
## (multi-deck ships already have the recessed bridge viewport built into the stepped Deck 1 glacis).
static func _resolve_cockpit_and_single_canopy(
	root: Node3D,
	regions: Array,
	stations: Array[Dictionary],
	sup_bounds: Dictionary,
	to_x: Callable,
	to_z: Callable,
	base_lv: int,
	deck_h: float,
	c_sec: Color,
	c_acc: Color,
	hull_mat: Material
) -> Vector3:
	var cockpit_pos := Vector3(0.0, 1.8, -5.0)
	for r: Dictionary in regions:
		if String(r["ch"]) != "B":
			continue
		var c_pt := _region_center(r)
		var wx := float(to_x.call(c_pt.y))
		var wz := float(to_z.call(c_pt.x))
		var deck_y := float(int(r["deck"]) - base_lv) * deck_h
		cockpit_pos = Vector3(wx, deck_y + 1.65, wz - 0.8)

		if sup_bounds.is_empty():
			var s := _sample_station(stations, wz)
			var surf_y := float(s["y_top"]) - 0.12
			var frame_st := SurfaceTool.new()
			frame_st.begin(Mesh.PRIMITIVE_TRIANGLES)
			_add_chamfer_box(frame_st, Vector3(wx, surf_y + 0.15, wz), Vector3(2.4, 0.65, 3.2), c_sec)
			_add_chamfer_box(frame_st, Vector3(wx, surf_y + 0.35, wz + 0.4), Vector3(1.6, 0.30, 1.6), c_acc)
			var fmi := MeshInstance3D.new()
			fmi.name = "BridgeCanopyFrame"
			fmi.mesh = frame_st.commit()
			fmi.material_override = hull_mat
			root.add_child(fmi)
		break
	return cockpit_pos


## Builds hemispherical armored dorsal turrets with twin laser barrels and exports weapon_mounts metadata.
static func _add_hardpoint_turrets(
	root: Node3D,
	regions: Array,
	stations: Array[Dictionary],
	sup_bounds: Dictionary,
	to_x: Callable,
	to_z: Callable,
	base_lv: int,
	deck_h: float,
	c_pri: Color,
	c_sec: Color,
	_c_acc: Color,
	hull_mat: Material,
	skip_domes: bool = false
) -> void:
	var tur_st := SurfaceTool.new()
	tur_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mounts: Array[Dictionary] = []
	var count := 0
	for r: Dictionary in regions:
		if String(r["ch"]) != "W":
			continue
		count += 1
		var c_pt := _region_center(r)
		var wx := float(to_x.call(c_pt.y))
		var wz := float(to_z.call(c_pt.x))
		var mount_y := 0.0
		var mount_x := wx

		if not sup_bounds.is_empty() and int(r["deck"]) > base_lv:
			var sup_sts: Array[Dictionary] = sup_bounds["stations"]
			var ss := _sample_sup_station(sup_sts, wz)
			var w_top := float(ss["w"]) * 0.68
			mount_x = clampf(wx, -w_top, w_top)
			mount_y = float(ss["yt"]) - 0.06
		else:
			var s := _sample_station(stations, wz)
			mount_x = clampf(wx, -float(s["w_main"]) * 0.55, float(s["w_main"]) * 0.55)
			mount_y = float(s["y_top"]) - 0.08

		var base_c := Vector3(mount_x, mount_y + 0.14, wz)
		_add_disc_collar(tur_st, base_c, Vector3.UP, 1.05, 0.30, c_sec, c_sec.darkened(0.2))
		if not skip_domes:
			var dome_c := Vector3(mount_x, mount_y + 0.24, wz)
			_add_dome(tur_st, dome_c, 0.85, 0.68, c_pri.lerp(c_sec, 0.30))
			_add_chamfer_box(tur_st, Vector3(mount_x - 0.22, mount_y + 0.54, wz - 0.92), Vector3(0.14, 0.14, 1.35), c_sec)
			_add_chamfer_box(tur_st, Vector3(mount_x + 0.22, mount_y + 0.54, wz - 0.92), Vector3(0.14, 0.14, 1.35), c_sec)
		mounts.append({
			"name": "Hardpoint_%d" % count,
			"pos": Vector3(mount_x, mount_y + 0.18, wz),
			"yaw_deg": 0.0,
			"scale": 0.34,
		})

	root.set_meta("weapon_mounts", mounts)
	if count > 0:
		var tmi := MeshInstance3D.new()
		tmi.name = "HardpointTurrets"
		tmi.mesh = tur_st.commit()
		tmi.material_override = hull_mat
		root.add_child(tmi)


## Attaches the telescoping Alcubierre Warp Ring (drive_twin_swept.glb) scaled to frame the aft hull,
## falling back to a procedural torus ring if the GLB asset is absent.
static func _add_alcubierre_warp_ring(
	root: Node3D,
	stations: Array[Dictionary],
	occ_len_m: float,
	cowl_extent_w: float,
	fold_t: float,
	c_pri: Color,
	c_sec: Color,
	c_acc: Color,
	hull_mat: Material
) -> void:
	var z_aft := float(stations[0]["z"])
	var z_fwd := float(stations[stations.size() - 1]["z"])
	var ring_z := lerpf(z_aft, z_fwd, 0.22)
	var s_ring := _sample_station(stations, ring_z)
	var ring_cy := lerpf(float(s_ring["y_bot"]), float(s_ring["y_top"]), 0.62)

	var max_w := cowl_extent_w
	var max_h := 0.0
	for s in stations:
		max_w = maxf(max_w, float(s["w_main"]))
		max_h = maxf(max_h, float(s["y_top"]) - float(s["y_bot"]))

	var ring_r := maxf(max_w * 1.18, max_h * 1.38)

	if ResourceLoader.exists(FOLDING_RING_GLB):
		var ring_scene := load(FOLDING_RING_GLB) as PackedScene
		if ring_scene != null:
			var ring_inst := ring_scene.instantiate() as Node3D
			ring_inst.name = "AlcubierreWarpRing"
			HeroShipBuilderRef.set_ring_fold(ring_inst, 0.0)
			var ring_basis := Basis(
				Vector3(-1.0, 0.0, 0.0),
				Vector3(0.0, 0.0, -1.0),
				Vector3(0.0, -1.0, 0.0)
			)
			ring_inst.transform = Transform3D(ring_basis, Vector3.ZERO)
			var raw_bounds := _compute_bounds(ring_inst)
			var raw_r := maxf(
				maxf(absf(raw_bounds.position.x), absf(raw_bounds.end.x)),
				maxf(absf(raw_bounds.position.y), absf(raw_bounds.end.y))
			)
			var scale_k := clampf((ring_r * 1.12) / maxf(1.0, raw_r), 0.5, 4.0)
			ring_inst.transform = Transform3D(ring_basis.scaled(Vector3.ONE * scale_k), Vector3(0.0, ring_cy, ring_z))
			root.add_child(ring_inst)
			HeroShipBuilderRef.set_ring_fold(root, fold_t)
			return

	var ring_thick_r := clampf(occ_len_m * 0.030, 0.68, 1.05)
	var ring_depth := clampf(occ_len_m * 0.082, 2.1, 3.0)

	var ring_st := SurfaceTool.new()
	ring_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var emit_st := SurfaceTool.new()
	emit_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	const SEGS := 36
	var r_in := ring_r - ring_thick_r * 0.45
	var r_out := ring_r + ring_thick_r * 0.55
	var r_mid := ring_r + ring_thick_r * 0.05
	var z_b := ring_z + ring_depth * 0.5
	var z_f := ring_z - ring_depth * 0.5
	var z_bh := ring_z + ring_depth * 0.28
	var z_fh := ring_z - ring_depth * 0.28

	for i in SEGS:
		var ni := (i + 1) % SEGS
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(ni) / float(SEGS)
		var n0 := Vector3(cos(a0), sin(a0), 0.0)
		var n1 := Vector3(cos(a1), sin(a1), 0.0)
		var ctr := Vector3(0.0, ring_cy, 0.0)

		var prof: Array[Vector2] = [
			Vector2(r_in, z_fh),
			Vector2(r_mid, z_f),
			Vector2(r_out, z_fh),
			Vector2(r_out, z_bh),
			Vector2(r_mid, z_b),
			Vector2(r_in, z_bh),
		]
		for k in prof.size():
			var nk := (k + 1) % prof.size()
			var p00 := ctr + n0 * prof[k].x + Vector3(0.0, 0.0, prof[k].y)
			var p10 := ctr + n1 * prof[k].x + Vector3(0.0, 0.0, prof[k].y)
			var p11 := ctr + n1 * prof[nk].x + Vector3(0.0, 0.0, prof[nk].y)
			var p01 := ctr + n0 * prof[nk].x + Vector3(0.0, 0.0, prof[nk].y)

			var col := c_pri
			if k == 1 or k == 3:
				col = c_sec
			elif k == 2 and (i % 6 == 0):
				col = c_acc
			if k == 5:
				var e_hint := -(n0 + n1) * 0.5
				_push_quad_outward(emit_st, p00, p10, p11, p01, Color(0.35, 0.88, 1.0), e_hint)
			else:
				var ring_center_pt := ctr + (n0 + n1) * 0.5 * ring_r + Vector3(0.0, 0.0, ring_z)
				var mid := (p00 + p10 + p11 + p01) * 0.25
				_push_quad_outward(ring_st, p00, p10, p11, p01, col, mid - ring_center_pt)

	var hull_r_anchor := minf(float(s_ring["w_main"]), (float(s_ring["y_top"]) - float(s_ring["y_bot"])) * 0.65) * 0.62
	for ang_deg: float in [42.0, 138.0, 222.0, 318.0]:
		var ang := deg_to_rad(ang_deg)
		var dir := Vector3(cos(ang), sin(ang), 0.0)
		var p_in := Vector3(0.0, ring_cy, ring_z - 0.55) + dir * (hull_r_anchor * 0.60)
		var p_out := Vector3(0.0, ring_cy, ring_z) + dir * (ring_r - ring_thick_r * 0.14)
		_add_strut(ring_st, p_in, p_out, 0.42, 1.45, c_sec, c_acc)

	var ring_mi := MeshInstance3D.new()
	ring_mi.name = "AlcubierreWarpRing"
	ring_mi.mesh = ring_st.commit()
	ring_mi.material_override = hull_mat
	root.add_child(ring_mi)

	var emit_mi := MeshInstance3D.new()
	emit_mi.name = "WarpRingEmitter"
	emit_mi.mesh = emit_st.commit()
	var emat := StandardMaterial3D.new()
	emat.albedo_color = Color(0.45, 0.92, 1.0)
	emat.emission_enabled = true
	emat.emission = Color(0.28, 0.82, 1.0)
	emat.emission_energy_multiplier = 2.8
	emit_mi.material_override = emat
	root.add_child(emit_mi)


static func _add_disc_collar(st: SurfaceTool, center: Vector3, normal: Vector3, radius: float, height: float, col_rim: Color, col_face: Color) -> void:
	const SEGS := 12
	var n := normal.normalized()
	var ref := Vector3.UP if absf(n.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD
	var u := n.cross(ref).normalized()
	var v := n.cross(u).normalized()
	var p_in := center - n * (height * 0.5)
	var p_out := center + n * (height * 0.5)
	var ring_out: Array[Vector3] = []
	for i in SEGS:
		var ni := (i + 1) % SEGS
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(ni) / float(SEGS)
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var q00 := p_in + d0 * radius
		var q10 := p_in + d1 * radius
		var q11 := p_out + d1 * (radius * 0.88)
		var q01 := p_out + d0 * (radius * 0.88)
		ring_out.append(q01)
		var mid := (q00 + q10 + q11 + q01) * 0.25
		_push_quad_outward(st, q00, q10, q11, q01, col_rim, mid - center)
	for i in SEGS:
		var ni := (i + 1) % SEGS
		_push_tri_outward(st, p_out, ring_out[i], ring_out[ni], col_face, n)


static func _add_dome(st: SurfaceTool, base_center: Vector3, radius: float, height: float, col: Color) -> void:
	const SEGS := 12
	const RINGS := 3
	var prev_ring: Array[Vector3] = []
	for i in SEGS:
		var a := TAU * float(i) / float(SEGS)
		prev_ring.append(base_center + Vector3(cos(a) * radius, 0.0, sin(a) * radius))

	for r_i in range(1, RINGS):
		var lat := (PI * 0.5) * float(r_i) / float(RINGS)
		var rr := cos(lat) * radius
		var yy := sin(lat) * height
		var cur_ring: Array[Vector3] = []
		for i in SEGS:
			var a := TAU * float(i) / float(SEGS)
			cur_ring.append(base_center + Vector3(cos(a) * rr, yy, sin(a) * rr))
		for i in SEGS:
			var ni := (i + 1) % SEGS
			var mid := (prev_ring[i] + cur_ring[i] + cur_ring[ni] + prev_ring[ni]) * 0.25
			_push_quad_smooth(st,
				prev_ring[i], cur_ring[i], cur_ring[ni], prev_ring[ni],
				_dome_normal(prev_ring[i], base_center, radius, height), _dome_normal(cur_ring[i], base_center, radius, height),
				_dome_normal(cur_ring[ni], base_center, radius, height), _dome_normal(prev_ring[ni], base_center, radius, height),
				col, mid - base_center)
		prev_ring = cur_ring

	var apex := base_center + Vector3(0.0, height, 0.0)
	for i in SEGS:
		var ni := (i + 1) % SEGS
		_push_tri_smooth(st, apex, prev_ring[i], prev_ring[ni],
			Vector3.UP, _dome_normal(prev_ring[i], base_center, radius, height), _dome_normal(prev_ring[ni], base_center, radius, height),
			col, Vector3.UP)


## Smooth normal on an ellipsoidal dome (radius across, height up): gradient of x^2/r^2 + y^2/h^2 + z^2/r^2.
static func _dome_normal(p: Vector3, base_center: Vector3, radius: float, height: float) -> Vector3:
	var d := p - base_center
	var r2 := maxf(radius * radius, 1e-6)
	var h2 := maxf(height * height, 1e-6)
	return Vector3(d.x / r2, d.y / h2, d.z / r2).normalized()


## Triangle with per-vertex normals (smooth shading). Winding is fixed so the face points along `hint`.
static func _push_tri_smooth(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color, hint: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-8:
		return
	if n.dot(hint) < 0.0:
		var tmp := b
		b = c
		c = tmp
		var tn := nb
		nb = nc
		nc = tn
	for pair: Array in [[a, na], [b, nb], [c, nc]]:
		var v: Vector3 = pair[0]
		st.set_normal((pair[1] as Vector3).normalized())
		st.set_color(col)
		st.set_uv(Vector2(v.x + v.y, v.z) * 0.08)
		st.add_vertex(v)


static func _push_quad_smooth(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3, col: Color, hint: Vector3) -> void:
	_push_tri_smooth(st, a, b, c, na, nb, nc, col, hint)
	_push_tri_smooth(st, a, c, d, na, nc, nd, col, hint)


## Finite-difference vertex normals over a grid of points (rows x cols), oriented away from the axis at (0, y_c, z).
static func _grid_normals(grid: Array, y_c: float) -> Array:
	var rows := grid.size()
	var cols := (grid[0] as Array).size()
	var out: Array = []
	for si in rows:
		var row: Array[Vector3] = []
		for ai in cols:
			var g_si: Array = grid[si]
			var p: Vector3 = g_si[ai]
			var du: Vector3 = (g_si[mini(ai + 1, cols - 1)] as Vector3) - (g_si[maxi(ai - 1, 0)] as Vector3)
			var dv: Vector3 = (grid[mini(si + 1, rows - 1)] as Array)[ai] - (grid[maxi(si - 1, 0)] as Array)[ai]
			var n := dv.cross(du)
			if n.length_squared() < 1e-10:
				n = Vector3.UP
			n = n.normalized()
			var axis_out := p - Vector3(0.0, y_c, p.z)
			if n.dot(axis_out) < 0.0:
				n = -n
			row.append(n)
		out.append(row)
	return out


static func _add_strut(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	half_thick: float,
	chord_z: float,
	col: Color,
	trim_col: Color
) -> void:
	var axis := (p1 - p0).normalized()
	var side := axis.cross(Vector3.FORWARD).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var r0: Array[Vector3] = [
		p0 + Vector3(0, 0, -chord_z * 0.5),
		p0 + side * half_thick,
		p0 + Vector3(0, 0, chord_z * 0.5),
		p0 - side * half_thick,
	]
	var r1: Array[Vector3] = [
		p1 + Vector3(0, 0, -chord_z * 0.35),
		p1 + side * (half_thick * 0.85),
		p1 + Vector3(0, 0, chord_z * 0.35),
		p1 - side * (half_thick * 0.85),
	]
	var mid_axis := (p0 + p1) * 0.5
	for i in 4:
		var ni := (i + 1) % 4
		var c := trim_col if i == 0 else col
		var q_mid := (r0[i] + r1[i] + r1[ni] + r0[ni]) * 0.25
		_push_quad_outward(st, r0[i], r1[i], r1[ni], r0[ni], c, q_mid - mid_axis)


static func _add_thruster_bell(st: SurfaceTool, center: Vector3, r_front: float, r_back: float, length: float, col: Color) -> void:
	const SEGS := 10
	var z0 := center.z - length * 0.5
	var z1 := center.z + length * 0.5
	for i in SEGS:
		var ni := (i + 1) % SEGS
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(ni) / float(SEGS)
		var p00 := Vector3(center.x + cos(a0) * r_front, center.y + sin(a0) * r_front, z0)
		var p10 := Vector3(center.x + cos(a1) * r_front, center.y + sin(a1) * r_front, z0)
		var p11 := Vector3(center.x + cos(a1) * r_back, center.y + sin(a1) * r_back, z1)
		var p01 := Vector3(center.x + cos(a0) * r_back, center.y + sin(a0) * r_back, z1)
		var mid := (p00 + p10 + p11 + p01) * 0.25
		_push_quad_outward(st, p00, p10, p11, p01, col, mid - center)


static func _add_chamfer_box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var bevel := minf(minf(hx, hy), hz) * 0.22
	var hxb := hx - bevel
	var hyb := hy - bevel
	var hzb := hz - bevel

	var rings := [
		[
			center + Vector3(-hxb, -hyb, -hz),
			center + Vector3(hxb, -hyb, -hz),
			center + Vector3(hxb, hyb, -hz),
			center + Vector3(-hxb, hyb, -hz),
		],
		[
			center + Vector3(-hx, -hy, -hzb),
			center + Vector3(hx, -hy, -hzb),
			center + Vector3(hx, hy, -hzb),
			center + Vector3(-hx, hy, -hzb),
		],
		[
			center + Vector3(-hx, -hy, hzb),
			center + Vector3(hx, -hy, hzb),
			center + Vector3(hx, hy, hzb),
			center + Vector3(-hx, hy, hzb),
		],
		[
			center + Vector3(-hxb, -hyb, hz),
			center + Vector3(hxb, -hyb, hz),
			center + Vector3(hxb, hyb, hz),
			center + Vector3(-hxb, hyb, hz),
		],
	]
	for r_i in range(rings.size() - 1):
		var a_ring: Array = rings[r_i]
		var b_ring: Array = rings[r_i + 1]
		for p in 4:
			var np := (p + 1) % 4
			var mid: Vector3 = (a_ring[p] + b_ring[p] + b_ring[np] + a_ring[np]) * 0.25
			_push_quad_outward(st, a_ring[p], b_ring[p], b_ring[np], a_ring[np], col, mid - center)
	_cap_ring(st, rings[0], false, col)
	_cap_ring(st, rings[3], true, col)


static func _cap_ring(st: SurfaceTool, ring: Array, face_aft: bool, col: Color) -> void:
	var center := Vector3.ZERO
	for v: Vector3 in ring:
		center += v
	center /= float(ring.size())
	var hint := Vector3.BACK if face_aft else Vector3.FORWARD
	for i in ring.size():
		var ni := (i + 1) % ring.size()
		_push_tri_outward(st, center, ring[i], ring[ni], col, hint)


static func _push_tri_outward(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, hint: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-8:
		return
	if n.dot(hint) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	n = n.normalized()
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.set_color(col)
		st.set_uv(Vector2(v.x + v.y, v.z) * 0.08)
		st.add_vertex(v)


static func _push_quad_outward(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, hint: Vector3) -> void:
	_push_tri_outward(st, a, b, c, col, hint)
	_push_tri_outward(st, a, c, d, col, hint)


## Smooth per-vertex normals over a station ring grid (rows = stations, columns = ring points, periodic).
static func _ring_normals(rings: Array, stations: Array[Dictionary]) -> Array:
	var rows := rings.size()
	var out: Array = []
	for si in rows:
		var cur: Array = rings[si]
		var cols := cur.size()
		var row: Array[Vector3] = []
		var yc := (float(stations[si]["y_bot"]) + float(stations[si]["y_top"])) * 0.5
		for p in cols:
			var pt: Vector3 = cur[p]
			var du: Vector3 = (cur[(p + 1) % cols] as Vector3) - (cur[(p - 1 + cols) % cols] as Vector3)
			var dv: Vector3
			if si == 0:
				dv = (rings[1] as Array)[p] - pt
			elif si == rows - 1:
				dv = pt - (rings[rows - 2] as Array)[p]
			else:
				dv = (rings[si + 1] as Array)[p] - (rings[si - 1] as Array)[p]
			var n := dv.cross(du)
			if n.length_squared() < 1e-10:
				n = Vector3.UP
			n = n.normalized()
			var axis_out := pt - Vector3(0.0, yc, pt.z)
			if n.dot(axis_out) < 0.0:
				n = -n
			row.append(n)
		out.append(row)
	return out


static func _sample_station(stations: Array[Dictionary], z: float) -> Dictionary:
	if z >= float(stations[0]["z"]):
		return stations[0]
	for i in range(stations.size() - 1):
		var z0 := float(stations[i]["z"])
		var z1 := float(stations[i + 1]["z"])
		if z <= z0 and z >= z1:
			var t := (z0 - z) / maxf(0.001, z0 - z1)
			return {
				"z": z,
				"w_main": lerpf(float(stations[i]["w_main"]), float(stations[i + 1]["w_main"]), t),
				"y_bot": lerpf(float(stations[i]["y_bot"]), float(stations[i + 1]["y_bot"]), t),
				"y_top": lerpf(float(stations[i]["y_top"]), float(stations[i + 1]["y_top"]), t),
			}
	return stations[stations.size() - 1]


static func _region_center(r: Dictionary) -> Vector2:
	var cells: Array = r["cells"]
	var sum := Vector2.ZERO
	for c: Vector2i in cells:
		sum += Vector2(c)
	return sum / maxf(1.0, float(cells.size()))


static func _compute_bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		var xform := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != root:
			if cur is Node3D:
				xform = (cur as Node3D).transform * xform
			cur = cur.get_parent()
		if root.get_parent() == null:
			xform = root.transform * xform
		var aabb := xform * mi.mesh.get_aabb()
		if first:
			out = aabb
			first = false
		else:
			out = out.merge(aabb)
	return out
