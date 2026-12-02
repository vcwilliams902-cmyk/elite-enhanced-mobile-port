class_name AwayActor
extends Node3D

## Grid-backed enemy/NPC actor for ROGUE-FP action-time Away Missions.
## Stands still in tactical pause with subtle breathing sway and a red aim-telegraph laser;
## pathfinds cell-to-cell and charges shots only when action_dt advances.

enum State { IDLE, ALERT, ENGAGE, STUNNED, DOWNED }

@export var actor_id: String = "pirate_0"
@export var display_name: String = "Freeport Scavenger"
@export var faction: String = "FREEPORT"
@export var grid_cell: Vector3i = Vector3i.ZERO
@export var max_shield: float = 25.0
@export var shield: float = 25.0
@export var max_hp: float = 55.0
@export var hp: float = 55.0
@export var damage: float = 12.0
@export var fire_range_m: float = 11.0
@export var preferred_range_m: float = 5.2
@export var avatar_seed: int = 101

var state: State = State.IDLE
var stun_turns: float = 0.0
var fire_charge: float = 0.0
var in_cover: bool = false

var _visual_root: Node3D
var _avatar: StudioAvatar = null
var _cur_anim: String = "Idle"
var _aim_beam: MeshInstance3D
var _aim_mat: StandardMaterial3D
var _stun_ring: MeshInstance3D
var _shield_bubble: MeshInstance3D
var _shield_mat: StandardMaterial3D
var _move_from: Vector3 = Vector3.ZERO
var _move_to: Vector3 = Vector3.ZERO
var _move_t: float = 1.0
var _breath_clock: float = 0.0
var _hit_flash: float = 0.0
var _shield_flash: float = 0.0
var _stagger: float = 0.0
var _visuals_ready: bool = false


func _ready() -> void:
	if not _visuals_ready:
		setup_visuals(true)


func setup_visuals(use_avatar: bool = true) -> void:
	if _visuals_ready:
		return
	_visuals_ready = true

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	var built_avatar := false
	if use_avatar and ResourceLoader.exists("res://addons/studio_avatar/models/pso/avatar_core.glb"):
		_avatar = StudioAvatar.new()
		_avatar.style = "pso"
		_avatar.packs = AvatarCatalog.PS2_PACKS
		_avatar.initial_anim = "Idle"
		_avatar.random_seed = avatar_seed
		_visual_root.add_child(_avatar)
		built_avatar = true

	if not built_avatar:
		_build_proxy_body(_visual_root)

	_add_contact_shadow()
	_add_aim_beam()
	_add_stun_ring()
	_add_shield_bubble()


func _build_proxy_body(parent: Node3D) -> void:
	var torso := MeshInstance3D.new()
	var tbox := BoxMesh.new()
	tbox.size = Vector3(0.52, 0.72, 0.30)
	torso.mesh = tbox
	torso.position = Vector3(0.0, 1.06, 0.0)
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.24, 0.22, 0.26)
	tmat.roughness = 0.75
	torso.material_override = tmat
	parent.add_child(torso)

	var vest := MeshInstance3D.new()
	var vbox := BoxMesh.new()
	vbox.size = Vector3(0.56, 0.24, 0.34)
	vest.mesh = vbox
	vest.position = Vector3(0.0, 1.24, 0.0)
	var vmat := StandardMaterial3D.new()
	vmat.albedo_color = Color(0.68, 0.20, 0.18)
	vmat.roughness = 0.65
	vest.material_override = vmat
	parent.add_child(vest)

	var legs := MeshInstance3D.new()
	var lbox := BoxMesh.new()
	lbox.size = Vector3(0.42, 0.70, 0.26)
	legs.mesh = lbox
	legs.position = Vector3(0.0, 0.35, 0.0)
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.16, 0.17, 0.20)
	lmat.roughness = 0.8
	legs.material_override = lmat
	parent.add_child(legs)

	var head := MeshInstance3D.new()
	var hsph := SphereMesh.new()
	hsph.radius = 0.16
	hsph.height = 0.34
	head.mesh = hsph
	head.position = Vector3(0.0, 1.58, 0.0)
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.76, 0.60, 0.48)
	hmat.roughness = 0.7
	head.material_override = hmat
	parent.add_child(head)

	var visor := MeshInstance3D.new()
	var vis_box := BoxMesh.new()
	vis_box.size = Vector3(0.24, 0.08, 0.14)
	visor.mesh = vis_box
	visor.position = Vector3(0.0, 1.60, 0.11)
	var vis_mat := StandardMaterial3D.new()
	vis_mat.albedo_color = Color(0.95, 0.24, 0.18)
	vis_mat.emission_enabled = true
	vis_mat.emission = Color(0.95, 0.22, 0.16)
	vis_mat.emission_energy_multiplier = 1.4
	visor.material_override = vis_mat
	parent.add_child(visor)


