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
