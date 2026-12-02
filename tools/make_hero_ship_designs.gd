extends SceneTree

## Builds the hero ship's exterior natively from smooth faceted kit-block wedges in hero_ship.glb's frame
## (metres: +Y nose/prow '<', -Y main drive '-', -Z dorsal/cockpit, +Z ventral/docking collar):
##   data/blueprints/hero_hull.2kbp   Sleek Elite/Fer-de-Lance/UESA-Sagan faceted wedge hull in
##                                    Federation white-alloy & crimson-red livery, tucked forward canopy,
##                                    long nose sensor needle, recessed flank viewport/vent rows
##   data/blueprints/hero_drive.2kbp  Aft main Epstein/impulse drive bell & twin flanking thrusters
##   data/blueprints/hero_rings.2kbp  Smooth twin Alcubierre warp rings swept forward (-18 deg in
##                                    HeroShipBuilder) on sleek wing-like Federation pylons
##
## Glows use reserved paints neon_drive / neon_coil (swapped for pulsing materials) and pr_glass (canopy_mat).
## Run: godot --headless --path . --script res://tools/make_hero_ship_designs.gd

const C := 0.1

var g: BlockGrid
var failed := 0


func _initialize() -> void:
	DesignLibrary.stock_dir = DesignLibrary.STOCK_DIR

	var t0 := Time.get_ticks_msec()
	g = _new_grid("Hero Hull")
	_build_wedge_hull()
	_build_cockpit_and_nose()
	_build_federation_livery_and_vents()
	_build_collar_and_deflector()
	_save("Hero Hull", t0)

	t0 = Time.get_ticks_msec()
	g = _new_grid("Hero Drive")
	_build_engines()
	_save("Hero Drive", t0)

	t0 = Time.get_ticks_msec()
	g = _new_grid("Hero Rings")
	_build_smooth_rings()
	_build_wing_pylons()
	_save("Hero Rings", t0)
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


func _put(o: Vector3i, part: String, mat: String, size: Vector3i, props: Dictionary = {}, rot: int = 0, tilt: int = 0, allow_overlap: bool = false) -> int:
	var prev_bulk := g._bulk_loading
	if allow_overlap:
		g._bulk_loading = true
	var id := g.place_brick(o, part, mat, rot, tilt, true, size, props)
	g._bulk_loading = prev_bulk
	if id <= 0:
		failed += 1
		if OS.get_environment("HERO_VERBOSE") != "":
			push_warning("blocked: %s %s at %s size %s" % [part, mat, o, size])
	return id


func cyl(x: float, z: float, y0: float, y1: float, d: float, mat: String, allow_overlap: bool = false) -> int:
	var n := maxi(1, _c(d))
	return _put(Vector3i(roundi(x / C - n * 0.5), _c(y0), roundi(z / C - n * 0.5)), "pillar_1x2", mat,
		Vector3i(n, maxi(1, _c(y1 - y0)), n), {}, 0, 0, allow_overlap)


func cone(x: float, z: float, y0: float, y1: float, d0: float, d1: float, mat: String, step: float = 0.15, allow_overlap: bool = false) -> void:
	var n := maxi(1, roundi(absf(y1 - y0) / step))
	var h := (y1 - y0) / float(n)
	for i in n:
		var t := (float(i) + 0.5) / float(n)
		cyl(x, z, y0 + h * i, y0 + h * (i + 1), lerpf(d0, d1, t), mat, allow_overlap)


func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, mat: String, part: String = "brick_1x1", rot: int = 0, tilt: int = 0, allow_overlap: bool = false) -> int:
	var sx := maxi(1, _c(absf(x1 - x0)))
	var sy := maxi(1, _c(absf(y1 - y0)))
	var sz := maxi(1, _c(absf(z1 - z0)))
	# Unrotated size passed to place_brick gets rotated by rot/tilt; invert swap for rot 1/3
	var size := Vector3i(sz, sy, sx) if (rot % 2 == 1) else Vector3i(sx, sy, sz)
	return _put(Vector3i(_c(minf(x0, x1)), _c(minf(y0, y1)), _c(minf(z0, z1))), part, mat, size, {}, rot, tilt, allow_overlap)


