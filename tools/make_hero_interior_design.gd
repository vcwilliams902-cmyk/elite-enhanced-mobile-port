extends SceneTree

## Rebuilds the hero ship's 5-deck interior from kit blocks: res://data/blueprints/hero_interior.2kbp.
## Same octagon decks, heights, wall bays, lift spine and furniture places as tools/build_ship_interior_v2_blender.py
## (the authored ship_interior_tng.glb), so every spawn, prompt, light and seat in tng_ship_interior_scene.gd still
## lines up. Paints are the ship palette (pr_rib, pr_d1_wall, ...), signs and screens print from the ship's own sheets
## (ship_screen / ship_detail), and bar stools, chairs and plants are the promenade prop modules.
##
## Layout is written in the Blender builder's axes (+X starboard, +Y fore, +Z up) and mapped to Godot zone space
## (x, z, -y), the frame the interior scene uses. Reserved paint neon_core is the reactor plasma (pulsed by the game),
## pr_glass the windows (ShipWindows turns them into live views outside).
## Run: godot --headless --path . --script res://tools/make_hero_interior_design.gd

const C := 0.1
const DH := 3.8
const WALL_H := 3.4        # walls stop under the ceiling soffit (3.4 .. 3.6); the next deck's slab is 3.6 .. 3.8
const DECKS := {1: [0.0, 5.6, 5.4], 2: [3.8, 5.4, 5.2], 3: [7.6, 5.2, 5.0], 4: [11.4, 4.8, 4.6], 5: [15.2, 4.5, 4.4]}
const SHAFT_X0 := -6.39
const SHAFT_X1 := -4.5
const SHAFT_Y := 1.09
const PAINT := {   # deck -> wall, wall2, rib
	1: ["pr_d1_wall", "pr_d1_wall2", "pr_d1_rib"], 2: ["pr_d1_wall", "pr_d1_wall2", "pr_d1_rib"],
	3: ["pr_d3_wall", "pr_d3_wall2", "pr_d3_rib"], 4: ["pr_d3_wall", "pr_d4_wall2", "pr_d3_rib"],
	5: ["pr_d5_wall", "pr_d5_wall2", "pr_d5_rib"]}
## segment -> bays, left to right seen from the room (0 aft, 2 starboard, 4 fore, 6 port, odd = corners)
const WALLS := {
	1: {0: ["pipes", "console", "pipes", "console", "pipes"], 1: ["locker"], 2: ["panel", "pad", "pipes", "pad", "panel"], 3: ["pipes"],
		4: ["pad", "screen", "panel", "screen", "pad"], 5: ["locker"], 7: ["pipes"]},
	2: {0: ["net", "panel", "locker", "panel", "net"], 1: ["net"], 3: ["net"], 4: ["locker", "pad", "screen", "panel", "locker"], 5: ["panel"], 7: ["locker"]},
	3: {0: ["open", "open", "open", "open", "pad"], 1: ["pad"], 2: ["window", "window", "window", "window", "window"], 3: ["pad"],
		4: ["window", "window", "window", "window", "window"], 5: ["screen"], 7: ["pad"]},
	4: {0: ["panel", "locker", "panel", "panel", "panel"], 1: ["panel"], 2: ["window", "window", "window", "window"], 3: ["pad"],
		4: ["locker", "open", "pad", "panel", "pad"], 5: ["locker"], 7: ["screen"]},
	5: {0: ["open", "open", "open", "open", "open"], 1: ["panel"], 2: ["console", "pad", "console", "pad"], 3: ["window"],
		4: ["window", "window", "window"], 5: ["window"], 7: ["panel"]},
}
const WINGS := {1: ["panel", "pipes"], 2: ["panel", "locker"], 3: ["pad", "pad"], 4: ["pad", "panel"], 5: ["pad", "screen"]}
const SCREENS := {1: ["reactor", "systems"], 2: ["cargo", "systems"], 3: ["nav", "systems"], 4: ["systems", "chart"], 5: ["nav", "systems"]}
const PADS := {1: "pr_teal", 2: "pr_rib_dk", 3: "pr_teal", 4: "pr_burgundy", 5: "pr_navy"}

var g: BlockGrid
var failed := 0
var fail_kinds := {}
var deck := 1
var z0 := 0.0
var seed_i := 0


func _initialize() -> void:
	DesignLibrary.stock_dir = DesignLibrary.STOCK_DIR
	g = BlockGrid.new()
	g.cell_m = C
	g.grid_name = "Hero Interior"
	var t0 := Time.get_ticks_msec()
	_build()
	var st := g.render_stats()
	print("hero interior: %d pieces, %d failed, %d ms" % [g.bricks.size(), failed, Time.get_ticks_msec() - t0])
	if failed > 0:
		print("failed by kind: ", fail_kinds)
	print("  saved ", DesignLibrary.save(DesignLibrary.make(g, "Hero Interior", "ship"), "stock"))
	g.free()
	quit(0)


# ------------------------------------------------------------------ placement (Blender axes in, Godot cells out)

func _c(m: float) -> int:
	return roundi(m / C)


func _put(o: Vector3i, part: String, mat: String, rot: int, tilt: int, size: Vector3i, props: Dictionary = {}) -> int:
	var id := g.place_brick(o, part, mat, rot, tilt, true, size, props)
	if id <= 0:
		failed += 1
		var kind := "%s/%s" % [part, mat]
		fail_kinds[kind] = int(fail_kinds.get(kind, 0)) + 1
		if OS.get_environment("HERO_VERBOSE") != "":
			push_warning("blocked: %s %s at %s size %s %s" % [part, mat, o, size, props])
			var span := BlockKit.span_of(BlockKit.brick_size(BlockKit.get_part(part), size, C), rot, tilt, float(props.get("yaw", 0.0)))
			for other: int in g.bricks_in_box(o, o + span):
				var r: Dictionary = g.bricks[other]
				print("    hits %s %s at %s span %s" % [r["part"], r["mat"], r["origin"], r["span"]])
	return id


## Axis-aligned box in Blender metres (z relative to the current deck floor).
func bb(x0: float, x1: float, y0: float, y1: float, za: float, zb: float, mat: String, part: String = "brick_1x1", props: Dictionary = {}) -> int:
	var lo := Vector3i(_c(minf(x0, x1)), _c(z0 + minf(za, zb)), _c(-maxf(y0, y1)))
	var hi := Vector3i(_c(maxf(x0, x1)), _c(z0 + maxf(za, zb)), _c(-minf(y0, y1)))
	var s := (hi - lo).max(Vector3i.ONE)
	return _put(lo, part, mat, 0, 0, s, props)


## A piece w (local x) by d (local y) by h, centred on Blender (cx, cy), bottom za over the deck, turned rz degrees
## about +Z. `face` turns its readable front (kit +Z) toward local +y (into the room for wall frames). Quarter turns
## stay axis-aligned (so faces hide against neighbours); anything else uses the kit's free yaw.
func pc(cx: float, cy: float, za: float, w: float, d: float, h: float, rz: float, mat: String, part: String = "brick_1x1",
		face: bool = false, props: Dictionary = {}, tilt: int = 0) -> int:
	var yaw := fposmod(rz + (180.0 if face else 0.0), 360.0)
	var size := Vector3i(maxi(1, _c(w)), maxi(1, _c(h)), maxi(1, _c(d)))
	if tilt == 1 or tilt == 3:   # lying flat, front up (3) or down (1): local (w, d, thin)
		size = Vector3i(maxi(1, _c(w)), maxi(1, _c(d)), maxi(1, _c(h)))
	var q := roundi(yaw / 90.0)
	var gx := cx / C
	var gz := -cy / C
	var oy := _c(z0 + za)
	if absf(yaw - q * 90.0) < 0.5:
		var span := BlockKit.rotated_size(size, q % 4, tilt)
		return _put(Vector3i(roundi(gx - span.x * 0.5), oy, roundi(gz - span.z * 0.5)), part, mat, q % 4, tilt, size, props)
	var p := props.duplicate()
	p["yaw"] = yaw
	var sp := BlockKit.span_of(size, 0, tilt, yaw)
	# A turned brick's cells are only approximate (centres inside it, with a small margin), so turned pieces laid
	# against each other in layers would be refused though their real shapes only touch. The layout keeps them apart.
	g._bulk_loading = true
	var id := _put(Vector3i(roundi(gx - sp.x * 0.5), oy, roundi(gz - sp.z * 0.5)), part, mat, 0, tilt, size, p)
	g._bulk_loading = false
	return id


## A print panel facing direction phi (degrees in Blender's plan, 0 = +X, 90 = +Y), centred at (cx, cy, zc).
func prt(cx: float, cy: float, zc: float, w: float, h: float, phi: float, cell: String, sheet: String = "ship_screen") -> int:
	return pc(cx, cy, zc - h * 0.5, w, 0.1, h, phi + 90.0, "pr_black", "print_panel", false, {"sheet": sheet, "cell": cell})


## Upright cylinder centred on (cx, cy), diameter dm.
func cy_(cx: float, cy: float, za: float, zb: float, dm: float, mat: String) -> int:
	var n := maxi(1, _c(dm))
	return _put(Vector3i(roundi(cx / C - n * 0.5), _c(z0 + za), roundi(-cy / C - n * 0.5)), "pillar_1x2", mat, 0, 0,
		Vector3i(n, maxi(1, _c(zb - za)), n))


func prop(id: String, cx: float, cy: float, rz: float, za: float = 0.0) -> int:
	var part := BlockKit.get_part(id)
	var yaw := fposmod(rz + 180.0, 360.0)   # props face their kit +Z; chairs here are given the way they face
	var span := BlockKit.span_of(BlockKit.part_cells(part, C), 0, 0, yaw)
	return _put(Vector3i(roundi(cx / C - span.x * 0.5), _c(z0 + za), roundi(-cy / C - span.z * 0.5)), id, "", 0, 0, Vector3i.ZERO, {"yaw": yaw})


