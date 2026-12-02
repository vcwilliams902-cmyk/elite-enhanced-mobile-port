class_name Saucer
extends Node3D

## The enemy faction's ship. It lives in the system frame (inertial, metres, a Vec3D place and a Vector3 velocity)
## so it stays put in space while the ship and the render origin move. CombatManager draws it where it belongs
## each frame. step() is the brain: close in, then circle the target, break off now and then for a strafing run
## with short bursts of red bolts, and run when it is nearly dead.
##
## Run states: approach, circle, strafe, break, flee.

signal fire(muzzle_sol: Vec3D, dir_sol: Vector3)
signal destroyed
signal ghosted_out

const MODEL := preload("res://assets/models/saucer.glb")
const MAX_HP := 90.0
const RADIUS_M := 15.0          # size for the phaser to hit and for the HUD
const CRUISE := 250.0           # m/s
const STRAFE_SPEED := 330.0
const FLEE_SPEED := 420.0
const ACCEL := 170.0            # m/s per s
const ENGAGE_M := 750.0         # begins circling inside this
const ORBIT_M := 420.0          # the circle's radius
const STRAFE_END_M := 140.0     # a strafing run turns away this close
const FIRE_RANGE_M := 1100.0
const BOLT_SPEED := 750.0
const AIM_SPREAD := 0.022       # radians of aim error
const BURST_SHOTS := 3
const SHOT_GAP_S := 0.16
const RIM_SPIN := 1.6           # rad/s
const MUZZLE_L := Vector3(-2.4, -0.15, -15.5)  # in the model's own frame, front is -Z, from the Blender markers
const MUZZLE_R := Vector3(2.4, -0.15, -15.5)

var sol := Vec3D.new()
var vel := Vector3.ZERO
var facing := Basis.IDENTITY    # orientation in the system frame
var archetype_id := "saucer"
var role := "fighter"
var max_hp := MAX_HP
var hp := MAX_HP
var max_shield := 0.0
var shield_hp := 0.0
var shield_regen := 3.0
var chaff_spread_mult := 1.0
var _since_hit := 99.0
var hit_radius := RADIUS_M
var cruise_speed := CRUISE
var strafe_speed := STRAFE_SPEED
var flee_speed := FLEE_SPEED
var muzzle_l := MUZZLE_L
var muzzle_r := MUZZLE_R
var state: StringName = &"approach"
var label := "SAUCER"
var bounty := 120

var _t := 0.0
var _state_t := 0.0
var _next_strafe := 8.0
var _orbit_dir := 1.0
var _weave := 0.0
var _burst_left := 0
var _shot_timer := 0.0
var _burst_gap := 1.0
var _side := false
var _rng := RandomNumberGenerator.new()
var _rim: Node3D = null
var _rotor_z: Node3D = null
var _rotor_x: Node3D = null
var _faction := "UFO"
var _model: Node3D = null
var _beacon: MeshInstance3D = null
var _beacon_mat: StandardMaterial3D = null

var ghost_anchor_sol: Vec3D = null
var _ghost_contact_t: float = 0.0
var _ghost_bursts: int = 0
var _ghost_done: bool = false


func _init() -> void:
	_rng.randomize()


func configure(id: String) -> void:
	archetype_id = id
	var def := ShipArchetypes.get_def(id)
	label = String(def["label"])
	_faction = String(def.get("faction", "UFO"))
	role = String(def.get("role", "fighter"))
	max_hp = float(def["hp"])
	hp = max_hp
	max_shield = float(def.get("shield", 0.0))
	shield_hp = max_shield
	hit_radius = float(def["radius_m"])
	cruise_speed = float(def["cruise"])
	strafe_speed = float(def["strafe"])
	flee_speed = float(def["flee"])
	bounty = int(def["bounty"])
	muzzle_l = def["muzzle_l"] as Vector3
	muzzle_r = def["muzzle_r"] as Vector3


## Canopy / emissive colour per faction, so hostiles read by faction at range. Only the shared pale-cyan
## emissive is recoloured; the UFO saucers keep it. Faction colours are a mapping chosen for readability.
const FACTION_EMISSIVE := {
	"TERRAN": Color(1.0, 0.66, 0.2),    # amber
	"RAPTOR": Color(1.0, 0.36, 0.18),   # crimson / red-orange
	"FREEPORT": Color(0.78, 1.0, 0.3),  # gold-lime
	"ERANI": Color(0.4, 0.95, 0.85),    # teal
}