func _add_contact_shadow() -> void:
	var sh := MeshInstance3D.new()
	sh.name = "ActorShadow"
	sh.mesh = GlowHaloLib.make_xz_quad_mesh()
	var mat := ShaderMaterial.new()
	mat.shader = GlowHaloLib.BLOB_SHADER
	mat.set_shader_parameter("base_opacity", 0.68)
	sh.material_override = mat
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sh.position = Vector3(0.0, 0.03, 0.0)
	sh.scale = Vector3(1.05, 1.0, 1.05)
	add_child(sh)


func _add_aim_beam() -> void:
	_aim_beam = MeshInstance3D.new()
	_aim_beam.name = "AimTelegraph"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.025, 1.0)
	_aim_beam.mesh = bm
	_aim_mat = StandardMaterial3D.new()
	_aim_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_aim_mat.albedo_color = Color(1.0, 0.20, 0.14, 0.45)
	_aim_beam.material_override = _aim_mat
	_aim_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_beam.visible = false
	add_child(_aim_beam)


func _add_stun_ring() -> void:
	_stun_ring = MeshInstance3D.new()
	_stun_ring.name = "StunRing"
	var tor := TorusMesh.new()
	tor.inner_radius = 0.26
	tor.outer_radius = 0.34
	_stun_ring.mesh = tor
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_color = Color(0.24, 0.90, 1.0)
	_stun_ring.material_override = smat
	_stun_ring.position = Vector3(0.0, 1.78, 0.0)
	_stun_ring.visible = false
	add_child(_stun_ring)


func _add_shield_bubble() -> void:
	_shield_bubble = MeshInstance3D.new()
	_shield_bubble.name = "ShieldFlashBubble"
	var sph := SphereMesh.new()
	sph.radius = 0.62
	sph.height = 1.65
	_shield_bubble.mesh = sph
	_shield_mat = StandardMaterial3D.new()
	_shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shield_mat.albedo_color = Color(0.24, 0.90, 1.0, 0.0)
	_shield_bubble.material_override = _shield_mat
	_shield_bubble.position = Vector3(0.0, 0.95, 0.0)
	_shield_bubble.visible = false
	add_child(_shield_bubble)


func _process(delta: float) -> void:
	if _visual_root == null:
		return
	_breath_clock += delta
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta * 4.0)
	if _shield_flash > 0.0:
		_shield_flash = maxf(0.0, _shield_flash - delta * 4.5)
	if _stagger > 0.0:
		_stagger = maxf(0.0, _stagger - delta * 5.0)
	if _shield_bubble != null and _shield_mat != null:
		_shield_bubble.visible = _shield_flash > 0.01
		if _shield_bubble.visible:
			_shield_mat.albedo_color = Color(0.24, 0.92, 1.0, _shield_flash * 0.42)

	if state == State.DOWNED:
		_visual_root.rotation.x = lerpf(_visual_root.rotation.x, -PI * 0.46, clampf(delta * 10.0, 0.0, 1.0))
		_visual_root.position.y = lerpf(_visual_root.position.y, 0.16, clampf(delta * 10.0, 0.0, 1.0))
		if _aim_beam != null:
			_aim_beam.visible = false
		if _stun_ring != null:
			_stun_ring.visible = false
		return

	# Always stay visibly alive even while tactical time is paused.
	var want_anim := "Walk" if _move_t < 0.99 else "Idle"
	if _avatar != null and want_anim != _cur_anim:
		_cur_anim = want_anim
		_avatar.play(_cur_anim)
	var breath := 1.0 + sin(_breath_clock * 2.4 + float(avatar_seed)) * 0.014
	_visual_root.scale = Vector3(1.0 + _hit_flash * 0.08, breath, 1.0 + _hit_flash * 0.08)
	var crouch_y := -0.09 if (in_cover and state == State.ENGAGE and _move_t >= 0.99) else 0.0
	_visual_root.position.y = lerpf(_visual_root.position.y, crouch_y, clampf(delta * 8.0, 0.0, 1.0))
	_visual_root.rotation.x = -_stagger * 0.18
	if _stun_ring != null:
		_stun_ring.visible = (state == State.STUNNED)
		if _stun_ring.visible:
			_stun_ring.rotation.y += delta * 3.8
	if _aim_beam != null and _aim_beam.visible and _aim_mat != null:
		var pulse := 0.35 + 0.45 * fire_charge + 0.12 * sin(_breath_clock * 7.5)
		_aim_mat.albedo_color = Color(1.0, 0.22 - 0.10 * fire_charge, 0.14, clampf(pulse, 0.2, 0.92))


func is_alive() -> bool:
	return state != State.DOWNED


func is_alerted() -> bool:
	return state == State.ALERT or state == State.ENGAGE or state == State.STUNNED


func aim_local_pos() -> Vector3:
	return position + Vector3(0.0, 1.18, 0.0)


func aim_world_pos() -> Vector3:
	return (global_position if is_inside_tree() else position) + Vector3(0.0, 1.18, 0.0)


