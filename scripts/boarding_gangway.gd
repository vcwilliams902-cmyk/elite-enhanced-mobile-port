class_name BoardingGangway
extends Node3D

## The telescoping bridge from the north skybridge to the docked ship's collar. It lives in hub space (see
## promenade_kit.gd) and replaces the fixed gangway of the kit, with the same walk line, so the kit's collision still
## fits it when it is out. Away from the ship, the level arm slides into itself, its head backs off from the ship's
## rings, and the ramp telescopes down to the skybridge.

const DECK_Y := 0.28
const MOUTH := Vector3(0.0, DECK_Y + 4.2, 20.8)        # skybridge edge, where the ramp is hinged
const HEAD_OUT := Vector3(0.0, DECK_Y + 21.6, 56.5)    # top of the ramp, start of the level arm
const HEAD_IN := Vector3(0.0, 11.35, 35.5)             # the same point when stowed
const HEAD_C1 := Vector3(0.0, HEAD_OUT.y, 38.0)        # Bezier handles: back off level first, then come down
const HEAD_C2 := Vector3(0.0, 17.0, 37.5)
const ARM_LEN := 13.5        # head to collar
const ROOT_ROOF_Z := 1.8
const VESTIBULE_LEN := 2.7
const RAMP_SECTION := 14.2
const ARM_SECTION := 4.6
const LEG_STAGE := 8.2

const ARM_TIME := 2.2
const HEAD_TIME := 5.5
const CLEAR_Z := 55.5        # nothing of the bridge may be past this when the ship lifts (its rings reach 57.1)

const HALF_W := [1.90, 1.80, 1.70]   # outer, middle, inner section
const ROOF_Y := [2.56, 2.46, 2.36]
const FLOOR_Y := [-0.06, -0.03, 0.0]

signal fully_extended
signal fully_retracted

## 0 = stowed, 1 = out to the ship
var head_t := 1.0
var arm_t := 1.0
var extended := true  # where it is going

var _mats: Dictionary
var _ramp: Node3D
var _ramp_secs: Array[Node3D] = []
var _head: Node3D
var _arm_secs: Array[Node3D] = []
var _legs: Array[Node3D] = []   # per side: lower, middle, upper
var _rams: Array[Node3D] = []
var _shutter: Node3D
var _shutter_shape: CollisionShape3D
var _beacons: Array[Node3D] = []
var _open_light: Node3D
var _shut_light: Node3D
var _clock := 0.0


static func create(mats: Dictionary) -> BoardingGangway:
	var g := BoardingGangway.new()
	g.name = "BoardingGangway"
	g._mats = mats
	g._build()
	g._pose()
	return g


func set_extended(out: bool, snap: bool = false) -> void:
	extended = out
	if snap:
		head_t = 1.0 if out else 0.0
		arm_t = head_t
		_pose()


## True when the ship can lift off without touching any of it.
func is_clear() -> bool:
	return tip_z() < CLEAR_Z


func is_out() -> bool:
	return head_t >= 1.0 and arm_t >= 1.0


func is_stowed() -> bool:
	return head_t <= 0.0 and arm_t <= 0.0


func tip_z() -> float:
	return _head_pos().z + _arm_reach()


## Node at the ship end, for signs: z = 0 is where its last section starts.
func vestibule() -> Node3D:
	return _arm_secs[2]


func _process(delta: float) -> void:
	var moving := not (is_out() if extended else is_stowed())
	if moving:
		if extended:
			head_t = move_toward(head_t, 1.0, delta / HEAD_TIME)
			if head_t >= 1.0:
				arm_t = move_toward(arm_t, 1.0, delta / ARM_TIME)
		else:
			arm_t = move_toward(arm_t, 0.0, delta / ARM_TIME)
			if arm_t <= 0.0:
				head_t = move_toward(head_t, 0.0, delta / HEAD_TIME)
		_pose()
		if extended and is_out():
			fully_extended.emit()
		elif not extended and is_stowed():
			fully_retracted.emit()
	_clock += delta
	for b in _beacons:
		b.visible = moving and fmod(_clock, 0.7) < 0.4


func _head_pos() -> Vector3:
	# Eased along the curve from out to stowed
	return HEAD_OUT.bezier_interpolate(HEAD_C1, HEAD_C2, HEAD_IN, 1.0 - smoothstep(0.0, 1.0, head_t))


func _arm_reach() -> float:
	return lerpf(ARM_SECTION + VESTIBULE_LEN, ARM_LEN, smoothstep(0.0, 1.0, arm_t))


