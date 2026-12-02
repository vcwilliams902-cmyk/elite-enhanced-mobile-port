extends SceneTree

## Headless checks on the building lots (StationPlots) over five seeds. Every lot is 100 m x 100 m, dry, above the sea
## and flat to within its foundation; it keeps off the roads, rail, towns, Pad 0's hub, the flight route, the drum ends,
## the suburb houses and the trees; lots never overlap; each is near a town; its frame points up at the axis and its
## base is never below the ground; a BlockGrid placed on it covers it exactly; the same land gives the same lots.
## Run: godot --headless --path <project> --script res://tests/station_plots_test.gd

const PromenadeKit := preload("res://scripts/promenade_kit.gd")
const StationRail := preload("res://scripts/station_rail.gd")
const R := 3560.0
const S := 100.0
const PU := InteriorGen.PROM_U_CENTER
const PZ := InteriorGen.PROM_Z_CENTER * S
const SEEDS := [42, 1, 7, 99, 2026]
const MIN_PLOTS := 8
const DENSE := 11                     # finer ground check than the planner's 5 x 5
const RASTER_SLACK := StationPlots.RASTER_M  # keep-outs are drawn on a raster this fine

var failures := 0


func _initialize() -> void:
	for seed_val: int in SEEDS:
		var hm := StationHeightmap.create(R, -13200.0, 12200.0, seed_val)
		var towns := StationSites.settle(hm, PU, InteriorGen.PROM_Z_CENTER, S)
		var roads := StationRoads.plan(hm, towns, PU, S)
		var corridor := _rail_corridor(hm, towns, seed_val)
		var cover := StationCover.plan(hm, roads, towns, PU, PZ, corridor, S)
		var t0 := Time.get_ticks_usec()
		var sp := StationPlots.plan(hm, roads, towns, PU, PZ, corridor, S, cover)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		var by_town := {}
		var worst_found := 0.0
		for p in sp.plots:
			by_town[p["town"]] = int(by_town.get(p["town"], 0)) + 1
			worst_found = maxf(worst_found, float(p["foundation_m"]))
		print("seed %d: %d lots in %.0f ms (keep-out %.0f, candidates %.0f, measure %.0f); deepest foundation %.1f m; %s" % [
			seed_val, sp.plots.size(), ms, sp.timings["keepout"] / 1000.0, sp.timings["candidates"] / 1000.0,
			sp.timings["measure"] / 1000.0, worst_found, str(by_town)])
		print("  turned down: %s; %d road links" % [str(sp.rejects), roads.links.size()])
		_check("seed %d: at least %d lots" % [seed_val, MIN_PLOTS], sp.plots.size() >= MIN_PLOTS, str(sp.plots.size()))
		_check("seed %d: planned in under 400 ms" % seed_val, ms < 400.0, "%.0f ms" % ms)
		_check_ground(seed_val, hm, sp)
		_check_keepouts(seed_val, hm, roads, towns, corridor, cover, sp)
		_check_overlap(seed_val, sp)
		_check_frames(seed_val, hm, sp)
		if seed_val == 42:
			var again := StationPlots.plan(hm, roads, towns, PU, PZ, corridor, S, cover)
			var same := again.plots.size() == sp.plots.size()
			for k in mini(again.plots.size(), sp.plots.size()):
				same = same and is_equal_approx(float(again.plots[k]["u"]), float(sp.plots[k]["u"])) \
					and is_equal_approx(float(again.plots[k]["z"]), float(sp.plots[k]["z"]))
			_check("same land gives the same lots", same)
			_check_grid_on_plot(hm, sp)
			if not sp.plots.is_empty():
				print("  e.g. %s: u %.4f, z %.0f m, base %.1f m over the floor, foundation %.1f m, %.0f m from town" % [
					sp.plots[0]["name"], sp.plots[0]["u"], sp.plots[0]["z"], sp.plots[0]["base_y"],
					sp.plots[0]["foundation_m"], sp.plots[0]["town_dist_m"]])
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  PASS  %s%s" % [label, " (%s)" % detail if detail != "" else ""])
	else:
		failures += 1
		print("  FAIL  %s%s" % [label, " (%s)" % detail if detail != "" else ""])


## The real rail line, from the hub the way InteriorGen plans it (as in station_cover_test).
func _rail_corridor(hm: StationHeightmap, towns: Array[Dictionary], seed_val: int) -> PackedVector2Array:
	var hub_pos := InteriorGen.map_point(InteriorGen.SurfaceKind.CYLINDER, 35.6, PU, InteriorGen.PROM_Z_CENTER, 1.6095, S)
	var h_up := Vector3(-cos(PU), -sin(PU), 0.0).normalized()
	var h_right := Vector3(-sin(PU), cos(PU), 0.0).normalized()
	var hub_xform := Transform3D(Basis(h_right, h_up, Vector3.BACK), hub_pos)
	var holder := Node3D.new()
	root.add_child(holder)
	var hub_res := PromenadeKit.build(holder, "Pacifica Station", seed_val, null, hub_xform)
	var rail := StationRail.plan(hub_res.get("rail_hook", {}), hm.radius_m, PU, PZ, 1.6 * S, float(towns[0]["u_half"]))
	holder.queue_free()
	return rail.get("corridor", PackedVector2Array())


