class_name TransitCar
extends Node3D

## A JET ORBITAL car (2026-11-29): a Japanese commuter "densha" style light-rail car you can walk around in.
## Stainless body with a colour stripe, three double doors a side, long bench seats along the walls, hand straps on
## rails, grab poles at the doors, LED route boards over the doors and ceiling light strips. Built from boxes, with
## walking collision (floor, roof, walls, benches and closing doors).
##
## Local frame: floor at y = 0, x across (+ right), -z is the front (direction of travel), centred on the car.
## The same builder makes the real cars parked at the two stations and the copy the rider is in while the car runs
## (TransitLine); that copy's windows are given a portal material that shows the outside along the route.

signal doors_moved(open_fraction: float)

const LEN := 20.0
const HALF_W := 1.47            # outside half width (2.94 m body)
const IN_HALF_W := 1.33         # inside face of the side walls
const ROOF_Y := 2.42            # inside ceiling
const BODY_TOP := 3.05
const DOOR_Z := [-6.4, 0.0, 6.4]
const DOOR_W := 1.30
const DOOR_H := 1.95
const WIN_Y0 := 0.95
const WIN_Y1 := 1.95
const LAYER := 1                 # walker collides with layer 1
const MODEL_PATH := "res://assets/models/transit/jet_orbital_car.glb"

var stripe_color := Color(0.10, 0.62, 0.36)   # JR-style green stripe
var route_text := "PROMENADE BAY"
var _leaves: Array[Dictionary] = []   # {node, closed_x, open_x, col}
var _open_t := 1.0
var _open_target := 1.0
var _glass: Array[MeshInstance3D] = []
var _boards: Array[Label3D] = []
var _body: StaticBody3D


static func make(color: Color = Color(0.10, 0.62, 0.36)) -> TransitCar:
	var c := TransitCar.new()
	c.stripe_color = color
	c._build()
	return c


func _mat(col: Color, glow: float = 0.0, gloss: float = 0.0) -> Material:
	return PS2MaterialLib.make_material(col, null, Vector2.ONE, col if glow > 0.0 else Color.BLACK, glow,
		Color(0.26, 0.24, 0.26), false, 0.0, gloss)


