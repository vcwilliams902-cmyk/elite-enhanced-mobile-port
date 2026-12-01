class_name ShipWindows
extends Node

## Live windows for the ship's interior. The five decks are a zone far away from the hull they belong to, so the
## panes work like portals: a second camera stands in the real hull where the player would be, sees the sector, and
## its picture is put on the glass by screen position. Every window looks into the same space, so one camera is
## enough for all of them. It only draws while a pane of the player's deck is in view.

const WINDOW_SHADER := preload("res://shaders/ship_window_portal.gdshader")

## Render layers. The room and the sector do not see or light each other.
const ROOM_LAYER := 1 << 10
const OWN_HULL_LAYER := 1 << 11  # the parts of the player's own ship that would block the view from inside
const ALL_LAYERS := (1 << 20) - 1

const GLASS_MATERIAL := "TNG_Glass"
const OUTER_WALL_M := 3.9        # glass closer to the middle than this is a partition, not a window
const DECK_HEIGHT := 3.8         # floor to floor inside
const HULL_FLOOR_H := 3.6        # floor to floor in the hull model, before its scale
const HULL_FLOOR_Y := 0.1        # top of the lowest hull floor
const AIRLOCK_DECK := 2
const AIRLOCK_X := 5.6           # outer face of the boarding door, inside
const COLLAR_Z := 5.75           # outer face of the docking collar, hull model units
const COLLAR_STEP := 0.55        # the gangway's floor is lower than the hull's, and the portholes are above eye level
const CLOSE_PANE_M := 3.0        # closer than this a pane counts as in view

var _viewport: SubViewport
var _camera: Camera3D
var _material: ShaderMaterial
var _zone: Node3D
var _ship_model: Node3D
var _main_camera: Camera3D
var _panes: Dictionary = {}      # deck number -> Array of PackedVector3Array (pane corners, zone space)
var _active := false

var _deck_count: int = 5
var _deck_height: float = DECK_HEIGHT
var _deck_hull_y: Array[float] = []
var _airlock_deck: int = AIRLOCK_DECK
var _airlock_x: float = AIRLOCK_X
var _airlock_collar_override: bool = true
var _all_glass_is_outer: bool = false
## Trek-orientation interior: decks are horizontal, so room +Y is the hull's dorsal (-Z in the model) and the room's
## nose (-Z) is the model's +Y. Each deck hangs on its own anchor point in model units.
var _room_basis := Basis.IDENTITY
var _deck_anchor: Array[Vector3] = []


## zone: the interior. ship_model: the hull the rooms are in (+Y nose, +Z docking collar).
func setup(zone: Node3D, ship_model: Node3D, outside_env: Environment, far: float, config: Dictionary = {}) -> void:
	_zone = zone
	_ship_model = ship_model
	if not config.is_empty():
		_deck_count = maxi(1, int(config.get("deck_count", _deck_count)))
		_deck_height = float(config.get("deck_height", _deck_height))
		_airlock_deck = int(config.get("airlock_deck", _airlock_deck))
		_airlock_x = float(config.get("airlock_x", _airlock_x))
		_airlock_collar_override = bool(config.get("airlock_collar_override", _airlock_collar_override))
		_all_glass_is_outer = bool(config.get("all_glass_is_outer", _all_glass_is_outer))
		_deck_hull_y.clear()
		if String(config.get("room_basis", "")) == "trek":
			_room_basis = Basis(Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3(0.0, -1.0, 0.0))
		_deck_anchor.clear()
		var da: Variant = config.get("deck_anchor", [])
		if da is Array:
			for v in (da as Array):
				if v is Array and (v as Array).size() >= 3:
					_deck_anchor.append(Vector3(float(v[0]), float(v[1]), float(v[2])))
		var hy: Variant = config.get("deck_hull_y", [])
		if hy is Array:
			for v in (hy as Array):
				_deck_hull_y.append(float(v))
	process_priority = 1000  # after everything that moves the player, the ship or the sector

	_viewport = SubViewport.new()
	_viewport.name = "OutsideView"
	_viewport.use_hdr_2d = true  # stays linear: the pane is tonemapped once, with the room
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = Vector2i(16, 16)
	add_child(_viewport)

	_camera = Camera3D.new()
	_camera.near = 0.3
	_camera.far = far
	_camera.environment = outside_env
	_camera.cull_mask = ALL_LAYERS & ~(ROOM_LAYER | OWN_HULL_LAYER)
	_viewport.add_child(_camera)
	_camera.current = true

	_material = ShaderMaterial.new()
	_material.shader = WINDOW_SHADER
	_material.set_shader_parameter("outside_tex", _viewport.get_texture())

	for node in zone.find_children("*", "MeshInstance3D", true, false):
		_split_glass(node as MeshInstance3D)
	_set_room_layer(zone)
	_hide_blocking_hull(ship_model)


func set_active(active: bool, main_camera: Camera3D) -> void:
	_active = active
	_main_camera = main_camera
	main_camera.cull_mask = ROOM_LAYER if active else ALL_LAYERS
	if not active:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_viewport.size = Vector2i(16, 16)
		_material.set_shader_parameter("outside_on", 0.0)


## Lights and sky of the sector must leave the room alone.
static func keep_out_of_room(light: Light3D) -> void:
	light.light_cull_mask &= ~ROOM_LAYER


func is_drawing() -> bool:
	return _viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS


func outside_camera() -> Camera3D:
	return _camera


