class_name CombatManager
extends Node3D

## Combat for the flight scene. Holds the hero ship's gimballed phasers, the hostile saucers, their bolts, the
## lock on a target, the phasers' heat and the combat HUD. Hostiles, bolts and blasts live in the render frame
## (the frame the ship flies in: it turns with the station near it and holds still far out), as Vec3D places that
## are kept in double precision against a running count of where the ship has gone (_here). That way they hold still in space
## whatever the ship does, and fights near Earth are not thrown off by the station's orbit.
##
## Controls: R picks the next hostile, X or the left mouse button fires the phasers at the locked target, G turns
## combat assist on and off. Assist turns the nose onto the target and closes to a standoff range while the pilot is
## off the stick and throttle; the pilot's own inputs always win.

const SHIP_HIT_R := 26.0               # a bolt this close to the ship's middle hits it
const BOLT_DAMAGE := 6
const BOLT_LIFE_S := 3.2
const PHASER_RANGE_M := 1800.0
const PHASER_DPS := 17.0               # each turret
const FIRE_CONE := 0.09                # radians off the target before a turret's beam is on
const HEAT_PER_S := 17.0
const COOL_PER_S := 24.0
const OVERHEAT := 100.0
const RECOVER_AT := 45.0
const SHIELD_REGEN_DELAY := 5.0
const SHIELD_REGEN_PER_S := 3.0
const ARRIVAL_PATROL_M := 2600.0
const FAR_DESPAWN_M := 9000.0
const ASSIST_MAX_RANGE_M := 6000.0

## Mounts on the hull, in the ship's frame (-Z is the nose): one each side at the widest part, aimed outward and
## ahead so each covers the forward half and its own side.
const MOUNTS := [
	{"name": "PhaserPort", "pos": Vector3(-13.2, 0.8, -8.0), "yaw_deg": 38.0},
	{"name": "PhaserStarboard", "pos": Vector3(13.2, 0.8, -8.0), "yaw_deg": -38.0},
]

signal hostile_destroyed(saucer: Saucer)

var host = null  # SpacePlayground (no class name, so untyped)
var ship: HeroShip = null
var asteroid_field: AsteroidField = null
var turrets: Array[PhaserTurret] = []
var hostiles: Array[Saucer] = []
var target: Saucer = null
var heat := 0.0
var overheated := false
var fire_override := false             # tests hold the trigger with this
var fire_missile_override := false
var kills_this_session := 0
var assist_on := true                  # combat assist: nose follows the target, ship closes to standoff range
var pilot_locked := false              # the pilot chose this target (R, or by firing), so assist may fly the nose to it
var closing_speed := 0.0               # m/s toward the target, for the HUD
var chaff_timer := 0.0
var chaff_cd := 0.0
var scb_cd := 0.0
var heatsink_cd := 0.0
var silent_cool_timer := 0.0
var missile_lock := 0.0

var _here := Vec3D.new()               # where the ship is in the render frame, summed from its own motion
var _bolts: Array[Dictionary] = []
var _player_bolts: Array[Dictionary] = []
var _missiles: Array[Dictionary] = []
var _blasts: Array[Dictionary] = []
var _wep_cd: Dictionary = {}
var _pbolt_mesh: BoxMesh
var _pbolt_mat: StandardMaterial3D
var _missile_mesh: BoxMesh
var _missile_mat: StandardMaterial3D
var _since_hit := 99.0
var _bolt_mesh: BoxMesh
var _bolt_mat: StandardMaterial3D
var _was_firing := false
var _hud: CombatHud = null
var _mounted_hull_id: String = ""


func setup(host_node, hero: HeroShip) -> void:
	host = host_node
	ship = hero
	name = "CombatManager"
	sync_turret_mounts(true)
	_bolt_mesh = BoxMesh.new()
	_bolt_mesh.size = Vector3(0.9, 0.9, 20.0)
	_bolt_mat = StandardMaterial3D.new()
	_bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt_mat.albedo_color = Color(1.0, 0.18, 0.28)
	_bolt_mat.emission_enabled = true
	_bolt_mat.emission = Color(1.0, 0.1, 0.2)
	_pbolt_mesh = BoxMesh.new()
	_pbolt_mesh.size = Vector3(0.45, 0.45, 14.0)
	_pbolt_mat = StandardMaterial3D.new()
	_pbolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pbolt_mat.albedo_color = Color(1.0, 0.85, 0.35)
	_pbolt_mat.emission_enabled = true
	_pbolt_mat.emission = Color(1.0, 0.72, 0.18)
	_missile_mesh = BoxMesh.new()
	_missile_mesh.size = Vector3(1.1, 1.1, 6.5)
	_missile_mat = StandardMaterial3D.new()
	_missile_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_missile_mat.albedo_color = Color(0.32, 0.96, 1.0)
	_missile_mat.emission_enabled = true
	_missile_mat.emission = Color(0.25, 0.88, 1.0)
	_hud = CombatHud.new()
	_hud.manager = self
	add_child(_hud)
	Sfx.warm(["laser_0", "laser_2", "impact", "warn"])


