class_name GroundCombat
extends Node

## ROGUE-FP continuous action-time combat, interactables & 4-slot Crew HUD for Away Missions.
## - Explored / cleared areas run in normal real-time.
## - While alerted hostiles exist, world time (enemy movement, aim charging, bolts,
##   and ability cooldowns) advances strictly with player stride (1.0 beat per cell_m)
##   and player actions (+1.0 beat per Phaser, Stun, Hypospray, or Wait).

signal tactical_state_changed(active: bool)
signal all_hostiles_down
signal player_downed
signal interactable_activated(item)

const AwayActorRef := preload("res://scripts/away/away_actor.gd")
const AwayInteractableRef := preload("res://scripts/away/away_interactable.gd")
const RoomKeySpawnerRef := preload("res://scripts/away/room_key_spawner.gd")

const PHASER_COST := 10.0
const PHASER_DAMAGE := 22.0
const PHASER_RANGE_M := 16.0
const STUN_COST := 20.0
const STUN_DAMAGE := 30.0
const STUN_TURNS := 2.0
const STUN_COOLDOWN := 3.0
const HYPO_HEAL := 35.0
const HYPO_COOLDOWN := 4.0
const BOLT_HIT_RADIUS_M := 0.52

var player: Node3D = null
var spawner: RoomKeySpawnerRef = null
var interior_root: Node3D = null
var frame_node: Node3D = null
var los_collision_mask: int = 1
var active: bool = true
var actors: Array = []
var interactables: Array = []

var player_max_shield: float = 50.0
var player_shield: float = 50.0
var player_max_hp: float = 100.0
var player_hp: float = 100.0
var player_max_energy: float = 100.0
var player_energy: float = 100.0

var stun_cd: float = 0.0
var hypo_cd: float = 0.0
var shield_regen_delay: float = 0.0

var tactical_active: bool = false
var turn_count: float = 0.0
var last_action_dt: float = 0.0
var locked_target: AwayActorRef = null
var nearby_interactable: AwayInteractableRef = null
var objective_text: String = "BOARD BEOWULF — CLEAR CARGO HOLD"
var dialogue_open: bool = false
var crew_roster: Array[Dictionary] = []

var bolts: Array[Dictionary] = []
var _beam_fx: Array[Dictionary] = []
var _popups: Array[Dictionary] = []
var _queued_action_beats: float = 0.0
var _last_player_pos: Vector3 = Vector3.ZERO
var _all_cleared_emitted: bool = false
var _player_down_emitted: bool = false
var _damage_flash_t: float = 0.0
var _tactical_hint_shown: bool = false
var _rescue_callback: Callable = Callable()

# HUD widgets
var _hud_layer: CanvasLayer = null
var _damage_flash: ColorRect = null
var _pill_panel: PanelContainer = null
var _pill_style: StyleBoxFlat = null
var _pill_label: Label = null
var _obj_panel: PanelContainer = null
var _obj_label: Label = null
var _status_label: Label = null
var _shield_bar: ProgressBar = null
var _hp_bar: ProgressBar = null
var _energy_bar: ProgressBar = null
var _hotbar_label: Label = null
var _feedback_label: Label = null
var _feedback_timer: float = 0.0
var _interact_panel: PanelContainer = null
var _interact_label: Label = null
var _target_bracket: PanelContainer = null
var _target_name_lbl: Label = null
var _target_stats_lbl: Label = null
var _target_charge_bar: ProgressBar = null
var _crew_bar: HBoxContainer = null
var _crew_slots: Array[Dictionary] = []
var _rescue_backdrop: ColorRect = null
var _rescue_portrait: NpcPortrait = null
var _rescue_body: Label = null
var _downed_overlay: ColorRect = null


func setup(
	p_player: Node3D,
	p_spawner: RoomKeySpawnerRef,
	p_interior_root: Node3D,
	p_actors: Array,
	build_hud: bool = true,
	p_interactables: Array = []
) -> void:
	player = p_player
	spawner = p_spawner
	interior_root = p_interior_root
	actors = p_actors
	interactables = p_interactables
	player_shield = player_max_shield
	player_hp = player_max_hp
	player_energy = player_max_energy
	stun_cd = 0.0
	hypo_cd = 0.0
	shield_regen_delay = 0.0
	turn_count = 0.0
	last_action_dt = 0.0
	_queued_action_beats = 0.0
	_all_cleared_emitted = false
	_player_down_emitted = false
	_damage_flash_t = 0.0
	locked_target = null
	nearby_interactable = null
	dialogue_open = false
	_rescue_callback = Callable()
	_clear_fx_nodes()
	if player != null:
		_last_player_pos = _player_local_pos()
	if build_hud and _hud_layer == null:
		_build_hud()
	if _rescue_backdrop != null:
		_rescue_backdrop.visible = false
	if _downed_overlay != null:
		_downed_overlay.visible = false
	if is_inside_tree() and get_viewport() != null:
		get_viewport().gui_release_focus()
	if _obj_label != null:
		_obj_label.text = objective_text
	_refresh_crew_slots()


func set_hud_visible(vis: bool) -> void:
	if _hud_layer != null:
		_hud_layer.visible = vis


func set_active(on: bool) -> void:
	active = on
	set_physics_process(on)
	set_process_unhandled_input(on)
	set_hud_visible(on)
	if on and player != null:
		_last_player_pos = _player_local_pos()


func _player_local_pos() -> Vector3:
	if player == null:
		return Vector3.ZERO
	if frame_node != null and is_instance_valid(frame_node) and frame_node.is_inside_tree() and player.is_inside_tree():
		return frame_node.to_local(player.global_position)
	return player.position


func _to_world_pos(local_pos: Vector3) -> Vector3:
	if frame_node != null and is_instance_valid(frame_node) and frame_node.is_inside_tree():
		return frame_node.to_global(local_pos)
	return local_pos


