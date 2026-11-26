extends SceneTree

## Builds "Promenade Bay" as a block design (res://data/blueprints/promenade_bay.2kbp) to match the authored enclosed
## promenade (tools/build_promenade_interior_v2_blender.py): same plan, radii, heights, shop angles, wall colours,
## signs and furniture, but made of kit blocks on the 0.1 m grid so it can be edited in the builder.
##   curved walls (arc_wall with angle ranges) for every ring; free-yaw bricks for radial walls, mullions, signs
##   and doors; palette paints and neon strips; print panels showing the authored sign/screen sheet; the authored
##   props (stools, cafe sets, palms in planters, pendants, shelves, departure boards) as grid-snapped modules.
## Plan angle a (degrees) runs from the hero pad (+Z) towards +X: a point is (r sin a, y, r cos a).
## (The earlier square, 0.5 m version is in backups/promenade_look_2026-11-26_before/.)
## Run: godot --headless --path . --script res://tools/make_promenade_design.gd

const C := 0.1
# Radii and heights from the authored build (metres)
const LOUNGE_R := 10.2
const SHOP_IN := 17.0
const FRONT := 17.9
const SHOP_DEEP := 21.6
const GAL_FRONT := 19.6
const UP_DEEP := 22.0
const SHOP_OUT := 27.0
const GLASS_R := 37.0
const UP := 4.5          # gallery floor (authored 4.48)
const CEIL := 9.0
const SKY := 12.0        # atrium skylight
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


## A ring band r0..r1, y0..y1 between plan angles a0..a1 (degrees, a0 < a1, may pass 360), as curved-wall bricks:
## one per quarter it crosses. Quarter q (a in 90q..90q+90) is a curved wall turned q quarter turns, its corner at
## the centre; in every quarter the wall's own angle is 90 minus the angle into the quarter.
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
	_tower()
	polar(34.0, 180.0, 0.0, 0.1, 0.1, 0.1, "spawn", "glow_blue", true, {"who": "player"})
	for a: float in [75.0, 165.0, 255.0, 345.0]:
		polar(14.8, a, 0.0, 0.1, 0.1, 0.1, "spawn", "glow_blue", true, {"who": "npc"})
		polar(29.0, a + 15.0, 0.0, 0.1, 0.1, 0.1, "spawn", "glow_blue", true, {"who": "npc"})


## Two-layer floor: a graphite base, and a finish layer with neon inlay rings (lounge, atrium, concourse).
func _floor() -> void:
	full_ring(0.0, GLASS_R + 0.5, -0.4, -0.1, pr("graphite"))
	for band: Array in [[0.0, 6.9, "lounge_floor"], [6.9, 7.0, "neon_cyan"], [7.0, LOUNGE_R, "lounge_floor"],
			[LOUNGE_R, 13.3, "cream_lt"], [13.3, 13.5, "coral"], [13.5, SHOP_IN, "cream_lt"],
			[SHOP_IN, SHOP_OUT, "cream_lt"], [SHOP_OUT, 29.8, "cream_lt"], [29.8, 30.0, "mint"],
			[30.0, 33.0, "cream_lt"], [33.0, 33.2, "coral"], [33.2, GLASS_R + 0.5, "cream_lt"]]:
		var mat: String = band[2] if String(band[2]).begins_with("neon") else pr(band[2])
		full_ring(band[0], band[1], -0.1, 0.0, mat)


