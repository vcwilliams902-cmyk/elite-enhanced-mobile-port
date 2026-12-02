extends SceneTree

## Builds "Promenade Bay" as a block design (res://data/blueprints/promenade_bay.2kbp): the enclosed promenade of
## tools/build_promenade_interior_v2_blender.py, re-planned for bricks. Bricks turn in quarter turns, so the round
## plan becomes square rings with a chamfered (octagonal) glass wall:
##   centre      Starport Lounge: octagonal bar, back-bar column with signs, balcony at gallery height
##   atrium      open ring with ramps up to the gallery, planters, benches, lamps
##   shop ring   square band 18..27.5 m out: four shops a side on the ground, two big units a side upstairs on the
##               4.5 m gallery, a 10 m corridor through the middle of each side (N to Berth 0, E to the train,
##               S main entrance, W), solid back-of-house corners, roof at 9 m; the repair tower rises at the NE corner
##   concourse   cafe terrace out to the glass wall (octagon, 41 m to the flat sides), sliding doors at the four exits
## North is -Z (towards Pad 0), east +X (station wing and rail). 0.5 m grid; floor top at y = 0.
## Run: godot --headless --path . --script res://tools/make_promenade_design.gd

const C := 0.5          # grid cell, metres
const GAL := 4.5        # gallery slab bottom (top at 5.0)
const UP0 := 5.0        # upper floor
const ROOF := 9.0       # ring roof bottom
const FRONT := 18.0     # shop fronts, distance from centre
const BACK := 27.0      # back wall of the shops
const GLASS := 41.0     # glass wall, distance to its flat sides (far enough that the shop ring's corners stay inside)
const GLASS_HALF := 17.0   # half length of each flat glass side (regular octagon: 41 x tan 22.5)
const CHAMFER_STEP := 3.5  # the chamfers are a chain of diagonal pieces this big, hugging the line

const GROUND := {
	"N": [["DRYDOCK REPAIR", "shipyard", "amber"], ["PORT CLINIC", "info", "white"], ["SHIP OUTFITTER", "shipyard", "blue"], ["SPACE KONBINI", "shop", "green"]],
	"E": [["CITY POP RECORDS", "shop", "red"], ["ORBITAL OPTICS", "shop", "blue"], ["COSMO MART", "shop", "green"], ["PAD 12 COFFEE", "bar", "amber"]],
	"S": [["NOODLE BAR 88", "bar", "red"], ["LAVE BAKERY", "shop", "amber"], ["STARLIGHT ARCADE", "info", "blue"], ["HOLO PRINTS", "shop", "white"]],
	"W": [["CREW TAILOR", "shop", "amber"], ["STAR CHARTS", "info", "blue"], ["ZERO-G GYM", "info", "green"], ["FLOWER POD", "shop", "green"]],
}
const UPPER := {
	"N": [["COALITION PORT AUTHORITY", "missions", "blue"], ["DCT CUSTOMS", "info", "white"]],
	"E": [["JET ORBITAL TRANSIT", "info", "amber"], ["CREW HOSTEL", "info", "blue"]],
	"S": [["HYDRO GARDEN", "info", "green"], ["HOLO CINEMA", "info", "red"]],
	"W": [["STARPORT HOTEL", "info", "amber"], ["CREW LOUNGE", "bar", "blue"]],
}
const EXITS := {"N": "BERTH A-1 BOARDING", "E": "JET ORBITAL · TRAIN", "S": "PROMENADE BAY", "W": "WEST CONCOURSE"}

var g: BlockGrid
var failed := 0


func _initialize() -> void:
	g = BlockGrid.new()
	g.cell_m = C
	g.grid_name = "Promenade Bay"
	_build()
	var st := g.get_stats()
	print("promenade: %d pieces (%d bricks + designs), %d failed, lights %d, doors %d, signs %d, seats %d, terminals %d, spawns %d" % [
		g.bricks.size(), int(st["bricks"]), failed, g.function_points("light").size(), g.function_points("door").size(),
		g.function_points("sign").size(), g.function_points("seat").size(), g.function_points("terminal").size(),
		g.function_points("spawn").size()])
	var ref := DesignLibrary.save(DesignLibrary.make(g, "Promenade Bay", "station"), "stock")
	print("saved ", ref, " -> ", DesignLibrary.path_for("stock", "promenade_bay"))
	g.free()
	quit(1 if failed > 0 else 0)


