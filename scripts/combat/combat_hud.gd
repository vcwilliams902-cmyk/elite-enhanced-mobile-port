class_name CombatHud
extends CanvasLayer

## What the pilot sees in a fight: a bracket on every hostile, a bigger one on the locked target with its range and
## health, an arrow at the screen's edge when the target is off to the side or behind, and the phasers' heat.

const HOSTILE := SpaceUI.COL_RED
const LOCKED := SpaceUI.COL_AMBER
const COOL := SpaceUI.COL_CYAN

var manager: CombatManager = null
var _ctl: _Overlay


class _Overlay extends Control:
	var hud: CombatHud

	func _draw() -> void:
		if hud != null:
			hud.paint(self)


func _ready() -> void:
	layer = 40
	_ctl = _Overlay.new()
	_ctl.hud = self
	_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ctl.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_ctl)


func _process(_delta: float) -> void:
	if visible:
		_ctl.queue_redraw()


func paint(c: Control) -> void:
	if manager == null or manager.ship == null:
		return
	var font := ThemeDB.fallback_font
	var size := c.size
	for s in manager.hostiles:
		var is_target := s == manager.target
		var col := LOCKED if is_target else HOSTILE
		var p: Variant = manager.screen_point(s.global_position)
		var dist := s.global_position.distance_to(manager.ship.global_position)
		if p == null or not Rect2(Vector2.ZERO, size).grow(-24.0).has_point(p):
			if is_target:
				_edge_arrow(c, s.global_position, col)
			continue
		var r := 22.0 if not is_target else 34.0
		_corners(c, p, r, col, 2.0 if is_target else 1.4)
		if is_target:
			var txt := "%s  %s  %s" % [s.label, _range_text(dist), _closing_text()]
			c.draw_string(font, p + Vector2(-r, -r - 8.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
			var bar_y := r + 6.0
			if s.max_shield > 0.0:
				var sbar := Rect2(p + Vector2(-r, bar_y), Vector2(r * 2.0, 4.0))
				c.draw_rect(sbar, Color(0, 0, 0, 0.55))
				c.draw_rect(Rect2(sbar.position, Vector2(sbar.size.x * s.shield_ratio(), sbar.size.y)), COOL)
				bar_y += 6.0
			var bar := Rect2(p + Vector2(-r, bar_y), Vector2(r * 2.0, 5.0))
			c.draw_rect(bar, Color(0, 0, 0, 0.55))
			c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * s.health_ratio(), bar.size.y)), col)
			var lead_p: Variant = manager.lead_screen_point()
			if lead_p != null:
				c.draw_arc(lead_p, 8.0, 0.0, TAU, 16, LOCKED, 1.6)
	# Mineable mineral-veined asteroids & scoopable resource chunks
	var af := manager.asteroid_field
	var has_rock_lock := false
	if af != null:
		for i in af.asteroids.size():
			var a: Dictionary = af.asteroids[i]
			var node := a["node"] as Node3D
			var is_locked := i == af.locked_rock_idx and manager.target == null
			if is_locked:
				has_rock_lock = true
			var col := ResourceZones.material_color(String(a["item"]))
			var p: Variant = manager.screen_point(node.global_position)
			var dist := node.global_position.distance_to(manager.ship.global_position)
			if p == null or not Rect2(Vector2.ZERO, size).grow(-24.0).has_point(p):
				if is_locked:
					_edge_arrow(c, node.global_position, col)
				continue
			if is_locked:
				var r := 28.0
				_corners(c, p, r, col, 2.0)
				var txt := "VEIN: %s  %s" % [String(a["item"]).to_upper(), _range_text(dist)]
				c.draw_string(font, p + Vector2(-r, -r - 8.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
				var ratio := clampf(float(a["hp"]) / maxf(1.0, float(a["max_hp"])), 0.0, 1.0)
				var bar := Rect2(p + Vector2(-r, r + 6.0), Vector2(r * 2.0, 4.0))
				c.draw_rect(bar, Color(0, 0, 0, 0.55))
				c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), col)
			elif dist < 2800.0:
				_corners(c, p, 12.0, Color(col.r, col.g, col.b, 0.55), 1.2)
		for ch: Dictionary in af.chunks:
			var cnode := ch["node"] as Node3D
			var cp: Variant = manager.screen_point(cnode.global_position)
			if cp == null or not Rect2(Vector2.ZERO, size).grow(-18.0).has_point(cp):
				continue
			var cdist := cnode.global_position.distance_to(manager.ship.global_position)
			var ccol := ResourceZones.material_color(String(ch["item"]))
			var d := 8.0
			var pts := PackedVector2Array([cp + Vector2(0, -d), cp + Vector2(d, 0), cp + Vector2(0, d), cp + Vector2(-d, 0), cp + Vector2(0, -d)])
			c.draw_polyline(pts, ccol, 1.8)
			if cdist < 1400.0:
				c.draw_string(font, cp + Vector2(11.0, 4.0), "%s %s" % [String(ch["item"]).to_upper(), _range_text(cdist)], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ccol)

	# phaser heat, bottom right above the speed readout (bottom centre belongs to the docking prompt)
	var w := 252.0
	var bar2 := Rect2(Vector2(size.x - w - 32.0, size.y - 176.0), Vector2(w, 8.0))
	var heat_k := manager.heat / CombatManager.OVERHEAT
	var hc := COOL.lerp(HOSTILE, clampf((heat_k - 0.5) * 2.0, 0.0, 1.0))
	if manager.overheated:
		hc = HOSTILE
	c.draw_rect(bar2.grow(2.0), Color(0, 0, 0, 0.55))
	c.draw_rect(Rect2(bar2.position, Vector2(bar2.size.x * heat_k, bar2.size.y)), hc)
	var label := "PHASERS OVERHEATED"
	if not manager.overheated:
		if manager.target != null:
			label = "PHASERS  [X] FIRE  [R] LOCK"
		elif has_rock_lock:
			label = "MINING PHASERS  [X] MINE  [R] NEXT ROCK"
		else:
			label = "PHASERS  NO TARGET  [R] LOCK"
	c.draw_string(SpaceUI.font_header(), bar2.position + Vector2(0.0, -8.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, hc)
	var assist := "COMBAT ASSIST ON  [G]" if manager.assist_on else "COMBAT ASSIST OFF  [G]"
	c.draw_string(SpaceUI.font_header(), bar2.position + Vector2(0.0, 26.0), assist, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, LOCKED if manager.assist_on else SpaceUI.COL_TEXT_DIM)
	var tags: Array[String] = []
	if manager.has_seeker_fitted():
		var m_lbl := "SEEKER LOCKED [Y]" if manager.missile_lock >= 1.0 else ("LOCK %d%%" % roundi(manager.missile_lock * 100.0))
		tags.append("%s (%d)" % [m_lbl, manager.seeker_ammo_left()])
	var gs := get_node_or_null("/root/GameState")
	if gs != null:
		for u: Dictionary in (gs.call("ship_stats") as Dictionary).get("utilities", []):
			if not bool(u.get("powered", false)):
				continue
			var uk := String(u.get("kind", ""))
			var ammo := int(gs.call("ammo_for_slot", String(u["key"])))
			if uk == "chaff":
				tags.append("[8] CHAFF:%d" % ammo)
			elif uk == "scb":
				tags.append("[9] SCB:%d" % ammo)
			elif uk == "heatsink":
				tags.append("[0] SINK:%d" % ammo)
	if manager.chaff_timer > 0.0:
		tags.append("CHAFF ACTIVE")
	if manager.silent_cool_timer > 0.0:
		tags.append("COOL RUN")
	if not tags.is_empty():
		c.draw_string(SpaceUI.font_header(), bar2.position + Vector2(0.0, 42.0), " · ".join(tags), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COOL)


func _closing_text() -> String:
	var v := manager.closing_speed
	return "%s%d M/S" % ["+" if v >= 0.0 else "-", roundi(absf(v))] if manager.assist_on else ""


func _range_text(dist: float) -> String:
	return "%.1f KM" % (dist / 1000.0) if dist >= 1000.0 else "%d M" % roundi(dist)


func _corners(c: Control, p: Vector2, r: float, col: Color, w: float) -> void:
	var k := r * 0.45
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var corner := p + Vector2(sx * r, sy * r)
			c.draw_line(corner, corner - Vector2(sx * k, 0.0), col, w)
			c.draw_line(corner, corner - Vector2(0.0, sy * k), col, w)


func _edge_arrow(c: Control, world: Vector3, col: Color) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var local := cam.global_transform.affine_inverse() * world
	var dir := Vector2(local.x, -local.y)
	if dir.length() < 0.001:
		dir = Vector2(0.0, 1.0)
	dir = dir.normalized()
	var centre := c.size * 0.5
	var p := centre + dir * minf(centre.x, centre.y) * 0.82
	var side := Vector2(-dir.y, dir.x)
	c.draw_colored_polygon(PackedVector2Array([p + dir * 14.0, p - dir * 8.0 + side * 10.0, p - dir * 8.0 - side * 10.0]), col)
