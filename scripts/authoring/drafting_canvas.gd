class_name DraftingCanvas
extends Control

## Dungeon Scrawl-inspired 2D blueprint drafting canvas for `.ship` and `.site` grids.
##
## Features:
## - Pan (middle-drag / Space+drag / right-drag) and zoom-around-cursor (mouse wheel).
## - Crisp graph paper with 5-cell major lines, cell/metre rulers, and ship BOW/STERN/PORT/STBD labels.
## - Automatic Dungeon Scrawl-style perimeter shadow + thick exterior walls + interior bulkheads + door gaps.
## - Line/Corridor tool (straight or L-bend, width 1-3), Rectangle tool (filled or Shift=hollow),
##   Brush, Eraser, Flood Fill, Edge Door toggle, Pin/Label tool, and Eyedropper.
## - Port/Starboard Mirror centerline and Ghost Deck onion-skinning.

signal doc_changed()
signal hover_changed(info: Dictionary)
signal char_picked(ch: String)
signal label_requested(cell: Vector2i, existing: String)

enum Tool { LINE, RECT, BRUSH, FILL, ERASE, DOOR, PIN, PICK }

const DraftingDocRef := preload("res://scripts/authoring/drafting_doc.gd")

const COL_BG := Color("#11151C")
const COL_GRID_MINOR := Color(0.24, 0.29, 0.38, 0.34)
const COL_GRID_MAJOR := Color(0.36, 0.44, 0.56, 0.56)
const COL_GRID_FRAME := Color("#495162")
const COL_WALL_SHADOW := Color(0.03, 0.04, 0.06, 0.72)
const COL_WALL_OUTER := Color("#F1F3F5")
const COL_WALL_INNER := Color("#C3C9D2")
const COL_WALL_GLASS := Color("#5FD9CD")
const COL_DOOR_TICK := Color("#F5A623")
const COL_MIRROR_LINE := Color(0.96, 0.65, 0.14, 0.55)
const COL_PREVIEW := Color(0.96, 0.65, 0.14, 0.42)
const COL_PREVIEW_EDGE := Color("#FFB338")

var doc: DraftingDocRef = null
var active_tool: int = Tool.LINE
var active_char: String = "c"
var active_pin_kind: String = "kiosk"
var line_width: int = 1
var line_l_shape: bool = true
var mirror_enabled: bool = true
var ghost_deck_enabled: bool = true

var _cell_px: float = 34.0
var _pan: Vector2 = Vector2(96.0, 84.0)
var _dragging_pan: bool = false
var _pan_start_mouse: Vector2 = Vector2.ZERO
var _pan_start_offset: Vector2 = Vector2.ZERO

var _drawing: bool = false
var _drag_start_cell: Vector2i = Vector2i(-1, -1)
var _drag_cur_cell: Vector2i = Vector2i(-1, -1)
var _last_brush_cell: Vector2i = Vector2i(-1, -1)
var _hover_cell: Vector2i = Vector2i(-1, -1)
var _hover_door: Dictionary = {}  # {x, y, dir, valid}
var _space_held: bool = false
var _shift_held: bool = false
var _fit_pending: bool = true


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK


func bind_doc(p_doc: DraftingDocRef) -> void:
	doc = p_doc
	_fit_pending = true
	queue_redraw()


func fit_to_view() -> void:
	if doc == null or size.x < 40.0 or size.y < 40.0:
		_fit_pending = true
		return
	_fit_pending = false
	var w := float(maxi(1, doc.grid_width()))
	var h := float(maxi(1, doc.grid_height()))
	var pad_x := 110.0
	var pad_y := 96.0
	var usable_w := maxf(80.0, size.x - pad_x * 2.0)
	var usable_h := maxf(80.0, size.y - pad_y * 2.0)
	_cell_px = clampf(minf(usable_w / w, usable_h / h), 12.0, 64.0)
	var grid_px := Vector2(w * _cell_px, h * _cell_px)
	_pan = (size - grid_px) * 0.5
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		if _fit_pending:
			fit_to_view()
		else:
			queue_redraw()


# --- Coordinate Conversion --------------------------------------------------------------------------------------