## Rebuild turret mounts whenever the fitted hull changes so multi-hardpoint ships get all their turrets.
func sync_turret_mounts(force: bool = false) -> void:
	if ship == null:
		return
	var hull_id := String(GameState.ship_loadout().get("hull", ShipHulls.STARTER))
	if not force and hull_id == _mounted_hull_id and not turrets.is_empty():
		return
	_mounted_hull_id = hull_id
	for t in turrets:
		if is_instance_valid(t):
			if t.get_parent() != null:
				t.get_parent().remove_child(t)
			t.queue_free()
	turrets.clear()
	var mounts: Array = ship.weapon_mounts() if ship.has_method("weapon_mounts") else []
	if mounts.is_empty():
		mounts = MOUNTS
	for m: Dictionary in mounts:
		var t := PhaserTurret.new()
		t.name = String(m["name"])
		t.position = m["pos"]
		t.rotation.y = deg_to_rad(float(m["yaw_deg"]))
		if m.has("scale"):
			t.scale = Vector3.ONE * float(m["scale"])
		ship.add_child(t)
		turrets.append(t)


## True while the pilot can fight: in the flight scene, pilot has helm control, and not on the pad.
func _active() -> bool:
	return host != null and ship != null and ship.pilot_active and not ship.docked and int(host.get("_zone_kind")) == int(host.Zone.FLIGHT)


func _ship_sol() -> Vec3D:
	return _here


func _to_world() -> Basis:
	return Basis.IDENTITY


func _ship_vel_sol() -> Vector3:
	return ship.linear_velocity


## A hostile appears at an offset from the ship, given in the ship's own frame (-Z is ahead).
func spawn_saucer(offset_ship: Vector3, seed_value: int = 0, archetype_id: String = "saucer") -> Saucer:
	var s := Saucer.new()
	s.configure(archetype_id)
	s.name = "%s%d" % [archetype_id.to_pascal_case(), hostiles.size()]
	if seed_value != 0:
		s.seed_rng(seed_value)
	var rel_world := ship.global_transform.basis * offset_ship
	s.sol = _ship_sol().plus(rel_world)
	s.vel = _ship_vel_sol()
	s.destroyed.connect(_on_destroyed.bind(s))
	s.fire.connect(_on_hostile_fire.bind(s))
	add_child(s)
	hostiles.append(s)
	s.place(_to_world(), _ship_sol(), ship.global_position)
	if target == null:
		target = s
	return s


func spawn_saucer_at_sol(pos_sol: Vec3D, seed_value: int = 0, archetype_id: String = "saucer") -> Saucer:
	var s := Saucer.new()
	s.configure(archetype_id)
	s.name = "%s%d" % [archetype_id.to_pascal_case(), hostiles.size()]
	if seed_value != 0:
		s.seed_rng(seed_value)
	s.sol = Vec3D.new(pos_sol.x, pos_sol.y, pos_sol.z)
	s.vel = Vector3.ZERO
	s.destroyed.connect(_on_destroyed.bind(s))
	s.fire.connect(_on_hostile_fire.bind(s))
	add_child(s)
	hostiles.append(s)
	if ship != null:
		s.place(_to_world(), _ship_sol(), ship.global_position)
	if target == null:
		target = s
	return s


func despawn_saucer(s: Saucer, with_flash: bool = true) -> void:
	if s == null or not is_instance_valid(s):
		return
	hostiles.erase(s)
	if target == s:
		target = hostiles[0] if not hostiles.is_empty() else null
		if target == null:
			pilot_locked = false
	if with_flash:
		var sfx := get_node_or_null("/root/Sfx")
		if sfx != null and sfx.has_method("play"):
			sfx.play("sc_engage", -7.0, 1.35)
	s.queue_free()


## The ship's arrival gate stands behind it. Something is waiting a little way ahead.
func spawn_arrival_patrol(count: int = 1) -> void:
	var side := 1.0 if randf() < 0.5 else -1.0
	var first: Saucer = null
	for i in maxi(1, count):
		var arch := ShipArchetypes.pick_hostile_for_system(GameState.current_system)
		# Spread a group out across the lane ahead, alternating sides
		var s := spawn_saucer(Vector3(side * (500.0 + 280.0 * i) * (1.0 if i % 2 == 0 else -1.0), 150.0 + 90.0 * i, -ARRIVAL_PATROL_M - 300.0 * i), 0, arch)
		if first == null:
			first = s
	var what := first.label if count <= 1 else "%d HOSTILES" % count
	host.call("_show_toast", "%s AHEAD — [R] LOCK · [X] PHASERS · [G] COMBAT ASSIST" % what, 5.0, "warn")


