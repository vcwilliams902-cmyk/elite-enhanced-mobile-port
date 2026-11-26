extends SceneTree

## Builds "Promenade Bay" as a block design (res://data/blueprints/promenade_bay.2kbp) matching and expanding on the
## authored enclosed promenade (tools/build_promenade_interior_v2_blender.py): Starbase-1 warmth and value contrast
## (dark navy ceilings with warm glowing coffers, terrazzo floors, walnut trim, LCARS bands), full Starport Lounge
## (raised teal dais, booths, balcony stair, backlit bar), atrium reflecting pools & stepped skylight crown,
## 14 distinct walk-in shop interiors, concourse coffee kiosks & gate portals, tall glass Berth A-1 hall,
## rooftop garden & solar arrays, and the full 28.6 m Drydock Control Tower — all on the editable 0.1 m block grid.
## Plan angle a (degrees) runs from the hero pad (+Z) towards +X: a point is (r sin a, y, r cos a).
## Run: godot --headless --path . --script res://tools/make_promenade_design.gd

const C := 0.1
# Radii and heights from the authored build (metres)
const LOUNGE_R := 10.2
const DAIS_H := 0.3
const SHOP_IN := 17.0
const FRONT := 17.9
const SHOP_DEEP := 21.6
const GAL_FRONT := 19.6
const UP_DEEP := 22.0
const SHOP_OUT := 27.0
const GLASS_R := 37.0
const UP := 4.5          # gallery floor (authored 4.48)
const CEIL := 9.0
const SKY := 12.0        # outer atrium skylight
const HERO_TOP := 16.6   # Berth A-1 tall glass hall roof
const HERO := [-10.0, 10.0]
const WING := [57.0, 98.0]
const CORRIDORS := [[172.0, 188.0], [262.0, 278.0]]
const GROUND := [  # key, a0, a1, wall, accent, service
	["repair", 10, 36, "peach", "orange", "shipyard"], ["clinic", 36, 57, "cream_lt", "teal_lt", "info"],
	["outfitter", 98, 136, "sky", "navy", "shipyard"], ["records", 136, 172, "lilac", "plum_lt", "shop"],
	["mart", 188, 226, "mint", "green", "shop"], ["noodles", 226, 262, "salmon", "red", "bar"],
	["arcade", 278, 316, "plum", "coral", "info"], ["tailor", 316, 350, "peach", "burgundy", "shop"]]
const UPPER := [
	["authority", 10, 57, "cream_lt", "navy", "missions"], ["customs", 98, 136, "sky", "navy", "info"],
	["hostel", 136, 172, "lilac", "plum_lt", "info"], ["garden", 172, 262, "mint", "green", "info"],
	["cinema", 262, 316, "plum", "coral", "info"], ["hostel", 316, 350, "peach", "burgundy", "info"]]

## Printed screens on the concourse face of the shop ring, in four of the bays between the pilasters
const SCREENS := {27.0: "departures", 115.0: "menu", 205.0: "directory", 295.0: "departures"}

var g: BlockGrid
var failed := 0
var fail_kinds := {}


func _initialize() -> void:
	g = BlockGrid.new()
	g.cell_m = C
	g.grid_name = "Promenade Bay"
	var t0 := Time.get_ticks_msec()
	_build()
	print("promenade: %d pieces, %d failed, %d ms; lights %d, doors %d, seats %d, terminals %d, spawns %d" % [
		g.bricks.size(), failed, Time.get_ticks_msec() - t0, g.function_points("light").size(),
		g.function_points("door").size(), g.function_points("seat").size(), g.function_points("terminal").size(),
		g.function_points("spawn").size()])
	if failed > 0:
		print("failed by kind: ", fail_kinds)
	var ref := DesignLibrary.save(DesignLibrary.make(g, "Promenade Bay", "station"), "stock")
	print("saved ", ref)
	g.free()
	quit(0)


# ------------------------------------------------------------------ placement helpers

func _c(m: float) -> int:
	return roundi(m / C)


func _put(o: Vector3i, part: String, mat: String, rot: int, size: Vector3i, props: Dictionary = {}) -> int:
	var id := g.place_brick(o, part, mat, rot, 0, true, size, props)
	if id <= 0:
		failed += 1
		var kind := "%s/%s" % [part, mat]
		fail_kinds[kind] = int(fail_kinds.get(kind, 0)) + 1
		if OS.get_environment("PROM_VERBOSE") != "":
			push_warning("blocked: %s %s at %s size %s %s" % [part, mat, o, size, props])
	return id


## Axis-aligned box in metres.
func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, part: String, mat: String, props: Dictionary = {}) -> int:
	var o := Vector3i(_c(minf(x0, x1)), _c(minf(y0, y1)), _c(minf(z0, z1)))
	var s := Vector3i(maxi(1, _c(absf(x1 - x0))), maxi(1, _c(absf(y1 - y0))), maxi(1, _c(absf(z1 - z0))))
	return _put(o, part, mat, 0, s, props)


## A straight brick w x h x d metres, centred at plan radius r and angle a (degrees), bottom at y0, turned so its
## +Z front faces the centre (inward) or away from it. Free yaw; it still snaps to a cell origin.
func polar(r: float, a: float, y0: float, w: float, h: float, d: float, part: String, mat: String, inward: bool = true, props: Dictionary = {}) -> int:
	var yaw := fposmod(a + (180.0 if inward else 0.0), 360.0)
	var p := props.duplicate()
	p["yaw"] = yaw
	var size := Vector3i(maxi(1, _c(w)), maxi(1, _c(h)), maxi(1, _c(d)))
	var span := BlockKit.span_of(size, 0, 0, yaw)
	var cx := r * sin(deg_to_rad(a)) / C
	var cz := r * cos(deg_to_rad(a)) / C
	var o := Vector3i(roundi(cx - span.x * 0.5), _c(y0), roundi(cz - span.z * 0.5))
	return _put(o, part, mat, 0, size, p)


## A straight brick centred at plan point (x, z) metres, bottom at y0, turned by `yaw` degrees.
func at_xz(x: float, z: float, y0: float, yaw: float, w: float, h: float, d: float, part: String, mat: String, props: Dictionary = {}) -> int:
	var p := props.duplicate()
	p["yaw"] = fposmod(yaw, 360.0)
	var size := Vector3i(maxi(1, _c(w)), maxi(1, _c(h)), maxi(1, _c(d)))
	var span := BlockKit.span_of(size, 0, 0, float(p["yaw"]))
	return _put(Vector3i(roundi(x / C - span.x * 0.5), _c(y0), roundi(z / C - span.z * 0.5)), part, mat, 0, size, p)


## A radial wall from r0 to r1 at angle a, `t` thick.
func radial(a: float, r0: float, r1: float, y0: float, y1: float, t: float, mat: String) -> int:
	return polar((r0 + r1) * 0.5, a, y0, t, y1 - y0, r1 - r0, "brick_1x1", mat)


## A ring band r0..r1, y0..y1 between plan angles a0..a1 (degrees, a0 < a1, may pass 360), as curved-wall bricks.
func ring(r0: float, r1: float, y0: float, y1: float, a0: float, a1: float, mat: String) -> void:
	var R := _c(r1)
	var thick := maxi(1, _c(r1 - r0))
	var lo := a0
	while lo < a1 - 0.01:
		var q := floori(fposmod(lo + 0.0001, 360.0) / 90.0)
		var into := fposmod(lo, 360.0) - q * 90.0
		var hi := minf(a1, lo + (90.0 - into))
		var into_hi := into + (hi - lo)
		var ox := 0 if q == 0 or q == 1 else -R
		var oz := 0 if q == 0 or q == 3 else -R
		_put(Vector3i(ox, _c(y0), oz), "arc_wall", mat, q, Vector3i(R, maxi(1, _c(y1 - y0)), R),
			{"thick": thick, "from": clampf(90.0 - into_hi, 0.0, 90.0), "to": clampf(90.0 - into, 0.0, 90.0)})
		lo = hi


func full_ring(r0: float, r1: float, y0: float, y1: float, mat: String) -> void:
	ring(r0, r1, y0, y1, 0.0, 360.0, mat)


func pr(n: String) -> String:
	return "pr_" + n


## Places a prop module centred at (r, a), turned to face the centre (or `yaw` given).
func prop(id: String, r: float, a: float, y0: float = 0.0, yaw: float = -1.0) -> int:
	var part := BlockKit.get_part(id)
	var y := fposmod(a + 180.0, 360.0) if yaw < 0.0 else yaw
	var span := BlockKit.span_of(BlockKit.part_cells(part, C), 0, 0, y)
	var cx := r * sin(deg_to_rad(a)) / C
	var cz := r * cos(deg_to_rad(a)) / C
	var o := Vector3i(roundi(cx - span.x * 0.5), _c(y0), roundi(cz - span.z * 0.5))
	return _put(o, id, "", 0, Vector3i.ZERO, {"yaw": y})