func _pose() -> void:
	var head := _head_pos()
	var along := head - MOUTH
	var length := along.length()
	_ramp.transform = Transform3D(Basis(Vector3.RIGHT, -atan2(along.y, along.z)), MOUTH)
	var last := length - RAMP_SECTION
	_ramp_secs[0].position.z = 0.0
	_ramp_secs[1].position.z = ROOT_ROOF_Z + (last - ROOT_ROOF_Z) * 0.46  # never back through the mouth
	_ramp_secs[2].position.z = last

	_head.position = head
	var reach := _arm_reach()
	var last_arm := reach - VESTIBULE_LEN - ARM_SECTION
	_arm_secs[0].position.z = 0.0
	_arm_secs[1].position.z = last_arm * 0.5
	_arm_secs[2].position.z = last_arm

	# Legs stand on the deck under the head and slide into each other
	var top := head.y - 0.45
	var span := top - DECK_Y
	for i in _legs.size():
		var stage := i % 3
		_legs[i].position = Vector3(_legs[i].position.x, DECK_Y + (span - LEG_STAGE) * float(stage) * 0.5, head.z)

	# Hydraulic rams under the lowest ramp section
	for i in _rams.size():
		var foot := Vector3(_rams[i].get_meta("x"), DECK_Y, 25.0)
		var hold := _ramp.transform * Vector3(float(_rams[i].get_meta("x")), -0.35, 11.6)
		var dir := hold - foot
		_rams[i].transform = Transform3D(Basis(Vector3.RIGHT, atan2(dir.z, dir.y)), foot)
		(_rams[i].get_child(1) as Node3D).position.y = dir.length() - RAM_STAGE

	var out := is_out()
	_shutter.scale.y = 0.05 if out else lerpf(1.0, 0.05, smoothstep(0.92, 1.0, arm_t) * float(head_t >= 1.0))
	_shutter_shape.disabled = out
	_open_light.visible = out
	_shut_light.visible = not out


const RAM_STAGE := 5.6


func _build() -> void:
	_ramp = _node(self, "Ramp")
	for k in 3:
		var sec := _node(_ramp, "RampSection%d" % k)
		_ramp_secs.append(sec)
		_tube(sec, k, RAMP_SECTION, 5, k == 0)

	_head = _node(self, "Head")
	_build_cab(_head)
	for k in 3:
		var sec := _node(_head, "ArmSection%d" % k)
		_arm_secs.append(sec)
		_tube(sec, k, ARM_SECTION, 2, false)
	_build_vestibule(_arm_secs[2])

	for sx: float in [-1.0, 1.0]:
		for stage in 3:
			var leg := _node(self, "Leg")
			leg.position.x = sx * 2.28
			var w := 0.52 - 0.11 * float(stage)
			var b := Boxes.new()
			b.box("slate" if stage == 0 else "chrome", Vector3(0.0, LEG_STAGE * 0.5, 0.0), Vector3(w, LEG_STAGE, w + 0.14))
			if stage == 0:
				b.box("concrete", Vector3(0.0, 0.35, 0.0), Vector3(0.62, 0.34, 2.2))
				for wz: float in [-0.75, 0.75]:
					b.box("slate", Vector3(0.0, 0.22, wz), Vector3(0.5, 0.44, 0.56))
				b.box("glow_amber", Vector3(0.0, 0.56, 1.0), Vector3(0.5, 0.08, 0.16))
			b.commit_to(leg, _mats)
			_legs.append(leg)
		var ram := _node(self, "Ram")
		ram.set_meta("x", sx * 1.2)
		for part in 2:
			var piece := _node(ram, "Cylinder%d" % part)
			var b := Boxes.new()
			var w := 0.42 if part == 0 else 0.26
			b.box("slate" if part == 0 else "chrome", Vector3(0.0, RAM_STAGE * 0.5, 0.0), Vector3(w, RAM_STAGE, w))
			b.commit_to(piece, _mats)
		_rams.append(ram)

	_build_mouth()


