class_name HexChart
extends Control

## Traveller / SWN style 1-parsec hex chart of the charted systems (visual polish pass F).
## 1 hex = 1 parsec = 3.26 LY, flat-top hexes with odd columns shifted down. Hex codes are "CCRR" (column, row),
## Sol sits at 0405. Click a hex, or move the cursor with the arrows / D-pad, to select its system (the GalaxyMap
## sidebar is the World Card). Hexes within the ship's jump range are outlined; the plotted route is dashed.
##
## Plane: catalog x (columns) and y (rows), matching the galactic plane. The 3D map is retired from the default view.

signal system_picked(star_name: String)

const PARSEC_LY := 3.26
const SOL_HEX := Vector2i(4, 5)
const SQRT3 := 1.7320508
const HEX_COLS := 7   # hexes across the view at the default size
const HEX_ROWS := 6   # hexes down the view

var systems: Dictionary = {}          # name -> star info (has "pos" in LY from Sol)
var color_fn: Callable = Callable()   # name -> Color for the star dot (set by GalaxyMap)
var selected := ""
var current := ""
var jump_range_ly := 0.0
var route_names: Array = []
var center_hex := SOL_HEX
var cursor_hex := SOL_HEX

var _hex_of: Dictionary = {}          # Vector2i -> star name (first star in that hex)
var _size := 30.0                     # circumradius of one hex in px, set in _draw


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true


## Hex for a catalog position (LY from Sol): x -> column, y -> row.
static func hex_of_pos(p: Vector3) -> Vector2i:
	return Vector2i(SOL_HEX.x + roundi(p.x / PARSEC_LY), SOL_HEX.y + roundi(p.y / PARSEC_LY))


static func hex_code(h: Vector2i) -> String:
	return "%02d%02d" % [h.x, h.y]


## Hex distance on the offset grid (odd columns shifted down): convert to cube coordinates and take the max delta.
static func hex_distance(a: Vector2i, b: Vector2i) -> int:
	var ca := _cube(a)
	var cb := _cube(b)
	return maxi(maxi(absi(ca.x - cb.x), absi(ca.y - cb.y)), absi(ca.z - cb.z))


static func _cube(h: Vector2i) -> Vector3i:
	var q := h.x
	var r := h.y - (h.x - (h.x & 1)) / 2
	return Vector3i(q, r, -q - r)


## Neighbour one step in a compass direction: "N", "S", "NE", "NW", "SE", "SW".
static func step(h: Vector2i, dir: String) -> Vector2i:
	var odd := (h.x & 1) == 1
	match dir:
		"N":
			return Vector2i(h.x, h.y - 1)
		"S":
			return Vector2i(h.x, h.y + 1)
		"NE":
			return Vector2i(h.x + 1, h.y if odd else h.y - 1)
		"SE":
			return Vector2i(h.x + 1, h.y + 1 if odd else h.y)
		"NW":
			return Vector2i(h.x - 1, h.y if odd else h.y - 1)
		"SW":
			return Vector2i(h.x - 1, h.y + 1 if odd else h.y)
	return h


func set_data(p_systems: Dictionary, order: Array) -> void:
	systems = p_systems
	_hex_of.clear()
	for n in order:
		var h := hex_of_pos((systems[n]["pos"] as Vector3))
		if not _hex_of.has(h):
			_hex_of[h] = n
	queue_redraw()


func set_state(p_selected: String, p_current: String, p_jump_ly: float, p_route: Array) -> void:
	selected = p_selected
	current = p_current
	jump_range_ly = p_jump_ly
	route_names = p_route
	if systems.has(selected):
		cursor_hex = hex_of_pos(systems[selected]["pos"] as Vector3)
	queue_redraw()


func center_on(star_name: String) -> void:
	if systems.has(star_name):
		center_hex = hex_of_pos(systems[star_name]["pos"] as Vector3)
		queue_redraw()