func _build() -> void:
	_body = StaticBody3D.new()
	_body.name = "CarCollision"
	_body.collision_layer = LAYER
	_body.collision_mask = 0
	add_child(_body)

	var packed: PackedScene = load(MODEL_PATH) as PackedScene if ResourceLoader.exists(MODEL_PATH) else null
	if packed != null:
		_build_from_glb(packed)
		return

	var steel := _mat(Color(0.80, 0.82, 0.84), 0.0, 0.35)
	var steel_dk := _mat(Color(0.46, 0.48, 0.52), 0.0, 0.2)
	var stripe := _mat(stripe_color, 0.15)
	var cream := _mat(Color(0.92, 0.90, 0.84))
	var floor_m := _mat(Color(0.44, 0.46, 0.50))
	var seat := _mat(Color(0.20, 0.36, 0.66))
	var seat_dk := _mat(Color(0.12, 0.22, 0.42))
	var light := _mat(Color(0.95, 0.98, 1.0), 2.4)
	var strap := _mat(Color(0.95, 0.95, 0.92), 0.0, 0.2)
	var yellow := _mat(Color(0.98, 0.80, 0.16), 0.3)
	var black := _mat(Color(0.06, 0.07, 0.09), 0.0, 0.4)
	var glass := _mat(Color(0.55, 0.75, 0.88), 0.05, 0.6)

	# Floor and underframe, roof
	_box("Floor", Vector3(0, -0.06, 0), Vector3(IN_HALF_W * 2.0, 0.12, LEN - 0.4), floor_m, true)
	_box("Underframe", Vector3(0, -0.45, 0), Vector3(HALF_W * 2.0 - 0.1, 0.7, LEN - 1.0), steel_dk)
	_box("Ceiling", Vector3(0, ROOF_Y + 0.05, 0), Vector3(IN_HALF_W * 2.0, 0.1, LEN - 0.4), cream, true)
	_box("Roof", Vector3(0, BODY_TOP - 0.25, 0), Vector3(HALF_W * 2.0 - 0.2, 0.5, LEN - 0.3), steel)
	for x: float in [-0.55, 0.55]:
		_box("LightStrip", Vector3(x, ROOF_Y - 0.01, 0), Vector3(0.18, 0.03, LEN - 1.6), light)

	# Side walls: solid below and above the window band, window posts, door openings left clear
	for sx: float in [-1.0, 1.0]:
		var wx := sx * (IN_HALF_W + 0.07)
		var ox := sx * (HALF_W - 0.02)
		var spans := _wall_spans()
		for sp: Vector2 in spans:
			var zc := (sp.x + sp.y) * 0.5
			var ln := sp.y - sp.x
			_box("WallLow", Vector3(wx, WIN_Y0 * 0.5, zc), Vector3(0.14, WIN_Y0, ln), cream, true)
			_box("WallHigh", Vector3(wx, (WIN_Y1 + ROOF_Y) * 0.5, zc), Vector3(0.14, ROOF_Y - WIN_Y1, ln), cream, true)
			_box("SkinLow", Vector3(ox, WIN_Y0 * 0.5 - 0.2, zc), Vector3(0.05, WIN_Y0 + 0.4, ln), steel)
			_box("SkinHigh", Vector3(ox, (WIN_Y1 + BODY_TOP) * 0.5 - 0.15, zc), Vector3(0.05, BODY_TOP - WIN_Y1 - 0.3, ln), steel)
			_box("Stripe", Vector3(ox + sx * 0.01, WIN_Y0 - 0.12, zc), Vector3(0.04, 0.16, ln), stripe)
			# Window panes with posts every ~1.5 m
			var n := maxi(1, int(round(ln / 1.5)))
			for k in n:
				var z0 := sp.x + ln * float(k) / float(n)
				var z1 := sp.x + ln * float(k + 1) / float(n)
				var pane := _box("Glass", Vector3(ox - sx * 0.04, (WIN_Y0 + WIN_Y1) * 0.5, (z0 + z1) * 0.5), Vector3(0.02, WIN_Y1 - WIN_Y0, z1 - z0 - 0.1), glass)
				_glass.append(pane)
				_box("Post", Vector3(wx, (WIN_Y0 + WIN_Y1) * 0.5, z0), Vector3(0.14, WIN_Y1 - WIN_Y0, 0.1), cream, true)
			_box("Post", Vector3(wx, (WIN_Y0 + WIN_Y1) * 0.5, sp.y), Vector3(0.14, WIN_Y1 - WIN_Y0, 0.1), cream, true)
			# Long bench seat along this stretch of wall (densha style), with a kick panel
			if ln > 2.0:
				var bx := sx * (IN_HALF_W - 0.27)
				_box("Bench", Vector3(bx, 0.42, zc), Vector3(0.48, 0.12, ln - 0.5), seat, true)
				_box("BenchBack", Vector3(sx * (IN_HALF_W - 0.06), 0.72, zc), Vector3(0.1, 0.5, ln - 0.5), seat_dk)
				_box("BenchKick", Vector3(sx * (IN_HALF_W - 0.31), 0.18, zc), Vector3(0.36, 0.36, ln - 0.5), steel_dk, true)
				_box("BenchEnd", Vector3(bx, 0.62, sp.x + 0.25), Vector3(0.5, 0.5, 0.04), steel)
				_box("BenchEnd", Vector3(bx, 0.62, sp.y - 0.25), Vector3(0.5, 0.5, 0.04), steel)
		# Doors: frame, two sliding leaves, a yellow sill and the LED route board above
		for dz: float in DOOR_Z:
			_box("DoorSill", Vector3(sx * (IN_HALF_W + 0.04), 0.005, dz), Vector3(0.26, 0.01, DOOR_W), yellow)
			_box("DoorHead", Vector3(wx, (DOOR_H + ROOF_Y) * 0.5, dz), Vector3(0.14, ROOF_Y - DOOR_H, DOOR_W + 0.1), cream, true)
			_box("DoorSkinHead", Vector3(ox, (DOOR_H + BODY_TOP) * 0.5 - 0.15, dz), Vector3(0.05, BODY_TOP - DOOR_H - 0.3, DOOR_W + 0.1), steel)
			for side: float in [-1.0, 1.0]:
				var leaf := Node3D.new()
				leaf.name = "DoorLeaf"
				add_child(leaf)
				var closed_z := dz + side * DOOR_W * 0.25
				var open_z := dz + side * (DOOR_W * 0.75 + 0.05)
				leaf.position = Vector3(sx * (IN_HALF_W + 0.02), 0.0, closed_z)
				var mi := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.05, DOOR_H, DOOR_W * 0.5)
				mi.mesh = bm
				mi.position.y = DOOR_H * 0.5
				mi.material_override = steel
				leaf.add_child(mi)
				var win := MeshInstance3D.new()
				var wm := BoxMesh.new()
				wm.size = Vector3(0.06, 0.8, DOOR_W * 0.36)
				win.mesh = wm
				win.position.y = 1.45
				win.material_override = glass
				leaf.add_child(win)
				_glass.append(win)
				var cs := CollisionShape3D.new()
				var sh := BoxShape3D.new()
				sh.size = Vector3(0.08, DOOR_H, DOOR_W * 0.5)
				cs.shape = sh
				cs.position = Vector3(sx * (IN_HALF_W + 0.02), DOOR_H * 0.5, closed_z)
				_body.add_child(cs)
				_leaves.append({"node": leaf, "closed": closed_z, "open": open_z, "col": cs, "x": sx * (IN_HALF_W + 0.02)})
			var board := Label3D.new()
			board.text = route_text
			board.font_size = 48
			board.pixel_size = 0.0017
			board.modulate = Color(1.0, 0.62, 0.12)
			board.outline_size = 0
			board.position = Vector3(sx * (IN_HALF_W - 0.02), DOOR_H + 0.2, dz)
			board.rotation.y = -sx * PI * 0.5
			add_child(board)
			_boards.append(board)
			_box("BoardBack", Vector3(sx * (IN_HALF_W + 0.01), DOOR_H + 0.2, dz), Vector3(0.04, 0.16, 1.2), black)
			# Grab poles either side of the door, inside
			for pz: float in [dz - DOOR_W * 0.5 - 0.15, dz + DOOR_W * 0.5 + 0.15]:
				_cyl("Pole", Vector3(sx * (IN_HALF_W - 0.25), ROOF_Y * 0.5, pz), 0.02, ROOF_Y, steel)

	# Hand-strap rails along the ceiling, straps hanging every 0.4 m away from the doors
	for sx: float in [-1.0, 1.0]:
		var rx := sx * (IN_HALF_W - 0.45)
		_box("StrapRail", Vector3(rx, ROOF_Y - 0.12, 0), Vector3(0.03, 0.03, LEN - 1.0), steel)
		var z := -LEN * 0.5 + 0.8
		while z < LEN * 0.5 - 0.8:
			var near_door := false
			for dz: float in DOOR_Z:
				if absf(z - dz) < DOOR_W * 0.5 + 0.2:
					near_door = true
			if not near_door:
				_box("Strap", Vector3(rx, ROOF_Y - 0.32, z), Vector3(0.02, 0.36, 0.02), strap)
				_box("StrapRing", Vector3(rx, ROOF_Y - 0.55, z), Vector3(0.02, 0.12, 0.12), strap)
			z += 0.4

	# Ends: a cab bulkhead with a door window at each end, nose skin and headlights outside
	for ez: float in [-1.0, 1.0]:
		var zc := ez * (LEN * 0.5 - 0.2)
		_box("EndWall", Vector3(0, ROOF_Y * 0.5, zc), Vector3(IN_HALF_W * 2.0, ROOF_Y, 0.14), cream, true)
		_box("EndWindow", Vector3(0, 1.45, zc - ez * 0.08), Vector3(0.6, 0.7, 0.02), glass)
		_box("Nose", Vector3(0, BODY_TOP * 0.5 - 0.2, ez * (LEN * 0.5 + 0.1)), Vector3(HALF_W * 2.0, BODY_TOP + 0.4, 0.3), steel)
		_box("NoseStripe", Vector3(0, WIN_Y0 - 0.12, ez * (LEN * 0.5 + 0.26)), Vector3(HALF_W * 2.0 - 0.1, 0.16, 0.04), stripe)
		_box("NoseWindow", Vector3(0, 1.7, ez * (LEN * 0.5 + 0.26)), Vector3(HALF_W * 1.6, 0.9, 0.03), black)
		for hx: float in [-0.95, 0.95]:
			_box("Headlight", Vector3(hx, 0.75, ez * (LEN * 0.5 + 0.27)), Vector3(0.28, 0.14, 0.03), light)
	# Interior lamps (two), so the cabin is lit wherever it is
	for lz: float in [-5.0, 5.0]:
		var l := OmniLight3D.new()
		l.position = Vector3(0, ROOF_Y - 0.3, lz)
		l.omni_range = 9.0
		l.light_energy = 0.9
		l.light_color = Color(1.0, 0.97, 0.92)
		l.shadow_enabled = false
		add_child(l)
	_apply_doors()


