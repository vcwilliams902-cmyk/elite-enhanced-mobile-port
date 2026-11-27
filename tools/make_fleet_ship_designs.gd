extends SceneTree

## Builds the Medium Federation Freighter and Large Heavy Cargo Hauler natively from smooth faceted
## kit-block wedges ("stretched limo-wedge" aerodynamics matching the Hero Ship's Elite/UESA-Sagan DNA)
## in the shared upright ship frame (metres: +Y nose, -Y main drive, -Z dorsal bridge, +Z ventral):
##   data/blueprints/ship_freighter.2kbp     Medium stretched-wedge freighter with tapered flanks,
##                                           notched prow, triple stern Alcubierre rings & red-dome nacelles
##   data/blueprints/ship_cargo_hauler.2kbp  Large stretched-wedge Expanse cargo tower with aerodynamic
##                                           tapered spine, 6 chamfered cargo pods, giant stern Alcubierre
##                                           ring & twin heavy outboard red-dome nacelles
##
## Run: godot --headless --path . --script res://tools/make_fleet_ship_designs.gd

const C := 0.5

var g: BlockGrid
var failed := 0


func _initialize() -> void:
	DesignLibrary.stock_dir = DesignLibrary.STOCK_DIR

	var t0 := Time.get_ticks_msec()
	g = _new_grid("Federation Freighter")
	_build_freighter()
	_save("Ship Freighter", t0)

	t0 = Time.get_ticks_msec()
	g = _new_grid("Heavy Cargo Hauler")
	_build_cargo_hauler()
	_save("Ship Cargo Hauler", t0)
	quit(0)


func _new_grid(n: String) -> BlockGrid:
	var grid := BlockGrid.new()
	grid.cell_m = C
	grid.grid_name = n
	grid.collision_enabled = false
	failed = 0
	return grid


func _save(n: String, t0: int) -> void:
	var st := g.get_stats()
	print("%s: %d pieces, %d failed, %d ms, mass %.0f" % [n, g.bricks.size(), failed, Time.get_ticks_msec() - t0, float(st["mass"])])
	print("  saved ", DesignLibrary.save(DesignLibrary.make(g, n, "ship"), "stock"))
	g.free()


# ------------------------------------------------------------------ helpers

func _c(m: float) -> int:
	return roundi(m / C)


func _put(o: Vector3i, part: String, mat: String, size: Vector3i, props: Dictionary = {}, rot: int = 0, tilt: int = 0) -> int:
	var prev_bulk := g._bulk_loading
	g._bulk_loading = true
	var id := g.place_brick(o, part, mat, rot, tilt, true, size, props)
	g._bulk_loading = prev_bulk
	if id <= 0:
		failed += 1
	return id


func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, mat: String, part: String = "brick_1x1", rot: int = 0, tilt: int = 0) -> int:
	var sx := maxi(1, _c(absf(x1 - x0)))
	var sy := maxi(1, _c(absf(y1 - y0)))
	var sz := maxi(1, _c(absf(z1 - z0)))
	var size := Vector3i(sz, sy, sx) if (rot % 2 == 1) else Vector3i(sx, sy, sz)
	return _put(Vector3i(_c(minf(x0, x1)), _c(minf(y0, y1)), _c(minf(z0, z1))), part, mat, size, {}, rot, tilt)


func cyl(x: float, z: float, y0: float, y1: float, d: float, mat: String) -> int:
	var n := maxi(1, _c(d))
	return _put(Vector3i(roundi(x / C - n * 0.5), _c(y0), roundi(z / C - n * 0.5)), "pillar_1x2", mat,
		Vector3i(n, maxi(1, _c(y1 - y0)), n))


func cone(x: float, z: float, y0: float, y1: float, d0: float, d1: float, mat: String, steps: int = 5) -> void:
	var h := (y1 - y0) / float(steps)
	for i in steps:
		var t := (float(i) + 0.5) / float(steps)
		cyl(x, z, y0 + h * i, y0 + h * (i + 1), lerpf(d0, d1, t), mat)


