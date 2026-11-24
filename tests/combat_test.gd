extends SceneTree

## The saucer's brain, the phaser gimbal, and a fight in the flight scene: the saucer closes in, circles, strafes and
## fires bolts that are aimed; the phasers slew, stay inside their arc, kill it, and pay the bounty; bolts hurt the ship.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/combat_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await _brain()
	await _turret()
	await _fight()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _brain() -> void:
	var s := Saucer.new()
	root.add_child(s)
	s.seed_rng(7)
	s.sol = Vec3D.new(3000.0, 200.0, 0.0)
	var target := Vec3D.new()
	var shots: Array[Dictionary] = []
	s.fire.connect(func(from: Vec3D, dir: Vector3) -> void: shots.append({"from": from, "dir": dir}))
	var near_t := -1.0
	var dists: Array[float] = []
	var states := {}
	var t := 0.0
	while t < 45.0:
		s.step(1.0 / 60.0, target, Vector3.ZERO)
		t += 1.0 / 60.0
		var d := s.sol.minus(target).length()
		states[String(s.state)] = true
		if near_t < 0.0 and d < 800.0:
			near_t = t
		if t > 20.0:
			dists.append(d)
	_check("closes in", near_t > 0.0 and near_t < 15.0, "%.1f s" % near_t)
	dists.sort()
	var median := dists[dists.size() / 2]
	_check("then stays in the fight", median > 120.0 and median < 900.0, "median %.0f m" % median)
	_check("circles, strafes and breaks", states.has("circle") and states.has("strafe") and states.has("break"), str(states.keys()))
	_check("fires bolts", shots.size() >= 3, str(shots.size()))
	var good := 0
	for sh: Dictionary in shots:
		var want := target.minus(sh["from"] as Vec3D).normalized()
		if (sh["dir"] as Vector3).angle_to(want) < 0.09:
			good += 1
	_check("and they are aimed at the target", shots.size() > 0 and good >= shots.size() * 0.9, "%d of %d" % [good, shots.size()])
	s.damage(Saucer.MAX_HP * 0.8)
	_check("runs when nearly dead", s.state == &"flee")
	var d0 := s.sol.minus(target).length()
	for i in 240:
		s.step(1.0 / 60.0, target, Vector3.ZERO)
	_check("and gets away", s.sol.minus(target).length() > d0 + 500.0)
	var died := [false]
	s.destroyed.connect(func() -> void: died[0] = true)
	s.damage(1000.0)
	_check("dies at zero", died[0] and s.hp == 0.0)
	s.queue_free()


func _turret() -> void:
	var t := PhaserTurret.new()
	root.add_child(t)
	await physics_frame
	await physics_frame
	_check("aims dead ahead", t.can_aim(Vector3(0, 0, -1)))
	_check("aims 60 degrees off", t.can_aim(Vector3(sin(1.05), 0, -cos(1.05))))
	_check("cannot aim behind", not t.can_aim(Vector3(0, 0, 1)))
	var want := Vector3(0.5, 0.3, -1.0).normalized()
	var err := 9.0
	for i in 60:
		err = t.aim_toward(want, 1.0 / 60.0)
	_check("slews onto a target within a second", err < 0.02, "%.3f rad" % err)
	_check("the barrel points at it", t.barrel_dir().angle_to(want) < 0.02)
	for i in 120:
		err = t.aim_toward(Vector3(0, 0, 1), 1.0 / 60.0)
	_check("held inside its arc when asked for behind", t.barrel_dir().angle_to(Vector3(0, 0, -1)) <= PhaserTurret.ARC_RAD + 0.01)
	t.show_beam(true, Vector3(0, 0, -500))
	_check("beam draws", (t.get_node("Beam") as Node3D).visible)
	t.show_beam(false)
	_check("and hides", not (t.get_node("Beam") as Node3D).visible)
	t.queue_free()


