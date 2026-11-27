extends Node3D

## Island 3 promenade and habitat, inside the drum of SpacePlayground's station. The host injects the shared walk
## player and post layer before this node enters the tree, and calls enter_zone / set_active. Boarding the ship is
## a transition_requested signal, which the host turns into a short fade. No scene is changed.

signal transition_requested(target: String, arg: int)

const DEFAULT_INTERACT_RADIUS := 6.8

@onready var station: ONeillStation = $ONeillStation
@onready var hud_label: Label = $CanvasLayer/HudLabel
@onready var canvas: CanvasLayer = $CanvasLayer

var player: PlayerController
var ps2_post: PS2PostLayer

var nearby_station: Dictionary = {}
var active_terminal_id: String = ""

# Shibuya x Pseudo-LCARS HUD Widgets
var _loc_card: ShibuyaLcarsUI.SkewCard
var _lbl_loc: Label
var _lbl_mode_pill: Label
var _lbl_creds: Label
var _lbl_cargo: Label
var _lbl_jobs: Label
var _bar_hull: ShibuyaLcarsUI.SegmentedBar
var _bar_shld: ShibuyaLcarsUI.SegmentedBar
var _bar_fuel: ShibuyaLcarsUI.SegmentedBar
var _lbl_video: Label
var _prompt_card: ShibuyaLcarsUI.SkewCard
var _lbl_prompt_key: Label
var _lbl_prompt_text: Label

var _terminal_backdrop: ColorRect
var _mahjong: PromenadeMahjong  # the Starport Lounge table (mahjong/promenade_mahjong.gd)
var _terminal_shell: ShibuyaLcarsUI.LcarsTerminalShell


func _ready() -> void:
	if get_tree().current_scene == self:
		# Opened on its own: the promenade is a zone now, so enter through SpacePlayground.
		GameState.spawn_in_promenade = true
		get_tree().call_deferred("change_scene_to_file", "res://scenes/SpacePlayground.tscn")
		return
	if hud_label != null:
		hud_label.visible = false
	_build_hud_ui()
	_build_terminal_ui()
	_mahjong = PromenadeMahjong.install(station)
	if _mahjong != null:
		_mahjong.watch(player)
		_mahjong.game.leave_requested.connect(_stand_mahjong)


## Called by the host when the walk player enters the promenade (after the fade has covered the swap).
func enter_zone(spawn_at_berth: bool) -> void:
	player.cylinder_gravity_enabled = true
	player.cylinder_axis_origin = station.global_position
	player.cam.near = 0.18
	player.cam.far = 21500.0
	player.cam.make_current()
	player.set_physics_process(true)
	_sync_ship_systems()
	if spawn_at_berth:
		_spawn_player_at_berth()
	else:
		_spawn_player_on_promenade()


## Whether the player is on foot here. The habitat itself stays up either way, because ships fly through it.
func set_active(active: bool) -> void:
	if not active and active_terminal_id != "":
		_close_terminal()
	if not active and _mahjong != null and _mahjong.seated:
		_stand_mahjong()
	set_process(active)
	set_process_unhandled_input(active)
	canvas.visible = active


func _spawn_player_on_promenade() -> void:
	var xf := station.get_promenade_spawn_transform()
	player.global_position = xf.origin
	player.velocity = Vector3.ZERO
	player.yaw = PI
	player.pitch = 0.0


func _spawn_player_at_berth() -> void:
	# Spawn right at the North Skybridge / Berth A-1 approach facing South into the Promenade Plaza
	var pose := station.promenade_world_pose(InteriorGen.PROM_U_CENTER, InteriorGen.PROM_Z_CENTER + 0.14, 0.15)
	player.global_position = pose["pos"]
	player.velocity = Vector3.ZERO
	player.yaw = 0.0
	player.pitch = 0.0


func _sync_ship_systems() -> void:
	for p in GameState.parts:
		var ukey := String(p.get("upgrade_key", ""))
		if not ukey.is_empty():
			station.set_ship_upgrade_visible(ukey, bool(p.get("owned", false)))
	station.update_ship_systems(
		GameState.hull_ratio(),
		GameState.shield_ratio(),
		GameState.cargo
	)