## Full smooth Alcubierre warp ring r0..r1 (plan radius about ship axis), y0..y1, from four arc_wall quarters.
func ring(r0: float, r1: float, y0: float, y1: float, mat: String) -> void:
	var R := _c(r1)
	var thick := maxi(1, _c(r1 - r0))
	for q in 4:
		var ox := 0 if q == 0 or q == 1 else -R
		var oz := 0 if q == 0 or q == 3 else -R
		_put(Vector3i(ox, _c(y0), oz), "arc_wall", mat, Vector3i(R, maxi(1, _c(y1 - y0)), R),
			{"thick": thick, "from": 0.0, "to": 90.0}, q, 0)


## Smooth 9-piece faceted Elite wedge frustum tapering upward from (rx0, rz0) at y0 to (rx1, rz1) at y1.
func wedge_frustum(y0: float, y1: float, rx0: float, rz0: float, rx1: float, rz1: float, mat: String) -> void:
	rx0 = snappedf(rx0, C)
	rz0 = snappedf(rz0, C)
	rx1 = snappedf(rx1, C)
	rz1 = snappedf(rz1, C)
	if rx1 > 0.05 and rz1 > 0.05:
		box(-rx1, rx1, y0, y1, -rz1, rz1, mat)
	if rz0 > rz1 + 0.05 and rx1 > 0.05:
		box(-rx1, rx1, y0, y1, rz1, rz0, mat, "slope_1x1", 0, 0)
		box(-rx1, rx1, y0, y1, -rz0, -rz1, mat, "slope_1x1", 2, 0)
	if rx0 > rx1 + 0.05 and rz1 > 0.05:
		box(rx1, rx0, y0, y1, -rz1, rz1, mat, "slope_1x1", 1, 0)
		box(-rx0, -rx1, y0, y1, -rz1, rz1, mat, "slope_1x1", 3, 0)
	if rx0 > rx1 + 0.05 and rz0 > rz1 + 0.05:
		box(rx1, rx0, y0, y1, rz1, rz0, mat, "corner_1x1", 0, 0)
		box(rx1, rx0, y0, y1, -rz0, -rz1, mat, "corner_1x1", 1, 0)
		box(-rx0, -rx1, y0, y1, -rz0, -rz1, mat, "corner_1x1", 2, 0)
		box(-rx0, -rx1, y0, y1, rz1, rz0, mat, "corner_1x1", 3, 0)


## Inverted aerodynamic frustum widening upward from (rx0, rz0) at y0 to (rx1, rz1) at y1.
func aft_taper(y0: float, y1: float, rx0: float, rz0: float, rx1: float, rz1: float, mat: String) -> void:
	rx0 = snappedf(rx0, C)
	rz0 = snappedf(rz0, C)
	rx1 = snappedf(rx1, C)
	rz1 = snappedf(rz1, C)
	if rx0 > 0.05 and rz0 > 0.05:
		box(-rx0, rx0, y0, y1, -rz0, rz0, mat)
	if rz1 > rz0 + 0.05 and rx0 > 0.05:
		box(-rx0, rx0, y0, y1, rz0, rz1, mat, "slope_1x1", 2, 2)
		box(-rx0, rx0, y0, y1, -rz1, -rz0, mat, "slope_1x1", 0, 2)
	if rx1 > rx0 + 0.05 and rz0 > 0.05:
		box(rx0, rx1, y0, y1, -rz0, rz0, mat, "slope_1x1", 1, 2)
		box(-rx1, -rx0, y0, y1, -rz0, rz0, mat, "slope_1x1", 3, 2)
	if rx1 > rx0 + 0.05 and rz1 > rz0 + 0.05:
		box(rx0, rx1, y0, y1, rz0, rz1, mat, "corner_1x1", 3, 2)
		box(rx0, rx1, y0, y1, -rz1, -rz0, mat, "corner_1x1", 0, 2)
		box(-rx1, -rx0, y0, y1, -rz1, -rz0, mat, "corner_1x1", 1, 2)
		box(-rx1, -rx0, y0, y1, rz0, rz1, mat, "corner_1x1", 2, 2)


