class_name TNGSlidingDoor
extends Node3D

## Reusable chamfered twin-leaf TNG sliding pocket door (no BlockGrid dependency).
## Works in both procedural/GLB ship interiors and the O'Neill Promenade.
## Opens smoothly whenever any node in the "door_opener" group approaches on the same deck.

var _width: float = 1.6
var _height: float = 2.45
var _thickness: float = 0.14
var _style: String = "standard"
## "v4": the leaves are meshes modelled with their room (DoorLeaf_* in a v4 room glb); this node only supplies the
## moving collision bodies and the opening logic, and the room reparents its leaf meshes onto leaf_bodies().
var _visual: String = ""
var _open_radius: float = 2.3
var _slide_speed: float = 3.2
var _open_t: float = 0.0

var _leaf_l: AnimatableBody3D
var _leaf_r: AnimatableBody3D
var _strip_mat: ShaderMaterial

static var _mat_cache: Dictionary = {}


static func create(cfg: Dictionary) -> TNGSlidingDoor:
	var door := TNGSlidingDoor.new()
	var lbl := String(cfg.get("label", ""))
	if lbl != "":
		door.name = "Door_" + lbl.validate_node_name()
	door._style = String(cfg.get("style", "standard"))
	door._visual = String(cfg.get("visual", ""))
	door._width = maxf(0.8, float(cfg.get("width", 1.6)))
	door._height = maxf(1.8, float(cfg.get("height", 2.45)))
	door._thickness = clampf(float(cfg.get("thickness", 0.14)), 0.06, 0.30)
	door._open_radius = maxf(1.2, float(cfg.get("open_radius", 2.3)))
	door._slide_speed = maxf(0.5, float(cfg.get("slide_speed", 3.2)))
	var pos: Variant = cfg.get("position", cfg.get("pos", Vector3.ZERO))
	if pos is Vector3:
		door.position = pos as Vector3
	elif pos is Array and (pos as Array).size() >= 3:
		var a: Array = pos
		door.position = Vector3(float(a[0]), float(a[1]), float(a[2]))
	door.rotation.y = float(cfg.get("rotation_y", cfg.get("rot_y", 0.0)))
	door.set_meta("door_style", door._style)
	if lbl != "":
		door.set_meta("door_label", lbl)
	door._build_door()
	return door


func leaf_bodies() -> Array[AnimatableBody3D]:
	return [_leaf_l, _leaf_r]


func is_open() -> bool:
	return _open_t > 0.7


func open_fraction() -> float:
	return _open_t


func _physics_process(delta: float) -> void:
	if not is_inside_tree():
		return
	var target := 0.0
	var center := global_position + Vector3(0.0, _height * 0.5, 0.0)
	for o in get_tree().get_nodes_in_group("door_opener"):
		if not (o is Node3D):
			continue
		var n := o as Node3D
		if not n.is_inside_tree():
			continue
		var dy := absf(n.global_position.y - center.y)
		if dy < 2.2 and n.global_position.distance_to(center) <= _open_radius:
			target = 1.0
			break
	_open_t = move_toward(_open_t, target, delta * _slide_speed)
	var slide := smoothstep(0.0, 1.0, _open_t) * (_width * 0.48)
	if _leaf_l != null:
		_leaf_l.position.x = -_width * 0.25 - slide
	if _leaf_r != null:
		_leaf_r.position.x = _width * 0.25 + slide


