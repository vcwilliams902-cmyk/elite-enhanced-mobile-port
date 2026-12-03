extends SceneTree

## Outpost Vista (GDD Milestone 2): docking at a classic station shows the ship parked on a landing pad behind the
## station menu; Launch hides it and gives the flight scene back; docking again brings it back.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/outpost_vista_test.gd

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
	var gs := root.get_node("GameState")
	var ship = pg.ship
	_check("starts docked at a classic station with the menu up", ship.docked and pg.station_menu_open()
		and bool(pg.call("_uses_classic_dock")))
	_check("GameState is in OUTPOST_VISTA", int(gs.view_mode) == 2, "mode=%d" % int(gs.view_mode))
	_check("the vista is showing", pg.outpost_vista_showing())
	var vista = pg.get("_vista")
	if vista != null:
		_check("vista has its own world and current camera", vista.camera() != null and vista.camera().current
			and vista.get("_vp").own_world_3d)
		var parked = vista.parked_ship()
		_check("the pilot's ship is parked on the pad", parked != null and parked.get_child_count() > 0)
		_check("parked ship sits on the deck, not under it", parked != null and parked.position.y > -50.0,
			"y=%.1f" % (parked.position.y if parked != null else -999.0))
		_check("surface rule picked a mode", String(vista.surface_kind) in ["world", "moon"], String(vista.surface_kind))
		_check("flight scene 3D is paused behind the vista", pg.get_viewport().disable_3d)
		var menu = pg.get("_station_menu")
		_check("station menu backdrop lowered so the pad shows", menu != null and menu.get("_backdrop").color.a < 0.5)
		_check("vista layer sits under the station menu", vista.layer < menu.layer)

	pg.call("_launch_from_station_menu")
	await _wait(150)
	_check("launch leaves the ship in flight", not ship.docked and int(gs.view_mode) == 0)
	_check("launch hides the vista", not pg.outpost_vista_showing())
	_check("flight scene 3D drawing is back", not pg.get_viewport().disable_3d)

	pg.call("_set_ship_logical_pos", Vector3(2000.0, 500.0, 23000.0))
	ship.toggle_auto_dock()
	await _wait(155)
	_check("docking again shows the vista", ship.docked and pg.outpost_vista_showing() and pg.station_menu_open())

	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _wait(frames: int) -> void:
	for i in frames:
		await physics_frame


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" else ""])
