class_name StationPlots
extends RefCounted

## Building lots inside one station: flat 100 m x 100 m plots, each one a flat BlockGrid sitting on the curved floor.
##
## The floor is a cylinder, but only around the ring: along the axis it is straight. A flat 100 m plot on the 3560 m
## floor radius lifts off the ground by only 0.35 m at its spinward edges and "down" there turns by 0.8 degrees, so a
## flat grid with a little foundation is all a lot needs.
##
## Lots face the town roads, near the towns, on dry flat land. They keep off the roads, the rail, the towns, Pad 0 and
## its hub, the flight route from Pad 0 to the fore end, the ends of the drum, the suburb houses and the trees.
## Planned once per seed from the finished land (after towns, roads, rivers and cover), so the same seed gives the same
## lots.
##
## Drum coordinates are the terrain's: a floor point at (u, z) with height h inward is ((R - h) cos u, (R - h) sin u, z).
## Each plot carries a frame in those coordinates: origin at the plot centre on its flat base, +X spinward, +Y toward the
## axis (up), +Z along the axis. The base is at the plot's highest ground, so nothing built on it sinks into the hill;
## `foundation_m` is how far the lowest ground is below the base.

const PLOT_M := 100.0               # each way: spinward and along the axis
const SAMPLES := 5                  # ground samples per side when measuring a plot
const MAX_RELIEF_M := 4.0           # highest to lowest ground under a plot, curvature included
const MIN_OVER_SEA_M := 6.0         # every sample this far above the sea
const ROAD_CLEAR_M := 30.0          # beyond the road's half width
const FRONTAGE_M := 12.0            # gap between the road clearance and the plot's edge
const FRONTAGE_STEP := 4            # road points (25 m apart) between candidate lots
const ROWS := 2                     # lots facing the road, then a second row behind them (tried after the first)
const RAIL_CLEAR_M := 60.0
const TOWN_GAP_M := 60.0            # from a town's edge
const NEAR_TOWN_M := 3000.0         # a lot's centre is at most this far from a town's edge
const HUB_CLEAR_M := 700.0          # round Pad 0
const ROUTE_CLEAR_M := 420.0        # either side of the flight route from Pad 0 to the fore end
const END_M := 1900.0               # kept clear at both ends of the drum
const PLOT_GAP_M := 30.0            # between lots
const HOUSE_CLEAR_M := 10.0
const TREE_CLEAR_M := 8.0
const RASTER_M := 12.5              # keep-out map resolution
const MAX_PLOTS := 32

var plots: Array[Dictionary] = []   # see _make_plot for the keys
var timings := {}
var rejects := {"blocked": 0, "wet": 0, "low": 0, "rough": 0, "far": 0}   # why candidate lots were turned down

var _ns := 0
var _nz := 0
var _circ := 0.0
var _z0 := 0.0
var _blocked := PackedByteArray()