## The ship's high-back chair (the Blender build's chair()): steel pedestal, padded seat and back, arm rests.
## rz turns it like the authored chairs (it faces its local +y).
func chair(cx: float, cy: float, rz: float, col: String = "pr_burgundy", trim: String = "pr_walnut_dk", za: float = 0.0) -> void:
	var c := Vector2(cx, cy)
	var r := deg_to_rad(rz)
	var at := func(lx: float, ly: float) -> Vector2: return c + Vector2(lx, ly).rotated(r)
	cy_(cx, cy, za, za + 0.1, 0.44, "pr_steel_lt")
	cy_(cx, cy, za + 0.1, za + 0.4, 0.12, "pr_steel_lt")
	var p: Vector2 = at.call(0.0, 0.02)
	pc(p.x, p.y, za + 0.4, 0.52, 0.5, 0.1, rz, "pr_rib_dk")
	pc(p.x, p.y, za + 0.5, 0.48, 0.46, 0.1, rz, col, "panel")
	p = at.call(0.0, -0.24)
	pc(p.x, p.y, za + 0.6, 0.5, 0.1, 0.6, rz, col, "panel")
	p = at.call(0.0, -0.35)
	pc(p.x, p.y, za + 0.5, 0.54, 0.1, 0.8, rz, "pr_rib_dk")
	p = at.call(0.0, -0.35)
	pc(p.x, p.y, za + 1.3, 0.4, 0.1, 0.1, rz, trim)
	for sx: float in [-1.0, 1.0]:
		p = at.call(sx * 0.3, 0.0)
		pc(p.x, p.y, za + 0.5, 0.08, 0.4, 0.2, rz, trim)


## Ring band about Blender centre (cx, cy), radii r0..r1, between Blender plan angles b0..b1 (degrees, b0 < b1),
## from curved-wall quarters.
func arc(cx: float, cy: float, r0: float, r1: float, za: float, zb: float, b0: float, b1: float, mat: String) -> void:
	# Godot plan angle (from +X toward +Z) is minus Blender's.
	var g0 := -b1
	var g1 := -b0
	var R := _c(r1)
	var thick := maxi(1, _c(r1 - r0))
	var ccx := roundi(cx / C)
	var ccz := roundi(-cy / C)
	var lo := g0
	while lo < g1 - 0.01:
		var a := fposmod(lo + 0.0001, 360.0)
		var qa := floori(a / 90.0)          # Godot quarter 0..3 = [0,90), [90,180), [180,270), [270,360)
		var hi := minf(g1, lo + (90.0 - (a - qa * 90.0)))
		var u0 := a - qa * 90.0
		var u1 := u0 + (hi - lo)
		var rot: int = [0, 3, 2, 1][qa]
		var off: Vector2i = [Vector2i(0, 0), Vector2i(-R, 0), Vector2i(-R, -R), Vector2i(0, -R)][qa]
		# in the unrotated quarter the angle runs from +X (0) to +Z (90); each rot turns that quarter onto Godot's
		_put(Vector3i(ccx + off.x, _c(z0 + za), ccz + off.y), "arc_wall", mat, rot, 0, Vector3i(R, maxi(1, _c(zb - za)), R),
			{"thick": thick, "from": clampf(u0, 0.0, 90.0), "to": clampf(u1, 0.0, 90.0)})
		lo = hi


## Fills cells whose centres pass `inside(x, y)` (Blender metres) over x0..x1, y0..y1, as row bricks merged where
## consecutive rows match.
func fill(inside: Callable, x0: float, x1: float, y0: float, y1: float, za: float, zb: float, mat: String, step: float = 0.1) -> void:
	var n := maxi(1, roundi(step / C))
	var open := {}   # "i0|i1" -> [j0, j1]
	var j := floori(y0 / C)
	var jend := ceili(y1 / C)
	var rows: Array = []
	while j < jend:
		var y := (float(j) + n * 0.5) * C
		var runs: Array = []
		var i := floori(x0 / C)
		var s := -99999
		while i <= ceili(x1 / C):
			var ok := i < ceili(x1 / C) and bool(inside.call((float(i) + 0.5) * C, y))
			if ok and s == -99999:
				s = i
			elif not ok and s != -99999:
				runs.append("%d|%d" % [s, i])
				s = -99999
			i += 1
		rows.append([j, runs])
		j += n
	var done: Array = []
	for r: Array in rows:
		var here := {}
		for k: String in r[1]:
			here[k] = true
			if open.has(k) and int((open[k] as Array)[1]) == int(r[0]):
				(open[k] as Array)[1] = int(r[0]) + n
			else:
				if open.has(k):
					done.append([k, open[k]])
				open[k] = [int(r[0]), int(r[0]) + n]
		for k: String in open.keys():
			if not here.has(k):
				done.append([k, open[k]])
				open.erase(k)
	for k: String in open.keys():
		done.append([k, open[k]])
	for it: Array in done:
		var f := String(it[0]).split("|")
		var jr: Array = it[1]
		bb(int(f[0]) * C, int(f[1]) * C, int(jr[0]) * C, int(jr[1]) * C, za, zb, mat)


static func oct_pts(rx: float, ry: float, ch: float = 0.26) -> Array:
	var dx := rx * ch
	var dy := ry * ch
	return [Vector2(-rx + dx, -ry), Vector2(rx - dx, -ry), Vector2(rx, -ry + dy), Vector2(rx, ry - dy),
		Vector2(rx - dx, ry), Vector2(-rx + dx, ry), Vector2(-rx, ry - dy), Vector2(-rx, -ry + dy)]


static func in_oct(x: float, y: float, rx: float, ry: float) -> bool:
	if rx <= 0.0 or ry <= 0.0:
		return false
	var dx := rx * 0.26
	var dy := ry * 0.26
	var ax := absf(x)
	var ay := absf(y)
	return ax <= rx and ay <= ry and (ax - (rx - dx)) / dx + (ay - (ry - dy)) / dy <= 1.0


func in_shaft(x: float, y: float, lip: float) -> bool:
	return x < lip and absf(y) < SHAFT_Y


# ------------------------------------------------------------------ build

func _build() -> void:
	for d: int in DECKS.keys():
		deck = d
		z0 = float(DECKS[d][0])
		_deck_floor(d)
		_ceiling(d)
		_deck_walls(d)
		_portal(d)
		if d < 5:
			_deck_sign(d)
	z0 = 0.0
	_spine()
	deck = 1
	z0 = 0.0
	_room1()
	deck = 2
	z0 = 3.8
	_room2()
	deck = 3
	z0 = 7.6
	_room3()
	deck = 4
	z0 = 11.4
	_room4()
	deck = 5
	z0 = 15.2
	_room5()
	# Where the scene puts the player on each deck (TNGShipInteriorScene._spawn_player_at_deck), for the builder.
	for p: Vector3 in [Vector3(-1.8, 1.2, 0.0), Vector3(2.8, 0.0, 3.8), Vector3(-1.2, -0.2, 7.6), Vector3(-1.4, -0.4, 11.4), Vector3(0.0, -1.35, 15.2)]:
		z0 = p.z
		pc(p.x, p.y, 0.1 if p.z > 15.0 else 0.0, 0.1, 0.1, 0.1, 0.0, "glow_blue", "spawn", false, {"who": "player"})


## Deck slab: graphite sub-floor, then the finish layer: outer border, steel trim, carpet or grate, and (decks 1-2)
## the carpet island, (3-5) the inlaid band; the lift landing lip as grate. The shaft stays open above deck 1.
func _deck_floor(d: int) -> void:
	var rx: float = DECKS[d][1]
	var ry: float = DECKS[d][2]
	var lip := -6.4 if d == 1 else -5.15
	var shaft := func(x: float, y: float) -> bool: return in_shaft(x, y, lip)
	var room := func(x: float, y: float) -> bool: return in_oct(x, y, rx, ry) and not (x < SHAFT_X1 and absf(y) < SHAFT_Y + 0.21)
	var landing := func(x: float, y: float) -> bool: return x >= lip and x < SHAFT_X1 + 0.3 and absf(y) < SHAFT_Y
	fill(func(x: float, y: float) -> bool: return (room.call(x, y) or landing.call(x, y)) and not shaft.call(x, y),
		-rx - 1.0, rx, -ry, ry, -0.2, -0.1, "pr_graphite")
	var carpet: String = {1: "pr_grate", 2: "pr_grate", 3: "pr_carpet_teal", 4: "pr_carpet_bridge", 5: "pr_carpet_bridge"}[d]
	var border := "pr_graphite" if d < 3 else "pr_rib_dk"
	var track := func(x: float, y: float) -> bool: return d == 2 and x >= -3.2 and x < 3.6 and y >= -3.4 and y < -1.2
	var in_land := func(x: float, y: float) -> bool: return landing.call(x, y) or (x < SHAFT_X1 + 0.3 and absf(y) < SHAFT_Y) or track.call(x, y)
	fill(func(x: float, y: float) -> bool: return room.call(x, y) and not in_oct(x, y, rx - 0.9, ry - 0.9) and not in_land.call(x, y),
		-rx, rx, -ry, ry, -0.1, 0.0, border)
	fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - 0.9, ry - 0.9) and not in_oct(x, y, rx - 1.0, ry - 1.0) and not in_land.call(x, y),
		-rx, rx, -ry, ry, -0.1, 0.0, "pr_steel_lt")
	if d <= 2:
		var isl := 2.1
		fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - 1.0, ry - 1.0) and not in_oct(x, y, rx - isl, ry - isl) and not in_land.call(x, y),
			-rx, rx, -ry, ry, -0.1, 0.0, carpet)
		fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - isl, ry - isl) and not in_oct(x, y, rx - isl - 0.1, ry - isl - 0.1) and not track.call(x, y),
			-rx, rx, -ry, ry, -0.1, 0.0, "pr_hazard" if d == 2 else "pr_steel_lt")
		var inner := "pr_carpet_teal" if d == 1 else "pr_grate"
		if d == 2:
			# cargo track under the six game crates: graphite bed, three steel rails, hazard edges (all flush)
			fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - isl - 0.1, ry - isl - 0.1) and not track.call(x, y),
				-rx, rx, -ry, ry, -0.1, 0.0, inner)
			for yy: float in [-3.4, -1.3]:
				bb(-3.2, 3.6, yy, yy + 0.1, -0.1, 0.0, "pr_hazard")
			for yy: float in [-3.3, -1.4]:
				bb(-3.2, 3.6, yy, yy + 0.1, -0.1, 0.0, "pr_graphite")
			for band: Array in [[-3.2, -3.0, "pr_graphite"], [-3.0, -2.9, "pr_steel"], [-2.9, -2.4, "pr_graphite"],
					[-2.4, -2.3, "pr_steel"], [-2.3, -1.7, "pr_graphite"], [-1.7, -1.6, "pr_steel"], [-1.6, -1.4, "pr_graphite"]]:
				bb(-3.2, 3.6, band[0], band[1], -0.1, 0.0, band[2])
		else:
			fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - isl - 0.1, ry - isl - 0.1), -rx, rx, -ry, ry, -0.1, 0.0, inner)
	else:
		var b0 := 1.35
		fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - 1.0, ry - 1.0) and not in_oct(x, y, rx - b0, ry - b0) and not in_land.call(x, y),
			-rx, rx, -ry, ry, -0.1, 0.0, carpet)
		fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - b0, ry - b0) and not in_oct(x, y, rx - b0 - 0.1, ry - b0 - 0.1),
			-rx, rx, -ry, ry, -0.1, 0.0, "pr_brass" if d == 4 else "pr_teal_lt")
		var cmd := func(x: float, y: float) -> bool: return d == 5 and absf(x) < 1.7 and y > -2.2 and y < 1.0
		fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - b0 - 0.1, ry - b0 - 0.1) and not cmd.call(x, y),
			-rx, rx, -ry, ry, -0.1, 0.0, carpet)
		if d == 5:
			bb(-1.7, 1.7, -2.2, 1.0, -0.1, 0.0, carpet)
	# landing: grate from the lip to the doorway, hazard nosing on the lip
	var nose := lip - 0.1 if d == 1 else lip
	fill(func(x: float, y: float) -> bool: return in_land.call(x, y) and room.call(x, y) or (landing.call(x, y) and x >= nose + 0.1),
		lip, SHAFT_X1 + 0.3, -SHAFT_Y, SHAFT_Y, -0.1, 0.0, "pr_grate")
	if d > 1:
		bb(lip, lip + 0.1, -SHAFT_Y, SHAFT_Y, -0.1, 0.0, "pr_hazard")