## Starport Lounge: big column with neon bands and its signs, round bar with a bartender gap, stools, balcony.
func _lounge() -> void:
	box(-2.6, 2.6, 0.0, SKY, -2.6, 2.6, "pillar_1x2", pr("cream"))
	for y: float in [3.2, 6.0, 9.4]:
		full_ring(2.6, 2.7, y, y + 0.1, "neon_pink")
	full_ring(2.6, 3.0, 0.0, 1.0, pr("walnut_dk"))                 # back bar cabinet
	full_ring(2.6, 3.1, 1.6, 1.7, pr("brass"))                     # bottle shelf
	full_ring(2.6, 2.8, 1.7, 1.8, "neon_amber")
	full_ring(2.6, 3.0, 2.2, 2.3, pr("walnut"))                    # upper shelf
	full_ring(2.6, 2.7, 2.3, 2.4, "neon_amber")
	for a: float in [45.0, 135.0, 225.0, 315.0]:
		polar(2.8, a, 3.6, 1.2, 0.8, 0.1, "print_panel", pr("black"), false, {"sheet": "screen", "cell": "departures" if int(a) % 90 == 45 and a < 180.0 else "menu"})
	for a: float in [0.0, 90.0, 180.0, 270.0]:
		polar(2.8, a, 7.4, 3.2, 0.4, 0.1, "print_panel", pr("black"), false, {"sheet": "screen", "cell": "sign_lounge"})
	# Bar: burgundy body, walnut top, cyan kick light; gap at 80..100 for the bartender
	ring(4.6, 5.2, 0.0, 1.0, 100.0, 440.0, pr("burgundy"))
	ring(4.5, 5.4, 1.0, 1.1, 100.0, 440.0, pr("walnut"))
	ring(5.2, 5.3, 0.0, 0.1, 100.0, 440.0, "neon_cyan")
	for a: float in [0.0, 180.0]:
		polar(4.95, a, 1.1, 0.5, 0.25, 0.3, "terminal", pr("graphite"), false, {"service": "bar"})
	for i in 11:
		var a := 110.0 + 30.0 * i
		prop("prop_stool", 6.0, a)
	# Balcony at gallery height: slab, navy fascia with pink strip, glass balustrade, walnut rail, navy posts
	full_ring(6.6, LOUNGE_R, UP - 0.3, UP, pr("cream_lt"))
	full_ring(6.5, 6.6, UP - 0.6, UP, pr("navy"))
	full_ring(6.4, 6.5, UP - 0.5, UP - 0.4, "neon_pink")
	full_ring(6.6, 6.7, UP, UP + 1.0, "pr_glass")
	full_ring(6.6, 6.8, UP + 1.0, UP + 1.1, pr("walnut"))
	for i in 8:
		polar(9.7, 22.5 + 45.0 * i, 0.0, 0.4, UP - 0.3, 0.4, "pillar_1x2", pr("navy"))
	for i in 6:
		prop("prop_lounge_chair", 8.4, 30.0 + 60.0 * i, UP)
	for a: float in [45.0, 135.0, 225.0, 315.0]:
		polar(8.4, a, UP - 0.4, 0.8, 0.1, 0.8, "light_panel", "pr_ceiling_light", true, {"color": "warm", "energy": "normal"})