func clear() -> void:
	if ship != null:
		ship.assist_dir = Vector3.ZERO
	for s in hostiles:
		s.queue_free()
	hostiles.clear()
	target = null
	pilot_locked = false
	for b in _bolts:
		(b["node"] as Node).queue_free()
	_bolts.clear()
	for pb in _player_bolts:
		(pb["node"] as Node).queue_free()
	_player_bolts.clear()
	for ms in _missiles:
		(ms["node"] as Node).queue_free()
	_missiles.clear()
	for e in _blasts:
		(e["node"] as Node).queue_free()
	_blasts.clear()
	missile_lock = 0.0


## R: the next hostile, nearest first. If no hostiles are present, cycles mineable asteroids in the active zone.
func lock_next() -> void:
	if hostiles.is_empty():
		target = null
		if asteroid_field != null and host != null:
			var ship_sol: Vec3D = host.get("_ship_sol")
			if ship_sol != null and asteroid_field.lock_next_rock(ship_sol):
				var rock: Dictionary = asteroid_field.asteroids[asteroid_field.locked_rock_idx]
				host.call("_show_toast", "MINING LOCK: %s VEIN ASTEROID" % String(rock["item"]).to_upper(), 2.2, "")
		return
	var order := hostiles.duplicate()
	var here := _ship_sol()
	order.sort_custom(func(a: Saucer, b: Saucer) -> bool: return a.sol.minus(here).length() < b.sol.minus(here).length())
	var i := order.find(target)
	target = order[(i + 1) % order.size()] as Saucer
	pilot_locked = true
	Sfx.ui("select")


func wants_fire() -> bool:
	var joy_fire := Input.get_connected_joypads().size() > 0 and Input.is_joy_button_pressed(0, JOY_BUTTON_X)
	return fire_override or Input.is_key_pressed(KEY_X) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or joy_fire


func is_silent_cool() -> bool:
	return silent_cool_timer > 0.0


## Called every physics frame, after the ship has moved and the system frame has been worked out.
func step(delta: float) -> void:
	if host == null:
		return
	chaff_timer = maxf(0.0, chaff_timer - delta)
	chaff_cd = maxf(0.0, chaff_cd - delta)
	scb_cd = maxf(0.0, scb_cd - delta)
	heatsink_cd = maxf(0.0, heatsink_cd - delta)
	silent_cool_timer = maxf(0.0, silent_cool_timer - delta)
	if silent_cool_timer > 0.0:
		heat = 0.0
		overheated = false
	var live := _active()
	if live:
		_here.add(ship.linear_velocity * delta)
	var here := _ship_sol()
	var to_world := _to_world()
	_since_hit += delta
	if not live:
		if ship != null:
			ship.assist_dir = Vector3.ZERO
		_stow(delta)
		_hud.visible = false
		for s in hostiles:
			s.visible = false
		return
	_hud.visible = true
	var vel_sol := _ship_vel_sol()
	for i in range(hostiles.size() - 1, -1, -1):
		var s := hostiles[i]
		s.visible = true
		s.chaff_spread_mult = 8.0 if chaff_timer > 0.0 else 1.0
		s.step(delta, here, vel_sol)
		s.place(to_world, here, ship.global_position)
		if s.sol.minus(here).length() > FAR_DESPAWN_M:
			_remove_hostile(s)
	if target == null or not is_instance_valid(target) or not hostiles.has(target):
		target = _nearest()
		missile_lock = 0.0
	_step_bolts(delta, here, to_world)
	_step_player_bolts(delta, here, to_world)
	_step_missiles(delta, here, to_world)
	_step_blasts(delta, here, to_world)
	_step_phasers(delta, here, to_world)
	_step_missile_lock(delta, here, to_world)
	_update_assist(here, to_world)
	_regen_shield(delta)


## Tell the ship where the target is, so it can turn onto it and close in.
func _update_assist(here: Vec3D, to_world: Basis) -> void:
	var tgt := target
	if assist_on and pilot_locked and tgt != null and is_instance_valid(tgt) and tgt.hp > 0.0:
		var rel_world: Vector3 = to_world * tgt.sol.minus(here)
		var dist := rel_world.length()
		if dist < ASSIST_MAX_RANGE_M and dist > 1.0:
			ship.assist_dir = rel_world / dist
			ship.assist_range = dist
			ship.assist_target_vel = tgt.vel
			closing_speed = -(tgt.vel - ship.linear_velocity).dot(ship.assist_dir)
			return
	ship.assist_dir = Vector3.ZERO
	closing_speed = 0.0