## Reusable Star Trek-style cylindrical warp nacelle with glowing cyan plasma grilles,
## crimson Federation pennant band, tapered dark aft endcap, and glowing red Bussard dome.
func _nacelle(nx: float, nz: float, y_aft: float, y_fwd: float, diam: float) -> void:
	var r := diam * 0.5
	var dome_h := diam * 0.72
	var tail_h := diam * 0.85
	cyl(nx, nz, y_aft + tail_h, y_fwd - dome_h, diam, "pr_hs_silver")
	var mid_y := lerpf(y_aft + tail_h, y_fwd - dome_h, 0.45)
	cyl(nx, nz, mid_y - 0.6, mid_y + 0.6, diam + 0.25, "hull_red")
	cyl(nx, nz, y_fwd - dome_h - 0.6, y_fwd - dome_h + 0.2, diam + 0.2, "pr_hs_dark")
	box(nx - r - 0.25, nx + r + 0.25, y_aft + tail_h + 1.5, y_fwd - dome_h - 1.5, nz - r * 0.35, nz + r * 0.35, "neon_coil")
	var steps := 5
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var tm := (t0 + t1) * 0.5
		var d_step := diam * sqrt(maxf(0.08, 1.0 - tm * tm * 0.92))
		cyl(nx, nz, y_fwd - dome_h + t0 * dome_h, y_fwd - dome_h + t1 * dome_h, d_step, "neon_red")
	cone(nx, nz, y_aft, y_aft + tail_h, diam * 0.45, diam * 0.96, "pr_hs_dark", 4)
	cyl(nx, nz, y_aft - 0.5, y_aft, diam * 0.35, "neon_coil")


# ------------------------------------------------------------------ 1. Medium Freighter (Stretched Limo-Wedge)

