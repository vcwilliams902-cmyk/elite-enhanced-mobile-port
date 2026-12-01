class_name StarterSternRamp
extends Node3D

## The Starter Corvette's stern boarding ramp, closed and sealed for flight (2026-11-30, user's ask).
##
## The ramp is baked into the merged StarterShip_Interior_Lit mesh, so its 60 triangles are cut out at runtime into
## their own mesh (keeping the baked vertex light) and hung on a hinge at the cargo-bay sill.
##
## Closing, in order: the ramp swings up level, drops under the deck and slides forward into the belly through the
## sill slot, then a slatted pressure shutter rolls down out of the stern's top beam, and the seal strips go from
## amber to green. Opening is the same in reverse. One progress value drives all of it, so a reversal part-way
## through just runs it back.
##
## Model space of starter_ship.glb: -Z nose, +Z stern, +Y up, deck at y 1.05. The stern doorway is the gap in the
## "Stern Cargo Bay Portal Collar" (tools/build_starter_ship_blender.py): x -1.975..1.975, y 1.06..3.425, collar
## z 9.275..9.825.

signal sealed_changed(sealed: bool)

const HINGE := Vector3(0.0, 1.05, 9.5)
const RAMP_SLOPE := 0.2167            # atan2(1.05 - 0.08, 13.9 - 9.5): the lowered ramp's fall
const RAMP_DROP := 0.22               # under the deck before sliding in
const RAMP_SLIDE := 4.6               # into the belly, past the hinge
const DOOR_X := 1.975
const DOOR_Y0 := 1.0                  # shutter's foot, tucked into the sill
const DOOR_Y1 := 3.425                # underside of the collar's top beam
const DOOR_Z := 9.55                  # middle of the collar, so the posts and beam hide the shutter's edges
const SLATS := 8
const SLAT_T := 0.12
const CYCLE_S := 4.4

## Progress 0 = ramp down and doorway open, 1 = ramp stowed, shutter down, sealed. Phases as share of the cycle.
const P_RAISE := 0.22
const P_DROP := 0.30
const P_SLIDE := 0.62
const P_SHUTTER := 0.94

const COL_OPEN := Color(0.30, 0.85, 1.0)
const COL_MOVING := Color(1.0, 0.62, 0.16)
const COL_SEALED := Color(0.30, 1.0, 0.45)

var progress: float = 0.0
var target: float = 0.0

var _model: Node3D
var _pivot: Node3D
var _ramp_mesh: MeshInstance3D
var _ramp_bodies: Array[CollisionObject3D] = []
var _ramp_layers: Array[Vector2i] = []
var _slats: Array[MeshInstance3D] = []
var _door_body: StaticBody3D
var _door_shape: CollisionShape3D
var _seal_mat: StandardMaterial3D
var _was_sealed := false
var _was_moving := false


func _init() -> void:
	name = "SternRamp"


## Call once, with this node not yet in the tree. `model` is the instanced starter_ship.glb.
func setup(model: Node3D, start_sealed: bool) -> void:
	_model = model
	model.add_child(self)
	_cut_ramp_out()
	_build_shutter()
	_build_seal_strips()
	_find_ramp_colliders()
	progress = 1.0 if start_sealed else 0.0
	target = progress
	_was_sealed = start_sealed
	_apply()


func is_sealed() -> bool:
	return progress >= 1.0


func is_open() -> bool:
	return progress <= 0.0


func set_sealed(sealed: bool, instant: bool = false) -> void:
	target = 1.0 if sealed else 0.0
	if instant:
		progress = target
		_apply()


func _process(delta: float) -> void:
	if progress == target:
		if _was_moving:
			_was_moving = false
			_apply()
		return
	var before := progress
	progress = move_toward(progress, target, delta / CYCLE_S)
	if not _was_moving:
		_was_moving = true
		_sfx("release", -14.0, 0.8)
	# A thunk where the ramp seats into its slot and where the shutter meets the sill
	if (before < P_SLIDE) != (progress < P_SLIDE) or (before < P_SHUTTER) != (progress < P_SHUTTER):
		_sfx("clamp", -10.0, 0.9)
	_apply()
	var now_sealed := is_sealed()
	if now_sealed != _was_sealed:
		_was_sealed = now_sealed
		if now_sealed:
			_sfx("clamp", -6.0, 0.7)
		sealed_changed.emit(now_sealed)


