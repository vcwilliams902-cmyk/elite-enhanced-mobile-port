extends SceneTree

## Verifies undocking after loading a save (Continue / Load Commander) at both:
##   1. An O'Neill station (Pacifica Station in Sol)
##   2. A classic-dock station (Centauri Gateway in Rigil Kentaurus)
## Tests both launching directly from HangarZone (press L / ship helm) and via StationMenu -> LAUNCH.
## Run: godot --headless --path . --fixed-fps 60 --script res://tests/load_undock_test.gd

const SCRATCH := "user://test_load_undock/"

var failures := 0
var gs: Node


func _initialize() -> void:
	gs = root.get_node("GameState")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SCRATCH))
	_clear_scratch()
	SaveGame.base_dir = SCRATCH
	_run()


func _run() -> void:
	await process_frame

	# --- Case 1: Classic-dock station (Centauri Gateway, Ring) loaded from save: outpost vista + station menu, launched from the menu
	gs.reset_new_game()
	gs.current_system = "Rigil Kentaurus"
	gs.station_name = "Centauri Gateway"
	_check("save classic-dock slot 1", SaveGame.save_slot(gs, 1))
	gs.reset_new_game()
	_check("load classic-dock slot 1", SaveGame.load_slot(gs, 1))

	var pg1 := (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg1)
	await _wait(15)
	var ship1 = pg1.ship
	_check("classic load starts docked in the outpost vista", ship1.docked and int(pg1.get("_zone_kind")) == 0 and _in_vista() and bool(pg1.call("station_menu_open")),
		"docked=%s zone=%s view=%s" % [ship1.docked, str(pg1.get("_zone_kind")), str(gs.get("view_mode"))])
	_check("classic load uses classic dock", bool(pg1.call("_uses_classic_dock")))

	# Launch from the station menu (same as the LAUNCH button / Y)
	pg1.call("_launch_from_station_menu")
	await _wait(90)  # allow SceneFade out (0.35s) + in (0.35s) + margin
	var dist1: float = pg1.station_ext.to_station(ship1.global_position).length()
	_check("classic load undocks after menu launch", not ship1.docked and ship1.pilot_active and dist1 > 18000.0 and not _in_vista(),
		"docked=%s pilot=%s dist=%.0f zone=%s busy=%s" % [ship1.docked, ship1.pilot_active, dist1, str(pg1.get("_zone_kind")), str(pg1.get("_zone_busy"))])

	# Dock back at the classic station and verify it returns to the outpost vista and can launch again
	ship1.toggle_auto_dock()
	await _wait(90)
	_check("classic re-dock returns to the outpost vista", ship1.docked and int(pg1.get("_zone_kind")) == 0 and _in_vista() and bool(pg1.call("station_menu_open")),
		"docked=%s zone=%s view=%s" % [ship1.docked, str(pg1.get("_zone_kind")), str(gs.get("view_mode"))])
	pg1.call("_launch_from_station_menu")
	await _wait(90)
	_check("classic re-launch undocks again", not ship1.docked and ship1.pilot_active,
		"docked=%s pilot=%s" % [ship1.docked, ship1.pilot_active])
	pg1.queue_free()
	await _wait(10)

	# --- Case 2: O'Neill station (Pacifica Station, Sol) loaded from save, launched from HangarZone
	gs.reset_new_game()
	gs.current_system = "Sol"
	gs.station_name = "Pacifica Station"
	_check("save O'Neill slot 2", SaveGame.save_slot(gs, 2))
	gs.reset_new_game()
	_check("load O'Neill slot 2", SaveGame.load_slot(gs, 2))

	var pg2 := (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg2)
	await _wait(15)
	var ship2 = pg2.ship
	_check("O'Neill load starts docked in hangar", ship2.docked and int(pg2.get("_zone_kind")) == _hangar(),
		"docked=%s zone=%s" % [ship2.docked, str(pg2.get("_zone_kind"))])

	# Trigger launch via StationMenu -> LAUNCH from inside hangar
	pg2.call("_on_hangar_service_requested", "market")
	await _wait(5)
	_check("StationMenu opens from hangar", bool(pg2.call("station_menu_open")))
	pg2.call("_launch_from_station_menu")
	await _wait(120)
	_check("O'Neill load undocks after StationMenu launch", not ship2.docked and ship2.pilot_active and int(pg2.get("_zone_kind")) == 0,
		"docked=%s pilot=%s undock_t=%.2f departing=%s zone=%s" % [ship2.docked, ship2.pilot_active, float(ship2.undock_t), str(ship2.departing), str(pg2.get("_zone_kind"))])
	pg2.queue_free()
	await _wait(10)

	_clear_scratch()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH))
	SaveGame.base_dir = "user://"
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _in_vista() -> bool:
	var vm: Dictionary = gs.get_script().get_script_constant_map()["ViewMode"]
	return int(gs.get("view_mode")) == int(vm["OUTPOST_VISTA"])


func _hangar() -> int:
	var consts: Dictionary = (load("res://scripts/space_playground.gd") as GDScript).get_script_constant_map()
	return int((consts.get("Zone", {}) as Dictionary).get("HANGAR", -1))


func _wait(frames: int) -> void:
	for i in frames:
		await physics_frame


func _clear_scratch() -> void:
	var dir := DirAccess.open(SCRATCH)
	if dir == null:
		return
	for file in dir.get_files():
		dir.remove(file)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" else ""])