## Broad, aerodynamic stretched-wedge Federation freighter: smooth sloped flanks tapering forward
## like a lengthened Fer-de-Lance / Asp, notched forward deflector prow, triple stern Alcubierre rings,
## and twin outboard red-dome Star Trek warp nacelles. (~60m long x 44m wide)
func _build_freighter() -> void:
	# Aft engineering taper widening smoothly from stern drive core (-19 .. -10) to broad wedge shoulders
	aft_taper(-18.5, -10.0, 7.5, 4.0, 12.0, 6.0, "pr_hs_dark")
	aft_taper(-10.0, -4.0, 11.5, 5.8, 12.5, 6.2, "pr_hs_silver")

	# Long stretched-wedge fuselage (-4.0 .. +21.0): sleek continuous taper on all 4 faces!
	wedge_frustum(-4.0, 11.0, 12.5, 6.2, 10.5, 5.2, "pr_hs_silver")
	wedge_frustum(11.0, 22.0, 10.5, 5.2, 8.0, 4.0, "pr_hs_silver")

	# Aerodynamic notched prow (y = 22 .. 31): twin swept wedge mandibles framing the deflector notch
	for sx: float in [-1.0, 1.0]:
		var rot_out := 1 if sx > 0.0 else 3
		# Mandible core + outer sloped aerodynamic cheek + dorsal/ventral nose slope
		box(minf(3.0 * sx, 5.5 * sx), maxf(3.0 * sx, 5.5 * sx), 22.0, 29.5, -2.5, 2.5, "pr_hs_silver")
		box(minf(5.5 * sx, 8.0 * sx), maxf(5.5 * sx, 8.0 * sx), 22.0, 29.5, -2.5, 2.5, "pr_hs_silver", "slope_1x1", rot_out, 0)
		box(minf(3.0 * sx, 5.5 * sx), maxf(3.0 * sx, 5.5 * sx), 22.0, 29.5, -4.0, -2.5, "pr_hs_silver", "slope_1x1", 2, 0)
		box(minf(3.0 * sx, 5.5 * sx), maxf(3.0 * sx, 5.5 * sx), 22.0, 29.5, 2.5, 4.0, "pr_hs_silver", "slope_1x1", 0, 0)
		# Crimson Federation nose pennant flush along each mandible
		box(minf(3.5 * sx, 5.5 * sx), maxf(3.5 * sx, 5.5 * sx), 22.5, 28.0, -4.2, -3.0, "hull_red", "slope_1x1", 2, 0)

	# Recessed cyan main deflector/tractor bay inside the forward notch
	box(-3.0, 3.0, 21.0, 24.5, -3.2, 3.2, "pr_hs_dark")
	box(-2.4, 2.4, 24.0, 25.0, -2.2, 2.2, "neon_coil")
	box(-0.7, 0.7, 24.8, 25.4, -0.7, 0.7, "pr_hs_amber")

	# Sleek aerodynamic dorsal bridge fairing (-Z, y = 7 .. 19) with sloped forward canopy
	box(-4.0, 4.0, 7.0, 14.5, -7.2, -5.0, "pr_hs_silver")
	box(-4.0, 4.0, 14.5, 19.5, -7.2, -4.6, "pr_hs_dark", "slope_1x1", 2, 0)
	box(-3.4, 3.4, 15.0, 19.0, -7.5, -4.9, "pr_glass", "slope_1x1", 2, 0)
	# Sloped Federation crimson spine stripe hugging the dorsal wedge flush
	box(-0.9, 0.9, -4.0, 11.0, -6.5, -5.4, "hull_red", "slope_1x1", 2, 0)

	# Recessed dark flank louver/viewport rows stepping smoothly along the sloped sides
	for i in 5:
		var t := float(i) / 4.0
		var y := lerpf(-1.0, 18.0, t)
		var rx := lerpf(12.2, 9.0, t)
		var rz := lerpf(5.9, 4.4, t)
		for sx: float in [-1.0, 1.0]:
			box(minf(sx * (rx - 0.8), sx * (rx + 0.2)), maxf(sx * (rx - 0.8), sx * (rx + 0.2)), y, y + 1.4, -1.6, 1.6, "pr_hs_dark")
			if i % 2 == 0:
				box(minf(sx * (rx - 0.3), sx * (rx + 0.35)), maxf(sx * (rx - 0.3), sx * (rx + 0.35)), y + 0.3, y + 1.1, -1.2, 1.2, "pr_glass")
		# Dorsal radiator louvers
		var w := lerpf(7.0, 5.2, t)
		box(-w, -2.0, y, y + 1.0, -rz - 0.2, -rz + 0.4, "pr_hs_dark")
		box(2.0, w, y, y + 1.0, -rz - 0.2, -rz + 0.4, "pr_hs_dark")

	# Triple main Epstein drive bells at stern
	cone(0.0, 0.0, -23.0, -18.5, 5.5, 4.2, "pr_hs_dark", 4)
	cyl(0.0, 0.0, -24.2, -23.0, 4.6, "neon_drive")
	for sx: float in [-5.2, 5.2]:
		cone(sx, 0.0, -22.0, -18.5, 3.4, 2.8, "pr_hs_dark", 3)
		cyl(sx, 0.0, -23.0, -22.0, 2.7, "neon_drive")

	# Triple razor-smooth Alcubierre warp rings encircling the stern + outboard red-dome nacelles
	for yc: float in [-18.5, -14.5, -10.5]:
		ring(18.5, 21.2, yc - 0.80, yc + 0.80, "pr_hs_dark")
		ring(19.0, 20.8, yc + 0.80, yc + 1.25, "pr_hs_silver")
		ring(19.0, 20.8, yc - 1.25, yc - 0.80, "pr_hs_dark")
		ring(21.2, 21.7, yc - 0.35, yc + 0.35, "pr_hs_silver")
		ring(17.8, 18.5, yc - 0.55, yc + 0.55, "neon_coil")
		box(-18.5, 18.5, yc - 0.65, yc + 0.65, -1.1, 1.1, "pr_hs_silver")
		box(-1.1, 1.1, yc - 0.65, yc + 0.65, -18.5, 18.5, "pr_hs_silver")
		box(-18.0, 18.0, yc + 0.65, yc + 1.05, -0.55, 0.55, "hull_red")

	_nacelle(-20.8, 0.0, -23.0, -6.0, 4.6)
	_nacelle(20.8, 0.0, -23.0, -6.0, 4.6)


# ------------------------------------------------------------------ 2. Large Heavy Cargo Hauler (Stretched Limo-Wedge Tower)

