class_name StarterCockpitHolo
extends Node3D

## Holograms over the Starter Corvette's wraparound console (2026-11-30, user's ask to bring the holo display and
## radar back): the 3D stalk scanner (HoloRadar) floating over the console's front edge, and two angled holo panels
## either side of the pilot's view, Elite style: NAV / TARGET on the left, SHIP status on the right.
##
## Lives in the starter_ship.glb model's frame (-Z nose, +Y up, deck y 1.05, pilot's eye at (0, 2.22, -7.15)).
## The console is a ring round the chair (centre z -7.45, radius 1.25..1.90, top y 1.93), see
## tools/build_starter_ship_blender.py. SpacePlayground feeds the scanner contacts and the panel readouts.

const SCANNER_POS := Vector3(0.0, 1.97, -8.05)
const SCANNER_TILT := 0.30
const SCANNER_SCALE := 0.36
const RIG_RADAR_OFFSET := Vector3(0.0, 0.045, 0.16)  # Pulls the holo disc back & up from the dash lip to prevent clipping
const SCREEN_SIZE := Vector2(2.45, 1.34)
const SCREEN_POS := Vector3(0.0, 2.38, -8.38)
const SCREEN_TILT := 0.08
const SCREEN_CURVE_R := 1.45
const SCREEN_FOV := 68.0
const NOSE_CAM_POS := Vector3(0.0, 2.22, -16.85)  # 0.75 m ahead of the chassis nose tip (z -16.08); inside the hull the feed is black
const PANEL_SIZE := Vector2(0.72, 0.45)
const PANEL_PX := Vector2i(688, 432)
const PANEL_L_POS := Vector3(-1.16, 2.32, -7.92)
const PANEL_R_POS := Vector3(1.16, 2.32, -7.92)
const PANEL_YAW := 0.68
const PANEL_TILT := 0.14
const REDRAW_HZ := 12.0

var radar: HoloRadar
var nav_page: HoloPage
var ship_page: HoloPage
var nose_camera: Camera3D
var reticle: SpaceUI.FlightReticleOverlay
var power := 0.0
var want_on := false
var viewscreen_enabled := false  # Off for direct-view glass canopies; enable only for closed capital bridges
var nose_cam_local: Vector3 = NOSE_CAM_POS

var _ship: HeroShip = null
var _view_vp: SubViewport
var _screen: MeshInstance3D
var _screen_mat: ShaderMaterial
var _panels: Array[Dictionary] = []   # {viewport, page, mat, mesh}
var _redraw_t := 0.0


func _init() -> void:
	name = "CockpitHolo"


func _ready() -> void:
	process_priority = 900  # after HeroShip updates, so the nose camera tracks without 1-frame lag

	_view_vp = SubViewport.new()
	_view_vp.name = "NoseView"
	_view_vp.use_hdr_2d = true
	_view_vp.msaa_3d = Viewport.MSAA_DISABLED
	_view_vp.gui_disable_input = true
	_view_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view_vp.size = Vector2i(16, 16)
	add_child(_view_vp)

	nose_camera = Camera3D.new()
	nose_camera.name = "NoseCamera"
	nose_camera.near = 0.3
	nose_camera.far = _ship.cockpit_cam.far if (_ship != null and _ship.cockpit_cam != null) else 800000.0
	nose_camera.cull_mask = ShipWindows.ALL_LAYERS & ~ShipWindows.ROOM_LAYER
	_view_vp.add_child(nose_camera)
	nose_camera.current = true

	reticle = SpaceUI.FlightReticleOverlay.new()
	_view_vp.add_child(reticle)
	reticle.set_anchors_preset(Control.PRESET_TOP_LEFT)

	_screen_mat = ShaderMaterial.new()
	_screen_mat.shader = preload("res://shaders/holo_screen.gdshader")
	_screen_mat.set_shader_parameter("view_tex", _view_vp.get_texture())
	_screen_mat.set_shader_parameter("aspect", SCREEN_SIZE.x / SCREEN_SIZE.y)
	_screen = MeshInstance3D.new()
	_screen.name = "HoloScreen"
	_screen.mesh = _curved_quad()
	_screen.material_override = _screen_mat
	_screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_screen.position = SCREEN_POS
	_screen.rotation.x = SCREEN_TILT
	_screen.visible = false
	add_child(_screen)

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


