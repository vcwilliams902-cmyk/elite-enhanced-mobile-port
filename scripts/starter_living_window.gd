class_name StarterLivingWindow
extends Node3D

## Living-room portholes for the Starter Corvette. Each wall of the living room carries a pane that shows the sector
## outside. The pane is drawn on top of the wall, and a camera that matches the player's view (but without the ship)
## fills it, so what you see through the pane lines up with what is beyond the hull. The Starter is one model, not a
## separate interior zone, so the layers are split here: the hull goes on HULL_LAYER, which only the main camera sees.

const WINDOW_SHADER := preload("res://shaders/ship_window_portal.gdshader")
const HULL_LAYER := 1 << 11     # the Starter's own model; the window camera does not draw it
const PANE_LAYER := 1 << 12     # the panes; the window camera does not draw them either (no feedback loop)
const ALL_LAYERS := (1 << 20) - 1

## Model space of starter_ship.glb: -Z nose, +Y up, deck at y 1.05, living room about z -4.8 .. 3.0 (see
## data/deckplans/starter_ship_meta.json and tools/build_starter_ship_blender.py, Shell_Living).
const PANE_X := 2.95            # just inside the living wall (the wall shell is at 3.05)
const PANE_Y := 2.2
const PANE_Z := -0.9
const PANE_W := 1.4
const PANE_H := 1.0

var _model: Node3D
var _viewport: SubViewport
var _camera: Camera3D
var _material: ShaderMaterial
var _panes: Array[MeshInstance3D] = []
var _main_cam: Camera3D
var _active := false


## model: the Starter's ship model (its root). outside_env: the sector's environment. far: the outside draw distance.
func setup(model: Node3D, outside_env: Environment, far: float) -> void:
	_model = model
	process_priority = 1000  # after the player and the ship have moved this frame

	_viewport = SubViewport.new()
	_viewport.name = "LivingWindowView"
	_viewport.use_hdr_2d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = Vector2i(16, 16)
	add_child(_viewport)

	_camera = Camera3D.new()
	_camera.near = 0.3
	_camera.far = far
	_camera.environment = outside_env
	_camera.cull_mask = ALL_LAYERS & ~(HULL_LAYER | PANE_LAYER)
	_viewport.add_child(_camera)
	_camera.current = true

	_material = ShaderMaterial.new()
	_material.shader = WINDOW_SHADER
	_material.set_shader_parameter("outside_tex", _viewport.get_texture())
	_material.set_shader_parameter("outside_on", 0.0)

	_put_on_layer(_model, HULL_LAYER)
	_add_pane(-1.0)
	_add_pane(1.0)
	set_active(false, null)


## Only drawn while the player is walking the Starter's interior. The main camera is the walker's camera then.
func set_active(active: bool, main_cam: Camera3D) -> void:
	_active = active
	_main_cam = main_cam
	for p in _panes:
		p.visible = active
	if not active:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_viewport.size = Vector2i(16, 16)
		_material.set_shader_parameter("outside_on", 0.0)


func pane_count() -> int:
	return _panes.size()


func _process(_delta: float) -> void:
	if not _active or _main_cam == null or _model == null:
		return
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_material.set_shader_parameter("outside_on", 1.0)
	var root := get_viewport()
	var want := Vector2i((Vector2(get_tree().root.size) * root.scaling_3d_scale).round()).max(Vector2i(16, 16))
	if _viewport.size != want:
		_viewport.size = want
	_camera.fov = _main_cam.fov
	_camera.keep_aspect = _main_cam.keep_aspect
	# The same eye as the player: the hull is the only thing it leaves out, so the sector is seen as it is beyond it.
	_camera.global_transform = _main_cam.global_transform


## side -1 is the port wall, +1 the starboard wall. Each pane faces into the room.
func _add_pane(side: float) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(PANE_W, PANE_H)
	var mi := MeshInstance3D.new()
	mi.name = "LivingWindow_%s" % ("Port" if side < 0.0 else "Stbd")
	mi.mesh = quad
	mi.material_override = _material
	mi.layers = PANE_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(side * PANE_X, PANE_Y, PANE_Z)
	mi.rotation.y = -side * PI * 0.5
	mi.visible = false
	_model.add_child(mi)
	_panes.append(mi)


func _put_on_layer(node: Node, layer: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = layer
	for child in node.get_children():
		_put_on_layer(child, layer)
