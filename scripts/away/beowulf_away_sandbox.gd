class_name BeowulfAwaySandbox
extends Node3D

## Step 2 Mini-Dungeon Sandbox: full 2-deck Beowulf boarding mission in emergency lighting.
## - Deck 0: Port Airlock -> Cargo Hold pirates -> Locked Grav-Lift (T) vs. Engineering Override
##   or aft Ladder (^) flank route.
## - Deck 1: Galley/Corridor pirates -> Bridge rescue of Capt. Mara Sato + Saucer Telemetry ->
##   warm Coalition lighting restoration & Slot #2 crew portrait recruitment.

const BEOWULF_SHIP_PATH := "res://ships/beowulf.ship"
const PLAYER_SCENE := preload("res://scenes/Player.tscn")
const RoomKeySpawnerRef := preload("res://scripts/away/room_key_spawner.gd")
const AwayActorRef := preload("res://scripts/away/away_actor.gd")
const AwayInteractableRef := preload("res://scripts/away/away_interactable.gd")
const GroundCombatRef := preload("res://scripts/away/ground_combat.gd")

var hull: Dictionary = {}
var interior: Node3D = null
var spawner: RoomKeySpawnerRef = null
var player: PlayerController = null
var combat: GroundCombatRef = null
var actors_root: Node3D = null
var actors: Array = []
var interactables: Array = []
var crew_roster: Array[Dictionary] = []

var lift_unlocked: bool = false
var telemetry_logged: bool = false
var captain_rescued: bool = false
var _world_env: Environment = null
var _items_by_id: Dictionary = {}


static func step1_cargo_manifest() -> Dictionary:
	return {
		"player_spawn": {"deck": 0, "x": 13, "y": 2, "yaw": -PI * 0.5},
		"enemies": [
			{
				"id": "cargo_pirate_1",
				"name": "Freeport Scavenger",
				"faction": "FREEPORT",
				"deck": 0,
				"x": 14,
				"y": 5,
				"seed": 101,
				"max_shield": 25.0,
				"max_hp": 55.0,
				"damage": 11.0,
				"preferred_range_m": 4.8,
			},
			{
				"id": "cargo_pirate_2",
				"name": "Freeport Bruiser",
				"faction": "FREEPORT",
				"deck": 0,
				"x": 15,
				"y": 6,
				"seed": 203,
				"max_shield": 40.0,
				"max_hp": 70.0,
				"damage": 14.0,
				"preferred_range_m": 5.4,
			},
		],
	}


static func default_sandbox_manifest() -> Dictionary:
	var base := step1_cargo_manifest()
	var enemies: Array = (base["enemies"] as Array).duplicate(true)
	enemies.append_array([
		{
			"id": "deck1_breacher",
			"name": "Freeport Breacher",
			"faction": "FREEPORT",
			"deck": 1,
			"x": 11,
			"y": 5,
			"seed": 307,
			"max_shield": 30.0,
			"max_hp": 60.0,
			"damage": 12.0,
			"preferred_range_m": 4.8,
		},
		{
			"id": "deck1_leader",
			"name": "Corsair Lt. Vex",
			"faction": "FREEPORT",
			"deck": 1,
			"x": 8,
			"y": 5,
			"seed": 419,
			"max_shield": 45.0,
			"max_hp": 80.0,
			"damage": 15.0,
			"preferred_range_m": 5.6,
		},
	])
	base["enemies"] = enemies
	base["interactables"] = [
		{
			"id": "grav_lift_barrier",
			"kind": "barrier",
			"name": "Grav-Lift Lockout",
			"deck": 0,
			"x": 9,
			"y": 5,
			"locked": true,
		},
		{
			"id": "grav_lift_d0",
			"kind": "lift",
			"name": "Grav-Lift (Deck 1)",
			"deck": 0,
			"x": 9,
			"y": 5,
			"locked": true,
			"target_deck": 1,
			"radius": 2.4,
		},
		{
			"id": "grav_lift_d1",
			"kind": "lift",
			"name": "Grav-Lift (Deck 2)",
			"deck": 1,
			"x": 9,
			"y": 5,
			"locked": true,
			"target_deck": 0,
			"radius": 2.4,
		},
		{
			"id": "eng_override",
			"kind": "terminal",
			"name": "Engineering Lift Relay",
			"prompt_text": "OVERRIDE GRAV-LIFT LOCKOUT",
			"deck": 0,
			"x": 3,
			"y": 5,
			"radius": 2.4,
		},
		{
			"id": "saucer_telemetry",
			"kind": "terminal",
			"name": "Bridge Sensor Console",
			"prompt_text": "DOWNLOAD SAUCER TELEMETRY",
			"deck": 1,
			"x": 14,
			"y": 4,
			"radius": 2.4,
		},
		{
			"id": "capt_sato",
			"kind": "npc",
			"name": "Capt. Mara Sato",
			"prompt_text": "SPEAK WITH CAPT. MARA SATO",
			"deck": 1,
			"x": 13,
			"y": 4,
			"seed": 509,
			"radius": 2.6,
		},
	]
	return base