func _clear_fx_nodes() -> void:
	for b: Dictionary in bolts:
		_free_node(b.get("node"))
	bolts.clear()
	for fx: Dictionary in _beam_fx:
		_free_node(fx.get("node"))
	_beam_fx.clear()
	for p: Dictionary in _popups:
		_free_node(p.get("label"))
	_popups.clear()


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if dialogue_open:
		if event is InputEventKey and event.pressed and not event.echo:
			var dke := event as InputEventKey
			if dke.keycode == KEY_1:
				_choose_rescue(true)
			elif dke.keycode == KEY_2:
				_choose_rescue(false)
		return
	if player_hp <= 0.0:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		match ke.keycode:
			KEY_TAB, KEY_R:
				cycle_target()
			KEY_F:
				fire_phaser()
			KEY_1:
				fire_stun_pulse()
			KEY_2:
				use_hypospray()
			KEY_SPACE:
				if not _player_on_ladder():
					wait_beat()
			KEY_E:
				trigger_nearby_interactable()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			fire_phaser()
		elif DisplayServer.get_name() != "headless":
			if is_inside_tree() and get_viewport() != null:
				get_viewport().gui_release_focus()
			var pcam := player.get_node_or_null("Head/Camera3D") as Camera3D if player != null else null
			if pcam != null and not pcam.current:
				pcam.make_current()
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _player_on_ladder() -> bool:
	if player == null:
		return false
	var lc: Variant = player.get("ladder_count")
	return lc != null and int(lc) > 0


func _physics_process(delta: float) -> void:
	if not active or player == null:
		return
	if not dialogue_open:
		step_simulation(delta)
		_update_nearby_interactable()
	_step_beam_fx(delta)
	_update_hud(delta)


func step_simulation(delta: float) -> void:
	if player == null:
		return
	var cur_pos := _player_local_pos()
	var move_vec := Vector2(cur_pos.x - _last_player_pos.x, cur_pos.z - _last_player_pos.z)
	_last_player_pos = cur_pos
	var walked_m := move_vec.length()
	var beat_step := minf(_queued_action_beats, maxf(delta, 0.016) * 4.5)
	_queued_action_beats = maxf(0.0, _queued_action_beats - beat_step)
	_advance_clock(walked_m, beat_step, delta)


## Deterministic step entrypoint for headless verification without frame delta jitter.
func step_manual(walked_m: float, extra_beats: float = 0.0) -> void:
	if player != null:
		_last_player_pos = _player_local_pos()
	_queued_action_beats = maxf(0.0, _queued_action_beats + extra_beats)
	var beat_step := _queued_action_beats
	_queued_action_beats = 0.0
	_advance_clock(maxf(0.0, walked_m), beat_step, 0.016)


func _advance_clock(walked_m: float, beat_step: float, real_delta: float) -> void:
	if player == null or player_hp <= 0.0:
		last_action_dt = 0.0
		return

	var p_pos := _player_local_pos()
	var p_cell := spawner.local_to_cell(p_pos) if spawner != null else Vector3i.ZERO

	var los_cache := {}
	var any_alive := false
	var any_alerted := false
	for a: AwayActorRef in actors:
		if not is_instance_valid(a) or not a.is_alive():
			continue
		any_alive = true
		var same_deck := absf(a.position.y - p_pos.y) < 1.8
		var los := same_deck and _has_line_of_sight(a.aim_local_pos(), p_pos + Vector3(0.0, 1.15, 0.0))
		los_cache[a] = los
		if a.state == AwayActorRef.State.IDLE and los and a.position.distance_to(p_pos) <= 13.5:
			a.state = AwayActorRef.State.ENGAGE
			a.fire_charge = 0.35
		if a.is_alerted():
			any_alerted = true

	var prev_tactical := tactical_active
	tactical_active = any_alerted
	if tactical_active != prev_tactical:
		tactical_state_changed.emit(tactical_active)
		if tactical_active and not _tactical_hint_shown:
			_tactical_hint_shown = true
			_set_feedback("TACTICAL TIME: WORLD MOVES WHEN YOU MOVE OR ACT · [TAB] LOCK · [LMB/F] FIRE", 5.5)

	if not any_alive and not _all_cleared_emitted and not actors.is_empty():
		_all_cleared_emitted = true
		all_hostiles_down.emit()

	var cell_len := spawner.cell_m if spawner != null else 1.5
	var action_dt := 0.0
	if tactical_active:
		action_dt = (walked_m / maxf(0.5, cell_len)) + beat_step
	else:
		action_dt = real_delta + beat_step
	last_action_dt = action_dt

	if action_dt > 0.0001:
		turn_count += action_dt
		stun_cd = maxf(0.0, stun_cd - action_dt)
		hypo_cd = maxf(0.0, hypo_cd - action_dt)
		shield_regen_delay = maxf(0.0, shield_regen_delay - action_dt)
		player_energy = minf(player_max_energy, player_energy + action_dt * 12.0)
		if shield_regen_delay <= 0.0:
			player_shield = minf(player_max_shield, player_shield + action_dt * 6.0)

	if action_dt > 0.0001:
		_step_bolts(action_dt, p_pos + Vector3(0.0, 1.05, 0.0))

	var occupied := {}
	for a: AwayActorRef in actors:
		if is_instance_valid(a) and a.is_alive():
			occupied[a.grid_cell] = true

	for a: AwayActorRef in actors:
		if not is_instance_valid(a) or not a.is_alive():
			continue
		var has_los := bool(los_cache.get(a, true))
		occupied.erase(a.grid_cell)
		var res := a.advance_action_time(action_dt, p_pos, p_cell, spawner, has_los, occupied)
		occupied[a.grid_cell] = true
		if bool(res.get("fired", false)):
			_spawn_bolt(res["origin"] as Vector3, res["target"] as Vector3, float(res.get("damage", 10.0)))
			_play_sfx("laser_2", -11.0, 1.15)

	_ensure_valid_lock()


func _update_nearby_interactable() -> void:
	nearby_interactable = null
	if player == null:
		return
	var p_pos := _player_local_pos()
	var best_dist := INF
	for item: AwayInteractableRef in interactables:
		if not is_instance_valid(item) or not item.is_interactable():
			continue
		if absf(item.position.y - p_pos.y) > 1.8:
			continue
		var d := p_pos.distance_to(item.position)
		if d <= item.interact_radius and d < best_dist:
			best_dist = d
			nearby_interactable = item