## Move the cursor one hex; returns the star name in that hex, or "" when the hex is empty.
func move_cursor(dir: String) -> String:
	cursor_hex = step(cursor_hex, dir)
	var m := cursor_hex - center_hex
	if absi(m.x) > HEX_COLS / 2 or absi(m.y) > HEX_ROWS / 2:
		center_hex = cursor_hex
	queue_redraw()
	return String(_hex_of.get(cursor_hex, ""))


func _hex_size() -> float:
	return minf(size.x / (1.5 * float(HEX_COLS) + 0.5), size.y / (SQRT3 * float(HEX_ROWS) + 0.5))


## Pixel centre of a hex in this control's space, with the centre hex in the middle of the view.
func _center_px(h: Vector2i, s: float) -> Vector2:
	var dc := h.x - center_hex.x
	var dr := h.y - center_hex.y
	var x := size.x * 0.5 + s * 1.5 * float(dc)
	var y := size.y * 0.5 + s * SQRT3 * (float(dr) + 0.5 * float(h.x & 1) - 0.5 * float(center_hex.x & 1))
	return Vector2(x, y)


func _hex_points(c: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var a := TAU * float(i) / 6.0
		pts.append(c + Vector2(cos(a), sin(a)) * s)
	return pts


func _draw() -> void:
	var s := _hex_size()
	_size = s
	var font := ThemeDB.fallback_font
	var jump_hexes := int(floor(jump_range_ly / PARSEC_LY))
	var reach := Vector2i(HEX_COLS / 2 + 2, HEX_ROWS / 2 + 2)

	# Grid: every hex in the view, dim slate cells; jump-range cells outlined in cyan
	for dc in range(-reach.x, reach.x + 1):
		for dr in range(-reach.y, reach.y + 1):
			var h := center_hex + Vector2i(dc, dr)
			var c := _center_px(h, s)
			if c.x < -s or c.x > size.x + s or c.y < -s or c.y > size.y + s:
				continue
			var pts := _hex_points(c, s - 1.0)
			draw_colored_polygon(pts, Color(0.10, 0.12, 0.16, 0.55))
			var in_range := current != "" and hex_distance(h, _hex_of_current()) <= jump_hexes and jump_hexes > 0
			var edge := SpaceUI.COL_CYAN if in_range else SpaceUI.COL_BORDER
			var closed := PackedVector2Array(pts)
			closed.append(pts[0])
			draw_polyline(closed, Color(edge, 0.85 if in_range else 0.55), 2.0 if in_range else 1.0, true)
			draw_string(font, c + Vector2(-s * 0.6, -s * 0.42), hex_code(h), HORIZONTAL_ALIGNMENT_CENTER, s * 1.2, 11, SpaceUI.COL_TEXT_DIM)

	# Route: dashed line through the hop hexes
	var prev := Vector2.ZERO
	var have_prev := false
	for n in route_names:
		if not systems.has(String(n)):
			continue
		var c := _center_px(hex_of_pos(systems[String(n)]["pos"] as Vector3), s)
		if have_prev:
			_dashed(prev, c, Color(SpaceUI.COL_AMBER_HI, 0.9))
		prev = c
		have_prev = true

	# Stars: dot, Traveller starport letter, gas-giant pip, travel-zone ring, label, current / selected / cursor marks
	for h: Vector2i in _hex_of:
		var n := String(_hex_of[h])
		var c := _center_px(h, s)
		if c.x < -s or c.x > size.x + s or c.y < -s or c.y > size.y + s:
			continue
		var wc := SystemLore.world_card(n)
		var sp := String(wc.get("starport", "C"))
		var gg := bool(wc.get("gas_giant", false))
		var tzone := String(wc.get("travel_zone", "GREEN"))
		var star_pt := c + Vector2(0.0, 2.0)

		# Travel zone warning ring (Traveller Amber / Red zones)
		if tzone == "AMBER":
			draw_arc(star_pt, s * 0.56, 0.0, TAU, 24, Color(SpaceUI.COL_AMBER_HI, 0.85), 1.8, true)
		elif tzone == "RED":
			draw_arc(star_pt, s * 0.58, 0.0, TAU, 24, Color(SpaceUI.COL_RED, 0.92), 2.2, true)

		var col := SpaceUI.COL_AMBER
		if color_fn.is_valid():
			col = color_fn.call(n) as Color
		draw_circle(star_pt, 4.2, col)

		# Starport class letter above the star dot
		var sp_col := SpaceUI.COL_AMBER_HI if sp == "A" or sp == "B" else (SpaceUI.COL_TEXT_DIM if sp == "X" else SpaceUI.COL_TEXT)
		draw_string(font, star_pt + Vector2(-s * 0.35, -7.0), sp, HORIZONTAL_ALIGNMENT_CENTER, s * 0.7, 11, sp_col)

		# Gas giant refuel pip (upper-right of star dot)
		if gg:
			draw_circle(star_pt + Vector2(s * 0.30, -s * 0.16), 2.6, SpaceUI.COL_CYAN_HI)

		var label := StarSystems.system_label(n)
		draw_string(font, c + Vector2(-s * 0.7, s * 0.58), label, HORIZONTAL_ALIGNMENT_CENTER, s * 1.4, 11, SpaceUI.COL_TEXT)
		if n == current:
			draw_arc(c, s * 0.42, 0.0, TAU, 24, SpaceUI.COL_AMBER_HI, 2.0, true)
	if systems.has(selected):
		var sc := _center_px(hex_of_pos(systems[selected]["pos"] as Vector3), s)
		draw_arc(sc, s * 0.78, 0.0, TAU, 28, Color.WHITE, 2.0, true)
	var cc := _center_px(cursor_hex, s)
	draw_arc(cc, s * 0.92, 0.0, TAU, 28, SpaceUI.COL_CYAN_HI, 1.5, true)

	# Header & legend
	var sel_hex := hex_code(cursor_hex)
	draw_string(font, Vector2(14, 22), "SUBSECTOR 0101-0810  //  HEX %s" % sel_hex, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SpaceUI.COL_AMBER_HI)
	draw_string(font, Vector2(14, 40), "1 HEX = 1 PARSEC  ·  JUMP RANGE %d HEX" % jump_hexes, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SpaceUI.COL_TEXT_DIM)
	draw_string(font, Vector2(14, size.y - 14.0), "A-E STARPORT  ·  CYAN PIP: GAS GIANT  ·  AMBER/RED RING: TRAVEL ZONE", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SpaceUI.COL_TEXT_DIM)


func _hex_of_current() -> Vector2i:
	if systems.has(current):
		return hex_of_pos(systems[current]["pos"] as Vector3)
	return SOL_HEX


func _dashed(a: Vector2, b: Vector2, col: Color) -> void:
	var len := a.distance_to(b)
	if len < 1.0:
		return
	var dir := (b - a) / len
	var t := 0.0
	while t < len:
		var seg_end := minf(t + 7.0, len)
		draw_line(a + dir * t, a + dir * seg_end, col, 2.0, true)
		t += 12.0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var h := _hex_at(mb.position)
			cursor_hex = h
			queue_redraw()
			var n := String(_hex_of.get(h, ""))
			if n != "":
				system_picked.emit(n)
			accept_event()


## The hex whose centre is nearest the point, within one hex radius.
func _hex_at(p: Vector2) -> Vector2i:
	var s := _hex_size()
	var best := cursor_hex
	var best_d := s
	for dc in range(-HEX_COLS, HEX_COLS + 1):
		for dr in range(-HEX_ROWS, HEX_ROWS + 1):
			var h := center_hex + Vector2i(dc, dr)
			var d := _center_px(h, s).distance_to(p)
			if d < best_d:
				best_d = d
				best = h
	return best