func toggle_assist() -> void:
	assist_on = not assist_on
	if host != null:
		host.call("_show_toast", "COMBAT ASSIST %s" % ("ON — NOSE FOLLOWS THE TARGET" if assist_on else "OFF — MANUAL"), 2.0, "")


func _nearest() -> Saucer:
	var best: Saucer = null
	var best_d := INF
	var here := _ship_sol()
	for s in hostiles:
		var d := s.sol.minus(here).length()
		if d < best_d:
			best_d = d
			best = s
	return best


func _stow(delta: float) -> void:
	for t in turrets:
		t.show_beam(false)
		t.stow(delta)
	var cool_k := _wep_cool_k()
	heat = maxf(0.0, heat - COOL_PER_S * cool_k * delta)
	if heat < RECOVER_AT:
		overheated = false


func _wep_cool_k() -> float:
	var st := GameState.ship_stats()
	var dist: Dictionary = st.get("dist", {})
	var wep_rate := float(dist.get("wep_rate", 1.6))
	var heat_eff := float(st.get("heat_eff", 1.0))
	var k := ship.pips.wep_cool_mult(wep_rate, heat_eff) if (ship != null and ship.pips != null) else 1.0
	if GameState.has_method("crew_bonuses"):
		k *= float((GameState.call("crew_bonuses") as Dictionary).get("cool_mult", 1.0))
	return k


func _step_phasers(delta: float, here: Vec3D, to_world: Basis) -> void:
	var trigger := wants_fire() and not overheated
	var any_beam := false
	# Turret i fires hardpoint i's weapon; an empty or unpowered hardpoint leaves its turret idle.
	var weapons: Array = GameState.ship_stats()["weapons"]
	var dps_k := float((GameState.call("crew_bonuses") as Dictionary).get("dps_mult", 1.0)) if GameState.has_method("crew_bonuses") else 1.0
	var heat_rate := 0.0
	for k in _wep_cd.keys():
		_wep_cd[k] = maxf(0.0, float(_wep_cd[k]) - delta)
	var tgt := target
	if wants_fire() and tgt != null:
		pilot_locked = true
	if tgt != null and is_instance_valid(tgt) and tgt.hp > 0.0:
		var rel_world: Vector3 = to_world * tgt.sol.minus(here)
		var dist := rel_world.length()
		var aim := rel_world.normalized()
		for ti in turrets.size():
			var t := turrets[ti]
			var w := ShipLoadout.powered_weapon(weapons, ti)
			var w_kind := String(w.get("kind", ""))
			var w_mount := String(w.get("mount", "gimbal"))
			var proj_spd := float(w.get("proj_speed", 0.0))
			var slot_key := String(w.get("key", ""))
			var on := false
			var aim_dir := aim
			if not w.is_empty() and proj_spd > 0.0 and w_mount != "seeker":
				var lead_rel := rel_world + (tgt.vel - _ship_vel_sol()) * clampf(dist / proj_spd, 0.0, 2.5)
				if lead_rel.length() > 1.0:
					aim_dir = lead_rel.normalized()
			if not w.is_empty() and w_mount != "seeker" and dist <= float(w["range"]) and t.can_aim(aim_dir):
				var err := t.aim_toward(aim_dir, delta)
				on = trigger and err < FIRE_CONE and tgt.hp > 0.0
			else:
				t.stow(delta)
			if on and proj_spd > 0.0:
				t.show_beam(false)
				var rate := maxf(0.2, float(w.get("fire_rate", 4.0)))
				if float(_wep_cd.get(slot_key, 0.0)) <= 0.0 and GameState.consume_ammo(slot_key, 1):
					_wep_cd[slot_key] = 1.0 / rate
					var per_shot := float(w["dps"]) / rate * dps_k
					_spawn_player_bolt(t.muzzle.global_position, aim_dir, proj_spd, per_shot, String(w.get("dmg_type", "kinetic")), float(w["range"]))
					heat_rate += float(w["heat"]) * 0.45
					Sfx.play("cannon", -9.0, randf_range(0.92, 1.12))
			elif on:
				var hit_point := ship.global_position + rel_world - aim * (Saucer.RADIUS_M * 0.8)
				t.show_beam(true, hit_point, delta)
				tgt.damage(float(w["dps"]) * dps_k * delta)
				heat_rate += float(w["heat"])
				any_beam = true
			else:
				t.show_beam(false)
	elif asteroid_field != null and not asteroid_field.asteroids.is_empty():
		var ship_sol: Vec3D = host.get("_ship_sol")
		var sol_to_w: Basis = host.get("_sol_to_world")
		var forward_w := -ship.global_transform.basis.z
		var m_tgt := asteroid_field.get_mining_target(ship_sol, sol_to_w, forward_w, weapon_reach(weapons))
		if not m_tgt.is_empty():
			var rel_world: Vector3 = m_tgt["rel_w"]
			var dist := rel_world.length()
			var aim := rel_world / maxf(dist, 0.001)
			var rock: Dictionary = m_tgt["rock"]
			var rock_idx: int = int(m_tgt["idx"])
			var rock_r := float(rock["radius"])
			for ti in turrets.size():
				var t := turrets[ti]
				var w := ShipLoadout.powered_weapon(weapons, ti)
				var on := false
				if not w.is_empty() and t.can_aim(aim):
					var err := t.aim_toward(aim, delta)
					on = trigger and err < FIRE_CONE * 1.4 and rock_idx < asteroid_field.asteroids.size()
				else:
					t.stow(delta)
				if on:
					var hit_point := ship.global_position + rel_world - aim * (rock_r * 0.85)
					t.show_beam(true, hit_point, delta)
					asteroid_field.damage_rock(rock_idx, float(w["dps"]) * delta)
					heat_rate += float(w["heat"])
					any_beam = true
				else:
					t.show_beam(false)
		else:
			for t in turrets:
				t.show_beam(false)
				t.stow(delta)
	else:
		for t in turrets:
			t.show_beam(false)
			t.stow(delta)
	if any_beam or heat_rate > 0.0:
		# Two stock phasers firing heat the ship at HEAT_PER_S, as before modules.
		if silent_cool_timer <= 0.0:
			heat = minf(OVERHEAT, heat + HEAT_PER_S * delta * heat_rate / (2.0 * HEAT_PER_S))
		if heat >= OVERHEAT:
			overheated = true
			host.call("_show_toast", "PHASERS OVERHEATED — COOLING", 2.5, "warn")
		if any_beam and not _was_firing:
			Sfx.play("laser_2", -9.0, 0.55)
	else:
		heat = maxf(0.0, heat - COOL_PER_S * _wep_cool_k() * delta)
		if heat < RECOVER_AT:
			overheated = false
	_was_firing = any_beam


