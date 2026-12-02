class_name StationPort
extends RefCounted

## The way in and out of the station: a mail slot in the stationary hub, a lit tunnel, and a funnel that
## opens into the habitat. Everything is on the station axis (+Z is out to space), in real metres.
##
##   space | slot 17000..16860 | tunnel 16860..14800 | funnel 14800..12180 | habitat
##
## The tunnel's outer half belongs to the stationary hub, its inner half to the spinning drum. Both are round,
## so the join between them never shows a step.

const HUB_Z := 16800.0
const SLOT_FACE_Z := 17000.0
const SLOT_BACK_Z := 16860.0
const SLOT_HALF_W := 100.0
const SLOT_HALF_H := 42.0
const SEAM_Z := 15990.0
const BULKHEAD_Z := 14800.0
const BORE_R := 170.0
const HUB_R := 230.0
const FUNNEL_OUT_R := 1210.0
const FUNNEL_IN_Z := 12180.0
const FUNNEL_IN_R := 3565.0

const SEGS := 48
const COL_PORT := Color(1.0, 0.28, 0.24)       # left when flying in
const COL_STARBOARD := Color(0.24, 1.0, 0.52)  # right when flying in


static func _mat(col: Color, glow: float = 0.0) -> ShaderMaterial:
	var emission := col if glow > 0.0 else Color.BLACK
	return PS2MaterialLib.make_material(col, null, Vector2.ONE, emission, glow, Color(0.18, 0.26, 0.54))


## Drum half: funnel, inner bulkhead, inner tunnel, and the disc that closes the drum mouth around the hub.
static func build_drum_part(drum: Node3D) -> Node3D:
	var root := Node3D.new()
	root.name = "PortDrumPart"
	drum.add_child(root)

	var mat_light := _mat(Color(0.74, 0.80, 0.90), 0.10)
	var mat_dark := _mat(Color(0.24, 0.31, 0.46), 0.10)
	var mat_cyan := _mat(Color(0.28, 0.92, 1.0), 1.8)
	var mat_amber := _mat(Color(1.0, 0.64, 0.20), 1.6)

	# Funnel, in bands, with a light ring at each joint
	var bands := 7
	for i in bands:
		var t0 := float(i) / float(bands)
		var t1 := float(i + 1) / float(bands)
		var z0 := lerpf(FUNNEL_IN_Z, BULKHEAD_Z, t0)
		var z1 := lerpf(FUNNEL_IN_Z, BULKHEAD_Z, t1)
		var r0 := lerpf(FUNNEL_IN_R, FUNNEL_OUT_R, t0)
		var r1 := lerpf(FUNNEL_IN_R, FUNNEL_OUT_R, t1)
		_add_tube(root, "Funnel_%d" % i, r0, r1, z0, z1, mat_light if (i & 1) == 0 else mat_dark)
		if i > 0:
			_add_tube(root, "FunnelLight_%d" % i, r0 - 6.0, r0 - 6.0, z0 - 9.0, z0 + 9.0, mat_cyan if (i & 1) == 0 else mat_amber)

	# Inner bulkhead with the tunnel mouth in it, and target rings leading the eye to the mouth
	_add_disc(root, "InnerBulkhead", BULKHEAD_Z, BORE_R, FUNNEL_OUT_R + 4.0, mat_dark, false)
	_add_disc(root, "InnerMouthRing", BULKHEAD_Z - 3.0, BORE_R, BORE_R + 26.0, mat_amber, false)
	_add_disc(root, "InnerGuideRing_0", BULKHEAD_Z - 3.0, 420.0, 432.0, mat_cyan, false)
	_add_disc(root, "InnerGuideRing_1", BULKHEAD_Z - 3.0, 760.0, 770.0, mat_cyan, false)
	_add_disc(root, "InnerGuideRing_2", BULKHEAD_Z - 3.0, 1080.0, 1088.0, mat_cyan, false)

	_build_bore(root, BULKHEAD_Z, SEAM_Z, mat_light, mat_dark, mat_cyan, mat_amber)
	_add_disc(root, "OuterBulkhead", SEAM_Z, HUB_R - 10.0, FUNNEL_OUT_R + 10.0, mat_light, true)
	_add_disc(root, "OuterBulkheadDark", SEAM_Z + 3.0, 620.0, 900.0, mat_dark, true)
	_add_disc(root, "OuterBulkheadLight", SEAM_Z + 4.0, 600.0, 612.0, mat_cyan, true)

	var halos: Array[Dictionary] = []
	for i in range(12):
		var a := float(i) * TAU / 12.0
		halos.append({
			"pos": Vector3(cos(a) * (BORE_R + 30.0), sin(a) * (BORE_R + 30.0), BULKHEAD_Z - 8.0),
			"size": 90.0,
			"color": Color(1.0, 0.70, 0.28, 0.9),
			"pulse_speed": 1.6,
			"phase": float(i) * 0.52,
		})
	GlowHaloLib.build_halos(root, "InnerMouthHalos", halos)
	return root


