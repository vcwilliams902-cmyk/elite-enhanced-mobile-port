class_name HangarZone
extends Node3D

## Procedural Elite-style Sunken Starport Hangar Bay (`Zone.HANGAR`) — 100% GDScript, zero Blender.
## Your active .ship hull (Linnet, Beowulf, etc.) sits on the central recessed pad with its boarding ramp
## lowered. Service alcoves line the perimeter, and a Concourse Elevator at the aft wall rides up to
## the O'Neill Promenade (`Zone.PROMENADE`).

signal service_requested(service_id: String)
signal elevator_requested()
signal launch_requested()

const BAY_W := 46.0
const BAY_L := 50.0
const BAY_H := 14.0
const PAD_LIFT_Y := 0.85
const SHIP_POS := Vector3(0.0, PAD_LIFT_Y, -2.5)
const INTERACT_RADIUS := 3.4

const TEX_FLOOR := "res://assets/models/stations/zero_g_dock_ring_Metal_01-256x256.png"
const TEX_RIB := "res://assets/models/stations/zero_g_dock_ring_Metal_05-256x256.png"
const TEX_WALL := "res://assets/models/buildings/Bldg_SpacerBar_Corner_Photoreal_Metal_06-512x512.png"

var hangar_env: Environment = null
var player: PlayerController = null
var parked_ship: Node3D = null
var active: bool = false
var has_promenade_elevator: bool = true
var station_title: String = "PACIFICA STATION"

var terminals: Array[Dictionary] = []   # {id, label, pos (local), accent}
var _active_hull_id: String = ""
var _nearby_terminal: Dictionary = {}
var _built: bool = false
var _bay_root: Node3D = null
var _beacon_mats: Array[StandardMaterial3D] = []
var _beacon_t: float = 0.0
var _elevator_label_3d: Label3D = null
var _hud_layer: CanvasLayer = null
var _hdr_label: Label = null
var _prompt_panel: PanelContainer = null
var _prompt_label: Label = null
var _ship_blob: MultiMeshInstance3D = null
var _batch: BoxBatch = null


func setup(p_player: PlayerController, p_station_name: String, hull_id: String, p_has_promenade: bool = true, build_hud: bool = true) -> void:
	player = p_player
	station_title = p_station_name.to_upper()
	has_promenade_elevator = p_has_promenade
	_ensure_env()
	if not _built:
		_build_bay_architecture()
		_built = true
	sync_parked_ship(hull_id)
	if build_hud and _hud_layer == null:
		_build_hud()
	_refresh_labels()
	set_active(false)


func _ensure_env() -> void:
	if hangar_env != null:
		return
	hangar_env = Environment.new()
	hangar_env.background_mode = Environment.BG_COLOR
	hangar_env.background_color = Color(0.03, 0.035, 0.045)
	hangar_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	hangar_env.ambient_light_color = Color(0.22, 0.28, 0.38)
	hangar_env.ambient_light_energy = 0.24
	hangar_env.glow_enabled = true
	hangar_env.glow_intensity = 0.35
	hangar_env.glow_bloom = 0.08
	hangar_env.glow_hdr_threshold = 1.05


func sync_parked_ship(hull_id: String) -> void:
	var target := hull_id if hull_id != "" else ShipHulls.STARTER
	if parked_ship != null and is_instance_valid(parked_ship) and _active_hull_id == target:
		return
	_active_hull_id = target
	if parked_ship != null and is_instance_valid(parked_ship):
		if parked_ship.get_parent() != null:
			parked_ship.get_parent().remove_child(parked_ship)
		parked_ship.queue_free()
		parked_ship = null

	parked_ship = StarportPlazaHub.build_parked_ship_for_hull(target, PAD_LIFT_Y)
	if parked_ship != null:
		parked_ship.name = "HangarParkedShip"
		parked_ship.position = SHIP_POS
		parked_ship.rotation.y = 0.0  # -Z nose forward, +Z stern boarding ramp facing aft elevator
		add_child(parked_ship)
		# Update the ship_helm terminal to match the parked ship's real Bridge helm_pos.
		var helm_local: Vector3 = parked_ship.get_meta("helm_pos", Vector3(0.0, 1.05, -7.0))
		var helm_in_bay := parked_ship.transform * helm_local
		var updated := false
		for t: Dictionary in terminals:
			if String(t["id"]) == "ship_helm":
				t["pos"] = helm_in_bay
				updated = true
				break
		if not updated:
			terminals.append({
				"id": "ship_helm",
				"label": "SIT AT HELM — RAISE PAD & LAUNCH",
				"pos": helm_in_bay,
				"accent": SpaceUI.COL_AMBER,
			})
	_rebuild_ship_blob()
	_refresh_labels()


