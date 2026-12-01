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
var kills_this_session := 0
var assist_on := true                  # combat assist: nose follows the target, ship closes to standoff range
var pilot_locked := false              # the pilot chose this target (R, or by firing), so assist may fly the nose to it
var closing_speed := 0.0               # m/s toward the target, for the HUD

var _here := Vec3D.new()               # where the ship is in the render frame, summed from its own motion
var _bolts: Array[Dictionary] = []
var _blasts: Array[Dictionary] = []
var _since_hit := 99.0
var _bolt_mesh: BoxMesh
var _bolt_mat: StandardMaterial3D
var _was_firing := false
var _hud: CombatHud = null


func setup(host_node, hero: HeroShip) -> void:
	host = host_node
	ship = hero
	name = "CombatManager"
	# Mounts come from the ship's block blueprint; the fixed list is the fallback.
	var mounts: Array = hero.weapon_mounts() if hero.has_method("weapon_mounts") else []
	if mounts.is_empty():
		mounts = MOUNTS
	for m: Dictionary in mounts:
		var t := PhaserTurret.new()
		t.name = String(m["name"])
		t.position = m["pos"]
		t.rotation.y = deg_to_rad(float(m["yaw_deg"]))
		ship.add_child(t)
		turrets.append(t)
	_bolt_mesh = BoxMesh.new()
	_bolt_mesh.size = Vector3(0.9, 0.9, 20.0)
	_bolt_mat = StandardMaterial3D.new()
	_bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt_mat.albedo_color = Color(1.0, 0.18, 0.28)
	_bolt_mat.emission_enabled = true
	_bolt_mat.emission = Color(1.0, 0.1, 0.2)
	_hud = CombatHud.new()
	_hud.manager = self
	add_child(_hud)
	Sfx.warm(["laser_0", "laser_2", "impact", "warn"])


## True while the pilot can fight: in the flight scene and not on the pad.
func _active() -> bool:
	return host != null and ship != null and not ship.docked and int(host.get("_zone_kind")) == int(host.Zone.FLIGHT)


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
	for e in _blasts:
		(e["node"] as Node).queue_free()
	_blasts.clear()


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
	return fire_override or Input.is_key_pressed(KEY_X) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


## Called every physics frame, after the ship has moved and the system frame has been worked out.
func step(delta: float) -> void:
	if host == null:
		return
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
		s.step(delta, here, vel_sol)
		s.place(to_world, here, ship.global_position)
		if s.sol.minus(here).length() > FAR_DESPAWN_M:
			_remove_hostile(s)
	if target == null or not is_instance_valid(target) or not hostiles.has(target):
		target = _nearest()
	_step_bolts(delta, here, to_world)
	_step_blasts(delta, here, to_world)
	_step_phasers(delta, here, to_world)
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
	heat = maxf(0.0, heat - COOL_PER_S * delta)
	if heat < RECOVER_AT:
		overheated = false


func _step_phasers(delta: float, here: Vec3D, to_world: Basis) -> void:
	var trigger := wants_fire() and not overheated
	var any_beam := false
	# Turret i fires hardpoint i's weapon; an empty or unpowered hardpoint leaves its turret idle.
	var weapons: Array = GameState.ship_stats()["weapons"]
	var heat_rate := 0.0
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
			var on := false
			if not w.is_empty() and dist <= float(w["range"]) and t.can_aim(aim):
				var err := t.aim_toward(aim, delta)
				on = trigger and err < FIRE_CONE and tgt.hp > 0.0
			else:
				t.stow(delta)
			if on:
				var hit_point := ship.global_position + rel_world - aim * (Saucer.RADIUS_M * 0.8)
				t.show_beam(true, hit_point, delta)
				tgt.damage(float(w["dps"]) * delta)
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
	if any_beam:
		# Two stock phasers firing heat the ship at HEAT_PER_S, as before modules.
		heat = minf(OVERHEAT, heat + HEAT_PER_S * delta * heat_rate / (2.0 * HEAT_PER_S))
		if heat >= OVERHEAT:
			overheated = true
			host.call("_show_toast", "PHASERS OVERHEATED — COOLING", 2.5, "warn")
		if not _was_firing:
			Sfx.play("laser_2", -9.0, 0.55)
	else:
		heat = maxf(0.0, heat - COOL_PER_S * delta)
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
	GameState.apply_hull_damage(BOLT_DAMAGE)
	HeroShipBuilder.sync_from_game_state(ship.ship_refs)
	Sfx.play("impact", -4.0, randf_range(1.0, 1.25))
	host.call("_show_toast", "HIT — SHIELDS %d  HULL %d" % [GameState.shield_hp, GameState.hull_hp], 1.2, "")


func _regen_shield(delta: float) -> void:
	if _since_hit < SHIELD_REGEN_DELAY or GameState.shield_hp >= GameState.shield_max:
		return
	_shield_accum += float(GameState.ship_stats().get("shield_regen", SHIELD_REGEN_PER_S)) * delta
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
