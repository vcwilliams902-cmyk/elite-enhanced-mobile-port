class_name MahjongTable
extends Node3D
## The promenade mahjong table: the Blender model (tools/build_mahjong_table_blender.py) plus every tile
## as one MultiMesh, laid out from show_state(). It knows nothing about the rules: a controller feeds it
## states and listens for taps. Plan: Pacific Mahjong docs/3d-table-plan.md.
##
## The viewer always sits at the model's Seat0 markers; absolute seat i is drawn at marker seat
## (i - view_seat) mod 4. State shape (every key optional):
##   seats:   [{hand: [code], drawn: code, melds: [[code] | {tiles, sideways, hidden: [int]}],
##              pond: [code], riichi_index: int, open: bool}]   one per absolute seat
##   wall:    {stacks: int, present: [bool], faceup: {slot: code}}
##            slot s -> side s / (stacks*2) (absolute seat), stack (s % (stacks*2)) / 2 counted from
##            that player's right, level s % 2 (0 bottom).
##   last_discard: [seat, index]   that pond tile glows
##   console: {round: String, left: int, turn: int, seats: [{wind: String, score: int}]}
## Codes are the engine's (p1, b9, We, Dr, F1, J ...), plus "blank" and "back".

signal tile_selected(index: int)   ## first tap on a hand tile (index hand.size() is the drawn tile)
signal tile_confirmed(index: int)  ## second tap on the same tile
signal call_chosen(call: String)

const MODEL := preload("res://assets/models/mahjong_table.glb")
const ATLAS := preload("res://assets/textures/mahjong/tile_atlas.png")
const ATLAS_JSON := "res://assets/textures/mahjong/tile_atlas.json"
const TILE_SHADER := preload("res://mahjong/mahjong_tile.gdshader")
const MAX_TILES := 220
const POND_ROWS_BEFORE_OVERFLOW := 2  # rows 0 and 1 hold 6, row 2 runs on
const LIFT := 0.012

@export var view_seat := 0
@export var hand_tilt := 1.45          ## radians the viewer's hand leans back towards the camera (PI/2 = lying flat, faces up)
## Right end of the viewer's own melds (local X). The real corner (layout meld_x) is off-screen at 16:9.
@export var viewer_meld_x := 0.31
@export var interactive := true
## Tiles are drawn this much bigger than the model's real-size tile (the layout spacing follows).
@export var tile_scale := 1.4
@export var cam_pitch_deg := 60.0      ## degrees down from horizontal; 90 would be straight down
@export var cam_distance := 0.82
@export var cam_target_z := 0.14
## Beyond this many metres the table is not drawn at all (0 = always drawn).
@export var far_cull := 80.0
## Show the call bar at all (off while the table is just scenery on the promenade).
var overlay_enabled := true
@export var shadow_tint := Color(0.20, 0.28, 0.56)

var layout: Dictionary = {}            ## the glb's mj_* extras, without the prefix
var camera: Camera3D
var selected := -1

var _root: Node3D
var _mm: MultiMesh
var _markers: Dictionary = {}
var _cells: Dictionary = {}
var _cell_size := Vector2(0.125, 0.1640625)
var _hand_xf: Array[Transform3D] = []
var _state: Dictionary = {}
var _xf: Array[Transform3D] = []
var _custom: Array[Color] = []
var _screen_center: Label3D
var _screen_seats: Array[Label3D] = []
var _screen_key := ""
var _call_layer: CanvasLayer
var _call_bar: HBoxContainer
var tw := 0.026
var tl := 0.034
var tt := 0.020


func _ready() -> void:
	var inst := MODEL.instantiate() as Node3D
	add_child(inst)
	_root = inst.get_node("MahjongTable") as Node3D
	var ex: Dictionary = _root.get_meta("extras", {})
	for k in ex:
		layout[String(k).trim_prefix("mj_")] = ex[k]
	tw = layout.get("tile_w", tw)
	tl = layout.get("tile_l", tl)
	tt = layout.get("tile_t", tt)
	tw *= tile_scale
	tl *= tile_scale
	tt *= tile_scale
	for c in _root.get_children():
		if String(c.name).begins_with("Seat"):
			_markers[String(c.name)] = c
	_load_atlas()
	_build_screen()
	_apply_materials()
	_build_tiles()
	camera = Camera3D.new()
	camera.name = "SeatCamera"
	camera.fov = 54.0
	camera.near = 0.02
	camera.transform = _top_down_cam()
	_root.add_child(camera)
	_build_call_bar()


