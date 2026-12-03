class_name OutpostVistaView
extends CanvasLayer

## Outpost Vista (GDD Milestone 2): the ship parked on a compact landing pad under the host world's sky, drawn in
## its own isolated 3D world behind the station menu. Thin view: it reads GameState and the host body it is handed,
## owns no career state, and hides itself as soon as GameState leaves OUTPOST_VISTA.
##
## Surface rule: a rocky planet, moon or dwarf is the ground you stand on. A gas giant or a star cannot be landed on,
## so the pad sits on a small airless moon with the host hanging huge in the sky.

const LAYER := 80  # under StationMenu (90), over the flight HUD
const TERRAIN_RADIUS := 1600.0
const TERRAIN_STEPS := 56
const PAD_CLEAR_R := 70.0  # flat ground around the pad
const ORBIT_DEG_PER_S := 2.5

var host_def: Dictionary = {}
var hull_id: String = ""
var station_title: String = ""
var surface_kind: String = ""  # "world" (host is the ground) or "moon" (host in the sky)
var has_atmosphere := false

var _container: SubViewportContainer
var _vp: SubViewport
var _world: Node3D
var _cam: Camera3D
var _ship_slot: Node3D
var _ship_radius := 20.0
var _orbit_deg := 210.0
var _label: Label
var _main_3d_was_disabled := false


func _ready() -> void:
	layer = LAYER
	visible = false
	_container = SubViewportContainer.new()
	_container.name = "VistaContainer"
	_container.stretch = true
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_vp = SubViewport.new()
	_vp.name = "VistaViewport"
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_2X
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_container.add_child(_vp)

	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_label.position = Vector2(28, 22)
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.36))
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	add_child(_label)

	GameState.view_mode_changed.connect(_on_view_mode_changed)
	set_process(false)


func _exit_tree() -> void:
	_restore_main_3d()


## Build and show the vista. host: the station's host body dictionary from SolarSystem (needs "def"; "star" is read too).
func show_vista(host: Dictionary, p_hull_id: String, title: String) -> void:
	host_def = (host.get("def", {}) as Dictionary) if host.has("def") else host
	var host_is_star := bool(host.get("star", false))
	hull_id = p_hull_id
	station_title = title
	var kind := String(host_def.get("kind", "rock"))
	surface_kind = "moon" if (host_is_star or kind == "gas" or host_def.is_empty()) else "world"
	var tex_name := String(host_def.get("tex", ""))
	has_atmosphere = surface_kind == "world" and (kind == "rock" or tex_name.contains("atmosphere"))
	_rebuild()
	var host_name := String(host_def.get("name", ""))
	_label.text = "%s\n%s" % [station_title.to_upper(),
		("SURFACE OF %s" % host_name.to_upper()) if surface_kind == "world" else ("MOON PAD — %s" % host_name.to_upper())]
	visible = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var main_vp := get_viewport()
	if main_vp != null:
		_main_3d_was_disabled = main_vp.disable_3d
		main_vp.disable_3d = true  # the flight scene is hidden behind us: don't pay to draw it
	set_process(true)


func hide_vista() -> void:
	if not visible:
		return
	visible = false
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	set_process(false)
	_restore_main_3d()


func is_showing() -> bool:
	return visible


## The pilot bought or swapped a hull at the shipyard: swap the parked model.
func sync_hull(p_hull_id: String) -> void:
	if p_hull_id == hull_id or _ship_slot == null:
		return
	hull_id = p_hull_id
	_place_ship()


func camera() -> Camera3D:
	return _cam


func parked_ship() -> Node3D:
	return _ship_slot.get_child(0) as Node3D if _ship_slot != null and _ship_slot.get_child_count() > 0 else null


func _restore_main_3d() -> void:
	var main_vp := get_viewport()
	if main_vp != null and main_vp.disable_3d and not _main_3d_was_disabled:
		main_vp.disable_3d = false


func _on_view_mode_changed(mode: int, _context: Dictionary) -> void:
	if mode != GameState.ViewMode.OUTPOST_VISTA:
		hide_vista()


func _process(delta: float) -> void:
	_orbit_deg = fposmod(_orbit_deg + ORBIT_DEG_PER_S * delta, 360.0)
	_frame_camera()


# ---------------------------------------------------------------- building

func _rebuild() -> void:
	if _world != null:
		_vp.remove_child(_world)
		_world.queue_free()
	_world = Node3D.new()
	_world.name = "VistaWorld"
	_vp.add_child(_world)

	var palette := _palette()
	_build_environment(palette)
	_build_terrain(palette)
	_build_pad(palette)
	if surface_kind == "moon" and not host_def.is_empty():
		_build_sky_body()
	_ship_slot = Node3D.new()
	_ship_slot.name = "ShipSlot"
	_world.add_child(_ship_slot)
	_place_ship()

	_cam = Camera3D.new()
	_cam.name = "VistaCamera"
	_cam.fov = 50.0
	_cam.far = 20000.0
	_world.add_child(_cam)
	_cam.current = true
	_frame_camera()