# ------------------------------------------------------------------ the build

func _build() -> void:
	_floor()
	_lounge()
	_atrium()
	_shop_ring()
	_concourse()
	_hero_hall()
	_tower()
	polar(34.0, 180.0, 0.0, 0.1, 0.1, 0.1, "spawn", "glow_blue", true, {"who": "player"})
	for a: float in [75.0, 165.0, 255.0, 345.0]:
		polar(14.8, a, 0.0, 0.1, 0.1, 0.1, "spawn", "glow_blue", true, {"who": "npc"})
		polar(29.0, a + 15.0, 0.0, 0.1, 0.1, 0.1, "spawn", "glow_blue", true, {"who": "npc"})


## Warm terrazzo floor with Hiroshi Nagai pastel inlay rings over a graphite sub-slab.
func _floor() -> void:
	full_ring(0.0, GLASS_R + 0.5, -0.4, -0.1, pr("graphite"))
	for band: Array in [
			[0.0, LOUNGE_R, "lounge_floor"],
			[LOUNGE_R, 11.3, "terrazzo"], [11.3, 11.5, "salmon"], [11.5, 16.1, "terrazzo"],
			[16.1, 16.3, "mint"], [16.3, SHOP_IN, "terrazzo"],
			[SHOP_IN, SHOP_OUT, "terrazzo"],
			[SHOP_OUT, 29.8, "terrazzo"], [29.8, 30.0, "mint"], [30.0, 33.0, "terrazzo"],
			[33.0, 33.2, "salmon"], [33.2, GLASS_R + 0.5, "terrazzo"]]:
		full_ring(band[0], band[1], -0.1, 0.0, pr(band[2]))


## Starport Lounge: raised glowing teal dais, warm backlit walnut bar with bottle shelves, red banquette booths,
## open walnut stair up to the dark-navy coffered balcony with inner & outer glass railings and lounge seating.
func _lounge() -> void:
	# Raised circular teal dais (0.0 .. 0.3) with navy rim, glowing cyan rings, and 4 smooth walk-up entry ramps
	full_ring(0.0, 4.9, 0.0, DAIS_H, pr("lounge_floor"))
	full_ring(4.9, 5.0, 0.0, DAIS_H - 0.1, pr("lounge_floor"))
	full_ring(4.9, 5.0, DAIS_H - 0.1, DAIS_H, "neon_cyan")
	full_ring(5.0, 6.9, 0.0, DAIS_H, pr("lounge_floor"))
	full_ring(6.9, 7.0, 0.0, DAIS_H - 0.1, pr("lounge_floor"))
	full_ring(6.9, 7.0, DAIS_H - 0.1, DAIS_H, "neon_cyan")
	full_ring(7.0, LOUNGE_R - 0.1, 0.0, DAIS_H, pr("lounge_floor"))
	full_ring(LOUNGE_R - 0.1, LOUNGE_R, 0.0, DAIS_H - 0.1, pr("navy"))
	full_ring(LOUNGE_R - 0.1, LOUNGE_R, DAIS_H - 0.1, DAIS_H, "neon_cyan")
	for a: float in [0.0, 90.0, 180.0, 270.0]:
		polar(LOUNGE_R + 0.4, a, 0.0, 2.4, DAIS_H, 0.6, "slope_1x1", pr("navy"), true)

	# Central light column: dark walnut back-bar base, 3 glowing bottle shelves, navy LCARS collar, cream upper drum
	box(-2.4, 2.4, DAIS_H, 3.4, -2.4, 2.4, "pillar_1x2", pr("walnut_dk"))
	var bottle_cols := ["teal_lt", "green", "burgundy", "brass", "sky", "sun"]
	for si in 3:
		var sy := DAIS_H + 0.9 + 0.6 * float(si)
		full_ring(2.4, 2.9, sy, sy + 0.1, pr("walnut"))
		full_ring(2.4, 2.8, sy - 0.1, sy, "neon_amber")
		for bi in 12:
			var ba := 30.0 * float(bi) + float(si) * 12.0
			polar(2.65, ba, sy + 0.1, 0.1, 0.3, 0.1, "brick_1x1", pr(bottle_cols[(bi + si * 2) % bottle_cols.size()]))
	box(-2.5, 2.5, 3.4, 3.8, -2.5, 2.5, "pillar_1x2", pr("navy"))
	for k in 4:
		polar(2.65, 90.0 * float(k) + 45.0, 3.5, 1.4, 0.2, 0.1, "print_panel", pr("black"), false,
			{"sheet": "screen", "cell": "bandA" if k % 2 == 0 else "bandC"})
	box(-2.3, 2.3, 3.8, SKY + 2.4, -2.3, 2.3, "pillar_1x2", pr("cream"))
	for y: float in [4.6, 7.2, 10.2]:
		full_ring(2.3, 2.4, y, y + 0.1, "neon_pink")
	for a: float in [45.0, 135.0, 225.0, 315.0]:
		polar(2.5, a, 5.2, 1.4, 0.8, 0.1, "print_panel", pr("black"), false,
			{"sheet": "screen", "cell": "departures" if a < 180.0 else "menu"})
	for a: float in [0.0, 90.0, 180.0, 270.0]:
		polar(2.5, a, 7.6, 3.2, 0.4, 0.1, "print_panel", pr("black"), false, {"sheet": "screen", "cell": "sign_lounge"})

	# Bar: navy kick, cream/burgundy front, rich wood-grained walnut top, pink lip & cyan kick glow; staff gap 80..100
	ring(4.6, 5.1, DAIS_H, DAIS_H + 0.2, 100.0, 440.0, pr("navy"))
	ring(5.1, 5.2, DAIS_H, DAIS_H + 0.1, 100.0, 440.0, "neon_cyan")
	ring(4.6, 5.2, DAIS_H + 0.2, DAIS_H + 1.0, 100.0, 440.0, pr("burgundy"))
	ring(5.2, 5.3, DAIS_H + 0.9, DAIS_H + 1.0, 100.0, 440.0, "neon_pink")
	ring(4.4, 5.4, DAIS_H + 1.0, DAIS_H + 1.1, 100.0, 440.0, pr("walnut"))
	for a: float in [0.0, 180.0]:
		polar(4.95, a, DAIS_H + 1.1, 0.5, 0.25, 0.3, "terminal", pr("graphite"), false, {"service": "bar"})
	for i in 11:
		var a := 110.0 + 30.0 * i
		prop("prop_stool", 6.0, a, DAIS_H)

	# Red banquette booths & walnut game tables tucked between columns in bays 45, 135, 315 (clear of Mahjong @ 180 & stair @ 225)
	for bay: float in [45.0, 135.0, 315.0]:
		ring(8.5, 9.2, DAIS_H, DAIS_H + 0.4, bay - 13.0, bay + 13.0, pr("burgundy"))
		ring(9.1, 9.4, DAIS_H + 0.4, DAIS_H + 1.0, bay - 13.0, bay + 13.0, pr("burgundy"))
		polar(7.8, bay, DAIS_H, 0.3, 0.6, 0.3, "brick_1x1", pr("navy"))
		polar(7.8, bay, DAIS_H + 0.6, 1.4, 0.1, 0.8, "brick_1x1", pr("walnut"))

	# Balcony (UP - 0.3 .. UP) with dark-navy coffered underside, radial warm lights, inner & outer glass rails; gap 206..244 for stair
	var b0 := 244.0
	var b1 := 566.0
	ring(6.6, LOUNGE_R, UP - 0.3, UP - 0.1, b0, b1, pr("navy"))
	ring(6.6, LOUNGE_R, UP - 0.1, UP, b0, b1, pr("lounge_floor"))
	ring(6.5, 6.6, UP - 0.6, UP, b0, b1, pr("navy"))
	ring(6.4, 6.5, UP - 0.5, UP - 0.4, b0, b1, "neon_pink")
	ring(6.6, 6.7, UP, UP + 1.0, b0, b1, "pr_glass")
	ring(6.6, 6.8, UP + 1.0, UP + 1.1, b0, b1, pr("walnut"))
	# Outer balcony rim & glass railing (open at stair 206..244 and the two bridges 114..126, 294..306)
	ring(LOUNGE_R, LOUNGE_R + 0.1, UP - 0.5, UP, b0, b1, pr("navy"))
	for seg: Array in [[244.0, 294.0], [306.0, 474.0], [486.0, 566.0]]:
		ring(LOUNGE_R - 0.1, LOUNGE_R, UP, UP + 1.0, seg[0], seg[1], "pr_glass")
		ring(LOUNGE_R - 0.2, LOUNGE_R, UP + 1.0, UP + 1.1, seg[0], seg[1], pr("walnut"))
	# Radial warm glowing ceiling coffers under the dark navy balcony soffit
	for i in 12:
		var la := 15.0 + 30.0 * float(i)
		if la > 202.0 and la < 248.0:
			continue
		polar(8.4, la, UP - 0.4, 1.0, 0.1, 2.6, "brick_1x1", "pr_ceiling_light")
	for a: float in [45.0, 135.0, 270.0, 330.0]:
		polar(8.2, a, UP - 0.5, 0.8, 0.1, 0.8, "light_panel", "pr_ceiling_light", true, {"color": "warm", "energy": "normal"})

	# Lounge stair climbing from the dais up into the balcony gap (206..244, centre 225)
	var syaw := fposmod(225.0 - 90.0, 360.0)
	var sar := deg_to_rad(225.0)
	var srx := sin(sar)
	var srz := cos(sar)
	at_xz(8.2 * srx, 8.2 * srz, DAIS_H, syaw, 1.5, UP - DAIS_H, 5.0, "stairs_1x1", pr("walnut"))
	for side: float in [-0.85, 0.85]:
		at_xz((8.2 + side) * srx, (8.2 + side) * srz, DAIS_H, syaw, 0.1, UP - DAIS_H + 0.2, 5.0, "slope_1x1", pr("navy"))

	# 8 tall navy columns (with cyan vertical strips & cream capitals) rising from dais to skylight
	for i in 8:
		var ca := 22.5 + 45.0 * i
		polar(9.7, ca, DAIS_H, 0.5, UP - 0.3 - DAIS_H, 0.5, "pillar_1x2", pr("navy"))
		polar(9.2, ca, DAIS_H + 0.4, 0.1, 2.4, 0.1, "brick_1x1", "neon_cyan")
		if ca < 205.0 or ca > 245.0:
			polar(9.7, ca, UP, 0.5, SKY - 0.7 - UP, 0.5, "pillar_1x2", pr("navy"))
			polar(9.7, ca, SKY - 0.7, 0.8, 0.3, 0.8, "brick_1x1", pr("cream"))
	for a: float in [30.0, 90.0, 150.0, 270.0, 330.0]:
		prop("prop_lounge_chair", 8.3, a, UP)