func advance_action_time(
	action_dt: float,
	player_pos: Vector3,
	player_cell: Vector3i,
	spawner,
	has_los: bool,
	occupied: Dictionary
) -> Dictionary:
	if state == State.DOWNED:
		if _aim_beam != null:
			_aim_beam.visible = false
		return {}

	var dist := position.distance_to(player_pos)
	if state == State.IDLE and has_los and dist <= 13.5:
		state = State.ENGAGE
		fire_charge = 0.35

	_update_aim_beam(player_pos, has_los and state == State.ENGAGE)

	if action_dt <= 0.0001:
		return {}

	if state == State.STUNNED:
		stun_turns -= action_dt
		if stun_turns <= 0.0:
			stun_turns = 0.0
			state = State.ENGAGE
			fire_charge = 0.20
		return {}

	# Smoothly turn toward the player only as action time advances.
	var look_dir := Vector3(player_pos.x - position.x, 0.0, player_pos.z - position.z)
	if look_dir.length_squared() > 0.001:
		var target_yaw := atan2(look_dir.x, look_dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(action_dt * 4.5, 0.0, 1.0))

	if _move_t < 1.0:
		_move_t = minf(1.0, _move_t + action_dt * 1.15)
		position = _move_from.lerp(_move_to, _move_t)

	if state == State.ENGAGE:
		var cur_cov: float = float(spawner.cover_score(grid_cell, player_cell)) if (spawner != null and spawner.has_method("cover_score")) else 0.0
		in_cover = has_los and cur_cov >= 1.2
		if _move_t >= 1.0 and spawner != null:
			var goal_cell := player_cell
			var wants_move := (not has_los) or (dist > preferred_range_m + 1.5)
			if has_los and spawner.has_method("find_cover_cell"):
				if not in_cover or dist < 2.6 or dist > preferred_range_m + 1.8:
					var cover_cell: Vector3i = spawner.find_cover_cell(grid_cell, player_cell, preferred_range_m, occupied, 4)
					if cover_cell != grid_cell and float(spawner.cover_score(cover_cell, player_cell)) > cur_cov + 0.35:
						goal_cell = cover_cell
						wants_move = true
			if wants_move:
				var path: Array = spawner.find_path(grid_cell, goal_cell, occupied)
				if not path.is_empty():
					var nxt: Vector3i = path[0]
					if nxt != player_cell:
						grid_cell = nxt
						_move_from = position
						_move_to = spawner.cell3_to_local(nxt, 0.0)
						_move_t = 0.0
						in_cover = false

		if has_los and dist <= fire_range_m:
			fire_charge += action_dt * 0.72
			if fire_charge >= 1.0:
				fire_charge = 0.0
				return {
					"fired": true,
					"origin": position + Vector3(0.0, 1.25, 0.0),
					"target": player_pos + Vector3(0.0, 1.15, 0.0),
					"damage": damage,
				}
		else:
			fire_charge = maxf(0.0, fire_charge - action_dt * 0.25)

	return {}


func _update_aim_beam(player_pos: Vector3, show_beam: bool) -> void:
	if _aim_beam == null:
		return
	_aim_beam.visible = show_beam
	if not show_beam:
		return
	var origin := position + Vector3(0.0, 1.25, 0.0)
	var target := player_pos + Vector3(0.0, 1.15, 0.0)
	var inv := transform.affine_inverse()
	var local_origin := inv * origin
	var local_target := inv * target
	var diff := local_target - local_origin
	var len_m := diff.length()
	if len_m < 0.05:
		_aim_beam.visible = false
		return
	var dir := diff / len_m
	var up_ref := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	var b := Basis.looking_at(dir, up_ref)
	_aim_beam.transform = Transform3D(b, (local_origin + local_target) * 0.5).scaled_local(Vector3(1.0, 1.0, len_m))


func apply_damage(amount: float, stun_amount: float = 0.0) -> Dictionary:
	if state == State.DOWNED:
		return {"shield_dmg": 0.0, "hp_dmg": 0.0, "downed": false, "stunned": false}

	_hit_flash = 1.0
	if state == State.IDLE:
		state = State.ENGAGE

	var remaining := maxf(0.0, amount)
	var s_dmg := minf(shield, remaining)
	shield -= s_dmg
	remaining -= s_dmg

	var h_dmg := minf(hp, remaining)
	hp -= h_dmg

	if s_dmg > 0.0:
		_shield_flash = 1.0
	if h_dmg > 0.0:
		_stagger = 1.0

	var downed := false
	var stunned := false
	if hp <= 0.0:
		hp = 0.0
		state = State.DOWNED
		downed = true
		if _aim_beam != null:
			_aim_beam.visible = false
	elif stun_amount > 0.0:
		state = State.STUNNED
		stun_turns = maxf(stun_turns, stun_amount)
		stunned = true

	return {
		"shield_dmg": s_dmg,
		"hp_dmg": h_dmg,
		"downed": downed,
		"stunned": stunned,
	}