func trigger_nearby_interactable() -> bool:
	if nearby_interactable == null or not is_instance_valid(nearby_interactable):
		return false
	interactable_activated.emit(nearby_interactable)
	return true


func current_player_deck() -> int:
	if player == null or spawner == null:
		return 0
	return spawner.local_to_cell(_player_local_pos()).z


func living_enemies_on_deck(deck: int) -> int:
	var n := 0
	for a: AwayActorRef in actors:
		if is_instance_valid(a) and a.is_alive() and a.grid_cell.z == deck:
			n += 1
	return n


func set_objective(text: String) -> void:
	objective_text = text
	if _obj_label != null:
		_obj_label.text = text


func set_crew_roster(roster: Array[Dictionary]) -> void:
	crew_roster = roster.duplicate(true)
	_refresh_crew_slots()


func _refresh_crew_slots() -> void:
	for i in _crew_slots.size():
		var slot: Dictionary = _crew_slots[i]
		var name_lbl: Label = slot["name"]
		var role_lbl: Label = slot["role"]
		var portrait: NpcPortrait = slot["portrait"]
		var panel: PanelContainer = slot["panel"]
		var style: StyleBoxFlat = slot["style"]
		if i < crew_roster.size():
			var member: Dictionary = crew_roster[i]
			name_lbl.text = String(member.get("short_name", member.get("name", "CREW")))
			role_lbl.text = String(member.get("role_tag", "ACTIVE"))
			role_lbl.add_theme_color_override("font_color", SpaceUI.COL_CYAN_HI)
			style.border_color = SpaceUI.COL_CYAN if i == 0 else SpaceUI.COL_AMBER
			portrait.visible = true
			if member.has("profile") and (member["profile"] is Dictionary):
				portrait.set_profile(member["profile"] as Dictionary, String(member.get("faction", "TERRAN")))
				portrait.set_expression("pleased")
			panel.modulate = Color.WHITE
		else:
			name_lbl.text = "BERTH %d" % (i + 1)
			role_lbl.text = "EMPTY"
			role_lbl.add_theme_color_override("font_color", SpaceUI.COL_TEXT_DIM)
			style.border_color = SpaceUI.COL_BORDER
			portrait.visible = false
			panel.modulate = Color(0.75, 0.78, 0.84, 0.72)


func show_rescue_dialogue(profile: Dictionary, on_choice: Callable) -> void:
	_rescue_callback = on_choice
	dialogue_open = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _rescue_backdrop != null:
		if _rescue_portrait != null and not profile.is_empty():
			_rescue_portrait.set_profile(profile, "TERRAN")
			_rescue_portrait.set_expression("stern")
		_rescue_backdrop.visible = true


func _choose_rescue(recruit_captain: bool) -> void:
	if not dialogue_open:
		return
	dialogue_open = false
	if _rescue_backdrop != null:
		_rescue_backdrop.visible = false
	if _downed_overlay != null:
		_downed_overlay.visible = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_play_sfx("chime", -8.0, 1.0, true)
	if _rescue_callback.is_valid():
		var cb := _rescue_callback
		_rescue_callback = Callable()
		cb.call(recruit_captain)


func _ensure_valid_lock() -> void:
	if locked_target != null and is_instance_valid(locked_target) and locked_target.is_alive():
		return
	locked_target = _pick_best_target(false)


func cycle_target() -> AwayActorRef:
	var p_pos := _player_local_pos()
	var same_deck: Array = []
	var all_alive: Array = []
	for a: AwayActorRef in actors:
		if is_instance_valid(a) and a.is_alive():
			all_alive.append(a)
			if absf(a.position.y - p_pos.y) <= 1.8:
				same_deck.append(a)
	var candidates: Array = same_deck if not same_deck.is_empty() else all_alive
	if candidates.is_empty():
		locked_target = null
		return null
	if locked_target == null or not candidates.has(locked_target):
		locked_target = _pick_best_target(false)
		if locked_target == null or not candidates.has(locked_target):
			locked_target = candidates[0]
		_play_sfx("select", -10.0, 1.0, true)
		_set_feedback("LOCKED: %s" % locked_target.display_name)
		return locked_target
	var idx := candidates.find(locked_target)
	locked_target = candidates[(idx + 1) % candidates.size()]
	_play_sfx("select", -10.0, 1.0, true)
	_set_feedback("LOCKED: %s" % locked_target.display_name)
	return locked_target


func _pick_best_target(require_los: bool) -> AwayActorRef:
	if player == null:
		return null
	var p_pos := _player_local_pos()
	var cam := player.get_node_or_null("Head/Camera3D") as Camera3D
	var fwd := -player.transform.basis.z
	if cam != null:
		fwd = -cam.global_transform.basis.z
	var best: AwayActorRef = null
	var best_score := INF
	for a: AwayActorRef in actors:
		if not is_instance_valid(a) or not a.is_alive():
			continue
		var to_a := a.aim_local_pos() - (p_pos + Vector3(0.0, 1.35, 0.0))
		var dist := to_a.length()
		if dist > PHASER_RANGE_M:
			continue
		if require_los and (absf(a.position.y - p_pos.y) > 1.8 or not _has_line_of_sight(p_pos + Vector3(0.0, 1.35, 0.0), a.aim_local_pos())):
			continue
		var align := 1.0 - clampf(fwd.dot(to_a.normalized()), -1.0, 1.0)
		var score := dist + align * 8.0
		if score < best_score:
			best_score = score
			best = a
	return best


