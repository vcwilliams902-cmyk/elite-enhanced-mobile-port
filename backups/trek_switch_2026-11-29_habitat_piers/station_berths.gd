class_name StationBerths
extends RefCounted

## The berth ring (2026-11-29, second pass): eight docking piers on the habitat floor, all the way round the drum near
## the fore end, standing in the shallow sea at the funnel's foot (StationHeightmap's fore rim). Ships come out of the
## tunnel and funnel with the whole habitat ahead of them, then settle belly-down on a pier with full spin gravity.
## Berth A-1 has the JET ORBITAL terminal; the train runs over the land to Promenade Bay. Replaces Pad 0.
##
## Everything is in station coordinates (axis +Z toward the fore end and the mail slot, real metres) and hangs off the
## spinning drum, so the piers turn with the habitat. "Down" is away from the axis, as everywhere on the floor.
##
##   ... towns | fore mountains 10900..11800 | sea 11800..12180 (piers here) | funnel 12180.. | tunnel | slot
##
## A docked ship lies belly-down with its nose toward the funnel, so leaving is a climb and a run up the funnel. The
## Alcubierre rings hang 29.4 m below the hull, so each pier has a trench for them; a gantry at the ship's bay-floor
## height runs from the terminal deck to the foot of the stern ramp.

const BERTH_INNER_Z := 11900.0    # aft (terminal) end of every pier
const FLOOR_R := 3560.0           # the habitat floor radius (StationFlightVolume.FLOOR_R)
const BERTH_FLOOR_R := 3437.0     # trench floor: 123 m above the floor, 13 m over the sea (sea level 110 m)
const WALK_R := 3410.0            # gantry and terminal deck: 150 m above the floor
## Measured (tests/ship_size_probe.gd, 3.8x): 126 m across the rings, 29.4 m below and above the hull, nose 77 m and
## drive 35 m from the ship's origin. The interior's stern ramp lands 27 m aft of the origin.
const BELLY_H := 30.6             # ship origin above its lowest point (ring bottoms) plus clearance
const STERN_M := 36.0             # ship origin's distance in from the pier's aft end (the drive clears the terminal)
const RAMP_FOOT_AFT := 27.0
const GANTRY_LEN := 16.0
const TERMINAL_LEN := 34.0        # terminal deck, aft of the pier
const WALK_LAYER := 1             # what the walker collides with (Player.tscn mask)