## Atrium: skylight with navy ribs, clerestory, palms in planters, cafe sets, two ramps up to the gallery.
func _atrium() -> void:
	ring(2.6, SHOP_IN, SKY, SKY + 0.1, 0.0, 360.0, "pr_glass")
	full_ring(SHOP_IN - 0.2, SHOP_IN, SKY - 0.4, SKY, pr("navy"))
	full_ring(LOUNGE_R - 0.2, LOUNGE_R, SKY - 0.3, SKY, pr("navy"))
	for i in 8:
		radial(22.5 + 45.0 * i, 2.8, SHOP_IN - 0.3, SKY - 0.7, SKY - 0.4, 0.2, pr("navy"))   # hung under the ring beams
	full_ring(SHOP_IN, SHOP_IN + 0.2, CEIL + 0.3, SKY, pr("cream_lt"))        # clerestory over the shop ring roof
	full_ring(SHOP_IN - 0.1, SHOP_IN, CEIL + 0.9, CEIL + 1.0, "neon_pink")
	for a: float in [100.0, 145.0, 280.0, 325.0]:
		prop("prop_palm_planter", 13.6, a)
	for a: float in [45.0, 135.0, 225.0, 315.0]:
		polar(12.0, a, SKY - 0.6, 1.0, 0.1, 1.0, "light_panel", "pr_ceiling_light", true, {"color": "warm", "energy": "normal"})
	for a: float in [12.0, 168.0, 192.0, 348.0]:
		prop("prop_cafe_set", 12.4, a)
	# Ramps: tangential, rising to the gallery edge at r 17
	# Ramps where the authored stairs are (about 40 and 220 degrees); a straight ramp tangent to the circle reaches
	# further out at its ends, so its centre line is at 15.2 m. They rise toward increasing angle.
	for a: float in [40.0, 220.0]:
		var yaw := fposmod(a - 90.0, 360.0)
		var cx := 15.2 * sin(deg_to_rad(a)) / C
		var cz := 15.2 * cos(deg_to_rad(a)) / C
		var size := Vector3i(_c(2.0), _c(UP), _c(9.0))
		var span := BlockKit.span_of(size, 0, 0, yaw)
		_put(Vector3i(roundi(cx - span.x * 0.5), 0, roundi(cz - span.z * 0.5)), "slope_1x1", pr("cream_lt"), 0, size, {"yaw": yaw})


