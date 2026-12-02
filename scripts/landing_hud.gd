class_name LandingHud
extends Control

## Pad display for manual landings: the pad from above with the ship on it, height, sink rate and tilt.
## Shown only near the pad. Green means the number is inside the touchdown limits.

const RANGE_M := 60.0

var _off := Vector3.ZERO
var _vel := Vector3.ZERO
var _tilt := 0.0
var _assist := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func update_from(ship: HeroShip) -> void:
	visible = not ship.docked and not ship.departing and ship.near_pad()
	if not visible:
		return
	var pad_inv := ship.dock_target.global_transform.basis.orthonormalized().inverse()
	_off = ship.pad_offset()
	_vel = pad_inv * ship.linear_velocity
	_tilt = ship.pad_tilt_deg()
	_assist = ship.landing_assist or ship.autopilot == HeroShip.AutopilotMode.APPROACH_DOCK
	queue_redraw()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var side := minf(size.y - 34.0, 150.0)
	var c := Vector2(size.x * 0.5 - 26.0, side * 0.5 + 6.0)
	var r := side * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), SpaceUI.COL_BG_HUD)
	draw_rect(Rect2(0.0, 0.0, 3.0, size.y), SpaceUI.COL_AMBER)
	draw_rect(Rect2(Vector2.ZERO, size), SpaceUI.COL_BORDER_HI, false, 1.2)

	# Pad from above, plaza toward the bottom
	var k := r / RANGE_M
	draw_arc(c, 26.0 * k, 0.0, TAU, 32, SpaceUI.COL_CYAN, 1.5, true)
	draw_arc(c, HeroShip.LAND_LATERAL_M * k, 0.0, TAU, 24, SpaceUI.COL_GREEN, 1.5, true)
	draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), Color(SpaceUI.COL_BORDER_HI, 0.55), 1.0)
	draw_line(c + Vector2(0.0, -r), c + Vector2(0.0, r), Color(SpaceUI.COL_BORDER_HI, 0.55), 1.0)

	var lateral := Vector2(_off.x, _off.z)
	var on_pad := lateral.length() < HeroShip.LAND_LATERAL_M
	var dot := lateral * k
	dot = dot.limit_length(r - 6.0)
	var p := c + Vector2(dot.x, -dot.y)
	var col := SpaceUI.COL_GREEN if on_pad else SpaceUI.COL_AMBER
	var drift := Vector2(_vel.x, -_vel.z) * k * 2.0
	draw_line(p, p + drift.limit_length(r), col, 2.0, true)
	draw_circle(p, 6.5, SpaceUI.COL_BLACK)
	draw_circle(p, 4.5, col)

	# Height bar
	var bx := size.x - 44.0
	draw_rect(Rect2(bx, 8.0, 12.0, side - 6.0), SpaceUI.COL_TRACK)
	draw_rect(Rect2(bx, 8.0, 12.0, side - 6.0), SpaceUI.COL_BORDER, false, 1.0)
	var ht := clampf(_off.y / 300.0, 0.0, 1.0)
	var bar_h := (side - 6.0) * sqrt(ht)
	draw_rect(Rect2(bx, 8.0 + (side - 6.0) - bar_h, 12.0, bar_h), SpaceUI.COL_CYAN)

	var sink := -_vel.y
	var y := size.y - 10.0
	_text(font, Vector2(10.0, y), "ALT %d" % roundi(maxf(0.0, _off.y)), SpaceUI.COL_TEXT)
	_text(font, Vector2(72.0, y), "SINK %.0f" % sink, SpaceUI.COL_GREEN if sink < HeroShip.LAND_SPEED else SpaceUI.COL_RED)
	_text(font, Vector2(134.0, y), "TILT %d°" % roundi(_tilt), SpaceUI.COL_GREEN if _tilt < HeroShip.LAND_TILT_DEG else SpaceUI.COL_RED)
	if _assist:
		_text(font, Vector2(size.x - 36.0, y), "AUTO", SpaceUI.COL_AMBER_HI)


func _text(font: Font, pos: Vector2, text: String, col: Color) -> void:
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