## Atrium: stepped conical skylight crown, reflecting pools with palms, cafe sets, stepped walnut stairs & upper bridges.
func _atrium() -> void:
	# Outer skylight ring + stepped conical inner canopy + glowing warm/pink crown cap
	ring(LOUNGE_R, SHOP_IN, SKY, SKY + 0.1, 0.0, 360.0, "pr_glass")
	full_ring(SHOP_IN - 0.2, SHOP_IN, SKY - 0.4, SKY, pr("navy"))
	full_ring(LOUNGE_R - 0.2, LOUNGE_R, SKY - 0.4, SKY, pr("navy"))
	full_ring(LOUNGE_R - 0.1, LOUNGE_R, SKY + 0.1, SKY + 1.3, "pr_glass")
	ring(5.0, LOUNGE_R, SKY + 1.3, SKY + 1.4, 0.0, 360.0, "pr_glass")
	full_ring(5.0, 5.2, SKY + 1.0, SKY + 1.3, pr("navy"))
	full_ring(5.0, 5.1, SKY + 1.4, SKY + 2.3, "pr_glass")
	full_ring(2.3, 5.2, SKY + 2.4, SKY + 2.8, pr("cream"))
	full_ring(2.3, 5.0, SKY + 2.3, SKY + 2.4, "pr_ceiling_light")
	full_ring(5.0, 5.2, SKY + 2.3, SKY + 2.4, "neon_pink")
	for i in 8:
		var ra := 22.5 + 45.0 * i
		radial(ra, LOUNGE_R + 0.1, SHOP_IN - 0.3, SKY - 0.4, SKY - 0.1, 0.2, pr("navy"))
		radial(ra, 5.3, LOUNGE_R - 0.2, SKY + 1.0, SKY + 1.3, 0.2, pr("navy"))
	# Clerestory over the shop ring roof (skipping the tall Berth A-1 hall -10..10)
	ring(SHOP_IN, SHOP_IN + 0.2, CEIL + 0.4, SKY, HERO[1], 360.0 + HERO[0], pr("cream_lt"))
	ring(SHOP_IN - 0.1, SHOP_IN, CEIL + 0.9, CEIL + 1.0, HERO[1], 360.0 + HERO[0], "neon_pink")

	# Two shimmering reflecting pools (135 & 315) framed by cream curbs & walnut coping
	for pa: float in [135.0, 315.0]:
		ring(12.2, 12.4, 0.0, 0.4, pa - 8.5, pa + 8.5, pr("cream_lt"))
		ring(14.8, 15.0, 0.0, 0.4, pa - 8.5, pa + 8.5, pr("cream_lt"))
		ring(12.4, 14.8, 0.0, 0.3, pa - 8.0, pa + 8.0, pr("pool"))
		ring(12.2, 12.5, 0.4, 0.5, pa - 8.5, pa + 8.5, pr("walnut"))
		ring(14.7, 15.0, 0.4, 0.5, pa - 8.5, pa + 8.5, pr("walnut"))

	for a: float in [100.0, 154.0, 280.0, 334.0]:
		prop("prop_palm_planter", 13.6, a)
	for a: float in [45.0, 135.0, 225.0, 315.0]:
		polar(12.2, a, SKY - 0.6, 1.0, 0.1, 1.0, "light_panel", "pr_ceiling_light", true, {"color": "warm", "energy": "normal"})
	for a: float in [12.0, 168.0, 192.0, 348.0]:
		prop("prop_cafe_set", 12.4, a)

	# Stepped walnut gallery stairs (40 and 220 deg) with navy side stringers & flush curved top landings
	for a: float in [40.0, 220.0]:
		var yaw := fposmod(a - 90.0, 360.0)
		var ar := deg_to_rad(a)
		var rx := sin(ar)
		var rz := cos(ar)
		at_xz(15.3 * rx, 15.3 * rz, 0.0, yaw, 1.9, UP, 7.2, "stairs_1x1", pr("walnut"))
		for side: float in [-1.05, 1.05]:
			var sr := 15.3 + side
			at_xz(sr * rx, sr * rz, 0.0, yaw, 0.1, UP + 0.2, 7.2, "slope_1x1", pr("navy"))
		ring(14.5, SHOP_IN, UP - 0.3, UP - 0.1, a + 15.0, a + 24.0, pr("navy"))
		ring(14.5, SHOP_IN, UP - 0.1, UP, a + 15.0, a + 24.0, pr("terrazzo"))
		ring(14.5, 14.6, UP, UP + 1.0, a + 15.0, a + 24.0, "pr_glass")
		ring(14.5, 14.7, UP + 1.0, UP + 1.1, a + 15.0, a + 24.0, pr("walnut"))
		radial(a + 24.0, 14.7, SHOP_IN - 0.1, UP, UP + 1.0, 0.1, "pr_glass")

	# Two upper bridges joining the lounge balcony (LOUNGE_R) to the shop gallery (SHOP_IN) at 120 and 300 degrees
	for a: float in [120.0, 300.0]:
		var ar := deg_to_rad(a)
		var rx := sin(ar)
		var rz := cos(ar)
		var tx := cos(ar)
		var tz := -sin(ar)
		polar(13.6, a, UP - 0.3, 2.2, 0.2, 6.4, "brick_1x1", pr("navy"))
		polar(13.6, a, UP - 0.1, 2.2, 0.1, 6.4, "brick_1x1", pr("terrazzo"))
		for side: float in [-1.05, 1.05]:
			var bx := 13.6 * rx + side * tx
			var bz := 13.6 * rz + side * tz
			at_xz(bx, bz, UP, fposmod(a + 180.0, 360.0), 0.1, 1.0, 6.2, "brick_1x1", "pr_glass")
			at_xz(bx, bz, UP + 1.0, fposmod(a + 180.0, 360.0), 0.15, 0.1, 6.2, "brick_1x1", pr("walnut"))


