class_name CombatHud
extends CanvasLayer

## What the pilot sees in a fight: a bracket on every hostile, a bigger one on the locked target with its range and
## health, an arrow at the screen's edge when the target is off to the side or behind, and the phasers' heat.

const HOSTILE := Color(1.0, 0.32, 0.22)
const LOCKED := Color(1.0, 0.78, 0.25)
const COOL := Color(0.45, 0.9, 1.0)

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
			var bar := Rect2(p + Vector2(-r, r + 6.0), Vector2(r * 2.0, 5.0))
			c.draw_rect(bar, Color(0, 0, 0, 0.55))
			c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * s.health_ratio(), bar.size.y)), col)
	# phaser heat, bottom centre
	var w := 220.0
	var bar2 := Rect2(Vector2(size.x * 0.5 - w * 0.5, size.y - 54.0), Vector2(w, 8.0))
	var heat_k := manager.heat / CombatManager.OVERHEAT
	var hc := COOL.lerp(HOSTILE, clampf((heat_k - 0.5) * 2.0, 0.0, 1.0))
	if manager.overheated:
		hc = HOSTILE
	c.draw_rect(bar2.grow(2.0), Color(0, 0, 0, 0.55))
	c.draw_rect(Rect2(bar2.position, Vector2(bar2.size.x * heat_k, bar2.size.y)), hc)
	var label := "PHASERS OVERHEATED" if manager.overheated else ("PHASERS  [X] FIRE  [R] LOCK" if manager.target != null else "PHASERS  NO TARGET  [R] LOCK")
	c.draw_string(font, bar2.position + Vector2(0.0, -8.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, hc)
	var assist := "COMBAT ASSIST ON  [G]" if manager.assist_on else "COMBAT ASSIST OFF  [G]"
	c.draw_string(font, bar2.position + Vector2(0.0, 26.0), assist, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, LOCKED if manager.assist_on else Color(0.7, 0.7, 0.75))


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