## Build the car visuals from the Blender densha GLB while keeping exact walkable collision, animated doors & portal glass.
func _build_from_glb(packed: PackedScene) -> void:
	var model := packed.instantiate() as Node3D
	model.name = "TrainModel"
	add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if m.name == "Car_Glass" or m.name.begins_with("DoorGlass_"):
			_glass.append(m)

	# Walkable collision: floor, ceiling, side walls, benches, and cab bulkheads
	_col_box(Vector3(0, -0.06, 0), Vector3(IN_HALF_W * 2.0, 0.12, LEN - 0.4))
	_col_box(Vector3(0, ROOF_Y + 0.05, 0), Vector3(IN_HALF_W * 2.0, 0.10, LEN - 0.4))
	for sx: float in [-1.0, 1.0]:
		var wx := sx * (IN_HALF_W + 0.07)
		for sp: Vector2 in _wall_spans():
			var zc := (sp.x + sp.y) * 0.5
			var ln := sp.y - sp.x
			_col_box(Vector3(wx, ROOF_Y * 0.5, zc), Vector3(0.14, ROOF_Y, ln))
			if ln > 2.0:
				_col_box(Vector3(sx * (IN_HALF_W - 0.27), 0.28, zc), Vector3(0.48, 0.56, ln - 0.5))
		for dz: float in DOOR_Z:
			_col_box(Vector3(wx, (DOOR_H + ROOF_Y) * 0.5, dz), Vector3(0.14, ROOF_Y - DOOR_H, DOOR_W + 0.1))
			# Interior LED route board above each door
			var board := Label3D.new()
			board.text = route_text
			board.font_size = 48
			board.pixel_size = 0.0017
			board.modulate = Color(1.0, 0.62, 0.12)
			board.outline_size = 0
			board.position = Vector3(sx * (IN_HALF_W - 0.04), DOOR_H + 0.20, dz)
			board.rotation.y = -sx * PI * 0.5
			add_child(board)
			_boards.append(board)
	for ez: float in [-1.0, 1.0]:
		_col_box(Vector3(0, ROOF_Y * 0.5, ez * (LEN * 0.5 - 0.45)), Vector3(IN_HALF_W * 2.0, ROOF_Y, 0.16))

	# Bind the 12 Blender DoorLeaf_* nodes to animated sliding + door collision shapes
	for side_idx in 2:
		var sx: float = -1.0 if side_idx == 0 else 1.0
		var side_ch: String = "L" if side_idx == 0 else "R"
		for di in DOOR_Z.size():
			var dy_blender: float = DOOR_Z[di]
			var dz_godot: float = -dy_blender  # glTF maps Blender +Y -> Godot -Z
			for leaf_ch: String in ["A", "B"]:
				var leaf_name := "DoorLeaf_%s%d_%s" % [side_ch, di, leaf_ch]
				var leaf := model.find_child(leaf_name, true, false) as Node3D
				if leaf == null:
					continue
				var closed_z := leaf.position.z
				var dir_z := 1.0 if closed_z >= dz_godot else -1.0
				var open_z := closed_z + dir_z * (DOOR_W * 0.5 + 0.05)
				var cs := CollisionShape3D.new()
				var sh := BoxShape3D.new()
				sh.size = Vector3(0.08, DOOR_H, DOOR_W * 0.5)
				cs.shape = sh
				cs.position = Vector3(sx * (IN_HALF_W + 0.05), DOOR_H * 0.5, closed_z)
				_body.add_child(cs)
				_leaves.append({"node": leaf, "closed": closed_z, "open": open_z, "col": cs, "x": sx * (IN_HALF_W + 0.05)})

	# Two interior lamps so the cabin is warmly lit everywhere
	for lz: float in [-5.0, 5.0]:
		var l := OmniLight3D.new()
		l.position = Vector3(0, ROOF_Y - 0.3, lz)
		l.omni_range = 9.5
		l.light_energy = 1.0
		l.light_color = Color(1.0, 0.97, 0.92)
		l.shadow_enabled = false
		add_child(l)
	_apply_doors()


