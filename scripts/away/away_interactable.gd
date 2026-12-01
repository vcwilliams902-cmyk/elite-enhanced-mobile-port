class_name AwayInteractable
extends Node3D

## Tabletop room-key hotspot for Away Missions (`.ship`, `.site`, `.bld`):
## supports locked energy barriers, override/telemetry terminals, grav-lift pads, and NPCs.

@export var interact_id: String = ""
@export var kind: String = "terminal" # "barrier", "terminal", "lift", "npc"
@export var display_name: String = "Console"
@export var prompt_text: String = "USE CONSOLE"
@export var grid_cell: Vector3i = Vector3i.ZERO
@export var interact_radius: float = 2.4
@export var locked: bool = false
@export var used: bool = false
@export var target_deck: int = 1
@export var avatar_seed: int = 404

var _barrier_mesh: MeshInstance3D = null
var _barrier_col: CollisionShape3D = null
var _beacon_mat: StandardMaterial3D = null
var _screen_mat: StandardMaterial3D = null
var _ring_mesh: MeshInstance3D = null
var _clock: float = 0.0
var _built: bool = false


func _ready() -> void:
	if not _built:
		setup_visuals(true)


func setup_visuals(use_avatar: bool = true) -> void:
	if _built:
		return
	_built = true

	match kind:
		"barrier":
			_build_barrier()
		"terminal":
			_build_terminal()
		"lift":
			_build_lift_pad()
		"npc":
			_build_npc(use_avatar)


func _build_barrier() -> void:
	var body := StaticBody3D.new()
	body.name = "BarrierBody"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)

	_barrier_col = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.38, 2.55, 1.38)
	_barrier_col.shape = box
	_barrier_col.position = Vector3(0.0, 1.28, 0.0)
	_barrier_col.disabled = not locked
	body.add_child(_barrier_col)

	_barrier_mesh = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.32, 2.45, 1.32)
	_barrier_mesh.mesh = bm
	_barrier_mesh.position = Vector3(0.0, 1.24, 0.0)
	var bmat := StandardMaterial3D.new()
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(0.95, 0.22, 0.16, 0.30)
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_barrier_mesh.material_override = bmat
	_barrier_mesh.visible = locked
	add_child(_barrier_mesh)

	var beacon := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.11
	sph.height = 0.22
	beacon.mesh = sph
	beacon.position = Vector3(0.0, 2.42, 0.0)
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.albedo_color = Color(1.0, 0.24, 0.16) if locked else Color(0.24, 0.92, 0.90)
	beacon.material_override = _beacon_mat
	add_child(beacon)


func _build_terminal() -> void:
	var base := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.58, 1.02, 0.44)
	base.mesh = pm
	base.position = Vector3(0.0, 0.51, 0.0)
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.20, 0.23, 0.28)
	pmat.roughness = 0.65
	base.material_override = pmat
	add_child(base)

	var scr := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.48, 0.30, 0.04)
	scr.mesh = sm
	scr.position = Vector3(0.0, 1.06, 0.04)
	scr.rotation_degrees.x = -34.0
	_screen_mat = StandardMaterial3D.new()
	_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_screen_mat.albedo_color = Color(0.24, 0.92, 0.90) if used else Color(1.0, 0.68, 0.22)
	scr.material_override = _screen_mat
	add_child(scr)


func _build_lift_pad() -> void:
	_ring_mesh = MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.48
	tor.outer_radius = 0.60
	_ring_mesh.mesh = tor
	_ring_mesh.position = Vector3(0.0, 0.04, 0.0)
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.albedo_color = Color(1.0, 0.26, 0.18) if locked else Color(0.24, 0.92, 0.90)
	_ring_mesh.material_override = _beacon_mat
	add_child(_ring_mesh)