func fire_phaser() -> Dictionary:
	if player == null or player_hp <= 0.0:
		return {"ok": false, "reason": "downed"}
	if player_energy < PHASER_COST:
		_play_sfx("warn", -10.0, 1.0, true)
		_set_feedback("LOW PHASER ENERGY")
		return {"ok": false, "reason": "low_energy"}

	var target := locked_target
	if target == null or not is_instance_valid(target) or not target.is_alive():
		target = _pick_best_target(true)
		locked_target = target
	if target == null:
		_play_sfx("warn", -12.0, 1.0, true)
		_set_feedback("NO TARGET IN SIGHT")
		return {"ok": false, "reason": "no_target"}

	var p_pos := _player_local_pos()
	var origin := p_pos + Vector3(0.0, 1.32, 0.0)
	var aim_pt := target.aim_local_pos()
	if origin.distance_to(aim_pt) > PHASER_RANGE_M or absf(target.position.y - p_pos.y) > 1.8 or not _has_line_of_sight(origin, aim_pt):
		var alt := _pick_best_target(true)
		if alt == null:
			_play_sfx("warn", -12.0, 1.0, true)
			_set_feedback("LINE OF SIGHT BLOCKED")
			return {"ok": false, "reason": "blocked"}
		target = alt
		locked_target = alt
		aim_pt = target.aim_local_pos()

	player_energy -= PHASER_COST
	var prev_shd := target.shield
	var dmg_res := target.apply_damage(PHASER_DAMAGE, 0.0)
	_spawn_beam(origin + Vector3(0.0, -0.08, 0.0), aim_pt, Color(0.28, 0.94, 1.0))
	_play_sfx("laser_0", -9.0, 1.05)
	_queued_action_beats += 1.0

	var pop_txt := "-%.0f" % PHASER_DAMAGE
	var pop_col := SpaceUI.COL_CYAN_HI if float(dmg_res.get("shield_dmg", 0.0)) > 0.0 else SpaceUI.COL_AMBER_HI
	if prev_shd > 0.0 and target.shield <= 0.0:
		pop_txt = "SHIELD BREAK! -%.0f" % PHASER_DAMAGE
	if bool(dmg_res.get("downed", false)):
		_play_sfx("impact", -9.0, 0.9)
		_spawn_popup(aim_pt + Vector3(0.0, 0.35, 0.0), "DOWN!", SpaceUI.COL_GREEN)
		_set_feedback("%s NEUTRALIZED" % target.display_name.to_upper())
		_ensure_valid_lock()
	else:
		_spawn_popup(aim_pt + Vector3(0.0, 0.35, 0.0), pop_txt, pop_col)
		_set_feedback("PHASER HIT (-%.0f)" % PHASER_DAMAGE)
	return {"ok": true, "target": target, "damage": dmg_res}


func fire_stun_pulse() -> Dictionary:
	if player == null or player_hp <= 0.0:
		return {"ok": false, "reason": "downed"}
	if stun_cd > 0.01:
		_play_sfx("warn", -12.0, 1.0, true)
		_set_feedback("STUN RECHARGING (%.1fT)" % stun_cd)
		return {"ok": false, "reason": "cooldown"}
	if player_energy < STUN_COST:
		_play_sfx("warn", -10.0, 1.0, true)
		_set_feedback("LOW PHASER ENERGY")
		return {"ok": false, "reason": "low_energy"}

	var target := locked_target
	if target == null or not is_instance_valid(target) or not target.is_alive():
		target = _pick_best_target(true)
		locked_target = target
	if target == null:
		_play_sfx("warn", -12.0, 1.0, true)
		_set_feedback("NO TARGET IN SIGHT")
		return {"ok": false, "reason": "no_target"}

	var p_pos := _player_local_pos()
	var origin := p_pos + Vector3(0.0, 1.32, 0.0)
	var aim_pt := target.aim_local_pos()
	if origin.distance_to(aim_pt) > PHASER_RANGE_M or absf(target.position.y - p_pos.y) > 1.8 or not _has_line_of_sight(origin, aim_pt):
		var alt := _pick_best_target(true)
		if alt == null:
			_play_sfx("warn", -12.0, 1.0, true)
			_set_feedback("LINE OF SIGHT BLOCKED")
			return {"ok": false, "reason": "blocked"}
		target = alt
		locked_target = alt
		aim_pt = target.aim_local_pos()

	player_energy -= STUN_COST
	stun_cd = STUN_COOLDOWN
	var dmg_res := target.apply_damage(STUN_DAMAGE, STUN_TURNS)
	_spawn_beam(origin + Vector3(0.0, -0.08, 0.0), aim_pt, Color(0.95, 0.72, 0.22))
	_play_sfx("probe", -7.0, 1.2)
	_queued_action_beats += 1.0
	_spawn_popup(aim_pt + Vector3(0.0, 0.35, 0.0), "STUNNED!", SpaceUI.COL_AMBER_HI)
	_set_feedback("STUN PULSE: %s STUNNED (2T)" % target.display_name.to_upper())
	if bool(dmg_res.get("downed", false)):
		_ensure_valid_lock()
	return {"ok": true, "target": target, "damage": dmg_res}


func use_hypospray() -> Dictionary:
	if player_hp <= 0.0:
		return {"ok": false, "reason": "downed"}
	if hypo_cd > 0.01:
		_play_sfx("warn", -12.0, 1.0, true)
		_set_feedback("HYPOSPRAY COOLING (%.1fT)" % hypo_cd)
		return {"ok": false, "reason": "cooldown"}
	if player_hp >= player_max_hp:
		_set_feedback("VITALS AT 100%")
		return {"ok": false, "reason": "full_hp"}

	var before := player_hp
	player_hp = minf(player_max_hp, player_hp + HYPO_HEAL)
	hypo_cd = HYPO_COOLDOWN
	_queued_action_beats += 1.0
	var gained := player_hp - before
	_play_sfx("chime", -8.0, 1.1, true)
	_set_feedback("HYPOSPRAY +%.0f HP" % gained)
	return {"ok": true, "healed": gained}


func wait_beat() -> void:
	if player_hp <= 0.0:
		return
	_queued_action_beats += 1.0
	_play_sfx("select", -14.0, 0.85, true)
	_set_feedback("WAIT (+1 TURN BEAT)")