## Hub half: the outer tunnel and the slot itself. `hub` sits at HUB_Z and does not spin.
static func build_hub_part(hub: Node3D, mat_hull: Material, mat_dark: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "PortHubPart"
	root.position.z = -HUB_Z  # author in station coordinates
	hub.add_child(root)

	var mat_light := _mat(Color(0.74, 0.80, 0.90), 0.10)
	var mat_bore_dark := _mat(Color(0.24, 0.31, 0.46), 0.10)
	var mat_cyan := _mat(Color(0.28, 0.92, 1.0), 1.8)
	var mat_amber := _mat(Color(1.0, 0.64, 0.20), 1.6)
	var mat_port := _mat(COL_PORT, 1.7)
	var mat_star := _mat(COL_STARBOARD, 1.7)

	_add_tube(root, "HubShell", HUB_R, HUB_R, SEAM_Z, SLOT_FACE_Z, mat_hull)
	for z: float in [16150.0, 16450.0, 16750.0]:
		_add_tube(root, "HubBand_%d" % int(z), HUB_R + 3.0, HUB_R + 3.0, z - 10.0, z + 10.0, mat_dark)
	# The bore is open where the berth ring is: the concourse band all round, and each berth's mouth (StationBerths).
	_build_bore(root, SEAM_Z, StationBerths.CONCOURSE_Z0, mat_light, mat_bore_dark, mat_cyan, mat_amber)
	var cuts: Array[float] = [StationBerths.BERTH_INNER_Z]
	for b: Dictionary in StationBerths.BERTHS:
		if not cuts.has(StationBerths.outer_z(b)):
			cuts.append(StationBerths.outer_z(b))
	cuts.sort()
	for i in cuts.size() - 1:
		_add_tube_gapped(root, "BoreBerths_%d" % i, cuts[i], cuts[i + 1], mat_light if (i & 1) == 0 else mat_bore_dark)
	_build_bore(root, cuts[cuts.size() - 1], SLOT_BACK_Z, mat_light, mat_bore_dark, mat_cyan, mat_amber)

	# Face plates with the letterbox hole, and the watertight passage between them
	_add_slot_plate(root, "SlotFaceOuter", SLOT_FACE_Z, HUB_R + 2.0, mat_hull, true)
	_add_slot_plate(root, "SlotFaceInner", SLOT_BACK_Z, BORE_R + 6.0, mat_bore_dark, false)
	var zc := (SLOT_FACE_Z + SLOT_BACK_Z) * 0.5
	var zd := SLOT_FACE_Z - SLOT_BACK_Z + 4.0
	for sy: float in [-1.0, 1.0]:
		_add_box(root, "SlotLip_%d" % int(sy), Vector3(0.0, sy * (SLOT_HALF_H + 3.0), zc), Vector3(SLOT_HALF_W * 2.0 + 18.0, 6.0, zd), mat_dark)
		_add_box(root, "SlotLipLight_%d" % int(sy), Vector3(0.0, sy * (SLOT_HALF_H - 0.6), zc), Vector3(SLOT_HALF_W * 1.5, 1.4, zd + 2.0), mat_cyan)
	# Flying in is -Z, so the pilot's right is +X
	_add_box(root, "SlotEndStarboard", Vector3(SLOT_HALF_W + 3.0, 0.0, zc), Vector3(6.0, SLOT_HALF_H * 2.0 + 18.0, zd), mat_dark)
	_add_box(root, "SlotEndPort", Vector3(-SLOT_HALF_W - 3.0, 0.0, zc), Vector3(6.0, SLOT_HALF_H * 2.0 + 18.0, zd), mat_dark)

	# Outer frame
	var zf := SLOT_FACE_Z + 4.0
	for sy: float in [-1.0, 1.0]:
		_add_box(root, "SlotFrame_%d" % int(sy), Vector3(0.0, sy * (SLOT_HALF_H + 7.0), zf), Vector3(SLOT_HALF_W * 2.0 + 28.0, 14.0, 8.0), mat_amber)
	_add_box(root, "SlotFrameStarboard", Vector3(SLOT_HALF_W + 7.0, 0.0, zf), Vector3(14.0, SLOT_HALF_H * 2.0, 8.0), mat_star)
	_add_box(root, "SlotFramePort", Vector3(-SLOT_HALF_W - 7.0, 0.0, zf), Vector3(14.0, SLOT_HALF_H * 2.0, 8.0), mat_port)

	var halos: Array[Dictionary] = []
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var c := COL_STARBOARD if sx > 0.0 else COL_PORT
			halos.append({
				"pos": Vector3(sx * (SLOT_HALF_W + 14.0), sy * (SLOT_HALF_H + 8.0), SLOT_FACE_Z + 12.0),
				"size": 70.0,
				"color": Color(c, 0.95),
				"pulse_speed": 2.4,
				"phase": 0.0 if sx > 0.0 else 1.3,
			})
	GlowHaloLib.build_halos(root, "SlotHalos", halos)
	return root


static func _build_bore(root: Node3D, z0: float, z1: float, mat_a: Material, mat_b: Material, mat_cyan: Material, mat_amber: Material) -> void:
	var count := maxi(1, int(round((z1 - z0) / 110.0)))
	for i in count:
		var za := lerpf(z0, z1, float(i) / float(count))
		var zb := lerpf(z0, z1, float(i + 1) / float(count))
		_add_tube(root, "Bore_%d" % i, BORE_R, BORE_R, za, zb, mat_a if (i & 1) == 0 else mat_b)
		_add_tube(root, "BoreRing_%d" % i, BORE_R - 1.5, BORE_R - 1.5, za + 2.0, za + 8.0, mat_cyan if (i & 1) == 0 else mat_amber)
	for k in 4:
		var a := float(k) * TAU / 4.0 + PI * 0.25
		_add_box(root, "BoreStrip_%d" % k, Vector3(cos(a) * (BORE_R - 1.0), sin(a) * (BORE_R - 1.0), (z0 + z1) * 0.5),
			Vector3(1.5, 5.0, z1 - z0), mat_cyan, a)


static func _add_tube(parent: Node3D, node_name: String, r0: float, r1: float, z0: float, z1: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SEGS:
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(i + 1) / float(SEGS)
		_quad(st,
			Vector3(r0 * cos(a0), r0 * sin(a0), z0), Vector3(r0 * cos(a1), r0 * sin(a1), z0),
			Vector3(r1 * cos(a1), r1 * sin(a1), z1), Vector3(r1 * cos(a0), r1 * sin(a0), z1))
	_commit(parent, node_name, st, mat)


## Bore wall from z0 to z1 with a gap in front of every berth that reaches past z0.
static func _add_tube_gapped(parent: Node3D, node_name: String, z0: float, z1: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := SEGS * 4
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var am := (a0 + a1) * 0.5
		var open := false
		for b: Dictionary in StationBerths.BERTHS:
			if StationBerths.outer_z(b) > z0 + 0.5 and absf(sin(wrapf(am - float(b["ang"]), -PI, PI))) * BORE_R < float(b["half_w"]) \
					and cos(wrapf(am - float(b["ang"]), -PI, PI)) > 0.0:
				open = true
		if open:
			continue
		_quad(st,
			Vector3(BORE_R * cos(a0), BORE_R * sin(a0), z0), Vector3(BORE_R * cos(a1), BORE_R * sin(a1), z0),
			Vector3(BORE_R * cos(a1), BORE_R * sin(a1), z1), Vector3(BORE_R * cos(a0), BORE_R * sin(a0), z1))
	_commit(parent, node_name, st, mat)


static func _add_disc(parent: Node3D, node_name: String, z: float, r_in: float, r_out: float, mat: Material, face_out: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SEGS:
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(i + 1) / float(SEGS)
		var p0 := Vector3(r_in * cos(a0), r_in * sin(a0), z)
		var p1 := Vector3(r_in * cos(a1), r_in * sin(a1), z)
		var q1 := Vector3(r_out * cos(a1), r_out * sin(a1), z)
		var q0 := Vector3(r_out * cos(a0), r_out * sin(a0), z)
		if face_out:
			_quad(st, p1, p0, q0, q1)
		else:
			_quad(st, p0, p1, q1, q0)
	_commit(parent, node_name, st, mat)


## A disc with the letterbox cut out of it. The angles include the corners, so the hole is exact.
static func _add_slot_plate(parent: Node3D, node_name: String, z: float, r_out: float, mat: Material, face_out: bool) -> void:
	var corner := atan2(SLOT_HALF_H, SLOT_HALF_W)
	var angles: Array[float] = [corner, PI - corner, PI + corner, TAU - corner]
	for i in SEGS:
		angles.append(TAU * float(i) / float(SEGS))
	angles.sort()
	angles.append(angles[0] + TAU)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in angles.size() - 1:
		var p0 := _slot_edge(angles[i], z)
		var p1 := _slot_edge(angles[i + 1], z)
		var q0 := Vector3(r_out * cos(angles[i]), r_out * sin(angles[i]), z)
		var q1 := Vector3(r_out * cos(angles[i + 1]), r_out * sin(angles[i + 1]), z)
		if face_out:
			_quad(st, p1, p0, q0, q1)
		else:
			_quad(st, p0, p1, q1, q0)
	_commit(parent, node_name, st, mat)


static func _slot_edge(a: float, z: float) -> Vector3:
	var c := cos(a)
	var s := sin(a)
	var k := minf(SLOT_HALF_W / maxf(absf(c), 1e-5), SLOT_HALF_H / maxf(absf(s), 1e-5))
	return Vector3(c * k, s * k, z)


static func _add_box(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material, rot_z: float = 0.0) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = pos
	mi.rotation.z = rot_z
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _commit(parent: Node3D, node_name: String, st: SurfaceTool, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(st, a, d, c)
	_tri(st, a, c, b)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (c - a).cross(b - a)
	n = n.normalized() if n.length_squared() > 1e-8 else Vector3.UP
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.add_vertex(v)