func _screen_to_grid_f(pos: Vector2) -> Vector2:
	return (pos - _pan) / _cell_px


func _screen_to_cell(pos: Vector2) -> Vector2i:
	var gf := _screen_to_grid_f(pos)
	return Vector2i(int(floor(gf.x)), int(floor(gf.y)))


func _grid_to_screen(gx: float, gy: float) -> Vector2:
	return _pan + Vector2(gx * _cell_px, gy * _cell_px)


func _nearest_door_edge(pos: Vector2) -> Dictionary:
	if doc == null or doc.mode != DraftingDocRef.MODE_SHIP:
		return {}
	var gf := _screen_to_grid_f(pos)
	var cx := int(floor(gf.x))
	var cy := int(floor(gf.y))
	var fx := gf.x - float(cx)
	var fy := gf.y - float(cy)
	var best_d := 0.36
	var out := {}
	# Check east edge of (cx, cy) and (cx-1, cy), south edge of (cx, cy) and (cx, cy-1)
	var candidates := [
		{"x": cx, "y": cy, "dir": "e", "d": absf(fx - 1.0)},
		{"x": cx - 1, "y": cy, "dir": "e", "d": absf(fx)},
		{"x": cx, "y": cy, "dir": "s", "d": absf(fy - 1.0)},
		{"x": cx, "y": cy - 1, "dir": "s", "d": absf(fy)},
	]
	for cand: Dictionary in candidates:
		if float(cand["d"]) < best_d:
			best_d = float(cand["d"])
			var x := int(cand["x"])
			var y := int(cand["y"])
			var dir := String(cand["dir"])
			var nx := x + (1 if dir == "e" else 0)
			var ny := y + (1 if dir == "s" else 0)
			var valid := doc.is_walkable_char(doc.get_cell(x, y)) and doc.is_walkable_char(doc.get_cell(nx, ny))
			out = {"x": x, "y": y, "dir": dir, "valid": valid}
	return out


# --- Input Handling ---------------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if doc == null:
		return
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.keycode == KEY_SPACE:
			_space_held = kev.pressed
		elif kev.keycode == KEY_SHIFT:
			_shift_held = kev.pressed
			if _drawing:
				queue_redraw()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var factor := 1.14 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else (1.0 / 1.14)
				var old_px := _cell_px
				_cell_px = clampf(_cell_px * factor, 10.0, 96.0)
				var ratio := _cell_px / old_px
				_pan = mb.position - (mb.position - _pan) * ratio
				queue_redraw()
			accept_event()
			return

		if mb.button_index == MOUSE_BUTTON_MIDDLE or (mb.button_index == MOUSE_BUTTON_LEFT and _space_held):
			_dragging_pan = mb.pressed
			_pan_start_mouse = mb.position
			_pan_start_offset = _pan
			accept_event()
			return

		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if active_tool == Tool.PIN and doc.mode == DraftingDocRef.MODE_SITE:
					var gf := _screen_to_grid_f(mb.position)
					if doc.remove_nearest_site_pin(gf.x, gf.y):
						doc_changed.emit()
						queue_redraw()
						accept_event()
						return
				_dragging_pan = true
				_pan_start_mouse = mb.position
				_pan_start_offset = _pan
			else:
				_dragging_pan = false
			accept_event()
			return

		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				grab_focus()
				_on_left_down(mb.position, mb.alt_pressed, mb.shift_pressed)
			else:
				_on_left_up(mb.position, mb.shift_pressed)
			accept_event()
			return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_pan:
			_pan = _pan_start_offset + (mm.position - _pan_start_mouse)
			queue_redraw()
			accept_event()
			return
		_on_mouse_move(mm.position, mm.shift_pressed)


