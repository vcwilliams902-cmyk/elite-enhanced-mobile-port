class_name StationBerths
extends RefCounted

## The berth ring (2026-11-29): eight recessed docking berths around the entry bore, just inside the mail slot,
## and a concourse ring behind their inner ends with the JET ORBITAL transit platform. Replaces landing on Pad 0.
##
## Everything is in station coordinates (axis +Z out to space, real metres) and hangs off the spinning drum, like the
## mail slot, so a docked ship turns with the station. Near the axis spin gravity is weak; in-lore, Coalition
## gravity plating in the berth floors and the concourse makes "down" point away from the axis, as in the habitat.
##
##   slot 17000..16860 | berths (inner end BERTH_INNER_Z, open to the bore) | concourse ring | tunnel | funnel
##
## A docked ship lies belly-down on its berth floor with its nose out toward the slot, so leaving is straight out.
## Its stern ramp drops onto a gantry at the berth's inner end, level with the concourse floor.

const BERTH_INNER_Z := 16680.0
## Measured (tests/ship_size_probe.gd, 3.8x): the flown ship is 126 m across its Alcubierre rings, which reach
## 29.4 m below and above the hull, nose 77 m and drive 35 m from its origin. So each berth is a trench: the rings
## hang into it, and a gantry at the ship's bay-floor height runs out from the concourse to the stern ramp.
const BERTH_FLOOR_R := 228.0      # trench floor, just inside the hub shell (r 230)
const WALK_R := 201.0             # gantry and concourse floor (apothem of the concourse floor facets)
const BELLY_H := 30.6             # ship origin above its lowest point (ring bottoms) plus clearance
const STERN_M := 36.0             # ship origin's distance out from the berth's inner end (drive clears the concourse)
const RAMP_FOOT_AFT := 27.0       # the stern ramp's foot, this far aft of the ship origin (interior bay at 23 m + ramp)
const GANTRY_LEN := 16.0
const CONCOURSE_Z0 := 16632.0
const CONCOURSE_CEIL_R := 176.0
const FACETS := 16
const WALK_LAYER := 1             # what the walker collides with (Player.tscn mask)

## size: L fits the hero (112 m x 126 m x 59 m with its rings); M and S are for traffic. ang is the centre angle in the drum frame.
const BERTHS := [
	{"id": "A-1", "ang": -PI * 0.5, "half_w": 68.0, "len": 126.0, "size": "L"},
	{"id": "A-2", "ang": PI * 0.5, "half_w": 68.0, "len": 126.0, "size": "L"},
	{"id": "B-1", "ang": 0.0, "half_w": 34.0, "len": 86.0, "size": "M"},
	{"id": "B-2", "ang": PI, "half_w": 34.0, "len": 86.0, "size": "M"},
	{"id": "B-3", "ang": PI * 0.75, "half_w": 34.0, "len": 86.0, "size": "M"},
	{"id": "C-1", "ang": PI * 0.25, "half_w": 22.0, "len": 54.0, "size": "S"},
	{"id": "C-2", "ang": -PI * 0.25, "half_w": 22.0, "len": 54.0, "size": "S"},
	{"id": "C-3", "ang": -PI * 0.75, "half_w": 22.0, "len": 54.0, "size": "S"},
]


static func berth(id: String) -> Dictionary:
	for b: Dictionary in BERTHS:
		if b["id"] == id:
			return b
	return BERTHS[0]


static func dir_of(b: Dictionary) -> Vector3:
	var a: float = b["ang"]
	return Vector3(cos(a), sin(a), 0.0)


static func tan_of(b: Dictionary) -> Vector3:
	var a: float = b["ang"]
	return Vector3(-sin(a), cos(a), 0.0)


static func outer_z(b: Dictionary) -> float:
	return BERTH_INNER_Z + float(b["len"])


## Docked pose of a ship's origin in station (drum) coordinates: belly on the floor, nose out toward the slot, stern
## at the inner end. Basis columns are the ship's x (right), y (up, toward the axis) and z (tail, -station Z).
static func dock_transform(b: Dictionary) -> Transform3D:
	var d := dir_of(b)
	var t := tan_of(b)
	var origin := d * (BERTH_FLOOR_R - BELLY_H) + Vector3(0.0, 0.0, BERTH_INNER_Z + STERN_M)
	return Transform3D(Basis(-t, -d, Vector3(0.0, 0.0, -1.0)), origin)


## Where the walker stands at the foot of the docked ship's stern ramp (station coordinates, on the floor).
static func ramp_foot(b: Dictionary) -> Vector3:
	return dir_of(b) * (WALK_R - 0.05) + Vector3(0.0, 0.0, BERTH_INNER_Z + STERN_M - RAMP_FOOT_AFT)


