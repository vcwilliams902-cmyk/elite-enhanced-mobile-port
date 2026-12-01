class_name AwayZone
extends Node3D

## Reusable Away-Team zone host for SpacePlayground (`Zone.AWAY`).
## Builds an emergency-lit `.ship` (and future `.site` / `.bld`) interior, spawns room-key
## enemies & interactables, runs GroundCombat in local frame coordinates, and emits
## `return_to_flight_requested` when the player exits through the airlock.

signal return_to_flight_requested(summary: Dictionary)

const RoomKeySpawnerRef := preload("res://scripts/away/room_key_spawner.gd")
const AwayActorRef := preload("res://scripts/away/away_actor.gd")
const AwayInteractableRef := preload("res://scripts/away/away_interactable.gd")
const GroundCombatRef := preload("res://scripts/away/ground_combat.gd")
const BeowulfMaydayQuestRef := preload("res://scripts/quests/beowulf_mayday.gd")

var away_env: Environment = null
var interior: Node3D = null
var spawner: RoomKeySpawnerRef = null
var combat: GroundCombatRef = null
var player: PlayerController = null
var actors_root: Node3D = null
var actors: Array = []
var interactables: Array = []
var crew_roster: Array[Dictionary] = []

var lift_unlocked: bool = false
var telemetry_logged: bool = false
var captain_rescued: bool = false
var captain_recruited: bool = false
var active: bool = false

var _player_spawn_local: Vector3 = Vector3.ZERO
var _player_spawn_yaw: float = 0.0
var _items_by_id: Dictionary = {}


func load_ship_mission(
	hull: Dictionary,
	manifest: Dictionary,
	p_player: PlayerController,
	p_crew_roster: Array[Dictionary] = [],
	los_mask: int = 1,
	use_avatar: bool = true,
	build_hud: bool = true
) -> void:
	player = p_player
	_ensure_env()
	_clear_contents()

	lift_unlocked = false
	telemetry_logged = false
	captain_rescued = false
	captain_recruited = false

	interior = ShipInteriorMesher.build_interior(hull, {"lighting_mode": "emergency"})
	if interior != null:
		add_child(interior)

	spawner = RoomKeySpawnerRef.new(hull, interior)
	actors_root = Node3D.new()
	actors_root.name = "AwayActors"
	add_child(actors_root)

	var spawned := spawner.spawn_sandbox_manifest(actors_root, manifest, use_avatar)
	_player_spawn_local = spawned["player_spawn"] as Vector3
	_player_spawn_yaw = float(spawned["player_yaw"])

	for a: AwayActorRef in spawned["actors"]:
		actors.append(a)
	for item: AwayInteractableRef in spawned.get("interactables", []):
		interactables.append(item)
		_items_by_id[item.interact_id] = item

	crew_roster = p_crew_roster.duplicate(true)
	if crew_roster.is_empty():
		var gs := get_node_or_null("/root/GameState")
		var cname := String(gs.get("commander_name")) if gs != null else "Vance"
		crew_roster.append(BeowulfMaydayQuestRef.build_ensign_member(cname))

	if combat == null:
		combat = GroundCombatRef.new()
		combat.name = "GroundCombat"
		add_child(combat)
		combat.interactable_activated.connect(activate_interactable)

	combat.frame_node = self
	combat.los_collision_mask = los_mask
	combat.setup(player, spawner, interior, actors, build_hud, interactables)
	combat.set_crew_roster(crew_roster)
	combat.set_objective("CLEAR CARGO HOLD · REACH DECK 2 BRIDGE (OVERRIDE LIFT OR CLIMB AFT LADDER)")
	set_active(false)


func _ensure_env() -> void:
	if away_env == null:
		away_env = Environment.new()
		away_env.background_mode = Environment.BG_COLOR
		away_env.background_color = Color(0.03, 0.02, 0.025)
		away_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_apply_env_lighting("emergency")


func _apply_env_lighting(mode: String) -> void:
	if away_env == null:
		return
	if mode == "emergency":
		away_env.ambient_light_color = Color(0.28, 0.14, 0.12)
		away_env.ambient_light_energy = 0.48
	else:
		away_env.ambient_light_color = Color(0.68, 0.64, 0.58)
		away_env.ambient_light_energy = 0.72


func _clear_contents() -> void:
	actors.clear()
	interactables.clear()
	_items_by_id.clear()
	if interior != null and is_instance_valid(interior):
		remove_child(interior)
		interior.queue_free()
		interior = null
	if actors_root != null and is_instance_valid(actors_root):
		remove_child(actors_root)
		actors_root.queue_free()
		actors_root = null


func enter_zone() -> void:
	set_active(true)
	if player != null:
		player.cylinder_gravity_enabled = false
		player.custom_up_node = null
		player.set_zero_g(false)
		player.walk_speed = 3.8
		player.sprint_speed = 5.6
		player.velocity = Vector3.ZERO
		player.global_position = to_global(_player_spawn_local) if is_inside_tree() else _player_spawn_local
		player.yaw = _player_spawn_yaw
		player.pitch = 0.0
		player.rotation.y = player.yaw
		if player.head != null:
			player.head.rotation.x = 0.0
		if player.cam != null:
			player.cam.near = 0.14
			player.cam.far = 4000.0
			player.cam.make_current()
	if combat != null:
		combat._last_player_pos = combat._player_local_pos()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_active(on: bool) -> void:
	active = on
	visible = on
	if combat != null:
		combat.set_active(on)
	if not on and player != null:
		player.walk_speed = 5.5
		player.sprint_speed = 8.5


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
			var dest_local := spawner.cell_to_local(item.target_deck, 9, 5, 0.08)
			if player != null:
				player.global_position = to_global(dest_local) if is_inside_tree() else dest_local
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
			var cap_profile := BeowulfMaydayQuestRef.build_capt_sato_member()["profile"] as Dictionary
			combat.show_rescue_dialogue(cap_profile, complete_rescue)

		"airlock_return":
			return_to_flight_requested.emit({
				"captain_rescued": captain_rescued,
				"captain_recruited": captain_recruited,
				"telemetry_logged": telemetry_logged,
			})


func complete_rescue(recruit_captain: bool) -> void:
	if captain_rescued:
		return
	captain_rescued = true
	captain_recruited = recruit_captain
	var capt := get_interactable("capt_sato")
	if capt != null:
		capt.mark_used(true)

	if recruit_captain:
		crew_roster.append(BeowulfMaydayQuestRef.build_capt_sato_member())
		combat.set_crew_roster(crew_roster)

	if interior != null:
		ShipInteriorMesher.set_lighting_mode(interior, "normal")
	_apply_env_lighting("normal")

	combat.set_objective("RETURN TO PORT AIRLOCK (DECK 1) TO DEPART")
	combat._set_feedback("BEOWULF SALVAGE SIGNED OVER!" + (" (+CAPT. SATO)" if recruit_captain else ""))


func _play_ui_chime(sound: String) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("ui"):
		sfx.ui(sound, -8.0)