func _build_hud_ui() -> void:
	# --- TOP-LEFT: Acid Yellow Location Card + Jet Black Credits / Cargo / Jobs ---
	var tl_box := VBoxContainer.new()
	tl_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl_box.offset_left = 18
	tl_box.offset_top = 14
	tl_box.add_theme_constant_override("separation", 6)
	tl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(tl_box)

	_loc_card = ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_YELLOW,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		14,
		5,
		ShibuyaLcarsUI.COL_CYAN,
		"A1-04"
	)
	var loc_row := HBoxContainer.new()
	loc_row.add_theme_constant_override("separation", 8)
	loc_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_loc = ShibuyaLcarsUI.make_label(13, ShibuyaLcarsUI.COL_BLACK, true)
	loc_row.add_child(_lbl_loc)
	var mode_pill := ShibuyaLcarsUI.make_pill_badge("1.0G", Color(1, 1, 1, 0.90), ShibuyaLcarsUI.COL_BLACK, 10, 6, 1)
	_lbl_mode_pill = mode_pill.get_child(0) as Label
	loc_row.add_child(mode_pill)
	_loc_card.add_content(loc_row)
	tl_box.add_child(_loc_card)

	var stats_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		14,
		5
	)
	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 10)
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_creds = ShibuyaLcarsUI.make_label(16, ShibuyaLcarsUI.COL_CYAN_LIGHT, true)
	stats_row.add_child(_lbl_creds)
	var div1 := ColorRect.new()
	div1.custom_minimum_size = Vector2(2, 16)
	div1.color = ShibuyaLcarsUI.COL_ZINC_700
	div1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_child(div1)
	_lbl_cargo = ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_YELLOW, true)
	stats_row.add_child(_lbl_cargo)
	var div2 := ColorRect.new()
	div2.custom_minimum_size = Vector2(2, 16)
	div2.color = ShibuyaLcarsUI.COL_ZINC_700
	div2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_child(div2)
	_lbl_jobs = ShibuyaLcarsUI.make_label(12, ShibuyaLcarsUI.COL_PINK, true)
	stats_row.add_child(_lbl_jobs)
	stats_card.add_content(stats_row)
	tl_box.add_child(stats_card)

	# --- TOP-RIGHT: LCARS-Capped Telemetry Stack (HULL / SHLD / FUEL) + Video Tag ---
	var tr_box := VBoxContainer.new()
	tr_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr_box.offset_right = -18
	tr_box.offset_top = 14
	tr_box.add_theme_constant_override("separation", 6)
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(tr_box)

	var sys_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_NAVY_GLASS,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		12,
		6,
		ShibuyaLcarsUI.COL_PEACH,
		"SYS-01"
	)
	var sys_bars := VBoxContainer.new()
	sys_bars.add_theme_constant_override("separation", 3)
	sys_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_hull = ShibuyaLcarsUI.SegmentedBar.new("HULL", 10, ShibuyaLcarsUI.COL_PINK, ShibuyaLcarsUI.COL_YELLOW, ShibuyaLcarsUI.COL_EMERALD)
	_bar_shld = ShibuyaLcarsUI.SegmentedBar.new("SHLD", 10, ShibuyaLcarsUI.COL_PINK, ShibuyaLcarsUI.COL_LAVENDER, ShibuyaLcarsUI.COL_CYAN)
	_bar_fuel = ShibuyaLcarsUI.SegmentedBar.new("FUEL", 10, ShibuyaLcarsUI.COL_PINK, ShibuyaLcarsUI.COL_PEACH, ShibuyaLcarsUI.COL_YELLOW)
	sys_bars.add_child(_bar_hull)
	sys_bars.add_child(_bar_shld)
	sys_bars.add_child(_bar_fuel)
	sys_card.add_content(sys_bars)
	tr_box.add_child(sys_card)

	var vid_wrap := HBoxContainer.new()
	vid_wrap.alignment = BoxContainer.ALIGNMENT_END
	vid_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vid_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_CYAN,
		ShibuyaLcarsUI.COL_BLACK,
		1.5,
		Vector2(3, 3),
		12,
		4
	)
	_lbl_video = ShibuyaLcarsUI.make_label(11, ShibuyaLcarsUI.COL_CYAN_LIGHT, true)
	vid_card.add_content(_lbl_video)
	vid_wrap.add_child(vid_card)
	tr_box.add_child(vid_wrap)

	# --- BOTTOM-CENTER: Emerald Shibuya Context Interact Pill ---
	var bc_center := CenterContainer.new()
	bc_center.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc_center.offset_bottom = -22
	bc_center.offset_top = -68
	bc_center.offset_left = -260
	bc_center.offset_right = 260
	bc_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bc_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(bc_center)

	_prompt_card = ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_EMERALD,
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_BLACK,
		2.0,
		Vector2(4, 4),
		16,
		6
	)
	_prompt_card.visible = false
	var p_row := HBoxContainer.new()
	p_row.add_theme_constant_override("separation", 8)
	p_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var key_pill := ShibuyaLcarsUI.make_pill_badge("E", ShibuyaLcarsUI.COL_BLACK, ShibuyaLcarsUI.COL_YELLOW, 12, 8, 2)
	_lbl_prompt_key = key_pill.get_child(0) as Label
	p_row.add_child(key_pill)
	_lbl_prompt_text = ShibuyaLcarsUI.make_label(13, ShibuyaLcarsUI.COL_BLACK, true)
	p_row.add_child(_lbl_prompt_text)
	_prompt_card.add_content(p_row)
	bc_center.add_child(_prompt_card)

	# --- BOTTOM-LEFT: Compact LCARS Controls Bar ---
	var bl_card := ShibuyaLcarsUI.SkewCard.new(
		ShibuyaLcarsUI.COL_BLACK,
		ShibuyaLcarsUI.COL_ZINC_700,
		ShibuyaLcarsUI.COL_BLACK,
		1.5,
		Vector2(3, 3),
		12,
		4,
		ShibuyaLcarsUI.COL_LAVENDER,
		"CTL"
	)
	bl_card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bl_card.offset_left = 18
	bl_card.offset_bottom = -14
	var lbl_ctrl := ShibuyaLcarsUI.make_label(11, ShibuyaLcarsUI.COL_WHITE, true)
	lbl_ctrl.text = "WASD MOVE · SHIFT SPRINT · SPACE/C LIFT · E INTERACT / BOARD SHIP · R PLAZA · F2 SHIP INTERIOR · F3 VIDEO · F4 HELM"
	bl_card.add_content(lbl_ctrl)
	canvas.add_child(bl_card)


