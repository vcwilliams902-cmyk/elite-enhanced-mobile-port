class_name StationBerths
extends RefCounted

## The docking hall (2026-11-29, third pass, after the user's Elite Coriolis / Babylon 5 references): a big spinning
## hall built into the station's front, between the outer bulkhead (behind the mail slot) and the inner bulkhead (in
## front of the funnel). Ships come in through the slot and the bore, and the hall opens up round them: numbered pads
## cover its floor all the way round, in two rings, and the axis stays open. The bore carries on out of the hall's far
## end, so the sightline from the slot into the habitat is unchanged. Replaces Pad 0.
##
##   slot 17000..16860 | bore | outer bulkhead 15990 | HALL 15900..14950 | bore | inner bulkhead 14800 | funnel | habitat
##
## Station coordinates (axis +Z out toward the slot, real metres); everything hangs off the spinning drum, so the hall
## turns with the station and "down" is away from the axis, as on the habitat floor (Coalition gravity plating tops up
## the weak spin gravity this close in). The hero's Alcubierre rings hang 29.4 m under its hull, so each pad is a pit:
## the ship settles with its rings in the pit, its bay floor level with the hall floor, and the stern ramp drops onto a
## short gantry at the pad's aft edge. Berth A-1 has the JET ORBITAL platform beside it.

const HALL_Z0 := 14950.0          # aft (habitat-side) end wall
const HALL_Z1 := 15900.0          # fore (slot-side) end wall
const HALL_R := 804.0             # hall floor, distance from the axis
const FLOOR_R := HALL_R           # walk level (kept for callers that ask for the floor)
const WALK_R := HALL_R
const BERTH_FLOOR_R := 832.0      # pit floor under each pad
## Measured (tests/ship_size_probe.gd, 3.8x): 126 m across the rings, 29.4 m below and above the hull, nose 77 m and
## drive 35 m from the ship's origin. The interior's stern ramp lands 27 m aft of the origin, 2.7 m under it.
const BELLY_H := 30.6             # ship origin above the pit floor (ring bottoms plus clearance)
const STERN_M := 36.0             # ship origin's distance in from the pad's aft edge
const RAMP_FOOT_AFT := 27.0
const GANTRY_LEN := 14.0
const APRON_LEN := 44.0           # walkable apron of hall floor aft of each pad
const WALK_LAYER := 1             # what the walker collides with (Player.tscn mask)
const ROW_Z := [15190.0, 15640.0]
const PER_ROW := 12
## half_w across the floor, len along the axis, per size. L takes the hero (126 m x 112 m with its rings).
const SIZES := {"L": [70.0, 126.0], "M": [40.0, 90.0], "S": [24.0, 60.0]}
const SIZE_CYCLE := ["L", "S", "M", "S"]

static var _berths: Array = []


## Every pad: id ("A-1".."B-12", A = the aft ring nearer the habitat), centre angle in the drum frame, size and
## extents. A-1 is the hero's, at the angle of Promenade Bay.
static func berths() -> Array:
	if not _berths.is_empty():
		return _berths
	for row in 2:
		for k in PER_ROW:
			var size: String = SIZE_CYCLE[k % SIZE_CYCLE.size()]
			var ang := -PI * 0.5 + TAU * (float(k) + 0.5 * float(row)) / float(PER_ROW)
			var sz: Array = SIZES[size]
			var ln: float = sz[1]
			var zc: float = ROW_Z[row]
			_berths.append({"id": "%s-%d" % ["AB"[row], k + 1], "ang": wrapf(ang, -PI, PI), "half_w": sz[0], "len": ln,
				"size": size, "z0": zc - ln * 0.5, "z1": zc + ln * 0.5, "terminal": row == 0 and k == 0})
	return _berths


static func berth(id: String) -> Dictionary:
	for b: Dictionary in berths():
		if b["id"] == id:
			return b
	return berths()[0]


static func dir_of(b: Dictionary) -> Vector3:
	var a: float = b["ang"]
	return Vector3(cos(a), sin(a), 0.0)


static func tan_of(b: Dictionary) -> Vector3:
	var a: float = b["ang"]
	return Vector3(-sin(a), cos(a), 0.0)


static func outer_z(b: Dictionary) -> float:
	return float(b["z1"])


static func in_hall(z: float) -> bool:
	return z > HALL_Z0 and z < HALL_Z1