## Two-level shop ring: dark navy ceilings with warm light coffers, terrazzo walkways, 14 distinct shop interiors,
## TNG-dressed corridors with baseboards & LCARS bands, plus rooftop garden & solar panel arrays.
func _shop_ring() -> void:
	# Gallery slab (10..350; -10..10 is the Berth A-1 boarding platform in _hero_hall): navy underside + warm terrazzo top
	ring(SHOP_IN, SHOP_OUT, UP - 0.3, UP - 0.1, HERO[1], 360.0 + HERO[0], pr("navy"))
	ring(SHOP_IN, SHOP_OUT, UP - 0.1, UP, HERO[1], 360.0 + HERO[0], pr("terrazzo"))
	# Shop ring roof (10..350): dark navy ceiling underside, terrazzo_dk deck, cream parapet + cyan stripe
	ring(SHOP_IN, SHOP_OUT + 0.2, CEIL, CEIL + 0.1, HERO[1], 360.0 + HERO[0], pr("navy"))
	ring(SHOP_IN, SHOP_OUT + 0.2, CEIL + 0.1, CEIL + 0.4, HERO[1], 360.0 + HERO[0], pr("terrazzo_dk"))
	ring(SHOP_OUT, SHOP_OUT + 0.2, CEIL + 0.4, CEIL + 0.9, HERO[1], 360.0 + HERO[0], pr("cream"))
	ring(SHOP_OUT + 0.2, SHOP_OUT + 0.3, CEIL + 0.4, CEIL + 0.5, HERO[1], 360.0 + HERO[0], "neon_cyan")
	# Rooftop garden strip & solar arrays (visible from the drum & aerial views!)
	ring(SHOP_IN + 0.3, SHOP_IN + 1.7, CEIL + 0.4, CEIL + 0.8, HERO[1] + 1.0, 360.0 + HERO[0] - 1.0, pr("leaf"))
	var sa := 16.0
	var sidx := 0
	while sa < 345.0:
		sidx += 1
		if absf(sa - 24.0) > 10.0 and sidx % 3 != 0:
			polar(23.4, sa, CEIL + 0.4, 0.3, 0.3, 0.3, "brick_1x1", pr("steel"))
			polar(23.4, sa, CEIL + 0.7, 2.0, 0.1, 3.2, "brick_1x1", pr("solar"))
		sa += 6.0

	# Gallery fascia & cyan accent strip all the way around
	full_ring(SHOP_IN, SHOP_IN + 0.1, UP - 0.6, UP - 0.3, pr("navy"))
	full_ring(SHOP_IN - 0.1, SHOP_IN, UP - 0.5, UP - 0.4, "neon_cyan")
	# Gallery railing with gaps for stair landings (55..64, 235..244) and lounge bridges (115..125, 295..305)
	for seg: Array in [[64.0, 115.0], [125.0, 235.0], [244.0, 295.0], [305.0, 415.0]]:
		ring(SHOP_IN, SHOP_IN + 0.1, UP, UP + 1.0, seg[0], seg[1], "pr_glass")
		ring(SHOP_IN + 0.1, SHOP_IN + 0.3, UP + 1.0, UP + 1.1, seg[0], seg[1], pr("walnut"))

	# Warm ceiling light panels set under the dark navy ceilings along both walkways
	for i in 24:
		var a := 7.5 + 15.0 * i
		if a > 10.0 and a < 350.0:
			polar(17.5, a, UP - 0.4, 1.4, 0.1, 0.7, "brick_1x1", "pr_ceiling_light")
			polar(18.6, a, CEIL - 0.1, 1.6, 0.1, 1.0, "brick_1x1", "pr_ceiling_light")
	# Hanging vines & planter troughs along the gallery edge (skipping stairs & bridges)
	for i in 24:
		var va := 7.5 + 15.0 * i
		if (va > 20.0 and va < 66.0) or (va > 200.0 and va < 246.0) or absf(va - 120.0) < 8.0 or absf(va - 300.0) < 8.0:
			continue
		prop("prop_vines", 16.9, va, UP - 0.6 - 1.35)

	# Full-height navy structural columns with cyan strips at every shop & corridor boundary (gives cozy bay rhythm & seals seams)
	var all_edges: Array[float] = [10.0, 36.0, 57.0, 98.0, 136.0, 172.0, 188.0, 226.0, 262.0, 278.0, 316.0, 350.0]
	for ea: float in all_edges:
		polar(SHOP_IN + 0.45, ea, 0.0, 0.35, UP - 0.5, 0.35, "brick_1x1", pr("navy"))
		polar(SHOP_IN + 0.1, ea, 0.6, 0.1, 2.2, 0.1, "brick_1x1", "neon_cyan")
		polar(SHOP_IN + 0.75, ea, UP, 0.35, CEIL - 0.1 - UP, 0.35, "brick_1x1", pr("navy"))
		polar(SHOP_IN + 0.4, ea, UP + 1.3, 0.1, 2.2, 0.1, "brick_1x1", "neon_cyan")
	# Eye-level greenery & benches along the atrium & upper gallery walkways
	for pa: float in [168.0, 192.0, 258.0, 282.0]:
		prop("prop_potted_plant", SHOP_IN - 0.5, pa, 0.0)
	for ga: float in [15.0, 42.0, 108.0, 152.0, 185.0, 215.0, 265.0, 330.0]:
		prop("prop_potted_plant", SHOP_IN + 0.9, ga, UP)
	for ba: float in [75.0, 110.0, 255.0, 295.0]:
		polar(15.6, ba, 0.0, 2.2, 0.4, 0.5, "brick_1x1", pr("navy"))
		polar(15.6, ba, 0.4, 2.4, 0.1, 0.6, "brick_1x1", pr("walnut"))
	# Freestanding glowing info totems at east/west atrium junctions & upper gallery
	for ta: float in [90.0, 270.0]:
		polar(14.0, ta, 0.0, 0.8, 2.2, 0.3, "brick_1x1", pr("navy"))
		polar(13.8, ta, 1.1, 0.7, 0.9, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "directory"})

	for s: Array in GROUND:
		_unit(s, 0.0, FRONT, SHOP_DEEP, UP - 0.3, true)
	for s: Array in UPPER:
		_unit(s, UP, GAL_FRONT, UP_DEEP, CEIL, false)

	# Party walls (0.4 m thick, sealed tightly between front and back walls without overlapping the rings)
	var edges := [HERO[1], WING[0], WING[1], CORRIDORS[0][0], CORRIDORS[0][1], CORRIDORS[1][0], CORRIDORS[1][1], 360.0 + HERO[0]]
	for floor_info: Array in [[GROUND, 0.0, FRONT, SHOP_DEEP, UP - 0.3], [UPPER, UP, GAL_FRONT, UP_DEEP, CEIL]]:
		var done := {}
		for s: Array in floor_info[0]:
			for wa: float in [float(s[1]), float(s[2])]:
				var k := fposmod(wa, 360.0)
				if done.has(k) or (floor_info[0] == GROUND and edges.any(func(e: float) -> bool: return is_equal_approx(fposmod(e, 360.0), k))):
					continue
				done[k] = true
				radial(wa, float(floor_info[2]) + 0.35, float(floor_info[3]) - 0.1, float(floor_info[1]), float(floor_info[4]), 0.3, pr(s[3]))

	# Solid back-of-house between the shops and outer wall: sealed to corridor edges on ground, continuous over corridors on upper floor
	for seg: Array in [[HERO[1], WING[0]], [WING[1], CORRIDORS[0][0]], [CORRIDORS[0][1], CORRIDORS[1][0]], [CORRIDORS[1][1], 360.0 + HERO[0]]]:
		ring(SHOP_DEEP + 0.3, SHOP_OUT, 0.0, UP - 0.3, seg[0] + 0.85, seg[1] - 0.85, pr("cream"))
	for seg: Array in [[HERO[1], WING[0]], [WING[1], 360.0 + HERO[0]]]:
		ring(UP_DEEP + 0.3, SHOP_OUT, UP, CEIL, seg[0] + 0.85, seg[1] - 0.85, pr("cream"))

	# Corridors & wing walls: warm cream, navy baseboards + kick lights, teal panels, LCARS bands, warm coves, dark navy ceiling + bright lights
	for c: Array in [HERO, WING, CORRIDORS[0], CORRIDORS[1]]:
		for k in 2:
			var a: float = c[k]
			var into := 1.0 if k == 0 else -1.0
			radial(a, FRONT + 0.3, SHOP_OUT, 0.0, UP - 0.3, 0.3, pr("cream"))
			var t := Vector2(cos(deg_to_rad(a)), -sin(deg_to_rad(a))) * into
			var face_yaw := rad_to_deg(atan2(t.x, t.y))
			for rr: float in [FRONT + 0.6, 22.4, SHOP_OUT - 0.3]:
				var p := Vector2(rr * sin(deg_to_rad(a)), rr * cos(deg_to_rad(a))) + t * 0.5
				at_xz(p.x, p.y, 0.0, face_yaw, 0.5, UP - 0.3, 0.3, "brick_1x1", pr("navy"))
			for seg_r: Array in [[20.5, 2.6], [24.6, 2.6]]:
				var pm := Vector2(float(seg_r[0]) * sin(deg_to_rad(a)), float(seg_r[0]) * cos(deg_to_rad(a))) + t * 0.5
				var L := float(seg_r[1])
				# Navy baseboard + warm kick light
				at_xz(pm.x, pm.y, 0.0, face_yaw + 90.0, 0.15, 0.3, L, "brick_1x1", pr("navy"))
				at_xz(pm.x, pm.y, 0.3, face_yaw + 90.0, 0.1, 0.1, L - 0.2, "brick_1x1", "neon_warm")
				# Padded teal panel
				at_xz(pm.x, pm.y, 0.6, face_yaw + 90.0, 0.1, 1.5, L - 0.2, "brick_1x1", pr("teal"))
				# LCARS band strip (printed face turned into the corridor) & warm cove overhead
				at_xz(pm.x, pm.y, 2.3, face_yaw, L - 0.4, 0.2, 0.1, "print_panel", pr("black"),
					{"sheet": "screen", "cell": "bandC" if k == 0 else "bandA"})
				at_xz(pm.x, pm.y, 3.5, face_yaw + 90.0, 0.1, 0.1, L - 0.2, "brick_1x1", "neon_warm")
		var ma := (float(c[0]) + float(c[1])) * 0.5
		if c != HERO:
			for rr: float in [19.8, 22.8, 25.6]:
				polar(rr, ma, UP - 0.4, 2.8, 0.1, 1.0, "brick_1x1", "pr_ceiling_light")

	# Exit names over the corridors (facing the atrium) + grand PROMENADE BAY banner over south entrance
	for e: Array in [[0.0, "sign_berth0", 4.0, 0.5], [77.5, "sign_transit", 4.0, 0.5], [180.0, "promenade", 4.0, 0.8], [270.0, "directory", 2.4, 1.2]]:
		polar(17.75, e[0], UP - 0.7 - float(e[3]), e[2], e[3], 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": e[1]})
	polar(SHOP_IN - 0.35, 180.0, UP + 1.8, 4.8, 1.0, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "promenade"})