## Monumental stretched-wedge Expanse cargo tower: aerodynamic faceted spine tapering from wide stern
## shoulders all the way to a sleek notched Federation command prow, 6 aerodynamic chamfered cargo pods
## stepping inward along the tapered flanks, and a giant stern Alcubierre ring + heavy red-dome nacelles.
func _build_cargo_hauler() -> void:
	# Aft stern taper widening into main hull shoulders (-34 .. -24)
	aft_taper(-34.0, -24.0, 8.5, 5.0, 12.5, 7.5, "pr_hs_dark")

	# Long stretched-wedge central spine (-24 .. +44): continuous sleek taper on all 4 faces!
	wedge_frustum(-24.0, 12.0, 12.5, 7.5, 10.5, 6.5, "pr_hs_silver")
	wedge_frustum(12.0, 44.0, 10.5, 6.5, 8.5, 5.2, "pr_hs_silver")

	# Flush-sloped Federation crimson centerline stripe + structural hull bands
	box(-1.1, 1.1, -24.0, 12.0, -7.8, -6.7, "hull_red", "slope_1x1", 2, 0)
	box(-1.1, 1.1, 12.0, 44.0, -6.8, -5.4, "hull_red", "slope_1x1", 2, 0)
	box(-1.1, 1.1, -24.0, 12.0, 6.7, 7.8, "hull_red", "slope_1x1", 0, 0)
	box(-1.1, 1.1, 12.0, 44.0, 5.4, 6.8, "hull_red", "slope_1x1", 0, 0)

	# Aerodynamic notched Command Prow (y = 44 .. 60): sleek flared Federation arrowhead with center notch
	wedge_frustum(44.0, 49.0, 10.5, 5.8, 9.5, 5.0, "pr_hs_silver")
	for sx: float in [-1.0, 1.0]:
		var rot_out := 1 if sx > 0.0 else 3
		box(minf(3.0 * sx, 6.0 * sx), maxf(3.0 * sx, 6.0 * sx), 49.0, 59.5, -3.2, 3.2, "pr_hs_silver")
		box(minf(6.0 * sx, 9.5 * sx), maxf(6.0 * sx, 9.5 * sx), 49.0, 59.5, -3.2, 3.2, "pr_hs_silver", "slope_1x1", rot_out, 0)
		box(minf(3.0 * sx, 6.0 * sx), maxf(3.0 * sx, 6.0 * sx), 49.0, 59.5, -5.0, -3.2, "pr_hs_silver", "slope_1x1", 2, 0)
		box(minf(3.0 * sx, 6.0 * sx), maxf(3.0 * sx, 6.0 * sx), 49.0, 59.5, 3.2, 5.0, "pr_hs_silver", "slope_1x1", 0, 0)
		box(minf(3.5 * sx, 6.0 * sx), maxf(3.5 * sx, 6.0 * sx), 49.5, 57.5, -5.2, -3.6, "hull_red", "slope_1x1", 2, 0)
	# Recessed prow notch deflector
	box(-3.0, 3.0, 48.0, 53.0, -4.0, 4.0, "pr_hs_dark")
	box(-2.5, 2.5, 52.5, 53.8, -2.5, 2.5, "neon_coil")
	box(-0.8, 0.8, 53.6, 54.5, -0.8, 0.8, "pr_hs_amber")

	# Sleek aerodynamic Command Bridge Tower (-Z, y = 35 .. 48) with sloped forward canopy
	box(-4.8, 4.8, 35.0, 42.5, -9.0, -5.4, "pr_hs_silver")
	box(-4.8, 4.8, 42.5, 48.5, -9.0, -5.2, "pr_hs_dark", "slope_1x1", 2, 0)
	box(-4.0, 4.0, 43.0, 48.0, -9.4, -5.6, "pr_glass", "slope_1x1", 2, 0)
	box(-5.0, 5.0, 36.5, 38.0, -9.3, -8.7, "hull_red")

	# 6 External Aerodynamic Cargo Container Pods (3 Port, 3 Starboard) stepping inward along the tapered wedge!
	var pod_specs := [
		[-23.0, -5.0, 14.5, 19.5, "pr_hs_silver", "hull_red"],     # Aft pods (widest)
		[0.0, 18.0, 13.5, 18.5, "pr_hs_cobalt", "pr_hs_amber"],    # Mid pods (tapered inward)
		[23.0, 39.0, 12.2, 17.0, "pr_hs_amber", "pr_hs_dark"],     # Forward pods (sleekest)
	]
	for p: Array in pod_specs:
		var y0: float = p[0]
		var y1: float = p[1]
		var x_in: float = p[2]
		var x_out: float = p[3]
		var body_mat: String = p[4]
		var stripe_mat: String = p[5]
		var ym := (y0 + y1) * 0.5
		for sx: float in [-1.0, 1.0]:
			var rot_out := 1 if sx > 0.0 else 3
			# Structural gantry struts linking pod to central tapered spine
			box(minf(9.0 * sx, x_in * sx), maxf(9.0 * sx, x_in * sx), y0 + 3.0, y0 + 5.5, -2.2, 2.2, "pr_hs_dark")
			box(minf(9.0 * sx, x_in * sx), maxf(9.0 * sx, x_in * sx), y1 - 5.5, y1 - 3.0, -2.2, 2.2, "pr_hs_dark")
			# Main pod core + chamfered aerodynamic nosecone (y1-3..y1) & tailcone (y0..y0+3)
			var px0 := minf(x_in * sx, x_out * sx)
			var px1 := maxf(x_in * sx, x_out * sx)
			box(px0, px1, y0 + 2.5, y1 - 2.5, -4.2, 4.2, body_mat)
			# Sloped leading nosecap & trailing tailcap on each cargo pod for sleek aerodynamics!
			box(px0, px1, y1 - 2.5, y1 + 1.0, -4.2, 4.2, "pr_hs_dark", "slope_1x1", rot_out, 0)
			box(px0, px1, y0 - 1.0, y0 + 2.5, -4.2, 4.2, "pr_hs_dark", "slope_1x1", rot_out, 2)
			# Center identification band
			box(px0 - 0.2, px1 + 0.2, ym - 1.2, ym + 1.2, -4.5, 4.5, stripe_mat)

	# Wide Swept Rear Transom with Central Engine Notch (y = -44 .. -29, x = -25..25)
	for sx: float in [-1.0, 1.0]:
		var rot_out := 1 if sx > 0.0 else 3
		box(minf(4.5 * sx, 23.5 * sx), maxf(4.5 * sx, 23.5 * sx), -36.5, -30.5, -3.8, 3.8, "pr_hs_silver")
		box(minf(4.5 * sx, 23.5 * sx), maxf(4.5 * sx, 23.5 * sx), -42.5, -36.5, -3.2, 3.2, "pr_hs_dark", "slope_1x1", rot_out, 2)
		box(minf(5.0 * sx, 23.0 * sx), maxf(5.0 * sx, 23.0 * sx), -32.8, -31.0, -4.2, -3.6, "hull_red")
		box(minf(6.0 * sx, 22.5 * sx), maxf(6.0 * sx, 22.5 * sx), -35.2, -33.6, -4.1, 4.1, "neon_coil")
		# Quad Epstein drive bells tucked into the port & starboard stern bays
		cone(sx * 9.5, 0.0, -45.5, -41.0, 5.2, 4.0, "pr_hs_dark", 4)
		cyl(sx * 9.5, 0.0, -47.0, -45.5, 4.4, "neon_drive")
		cone(sx * 16.0, 0.0, -44.0, -40.5, 3.6, 2.8, "pr_hs_dark", 3)
		cyl(sx * 16.0, 0.0, -45.0, -44.0, 2.9, "neon_drive")

	# Massive razor-smooth Alcubierre warp ring encircling the stern transom (human fleet signature!)
	var ry := -33.5
	ring(22.0, 25.5, ry - 1.25, ry + 1.25, "pr_hs_dark")
	ring(22.6, 24.9, ry + 1.25, ry + 1.95, "pr_hs_silver")
	ring(22.6, 24.9, ry - 1.95, ry - 1.25, "pr_hs_dark")
	ring(25.5, 26.2, ry - 0.45, ry + 0.45, "pr_hs_silver")
	ring(21.1, 22.0, ry - 0.85, ry + 0.85, "neon_coil")
	box(-1.8, 1.8, ry - 1.1, ry + 1.1, -22.2, 22.2, "pr_hs_silver")
	box(-0.9, 0.9, ry + 1.1, ry + 1.6, -21.5, 21.5, "hull_red")

	# Twin Heavy Outboard Star Trek Warp Nacelles clamped onto the port & starboard sides of the ring!
	_nacelle(-24.8, 0.0, -44.5, -24.5, 5.4)
	_nacelle(24.8, 0.0, -44.5, -24.5, 5.4)