## Ceiling: soffit round the walls, rib edge, warm/white light cove, then the dark centre with lit coffers.
func _ceiling(d: int) -> void:
	var rx: float = DECKS[d][1]
	var ry: float = DECKS[d][2]
	var warm := d == 3 or d == 4
	var cove := "neon_warm" if warm else "neon_white"
	var no_shaft := func(x: float, y: float) -> bool: return not (x < SHAFT_X1 + 0.3 and absf(y) < 1.45)
	fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx + 0.1, ry + 0.1) and not in_oct(x, y, rx - 0.98, ry - 0.98) and no_shaft.call(x, y),
		-rx - 0.2, rx + 0.2, -ry - 0.2, ry + 0.2, 3.4, 3.6, "pr_wall_lo")
	fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - 0.98, ry - 0.98) and not in_oct(x, y, rx - 1.08, ry - 1.08) and no_shaft.call(x, y),
		-rx, rx, -ry, ry, 3.3, 3.6, PAINT[d][2])
	fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - 1.08, ry - 1.08) and not in_oct(x, y, rx - 1.28, ry - 1.28),
		-rx, rx, -ry, ry, 3.5, 3.6, cove)
	# coffers
	var rows: Array = []
	var wc: float = {1: 0.95, 2: 0.95, 3: 1.15, 4: 1.0, 5: 0.5}[d]
	var span := rx - 1.75
	if d == 5:
		rows = [[-2.35, 2.2], [2.1, 2.6]]
	else:
		rows = [[-1.95, 2.0 * span * 0.86], [0.0, 2.0 * span], [1.95, 2.0 * span * 0.86]]
		if d == 1:
			rows.pop_front()   # the reactor rises through it
	var lit: Array = []
	for r: Array in rows:
		var y: float = r[0]
		var L: float = r[1]
		lit.append(Rect2(-L * 0.5, y - wc * 0.5, L, wc))
	var round_light := func(x: float, y: float) -> bool: return d == 5 and Vector2(x, y + 0.2).length() < 1.65
	var reactor := func(x: float, y: float) -> bool: return d == 1 and Vector2(x, y + 2.5).length() < 1.45
	var in_lit := func(x: float, y: float) -> bool:
		for rc: Rect2 in lit:
			if rc.grow(0.15).has_point(Vector2(x, y)):
				return true
		return false
	fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx - 1.28, ry - 1.28) and not in_lit.call(x, y) and not round_light.call(x, y) and not reactor.call(x, y),
		-rx, rx, -ry, ry, 3.5, 3.6, "pr_ceil")
	for rc: Rect2 in lit:
		var n := maxi(2, roundi(rc.size.x / 1.35))
		var pw := rc.size.x / float(n)
		# frame round the coffer, ribs between panels, panels
		bb(rc.position.x - 0.1, rc.end.x + 0.1, rc.position.y - 0.1, rc.position.y, 3.4, 3.6, "pr_rib")
		bb(rc.position.x - 0.1, rc.end.x + 0.1, rc.end.y, rc.end.y + 0.1, 3.4, 3.6, "pr_rib")
		for i in n:
			var xa := rc.position.x + pw * i
			bb(xa - 0.1 if i == 0 else xa, xa + 0.1 if i == 0 else xa + 0.1, rc.position.y, rc.end.y, 3.45, 3.6, "pr_rib")
			bb(xa + 0.1, xa + pw, rc.position.y, rc.end.y, 3.5, 3.6, "pr_ceiling_light" if d != 3 else "neon_warm")
		bb(rc.end.x, rc.end.x + 0.1, rc.position.y, rc.end.y, 3.45, 3.6, "pr_rib")
	if d < 5:
		# service runs between the coffer rows (the working decks show pipes, the living decks a vent duct)
		for s: float in [-1.0, 1.0]:
			var y := s * 0.975
			if d == 1 and s < 0.0:
				continue   # the reactor cap is here
			if d <= 2:
				bb(-span, span, y - 0.2, y - 0.1, 3.3, 3.5, "pr_steel")
				bb(-span, span, y - 0.05, y + 0.05, 3.35, 3.5, "pr_orange" if d == 1 else "pr_steel_lt")
				bb(-span, span, y + 0.1, y + 0.2, 3.3, 3.5, "pr_rib_dk")
			else:
				bb(-span, span, y - 0.15, y + 0.15, 3.4, 3.5, "pr_wall_lo")
				for x: float in ([-span * 0.6, 0.0, span * 0.6] if d == 3 else []):
					pc(x, y, 3.3, 0.44, 0.2, 0.1, 0.0, "pr_black", "print_panel", false, {"sheet": "ship_detail", "cell": "vent"}, 1)
	if d == 5:
		# round command light over the chair, and the roof this deck never had
		cy_(0.0, -0.2, 3.5, 3.6, 3.2, "pr_rib")
		cy_(0.0, -0.2, 3.4, 3.5, 3.0, "pr_rib_dk")
		cy_(0.0, -0.2, 3.3, 3.4, 2.7, "neon_white")
		cy_(0.0, -0.2, 3.2, 3.3, 1.7, "pr_rib_dk")
		cy_(0.0, -0.2, 3.1, 3.2, 0.8, "neon_warm")
		fill(func(x: float, y: float) -> bool: return in_oct(x, y, rx + 0.11, ry + 0.11) and no_shaft.call(x, y),
			-rx - 0.2, rx + 0.2, -ry - 0.2, ry + 0.2, 3.6, 3.8, "pr_graphite")


# ------------------------------------------------------------------ walls

## A wall frame: centre c of the run, plan angle rz (degrees) of its local +x; local +y points into the room.
func frame_of(p0: Vector2, p1: Vector2) -> Array:
	var u := (p1 - p0).normalized()
	var n_in := Vector2(-u.y, u.x)
	if n_in.dot(-(p0 + p1) * 0.5) < 0.0:
		n_in = -n_in
	var xdir := Vector2(n_in.y, -n_in.x)
	var start := p0 if xdir.dot(u) > 0.0 else p1
	return [start, xdir, n_in, rad_to_deg(atan2(xdir.y, xdir.x))]


## Piece in a wall frame: local x along the wall from `org`, local y into the room.
func wl(fr: Array, lx: float, ly: float, za: float, w: float, d: float, h: float, mat: String, part: String = "brick_1x1",
		face: bool = false, props: Dictionary = {}) -> int:
	var org: Vector2 = fr[0]
	var p: Vector2 = org + (fr[1] as Vector2) * lx + (fr[2] as Vector2) * ly
	return pc(p.x, p.y, za, w, d, h, float(fr[3]), mat, part, face, props)


func wprint(fr: Array, lx: float, ly: float, zc: float, w: float, h: float, cell: String, sheet: String = "ship_screen") -> int:
	return wl(fr, lx, ly, zc - h * 0.5, w, 0.1, h, "pr_black", "print_panel", true, {"sheet": sheet, "cell": cell})