## One shop unit between angles a0..a1, floor y0, front at radius `front`, back at `deep`, ceiling at `top`.
func _unit(s: Array, y0: float, front: float, deep: float, top: float, ground: bool) -> void:
	var key: String = s[0]
	var a0 := float(s[1])
	var a1 := float(s[2])
	var wall := pr(s[3])
	var accent := pr(s[4])
	var mid := (a0 + a1) * 0.5
	var door_half := rad_to_deg(1.1 / front)
	var head := y0 + 3.0
	var ceil_y := top
	# Baseboard & header bands, glass either side of the door, sliding door, mullions (tightly sealed to party walls)
	ring(front, front + 0.2, y0, y0 + 0.3, a0 + 0.25, mid - door_half, pr("navy"))
	ring(front, front + 0.2, y0, y0 + 0.3, mid + door_half, a1 - 0.25, pr("navy"))
	ring(front, front + 0.2, head, ceil_y, a0 + 0.25, a1 - 0.25, wall)
	ring(front - 0.1, front, head + 0.2, head + 0.3, a0 + 0.25, a1 - 0.25, "neon_cyan" if accent == "pr_navy" else accent)
	ring(front + 0.05, front + 0.15, y0 + 0.3, head, a0 + 0.35, mid - door_half, "pr_glass")
	ring(front + 0.05, front + 0.15, y0 + 0.3, head, mid + door_half, a1 - 0.35, "pr_glass")
	polar(front + 0.1, mid, y0, 2.0, 2.6, 0.1, "door", "pr_glass")
	polar(front + 0.1, mid, y0 + 2.6, 2.0, 0.4, 0.1, "brick_1x1", pr("navy"))
	var step := rad_to_deg(2.4 / front)
	var a := a0 + 0.7
	while a < a1 - 0.6:
		if absf(a - mid) > door_half + 0.8:
			polar(front - 0.17, a, y0 + 0.3, 0.12, head - y0 - 0.3, 0.12, "brick_1x1", pr("navy"))
		a += step
	for side: float in [mid - door_half - 0.3, mid + door_half + 0.3]:
		polar(front - 0.17, side, y0 + 0.3, 0.14, head - y0 - 0.3, 0.14, "brick_1x1", pr("navy"))
	# Printed LCARS shop sign on the header
	var sign_w := minf(4.0, deg_to_rad(a1 - a0) * front * 0.7)
	polar(front - 0.25, mid, head + 0.45, sign_w, maxf(0.2, sign_w / 8.0), 0.1, "print_panel", pr("black"), true,
		{"sheet": "screen", "cell": "sign_" + key})
	# Back wall with navy baseboard (sealed right up to ceil_y and party walls)
	ring(deep, deep + 0.2, y0, y0 + 0.3, a0 + 0.35, a1 - 0.35, pr("navy"))
	ring(deep, deep + 0.2, y0 + 0.3, ceil_y, a0 + 0.35, a1 - 0.35, wall)
	# Unique shop interior & terminal + warm shop light
	_dress_shop(key, a0, a1, y0, front, deep, accent, String(s[5]))
	polar((front + deep) * 0.5, mid, ceil_y - 0.15, 1.2, 0.1, 1.0, "light_panel", "pr_ceiling_light", true,
		{"color": "warm", "energy": "normal"})