# ------------------------------------------------------------------ helpers (all boxes in metres, min..max)

func _cells(m: float) -> int:
	return roundi(m / C)


## A brick filling the world box [x0,x1] x [y0,y1] x [z0,z1].
func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, part: String, mat: String,
		rot: int = 0, props: Dictionary = {}) -> int:
	var o := Vector3i(_cells(minf(x0, x1)), _cells(minf(y0, y1)), _cells(minf(z0, z1)))
	var span := Vector3i(_cells(absf(x1 - x0)), _cells(absf(y1 - y0)), _cells(absf(z1 - z0)))
	span = Vector3i(maxi(1, span.x), maxi(1, span.y), maxi(1, span.z))
	var id := g.place_brick(o, part, mat, rot, 0, true, BlockDrag.unrotated_size(span, rot, 0))
	if id <= 0:
		failed += 1
		push_warning("blocked: %s %s at %s span %s" % [part, mat, o, span])
	elif not props.is_empty():
		g.set_brick_props(id, props)
	return id


## A placed design (prop) with its footprint's low corner at (x, y, z) metres.
func piece(ref: String, x: float, y: float, z: float, rot: int = 0) -> void:
	if g.place_brick(Vector3i(_cells(x), _cells(y), _cells(z)), "design:" + ref, "", rot, 0) <= 0:
		failed += 1
		push_warning("blocked piece %s at %s,%s,%s" % [ref, x, y, z])


## Side frames. Local t runs along the side, d outward from a plane at distance `r` from the centre.
## Returns the world box for local ranges [t0,t1] x [d0,d1] (y passes through).
func side_box(side: String, r: float, t0: float, t1: float, d0: float, d1: float) -> Array:
	match side:
		"N":
			return [t0, t1, -(r + d1), -(r + d0)]
		"S":
			return [t0, t1, r + d0, r + d1]
		"E":
			return [r + d0, r + d1, t0, t1]
		_:
			return [-(r + d1), -(r + d0), t0, t1]


## The quarter turn that makes a part's +Z front face the centre from this side.
func facing(side: String) -> int:
	return {"N": 0, "S": 2, "E": 3, "W": 1}[side]


func sbox(side: String, r: float, t0: float, t1: float, d0: float, d1: float, y0: float, y1: float, part: String,
		mat: String, rot: int = 0, props: Dictionary = {}) -> int:
	var b := side_box(side, r, t0, t1, d0, d1)
	return box(b[0], b[1], y0, y1, b[2], b[3], part, mat, rot, props)


# ------------------------------------------------------------------ the build

func _build() -> void:
	# Deck and floors
	box(-GLASS - 1.0, GLASS + 1.0, -0.5, 0.0, -GLASS - 1.0, GLASS + 1.0, "brick_1x1", "hull_slate")
	for side: String in ["N", "E", "S", "W"]:
		_shop_side(side)
		_glass_side(side)
	_corners()
	_gallery_and_roof()
	_lounge()
	_atrium()
	_concourse()
	_tower()
	# Where people appear: the player inside the main (south) entrance facing north, NPCs round the promenade.
	box(0.0, 0.5, 0.0, 0.5, 34.0, 34.5, "spawn", "glow_blue", 0, {"who": "player"})
	for p: Vector2 in [Vector2(-13, 0), Vector2(13, 0), Vector2(0, -13), Vector2(0, 13), Vector2(-31, -8), Vector2(31, 8), Vector2(-8, 31), Vector2(8, -35)]:
		box(p.x, p.x + 0.5, 0.0, 0.5, p.y, p.y + 0.5, "spawn", "glow_blue", 0, {"who": "npc"})