func spawn_local_for(from_elevator: bool = false) -> Dictionary:
	if from_elevator:
		return {"pos": Vector3(0.0, 0.15, 19.2), "yaw": 0.0}  # facing -Z toward ship
	# Default: right at the foot of the stern boarding ramp, looking into the bay
	var ramp_z := 15.5
	if parked_ship != null and parked_ship.has_meta("bounds"):
		var b: AABB = parked_ship.get_meta("bounds") as AABB
		ramp_z = clampf(SHIP_POS.z + b.end.z + 3.2, 11.0, 19.5)
	return {"pos": Vector3(0.0, 0.15, ramp_z), "yaw": PI}  # facing +Z toward aft elevator & bay


func enter_zone(from_elevator: bool = false) -> void:
	set_active(true)
	var sp := spawn_local_for(from_elevator)
	if player != null:
		player.cylinder_gravity_enabled = false
		player.custom_up_node = null
		player.set_zero_g(false)
		player.jump_enabled = false
		player.ladder_count = 0
		player.walk_speed = 5.2
		player.sprint_speed = 8.2
		player.velocity = Vector3.ZERO
		var pos_local: Vector3 = sp["pos"]
		player.global_position = to_global(pos_local) if is_inside_tree() else pos_local
		player.yaw = float(sp["yaw"])
		player.pitch = 0.0
		player.rotation.y = player.yaw
		if player.head != null:
			player.head.rotation.x = 0.0
		if player.cam != null:
			player.cam.near = 0.14
			player.cam.far = 4000.0
			player.cam.make_current()
	_restore_focus()
	call_deferred("_restore_focus")


func _restore_focus() -> void:
	if not active:
		return
	if is_inside_tree() and get_viewport() != null:
		get_viewport().gui_release_focus()
	if player != null and player.cam != null:
		player.cam.make_current()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_active(on: bool) -> void:
	active = on
	visible = on
	set_physics_process(on)
	set_process_unhandled_input(on)
	if _hud_layer != null:
		_hud_layer.visible = on
	if not on:
		_nearby_terminal = {}


func _physics_process(delta: float) -> void:
	if not active or player == null:
		return
	_beacon_t += delta
	var pulse := 1.4 + 1.1 * sin(_beacon_t * 3.2)
	for bm: StandardMaterial3D in _beacon_mats:
		bm.emission_energy_multiplier = pulse
	var p_local := to_local(player.global_position) if (is_inside_tree() and player.is_inside_tree()) else player.position
	var best: Dictionary = {}
	var best_d := INTERACT_RADIUS
	for t: Dictionary in terminals:
		var tpos: Vector3 = t["pos"]
		var d := p_local.distance_to(tpos)
		if d < best_d:
			best_d = d
			best = t
	_nearby_terminal = best
	if _prompt_panel != null and _prompt_label != null:
		if not _nearby_terminal.is_empty():
			_prompt_panel.visible = true
			_prompt_label.text = "[E] %s" % String(_nearby_terminal["label"])
		else:
			_prompt_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_E and not _nearby_terminal.is_empty():
			activate_terminal(String(_nearby_terminal["id"]))
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_L:
			launch_requested.emit()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if DisplayServer.get_name() != "headless" and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_restore_focus()


func activate_terminal(tid: String) -> void:
	match tid:
		"elevator":
			if has_promenade_elevator:
				elevator_requested.emit()
		"launch", "ship_helm":
			launch_requested.emit()
		_:
			service_requested.emit(tid)


func _refresh_labels() -> void:
	if _hdr_label != null:
		var hull_name := String(ShipHulls.get_hull(_active_hull_id).get("name", _active_hull_id)).to_upper()
		_hdr_label.text = "HANGAR BAY 01 // %s  ·  DOCKED: %s" % [station_title, hull_name]
	if _elevator_label_3d != null:
		_elevator_label_3d.text = "CONCOURSE ELEVATOR\n[E] RIDE TO PROMENADE" if has_promenade_elevator else "CONCOURSE LIFT\n(ORBITAL BAY ONLY)"
	for t: Dictionary in terminals:
		if String(t["id"]) == "elevator":
			t["label"] = "RIDE ELEVATOR TO PROMENADE" if has_promenade_elevator else "OBSERVATION LIFT (CLOSED)"