func _apply() -> void:
	var p := progress
	# Ramp: swing level, drop, slide in
	var raise := _seg(p, 0.0, P_RAISE)
	var drop := _seg(p, P_RAISE, P_DROP)
	var slide := _seg(p, P_DROP, P_SLIDE)
	_pivot.transform = Transform3D(
		Basis(Vector3.RIGHT, -RAMP_SLOPE * raise),
		HINGE + Vector3(0.0, -RAMP_DROP * drop, -RAMP_SLIDE * slide))
	_ramp_mesh.visible = slide < 0.999
	var ramp_down := p <= 0.001
	for i in _ramp_bodies.size():
		var b := _ramp_bodies[i]
		b.collision_layer = _ramp_layers[i].x if ramp_down else 0
		b.collision_mask = _ramp_layers[i].y if ramp_down else 0

	# Shutter: a rigid curtain coming down out of the top beam; slats above the beam are rolled up out of sight
	var shut := _seg(p, P_SLIDE, P_SHUTTER)
	var h := (DOOR_Y1 - DOOR_Y0) / float(SLATS)
	var foot := DOOR_Y1 - shut * (DOOR_Y1 - DOOR_Y0)
	for i in _slats.size():
		var s := _slats[i]
		var y0 := foot + h * float(i)
		s.position = Vector3(0.0, y0 + h * 0.5, DOOR_Z)
		s.visible = y0 < DOOR_Y1 - 0.01
	_door_shape.disabled = shut < 0.5

	var col := COL_OPEN
	if p >= 1.0:
		col = COL_SEALED
	elif p > 0.0:
		col = COL_MOVING
		if _was_moving:
			col = col * (0.55 + 0.45 * absf(sin(Time.get_ticks_msec() * 0.008)))
	_seal_mat.albedo_color = col
	_seal_mat.emission = col
	_seal_mat.emission_energy_multiplier = 2.2 if p >= 1.0 else 1.6


static func _seg(p: float, a: float, b: float) -> float:
	return smoothstep(0.0, 1.0, clampf((p - a) / (b - a), 0.0, 1.0))


## Moves the ramp's triangles out of the merged interior mesh into one hung on the hinge.
func _cut_ramp_out() -> void:
	_pivot = Node3D.new()
	_pivot.name = "RampHinge"
	add_child(_pivot)
	_ramp_mesh = MeshInstance3D.new()
	_ramp_mesh.name = "BoardingRamp"
	_pivot.add_child(_ramp_mesh)
	var lit: MeshInstance3D = null
	for mi in _model.find_children("*Interior_Lit*", "MeshInstance3D", true, false):
		lit = mi as MeshInstance3D
		break
	if lit == null or lit.mesh == null:
		push_warning("StarterSternRamp: no StarterShip_Interior_Lit mesh, ramp not cut out")
		return
	var src := lit.mesh
	var kept := ArrayMesh.new()
	var ramp := ArrayMesh.new()
	var kept_mats: Array[Material] = []
	var ramp_mats: Array[Material] = []
	for si in src.get_surface_count():
		var arrays := src.surface_get_arrays(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if idx.is_empty():
			idx.resize(verts.size())
			for k in verts.size():
				idx[k] = k
		var keep_idx := PackedInt32Array()
		var ramp_idx := PackedInt32Array()
		for t in range(0, idx.size(), 3):
			var a := verts[idx[t]]
			var b := verts[idx[t + 1]]
			var c := verts[idx[t + 2]]
			if _is_ramp(a) and _is_ramp(b) and _is_ramp(c):
				ramp_idx.append_array([idx[t], idx[t + 1], idx[t + 2]])
			else:
				keep_idx.append_array([idx[t], idx[t + 1], idx[t + 2]])
		var mat := lit.get_active_material(si)
		if not keep_idx.is_empty():
			var ka := arrays.duplicate()
			ka[Mesh.ARRAY_INDEX] = keep_idx
			kept.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ka)
			kept_mats.append(mat)
		if not ramp_idx.is_empty():
			# The ramp's own vertices, moved into the hinge's frame
			var ra := arrays.duplicate()
			var shifted := verts.duplicate()
			for k in shifted.size():
				shifted[k] -= HINGE
			ra[Mesh.ARRAY_VERTEX] = shifted
			ra[Mesh.ARRAY_INDEX] = ramp_idx
			ramp.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ra)
			ramp_mats.append(mat)
	if ramp.get_surface_count() == 0:
		push_warning("StarterSternRamp: found no ramp triangles")
		return
	lit.mesh = kept
	for i in kept_mats.size():
		lit.set_surface_override_material(i, kept_mats[i])
	_ramp_mesh.mesh = ramp
	for i in ramp_mats.size():
		_ramp_mesh.set_surface_override_material(i, ramp_mats[i])
	_ramp_mesh.layers = lit.layers


## Ramp deck and its hazard rails: aft of the hinge, inside the rails, below the deck top.
static func _is_ramp(v: Vector3) -> bool:
	return v.z > 9.45 and absf(v.x) < 1.8 and v.y < 1.25