## Colours for sky, ground and haze, read from the host body.
func _palette() -> Dictionary:
	var glint: Color = host_def.get("glint", Color(0.8, 0.8, 0.85))
	var ground := Color(0.42, 0.40, 0.38)
	if surface_kind == "world":
		if String(host_def.get("name", "")) == "Earth":
			ground = Color(0.30, 0.38, 0.22)
		elif host_def.has("tint"):
			ground = (host_def["tint"] as Color) * 0.55
		else:
			ground = _texture_average(String(host_def.get("tex", "")), glint * 0.6)
	ground.a = 1.0
	var sky_top := Color(0.005, 0.008, 0.02)
	var sky_horizon := Color(0.05, 0.05, 0.07)
	if has_atmosphere:
		sky_top = glint.darkened(0.55)
		sky_horizon = glint.lerp(Color(1, 0.92, 0.8), 0.35)
	return {"ground": ground, "sky_top": sky_top, "sky_horizon": sky_horizon, "glint": glint}


static func _texture_average(tex_name: String, fallback: Color) -> Color:
	if tex_name == "":
		return fallback
	var path := SolarBodies.TEX_DIR + tex_name
	if not ResourceLoader.exists(path):
		return fallback
	var tex := load(path) as Texture2D
	var img: Image = tex.get_image() if tex != null else null
	if img == null or img.is_empty():
		return fallback
	img = img.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.resize(1, 1, Image.INTERPOLATE_BILINEAR)
	return img.get_pixel(0, 0).darkened(0.15)


func _build_environment(p: Dictionary) -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = p["sky_top"]
	sky_mat.sky_horizon_color = p["sky_horizon"]
	sky_mat.ground_horizon_color = (p["ground"] as Color).darkened(0.3)
	sky_mat.ground_bottom_color = (p["ground"] as Color).darkened(0.7)
	sky_mat.sun_angle_max = 12.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9 if has_atmosphere else 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	if has_atmosphere:
		env.fog_enabled = true
		env.fog_light_color = p["sky_horizon"]
		env.fog_density = 0.00045
		env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.name = "VistaEnvironment"
	we.environment = env
	_world.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-28.0, 140.0, 0.0)
	sun.light_energy = 1.25 if has_atmosphere else 1.6
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 400.0
	_world.add_child(sun)