func at_xz(x: float, z: float, y0: float, yaw: float, w: float, h: float, d: float, mat: String, part: String = "brick_1x1") -> int:
	var size := Vector3i(maxi(1, _c(w)), maxi(1, _c(h)), maxi(1, _c(d)))
	var span := BlockKit.span_of(size, 0, 0, yaw)
	return _put(Vector3i(roundi(x / C - span.x * 0.5), _c(y0), roundi(z / C - span.z * 0.5)), part, mat, size, {"yaw": fposmod(yaw, 360.0)}, 0, 0, true)


## Full smooth ring r0..r1 (plan radius about the ship axis), y0..y1, from four curved-wall quarters.
func ring(r0: float, r1: float, y0: float, y1: float, mat: String) -> void:
	var R := _c(r1)
	var thick := maxi(1, _c(r1 - r0))
	for q in 4:
		var ox := 0 if q == 0 or q == 1 else -R
		var oz := 0 if q == 0 or q == 3 else -R
		_put(Vector3i(ox, _c(y0), oz), "arc_wall", mat, Vector3i(R, maxi(1, _c(y1 - y0)), R),
			{"thick": thick, "from": 0.0, "to": 90.0}, q, 0, true)


## Smooth 9-piece faceted frustum tapering from half-extents (rx0, rz0) at y0 to (rx1, rz1) at y1.
## Zero stair-stepping: uses stretched slope_1x1 flanks + corner_1x1 pyramids around a central box!
## Requires rx0 >= rx1 and rz0 >= rz1 (tapers upward toward +Y nose).
func wedge_frustum(y0: float, y1: float, rx0: float, rz0: float, rx1: float, rz1: float, mat: String, allow_overlap: bool = false) -> void:
	rx0 = snappedf(rx0, C)
	rz0 = snappedf(rz0, C)
	rx1 = snappedf(rx1, C)
	rz1 = snappedf(rz1, C)
	# Center rectangular core spanning top extents
	if rx1 > 0.05 and rz1 > 0.05:
		box(-rx1, rx1, y0, y1, -rz1, rz1, mat, "brick_1x1", 0, 0, allow_overlap)
	# +Z (ventral) & -Z (dorsal) sloped faces
	if rz0 > rz1 + 0.05 and rx1 > 0.05:
		box(-rx1, rx1, y0, y1, rz1, rz0, mat, "slope_1x1", 0, 0, allow_overlap)
		box(-rx1, rx1, y0, y1, -rz0, -rz1, mat, "slope_1x1", 2, 0, allow_overlap)
	# +X (starboard) & -X (port) sloped wing flanks
	if rx0 > rx1 + 0.05 and rz1 > 0.05:
		box(rx1, rx0, y0, y1, -rz1, rz1, mat, "slope_1x1", 1, 0, allow_overlap)
		box(-rx0, -rx1, y0, y1, -rz1, rz1, mat, "slope_1x1", 3, 0, allow_overlap)
	# Four seamless diagonal corner pyramids joining the 4 sloped faces
	if rx0 > rx1 + 0.05 and rz0 > rz1 + 0.05:
		box(rx1, rx0, y0, y1, rz1, rz0, mat, "corner_1x1", 0, 0, allow_overlap)      # +X, +Z
		box(rx1, rx0, y0, y1, -rz0, -rz1, mat, "corner_1x1", 1, 0, allow_overlap)    # +X, -Z
		box(-rx0, -rx1, y0, y1, -rz0, -rz1, mat, "corner_1x1", 2, 0, allow_overlap)  # -X, -Z
		box(-rx0, -rx1, y0, y1, rz1, rz0, mat, "corner_1x1", 3, 0, allow_overlap)    # -X, +Z