## One side of the shop ring: pillars, four ground shops, the corridor, two upper units, back wall.
func _shop_side(side: String) -> void:
	var rot := facing(side)
	# Party walls (1 m) from front to back; the corridor's walls are the two middle ones. Upstairs the units are
	# twice as wide, so only the outer and corridor walls go up.
	for t0: float in [-18.0, -12.0, -6.0, 5.0, 11.0, 17.0]:
		sbox(side, FRONT, t0, t0 + 1.0, 0.0, BACK - FRONT, 0.0, GAL, "brick_1x1", "tng_beige")
	for t0: float in [-18.0, -6.0, 5.0, 17.0]:
		sbox(side, FRONT, t0, t0 + 1.0, 0.0, BACK - FRONT, UP0, ROOF, "brick_1x1", "tng_beige")
	# Back wall, below and above the gallery slab (which runs out to 27.5 m), open where the corridor goes through
	for span: Array in [[-18.0, -5.0], [5.0, 18.0]]:
		sbox(side, BACK, span[0], span[1], 0.0, 0.5, 0.0, GAL, "brick_1x1", "tng_beige")
	sbox(side, BACK, -18.0, 18.0, 0.0, 0.5, UP0, ROOF, "brick_1x1", "tng_beige")
	# Ground shops
	var names: Array = GROUND[side]
	var slots := [-17.0, -11.0, 6.0, 12.0]
	for i in 4:
		_shop_front(side, slots[i], 5.0, 0.0, names[i][0], names[i][1], names[i][2], rot)
	# Upper units over each pair
	var up: Array = UPPER[side]
	_shop_front(side, -17.0, 11.0, UP0, up[0][0], up[0][1], up[0][2], rot)
	_shop_front(side, 6.0, 11.0, UP0, up[1][0], up[1][1], up[1][2], rot)
	# Over the corridor: a lit fascia band with the side's exit named on it
	sbox(side, FRONT, -5.0, 5.0, 0.0, 0.5, 3.5, GAL, "sign_panel", "hull_slate", rot, {"text": EXITS[side], "color": "white"})
	sbox(side, FRONT, -5.0, 5.0, 0.5, 2.0, 3.0, 3.5, "light_panel", "glow_light", 0, {"color": "cool", "energy": "low"})


## A shop front `w` wide starting at t0 on the front plane, at floor y0: windows, a sliding door, its sign, a light
## inside and a counter with its terminal.
func _shop_front(side: String, t0: float, w: float, y0: float, name: String, service: String, color: String, rot: int) -> void:
	var door_w := 2.0
	var mid := t0 + w * 0.5
	sbox(side, FRONT, t0, mid - door_w * 0.5, 0.0, 0.5, y0, y0 + 0.5, "brick_1x1", "tng_beige")              # sills
	sbox(side, FRONT, mid + door_w * 0.5, t0 + w, 0.0, 0.5, y0, y0 + 0.5, "brick_1x1", "tng_beige")
	sbox(side, FRONT, t0, mid - door_w * 0.5, 0.0, 0.5, y0 + 0.5, y0 + 2.5, "brick_1x1", "glass_cyan")       # windows
	sbox(side, FRONT, mid + door_w * 0.5, t0 + w, 0.0, 0.5, y0 + 0.5, y0 + 2.5, "brick_1x1", "glass_cyan")
	sbox(side, FRONT, mid - door_w * 0.5, mid + door_w * 0.5, 0.0, 0.5, y0, y0 + 2.5, "door", "hull_slate", rot)
	sbox(side, FRONT, t0, t0 + w, 0.0, 0.5, y0 + 2.5, y0 + 3.0, "brick_1x1", "tng_beige")                    # lintel
	sbox(side, FRONT, t0, t0 + w, 0.0, 0.5, y0 + 3.0, y0 + 4.0, "sign_panel", "hull_slate", rot, {"text": name, "color": color})
	if y0 < GAL:   # upstairs the roof edge is the fascia (only 4 m to the roof)
		sbox(side, FRONT, t0, t0 + w, 0.0, 0.5, y0 + 4.0, y0 + 4.5, "brick_1x1", "lcars_amber")              # fascia
	sbox(side, FRONT, mid - 1.0, mid + 1.0, 3.0, 4.0, y0 + 3.5, y0 + 4.0, "light_panel", "glow_light", 0, {"color": "warm", "energy": "low"})
	sbox(side, FRONT, mid - 1.5, mid + 1.5, 5.5, 6.5, y0, y0 + 1.0, "brick_1x1", "tng_wood")                  # counter
	sbox(side, FRONT, mid - 1.5, mid + 1.5, 5.5, 6.5, y0 + 1.0, y0 + 1.5, "brick_1x1", "hull_white")
	sbox(side, FRONT, mid - 0.5, mid + 0.5, 6.0, 6.5, y0 + 1.5, y0 + 2.0, "terminal", "lcars_amber", rot, {"service": service})