func wall_run(d: int, si: int, p0: Vector2, p1: Vector2, kinds: Array) -> void:
	var fr := frame_of(p0, p1)
	var xdir: Vector2 = fr[1]
	var L := p0.distance_to(p1)
	var ks := kinds if xdir.dot(p1 - p0) > 0.0 else kinds.duplicate()
	if xdir.dot(p1 - p0) <= 0.0:
		ks.reverse()
	# inset like the authored bays: the wall surface is 0.11 m in from the octagon
	fr[0] = (fr[0] as Vector2) + (fr[2] as Vector2) * 0.11
	var n := ks.size()
	var w := L / float(n)
	# hull skin behind each stretch of solid bays, stopping short of the corners (the corner rib covers the joint)
	var i0 := 0
	while i0 < n:
		if ks[i0] == "window":
			i0 += 1
			continue
		var i1 := i0
		while i1 + 1 < n and ks[i1 + 1] != "window":
			i1 += 1
		var a := w * i0 + (0.2 if i0 == 0 else 0.0)
		var b := w * (i1 + 1) - (0.2 if i1 == n - 1 else 0.0)
		wl(fr, (a + b) * 0.5, -0.15, 0.0, b - a, 0.2, WALL_H, "pr_rib_dk")
		i0 = i1 + 1
	for i in n:
		seed_i = si * 10 + i
		var cx := w * (i + 0.5)
		var k: String = ks[i]
		var bw := w - 0.3 if k != "window" else w - 0.14
		if i == 0 or i == n - 1:
			bw -= 0.15   # room for the corner rib
			cx += 0.075 if i == 0 else -0.075
		if n == 1:
			cx = w * 0.5
		_bay(fr, cx, bw, k, d)
	for i in range(1, n):
		var cx := w * i
		if ks[i - 1] == "open" or ks[i] == "open":
			continue
		if ks[i - 1] == "window" and ks[i] == "window":
			wl(fr, cx, 0.05, 0.3, 0.14, 0.2, 2.9, "pr_graphite")    # mullion
		else:
			_rib(fr, cx, d)


## Structural rib against the wall, sweeping out toward the ceiling.
func _rib(fr: Array, cx: float, d: int) -> void:
	var rib: String = PAINT[d][2]
	var accent := "pr_graphite" if d == 5 else "pr_rib_dk"
	wl(fr, cx, 0.15, 0.0, 0.2, 0.3, 0.4, rib)
	wl(fr, cx, 0.1, 0.4, 0.2, 0.2, 2.0, rib)
	wl(fr, cx, 0.25, 0.4, 0.06, 0.1, 2.0, accent)
	wl(fr, cx, 0.2, 2.4, 0.2, 0.4, 0.5, rib)
	wl(fr, cx, 0.3, 2.9, 0.2, 0.6, 0.5, rib)
	if seed_i % 2 == 1:
		wl(fr, cx, 0.4, 1.1, 0.06, 0.1, 0.4, "pr_orange" if d <= 2 else "pr_steel_lt")   # grab bar


func _bay(fr: Array, cx: float, w: float, kind: String, d: int) -> void:
	if kind == "open":
		return
	var wall: String = PAINT[d][0]
	var wall2: String = PAINT[d][1]
	var warm := d == 3 or d == 4
	# kick plate with a floor light, shared by every solid bay
	wl(fr, cx, 0.1, 0.0, w, 0.2, 0.1, "pr_rib_dk")
	wl(fr, cx, 0.1, 0.1, w - 0.1, 0.2, 0.1, "neon_white" if not warm else "neon_warm")
	wl(fr, cx, 0.1, 0.2, w, 0.2, 0.2, "pr_rib_dk")
	if kind == "window":
		wl(fr, cx, 0.15, 0.4, w, 0.3, 0.6, wall2)                          # sill
		wl(fr, cx, 0.35, 0.9, w, 0.1, 0.1, "pr_steel_lt")                   # sill rail
		wl(fr, cx, 0.0, 1.0, w, 0.1, 1.9, "pr_glass")
		wl(fr, cx, 0.1, 2.9, w, 0.4, 0.5, wall2)                            # header
		wl(fr, cx, 0.25, 2.8, w - 0.1, 0.1, 0.1, "neon_warm" if warm else "neon_white")
		return
	var top_l := 2.5
	# overhead lockers with a cove light under them
	wl(fr, cx, 0.2, 2.6, w, 0.4, 0.8, wall2)
	wl(fr, cx, 0.45, 2.7, w, 0.1, 0.5, wall)
	wl(fr, cx, 0.2, top_l, w - 0.1, 0.3, 0.1, "neon_warm" if warm else "neon_white")
	match kind:
		"pad", "screen":
			wl(fr, cx, 0.05, 0.4, w, 0.1, 2.1, wall)
			var n := 2 if w > 1.1 else 1
			var pw := (w - 0.1) / float(n)
			for i in n:
				var x := cx - w * 0.5 + 0.05 + pw * (i + 0.5)
				if kind == "pad":
					wl(fr, x, 0.15, 0.7, pw - 0.05, 0.1, 0.6, PADS[d], "panel")
					wl(fr, x, 0.15, 1.45, pw - 0.05, 0.1, 0.6, PADS[d], "panel")
				else:
					wl(fr, x, 0.15, 0.7, pw - 0.05, 0.1, 0.5, PADS[d], "panel")
			if kind == "pad":
				wl(fr, cx, 0.25, 1.35, w - 0.2, 0.1, 0.1, "pr_orange" if d <= 2 else "pr_steel_lt")
				wprint(fr, cx, 0.15, 2.25, w - 0.3, 0.1, ["bandA", "bandB", "bandC"][seed_i % 3])
			else:
				var sw := minf(w - 0.34, 1.25)
				wl(fr, cx, 0.15, 1.3, w - 0.1, 0.1, 0.9, "pr_rib_dk")
				wprint(fr, cx, 0.25, 1.78, sw, sw * 0.5, SCREENS[d][seed_i % 2])
				wprint(fr, cx, 0.25, 1.4, sw * 0.8, 0.1, ["keysA", "keysB", "keysC"][seed_i % 3])
		"panel":
			wl(fr, cx, 0.05, 0.4, w, 0.1, 2.1, wall)
			var n := 2 if w > 1.1 else 1
			var pw := (w - 0.1) / float(n)
			for i in n:
				var x := cx - w * 0.5 + 0.05 + pw * (i + 0.5)
				wl(fr, x, 0.15, 0.4, pw - 0.05, 0.1, 0.9, wall2, "panel")
				wl(fr, x, 0.15, 1.4, pw - 0.05, 0.1, 1.0, wall, "panel")
				var t: String = ["hatch", "darkhatch", "vent", "hatch", "label_b", ""][(seed_i + i) % 6]
				if t != "":
					var s := 0.46 if t != "label_b" else 0.34
					wprint(fr, x, 0.25, 0.85, s, s if t.ends_with("hatch") else s * 0.5, t, "ship_detail")
		"locker":
			wl(fr, cx, 0.05, 0.4, w, 0.1, 2.1, "pr_rib_dk")
			var n := maxi(1, roundi(w / 0.62))
			var pw := (w - 0.08) / float(n)
			for i in n:
				var x := cx - w * 0.5 + 0.04 + pw * (i + 0.5)
				wl(fr, x, 0.15, 0.4, pw - 0.05, 0.1, 2.0, wall2, "panel")
				wprint(fr, x, 0.25, 1.62, pw - 0.14, 1.1, "locker", "ship_detail")
		"pipes":
			wl(fr, cx, 0.05, 0.4, w, 0.1, 2.1, "pr_black2")
			for s: float in [-1.0, 1.0]:
				wl(fr, cx + s * (w * 0.5 - 0.05), 0.2, 0.4, 0.1, 0.2, 2.1, "pr_rib_dk")
			var pipes := ["pr_steel", "pr_orange", "pr_steel_lt", "pr_rib_dk"]
			var k := 0
			var x := cx - w * 0.5 + 0.2
			while x < cx + w * 0.5 - 0.6:
				wl(fr, x, 0.2, 0.4, 0.1, 0.1, 2.1, pipes[(k + seed_i) % pipes.size()], "pillar_1x2")
				x += 0.2
				k += 1
			var bx := cx + w * 0.5 - 0.35
			wl(fr, bx, 0.15, 1.4, 0.34, 0.1, 0.44, "pr_graphite")
			wprint(fr, bx, 0.25, 1.62, 0.28, 0.3, "board", "ship_detail")
			wl(fr, bx, 0.25, 1.25, 0.1, 0.1, 0.1, "neon_amber")
		"console":
			wl(fr, cx, 0.05, 0.4, w, 0.1, 2.1, wall)
			var cw := minf(w - 0.1, 1.7)
			_console_at(fr, cx, 0.1, cw, SCREENS[d][seed_i % 2], ["keysA", "keysB", "keysC"][seed_i % 3], 2.0)
		"suit":
			wl(fr, cx, 0.05, 0.4, w, 0.1, 2.1, "pr_black2")
			var n := maxi(1, int(w / 0.72))
			var pw := (w - 0.1) / float(n)
			for i in n:
				var x := cx - w * 0.5 + 0.05 + pw * (i + 0.5)
				wprint(fr, x, 0.15, 1.32, minf(0.8, pw - 0.16), 1.75, "suit", "ship_detail")
				wl(fr, x, 0.3, 0.4, pw - 0.12, 0.2, 0.1, "pr_graphite")
				wl(fr, x, 0.35, 1.1, pw - 0.12, 0.1, 0.1, "pr_orange")
		"net":
			wl(fr, cx, 0.05, 0.4, w, 0.1, 2.1, "pr_rib_dk")
			for row: Array in [[0.45, "pr_bluecase"], [1.05, "pr_tan"], [1.65, "pr_olive"]]:
				wl(fr, cx, 0.2, row[0], w - 0.16, 0.2, 0.5, row[1], "panel")
			for zz: float in [0.7, 1.3, 1.9]:
				wl(fr, cx, 0.35, zz, w - 0.12, 0.1, 0.1, "pr_orange")