func _build_door() -> void:
	var mats := _style_materials(_style)
	var leaf_w := _width * 0.5 - 0.008
	var mid_y := _height * 0.5
	var bevel := minf(0.03, _thickness * 0.3)

	for s in [-1.0, 1.0]:
		var body := AnimatableBody3D.new()
		body.name = "LeafBodyL" if s < 0.0 else "LeafBodyR"
		body.sync_to_physics = false
		body.position = Vector3(s * _width * 0.25, 0.0, 0.0)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(maxf(0.2, _width * 0.5 - 0.02), _height, _thickness)
		col.shape = shape
		col.position = Vector3(0.0, mid_y, 0.0)
		body.add_child(col)

		if _visual == "v4":
			pass  # leaves come from the room's glb
		elif _style == "glass":
			# Translucide glass leaf wrapped in brushed steel/navy stiles (never named TNG_Glass)
			_add_mesh(body, "GlassPane", Vector3(leaf_w - 0.14, _height - 0.34, _thickness * 0.25),
				Vector3(0.0, mid_y, 0.0), mats["glass"])
			_add_mesh(body, "BottomRail", Vector3(leaf_w, 0.24, _thickness),
				Vector3(0.0, 0.12, 0.0), mats["frame"])
			_add_mesh(body, "TopRail", Vector3(leaf_w, 0.14, _thickness),
				Vector3(0.0, _height - 0.07, 0.0), mats["frame"])
			_add_mesh(body, "OuterStile", Vector3(0.09, _height - 0.18, _thickness),
				Vector3(s * (leaf_w * 0.5 - 0.045), mid_y, 0.0), mats["frame"])
			_add_mesh(body, "InnerStile", Vector3(0.07, _height - 0.18, _thickness * 0.9),
				Vector3(-s * (leaf_w * 0.5 - 0.035), mid_y, 0.0), mats["trim"])
			_add_mesh(body, "CenterStrip", Vector3(0.024, _height - 0.30, _thickness + 0.012),
				Vector3(-s * (leaf_w * 0.5 - 0.012), mid_y, 0.0), mats["strip"])
		else:
			# Primary pocket leaf slab + chamfered inset trim panels + horizontal mid-rib + glowing seam
			_add_mesh(body, "LeafSlab", Vector3(leaf_w, _height, _thickness * 0.72),
				Vector3(0.0, mid_y, 0.0), mats["base"])
			var inset_w := maxf(0.16, leaf_w - 0.14)
			_add_mesh(body, "UpperPanel", Vector3(inset_w, _height * 0.40, _thickness - bevel * 0.2),
				Vector3(0.0, _height * 0.72, 0.0), mats["trim"])
			_add_mesh(body, "LowerPanel", Vector3(inset_w, _height * 0.36, _thickness - bevel * 0.2),
				Vector3(0.0, _height * 0.24, 0.0), mats["trim"])
			_add_mesh(body, "MidRib", Vector3(leaf_w - 0.02, 0.09, _thickness + 0.016),
				Vector3(0.0, _height * 0.46, 0.0), mats["frame"])
			if _style == "airlock":
				_add_mesh(body, "AirlockBrace", Vector3(leaf_w * 0.76, 0.12, _thickness + 0.028),
					Vector3(0.0, _height * 0.72, 0.0), mats["accent"])
				_add_mesh(body, "AirlockHazard", Vector3(leaf_w - 0.04, 0.09, _thickness + 0.024),
					Vector3(0.0, 0.07, 0.0), mats["accent"])
			# Center meeting edge emissive light strip
			_add_mesh(body, "EdgeGlow", Vector3(0.028, _height - 0.18, _thickness + 0.018),
				Vector3(-s * (leaf_w * 0.5 - 0.014), mid_y, 0.0), mats["strip"])

		add_child(body)
		if s < 0.0:
			_leaf_l = body
		else:
			_leaf_r = body

	if _visual == "v4":
		return
	# Compact LCARS keypad touchplates on both jamb sides (front & back faces of the doorframe)
	var jamb_x := _width * 0.5 + 0.12
	var jamb_z := _thickness * 0.65
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_mesh(self, "KeypadBack", Vector3(0.11, 0.26, 0.022),
				Vector3(sx * jamb_x, 1.32, sz * jamb_z), mats["frame"])
			_add_mesh(self, "KeypadGlow", Vector3(0.075, 0.20, 0.028),
				Vector3(sx * jamb_x, 1.32, sz * jamb_z), mats["strip"])