## Back-of-house blocks in the four corners of the shop ring (both floors).
func _corners() -> void:
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(sx * FRONT, sx * (BACK + 0.5), 0.0, GAL, sz * FRONT, sz * (BACK + 0.5), "brick_1x1", "tng_beige")
			box(sx * FRONT, sx * (BACK + 0.5), UP0, ROOF, sz * FRONT, sz * (BACK + 0.5), "brick_1x1", "tng_beige")


## Gallery slab round the inner square (2 m walk + the upper shop floors), glass railing, the ring roof and fascia.
func _gallery_and_roof() -> void:
	for side: String in ["N", "E", "S", "W"]:
		# Gallery: 16..27.5 m out; N/S run the full width, E/W fit between them so nothing overlaps.
		_slab_side(side, GAL, UP0, "hull_white")
		_slab_side(side, ROOF, ROOF + 0.5, "hull_slate")
		# Glass railing on the gallery edge, with a gap where the ramp arrives (E and W sides)
		if side == "N" or side == "S":   # gaps where the bridges from the lounge balcony arrive
			sbox(side, 16.0, -16.0, -1.5, 0.0, 0.5, UP0, UP0 + 1.0, "brick_1x1", "glass_cyan")
			sbox(side, 16.0, 1.5, 16.0, 0.0, 0.5, UP0, UP0 + 1.0, "brick_1x1", "glass_cyan")
		else:
			sbox(side, 16.0, -16.0, -3.0, 0.0, 0.5, UP0, UP0 + 1.0, "brick_1x1", "glass_cyan")
			sbox(side, 16.0, 3.0, 16.0, 0.0, 0.5, UP0, UP0 + 1.0, "brick_1x1", "glass_cyan")
		# Lit fascia round the atrium under the roof edge
		sbox(side, 16.0, -16.0, 16.0, 0.0, 0.5, ROOF - 0.5, ROOF, "brick_1x1", "lcars_amber")


## One side's share of a square ring slab 16..27.5 m out, at height y0..y1 (N/S take the corners).
func _slab_side(side: String, y0: float, y1: float, mat: String) -> void:
	if side == "N" or side == "S":
		sbox(side, 16.0, -BACK - 0.5, BACK + 0.5, 0.0, BACK + 0.5 - 16.0, y0, y1, "brick_1x1", mat)
	else:
		sbox(side, 16.0, -16.0, 16.0, 0.0, BACK + 0.5 - 16.0, y0, y1, "brick_1x1", mat)