## Longest reach of any powered weapon (for lock and mining range), or the stock phaser's.
static func weapon_reach(weapons: Array) -> float:
	var r := 0.0
	for w: Dictionary in weapons:
		if bool(w.get("powered", false)):
			r = maxf(r, float(w["range"]))
	return r if r > 0.0 else PHASER_RANGE_M


func _on_hostile_fire(from: Vec3D, dir: Vector3, who: Saucer) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _bolt_mesh
	node.material_override = _bolt_mat
	add_child(node)
	_bolts.append({"node": node, "sol": Vec3D.new(from.x, from.y, from.z), "vel": dir * Saucer.BOLT_SPEED, "life": BOLT_LIFE_S})
	var d := who.sol.minus(_ship_sol()).length()
	Sfx.play("laser_0", clampf(-7.0 - d / 350.0, -30.0, -7.0), randf_range(1.25, 1.55))


func _step_bolts(delta: float, here: Vec3D, to_world: Basis) -> void:
	for i in range(_bolts.size() - 1, -1, -1):
		var b := _bolts[i]
		var sol := b["sol"] as Vec3D
		var v := b["vel"] as Vector3
		var prev_rel := sol.minus(here)
		sol.add(v * delta)
		b["life"] = float(b["life"]) - delta
		var rel := sol.minus(here)
		var node := b["node"] as MeshInstance3D
		var hit := _segment_point_dist(prev_rel, rel) < SHIP_HIT_R
		if hit:
			_hit_ship()
		if hit or float(b["life"]) <= 0.0:
			node.queue_free()
			_bolts.remove_at(i)
			continue
		var w := ship.global_position + to_world * rel
		var dir_w := to_world * v.normalized()
		node.position = w
		node.basis = Basis.looking_at(dir_w, Vector3.UP if absf(dir_w.y) < 0.97 else Vector3.RIGHT)