## Steep, almost top-down view from the viewer's side (the Yakuza mahjong look), aimed a little
## towards the viewer so their own hand stays in frame.
func _top_down_cam() -> Transform3D:
	var target := Vector3(0.0, float(layout.get("felt_y", 0.76)), cam_target_z)
	var pitch := deg_to_rad(cam_pitch_deg)
	var eye := target + Vector3(0.0, sin(pitch), cos(pitch)) * cam_distance
	return Transform3D(Basis.IDENTITY, eye).looking_at(target, Vector3.UP)


## Make the seat camera current (the host's own camera takes over again when it calls make_current()).
func sit() -> void:
	camera.make_current()


## Show or hide the call bar (the table itself stays visible).
func set_overlay(on: bool) -> void:
	overlay_enabled = on
	_call_layer.visible = on and _call_bar.get_child_count() > 0


func _marker(m: int, what: String) -> Node3D:
	return _markers["Seat%d_%s" % [m, what]] as Node3D


func _rel(seat: int) -> int:
	return posmod(seat - view_seat, 4)


# ---------------------------------------------------------------- setup
func _load_atlas() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(ATLAS_JSON))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Mahjong: cannot read %s" % ATLAS_JSON)
		return
	var size: Array = data["size"]
	var cell: Array = data["cell"]
	for code in data["tiles"]:
		var uv: Array = data["tiles"][code]["uv"]
		_cells[code] = Vector2(uv[0], uv[1])
	_cell_size = Vector2(float(cell[0]) / float(size[0]), float(cell[1]) / float(size[1]))


func _ps2(c: Color, refl := 0.0) -> ShaderMaterial:
	return PS2MaterialLib.make_material(c, null, Vector2.ONE, Color.BLACK, 0.0, shadow_tint, true, 0.0, refl)


func _apply_materials() -> void:
	var screen := StandardMaterial3D.new()
	screen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	screen.albedo_color = Color(0.04, 0.10, 0.13)
	var mats := {
		"MJ_Felt": _ps2(Color(0.07, 0.22, 0.34)),
		"MJ_Rim": _ps2(Color(0.93, 0.88, 0.78)),
		"MJ_Body": _ps2(Color(0.20, 0.23, 0.32)),
		"MJ_Chrome": _ps2(Color(0.82, 0.86, 0.91), 0.45),
		"MJ_Console": _ps2(Color(0.10, 0.11, 0.15)),
		"MJ_Cushion": _ps2(Color(0.95, 0.55, 0.62)),
		"MJ_Screen": screen,
	}
	for node in _root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.name == "Tile":
			mi.visible = false  # its mesh becomes the MultiMesh's
			continue
		mi.visibility_range_end = far_cull
		for si in mi.mesh.get_surface_count():
			var orig := mi.mesh.surface_get_material(si)
			var key := orig.resource_name if orig else ""
			if mats.has(key):
				mi.set_surface_override_material(si, mats[key])
			else:
				push_warning("Mahjong: no material for '%s' on %s" % [key, mi.name])