func _build_npc(use_avatar: bool) -> void:
	var built := false
	if use_avatar and ResourceLoader.exists("res://addons/studio_avatar/models/pso/avatar_core.glb"):
		var av := StudioAvatar.new()
		av.style = "pso"
		av.packs = AvatarCatalog.PS2_PACKS
		av.initial_anim = "Idle"
		av.random_seed = avatar_seed
		add_child(av)
		built = true

	if not built:
		var torso := MeshInstance3D.new()
		var tbox := BoxMesh.new()
		tbox.size = Vector3(0.48, 0.68, 0.28)
		torso.mesh = tbox
		torso.position = Vector3(0.0, 1.04, 0.0)
		var tmat := StandardMaterial3D.new()
		tmat.albedo_color = Color(0.76, 0.62, 0.34)
		tmat.roughness = 0.72
		torso.material_override = tmat
		add_child(torso)

		var legs := MeshInstance3D.new()
		var lbox := BoxMesh.new()
		lbox.size = Vector3(0.38, 0.68, 0.24)
		legs.mesh = lbox
		legs.position = Vector3(0.0, 0.34, 0.0)
		var lmat := StandardMaterial3D.new()
		lmat.albedo_color = Color(0.18, 0.20, 0.24)
		lmat.roughness = 0.78
		legs.material_override = lmat
		add_child(legs)

		var head := MeshInstance3D.new()
		var hsph := SphereMesh.new()
		hsph.radius = 0.15
		hsph.height = 0.32
		head.mesh = hsph
		head.position = Vector3(0.0, 1.54, 0.0)
		var hmat := StandardMaterial3D.new()
		hmat.albedo_color = Color(0.82, 0.68, 0.56)
		head.material_override = hmat
		add_child(head)

	var sh := MeshInstance3D.new()
	sh.mesh = GlowHaloLib.make_xz_quad_mesh()
	var smat := ShaderMaterial.new()
	smat.shader = GlowHaloLib.BLOB_SHADER
	smat.set_shader_parameter("base_opacity", 0.62)
	sh.material_override = smat
	sh.position = Vector3(0.0, 0.03, 0.0)
	sh.scale = Vector3(1.0, 1.0, 1.0)
	add_child(sh)

	_ring_mesh = MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.20
	tor.outer_radius = 0.25
	_ring_mesh.mesh = tor
	_ring_mesh.position = Vector3(0.0, 1.88, 0.0)
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.albedo_color = Color(0.28, 0.94, 0.90)
	_ring_mesh.material_override = _beacon_mat
	add_child(_ring_mesh)


func _process(delta: float) -> void:
	_clock += delta
	if _screen_mat != null and not used:
		var pulse := 0.72 + 0.28 * sin(_clock * 4.5)
		_screen_mat.albedo_color = Color(1.0 * pulse, 0.68 * pulse, 0.22 * pulse)
	if _ring_mesh != null and kind == "npc":
		_ring_mesh.visible = not used
		if _ring_mesh.visible:
			_ring_mesh.rotation.y += delta * 2.2


func set_unlocked(unlocked: bool) -> void:
	locked = not unlocked
	if _barrier_col != null:
		_barrier_col.disabled = unlocked
	if _barrier_mesh != null:
		_barrier_mesh.visible = locked
	if _beacon_mat != null:
		_beacon_mat.albedo_color = Color(0.24, 0.92, 0.90) if unlocked else Color(1.0, 0.26, 0.18)


func mark_used(is_used: bool = true) -> void:
	used = is_used
	if _screen_mat != null:
		_screen_mat.albedo_color = Color(0.24, 0.92, 0.90) if used else Color(1.0, 0.68, 0.22)


func is_interactable() -> bool:
	if kind == "barrier":
		return false
	if kind == "terminal" and used:
		return false
	if kind == "npc" and used:
		return false
	return true


func get_prompt() -> String:
	if kind == "lift" and locked:
		return "GRAV-LIFT LOCKED — OVERRIDE IN ENGINEERING"
	if kind == "lift":
		return "RIDE GRAV-LIFT TO DECK %d" % (target_deck + 1)
	return prompt_text
