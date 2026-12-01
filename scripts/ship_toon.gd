class_name ShipToon
extends RefCounted

## Anime finish for a ship model: lit (non-glowing) StandardMaterial3D surfaces are drawn with the cel shader, and
## every mesh that has one gets an ink outline shell plus ink lines along its hard edges (creases). Glows, glass, strobes and plumes keep their own materials.
## apply() remembers the originals, so set_enabled() can flip between the old and new look (F10 on the hero ship).

const CEL_SHADER := preload("res://shaders/ship_cel.gdshader")
const INK_SHADER := preload("res://shaders/ship_ink_outline.gdshader")
const CREASE_SHADER := preload("res://shaders/ship_ink_crease.gdshader")
const OUTLINE_NAME := "InkOutline"
const CREASE_NAME := "InkCrease"
const CREASE_ANGLE_DEG := 32.0   # edges folding more than this are inked
const ORIG_META := "toon_orig_mats"
const TOON_META := "toon_mats"

static var _cel_cache: Dictionary = {}      # source material key -> ShaderMaterial
static var _shell_cache: Dictionary = {}    # "mesh key:surfaces" -> ArrayMesh with smoothed normals
static var _crease_cache: Dictionary = {}   # "mesh key:surfaces" -> ribbon ArrayMesh (or null)
static var _ink_mat: ShaderMaterial = null
static var _crease_mat: ShaderMaterial = null


static func clear_caches() -> void:
	_cel_cache.clear()
	_shell_cache.clear()
	_crease_cache.clear()
	_ink_mat = null
	_crease_mat = null


static func _prune_id_cache(cache: Dictionary, limit: int = 64) -> void:
	if cache.size() <= limit:
		return
	var dead: Array = []
	for k in cache.keys():
		var ks := str(k)
		if ks.begins_with("id:"):
			var id_str := ks.substr(3).get_slice(":", 0)
			if id_str.is_valid_int() and not is_instance_id_valid(id_str.to_int()):
				dead.append(k)
	for k in dead:
		cache.erase(k)


static func ink_material() -> ShaderMaterial:
	if _ink_mat == null:
		_ink_mat = ShaderMaterial.new()
		_ink_mat.shader = INK_SHADER
	return _ink_mat


static func crease_material() -> ShaderMaterial:
	if _crease_mat == null:
		_crease_mat = ShaderMaterial.new()
		_crease_mat.shader = CREASE_SHADER
	return _crease_mat


## Converts the ship under root. shadow_tint matches the world's palette.
static func apply(root: Node, shadow_tint: Color = Color(0.20, 0.28, 0.56)) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or not mi.visible or mi.name == OUTLINE_NAME or mi.name == CREASE_NAME or mi.has_meta(ORIG_META):
			continue
		if mi.material_override != null:
			continue  # already has a dedicated look (glass, glow, cutout hull)
		var origs: Array = []
		var toons: Array = []
		var converted: Array[int] = []
		for si in range(mi.mesh.get_surface_count()):
			origs.append(mi.get_surface_override_material(si))
			var src := mi.get_active_material(si)
			var cel := _cel_for(src, shadow_tint)
			toons.append(cel if cel != null else mi.get_surface_override_material(si))
			if cel != null:
				converted.append(si)
		if converted.is_empty():
			continue
		mi.set_meta(ORIG_META, origs)
		mi.set_meta(TOON_META, toons)
		_add_outline(mi, converted)
	set_enabled(root, true)


static func set_enabled(root: Node, on: bool) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.name == OUTLINE_NAME or mi.name == CREASE_NAME:
			mi.visible = on
			continue
		if not mi.has_meta(ORIG_META):
			continue
		var mats: Array = mi.get_meta(TOON_META if on else ORIG_META)
		for si in range(mini(mats.size(), mi.mesh.get_surface_count())):
			mi.set_surface_override_material(si, mats[si])


static func is_enabled(root: Node) -> bool:
	var o := root.find_child(OUTLINE_NAME, true, false) as MeshInstance3D
	return o != null and o.visible


static func _cel_for(src: Material, shadow_tint: Color) -> ShaderMaterial:
	if not (src is StandardMaterial3D):
		return null
	var s := src as StandardMaterial3D
	if s.emission_enabled or s.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED \
			or s.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return null
	var key := ("p:" + s.resource_path) if s.resource_path != "" else ("id:" + str(s.get_instance_id()))
	if _cel_cache.has(key):
		return _cel_cache[key]
	_prune_id_cache(_cel_cache)
	var m := ShaderMaterial.new()
	m.shader = CEL_SHADER
	m.resource_name = s.resource_name + "_Cel"
	m.set_shader_parameter("albedo_color", s.albedo_color)
	m.set_shader_parameter("use_texture", s.albedo_texture != null)
	if s.albedo_texture != null:
		m.set_shader_parameter("albedo_tex", s.albedo_texture)
	var has_nrm := s.normal_enabled and s.normal_texture != null
	m.set_shader_parameter("use_normal", has_nrm)
	if has_nrm:
		m.set_shader_parameter("normal_tex", s.normal_texture)
	m.set_shader_parameter("uv_scale", Vector2(s.uv1_scale.x, s.uv1_scale.y))
	m.set_shader_parameter("metallic", s.metallic)
	m.set_shader_parameter("shadow_tint", shadow_tint)
	_cel_cache[key] = m
	return m


