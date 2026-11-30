class_name SpaceUI
extends RefCounted

## 2kSpace Tactical Avionics UI Toolkit.
## Combines color-coded department blocks & tactile console buttons with Elite Dangerous / X4-style
## orthogonal chamfered frames, 1px precision hairlines, and high-contrast tabular readability.

# Core Surfaces & Neutrals
const COL_BLACK := Color("#070a0f")
const COL_BG_DARK := Color(0.055, 0.075, 0.110, 0.95)
const COL_BG_HUD := Color(0.051, 0.068, 0.102, 0.84)
const COL_SURFACE := Color("#121926")
const COL_SURFACE_HI := Color("#1a2436")
const COL_ROW_ALT := Color(0.102, 0.141, 0.212, 0.65)
const COL_BORDER := Color("#2c3a52")
const COL_BORDER_HI := Color("#4b6084")
const COL_TRACK := Color("#182030")

# Typography Colors
const COL_TEXT := Color("#f1f5f9")
const COL_TEXT_DIM := Color("#94a3b8")
const COL_INK := Color("#0a0e14")

# Department & Semantic Accents (Color-Coded Functional Zones)
const COL_AMBER := Color("#e8a238")      # Primary flight instrument / Helm / Nav / V4 Brass
const COL_AMBER_HI := Color("#fbbf58")   # Highlighted amber readout
const COL_CYAN := Color("#38bdf8")       # Engineering / Shields / Systems
const COL_CYAN_HI := Color("#7dd3fc")    # Bright cyan header
const COL_GREEN := Color("#34d399")      # Trade / Cargo / Profit / Nominal
const COL_CORAL := Color("#f57c38")      # Sell / Caution / Secondary warm
const COL_RED := Color("#ef5350")        # Tactical / Damage / Illegal / Danger
const COL_SILVER := Color("#cbd5e1")     # Comms / Log / Neutral

const CHAMFER := 8.0


static func make_label(size: int, col: Color = COL_TEXT, uppercase: bool = false) -> Label:
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_constant_override("outline_size", 0)
	if uppercase:
		lbl.uppercase = true
	return lbl


## Subtle 1px dark drop shadow for floating HUD text over bright space or skies (no thick outlines).
static func make_hud_label(size: int, col: Color = COL_TEXT, uppercase: bool = false) -> Label:
	var lbl := make_label(size, col, uppercase)
	lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.85))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	return lbl


static func make_badge(
	text: String,
	bg: Color,
	fg: Color = COL_INK,
	font_size: int = 11,
	pad_x: int = 8,
	pad_y: int = 2
) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = bg.darkened(0.35)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	panel.add_theme_stylebox_override("panel", sb)

	var lbl := make_label(font_size, fg, true)
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(lbl)
	return panel


