extends SceneTree

## Headless verification for the zero-Blender procedural CockpitRig & canopy glass shader.
## Run: godot --headless --path . --script res://tests/cockpit_rig_test.gd

const CockpitRigRef := preload("res://scripts/ship/cockpit_rig.gd")

var _failures: int = 0


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("FAIL: %s" % msg)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_assert(ResourceLoader.exists("res://shaders/cockpit_canopy_glass.gdshader"), "cockpit_canopy_glass.gdshader exists")
	_assert(CockpitRigRef.preset_for_hull("linnet") == "shuttle", "linnet resolves to shuttle preset")
	_assert(CockpitRigRef.preset_for_hull("beowulf") == "freighter", "beowulf resolves to freighter preset")
	_assert(CockpitRigRef.preset_for_hull("custom_cruiser", {"plan": {"length_m": 45.0}}) == "corvette", "45m hull resolves to corvette preset")

	for preset_name in ["shuttle", "freighter", "corvette"]:
		var rig := CockpitRigRef.new(preset_name)
		root.add_child(rig)
		await process_frame
		_assert(rig.using_glb, "%s loads res://assets/models/cockpits/cockpit_%s.glb (using_glb)" % [preset_name, preset_name])
		_assert(rig.get_node_or_null("CockpitShellGLB") != null, "%s instantiates CockpitShellGLB" % preset_name)
		_assert(rig.get_node_or_null("CanopyGlass") != null, "%s builds CanopyGlass" % preset_name)
		if not rig.using_glb:
			_assert(rig.get_node_or_null("CanopyStruts") != null, "%s builds CanopyStruts" % preset_name)
			_assert(rig.get_node_or_null("GlareShield") != null, "%s builds GlareShield" % preset_name)
			_assert(rig.get_node_or_null("ThrottlePivot") != null, "%s builds ThrottlePivot" % preset_name)
			_assert(rig.get_node_or_null("StickPivot") != null, "%s builds StickPivot" % preset_name)
		_assert(rig.get_node_or_null("SpaceDust") == null, "%s does not duplicate SpacePlayground SpaceDust" % preset_name)
		_assert(rig.socket_transform("RadarSocket").origin != Vector3.ZERO, "%s exposes RadarSocket" % preset_name)
		_assert(rig.socket_transform("NavSocket").origin != Vector3.ZERO, "%s exposes NavSocket" % preset_name)
		_assert(rig.socket_transform("ShipSocket").origin != Vector3.ZERO, "%s exposes ShipSocket" % preset_name)
		rig.queue_free()

	var ship_scene := load("res://scenes/HeroShip.tscn") as PackedScene
	_assert(ship_scene != null, "HeroShip.tscn loads cleanly")
	if ship_scene != null:
		var ship := ship_scene.instantiate() as HeroShip
		root.add_child(ship)
		await process_frame
		_assert(ship.cockpit_rig != null, "HeroShip mounts CockpitRig on startup")
		if ship.cockpit_holo != null:
			_assert(not ship.cockpit_holo.viewscreen_enabled, "direct-view canopy disables overlapping HoloScreen viewscreen")
			if ship.cockpit_holo.radar != null:
				_assert(ship.cockpit_holo.radar.position.z > -0.82, "HoloRadar pulled back clear of front dash lip (z=%.2f)" % ship.cockpit_holo.radar.position.z)
		if ship.cockpit_rig != null:
			ship.use_cockpit_cam = true
			ship.walking_interior = false
			ship.update_cameras()
			_assert(ship.cockpit_rig.visible, "CockpitRig visible in cockpit view")
			var interior := ship.ship_model.get_node_or_null("ShipInterior") as Node3D if ship.ship_model != null else null
			if interior != null:
				_assert(not interior.visible, "ShipInterior hidden while seated in direct-view cockpit")
			ship.boost_active = true
			ship.linear_velocity = Vector3(0, 0, -90)
			ship.angular_vel_local = Vector3(0.5, -0.4, 0.3)
			ship.notify_damage(true, 0.25, Vector2(0.4, 0.5))
			ship.cockpit_rig.update_from_ship(ship, 0.1, Vector3(0.3, 0.6, -0.7))
			ship.walking_interior = true
			ship.update_cameras()
			_assert(not ship.cockpit_rig.visible, "CockpitRig hidden while walking ship interior")
			if interior != null:
				_assert(interior.visible, "ShipInterior shown while walking ship interior")
			ship.walking_interior = false
			ship.use_cockpit_cam = false
			ship.update_cameras()
			_assert(not ship.cockpit_rig.visible, "CockpitRig hidden in chase/orbit view")
		ship.queue_free()
		await process_frame

	# Verify Voices of Spring open OGG recording loads through Sfx autoload
	var sfx := root.get_node_or_null("Sfx")
	_assert(sfx != null, "Sfx autoload present")
	if sfx != null:
		var vos: AudioStream = sfx.call("stream", "voices_of_spring") as AudioStream
		_assert(vos is AudioStreamOggVorbis, "Sfx loads voices_of_spring.ogg as AudioStreamOggVorbis")

	if _failures == 0:
		print("PASS: cockpit_rig_test (all assertions passed)")
		quit(0)
	else:
		printerr("FAIL: cockpit_rig_test (%d failures)" % _failures)
		quit(1)