## Inverted frustum widening upward from (rx0, rz0) at y0 to (rx1, rz1) at y1 (uses tilt_x = 2).
func aft_taper(y0: float, y1: float, rx0: float, rz0: float, rx1: float, rz1: float, mat: String) -> void:
	rx0 = snappedf(rx0, C)
	rz0 = snappedf(rz0, C)
	rx1 = snappedf(rx1, C)
	rz1 = snappedf(rz1, C)
	# Core spanning narrower bottom extents
	if rx0 > 0.05 and rz0 > 0.05:
		box(-rx0, rx0, y0, y1, -rz0, rz0, mat)
	# Upside-down slopes (tilt = 2 flips Y and Z)
	if rz1 > rz0 + 0.05 and rx0 > 0.05:
		box(-rx0, rx0, y0, y1, rz0, rz1, mat, "slope_1x1", 2, 2)
		box(-rx0, rx0, y0, y1, -rz1, -rz0, mat, "slope_1x1", 0, 2)
	if rx1 > rx0 + 0.05 and rz0 > 0.05:
		box(rx0, rx1, y0, y1, -rz0, rz0, mat, "slope_1x1", 1, 2)
		box(-rx1, -rx0, y0, y1, -rz0, rz0, mat, "slope_1x1", 3, 2)
	if rx1 > rx0 + 0.05 and rz1 > rz0 + 0.05:
		box(rx0, rx1, y0, y1, rz0, rz1, mat, "corner_1x1", 3, 2)      # +X, +Z
		box(rx0, rx1, y0, y1, -rz1, -rz0, mat, "corner_1x1", 0, 2)    # +X, -Z
		box(-rx1, -rx0, y0, y1, -rz1, -rz0, mat, "corner_1x1", 1, 2)  # -X, -Z
		box(-rx1, -rx0, y0, y1, rz0, rz1, mat, "corner_1x1", 2, 2)    # -X, +Z


# ------------------------------------------------------------------ hero_hull (Elite Wedge x UESA Sagan x Federation)

## Sleek, low-profile faceted Elite wedge hull: wide shoulders at the rear tapering cleanly
## forward to a razor-sharp arrowhead nose. Zero stair-stepping!
func _build_wedge_hull() -> void:
	# Aft engineering underbelly taper (-5.2 .. -0.4): widens smoothly from drive collar to main wedge shoulders
	aft_taper(-5.2, -3.4, 4.4, 2.5, 6.2, 3.4, "pr_hs_dark")
	aft_taper(-3.4, -0.4, 6.2, 3.4, 7.6, 3.9, "pr_hs_silver")

	# Main broad wedge mid-body (-0.4 .. 5.6): slight sleek taper, houses main decks & ring pylon roots
	wedge_frustum(-0.4, 5.6, 7.6, 3.9, 6.6, 3.6, "pr_hs_silver")

	# Long sleek forward wedge sweep (5.6 .. 15.2): iconic Fer-de-Lance / UESA Sagan sloped flanks
	wedge_frustum(5.6, 15.2, 6.6, 3.6, 3.4, 2.3, "pr_hs_silver")

	# Forward nose arrowhead (15.2 .. 20.6): crisp narrow prow tapering to a blunt sensor nose
	wedge_frustum(15.2, 19.6, 3.4, 2.3, 1.5, 1.1, "pr_hs_silver")
	wedge_frustum(19.6, 20.8, 1.5, 1.1, 0.9, 0.7, "pr_hs_dark")

	# Sleek dorsal spine ridge running down the center of the wedge (like Fer-de-Lance / Sagan)
	wedge_frustum(1.0, 14.2, 2.4, 0.7, 1.3, 0.4, "pr_hs_silver", true)