func _on_left_down(pos: Vector2, alt_held: bool, shift_held: bool) -> void:
	_shift_held = shift_held
	var cell := _screen_to_cell(pos)
	if alt_held or active_tool == Tool.PICK:
		var ch := doc.get_cell(cell.x, cell.y)
		if ch != ".":
			active_char = ch
			char_picked.emit(ch)
		return

	match active_tool:
		Tool.LINE, Tool.RECT:
			_drawing = true
			_drag_start_cell = cell
			_drag_cur_cell = cell
			queue_redraw()
		Tool.BRUSH, Tool.ERASE:
			_drawing = true
			_drag_start_cell = cell
			_drag_cur_cell = cell
			_last_brush_cell = cell
			doc.push_undo()
			var ch := "." if active_tool == Tool.ERASE else active_char
			if doc.apply_cells([cell], ch, mirror_enabled, false):
				doc_changed.emit()
			queue_redraw()
		Tool.FILL:
			if doc.flood_fill(cell, active_char, mirror_enabled):
				doc_changed.emit()
				queue_redraw()
		Tool.DOOR:
			var edge := _nearest_door_edge(pos)
			if not edge.is_empty() and bool(edge.get("valid", false)):
				if doc.toggle_door(int(edge["x"]), int(edge["y"]), String(edge["dir"]), mirror_enabled):
					doc_changed.emit()
					queue_redraw()
		Tool.PIN:
			if doc.mode == DraftingDocRef.MODE_SHIP:
				if cell.x >= 0 and cell.x < doc.grid_width() and cell.y >= 0 and cell.y < doc.grid_height():
					var existing := _existing_label_at(cell)
					label_requested.emit(cell, existing)
			else:
				var gf := _screen_to_grid_f(pos)
				if gf.x >= 0.0 and gf.x <= float(doc.grid_width()) and gf.y >= 0.0 and gf.y <= float(doc.grid_height()):
					doc.place_site_pin(active_pin_kind, gf.x, gf.y)
					doc_changed.emit()
					queue_redraw()


func _on_left_up(_pos: Vector2, shift_held: bool) -> void:
	if not _drawing:
		return
	_shift_held = shift_held
	_drawing = false
	match active_tool:
		Tool.LINE:
			var l_mode := (not line_l_shape) if _shift_held else line_l_shape
			var cells := DraftingDocRef.line_cells(_drag_start_cell, _drag_cur_cell, line_width, l_mode)
			if doc.apply_cells(cells, active_char, mirror_enabled, true):
				doc_changed.emit()
		Tool.RECT:
			var cells := DraftingDocRef.rect_cells(_drag_start_cell, _drag_cur_cell, _shift_held)
			if doc.apply_cells(cells, active_char, mirror_enabled, true):
				doc_changed.emit()
	_drag_start_cell = Vector2i(-1, -1)
	_drag_cur_cell = Vector2i(-1, -1)
	queue_redraw()


func _on_mouse_move(pos: Vector2, shift_held: bool) -> void:
	_shift_held = shift_held
	var cell := _screen_to_cell(pos)
	var changed_hover := cell != _hover_cell
	_hover_cell = cell

	if active_tool == Tool.DOOR and doc.mode == DraftingDocRef.MODE_SHIP:
		_hover_door = _nearest_door_edge(pos)
		queue_redraw()
	else:
		_hover_door = {}

	if _drawing:
		if active_tool == Tool.LINE or active_tool == Tool.RECT:
			if cell != _drag_cur_cell:
				_drag_cur_cell = cell
				queue_redraw()
		elif active_tool == Tool.BRUSH or active_tool == Tool.ERASE:
			if cell != _last_brush_cell:
				var seg := DraftingDocRef.line_cells(_last_brush_cell, cell, 1, false)
				_last_brush_cell = cell
				var ch := "." if active_tool == Tool.ERASE else active_char
				if doc.apply_cells(seg, ch, mirror_enabled, false):
					doc_changed.emit()
				queue_redraw()
	elif changed_hover:
		queue_redraw()

	if changed_hover:
		var in_bounds := cell.x >= 0 and cell.x < doc.grid_width() and cell.y >= 0 and cell.y < doc.grid_height()
		var ch := doc.get_cell(cell.x, cell.y) if in_bounds else "."
		hover_changed.emit({
			"in_bounds": in_bounds,
			"cell": cell,
			"ch": ch,
			"name": String(doc.char_info(ch).get("name", "Empty")),
		})