# --- Procedural Bay Architecture (100% GDScript) ----------------------------------------------------------------

func _build_bay_architecture() -> void:
	_bay_root = Node3D.new()
	_bay_root.name = "HangarStructure"
	add_child(_bay_root)

	var col := StaticBody3D.new()
	col.name = "HangarCollision"
	_bay_root.add_child(col)
	_batch = BoxBatch.new()

	var mat_floor := _make_mat(Color(0.38, 0.40, 0.43), 0.76, 0.16, TEX_FLOOR, 0.28)
	var mat_pad := _make_mat(Color(0.24, 0.26, 0.30), 0.68, 0.25, TEX_FLOOR, 0.35)
	var mat_wall := _make_mat(Color(0.46, 0.47, 0.50), 0.74, 0.18, TEX_WALL, 0.22)
	var mat_rib := _make_mat(Color(0.26, 0.28, 0.33), 0.60, 0.34, TEX_RIB, 0.32)
	var mat_hazard := _make_mat(Color(0.88, 0.60, 0.14), 0.52, 0.08)
	var mat_door := _make_mat(Color(0.32, 0.35, 0.40), 0.64, 0.28, TEX_RIB, 0.25)
	var mat_crate := _make_mat(Color(0.44, 0.38, 0.30), 0.78, 0.10, TEX_RIB, 0.45)
	var mat_emit_warm := _make_emit_mat(Color(1.0, 0.86, 0.62), 2.2)
	var mat_emit_cyan := _make_emit_mat(Color(0.28, 0.88, 0.96), 2.0)

	# 1. Floor, ceiling (blast doors), and 4 perimeter walls with collision
	_add_box(_bay_root, col, Vector3(0.0, -0.25, 0.0), Vector3(BAY_W, 0.5, BAY_L), mat_floor, true)
	_add_box(_bay_root, col, Vector3(0.0, BAY_H + 0.25, 0.0), Vector3(BAY_W, 0.5, BAY_L), mat_door, true)
	_add_box(_bay_root, col, Vector3(0.0, BAY_H * 0.5, -BAY_L * 0.5 - 0.25), Vector3(BAY_W, BAY_H, 0.5), mat_wall, true)
	_add_box(_bay_root, col, Vector3(0.0, BAY_H * 0.5, BAY_L * 0.5 + 0.25), Vector3(BAY_W, BAY_H, 0.5), mat_wall, true)
	_add_box(_bay_root, col, Vector3(-BAY_W * 0.5 - 0.25, BAY_H * 0.5, 0.0), Vector3(0.5, BAY_H, BAY_L), mat_wall, true)
	_add_box(_bay_root, col, Vector3(BAY_W * 0.5 + 0.25, BAY_H * 0.5, 0.0), Vector3(0.5, BAY_H, BAY_L), mat_wall, true)

	# 2. Central sunken pad plate & amber hazard border strips
	var pad_w := 28.0
	var pad_l := 32.0
	var pad_z := -2.5
	_add_box(_bay_root, null, Vector3(0.0, 0.02, pad_z), Vector3(pad_w, 0.04, pad_l), mat_pad, false)
	var border_t := 0.55
	_add_box(_bay_root, null, Vector3(0.0, 0.03, pad_z - pad_l * 0.5), Vector3(pad_w + border_t, 0.04, border_t), mat_hazard, false)
	_add_box(_bay_root, null, Vector3(0.0, 0.03, pad_z + pad_l * 0.5), Vector3(pad_w + border_t, 0.04, border_t), mat_hazard, false)
	_add_box(_bay_root, null, Vector3(-pad_w * 0.5, 0.03, pad_z), Vector3(border_t, 0.04, pad_l), mat_hazard, false)
	_add_box(_bay_root, null, Vector3(pad_w * 0.5, 0.03, pad_z), Vector3(border_t, 0.04, pad_l), mat_hazard, false)

	# 3. Structural gantry arches + overhead blast door seam + ceiling light strips
	for z_off: float in [-18.0, -9.0, 0.0, 9.0, 18.0]:
		_add_box(_bay_root, col, Vector3(-BAY_W * 0.5 + 0.7, BAY_H * 0.5, z_off), Vector3(1.4, BAY_H, 1.1), mat_rib, true)
		_add_box(_bay_root, col, Vector3(BAY_W * 0.5 - 0.7, BAY_H * 0.5, z_off), Vector3(1.4, BAY_H, 1.1), mat_rib, true)
		_add_box(_bay_root, null, Vector3(0.0, BAY_H - 0.6, z_off), Vector3(BAY_W - 2.0, 0.9, 0.9), mat_rib, false)
		_add_box(_bay_root, null, Vector3(0.0, BAY_H - 1.12, z_off), Vector3(16.0, 0.14, 0.35), mat_emit_warm, false)

	# Overhead blast door center seam line + 4 pulsing pad corner beacons + forward BAY 01 stencil
	_add_box(_bay_root, null, Vector3(0.0, BAY_H - 0.08, pad_z), Vector3(0.35, 0.18, pad_l), mat_hazard, false)
	_beacon_mats.clear()
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var bpos := Vector3(sx * (pad_w * 0.5 + 0.6), 0.35, pad_z + sz * (pad_l * 0.5 + 0.6))
			_add_box(_bay_root, col, bpos, Vector3(0.55, 0.7, 0.55), mat_rib, true)
			var bmat := _make_emit_mat(Color(1.0, 0.65, 0.15), 2.0)
			_beacon_mats.append(bmat)
			_add_box(_bay_root, null, bpos + Vector3(0.0, 0.48, 0.0), Vector3(0.36, 0.22, 0.36), bmat, false)

	# Forward bulkhead bay stencil
	var bay_lbl := Label3D.new()
	bay_lbl.text = "STARPORT BAY 01 // COALITION DOCKING AUTHORITY"
	bay_lbl.font_size = 64
	bay_lbl.pixel_size = 0.015
	bay_lbl.modulate = Color(0.95, 0.74, 0.32, 0.88)
	bay_lbl.position = Vector3(0.0, 8.8, -BAY_L * 0.5 + 0.35)
	_bay_root.add_child(bay_lbl)

	# Stacked service cargo crates along forward corners for lived-in scale
	var blob_x: Array[Transform3D] = []
	var blob_a: Array[float] = []
	var crate_pts: Array[Vector3] = [
		Vector3(-17.5, 0.75, -20.0), Vector3(-15.6, 0.55, -20.2), Vector3(-17.4, 2.0, -20.0),
		Vector3(17.5, 0.75, -20.0), Vector3(15.6, 0.55, -20.2),
		Vector3(17.5, 0.70, 18.5), Vector3(-17.5, 0.70, 18.5),
	]
	for cpos: Vector3 in crate_pts:
		_add_box(_bay_root, col, cpos, Vector3(1.6, 1.4, 1.5), mat_crate, true)
		if cpos.y < 1.5:
			blob_x.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.9, 1.0, 1.9)), Vector3(cpos.x, 0.03, cpos.z)))
			blob_a.append(0.5)

	# 4. Warm bay lights (no shadows for crisp 60fps performance)
	for lpos: Vector3 in [
		Vector3(0.0, 11.5, -14.0),
		Vector3(0.0, 11.5, 0.0),
		Vector3(0.0, 11.5, 14.0),
		Vector3(-16.0, 5.5, 0.0),
		Vector3(16.0, 5.5, 0.0),
	]:
		var l := OmniLight3D.new()
		l.position = lpos
		l.light_color = Color(1.0, 0.90, 0.76)
		l.light_energy = 2.4
		l.omni_range = 32.0
		l.shadow_enabled = false
		_bay_root.add_child(l)

	# 5. Perimeter Service Terminals (Port & Starboard) + Aft Concourse Elevator & Launch Control
	terminals.clear()
	var service_defs := [
		{"id": "repair", "title": "FUEL & REPAIR", "label": "OPEN FUEL & REPAIR BAY", "pos": Vector3(-20.2, 0.0, -9.0), "yaw": PI * 0.5, "col": SpaceUI.COL_AMBER},
		{"id": "parts", "title": "SHIP OUTFITTER", "label": "OPEN SHIP OUTFITTER", "pos": Vector3(-20.2, 0.0, 0.0), "yaw": PI * 0.5, "col": SpaceUI.COL_CYAN},
		{"id": "shipyard", "title": "SHIPYARD", "label": "OPEN SHIPYARD SHOWROOM", "pos": Vector3(-20.2, 0.0, 9.0), "yaw": PI * 0.5, "col": SpaceUI.COL_SILVER},
		{"id": "goods", "title": "COMMODITY MARKET", "label": "OPEN COMMODITY MARKET", "pos": Vector3(20.2, 0.0, -9.0), "yaw": -PI * 0.5, "col": SpaceUI.COL_GREEN},
		{"id": "bar", "title": "CANTINA & BBS", "label": "OPEN CONTRACTS & BBS", "pos": Vector3(20.2, 0.0, 0.0), "yaw": -PI * 0.5, "col": SpaceUI.COL_AMBER},
		{"id": "recruit", "title": "CREW LOUNGE", "label": "OPEN CREW RECRUITMENT", "pos": Vector3(20.2, 0.0, 9.0), "yaw": -PI * 0.5, "col": SpaceUI.COL_CYAN},
		{"id": "launch", "title": "PAD CONTROL", "label": "RAISE PAD & LAUNCH TO SPACE", "pos": Vector3(-7.5, 0.0, 23.0), "yaw": PI, "col": SpaceUI.COL_AMBER},
	]
	for sd: Dictionary in service_defs:
		_build_kiosk(_bay_root, col, sd["pos"] as Vector3, float(sd["yaw"]), String(sd["title"]), sd["col"] as Color, mat_rib)
		blob_x.append(Transform3D(Basis(Vector3.UP, float(sd["yaw"])).scaled(Vector3(2.6, 1.0, 1.4)), (sd["pos"] as Vector3) + Vector3(0.0, 0.03, 0.0)))
		blob_a.append(0.5)
		terminals.append({
			"id": String(sd["id"]),
			"label": String(sd["label"]),
			"pos": (sd["pos"] as Vector3) + Vector3(0.0, 1.0, 0.0),
			"accent": sd["col"],
		})

	# Concourse Elevator Alcove at Aft Center (Z = +24.2)
	var elev_pos := Vector3(0.0, 0.0, 24.1)
	_add_box(_bay_root, col, elev_pos + Vector3(-2.1, 2.2, 0.0), Vector3(0.6, 4.4, 1.2), mat_rib, true)
	_add_box(_bay_root, col, elev_pos + Vector3(2.1, 2.2, 0.0), Vector3(0.6, 4.4, 1.2), mat_rib, true)
	_add_box(_bay_root, col, elev_pos + Vector3(0.0, 4.3, 0.0), Vector3(4.8, 0.6, 1.2), mat_rib, true)
	_add_box(_bay_root, col, elev_pos + Vector3(-0.85, 2.0, 0.25), Vector3(1.6, 3.8, 0.2), mat_door, true)
	_add_box(_bay_root, col, elev_pos + Vector3(0.85, 2.0, 0.25), Vector3(1.6, 3.8, 0.2), mat_door, true)
	_add_box(_bay_root, null, elev_pos + Vector3(0.0, 4.65, -0.55), Vector3(3.6, 0.16, 0.16), mat_emit_cyan, false)

	_elevator_label_3d = Label3D.new()
	_elevator_label_3d.text = "CONCOURSE ELEVATOR\n[E] RIDE TO PROMENADE"
	_elevator_label_3d.font_size = 42
	_elevator_label_3d.pixel_size = 0.009
	_elevator_label_3d.modulate = SpaceUI.COL_CYAN_HI
	_elevator_label_3d.position = elev_pos + Vector3(0.0, 5.2, -0.62)
	_elevator_label_3d.rotation.y = PI
	_bay_root.add_child(_elevator_label_3d)

	terminals.append({
		"id": "elevator",
		"label": "RIDE ELEVATOR TO PROMENADE",
		"pos": Vector3(0.0, 1.0, 22.4),
		"accent": SpaceUI.COL_CYAN,
	})
	_flush_batch()
	GlowHaloLib.build_blob_shadows(_bay_root, "ContactBlobs", blob_x, blob_a)


