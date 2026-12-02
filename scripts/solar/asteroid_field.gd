class_name AsteroidField
extends Node3D

## Manages navigable Resource Gathering Zones (Saturn's Rings, Asteroid Belts, Core Pockets):
## - Tracks zone positions in 64-bit Vec3D system coordinates
## - Streams a low-poly MultiMesh backdrop + interactive mineable mineral-veined asteroids when near a zone
## - Integrates with CombatManager phasers for fracturing rocks into collectible resource chunks
## - Magnetically scoops chunks into GameState's unified cargo hold (boosted by Fuel Scoop upgrade)

const BACKDROP_COUNT := 150
const MINEABLE_COUNT := 20
const ENTER_MULT := 1.85
const EXIT_MULT := 2.35
const SHIP_BOUNCE_R := 22.0
const CHUNK_LIFE_S := 95.0
const CHUNK_COLLECT_M := 42.0
const SCOOP_BASE_M := 190.0
const SCOOP_UPGRADED_M := 390.0
const PATROL_DELAY_S := 4.5

var host = null
var ship: HeroShip = null
var combat: CombatManager = null

## Current system's zones. Each entry has all ResourceZones keys plus runtime: pos (Vec3D), rel (Vector3), dist (float).
var zones: Array[Dictionary] = []
var active_zone_idx: int = -1

## Active mineable mineral-veined asteroids in the current zone.
var asteroids: Array[Dictionary] = []
var locked_rock_idx: int = -1

## Floating collectible resource chunks (from mined rocks or destroyed hostiles).
var chunks: Array[Dictionary] = []

var _backdrop_mmi: MultiMeshInstance3D = null
var _rock_mesh: ArrayMesh = null
var _vein_mesh: Mesh = null
var _chunk_mesh: Mesh = null
var _patrol_timer: float = -1.0
var _patrol_spawned_zones: Dictionary = {}
var _full_hold_toast_cd: float = 0.0
var _hit_flash_timers: Dictionary = {}
var _zone_root: Node3D = null


func setup(host_node, hero: HeroShip, combat_mgr: CombatManager) -> void:
	host = host_node
	ship = hero
	combat = combat_mgr
	name = "AsteroidField"
	_rock_mesh = _make_rock_mesh(42)
	_vein_mesh = _make_vein_mesh()
	_chunk_mesh = _make_chunk_mesh()
	_zone_root = Node3D.new()
	_zone_root.name = "ActiveZoneBackdrop"
	add_child(_zone_root)
	if combat != null and not combat.hostile_destroyed.is_connected(_on_hostile_destroyed):
		combat.hostile_destroyed.connect(_on_hostile_destroyed)


## Rebuild the zone list whenever the system is built or jumped into.
func rebuild(system_def: Dictionary, solar_bodies: Array[Dictionary]) -> void:
	_clear_active_zone()
	_clear_chunks()
	_patrol_spawned_zones.clear()
	zones.clear()
	var defs := ResourceZones.zones_for_system(system_def)
	for z: Dictionary in defs:
		var entry := z.duplicate(true)
		entry["pos"] = ResourceZones.zone_sol_pos(entry, solar_bodies)
		entry["rel"] = Vector3.ZERO
		entry["dist"] = 1.0e12
		zones.append(entry)


## Update zone distances/vectors in the current render frame. Called from SpacePlayground._locate_ship().
func locate(ship_sol: Vec3D, to_world: Basis) -> void:
	for z: Dictionary in zones:
		var rel_sol := (z["pos"] as Vec3D).minus(ship_sol)
		z["rel"] = to_world * rel_sol
		z["dist"] = rel_sol.length()