func _process(_delta: float) -> void:
	if not _active or _main_camera == null:
		return
	var eye := _zone.global_transform.affine_inverse() * _main_camera.global_transform
	var deck := clampi(floori((eye.origin.y + 0.05) / _deck_height) + 1, 1, _deck_count)
	var draw := _any_pane_in_view(deck, eye.origin)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if draw else SubViewport.UPDATE_DISABLED
	_material.set_shader_parameter("outside_on", 1.0 if draw else 0.0)
	if not draw:
		_viewport.size = Vector2i(16, 16)
		return
	var root := get_viewport()
	var want := Vector2i((Vector2(get_tree().root.size) * root.scaling_3d_scale).round()).max(Vector2i(16, 16))
	if _viewport.size != want:
		_viewport.size = want
	_camera.fov = _main_camera.fov
	_camera.keep_aspect = _main_camera.keep_aspect
	_camera.global_transform = deck_to_world(deck) * eye


## Where a deck of the interior is in the world. Rooms are drawn at true size (the hull is the model scaled up), so
## each deck is hung on its own floor of the hull and what is outside keeps its real size.
func deck_to_world(deck: int) -> Transform3D:
	var hull := _ship_model.global_transform
	var basis := hull.basis.orthonormalized()
	var hull_y := _deck_hull_y[deck - 1] if (deck >= 1 and deck <= _deck_hull_y.size()) else (HULL_FLOOR_Y + HULL_FLOOR_H * float(deck - 1))
	var anchor := Vector3(0.0, hull_y, 0.0)
	if deck >= 1 and deck <= _deck_anchor.size():
		anchor = _deck_anchor[deck - 1]
	var room := Transform3D(Basis.IDENTITY, Vector3(0.0, -_deck_height * float(deck - 1), 0.0))
	if _airlock_collar_override and deck == _airlock_deck:
		# The boarding door is in the starboard wall of the room and at the tail collar of the hull, so this deck's
		# view is turned to make the door's portholes look down the gangway.
		anchor.z = COLLAR_Z
		anchor.y -= COLLAR_STEP
		room = Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3.ZERO) * room.translated(Vector3(-_airlock_x, 0.0, 0.0))
	return Transform3D(basis * _room_basis, hull * anchor) * room


func _any_pane_in_view(deck: int, eye: Vector3) -> bool:
	for pane: PackedVector3Array in _panes.get(deck, []):
		for p in pane:
			if eye.distance_to(p) < CLOSE_PANE_M or _main_camera.is_position_in_frustum(_zone.to_global(p)):
				return true
	return false


## Give the outer glass of a mesh its own surface with the window material. Partitions keep theirs.
## Glass surfaces of a mesh become portal panes (outer windows) or stay glass (partitions). The mesh may hold other
## surfaces too (block-kit chunks keep every paint in one mesh); those are kept as they are.
func _split_glass(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	var glass: Array[int] = []
	for s in mi.mesh.get_surface_count():
		var mat := mi.mesh.surface_get_material(s)
		if mat != null and mat.resource_name == GLASS_MATERIAL:
			glass.append(s)
	if glass.is_empty():
		return
	var to_zone := _zone.global_transform.affine_inverse() * mi.global_transform
	var st_out := SurfaceTool.new()
	st_out.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_out := 0
	var rebuilt := ArrayMesh.new()
	for s in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(s)
		var mat := mi.get_active_material(s)
		if not glass.has(s):
			rebuilt.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			rebuilt.surface_set_material(rebuilt.get_surface_count() - 1, mat)
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			idx.resize(verts.size())
			for i in verts.size():
				idx[i] = i
		var st_in := SurfaceTool.new()
		st_in.begin(Mesh.PRIMITIVE_TRIANGLES)
		var n_in := 0
		for t in range(0, idx.size(), 3):
			var c := Vector3.ZERO
			var pane := PackedVector3Array()
			for k in 3:
				var p := to_zone * verts[idx[t + k]]
				pane.append(p)
				c += p / 3.0
			pane.append(c)
			var x := absf(c.x)
			var z := absf(c.z)
			var outer := _all_glass_is_outer or (maxf(maxf(x, z), (x + z) * sqrt(0.5)) > OUTER_WALL_M)
			var st := st_out if outer else st_in
			for k in 3:
				st.set_normal(norms[idx[t + k]])
				st.add_vertex(verts[idx[t + k]])
			if outer:
				n_out += 1
				var deck := clampi(floori(c.y / _deck_height) + 1, 1, _deck_count)
				if not _panes.has(deck):
					_panes[deck] = []
				_panes[deck].append(pane)
			else:
				n_in += 1
		if n_in > 0:
			st_in.commit(rebuilt)
			rebuilt.surface_set_material(rebuilt.get_surface_count() - 1, mat)
	if n_out > 0:
		var window := MeshInstance3D.new()
		window.name = "Window_" + mi.name
		window.mesh = st_out.commit()
		window.material_override = _material
		window.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.get_parent().add_child(window)
		window.transform = mi.transform
	if rebuilt.get_surface_count() == 0:
		mi.visible = false
	else:
		mi.mesh = rebuilt   # each surface carries the material that was showing on it
		for i in rebuilt.get_surface_count():
			mi.set_surface_override_material(i, null)


func _set_room_layer(node: Node) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = ROOM_LAYER
	if node is Light3D:
		(node as Light3D).light_cull_mask = ROOM_LAYER
	if node is DirectionalLight3D:
		(node as DirectionalLight3D).sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	for child in node.get_children():
		_set_room_layer(child)


## The rings, pylons, drives and landing gear can be seen from the windows. The body around the rooms cannot.
func _hide_blocking_hull(node: Node) -> void:
	for child in node.get_children():
		var n := String(child.name)
		if n.begins_with("Alcubierre_") or n == "LandingGear" or n.contains("Thruster") or n.contains("MainDrive"):
			continue
		if child is VisualInstance3D:
			(child as VisualInstance3D).layers = OWN_HULL_LAYER
		_hide_blocking_hull(child)