## The transit platform's boarding point in the concourse, beside berth A-1.
static func transit_platform() -> Vector3:
	var b := berth("A-1")
	var a: float = float(b["ang"]) + 0.42
	return Vector3(cos(a), sin(a), 0.0) * (WALK_R - 0.05) + Vector3(0.0, 0.0, CONCOURSE_Z0 + 14.0)


## Which berth (if any) a point at radius r, angle a (drum frame) and axial z is inside.
## Near the axis (r < 60 m) the bore is round whatever the angle, so nothing counts as inside a berth there.
static func berth_at(r: float, a: float, z: float) -> Dictionary:
	if z < BERTH_INNER_Z - 2.0 or r < 60.0:
		return {}
	for b: Dictionary in BERTHS:
		if z > outer_z(b) + 2.0:
			continue
		var da := wrapf(a - float(b["ang"]), -PI, PI)
		var lateral := r * sin(da)
		if cos(da) > 0.0 and absf(lateral) < float(b["half_w"]) + 2.0:
			return b
	return {}


static func _mat(col: Color, glow: float = 0.0) -> ShaderMaterial:
	var emission := col if glow > 0.0 else Color.BLACK
	return PS2MaterialLib.make_material(col, null, Vector2.ONE, emission, glow, Color(0.18, 0.26, 0.54))