## Ink is drawn only from the painted (converted) surfaces: glows and glass stay clean.
static func _add_outline(mi: MeshInstance3D, surfs: Array[int]) -> void:
	var crease := _crease_for(mi.mesh, surfs)
	if crease != null:
		var c := MeshInstance3D.new()
		c.name = CREASE_NAME
		c.mesh = crease
		c.material_override = crease_material()
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.layers = mi.layers
		c.extra_cull_margin = 2.0
		mi.add_child(c)
	var shell := _shell_for(mi.mesh, surfs)
	if shell == null:
		return
	var o := MeshInstance3D.new()
	o.name = OUTLINE_NAME
	o.mesh = shell
	o.material_override = ink_material()
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	o.layers = mi.layers
	mi.add_child(o)


## One-surface copy of the mesh whose normals are averaged over every vertex at the same spot, so the pushed-out
## shell has no cracks along hard edges.
static func _shell_for(mesh: Mesh, surfs: Array[int]) -> ArrayMesh:
	var mkey := ("p:" + mesh.resource_path) if mesh.resource_path != "" else ("id:" + str(mesh.get_instance_id()))
	var key := "%s:%s" % [mkey, str(surfs)]
	if _shell_cache.has(key):
		return _shell_cache[key]
	_prune_id_cache(_shell_cache)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for si: int in surfs:
		if mesh.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arr := mesh.surface_get_arrays(si)
		var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var sn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var base := verts.size()
		verts.append_array(sv)
		if sn.size() == sv.size():
			norms.append_array(sn)
		else:
			for i in range(sv.size()):
				norms.append(Vector3.ZERO)
		if arr[Mesh.ARRAY_INDEX] != null:
			for i: int in (arr[Mesh.ARRAY_INDEX] as PackedInt32Array):
				idx.append(base + i)
		else:
			for i in range(sv.size()):
				idx.append(base + i)
	if verts.is_empty():
		_shell_cache[key] = null
		return null
	# Average the normals of all corners that share a position (1 mm grid).
	var sums: Dictionary = {}
	for i in range(verts.size()):
		var k := Vector3i((verts[i] * 1000.0).round())
		sums[k] = (sums.get(k, Vector3.ZERO) as Vector3) + norms[i]
	for i in range(verts.size()):
		var n: Vector3 = sums[Vector3i((verts[i] * 1000.0).round())]
		norms[i] = n.normalized() if n.length_squared() > 1e-8 else norms[i]
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_shell_cache[key] = am
	return am


static func _qkey(v: Vector3) -> Vector3i:
	return Vector3i((v * 1000.0).round())


## Ribbons along the mesh's hard edges: edges whose two faces fold more than CREASE_ANGLE_DEG, and open edges.
## Corners at the same spot are merged first, so UV seams and split normals do not count as edges.
static func _crease_for(mesh: Mesh, surfs: Array[int]) -> ArrayMesh:
	var mkey := ("p:" + mesh.resource_path) if mesh.resource_path != "" else ("id:" + str(mesh.get_instance_id()))
	var key := "%s:%s" % [mkey, str(surfs)]
	if _crease_cache.has(key):
		return _crease_cache[key]
	_prune_id_cache(_crease_cache)
	var pos_of: Dictionary = {}   # Vector3i -> Vector3
	var edges: Dictionary = {}    # [Vector3i, Vector3i] sorted -> Array of face normals
	for si: int in surfs:
		if mesh.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arr := mesh.surface_get_arrays(si)
		var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(sv.size()))
		for t in range(0, ix.size() - 2, 3):
			var p: Array[Vector3] = [sv[ix[t]], sv[ix[t + 1]], sv[ix[t + 2]]]
			var fn: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
			if fn.length_squared() < 1e-12:
				continue
			fn = fn.normalized()
			var k: Array[Vector3i] = [_qkey(p[0]), _qkey(p[1]), _qkey(p[2])]
			for j in 3:
				pos_of[k[j]] = p[j]
				var a: Vector3i = k[j]
				var b: Vector3i = k[(j + 1) % 3]
				if a == b:
					continue
				var ek: Array = [a, b] if (a.x < b.x or (a.x == b.x and (a.y < b.y or (a.y == b.y and a.z < b.z)))) else [b, a]
				if not edges.has(ek):
					edges[ek] = []
				(edges[ek] as Array).append(fn)
	var cos_lim := cos(deg_to_rad(CREASE_ANGLE_DEG))
	var verts := PackedVector3Array()
	var custom := PackedFloat32Array()
	var idx := PackedInt32Array()
	for ek: Array in edges:
		var fns: Array = edges[ek]
		var hard := fns.size() == 1
		if not hard:
			var n0: Vector3 = fns[0]
			for f: Vector3 in fns:
				if n0.dot(f) < cos_lim:
					hard = true
					break
		if not hard:
			continue
		var a: Vector3 = pos_of[ek[0]]
		var b: Vector3 = pos_of[ek[1]]
		var base := verts.size()
		for c: Array in [[a, b, 1.0], [a, b, -1.0], [b, a, -1.0], [b, a, 1.0]]:
			verts.append(c[0])
			var o: Vector3 = c[1]
			custom.append_array(PackedFloat32Array([o.x, o.y, o.z, c[2]]))
		idx.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	if verts.is_empty():
		_crease_cache[key] = null
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	_crease_cache[key] = am
	return am