func _build_kiosk(parent: Node3D, col: StaticBody3D, pos: Vector3, yaw: float, title: String, accent: Color, base_mat: Material) -> void:
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = yaw
	parent.add_child(holder)

	_add_box(holder, null, Vector3(0.0, 0.62, 0.0), Vector3(2.2, 1.24, 0.9), base_mat, false)
	var scr_mat := BoxBatch.screen_material(accent, 1.8)
	_add_box(holder, null, Vector3(0.0, 1.42, 0.12), Vector3(1.85, 0.72, 0.12), scr_mat, false)

	var shape := BoxShape3D.new()
	shape.size = Vector3(2.2, 1.8, 1.0)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), pos + Vector3(0.0, 0.9, 0.0))
	col.add_child(cs)

	var lbl := Label3D.new()
	lbl.text = title
	lbl.font_size = 38
	lbl.pixel_size = 0.0085
	lbl.modulate = accent
	lbl.position = Vector3(0.0, 2.25, 0.2)
	holder.add_child(lbl)


func _add_box(parent: Node3D, col: StaticBody3D, pos: Vector3, sz: Vector3, mat: Material, with_col: bool) -> void:
	# Structural boxes on the bay root are merged into one batched mesh (see _flush_batch); others stay as nodes.
	if parent == _bay_root and _batch != null:
		_batch.add_box(pos, sz, mat, not _is_emissive(mat))
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		mi.position = pos
		mi.material_override = mat
		parent.add_child(mi)
	if with_col and col != null:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		cs.position = pos
		col.add_child(cs)