func setup_viewscreen(ship: HeroShip, outside_env: Environment = null) -> void:
	_ship = ship
	if nose_camera != null:
		if _ship != null and _ship.cockpit_cam != null:
			nose_camera.far = _ship.cockpit_cam.far
		if outside_env != null:
			nose_camera.environment = outside_env


## Immediately to this power (0 off .. 1 fully open).
func set_power(p: float) -> void:
	power = clampf(p, 0.0, 1.0)
	_apply_power()


func align_to_rig(rig: Node3D) -> void:
	if rig == null or not rig.has_method("socket_transform"):
		return
	position = rig.position
	if radar != null:
		var rxf: Transform3D = rig.call("socket_transform", "RadarSocket") as Transform3D
		rxf.origin += RIG_RADAR_OFFSET
		radar.transform = rxf
	for pn in _panels:
		var mi: MeshInstance3D = pn["mesh"] as MeshInstance3D
		if mi == null:
			continue
		if mi.name == "HoloNav":
			var nxf: Transform3D = rig.call("socket_transform", "NavSocket") as Transform3D
			mi.transform = nxf
			mi.scale = Vector3.ONE * 0.62
		elif mi.name == "HoloShip":
			var sxf: Transform3D = rig.call("socket_transform", "ShipSocket") as Transform3D
			mi.transform = sxf
			mi.scale = Vector3.ONE * 0.62