## Step streaming, rock rotation, collisions, patrol waves, and magnetic chunk scooping.
func step(delta: float, ship_sol: Vec3D, to_world: Basis, active_flight: bool) -> void:
	if _full_hold_toast_cd > 0.0:
		_full_hold_toast_cd = maxf(0.0, _full_hold_toast_cd - delta)
	if not active_flight:
		visible = false
		return
	visible = true

	# 1. Determine whether we entered or left a resource zone
	_update_active_zone()

	# 2. Update backdrop transform in one shot (no per-rock loop!)
	if active_zone_idx >= 0 and active_zone_idx < zones.size():
		var z := zones[active_zone_idx]
		_zone_root.visible = true
		_zone_root.transform = Transform3D(to_world, ship.global_position + (z["rel"] as Vector3))
		# Optional patrol wave in medium/high risk zones
		if _patrol_timer > 0.0:
			_patrol_timer -= delta
			if _patrol_timer <= 0.0:
				_try_spawn_zone_patrol(z)
	else:
		_zone_root.visible = false

	# 3. Position & spin interactive mineable asteroids + gentle hull bump
	for i in range(asteroids.size() - 1, -1, -1):
		var a := asteroids[i]
		var node := a["node"] as Node3D
		var rel_w: Vector3 = to_world * (a["sol"] as Vec3D).minus(ship_sol)
		node.position = ship.global_position + rel_w
		node.rotate_object_local(a["spin_axis"] as Vector3, float(a["spin_speed"]) * delta)
		# Gentle bounding-sphere push-out so ship doesn't clip through mineable rocks
		var min_d := float(a["radius"]) + SHIP_BOUNCE_R
		var dist := rel_w.length()
		if dist > 0.01 and dist < min_d and ship.autopilot != HeroShip.AutopilotMode.ORBITAL_CRUISE:
			var push_dir := -rel_w / dist
			var speed_into := -ship.linear_velocity.dot(push_dir)
			if speed_into > 0.0:
				ship.linear_velocity += push_dir * (speed_into * 1.35 + 18.0)
				if speed_into > 45.0:
					var dmg := clampi(roundi(speed_into * 0.08), 2, 10)
					GameState.apply_hull_damage(dmg)
					Sfx.play("impact", -4.0, 0.9)
					if host != null:
						host.call("_show_toast", "ASTEROID IMPACT (-%d)" % dmg, 1.8, "warn")

	# 4. Step collectible chunks & magnetic tractor scoop
	_step_chunks(delta, ship_sol, to_world)


func active_zone() -> Dictionary:
	if active_zone_idx >= 0 and active_zone_idx < zones.size():
		return zones[active_zone_idx]
	return {}


## Cycle lock onto the next mineable asteroid (nearest first). Returns true if a rock was locked.
func lock_next_rock(ship_sol: Vec3D) -> bool:
	if asteroids.is_empty():
		locked_rock_idx = -1
		return false
	var indices: Array[int] = []
	for i in asteroids.size():
		indices.append(i)
	indices.sort_custom(func(a: int, b: int) -> bool:
		return (asteroids[a]["sol"] as Vec3D).minus(ship_sol).length() < (asteroids[b]["sol"] as Vec3D).minus(ship_sol).length()
	)
	var pos := indices.find(locked_rock_idx)
	locked_rock_idx = indices[(pos + 1) % indices.size()]
	Sfx.ui("select")
	return true


## Find the best mineable asteroid in range (prefers locked rock, else rock nearest the ship's nose).
func get_mining_target(ship_sol: Vec3D, to_world: Basis, forward_w: Vector3, max_range: float) -> Dictionary:
	if locked_rock_idx >= 0 and locked_rock_idx < asteroids.size():
		var locked := asteroids[locked_rock_idx]
		var rel_w: Vector3 = to_world * (locked["sol"] as Vec3D).minus(ship_sol)
		if rel_w.length() <= max_range + float(locked["radius"]):
			return {"idx": locked_rock_idx, "rock": locked, "rel_w": rel_w}
	var best_idx := -1
	var best_score := -1.0
	var best_rel := Vector3.ZERO
	for i in asteroids.size():
		var a := asteroids[i]
		var rel_w: Vector3 = to_world * (a["sol"] as Vec3D).minus(ship_sol)
		var d := rel_w.length()
		if d > max_range + float(a["radius"]) or d < 1.0:
			continue
		var align := forward_w.dot(rel_w / d)
		if align < 0.72:
			continue
		var score := align * 2.0 - d / max_range
		if score > best_score:
			best_score = score
			best_idx = i
			best_rel = rel_w
	if best_idx >= 0:
		locked_rock_idx = best_idx
		return {"idx": best_idx, "rock": asteroids[best_idx], "rel_w": best_rel}
	return {}


## Apply phaser mining damage to an asteroid; fractures it into collectible chunks at 0 HP.
func damage_rock(idx: int, amount: float) -> void:
	if idx < 0 or idx >= asteroids.size():
		return
	var a := asteroids[idx]
	a["hp"] = maxf(0.0, float(a["hp"]) - amount)
	if float(a["hp"]) <= 0.0:
		_fracture_rock(idx)