## One section of the bridge: floor, low walls, glazing, roof, and frames at both ends.
func _tube(parent: Node3D, k: int, length: float, bays: int, root_section: bool) -> void:
	var w: float = HALF_W[k]
	var roof: float = ROOF_Y[k]
	var fl: float = FLOOR_Y[k]
	var mid := length * 0.5
	# The root section leans back as it pitches up, so its walls and roof start short of the mouth
	var wall0 := 0.75 if root_section else 0.0
	var roof0 := ROOT_ROOF_Z if root_section else 0.0
	var wl := length - wall0
	var wm := wall0 + wl * 0.5
	var rl := length - roof0
	var rm := roof0 + rl * 0.5
	var b := Boxes.new()
	b.box("pad", Vector3(0.0, fl - 0.0125, mid), Vector3(w * 2.0, 0.025, length))
	b.box("glow_cyan", Vector3(0.0, fl - 0.05, mid), Vector3(0.22, 0.04, length - 0.4))
	for sx: float in [-1.0, 1.0]:
		var x := sx * (w - 0.04)
		b.box("slate", Vector3(x, fl + 0.40, wm), Vector3(0.08, 1.0, wl))
		b.box("chrome", Vector3(x, fl + 0.94, wm), Vector3(0.10, 0.08, wl))
		b.box("sky_glass", Vector3(x, (fl + 0.98 + roof) * 0.5, rm), Vector3(0.04, roof - fl - 0.98, rl))
		b.box("chrome", Vector3(x, roof - 0.04, rm), Vector3(0.10, 0.10, rl))
		if k == 0:
			b.box("slate", Vector3(sx * (w - 0.16), fl - 0.17, mid), Vector3(0.28, 0.26, length))
	b.box("sky_glass", Vector3(0.0, roof, rm), Vector3(w * 2.0, 0.03, rl))
	for i in bays + 1:
		var z := clampf(length * float(i) / float(bays), 0.07, length - 0.07)
		if root_section and i == 0:
			z = ROOT_ROOF_Z
		for sx: float in [-1.0, 1.0]:
			b.box("chrome", Vector3(sx * (w - 0.0465), (fl + roof) * 0.5, z), Vector3(0.097, roof - fl, 0.12))
		b.box("chrome", Vector3(0.0, roof, z), Vector3(w * 2.0, 0.08, 0.12))
		if i > 0 and i < bays:
			b.box("glow_amber" if i % 2 == 0 else "glow_cyan", Vector3(0.0, fl + 0.012, z), Vector3(1.5, 0.012, 0.2))
	b.commit_to(parent, _mats)


## The room at the top of the ramp, where the slope meets the level arm. It rides on the legs.
func _build_cab(parent: Node3D) -> void:
	var b := Boxes.new()
	b.box("pad", Vector3(0.0, -0.07, 0.1), Vector3(4.1, 0.10, 2.6))
	b.box("slate", Vector3(0.0, -0.32, 0.1), Vector3(4.9, 0.36, 1.3))
	b.box("concrete", Vector3(0.0, 2.86, 0.1), Vector3(4.3, 0.22, 2.9))
	b.box("glow_cyan", Vector3(0.0, 2.73, 0.1), Vector3(3.2, 0.04, 0.24))
	for sx: float in [-1.0, 1.0]:
		b.box("slate", Vector3(sx * 2.0, 0.44, 0.1), Vector3(0.1, 1.0, 2.6))
		b.box("sky_glass", Vector3(sx * 2.0, 1.85, 0.1), Vector3(0.05, 1.82, 2.6))
		for z: float in [-1.15, 1.35]:
			b.box("chrome", Vector3(sx * 2.03, 1.36, z), Vector3(0.12, 2.8, 0.16))
	b.commit_to(parent, _mats)
	for sx: float in [-1.0, 1.0]:
		var lamp := _node(parent, "Beacon")
		var lb := Boxes.new()
		lb.box("glow_amber", Vector3(sx * 1.85, 3.12, 0.1), Vector3(0.3, 0.3, 0.3))
		lb.commit_to(lamp, _mats)
		_beacons.append(lamp)


## The wide end that meets the ship's collar.
func _build_vestibule(parent: Node3D) -> void:
	var z0 := ARM_SECTION
	var zm := z0 + VESTIBULE_LEN * 0.5
	var z1 := z0 + VESTIBULE_LEN
	var b := Boxes.new()
	b.box("pad", Vector3(0.0, -0.14, zm), Vector3(5.6, 0.28, VESTIBULE_LEN))
	b.box("concrete", Vector3(0.0, 2.85, zm), Vector3(5.8, 0.26, VESTIBULE_LEN))
	b.box("glow_amber", Vector3(0.0, 2.68, zm), Vector3(0.32, 0.06, 2.3))
	for sx: float in [-1.0, 1.0]:
		b.box("slate", Vector3(sx * 2.75, 0.475, zm), Vector3(0.14, 0.95, VESTIBULE_LEN))
		b.box("sky_glass", Vector3(sx * 2.75, 1.84, zm), Vector3(0.06, 1.76, VESTIBULE_LEN))
		b.box("slate", Vector3(sx * 2.24, 1.36, z0 + 0.06), Vector3(1.04, 2.72, 0.12))
		b.box("slate", Vector3(sx * 2.38, 1.36, z1 - 0.08), Vector3(0.86, 2.72, 0.16))
		b.box("chrome", Vector3(sx * 2.86, 1.2, z1 - 0.12), Vector3(0.16, 2.9, 0.24))
	b.box("sky_glass", Vector3(0.0, 2.56, z0 + 0.06), Vector3(3.5, 0.36, 0.12))
	b.box("amber", Vector3(0.0, 2.67, z1 - 0.1), Vector3(4.0, 0.12, 0.20))
	b.commit_to(parent, _mats)