static func plan(
	hm: StationHeightmap,
	roads: StationRoads,
	towns: Array[Dictionary],
	prom_u: float,
	prom_z_m: float,
	rail_corridor: PackedVector2Array,
	scale_factor: float,
	cover: StationCover = null
) -> StationPlots:
	var sp := StationPlots.new()
	var t0 := Time.get_ticks_usec()
	var R := hm.radius_m
	sp._circ = TAU * R
	sp._z0 = hm.z0_m
	sp._ns = ceili(sp._circ / RASTER_M)
	sp._nz = ceili((hm.z1_m - hm.z0_m) / RASTER_M)
	sp._blocked.resize(sp._ns * sp._nz)
	sp._blocked.fill(0)

	# Keep-outs
	var road_lines: Array[Dictionary] = []
	road_lines.append_array(roads.links)
	road_lines.append(roads.ring)
	road_lines.append(roads.axial)
	for road in road_lines:
		if road.is_empty():
			continue
		sp._stamp_line(road["pts"], float(road["half_w"]) + ROAD_CLEAR_M)
	var rail_abs := PackedVector2Array()
	for c in rail_corridor:
		rail_abs.append(Vector2(c.x + prom_u * R, c.y + prom_z_m))
	sp._stamp_line(rail_abs, RAIL_CLEAR_M)
	for t in towns:
		var ts := float(t["u"]) * R
		var tz := float(t["z"]) * scale_factor
		var hs := float(t["u_half"]) * R + TOWN_GAP_M
		var hz := float(t["z_half"]) * scale_factor + TOWN_GAP_M
		sp._stamp_rect(ts - hs, ts + hs, tz - hz, tz + hz)
	sp._stamp_disc(Vector2(prom_u * R, prom_z_m), HUB_CLEAR_M)
	sp._stamp_rect(prom_u * R - ROUTE_CLEAR_M, prom_u * R + ROUTE_CLEAR_M, prom_z_m, hm.z1_m)
	sp._stamp_rect(-sp._circ, 2.0 * sp._circ, hm.z0_m - 1.0, hm.z0_m + END_M)
	sp._stamp_rect(-sp._circ, 2.0 * sp._circ, hm.z1_m - END_M, hm.z1_m + 1.0)
	if cover != null:
		var hs_n := StationCover.HOUSE_STRIDE
		for k in range(0, cover.houses.size(), hs_n):
			sp._stamp_rect(cover.houses[k] * R - HOUSE_CLEAR_M, cover.houses[k + 1] * R + HOUSE_CLEAR_M,
				cover.houses[k + 2] - HOUSE_CLEAR_M, cover.houses[k + 3] + HOUSE_CLEAR_M)
		for k in range(0, cover.trees.size(), StationCover.STRIDE):
			sp._stamp_disc(Vector2(cover.trees[k] * R, cover.trees[k + 1]), TREE_CLEAR_M)
	sp.timings["keepout"] = Time.get_ticks_usec() - t0

	# Candidate lots facing the town roads, nearest the towns first
	var t1 := Time.get_ticks_usec()
	var cands: Array[Dictionary] = []
	for road in roads.links:
		var pts: PackedVector2Array = road["pts"]
		for k in range(FRONTAGE_STEP, pts.size() - FRONTAGE_STEP, FRONTAGE_STEP):
			var d := (pts[k + 1] - pts[k - 1]).normalized()
			var n := Vector2(-d.y, d.x)
			# A lot is square to the ring, so on a slanted road its corner reaches back toward the road: set it back
			# by the corner's reach, plus the keep-out raster's own slack.
			var reach := PLOT_M * 0.5 * (absf(n.x) + absf(n.y))
			var off := float(road["half_w"]) + ROAD_CLEAR_M + FRONTAGE_M + reach + RASTER_M
			for row in ROWS:
				for side: float in [1.0, -1.0]:
					var c := pts[k] + n * (off + float(row) * (PLOT_M + PLOT_GAP_M)) * side
					var near := _town_distance(c, towns, R, scale_factor)
					if near["dist"] <= NEAR_TOWN_M:
						cands.append({"s": c.x, "z": c.y, "town": near["name"], "dist": near["dist"],
							"rank": float(row) * 100000.0 + float(near["dist"])})
					else:
						sp.rejects["far"] += 1
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["rank"]), float(b["rank"])):
			return float(a["rank"]) < float(b["rank"])
		if not is_equal_approx(float(a["s"]), float(b["s"])):
			return float(a["s"]) < float(b["s"])
		return float(a["z"]) < float(b["z"]))
	sp.timings["candidates"] = Time.get_ticks_usec() - t1

	var t2 := Time.get_ticks_usec()
	var per_town := {}
	for c in cands:
		if sp.plots.size() >= MAX_PLOTS:
			break
		var s := fposmod(float(c["s"]), sp._circ)
		var z := float(c["z"])
		var h := PLOT_M * 0.5
		if sp._rect_blocked(s - h, s + h, z - h, z + h):
			sp.rejects["blocked"] += 1
			continue
		var plot := _measure(hm, s / R, z)
		if plot.has("reject"):
			sp.rejects[plot["reject"]] += 1
			continue
		var town := String(c["town"])
		per_town[town] = int(per_town.get(town, 0)) + 1
		plot["id"] = sp.plots.size()
		plot["town"] = town
		plot["town_dist_m"] = float(c["dist"])
		plot["name"] = "%s Lot %d" % [town, int(per_town[town])]
		sp.plots.append(plot)
		sp._stamp_rect(s - h - PLOT_GAP_M, s + h + PLOT_GAP_M, z - h - PLOT_GAP_M, z + h + PLOT_GAP_M)
	sp.timings["measure"] = Time.get_ticks_usec() - t2
	return sp


## The flat frame of a plot centred at (u, z), its origin `base_y` metres above the floor point there (toward the axis).
static func plot_frame(radius_m: float, u: float, z: float, base_y: float = 0.0) -> Transform3D:
	var up := Vector3(-cos(u), -sin(u), 0.0)
	var spin := Vector3(-sin(u), cos(u), 0.0)
	var floor_pt := Vector3(radius_m * cos(u), radius_m * sin(u), z)
	return Transform3D(Basis(spin, up, Vector3.BACK), floor_pt + up * base_y)


## Where a plot's BlockGrid goes so its cells (0 .. plot_cells(cell_m) each way) cover the plot, resting on its base.
static func grid_transform(plot: Dictionary) -> Transform3D:
	var corner := Vector3(-PLOT_M * 0.5, 0.0, -PLOT_M * 0.5)
	return (plot["frame"] as Transform3D) * Transform3D(Basis.IDENTITY, corner)