func _build_terminal_ui() -> void:
	_terminal_backdrop = ColorRect.new()
	_terminal_backdrop.visible = false
	_terminal_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_terminal_backdrop.color = Color(0.02, 0.03, 0.08, 0.56)
	_terminal_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.add_child(_terminal_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_terminal_backdrop.add_child(center)

	_terminal_shell = ShibuyaLcarsUI.LcarsTerminalShell.new()
	center.add_child(_terminal_shell)

	var close_btn := Button.new()
	close_btn.text = "CLOSE TERMINAL [ESC / E]"
	ShibuyaLcarsUI.style_lcars_button(close_btn, ShibuyaLcarsUI.COL_PINK, true)
	close_btn.pressed.connect(_close_terminal)
	_terminal_shell.footer_box.add_child(close_btn)


func _open_terminal(station_id: String) -> void:
	if station_id == "ship":
		transition_requested.emit("ship", TNGShipInteriorScene.default_boarding_deck())
		return
	if station_id == PromenadeMahjong.STATION_ID and _mahjong != null:
		_sit_mahjong()
		return
	active_terminal_id = station_id
	_terminal_backdrop.visible = true
	player.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh_terminal()


func _sit_mahjong() -> void:
	player.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	canvas.visible = false
	_mahjong.sit()


func _stand_mahjong() -> void:
	_mahjong.stand()
	player.cam.make_current()
	player.set_physics_process(true)
	canvas.visible = true


func _close_terminal() -> void:
	active_terminal_id = ""
	_terminal_backdrop.visible = false
	player.set_physics_process(true)
	_sync_ship_systems()


func _add_repair_buttons() -> void:
	var hull_cost := (GameState.hull_max - GameState.hull_hp) * 4
	var hull_btn := Button.new()
	hull_btn.text = "REPAIR HULL TO 100%%  (%d CR)" % hull_cost
	hull_btn.disabled = GameState.hull_hp >= GameState.hull_max or GameState.credits < hull_cost
	ShibuyaLcarsUI.style_lcars_button(hull_btn, ShibuyaLcarsUI.COL_PEACH)
	hull_btn.pressed.connect(func() -> void:
		GameState.credits -= hull_cost
		GameState.hull_hp = GameState.hull_max
		_sync_ship_systems()
		_refresh_terminal()
	)
	_terminal_shell.content_box.add_child(hull_btn)

	var shield_cost := (GameState.shield_max - GameState.shield_hp) * 2
	var shield_btn := Button.new()
	shield_btn.text = "RECHARGE SHIELDS TO 100%%  (%d CR)" % shield_cost
	shield_btn.disabled = GameState.shield_hp >= GameState.shield_max or GameState.credits < shield_cost
	ShibuyaLcarsUI.style_lcars_button(shield_btn, ShibuyaLcarsUI.COL_CYAN)
	shield_btn.pressed.connect(func() -> void:
		GameState.credits -= shield_cost
		GameState.shield_hp = GameState.shield_max
		_sync_ship_systems()
		_refresh_terminal()
	)
	_terminal_shell.content_box.add_child(shield_btn)

	var fuel_cost := (100 - GameState.fuel_pct) * 2
	var fuel_btn := Button.new()
	fuel_btn.text = "TOP OFF REACTION MASS TO 100%%  (%d CR)" % fuel_cost
	fuel_btn.disabled = GameState.fuel_pct >= 100 or GameState.credits < fuel_cost
	ShibuyaLcarsUI.style_lcars_button(fuel_btn, ShibuyaLcarsUI.COL_YELLOW)
	fuel_btn.pressed.connect(func() -> void:
		GameState.credits -= fuel_cost
		GameState.fuel_pct = 100
		_refresh_terminal()
	)
	_terminal_shell.content_box.add_child(fuel_btn)


func _add_dry_dock_button(list: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_YELLOW, 2)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.text = "PACIFICA DRY DOCK // STARSHIP CREATOR"
	row.add_child(lbl)

	var btn := Button.new()
	btn.text = "OPEN DRY DOCK"
	ShibuyaLcarsUI.style_lcars_button(btn, ShibuyaLcarsUI.COL_YELLOW)
	btn.pressed.connect(func() -> void:
		_close_terminal()
		GameState.builder_mode = "hero_ship"
		GameState.builder_return_scene = "res://scenes/SpacePlayground.tscn"
		GameState.spawn_in_promenade = true
		GameState.spawn_at_berth = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().change_scene_to_file("res://scenes/ShipCreator.tscn")
	)
	row.add_child(btn)
	list.add_child(row)


func _refresh_terminal() -> void:
	var list := _terminal_shell.content_box
	for c in list.get_children():
		c.queue_free()

	_terminal_shell.status_label.text = "CR %s  |  CARGO %d/%dt  |  HULL %d/%d  |  SHLD %d/%d  |  FUEL %d%%" % [
		ShibuyaLcarsUI.format_int(GameState.credits),
		GameState.total_cargo(),
		GameState.cargo_cap,
		GameState.hull_hp,
		GameState.hull_max,
		GameState.shield_hp,
		GameState.shield_max,
		GameState.fuel_pct,
	]

	match active_terminal_id:
		"goods":
			_terminal_shell.set_theme_accent(ShibuyaLcarsUI.COL_EMERALD, "TRD-24")
			_terminal_shell.title_label.text = "COMMODITIES // PROVISIONS 24H"
			for item in Economy.COMMODITIES:
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 8)
				var lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_WHITE, 2)
				lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lbl.text = "%s  BUY %d / SELL %d CR  [HELD: %d]" % [String(item).to_upper(), GameState.buy_price(item), GameState.sell_price(item), GameState.cargo[item]]
				row.add_child(lbl)

				var buy_btn := Button.new()
				buy_btn.text = "+1 BUY"
				buy_btn.disabled = GameState.credits < GameState.buy_price(item) or GameState.total_cargo() >= GameState.cargo_cap
				ShibuyaLcarsUI.style_lcars_button(buy_btn, ShibuyaLcarsUI.COL_EMERALD)
				buy_btn.pressed.connect(func() -> void:
					GameState.credits -= GameState.buy_price(item)
					GameState.cargo[item] += 1
					_sync_ship_systems()
					_refresh_terminal()
				)
				row.add_child(buy_btn)

				var sell_btn := Button.new()
				sell_btn.text = "-1 SELL"
				sell_btn.disabled = int(GameState.cargo[item]) <= 0
				ShibuyaLcarsUI.style_lcars_button(sell_btn, ShibuyaLcarsUI.COL_PEACH)
				sell_btn.pressed.connect(func() -> void:
					GameState.credits += GameState.sell_price(item)
					GameState.cargo[item] -= 1
					_sync_ship_systems()
					_refresh_terminal()
				)
				row.add_child(sell_btn)
				list.add_child(row)

		"bar":
			_terminal_shell.set_theme_accent(ShibuyaLcarsUI.COL_PINK, "BBS-09")
			_terminal_shell.title_label.text = "STARPORT LOUNGE // BBS CONTRACTS"
			for m in GameState.missions:
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 8)
				var lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_WHITE, 2)
				lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lbl.text = "%s  (%d CR)" % [m["title"], m["reward"]]
				row.add_child(lbl)

				var btn := Button.new()
				btn.text = "ACCEPTED" if m["accepted"] else "ACCEPT"
				btn.disabled = bool(m["accepted"])
				ShibuyaLcarsUI.style_lcars_button(btn, ShibuyaLcarsUI.COL_PINK)
				btn.pressed.connect(func() -> void:
					m["accepted"] = true
					_refresh_terminal()
				)
				row.add_child(btn)
				list.add_child(row)

		"parts":
			_terminal_shell.set_theme_accent(ShibuyaLcarsUI.COL_CYAN, "OUT-02")
			_terminal_shell.title_label.text = "COALITION SHIP OUTFITTER"
			_add_dry_dock_button(list)
			for p in GameState.parts:
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 8)
				var lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_WHITE, 2)
				lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lbl.text = "%s  (%d CR)" % [p["name"], p["cost"]]
				row.add_child(lbl)

				var btn := Button.new()
				btn.text = "INSTALLED" if p["owned"] else "INSTALL"
				btn.disabled = bool(p["owned"]) or GameState.credits < int(p["cost"])
				ShibuyaLcarsUI.style_lcars_button(btn, ShibuyaLcarsUI.COL_CYAN)
				btn.pressed.connect(func() -> void:
					GameState.credits -= int(p["cost"])
					p["owned"] = true
					var ukey := String(p.get("upgrade_key", ""))
					if not ukey.is_empty():
						station.set_ship_upgrade_visible(ukey, true)
					if String(p["name"]).begins_with("Cargo"):
						GameState.cargo_cap += 10
					elif String(p["name"]).begins_with("Shield"):
						GameState.shield_max += 40
						GameState.shield_hp = GameState.shield_max
					_sync_ship_systems()
					_refresh_terminal()
				)
				row.add_child(btn)
				list.add_child(row)

		"repair":
			_terminal_shell.set_theme_accent(ShibuyaLcarsUI.COL_PEACH, "SVC-04")
			_terminal_shell.title_label.text = "COALITION FUEL + REPAIR"
			_add_repair_buttons()

		"airlock_quick":
			_terminal_shell.set_theme_accent(ShibuyaLcarsUI.COL_PEACH, "SVC-A1")
			_terminal_shell.title_label.text = "BERTH A-1 // QUICK AIRLOCK SERVICE"
			_add_dry_dock_button(list)
			_add_repair_buttons()

		"ship_log":
			_terminal_shell.set_theme_accent(ShibuyaLcarsUI.COL_LAVENDER, "LOG-03")
			_terminal_shell.title_label.text = "FLOOR 3 // SHIP LOG & DCT CODEX"
			var installed_names: Array[String] = []
			for p in GameState.parts:
				if bool(p["owned"]):
					installed_names.append(String(p["name"]))
			var upg_lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_CYAN_LIGHT, 2)
			upg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			upg_lbl.text = "INSTALLED HARDPOINTS: %s" % (", ".join(installed_names) if not installed_names.is_empty() else "Stock 5-Deck Corvette")
			list.add_child(upg_lbl)

			var active_jobs: Array[String] = []
			for m in GameState.missions:
				if bool(m["accepted"]):
					active_jobs.append("%s (%d Cr)" % [m["title"], m["reward"]])
			var job_lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_YELLOW, 2)
			job_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			job_lbl.text = "ACTIVE CONTRACTS: %s" % (" | ".join(active_jobs) if not active_jobs.is_empty() else "None — visit Starport Lounge")
			list.add_child(job_lbl)

			var news_lbl := ShibuyaLcarsUI.make_stroked_label(13, ShibuyaLcarsUI.COL_WHITE, 2)
			news_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			news_lbl.text = (
				"DCT DISPATCH: Earth work-visa quotas for Island 3 Promenade Bay updated.\n"
				+ "ATLANTIS-TECH: Genuine Pre-Dryas hull alloys available at Ship Outfitter.\n"
				+ "BERTH A-1: Telescoping gangway connected to Floor 2 Cargo Airlock."
			)
			list.add_child(news_lbl)

		"ship_helm":
			_terminal_shell.set_theme_accent(ShibuyaLcarsUI.COL_YELLOW, "NAV-05")
			_terminal_shell.title_label.text = "FLOOR 5 // BRIDGE COURSE PLOTTER"
			var course_lbl := ShibuyaLcarsUI.make_stroked_label(14, ShibuyaLcarsUI.COL_YELLOW, 2)
			course_lbl.text = "PLOTTED COURSE: %s" % GameState.selected_star
			list.add_child(course_lbl)

			for sr in GameState.star_routes:
				var route_btn := Button.new()
				var selected := sr == GameState.selected_star
				route_btn.text = ("[SELECTED] " + sr) if selected else sr
				ShibuyaLcarsUI.style_lcars_button(route_btn, ShibuyaLcarsUI.COL_CYAN, selected)
				route_btn.pressed.connect(func() -> void:
					GameState.selected_star = sr
					_refresh_terminal()
				)
				list.add_child(route_btn)

			var launch_btn := Button.new()
			launch_btn.text = "ENGAGE DRIVE — UNDOCK FROM BERTH A-1"
			ShibuyaLcarsUI.style_lcars_button(launch_btn, ShibuyaLcarsUI.COL_EMERALD, true)
			launch_btn.pressed.connect(func() -> void:
				_close_terminal()
				transition_requested.emit("launch", 0)
			)
			list.add_child(launch_btn)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if _mahjong != null and _mahjong.seated:
		if event.keycode == KEY_ESCAPE:
			_stand_mahjong()
		return
	if active_terminal_id != "":
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_E:
			_close_terminal()
		return
	if event.keycode == KEY_E and not nearby_station.is_empty():
		_open_terminal(String(nearby_station["id"]))
	elif event.keycode == KEY_R:
		_spawn_player_on_promenade()
	elif event.keycode == KEY_F1:
		get_tree().change_scene_to_file("res://scenes/Milestone1Demo.tscn")
	elif event.keycode == KEY_F2:
		transition_requested.emit("ship", TNGShipInteriorScene.default_boarding_deck())
	elif event.keycode == KEY_F3 and ps2_post != null:
		ps2_post.cycle_preset()
	elif event.keycode == KEY_F4:
		transition_requested.emit("hangar", 0)