## Tucked-in forward Federation cockpit canopy + long UESA Sagan nose sensor needle & headlights.
func _build_cockpit_and_nose() -> void:
	# Recessed dark bridge cowl nestled into the forward dorsal slope (-Z, y = 14.2 .. 18.6)
	box(-2.0, 2.0, 14.4, 18.2, -2.9, -1.6, "pr_hs_dark", "slope_1x1", 2, 0, true)
	# Sleek angled cyan/cobalt canopy glass panes
	box(-1.7, 1.7, 14.8, 17.8, -3.1, -1.8, "pr_glass", "slope_1x1", 2, 0, true)
	# Center canopy mullion + Federation crimson cockpit brow accent
	box(-0.2, 0.2, 14.8, 18.0, -3.15, -2.3, "pr_hs_dark", "brick_1x1", 0, 0, true)
	box(-1.9, 1.9, 13.8, 14.5, -2.95, -2.4, "hull_red", "brick_1x1", 0, 0, true)

	# Forward nose sensor needle (UESA Sagan style) + dual white/cyan nav lamps + amber chin sensor
	cyl(0.0, -0.2, 20.8, 25.4, 0.24, "pr_hs_dark")
	cyl(0.0, -0.2, 25.4, 26.2, 0.16, "pr_hs_amber")
	# Twin forward floodlight strips on nose prow
	box(-1.1, -0.4, 20.3, 20.8, -0.8, -0.4, "pr_ceiling_light", "brick_1x1", 0, 0, true)
	box(0.4, 1.1, 20.3, 20.8, -0.8, -0.4, "pr_ceiling_light", "brick_1x1", 0, 0, true)
	# Chin sensor pod under nose (+Z)
	cyl(0.0, 0.9, 19.2, 21.3, 0.7, "pr_hs_dark")


## Federation Red & White Alloy livery: bold crimson stripes, dark radiator/RCS vents,
## and crisp rows of recessed cabin windows along the sloped flanks.
func _build_federation_livery_and_vents() -> void:
	# Bold Federation crimson/red chevron stripes hugging the dorsal wedge slopes flush
	box(-0.45, 0.45, -0.4, 5.6, -4.02, -3.65, "hull_red", "slope_1x1", 2, 0, true)
	box(-0.45, 0.45, 5.6, 11.4, -3.72, -2.85, "hull_red", "slope_1x1", 2, 0, true)
	# Port & starboard wing-shoulder Federation red racing stripes (following the mid-body shoulder)
	for sx: float in [-1.0, 1.0]:
		var x_out := 7.65 if sx > 0.0 else -7.65
		var x_in := 7.35 if sx > 0.0 else -7.35
		box(minf(x_in, x_out), maxf(x_in, x_out), -0.2, 5.2, -1.6, 1.6, "hull_red", "brick_1x1", 0, 0, true)
		# Sleek dark RCS thruster quads & Federation red pennant strips along the forward sloped flanks
		for i in 6:
			var t := float(i) / 5.0
			var y := lerpf(6.4, 14.2, t)
			var rx := lerpf(6.4, 3.6, t)
			var rz := lerpf(3.45, 2.35, t)
			# Small dark hull window/vent strips recessed along the diagonal flank
			box(sx * (rx - 0.35), sx * (rx + 0.1), y, y + 0.65, -rz * 0.45, rz * 0.45, "pr_hs_dark", "brick_1x1", 0, 0, true)
			# Glowing cabin window slit inside every other bay
			if i % 2 == 0:
				box(sx * (rx - 0.15), sx * (rx + 0.18), y + 0.15, y + 0.5, -rz * 0.35, rz * 0.35, "pr_glass", "brick_1x1", 0, 0, true)
		# Forward crimson wing-edge accent strip following the diagonal nose taper
		for i in 5:
			var t := float(i) / 4.0
			var y := lerpf(6.2, 13.6, t)
			var rx := lerpf(6.45, 3.85, t)
			box(sx * (rx - 0.15), sx * (rx + 0.15), y, y + 1.1, -0.35, 0.35, "hull_red", "brick_1x1", 0, 0, true)

	# Dorsal Federation registry/radiator louver panels
	for y: float in [2.0, 4.4, 7.2, 10.0]:
		var w := lerpf(4.6, 2.6, clampf((y - 2.0) / 10.0, 0.0, 1.0))
		var z := lerpf(-3.85, -3.0, clampf((y - 2.0) / 10.0, 0.0, 1.0))
		box(-w, -1.1, y, y + 0.7, z - 0.15, z + 0.25, "pr_hs_dark", "brick_1x1", 0, 0, true)
		box(1.1, w, y, y + 0.7, z - 0.15, z + 0.25, "pr_hs_dark", "brick_1x1", 0, 0, true)

	# Aft dark engine cowling collar around the rear shoulders
	box(-6.8, 6.8, -1.2, -0.4, -3.95, 3.95, "pr_hs_dark", "brick_1x1", 0, 0, true)
	# Wingtip nav beacons (red port, green/cyan starboard)
	box(-7.8, -7.5, -0.2, 0.5, -0.3, 0.3, "hull_red", "brick_1x1", 0, 0, true)
	box(7.5, 7.8, -0.2, 0.5, -0.3, 0.3, "neon_coil", "brick_1x1", 0, 0, true)