func _col_box(pos: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = pos
	_body.add_child(cs)


## Stretches of side wall between the doors and the ends.
func _wall_spans() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var z := -LEN * 0.5 + 0.35
	for dz: float in DOOR_Z:
		out.append(Vector2(z, dz - DOOR_W * 0.5 - 0.05))
		z = dz + DOOR_W * 0.5 + 0.05
	out.append(Vector2(z, LEN * 0.5 - 0.35))
	return out


func _box(node_name: String, pos: Vector3, size: Vector3, mat: Material, solid: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if solid:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.position = pos
		_body.add_child(cs)
	return mi


func _cyl(node_name: String, pos: Vector3, r: float, h: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 8
	mi.mesh = cm
	mi.position = pos
	mi.material_override = mat
	add_child(mi)


## Doors -------------------------------------------------------------------------------------------------------
func set_doors(open: bool, instant: bool = false) -> void:
	_open_target = 1.0 if open else 0.0
	if instant:
		_open_t = _open_target
		_apply_doors()


func doors_open_fraction() -> float:
	return _open_t


func _process(delta: float) -> void:
	if not is_equal_approx(_open_t, _open_target):
		_open_t = move_toward(_open_t, _open_target, delta * 1.4)
		_apply_doors()
		doors_moved.emit(_open_t)


func _apply_doors() -> void:
	var s := smoothstep(0.0, 1.0, _open_t)
	for l: Dictionary in _leaves:
		var z := lerpf(float(l["closed"]), float(l["open"]), s)
		(l["node"] as Node3D).position.z = z
		var cs: CollisionShape3D = l["col"]
		cs.position.z = z
		cs.disabled = _open_t > 0.6  # open leaves are inside the wall pockets


## Whether a world point is inside the cabin.
func contains(world_p: Vector3) -> bool:
	var p := to_local(world_p)
	return absf(p.x) < IN_HALF_W and p.y > -0.3 and p.y < ROOF_Y and absf(p.z) < LEN * 0.5 - 0.3


## The running copy's windows show the outside through this material.
func set_window_material(mat: Material) -> void:
	for g in _glass:
		g.material_override = mat


func set_route_text(text: String) -> void:
	route_text = text
	for b in _boards:
		b.text = text


func set_render_layer(mask: int) -> void:
	for n in find_children("*", "VisualInstance3D", true, false):
		(n as VisualInstance3D).layers = mask