static func _make_btn_style(
	bg: Color,
	border_col: Color,
	left_bar_px: int,
	border_px: int = 1
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border_col
	sb.border_width_left = left_bar_px
	sb.border_width_top = border_px
	sb.border_width_right = border_px
	sb.border_width_bottom = border_px
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


## Tactile color-coded tactical button: 4px department accent bar on left, dark slate body at rest,
## crisp solid accent fill with dark ink on hover/focus.
static func style_button(btn: Button, accent: Color = COL_AMBER, is_primary: bool = false) -> void:
	var rest_bg := accent.lerp(COL_SURFACE, 0.78) if is_primary else COL_SURFACE
	var rest_border := accent if is_primary else accent.lerp(COL_BORDER, 0.35)
	var rest_sb := _make_btn_style(rest_bg, rest_border, 4, 1)
	var hover_sb := _make_btn_style(accent, accent.lightened(0.20), 4, 1)
	var pressed_sb := _make_btn_style(accent.darkened(0.18), COL_TEXT, 4, 1)
	var dis_sb := _make_btn_style(Color(0.08, 0.10, 0.14, 0.75), COL_BORDER.darkened(0.35), 3, 1)

	btn.add_theme_stylebox_override("normal", rest_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("focus", hover_sb)
	btn.add_theme_stylebox_override("pressed", pressed_sb)
	btn.add_theme_stylebox_override("disabled", dis_sb)

	btn.add_theme_font_size_override("font_size", 13)
	btn.add_theme_color_override("font_color", COL_TEXT)
	btn.add_theme_color_override("font_hover_color", COL_INK)
	btn.add_theme_color_override("font_focus_color", COL_INK)
	btn.add_theme_color_override("font_pressed_color", COL_INK)
	btn.add_theme_color_override("font_disabled_color", Color(0.42, 0.48, 0.58, 0.8))


static func format_dist(m: float) -> String:
	if m < 1000.0:
		return "%d m" % roundi(m)
	var km := m / 1000.0
	if km < 10000.0:
		return "%.1f km" % km
	if km < 1.0e6:
		return "%s km" % format_int(roundi(km))
	return "%.2f M km" % (km / 1.0e6)


static func format_speed(ms: float, signed: bool = false) -> String:
	var sgn := "+" if signed and ms >= 0.0 else ""
	if absf(ms) < 10000.0:
		return "%s%d m/s" % [sgn, roundi(ms)]
	if absf(ms) < 1.0e6:
		return "%s%.1f km/s" % [sgn, ms / 1000.0]
	return "%s%s km/s" % [sgn, format_int(roundi(ms / 1000.0))]


static func format_int(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "," + out
		out = s[i] + out
		count += 1
	return ("-" + out) if n < 0 else out


static func _chamfer_poly(w: float, h: float, c: float) -> PackedVector2Array:
	var cut := minf(c, minf(w, h) * 0.35)
	return PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(w - cut, 0.0),
		Vector2(w, cut),
		Vector2(w, h),
		Vector2(cut, h),
		Vector2(0.0, h - cut),
	])


# ==============================================================================
# 1. TACTICAL PANEL (Orthogonal Chamfered HUD Card + Department Color Bar)
# ==============================================================================

class TacticalPanel extends MarginContainer:
	var _bg: Color
	var _border: Color
	var _accent: Color
	var _tag: String
	var _pad_x: int
	var _pad_y: int
	var _chamfer: float

	func _init(
		accent: Color = COL_AMBER,
		bg: Color = COL_BG_HUD,
		border: Color = COL_BORDER,
		pad_x: int = 12,
		pad_y: int = 7,
		tag: String = "",
		chamfer: float = CHAMFER
	) -> void:
		_accent = accent
		_bg = bg
		_border = border
		_pad_x = pad_x
		_pad_y = pad_y
		_tag = tag
		_chamfer = chamfer
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_apply_margins()

	func _apply_margins() -> void:
		var extra_left := 6 if _accent.a > 0.01 else 0
		var extra_top := 16 if not _tag.is_empty() else 0
		add_theme_constant_override("margin_left", _pad_x + extra_left)
		add_theme_constant_override("margin_right", _pad_x)
		add_theme_constant_override("margin_top", _pad_y + extra_top)
		add_theme_constant_override("margin_bottom", _pad_y)

	func add_content(c: Control) -> void:
		add_child(c)

	func set_colors(
		accent: Color,
		bg: Color = COL_BG_HUD,
		border: Color = COL_BORDER,
		tag: String = ""
	) -> void:
		_accent = accent
		_bg = bg
		_border = border
		if not tag.is_empty():
			_tag = tag
		_apply_margins()
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 8.0 or h < 8.0:
			return

		var poly := SpaceUI._chamfer_poly(w, h, _chamfer)
		draw_colored_polygon(poly, _bg)

		# Subtle top hairline accent rule
		var cut := minf(_chamfer, minf(w, h) * 0.35)
		if _accent.a > 0.01:
			# 4px department color bar on the left edge (stops above bottom-left chamfer)
			var bar_h := maxf(4.0, h - cut)
			draw_rect(Rect2(0.0, 0.0, 4.0, bar_h), _accent)
			draw_line(Vector2(4.0, 0.5), Vector2(w - cut, 0.5), Color(_accent, 0.55), 1.5, true)

		# Crisp 1px tactical hairline border
		for i in poly.size():
			draw_line(poly[i], poly[(i + 1) % poly.size()], _border, 1.2, true)

		# Optional compact department tag along top strip
		if not _tag.is_empty():
			var font := ThemeDB.fallback_font
			draw_string(
				font,
				Vector2(10.0, 12.5),
				_tag.to_upper(),
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				10,
				_accent if _accent.a > 0.01 else COL_TEXT_DIM
			)
			draw_line(Vector2(8.0, 16.0), Vector2(w - 8.0, 16.0), Color(_border, 0.65), 1.0)


# ==============================================================================
# 2. TERMINAL SHELL (X4-Style Command Window + Color-Coded Department Header)
# ==============================================================================

class TerminalShell extends Control:
	var title_label: Label
	var code_label: Label
	var status_label: Label
	var content_box: VBoxContainer
	var footer_box: HBoxContainer

	var _accent: Color = COL_AMBER
	var _serial: String = "SYS-01"

	const HEADER_H := 42.0
	const CODE_W := 86.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(880, 520)
		_build_layout()

	func _build_layout() -> void:
		# Left department code badge inside top header bar
		code_label = SpaceUI.make_label(12, COL_INK, true)
		code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		code_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		code_label.position = Vector2(0.0, 0.0)
		code_label.size = Vector2(CODE_W, HEADER_H)
		code_label.text = _serial
		add_child(code_label)

		# Title row right of department code block
		var hdr := HBoxContainer.new()
		hdr.set_anchors_preset(Control.PRESET_TOP_WIDE)
		hdr.offset_left = CODE_W + 16.0
		hdr.offset_top = 4.0
		hdr.offset_right = -24.0
		hdr.offset_bottom = HEADER_H - 4.0
		hdr.add_theme_constant_override("separation", 12)
		hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(hdr)

		title_label = SpaceUI.make_label(18, COL_TEXT, true)
		title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hdr.add_child(title_label)

		# Inner content area below header
		var body := VBoxContainer.new()
		body.set_anchors_preset(Control.PRESET_FULL_RECT)
		body.offset_left = 18.0
		body.offset_top = HEADER_H + 12.0
		body.offset_right = -18.0
		body.offset_bottom = -16.0
		body.add_theme_constant_override("separation", 10)
		add_child(body)

		status_label = SpaceUI.make_label(13, COL_TEXT_DIM, false)
		status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(status_label)

		var sep := ColorRect.new()
		sep.custom_minimum_size = Vector2(0, 1)
		sep.color = COL_BORDER
		body.add_child(sep)

		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		body.add_child(scroll)

		content_box = VBoxContainer.new()
		content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content_box.add_theme_constant_override("separation", 6)
		scroll.add_child(content_box)

		var sep_bot := ColorRect.new()
		sep_bot.custom_minimum_size = Vector2(0, 1)
		sep_bot.color = COL_BORDER
		body.add_child(sep_bot)

		footer_box = HBoxContainer.new()
		footer_box.add_theme_constant_override("separation", 10)
		footer_box.alignment = BoxContainer.ALIGNMENT_END
		body.add_child(footer_box)

	func set_theme_accent(accent: Color, code: String) -> void:
		_accent = accent
		_serial = code
		if code_label != null:
			code_label.text = code
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 120.0 or h < 120.0:
			return

		var cut := 12.0
		var poly := SpaceUI._chamfer_poly(w, h, cut)
		# Soft subtle drop shadow for depth over 3D scenes
		var sh_poly := PackedVector2Array()
		for p in poly:
			sh_poly.append(p + Vector2(0.0, 6.0))
		draw_colored_polygon(sh_poly, Color(0.0, 0.0, 0.0, 0.45))

		# Main obsidian slate window
		draw_colored_polygon(poly, COL_BG_DARK)

		# Top header strip
		var hdr_poly := PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(w - cut, 0.0),
			Vector2(w, cut),
			Vector2(w, HEADER_H),
			Vector2(0.0, HEADER_H),
		])
		draw_colored_polygon(hdr_poly, COL_SURFACE)

		# Solid department-colored block on top-left (LCARS functional color-coding, zero elbow/pill)
		draw_rect(Rect2(0.0, 0.0, CODE_W, HEADER_H), _accent)
		# Crisp 2px top accent rule spanning the header
		draw_line(Vector2(CODE_W, 1.0), Vector2(w - cut, 1.0), _accent, 2.0, true)
		# Header bottom hairline divider
		draw_line(Vector2(0.0, HEADER_H), Vector2(w, HEADER_H), COL_BORDER_HI, 1.2)

		# Crisp outer hairline border
		for i in poly.size():
			draw_line(poly[i], poly[(i + 1) % poly.size()], COL_BORDER_HI, 1.5, true)

		# Subtle corner registration ticks (bottom-right)
		draw_line(Vector2(w - 18.0, h - 1.0), Vector2(w - 1.0, h - 1.0), _accent, 2.0)
		draw_line(Vector2(w - 1.0, h - 18.0), Vector2(w - 1.0, h - 1.0), _accent, 2.0)