## Console: desk with sloped LCARS top, screen and keys on the wall above. Local frame as the bays.
func _console_at(fr: Array, cx: float, ly: float, cw: float, scr: String, keys: String, h: float) -> void:
	wl(fr, cx, ly + 0.45, 0.0, cw, 0.5, 0.8, "pr_rib")
	wl(fr, cx, ly + 0.45, 0.8, cw, 0.5, 0.2, "pr_black", "slope_1x1", true)
	wl(fr, cx, ly + 0.15, 1.0, cw, 0.1, minf(h - 0.9, 1.1), "pr_rib_dk")
	wprint(fr, cx, ly + 0.25, 1.6, cw * 0.62, cw * 0.31, scr)
	wprint(fr, cx, ly + 0.3, 1.15, cw * 0.8, 0.1, keys)


func _deck_walls(d: int) -> void:
	var rx: float = DECKS[d][1]
	var ry: float = DECKS[d][2]
	var pts := oct_pts(rx, ry)
	for si in 8:
		var p0: Vector2 = pts[si]
		var p1: Vector2 = pts[(si + 1) % 8]
		if si == 6:
			var y1 := 1.31 if d < 5 else 1.42
			var wing: Array = WINGS[d]
			wall_run(d, 6, p0, Vector2(p0.x, y1), wing)
			var back := wing.duplicate()
			back.reverse()
			wall_run(d, 8, Vector2(p0.x, -y1), p1, back)
			continue
		if d == 2 and si == 2:
			_airlock_wall(p0, p1)
			continue
		wall_run(d, si, p0, p1, WALLS[d][si])
	# corner posts behind the joints (the wall skins stop short of the corners)
	for p: Vector2 in pts:
		var dirv := (-p).normalized()
		var c := p - dirv * 0.1
		pc(c.x, c.y, 0.0, 0.5, 0.3, WALL_H, rad_to_deg(atan2(dirv.y, dirv.x)) - 90.0, "pr_rib_dk")
		var r := p + dirv * 0.16
		pc(r.x, r.y, 0.0, 0.16, 0.12, 2.9, rad_to_deg(atan2(dirv.y, dirv.x)) - 90.0, PAINT[d][2])


func _airlock_wall(p0: Vector2, p1: Vector2) -> void:
	var rx: float = DECKS[2][1]
	wall_run(2, 2, p0, Vector2(rx, -1.65), ["panel", "suit"])
	wall_run(2, 9, Vector2(rx, 1.65), p1, ["suit", "panel"])
	# frame: local x along +y, local y toward -x (into the room), wall face at x = rx - 0.11
	var fr := [Vector2(rx - 0.11, 0.0), Vector2(0.0, 1.0), Vector2(-1.0, 0.0), 90.0]
	wl(fr, 0.0, -0.15, 0.0, 3.3, 0.2, WALL_H, "pr_rib_dk")
	for s: float in [-1.0, 1.0]:
		wl(fr, s * 1.425, 0.25, 0.0, 0.45, 0.4, WALL_H, "pr_rib")
		wl(fr, s * 1.12, 0.3, 0.4, 0.1, 0.1, 1.9, "neon_amber")
		wl(fr, s * 1.42, 0.5, 1.75, 0.1, 0.1, 0.44, "pr_orange")
	wl(fr, 0.0, 0.25, 2.7, 2.4, 0.5, WALL_H - 2.7, "pr_rib")
	wprint(fr, 0.0, 0.55, 3.06, 2.2, 0.275, "sign_airlock")
	for s: float in [-1.0, 1.0]:
		wl(fr, s * 0.6, 0.05, 0.0, 1.19, 0.1, 2.7, "pr_orange")
		wl(fr, s * 0.6, 0.15, 1.45, 0.98, 0.1, 1.06, "pr_steel_lt", "panel")
		wl(fr, s * 0.6, 0.15, 0.1, 0.98, 0.1, 1.16, "pr_steel_lt", "panel")
		wprint(fr, s * 0.6, 0.25, 2.06, 0.4, 0.4, "darkhatch", "ship_detail")
		wprint(fr, s * 0.6, 0.25, 0.22, 0.96, 0.12, "hazard", "ship_detail")
	wl(fr, 0.0, 0.15, 0.1, 0.1, 0.1, 2.4, "neon_cyan")
	wl(fr, -0.95, 0.55, 2.7, 0.2, 0.1, 0.1, "neon_red")
	wl(fr, 0.95, 0.55, 2.7, 0.2, 0.1, 0.1, "neon_green")


## Lift doorway at x = -4.5 on every deck: framed pillars, header with the LIFT sign, deck numbers, amber edge lights.
func _portal(d: int) -> void:
	var xf := -4.5 if d < 5 else -4.4
	for s: float in [-1.0, 1.0]:
		bb(xf - 0.14, xf + 0.2, s * 1.09, s * 1.42, 0.0, WALL_H, "pr_rib")
		bb(xf + 0.2, xf + 0.3, s * 1.18, s * 1.34, 0.4, 2.1, "pr_rib_dk")
		bb(xf + 0.1, xf + 0.2, s * 1.09 - s * 0.1, s * 1.09, 0.3, 2.1, "neon_amber")
		prt(xf + 0.35, s * 1.26, 1.72, 0.15, 0.15, 0.0, "num%d" % d)
	bb(xf - 0.14, xf + 0.3, -0.99, 0.99, 2.5, WALL_H, "pr_rib")
	prt(xf + 0.35, 0.0, 2.87, 1.72, 0.215, 0.0, "sign_lift")


func _deck_sign(d: int) -> void:
	var ry: float = DECKS[d][2]
	var sx := 1.6 if d == 2 or d == 4 else 0.0
	var y := ry - 1.40
	pc(sx, y + 0.05, 3.03, 2.7, 0.1, 0.36, 0.0, "pr_black")
	prt(sx, y - 0.05, 3.21, 2.4, 0.3, -90.0, "sign_d%d" % d)
	for k: float in [-1.0, 1.0]:
		pc(sx + k, y + 0.05, 3.39, 0.1, 0.1, 0.11, 0.0, "pr_graphite")


## Lift and ladder shaft to port, x -6.39 .. -4.5, full height, open between the decks.
func _spine() -> void:
	var top := DH * 5.0 + 0.2
	bb(SHAFT_X0 - 0.2, SHAFT_X0, -SHAFT_Y - 0.2, SHAFT_Y + 0.2, 0.0, top, "pr_rib_dk")
	for d: int in DECKS.keys():
		var zb: float = DECKS[d][0]
		var rx: float = DECKS[d][1]
		for s: float in [-1.0, 1.0]:
			var y0 := s * SHAFT_Y
			var y1 := s * (SHAFT_Y + 0.2)
			# shaft side and lift alcove wall, this deck's floor to the next (floors and ceilings leave the band free)
			bb(SHAFT_X0, SHAFT_X1 - 0.14, y0, y1, zb, zb + DH if d < 5 else top, "pr_wall_lo")
			# frames and hand-holds inside the shaft
			for zz: float in [0.0, 1.3, 2.5]:
				bb(-6.3, -4.6, y0 - s * 0.1, y0, zb + zz + 0.1, zb + zz + 0.2, "pr_rib_dk")
			prt(-5.3, s * (SHAFT_Y - 0.11), zb + 2.0, 0.56, 0.56, -s * 90.0, "num%d" % d)
		bb(SHAFT_X0, SHAFT_X0 + 0.1, -0.25, 0.25, zb + 3.5, zb + 3.6, "neon_amber" if d % 2 == 1 else "neon_cyan")
		for s: float in [-1.0, 1.0]:
			bb(SHAFT_X0, SHAFT_X0 + 0.1, s * 0.8, s * 0.9, zb + 0.4, zb + 3.2, "neon_cyan")
		for py: Array in [[-0.7, "pr_steel"], [0.7, "pr_orange"], [0.55, "pr_steel_lt"]]:
			bb(SHAFT_X0, SHAFT_X0 + 0.1, py[0] - 0.05, py[0] + 0.05, zb, zb + DH, py[1])
	# ladder close to the back wall
	var lx := SHAFT_X0 + 0.2
	for y: float in [-0.36, 0.36]:
		bb(lx - 0.05, lx + 0.05, y - 0.05, y + 0.05, 0.0, top - 0.1, "pr_steel_lt")
	var z := 0.3
	var k := 0
	while z < top - 0.4:
		bb(lx - 0.05, lx + 0.05, -0.31, 0.31, z, z + 0.1, "pr_hazard" if k % 12 == 0 else "pr_steel_lt")
		z += 0.32
		k += 1
	bb(SHAFT_X0, SHAFT_X1 + 0.3, -SHAFT_Y - 0.2, SHAFT_Y + 0.2, top, top + 0.2, "pr_ceil")
	bb(-5.85, -4.95, -0.6, 0.6, top - 0.1, top, "pr_ceiling_light")


# ------------------------------------------------------------------ rooms