func _tint_faction_emissive(root: Node) -> void:
	if not FACTION_EMISSIVE.has(_faction):
		return
	var col: Color = FACTION_EMISSIVE[_faction]
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var surfaces := mi.mesh.get_surface_count() if mi.mesh != null else 0
		for i in surfaces:
			var mat := mi.get_active_material(i) as StandardMaterial3D
			if mat == null or not mat.emission_enabled:
				continue
			var e := mat.emission
			if e.r < 0.75 and e.g > 0.7 and e.b > 0.8:
				var m2 := mat.duplicate() as StandardMaterial3D
				m2.emission = col
				mi.set_surface_override_material(i, m2)


func _ready() -> void:
	var def := ShipArchetypes.get_def(archetype_id)
	if def.has("ship_config") and def["ship_config"] is Dictionary:
		var scfg: Dictionary = def["ship_config"] as Dictionary
		_model = ShipCreatorCatalog.build_ship_node(scfg)
		if _model != null:
			var cls_scale := ShipCreatorCatalog.class_scale(String(scfg.get("hull", "wedge")))
			_model.rotation_degrees = Vector3(90.0, 180.0, 0.0)
			_model.scale = Vector3.ONE * float(def.get("scale", cls_scale))
			HeroShipBuilder.set_ring_fold(_model, 0.0)
			add_child(_model)
	if _model == null:
		var scene: PackedScene = MODEL if archetype_id == "saucer" else (load(String(def["model"])) as PackedScene)
		if scene == null:
			scene = MODEL
		_model = scene.instantiate() as Node3D
		add_child(_model)
	_tint_faction_emissive(_model)
	_rim = _model.find_child("Saucer_Rim*", true, false) as Node3D
	_rotor_z = _model.find_child("Saucer_RotorZ*", true, false) as Node3D
	_rotor_x = _model.find_child("Saucer_RotorX*", true, false) as Node3D
	_orbit_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_weave = _rng.randf() * TAU
	_next_strafe = _rng.randf_range(5.0, 9.0)
	_build_beacon()


## A soft faction-tinted glow that grows with distance, so a hostile far off is still a dot you can see and follow.
func _build_beacon() -> void:
	var is_ancient := (_faction == "ANCIENT")
	var b_col := Color(0.20, 0.96, 0.88, 0.62) if is_ancient else Color(1.0, 0.3, 0.18, 0.6)
	var l_col := Color(0.22, 0.95, 0.88) if is_ancient else Color(1.0, 0.3, 0.2)
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	grad.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beacon_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_beacon_mat.albedo_texture = tex
	_beacon_mat.albedo_color = b_col
	_beacon_mat.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_beacon = MeshInstance3D.new()
	_beacon.mesh = quad
	_beacon.material_override = _beacon_mat
	_beacon.position = Vector3(0.0, 6.0, 0.0)
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beacon)
	var light := OmniLight3D.new()
	light.light_color = l_col
	light.light_energy = 2.5
	light.omni_range = 80.0
	light.position = Vector3(0.0, 5.0, 0.0)
	light.shadow_enabled = false
	add_child(light)


func seed_rng(s: int) -> void:
	_rng.seed = s
	_orbit_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_weave = _rng.randf() * TAU
	_next_strafe = _rng.randf_range(5.0, 9.0)


## Hit points left, 0 to 1.
func health_ratio() -> float:
	return clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)


func shield_ratio() -> float:
	if max_shield <= 0.0:
		return 0.0
	return clampf(shield_hp / maxf(max_shield, 1.0), 0.0, 1.0)


func damage(amount: float) -> void:
	if max_shield <= 0.0:
		if hp <= 0.0:
			return
		hp -= amount
		_since_hit = 0.0
		if hp <= 0.0:
			hp = 0.0
			destroyed.emit()
		elif hp < max_hp * 0.25 and state != &"flee":
			_set_state(&"flee")
		return
	damage_typed(amount, "thermal")