func _find_ramp_colliders() -> void:
	for n in _model.find_children("*BoardingRamp*", "CollisionObject3D", true, false):
		var co := n as CollisionObject3D
		_ramp_bodies.append(co)
		_ramp_layers.append(Vector2i(co.collision_layer, co.collision_mask))


func _build_shutter() -> void:
	var h := (DOOR_Y1 - DOOR_Y0) / float(SLATS)
	var w := DOOR_X * 2.0 + 0.10  # runs 5 cm into each post
	var plate := StandardMaterial3D.new()
	plate.albedo_texture = _tex("res://assets/models/starter_ship_T_SS_SlateCargo.png")
	plate.albedo_color = Color(0.78, 0.82, 0.88)
	plate.uv1_triplanar = true
	plate.uv1_scale = Vector3.ONE * 0.9
	plate.metallic = 0.55
	plate.roughness = 0.5
	plate.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	var rib_mat := StandardMaterial3D.new()
	rib_mat.albedo_color = Color(0.20, 0.23, 0.27)
	rib_mat.metallic = 0.7
	rib_mat.roughness = 0.38
	var hazard := StandardMaterial3D.new()
	hazard.albedo_texture = _tex("res://assets/models/starter_ship_T_SS_Hazard.png")
	hazard.uv1_triplanar = true
	hazard.uv1_scale = Vector3.ONE * 1.6
	hazard.roughness = 0.6
	hazard.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS

	for i in SLATS:
		var slat := MeshInstance3D.new()
		slat.name = "ShutterSlat%d" % i
		var bm := BoxMesh.new()
		bm.size = Vector3(w, h - 0.012, SLAT_T)
		slat.mesh = bm
		slat.material_override = hazard if i == 0 else plate
		# Each slat: a raised rib along its top edge on both faces, and the bottom slat a heavy sill-seal lip
		for face in [-1.0, 1.0]:
			var rib := MeshInstance3D.new()
			var rm := BoxMesh.new()
			rm.size = Vector3(w - 0.24, 0.05, 0.035)
			rib.mesh = rm
			rib.material_override = rib_mat
			rib.position = Vector3(0.0, h * 0.5 - 0.05, face * (SLAT_T * 0.5 + 0.0175))
			slat.add_child(rib)
		if i == 0:
			var lip := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(w - 0.06, 0.06, SLAT_T + 0.08)
			lip.mesh = lm
			lip.material_override = rib_mat
			lip.position = Vector3(0.0, -h * 0.5 + 0.03, 0.0)
			slat.add_child(lip)
		add_child(slat)
		_slats.append(slat)

	# One box for the closed shutter, on the same layers as the hull's own colliders
	_door_body = StaticBody3D.new()
	_door_body.name = "SternShutterCol"
	var floor_body := _model.find_child("Col_CabinFloor*", true, false) as CollisionObject3D
	if floor_body != null:
		_door_body.collision_layer = floor_body.collision_layer
		_door_body.collision_mask = floor_body.collision_mask
	_door_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(DOOR_X * 2.0 + 0.1, DOOR_Y1 - DOOR_Y0 + 0.4, 0.3)
	_door_shape.shape = box
	_door_shape.position = Vector3(0.0, (DOOR_Y0 + DOOR_Y1) * 0.5 + 0.2, DOOR_Z)
	_door_body.add_child(_door_shape)
	add_child(_door_body)


## Glowing strips round the doorway, inside and out: cyan open, pulsing amber while moving, green sealed.
func _build_seal_strips() -> void:
	_seal_mat = StandardMaterial3D.new()
	_seal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_seal_mat.emission_enabled = true
	_seal_mat.albedo_color = COL_OPEN
	_seal_mat.emission = COL_OPEN
	var t := 0.05
	for z in [9.255, 9.845]:
		var strips := [
			[Vector3(0.0, DOOR_Y1 + t * 0.5, z), Vector3(DOOR_X * 2.0 + t * 2.0, t, 0.02)],
			[Vector3(-DOOR_X - t * 0.5, (DOOR_Y0 + DOOR_Y1) * 0.5 + 0.03, z), Vector3(t, DOOR_Y1 - DOOR_Y0 - 0.06, 0.02)],
			[Vector3(DOOR_X + t * 0.5, (DOOR_Y0 + DOOR_Y1) * 0.5 + 0.03, z), Vector3(t, DOOR_Y1 - DOOR_Y0 - 0.06, 0.02)],
		]
		for s in strips:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = s[1]
			mi.mesh = bm
			mi.material_override = _seal_mat
			mi.position = s[0]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)


## Sfx is looked up at runtime, not by name: tests compile this script before the Sfx autoload exists.
func _sfx(sound: String, volume_db: float, pitch: float) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null:
		sfx.call("play", sound, volume_db, pitch)


static func _tex(path: String) -> Texture2D:
	return load(path) as Texture2D if ResourceLoader.exists(path) else null