## The pad (if any) whose pit a point at radius r, drum angle a and axial z is over. Near the axis nothing counts.
static func berth_at(r: float, a: float, z: float) -> Dictionary:
	if r < HALL_R * 0.5 or not in_hall(z):
		return {}
	for b: Dictionary in berths():
		if z < float(b["z0"]) - 2.0 or z > float(b["z1"]) + 2.0:
			continue
		var da := wrapf(a - float(b["ang"]), -PI, PI)
		if cos(da) > 0.0 and absf(r * sin(da)) < float(b["half_w"]) + 2.0:
			return b
	return {}


## Docked pose of a ship's origin in station (drum) coordinates: rings in the pit, nose toward the slot, stern at the
## pad's aft edge. Basis columns are the ship's x (right), y (up, toward the axis) and z (tail, -station Z).
static func dock_transform(b: Dictionary) -> Transform3D:
	var d := dir_of(b)
	var t := tan_of(b)
	var origin := d * (BERTH_FLOOR_R - BELLY_H) + Vector3(0.0, 0.0, float(b["z0"]) + STERN_M)
	return Transform3D(Basis(-t, -d, Vector3(0.0, 0.0, -1.0)), origin)


## Where the walker stands at the foot of the docked ship's stern ramp (on the gantry, hall-floor level).
static func ramp_foot(b: Dictionary) -> Vector3:
	return dir_of(b) * (WALK_R - 0.05) + Vector3(0.0, 0.0, float(b["z0"]) + STERN_M - RAMP_FOOT_AFT)


## The JET ORBITAL platform on A-1's apron.
static func transit_platform() -> Vector3:
	var b := berth("A-1")
	return dir_of(b) * (WALK_R - 0.05) + tan_of(b) * 34.0 + Vector3(0.0, 0.0, float(b["z0"]) - APRON_LEN * 0.5)


static func _mat(col: Color, glow: float = 0.0) -> ShaderMaterial:
	var emission := col if glow > 0.0 else Color.BLACK
	return PS2MaterialLib.make_material(col, null, Vector2.ONE, emission, glow, Color(0.22, 0.26, 0.36))