## Spawn a collectible resource chunk at `sol_pos` in system coordinates.
func spawn_chunk(sol_pos: Vec3D, item: String, vel_sol: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _chunk_mesh
	var col := ResourceZones.material_color(item)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col.lerp(Color.WHITE, 0.25)
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 2.4
	node.material_override = mat
	node.scale = Vector3.ONE * 5.2
	add_child(node)
	chunks.append({
		"node": node,
		"sol": Vec3D.new(sol_pos.x, sol_pos.y, sol_pos.z),
		"vel": vel_sol,
		"item": item,
		"life": CHUNK_LIFE_S,
		"spin": Vector3(randf_range(-1.8, 1.8), randf_range(-1.8, 1.8), randf_range(-1.8, 1.8)),
	})


func _fracture_rock(idx: int) -> void:
	var a := asteroids[idx]
	var sol := a["sol"] as Vec3D
	var item := String(a["item"])
	var qty := int(a["yield_qty"])
	var r := float(a["radius"])

	# Spawn collectible chunks bursting gently outward
	for k in qty:
		var dir := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)).normalized()
		var offset := dir * randf_range(r * 0.25, r * 0.75)
		spawn_chunk(sol.plus(offset), item, dir * randf_range(12.0, 28.0))

	Sfx.play("impact", -5.0, randf_range(0.72, 0.95))
	if host != null:
		host.call("_show_toast", "ASTEROID FRACTURED — %d %s CHUNKS RELEASED (FLY CLOSE TO SCOOP)" % [qty, item.to_upper()], 3.5, "chime")

	(a["node"] as Node).queue_free()
	asteroids.remove_at(idx)
	if locked_rock_idx == idx:
		locked_rock_idx = -1
	elif locked_rock_idx > idx:
		locked_rock_idx -= 1


func _on_hostile_destroyed(s: Saucer) -> void:
	if host == null:
		return
	# Destroyed hostiles drop 1-2 salvageable resource chunks in the current zone or space
	var ship_sol: Vec3D = host.get("_ship_sol")
	var to_world: Basis = host.get("_sol_to_world")
	if ship_sol == null:
		return
	# Convert saucer's render-frame offset back into system-frame Vec3D
	var rel_w: Vector3 = s.global_position - ship.global_position
	var sol_drop := ship_sol.plus(to_world.inverse() * rel_w)
	var drop_item := "Core Crystals" if randf() < 0.35 else ("Alloys" if randf() < 0.65 else "Silicates")
	var count := 2 if randf() < 0.45 else 1
	for k in count:
		var dir := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)).normalized()
		spawn_chunk(sol_drop.plus(dir * 18.0), drop_item, dir * 16.0)


func _step_chunks(delta: float, ship_sol: Vec3D, to_world: Basis) -> void:
	var scoop_r := SCOOP_UPGRADED_M if GameState.is_upgrade_owned("scoop") else SCOOP_BASE_M
	var inv_world := to_world.inverse()
	for i in range(chunks.size() - 1, -1, -1):
		var c := chunks[i]
		c["life"] = float(c["life"]) - delta
		var sol := c["sol"] as Vec3D
		var vel := c["vel"] as Vector3
		var rel_sol := sol.minus(ship_sol)
		var dist := rel_sol.length()

		# Magnetic tractor pull when within scoop range and cargo space is available
		if dist < scoop_r and dist > 0.1 and GameState.free_cargo() > 0:
			var pull_dir := -rel_sol / dist
			var pull_speed := lerpf(240.0, 95.0, clampf(dist / scoop_r, 0.0, 1.0))
			vel = vel.lerp(pull_dir * pull_speed + inv_world * ship.linear_velocity, clampf(delta * 5.0, 0.0, 1.0))
		else:
			vel *= pow(0.65, delta)

		sol.add(vel * delta)
		c["vel"] = vel

		var node := c["node"] as Node3D
		var rel_w := to_world * sol.minus(ship_sol)
		node.position = ship.global_position + rel_w
		var sp := c["spin"] as Vector3
		node.rotate_x(sp.x * delta)
		node.rotate_y(sp.y * delta)
		node.rotate_z(sp.z * delta)

		# Collect!
		if dist <= CHUNK_COLLECT_M:
			var item := String(c["item"])
			var added := GameState.add_mined_cargo(item, 1)
			if added > 0:
				Sfx.ui("chime")
				if host != null:
					host.call("_show_toast", "+1T %s SCOOPED  (CARGO %d/%dT)" % [item.to_upper(), GameState.total_cargo(), GameState.cargo_cap], 2.5, "")
				node.queue_free()
				chunks.remove_at(i)
				continue
			elif _full_hold_toast_cd <= 0.0:
				_full_hold_toast_cd = 4.0
				if host != null:
					host.call("_show_toast", "CARGO HOLD FULL (%d/%dT) — SELL OR BANK AT STATION" % [GameState.total_cargo(), GameState.cargo_cap], 3.5, "warn")

		if float(c["life"]) <= 0.0 or dist > 18000.0:
			node.queue_free()
			chunks.remove_at(i)


func _update_active_zone() -> void:
	if active_zone_idx >= 0 and active_zone_idx < zones.size():
		var cur := zones[active_zone_idx]
		if float(cur["dist"]) > float(cur["radius_m"]) * EXIT_MULT:
			var old_name := String(cur["short"])
			_clear_active_zone()
			if host != null:
				host.call("_show_toast", "LEFT %s" % old_name, 2.2, "")
		return

	# Check if we entered any zone
	for i in zones.size():
		var z := zones[i]
		if float(z["dist"]) <= float(z["radius_m"]) * ENTER_MULT:
			_enter_zone(i)
			return


func _enter_zone(idx: int) -> void:
	_clear_active_zone()
	active_zone_idx = idx
	var z := zones[idx]
	_spawn_zone_geometry(z)
	var zid := String(z["id"])
	if not _patrol_spawned_zones.has(zid) and float(z.get("hostile_chance", 0.0)) > 0.0:
		_patrol_timer = PATROL_DELAY_S
	if host != null:
		host.call(
			"_show_toast",
			"ENTERED %s (%s) — [R] LOCK ROCK · [X] PHASER MINE" % [String(z["short"]), String(z["primary"]).to_upper()],
			4.5,
			"chime"
		)


func _try_spawn_zone_patrol(z: Dictionary) -> void:
	var zid := String(z["id"])
	if _patrol_spawned_zones.has(zid) or combat == null:
		return
	_patrol_spawned_zones[zid] = true
	var chance := float(z.get("hostile_chance", 0.0))
	if randf() > chance:
		return
	var count := 2 if String(z.get("risk", "LOW")) == "HIGH" else 1
	for k in count:
		var side := -1.0 if k % 2 == 0 else 1.0
		var arch := ShipArchetypes.pick_hostile_for_system(GameState.current_system)
		combat.spawn_saucer(Vector3(side * 650.0, randf_range(-180.0, 220.0), -2200.0 - k * 400.0), 0, arch)
	if host != null:
		host.call("_show_toast", "WARNING: HOSTILE PATROL IN %s!" % String(z["short"]), 4.0, "warn")


func _spawn_zone_geometry(z: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(z.get("seed", 1001))
	var radius := float(z.get("radius_m", 6500.0))
	var kind := String(z.get("kind", "belt_rock"))
	var is_ring := kind.begins_with("ring_")
	var y_scale := 0.18 if is_ring else 0.42

	# 1. Backdrop MultiMesh of 150 low-poly asteroids
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _rock_mesh
	mm.instance_count = BACKDROP_COUNT

	var base_col := ResourceZones.zone_rock_color(kind)
	for i in BACKDROP_COUNT:
		var ang := rng.randf_range(0.0, TAU)
		var dist := sqrt(rng.randf()) * radius
		var y := rng.randf_range(-radius * y_scale, radius * y_scale)
		var pos := Vector3(cos(ang) * dist, y, sin(ang) * dist)
		var b := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
		var sc := rng.randf_range(14.0, 68.0)
		b = b.scaled(Vector3(sc * rng.randf_range(0.7, 1.3), sc * rng.randf_range(0.6, 1.1), sc * rng.randf_range(0.7, 1.3)))
		mm.set_instance_transform(i, Transform3D(b, pos))
		var shade := rng.randf_range(0.72, 1.18)
		mm.set_instance_color(i, Color(base_col.r * shade, base_col.g * shade, base_col.b * shade, 1.0))

	_backdrop_mmi = MultiMeshInstance3D.new()
	_backdrop_mmi.name = "BackdropRocks"
	_backdrop_mmi.multimesh = mm
	var rock_mat := StandardMaterial3D.new()
	rock_mat.vertex_color_use_as_albedo = true
	rock_mat.roughness = 0.88
	rock_mat.metallic = 0.12 if kind == "belt_rock" else 0.05
	_backdrop_mmi.material_override = rock_mat
	_backdrop_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_zone_root.add_child(_backdrop_mmi)

	# 2. Interactive Mineable Mineral-Veined Asteroids
	var zone_pos := z["pos"] as Vec3D
	var primary := String(z.get("primary", "Alloys"))
	var secondary := String(z.get("secondary", "Silicates"))
	for i in MINEABLE_COUNT:
		var ang := TAU * float(i) / float(MINEABLE_COUNT) + rng.randf_range(-0.22, 0.22)
		var dist := rng.randf_range(380.0, radius * 0.58)
		var y := rng.randf_range(-radius * y_scale * 0.45, radius * y_scale * 0.45)
		var item := primary if rng.randf() < 0.75 else secondary
		var r := rng.randf_range(28.0, 46.0)
		var hp := 52.0 if item == "Alloys" else (62.0 if item == "Silicates" else 78.0)
		var yield_qty := rng.randi_range(2, 4)

		var rock_node := _build_mineable_rock_node(r, base_col, ResourceZones.material_color(item))
		add_child(rock_node)
		asteroids.append({
			"node": rock_node,
			"sol": zone_pos.plus(Vector3(cos(ang) * dist, y, sin(ang) * dist)),
			"radius": r,
			"hp": hp,
			"max_hp": hp,
			"item": item,
			"yield_qty": yield_qty,
			"spin_axis": Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized(),
			"spin_speed": rng.randf_range(0.08, 0.28),
		})


func _build_mineable_rock_node(radius: float, rock_col: Color, vein_col: Color) -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = _rock_mesh
	body.scale = Vector3.ONE * radius
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = rock_col.darkened(0.18)
	rmat.roughness = 0.85
	body.material_override = rmat
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(body)

	# Glowing mineral vein crystal clusters poking through the asteroid surface
	var vein := MeshInstance3D.new()
	vein.mesh = _vein_mesh
	vein.scale = Vector3.ONE * (radius * 1.06)
	var vmat := StandardMaterial3D.new()
	vmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	vmat.albedo_color = vein_col.lerp(Color.WHITE, 0.2)
	vmat.emission_enabled = true
	vmat.emission = vein_col
	vmat.emission_energy_multiplier = 2.0
	vein.material_override = vmat
	vein.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(vein)
	return root


func _clear_active_zone() -> void:
	active_zone_idx = -1
	locked_rock_idx = -1
	_patrol_timer = -1.0
	if _backdrop_mmi != null and is_instance_valid(_backdrop_mmi):
		_backdrop_mmi.queue_free()
		_backdrop_mmi = null
	for a in asteroids:
		(a["node"] as Node).queue_free()
	asteroids.clear()


func _clear_chunks() -> void:
	for c in chunks:
		(c["node"] as Node).queue_free()
	chunks.clear()


## Low-poly faceted asteroid mesh (PS2-era chunky icosphere with deterministic vertex displacement).
static func _make_rock_mesh(seed_val: int) -> ArrayMesh:
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 8
	sph.rings = 5
	var mdt := MeshDataTool.new()
	var arr := ArrayMesh.new()
	arr.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sph.get_mesh_arrays())
	mdt.create_from_surface(arr, 0)
	for i in mdt.get_vertex_count():
		var v := mdt.get_vertex(i)
		# Quantize direction so seam vertices displace identically
		var q := Vector3i(roundi(v.x * 100.0), roundi(v.y * 100.0), roundi(v.z * 100.0))
		var h := float(absi(hash("%d|%d|%d|%d" % [seed_val, q.x, q.y, q.z])) % 1000) / 1000.0
		var disp := 0.72 + h * 0.46
		mdt.set_vertex(i, v * disp)
	arr.clear_surfaces()
	mdt.commit_to_surface(arr)
	var st := SurfaceTool.new()
	st.create_from(arr, 0)
	st.generate_normals()
	return st.commit()


## Crossed crystal-vein spikes embedded in mineable asteroids so they read clearly against backdrop rocks.
static func _make_vein_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dirs := [
		Vector3(1, 0.3, 0.2).normalized(),
		Vector3(-0.8, 0.5, -0.3).normalized(),
		Vector3(0.2, -0.9, 0.4).normalized(),
		Vector3(-0.3, -0.2, -0.95).normalized(),
		Vector3(0.4, 0.7, -0.6).normalized(),
	]
	for d: Vector3 in dirs:
		var side := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
		var up := side.cross(d).normalized()
		var tip := d * 1.18
		var base_c := d * 0.55
		var w := 0.16
		var p0 := base_c + side * w
		var p1 := base_c + up * w
		var p2 := base_c - side * w
		var p3 := base_c - up * w
		for tri: Array in [[p0, p1, tip], [p1, p2, tip], [p2, p3, tip], [p3, p0, tip]]:
			st.add_vertex(tri[0])
			st.add_vertex(tri[1])
			st.add_vertex(tri[2])
	st.generate_normals()
	return st.commit()


## Octahedral crystal/ore chunk mesh for collectible drops.
static func _make_chunk_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0, 1.35, 0)
	var bot := Vector3(0, -1.35, 0)
	var ring := [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)]
	for i in 4:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(top)
		st.add_vertex(b)
		st.add_vertex(a)
		st.add_vertex(bot)
	st.generate_normals()
	return st.commit()