## Distinct, readable walk-in interior for each of the 14 shops (seen clearly through the storefront glass!).
func _dress_shop(key: String, a0: float, a1: float, y0: float, front: float, deep: float, accent: String, service: String) -> void:
	var mid := (a0 + a1) * 0.5
	var ca := mid + (a1 - a0) * 0.18
	var cr := (front + deep) * 0.5 - 0.2
	var back_r := deep - 0.25
	# Counter + working terminal in every shop (keeps all 14 shop terminals + 2 bar = 16 terminals)
	polar(cr, ca, y0, 1.6, 1.0, 0.6, "brick_1x1", accent)
	polar(cr, ca, y0 + 1.0, 1.8, 0.1, 0.7, "brick_1x1", pr("walnut"))
	polar(cr, ca, y0 + 1.1, 0.5, 0.3, 0.3, "terminal", pr("graphite"), true, {"service": service})

	match key:
		"repair":
			# Tool boards, hazard stripes, cargo crates, steel workbench with comms monitor
			for k in 2:
				var sa := lerpf(a0, a1, 0.26 + 0.48 * float(k))
				polar(back_r, sa, y0 + 1.3, 1.6, 0.8, 0.1, "print_panel", pr("black"), true, {"sheet": "detail", "cell": "board"})
				polar(back_r, sa, y0 + 0.4, 1.8, 0.3, 0.1, "print_panel", pr("black"), true, {"sheet": "detail", "cell": "hazard"})
			var la := lerpf(a0, a1, 0.22)
			polar(cr + 0.4, la, y0, 1.0, 0.8, 0.8, "brick_1x1", pr("tan"))
			polar(cr + 0.4, la, y0 + 0.8, 0.8, 0.6, 0.6, "brick_1x1", pr("orange"))
			polar(cr + 0.1, lerpf(a0, a1, 0.44), y0, 1.5, 1.0, 0.7, "brick_1x1", pr("steel"))
			polar(cr + 0.1, lerpf(a0, a1, 0.44), y0 + 1.0, 1.0, 0.5, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "comms"})
		"clinic":
			# Med beds with crisp sheets + first-aid & bio monitor displays
			for k in 2:
				var sa := lerpf(a0, a1, 0.28 + 0.44 * float(k))
				polar(back_r, sa, y0 + 1.5, 0.7, 0.7, 0.1, "print_panel", pr("black"), true, {"sheet": "detail", "cell": "aid"})
				polar(back_r, sa + 3.5, y0 + 1.5, 0.8, 0.7, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "bio"})
			var ba := lerpf(a0, a1, 0.28)
			polar(cr + 0.4, ba, y0, 1.8, 0.5, 0.9, "brick_1x1", pr("white"))
			polar(cr + 0.4, ba, y0 + 0.5, 1.7, 0.2, 0.8, "brick_1x1", pr("sheet"))
		"outfitter":
			# Iconic EVA suit panels on back wall & white EVA helmets on navy display pedestals
			for k in 3:
				var sa := lerpf(a0, a1, 0.20 + 0.30 * float(k))
				polar(back_r, sa, y0 + 0.5, 0.9, 1.9, 0.1, "print_panel", pr("black"), true, {"sheet": "detail", "cell": "suit"})
				if absf(sa - ca) > 4.5:
					polar(cr + 0.1, sa, y0, 0.9, 1.0, 0.9, "brick_1x1", pr("navy"))
					polar(cr + 0.1, sa, y0 + 1.0, 0.5, 0.5, 0.5, "pillar_1x2", pr("white"))
		"records":
			# Walnut vinyl bins packed with colorful sleeves + music posters/murals
			for k in 2:
				var sa := lerpf(a0, a1, 0.28 + 0.44 * float(k))
				polar(back_r, sa, y0 + 1.4, 1.0, 0.8, 0.1, "print_panel", pr("black"), true,
					{"sheet": "detail", "cell": "photo" if k == 0 else "mural"})
			var ra := lerpf(a0, a1, 0.28)
			polar(cr + 0.2, ra, y0, 2.2, 0.9, 0.9, "brick_1x1", pr("walnut"))
			for j in 5:
				var col: String = ["salmon", "sky", "sun", "lilac", "mint"][j]
				polar(cr + 0.2, ra - 3.0 + float(j) * 1.5, y0 + 0.9, 0.2, 0.3, 0.7, "brick_1x1", pr(col))
		"mart":
			# Stocked Cosmo Mart aisles
			for k in 3:
				var sa := lerpf(a0, a1, 0.20 + 0.30 * float(k))
				prop("prop_shop_shelf", deep - 0.4, sa, y0)
			polar(cr, ca, y0 + 1.4, 0.6, 0.3, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "keysB"})
		"noodles":
			# Noodle Bar 88: galley menu board, red lanterns, steel prep counter, stools
			polar(back_r, mid, y0 + 1.5, 2.2, 1.1, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "galley"})
			polar(deep - 0.7, mid - 5.0, y0, 2.6, 1.0, 0.6, "brick_1x1", pr("steel"))
			for s_off: float in [-7.0, 7.0]:
				polar(cr, mid + s_off, y0 + 2.3, 0.4, 0.5, 0.4, "pillar_1x2", pr("red"))
				polar(cr, mid + s_off, y0 + 2.2, 0.3, 0.1, 0.3, "brick_1x1", "neon_amber")
			for k in 3:
				prop("prop_stool", front + 0.9, lerpf(a0, a1, 0.22 + 0.16 * float(k)), y0)
		"arcade":
			# Starlight Arcade: colorful cabinets with glowing screens & pink marquees + back mural
			polar(back_r, mid, y0 + 1.1, 1.6, 1.5, 0.1, "print_panel", pr("black"), true, {"sheet": "detail", "cell": "mural"})
			var cab_cols := ["plum_lt", "navy", "coral", "teal"]
			var cab_scr := ["keysA", "table", "keysB", "tactical"]
			for k in 4:
				var sa := lerpf(a0, a1, 0.16 + 0.22 * float(k))
				if absf(sa - ca) < 4.0:
					continue
				polar(deep - 0.7, sa, y0, 0.8, 1.8, 0.8, "brick_1x1", pr(cab_cols[k]))
				polar(deep - 1.3, sa, y0 + 1.1, 0.6, 0.4, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": cab_scr[k]})
				polar(deep - 1.3, sa, y0 + 1.7, 0.7, 0.1, 0.1, "brick_1x1", "neon_pink")
		"tailor":
			# Brass garment rack with colorful hanging outfits + back shelves
			var ta := lerpf(a0, a1, 0.28)
			polar(cr + 0.2, ta, y0, 2.0, 0.1, 0.4, "brick_1x1", pr("brass"))
			polar(cr + 0.2, ta, y0 + 1.6, 2.0, 0.1, 0.1, "brick_1x1", pr("brass"))
			for j in 5:
				var gc: String = ["burgundy", "navy", "sun", "teal", "salmon"][j]
				polar(cr + 0.2, ta - 2.4 + float(j) * 1.2, y0 + 0.7, 0.2, 0.9, 0.5, "brick_1x1", pr(gc))
			prop("prop_shop_shelf", deep - 0.4, lerpf(a0, a1, 0.72), y0)
		"authority", "customs":
			# Official desks with glowing monitors & wall boards
			for k in 2:
				var sa := lerpf(a0, a1, 0.26 + 0.46 * float(k))
				polar(back_r, sa, y0 + 1.3, 1.2, 0.6, 0.1, "print_panel", pr("black"), true,
					{"sheet": "screen", "cell": "departures" if k == 0 else "directory"})
				if absf(sa - ca) > 4.5:
					polar(cr + 0.2, sa, y0, 1.6, 0.8, 0.8, "brick_1x1", pr("white"))
					polar(cr + 0.2, sa, y0 + 0.8, 0.8, 0.5, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "comms"})
		"hostel":
			# Cozy walnut bunks with blankets & wall photos
			for k in 2:
				var sa := lerpf(a0, a1, 0.26 + 0.46 * float(k))
				polar(back_r, sa, y0 + 1.5, 0.9, 0.7, 0.1, "print_panel", pr("black"), true, {"sheet": "detail", "cell": "photo"})
				if absf(sa - ca) > 4.5:
					polar(deep - 0.8, sa, y0, 1.9, 0.5, 0.9, "brick_1x1", pr("walnut"))
					polar(deep - 0.8, sa, y0 + 0.5, 1.8, 0.2, 0.8, "brick_1x1", pr("blanket"))
		"garden":
			# Hydroponics garden: potted plants, walnut shelves, hanging vines
			for k in 5:
				var ga := lerpf(a0, a1, 0.12 + 0.19 * float(k))
				if absf(ga - ca) < 3.5:
					continue
				prop("prop_potted_plant", deep - 0.8, ga, y0)
				polar(deep - 0.45, ga, y0 + 1.6, 1.8, 0.1, 0.3, "brick_1x1", pr("walnut"))
		"cinema":
			# Holo Cinema: wide glowing chart projection screen + rows of coral lounge chairs
			polar(back_r, mid - 5.0, y0 + 1.2, 3.6, 1.6, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "chart"})
			for k in 3:
				var sa := lerpf(a0, a1, 0.20 + 0.16 * float(k))
				polar(cr + 0.3, sa, y0, 0.7, 0.5, 0.7, "brick_1x1", pr("coral"))
				polar(cr + 0.6, sa, y0 + 0.5, 0.7, 0.6, 0.2, "brick_1x1", pr("coral"))
		_:
			for k in 2:
				prop("prop_shop_shelf", deep - 0.4, lerpf(a0, a1, 0.28 + 0.44 * k), y0)


