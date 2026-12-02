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


static func _mat(col: Color, glow: float = 0.0, tex: Texture2D = null, uv_scale: Vector2 = Vector2.ONE) -> ShaderMaterial:
	var emission := col if glow > 0.0 else Color.BLACK
	return PS2MaterialLib.make_material(col, tex, uv_scale, emission, glow, Color(0.22, 0.26, 0.36))


static func _sbs_tex(rel: String) -> Texture2D:
	var p := "res://assets/textures/SBS Textures/" + rel
	return load(p) as Texture2D if ResourceLoader.exists(p) else null


## Build the hall, its pads and the walkable aprons under `drum` (station coordinates). Returns berth id -> Marker3D at
## each docked-ship pose, plus "platform" -> Marker3D at the transit platform.
static func build(drum: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "DockingHall"
	drum.add_child(root)
	# 2000s Dreamcast/PS2 photo-sourced industrial textures (Screaming Brain Studios)
	var t_conc := _sbs_tex("SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_03-512x512.png")
	var t_apron := _sbs_tex("SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_07-512x512.png")
	var t_steel := _sbs_tex("SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_01-256x256.png")
	var t_corrug := _sbs_tex("SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_05-256x256.png")
	var t_grate := _sbs_tex("SBS - Tiny Texture Pack 3 - Medium/256x256/Grating/Grating_06-256x256.png")
	# Industrial Babylon 5 / Coriolis palette: gunmetal structural steel, dark grated pit iron, concrete deck,
	# industrial hazard yellow, shipping-pod accents, and warm/cool high-bay lighting.
	var mat_floor := _mat(Color(0.26, 0.29, 0.34), 0.02, t_conc, Vector2(1.0, 1.0))
	var mat_floor_band := _mat(Color(0.34, 0.37, 0.42), 0.02, t_steel, Vector2(1.0, 1.0))
	var mat_steel := _mat(Color(0.36, 0.40, 0.46), 0.03, t_steel, Vector2(2.0, 2.0))
	var mat_steel_dk := _mat(Color(0.22, 0.25, 0.30), 0.02, t_corrug, Vector2(3.0, 3.0))
	var mat_pit := _mat(Color(0.18, 0.20, 0.24), 0.01, t_grate, Vector2(14.0, 24.0))
	var mat_deck := _mat(Color(0.48, 0.50, 0.54), 0.02, t_apron, Vector2(6.0, 4.0))
	var mat_hazard := _mat(Color(0.92, 0.68, 0.10), 0.28)
	var mat_amber := _mat(Color(1.0, 0.62, 0.18), 1.7)
	var mat_cyan := _mat(Color(0.28, 0.86, 1.0), 1.8)
	var mat_white := _mat(Color(0.94, 0.96, 1.0), 2.3)
	var mat_warm := _mat(Color(1.0, 0.84, 0.56), 1.5)
	var mat_glass := _mat(Color(0.32, 0.62, 0.82), 0.28)
	var mat_pod_rust := _mat(Color(0.56, 0.24, 0.16), 0.02)
	var mat_pod_teal := _mat(Color(0.16, 0.38, 0.44), 0.02)
	var mat_pod_ochre := _mat(Color(0.62, 0.46, 0.18), 0.02)
	var body := StaticBody3D.new()
	body.name = "DockingHallCollision"
	body.collision_layer = WALK_LAYER
	body.collision_mask = 0
	root.add_child(body)
	var markers := {}

	# Hall floor: banded industrial steel deck plating round the ring (no checkerboard), with pad pits left open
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
			# Circumferential structural bands & longitudinal service lanes instead of a checkerboard
			var is_band := (j % 4 == 0) or (i % 10 == 0)
			var s := st2 if is_band else st
			_quad(s, Vector3(cos(a0) * HALL_R, sin(a0) * HALL_R, z0), Vector3(cos(a1) * HALL_R, sin(a1) * HALL_R, z0),
				Vector3(cos(a1) * HALL_R, sin(a1) * HALL_R, z1), Vector3(cos(a0) * HALL_R, sin(a0) * HALL_R, z1))
	_commit(root, "Hall_Floor", st, mat_floor)
	_commit(root, "Hall_FloorBand", st2, mat_floor_band)

	# Fore end wall (slot side): solid industrial bulkhead with radial buttresses, armor bands & control-gallery windows
	_disc(root, "Hall_FwdWall", HALL_Z1, StationPort.BORE_R, HALL_R + 2.0, mat_steel_dk, false)
	_disc(root, "Hall_FwdArmorMid", HALL_Z1 - 2.5, 410.0, 560.0, mat_steel, false)
	_disc(root, "Hall_FwdRing", HALL_Z1 - 3.0, StationPort.BORE_R, StationPort.BORE_R + 18.0, mat_amber, false)
	for rr: float in [380.0, 600.0]:
		_disc(root, "Hall_FwdGuide_%d" % int(rr), HALL_Z1 - 3.5, rr, rr + 6.0, mat_cyan, false)
	for k in 12:
		var a := TAU * float(k) / 12.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var bb := Basis(t, d, Vector3.BACK)
		var r_mid := (StationPort.BORE_R + HALL_R) * 0.5
		_box(root, null, "Hall_FwdButtress_%d" % k, bb, d * r_mid + Vector3(0.0, 0.0, HALL_Z1 - 10.0),
			Vector3(14.0, HALL_R - StationPort.BORE_R - 20.0, 18.0), mat_steel)
		# Warm-lit docking control observation gallery windows high on the fore bulkhead
		_box(root, null, "Hall_FwdControlWin_%d" % k, bb, d * 670.0 + Vector3(0.0, 0.0, HALL_Z1 - 4.0),
			Vector3(96.0, 12.0, 2.0), mat_warm)

	# Aft end (habitat side): OPEN structural vista gateway straight into the sunlit O'Neill Cylinder!
	# Heavy outer collar + suspended open central ring + 12 radial steel lattice girders (no opaque wall).
	var gate_r := StationPort.AFT_GATE_R
	_disc(root, "Hall_AftOuterCollar", HALL_Z0, HALL_R - 24.0, HALL_R + 4.0, mat_steel_dk, true)
	_disc(root, "Hall_AftOuterTrim", HALL_Z0 + 2.0, HALL_R - 26.0, HALL_R - 20.0, mat_amber, true)
	_disc(root, "Hall_AftGateRing", HALL_Z0, gate_r, gate_r + 22.0, mat_steel, true)
	_disc(root, "Hall_AftGateLip", HALL_Z0 + 2.0, gate_r, gate_r + 8.0, mat_amber, true)
	_disc(root, "Hall_AftGateCyan", HALL_Z0 + 2.0, gate_r + 22.0, gate_r + 27.0, mat_cyan, true)
	for k in 12:
		var a := TAU * float(k) / 12.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var bb := Basis(t, d, Vector3.BACK)
		var span := (HALL_R - 20.0) - (gate_r + 18.0)
		var r_mid := gate_r + 18.0 + span * 0.5
		_box(root, null, "Hall_AftSpoke_%d" % k, bb, d * r_mid + Vector3(0.0, 0.0, HALL_Z0),
			Vector3(10.0, span, 14.0), mat_steel_dk)
		_box(root, null, "Hall_AftSpokeLight_%d" % k, bb, d * r_mid + Vector3(0.0, 0.0, HALL_Z0 + 7.5),
			Vector3(2.2, span - 24.0, 1.0), mat_cyan if (k & 1) == 0 else mat_amber)

	# Heavy circumferential structural ribs along the barrel ceiling/floor perimeter
	for rib_z: float in [HALL_Z0 + 40.0, 15360.0, 15470.0, HALL_Z1 - 40.0]:
		_ring_rib(root, "Hall_CircRib_%d" % int(rib_z), rib_z, HALL_R - 14.0, HALL_R + 1.0, 10.0, mat_steel_dk)
		_ring_rib(root, "Hall_CircLight_%d" % int(rib_z), rib_z, HALL_R - 15.0, HALL_R - 13.5, 2.0, mat_warm)

	# Longitudinal overhead industrial gantry trusses & high-bay floodlight strips (12 around the barrel)
	for k in 12:
		var a := TAU * (float(k) + 0.5) / 12.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		var bb := Basis(t, d, Vector3.BACK)
		_box(root, null, "Hall_Truss_%d" % k, bb, d * (HALL_R - 58.0) + Vector3(0, 0, (HALL_Z0 + HALL_Z1) * 0.5),
			Vector3(9.0, 7.0, HALL_Z1 - HALL_Z0), mat_steel_dk)
		_box(root, null, "Hall_TrussChord_%d" % k, bb, d * (HALL_R - 51.0) + Vector3(0, 0, (HALL_Z0 + HALL_Z1) * 0.5),
			Vector3(12.0, 2.0, HALL_Z1 - HALL_Z0), mat_steel)
		_box(root, null, "Hall_TrussLight_%d" % k, bb, d * (HALL_R - 54.0) + Vector3(0, 0, (HALL_Z0 + HALL_Z1) * 0.5),
			Vector3(2.4, 1.2, HALL_Z1 - HALL_Z0 - 30.0), mat_white)
		for zz: float in [HALL_Z0 + 90.0, (ROW_Z[0] + ROW_Z[1]) * 0.5, HALL_Z1 - 90.0]:
			_box(root, null, "Hall_TrussLeg_%d_%d" % [k, int(zz)], bb, d * (HALL_R - 29.0) + Vector3(0, 0, zz),
				Vector3(6.0, 58.0, 7.0), mat_steel)
	for k in 24:
		var a := TAU * float(k) / 24.0
		var d := Vector3(cos(a), sin(a), 0.0)
		var t := Vector3(-sin(a), cos(a), 0.0)
		_box(root, null, "Hall_Strip_%d" % k, Basis(t, d, Vector3.BACK), d * (HALL_R - 0.06) + Vector3(0, 0, (ROW_Z[0] + ROW_Z[1]) * 0.5),
			Vector3(1.6, 0.12, 136.0), mat_amber)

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
		# Recessed industrial blast pit + structural wall stiffeners + hazard curbing
		_box(root, null, "Pad%s_PitFloor" % id, basis, d * (BERTH_FLOOR_R + 1.0) + Vector3(0, 0, zc), Vector3(hw * 2.0, 2.0, ln), mat_pit)
		for s: float in [-1.0, 1.0]:
			_box(root, null, "Pad%s_PitSide%d" % [id, int(s)], basis, d * (HALL_R + pit_h * 0.5) + t * (s * (hw + 1.0)) + Vector3(0, 0, zc),
				Vector3(2.0, pit_h + 2.0, ln), mat_steel_dk)
			_box(root, null, "Pad%s_HazardCurb%d" % [id, int(s)], basis, d * (HALL_R - 0.25) + t * (s * (hw + 2.2)) + Vector3(0, 0, zc),
				Vector3(2.4, 0.5, ln + 4.0), mat_hazard)
			_box(root, null, "Pad%s_Rim%d" % [id, int(s)], basis, d * (HALL_R - 0.55) + t * (s * (hw + 1.2)) + Vector3(0, 0, zc),
				Vector3(0.7, 0.25, ln), mat_cyan if b["size"] == "L" else mat_amber)
			# Vertical steel ribs along the pit walls
			for rz in 4:
				var zz := lerpf(z0 + 10.0, z0 + ln - 10.0, float(rz) / 3.0)
				_box(root, null, "Pad%s_Rib_%d_%d" % [id, int(s), rz], basis,
					d * (HALL_R + pit_h * 0.5) + t * (s * (hw - 0.4)) + Vector3(0, 0, zz), Vector3(1.4, pit_h, 2.4), mat_steel)
		for e: float in [z0 - 1.0, z0 + ln + 1.0]:
			_box(root, null, "Pad%s_PitEnd%d" % [id, int(e)], basis, d * (HALL_R + pit_h * 0.5) + Vector3(0, 0, e),
				Vector3(hw * 2.0 + 4.0, pit_h + 2.0, 2.0), mat_steel_dk)
		# Pit floor centerline & transverse docking guide bars
		_box(root, null, "Pad%s_Stripe" % id, basis, d * (BERTH_FLOOR_R - 0.04) + Vector3(0, 0, zc), Vector3(2.4, 0.08, ln - 8.0), mat_amber)
		for tz: float in [z0 + 18.0, z0 + ln - 18.0]:
			_box(root, null, "Pad%s_StopBar_%d" % [id, int(tz)], basis, d * (BERTH_FLOOR_R - 0.04) + Vector3(0, 0, tz),
				Vector3(hw * 1.4, 0.08, 2.0), mat_hazard)
		# Four corner docking beacon pylons around every berth
		for sx: float in [-1.0, 1.0]:
			for sz: float in [z0 - 2.5, z0 + ln + 2.5]:
				_box(root, null, "Pad%s_Pylon_%d_%d" % [id, int(sx), int(sz)], basis,
					d * (HALL_R - 4.0) + t * (sx * (hw + 4.5)) + Vector3(0, 0, sz), Vector3(2.2, 8.0, 2.2), mat_steel)
				_box(root, null, "Pad%s_Beacon_%d_%d" % [id, int(sx), int(sz)], basis,
					d * (HALL_R - 8.6) + t * (sx * (hw + 4.5)) + Vector3(0, 0, sz), Vector3(1.8, 1.2, 1.8),
					mat_cyan if b["size"] == "L" else mat_amber)

		# Walkable industrial apron aft of the pad
		_box(root, body, "Pad%s_Apron" % id, basis, d * (HALL_R + 0.5) + Vector3(0, 0, z0 - APRON_LEN * 0.5 - 2.0),
			Vector3(hw * 2.0 + 40.0, 1.0, APRON_LEN), mat_deck)
		_box(root, null, "Pad%s_ApronEdge" % id, basis, d * (HALL_R - 0.04) + Vector3(0, 0, z0 - 2.5),
			Vector3(hw * 2.0 + 16.0, 0.08, 1.6), mat_hazard)

		if b["size"] == "L":
			# Heavy twin umbilical / crane gantry towers flanking Large pads
			for sx: float in [-1.0, 1.0]:
				var tx := sx * (hw + 9.0)
				_box(root, null, "Pad%s_CraneMast_%d" % [id, int(sx)], basis,
					d * (HALL_R - 22.0) + t * tx + Vector3(0, 0, zc), Vector3(5.0, 44.0, 8.0), mat_steel)
				_box(root, null, "Pad%s_CraneBase_%d" % [id, int(sx)], basis,
					d * (HALL_R - 4.0) + t * tx + Vector3(0, 0, zc), Vector3(9.0, 8.0, 14.0), mat_steel_dk)
				_box(root, null, "Pad%s_CraneBoom_%d" % [id, int(sx)], basis,
					d * (HALL_R - 41.0) + t * (tx - sx * 10.0) + Vector3(0, 0, zc), Vector3(24.0, 4.0, 5.0), mat_hazard)
				_box(root, null, "Pad%s_CraneTip_%d" % [id, int(sx)], basis,
					d * (HALL_R - 41.0) + t * (tx - sx * 22.0) + Vector3(0, 0, zc), Vector3(2.2, 2.2, 2.2), mat_amber)
			# Framed overhead berth portal gantry with mounted signboard (replaces floating Label3D)
			var sign_z := z0 - 6.0
			var gw := 22.0
			for sx: float in [-1.0, 1.0]:
				_box(root, null, "Pad%s_PortalLeg_%d" % [id, int(sx)], basis,
					d * (HALL_R - 11.0) + t * (sx * 16.0) + Vector3(0, 0, sign_z), Vector3(2.2, 22.0, 2.4), mat_steel)
			_box(root, null, "Pad%s_PortalBeam" % id, basis,
				d * (HALL_R - 21.5) + Vector3(0, 0, sign_z), Vector3(36.0, 3.6, 2.8), mat_steel_dk)
			_box(root, null, "Pad%s_PortalStripe" % id, basis,
				d * (HALL_R - 19.6) + Vector3(0, 0, sign_z), Vector3(35.0, 0.5, 3.0), mat_hazard)
			_label(root, "BERTH %s" % id, d * (HALL_R - 21.5) + Vector3(0, 0, sign_z - 1.6), basis, 3.4)
			# Walkable boarding gantry out to the ship's stern ramp
			_box(root, body, "Pad%s_Gantry" % id, basis, d * (HALL_R + 0.5) + Vector3(0, 0, z0 + GANTRY_LEN * 0.5 - 2.0),
				Vector3(gw, 1.0, GANTRY_LEN + 4.0), mat_deck)
			for s: float in [-1.0, 1.0]:
				_box(root, body, "Pad%s_GantryRail%d" % [id, int(s)], basis,
					d * (HALL_R - 0.55) + t * (s * (gw * 0.5 - 0.1)) + Vector3(0, 0, z0 + GANTRY_LEN * 0.5), Vector3(0.18, 1.15, GANTRY_LEN), mat_hazard)
				_box(root, null, "Pad%s_GantryLight%d" % [id, int(s)], basis,
					d * (HALL_R - 1.15) + t * (s * (gw * 0.5 - 0.1)) + Vector3(0, 0, z0 + GANTRY_LEN * 0.5), Vector3(0.12, 0.12, GANTRY_LEN - 0.6), mat_amber)
			_box(root, body, "Pad%s_GantryEnd" % id, basis, d * (HALL_R - 0.55) + Vector3(0, 0, z0 + GANTRY_LEN - 0.1),
				Vector3(gw, 1.15, 0.18), mat_hazard)
			# Industrial apron cargo pods & fuel tank skids on the port side of the apron (keeps +t side clear for transit on A-1)
			var pod_z := z0 - 24.0
			_box(root, null, "Pad%s_CargoA" % id, basis, d * (HALL_R - 2.0) - t * 34.0 + Vector3(0, 0, pod_z), Vector3(10.0, 4.0, 4.2), mat_pod_rust)
			_box(root, null, "Pad%s_CargoB" % id, basis, d * (HALL_R - 2.0) - t * 34.0 + Vector3(0, 0, pod_z - 5.4), Vector3(10.0, 4.0, 4.2), mat_pod_teal)
			_box(root, null, "Pad%s_CargoC" % id, basis, d * (HALL_R - 6.0) - t * 34.5 + Vector3(0, 0, pod_z - 2.4), Vector3(9.5, 4.0, 4.2), mat_pod_ochre)
			_box(root, null, "Pad%s_TankSkid" % id, basis, d * (HALL_R - 1.6) - t * 50.0 + Vector3(0, 0, pod_z), Vector3(8.0, 3.2, 12.0), mat_steel)
			_box(root, null, "Pad%s_TankCap" % id, basis, d * (HALL_R - 3.3) - t * 50.0 + Vector3(0, 0, pod_z), Vector3(6.8, 0.4, 10.6), mat_hazard)
		else:
			# Compact framed pad marker on S/M berths
			_box(root, null, "Pad%s_SignFrame" % id, basis, d * (HALL_R - 8.5) + Vector3(0, 0, z0 - 5.0), Vector3(14.0, 4.2, 1.2), mat_steel_dk)
			_label(root, id, d * (HALL_R - 8.5) + Vector3(0, 0, z0 - 5.8), basis, 3.2)

		var m := Marker3D.new()
		m.name = "Pad%s_Dock" % id
		m.transform = dock_transform(b)
		m.set_meta("berth", true)
		m.set_meta("berth_id", id)
		root.add_child(m)
		markers[id] = m

	# Architectural JET ORBITAL concourse station on A-1's apron (aligned to platform edge at +t1 * 4.5)
	var a1 := berth("A-1")
	var d1 := dir_of(a1)
	var t1 := tan_of(a1)
	var b1 := Basis(t1, d1, Vector3.BACK)
	var p := transit_platform()
	var plat_len := 28.0
	# Platform tactile safety edge & illuminated curb
	_box(root, null, "Transit_PlatformEdge", b1, p + t1 * 4.35 - d1 * 0.03, Vector3(0.65, 0.06, plat_len), mat_hazard)
	_box(root, null, "Transit_PlatformGlow", b1, p + t1 * 4.65 - d1 * 0.02, Vector3(0.14, 0.05, plat_len), mat_amber)
	# Steel canopy roof with structural ribs & recessed light strips (leaves clear envelope for the train at +t1 * 6.17)
	_box(root, null, "Transit_RoofDeck", b1, p - d1 * 5.2 - t1 * 0.6, Vector3(11.6, 0.35, plat_len + 2.0), mat_steel_dk)
	_box(root, null, "Transit_RoofFascia", b1, p - d1 * 5.05 + t1 * 5.1, Vector3(0.28, 0.72, plat_len + 2.0), mat_steel)
	_box(root, null, "Transit_RoofStripe", b1, p - d1 * 4.80 + t1 * 5.25, Vector3(0.10, 0.14, plat_len + 1.8), mat_cyan)
	for lx: float in [-2.4, 2.0]:
		_box(root, null, "Transit_CanopyLight_%d" % int(lx * 10), b1, p - d1 * 4.98 + t1 * lx, Vector3(0.35, 0.08, plat_len - 2.0), mat_white)
	# Angled steel support columns & roof cross-ribs (5 bays along the platform)
	for ci in 5:
		var cz := lerpf(-plat_len * 0.44, plat_len * 0.44, float(ci) / 4.0)
		_box(root, null, "Transit_ColBack_%d" % ci, b1, p - d1 * 2.55 - t1 * 5.6 + Vector3(0, 0, cz), Vector3(0.36, 5.1, 0.36), mat_steel)
		_box(root, null, "Transit_ColMid_%d" % ci, b1, p - d1 * 2.55 - t1 * 1.4 + Vector3(0, 0, cz), Vector3(0.28, 5.1, 0.28), mat_steel)
		_box(root, null, "Transit_RoofRib_%d" % ci, b1, p - d1 * 4.95 - t1 * 0.6 + Vector3(0, 0, cz), Vector3(11.4, 0.24, 0.34), mat_steel)
	# Mullioned glass concourse windbreak along the back of the platform + steel wainscot
	_box(root, null, "Transit_BackWainscot", b1, p - d1 * 0.65 - t1 * 5.8, Vector3(0.24, 1.3, plat_len), mat_steel_dk)
	_box(root, null, "Transit_BackGlass", b1, p - d1 * 3.1 - t1 * 5.8, Vector3(0.12, 3.6, plat_len - 0.6), mat_glass)
	# Waiting benches along the platform spine
	for bz: float in [-6.5, 6.5]:
		_box(root, null, "Transit_Bench_%d" % int(bz), b1, p - d1 * 0.45 - t1 * 3.4 + Vector3(0, 0, bz), Vector3(0.75, 0.14, 3.6), mat_steel)
		_box(root, null, "Transit_BenchLeg_%d" % int(bz), b1, p - d1 * 0.22 - t1 * 3.4 + Vector3(0, 0, bz), Vector3(0.55, 0.42, 3.0), mat_steel_dk)
	# Illuminated overhead concourse signboard (faces toward Berth A-1 apron, flush with the 16 m sign fascia)
	_box(root, null, "Transit_SignBox", b1, p - d1 * 6.0 - t1 * 0.4, Vector3(0.5, 1.35, 16.0), mat_steel_dk)
	var sign_basis := Basis(Vector3.BACK, d1, t1)
	_label(root, "JET ORBITAL // PROMENADE BAY", p - d1 * 6.0 - t1 * 0.72, sign_basis, 1.25)
	var pm := Marker3D.new()
	pm.name = "TransitPlatform"
	pm.transform = Transform3D(Basis(t1, -d1, Vector3.BACK), p)
	root.add_child(pm)
	markers["platform"] = pm
	return markers


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	# Seen from the axis; both windings, with clean tileable UVs for 2000s photo-sourced plating
	var verts := [a, c, b, a, d, c, a, b, c, a, c, d]
	var uvs := [
		Vector2(0, 0), Vector2(2, 2), Vector2(2, 0),
		Vector2(0, 0), Vector2(0, 2), Vector2(2, 2),
		Vector2(0, 0), Vector2(2, 0), Vector2(2, 2),
		Vector2(0, 0), Vector2(2, 2), Vector2(0, 2),
	]
	for idx in verts.size():
		var v: Vector3 = verts[idx]
		var n := -Vector3(v.x, v.y, 0.0).normalized()
		st.set_normal(n)
		st.set_uv(uvs[idx])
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


## Circumferential structural rib ring protruding inward from the barrel floor at axial position `z`.
static func _ring_rib(root: Node3D, node_name: String, z: float, r_in: float, r_out: float, width_z: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 96
	var za := z - width_z * 0.5
	var zb := z + width_z * 0.5
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var p0a := Vector3(r_in * c0, r_in * s0, za)
		var p1a := Vector3(r_in * c1, r_in * s1, za)
		var p0b := Vector3(r_in * c0, r_in * s0, zb)
		var p1b := Vector3(r_in * c1, r_in * s1, zb)
		var q0a := Vector3(r_out * c0, r_out * s0, za)
		var q1a := Vector3(r_out * c1, r_out * s1, za)
		var q0b := Vector3(r_out * c0, r_out * s0, zb)
		var q1b := Vector3(r_out * c1, r_out * s1, zb)
		# Inner face (facing axis)
		_quad(st, p0a, p1a, p1b, p0b)
		# Aft & fore side flanges
		for v: Vector3 in [p0a, q0a, q1a, p0a, q1a, p1a, p0a, q1a, q0a, p0a, p1a, q1a]:
			st.set_normal(Vector3.FORWARD)
			st.add_vertex(v)
		for v: Vector3 in [p0b, q0b, q1b, p0b, q1b, p1b, p0b, q1b, q0b, p0b, p1b, q1b]:
			st.set_normal(Vector3.BACK)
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