# ==============================================================================
# 3. INSTRUMENT BAR (Elite-Style Straight Recessed Segmented Meter)
# ==============================================================================

class InstrumentBar extends Control:
	var _prefix: String
	var _seg_count: int
	var _low_col: Color
	var _mid_col: Color
	var _high_col: Color
	var _ratio: float = 1.0
	var _text_override: String = ""

	func _init(
		prefix: String = "SYS",
		seg_count: int = 12,
		low_col: Color = COL_RED,
		mid_col: Color = COL_AMBER,
		high_col: Color = COL_GREEN
	) -> void:
		_prefix = prefix
		_seg_count = maxi(4, seg_count)
		_low_col = low_col
		_mid_col = mid_col
		_high_col = high_col
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(204, 18)

	func set_value(ratio: float, text_override: String = "") -> void:
		var nr := clampf(ratio, 0.0, 1.0)
		if absf(nr - _ratio) < 0.002 and text_override == _text_override:
			return
		_ratio = nr
		_text_override = text_override
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 48.0 or h < 10.0:
			return
		var font := ThemeDB.fallback_font
		var label_w := 40.0
		var val_w := 42.0
		var baseline := h * 0.5 + 4.0
		draw_string(font, Vector2(0.0, baseline), _prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_TEXT_DIM)

		var bx := label_w + 4.0
		var bw := maxf(36.0, w - label_w - val_w - 8.0)
		var bh := h - 6.0
		var by := 3.0

		# Recessed track with 1px hairline border
		draw_rect(Rect2(bx, by, bw, bh), COL_TRACK)
		draw_rect(Rect2(bx, by, bw, bh), COL_BORDER, false, 1.0)

		var pad := 2.0
		var ix := bx + pad
		var iy := by + pad
		var in_w := bw - pad * 2.0
		var in_h := bh - pad * 2.0

		var active := roundi(_ratio * float(_seg_count))
		if _ratio > 0.01:
			active = maxi(1, active)
		var gap := 2.0
		var seg_w := (in_w - gap * float(_seg_count - 1)) / float(_seg_count)
		var fill_col := _low_col.lerp(_mid_col, clampf(_ratio * 2.0, 0.0, 1.0)) if _ratio < 0.5 else _mid_col.lerp(_high_col, clampf((_ratio - 0.5) * 2.0, 0.0, 1.0))

		for i in _seg_count:
			var sx := ix + float(i) * (seg_w + gap)
			var c := fill_col if i < active else Color(0.18, 0.24, 0.34, 0.55)
			draw_rect(Rect2(sx, iy, seg_w, in_h), c)

		var txt := _text_override if not _text_override.is_empty() else "%d%%" % roundi(_ratio * 100.0)
		draw_string(font, Vector2(bx + bw + 6.0, baseline), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, fill_col)