func _existing_label_at(cell: Vector2i) -> String:
	var ly := doc.active_layer()
	for lb: Dictionary in ly.get("labels", []):
		if int(lb.get("x", -1)) == cell.x and int(lb.get("y", -1)) == cell.y:
			return String(lb.get("text", ""))
	return ""


# --- Rendering (Dungeon Scrawl Blueprint Style) -----------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COL_BG)
	if doc == null:
		return
	if _fit_pending and size.x > 40.0 and size.y > 40.0:
		fit_to_view()
		return

	var w := doc.grid_width()
	var h := doc.grid_height()
	var grid_rect := Rect2(_pan, Vector2(float(w) * _cell_px, float(h) * _cell_px))
	var font_hdr := SpaceUI.font_header()
	var font_body := SpaceUI.font_body()

	# 1. Subtle blueprint paper backdrop inside the grid bounds
	draw_rect(grid_rect, Color("#151A23"))

	# 2. Ghost deck below (onion skin)
	if ghost_deck_enabled:
		var below := doc.layer_below()
		if not below.is_empty():
			var brows: Array = below.get("rows", [])
			for y in mini(h, brows.size()):
				var r := String(brows[y])
				for x in mini(w, r.length()):
					var ch := r[x]
					if ch == ".":
						continue
					var col: Color = doc.char_info(ch).get("color", Color("#4A5568"))
					col.a = 0.24
					draw_rect(Rect2(_grid_to_screen(x, y), Vector2(_cell_px, _cell_px)), col)

	# 3. Dungeon Scrawl drop shadow behind occupied silhouette
	var shadow_off := Vector2(maxf(3.0, _cell_px * 0.14), maxf(3.0, _cell_px * 0.14))
	for y in h:
		for x in w:
			if doc.get_cell(x, y) != ".":
				draw_rect(Rect2(_grid_to_screen(x, y) + shadow_off, Vector2(_cell_px, _cell_px)), COL_WALL_SHADOW)

	# 4. Filled cells
	for y in h:
		for x in w:
			var ch := doc.get_cell(x, y)
			if ch == ".":
				continue
			var col: Color = doc.char_info(ch).get("color", Color("#4A5568"))
			var cell_rect := Rect2(_grid_to_screen(x, y), Vector2(_cell_px, _cell_px))
			draw_rect(cell_rect, col)
			# Subtle blueprint hatch for non-walkable structure/fuel/pillars
			if not doc.is_walkable_char(ch) and _cell_px >= 14.0:
				var hc := Color(0.0, 0.0, 0.0, 0.25)
				draw_line(cell_rect.position, cell_rect.position + cell_rect.size, hc, 1.0)
				draw_line(cell_rect.position + Vector2(cell_rect.size.x, 0), cell_rect.position + Vector2(0, cell_rect.size.y), hc, 1.0)

	# 5. Grid lines (minor every 1 cell, major every 5 cells)
	for x in range(0, w + 1):
		var px := _pan.x + float(x) * _cell_px
		var is_major := (x % 5 == 0)
		draw_line(Vector2(px, grid_rect.position.y), Vector2(px, grid_rect.end.y), COL_GRID_MAJOR if is_major else COL_GRID_MINOR, 1.5 if is_major else 1.0)
	for y in range(0, h + 1):
		var py := _pan.y + float(y) * _cell_px
		var is_major := (y % 5 == 0)
		draw_line(Vector2(grid_rect.position.x, py), Vector2(grid_rect.end.x, py), COL_GRID_MAJOR if is_major else COL_GRID_MINOR, 1.5 if is_major else 1.0)
	draw_rect(grid_rect, COL_GRID_FRAME, false, 2.0)

	# 6. Mirror centerline
	if mirror_enabled:
		var mid_y := _pan.y + float(h) * 0.5 * _cell_px
		draw_dashed_line(Vector2(grid_rect.position.x - 16.0, mid_y), Vector2(grid_rect.end.x + 16.0, mid_y), COL_MIRROR_LINE, 2.0, 8.0)

	# 7. Auto-drawn Dungeon Scrawl Walls + Doors
	_draw_walls_and_doors(w, h)

	# 8. Cell character glyphs (when zoomed in enough)
	if _cell_px >= 20.0:
		var glyph_sz := clampi(int(_cell_px * 0.42), 10, 18)
		for y in h:
			for x in w:
				var ch := doc.get_cell(x, y)
				if ch == ".":
					continue
				var center := _grid_to_screen(float(x) + 0.5, float(y) + 0.5)
				draw_string(font_hdr, center + Vector2(-glyph_sz * 0.34, glyph_sz * 0.36), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, glyph_sz, Color(1, 1, 1, 0.85))

	# 9. Ship labels OR Site Room Key pins
	if doc.mode == DraftingDocRef.MODE_SHIP:
		_draw_ship_labels(font_hdr)
	else:
		_draw_site_pins(font_hdr)

	# 10. Live tool preview (Line / Rect / Door hover / Cell hover)
	_draw_tool_preview(w, h, font_hdr)

	# 11. Rulers & Orientation Callouts
	_draw_rulers(w, h, grid_rect, font_hdr, font_body)