## Low-poly ground: flat around the pad, rolling out to ridges at the edge. Flat-shaded with vertex colours, in the
## PS2 look the rest of the game uses.
func _build_terrain(p: Dictionary) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = hash(String(host_def.get("name", "moon")) + station_title)
	noise.frequency = 0.0022
	noise.fractal_octaves = 4
	var ground: Color = p["ground"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var step := TERRAIN_RADIUS * 2.0 / TERRAIN_STEPS
	var h := func(x: float, z: float) -> float:
		var r := Vector2(x, z).length()
		var rise := smoothstep(PAD_CLEAR_R, TERRAIN_RADIUS * 0.75, r)
		var base := noise.get_noise_2d(x, z) * 60.0 * rise
		var ridge := pow(rise, 2.2) * 260.0 * (0.6 + 0.4 * noise.get_noise_2d(x * 0.4 + 900.0, z * 0.4))
		return maxf(base + ridge, -2.0) if r > PAD_CLEAR_R else -0.05
	for iz in TERRAIN_STEPS:
		for ix in TERRAIN_STEPS:
			var x0 := -TERRAIN_RADIUS + ix * step
			var z0 := -TERRAIN_RADIUS + iz * step
			var v: Array[Vector3] = []
			for c in [Vector2(x0, z0), Vector2(x0 + step, z0), Vector2(x0 + step, z0 + step), Vector2(x0, z0 + step)]:
				v.append(Vector3(c.x, h.call(c.x, c.y), c.y))
			for tri in [[0, 1, 2], [0, 2, 3]]:
				var avg_y: float = (v[tri[0]].y + v[tri[1]].y + v[tri[2]].y) / 3.0
				var jitter := noise.get_noise_2d(x0 * 7.0 + tri[1] * 31.0, z0 * 7.0) * 0.06
				var shade := clampf(0.82 + avg_y / 900.0 + jitter, 0.6, 1.15)
				st.set_color(Color(ground.r * shade, ground.g * shade, ground.b * shade))
				st.add_vertex(v[tri[0]])
				st.add_vertex(v[tri[2]])
				st.add_vertex(v[tri[1]])
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = st.commit()
	mi.material_override = mat
	_world.add_child(mi)


func _build_pad(p: Dictionary) -> void:
	var pad := Node3D.new()
	pad.name = "LandingPad"
	_world.add_child(pad)
	var concrete := _mat(Color(0.34, 0.35, 0.37), 0.85)
	var stripe := _mat(Color(0.95, 0.62, 0.12), 0.6)
	var lamp := _mat(Color(1.0, 0.55, 0.2), 0.4, Color(1.0, 0.45, 0.12), 3.0)

	_add_cyl(pad, "PadDeck", 46.0, 46.0, 1.2, Vector3(0, 0.6, 0), concrete, 24)
	_add_cyl(pad, "PadSkirt", 49.0, 52.0, 1.0, Vector3(0, 0.3, 0), _mat(Color(0.2, 0.21, 0.23), 0.9), 24)
	# Hazard ring and the H in the middle
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 40.0
	tm.outer_radius = 41.6
	tm.rings = 48
	tm.ring_segments = 4
	ring.mesh = tm
	ring.scale = Vector3(1, 0.05, 1)
	ring.position.y = 1.22
	ring.material_override = stripe
	ring.name = "HazardRing"
	pad.add_child(ring)
	for i in 12:
		var a := TAU * i / 12.0
		var post := _add_cyl(pad, "EdgeLamp%d" % i, 0.5, 0.5, 1.2, Vector3(cos(a) * 47.0, 1.8, sin(a) * 47.0), lamp, 8)
		post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Control tower and fuel tanks just off the pad, so it reads as a working outpost
	_add_box(pad, "TowerBase", Vector3(10, 22, 10), Vector3(-72, 11, -40), _mat(Color(0.5, 0.48, 0.44), 0.8))
	_add_box(pad, "TowerCab", Vector3(15, 6, 15), Vector3(-72, 25, -40),
		_mat(Color(0.12, 0.22, 0.3), 0.2, Color(0.4, 0.75, 1.0), 1.2))
	_add_box(pad, "Hangar", Vector3(40, 14, 26), Vector3(78, 7, -58), _mat(Color(0.56, 0.53, 0.48), 0.85))
	for i in 3:
		_add_cyl(pad, "FuelTank%d" % i, 5.0, 5.0, 12.0, Vector3(-60 + i * 12.0, 6.0, 64), _mat(Color(0.82, 0.8, 0.74), 0.5), 12)
	var beacon := OmniLight3D.new()
	beacon.light_color = Color(1.0, 0.55, 0.2)
	beacon.light_energy = 2.0
	beacon.omni_range = 70.0
	beacon.position = Vector3(0, 8, 0)
	pad.add_child(beacon)


## A gas giant or the star itself filling a corner of the moon's black sky.
func _build_sky_body() -> void:
	var body := MeshInstance3D.new()
	body.name = "HostInSky"
	var sph := SphereMesh.new()
	sph.radius = 2600.0
	sph.height = 5200.0
	sph.radial_segments = 48
	sph.rings = 24
	body.mesh = sph
	var mat := StandardMaterial3D.new()
	var tex_path := SolarBodies.TEX_DIR + String(host_def.get("tex", ""))
	if host_def.has("tex") and ResourceLoader.exists(tex_path):
		mat.albedo_texture = load(tex_path)
	mat.albedo_color = host_def.get("tint", Color.WHITE)
	if bool(host_def.get("star", false)) or host_def.get("kind", "") == "star":
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	body.material_override = mat
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.position = Vector3(-5200.0, 3400.0, -11000.0)
	body.rotation_degrees = Vector3(18.0, 0.0, 12.0)
	_world.add_child(body)


func _place_ship() -> void:
	for c in _ship_slot.get_children():
		_ship_slot.remove_child(c)
		c.queue_free()
	var ship := StarportPlazaHub.build_parked_ship_for_hull(hull_id, 0.0)
	if ship == null:
		ship = _placeholder_ship()
	ship.name = "ParkedShip"
	_ship_slot.add_child(ship)
	var box := _mesh_aabb(ship)
	_ship_radius = maxf(box.size.length() * 0.5, 8.0)
	# Sit the hull on the deck, centred on the pad
	ship.position = Vector3(-box.get_center().x, 1.2 - box.position.y, -box.get_center().z)
	_ship_slot.rotation_degrees.y = 25.0


static func _placeholder_ship() -> Node3D:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(14, 4, 26)
	mi.mesh = pm
	mi.rotation_degrees.x = -90.0
	mi.position.y = 2.0
	n.add_child(mi)
	return n


func _frame_camera() -> void:
	if _cam == null:
		return
	var dist := clampf(_ship_radius * 3.2, 45.0, 260.0)
	var a := deg_to_rad(_orbit_deg)
	var target := Vector3(0.0, _ship_radius * 0.35, 0.0)
	_cam.position = target + Vector3(sin(a) * dist, _ship_radius * 0.55 + 6.0, cos(a) * dist)
	_cam.look_at(target + Vector3(0, _ship_radius * 0.25, 0), Vector3.UP)


# ---------------------------------------------------------------- helpers

static func _mesh_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			var xf := _relative_xf(root, mi)
			var b := xf * mi.mesh.get_aabb()
			out = b if first else out.merge(b)
			first = false
	return out if not first else AABB(Vector3(-5, 0, -10), Vector3(10, 4, 20))


static func _relative_xf(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


static func _mat(albedo: Color, rough: float, emit := Color.BLACK, emit_energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = rough
	if emit_energy > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_energy
	return m


static func _add_cyl(parent: Node3D, n: String, top: float, bottom: float, height: float, pos: Vector3,
		mat: Material, segs: int) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = height
	cm.radial_segments = segs
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = cm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_box(parent: Node3D, n: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi
