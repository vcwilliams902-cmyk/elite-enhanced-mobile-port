extends SceneTree

## Loading a save made in flight: the ship comes back in its system, where it was, heading as it was, and a save
## made in another system opens there instead of at the station. A jump costs fuel and one market day.
## Run: godot --headless --path . --fixed-fps 60 --script res://tests/flight_restore_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	var gs = root.get_node("GameState")
	gs.fuel_pct = 80
	var basis := Basis.looking_at(Vector3(0, 0, -1), Vector3.UP)
	var at := Vector3(2.0e9, 1.0e8, -3.0e9)
	gs.pending_flight = {"system": "Wolf 359", "far": true, "pos": SaveGame.pack_vec(at),
		"basis": SaveGame.pack_basis(basis), "speed": 50.0, "wp": 0}
	var pg := (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	await _wait(30)
	_check("opens in Wolf 359", String(pg._solar.system["name"]) == "Wolf 359" and gs.current_system == "Wolf 359")
	_check("the flight is used up", gs.pending_flight.is_empty())
	_check("no market day passed by loading", gs.market_day == 0, str(gs.market_day))
	_check("loading cost no fuel", gs.fuel_pct == 80)
	var here := Vector3(pg._ship_sol.x, pg._ship_sol.y, pg._ship_sol.z)
	_check("in open space, not on the pad", not pg.ship.docked and here.distance_to(at) < 5.0e6, str(here))
	_check("still moving the way it faces", pg.ship.linear_velocity.length() > 10.0 and pg.ship.linear_velocity.normalized().dot(-pg.ship.global_transform.basis.z) > 0.99)
	var snap: Dictionary = pg._flight_snapshot()
	_check("a save from here says Wolf 359", String(snap.get("system", "")) == "Wolf 359" and bool(snap.get("far", false)))
	pg.queue_free()
	await _wait(5)
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _wait(n: int) -> void:
	for i in n:
		await physics_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