func _draw_walls_and_doors(w: int, h: int) -> void:
	var doors_set := {}
	if doc.mode == DraftingDocRef.MODE_SHIP:
		for d: Dictionary in doc.active_layer().get("doors", []):
			doors_set["%d,%d,%s" % [int(d.get("x", -1)), int(d.get("y", -1)), String(d.get("dir", ""))]] = true

	var outer_w := clampf(_cell_px * 0.12, 2.4, 5.0)
	var inner_w := clampf(_cell_px * 0.08, 1.6, 3.2)

	# Vertical edges (between x-1 and x)
	for y in h:
		for x in range(0, w + 1):
			var a := doc.get_cell(x - 1, y)
			var b := doc.get_cell(x, y)
			if a == "." and b == ".":
				continue
			if a == b:
				continue
			if doc.mode == DraftingDocRef.MODE_SHIP and _is_open_join(a, b):
				continue
			var p0 := _grid_to_screen(x, y)
			var p1 := _grid_to_screen(x, y + 1)
			var is_ext := (a == "." or b == ".")
			var has_door := doors_set.has("%d,%d,e" % [x - 1, y])
			_draw_wall_segment(p0, p1, is_ext, has_door, a == "O" or b == "O", outer_w, inner_w)

	# Horizontal edges (between y-1 and y)
	for y in range(0, h + 1):
		for x in w:
			var a := doc.get_cell(x, y - 1)
			var b := doc.get_cell(x, y)
			if a == "." and b == ".":
				continue
			if a == b:
				continue
			if doc.mode == DraftingDocRef.MODE_SHIP and _is_open_join(a, b):
				continue
			var p0 := _grid_to_screen(x, y)
			var p1 := _grid_to_screen(x + 1, y)
			var is_ext := (a == "." or b == ".")
			var has_door := doors_set.has("%d,%d,s" % [x, y - 1])
			_draw_wall_segment(p0, p1, is_ext, has_door, a == "O" or b == "O", outer_w, inner_w)


func _is_open_join(a: String, b: String) -> bool:
	return (a == "c" or a == "T" or a == "^") and (b == "c" or b == "T" or b == "^")


func _draw_wall_segment(p0: Vector2, p1: Vector2, is_ext: bool, has_door: bool, is_obs_glass: bool, outer_w: float, inner_w: float) -> void:
	var col := COL_WALL_GLASS if (doc.mode == DraftingDocRef.MODE_SITE and is_ext and is_obs_glass) else (COL_WALL_OUTER if is_ext else COL_WALL_INNER)
	var thick := outer_w if is_ext else inner_w
	if not has_door:
		draw_line(p0, p1, col, thick, true)
		return
	# Door gap in the middle 50% with perpendicular amber ticks
	var m0 := p0.lerp(p1, 0.24)
	var m1 := p0.lerp(p1, 0.76)
	draw_line(p0, m0, col, thick, true)
	draw_line(m1, p1, col, thick, true)
	var dir := (p1 - p0).normalized()
	var perp := Vector2(-dir.y, dir.x) * maxf(3.5, _cell_px * 0.15)
	draw_line(m0 - perp, m0 + perp, COL_DOOR_TICK, 2.2, true)
	draw_line(m1 - perp, m1 + perp, COL_DOOR_TICK, 2.2, true)