## Merge the bay structure gathered this build into one mesh under the bay root.
func _flush_batch() -> void:
	if _batch == null:
		return
	var mi := _batch.build("BayStructure")
	if mi != null:
		_bay_root.add_child(mi)
	_batch = null


func _is_emissive(mat: Material) -> bool:
	return mat is StandardMaterial3D and (mat as StandardMaterial3D).emission_enabled


## Contact shadow under the parked ship, sized from its hull bounds. Rebuilt whenever the hull changes.
func _rebuild_ship_blob() -> void:
	if _ship_blob != null and is_instance_valid(_ship_blob):
		_ship_blob.queue_free()
	_ship_blob = null
	if parked_ship == null or not parked_ship.has_meta("bounds"):
		return
	var b: AABB = parked_ship.get_meta("bounds") as AABB
	var c := b.get_center()
	var xf := Transform3D(Basis.IDENTITY.scaled(Vector3(b.size.x * 1.04, 1.0, b.size.z * 1.04)), SHIP_POS + Vector3(c.x, 0.05, c.z))
	var xfs: Array[Transform3D] = [xf]
	var als: Array[float] = [0.62]
	_ship_blob = GlowHaloLib.build_blob_shadows(self, "ShipContactBlob", xfs, als)


func _make_mat(col: Color, rough: float, metal: float, tex_path: String = "", uv_scale: float = 0.25) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if tex_path != "" and ResourceLoader.exists(tex_path):
		var tex := load(tex_path) as Texture2D
		if tex != null:
			m.albedo_texture = tex
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * uv_scale
	return m


func _make_emit_mat(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.3
	return m


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "HangarHUD"
	add_child(_hud_layer)

	var top := PanelContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top.offset_left = 18
	top.offset_top = 14
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = SpaceUI.COL_BG_HUD
	tstyle.border_color = SpaceUI.COL_AMBER
	tstyle.set_border_width_all(2)
	tstyle.border_width_left = 5
	tstyle.set_content_margin_all(8)
	top.add_theme_stylebox_override("panel", tstyle)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(top)

	_hdr_label = SpaceUI.make_label(13, SpaceUI.COL_AMBER_HI, true)
	_hdr_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_hdr_label)

	var bc := CenterContainer.new()
	bc.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc.offset_bottom = -28
	bc.offset_top = -76
	bc.offset_left = -280
	bc.offset_right = 280
	bc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(bc)

	_prompt_panel = PanelContainer.new()
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = SpaceUI.COL_BG_DARK
	pstyle.border_color = SpaceUI.COL_CYAN
	pstyle.set_border_width_all(2)
	pstyle.set_content_margin_all(10)
	_prompt_panel.add_theme_stylebox_override("panel", pstyle)
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.visible = false
	bc.add_child(_prompt_panel)

	_prompt_label = SpaceUI.make_label(14, SpaceUI.COL_TEXT, true)
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_child(_prompt_label)

	var ctrl := SpaceUI.make_label(11, SpaceUI.COL_BODY)
	ctrl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	ctrl.offset_left = 18
	ctrl.offset_bottom = -14
	ctrl.offset_top = -34
	ctrl.text = "WASD WALK · SHIFT SPRINT · E INTERACT · L QUICK-LAUNCH · ESC PAUSE"
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(ctrl)