## Dense samples of a plot: [{"u", "z", "s"(m), "dz"(m)}].
func _samples(p: Dictionary) -> Array:
	var out := []
	var h := StationPlots.PLOT_M * 0.5
	for a in DENSE:
		for b in DENSE:
			var ds := lerpf(-h, h, float(a) / float(DENSE - 1))
			var dz := lerpf(-h, h, float(b) / float(DENSE - 1))
			out.append({"u": float(p["u"]) + atan2(ds, R - float(p["base_y"])), "z": float(p["z"]) + dz})
	return out


func _check_ground(seed_val: int, hm: StationHeightmap, sp: StationPlots) -> void:
	var wet := 0
	var low := 0
	var below_base := 0
	var too_deep := 0
	for p in sp.plots:
		var inv := (p["frame"] as Transform3D).affine_inverse()
		for smp: Dictionary in _samples(p):
			var u := float(smp["u"])
			var z := float(smp["z"])
			if hm.water_at(u, z) >= 0.0:
				wet += 1
			var g := hm.height_at(u, z)
			if g < StationHeightmap.SEA_M + StationPlots.MIN_OVER_SEA_M - 1.0:
				low += 1
			var y := (inv * Vector3((R - g) * cos(u), (R - g) * sin(u), z)).y
			if y > 0.6:  # ground above the base: the 5 x 5 planner missed a bump
				below_base += 1
			if -y > float(p["foundation_m"]) + 1.0:
				too_deep += 1
	_check("seed %d: lots are dry" % seed_val, wet == 0, "%d wet samples" % wet)
	_check("seed %d: lots stand above the sea" % seed_val, low == 0, "%d low samples" % low)
	_check("seed %d: no ground pokes above a lot's base" % seed_val, below_base == 0, "%d samples" % below_base)
	_check("seed %d: foundations cover the ground under each lot" % seed_val, too_deep == 0, "%d samples" % too_deep)
	var rough := 0
	for p in sp.plots:
		if float(p["foundation_m"]) > StationPlots.MAX_RELIEF_M:
			rough += 1
	_check("seed %d: foundations at most %.0f m" % [seed_val, StationPlots.MAX_RELIEF_M], rough == 0)


func _rect_dist(p: Dictionary, q: Vector2) -> float:
	var h := StationPlots.PLOT_M * 0.5
	var ds := absf(wrapf(q.x - float(p["u"]) * R, -PI * R, PI * R)) - h
	var dz := absf(q.y - float(p["z"])) - h
	return Vector2(maxf(ds, 0.0), maxf(dz, 0.0)).length()


func _check_keepouts(seed_val: int, hm: StationHeightmap, roads: StationRoads, towns: Array[Dictionary],
		corridor: PackedVector2Array, cover: StationCover, sp: StationPlots) -> void:
	var on_road := 0
	var on_rail := 0
	var in_town := 0
	var by_hub := 0
	var on_route := 0
	var at_end := 0
	var far := 0
	var on_house := 0
	var on_tree := 0
	var lines: Array[Dictionary] = []
	lines.append_array(roads.links)
	lines.append(roads.ring)
	lines.append(roads.axial)
	var h := StationPlots.PLOT_M * 0.5
	for p in sp.plots:
		for road in lines:
			for q: Vector2 in road["pts"]:
				if _rect_dist(p, q) < float(road["half_w"]) + StationPlots.ROAD_CLEAR_M - RASTER_SLACK:
					on_road += 1
		for c in corridor:
			if _rect_dist(p, Vector2(c.x + PU * R, c.y + PZ)) < StationPlots.RAIL_CLEAR_M - RASTER_SLACK:
				on_rail += 1
		for t in towns:
			var ds := absf(wrapf(float(p["u"]) - float(t["u"]), -PI, PI)) * R - h - float(t["u_half"]) * R
			var dz := absf(float(p["z"]) - float(t["z"]) * S) - h - float(t["z_half"]) * S
			if ds < StationPlots.TOWN_GAP_M - RASTER_SLACK and dz < StationPlots.TOWN_GAP_M - RASTER_SLACK:
				in_town += 1
		if _rect_dist(p, Vector2(PU * R, PZ)) < StationPlots.HUB_CLEAR_M - RASTER_SLACK:
			by_hub += 1
		if float(p["z"]) + h > PZ and absf(wrapf(float(p["u"]) - PU, -PI, PI)) * R - h < StationPlots.ROUTE_CLEAR_M - RASTER_SLACK:
			on_route += 1
		if float(p["z"]) - h < hm.z0_m + StationPlots.END_M - RASTER_SLACK or float(p["z"]) + h > hm.z1_m - StationPlots.END_M + RASTER_SLACK:
			at_end += 1
		if float(p["town_dist_m"]) > StationPlots.NEAR_TOWN_M:
			far += 1
		for k in range(0, cover.houses.size(), StationCover.HOUSE_STRIDE):
			var mid := Vector2((cover.houses[k] + cover.houses[k + 1]) * 0.5 * R, (cover.houses[k + 2] + cover.houses[k + 3]) * 0.5)
			if _rect_dist(p, mid) < 1.0:
				on_house += 1
		for k in range(0, cover.trees.size(), StationCover.STRIDE):
			if _rect_dist(p, Vector2(cover.trees[k] * R, cover.trees[k + 1])) < 1.0:
				on_tree += 1
	_check("seed %d: lots keep off the roads" % seed_val, on_road == 0, "%d road points" % on_road)
	_check("seed %d: lots keep off the rail" % seed_val, on_rail == 0, "%d rail points" % on_rail)
	_check("seed %d: lots keep out of the towns" % seed_val, in_town == 0)
	_check("seed %d: lots keep clear of Pad 0" % seed_val, by_hub == 0)
	_check("seed %d: lots keep off the flight route" % seed_val, on_route == 0)
	_check("seed %d: lots keep off the drum ends" % seed_val, at_end == 0)
	_check("seed %d: lots are near a town" % seed_val, far == 0)
	_check("seed %d: no house on a lot" % seed_val, on_house == 0, "%d" % on_house)
	_check("seed %d: no tree on a lot" % seed_val, on_tree == 0, "%d" % on_tree)