func _draw_ship_labels(font: Font) -> void:
	for lb: Dictionary in doc.active_layer().get("labels", []):
		var x := int(lb.get("x", 0))
		var y := int(lb.get("y", 0))
		var txt := String(lb.get("text", ""))
		if txt == "":
			continue
		var pos := _grid_to_screen(float(x) + 0.5, float(y) + 0.15)
		var sz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		var pill := Rect2(pos - Vector2(sz.x * 0.5 + 5.0, 13.0), Vector2(sz.x + 10.0, 17.0))
		draw_rect(pill, Color(0.08, 0.10, 0.14, 0.88))
		draw_rect(pill, SpaceUI.COL_AMBER, false, 1.0)
		draw_string(font, pill.position + Vector2(5.0, 13.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SpaceUI.COL_AMBER_HI)


func _draw_site_pins(font: Font) -> void:
	var rk: Dictionary = doc.data.get("room_key", {})
	var spawn: Dictionary = rk.get("player_spawn", {})
	if not spawn.is_empty():
		var sp := _grid_to_screen(float(spawn.get("x", 0.0)), float(spawn.get("y", 0.0)))
		var r := maxf(6.0, _cell_px * 0.24)
		var tri := PackedVector2Array([sp + Vector2(0, -r), sp + Vector2(r * 0.85, r * 0.75), sp + Vector2(-r * 0.85, r * 0.75)])
		draw_colored_polygon(tri, SpaceUI.COL_CYAN)
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color.WHITE, 1.5, true)
		draw_string(font, sp + Vector2(r + 4.0, 4.0), "SPAWN", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SpaceUI.COL_CYAN_HI)

	for item: Dictionary in rk.get("interactables", []):
		var p := _grid_to_screen(float(item.get("x", 0.0)), float(item.get("y", 0.0)))
		var r := maxf(6.0, _cell_px * 0.22)
		var col := SpaceUI.COL_CYAN if String(item.get("kind", "")) == "elevator" else SpaceUI.COL_AMBER
		var dia := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
		draw_colored_polygon(dia, col)
		draw_polyline(PackedVector2Array([dia[0], dia[1], dia[2], dia[3], dia[0]]), Color.WHITE, 1.3, true)
		draw_string(font, p + Vector2(r + 4.0, 4.0), String(item.get("title", "KIOSK")), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)

	for npc: Dictionary in rk.get("npcs", []):
		var p := _grid_to_screen(float(npc.get("x", 0.0)), float(npc.get("y", 0.0)))
		var r := maxf(5.5, _cell_px * 0.20)
		draw_circle(p, r, Color("#68D391"))
		draw_arc(p, r, 0.0, TAU, 16, Color.WHITE, 1.3, true)
		draw_string(font, p + Vector2(r + 4.0, 4.0), String(npc.get("name", "NPC")), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#9AE6B4"))


func _draw_tool_preview(w: int, h: int, font: Font) -> void:
	if _drawing and (active_tool == Tool.LINE or active_tool == Tool.RECT):
		var cells: Array[Vector2i] = []
		if active_tool == Tool.LINE:
			var l_mode := (not line_l_shape) if _shift_held else line_l_shape
			cells = DraftingDocRef.line_cells(_drag_start_cell, _drag_cur_cell, line_width, l_mode)
		else:
			cells = DraftingDocRef.rect_cells(_drag_start_cell, _drag_cur_cell, _shift_held)
		for p: Vector2i in cells:
			_draw_preview_cell(p, w, h)
			if mirror_enabled:
				_draw_preview_cell(doc.mirror_cell(p), w, h)
		var dx := absi(_drag_cur_cell.x - _drag_start_cell.x) + 1
		var dy := absi(_drag_cur_cell.y - _drag_start_cell.y) + 1
		var cm := doc.cell_meters()
		var dim_txt := "%d x %d  (%.1fm x %.1fm)" % [dx, dy, float(dx) * cm, float(dy) * cm]
		var tip := _grid_to_screen(float(_drag_cur_cell.x + 1), float(_drag_cur_cell.y)) + Vector2(8.0, -8.0)
		var sz := font.get_string_size(dim_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		draw_rect(Rect2(tip - Vector2(4, 14), Vector2(sz.x + 8, 18)), Color(0.08, 0.1, 0.14, 0.92))
		draw_string(font, tip, dim_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SpaceUI.COL_AMBER_HI)
		return

	if active_tool == Tool.DOOR and not _hover_door.is_empty():
		var x := int(_hover_door["x"])
		var y := int(_hover_door["y"])
		var dir := String(_hover_door["dir"])
		var valid := bool(_hover_door.get("valid", false))
		var p0 := _grid_to_screen(x + (1 if dir == "e" else 0), y + (1 if dir == "s" else 0))
		var p1 := _grid_to_screen(x + 1, y + 1)
		draw_line(p0, p1, SpaceUI.COL_AMBER_HI if valid else SpaceUI.COL_RED, 5.0, true)
		return

	if _hover_cell.x >= 0 and _hover_cell.x < w and _hover_cell.y >= 0 and _hover_cell.y < h:
		var r := Rect2(_grid_to_screen(_hover_cell.x, _hover_cell.y), Vector2(_cell_px, _cell_px))
		draw_rect(r, COL_PREVIEW_EDGE, false, 2.0)
		if mirror_enabled and active_tool in [Tool.LINE, Tool.RECT, Tool.BRUSH, Tool.ERASE]:
			var m := doc.mirror_cell(_hover_cell)
			if m != _hover_cell:
				var mr := Rect2(_grid_to_screen(m.x, m.y), Vector2(_cell_px, _cell_px))
				draw_rect(mr, Color(0.96, 0.65, 0.14, 0.45), false, 1.5)


func _draw_preview_cell(p: Vector2i, w: int, h: int) -> void:
	if p.x < 0 or p.x >= w or p.y < 0 or p.y >= h:
		return
	var r := Rect2(_grid_to_screen(p.x, p.y), Vector2(_cell_px, _cell_px))
	draw_rect(r, COL_PREVIEW)
	draw_rect(r, COL_PREVIEW_EDGE, false, 1.5)


func _draw_rulers(w: int, h: int, grid_rect: Rect2, font_hdr: Font, font_body: Font) -> void:
	var step := 1 if _cell_px >= 26.0 else (2 if _cell_px >= 16.0 else 5)
	for x in range(0, w, step):
		var px := _pan.x + (float(x) + 0.5) * _cell_px
		draw_string(font_body, Vector2(px - 6.0, grid_rect.position.y - 8.0), str(x), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SpaceUI.COL_TEXT_DIM)
	for y in range(0, h, step):
		var py := _pan.y + (float(y) + 0.5) * _cell_px + 4.0
		draw_string(font_body, Vector2(grid_rect.position.x - 24.0, py), str(y), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SpaceUI.COL_TEXT_DIM)

	if doc.mode == DraftingDocRef.MODE_SHIP:
		draw_string(font_hdr, Vector2(grid_rect.position.x - 62.0, grid_rect.get_center().y + 4.0), "STERN", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SpaceUI.COL_AMBER)
		draw_string(font_hdr, Vector2(grid_rect.end.x + 12.0, grid_rect.get_center().y + 4.0), "BOW ▶", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SpaceUI.COL_AMBER)
		draw_string(font_hdr, Vector2(grid_rect.get_center().x - 22.0, grid_rect.position.y - 24.0), "PORT", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SpaceUI.COL_TEXT_DIM)
		draw_string(font_hdr, Vector2(grid_rect.get_center().x - 38.0, grid_rect.end.y + 20.0), "STARBOARD", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SpaceUI.COL_TEXT_DIM)
	else:
		draw_string(font_hdr, Vector2(grid_rect.get_center().x - 28.0, grid_rect.position.y - 24.0), "NORTH", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SpaceUI.COL_CYAN)
		draw_string(font_hdr, Vector2(grid_rect.get_center().x - 28.0, grid_rect.end.y + 20.0), "SOUTH", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SpaceUI.COL_TEXT_DIM)