## Apply typed weapon damage against shields first, then hull.
## Thermal excels vs shields (1.3x), Kinetic excels vs hull (1.35x), Explosive hits hull hard (1.25x).
func damage_typed(amount: float, dmg_type: String = "thermal") -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	_since_hit = 0.0
	var rem := amount
	if shield_hp > 0.0:
		var s_mult := 1.3 if dmg_type == "thermal" else (0.65 if dmg_type == "kinetic" else 1.0)
		var eff := rem * s_mult
		if eff <= shield_hp:
			shield_hp -= eff
			return
		rem *= (1.0 - shield_hp / maxf(eff, 0.001))
		shield_hp = 0.0
	var h_mult := 0.85 if dmg_type == "thermal" else (1.35 if dmg_type == "kinetic" else 1.25)
	hp -= rem * h_mult
	if hp <= 0.0:
		if state == &"observe_and_ghost":
			hp = 1.0
			if not _ghost_done:
				_ghost_done = true
				ghosted_out.emit()
		else:
			hp = 0.0
			destroyed.emit()
	elif state == &"observe_and_ghost" and not _ghost_done and (shield_hp < max_shield * 0.65 or hp < max_hp):
		_ghost_done = true
		ghosted_out.emit()
	elif hp < max_hp * 0.25 and state != &"flee" and state != &"observe_and_ghost":
		_set_state(&"flee")


func configure_ghost(anchor_sol: Vec3D) -> void:
	state = &"observe_and_ghost"
	ghost_anchor_sol = Vec3D.new(anchor_sol.x, anchor_sol.y, anchor_sol.z)
	label = "UNIDENTIFIED SAUCER"
	max_shield = 60.0
	shield_hp = 60.0
	max_hp = 120.0
	hp = 120.0
	_ghost_contact_t = 0.0
	_ghost_bursts = 0
	_ghost_done = false


func _set_state(s: StringName) -> void:
	state = s
	_state_t = 0.0


## One tick of thinking and moving, given where the target is and how it is moving (system frame).
func step(delta: float, target_sol: Vec3D, target_vel: Vector3) -> void:
	_t += delta
	_state_t += delta
	_since_hit += delta
	if max_shield > 0.0 and _since_hit >= 6.0 and shield_hp < max_shield and hp > 0.0:
		shield_hp = minf(max_shield, shield_hp + shield_regen * delta)
	var orbit_r := ORBIT_M * (0.78 if role == "scout" else (1.35 if role == "heavy" else 1.0))
	var rel := target_sol.minus(sol)
	var dist := rel.length()
	var to_target := rel / maxf(dist, 0.001)
	var up := Vector3.UP
	var want := Vector3.ZERO
	var speed := cruise_speed

	match state:
		&"approach":
			want = to_target
			if dist < ENGAGE_M:
				_set_state(&"circle")
		&"circle":
			var tangent := to_target.cross(up)
			if tangent.length() < 0.01:
				tangent = to_target.cross(Vector3.RIGHT)
			tangent = tangent.normalized() * _orbit_dir
			var radial := clampf((dist - orbit_r) / 160.0, -1.0, 1.0)
			want = (tangent + to_target * radial + up * sin(_t * 0.9 + _weave) * 0.35).normalized()
			if _state_t > _next_strafe:
				_set_state(&"strafe")
			elif dist > ENGAGE_M * 2.5:
				_set_state(&"approach")
		&"strafe":
			# straight at where the target will be, shooting
			var lead := target_sol.minus(sol) + target_vel * clampf(dist / strafe_speed, 0.0, 3.0)
			want = lead.normalized()
			speed = strafe_speed
			if dist < STRAFE_END_M or _state_t > 9.0:
				_set_state(&"break")
		&"break":
			# peel off sideways and up, away from the target
			var side := to_target.cross(up).normalized() * _orbit_dir
			want = (-to_target * 0.6 + side * 0.7 + up * 0.5).normalized()
			speed = strafe_speed
			if _state_t > 3.0:
				_orbit_dir = -_orbit_dir if _rng.randf() < 0.5 else _orbit_dir
				_next_strafe = _rng.randf_range(6.0, 10.0)
				_set_state(&"circle")
		&"flee":
			want = (-to_target + up * 0.3).normalized()
			speed = flee_speed
		&"observe_and_ghost":
			var anchor := ghost_anchor_sol if ghost_anchor_sol != null else target_sol
			var ang := _t * 0.42
			var orbit_pt := anchor.plus(Vector3(cos(ang) * 260.0, 48.0 + sin(_t * 0.7) * 18.0, sin(ang) * 260.0))
			var to_orbit := orbit_pt.minus(sol)
			want = to_orbit.normalized() if to_orbit.length() > 1.0 else Vector3.RIGHT
			speed = minf(120.0, maxf(35.0, to_orbit.length() * 0.8))
			if not _ghost_done:
				if dist <= 2400.0 or shield_hp < max_shield or hp < max_hp:
					_ghost_contact_t += delta
				if _ghost_bursts == 0 and dist <= 1800.0 and _ghost_contact_t >= 2.0:
					_ghost_bursts = 1
					var from := sol.plus(facing * muzzle_l)
					var lead := target_sol.minus(from) + target_vel * (dist / BOLT_SPEED)
					if lead.length_squared() > 0.001:
						fire.emit(from, lead.normalized())
				if _ghost_contact_t >= 7.5 or dist <= 580.0 or shield_hp < max_shield * 0.65 or hp < max_hp:
					_ghost_done = true
					ghosted_out.emit()

	vel = vel.move_toward(want * speed, ACCEL * delta)
	sol.add(vel * delta)

	# face the target, tilting into the turn a little
	var look := to_target if state != &"flee" else vel.normalized()
	if absf(look.dot(up)) > 0.97:
		look = (look + Vector3.RIGHT * 0.05).normalized()
	var bank := clampf((want - vel.normalized()).dot(look.cross(up)) * 0.6, -0.5, 0.5)
	var tilt := Basis(look, -bank) if look.length() > 0.5 else Basis.IDENTITY
	facing = (tilt * Basis.looking_at(look, up)).orthonormalized()

	_fire_control(delta, dist, to_target, target_sol, target_vel)