func _fight() -> void:
	var gs = root.get_node("GameState")
	var pg := (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	await _wait(30)
	var cm = pg.combat  # untyped: this script is compiled before the autoloads exist
	_check("the ship wears two phasers", cm.turrets.size() == 2 and pg.ship.get_node_or_null("PhaserPort") != null)
	var credits0: int = gs.credits
	var kills0: int = gs.kills
	var s = cm.spawn_saucer(Vector3(0.0, 0.0, -1500.0), 11)
	_check("a saucer appears ahead", pg.ship.global_position.distance_to(s.global_position) > 1400.0 and pg.ship.global_position.distance_to(s.global_position) < 1600.0)
	var screen: Variant = cm.screen_point(s.global_position)
	_check("it is the locked target", cm.target == s)
	cm.fire_override = true
	var f := 0
	while is_instance_valid(s) and cm.hostiles.has(s) and f < 60 * 25:
		await physics_frame
		f += 1
	cm.fire_override = false
	_check("phasers kill it", cm.hostiles.is_empty() and gs.kills == kills0 + 1, "%.1f s" % (f / 60.0))
	_check("and pay the bounty", gs.credits == credits0 + 120, "%d -> %d" % [credits0, gs.credits])
	_check("without overheating the whole time", cm.heat < cm.OVERHEAT)
	await _wait(150)
	_check("the blast is gone", cm._blasts.is_empty())

	# An arrival patrol the pilot has not chosen must not steer the ship
	var s_idle = cm.spawn_saucer(Vector3(900.0, 0.0, -300.0), 4)
	s_idle.state = &"idle"
	s_idle.vel = Vector3.ZERO
	pg.ship.linear_velocity = Vector3.ZERO
	var fwd_idle: Vector3 = -pg.ship.global_transform.basis.z
	cm.assist_on = true
	cm.pilot_locked = false
	await _wait(120)
	_check("an unlocked hostile does not steer the ship", pg.ship.assist_dir == Vector3.ZERO and (-pg.ship.global_transform.basis.z).angle_to(fwd_idle) < 0.02)
	cm.clear()

	# Combat assist: a still saucer well off to the side. Without assist the nose stays put. With it the ship turns
	# onto it, closes to the standoff range and holds there.
	var s3 = cm.spawn_saucer(Vector3(900.0, 120.0, -300.0), 2)
	s3.state = &"idle"
	s3.vel = Vector3.ZERO
	s3.hp = 100000.0
	cm.target = s3
	cm.pilot_locked = true
	pg.ship.linear_velocity = Vector3.ZERO
	var fwd0: Vector3 = -pg.ship.global_transform.basis.z
	cm.assist_on = false
	await _wait(180)
	_check("without assist the nose does not move", (-pg.ship.global_transform.basis.z).angle_to(fwd0) < 0.02)
	cm.assist_on = true
	await _wait(60 * 6)
	var to_t: Vector3 = (s3.global_position - pg.ship.global_position).normalized()
	var off: float = (-pg.ship.global_transform.basis.z).angle_to(to_t)
	_check("with assist the nose finds the target", off < 0.06, "%.1f deg" % rad_to_deg(off))
	await _wait(60 * 16)
	var range_now: float = s3.global_position.distance_to(pg.ship.global_position)
	_check("and the ship closes to the standoff range", range_now > 240.0 and range_now < 420.0, "%.0f m" % range_now)
	_check("holds it, not flying through", pg.ship.linear_velocity.length() < 60.0, "%.0f m/s" % pg.ship.linear_velocity.length())
	# the pilot's stick wins: hold a key and the assist stops dragging the nose back
	cm.toggle_assist()
	_check("G turns assist off", not cm.assist_on)
	await _wait(2)
	_check("and the ship is told so", pg.ship.assist_dir == Vector3.ZERO)
	cm.toggle_assist()
	cm.clear()
	_check("clear drops assist", pg.ship.assist_dir == Vector3.ZERO)

	# A live saucer, and the pilot only holds the trigger: assist keeps the nose on it, so the phasers get their shots
	cm.clear()
	pg.ship.linear_velocity = Vector3.ZERO
	var live = cm.spawn_saucer(Vector3(500.0, 80.0, -2200.0), 9)
	cm.assist_on = true
	cm.fire_override = true
	f = 0
	while cm.hostiles.size() > 0 and f < 60 * 60:
		await physics_frame
		f += 1
	cm.fire_override = false
	_check("assist and the trigger alone kill a live saucer", cm.hostiles.is_empty(), "%.1f s" % (f / 60.0))
	await _wait(60)

	# Bolts hurt
	var gs_total: int = gs.shield_hp + gs.hull_hp
	var s2 = cm.spawn_saucer(Vector3(0.0, 0.0, -1000.0), 5)
	f = 0
	while gs.shield_hp + gs.hull_hp >= gs_total and f < 60 * 40:
		await physics_frame
		f += 1
	_check("its bolts hit the ship", gs.shield_hp + gs.hull_hp < gs_total, "%.1f s" % (f / 60.0))
	cm.clear()
	_check("clear removes everything", cm.hostiles.is_empty() and cm._bolts.is_empty())
	pg.queue_free()
	await _wait(5)


func _wait(n: int) -> void:
	for i in n:
		await physics_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