func _spawn_bolt(origin: Vector3, target: Vector3, dmg: float) -> void:
	var dir := (target - origin).normalized()
	var start_pos := origin + dir * 0.45
	var bolt_root := Node3D.new()
	var up_ref := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	bolt_root.transform = Transform3D(Basis.looking_at(dir, up_ref), start_pos)

	var outer := MeshInstance3D.new()
	var obm := BoxMesh.new()
	obm.size = Vector3(0.08, 0.08, 0.48)
	outer.mesh = obm
	var omat := StandardMaterial3D.new()
	omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	omat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	omat.albedo_color = Color(1.0, 0.24, 0.14, 0.82)
	outer.material_override = omat
	bolt_root.add_child(outer)

	var core := MeshInstance3D.new()
	var cbm := BoxMesh.new()
	cbm.size = Vector3(0.036, 0.036, 0.40)
	core.mesh = cbm
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = Color(1.0, 0.86, 0.56)
	core.material_override = cmat
	bolt_root.add_child(core)

	if interior_root != null and is_instance_valid(interior_root):
		interior_root.add_child(bolt_root)
	else:
		add_child(bolt_root)
	bolts.append({
		"pos": start_pos,
		"dir": dir,
		"damage": dmg,
		"life_turns": 4.0,
		"node": bolt_root,
	})


func _step_bolts(action_dt: float, player_torso: Vector3) -> void:
	var cell_len := spawner.cell_m if spawner != null else 1.5
	var bolt_speed := cell_len * 2.8
	var keep: Array[Dictionary] = []
	for b: Dictionary in bolts:
		var pos: Vector3 = b["pos"]
		var dir: Vector3 = b["dir"]
		var next_pos := pos + dir * bolt_speed * action_dt
		b["life_turns"] = float(b["life_turns"]) - action_dt
		if float(b["life_turns"]) <= 0.0:
			_free_node(b.get("node"))
			continue
		if _hits_wall(pos, next_pos):
			_free_node(b.get("node"))
			continue
		if _segment_point_distance(pos, next_pos, player_torso) <= BOLT_HIT_RADIUS_M:
			apply_player_damage(float(b["damage"]))
			_free_node(b.get("node"))
			continue
		b["pos"] = next_pos
		var node: Node3D = b.get("node") as Node3D
		if node != null and is_instance_valid(node):
			node.position = next_pos
		keep.append(b)
	bolts = keep


func apply_player_damage(amount: float) -> void:
	if player_hp <= 0.0:
		return
	shield_regen_delay = 2.5
	_damage_flash_t = 0.35
	_play_sfx("impact", -8.0, 1.0)
	var rem := maxf(0.0, amount)
	var s_hit := minf(player_shield, rem)
	player_shield -= s_hit
	rem -= s_hit
	player_hp = maxf(0.0, player_hp - rem)
	_set_feedback("HIT! -%.0f" % amount)
	if player_hp <= 0.0 and not _player_down_emitted:
		_player_down_emitted = true
		_play_sfx("warn", -6.0, 0.8, true)
		player_downed.emit()


func _spawn_beam(from_pos: Vector3, to_pos: Vector3, col: Color) -> void:
	var diff := to_pos - from_pos
	var dist := diff.length()
	if dist < 0.05:
		return
	var root_fx := Node3D.new()
	var outer := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.075, 0.075, dist)
	outer.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(col.r, col.g, col.b, 0.85)
	outer.material_override = mat
	root_fx.add_child(outer)

	var core := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.028, 0.028, dist)
	core.mesh = cm
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = Color(1.0, 0.98, 0.95)
	core.material_override = cmat
	root_fx.add_child(core)

	if interior_root != null and is_instance_valid(interior_root):
		interior_root.add_child(root_fx)
	else:
		add_child(root_fx)
	var dir := diff / dist
	var up_ref := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	root_fx.transform = Transform3D(Basis.looking_at(dir, up_ref), (from_pos + to_pos) * 0.5)
	_beam_fx.append({"node": root_fx, "mat": mat, "t": 0.18})


