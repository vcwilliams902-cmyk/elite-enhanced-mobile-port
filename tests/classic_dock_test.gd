extends SceneTree

## Classic Elite docking at a station without a flyable interior (Centauri Gateway, a Ring station): Launch fades
## out to open space off the station, a docking request from too far away is refused, and one from close in fades
## straight into the station menu. Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/classic_dock_test.gd

var failures := 0
var pg


func _initialize() -> void:
	var gs := root.get_node("GameState")
	gs.set("current_system", "Rigil Kentaurus")
	gs.set("station_name", "Centauri Gateway")
	gs.set("spawn_docked_in_hangar", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	_run()


func _run() -> void:
	await _wait(60)
	var ship = pg.ship
	_check("Centauri Gateway is a Ring station", String(pg.station_ext.archetype) == "RING", String(pg.station_ext.archetype))
	_check("starts docked with the station menu up", ship.docked and pg.station_menu_open())
	_check("this station docks the classic way", bool(pg.call("_uses_classic_dock")))

	pg.call("_launch_from_station_menu")
	await _wait(150)
	var dist: float = pg.station_ext.to_station(ship.global_position).length()
	_check("launch puts the ship in open space off the station", not ship.docked and int(ship.region) == 0 and dist > 18000.0,
		"docked=%s region=%d dist=%.0f" % [ship.docked, int(ship.region), dist])
	_check("controls are back after launch", ship.pilot_active and not pg.station_menu_open())
	_check("not sent into the hidden O'Neill hall", not ship.departing and int(ship.autopilot) == 0)

	pg.call("_set_ship_logical_pos", Vector3(0.0, 0.0, 60000.0))
	ship.toggle_auto_dock()
	await _wait(120)
	_check("a request from 60 km is refused", not ship.docked and ship.pilot_active)

	pg.call("_set_ship_logical_pos", Vector3(2000.0, 500.0, 23000.0))
	ship.toggle_auto_dock()
	await _wait(150)
	_check("a request from close in docks", ship.docked)
	await _wait(5)
	_check("docking opens the station menu", pg.station_menu_open())

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _wait(frames: int) -> void:
	for i in frames:
		await physics_frame


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" else ""])