func _room1() -> void:
	# Reactor at (0, -2.5): stepped graphite base, steel collars, plasma column (neon_core, pulsed by the game),
	# lit chamber drum, cap, floor glow ring, injector lines over head height to the hull.
	var rcx := 0.0
	var rcy := -2.5
	arc(rcx, rcy, 1.75, 1.85, 0.0, 0.1, 0.0, 360.0, "neon_cyan")
	cy_(rcx, rcy, 0.0, 0.2, 3.3, "pr_graphite")
	cy_(rcx, rcy, 0.2, 0.5, 2.8, "pr_graphite")
	cy_(rcx, rcy, 0.5, 0.6, 2.36, "pr_steel_lt")
	cy_(rcx, rcy, 0.6, 0.8, 1.84, "pr_graphite")
	cy_(rcx, rcy, 0.8, 0.9, 1.44, "pr_steel_lt")
	cy_(rcx, rcy, 0.9, 1.4, 1.2, "neon_core")
	cy_(rcx, rcy, 1.4, 1.5, 1.96, "pr_rib_dk")
	cy_(rcx, rcy, 1.5, 2.2, 2.32, "pr_rib_dk")
	cy_(rcx, rcy, 2.2, 2.3, 1.96, "pr_rib_dk")
	cy_(rcx, rcy, 2.3, 2.8, 1.2, "neon_core")
	cy_(rcx, rcy, 2.8, 2.9, 1.44, "pr_steel_lt")
	for i in 3:
		var zz := 2.9 + 0.2 * i
		cy_(rcx, rcy, zz, zz + 0.2 if i < 2 else 3.6, lerpf(1.84, 2.72, float(i) / 2.0), "pr_graphite")
	# lit slots round the drum
	for k in 8:
		if k == 0 or k == 4:
			continue
		var a := k * 45.0
		var p := Vector2(rcx, rcy) + Vector2.from_angle(deg_to_rad(a)) * 1.2
		pc(p.x, p.y, 1.6, 0.5, 0.1, 0.5, a - 90.0, "neon_cyan")
	for s: float in [-1.0, 1.0]:
		bb(s * 1.2, s * 1.3, rcy - 0.26, rcy + 0.26, 1.6, 2.1, "pr_graphite")
		bb(s * 1.3, s * 1.4, rcy - 0.32, rcy + 0.32, 1.53, 2.17, "pr_steel")
		bb(s * 1.4, s * 1.74, rcy - 0.26, rcy + 0.26, 1.6, 2.1, "pr_graphite")
		bb(s * 1.74, s * 2.26, rcy - 0.26, rcy + 0.26, 1.6, 2.62, "pr_graphite")
		var xs := [1.74, 2.55, 2.69, 3.53, 3.67, 4.53, 4.67, 4.8]
		for i in range(xs.size() - 1):
			var flange := i % 2 == 1
			bb(s * float(xs[i]), s * float(xs[i + 1]), rcy - (0.32 if flange else 0.26), rcy + (0.32 if flange else 0.26),
				2.54 if flange else 2.62, 3.18 if flange else 3.1, "pr_steel" if flange else "pr_graphite")
		for x: float in [3.11, 4.1]:
			bb(s * x - 0.3, s * x + 0.3, rcy - 0.2, rcy + 0.2, 3.1, 3.2, "neon_pink")
		bb(s * 2.9 - 0.05, s * 2.9 + 0.05, rcy + 0.35, rcy + 0.45, 3.0, 3.4, "pr_orange")
		bb(s * 4.8, s * 2.95, rcy + 0.35, rcy + 0.45, 2.9, 3.0, "pr_orange")
	pc(rcx, rcy + 1.5, 3.1, 1.9, 0.1, 0.3, 0.0, "pr_black")
	prt(rcx, rcy + 1.6, 3.25, 1.7, 0.2125, 90.0, "sign_core")
	# Situation table at (0, 1.35)
	var ty := 1.35
	bb(-0.62, 0.62, ty - 1.0, ty + 1.0, 0.0, 0.2, "pr_graphite")
	bb(-0.56, 0.56, ty - 0.94, ty + 0.94, 0.2, 0.6, "pr_rib")
	bb(-0.8, 0.8, ty - 1.2, ty + 1.2, 0.6, 0.8, "pr_rib")
	bb(-0.94, 0.94, ty - 1.34, ty + 1.34, 0.8, 0.9, "pr_steel_lt")
	bb(-0.9, 0.9, ty - 1.3, ty + 1.3, 0.9, 1.0, "pr_rib")
	pc(0.0, ty + 0.62, 1.0, 1.14, 0.57, 0.1, 180.0, "pr_black", "print_panel", false, {"sheet": "ship_screen", "cell": "systems"}, 3)
	pc(0.0, ty - 0.62, 1.0, 1.14, 0.57, 0.1, 0.0, "pr_black", "print_panel", false, {"sheet": "ship_screen", "cell": "reactor"}, 3)
	pc(0.0, ty, 1.0, 1.2, 0.5, 0.1, 0.0, "pr_black")
	cy_(0.0, ty, 1.1, 1.2, 0.6, "pr_rib")
	cy_(0.0, ty, 1.2, 1.3, 0.4, "neon_cyan")
	# working clutter against the walls
	pc(-3.9, 3.3, 0.0, 0.8, 0.6, 0.55, 45.8, "pr_bluecase", "panel")
	pc(4.05, 3.15, 0.4, 1.2, 0.55, 0.1, -43.0, "pr_steel")
	for sx: float in [-0.5, 0.5]:
		for sy: float in [-0.2, 0.2]:
			var p := Vector2(4.05, 3.15) + Vector2(sx, sy).rotated(deg_to_rad(-43.0))
			pc(p.x, p.y, 0.0, 0.1, 0.1, 0.4, -43.0, "pr_graphite")
	pc(3.85, 3.32, 0.5, 0.44, 0.26, 0.22, -43.0, "pr_red", "panel")
	for b: Array in [[4.55, -3.3, "pr_olive"], [4.3, -3.62, "pr_orange"]]:
		cy_(b[0], b[1], 0.0, 1.2, 0.34, b[2])
		cy_(b[0], b[1], 1.2, 1.4, 0.1, "pr_steel_lt")


func _room2() -> void:
	# trade console facing aft, under a gantry carrying the TRADE sign
	var fr := [Vector2(-1.8, 2.94) + Vector2(1.1, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, -1.0), 180.0]
	fr[0] = Vector2(-1.8, 2.94)
	_console_at(fr, 0.0, 0.0, 2.2, "cargo", "keysA", 1.5)
	for s: float in [-1.0, 1.0]:
		bb(-1.8 + s * 1.2 - 0.05, -1.8 + s * 1.2 + 0.05, 2.87, 2.97, 0.1, 2.8, "pr_rib_dk")
		bb(-1.8 + s * 1.2 - 0.12, -1.8 + s * 1.2 + 0.12, 2.8, 3.04, 0.0, 0.1, "pr_graphite")
		bb(-1.8 + s * 1.2 - 0.05, -1.8 + s * 1.2 + 0.05, 2.47, 2.87, 2.7, 2.8, "pr_rib_dk")
	bb(-3.15 + 0.2, -0.45 - 0.2, 2.47, 2.67, 2.4, 2.8, "pr_rib_dk")
	prt(-1.8, 2.42, 2.6, 2.2, 0.275, -90.0, "sign_trade")
	bb(-2.9, -0.7, 2.5, 2.6, 2.3, 2.4, "neon_warm")
	# secured freight
	pc(3.55, 3.05, 0.0, 1.1, 0.9, 0.9, -44.7, "pr_tan", "panel")
	pc(3.55, 3.05, 0.9, 0.8, 0.7, 0.6, -40.1, "pr_bluecase", "panel")
	pc(2.35, 3.85, 0.0, 0.9, 0.8, 0.75, 0.0, "pr_olive", "panel")
	pc(-3.45, -3.2, 0.0, 1.0, 0.9, 1.0, 43.0, "pr_mustard", "panel")
	var bc := Vector2(3.85, -3.15)
	var cols := ["pr_red", "pr_bluecase", "pr_mustard"]
	var k := 0
	for o: Vector2 in [Vector2(-0.36, 0.0), Vector2(0.36, 0.0), Vector2(0.0, 0.46)]:
		var p := bc + o.rotated(deg_to_rad(-44.7))
		cy_(p.x, p.y, 0.0, 0.95, 0.6, cols[k])
		k += 1
	# hand truck by the fore wall
	pc(0.9, 4.2, 0.0, 0.5, 0.34, 0.1, 5.7, "pr_steel")
	for s: float in [-0.2, 0.2]:
		pc(0.9 + s, 4.4, 0.1, 0.1, 0.1, 1.05, 5.7, "pr_orange")