func _ready() -> void:
	_setup_environment()
	_build_ship_and_player()
	reset_skirmish()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_F9:
		if get_viewport() != null:
			get_viewport().set_input_as_handled()
		call_deferred("reset_skirmish")


func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	_world_env = Environment.new()
	_world_env.background_mode = Environment.BG_COLOR
	_world_env.background_color = Color(0.03, 0.02, 0.025)
	_world_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_apply_env_lighting("emergency")
	we.environment = _world_env
	add_child(we)


func _apply_env_lighting(mode: String) -> void:
	if _world_env == null:
		return
	if mode == "emergency":
		_world_env.ambient_light_color = Color(0.28, 0.14, 0.12)
		_world_env.ambient_light_energy = 0.48
	else:
		_world_env.ambient_light_color = Color(0.68, 0.64, 0.58)
		_world_env.ambient_light_energy = 0.72


func _build_ship_and_player() -> void:
	var res := ShipFile.load_path(BEOWULF_SHIP_PATH)
	hull = res.get("hull", {})
	if hull.is_empty():
		push_error("BeowulfAwaySandbox: failed to load %s" % BEOWULF_SHIP_PATH)
		return

	interior = ShipInteriorMesher.build_interior(hull, {"lighting_mode": "emergency"})
	if interior != null:
		add_child(interior)

	spawner = RoomKeySpawnerRef.new(hull, interior)

	player = PLAYER_SCENE.instantiate() as PlayerController
	player.name = "Player"
	player.cylinder_gravity_enabled = false
	player.jump_enabled = false
	player.walk_speed = 3.8
	player.sprint_speed = 5.6
	add_child(player)
	if player.cam != null:
		player.cam.make_current()

	actors_root = Node3D.new()
	actors_root.name = "AwayActors"
	add_child(actors_root)

	combat = GroundCombatRef.new()
	combat.name = "GroundCombat"
	add_child(combat)
	combat.interactable_activated.connect(activate_interactable)


func reset_skirmish(use_avatar: bool = true, build_hud: bool = true) -> void:
	if spawner == null or player == null or combat == null:
		return

	for ch in actors_root.get_children():
		actors_root.remove_child(ch)
		ch.queue_free()
	actors.clear()
	interactables.clear()
	_items_by_id.clear()
	spawner.set_cell_blocked(Vector3i(9, 5, 0), false)

	lift_unlocked = false
	telemetry_logged = false
	captain_rescued = false
	if interior != null:
		ShipInteriorMesher.set_lighting_mode(interior, "emergency")
	_apply_env_lighting("emergency")

	var spawned := spawner.spawn_sandbox_manifest(actors_root, default_sandbox_manifest(), use_avatar)
	player.position = spawned["player_spawn"] as Vector3
	player.velocity = Vector3.ZERO
	player.ladder_count = 0
	player.set_physics_process(true)
	player.yaw = float(spawned["player_yaw"])
	player.pitch = 0.0
	player.rotation.y = player.yaw
	if player.head != null:
		player.head.rotation.x = 0.0
	if player.cam != null:
		player.cam.make_current()

	for a: AwayActorRef in spawned["actors"]:
		actors.append(a)
	for item: AwayInteractableRef in spawned.get("interactables", []):
		interactables.append(item)
		_items_by_id[item.interact_id] = item

	crew_roster = [{
		"id": "ensign",
		"short_name": "ENSIGN",
		"name": "Ensign Vance",
		"role_tag": "COMMAND",
		"faction": "TERRAN",
		"profile": _make_profile(101, "coalition_command", "male"),
	}]

	combat.setup(player, spawner, interior, actors, build_hud, interactables)
	combat.set_crew_roster(crew_roster)
	combat.set_objective("CLEAR CARGO HOLD · REACH DECK 2 BRIDGE (OVERRIDE LIFT OR CLIMB AFT LADDER)")
	_restore_player_focus()
	call_deferred("_restore_player_focus")