func _fire_control(delta: float, dist: float, to_target: Vector3, target_sol: Vec3D, target_vel: Vector3) -> void:
	if state == &"flee" or state == &"observe_and_ghost" or dist > FIRE_RANGE_M:
		_burst_left = 0
		return
	var aligned := (-facing.z).dot(to_target) > 0.96
	if _burst_left <= 0:
		_burst_gap -= delta
		var wants := state == &"strafe" or (state == &"circle" and _rng.randf() < delta * 0.5)
		if _burst_gap <= 0.0 and aligned and wants:
			_burst_left = BURST_SHOTS
			_shot_timer = 0.0
		return
	_shot_timer -= delta
	if _shot_timer > 0.0:
		return
	_shot_timer = SHOT_GAP_S
	_burst_left -= 1
	if _burst_left <= 0:
		_burst_gap = _rng.randf_range(1.0, 2.2)
	var muzzle_local := muzzle_r if _side else muzzle_l
	_side = not _side
	var from := sol.plus(facing * muzzle_local)
	var lead := target_sol.minus(from) + target_vel * (dist / BOLT_SPEED)
	var dir := lead.normalized()
	# a little aim error (amplified by player chaff), so it is a dogfight and not a death ray
	var off := Vector3(_rng.randfn(0.0, 1.0), _rng.randfn(0.0, 1.0), 0.0) * (AIM_SPREAD * chaff_spread_mult)
	var b := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.97 else Vector3.RIGHT)
	dir = (b * Vector3(off.x, off.y, -1.0)).normalized()
	fire.emit(from, dir)


## Place the drawn model, given the system frame's turn into the world and the ship's own place.
func place(to_world: Basis, ship_sol: Vec3D, origin: Vector3 = Vector3.ZERO) -> void:
	position = origin + to_world * sol.minus(ship_sol)
	basis = (to_world * facing).orthonormalized()
	if _rim != null:
		_rim.rotation.y = fposmod(_t * RIM_SPIN, TAU)
	if _rotor_z != null:
		_rotor_z.rotation.z = fposmod(-_t * RIM_SPIN * 1.25, TAU)
	if _rotor_x != null:
		_rotor_x.rotation.x = fposmod(_t * RIM_SPIN * 0.9, TAU)
	if _beacon != null:
		var dist := position.distance_to(origin)
		_beacon.scale = Vector3.ONE * clampf(dist * 0.014, 34.0, 500.0)
		_beacon_mat.albedo_color.a = (0.5 + 0.22 * sin(_t * 5.0)) * clampf((dist - 120.0) / 500.0, 0.12, 1.0)