func _step_beam_fx(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for fx: Dictionary in _beam_fx:
		var t := float(fx["t"]) - delta
		var mi: Node = fx.get("node")
		if t <= 0.0 or mi == null or not is_instance_valid(mi):
			_free_node(mi)
			continue
		fx["t"] = t
		var mat: StandardMaterial3D = fx["mat"]
		mat.albedo_color.a = clampf(t / 0.18, 0.0, 1.0)
		keep.append(fx)
	_beam_fx = keep


func _spawn_popup(world_pos: Vector3, text: String, col: Color) -> void:
	if _hud_layer == null:
		return
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = text
	lbl.add_theme_font_override("font", SpaceUI.font_header())
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", col)
	_hud_layer.add_child(lbl)
	_popups.append({"world": world_pos, "label": lbl, "t": 0.65, "max_t": 0.65})


func _play_sfx(sound: String, vol_db: float = -8.0, pitch: float = 1.0, is_ui: bool = false) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx == null:
		return
	if is_ui and sfx.has_method("ui"):
		sfx.ui(sound, vol_db)
	elif sfx.has_method("play"):
		sfx.play(sound, vol_db, pitch)


func _has_line_of_sight(from_pos: Vector3, to_pos: Vector3) -> bool:
	if player == null or not player.is_inside_tree():
		return true
	var w3d := player.get_world_3d()
	if w3d == null or w3d.direct_space_state == null:
		return true
	var q := PhysicsRayQueryParameters3D.create(_to_world_pos(from_pos), _to_world_pos(to_pos), los_collision_mask)
	if player is CollisionObject3D:
		q.exclude = [(player as CollisionObject3D).get_rid()]
	var hit := w3d.direct_space_state.intersect_ray(q)
	return hit.is_empty()


func _hits_wall(from_pos: Vector3, to_pos: Vector3) -> bool:
	return not _has_line_of_sight(from_pos, to_pos)


static func _segment_point_distance(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.00001:
		return a.distance_to(p)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return (a + ab * t).distance_to(p)


static func _free_node(n: Variant) -> void:
	if n is Node and is_instance_valid(n):
		(n as Node).queue_free()


func _set_feedback(msg: String, duration: float = 2.2) -> void:
	_feedback_timer = duration
	if _feedback_label != null:
		_feedback_label.text = msg


static func _ignore_mouse_recursive(ctrl: Control) -> void:
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in ctrl.get_children():
		if ch is Control:
			_ignore_mouse_recursive(ch as Control)


# --- Tactical HUD ------------------------------------------------------------------------------------------------

func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "AwayCombatHUD"
	add_child(_hud_layer)

	_damage_flash = ColorRect.new()
	_damage_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_flash.color = Color(0.95, 0.14, 0.12, 0.0)
	_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_damage_flash)

	# Top tactical clock pill (anchor-centered so it fits cleanly at 854x480 handheld & 1080p)
	_pill_panel = PanelContainer.new()
	_pill_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_pill_panel.offset_left = -155
	_pill_panel.offset_right = 155
	_pill_panel.offset_top = 14
	_pill_panel.offset_bottom = 48
	_pill_style = StyleBoxFlat.new()
	_pill_style.bg_color = SpaceUI.COL_BG_HUD
	_pill_style.border_color = SpaceUI.COL_AMBER
	_pill_style.set_border_width_all(2)
	_pill_style.set_corner_radius_all(4)
	_pill_panel.add_theme_stylebox_override("panel", _pill_style)
	_hud_layer.add_child(_pill_panel)

	_pill_label = Label.new()
	_pill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pill_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pill_label.add_theme_font_override("font", SpaceUI.font_header())
	_pill_label.add_theme_font_size_override("font_size", 13)
	_pill_panel.add_child(_pill_label)
	_ignore_mouse_recursive(_pill_panel)

	# Top-left objective tracker
	_obj_panel = PanelContainer.new()
	_obj_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_obj_panel.offset_left = 18
	_obj_panel.offset_right = 285
	_obj_panel.offset_top = 14
	_obj_panel.offset_bottom = 78
	var ostyle := StyleBoxFlat.new()
	ostyle.bg_color = SpaceUI.COL_BG_HUD
	ostyle.border_color = SpaceUI.COL_CYAN
	ostyle.set_border_width_all(1)
	ostyle.border_width_left = 4
	_obj_panel.add_theme_stylebox_override("panel", ostyle)
	_hud_layer.add_child(_obj_panel)

	var ov := VBoxContainer.new()
	_obj_panel.add_child(ov)
	var otitle := Label.new()
	otitle.text = "AWAY OBJECTIVE"
	otitle.add_theme_font_override("font", SpaceUI.font_header())
	otitle.add_theme_font_size_override("font_size", 11)
	otitle.add_theme_color_override("font_color", SpaceUI.COL_CYAN_HI)
	ov.add_child(otitle)
	_obj_label = Label.new()
	_obj_label.text = objective_text
	_obj_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_obj_label.add_theme_font_override("font", SpaceUI.font_body_bold())
	_obj_label.add_theme_font_size_override("font_size", 13)
	_obj_label.add_theme_color_override("font_color", SpaceUI.COL_TEXT)
	ov.add_child(_obj_label)
	_ignore_mouse_recursive(_obj_panel)

	# Bottom-left player card
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	card.offset_left = 18
	card.offset_right = 338
	card.offset_top = -158
	card.offset_bottom = -18
	var cstyle := StyleBoxFlat.new()
	cstyle.bg_color = SpaceUI.COL_BG_HUD
	cstyle.border_color = SpaceUI.COL_BORDER_HI
	cstyle.set_border_width_all(2)
	cstyle.border_width_left = 5
	card.add_theme_stylebox_override("panel", cstyle)
	_hud_layer.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	card.add_child(vbox)

	_status_label = Label.new()
	_status_label.text = "ENSIGN // BOARDING TEAM"
	_status_label.add_theme_font_override("font", SpaceUI.font_header())
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", SpaceUI.COL_AMBER)
	vbox.add_child(_status_label)

	_shield_bar = _make_bar("SHIELD", SpaceUI.COL_CYAN)
	vbox.add_child(_shield_bar)
	_hp_bar = _make_bar("HEALTH", SpaceUI.COL_RED)
	vbox.add_child(_hp_bar)
	_energy_bar = _make_bar("PHASER", SpaceUI.COL_AMBER)
	vbox.add_child(_energy_bar)

	_hotbar_label = Label.new()
	_hotbar_label.add_theme_font_override("font", SpaceUI.font_body())
	_hotbar_label.add_theme_font_size_override("font_size", 11)
	_hotbar_label.add_theme_color_override("font_color", SpaceUI.COL_BODY)
	vbox.add_child(_hotbar_label)
	_ignore_mouse_recursive(card)

	# Bottom-right 4-Slot Crew Portrait HUD
	_crew_bar = HBoxContainer.new()
	_crew_bar.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_crew_bar.offset_left = -346
	_crew_bar.offset_right = -18
	_crew_bar.offset_top = -124
	_crew_bar.offset_bottom = -18
	_crew_bar.add_theme_constant_override("separation", 6)
	_hud_layer.add_child(_crew_bar)

	_crew_slots.clear()
	for i in 4:
		var slot_panel := PanelContainer.new()
		slot_panel.custom_minimum_size = Vector2(76, 102)
		var sstyle := StyleBoxFlat.new()
		sstyle.bg_color = SpaceUI.COL_BG_HUD
		sstyle.border_color = SpaceUI.COL_BORDER
		sstyle.set_border_width_all(2)
		slot_panel.add_theme_stylebox_override("panel", sstyle)
		_crew_bar.add_child(slot_panel)

		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", 2)
		slot_panel.add_child(sv)

		var port := NpcPortrait.new()
		port.custom_minimum_size = Vector2(68, 60)
		port.comms_frame = false
		port.live_tx = false
		sv.add_child(port)

		var n_lbl := Label.new()
		n_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n_lbl.add_theme_font_override("font", SpaceUI.font_header())
		n_lbl.add_theme_font_size_override("font_size", 11)
		n_lbl.add_theme_color_override("font_color", SpaceUI.COL_TEXT)
		sv.add_child(n_lbl)

		var r_lbl := Label.new()
		r_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		r_lbl.add_theme_font_override("font", SpaceUI.font_body())
		r_lbl.add_theme_font_size_override("font_size", 11)
		sv.add_child(r_lbl)

		_crew_slots.append({
			"panel": slot_panel,
			"style": sstyle,
			"portrait": port,
			"name": n_lbl,
			"role": r_lbl,
		})
	_ignore_mouse_recursive(_crew_bar)

	# Center crosshair (mouse-transparent so clicking captures immediately!)
	var cross := Label.new()
	cross.text = "+"
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.offset_left = -8
	cross.offset_right = 8
	cross.offset_top = -12
	cross.offset_bottom = 12
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.add_theme_font_size_override("font_size", 18)
	cross.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.55))
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(cross)

	_interact_panel = PanelContainer.new()
	_interact_panel.visible = false
	_interact_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_interact_panel.offset_left = -210
	_interact_panel.offset_right = 210
	_interact_panel.offset_top = -148
	_interact_panel.offset_bottom = -112
	var istyle := StyleBoxFlat.new()
	istyle.bg_color = SpaceUI.COL_BG_DARK
	istyle.border_color = SpaceUI.COL_AMBER
	istyle.set_border_width_all(2)
	_interact_panel.add_theme_stylebox_override("panel", istyle)
	_hud_layer.add_child(_interact_panel)

	_interact_label = Label.new()
	_interact_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_interact_label.add_theme_font_override("font", SpaceUI.font_header())
	_interact_label.add_theme_font_size_override("font_size", 14)
	_interact_label.add_theme_color_override("font_color", SpaceUI.COL_AMBER_HI)
	_interact_panel.add_child(_interact_label)
	_ignore_mouse_recursive(_interact_panel)

	_feedback_label = Label.new()
	_feedback_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_feedback_label.offset_left = -240
	_feedback_label.offset_right = 240
	_feedback_label.offset_top = -102
	_feedback_label.offset_bottom = -70
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.add_theme_font_override("font", SpaceUI.font_header())
	_feedback_label.add_theme_font_size_override("font_size", 15)
	_feedback_label.add_theme_color_override("font_color", SpaceUI.COL_CYAN_HI)
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_feedback_label)

	# Target lock bracket
	_target_bracket = PanelContainer.new()
	_target_bracket.visible = false
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = Color(0.08, 0.09, 0.12, 0.78)
	tstyle.border_color = SpaceUI.COL_RED
	tstyle.set_border_width_all(2)
	_target_bracket.add_theme_stylebox_override("panel", tstyle)
	_hud_layer.add_child(_target_bracket)

	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 3)
	_target_bracket.add_child(tv)
	_target_name_lbl = Label.new()
	_target_name_lbl.add_theme_font_override("font", SpaceUI.font_header())
	_target_name_lbl.add_theme_font_size_override("font_size", 12)
	_target_name_lbl.add_theme_color_override("font_color", SpaceUI.COL_TEXT)
	tv.add_child(_target_name_lbl)
	_target_stats_lbl = Label.new()
	_target_stats_lbl.add_theme_font_override("font", SpaceUI.font_body())
	_target_stats_lbl.add_theme_font_size_override("font_size", 11)
	_target_stats_lbl.add_theme_color_override("font_color", SpaceUI.COL_AMBER_HI)
	tv.add_child(_target_stats_lbl)
	_target_charge_bar = _make_bar("AIM", SpaceUI.COL_RED)
	_target_charge_bar.custom_minimum_size = Vector2(160, 12)
	tv.add_child(_target_charge_bar)
	_ignore_mouse_recursive(_target_bracket)

	_build_rescue_modal()
	_build_downed_overlay()