## Closest approach to the origin of a segment from a to b.
static func _segment_point_dist(a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return a.length()
	var t := clampf(-a.dot(ab) / l2, 0.0, 1.0)
	return (a + ab * t).length()


func _hit_ship() -> void:
	_since_hit = 0.0
	var dmg := BOLT_DAMAGE
	if GameState.shield_hp > 0 and ship != null and ship.pips != null:
		dmg = maxi(1, roundi(float(BOLT_DAMAGE) * ship.pips.shield_damage_mult()))
	GameState.apply_hull_damage(dmg)
	HeroShipBuilder.sync_from_game_state(ship.ship_refs)
	Sfx.play("impact", -4.0, randf_range(1.0, 1.25))
	host.call("_show_toast", "HIT — SHIELDS %d  HULL %d" % [GameState.shield_hp, GameState.hull_hp], 1.2, "")


func _regen_shield(delta: float) -> void:
	if _since_hit < SHIELD_REGEN_DELAY or GameState.shield_hp >= GameState.shield_max:
		return
	var st := GameState.ship_stats()
	var dist: Dictionary = st.get("dist", {})
	var sys_rate := float(dist.get("sys_rate", 1.2))
	var pip_k := ship.pips.shield_regen_mult(sys_rate) if (ship != null and ship.pips != null) else 1.0
	var crew_k := float((GameState.call("crew_bonuses") as Dictionary).get("shield_regen_mult", 1.0)) if GameState.has_method("crew_bonuses") else 1.0
	_shield_accum += float(st.get("shield_regen", SHIELD_REGEN_PER_S)) * pip_k * crew_k * delta
	if _shield_accum >= 1.0:
		var n := int(_shield_accum)
		_shield_accum -= n
		GameState.shield_hp = mini(GameState.shield_max, GameState.shield_hp + n)
		HeroShipBuilder.sync_from_game_state(ship.ship_refs)


var _shield_accum := 0.0


func _remove_hostile(s: Saucer) -> void:
	hostiles.erase(s)
	if target == s:
		target = null
		pilot_locked = false
	s.queue_free()


func _on_destroyed(s: Saucer) -> void:
	kills_this_session += 1
	GameState.kills += 1
	GameState.credits += s.bounty
	_spawn_blast(s.sol, Saucer.RADIUS_M * 3.2)
	var d := s.sol.minus(_ship_sol()).length()
	Sfx.play("impact", clampf(-3.0 - d / 600.0, -24.0, -3.0), 0.55)
	host.call("_show_toast", "%s DESTROYED — BOUNTY %d CR" % [s.label, s.bounty], 3.0)
	hostile_destroyed.emit(s)
	_remove_hostile(s)


func _spawn_blast(at: Vec3D, radius: float) -> void:
	var node := Node3D.new()
	add_child(node)
	var glow := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 16
	sph.rings = 8
	glow.mesh = sph
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.6, 0.2, 0.9)
	glow.material_override = m
	node.add_child(glow)
	var core := MeshInstance3D.new()
	core.mesh = sph
	var m2 := m.duplicate() as StandardMaterial3D
	m2.albedo_color = Color(1.0, 0.95, 0.8, 1.0)
	core.material_override = m2
	node.add_child(core)
	_blasts.append({"node": node, "sol": Vec3D.new(at.x, at.y, at.z), "age": 0.0, "life": 1.1, "radius": radius,
		"glow": m, "core": m2, "glow_node": glow, "core_node": core})


func _step_blasts(delta: float, here: Vec3D, to_world: Basis) -> void:
	for i in range(_blasts.size() - 1, -1, -1):
		var e := _blasts[i]
		e["age"] = float(e["age"]) + delta
		var k := clampf(float(e["age"]) / float(e["life"]), 0.0, 1.0)
		var node := e["node"] as Node3D
		if k >= 1.0:
			node.queue_free()
			_blasts.remove_at(i)
			continue
		node.position = ship.global_position + to_world * (e["sol"] as Vec3D).minus(here)
		var r := float(e["radius"])
		(e["glow_node"] as Node3D).scale = Vector3.ONE * r * (0.25 + 0.75 * sqrt(k))
		(e["core_node"] as Node3D).scale = Vector3.ONE * r * 0.45 * (1.0 - k)
		(e["glow"] as StandardMaterial3D).albedo_color.a = 0.9 * (1.0 - k)


## Where a world-space point lands on screen, or null if it is behind the camera.
func screen_point(world: Vector3) -> Variant:
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(world):
		return null
	return cam.unproject_position(world)


## Screen point for kinetic lead indicator when a projectile weapon is fitted and target is locked.
func lead_screen_point() -> Variant:
	if target == null or not is_instance_valid(target) or ship == null:
		return null
	var proj_spd := 0.0
	for w: Dictionary in GameState.ship_stats()["weapons"]:
		if bool(w.get("powered", false)) and String(w.get("mount", "")) != "seeker" and float(w.get("proj_speed", 0.0)) > 0.0:
			proj_spd = float(w["proj_speed"])
			break
	if proj_spd <= 0.0:
		return null
	var rel_world := target.global_position - ship.global_position
	var dist := rel_world.length()
	var lead_pos := target.global_position + (target.vel - _ship_vel_sol()) * clampf(dist / proj_spd, 0.0, 2.5)
	return screen_point(lead_pos)


func has_seeker_fitted() -> bool:
	for w: Dictionary in GameState.ship_stats()["weapons"]:
		if bool(w.get("powered", false)) and String(w.get("mount", "")) == "seeker":
			return true
	return false


