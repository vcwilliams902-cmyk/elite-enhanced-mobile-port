class_name GlowHaloLib
extends RefCounted

## Reusable MultiMesh builders for Dreamcast additive glow halos and grounded blob shadows.

const HALO_SHADER := preload("res://shaders/dreamcast_halo.gdshader")
const BLOB_SHADER := preload("res://shaders/blob_shadow.gdshader")


static func make_xy_quad_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts := [
		Vector3(-0.5, -0.5, 0.0),
		Vector3(0.5, -0.5, 0.0),
		Vector3(0.5, 0.5, 0.0),
		Vector3(-0.5, 0.5, 0.0),
	]
	var uvs := [
		Vector2(0.0, 1.0),
		Vector2(1.0, 1.0),
		Vector2(1.0, 0.0),
		Vector2(0.0, 0.0),
	]
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.BACK)
		st.set_uv(uvs[idx])
		st.add_vertex(verts[idx])
	return st.commit()


static func make_xz_quad_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts := [
		Vector3(-0.5, 0.0, -0.5),
		Vector3(0.5, 0.0, -0.5),
		Vector3(0.5, 0.0, 0.5),
		Vector3(-0.5, 0.0, 0.5),
	]
	var uvs := [
		Vector2(0.0, 0.0),
		Vector2(1.0, 0.0),
		Vector2(1.0, 1.0),
		Vector2(0.0, 1.0),
	]
	for idx in [0, 2, 1, 0, 3, 2]:
		st.set_normal(Vector3.UP)
		st.set_color(Color.WHITE)
		st.set_uv(uvs[idx])
		st.add_vertex(verts[idx])
	return st.commit()


static func build_halos(parent: Node3D, node_name: String, entries: Array[Dictionary]) -> MultiMeshInstance3D:
	if entries.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = make_xy_quad_mesh()
	mm.instance_count = entries.size()

	for i in range(entries.size()):
		var e := entries[i]
		var pos: Vector3 = e["pos"]
		var radius: float = float(e.get("size", 2.0))
		var col: Color = e.get("color", Color(1.0, 0.9, 0.6, 0.85))
		var pulse_speed: float = float(e.get("pulse_speed", 0.0))
		var phase: float = float(e.get("phase", 0.0))
		var xf := Transform3D(Basis.IDENTITY.scaled(Vector3(radius, radius, 1.0)), pos)
		mm.set_instance_transform(i, xf)
		mm.set_instance_color(i, col)
		mm.set_instance_custom_data(i, Color(pulse_speed, phase, 0.0, 0.0))

	var mat := ShaderMaterial.new()
	mat.shader = HALO_SHADER

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi


static func build_blob_shadows(
	parent: Node3D,
	node_name: String,
	xforms: Array[Transform3D],
	alphas: Array[float]
) -> MultiMeshInstance3D:
	if xforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = make_xz_quad_mesh()
	mm.instance_count = xforms.size()

	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		var a := alphas[i] if i < alphas.size() else 0.45
		mm.set_instance_color(i, Color(1.0, 1.0, 1.0, a))

	var mat := ShaderMaterial.new()
	mat.shader = BLOB_SHADER

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi
