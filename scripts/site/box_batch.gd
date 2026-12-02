class_name BoxBatch
extends RefCounted

## Merges many axis-aligned boxes into one ArrayMesh (one surface per material) with per-vertex contact AO.
## SiteZone and HangarZone used to spawn one MeshInstance3D(BoxMesh) per wall, floor and trim piece (400-800 draw
## calls). Collision stays per box in the caller; only the visuals are batched here.
## Visual pass A-style AO: vertices low on a box are darkened toward AO_FLOOR, so parts read as sitting on the floor.

const AO_FLOOR := 0.62
const SCREEN_TEX := "res://assets/models/interiors/v4_bridge_T_V4_Screen.png"

# Unit-box faces: outward normal, then the two in-plane axes u, v chosen so cross(u, v) = normal (CCW from outside).
const _FACES := [
	[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
	[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
	[Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)],
	[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
	[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	[Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)],
]

var _surfaces: Dictionary = {}   # material instance id -> {"mat": Material, "st": SurfaceTool}


## Adds one box centred on `pos`. `ao` darkens the bottom of the box; emissive parts pass false.
func add_box(pos: Vector3, sz: Vector3, mat: Material, ao: bool = true) -> void:
	if mat is BaseMaterial3D:
		(mat as BaseMaterial3D).vertex_color_use_as_albedo = true
	var key := mat.get_instance_id()
	if not _surfaces.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_surfaces[key] = {"mat": mat, "st": st}
	var st: SurfaceTool = (_surfaces[key] as Dictionary)["st"]
	var h := sz * 0.5
	for face: Array in _FACES:
		var n: Vector3 = face[0]
		var u: Vector3 = face[1]
		var v: Vector3 = face[2]
		var centre := Vector3(n.x * h.x, n.y * h.y, n.z * h.z)
		var us := Vector3(u.x * h.x, u.y * h.y, u.z * h.z)
		var vs := Vector3(v.x * h.x, v.y * h.y, v.z * h.z)
		var corners: Array[Vector3] = [
			centre - us - vs, centre + us - vs, centre + us + vs, centre - us + vs,
		]
		var order := [0, 1, 2, 0, 2, 3]
		for idx: int in order:
			var p: Vector3 = corners[idx]
			var c := 1.0
			if ao:
				var t := clampf((p.y + h.y) / maxf(sz.y, 0.001), 0.0, 1.0)
				c = lerpf(AO_FLOOR, 1.0, t)
			st.set_normal(n)
			st.set_color(Color(c, c, c, 1.0))
			st.set_uv(Vector2.ZERO)
			st.add_vertex(pos + p)


## Commits everything added so far into one MeshInstance3D (null when nothing was added). Caller adds it to the tree.
func build(node_name: String) -> MeshInstance3D:
	if _surfaces.is_empty():
		return null
	var mesh := ArrayMesh.new()
	for key: Variant in _surfaces:
		var e: Dictionary = _surfaces[key]
		var st := e["st"] as SurfaceTool
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, e["mat"] as Material)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	return mi


## Emissive monitor face for kiosks: the Coalition bridge screen texture tinted by the kiosk accent.
static func screen_material(accent: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = accent
	m.roughness = 0.3
	if ResourceLoader.exists(SCREEN_TEX):
		var tex := load(SCREEN_TEX) as Texture2D
		if tex != null:
			m.albedo_texture = tex
			m.emission_enabled = true
			m.emission_texture = tex
			m.emission = accent
			m.emission_energy_multiplier = energy
			return m
	m.emission_enabled = true
	m.emission = accent
	m.emission_energy_multiplier = energy
	return m