## Cafe concourse: glazed wall with navy knee-wall, transom & gate portals, glass roof with rafters,
## two coffee kiosks (165 & 315), dense café terrace with pendants & palms, and dressed shop-ring outer wall.
func _concourse() -> void:
	var openings := [[350.0, 370.0], [70.0, 85.0], [176.0, 184.0]]
	# Glazed outer wall (skipping Berth A-1 hall -10..10, rail wing 70..85, south entry 176..184)
	for seg: Array in [[10.0, 70.0], [85.0, 176.0], [184.0, 350.0]]:
		ring(GLASS_R, GLASS_R + 0.2, 0.0, 0.3, seg[0], seg[1], pr("navy"))
		ring(GLASS_R, GLASS_R + 0.1, 0.3, 3.3, seg[0], seg[1], "pr_glass")
		ring(GLASS_R, GLASS_R + 0.2, 3.3, 3.5, seg[0], seg[1], pr("navy"))
		ring(GLASS_R, GLASS_R + 0.1, 3.5, CEIL, seg[0], seg[1], "pr_glass")
		ring(GLASS_R - 0.1, GLASS_R + 0.2, CEIL + 0.1, CEIL + 0.4, seg[0], seg[1], pr("cream"))
		ring(GLASS_R - 0.2, GLASS_R - 0.1, CEIL - 0.3, CEIL - 0.2, seg[0], seg[1], "neon_cyan")
	for i in 72:
		var a := 5.0 * i + 2.5
		var open := false
		for o: Array in openings:
			if fposmod(a - float(o[0]), 360.0) < float(o[1]) - float(o[0]):
				open = true
		if not open:
			polar(GLASS_R + 0.3, a, 0.0, 0.15, CEIL, 0.15, "brick_1x1", pr("navy"))
	# Numbered gate headers & glowing cyan accents at 30 deg intervals (gates 1..11, skipping rail wing & south entry)
	for gnum in range(1, 12):
		var ga := 30.0 * float(gnum)
		if (ga > 65.0 and ga < 90.0) or absf(ga - 180.0) < 6.0:
			continue
		# Gate header: navy board on the transom with a big lit gate number, a departures strip and a cyan underglow
		polar(GLASS_R - 0.25, ga, 3.5, 3.2, 1.0, 0.2, "brick_1x1", pr("navy"))
		polar(GLASS_R - 0.5, ga - 1.6, 3.6, 0.8, 0.8, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "gate%d" % gnum})
		polar(GLASS_R - 0.5, ga + 0.9, 3.7, 1.8, 0.6, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "keysA"})
		polar(GLASS_R - 0.5, ga, 3.4, 3.2, 0.1, 0.1, "brick_1x1", "neon_cyan")
		# Low walnut-rimmed planter boxes on the knee wall either side of the gate
		for side: float in [-1.0, 1.0]:
			var pa := ga + side * 5.5
			polar(GLASS_R - 0.5, pa, 0.0, 2.6, 0.5, 0.6, "brick_1x1", pr("navy"))
			polar(GLASS_R - 0.5, pa, 0.5, 2.8, 0.1, 0.7, "brick_1x1", pr("walnut"))
			for off: float in [-0.7, 0.7]:
				prop("prop_potted_plant", GLASS_R - 0.55, pa + rad_to_deg(off / GLASS_R), 0.6)
		# Gate waiting row: lounge chairs on a navy plinth facing out through the glass to the pads
		var row_r := 34.9
		polar(row_r, ga, 0.0, 3.8, 0.1, 0.9, "brick_1x1", pr("navy"), false)
		for k in 4:
			prop("prop_lounge_chair", row_r, ga + rad_to_deg((float(k) - 1.5) * 0.9 / row_r), 0.1, fposmod(ga, 360.0))
		# A warm light disc hung over the row
		polar(row_r, ga, CEIL - 2.4, 1.6, 0.1, 1.6, "pillar_1x2", "pr_ceiling_light")
		polar(row_r, ga, CEIL - 2.3, 1.8, 0.2, 1.8, "pillar_1x2", pr("navy"))
		polar(row_r, ga, CEIL - 2.1, 0.1, 2.1, 0.1, "brick_1x1", pr("steel_lt"))
	# South main entrance sliding door & PROMENADE BAY sign (north Berth A-1 exit door is in _hero_hall)
	polar(GLASS_R + 0.05, 180.0, 0.0, 4.0, 3.0, 0.1, "door", "pr_glass")
	polar(GLASS_R + 0.05, 180.0, 3.0, 5.0, CEIL - 3.0, 0.1, "brick_1x1", "pr_glass")
	polar(GLASS_R - 0.3, 180.0, 3.3, 5.0, 1.0, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "promenade"})

	# Glass roof & navy rafters (skipping Berth A-1 hall -10..10)
	ring(SHOP_OUT + 0.2, GLASS_R + 0.1, CEIL, CEIL + 0.1, HERO[1], 360.0 + HERO[0], "pr_glass")
	ring(33.2, 33.4, CEIL - 0.5, CEIL - 0.3, HERO[1], 360.0 + HERO[0], pr("navy"))
	for i in 36:
		var ra := 10.0 * i + 5.0
		if ra > 10.0 and ra < 350.0:
			radial(ra, SHOP_OUT + 0.4, GLASS_R - 0.3, CEIL - 0.3, CEIL, 0.15, pr("navy"))

	# Two standalone Coffee Kiosks at 165 and 315 degrees
	for ka: float in [165.0, 315.0]:
		_kiosk(ka)

	# Rich café terrace: palm islands, café sets with warm pendants, and departure boards
	for i in 24:
		var a := 15.0 * i + 7.5
		var near_open := false
		for o: Array in openings:
			if fposmod(a - float(o[0]) + 6.0, 360.0) < float(o[1]) - float(o[0]) + 12.0:
				near_open = true
		if near_open or absf(a - 165.0) < 9.0 or absf(a - 315.0) < 9.0:
			continue
		if i % 3 == 1:
			prop("prop_palm_planter", 31.8, a)
		else:
			prop("prop_cafe_set", 31.4, a)
			prop("prop_pendant", 31.4, a, CEIL - 1.7)
			if i % 2 == 0:
				prop("prop_cafe_set", 34.6, a)
	for a: float in [16.0, 344.0, 166.0, 194.0]:
		prop("prop_departures", 35.0, a)

	# Shop ring outer wall: navy pilasters, teal panels, LCARS bands, cyan strip, and walnut benches
	var walls := [[HERO[1], WING[0]], [WING[1], CORRIDORS[0][0]], [CORRIDORS[0][1], CORRIDORS[1][0]], [CORRIDORS[1][1], 360.0 + HERO[0]]]
	for w: Array in walls:
		ring(SHOP_OUT, SHOP_OUT + 0.1, 3.2, 3.3, float(w[0]) + 1.0, float(w[1]) - 1.0, "neon_cyan")
		var pa := float(w[0]) + 2.0
		var bidx := 0
		while pa < float(w[1]) - 1.5:
			polar(SHOP_OUT + 0.35, pa, 0.0, 0.4, CEIL - 0.1, 0.3, "brick_1x1", pr("navy"), false)
			var mid := pa + 5.0
			var by_screen := false
			for sa: float in SCREENS.keys():
				by_screen = by_screen or absf(mid - sa) < 1.0
			if mid < float(w[1]) - 3.0 and not by_screen:
				polar(SHOP_OUT + 0.25, mid, 0.7, 3.2, 2.0, 0.1, "brick_1x1", pr("teal"), false)
				polar(SHOP_OUT + 0.25, mid, 2.8, 3.0, 0.2, 0.1, "print_panel", pr("black"), false,
					{"sheet": "screen", "cell": "bandA" if bidx % 2 == 0 else "bandC"})
				polar(SHOP_OUT + 0.65, mid, 0.0, 2.6, 0.4, 0.5, "brick_1x1", pr("navy"), false)
				polar(SHOP_OUT + 0.65, mid, 0.4, 2.8, 0.1, 0.6, "brick_1x1", pr("walnut"), false)
				bidx += 1
			pa += 10.0
	for sa: float in SCREENS.keys():
		polar(SHOP_OUT + 0.25, sa, 1.0, 3.2, 1.6, 0.1, "print_panel", pr("black"), false, {"sheet": "screen", "cell": SCREENS[sa]})
	for a: float in [45.0, 135.0, 225.0, 315.0]:
		polar(31.8, a, CEIL - 0.5, 1.0, 0.1, 1.0, "light_panel", "pr_ceiling_light", true, {"color": "warm", "energy": "normal"})


## Standalone Coffee Kiosk in the concourse: cream base, walnut counter, pink neon, menu post, pastel canopy & stools.
func _kiosk(a: float) -> void:
	var ar := deg_to_rad(a)
	var cx := 31.4 * sin(ar)
	var cz := 31.4 * cos(ar)
	box(cx - 1.2, cx + 1.2, 0.0, 1.0, cz - 1.2, cz + 1.2, "pillar_1x2", pr("cream"))
	box(cx - 1.3, cx + 1.3, 1.0, 1.1, cz - 1.3, cz + 1.3, "pillar_1x2", pr("walnut"))
	box(cx - 0.3, cx + 0.3, 1.1, 2.0, cz - 0.3, cz + 0.3, "brick_1x1", pr("steel"))
	box(cx - 0.15, cx + 0.15, 2.0, 2.9, cz - 0.15, cz + 0.15, "pillar_1x2", pr("navy"))
	box(cx - 1.8, cx + 1.8, 3.0, 3.2, cz - 1.8, cz + 1.8, "pillar_1x2", pr("salmon" if a < 200.0 else "mint"))
	box(cx - 1.2, cx + 1.2, 2.9, 3.0, cz - 1.2, cz + 1.2, "pillar_1x2", "pr_ceiling_light")
	polar(30.9, a, 1.5, 0.6, 0.4, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "menu"})
	for si in 4:
		var sa := deg_to_rad(45.0 + 90.0 * float(si))
		var sx := cx + 1.8 * sin(sa)
		var sz := cz + 1.8 * cos(sa)
		var part := BlockKit.get_part("prop_stool")
		var syaw := fposmod(45.0 + 90.0 * float(si) + 180.0, 360.0)
		var sp := BlockKit.span_of(BlockKit.part_cells(part, C), 0, 0, syaw)
		_put(Vector3i(roundi(sx / C - sp.x * 0.5), 0, roundi(sz / C - sp.z * 0.5)), "prop_stool", "", 0, Vector3i.ZERO, {"yaw": syaw})