func _build_tiles() -> void:
	var src := (_root.get_node("Tile") as MeshInstance3D).mesh
	var mesh := src.duplicate() as ArrayMesh
	var face := ShaderMaterial.new()
	face.shader = TILE_SHADER
	face.set_shader_parameter("atlas", ATLAS)
	face.set_shader_parameter("cell_size", _cell_size)
	face.set_shader_parameter("shadow_tint", shadow_tint)
	var by_name := {
		"MJ_TileFace": face,
		"MJ_TileIvory": _ps2(Color(0.97, 0.95, 0.88)),
		"MJ_TileBack": _ps2(Color(0.30, 0.68, 0.48)),
	}
	for si in mesh.get_surface_count():
		var orig := mesh.surface_get_material(si)
		var key := orig.resource_name if orig else ""
		if by_name.has(key):
			mesh.surface_set_material(si, by_name[key])
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.use_colors = true  # without instance colours some renderers multiply COLOR by black
	_mm.mesh = mesh
	_mm.instance_count = MAX_TILES
	for k in MAX_TILES:
		_mm.set_instance_color(k, Color.WHITE)
	_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Tiles"
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mmi.visibility_range_end = far_cull * 0.6  # tiles go first; the table stays as scenery
	_root.add_child(mmi)


## The console read-out: Label3Ds lying on the screen quad (no off-screen viewport to render).
## Each seat's score faces that seat.
func _build_screen() -> void:
	var y: float = float(layout.get("console_top", 0.786)) + 0.0015
	_screen_center = _screen_label(36, ShibuyaLcarsUI.COL_CYAN_LIGHT)
	_screen_center.position = Vector3(0.0, y, 0.0)
	_root.add_child(_screen_center)
	for m in 4:
		var lbl := _screen_label(34, ShibuyaLcarsUI.COL_WHITE)
		var a := m * PI / 2.0  # seat m sits at angle m * 90 deg from +Z towards +X
		lbl.basis = Basis(Vector3.UP, a) * lbl.basis
		lbl.position = Vector3(sin(a) * 0.058, y, cos(a) * 0.058)
		_root.add_child(lbl)
		_screen_seats.append(lbl)


