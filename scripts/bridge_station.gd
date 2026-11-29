class_name BridgeStation
extends Node3D

## The captain's chair: the ship is flown from inside its own bridge. Sitting down glides the walk camera into the
## chair, opens a holographic screen with the view along the nose, and turns the starmap into a scanner.
##
## Trek-orientation interior (2026-11-29): the bridge is the dorsal dome on Deck 1 and the chair faces the nose, so
## the holo screen is a forward viewscreen and the chair shares the hull's flight axes (HeroShip.CHAIR_FLIPPED is
## false). The old Expanse tower stacked the decks along the nose and flipped them half a turn.

signal glide_done(seated: bool)

const EYE := Vector3(0.0, 16.56, 0.34)
const EYE_PITCH := 0.10
const STAND_POS := Vector3(0.98, 15.36, 0.40)   # beside the chair, facing the windows
const SIT_TIME := 1.0
const LOOK_YAW := 1.25
const LOOK_PITCH := 0.75
const LOOK_SENSITIVITY := 0.0032

const SCREEN_SIZE := Vector2(3.6, 1.8)
const SCREEN_POS := Vector3(0.0, 17.30, -2.45)
const SCREEN_TILT := 0.16
const SCREEN_CURVE_R := 3.8
const SCREEN_FOV := 58.0
const RADAR_POS := Vector3(0.0, 16.24, -1.48)   # over the projector between helm and ops
const RADAR_TILT := 0.36
const BRIDGE_DECK := 5

enum State { UP, SITTING, SEATED, RISING }

var radar: HoloRadar
var nose_camera: Camera3D
var reticle: ShibuyaLcarsUI.FlightReticleOverlay

var _state := State.UP
var _t := 0.0
var _from := Transform3D.IDENTITY
var _cam: Camera3D
var _windows: ShipWindows
var _ship: HeroShip
var _starmap: Node3D
var _viewport: SubViewport
var _screen: MeshInstance3D
var _screen_mat: ShaderMaterial
var _power := 0.0
var _shown := false
var _look := Vector2.ZERO
var _looking := false

var _eye: Vector3 = EYE
var _stand_pos: Vector3 = STAND_POS
var _screen_pos: Vector3 = SCREEN_POS
var _radar_pos: Vector3 = RADAR_POS
var _bridge_deck: int = BRIDGE_DECK


func _init() -> void:
	name = "BridgeStation"


func configure(anchor: Dictionary) -> void:
	if anchor.is_empty():
		return
	if anchor.has("bridge_deck"):
		_bridge_deck = int(anchor["bridge_deck"])
	if anchor.get("eye", null) is Array and (anchor["eye"] as Array).size() >= 3:
		var a: Array = anchor["eye"]
		_eye = Vector3(float(a[0]), float(a[1]), float(a[2]))
	if anchor.get("stand_pos", null) is Array and (anchor["stand_pos"] as Array).size() >= 3:
		var a: Array = anchor["stand_pos"]
		_stand_pos = Vector3(float(a[0]), float(a[1]), float(a[2]))
	if anchor.get("screen_pos", null) is Array and (anchor["screen_pos"] as Array).size() >= 3:
		var a: Array = anchor["screen_pos"]
		_screen_pos = Vector3(float(a[0]), float(a[1]), float(a[2]))
		if _screen != null:
			_screen.position = _screen_pos
	if anchor.get("radar_pos", null) is Array and (anchor["radar_pos"] as Array).size() >= 3:
		var a: Array = anchor["radar_pos"]
		_radar_pos = Vector3(float(a[0]), float(a[1]), float(a[2]))
		if radar != null:
			radar.position = _radar_pos


func stand_pos() -> Vector3:
	return _stand_pos


## Call with this node already in the interior. `starmap` is the hologram that the scanner replaces.
func setup(cam: Camera3D, ship: HeroShip, windows: ShipWindows, starmap: Node3D, outside_env: Environment) -> void:
	_cam = cam
	_ship = ship
	_windows = windows
	_starmap = starmap
	process_priority = 900  # after the ship and the player have moved, before the windows

	_viewport = SubViewport.new()
	_viewport.name = "NoseView"
	_viewport.use_hdr_2d = true
	_viewport.msaa_3d = get_viewport().msaa_3d
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = Vector2i(640, 320)
	add_child(_viewport)
	nose_camera = Camera3D.new()
	nose_camera.near = 0.3
	nose_camera.far = ship.cockpit_cam.far
	nose_camera.environment = outside_env
	nose_camera.cull_mask = ShipWindows.ALL_LAYERS & ~(ShipWindows.ROOM_LAYER | ShipWindows.OWN_HULL_LAYER)
	_viewport.add_child(nose_camera)
	nose_camera.current = true
	reticle = ShibuyaLcarsUI.FlightReticleOverlay.new()
	_viewport.add_child(reticle)
	reticle.set_anchors_preset(Control.PRESET_TOP_LEFT)

	_screen_mat = ShaderMaterial.new()
	_screen_mat.shader = preload("res://shaders/holo_screen.gdshader")
	_screen_mat.set_shader_parameter("view_tex", _viewport.get_texture())
	_screen_mat.set_shader_parameter("aspect", SCREEN_SIZE.x / SCREEN_SIZE.y)
	_screen = MeshInstance3D.new()
	_screen.name = "HoloScreen"
	_screen.mesh = _curved_quad()
	_screen.material_override = _screen_mat
	_screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_screen.layers = ShipWindows.ROOM_LAYER
	_screen.position = _screen_pos
	_screen.rotation.x = SCREEN_TILT
	_screen.visible = false
	add_child(_screen)

	radar = HoloRadar.new()
	radar.position = _radar_pos
	radar.rotation.x = RADAR_TILT
	radar.visible = false
	add_child(radar)