## Build the hall, its pads and the walkable aprons under `drum` (station coordinates). Returns berth id -> Marker3D at
## each docked-ship pose, plus "platform" -> Marker3D at the transit platform.
static func build(drum: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "DockingHall"
	drum.add_child(root)
	var mat_floor := _mat(Color(0.30, 0.33, 0.38), 0.03)
	var mat_floor2 := _mat(Color(0.38, 0.41, 0.46), 0.03)
	var mat_wall := _mat(Color(0.26, 0.29, 0.34), 0.03)
	var mat_pit := _mat(Color(0.16, 0.18, 0.22), 0.02)
	var mat_deck := _mat(Color(0.62, 0.64, 0.66), 0.03)
	var mat_amber := _mat(Color(1.0, 0.62, 0.18), 1.7)
	var mat_cyan := _mat(Color(0.30, 0.86, 1.0), 1.8)
	var mat_white := _mat(Color(0.92, 0.95, 1.0), 2.2)
	var mat_glass := _mat(Color(0.40, 0.70, 0.90), 0.25)
	var body := StaticBody3D.new()
	body.name = "DockingHallCollision"
	body.collision_layer = WALK_LAYER
	body.collision_mask = 0
	root.add_child(body)
	var markers := {}

	# Hall floor: one mesh of facet cells round the ring, with the pad pits left open
	var segs := 120
	var zcells := 38
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var am := (a0 + a1) * 0.5
		for j in zcells:
			var z0 := lerpf(HALL_Z0, HALL_Z1, float(j) / float(zcells))
			var z1 := lerpf(HALL_Z0, HALL_Z1, float(j + 1) / float(zcells))
			if not berth_at(HALL_R, am, (z0 + z1) * 0.5).is_empty():
				continue
			var s := st if (i + j) % 2 == 0 else st2
			_quad(s, Vector3(cos(a0) * HALL_R, sin(a0) * HALL_R, z0), Vector3(cos(a1) * HALL_R, sin(a1) * HALL_R, z0),
				Vector3(cos(a1) * HALL_R, sin(a1) * HALL_R, z1), Vector3(cos(a0) * HALL_R, sin(a0) * HALL_R, z1))
	_commit(root, "Hall_Floor", st, mat_floor)
	_commit(root, "Hall_Floor2", st2, mat_floor2)
	# End walls (with the bore hole in the middle) and the light rings that frame them
	_disc(root, "Hall_FwdWall", HALL_Z1, StationPort.BORE_R, HALL_R + 2.0, mat_wall, false)
	_disc(root, "Hall_AftWall", HALL_Z0, StationPort.BORE_R, HALL_R + 2.0, mat_wall, true)
	for zz: float in [HALL_Z1 - 2.0, HALL_Z0 + 2.0]:
		_disc(root, "Hall_Ring_%d" % int(zz), zz, StationPort.BORE_R, StationPort.BORE_R + 18.0, mat_amber, zz < (HALL_Z0 + HALL_Z1) * 0.5)
		for rr: float in [380.0, 600.0]:
			_disc(root, "Hall_Guide_%d_%d" % [int(zz), int(rr)], zz, rr, rr + 6.0, mat_cyan, zz < (HALL_Z0 + HALL_Z1) * 0.5)
	# Light gantries along the hall between the pads, and strip lights on the floor between the two rings
	for k in 8:
		var a := TAU * (float(k) + 0.25) / 8.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var bb := Basis(t, d, Vector3.BACK)
		_box(root, null, "Hall_Truss_%d" % k, bb, d * (HALL_R - 60.0) + Vector3(0, 0, (HALL_Z0 + HALL_Z1) * 0.5), Vector3(8.0, 8.0, HALL_Z1 - HALL_Z0), mat_wall)
		_box(root, null, "Hall_TrussLight_%d" % k, bb, d * (HALL_R - 55.5) + Vector3(0, 0, (HALL_Z0 + HALL_Z1) * 0.5), Vector3(2.0, 1.0, HALL_Z1 - HALL_Z0 - 20.0), mat_white)
		for zz: float in [HALL_Z0 + 120.0, HALL_Z1 - 120.0]:
			_box(root, null, "Hall_TrussLeg_%d_%d" % [k, int(zz)], bb, d * (HALL_R - 30.0) + Vector3(0, 0, zz), Vector3(6.0, 60.0, 6.0), mat_wall)
	for k in 24:
		var a := TAU * float(k) / 24.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		_box(root, null, "Hall_Strip_%d" % k, Basis(t, d, Vector3.BACK), d * (HALL_R - 0.05) + Vector3(0, 0, (ROW_Z[0] + ROW_Z[1]) * 0.5),
			Vector3(1.2, 0.1, 140.0), mat_amber)

	for b: Dictionary in berths():
		var d := dir_of(b)
		var t := tan_of(b)
		var hw: float = b["half_w"]
		var ln: float = b["len"]
		var z0: float = b["z0"]
		var zc := z0 + ln * 0.5
		var basis := Basis(t, d, Vector3.BACK)   # local x across the pad, y outward (down), z along the axis
		var id: String = b["id"]
		var pit_h := BERTH_FLOOR_R - HALL_R
		_box(root, null, "Pad%s_PitFloor" % id, basis, d * (BERTH_FLOOR_R + 1.0) + Vector3(0, 0, zc), Vector3(hw * 2.0, 2.0, ln), mat_pit)
		for s: float in [-1.0, 1.0]:
			_box(root, null, "Pad%s_PitSide%d" % [id, int(s)], basis, d * (HALL_R + pit_h * 0.5) + t * (s * (hw + 1.0)) + Vector3(0, 0, zc),
				Vector3(2.0, pit_h + 2.0, ln), mat_wall)
			_box(root, null, "Pad%s_Rim%d" % [id, int(s)], basis, d * (HALL_R - 0.15) + t * (s * (hw + 1.6)) + Vector3(0, 0, zc),
				Vector3(1.0, 0.3, ln), mat_cyan if b["size"] == "L" else mat_amber)
		for e: float in [z0 - 1.0, z0 + ln + 1.0]:
			_box(root, null, "Pad%s_PitEnd%d" % [id, int(e)], basis, d * (HALL_R + pit_h * 0.5) + Vector3(0, 0, e),
				Vector3(hw * 2.0 + 4.0, pit_h + 2.0, 2.0), mat_wall)
		_box(root, null, "Pad%s_Stripe" % id, basis, d * (BERTH_FLOOR_R - 0.02) + Vector3(0, 0, zc), Vector3(2.0, 0.05, ln - 6.0), mat_amber)
		# Apron aft of the pad (walkable), the gantry out to the ramp, and the pad number
		_box(root, body, "Pad%s_Apron" % id, basis, d * (HALL_R + 0.5) + Vector3(0, 0, z0 - APRON_LEN * 0.5 - 2.0),
			Vector3(hw * 2.0 + 40.0, 1.0, APRON_LEN), mat_deck)
		if b["size"] == "L":
			var gw := 22.0
			_box(root, body, "Pad%s_Gantry" % id, basis, d * (HALL_R + 0.5) + Vector3(0, 0, z0 + GANTRY_LEN * 0.5 - 2.0),
				Vector3(gw, 1.0, GANTRY_LEN + 4.0), mat_deck)
			for s: float in [-1.0, 1.0]:
				_box(root, body, "Pad%s_GantryRail%d" % [id, int(s)], basis,
					d * (HALL_R - 0.55) + t * (s * (gw * 0.5 - 0.1)) + Vector3(0, 0, z0 + GANTRY_LEN * 0.5), Vector3(0.12, 1.1, GANTRY_LEN), mat_amber)
			_box(root, body, "Pad%s_GantryEnd" % id, basis, d * (HALL_R - 0.55) + Vector3(0, 0, z0 + GANTRY_LEN - 0.1),
				Vector3(gw, 1.1, 0.12), mat_amber)
		_label(root, id, d * (HALL_R - 24.0) + Vector3(0, 0, z0 - 6.0), basis, 18.0)
		var m := Marker3D.new()
		m.name = "Pad%s_Dock" % id
		m.transform = dock_transform(b)
		m.set_meta("berth", true)
		m.set_meta("berth_id", id)
		root.add_child(m)
		markers[id] = m

	# JET ORBITAL station on A-1's apron: shelter, platform edge and the sign
	var a1 := berth("A-1")
	var d1 := dir_of(a1)
	var t1 := tan_of(a1)
	var b1 := Basis(t1, d1, Vector3.BACK)
	var p := transit_platform()
	_box(root, null, "Transit_Shelter", b1, p - d1 * 3.0 - t1 * 6.0, Vector3(1.0, 6.0, 22.0), mat_glass)
	_box(root, null, "Transit_Roof", b1, p - d1 * 6.2, Vector3(14.0, 0.4, 24.0), mat_deck)
	_box(root, null, "Transit_PlatformEdge", b1, p + t1 * 4.5 - d1 * 0.02, Vector3(0.5, 0.06, 22.0), mat_amber)
	# The car itself is a TransitCar that TransitLine parks beside this platform
	_label(root, "JET ORBITAL // PROMENADE BAY", p - d1 * 8.0 - t1 * 2.0, b1, 4.0)
	var pm := Marker3D.new()
	pm.name = "TransitPlatform"
	pm.transform = Transform3D(Basis(t1, -d1, Vector3.BACK), p)
	root.add_child(pm)
	markers["platform"] = pm
	return markers


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	# Seen from the axis; both windings, so the floor shows whatever the material's culling
	for v: Vector3 in [a, c, b, a, d, c, a, b, c, a, c, d]:
		var n := -Vector3(v.x, v.y, 0.0).normalized()
		st.set_normal(n)
		st.add_vertex(v)


static func _commit(root: Node3D, node_name: String, st: SurfaceTool, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


static func _disc(root: Node3D, node_name: String, z: float, r_in: float, r_out: float, mat: Material, face_plus_z: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 96
	var nrm := Vector3.BACK if face_plus_z else Vector3.FORWARD
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var p0 := Vector3(r_in * cos(a0), r_in * sin(a0), z)
		var p1 := Vector3(r_in * cos(a1), r_in * sin(a1), z)
		var q0 := Vector3(r_out * cos(a0), r_out * sin(a0), z)
		var q1 := Vector3(r_out * cos(a1), r_out * sin(a1), z)
		for v: Vector3 in [p0, q0, q1, p0, q1, p1, p0, q1, q0, p0, p1, q1]:
			st.set_normal(nrm)
			st.add_vertex(v)
	_commit(root, node_name, st, mat)


static func _box(root: Node3D, body: StaticBody3D, node_name: String, basis: Basis, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.transform = Transform3D(basis, pos)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	if body != null:
		var cs := CollisionShape3D.new()
		cs.name = node_name + "_Col"
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.transform = Transform3D(basis, pos)
		body.add_child(cs)


static func _label(root: Node3D, text: String, pos: Vector3, basis: Basis, size_m: float) -> void:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = size_m / 64.0
	l.font_size = 64
	l.modulate = Color(1.0, 0.78, 0.40)
	l.outline_size = 8
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	# Upright for someone standing on the floor (up is toward the axis), readable from the apron side (-Z)
	l.transform = Transform3D(Basis(-basis.x, -basis.y, -basis.z), pos)
	root.add_child(l)