## Ventral Berth A-1 docking collar (+Z) and sleek Federation deflector strip under the forward chin.
func _build_collar_and_deflector() -> void:
	# Sleek cyan Federation deflector slot tucked under the forward dorsal/chin bay
	box(-1.6, 1.6, 11.4, 13.4, -3.35, -2.75, "pr_hs_dark", "brick_1x1", 0, 0, true)
	box(-1.3, 1.3, 11.7, 13.1, -3.55, -3.25, "neon_coil", "brick_1x1", 0, 0, true)
	box(-0.35, 0.35, 12.15, 12.65, -3.65, -3.45, "pr_hs_amber", "brick_1x1", 0, 0, true)
	# Ventral Deck 2 Docking Collar frame (+Z, y = 1.2 .. 4.2) for Berth A-1 gangway
	box(-1.9, 1.9, 3.8, 4.2, 3.7, 4.4, "pr_hs_amber", "brick_1x1", 0, 0, true)
	box(-1.9, 1.9, 1.2, 1.6, 3.7, 4.4, "pr_hs_amber", "brick_1x1", 0, 0, true)
	box(-1.9, -1.5, 1.6, 3.8, 3.7, 4.3, "pr_hs_dark", "brick_1x1", 0, 0, true)
	box(1.5, 1.9, 1.6, 3.8, 3.7, 4.3, "pr_hs_dark", "brick_1x1", 0, 0, true)


# ------------------------------------------------------------------ hero_drive (-)

## Main Epstein / impulse drive bell and pulsing cyan glow under the aft hull, plus twin flanking thrusters.
func _build_engines() -> void:
	cone(0.0, 0.0, -7.9, -5.1, 5.4, 3.8, "pr_hs_dark", 0.1)
	cyl(0.0, 0.0, -8.5, -7.9, 4.5, "neon_drive")
	for x: float in [-4.5, 4.5]:
		cone(x, 0.0, -6.8, -3.5, 2.8, 3.2, "pr_hs_dark", 0.1)
		cyl(x, 0.0, -3.5, -3.2, 2.4, "hull_red")
		cyl(x, 0.0, -7.7, -6.8, 2.2, "neon_drive")
	# Sleek aft radiator vanes flanking the drive housing
	for i in 10:
		var a := float(i) * TAU / 10.0
		var yaw := rad_to_deg(a)
		at_xz(sin(a) * 4.3, cos(a) * 4.3, -5.1, yaw, 0.35, 1.3, 0.6, "pr_hs_silver")