## The two-level shop ring: storefronts with mullions, doors, headers with neon and printed signs, party walls,
## shop interiors with shelves, counters and terminals; the gallery with its railing; the roof with ceiling lights.
func _shop_ring() -> void:
	full_ring(SHOP_IN, SHOP_OUT, UP - 0.3, UP, pr("cream_lt"))                 # gallery floor / ground ceiling
	full_ring(SHOP_IN, SHOP_OUT + 0.2, CEIL, CEIL + 0.3, pr("cream_lt"))       # roof
	full_ring(SHOP_IN, SHOP_IN + 0.1, UP - 0.6, UP - 0.3, pr("navy"))          # gallery fascia
	full_ring(SHOP_IN - 0.1, SHOP_IN, UP - 0.5, UP - 0.4, "neon_cyan")
	# Gallery railing with gaps where the ramps arrive
	for seg: Array in [[65.0, 229.0], [245.0, 409.0]]:
		ring(SHOP_IN, SHOP_IN + 0.1, UP, UP + 1.0, seg[0], seg[1], "pr_glass")
		ring(SHOP_IN + 0.1, SHOP_IN + 0.3, UP + 1.0, UP + 1.1, seg[0], seg[1], pr("walnut"))
	# Ceiling lights over both walkways (emissive panels; no light nodes, they would be too many)
	for i in 24:
		var a := 7.5 + 15.0 * i
		polar(17.5, a, UP - 0.4, 1.2, 0.1, 0.6, "brick_1x1", "pr_ceiling_light")
		polar(18.6, a, CEIL - 0.1, 1.4, 0.1, 0.9, "brick_1x1", "pr_ceiling_light")
	# Hanging vines along the gallery edge, under the fascia (not over the ramps)
	for i in 24:
		var va := 7.5 + 15.0 * i
		if (va > 20.0 and va < 66.0) or (va > 200.0 and va < 246.0):
			continue
		prop("prop_vines", 16.9, va, UP - 0.6 - 1.35)
	for s: Array in GROUND:
		_unit(s, 0.0, FRONT, SHOP_DEEP, UP - 0.3, true)
	for s: Array in UPPER:
		_unit(s, UP, GAL_FRONT, UP_DEEP, CEIL, false)
	# Party walls, one per boundary (neighbouring shops share theirs; corridor edges have their own walls)
	var edges := [HERO[1], WING[0], WING[1], CORRIDORS[0][0], CORRIDORS[0][1], CORRIDORS[1][0], CORRIDORS[1][1], 360.0 + HERO[0]]
	for floor: Array in [[GROUND, 0.0, FRONT, SHOP_DEEP, UP - 0.3], [UPPER, UP, GAL_FRONT, UP_DEEP, CEIL]]:
		var done := {}
		for s: Array in floor[0]:
			for wa: float in [float(s[1]), float(s[2])]:
				var k := fposmod(wa, 360.0)
				if done.has(k) or (floor[0] == GROUND and edges.any(func(e: float) -> bool: return is_equal_approx(fposmod(e, 360.0), k))):
					continue
				done[k] = true
				radial(wa, float(floor[2]) + 0.3, float(floor[3]), float(floor[1]), float(floor[4]), 0.2, pr(s[3]))
	# Solid back-of-house between the shops and the outer wall, both floors, except the corridors and wing
	for seg: Array in [[HERO[1], WING[0]], [WING[1], CORRIDORS[0][0]], [CORRIDORS[0][1], CORRIDORS[1][0]], [CORRIDORS[1][1], 360.0 + HERO[0]]]:
		ring(SHOP_DEEP + 0.3, SHOP_OUT, 0.0, UP - 0.3, seg[0] + 1.0, seg[1] - 1.0, pr("cream_lt"))
		ring(UP_DEEP + 0.3, SHOP_OUT, UP, CEIL, seg[0] + 1.0, seg[1] - 1.0, pr("cream_lt"))
	# Corridor and wing walls through the ring: cream walls, navy pilasters at the ends, a teal panel and a cyan
	# strip on the corridor side, ceiling lights down the middle
	for c: Array in [HERO, WING, CORRIDORS[0], CORRIDORS[1]]:
		for k in 2:
			var a: float = c[k]
			var into := 1.0 if k == 0 else -1.0      # the corridor is on this side of the wall
			radial(a, FRONT + 0.3, SHOP_OUT, 0.0, UP - 0.3, 0.3, pr("cream_lt"))
			var t := Vector2(cos(deg_to_rad(a)), -sin(deg_to_rad(a))) * into   # across the corridor
			var face_yaw := rad_to_deg(atan2(t.x, t.y))
			for rr: float in [FRONT + 0.6, SHOP_OUT - 0.3]:
				var p := Vector2(rr * sin(deg_to_rad(a)), rr * cos(deg_to_rad(a))) + t * 0.45
				at_xz(p.x, p.y, 0.0, face_yaw, 0.5, UP - 0.3, 0.3, "brick_1x1", pr("navy"))
			var pm := Vector2(22.6 * sin(deg_to_rad(a)), 22.6 * cos(deg_to_rad(a))) + t * 0.36
			at_xz(pm.x, pm.y, 0.6, face_yaw + 90.0, 0.1, 2.0, 6.0, "brick_1x1", pr("teal"))
			at_xz(pm.x, pm.y, 2.9, face_yaw + 90.0, 0.1, 0.1, 7.2, "brick_1x1", "neon_cyan")
		var ma := (float(c[0]) + float(c[1])) * 0.5
		for rr: float in [20.0, 24.0]:
			polar(rr, ma, UP - 0.4, 1.6, 0.1, 1.0, "brick_1x1", "pr_ceiling_light")
	# Exit names over the corridors (printed signs facing the atrium)
	for e: Array in [[0.0, "sign_berth0", 4.0, 0.5], [77.5, "sign_transit", 4.0, 0.5], [180.0, "promenade", 4.0, 0.8], [270.0, "directory", 2.4, 1.2]]:
		polar(17.75, e[0], UP - 0.7 - float(e[3]), e[2], e[3], 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": e[1]})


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
	var ceil_y := top - (0.3 if ground else 0.0)
	# Base and header bands, glass either side of the door, a door, mullions (just inside the glass)
	ring(front, front + 0.2, y0, y0 + 0.3, a0 + 0.5, mid - door_half, pr("navy"))
	ring(front, front + 0.2, y0, y0 + 0.3, mid + door_half, a1 - 0.5, pr("navy"))
	ring(front, front + 0.2, head, ceil_y, a0 + 0.5, a1 - 0.5, wall)
	ring(front - 0.1, front, head + 0.2, head + 0.3, a0 + 0.5, a1 - 0.5, "neon_cyan" if accent == "pr_navy" else accent)
	ring(front + 0.05, front + 0.15, y0 + 0.3, head, a0 + 0.7, mid - door_half, "pr_glass")
	ring(front + 0.05, front + 0.15, y0 + 0.3, head, mid + door_half, a1 - 0.7, "pr_glass")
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
	# Printed sign on the header
	var sign_w := minf(4.0, deg_to_rad(a1 - a0) * front * 0.7)
	polar(front - 0.25, mid, head + 0.45, sign_w, maxf(0.2, sign_w / 8.0), 0.1, "print_panel", pr("black"), true,
		{"sheet": "screen", "cell": "sign_" + key})
	# Back wall (party walls are placed once per boundary by _shop_ring)
	ring(deep, deep + 0.2, y0, ceil_y, a0 + 0.6, a1 - 0.6, wall)
	# Inside: two shelves on the back wall, a counter with its terminal, a real light
	for k in 2:
		prop("prop_shop_shelf", deep - 0.35, lerpf(a0, a1, 0.28 + 0.44 * k), y0)
	var ca := mid + (a1 - a0) * 0.18
	var cr := (front + deep) * 0.5 - 0.2   # clear of the shelves on the back wall
	polar(cr, ca, y0, 1.8, 1.0, 0.6, "brick_1x1", accent)
	polar(cr, ca, y0 + 1.0, 2.0, 0.1, 0.7, "brick_1x1", pr("walnut"))
	polar(cr, ca, y0 + 1.1, 0.5, 0.3, 0.3, "terminal", pr("graphite"), true, {"service": String(s[5])})
	polar((front + deep) * 0.5, mid, ceil_y - 0.15, 1.0, 0.1, 1.0, "light_panel", "pr_ceiling_light", true,
		{"color": "warm", "energy": "low"})


## Cafe concourse: glass wall with navy mullions and exits, glass roof with rafters, cafe sets with pendants, palms,
## departure boards, printed screens on the shop ring's outer wall.
func _concourse() -> void:
	var openings := [[356.0, 364.0], [70.0, 85.0], [176.0, 184.0]]
	ring(GLASS_R, GLASS_R + 0.1, 0.0, CEIL, 4.0, 70.0, "pr_glass")
	ring(GLASS_R, GLASS_R + 0.1, 0.0, CEIL, 85.0, 176.0, "pr_glass")
	ring(GLASS_R, GLASS_R + 0.1, 0.0, CEIL, 184.0, 356.0, "pr_glass")
	for i in 72:
		var a := 5.0 * i + 2.5
		var open := false
		for o: Array in openings:
			if fposmod(a - float(o[0]), 360.0) < float(o[1]) - float(o[0]):
				open = true
		if not open:
			polar(GLASS_R + 0.3, a, 0.0, 0.15, CEIL, 0.15, "brick_1x1", pr("navy"))
	# Exit doors (hero gate and main entrance) with glass above, and their signs
	for a: float in [0.0, 180.0]:
		polar(GLASS_R + 0.05, a, 0.0, 4.0, 3.0, 0.1, "door", "pr_glass")
		polar(GLASS_R + 0.05, a, 3.0, 5.0, CEIL - 3.0, 0.1, "brick_1x1", "pr_glass")
	polar(GLASS_R - 0.3, 0.0, 3.3, 4.0, 0.5, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "sign_berth0"})
	polar(GLASS_R - 0.3, 180.0, 3.3, 5.0, 1.0, 0.1, "print_panel", pr("black"), true, {"sheet": "screen", "cell": "promenade"})
	# Glass roof and rafters
	full_ring(SHOP_OUT + 0.2, GLASS_R + 0.3, CEIL, CEIL + 0.1, "pr_glass")
	for i in 36:
		radial(10.0 * i + 5.0, SHOP_OUT + 0.4, GLASS_R - 0.1, CEIL - 0.3, CEIL, 0.15, pr("navy"))
	# Cafe terrace: sets with pendants over them, palms, departure boards by the exits
	for i in 24:
		var a := 15.0 * i + 7.5
		var near_open := false
		for o: Array in openings:
			if fposmod(a - float(o[0]) + 6.0, 360.0) < float(o[1]) - float(o[0]) + 12.0:
				near_open = true
		if near_open:
			continue
		if i % 3 == 1:
			prop("prop_palm_planter", 32.5, a)
		else:
			prop("prop_cafe_set", 31.8, a)
			prop("prop_pendant", 31.8, a, CEIL - 1.7)
	for a: float in [14.0, 346.0, 166.0, 194.0]:
		prop("prop_departures", 34.5, a)
	# The shop ring's outer wall, dressed as in the authored concourse: navy pilasters, teal panels, a cyan strip
	# and benches between them (not across the corridors and the wing)
	var walls := [[HERO[1], WING[0]], [WING[1], CORRIDORS[0][0]], [CORRIDORS[0][1], CORRIDORS[1][0]], [CORRIDORS[1][1], 360.0 + HERO[0]]]
	for w: Array in walls:
		ring(SHOP_OUT, SHOP_OUT + 0.1, 3.2, 3.3, float(w[0]) + 1.0, float(w[1]) - 1.0, "neon_cyan")
		var pa := float(w[0]) + 2.0
		while pa < float(w[1]) - 1.5:
			polar(SHOP_OUT + 0.35, pa, 0.0, 0.4, CEIL - 0.1, 0.3, "brick_1x1", pr("navy"), false)
			var mid := pa + 5.0
			var by_screen := false
			for sa: float in SCREENS.keys():
				by_screen = by_screen or absf(mid - sa) < 1.0
			if mid < float(w[1]) - 3.0 and not by_screen:
				polar(SHOP_OUT + 0.25, mid, 0.7, 3.2, 2.2, 0.1, "brick_1x1", pr("teal"), false)
				polar(SHOP_OUT + 0.55, mid, 0.0, 2.6, 0.42, 0.5, "brick_1x1", pr("navy"), false)
				polar(SHOP_OUT + 0.55, mid, 0.42, 2.8, 0.06, 0.6, "brick_1x1", pr("walnut"), false)
			pa += 10.0
	# Printed screens on the shop ring's outer wall, facing out
	for sa: float in SCREENS.keys():
		polar(SHOP_OUT + 0.25, sa, 1.0, 3.2, 1.6, 0.1, "print_panel", pr("black"), false, {"sheet": "screen", "cell": SCREENS[sa]})
	for a: float in [45.0, 135.0, 225.0, 315.0]:
		polar(32.0, a, CEIL - 0.5, 1.0, 0.1, 1.0, "light_panel", "pr_ceiling_light", true, {"color": "warm", "energy": "normal"})


## Drydock control tower rising out of the shop ring roof at 24 degrees.
func _tower() -> void:
	var c := Vector2(24.6 * sin(deg_to_rad(24.0)), 24.6 * cos(deg_to_rad(24.0)))
	box(c.x - 2.3, c.x + 2.3, CEIL + 0.3, 16.0, c.y - 2.3, c.y + 2.3, "pillar_1x2", pr("cream_lt"))
	box(c.x - 2.6, c.x + 2.6, 16.0, 18.4, c.y - 2.6, c.y + 2.6, "pillar_1x2", "pr_glass")
	box(c.x - 2.7, c.x + 2.7, 18.4, 18.7, c.y - 2.7, c.y + 2.7, "pillar_1x2", pr("navy"))
	box(c.x - 1.0, c.x + 1.0, 18.7, 18.9, c.y - 1.0, c.y + 1.0, "light_panel", "pr_ceiling_light", {"color": "cool", "energy": "bright"})