## The glass wall: a flat side with sliding doors in the middle and a sign over them, and the chamfer to the next side.
func _glass_side(side: String) -> void:
	var rot := facing(side)
	sbox(side, GLASS, -GLASS_HALF, -2.0, 0.0, 0.5, 0.0, ROOF, "brick_1x1", "glass_cyan")
	sbox(side, GLASS, 2.0, GLASS_HALF, 0.0, 0.5, 0.0, ROOF, "brick_1x1", "glass_cyan")
	sbox(side, GLASS, -2.0, 2.0, 0.0, 0.5, 0.0, 3.0, "door", "glass_cyan", rot)
	sbox(side, GLASS, -2.0, 2.0, 0.0, 0.5, 3.0, 3.5, "brick_1x1", "tng_beige")
	sbox(side, GLASS, -4.0, 4.0, -0.5, 0.0, 3.5, 4.5, "sign_panel", "hull_slate", rot, {"text": EXITS[side], "color": "amber"})
	sbox(side, GLASS, -2.0, 2.0, 0.0, 0.5, 3.5, ROOF, "brick_1x1", "glass_cyan")
	sbox(side, GLASS, -GLASS_HALF, GLASS_HALF, 0.0, 0.5, ROOF, ROOF + 0.5, "brick_1x1", "lcars_amber")
	# Chamfer to the clockwise neighbour (N->NE, E->SE, S->SW, W->NW): a chain of diagonal pieces along the line,
	# since a diagonal brick takes up its whole square.
	var sx: float = {"N": 1.0, "E": 1.0, "S": -1.0, "W": -1.0}[side]
	var sz: float = {"N": -1.0, "E": 1.0, "S": 1.0, "W": -1.0}[side]
	var rot_d := 1 if sx * sz > 0.0 else 0   # NE and SW run corner to corner as drawn; SE and NW use the other diagonal
	var a0 := GLASS_HALF
	var a1 := GLASS + 0.5
	var n := roundi((a1 - a0) / CHAMFER_STEP)
	var step := (a1 - a0) / float(n)
	for i in n:
		# Walking from the end of this flat side (along x for N/S, z for E/W) round to the next side.
		var u0 := a0 + step * float(i)
		var v0 := a1 - step * float(i + 1)
		var x0 := sx * u0 if side == "N" or side == "S" else sx * v0
		var z0 := sz * v0 if side == "N" or side == "S" else sz * u0
		var x1 := x0 + sx * step
		var z1 := z0 + sz * step
		box(x0, x1, 0.0, ROOF, z0, z1, "wall_diag", "glass_cyan", rot_d)
		box(x0, x1, ROOF, ROOF + 0.5, z0, z1, "wall_diag", "lcars_amber", rot_d)


## Starport Lounge: octagonal bar, back-bar column with its sign on four faces, stools, balcony with bridges.
func _lounge() -> void:
	# Bar counter: four straight runs and four diagonals, 1 m high with a white top on the straights.
	for side: String in ["N", "E", "S", "W"]:
		sbox(side, 4.5, -2.0, 2.0, 0.0, 0.5, 0.0, 1.0, "brick_1x1", "tng_wood")
		sbox(side, 4.5, -2.0, 2.0, 0.0, 0.5, 1.0, 1.5, "brick_1x1", "hull_white")
	for c: Array in [[2.0, 5.0, -5.0, -2.0, 0], [2.0, 5.0, 2.0, 5.0, 1], [-5.0, -2.0, 2.0, 5.0, 0], [-5.0, -2.0, -5.0, -2.0, 1]]:
		box(c[0], c[1], 0.0, 1.0, c[2], c[3], "wall_diag", "tng_wood", c[4])
	# Bar terminals and stools
	box(-0.5, 0.5, 1.5, 2.0, -5.0, -4.5, "terminal", "lcars_amber", 2, {"service": "bar"})   # on the counter top
	box(-0.5, 0.5, 1.5, 2.0, 4.5, 5.0, "terminal", "lcars_amber", 0, {"service": "bar"})
	for p: Vector2 in [Vector2(-1.5, -6.0), Vector2(1.0, -6.0), Vector2(-1.5, 5.5), Vector2(1.0, 5.5), Vector2(-6.0, -1.5), Vector2(-6.0, 1.0), Vector2(5.5, -1.5), Vector2(5.5, 1.0)]:
		box(p.x, p.x + 0.5, 0.0, 0.5, p.y, p.y + 0.5, "seat", "tng_carpet")
	# Back-bar column, its glowing collar and the sign on all four faces
	box(-1.5, 1.5, 0.0, ROOF + 0.5, -1.5, 1.5, "pillar_1x2", "hull_white")
	for side: String in ["N", "E", "S", "W"]:
		sbox(side, 1.5, -1.5, 1.5, 0.0, 0.5, 2.5, 3.0, "light_panel", "glow_light", 0, {"color": "amber", "energy": "low"})
	for side: String in ["N", "E", "S", "W"]:
		sbox(side, 1.5, -1.5, 1.5, 0.0, 0.5, 6.0, 7.0, "sign_panel", "hull_slate", facing(side), {"text": "STARPORT LOUNGE", "color": "amber"})
	# Balcony ring 6..10 m out at gallery height, glass rail, corner posts, bridges N and S to the gallery
	for side: String in ["N", "S"]:
		sbox(side, 6.0, -10.0, 10.0, 0.0, 4.0, GAL, UP0, "brick_1x1", "hull_white")
		sbox(side, 6.0, -10.0, 10.0, 0.0, 0.5, UP0, UP0 + 1.0, "brick_1x1", "glass_cyan")
		sbox(side, 10.0, -1.5, 1.5, 0.0, 6.0, GAL, UP0, "brick_1x1", "hull_white")
	for side: String in ["E", "W"]:
		sbox(side, 6.0, -6.0, 6.0, 0.0, 4.0, GAL, UP0, "brick_1x1", "hull_white")
		sbox(side, 6.0, -6.0, 6.0, 0.0, 0.5, UP0, UP0 + 1.0, "brick_1x1", "glass_cyan")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(sx * 8.5, sx * 9.5, 0.0, GAL, sz * 8.5, sz * 9.5, "pillar_1x2", "hull_white")
	for side: String in ["N", "E", "S", "W"]:
		sbox(side, 6.0, -1.0, 1.0, 1.0, 3.0, GAL - 0.5, GAL, "light_panel", "glow_light", 0, {"color": "warm", "energy": "normal"})