## Fixed frame at the skybridge, with a shutter that stays down until the bridge is all the way out.
func _build_mouth() -> void:
	var frame := _node(self, "Mouth")
	frame.position = MOUTH
	var b := Boxes.new()
	for sx: float in [-1.0, 1.0]:
		b.box("slate", Vector3(sx * 2.06, 1.35, 0.05), Vector3(0.3, 2.7, 0.4))
		# Fixed side screens, covering the gap the ramp leaves as it tilts
		b.box("slate", Vector3(sx * 2.06, 0.75, 1.1), Vector3(0.1, 1.5, 1.9))
		b.box("sky_glass", Vector3(sx * 2.06, 2.15, 1.1), Vector3(0.04, 1.3, 1.9))
		b.box("chrome", Vector3(sx * 2.06, 1.4, 2.05), Vector3(0.14, 2.8, 0.14))
	b.box("slate", Vector3(0.0, 2.93, 0.05), Vector3(4.42, 0.52, 0.46))
	b.box("sky_glass", Vector3(0.0, 3.1, 0.6), Vector3(4.2, 0.04, 0.8))
	b.commit_to(frame, _mats)
	_open_light = _node(frame, "OpenLight")
	var ob := Boxes.new()
	ob.box("glow_cyan", Vector3(0.0, 2.62, -0.2), Vector3(3.6, 0.12, 0.06))
	ob.commit_to(_open_light, _mats)
	_shut_light = _node(frame, "ShutLight")
	var sb := Boxes.new()
	sb.box("glow_amber", Vector3(0.0, 2.62, -0.2), Vector3(3.6, 0.12, 0.06))
	sb.commit_to(_shut_light, _mats)

	_shutter = _node(frame, "Shutter")
	_shutter.position = Vector3(0.0, 2.67, 0.0)
	var d := Boxes.new()
	d.box("slate", Vector3(0.0, -1.335, 0.0), Vector3(3.82, 2.67, 0.08))
	for i in 6:
		d.box("amber" if i == 3 else "chrome", Vector3(0.0, -0.3 - 0.42 * float(i), -0.05), Vector3(3.7, 0.06, 0.03))
	d.commit_to(_shutter, _mats)

	var body := StaticBody3D.new()
	body.name = "ShutterBody"
	frame.add_child(body)
	_shutter_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.2, 3.0, 0.4)
	_shutter_shape.shape = box
	_shutter_shape.position = Vector3(0.0, 1.5, 0.1)
	body.add_child(_shutter_shape)


func _node(parent: Node3D, node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	return n


## Collects boxes by material and makes one mesh of them. Vertex colour darkens low faces, like the kit's baked AO.
class Boxes:
	var _st := {}

	func box(mat: String, center: Vector3, size: Vector3) -> void:
		if not _st.has(mat):
			var made := SurfaceTool.new()
			made.begin(Mesh.PRIMITIVE_TRIANGLES)
			_st[mat] = made
		var st := _st[mat] as SurfaceTool
		for axis in 3:
			for s: float in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[axis] = s
				var u := Vector3.ZERO
				u[(axis + 1) % 3] = 1.0
				var v := n.cross(u)
				var hu := u * size * 0.5
				var hv := v * size * 0.5
				var c := center + n * size * 0.5
				# Textures of the kit are laid out in metres
				var su := absf(u.dot(size))
				var sv := absf(v.dot(size))
				var quad := [c - hu - hv, c - hu + hv, c + hu + hv, c + hu - hv]
				var uvs := [Vector2(0.0, 0.0), Vector2(0.0, sv), Vector2(su, sv), Vector2(su, 0.0)]
				for k: int in [0, 1, 2, 0, 2, 3]:
					var p: Vector3 = quad[k]
					var shade := 1.0 if axis != 1 else (1.0 if s > 0.0 else 0.72)
					if axis != 1 and p.y < center.y and size.y > 0.5:
						shade = 0.78
					st.set_normal(n)
					st.set_uv(uvs[k])
					st.set_color(Color(shade, shade, shade))
					st.add_vertex(p)

	func commit_to(parent: Node3D, mats: Dictionary) -> void:
		var mesh := ArrayMesh.new()
		for key: String in _st:
			(_st[key] as SurfaceTool).commit(mesh)
			mesh.surface_set_material(mesh.get_surface_count() - 1, mats.get(key) as Material)
		var mi := MeshInstance3D.new()
		mi.name = "Mesh"
		mi.mesh = mesh
		mi.visibility_range_end = 1500.0
		parent.add_child(mi)