func seeker_ammo_left() -> int:
	var sum := 0
	for w: Dictionary in GameState.ship_stats()["weapons"]:
		if bool(w.get("powered", false)) and String(w.get("mount", "")) == "seeker":
			sum += GameState.ammo_for_slot(String(w["key"]))
	return sum


func _step_missile_lock(delta: float, here: Vec3D, to_world: Basis) -> void:
	if target == null or not is_instance_valid(target) or not has_seeker_fitted():
		missile_lock = 0.0
		return
	var rel := to_world * target.sol.minus(here)
	var dist := rel.length()
	var fwd := -ship.global_transform.basis.z
	if dist > 2800.0 or dist < 1.0 or fwd.dot(rel / dist) < 0.55:
		missile_lock = maxf(0.0, missile_lock - delta * 1.4)
		return
	missile_lock = minf(1.0, missile_lock + delta * 1.2)


func trigger_missile_fire() -> bool:
	if not _active() or target == null or not is_instance_valid(target):
		return false
	var weapons: Array = GameState.ship_stats()["weapons"]
	var seeker_w := {}
	for w: Dictionary in weapons:
		if bool(w.get("powered", false)) and String(w.get("mount", "")) == "seeker":
			seeker_w = w
			break
	if seeker_w.is_empty():
		host.call("_show_toast", "NO SEEKER MISSILE RACK FITTED", 2.0, "warn")
		return false
	if missile_lock < 1.0 and not fire_missile_override:
		host.call("_show_toast", "ACQUIRING MISSILE LOCK (%d%%)" % roundi(missile_lock * 100.0), 1.5, "")
		return false
	var slot_key := String(seeker_w["key"])
	if not GameState.consume_ammo(slot_key, 1):
		host.call("_show_toast", "SEEKER MISSILES DEPLETED — REARM AT STATION", 2.5, "warn")
		return false
	var dps_k := float((GameState.call("crew_bonuses") as Dictionary).get("dps_mult", 1.0)) if GameState.has_method("crew_bonuses") else 1.0
	var dmg := float(seeker_w["dps"]) * dps_k
	var spd := maxf(500.0, float(seeker_w.get("proj_speed", 720.0)))
	var node := MeshInstance3D.new()
	node.mesh = _missile_mesh
	node.material_override = _missile_mat
	add_child(node)
	var fwd := -ship.global_transform.basis.z
	var start_sol := _ship_sol().plus(fwd * 18.0)
	_missiles.append({
		"node": node, "sol": start_sol, "vel": fwd * spd + _ship_vel_sol(),
		"speed": spd, "dmg": dmg, "target": target, "life": 6.5,
	})
	Sfx.play("missile", -4.0, 1.0)
	host.call("_show_toast", "FOX TWO — SEEKER MISSILE AWAY (%d LEFT)" % GameState.ammo_for_slot(slot_key), 2.0, "chime")
	return true


func _spawn_player_bolt(muzzle_world: Vector3, dir: Vector3, spd: float, dmg: float, dmg_type: String, max_range: float) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _pbolt_mesh
	node.material_override = _pbolt_mat
	add_child(node)
	var start_sol := _ship_sol().plus(muzzle_world - ship.global_position)
	_player_bolts.append({
		"node": node, "sol": start_sol, "vel": dir * spd + _ship_vel_sol(),
		"dmg": dmg, "dmg_type": dmg_type, "life": clampf(max_range / maxf(spd, 100.0), 0.5, 3.0),
	})


func _step_player_bolts(delta: float, here: Vec3D, to_world: Basis) -> void:
	for i in range(_player_bolts.size() - 1, -1, -1):
		var b := _player_bolts[i]
		var sol := b["sol"] as Vec3D
		var v := b["vel"] as Vector3
		sol.add(v * delta)
		b["life"] = float(b["life"]) - delta
		var hit_s: Saucer = null
		for s in hostiles:
			if is_instance_valid(s) and s.hp > 0.0 and s.sol.minus(sol).length() <= s.hit_radius + 8.0:
				hit_s = s
				break
		var node := b["node"] as MeshInstance3D
		if hit_s != null:
			hit_s.damage_typed(float(b["dmg"]), String(b["dmg_type"]))
			node.queue_free()
			_player_bolts.remove_at(i)
			continue
		if float(b["life"]) <= 0.0:
			node.queue_free()
			_player_bolts.remove_at(i)
			continue
		var rel := sol.minus(here)
		node.position = ship.global_position + to_world * rel
		var dir_w := to_world * v.normalized()
		node.basis = Basis.looking_at(dir_w, Vector3.UP if absf(dir_w.y) < 0.97 else Vector3.RIGHT)