func _screen_label(size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = 0.00062
	l.outline_size = 0
	l.modulate = col
	l.shaded = false
	l.double_sided = false
	l.basis = Basis(Vector3.RIGHT, -PI / 2.0)  # lie flat, facing up, text top towards -Z
	l.visibility_range_end = 25.0
	return l


func _build_call_bar() -> void:
	_call_layer = CanvasLayer.new()
	_call_layer.layer = 5
	_call_layer.visible = false
	add_child(_call_layer)
	var anchor := MarginContainer.new()
	anchor.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	anchor.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	anchor.grow_vertical = Control.GROW_DIRECTION_BEGIN
	anchor.add_theme_constant_override("margin_right", 32)
	anchor.add_theme_constant_override("margin_bottom", 180)
	_call_layer.add_child(anchor)
	_call_bar = HBoxContainer.new()
	_call_bar.add_theme_constant_override("separation", 14)
	anchor.add_child(_call_bar)


## Show call buttons (e.g. ["Chi", "Pon", "Pass"]); an empty list hides the bar.
func set_calls(calls: Array) -> void:
	for c in _call_bar.get_children():
		c.queue_free()
	for name in calls:
		var b := Button.new()
		b.text = String(name)
		b.custom_minimum_size = Vector2(132, 64)  # thumb-sized
		ShibuyaLcarsUI.style_lcars_button(b, ShibuyaLcarsUI.COL_PINK if name == "Pass" else ShibuyaLcarsUI.COL_CYAN, name != "Pass")
		b.add_theme_font_size_override("font_size", 24)
		b.pressed.connect(func() -> void: call_chosen.emit(String(name)))
		_call_bar.add_child(b)
	_call_layer.visible = overlay_enabled and not calls.is_empty()


# ---------------------------------------------------------------- layout
func show_state(state: Dictionary) -> void:
	_state = state
	_xf.clear()
	_custom.clear()
	_hand_xf.clear()
	var seats: Array = state.get("seats", [])
	for i in seats.size():
		var seat: Dictionary = seats[i]
		var m := _rel(i)
		_lay_melds(m, seat)
		_lay_hand(m, seat)
		_lay_pond(i, m, seat)
	_lay_wall(state.get("wall", {}))
	var n := mini(_xf.size(), MAX_TILES)
	for k in n:
		_mm.set_instance_transform(k, _xf[k])
		_mm.set_instance_custom_data(k, _custom[k])
	_mm.visible_instance_count = n
	_update_screen(state.get("console", {}))


func _put(code: String, xf: Transform3D, glow := 0.0) -> void:
	var c: Vector2 = _cells.get(code, _cells.get("blank", Vector2.ZERO))
	xf.basis = xf.basis.scaled_local(Vector3.ONE * tile_scale)
	_xf.append(xf)
	_custom.append(Color(c.x, c.y, glow, 0.0))


func _meld_right(m: int) -> float:
	return viewer_meld_x if m == 0 else float(layout.get("meld_x", 0.43))


func _norm_meld(meld) -> Dictionary:
	if meld is Dictionary:
		return meld
	return {"tiles": meld}


func _meld_width(seat: Dictionary) -> float:
	var w := 0.0
	for meld in seat.get("melds", []):
		var d := _norm_meld(meld)
		w += (d["tiles"] as Array).size() * tw + (tl - tw if int(d.get("sideways", -1)) >= 0 else 0.0) + 0.006
	return w


func _lay_hand(m: int, seat: Dictionary) -> void:
	var mk := _marker(m, "HAND").transform
	var hand: Array = seat.get("hand", [])
	var drawn: String = seat.get("drawn", "")
	var mine := m == 0
	var show_faces := mine or bool(seat.get("open", false))
	var gap := tw * 0.5
	var count := hand.size() + (1 if drawn != "" else 0)
	var width := hand.size() * tw + (gap + tw if drawn != "" else 0.0)
	var right_limit: float = _meld_right(m) - _meld_width(seat) - tw * 0.4
	var x0 := -width / 2.0
	if x0 + width > right_limit:
		x0 = right_limit - width
	var tilt := hand_tilt if mine else 0.0
	var b := Basis(Vector3.RIGHT, PI / 2.0 - tilt)
	var y := tl / 2.0 * cos(tilt) + tt / 2.0 * sin(tilt)
	for i in count:
		var code: String = drawn if i == hand.size() else String(hand[i])
		var x := x0 + tw * (i + 0.5) + (gap if i == hand.size() else 0.0)
		var lift := LIFT if mine and i == selected else 0.0
		var xf := mk * Transform3D(b, Vector3(x, y + lift, -lift * 2.0))
		_put(code if show_faces else "blank", xf, 1.0 if mine and i == selected else 0.0)
		if mine:
			_hand_xf.append(xf)


func _lay_melds(m: int, seat: Dictionary) -> void:
	var mk := _marker(m, "MELD").transform
	mk.origin += mk.basis.x * (_meld_right(m) - float(layout.get("meld_x", 0.43)))
	var cursor := 0.0
	var up := Basis()
	var side := Basis(Vector3.UP, PI / 2.0)
	var down := Basis(Vector3.BACK, PI)
	for meld in seat.get("melds", []):
		var d := _norm_meld(meld)
		var tiles: Array = d["tiles"]
		var sideways := int(d.get("sideways", -1))
		var hidden: Array = d.get("hidden", [])
		var w := tiles.size() * tw + (tl - tw if sideways >= 0 else 0.0)
		var x := cursor - w
		for k in tiles.size():
			var is_side := k == sideways
			var span := tl if is_side else tw
			var z := tl / 2.0 - tw / 2.0 if is_side else 0.0  # sideways tiles hug the player's edge
			var bas := side if is_side else (down if hidden.has(k) else up)
			_put(String(tiles[k]), mk * Transform3D(bas, Vector3(x + span / 2.0, tt / 2.0, z)))
			x += span
		cursor -= w + 0.006


func _lay_pond(seat_i: int, m: int, seat: Dictionary) -> void:
	var mk := _marker(m, "POND").transform
	var pond: Array = seat.get("pond", [])
	var riichi := int(seat.get("riichi_index", -1))
	var cols := int(layout.get("pond_cols", 6))
	var last: Array = _state.get("last_discard", [])
	var row := 0
	var col := 0
	var x := 0.0
	for i in pond.size():
		if col == cols and row < POND_ROWS_BEFORE_OVERFLOW:
			row += 1
			col = 0
			x = 0.0
		var is_side := i == riichi
		var span := tl if is_side else tw
		var z := (row + 1) * tl - tw / 2.0 if is_side else (row + 0.5) * tl
		var bas := Basis(Vector3.UP, PI / 2.0) if is_side else Basis()
		var glow := 0.6 if last.size() == 2 and int(last[0]) == seat_i and int(last[1]) == i else 0.0
		_put(String(pond[i]), mk * Transform3D(bas, Vector3(x + span / 2.0, tt / 2.0, z)), glow)
		x += span
		col += 1


func _lay_wall(wall: Dictionary) -> void:
	if wall.is_empty():
		return
	var stacks := int(wall.get("stacks", layout.get("wall_stacks", 17)))
	var present: Array = wall.get("present", [])
	var faceup: Dictionary = wall.get("faceup", {})
	var down := Basis(Vector3.BACK, PI)
	# With tile_scale the walls outgrow the model's square, so they would cross at the corners.
	# Lay them as a pinwheel instead: each wall slides tl/2 along -X, and its centre line moves
	# out to half its length, so one end stops at the next wall's inner edge and the other runs
	# past the previous wall's outer edge.
	var half_len := stacks * tw / 2.0
	var out := maxf(0.0, half_len + 0.0005 - float(layout.get("wall_z", 0.30)))
	for s in present.size():
		if not present[s]:
			continue
		var side := s / (stacks * 2)
		var k := (s % (stacks * 2)) / 2
		var lvl := s % 2
		var mk := _marker(_rel(side), "WALL").transform
		var pos := Vector3(((stacks - 1) / 2.0 - k) * tw - tl / 2.0, tt * (lvl + 0.5), out)
		var code: String = faceup.get(s, faceup.get(str(s), ""))
		_put(code if code != "" else "back", mk * Transform3D(Basis() if code != "" else down, pos))


func _update_screen(console: Dictionary) -> void:
	var key := var_to_str(console)
	if key == _screen_key:
		return
	_screen_key = key
	_screen_center.text = "%s\n%s" % [console.get("round", ""), ("Left %d" % int(console["left"])) if console.has("left") else ""]
	var seats: Array = console.get("seats", [])
	var turn := int(console.get("turn", -1))
	for m in 4:
		_screen_seats[m].text = ""
	for i in seats.size():
		var s: Dictionary = seats[i]
		var lbl := _screen_seats[_rel(i)]
		lbl.text = "%s  %d" % [s.get("wind", ""), int(s.get("score", 0))]
		lbl.modulate = ShibuyaLcarsUI.COL_YELLOW if i == turn else ShibuyaLcarsUI.COL_WHITE


# ---------------------------------------------------------------- input
func _unhandled_input(event: InputEvent) -> void:
	if not interactive or camera == null or not camera.current:
		return
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
	else:
		return
	var hit := _pick(pos)
	if hit < 0:
		if selected >= 0:
			selected = -1
			show_state(_state)
		return
	get_viewport().set_input_as_handled()
	if hit == selected:
		selected = -1
		tile_confirmed.emit(hit)
	else:
		selected = hit
		tile_selected.emit(hit)
	show_state(_state)


func _pick(screen_pos: Vector2) -> int:
	var o := camera.project_ray_origin(screen_pos)
	var d := camera.project_ray_normal(screen_pos)
	var half := Vector3(tw, tt, tl) * 0.5
	var best := -1
	var best_t := INF
	for i in _hand_xf.size():
		var inv := (_root.global_transform * _hand_xf[i]).affine_inverse()
		var t := _ray_box(inv * o, inv.basis * d, half)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = i
	return best


static func _ray_box(o: Vector3, d: Vector3, half: Vector3) -> float:
	var t0 := -INF
	var t1 := INF
	for a in 3:
		if absf(d[a]) < 1e-8:
			if absf(o[a]) > half[a]:
				return -1.0
			continue
		var ta := (-half[a] - o[a]) / d[a]
		var tb := (half[a] - o[a]) / d[a]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	return t0 if t1 >= maxf(t0, 0.0) else -1.0