func _process(delta: float) -> void:
	var before := power
	power = move_toward(power, 1.0 if want_on else 0.0, delta / 0.8)
	if power != before:
		_apply_power()
	if power <= 0.001:
		return
	if viewscreen_enabled:
		_sync_nose_view()
	_redraw_t -= delta
	if _redraw_t <= 0.0:
		_redraw_t = 1.0 / REDRAW_HZ
		for pn in _panels:
			(pn["page"] as HoloPage).queue_redraw()
			(pn["viewport"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE


func _apply_power() -> void:
	var on := power > 0.001
	visible = on
	var screen_on := on and viewscreen_enabled
	if _screen != null:
		_screen.visible = screen_on
		_screen_mat.set_shader_parameter("power", power)
	if _view_vp != null:
		_view_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if screen_on else SubViewport.UPDATE_DISABLED
		if not screen_on:
			_view_vp.size = Vector2i(16, 16)
	if screen_on:
		_sync_nose_view()
	radar.visible = power > 0.3
	radar.scale = Vector3.ONE * SCANNER_SCALE * maxf(0.01, smoothstep(0.3, 1.0, power))
	for pn in _panels:
		(pn["mat"] as ShaderMaterial).set_shader_parameter("power", power)


func _sync_nose_view() -> void:
	if _view_vp == null or nose_camera == null:
		return
	var root := get_viewport()
	if root != null and get_tree() != null:
		var h := maxi(240, roundi(float(get_tree().root.size.y) * root.scaling_3d_scale * 0.72))
		var want := Vector2i(roundi(float(h) * SCREEN_SIZE.x / SCREEN_SIZE.y), h)
		if _view_vp.size != want:
			_view_vp.size = want
		if reticle != null:
			var k := maxf(1.0, float(h) / 230.0)
			reticle.mark_scale = k
			reticle.scale = Vector2(k, k)
			reticle.position = Vector2.ZERO
			reticle.size = Vector2(want) / k
	nose_camera.global_transform = global_transform * Transform3D(Basis.IDENTITY, nose_cam_local)
	var fov_boost := (_ship.cockpit_cam.fov - HeroShip.BASE_COCKPIT_FOV) if (_ship != null and _ship.cockpit_cam != null) else 0.0
	nose_camera.fov = SCREEN_FOV + fov_boost


func _curved_quad() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N := 16
	var col := func(i: int) -> Array:
		var u := float(i) / float(N)
		var a := (u - 0.5) * SCREEN_SIZE.x / SCREEN_CURVE_R
		return [u, Vector3(sin(a) * SCREEN_CURVE_R, 0.0, (1.0 - cos(a)) * SCREEN_CURVE_R)]
	for i in N:
		var a: Array = col.call(i)
		var b: Array = col.call(i + 1)
		var up := Vector3(0.0, SCREEN_SIZE.y * 0.5, 0.0)
		var quad := [[a, -up, 1.0], [a, up, 0.0], [b, up, 0.0], [a, -up, 1.0], [b, up, 0.0], [b, -up, 1.0]]
		for q: Array in quad:
			st.set_normal(Vector3.BACK)
			st.set_uv(Vector2(q[0][0], q[2]))
			st.add_vertex((q[0][1] as Vector3) + (q[1] as Vector3))
	return st.commit()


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

	## Text with a dark offset shadow, so light readouts stay legible over the grey cockpit behind the glass.
	func _txt(pos: Vector2, s: String, align: HorizontalAlignment, width: float, fsize: int, col: Color) -> void:
		var font := ThemeDB.fallback_font
		draw_string(font, pos + Vector2(1.5, 1.5), s, align, width, fsize, Color(0, 0, 0, 0.9))
		draw_string(font, pos, s, align, width, fsize, col)

	func _draw() -> void:
		var w := size.x
		var hgt := size.y
		# Smoked obsidian glass: near-black fill; the shader turns this into alpha so the walls show through dimly.
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.015, 0.02, 0.025))
		# Title strip
		draw_rect(Rect2(14, 12, w - 28, 34), Color(accent, 0.22))
		draw_rect(Rect2(14, 12, 6, 34), accent)
		_txt(Vector2(30, 38), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, accent)
		var y := 62.0
		for r: Dictionary in rows:
			var col: Color = r.get("col", SpaceUI.COL_TEXT)
			if r.has("gap"):
				draw_line(Vector2(14, y + 4), Vector2(w - 14, y + 4), Color(accent, 0.35), 2.0)
				y += 12.0
			elif r.has("big"):
				_txt(Vector2(16, y + 30), String(r["big"]), HORIZONTAL_ALIGNMENT_LEFT, w - 32, 32, col)
				y += 42.0
			elif r.has("bar"):
				var v := clampf(float(r["bar"]), 0.0, 1.0)
				_txt(Vector2(16, y + 20), String(r.get("k", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, SpaceUI.COL_TEXT_DIM)
				var bx := 150.0
				var bw := w - bx - 100.0
				draw_rect(Rect2(bx, y + 6, bw, 16), Color(col, 0.18))
				var segs := 12
				for i in segs:
					if float(i) / float(segs) < v - 0.001:
						draw_rect(Rect2(bx + 2 + i * (bw - 4) / segs, y + 8, (bw - 4) / segs - 3, 12), col)
				_txt(Vector2(w - 92, y + 20), String(r.get("v", "")), HORIZONTAL_ALIGNMENT_RIGHT, 76, 18, col)
				y += 30.0
			else:
				_txt(Vector2(16, y + 20), String(r.get("k", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, SpaceUI.COL_TEXT_DIM)
				_txt(Vector2(150, y + 20), String(r.get("v", "")), HORIZONTAL_ALIGNMENT_LEFT, w - 166, 20, col)
				y += 28.0
			if y > hgt - 40:
				break
		if footer != "":
			_txt(Vector2(16, hgt - 16), footer, HORIZONTAL_ALIGNMENT_LEFT, w - 32, 16, Color(accent, 0.8))