func _check_overlap(seed_val: int, sp: StationPlots) -> void:
	var bad := 0
	var need := StationPlots.PLOT_M + StationPlots.PLOT_GAP_M - 1.0
	for a in sp.plots.size():
		for b in range(a + 1, sp.plots.size()):
			var pa: Dictionary = sp.plots[a]
			var pb: Dictionary = sp.plots[b]
			var ds := absf(wrapf(float(pa["u"]) - float(pb["u"]), -PI, PI)) * R
			var dz := absf(float(pa["z"]) - float(pb["z"]))
			if ds < need and dz < need:
				bad += 1
	_check("seed %d: lots never overlap and keep their gap" % seed_val, bad == 0, "%d pairs" % bad)
	var names := {}
	for p in sp.plots:
		names[p["name"]] = true
	_check("seed %d: every lot has its own name" % seed_val, names.size() == sp.plots.size())


func _check_frames(seed_val: int, hm: StationHeightmap, sp: StationPlots) -> void:
	var bad := 0
	for p in sp.plots:
		var f: Transform3D = p["frame"]
		var u := float(p["u"])
		var axis_up := Vector3(-cos(u), -sin(u), 0.0)
		var ortho := f.basis.orthonormalized().is_equal_approx(f.basis) and is_equal_approx(f.basis.determinant(), 1.0)
		var up_ok := f.basis.y.dot(axis_up) > 0.9999
		var along_ok := f.basis.z.dot(Vector3.BACK) > 0.9999
		var r := Vector2(f.origin.x, f.origin.y).length()
		var base_ok := absf(r - (R - float(p["base_y"]))) < 0.01 and absf(f.origin.z - float(p["z"])) < 0.01
		if not (ortho and up_ok and along_ok and base_ok):
			bad += 1
	_check("seed %d: lot frames point up at the axis and sit on their base" % seed_val, bad == 0, "%d bad" % bad)


## A 2.5 m BlockGrid on the first lot: 40 x 40 cells cover the lot; a floor brick at each corner rests on the base.
func _check_grid_on_plot(hm: StationHeightmap, sp: StationPlots) -> void:
	if sp.plots.is_empty():
		return
	var p: Dictionary = sp.plots[0]
	var g := BlockGrid.new()
	g.cell_m = 2.5
	g.transform = StationPlots.grid_transform(p)
	root.add_child(g)
	var n := StationPlots.plot_cells(2.5)
	_check("100 m lot is 40 cells on the 2.5 m grid", n == 40, str(n))
	_check("100 m lot is 200 cells on the 0.5 m grid", StationPlots.plot_cells(0.5) == 200)
	var ok := true
	for c: Vector3i in [Vector3i(0, 0, 0), Vector3i(n - 1, 0, 0), Vector3i(0, 0, n - 1), Vector3i(n - 1, 0, n - 1)]:
		ok = ok and g.place_brick(c, "brick_1x1", "hull_slate") > 0
	_check("bricks place at all four lot corners", ok)
	# The far corner of the grid is the lot's far corner, on the base plane.
	var far_local := Vector3(n, 0, n) * 2.5
	var far_drum := g.transform * far_local
	var want := (p["frame"] as Transform3D) * Vector3(50.0, 0.0, 50.0)
	_check("grid's far corner is the lot's far corner", far_drum.distance_to(want) < 0.01, str(far_drum.distance_to(want)))
	# Corners of the grid's floor are at or above the ground there.
	var under := 0
	for c in [Vector3(0, 0, 0), Vector3(100, 0, 0), Vector3(0, 0, 100), Vector3(100, 0, 100)]:
		var pd := g.transform * (c as Vector3)
		var u := atan2(pd.y, pd.x)
		var ground := hm.height_at(u, pd.z)
		if Vector2(pd.x, pd.y).length() > R - ground + 0.01:
			under += 1
	_check("grid floor corners are not underground", under == 0, "%d corners" % under)
	g.queue_free()