func _current_location_label() -> String:
	if station.parked_ship != null:
		var local_p := station.parked_ship.global_transform.affine_inverse() * player.global_position
		if absf(local_p.x) < 6.0 and absf(local_p.z) < 6.2 and local_p.y >= -0.4 and local_p.y <= 18.2:
			if local_p.y < 3.4:
				return "HERO SHIP // FLOOR 1: ENGINEERING"
			if local_p.y < 7.0:
				return "HERO SHIP // FLOOR 2: CARGO BAY"
			if local_p.y < 10.6:
				return "HERO SHIP // FLOOR 3: LIVING SPACE"
			if local_p.y < 14.2:
				return "HERO SHIP // FLOOR 4: QUARTERS"
			return "HERO SHIP // FLOOR 5: BRIDGE"
	return "PROMENADE BAY // %s" % station.station_name.to_upper()


func _process(_delta: float) -> void:
	if player == null:
		return
	nearby_station = {}
	var best_dist := INF
	var xf := station.hull_pivot.global_transform
	for s in station.promenade_stations:
		var world_p := xf * (s["local_pos"] as Vector3)
		var max_r: float = float(s.get("radius", DEFAULT_INTERACT_RADIUS))
		var d := player.global_position.distance_to(world_p)
		if d <= max_r and d < best_dist:
			best_dist = d
			nearby_station = s

	if _lbl_loc != null:
		_lbl_loc.text = _current_location_label()
		_lbl_mode_pill.text = "LIFT" if player.ladder_count > 0 else ("ZERO-G" if player.zero_g_active else "1.0G")
		_lbl_creds.text = "%s CR" % ShibuyaLcarsUI.format_int(GameState.credits)
		_lbl_cargo.text = "CARGO %d/%dT" % [GameState.total_cargo(), GameState.cargo_cap]
		_lbl_jobs.text = "JOBS %d" % GameState.active_mission_count()
		_bar_hull.set_value(GameState.hull_ratio())
		_bar_shld.set_value(GameState.shield_ratio())
		_bar_fuel.set_value(float(GameState.fuel_pct) / 100.0)
		var res_label := ps2_post.get_preset_label() if ps2_post != null else "Native"
		_lbl_video.text = "VIDEO [F3]: %s" % res_label.to_upper()

	if _prompt_card != null:
		if nearby_station.is_empty():
			_prompt_card.visible = false
		else:
			_prompt_card.visible = true
			var txt := String(nearby_station["label"]).replace("[E] ", "").replace("\n", " — ")
			_lbl_prompt_key.text = "E"
			_lbl_prompt_text.text = txt.to_upper()
