extends Control

## Top-down starmap of the stars within 80 light-years of Sol. Real stars come from the baked catalog;
## systems with no catalogued planets may get invented earthlike worlds (tagged "generated").
## Drag to pan, scroll to zoom, click a star to read it. Stars inside jump range can be set as the destination.

const JUMP_RANGE_LY := 12.0  # GDD fuel range is 7-12 LY; the top of it for now
const PANEL_W := 320.0
const CLICK_RADIUS := 12.0
const SOL_ID := "0"

var stars: Array[Dictionary] = []
var catalog_planets: Dictionary = {}
var scale_px: float = 4.0
var pan: Vector2 = Vector2.ZERO
var selected: Dictionary = {}

var _info: Label
var _dest_button: Button
var _press_pos := Vector2.ZERO
var _dragging := false
var _planet_cache: Dictionary = {}


func _ready() -> void:
	stars = StarmapData.load_stars()
	catalog_planets = StarmapData.load_planets()
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -PANEL_W
	add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	_info = Label.new()
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(PANEL_W - 24.0, 0.0)
	box.add_child(_info)
	_dest_button = Button.new()
	_dest_button.text = "Set destination"
	_dest_button.pressed.connect(_on_destination_pressed)
	box.add_child(_dest_button)

	_select(_star_by_id(SOL_ID))
	resized.connect(queue_redraw)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.06))
	var sol := _star_by_id(SOL_ID)
	var sol_px := _to_screen(sol["pos"])
	draw_arc(sol_px, JUMP_RANGE_LY * scale_px, 0.0, TAU, 128, Color(0.3, 0.6, 1.0, 0.35), 1.0)

	for star: Dictionary in stars:
		var p := _to_screen(star["pos"])
		if p.x < -10.0 or p.x > size.x - PANEL_W + 10.0 or p.y < -10.0 or p.y > size.y + 10.0:
			continue
		var radius := clampf(3.6 - 0.15 * float(star["absmag"]), 1.2, 3.6)
		draw_circle(p, radius, _spect_color(star))
		if not _planets_of(star).is_empty():
			draw_arc(p, radius + 3.0, 0.0, TAU, 16, Color(1.0, 0.85, 0.3, 0.6), 1.0)

	if not selected.is_empty():
		draw_arc(_to_screen(selected["pos"]), 9.0, 0.0, TAU, 24, Color.WHITE, 1.5)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom(1.15, mb.position)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom(1.0 / 1.15, mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_pos = mb.position
				_dragging = false
			elif not _dragging:
				_pick_at(mb.position)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			if mm.position.distance_to(_press_pos) > 4.0:
				_dragging = true
			if _dragging:
				pan += mm.relative
				queue_redraw()


func _zoom(factor: float, at: Vector2) -> void:
	var before := _from_screen(at)
	scale_px = clampf(scale_px * factor, 0.8, 60.0)
	var after := _to_screen_xz(before)
	pan += at - after
	queue_redraw()


func _pick_at(at: Vector2) -> void:
	var best: Dictionary = {}
	var best_d := CLICK_RADIUS
	for star: Dictionary in stars:
		var d := _to_screen(star["pos"]).distance_to(at)
		if d < best_d:
			best_d = d
			best = star
	if not best.is_empty():
		_select(best)


func _select(star: Dictionary) -> void:
	selected = star
	var dist := (star["pos"] as Vector3).length()
	var planets := _planets_of(star)
	var lines: PackedStringArray = []
	lines.append(str(star["name"]))
	lines.append("%s class, %.1f LY from Sol" % [star["spect"], dist])
	if planets.is_empty():
		lines.append("\nNo known planets.")
	else:
		lines.append("\nPlanets:")
		for p: Dictionary in planets:
			var tag := "generated" if p["generated"] else "catalog"
			lines.append("  %s  [%s]" % [p["name"], tag])
			lines.append("    %.2f AU, %.2f Earth radii, eqt %s K" % [
				float(p["orbsmax_au"]), float(p["rade"]), _num(p["eqt"])])
	var in_range := dist > 0.0 and dist <= JUMP_RANGE_LY
	if dist <= 0.0:
		lines.append("\nYou are here.")
	elif in_range:
		lines.append("\nWithin jump range.")
	else:
		lines.append("\nOut of jump range (%.0f LY)." % JUMP_RANGE_LY)
	_info.text = "\n".join(lines)
	_dest_button.disabled = not in_range
	queue_redraw()


func _on_destination_pressed() -> void:
	if selected.is_empty():
		return
	GameState.jump_target_id = str(selected["id"])
	GameState.jump_target_name = str(selected["name"])
	_info.text += "\n\nDestination set: %s" % selected["name"]


func _planets_of(star: Dictionary) -> Array:
	var id := str(star["id"])
	if not _planet_cache.has(id):
		_planet_cache[id] = StarSystemGen.planets_for(star, catalog_planets.get(id, []))
	return _planet_cache[id]


func _star_by_id(id: String) -> Dictionary:
	for star: Dictionary in stars:
		if str(star["id"]) == id:
			return star
	return {}


func _to_screen(p: Vector3) -> Vector2:
	return _to_screen_xz(Vector2(p.x, -p.z))


func _to_screen_xz(map_xy: Vector2) -> Vector2:
	var center := Vector2((size.x - PANEL_W) * 0.5, size.y * 0.5) + pan
	return center + map_xy * scale_px


## Screen point back to map coordinates (x east, y is -z north), in light-years.
func _from_screen(s: Vector2) -> Vector2:
	var center := Vector2((size.x - PANEL_W) * 0.5, size.y * 0.5) + pan
	return (s - center) / scale_px


func _spect_color(star: Dictionary) -> Color:
	match str(star["spect"]).substr(0, 1).to_upper():
		"O", "B": return Color(0.7, 0.8, 1.0)
		"A": return Color(0.9, 0.95, 1.0)
		"F": return Color(1.0, 1.0, 0.85)
		"G": return Color(1.0, 0.92, 0.5)
		"K": return Color(1.0, 0.7, 0.4)
		"M": return Color(1.0, 0.45, 0.35)
		_: return Color(0.7, 0.7, 0.7)


func _num(v: float) -> String:
	return "%.0f" % v if v >= 0.0 else "?"