func _room3() -> void:
	# Bar at (-0.8, -2.4): cream body, burgundy pads, walnut top, brass foot rail, warm under-light; stools in front
	var bx := -0.8
	var by := -2.4
	bb(bx - 1.8, bx + 1.8, by - 0.4, by + 0.36, 0.0, 1.0, "pr_cream")
	for i in 6:
		var x := bx - 1.5 + i * 0.6
		bb(x - 0.27, x + 0.27, by + 0.36, by + 0.46, 0.3, 0.8, "pr_burgundy")
	bb(bx - 1.8, bx + 1.8, by + 0.36, by + 0.46, 0.9, 1.0, "neon_warm")
	bb(bx - 1.92, bx + 1.92, by - 0.52, by + 0.52, 1.0, 1.1, "pr_walnut")
	bb(bx - 1.7, bx + 1.7, by + 0.5, by + 0.6, 0.15, 0.25, "pr_brass")
	for b: Array in [[-1.3, "pr_green"], [-1.15, "pr_brass"], [1.1, "pr_bluecase"]]:
		cy_(bx + float(b[0]), by - 0.2, 1.1, 1.4, 0.1, b[1])
	for x: float in [-1.2, -0.4, 0.4, 1.2]:
		prop("prop_stool", bx + x, by + 0.98, 90.0)
	# galley wall aft: replicator alcoves, bottle shelves, counter, GALLEY sign
	var gy := -4.76
	bb(bx - 1.85, bx + 1.85, gy + 0.03, gy + 0.43, 0.2, 2.5, "pr_wall2")
	for x: float in [-0.72, 0.72]:
		bb(bx + x - 0.55, bx + x + 0.55, gy + 0.43, gy + 0.53, 1.06, 1.98, "pr_rib_dk")
		prt(bx + x, gy + 0.6, 1.48, 0.86, 0.6, 90.0, "galley")
		bb(bx + x - 0.35, bx + x + 0.35, gy + 0.53, gy + 0.63, 1.8, 1.9, "neon_cyan")
		bb(bx + x - 0.42, bx + x + 0.42, gy + 0.53, gy + 0.83, 1.0, 1.1, "pr_steel_lt")
	for x: float in [-1.56, 1.56]:
		bb(bx + x - 0.23, bx + x + 0.23, gy + 0.43, gy + 0.53, 0.95, 2.05, "pr_walnut_dk")
		for zz: float in [1.0, 1.34, 1.68]:
			bb(bx + x - 0.22, bx + x + 0.22, gy + 0.53, gy + 0.73, zz, zz + 0.1, "pr_walnut")
			for i in 3:
				cy_(bx + x - 0.12 + i * 0.12, gy + 0.63, zz + 0.1, zz + 0.3, 0.1, ["pr_green", "pr_brass", "pr_red"][(i + int(zz * 3)) % 3])
	bb(bx - 1.8, bx + 1.8, gy + 0.43, gy + 0.63, 0.2, 0.8, "pr_cream")
	for i in 4:
		prt(bx - 1.35 + i * 0.9, gy + 0.68, 0.5, 0.8, 0.46, 90.0, "hatch", "ship_detail")
	bb(bx - 1.88, bx + 1.88, gy + 0.43, gy + 0.73, 0.8, 0.9, "pr_walnut")
	bb(bx - 1.65, bx + 1.65, gy + 0.43, gy + 0.53, 2.5, 2.9, "pr_rib_dk")
	prt(bx, gy + 0.58, 2.7, 2.3, 0.2875, 90.0, "sign_galley")
	bb(bx - 1.65, bx + 1.65, gy + 0.53, gy + 0.63, 2.4, 2.5, "neon_warm")
	# sofa under the starboard windows, facing -x
	var sx := 3.05
	var sy := 0.4
	bb(sx - 0.4, sx + 0.5, sy - 1.65, sy + 1.65, 0.0, 0.1, "pr_rib_dk")
	bb(sx - 0.5, sx - 0.4, sy - 1.65, sy + 1.65, 0.0, 0.1, "neon_white")
	bb(sx - 0.5, sx + 0.5, sy - 1.65, sy + 1.65, 0.1, 0.25, "pr_rib_dk")
	for i in 3:
		var y := sy - 1.06 + i * 1.06
		bb(sx - 0.44, sx + 0.24, y - 0.51, y + 0.51, 0.25, 0.45, "pr_teal", "panel")
		bb(sx + 0.24, sx + 0.5, y - 0.51, y + 0.51, 0.25, 0.9, "pr_teal", "panel")
	for s: float in [-1.0, 1.0]:
		bb(sx - 0.5, sx + 0.5, sy + s * 1.65, sy + s * 1.81, 0.0, 0.65, "pr_rib")
		bb(sx - 0.45, sx + 0.45, sy + s * 1.65, sy + s * 1.81, 0.65, 0.75, "pr_walnut")
	pc(sx - 0.1, sy - 1.3, 0.45, 0.4, 0.14, 0.4, 101.0, "pr_mustard", "panel")
	pc(sx - 0.1, sy + 1.28, 0.45, 0.4, 0.14, 0.4, 76.0, "pr_burgundy", "panel")
	# ops table at (1.35, 0.4) with four chairs
	cy_(1.35, 0.4, 0.0, 0.1, 1.04, "pr_graphite")
	bb(1.05, 1.65, 0.0, 0.8, 0.1, 0.7, "pr_graphite")
	bb(0.65, 2.05, -0.76, 1.56, 0.7, 0.8, "pr_walnut")
	bb(0.71, 1.99, -0.7, 1.5, 0.8, 0.9, "pr_brass")
	pc(1.35, 0.88, 0.9, 0.98, 0.49, 0.1, 0.0, "pr_black", "print_panel", false, {"sheet": "ship_screen", "cell": "nav"}, 3)
	pc(1.35, -0.08, 0.9, 0.98, 0.49, 0.1, 180.0, "pr_black", "print_panel", false, {"sheet": "ship_screen", "cell": "chart"}, 3)
	for c: Array in [[0.28, -0.15, -90.0], [0.28, 0.95, -90.0], [1.35, -1.18, 0.0], [1.35, 1.98, 180.0]]:
		chair(c[0], c[1], float(c[2]))
	for p: Vector2 in [Vector2(3.5, 3.25), Vector2(-3.55, 3.2), Vector2(3.6, -3.1)]:
		prop("prop_potted_plant", p.x, p.y, 0.0)
	# low games table with two chairs
	cy_(-2.2, 2.6, 0.0, 0.1, 0.6, "pr_steel_lt")
	cy_(-2.2, 2.6, 0.1, 0.6, 0.14, "pr_steel_lt")
	cy_(-2.2, 2.6, 0.6, 0.7, 0.96, "pr_walnut")
	for a: float in [0.5, 3.5]:
		var p := Vector2(-2.2, 2.6) + Vector2.from_angle(a) * 0.95
		chair(p.x, p.y, rad_to_deg(a) + 90.0, "pr_teal", "pr_rib_dk")


func _room4() -> void:
	# sickbay divider at x = 0 with two glass panes
	for y: Array in [[-2.34, -0.87], [-0.73, 0.74]]:
		bb(-0.11, 0.11, y[0], y[1], 0.0, 1.0, "pr_wall")
		bb(-0.14, 0.14, y[0], y[1], 1.0, 1.1, "pr_steel_lt")
		bb(-0.05, 0.05, y[0], y[1], 1.1, 2.3, "pr_glass")
		bb(-0.12, 0.12, y[0], y[1], 2.3, 2.4, "pr_rib")
		bb(-0.08, 0.08, y[0], y[1], 2.4, WALL_H, "pr_wall2")
	for y: Array in [[-2.5, -2.34], [-0.87, -0.73], [0.74, 0.9]]:
		bb(-0.15, 0.15, y[0], y[1], 0.0, WALL_H, "pr_rib")
	# biobed
	var bx := -1.85
	bb(bx - 0.46, bx + 0.46, -3.1, -1.0, 0.0, 0.2, "pr_rib")
	bb(bx - 0.37, bx + 0.37, -2.9, -1.2, 0.2, 0.5, "pr_rib")
	bb(bx - 0.55, bx + 0.55, -3.19, -0.91, 0.5, 0.7, "pr_wall")
	bb(bx - 0.49, bx + 0.49, -3.1, -1.0, 0.7, 0.8, "pr_sheet", "panel")
	bb(bx - 0.31, bx + 0.31, -3.05, -2.7, 0.8, 0.9, "pr_sheet", "panel")
	bb(bx - 0.51, bx + 0.51, -2.15, -1.05, 0.8, 0.9, "pr_blanket", "panel")
	bb(bx - 0.4, bx + 0.4, -0.9, -0.8, 0.5, 0.6, "neon_cyan")
	# scanner headboard, overhead arm
	bb(bx - 0.95, bx + 0.95, -3.52, -3.26, 0.3, 2.3, "pr_rib")
	prt(bx - 0.4, -3.2, 1.66, 0.7, 0.7, 90.0, "bio")
	prt(bx + 0.4, -3.2, 1.8, 0.72, 0.36, 90.0, "systems")
	prt(bx + 0.4, -3.2, 1.46, 0.72, 0.16, 90.0, "keysB")
	bb(bx - 0.85, bx + 0.85, -3.26, -3.16, 0.9, 1.0, "pr_steel_lt")
	bb(bx - 1.05, bx + 1.05, -3.52, -3.32, 2.5, 2.94, "pr_rib_dk")
	prt(bx, -3.27, 2.72, 1.9, 0.2375, 90.0, "sign_med")
	bb(bx - 0.06, bx + 0.06, -3.3, -2.2, 2.3, 2.42, "pr_steel_lt")
	cy_(bx, -2.22, 2.1, 2.3, 0.68, "pr_wall")
	cy_(bx, -2.22, 2.0, 2.1, 0.56, "neon_white")
	# med cabinet facing aft
	var my := 3.12
	bb(bx - 1.15, bx + 1.15, my - 0.14, my + 0.38, 0.0, 2.4, "pr_wall2")
	for i in 4:
		bb(bx - 1.05 + i * 0.53, bx - 0.57 + i * 0.53, my - 0.24, my - 0.14, 0.15, 0.81, "pr_wall", "panel")
	bb(bx - 1.15, bx + 1.15, my - 0.36, my - 0.14, 0.9, 1.0, "pr_steel_lt")
	prt(bx + 0.52, my - 0.19, 1.62, 0.84, 0.84, -90.0, "bio")
	bb(bx - 1.06, bx - 0.06, my - 0.3, my - 0.14, 1.11, 2.09, "pr_black2")
	for zz: float in [1.16, 1.48, 1.8]:
		bb(bx - 1.03, bx - 0.09, my - 0.38, my - 0.3, zz - 0.05, zz + 0.05, "pr_steel_lt")
		for i in 5:
			cy_(bx - 0.95 + i * 0.18, my - 0.34, zz + 0.05, zz + 0.2, 0.1, ["pr_white", "pr_green", "pr_red", "pr_bluecase", "pr_brass"][i])
	prt(bx, my - 0.19, 2.28, 0.22, 0.22, -90.0, "aid", "ship_detail")
	prop("prop_stool", -3.35, 1.85, 0.0)
	# crew bunks: two berths in a housing open to port
	var hx := 2.55
	var hy := -1.6
	var H := 2.9
	bb(hx + 0.63, hx + 0.77, hy - 1.3, hy + 1.3, 0.0, H, "pr_wall")
	for s: float in [-1.0, 1.0]:
		bb(hx - 0.72, hx + 0.63, hy + s * 1.18, hy + s * 1.3, 0.0, H, "pr_wall")
		bb(hx - 0.8, hx - 0.72, hy + s * 1.15, hy + s * 1.33, 0.0, H, "pr_rib")
	for b: Array in [[0.0, 0.3], [1.4, 1.5], [H - 0.1, H + 0.3]]:
		bb(hx - 0.72, hx + 0.63, hy - 1.18, hy + 1.18, b[0], b[1], "pr_wall2")
	for zz: float in [0.3, 1.5]:
		bb(hx - 0.7, hx + 0.6, hy - 1.16, hy + 1.16, zz, zz + 0.1, "pr_sheet", "panel")
		bb(hx - 0.3, hx + 0.6, hy - 1.1, hy - 0.7, zz + 0.1, zz + 0.2, "pr_sheet", "panel")
		bb(hx - 0.7, hx + 0.6, hy - 0.46, hy + 1.14, zz + 0.1, zz + 0.2, "pr_blanket", "panel")
		bb(hx + 0.53, hx + 0.63, hy - 0.95, hy + 0.55, zz + 0.85, zz + 0.95, "pr_rib_dk")
		bb(hx + 0.43, hx + 0.53, hy - 0.9, hy + 0.5, zz + 0.85, zz + 0.95, "neon_warm")
		prt(hx + 0.58, hy + 0.55, zz + 0.66, 0.34, 0.255, 180.0, "photo", "ship_detail")
		prt(hx + 0.58, hy - 0.55, zz + 0.56, 0.5, 0.2, 180.0, "books", "ship_detail")
		bb(hx - 0.7, hx - 0.6, hy - 1.14, hy - 0.86, zz + 0.2, zz + 1.1, "pr_burgundy")
	for k in 5:
		bb(hx - 0.89, hx - 0.79, hy + 0.86, hy + 1.12, 0.4 + k * 0.28, 0.5 + k * 0.28, "pr_steel_lt")
	bb(hx - 0.9, hx - 0.8, hy - 1.1, hy + 1.1, H + 0.1, H + 0.5, "pr_rib_dk")
	prt(hx - 0.95, hy, H + 0.3, 1.9, 0.2375, 180.0, "sign_bunk")
	# captain's desk at (1.95, 1.85) and its chair
	var dx := 1.95
	var dy := 1.85
	for s: float in [-1.0, 1.0]:
		bb(dx + s * 0.58 - 0.23, dx + s * 0.58 + 0.23, dy - 0.39, dy + 0.39, 0.0, 0.8, "pr_walnut")
		for k in 3:
			bb(dx + s * 0.58 - 0.07, dx + s * 0.58 + 0.07, dy - 0.49, dy - 0.39, 0.25 + k * 0.24, 0.3 + k * 0.24, "pr_brass")
	bb(dx - 0.36, dx + 0.36, dy + 0.25, dy + 0.35, 0.1, 0.7, "pr_walnut")
	bb(dx - 0.9, dx + 0.9, dy - 0.48, dy + 0.48, 0.8, 0.9, "pr_walnut")
	bb(dx - 0.65, dx + 0.65, dy - 0.28, dy + 0.1, 0.9, 0.9001, "pr_green")
	bb(dx - 0.05, dx + 0.15, dy + 0.15, dy + 0.3, 0.9, 1.1, "pr_steel_lt")
	pc(dx + 0.08, dy + 0.22, 1.1, 0.7, 0.1, 0.38, 180.0, "pr_black")
	prt(dx + 0.08, dy + 0.12, 1.29, 0.66, 0.33, -90.0, "chart")
	cy_(dx - 0.66, dy + 0.18, 0.9, 1.2, 0.1, "pr_brass")
	cy_(dx - 0.66, dy + 0.18, 1.2, 1.3, 0.32, "pr_green")
	chair(dx, 0.98, 0.0)
	prop("prop_potted_plant", 3.55, 2.95, 0.0)
	# display shelf on the fore wall
	bb(0.65, 2.15, 4.4, 4.5, 1.0, 2.1, "pr_walnut_dk")
	for zz: float in [1.0, 1.46, 1.92]:
		bb(0.65, 2.15, 4.2, 4.4, zz, zz + 0.1, "pr_walnut")
	prt(1.04, 4.15, 1.2, 0.7, 0.2, -90.0, "books", "ship_detail")
	prt(1.7, 4.15, 1.66, 0.7, 0.2, -90.0, "books", "ship_detail")
	prt(1.02, 4.35, 1.73, 0.3, 0.3, -90.0, "mural", "ship_detail")
	cy_(1.82, 4.3, 1.1, 1.3, 0.14, "pr_brass")
	cy_(1.52, 4.3, 1.1, 1.3, 0.2, "pr_bluecase")