func _build_downed_overlay() -> void:
	_downed_overlay = ColorRect.new()
	_downed_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_downed_overlay.color = Color(0.14, 0.02, 0.03, 0.68)
	_downed_overlay.visible = false
	_hud_layer.add_child(_downed_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_downed_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(460, 150)
	var style := StyleBoxFlat.new()
	style.bg_color = SpaceUI.COL_BG_DARK
	style.border_color = SpaceUI.COL_RED
	style.set_border_width_all(2)
	style.border_width_left = 6
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", style)
	center.add_child(card)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var title := Label.new()
	title.text = "AWAY TEAM DOWNED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", SpaceUI.font_header())
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", SpaceUI.COL_RED)
	box.add_child(title)

	var sub := Label.new()
	sub.text = "SUIT BREACHED — PRESS [F9] TO RETRY BOARDING"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_override("font", SpaceUI.font_body_bold())
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", SpaceUI.COL_AMBER_HI)
	box.add_child(sub)

	_ignore_mouse_recursive(_downed_overlay)


func _build_rescue_modal() -> void:
	_rescue_backdrop = ColorRect.new()
	_rescue_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rescue_backdrop.color = Color(0.03, 0.04, 0.06, 0.78)
	_rescue_backdrop.visible = false
	_hud_layer.add_child(_rescue_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rescue_backdrop.add_child(center)

	var modal := PanelContainer.new()
	modal.custom_minimum_size = Vector2(620, 290)
	var mstyle := StyleBoxFlat.new()
	mstyle.bg_color = SpaceUI.COL_BG_DARK
	mstyle.border_color = SpaceUI.COL_AMBER
	mstyle.set_border_width_all(2)
	mstyle.border_width_left = 6
	modal.add_theme_stylebox_override("panel", mstyle)
	center.add_child(modal)

	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 12)
	modal.add_child(mv)

	var hdr := Label.new()
	hdr.text = "BRIDGE RESCUE // CAPT. MARA SATO (FREE TRADER BEOWULF)"
	hdr.add_theme_font_override("font", SpaceUI.font_header())
	hdr.add_theme_font_size_override("font_size", 16)
	hdr.add_theme_color_override("font_color", SpaceUI.COL_AMBER)
	mv.add_child(hdr)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	mv.add_child(row)

	_rescue_portrait = NpcPortrait.new()
	_rescue_portrait.custom_minimum_size = Vector2(116, 116)
	_rescue_portrait.live_tx = true
	row.add_child(_rescue_portrait)

	_rescue_body = Label.new()
	_rescue_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rescue_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rescue_body.text = "\"That saucer burned out our jump core and dropped shields in one pass. The crew took the escape pods, and Freeport scavengers moved in before Coalition patrol arrived.\n\nI can't do this anymore, Ensign. You saved my life, the bank is already circling, and she's yours as legal salvage if you want her.\""
	_rescue_body.add_theme_font_override("font", SpaceUI.font_body())
	_rescue_body.add_theme_font_size_override("font_size", 14)
	_rescue_body.add_theme_color_override("font_color", SpaceUI.COL_TEXT)
	row.add_child(_rescue_body)

	var btn1 := Button.new()
	btn1.text = "[1] ACCEPT BEOWULF SALVAGE & RECRUIT CAPT. SATO (ENG +1, LIA +1)"
	btn1.pressed.connect(func() -> void: _choose_rescue(true))
	mv.add_child(btn1)

	var btn2 := Button.new()
	btn2.text = "[2] ACCEPT BEOWULF SALVAGE ONLY"
	btn2.pressed.connect(func() -> void: _choose_rescue(false))
	mv.add_child(btn2)


