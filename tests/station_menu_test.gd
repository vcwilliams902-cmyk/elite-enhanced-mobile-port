extends SceneTree

## The docked station menu, driven only by gamepad buttons: opens on dock, RB / LB tabs, D-pad focus, B closes,
## Y reopens and Y launches. Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/station_menu_test.gd
var pg
var frame := 0
var step := 0
var wait := 0
var fails := 0

func _initialize() -> void:
	# Headless runs load no save, so start docked on the pad on purpose. The menu belongs to classic-dock stations
	# (outpost vista); O'Neill hubs walk you to the promenade instead, so dock at Centauri Gateway.
	var gs := root.get_node("GameState")
	gs.set("current_system", "Rigil Kentaurus")
	gs.set("station_name", "Centauri Gateway")
	gs.set("spawn_docked_in_hangar", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)

func _joy(button: int) -> void:
	for down in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)

func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		fails += 1
	print("%s: %s %s" % ["PASS" if ok else "FAIL", name, detail])

func _focus() -> Control:
	return root.get_viewport().gui_get_focus_owner()

func _menu():
	return pg.get("_station_menu")

func _process(_d: float) -> bool:
	frame += 1
	if wait > 0:
		wait -= 1
		return false
	match step:
		0:
			if frame < 90:
				return false
			var m = _menu()
			_check("menu opens on load while docked", m != null and m.is_open, "docked=%s zone=%s" % [pg.ship.docked, pg._zone_kind])
			if m == null:
				print("SUMMARY: FAIL (no station menu, nothing else to check)")
				quit(1)
				return false
			_check("still in flight zone, not on foot", pg._zone_kind == 0 and not pg.walk_player.visible)
			var gsv := root.get_node("GameState")
			_check("game is in the outpost vista view", int(gsv.get("view_mode")) == int((gsv.get_script().get_script_constant_map()["ViewMode"] as Dictionary)["OUTPOST_VISTA"]))
			_check("ship controls locked while menu open", not pg.ship.pilot_active)
			var f := _focus()
			_check("a menu button has controller focus", f != null and m._shell.is_ancestor_of(f), str(f.text if f is Button else f))
			step = 1
		1:
			var gs := root.get_node("GameState")
			set_meta("cargo", int(gs.call("total_cargo")))
			set_meta("credits", int(gs.get("credits")))
			_joy(JOY_BUTTON_A)
			wait = 3
			step = 10
		10:
			var gs := root.get_node("GameState")
			var cargo := int(gs.call("total_cargo"))
			var credits := int(gs.get("credits"))
			_check("A on +1 buys one ton", cargo == int(get_meta("cargo")) + 1 and credits < int(get_meta("credits")),
				"cargo %d -> %d, credits %d -> %d" % [int(get_meta("cargo")), cargo, int(get_meta("credits")), credits])
			var f := _focus()
			_check("focus stays on the page after buying", f != null and _menu()._shell.content_box.is_ancestor_of(f))
			_joy(JOY_BUTTON_RIGHT_SHOULDER)
			wait = 3
			step = 2
		2:
			_check("RB moves to the next tab", _menu().current_tab() == "contracts", _menu().current_tab())
			_joy(JOY_BUTTON_LEFT_SHOULDER)
			wait = 3
			step = 3
		3:
			_check("LB moves back", _menu().current_tab() == "market", _menu().current_tab())
			var before := _focus()
			_joy(JOY_BUTTON_DPAD_DOWN)
			wait = 3
			set_meta("before", before)
			step = 4
		4:
			var before: Control = get_meta("before")
			var after := _focus()
			_check("D-pad down moves focus", after != null and after != before, "%s -> %s" % [before.text if before is Button else str(before), after.text if after is Button else str(after)])
			_joy(JOY_BUTTON_B)
			wait = 3
			step = 5
		5:
			_check("B closes the menu", not _menu().is_open)
			_check("ship controls return after closing", pg.ship.pilot_active)
			_joy(JOY_BUTTON_Y)
			wait = 3
			step = 6
		6:
			_check("Y reopens the menu while docked", _menu().is_open)
			for i in 4:
				_joy(JOY_BUTTON_RIGHT_SHOULDER)
			wait = 3
			step = 7
		7:
			_check("four RB presses reach the pilot page", _menu().current_tab() == "pilot", _menu().current_tab())
			_joy(JOY_BUTTON_Y)
			wait = 240
			step = 8
		8:
			_check("Y launches: menu closed", not _menu().is_open)
			_check("Y launches: ship left the pad", not pg.ship.docked, "departing=%s undock_t=%.2f" % [pg.ship.departing, pg.ship.undock_t])
			print("SUMMARY: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
			quit(1 if fails > 0 else 0)
			return false
	return false