func _add_mesh(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _style_materials(style: String) -> Dictionary:
	if _mat_cache.has(style):
		return _mat_cache[style] as Dictionary
	var st_tint := Color(0.14, 0.24, 0.44)
	var out := {}
	if style == "glass":
		var glass_mat := ShaderMaterial.new()
		glass_mat.shader = preload("res://shaders/ship_canopy_glass.gdshader")
		glass_mat.resource_name = "DoorGlass"  # Must NEVER be TNG_Glass so ShipWindows ignores it
		glass_mat.set_shader_parameter("tint_color", Color(0.26, 0.68, 0.90))
		glass_mat.set_shader_parameter("base_alpha", 0.24)
		glass_mat.set_shader_parameter("fresnel_alpha", 0.56)
		glass_mat.set_shader_parameter("glint_strength", 0.52)
		out["glass"] = glass_mat
		out["frame"] = PS2MaterialLib.make_material(Color(0.16, 0.24, 0.36), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.30, false, true)
		out["trim"] = PS2MaterialLib.make_material(Color(0.68, 0.78, 0.88), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.45, false, true)
		out["strip"] = PS2MaterialLib.make_material(Color(0.32, 0.92, 1.0), null, Vector2.ONE, Color(0.32, 0.92, 1.0), 1.35, st_tint, false, 0.0, 0.0, false, true)
	elif style == "airlock":
		var tex := PS2TextureGen.make_tng_door_panel_texture(Color(0.86, 0.48, 0.18), Color(0.18, 0.28, 0.42), Color(1.0, 0.68, 0.24), 128)
		out["base"] = PS2MaterialLib.make_material(Color(0.22, 0.30, 0.42), tex, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.25, false, true)
		out["trim"] = PS2MaterialLib.make_material(Color(0.86, 0.48, 0.16), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.20, false, true)
		out["frame"] = PS2MaterialLib.make_material(Color(0.12, 0.16, 0.22), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.35, false, true)
		out["accent"] = PS2MaterialLib.make_material(Color(0.95, 0.62, 0.18), null, Vector2.ONE, Color(0.45, 0.25, 0.05), 0.35, st_tint, false, 0.0, 0.15, false, true)
		out["strip"] = PS2MaterialLib.make_material(Color(1.0, 0.70, 0.24), null, Vector2.ONE, Color(1.0, 0.70, 0.24), 1.45, st_tint, false, 0.0, 0.0, false, true)
	elif style == "head":
		var tex := PS2TextureGen.make_tng_door_panel_texture(Color(0.56, 0.68, 0.78), Color(0.24, 0.34, 0.46), Color(0.32, 0.90, 1.0), 128)
		out["base"] = PS2MaterialLib.make_material(Color(0.68, 0.78, 0.86), tex, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.18, false, true)
		out["trim"] = PS2MaterialLib.make_material(Color(0.36, 0.48, 0.58), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.15, false, true)
		out["frame"] = PS2MaterialLib.make_material(Color(0.14, 0.20, 0.28), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.30, false, true)
		out["strip"] = PS2MaterialLib.make_material(Color(0.34, 0.90, 0.82), null, Vector2.ONE, Color(0.34, 0.90, 0.82), 1.25, st_tint, false, 0.0, 0.0, false, true)
	else:
		# Classic TNG beige/slate + amber/teal inset pocket door
		var tex := PS2TextureGen.make_tng_door_panel_texture(Color(0.22, 0.50, 0.70), Color(0.12, 0.26, 0.40), Color(0.32, 0.94, 1.0), 128)
		out["base"] = PS2MaterialLib.make_material(Color(0.84, 0.76, 0.66), tex, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.18, false, true)
		out["trim"] = PS2MaterialLib.make_material(Color(0.28, 0.44, 0.58), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.22, false, true)
		out["frame"] = PS2MaterialLib.make_material(Color(0.12, 0.16, 0.24), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, false, 0.0, 0.35, false, true)
		out["strip"] = PS2MaterialLib.make_material(Color(0.30, 0.90, 1.0), null, Vector2.ONE, Color(0.30, 0.90, 1.0), 1.35, st_tint, false, 0.0, 0.0, false, true)
	_mat_cache[style] = out
	return out