func _step_missiles(delta: float, here: Vec3D, to_world: Basis) -> void:
	for i in range(_missiles.size() - 1, -1, -1):
		var m := _missiles[i]
		var sol := m["sol"] as Vec3D
		var tgt := m["target"] as Saucer
		var spd := float(m["speed"])
		var v := m["vel"] as Vector3
		if tgt != null and is_instance_valid(tgt) and tgt.hp > 0.0:
			var want := tgt.sol.minus(sol).normalized() * spd
			v = v.lerp(want, clampf(delta * 6.5, 0.0, 1.0)).normalized() * spd
		sol.add(v * delta)
		m["vel"] = v
		m["life"] = float(m["life"]) - delta
		var hit_s: Saucer = null
		for s in hostiles:
			if is_instance_valid(s) and s.hp > 0.0 and s.sol.minus(sol).length() <= s.hit_radius + 14.0:
				hit_s = s
				break
		var node := m["node"] as MeshInstance3D
		if hit_s != null:
			hit_s.damage_typed(float(m["dmg"]), "explosive")
			_spawn_blast(sol, 26.0)
			Sfx.play("impact", -4.0, 0.8)
			node.queue_free()
			_missiles.remove_at(i)
			continue
		if float(m["life"]) <= 0.0:
			node.queue_free()
			_missiles.remove_at(i)
			continue
		node.position = ship.global_position + to_world * sol.minus(here)
		var dir_w := to_world * v.normalized()
		node.basis = Basis.looking_at(dir_w, Vector3.UP if absf(dir_w.y) < 0.97 else Vector3.RIGHT)


func _find_utility(kind: String) -> Dictionary:
	for u: Dictionary in GameState.ship_stats().get("utilities", []):
		if String(u.get("kind", "")) == kind and bool(u.get("powered", false)):
			return u
	return {}


func trigger_chaff() -> bool:
	var u := _find_utility("chaff")
	if u.is_empty():
		host.call("_show_toast", "NO CHAFF LAUNCHER FITTED", 2.0, "warn")
		return false
	if chaff_cd > 0.0:
		host.call("_show_toast", "CHAFF RELOADING (%.0fS)" % chaff_cd, 1.5, "")
		return false
	var key := String(u["key"])
	if not GameState.consume_ammo(key, 1):
		host.call("_show_toast", "CHAFF EMPTY — REARM AT STATION", 2.5, "warn")
		return false
	var st: Dictionary = u["stats"]
	chaff_timer = float(st.get("duration_s", 6.0))
	chaff_cd = float(st.get("cooldown_s", 10.0))
	Sfx.play("chaff", -5.0, 1.0)
	host.call("_show_toast", "CHAFF DEPLOYED (%d LEFT)" % GameState.ammo_for_slot(key), 2.5, "chime")
	return true


func trigger_shield_cell() -> bool:
	var u := _find_utility("scb")
	if u.is_empty():
		host.call("_show_toast", "NO SHIELD CELL BANK FITTED", 2.0, "warn")
		return false
	if scb_cd > 0.0:
		host.call("_show_toast", "SHIELD CELL COOLING (%.0fS)" % scb_cd, 1.5, "")
		return false
	var key := String(u["key"])
	if not GameState.consume_ammo(key, 1):
		host.call("_show_toast", "SHIELD CELLS EMPTY — REARM AT STATION", 2.5, "warn")
		return false
	var st: Dictionary = u["stats"]
	var gain := maxi(10, roundi(float(GameState.shield_max) * float(st.get("restore_pct", 0.4))))
	GameState.shield_hp = mini(GameState.shield_max, GameState.shield_hp + gain)
	scb_cd = float(st.get("cooldown_s", 12.0))
	Sfx.play("chime", -4.0, 1.0)
	host.call("_show_toast", "SHIELD CELL BANK: +%d SHIELDS (%d LEFT)" % [gain, GameState.ammo_for_slot(key)], 2.5, "chime")
	return true


func trigger_heatsink() -> bool:
	var u := _find_utility("heatsink")
	if u.is_empty():
		host.call("_show_toast", "NO HEAT SINK LAUNCHER FITTED", 2.0, "warn")
		return false
	if heatsink_cd > 0.0:
		host.call("_show_toast", "HEAT SINK CYCLING (%.0fS)" % heatsink_cd, 1.5, "")
		return false
	var key := String(u["key"])
	if not GameState.consume_ammo(key, 1):
		host.call("_show_toast", "HEAT SINKS EMPTY — REARM AT STATION", 2.5, "warn")
		return false
	var st: Dictionary = u["stats"]
	heat = 0.0
	overheated = false
	silent_cool_timer = float(st.get("cool_s", 8.0))
	heatsink_cd = float(st.get("cooldown_s", 10.0))
	Sfx.play("release", -5.0, 1.1)
	host.call("_show_toast", "HEAT SINK EJECTED — THERMAL SIGNATURE ZERO (%d LEFT)" % GameState.ammo_for_slot(key), 2.5, "chime")
	return true