func _make_bar(prefix: String, fill_col: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(280, 16)
	bar.max_value = 100.0
	bar.value = 100.0
	bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = SpaceUI.COL_WELL
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill_col
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	var lbl := Label.new()
	lbl.text = prefix
	lbl.offset_left = 6
	lbl.add_theme_font_override("font", SpaceUI.font_body_bold())
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", SpaceUI.COL_TEXT)
	bar.add_child(lbl)
	return bar


func _update_hud(delta: float) -> void:
	if _hud_layer == null:
		return
	if _damage_flash_t > 0.0:
		_damage_flash_t = maxf(0.0, _damage_flash_t - delta)
		_damage_flash.color.a = clampf(_damage_flash_t / 0.35, 0.0, 1.0) * 0.34
	elif _damage_flash != null:
		_damage_flash.color.a = 0.0

	if _feedback_timer > 0.0:
		_feedback_timer = maxf(0.0, _feedback_timer - delta)
		if _feedback_timer <= 0.0 and _feedback_label != null:
			_feedback_label.text = ""

	if _downed_overlay != null:
		_downed_overlay.visible = player_hp <= 0.0

	if player_hp <= 0.0:
		_pill_label.text = "DOWNED — PRESS [F9] TO RETRY"
		_pill_style.border_color = SpaceUI.COL_RED
		_pill_label.add_theme_color_override("font_color", SpaceUI.COL_RED)
	elif tactical_active:
		if last_action_dt > 0.002:
			_pill_label.text = "TACTICAL · ADVANCING (T%.1f)" % turn_count
			_pill_style.border_color = SpaceUI.COL_CYAN
			_pill_label.add_theme_color_override("font_color", SpaceUI.COL_CYAN_HI)
		else:
			_pill_label.text = "TACTICAL · PAUSED (T%.1f)" % turn_count
			_pill_style.border_color = SpaceUI.COL_AMBER
			_pill_label.add_theme_color_override("font_color", SpaceUI.COL_AMBER_HI)
	else:
		_pill_label.text = "DECK %d CLEAR — REAL-TIME" % (current_player_deck() + 1)
		_pill_style.border_color = SpaceUI.COL_GREEN
		_pill_label.add_theme_color_override("font_color", SpaceUI.COL_GREEN)

	_shield_bar.max_value = player_max_shield
	_shield_bar.value = player_shield
	_hp_bar.max_value = player_max_hp
	_hp_bar.value = player_hp
	_energy_bar.max_value = player_max_energy
	_energy_bar.value = player_energy

	var stun_txt := "READY" if stun_cd <= 0.01 else "%.1fT" % stun_cd
	var hypo_txt := "READY" if hypo_cd <= 0.01 else "%.1fT" % hypo_cd
	_hotbar_label.text = "[LMB/F] Phaser [1] Stun:%s [2] Hypo:%s [Tab] Lock [Space] Wait [E] Use" % [stun_txt, hypo_txt]

	if _interact_panel != null:
		var on_ladder := player is PlayerController and (player as PlayerController).ladder_count > 0
		if on_ladder and not dialogue_open:
			_interact_panel.visible = true
			_interact_label.text = "[SPACE] CLIMB UP  ·  [C] CLIMB DOWN"
		elif nearby_interactable != null and is_instance_valid(nearby_interactable) and not dialogue_open:
			_interact_panel.visible = true
			_interact_label.text = "[E] %s" % nearby_interactable.get_prompt()
		else:
			_interact_panel.visible = false

	var cam := player.get_node_or_null("Head/Camera3D") as Camera3D if player != null else null
	if _target_bracket != null:
		if locked_target != null and is_instance_valid(locked_target) and locked_target.is_alive() and cam != null:
			var aim_pos := locked_target.aim_world_pos()
			if not cam.is_position_behind(aim_pos):
				var sp := cam.unproject_position(aim_pos)
				_target_bracket.visible = true
				_target_bracket.position = sp + Vector2(22, -36)
				var tag := "STUNNED" if locked_target.state == AwayActorRef.State.STUNNED else ("AIMING %.0f%%" % (locked_target.fire_charge * 100.0))
				var cov_tag := " [COVER]" if locked_target.in_cover else ""
				var dist_m := _player_local_pos().distance_to(locked_target.position)
				_target_name_lbl.text = "%s (%.1fm)%s" % [locked_target.display_name, dist_m, cov_tag]
				_target_stats_lbl.text = "SHD %.0f/%.0f · HP %.0f/%.0f · %s" % [
					locked_target.shield, locked_target.max_shield,
					locked_target.hp, locked_target.max_hp, tag
				]
				_target_charge_bar.max_value = 100.0
				_target_charge_bar.value = locked_target.fire_charge * 100.0
			else:
				_target_bracket.visible = false
		else:
			_target_bracket.visible = false

	var keep_popups: Array[Dictionary] = []
	for p: Dictionary in _popups:
		var t := float(p["t"]) - delta
		var lbl: Label = p["label"]
		if t <= 0.0 or lbl == null or not is_instance_valid(lbl):
			_free_node(lbl)
			continue
		p["t"] = t
		if cam != null:
			var wp := _to_world_pos(p["world"] as Vector3) + Vector3(0.0, (1.0 - t / float(p["max_t"])) * 0.45, 0.0)
			lbl.visible = not cam.is_position_behind(wp)
			if lbl.visible:
				lbl.position = cam.unproject_position(wp) - Vector2(30, 12)
		lbl.modulate.a = clampf(t / float(p["max_t"]), 0.0, 1.0)
		keep_popups.append(p)
	_popups = keep_popups
