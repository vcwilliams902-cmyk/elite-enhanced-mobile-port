extends SceneTree

## Elite save rules, commander slots, new game, and the main and pause menus with a controller.
## Every save goes to a scratch folder (SaveGame.base_dir), so a player's saves are never touched.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/save_flow_test.gd

const SCRATCH := "user://test_saves/"

var failures := 0
var gs: Node


func _initialize() -> void:
	gs = root.get_node("GameState")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SCRATCH))
	_clear_scratch()
	SaveGame.base_dir = SCRATCH
	_run()


func _run() -> void:
	# --- New game resets everything except player settings
	gs.credits = 99999
	gs.kills = 40
	gs.hired_crew.append("Test Crew")
	gs.video_preset = 2
	gs.reset_new_game()
	_check("new game resets credits", gs.credits == 1000, str(gs.credits))
	_check("new game resets kills and crew", gs.kills == 0 and gs.hired_crew.is_empty())
	_check("new game keeps the video setting", gs.video_preset == 2)
	_check("new game starts at Pacifica in Sol", gs.current_system == "Sol" and gs.station_name == "Pacifica Station")

	# --- Commander slots round trip
	gs.credits = 4321
	gs.hired_crew.append("Lt. Hana Sato (Nav / Helm)")
	gs.kills = 3
	_check("slot 2 starts empty", not SaveGame.slot_exists(2) and not bool(SaveGame.slot_info(2)["exists"]))
	_check("save to slot 2", SaveGame.save_slot(gs, 2))
	var info := SaveGame.slot_info(2)
	_check("slot info reads back", bool(info["exists"]) and int(info["credits"]) == 4321 and String(info["station"]) == "Pacifica Station"
		and String(info["rank"]) == gs.pilot_rank() and String(info["saved_at"]) != "", str(info))
	gs.reset_new_game()
	_check("load slot 2", SaveGame.load_slot(gs, 2))
	_check("credits and crew come back", gs.credits == 4321 and gs.hired_crew.has("Lt. Hana Sato (Nav / Helm)") and gs.kills == 3)
	_check("a loaded save opens docked", gs.spawn_in_promenade and gs.pending_flight.is_empty())
	_check("slot 1 untouched", not SaveGame.slot_exists(1))

	# --- Elite rule in the real game: saved while docked, never in flight
	gs.reset_new_game()
	gs.spawn_docked_in_hangar = true
	var pg := (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	await _wait(60)
	_check("docking wrote the Continue save", SaveGame.slot_exists(0))
	var at_dock := int(SaveGame.slot_info(0)["credits"])
	# A new game starts on Pacifica's pad in the cockpit; the pilot opens station services with the station-menu key.
	pg.call("_open_station_menu")
	await _wait(2)
	_check("station menu opens on the pad", pg.station_menu_open())
	gs.credits = at_dock - 250  # a purchase at the station
	pg.get("_station_menu").host_sync.call()
	_check("a deal at the station is saved at once", int(SaveGame.slot_info(0)["credits"]) == at_dock - 250)
	pg.call("_launch_from_station_menu")
	await _wait(240)
	_check("launched", not pg.ship.docked)
	gs.credits += 5000  # earned out in space
	pg.call("_autosave")
	_check("nothing is saved in flight", int(SaveGame.slot_info(0)["credits"]) == at_dock - 250, str(SaveGame.slot_info(0)["credits"]))

	# --- Pause menu with a controller, in flight
	_joy(JOY_BUTTON_START)
	await _wait(3)
	_check("Start opens the pause menu", bool(pg.get("_pause_open")))
	var focus := root.get_viewport().gui_get_focus_owner()
	_check("pause menu focuses Resume", focus == pg.get("_pause_resume_btn"))
	var quit_btn: Button = pg.get("_pause_quit_btn")
	_check("in flight it offers a plain quit", quit_btn.text == "QUIT TO MAIN MENU", quit_btn.text)
	quit_btn.pressed.emit()
	await _wait(2)
	_check("first press only arms the quit", bool(pg.get("_pause_quit_armed")) and quit_btn.text.begins_with("PRESS AGAIN"), quit_btn.text)
	_joy(JOY_BUTTON_B)
	await _wait(3)
	_check("B closes the pause menu", not bool(pg.get("_pause_open")))
	_check("flight controls come back", pg.ship.pilot_active)
	_check("the save still holds the last dock", int(SaveGame.slot_info(0)["credits"]) == at_dock - 250)

	# --- Losing the ship: everything since the last dock is gone, the game picks up from the Continue save
	_check("still carrying the in-flight earnings", gs.credits == at_dock - 250 + 5000, str(gs.credits))
	gs.hull_hp = 0
	await _wait(3)
	_check("hull at zero destroys the ship", bool(pg.get("ship_destroyed")))
	_check("the wreck screen shows", pg.get_node_or_null("ShipDestroyed") != null)
	await _wait(int(60.0 * (float(pg.get("DESTROYED_HOLD_S")) + 2.0)))
	_check("resumed with the last dock's credits", gs.credits == at_dock - 250, str(gs.credits))
	_check("resumed with a whole hull", gs.hull_hp > 0, str(gs.hull_hp))
	var resumed := current_scene
	_check("the game reloads docked", resumed != null and resumed.has_node("HeroShip") and resumed.get("ship").docked,
		str(resumed))
	pg.queue_free()
	if resumed != null:
		resumed.queue_free()
	await _wait(5)

	# --- Main menu with a controller
	var mm := (load("res://scenes/MainMenu.tscn") as PackedScene).instantiate()
	root.add_child(mm)
	await _wait(5)
	var f := root.get_viewport().gui_get_focus_owner()
	_check("main menu focuses Continue", f is Button and (f as Button).text == "CONTINUE", str(f))
	_joy(JOY_BUTTON_DPAD_DOWN)
	await _wait(3)
	f = root.get_viewport().gui_get_focus_owner()
	_check("D-pad down reaches New Game", f is Button and (f as Button).text == "NEW GAME", (f as Button).text if f is Button else str(f))
	_joy(JOY_BUTTON_DPAD_DOWN)
	await _wait(3)
	_joy(JOY_BUTTON_A)
	await _wait(5)
	_check("A on Load opens the slot list", String(mm.get("_page")) == "load")
	var load_box: VBoxContainer = mm.get("_pages")["load"]
	var texts: Array[String] = []
	var enabled := 0
	for c in load_box.get_children():
		if c is Button:
			texts.append((c as Button).text)
			if not (c as Button).disabled:
				enabled += 1
	_check("load list shows last dock and three slots", texts.size() == 5 and texts[0].begins_with("LAST DOCK") and texts[2].begins_with("SLOT 2"), str(texts))
	_check("filled slots can be picked, empty ones cannot", enabled == 3, "%d enabled (last dock, slot 2, back)" % enabled)
	_joy(JOY_BUTTON_B)
	await _wait(5)
	_check("B goes back to the title page", String(mm.get("_page")) == "root")
	mm.queue_free()
	await _wait(2)

	_clear_scratch()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH))
	SaveGame.base_dir = "user://"
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _joy(button: int) -> void:
	for down in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)


func _wait(frames: int) -> void:
	for i in frames:
		await process_frame


func _clear_scratch() -> void:
	var dir := DirAccess.open(SCRATCH)
	if dir == null:
		return
	for file in dir.get_files():
		dir.remove(file)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" and not ok else ""])