## Build the berths, the concourse and their walkable collision under `drum` (station coordinates). Returns a
## dictionary of berth id -> Marker3D at each docked-ship pose, plus "platform" -> Marker3D at the transit platform.
static func build(drum: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "BerthRing"
	drum.add_child(root)
	var mat_floor := _mat(Color(0.56, 0.60, 0.68), 0.06)
	var mat_wall := _mat(Color(0.82, 0.84, 0.86), 0.08)
	var mat_dark := _mat(Color(0.22, 0.27, 0.36), 0.08)
	var mat_amber := _mat(Color(1.0, 0.64, 0.20), 1.7)
	var mat_cyan := _mat(Color(0.28, 0.92, 1.0), 1.8)
	var body := StaticBody3D.new()
	body.name = "BerthRingCollision"
	body.collision_layer = WALK_LAYER
	body.collision_mask = 0
	root.add_child(body)
	var markers := {}

	for b: Dictionary in BERTHS:
		var d := dir_of(b)
		var t := tan_of(b)
		var hw: float = b["half_w"]
		var ln: float = b["len"]
		var zc := BERTH_INNER_Z + ln * 0.5
		var basis := Basis(t, d, Vector3.BACK)   # local x across, y outward (down), z along the axis
		var mid_r := (StationPort.BORE_R + BERTH_FLOOR_R) * 0.5
		var depth := BERTH_FLOOR_R - StationPort.BORE_R + 6.0
		# Trench floor, the gantry out to the stern ramp, side walls and the outer (slot-side) end wall
		_box(root, body, "Berth%s_Floor" % b["id"], basis, d * (BERTH_FLOOR_R + 1.0) + Vector3(0, 0, zc), Vector3(hw * 2.0, 2.0, ln), mat_floor)
		_box(root, body, "Berth%s_Gantry" % b["id"], basis, d * (WALK_R + 0.5) + Vector3(0, 0, BERTH_INNER_Z + GANTRY_LEN * 0.5),
			Vector3(minf(hw * 2.0, 24.0), 1.0, GANTRY_LEN), mat_wall)
		for s: float in [-1.0, 1.0]:
			_box(root, body, "Berth%s_GantryRail%d" % [b["id"], int(s)], basis,
				d * (WALK_R - 0.55) + t * (s * (minf(hw, 12.0) - 0.1)) + Vector3(0, 0, BERTH_INNER_Z + GANTRY_LEN * 0.5), Vector3(0.12, 1.1, GANTRY_LEN), mat_amber)
		_box(root, body, "Berth%s_GantryEnd" % b["id"], basis, d * (WALK_R - 0.55) + Vector3(0, 0, BERTH_INNER_Z + GANTRY_LEN - 0.1),
			Vector3(minf(hw * 2.0, 24.0), 1.1, 0.12), mat_amber)
		for s: float in [-1.0, 1.0]:
			_box(root, body, "Berth%s_Wall%d" % [b["id"], int(s)], basis, d * mid_r + t * (s * (hw + 1.5)) + Vector3(0, 0, zc),
				Vector3(3.0, depth, ln), mat_wall)
			_box(root, null, "Berth%s_Light%d" % [b["id"], int(s)], basis, d * (BERTH_FLOOR_R - 0.6) + t * (s * (hw - 1.0)) + Vector3(0, 0, zc),
				Vector3(0.8, 0.4, ln - 6.0), mat_cyan)
		_box(root, body, "Berth%s_OuterEnd" % b["id"], basis, d * mid_r + Vector3(0, 0, BERTH_INNER_Z + ln + 1.5),
			Vector3(hw * 2.0 + 6.0, depth, 3.0), mat_dark)
		# Centre stripe and the berth number board on the outer wall
		_box(root, null, "Berth%s_Stripe" % b["id"], basis, d * (BERTH_FLOOR_R - 0.02) + Vector3(0, 0, zc), Vector3(1.6, 0.05, ln - 4.0), mat_amber)
		_box(root, null, "Berth%s_GantryStripe" % b["id"], basis, d * (WALK_R - 0.02) + Vector3(0, 0, BERTH_INNER_Z + GANTRY_LEN * 0.5), Vector3(1.2, 0.05, GANTRY_LEN - 1.0), mat_amber)
		_label(root, "BERTH %s" % b["id"], d * (mid_r - 2.0) + Vector3(0, 0, BERTH_INNER_Z + ln - 0.2), basis, 6.0)
		var m := Marker3D.new()
		m.name = "Berth%s_Dock" % b["id"]
		m.transform = dock_transform(b)
		m.set_meta("berth", true)
		m.set_meta("berth_id", b["id"])
		root.add_child(m)
		markers[b["id"]] = m

	# Concourse ring: floor facets (apothem WALK_R), a glass ceiling over the bore, and its two end walls.
	# The outer end wall is left open in front of each berth, so the berths open straight onto the concourse.
	var zc0 := CONCOURSE_Z0
	var zc1 := BERTH_INNER_Z
	var span := zc1 - zc0
	var fa := TAU / float(FACETS)
	var chord := 2.0 * WALK_R * tan(fa * 0.5)
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://shaders/ship_canopy_glass.gdshader")
	glass.set_shader_parameter("tint_color", Color(0.30, 0.70, 0.95))
	glass.set_shader_parameter("base_alpha", 0.16)
	glass.set_shader_parameter("fresnel_alpha", 0.40)
	for i in FACETS:
		var a := fa * float(i)
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var basis := Basis(t, d, Vector3.BACK)
		_box(root, body, "Concourse_Floor%d" % i, basis, d * (WALK_R + 1.0) + Vector3(0, 0, (zc0 + zc1) * 0.5), Vector3(chord + 0.4, 2.0, span), mat_floor)
		_box(root, null, "Concourse_Glass%d" % i, basis, d * CONCOURSE_CEIL_R + Vector3(0, 0, (zc0 + zc1) * 0.5),
			Vector3(2.0 * CONCOURSE_CEIL_R * tan(fa * 0.5), 0.3, span), glass)
		_box(root, body, "Concourse_InnerEnd%d" % i, basis, d * ((CONCOURSE_CEIL_R + WALK_R) * 0.5) + Vector3(0, 0, zc0 - 1.0),
			Vector3(chord + 0.4, WALK_R - CONCOURSE_CEIL_R + 2.0, 2.0), mat_wall)
		_box(root, null, "Concourse_Rail%d" % i, basis, d * (WALK_R - 0.4) + Vector3(0, 0, zc0 + 0.6), Vector3(chord, 0.3, 0.3), mat_amber)
		var open := false
		for b: Dictionary in BERTHS:
			if absf(wrapf(a - float(b["ang"]), -PI, PI)) * WALK_R < float(b["half_w"]) + chord * 0.5:
				open = true
		if not open:
			_box(root, body, "Concourse_OuterEnd%d" % i, basis, d * ((CONCOURSE_CEIL_R + WALK_R) * 0.5) + Vector3(0, 0, zc1 + 1.0),
				Vector3(chord + 0.4, WALK_R - CONCOURSE_CEIL_R + 2.0, 2.0), mat_wall)
	# Transit platform: a lit edge, the sign, and a parked car
	var p := transit_platform()
	var pd := Vector3(p.x, p.y, 0.0).normalized()
	var pt := Vector3(-pd.y, pd.x, 0.0)
	var pb := Basis(pt, pd, Vector3.BACK)
	_box(root, null, "Transit_PlatformEdge", pb, p + Vector3(0, 0, -7.0) - pd * 0.02, Vector3(14.0, 0.06, 0.5), mat_amber)
	_box(root, null, "Transit_Car", pb, p + Vector3(0, 0, -11.0) - pd * 2.0, Vector3(9.8, 3.6, 3.4), mat_wall)
	_box(root, null, "Transit_CarWindows", pb, p + Vector3(0, 0, -11.0) - pd * 2.6, Vector3(9.9, 1.0, 3.5), mat_cyan)
	_label(root, "JET ORBITAL // PROMENADE BAY", p - pd * 5.0 + Vector3(0, 0, -6.0), pb, 3.0)
	var pm := Marker3D.new()
	pm.name = "TransitPlatform"
	pm.transform = Transform3D(Basis(pt, -pd, Vector3.BACK), p)
	root.add_child(pm)
	markers["platform"] = pm
	return markers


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
	# Readable from the floor: the label's up is toward the axis, facing back down the axis toward the slot side
	l.transform = Transform3D(Basis(basis.x, -basis.y, basis.z), pos)
	root.add_child(l)