## Tall glazed Berth A-1 hall (-10..10 deg, rising to 16.6 m) framing the Hero Ship and boarding gangway.
func _hero_hall() -> void:
	# Boarding platform at gallery height (r = SHOP_IN..21.0, -10..10), opening to the gangway mouth
	ring(SHOP_IN, 21.0, UP - 0.3, UP - 0.1, 350.0, 370.0, pr("navy"))
	ring(SHOP_IN, 21.0, UP - 0.1, UP, 350.0, 370.0, pr("terrazzo"))
	for seg: Array in [[350.5, 352.5], [7.5, 9.5]]:
		ring(20.8, 20.9, UP, UP + 1.0, seg[0], seg[1], "pr_glass")
		ring(20.7, 20.9, UP + 1.0, UP + 1.1, seg[0], seg[1], pr("walnut"))
	# Navy gantry & glowing BERTH A-1 sign over the gangway mouth at y = UP
	box(-2.6, -2.3, UP, UP + 3.2, 20.9, 21.2, "brick_1x1", pr("navy"))
	box(2.3, 2.6, UP, UP + 3.2, 20.9, 21.2, "brick_1x1", pr("navy"))
	box(-2.6, 2.6, UP + 3.2, UP + 3.5, 20.9, 21.2, "brick_1x1", pr("navy"))
	box(-2.2, 2.2, UP + 3.1, UP + 3.2, 20.8, 20.9, "brick_1x1", "neon_amber")
	polar(20.75, 0.0, UP + 3.6, 4.6, 0.6, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "sign_berth0"})

	# Tall glazed side walls above the low roofs (-10 & +10 deg, CEIL + 0.9 .. HERO_TOP) with outer navy ribs
	for s: float in [-1.0, 1.0]:
		var a := s * 10.0
		radial(a, SHOP_IN + 0.3, GLASS_R - 0.6, CEIL + 0.9, HERO_TOP - 0.3, 0.1, "pr_glass")
		for rr: float in [18.2, 22.0, SHOP_OUT + 0.2, 32.0]:
			polar(rr, a + s * 0.7, CEIL + 0.9, 0.3, HERO_TOP - 0.3 - (CEIL + 0.9), 0.3, "brick_1x1", pr("navy"))
		# Frame the tall glass: navy sill on the low roof and a head rail under the hall roof (split around its ribs)
		for seg: Array in [[18.9, SHOP_OUT - 0.1], [SHOP_OUT + 0.3, GLASS_R - 0.6]]:  # clear of the roof garden & parapet
			radial(a, seg[0], seg[1], CEIL + 0.4, CEIL + 0.9, 0.3, pr("navy"))
		for seg: Array in [[SHOP_IN + 0.3, 21.85], [22.15, SHOP_OUT + 0.05], [SHOP_OUT + 0.35, 31.85], [32.15, GLASS_R - 0.6]]:
			radial(a, seg[0], seg[1], HERO_TOP - 0.3, HERO_TOP, 0.3, pr("navy"))
	# Warm light discs hung on rods either side of the boarding gangway (kept clear of its centre line)
	for hx: float in [-3.3, 3.3]:
		for hz: float in [24.5, 29.0, 33.5]:
			box(hx - 0.6, hx + 0.6, 11.6, 11.7, hz - 0.6, hz + 0.6, "pillar_1x2", "pr_ceiling_light")
			box(hx - 0.7, hx + 0.7, 11.7, 11.9, hz - 0.7, hz + 0.7, "pillar_1x2", pr("navy"))
			box(hx - 0.05, hx + 0.05, 11.9, HERO_TOP, hz - 0.05, hz + 0.05, "brick_1x1", pr("steel_lt"))
	# Glazed north façade at z = 36.4 with exit door (y=0..3) and open portal for the boarding gangway (y=11.2..15.4)
	var fz := 36.4
	polar(36.4, 0.0, 0.0, 4.0, 3.0, 0.1, "door", "pr_glass")
	polar(36.0, 0.0, 3.3, 4.0, 0.5, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "sign_berth0"})
	box(-6.2, -2.4, 0.0, HERO_TOP, fz, fz + 0.1, "brick_1x1", "pr_glass")
	box(2.4, 6.2, 0.0, HERO_TOP, fz, fz + 0.1, "brick_1x1", "pr_glass")
	box(-2.4, 2.4, 3.0, 11.2, fz, fz + 0.1, "brick_1x1", "pr_glass")
	box(-2.4, 2.4, 15.4, HERO_TOP, fz, fz + 0.1, "brick_1x1", "pr_glass")
	for fx: float in [-6.2, -2.4, 2.4, 6.2]:
		box(fx - 0.15, fx + 0.15, 0.0, HERO_TOP, fz + 0.1, fz + 0.4, "brick_1x1", pr("navy"))
	for fy: float in [3.0, 7.0, 11.1, 15.4, HERO_TOP - 0.3]:
		box(-6.0, 6.0, fy, fy + 0.3, fz + 0.4, fz + 0.6, "brick_1x1", pr("navy"))

	# Glazed hall roof (HERO_TOP) with curved navy ribs & amber atrium header
	ring(SHOP_IN, GLASS_R - 0.5, HERO_TOP, HERO_TOP + 0.1, 350.0, 370.0, "pr_glass")
	for rr: float in [22.0, SHOP_OUT + 0.2, 32.0]:
		ring(rr - 0.1, rr + 0.1, HERO_TOP - 0.3, HERO_TOP, 350.0, 370.0, pr("navy"))
	ring(SHOP_IN - 0.2, SHOP_IN, HERO_TOP - 0.3, HERO_TOP + 0.2, 350.0, 370.0, pr("cream"))
	ring(SHOP_IN - 0.3, SHOP_IN - 0.2, HERO_TOP - 0.2, HERO_TOP - 0.1, 350.0, 370.0, "neon_amber")

	# Side-wall departure boards & 4 palms framing the view of the docked Hero Ship
	for s: float in [-1.0, 1.0]:
		var pa := s * 8.5
		var ar := deg_to_rad(pa)
		at_xz(28.0 * sin(ar), 28.0 * cos(ar), 2.4, fposmod(pa + s * 90.0, 360.0), 2.4, 1.2, 0.1, "print_panel", pr("black"),
			{"sheet": "screen", "cell": "departures"})
		prop("prop_palm_planter", 29.5, s * 4.5)
		prop("prop_palm_planter", 34.0, s * 6.0)


## Full 28.6 m Drydock Control Tower rising out of the shop ring roof at 24 degrees.
func _tower() -> void:
	var c := Vector2(24.6 * sin(deg_to_rad(24.0)), 24.6 * cos(deg_to_rad(24.0)))
	# Ribbed cream shaft (CEIL + 0.4 .. 21.0) split around pink (13.0) & cyan (17.0) neon rings
	box(c.x - 2.3, c.x + 2.3, CEIL + 0.4, 13.0, c.y - 2.3, c.y + 2.3, "pillar_1x2", pr("cream"))
	box(c.x - 2.4, c.x + 2.4, 13.0, 13.3, c.y - 2.4, c.y + 2.4, "pillar_1x2", "neon_pink")
	box(c.x - 2.3, c.x + 2.3, 13.3, 17.0, c.y - 2.3, c.y + 2.3, "pillar_1x2", pr("cream"))
	box(c.x - 2.4, c.x + 2.4, 17.0, 17.3, c.y - 2.4, c.y + 2.4, "pillar_1x2", "neon_cyan")
	box(c.x - 2.3, c.x + 2.3, 17.3, 21.0, c.y - 2.3, c.y + 2.3, "pillar_1x2", pr("cream"))
	for k in 8:
		var th := TAU * float(k) / 8.0
		at_xz(c.x + cos(th) * 2.55, c.y + sin(th) * 2.55, CEIL + 1.0, rad_to_deg(th), 0.2, 20.5 - (CEIL + 1.0), 0.2, "brick_1x1", pr("navy"))
	# Navy observation cab deck, wide glass cab, cream cornice, stepped cap, spire & beacon
	box(c.x - 4.4, c.x + 4.4, 21.0, 21.3, c.y - 4.4, c.y + 4.4, "pillar_1x2", pr("navy"))
	box(c.x - 4.5, c.x + 4.5, 21.3, 24.6, c.y - 4.5, c.y + 4.5, "pillar_1x2", "pr_glass")
	for k in 8:
		var th := TAU * float(k) / 8.0
		at_xz(c.x + cos(th) * 4.7, c.y + sin(th) * 4.7, 21.3, rad_to_deg(th), 0.2, 3.3, 0.2, "brick_1x1", pr("navy"))
	box(c.x - 4.8, c.x + 4.8, 24.6, 25.0, c.y - 4.8, c.y + 4.8, "pillar_1x2", pr("cream"))
	box(c.x - 3.6, c.x + 3.6, 25.0, 25.5, c.y - 3.6, c.y + 3.6, "pillar_1x2", pr("navy"))
	box(c.x - 2.0, c.x + 2.0, 25.5, 25.9, c.y - 2.0, c.y + 2.0, "pillar_1x2", pr("navy"))
	box(c.x - 0.15, c.x + 0.15, 25.9, 28.2, c.y - 0.15, c.y + 0.15, "pillar_1x2", pr("steel_lt"))
	box(c.x - 0.4, c.x + 0.4, 28.2, 28.6, c.y - 0.4, c.y + 0.4, "light_panel", "neon_amber", {"color": "amber", "energy": "bright"})