func _restore_player_focus() -> void:
	if is_inside_tree() and get_viewport() != null:
		get_viewport().gui_release_focus()
	if player != null and player.cam != null:
		player.cam.make_current()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _make_profile(seed_val: int, role: String, gender: String) -> Dictionary:
	return ModularNPC.generate_profile(seed_val, role, "earthling", gender)


func get_interactable(id: String) -> AwayInteractableRef:
	return _items_by_id.get(id, null) as AwayInteractableRef


func activate_interactable(item: AwayInteractableRef) -> void:
	if item == null or not is_instance_valid(item):
		return

	match item.interact_id:
		"eng_override":
			if lift_unlocked:
				return
			lift_unlocked = true
			item.mark_used(true)
			var barrier := get_interactable("grav_lift_barrier")
			if barrier != null:
				barrier.set_unlocked(true)
			var d0 := get_interactable("grav_lift_d0")
			if d0 != null:
				d0.set_unlocked(true)
			var d1 := get_interactable("grav_lift_d1")
			if d1 != null:
				d1.set_unlocked(true)
			spawner.set_cell_blocked(Vector3i(9, 5, 0), false)
			_play_ui_chime("chime")
			combat.set_objective("GRAV-LIFT ONLINE · ASCEND TO DECK 2 & RESCUE CAPT. SATO")
			combat._set_feedback("GRAV-LIFT LOCKOUT OVERRIDDEN")

		"grav_lift_d0", "grav_lift_d1":
			if item.locked:
				_play_ui_chime("warn")
				combat._set_feedback("GRAV-LIFT LOCKED — OVERRIDE IN ENGINEERING (AFT)")
				return
			var dest := spawner.cell_to_local(item.target_deck, 9, 5, 0.08)
			player.position = dest
			player.velocity = Vector3.ZERO
			_play_ui_chime("chime")
			combat._set_feedback("ARRIVED DECK %d" % (item.target_deck + 1))

		"saucer_telemetry":
			if telemetry_logged:
				return
			telemetry_logged = true
			item.mark_used(true)
			_play_ui_chime("chime")
			combat._set_feedback("SAUCER TELEMETRY DOWNLOADED (CONSPIRACY LEAD)")

		"capt_sato":
			if captain_rescued:
				return
			if combat.living_enemies_on_deck(1) > 0:
				_play_ui_chime("warn")
				combat._set_feedback("CLEAR DECK 2 HOSTILES FIRST (%d LEFT)" % combat.living_enemies_on_deck(1))
				return
			var cap_profile := _make_profile(509, "coalition_engineer", "female")
			combat.show_rescue_dialogue(cap_profile, complete_rescue)


func complete_rescue(recruit_captain: bool) -> void:
	if captain_rescued:
		return
	captain_rescued = true
	var capt := get_interactable("capt_sato")
	if capt != null:
		capt.mark_used(true)

	if recruit_captain:
		crew_roster.append({
			"id": "capt_sato",
			"short_name": "SATO",
			"name": "Mara Sato",
			"role_tag": "ENG+1 · LIA+1",
			"faction": "TERRAN",
			"profile": _make_profile(509, "coalition_engineer", "female"),
			"skills": {"engineering": 1, "liaison": 1},
		})
		combat.set_crew_roster(crew_roster)

	if interior != null:
		ShipInteriorMesher.set_lighting_mode(interior, "normal")
	_apply_env_lighting("normal")

	var lead_txt := "COLLECT SAUCER TELEMETRY ON BRIDGE" if not telemetry_logged else "BEOWULF SECURED — READY FOR SPACE FLIGHT"
	combat.set_objective(lead_txt)
	combat._set_feedback("BEOWULF SALVAGE SIGNED OVER!" + (" (+CAPT. SATO)" if recruit_captain else ""))


func _play_ui_chime(sound: String) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("ui"):
		sfx.ui(sound, -8.0)