# ------------------------------------------------------------------ hero_rings (//)

## Razor-smooth, sleek twin Alcubierre warp rings at the back of the wedge (UESA Sagan style),
## tilted forward (-18 deg around X) by HeroShipBuilder.
func _build_smooth_rings() -> void:
	# Sleeker, wider-radius thin rings in Federation dark-alloy + crisp white trim + glowing cyan inner coils
	for yc: float in [-2.6, 1.8]:
		ring(11.6, 13.3, yc - 0.42, yc + 0.42, "pr_hs_dark")
		ring(11.85, 13.05, yc + 0.42, yc + 0.68, "pr_hs_silver")
		ring(11.85, 13.05, yc - 0.68, yc - 0.42, "pr_hs_dark")
		ring(13.3, 13.5, yc - 0.14, yc + 0.14, "pr_hs_silver")
		ring(11.3, 11.6, yc - 0.24, yc + 0.24, "neon_coil")


## Sleek wide wing-pylons (port & starboard like UESA Sagan, plus a slim dorsal stabilizer)
## with Star Trek-style cylindrical warp nacelles bridging the twin rings: glowing cyan warp grilles,
## crimson Federation trim, tapered aft caps, and rounded glowing red Bussard collector domes!
func _build_wing_pylons() -> void:
	# Port (-X) and Starboard (+X) main swept wing pylons + dorsal (-Z) stabilizer strut
	for spec: Array in [[PI * 0.5, 6.4, 11.6, true], [-PI * 0.5, 6.4, 11.6, true], [PI, 3.6, 11.6, false]]:
		var theta: float = spec[0]
		var r0: float = spec[1]
		var r1: float = spec[2]
		var is_wing: bool = spec[3]
		var sx := sin(theta)
		var sz := cos(theta)
		var yaw := rad_to_deg(atan2(sx, sz))
		var mid_r := (r0 + r1) * 0.5
		var span_r := r1 - r0
		var w := 1.15 if is_wing else 0.75
		for yc: float in [-2.6, 1.8]:
			at_xz(sx * mid_r, sz * mid_r, yc - 0.30, yaw, w, 0.60, span_r, "pr_hs_silver")
			at_xz(sx * mid_r, sz * mid_r, yc + 0.30, yaw, w * 0.55, 0.18, span_r * 0.94, "hull_red")

		# Mini Star Trek Warp Nacelle mounted across Ring 1 & Ring 2 at r = 12.45
		var nx := sx * 12.45
		var nz := sz * 12.45
		# Main cylindrical Starfleet alloy nacelle hull
		cyl(nx, nz, -3.4, 2.6, 1.6, "pr_hs_silver", true)
		# Crimson Federation pennant band + dark Bussard collar
		cyl(nx, nz, -0.8, -0.2, 1.68, "hull_red", true)
		cyl(nx, nz, 2.4, 2.75, 1.66, "pr_hs_dark", true)
		# Glowing cyan warp plasma grille strips along both flanks of the nacelle
		at_xz(nx, nz, -2.0, yaw, 1.72, 3.6, 0.42, "neon_coil")
		# Rounded glowing red Bussard collector dome at the forward tip (y = 2.75 .. 4.1)
		var dome_steps := [
			[2.75, 3.10, 1.56],
			[3.10, 3.40, 1.40],
			[3.40, 3.65, 1.16],
			[3.65, 3.85, 0.86],
			[3.85, 4.02, 0.52],
		]
		for ds: Array in dome_steps:
			cyl(nx, nz, float(ds[0]), float(ds[1]), float(ds[2]), "neon_red", true)
		# Tapered dark-metal aft nacelle endcap (y = -4.6 .. -3.4)
		cone(nx, nz, -4.6, -3.4, 0.75, 1.55, "pr_hs_dark", 0.2, true)
		cyl(nx, nz, -4.8, -4.6, 0.55, "neon_coil", true)
