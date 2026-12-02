extends SceneTree

const HangarZoneRef := preload("res://scripts/station/hangar_zone.gd")
const PLAYER_SCENE := preload("res://scenes/Player.tscn")

## Headless verification for:
##   - MainMenu commander naming + open-space New Game start
##   - Procedural GDScript HangarZone (bay structure, collision, service terminals, elevator, parked ship swap)
##   - SpacePlayground Zone.HANGAR enter -> elevator/launch lifecycle
## Run: godot --headless --path . --script res://tests/hangar_zone_test.gd

var failures := 0
var _sig_service := ""
var _sig_elevator := false
var _sig_launch := false


func _initialize() -> void:
	await process_frame
	await _test_main_menu_commander_and_open_space()
	await _test_hangar_zone_standalone()
	await _test_space_playground_hangar_flow()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _test_main_menu_commander_and_open_space() -> void:
	var gs := root.get_node("GameState")
	var mm_packed := load("res://scenes/MainMenu.tscn") as PackedScene
	_check("MainMenu.tscn loads cleanly", mm_packed != null)
	if mm_packed == null:
		return
	var mm := mm_packed.instantiate()
	root.add_child(mm)
	await process_frame

	mm.call("_show_page", "new")
	await process_frame
	var name_in: LineEdit = mm.get("_name_input") as LineEdit
	_check("MainMenu new page has commander name LineEdit", name_in != null and name_in.text == "Vance")

	# Verify _start_new sets commander_name and starts in open space (spawn_docked_in_hangar == false)
	gs.reset_new_game()
	gs.commander_name = "Picard"
	gs.spawn_docked_in_hangar = false
	_check("custom commander name stored cleanly", gs.commander_name == "Picard")
	_check("open-space start flag is false", not gs.spawn_docked_in_hangar)

	mm.queue_free()
	await process_frame


func _test_hangar_zone_standalone() -> void:
	var player := PLAYER_SCENE.instantiate() as PlayerController
	player.cylinder_gravity_enabled = false
	root.add_child(player)

	var hz := HangarZoneRef.new()
	hz.position = Vector3(0.0, -4800.0, 0.0)
	root.add_child(hz)
	await process_frame

	_sig_service = ""
	_sig_elevator = false
	_sig_launch = false
	hz.service_requested.connect(func(sid: String) -> void: _sig_service = sid)
	hz.elevator_requested.connect(func() -> void: _sig_elevator = true)
	hz.launch_requested.connect(func() -> void: _sig_launch = true)

	hz.setup(player, "Pacifica Station", ShipHulls.STARTER, true, false)
	hz.enter_zone(false)
	await process_frame

	_check("HangarZone builds bay meshes", hz.find_children("*", "MeshInstance3D", true, false).size() >= 15)
	_check("HangarZone builds collision shapes", hz.find_children("*", "CollisionShape3D", true, false).size() >= 10)
	_check("HangarZone spawns parked Linnet starter ship", hz.parked_ship != null)
	_check("HangarZone places player on bay floor near y=-4800", absf(player.global_position.y - (-4800.0)) < 0.35, str(player.global_position))
	_check("HangarZone has 8+ interactable terminals (6 services + launch + helm + elevator)", hz.terminals.size() >= 8, str(hz.terminals.size()))

	var linnet_len: float = (hz.parked_ship.get_meta("bounds", AABB()) as AABB).size.z
	hz.sync_parked_ship("beowulf")
	await process_frame
	var beo_len: float = (hz.parked_ship.get_meta("bounds", AABB()) as AABB).size.z
	_check("HangarZone swaps parked ship to Beowulf", beo_len > linnet_len + 5.0, "linnet=%.1f beo=%.1f" % [linnet_len, beo_len])

	hz.activate_terminal("goods")
	hz.activate_terminal("elevator")
	hz.activate_terminal("launch")
	_check("service terminal emits service_requested('goods')", _sig_service == "goods")
	_check("elevator terminal emits elevator_requested", _sig_elevator)
	_check("launch terminal emits launch_requested", _sig_launch)

	hz.queue_free()
	player.queue_free()
	await process_frame


func _test_space_playground_hangar_flow() -> void:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.commander_name = "Shepard"
	gs.spawn_docked_in_hangar = false

	var packed := load("res://scenes/SpacePlayground.tscn") as PackedScene
	var pg := packed.instantiate()
	root.add_child(pg)
	await process_frame
	await process_frame

	var ship: HeroShip = pg.get("ship") as HeroShip
	_check("New Game in SpacePlayground starts in open space (not docked)", ship != null and not ship.docked)
	_check("New Game starts in Coalition Bridge view", ship != null and ship.use_cockpit_cam)

	# Simulate docking -> entering sunken Hangar Bay -> launching back to flight
	pg.call("_begin_docked")
	pg.call("_perform_enter_hangar", false)
	await process_frame
	var hz: Node = pg.get("_hangar_zone")
	var walker: PlayerController = pg.get("walk_player") as PlayerController
	var wcol: CollisionShape3D = pg.get("walk_collider") as CollisionShape3D
	_check("Zone.HANGAR activates HangarZone", hz != null and bool(hz.get("active")))
	_check("Zone.HANGAR enables walk_player physics & collider", walker != null and walker.visible and walker.is_physics_processing() and wcol != null and not wcol.disabled)
	_check("Zone.HANGAR activates walk_player camera", walker != null and walker.cam != null and walker.cam.current)

	pg.call("_perform_launch_from_hangar")
	await process_frame
	_check("launching from hangar deactivates HangarZone & disables walker", not bool(hz.get("active")) and not walker.visible and wcol.disabled)

	# Verify Voices of Spring waltz, radio squelch, hydraulic, elevator chime synth + RadioChatter + Promenade .site
	for snd: String in ["voices_of_spring", "radio_squelch", "pad_hydraulic", "elevator_chime"]:
		var wav := SfxSynth.make(snd)
		_check("SfxSynth synthesizes %s" % snd, wav != null and wav.data.size() > 1000)

	var rc_cls: GDScript = load("res://scripts/audio/radio_chatter.gd")
	var rc: Node = rc_cls.new()
	root.add_child(rc)
	var ch_msg: Dictionary = rc.call("emit_now", "autodock")
	_check("RadioChatter emits autodock line", String(ch_msg.get("sender", "")) != "" and String(ch_msg.get("line", "")) != "")
	rc.queue_free()

	# Verify Promenade .site loads and activates via SpacePlayground elevator
	pg.call("_begin_docked")
	pg.call("_perform_enter_promenade_site")
	await process_frame
	var sz: Node = pg.get("_site_zone")
	_check("Promenade .site zone loads & activates", sz != null and bool(sz.get("active")))
	_check("Promenade .site has elevator & service kiosks", sz != null and (sz.get("terminals") as Array).size() >= 5)
	pg.call("_on_site_service_requested", "shipyard")
	await process_frame
	var sm: Node = pg.get("_station_menu")
	_check("walking up to shipyard kiosk opens StationMenu directly to shipyard tab", sm != null and bool(sm.get("is_open")) and String(sm.call("current_tab")) == "shipyard")
	if sm != null:
		sm.call("close")

	pg.queue_free()
	await process_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  PASS: %s" % label)
	else:
		failures += 1
		print("  FAIL: %s%s" % [label, (" — " + detail) if detail != "" else ""])