# ==============================================================================
# 4. GUIDE ARROW WIDGET (Clean Tactical Bearing Chevron + Chamfered Distance Tag)
# ==============================================================================

class GuideArrowWidget extends Control:
	var _angle: float = 0.0
	var _dist_m: float = 0.0
	var _target_name: String = "TARGET"
	var _is_behind: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(150, 74)

	func set_data(angle_rad: float, dist_m: float, target_name: String, is_behind: bool = false) -> void:
		_angle = angle_rad
		_dist_m = dist_m
		_target_name = target_name.to_upper()
		_is_behind = is_behind
		queue_redraw()

	func _draw() -> void:
		var cx := size.x * 0.5
		var cy := 22.0
		var raw := PackedVector2Array([
			Vector2(0, -15), Vector2(14, 6), Vector2(0, 0), Vector2(-14, 6),
		])
		var cs := cos(_angle)
		var sn := sin(_angle)
		var pts := PackedVector2Array()
		for p in raw:
			pts.append(Vector2(p.x * cs - p.y * sn, p.x * sn + p.y * cs) + Vector2(cx, cy))

		var col := COL_RED if _is_behind else COL_AMBER
		# Two-triangle chevron (safe convexity at all rotations)
		draw_colored_polygon(PackedVector2Array([pts[0], pts[1], pts[2]]), col)
		draw_colored_polygon(PackedVector2Array([pts[0], pts[2], pts[3]]), col)
		for i in pts.size():
			draw_line(pts[i], pts[(i + 1) % pts.size()], COL_BLACK, 1.5, true)

		var dist_str := SpaceUI.format_dist(_dist_m)
		var badge_str := "%s · %s" % [_target_name, dist_str]
		var font := ThemeDB.fallback_font
		var tw := font.get_string_size(badge_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var pw := tw + 18.0
		var ph := 20.0
		var px := cx - pw * 0.5
		var py := 44.0
		draw_rect(Rect2(px, py, pw, ph), COL_BG_HUD)
		draw_rect(Rect2(px, py, 3.0, ph), col)
		draw_rect(Rect2(px, py, pw, ph), COL_BORDER_HI, false, 1.0)
		draw_string(font, Vector2(px + 9.0, py + 14.0), badge_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_TEXT)


# ==============================================================================
# 5. SPEEDO WIDGET (Elite-Style Velocity Readout + Recessed 16-Seg Throttle Bar)
# ==============================================================================

class SpeedoWidget extends Control:
	var _speed_ms: float = 0.0
	var _max_speed: float = 550.0
	var _gear_name: String = "IMPULSE"
	var _gear_col: Color = COL_AMBER
	var _boosting: bool = false
	var _spool: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(252, 88)

	func set_data(
		speed_ms: float,
		max_gear_speed: float,
		gear_name: String,
		gear_col: Color,
		boosting: bool,
		spool_ratio: float
	) -> void:
		_speed_ms = speed_ms
		_max_speed = maxf(1.0, max_gear_speed)
		_gear_name = gear_name.to_upper()
		_gear_col = gear_col
		_boosting = boosting
		_spool = clampf(spool_ratio, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var font := ThemeDB.fallback_font

		var spd_str := "%03d" % roundi(_speed_ms)
		if _speed_ms >= 1000.0:
			spd_str = "%.1fK" % (_speed_ms / 1000.0)
		var spd_sz := 36
		var unit_str := "BOOST" if _boosting else "m/s"
		if _speed_ms >= 10000.0 and not _boosting:
			unit_str = "km/s"
			var kms := _speed_ms / 1000.0
			spd_str = "%.1f" % kms if kms < 1000.0 else ("%.1fK" % (kms / 1000.0) if kms < 1.0e6 else "%.2fM" % (kms / 1.0e6))
		var unit_col := COL_RED if _boosting else COL_AMBER_HI
		var spd_w := font.get_string_size(spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1, spd_sz).x
		var unit_w := font.get_string_size(unit_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var x_unit := w - unit_w - 6.0
		var x_spd := x_unit - spd_w - 8.0
		var y_base := 46.0

		# Subtle dark backing shadow behind speed numerals
		draw_string(font, Vector2(x_spd + 1.5, y_base + 1.5), spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1, spd_sz, Color(0, 0, 0, 0.8))
		draw_string(font, Vector2(x_spd, y_base), spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1, spd_sz, COL_TEXT)
		draw_string(font, Vector2(x_unit + 1.0, y_base + 1.0), unit_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0, 0, 0, 0.8))
		draw_string(font, Vector2(x_unit, y_base), unit_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, unit_col)

		# Crisp rectangular flight-gear tag above unit (zero pill radius)
		var tag := _gear_name
		if _spool > 0.01 and _spool < 0.99:
			tag = "SPOOL %d%%" % roundi(_spool * 100.0)
		var tag_w := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 16.0
		var gx := w - tag_w - 4.0
		var gy := 2.0
		draw_rect(Rect2(gx, gy, tag_w, 18.0), _gear_col)
		draw_string(font, Vector2(gx + 8.0, gy + 13.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_INK)

		# Recessed straight 16-segment throttle/velocity bar
		var bar_w := 228.0
		var bar_h := 18.0
		var bx := w - bar_w - 4.0
		var by := 58.0
		draw_rect(Rect2(bx, by, bar_w, bar_h), COL_BG_HUD)
		draw_rect(Rect2(bx, by, 4.0, bar_h), _gear_col)
		draw_rect(Rect2(bx, by, bar_w, bar_h), COL_BORDER_HI, false, 1.0)

		var ix := bx + 8.0
		var iy := by + 3.0
		var in_w := bar_w - 12.0
		var in_h := bar_h - 6.0
		var ratio := clampf(_speed_ms / _max_speed, 0.0, 1.0)
		var segs := 16
		var active := maxi(1 if _speed_ms > 2.0 else 0, roundi(ratio * float(segs)))
		var seg_gap := 2.0
		var seg_w := (in_w - seg_gap * float(segs - 1)) / float(segs)
		for i in segs:
			var sx := ix + float(i) * (seg_w + seg_gap)
			if i < active:
				var t := float(i) / float(segs - 1)
				var col := COL_CYAN.lerp(COL_AMBER, clampf(t * 2.0, 0.0, 1.0)) if t < 0.5 else COL_AMBER.lerp(COL_RED, clampf((t - 0.5) * 2.0, 0.0, 1.0))
				draw_rect(Rect2(sx, iy, seg_w, in_h), col)
			else:
				draw_rect(Rect2(sx, iy, seg_w, in_h), Color(0.18, 0.24, 0.34, 0.5))


# ==============================================================================
# 6. ORBITAL RADAR WIDGET (Elite-Style Dark-Glass Tactical Scanner)
# ==============================================================================

class OrbitalRadarWidget extends Control:
	var _station_rel := Vector3.ZERO
	var _station_axis_rel := Vector3.FORWARD
	var _station_len := 32800.0
	var _station_rad := 4200.0
	var _dock_rel := Vector3.ZERO
	var _waypoints: Array = []
	var _active_idx := 0
	var _range_m := 28000.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = false
		custom_minimum_size = Vector2(204, 162)

	func set_data(
		station_rel: Vector3,
		station_axis_rel: Vector3,
		station_len: float,
		station_rad: float,
		dock_rel: Vector3,
		waypoints: Array,
		active_idx: int,
		range_m: float = 28000.0
	) -> void:
		_station_rel = station_rel
		_station_axis_rel = station_axis_rel
		_station_len = station_len
		_station_rad = station_rad
		_dock_rel = dock_rel
		_waypoints = waypoints
		_active_idx = active_idx
		_range_m = maxf(2000.0, range_m)
		queue_redraw()

	func _to_radar(rel: Vector3, center: Vector2, scale: float, max_r: float) -> Vector2:
		var v := Vector2(rel.x, rel.z) * scale
		if v.length() > max_r:
			v = v.normalized() * max_r
		return center + v

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var footer_h := 22.0
		var map_h := h - footer_h
		var center := Vector2(w * 0.5, map_h * 0.5 + 5.0)
		var max_r := minf(w, map_h) * 0.40
		var scale := max_r / _range_m

		var poly := SpaceUI._chamfer_poly(w, h, 8.0)
		draw_colored_polygon(poly, COL_BG_HUD)

		# Range rings & hairline crosshairs
		draw_arc(center, max_r * 0.5, 0.0, TAU, 36, Color(COL_AMBER, 0.20), 1.0, true)
		draw_arc(center, max_r, 0.0, TAU, 48, Color(COL_AMBER, 0.38), 1.0, true)
		draw_line(Vector2(center.x - max_r, center.y), Vector2(center.x + max_r, center.y), Color(COL_BORDER_HI, 0.45), 1.0)
		draw_line(Vector2(center.x, center.y - max_r), Vector2(center.x, center.y + max_r), Color(COL_BORDER_HI, 0.45), 1.0)

		# Station footprint projected onto ship XZ plane
		var st_off := Vector2(_station_rel.x, _station_rel.z) * scale
		var st_out := st_off.length() > max_r - 4.0
		if st_out:
			st_off = st_off.normalized() * (max_r - 6.0)
		var st_c := center + st_off
		var ax2 := Vector2(_station_axis_rel.x, _station_axis_rel.z)
		var proj_len := ax2.length()
		var dir2 := ax2.normalized() if proj_len > 0.05 else Vector2(0.0, -1.0)
		var perp2 := Vector2(-dir2.y, dir2.x)
		var half_l := clampf((_station_len * 0.5) * proj_len * scale, 7.0, 8.0 if st_out else max_r * 0.65)
		var half_w := clampf(_station_rad * scale, 4.0, 4.0 if st_out else max_r * 0.26)
		var st_poly := PackedVector2Array([
			st_c - dir2 * half_l - perp2 * half_w,
			st_c + dir2 * half_l - perp2 * half_w,
			st_c + dir2 * half_l + perp2 * half_w,
			st_c - dir2 * half_l + perp2 * half_w,
		])
		draw_colored_polygon(st_poly, Color(0.14, 0.28, 0.46, 0.72))
		for i in 4:
			draw_line(st_poly[i], st_poly[(i + 1) % 4], COL_CYAN, 1.2, true)

		# Docking hub indicator
		var dk_pt := _to_radar(_dock_rel, center, scale, max_r)
		draw_circle(dk_pt, 3.8, COL_GREEN)

		# Waypoints & active dashed guide line
		var active_tag := "BERTH"
		var active_dist := _dock_rel.length()
		for wi in _waypoints.size():
			var wp: Dictionary = _waypoints[wi]
			var rel_p: Vector3 = wp.get("rel_pos", Vector3.ZERO)
			var rp := _to_radar(rel_p, center, scale, max_r)
			if wi == _active_idx:
				active_tag = String(wp.get("short", "NAV"))
				active_dist = rel_p.length()
				draw_dashed_line(center, rp, Color(COL_AMBER, 0.85), 1.6, 5.0, true)
				draw_circle(rp, 4.5, COL_AMBER)
				draw_circle(rp, 2.0, COL_INK)
			else:
				draw_circle(rp, 2.5, COL_CYAN_HI)

		# Player ship chevron pointing UP (-Z forward)
		var tri := PackedVector2Array([
			center + Vector2(0.0, -7.5),
			center + Vector2(5.0, 5.5),
			center + Vector2(0.0, 2.2),
			center + Vector2(-5.0, 5.5),
		])
		draw_colored_polygon(tri, COL_TEXT)

		# Header strip
		var font := ThemeDB.fallback_font
		draw_string(font, Vector2(8.0, 14.0), "SCANNER", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_AMBER)
		var tag_w := font.get_string_size(active_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 10.0
		draw_rect(Rect2(w - tag_w - 8.0, 3.0, tag_w, 14.0), COL_AMBER)
		draw_string(font, Vector2(w - tag_w - 3.0, 13.5), active_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_INK)

		# Clean dark-slate telemetry footer
		draw_rect(Rect2(0.0, map_h, w, footer_h), COL_SURFACE)
		draw_line(Vector2(0.0, map_h), Vector2(w, map_h), COL_BORDER_HI, 1.0)
		var dist_str := SpaceUI.format_dist(active_dist)
		draw_string(font, Vector2(8.0, h - 6.0), dist_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_TEXT)
		var clr_str := "STN %s" % SpaceUI.format_dist(_station_rel.length())
		var clr_w := font.get_string_size(clr_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		draw_string(font, Vector2(w - clr_w - 8.0, h - 6.0), clr_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_CYAN_HI)

		# Outer hairline border + left accent bar
		draw_rect(Rect2(0.0, 0.0, 3.0, h - 8.0), COL_AMBER)
		for i in poly.size():
			draw_line(poly[i], poly[(i + 1) % poly.size()], COL_BORDER_HI, 1.2, true)


# ==============================================================================
# 7. FLIGHT RETICLE OVERLAY (Elite-Style Boresight, Prograde, Mouse Ring, Target)
# ==============================================================================

class FlightReticleOverlay extends Control:
	var _cam: Camera3D
	var _vel: Vector3 = Vector3.ZERO
	var _mouse_aim: bool = false
	var _mouse_vec: Vector2 = Vector2.ZERO
	var _target_pos: Vector3 = Vector3.ZERO
	var _target_name: String = ""
	var _target_dist: float = 0.0
	var _closing_ms: float = 0.0
	var _spool: float = 0.0
	var _docked: bool = false
	var mark_scale: float = 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	func set_flight_data(
		cam: Camera3D,
		vel: Vector3,
		mouse_aim_active: bool,
		mouse_aim_vec: Vector2,
		target_world_pos: Vector3,
		target_name: String,
		target_dist_m: float,
		closing_speed_ms: float,
		spool_ratio: float,
		is_docked: bool
	) -> void:
		_cam = cam
		_vel = vel
		_mouse_aim = mouse_aim_active
		_mouse_vec = mouse_aim_vec
		_target_pos = target_world_pos
		_target_name = target_name
		_target_dist = target_dist_m
		_closing_ms = closing_speed_ms
		_spool = spool_ratio
		_docked = is_docked
		queue_redraw()

	func _draw() -> void:
		var sz := size
		if sz.x < 10.0 or sz.y < 10.0:
			return
		var center := sz * 0.5
		var font := ThemeDB.fallback_font

		# 1. Precision Center Boresight (thin Elite-style center dot + flanking ticks)
		draw_circle(center, 2.0, Color(COL_BLACK, 0.7))
		draw_circle(center, 1.5, COL_AMBER)
		for sgn in [-1.0, 1.0]:
			var p0 := center + Vector2(sgn * 8.0, 0.0)
			var p1 := center + Vector2(sgn * 18.0, 0.0)
			var p2 := center + Vector2(sgn * 18.0, 4.0)
			draw_line(p0, p1, Color(COL_BLACK, 0.65), 3.0, true)
			draw_line(p1, p2, Color(COL_BLACK, 0.65), 3.0, true)
			draw_line(p0, p1, Color(COL_AMBER, 0.90), 1.5, true)
			draw_line(p1, p2, Color(COL_AMBER, 0.90), 1.5, true)

		# 2. Supercruise Spool Arc
		if _spool > 0.01:
			var arc_col := COL_AMBER if _spool < 0.99 else COL_CYAN
			draw_arc(center, 26.0, -PI * 0.5, -PI * 0.5 + TAU * _spool, 32, Color(COL_BLACK, 0.6), 4.0, true)
			draw_arc(center, 26.0, -PI * 0.5, -PI * 0.5 + TAU * _spool, 32, arc_col, 2.0, true)

		# 3. Virtual Mouse-Aim Steering Ring
		if _mouse_aim and not _docked:
			var aim_r := minf(sz.x, sz.y) * 0.24
			var cursor_p := center + _mouse_vec * aim_r
			draw_dashed_line(center, cursor_p, Color(COL_AMBER, 0.65), 1.2, 5.0, true)
			draw_arc(cursor_p, 7.0, 0.0, TAU, 16, Color(COL_BLACK, 0.6), 3.0, true)
			draw_arc(cursor_p, 7.0, 0.0, TAU, 16, COL_AMBER_HI, 1.5, true)

		if _cam == null or not is_instance_valid(_cam):
			return

		# 4. Prograde Velocity Marker
		if _vel.length() > 3.5:
			var pro_world := _cam.global_position + _vel.normalized() * 1000.0
			if not _cam.is_position_behind(pro_world):
				var pp := _cam.unproject_position(pro_world) / mark_scale
				if Rect2(Vector2.ZERO, sz).grow(20.0).has_point(pp):
					draw_arc(pp, 6.0, 0.0, TAU, 16, Color(COL_BLACK, 0.65), 3.0, true)
					draw_arc(pp, 6.0, 0.0, TAU, 16, COL_GREEN, 1.5, true)
					draw_line(pp + Vector2(-11.0, 0.0), pp + Vector2(-6.0, 0.0), COL_GREEN, 1.5, true)
					draw_line(pp + Vector2(6.0, 0.0), pp + Vector2(11.0, 0.0), COL_GREEN, 1.5, true)
					draw_line(pp + Vector2(0.0, -11.0), pp + Vector2(0.0, -6.0), COL_GREEN, 1.5, true)

		# 5. Active Target Bracket / Edge Clamp
		if not _target_name.is_empty():
			var cam_local := _cam.global_transform.affine_inverse() * _target_pos
			var behind := cam_local.z >= -0.5
			var tp: Vector2
			if behind:
				var d2 := Vector2(cam_local.x, -cam_local.y)
				if d2.length_squared() < 1e-4:
					d2 = Vector2(0.0, 1.0)
				tp = center + d2.normalized() * maxf(sz.x, sz.y)
			else:
				tp = _cam.unproject_position(_target_pos) / mark_scale
			var margin := 44.0
			var clamped := Vector2(
				clampf(tp.x, margin, sz.x - margin),
				clampf(tp.y, margin, sz.y - margin)
			)
			var offscreen := behind or not Rect2(Vector2(margin, margin), sz - Vector2(margin * 2.0, margin * 2.0)).has_point(tp)
			var col := COL_RED if offscreen else COL_AMBER_HI
			var r := 13.0 if not offscreen else 9.0
			var d_pts := PackedVector2Array([
				clamped + Vector2(0.0, -r),
				clamped + Vector2(r, 0.0),
				clamped + Vector2(0.0, r),
				clamped + Vector2(-r, 0.0),
			])
			for i in 4:
				draw_line(d_pts[i], d_pts[(i + 1) % 4], Color(COL_BLACK, 0.7), 3.0, true)
				draw_line(d_pts[i], d_pts[(i + 1) % 4], col, 1.6, true)

			var d_str := SpaceUI.format_dist(_target_dist)
			var tag := "%s  %s" % [_target_name, d_str]
			if absf(_closing_ms) > 1.0 and not offscreen:
				tag += "  " + SpaceUI.format_speed(_closing_ms, true)
			var lbl_pos := clamped + Vector2(r + 8.0, 4.0)
			if lbl_pos.x > sz.x - 165.0:
				var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				lbl_pos.x = clamped.x - r - tw - 8.0
			draw_string(font, lbl_pos + Vector2(1.0, 1.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(COL_BLACK, 0.85))
			draw_string(font, lbl_pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