## Atrium: ramps up to the gallery on the E and W sides, planters, benches and lamps.
func _atrium() -> void:
	box(14.0, 16.0, 0.0, UP0, -3.0, 6.0, "slope_1x1", "hull_white", 0)     # east ramp rises to the north
	box(-16.0, -14.0, 0.0, UP0, -6.0, 3.0, "slope_1x1", "hull_white", 2)   # west ramp rises to the south
	for p: Vector2 in [Vector2(-13.5, -13.5), Vector2(12.5, -13.5), Vector2(-13.5, 12.5), Vector2(12.5, 12.5)]:
		piece("stock/planter", p.x, 0.0, p.y)
	for side: String in ["N", "S"]:
		var z := -13.0 if side == "N" else 12.5
		piece("stock/bench", -8.0, 0.0, z, 0 if side == "S" else 2)
		piece("stock/bench", 6.0, 0.0, z, 0 if side == "S" else 2)
	for p: Vector2 in [Vector2(-11.0, -11.0), Vector2(10.5, -11.0), Vector2(-11.0, 10.5), Vector2(10.5, 10.5)]:
		piece("stock/lamp_post", p.x, 0.0, p.y)


## Concourse: a cafe terrace with tables, planters, benches and lamps on each side, kiosks by the doors.
func _concourse() -> void:
	for side: String in ["N", "E", "S", "W"]:
		for t: float in [-13.0, -9.0, 8.0, 12.0]:
			var b := side_box(side, 30.0, t, t + 1.0, 0.0, 1.0)
			piece("stock/cafe_table", b[0], 0.0, b[2])
		for t: float in [-14.5, 13.0]:
			var b2 := side_box(side, 33.5, t, t + 1.0, 0.0, 1.0)
			piece("stock/planter", b2[0], 0.0, b2[2])
		for t: float in [-6.0, 5.0]:
			var b3 := side_box(side, 29.0, t, t + 1.0, 0.0, 1.0)
			piece("stock/lamp_post", b3[0], 0.0, b3[2])
		var b4 := side_box(side, 33.0, -11.0, -10.0, 0.0, 1.0)
		piece("stock/kiosk_counter", b4[0], 0.0, b4[2], facing(side))


## The repair control tower rising out of the north-east corner block.
func _tower() -> void:
	box(20.5, 25.0, ROOF + 0.5, 16.0, -25.0, -20.5, "pillar_1x2", "hull_white")
	box(20.0, 25.5, 16.0, 18.5, -25.5, -20.0, "pillar_1x2", "glass_cyan")
	box(20.0, 25.5, 18.5, 19.0, -25.5, -20.0, "pillar_1x2", "lcars_amber")
	box(21.0, 24.5, 19.0, 19.5, -24.5, -21.0, "light_panel", "glow_light", 0, {"color": "cool", "energy": "bright"})   # beacon
	box(20.5, 25.0, 12.0, 13.0, -20.0, -19.5, "sign_panel", "hull_slate", 0, {"text": "DRYDOCK CONTROL", "color": "amber"})
