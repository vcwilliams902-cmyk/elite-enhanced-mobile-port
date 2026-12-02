extends SceneTree

## The core loop with walking off: docked with the station menu up, Launch flies the ship out of the station by
## itself, then auto-dock brings it back down onto the pad and the station menu opens again. No damage either way.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/station_loop_test.gd

const LAUNCH_LIMIT := 9000   # frames for the autopilot to fly out
const DOCK_LIMIT := 15000    # frames for the autopilot to bring it back down

var pg
var gs: Node
var frame := 0
var phase := 0
var phase_frame := 0
var failures := 0
var hp_start := 0
var furthest := 0.0


func _initialize() -> void:
	gs = root.get_node("GameState")
	gs.set("spawn_docked_in_hangar", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)


func _hp() -> int:
	return int(gs.get("hull_hp")) + int(gs.get("shield_hp"))


func _next(p: int) -> void:
	phase = p
	phase_frame = 0


func _physics_process(_delta: float) -> bool:
	frame += 1
	phase_frame += 1
	var ship = pg.ship
	match phase:
		0:
			if frame < 60:
				return false
			_check("starts docked with the station menu up", ship.docked and pg.station_menu_open())
			hp_start = _hp()
			pg.call("_launch_from_station_menu")
			_next(1)
		1:
			furthest = maxf(furthest, ship.station.to_station(ship.global_position).length() if ship.station != null else 0.0)
			if not ship.departing and int(ship.autopilot) == 0 and not ship.docked:
				_check("launch flies out of the station by itself", int(ship.region) == 0,
					"region %d after %.0f s" % [int(ship.region), phase_frame / 60.0])
				_check("no damage on the way out", _hp() >= hp_start, "%d -> %d" % [hp_start, _hp()])
				hp_start = _hp()
				ship.toggle_auto_dock()
				_next(2)
			elif phase_frame > LAUNCH_LIMIT:
				_check("launch flies out of the station by itself", false,
					"still departing=%s autopilot=%d region=%d" % [ship.departing, int(ship.autopilot), int(ship.region)])
				return _finish()
		2:
			if ship.docked:
				_check("auto-dock lands back on the pad", true, "%.0f s" % (phase_frame / 60.0))
				_check("no damage on the way back", _hp() >= hp_start, "%d -> %d" % [hp_start, _hp()])
				_next(3)
			elif phase_frame > DOCK_LIMIT:
				_check("auto-dock lands back on the pad", false,
					"autopilot=%d region=%d pad offset %s" % [int(ship.autopilot), int(ship.region), str(ship.pad_offset())])
				return _finish()
		3:
			if phase_frame == 5:
				_check("docking opens the station menu again", pg.station_menu_open())
				_check("ship controls wait for the menu", not ship.pilot_active)
				return _finish()
	return false


func _finish() -> bool:
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
	return true


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" else ""])