## size: L fits the hero; M and S are for traffic. ang is the centre angle in the drum frame. A-1 sits at the angle of
## Promenade Bay (InteriorGen.PROM_U_CENTER), so the train runs straight down the drum to it.
const BERTHS := [
	{"id": "A-1", "ang": -PI * 0.5, "half_w": 68.0, "len": 126.0, "size": "L", "terminal": true},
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


## Docked pose of a ship's origin in station (drum) coordinates: belly over the trench, nose toward the funnel, stern
## at the pier's aft end. Basis columns are the ship's x (right), y (up, toward the axis) and z (tail, -station Z).
static func dock_transform(b: Dictionary) -> Transform3D:
	var d := dir_of(b)
	var t := tan_of(b)
	var origin := d * (BERTH_FLOOR_R - BELLY_H) + Vector3(0.0, 0.0, BERTH_INNER_Z + STERN_M)
	return Transform3D(Basis(-t, -d, Vector3(0.0, 0.0, -1.0)), origin)


## Where the walker stands at the foot of the docked ship's stern ramp (station coordinates, on the gantry).
static func ramp_foot(b: Dictionary) -> Vector3:
	return dir_of(b) * (WALK_R - 0.05) + Vector3(0.0, 0.0, BERTH_INNER_Z + STERN_M - RAMP_FOOT_AFT)


## The transit platform's boarding point on berth A-1's terminal deck, to one side of the gantry.
static func transit_platform() -> Vector3:
	var b := berth("A-1")
	return dir_of(b) * (WALK_R - 0.05) + tan_of(b) * 26.0 + Vector3(0.0, 0.0, BERTH_INNER_Z - TERMINAL_LEN * 0.5)


static func _mat(col: Color, glow: float = 0.0) -> ShaderMaterial:
	var emission := col if glow > 0.0 else Color.BLACK
	return PS2MaterialLib.make_material(col, null, Vector2.ONE, emission, glow, Color(0.30, 0.34, 0.48))


## Build the piers, the A-1 terminal and their walkable collision under `drum` (station coordinates). Returns a
## dictionary of berth id -> Marker3D at each docked-ship pose, plus "platform" -> Marker3D at the transit platform.
static func build(drum: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "BerthRing"
	drum.add_child(root)
	var mat_deck := _mat(Color(0.86, 0.86, 0.84), 0.04)
	var mat_trench := _mat(Color(0.34, 0.40, 0.50), 0.04)
	var mat_pylon := _mat(Color(0.72, 0.76, 0.82), 0.03)
	var mat_amber := _mat(Color(1.0, 0.64, 0.20), 1.6)
	var mat_cyan := _mat(Color(0.28, 0.92, 1.0), 1.6)
	var mat_glass := _mat(Color(0.40, 0.70, 0.90), 0.25)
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
		var basis := Basis(t, d, Vector3.BACK)   # local x across the pier, y outward (down), z along the axis
		var id: String = b["id"]
		var trench_w := hw * 2.0
		var side_w := 10.0
		var rim_h := BERTH_FLOOR_R - WALK_R
		# Trench floor, the two side decks that make its rims, and the outer (funnel-side) end
		_box(root, body, "Berth%s_Trench" % id, basis, d * (BERTH_FLOOR_R + 1.0) + Vector3(0, 0, zc), Vector3(trench_w, 2.0, ln), mat_trench)
		for s: float in [-1.0, 1.0]:
			_box(root, body, "Berth%s_Side%d" % [id, int(s)], basis, d * (WALK_R + rim_h * 0.5) + t * (s * (hw + side_w * 0.5)) + Vector3(0, 0, zc),
				Vector3(side_w, rim_h + 2.0, ln), mat_deck)
			_box(root, null, "Berth%s_Light%d" % [id, int(s)], basis, d * (WALK_R - 0.3) + t * (s * (hw + 0.6)) + Vector3(0, 0, zc),
				Vector3(0.6, 0.6, ln - 4.0), mat_cyan)
		_box(root, body, "Berth%s_OuterEnd" % id, basis, d * (WALK_R + rim_h * 0.5) + Vector3(0, 0, BERTH_INNER_Z + ln + 2.0),
			Vector3(trench_w + side_w * 2.0, rim_h + 2.0, 4.0), mat_deck)
		_box(root, null, "Berth%s_Stripe" % id, basis, d * (BERTH_FLOOR_R - 0.02) + Vector3(0, 0, zc), Vector3(2.0, 0.05, ln - 4.0), mat_amber)
		# Pylons down into the sea, to the floor
		var pylon_h := FLOOR_R - BERTH_FLOOR_R
		for s: float in [-1.0, 1.0]:
			for k in 3:
				var pz := BERTH_INNER_Z + ln * (0.15 + 0.35 * float(k))
				_box(root, null, "Berth%s_Pylon%d_%d" % [id, int(s), k], basis,
					d * (BERTH_FLOOR_R + pylon_h * 0.5) + t * (s * (hw + side_w * 0.5)) + Vector3(0, 0, pz),
					Vector3(6.0, pylon_h, 6.0), mat_pylon)
		# Gantry from the terminal deck out to the foot of the stern ramp, over the trench
		var gw := minf(trench_w, 24.0)
		_box(root, body, "Berth%s_Gantry" % id, basis, d * (WALK_R + 0.5) + Vector3(0, 0, BERTH_INNER_Z + GANTRY_LEN * 0.5),
			Vector3(gw, 1.0, GANTRY_LEN), mat_deck)
		for s: float in [-1.0, 1.0]:
			_box(root, body, "Berth%s_GantryRail%d" % [id, int(s)], basis,
				d * (WALK_R - 0.55) + t * (s * (gw * 0.5 - 0.1)) + Vector3(0, 0, BERTH_INNER_Z + GANTRY_LEN * 0.5), Vector3(0.12, 1.1, GANTRY_LEN), mat_amber)
		_box(root, body, "Berth%s_GantryEnd" % id, basis, d * (WALK_R - 0.55) + Vector3(0, 0, BERTH_INNER_Z + GANTRY_LEN - 0.1),
			Vector3(gw, 1.1, 0.12), mat_amber)
		# Terminal deck aft of the pier, spanning trench and side decks
		var deck_w := trench_w + side_w * 2.0
		_box(root, body, "Berth%s_Terminal" % id, basis, d * (WALK_R + 1.0) + Vector3(0, 0, BERTH_INNER_Z - TERMINAL_LEN * 0.5),
			Vector3(deck_w, 2.0, TERMINAL_LEN), mat_deck)
		_box(root, null, "Berth%s_TerminalPylon" % id, basis, d * ((WALK_R + FLOOR_R) * 0.5) + Vector3(0, 0, BERTH_INNER_Z - TERMINAL_LEN * 0.5),
			Vector3(14.0, FLOOR_R - WALK_R, 10.0), mat_pylon)
		_box(root, body, "Berth%s_TerminalRail" % id, basis, d * (WALK_R - 0.55) + Vector3(0, 0, BERTH_INNER_Z - TERMINAL_LEN + 0.1),
			Vector3(deck_w, 1.1, 0.12), mat_amber)
		for s: float in [-1.0, 1.0]:
			_box(root, body, "Berth%s_TerminalSide%d" % [id, int(s)], basis,
				d * (WALK_R - 0.55) + t * (s * (deck_w * 0.5 - 0.1)) + Vector3(0, 0, BERTH_INNER_Z - TERMINAL_LEN * 0.5), Vector3(0.12, 1.1, TERMINAL_LEN), mat_amber)
		# Berth number over the trench mouth, read from the terminal
		_label(root, "BERTH %s" % id, d * (WALK_R - 14.0) + Vector3(0, 0, BERTH_INNER_Z + ln + 1.0), basis, 10.0)
		var m := Marker3D.new()
		m.name = "Berth%s_Dock" % id
		m.transform = dock_transform(b)
		m.set_meta("berth", true)
		m.set_meta("berth_id", id)
		root.add_child(m)
		markers[id] = m

		if bool(b.get("terminal", false)):
			# JET ORBITAL station on the A-1 terminal deck: a glass shelter, the platform edge and a waiting car
			var p := transit_platform()
			_box(root, null, "Transit_Shelter", basis, p - d * 3.0 + t * 6.0, Vector3(1.0, 6.0, 20.0), mat_glass)
			_box(root, null, "Transit_Roof", basis, p - d * 6.2, Vector3(14.0, 0.4, 22.0), mat_deck)
			_box(root, null, "Transit_PlatformEdge", basis, p + t * 4.5 - d * 0.02, Vector3(0.5, 0.06, 20.0), mat_amber)
			_box(root, null, "Transit_Car", basis, p + t * 7.0 - d * 1.9, Vector3(3.2, 3.6, 10.0), mat_deck)
			_box(root, null, "Transit_CarWindows", basis, p + t * 7.0 - d * 2.6, Vector3(3.3, 1.0, 10.1), mat_cyan)
			_label(root, "JET ORBITAL // PROMENADE BAY", p - d * 7.0 + Vector3(0, 0, -8.0), basis, 4.0)
			var pm := Marker3D.new()
			pm.name = "TransitPlatform"
			pm.transform = Transform3D(Basis(t, -d, Vector3.BACK), p)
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
	# Upright for someone standing on the deck (up is toward the axis), its face turned back along the pier (-Z)
	l.transform = Transform3D(Basis(-basis.x, -basis.y, -basis.z), pos)
	root.add_child(l)