func _room5() -> void:
	# aft banks, angled
	for b: Array in [[-1.85, -3.25, -18.0, "systems", "keysA"], [0.0, -3.55, 0.0, "nav", "keysB"], [1.85, -3.25, 18.0, "reactor", "keysC"]]:
		var a := deg_to_rad(float(b[2]))
		var c := Vector2(b[0], b[1])
		var xdir := Vector2.from_angle(a)
		var n_in := Vector2(-xdir.y, xdir.x)
		var fr := [c - n_in * 0.3, xdir, n_in, float(b[2])]
		wl(fr, 0.0, -0.22, 0.0, 1.74, 0.4, 3.1, "pr_wall_lo")
		_console_at(fr, 0.0, 0.0, 1.74, b[3], b[4], 2.16)
		wl(fr, 0.0, 0.35, 2.3, 1.74, 0.6, 0.8, "pr_d5_wall2")
		wl(fr, 0.0, 0.5, 2.2, 1.5, 0.2, 0.1, "neon_warm")
		wprint(fr, 0.0, 0.65, 2.86, 1.3, 0.1, ["bandA", "bandB", "bandC"][int(float(b[0]) > -1.0) + int(float(b[0]) > 1.0)])
	bb(-1.6, 1.6, -3.2, -3.05, 3.1, 3.4, "pr_rib_dk")
	prt(0.0, -2.95, 3.25, 2.6, 0.325, 90.0, "sign_d5")
	# raised command floor (0.1) with a lit edge
	var cy0 := -0.62
	bb(-1.6, 1.6, cy0 - 1.48, cy0 + 1.48, 0.0, 0.1, "pr_carpet_teal")
	for s: float in [-1.0, 1.0]:
		bb(s * 1.6, s * 1.7, cy0 - 1.48, cy0 + 1.48, 0.0, 0.1, "neon_cyan")
	bb(-1.7, 1.7, cy0 + 1.48, cy0 + 1.58, 0.0, 0.1, "neon_cyan")
	# command chair (seat at the BridgeStation spot, 0.085 over the raised floor)
	var chy := -0.43
	cy_(0.0, chy, 0.1, 0.2, 0.88, "pr_graphite")
	cy_(0.0, chy, 0.2, 0.4, 0.36, "pr_graphite")
	bb(-0.4, 0.4, chy - 0.35, chy + 0.39, 0.4, 0.5, "pr_rib_dk")
	bb(-0.31, 0.31, chy - 0.3, chy + 0.38, 0.5, 0.6, "pr_burgundy", "panel")
	bb(-0.38, 0.38, chy - 0.5, chy - 0.36, 0.4, 1.3, "pr_rib_dk")
	bb(-0.3, 0.3, chy - 0.36, chy - 0.26, 0.6, 1.25, "pr_burgundy", "panel")
	bb(-0.28, 0.28, chy - 0.5, chy - 0.4, 1.3, 1.4, "pr_walnut_dk")
	bb(-0.1, 0.1, chy - 0.6, chy - 0.5, 0.75, 0.85, "neon_amber")
	for s: float in [-1.0, 1.0]:
		bb(s * 0.36, s * 0.52, chy - 0.3, chy + 0.36, 0.4, 0.7, "pr_rib")
		bb(s * 0.37, s * 0.51, chy - 0.29, chy + 0.17, 0.7, 0.8, "pr_walnut_dk")
		pc(s * 0.44, chy + 0.28, 0.7, 0.17, 0.24, 0.1, 0.0, "pr_black", "print_panel", false,
			{"sheet": "ship_screen", "cell": "keysA" if s < 0.0 else "keysB"}, 3)
	# horseshoe rail behind the chair, clear of the arrival spot (0, -1.35)
	arc(0.0, cy0 + 0.1, 1.8, 1.9, 0.1, 1.0, 192.0, 348.0, "pr_cream")
	arc(0.0, cy0 + 0.1, 1.7, 2.0, 1.0, 1.1, 192.0, 348.0, "pr_walnut")
	for i in [5, 8, 11]:
		var a := deg_to_rad(192.0 + (348.0 - 192.0) * float(i) / 16.0)
		var p := Vector2(0.0, cy0 + 0.1) + Vector2.from_angle(a) * 1.85
		pc(p.x, p.y, 1.1, 0.54, 0.2, 0.1, rad_to_deg(a) + 90.0, "pr_black", "print_panel", false,
			{"sheet": "ship_screen", "cell": ["keysA", "keysB", "keysC"][i % 3]}, 3)
	# helm and ops desks; operators sit aft of them facing fore
	for spec: Array in [[-1.0, "chart", "keysB"], [1.0, "tactical", "keysA"]]:
		var s: float = spec[0]
		var c := Vector2(s * 0.92, 1.5)
		var rz := rad_to_deg(s * 0.10)
		var xdir := Vector2.from_angle(deg_to_rad(rz))
		var fr := [c, xdir, Vector2(-xdir.y, xdir.x), rz]
		wl(fr, 0.0, 0.1, 0.0, 1.2, 0.6, 0.8, "pr_rib")
		wl(fr, 0.0, 0.45, 0.1, 1.1, 0.1, 0.1, "neon_white")
		wl(fr, 0.0, 0.0, 0.8, 1.3, 0.8, 0.1, "pr_walnut")
		pc(c.x, c.y - 0.05, 0.9, 1.16, 0.58, 0.1, 0.0, "pr_black", "print_panel", false, {"sheet": "ship_screen", "cell": spec[1]}, 3)
		pc(c.x, c.y + 0.35, 0.9, 1.06, 0.16, 0.1, 0.0, "pr_black", "print_panel", false, {"sheet": "ship_screen", "cell": spec[2]}, 3)
		chair(s * 0.92, 0.7, rad_to_deg(s * 0.06), "pr_burgundy", "pr_graphite", 0.1)
	# projector for the game's hologram at (0, 1.48, 1.32)
	cy_(0.0, 1.48, 0.0, 0.1, 0.4, "pr_graphite")
	cy_(0.0, 1.48, 0.1, 0.8, 0.24, "pr_graphite")
	cy_(0.0, 1.48, 0.8, 0.9, 0.38, "pr_steel_lt")
	cy_(0.0, 1.48, 0.9, 1.0, 0.28, "neon_cyan")