static func plot_cells(cell_m: float) -> int:
	return floori(PLOT_M / cell_m + 0.001)


## Ground under a plot, measured in the plot's own flat frame. {"reject": why} when it is wet, low or too rough.
static func _measure(hm: StationHeightmap, u: float, z: float) -> Dictionary:
	var R := hm.radius_m
	var flat := plot_frame(R, u, z, 0.0)
	var inv := flat.affine_inverse()
	var hi := -INF
	var lo := INF
	var h := PLOT_M * 0.5
	# The flat lot sits above the floor radius, so its edges are further round the ring than ds / R:
	# sample where they really are, or the ground under the edges is missed and corners end up underground
	var g0 := hm.height_at(u, z)
	for a in SAMPLES:
		for b in SAMPLES:
			var ds := lerpf(-h, h, float(a) / float(SAMPLES - 1))
			var dz := lerpf(-h, h, float(b) / float(SAMPLES - 1))
			var su := u + atan2(ds, R - g0)
			var sz := z + dz
			if hm.water_at(su, sz) >= 0.0:
				return {"reject": "wet"}
			var g := hm.height_at(su, sz)
			if g < StationHeightmap.SEA_M + MIN_OVER_SEA_M:
				return {"reject": "low"}
			var p := Vector3((R - g) * cos(su), (R - g) * sin(su), sz)
			var y := (inv * p).y
			hi = maxf(hi, y)
			lo = minf(lo, y)
	if hi - lo > MAX_RELIEF_M:
		return {"reject": "rough"}
	return {
		"u": fposmod(u, TAU),
		"z": z,
		"size_m": PLOT_M,
		"base_y": hi,
		"foundation_m": hi - lo,
		"frame": plot_frame(R, u, z, hi),
	}


static func _town_distance(p: Vector2, towns: Array[Dictionary], R: float, scale_factor: float) -> Dictionary:
	var best := INF
	var name := ""
	for t in towns:
		var ds := absf(wrapf(p.x - float(t["u"]) * R, -PI * R, PI * R)) - float(t["u_half"]) * R
		var dz := absf(p.y - float(t["z"]) * scale_factor) - float(t["z_half"]) * scale_factor
		var d := Vector2(maxf(ds, 0.0), maxf(dz, 0.0)).length()
		if d < best:
			best = d
			name = String(t["name"])
	return {"dist": best, "name": name}


func _idx(si: int, zi: int) -> int:
	return zi * _ns + posmod(si, _ns)


func _stamp_rect(s0: float, s1: float, z0: float, z1: float) -> void:
	var a := floori(s0 / RASTER_M)
	var b := floori(s1 / RASTER_M)
	var c := clampi(floori((z0 - _z0) / RASTER_M), 0, _nz - 1)
	var d := clampi(floori((z1 - _z0) / RASTER_M), 0, _nz - 1)
	if b - a >= _ns:
		a = 0
		b = _ns - 1
	for zi in range(c, d + 1):
		for si in range(a, b + 1):
			_blocked[_idx(si, zi)] = 1


func _stamp_disc(p: Vector2, r: float) -> void:
	var a := floori((p.x - r) / RASTER_M)
	var b := floori((p.x + r) / RASTER_M)
	var c := clampi(floori((p.y - r - _z0) / RASTER_M), 0, _nz - 1)
	var d := clampi(floori((p.y + r - _z0) / RASTER_M), 0, _nz - 1)
	for zi in range(c, d + 1):
		for si in range(a, b + 1):
			var cs := (float(si) + 0.5) * RASTER_M
			var cz := _z0 + (float(zi) + 0.5) * RASTER_M
			if Vector2(cs, cz).distance_to(p) <= r + RASTER_M * 0.71:
				_blocked[_idx(si, zi)] = 1


## Everything within r of a polyline (points 25 m apart or less; longer steps are filled in).
func _stamp_line(pts: PackedVector2Array, r: float) -> void:
	for k in pts.size():
		_stamp_disc(pts[k], r)
		if k + 1 < pts.size():
			var gap := pts[k].distance_to(pts[k + 1])
			var steps := floori(gap / (r * 0.5 + 1.0))
			for t in range(1, steps + 1):
				_stamp_disc(pts[k].lerp(pts[k + 1], float(t) / float(steps + 1)), r)


func _rect_blocked(s0: float, s1: float, z0: float, z1: float) -> bool:
	if z0 < _z0 or z1 > _z0 + float(_nz) * RASTER_M:
		return true
	var a := floori(s0 / RASTER_M)
	var b := floori(s1 / RASTER_M)
	var c := floori((z0 - _z0) / RASTER_M)
	var d := floori((z1 - _z0) / RASTER_M)
	for zi in range(c, d + 1):
		for si in range(a, b + 1):
			if _blocked[_idx(si, zi)] == 1:
				return true
	return false