func is_gliding() -> bool:
	return _state == State.SITTING or _state == State.RISING


func is_seated() -> bool:
	return _state == State.SEATED


func power() -> float:
	return _power


## Into the chair. Glides from wherever the camera is, or is there at once.
func sit(glide: bool) -> void:
	_from = _cam.global_transform
	_take_camera()
	_look = Vector2.ZERO
	if glide:
		_state = State.SITTING
		_t = 0.0
	else:
		_state = State.SEATED
		_pose_seated()


## Out of the chair, to the camera's own place on the walk player, which must already be standing where it should.
func rise() -> void:
	_from = seat_transform()
	_take_camera()
	_cam.global_transform = _from
	_state = State.RISING
	_t = 0.0


## Give the camera back without a glide (leaving for another zone).
func release() -> void:
	_state = State.UP
	_looking = false
	if _cam != null and _cam.top_level:
		_cam.top_level = false
		_cam.transform = Transform3D.IDENTITY


## Chase view keeps the pilot seated, but nothing on the bridge needs drawing.
func set_shown(shown: bool) -> void:
	_shown = shown
	if not shown:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func seat_transform() -> Transform3D:
	var eye := _eye
	var roll := 0.0
	if _ship != null:
		# Flight axes to room axes: x right to left, y up to ahead, nose to up
		var lag := _ship.camera_lag() * 0.22
		eye += Vector3(-lag.x, -lag.z, -lag.y)
		roll = -_ship.camera_lag_roll() * 0.35
	var b := Basis(Vector3.UP, _look.x) * Basis(Vector3.RIGHT, EYE_PITCH + _look.y) * Basis(Vector3.BACK, roll)
	return global_transform * Transform3D(b, eye)


## Holding the middle mouse button or Alt turns the pilot's head. It swings back when let go.
func _input(event: InputEvent) -> void:
	if _state != State.SEATED or not _shown:
		return
	if event is InputEventMouseMotion and _looking:
		_look.x = clampf(_look.x - event.relative.x * LOOK_SENSITIVITY, -LOOK_YAW, LOOK_YAW)
		_look.y = clampf(_look.y - event.relative.y * LOOK_SENSITIVITY, -LOOK_PITCH, LOOK_PITCH)


func _process(delta: float) -> void:
	_looking = _state == State.SEATED and _shown \
			and (Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) or Input.is_key_pressed(KEY_ALT))
	if not _looking:
		_look = _look.lerp(Vector2.ZERO, clampf(delta * 6.0, 0.0, 1.0))

	match _state:
		State.SITTING:
			_t = minf(1.0, _t + delta / SIT_TIME)
			_cam.global_transform = _from.interpolate_with(seat_transform(), smoothstep(0.0, 1.0, _t))
			if _t >= 1.0:
				_state = State.SEATED
				glide_done.emit(true)
		State.SEATED:
			_pose_seated()
		State.RISING:
			_t = minf(1.0, _t + delta / SIT_TIME)
			var head := (_cam.get_parent() as Node3D).global_transform
			_cam.global_transform = _from.interpolate_with(head, smoothstep(0.0, 1.0, _t))
			if _t >= 1.0:
				release()
				glide_done.emit(false)

	# Holograms come up as the pilot settles in
	var want := 1.0 if _state == State.SEATED or (_state == State.SITTING and _t > 0.45) else 0.0
	_power = move_toward(_power, want, delta / 0.7)
	_apply_power()


func _take_camera() -> void:
	_cam.top_level = true
	_cam.global_transform = _from


func _pose_seated() -> void:
	_cam.global_transform = seat_transform()


func _apply_power() -> void:
	var on := _power > 0.001
	_screen.visible = on
	_screen_mat.set_shader_parameter("power", _power)
	radar.visible = _power > 0.35
	radar.scale = Vector3.ONE * maxf(0.01, smoothstep(0.35, 1.0, _power))
	if _starmap != null:
		_starmap.visible = _power < 0.45
		_starmap.scale = Vector3.ONE * maxf(0.01, 1.0 - smoothstep(0.0, 0.45, _power))
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on and _shown else SubViewport.UPDATE_DISABLED
	if not on:
		return
	var root := get_viewport()
	var h := maxi(160, roundi(float(get_tree().root.size.y) * root.scaling_3d_scale * 0.52))
	var want := Vector2i(roundi(float(h) * SCREEN_SIZE.x / SCREEN_SIZE.y), h)
	if _viewport.size != want:
		_viewport.size = want
	# Marks keep a readable size whatever the video preset
	var k := maxf(1.0, float(h) / 230.0)
	reticle.mark_scale = k
	reticle.scale = Vector2(k, k)
	reticle.position = Vector2.ZERO
	reticle.size = Vector2(want) / k
	# Trek interior: straight ahead along the nose. The old tower looked up through the ceiling instead.
	var up_through := Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN), _eye) if HeroShip.CHAIR_FLIPPED \
		else Transform3D(Basis.IDENTITY, _eye)
	nose_camera.global_transform = _windows.deck_to_world(_bridge_deck) * up_through
	nose_camera.fov = SCREEN_FOV + (_ship.cockpit_cam.fov - HeroShip.BASE_COCKPIT_FOV)


## Ship space (x right, y dorsal, -z nose) as seen from the chair (x right, y up, -z ahead on the screen).
static func to_chair(v: Vector3) -> Vector3:
	if not HeroShip.CHAIR_FLIPPED:
		return v
	return Vector3(-v.x, -v.y, v.z)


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
