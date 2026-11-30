class_name StarterCockpitHolo
extends Node3D

## Holograms over the Starter Corvette's wraparound console (2026-11-30, user's ask to bring the holo display and
## radar back): the 3D stalk scanner (HoloRadar) floating over the console's front edge, and two angled holo panels
## either side of the pilot's view, Elite style: NAV / TARGET on the left, SHIP status on the right.
##
## Lives in the starter_ship.glb model's frame (-Z nose, +Y up, deck y 1.05, pilot's eye at (0, 2.22, -7.15)).
## The console is a ring round the chair (centre z -7.45, radius 1.25..1.90, top y 1.93), see
## tools/build_starter_ship_blender.py. SpacePlayground feeds the scanner contacts and the panel readouts.

const SCANNER_POS := Vector3(0.0, 1.99, -8.40)
const SCANNER_TILT := 0.30
const SCANNER_SCALE := 0.55
const PANEL_SIZE := Vector2(0.66, 0.42)
const PANEL_PX := Vector2i(528, 336)
const PANEL_L_POS := Vector3(-0.98, 2.47, -8.50)
const PANEL_R_POS := Vector3(0.98, 2.47, -8.50)
const PANEL_YAW := 0.52
const PANEL_TILT := 0.14
const REDRAW_HZ := 12.0

var radar: HoloRadar
var nav_page: HoloPage
var ship_page: HoloPage
var power := 0.0
var want_on := false

var _panels: Array[Dictionary] = []   # {viewport, page, mat, mesh}
var _redraw_t := 0.0


func _init() -> void:
	name = "CockpitHolo"


func _ready() -> void:
	radar = HoloRadar.new()
	radar.position = SCANNER_POS
	radar.rotation.x = SCANNER_TILT
	add_child(radar)
	nav_page = HoloPage.new()
	nav_page.title = "NAV // TARGET"
	nav_page.accent = SpaceUI.COL_AMBER_HI
	ship_page = HoloPage.new()
	ship_page.title = "SHIP // SYSTEMS"
	ship_page.accent = SpaceUI.COL_CYAN_HI
	_add_panel("HoloNav", nav_page, PANEL_L_POS, PANEL_YAW, Color(1.0, 0.78, 0.42))
	_add_panel("HoloShip", ship_page, PANEL_R_POS, -PANEL_YAW, Color(0.55, 0.92, 1.0))
	set_power(0.0)


## Immediately to this power (0 off .. 1 fully open).
func set_power(p: float) -> void:
	power = clampf(p, 0.0, 1.0)
	_apply_power()


func _process(delta: float) -> void:
	var before := power
	power = move_toward(power, 1.0 if want_on else 0.0, delta / 0.8)
	if power != before:
		_apply_power()
	if power <= 0.0:
		return
	_redraw_t -= delta
	if _redraw_t <= 0.0:
		_redraw_t = 1.0 / REDRAW_HZ
		for pn in _panels:
			(pn["page"] as HoloPage).queue_redraw()
			(pn["viewport"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE


func _apply_power() -> void:
	visible = power > 0.0
	radar.visible = power > 0.3
	radar.scale = Vector3.ONE * SCANNER_SCALE * maxf(0.01, smoothstep(0.3, 1.0, power))
	for pn in _panels:
		(pn["mat"] as ShaderMaterial).set_shader_parameter("power", power)


func _add_panel(node_name: String, page: HoloPage, pos: Vector3, yaw: float, tint: Color) -> void:
	var vp := SubViewport.new()
	vp.name = node_name + "Page"
	vp.size = PANEL_PX
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.gui_disable_input = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	page.size = Vector2(PANEL_PX)
	vp.add_child(page)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/holo_panel.gdshader")
	mat.set_shader_parameter("page_tex", vp.get_texture())
	mat.set_shader_parameter("aspect", PANEL_SIZE.x / PANEL_SIZE.y)
	mat.set_shader_parameter("tint", tint)
	var q := QuadMesh.new()
	q.size = PANEL_SIZE
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = q
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.rotation = Vector3(PANEL_TILT, yaw, 0.0)
	add_child(mi)
	_panels.append({"viewport": vp, "page": page, "mat": mat, "mesh": mi})


## One hologram page: a title strip, then rows. Each row is a Dictionary:
##   {"k": label, "v": value, "col": Color}                       a key / value line
##   {"k": label, "bar": 0..1, "v": text, "col": Color}           a bar gauge
##   {"big": text, "col": Color}                                  a large line (target name)
##   {"gap": true}                                                a thin divider
class HoloPage extends Control:
	var title := ""
	var accent := Color.WHITE
	var rows: Array = []
	var footer := ""

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var w := size.x
		var hgt := size.y
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0))
		# Title strip
		draw_rect(Rect2(14, 12, w - 28, 34), Color(accent, 0.22))
		draw_rect(Rect2(14, 12, 6, 34), accent)
		draw_string(font, Vector2(30, 38), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, accent)
		var y := 62.0
		for r: Dictionary in rows:
			var col: Color = r.get("col", SpaceUI.COL_TEXT)
			if r.has("gap"):
				draw_line(Vector2(14, y + 4), Vector2(w - 14, y + 4), Color(accent, 0.35), 2.0)
				y += 12.0
			elif r.has("big"):
				draw_string(font, Vector2(16, y + 30), String(r["big"]), HORIZONTAL_ALIGNMENT_LEFT, w - 32, 32, col)
				y += 42.0
			elif r.has("bar"):
				var v := clampf(float(r["bar"]), 0.0, 1.0)
				draw_string(font, Vector2(16, y + 20), String(r.get("k", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, SpaceUI.COL_TEXT_DIM)
				var bx := 150.0
				var bw := w - bx - 100.0
				draw_rect(Rect2(bx, y + 6, bw, 16), Color(col, 0.18))
				var segs := 12
				for i in segs:
					if float(i) / float(segs) < v - 0.001:
						draw_rect(Rect2(bx + 2 + i * (bw - 4) / segs, y + 8, (bw - 4) / segs - 3, 12), col)
				draw_string(font, Vector2(w - 92, y + 20), String(r.get("v", "")), HORIZONTAL_ALIGNMENT_RIGHT, 76, 18, col)
				y += 30.0
			else:
				draw_string(font, Vector2(16, y + 20), String(r.get("k", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, SpaceUI.COL_TEXT_DIM)
				draw_string(font, Vector2(150, y + 20), String(r.get("v", "")), HORIZONTAL_ALIGNMENT_LEFT, w - 166, 20, col)
				y += 28.0
			if y > hgt - 40:
				break
		if footer != "":
			draw_string(font, Vector2(16, hgt - 16), footer, HORIZONTAL_ALIGNMENT_LEFT, w - 32, 16, Color(accent, 0.8))
