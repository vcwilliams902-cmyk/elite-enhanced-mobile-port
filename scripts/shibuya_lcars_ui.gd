class_name ShibuyaLcarsUI
extends RefCounted

## Shibuya Punk (Netronaut / Jet Set Radio) x Pseudo-LCARS HUD & Terminal Toolkit.
## Combines -12 deg skewed pop-art cards, crisp Jet Black borders, and hard Acid Yellow /
## Hot Pink offset shadows with Starfleet LCARS rounded pill endcaps, L-elbows, and serial codes.

const COL_BLACK := Color("#09090b")
const COL_NAVY := Color("#0b1020")
const COL_NAVY_GLASS := Color(0.043, 0.063, 0.125, 0.92)
const COL_ZINC_900 := Color("#18181b")
const COL_ZINC_800 := Color("#27272a")
const COL_ZINC_700 := Color("#3f3f46")
const COL_ZINC_400 := Color("#a1a1aa")
const COL_YELLOW := Color("#facc15")
const COL_PEACH := Color("#fb923c")
const COL_CYAN := Color("#22d3ee")
const COL_CYAN_LIGHT := Color("#67e8f9")
const COL_PINK := Color("#ec4899")
const COL_PINK_DARK := Color("#db2777")
const COL_LAVENDER := Color("#a78bfa")
const COL_EMERALD := Color("#34d399")
const COL_WHITE := Color("#ffffff")

const SKEW := -0.2125


static func make_label(size: int, col: Color, uppercase: bool = false) -> Label:
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_constant_override("outline_size", 0)
	if uppercase:
		lbl.uppercase = true
	return lbl


static func make_stroked_label(size: int, col: Color, outline: int = 3, shadow_off: Vector2 = Vector2(2, 2)) -> Label:
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", COL_BLACK)
	lbl.add_theme_constant_override("outline_size", outline)
	lbl.add_theme_color_override("font_shadow_color", COL_BLACK)
	lbl.add_theme_constant_override("shadow_offset_x", int(shadow_off.x))
	lbl.add_theme_constant_override("shadow_offset_y", int(shadow_off.y))
	return lbl


static func make_pill_badge(
	text: String,
	bg: Color,
	fg: Color,
	font_size: int = 11,
	pad_x: int = 8,
	pad_y: int = 2
) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = COL_BLACK
	sb.set_border_width_all(1)
	sb.corner_radius_top_left = 10
	sb.corner_radius_bottom_left = 10
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_right = 2
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	panel.add_theme_stylebox_override("panel", sb)

	var lbl := make_label(font_size, fg, true)
	lbl.text = text
	panel.add_child(lbl)
	return panel


static func _make_btn_style(
	bg: Color,
	accent: Color,
	border_col: Color,
	left_stripe: int,
	shadow_col: Color,
	shadow_px: int
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border_col
	sb.border_width_left = left_stripe
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	if left_stripe > 2:
		# Note: Godot StyleBoxFlat uses a single border_color; keep thick black frame + inner pill radius,
		# and tint bg/accent cleanly.
		sb.border_color = accent if bg == COL_NAVY else border_col
	sb.corner_radius_top_left = 14
	sb.corner_radius_bottom_left = 14
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_right = 2
	sb.content_margin_left = 14
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	if shadow_px > 0:
		sb.shadow_color = shadow_col
		sb.shadow_size = 0
		sb.shadow_offset = Vector2(shadow_px, shadow_px)
	return sb


static func style_lcars_button(btn: Button, accent: Color = COL_CYAN, is_primary: bool = false) -> void:
	var rest_bg := accent.lerp(COL_NAVY, 0.72) if is_primary else COL_NAVY
	var rest_sb := _make_btn_style(rest_bg, accent, accent, 8, COL_BLACK, 3)
	var hover_sb := _make_btn_style(COL_YELLOW, COL_BLACK, COL_BLACK, 8, COL_PINK, 3)
	var pressed_sb := _make_btn_style(COL_PINK, COL_BLACK, COL_BLACK, 8, COL_BLACK, 1)
	var dis_sb := _make_btn_style(COL_ZINC_900, COL_ZINC_700, COL_ZINC_700, 6, Color(0, 0, 0, 0), 0)

	btn.add_theme_stylebox_override("normal", rest_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("focus", hover_sb)
	btn.add_theme_stylebox_override("pressed", pressed_sb)
	btn.add_theme_stylebox_override("disabled", dis_sb)

	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", COL_WHITE)
	btn.add_theme_color_override("font_hover_color", COL_BLACK)
	btn.add_theme_color_override("font_focus_color", COL_BLACK)
	btn.add_theme_color_override("font_pressed_color", COL_WHITE)
	btn.add_theme_color_override("font_disabled_color", COL_ZINC_400)


static func format_dist(m: float) -> String:
	if m < 1000.0:
		return "%d M" % roundi(m)
	var km := m / 1000.0
	if km < 10000.0:
		return "%.1f KM" % km
	if km < 1.0e6:
		return "%s KM" % format_int(roundi(km))
	return "%.2f M KM" % (km / 1.0e6)


## Metres a second, in whatever unit keeps it short.
static func format_speed(ms: float, signed: bool = false) -> String:
	var sgn := "+" if signed and ms >= 0.0 else ""
	if absf(ms) < 10000.0:
		return "%s%d M/S" % [sgn, roundi(ms)]
	if absf(ms) < 1.0e6:
		return "%s%.1f KM/S" % [sgn, ms / 1000.0]
	return "%s%s KM/S" % [sgn, format_int(roundi(ms / 1000.0))]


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


# ==============================================================================
# 1. SKEW CARD (Shibuya -12 deg Parallelogram + Optional LCARS Left Pill Cap)
# ==============================================================================

class SkewCard extends MarginContainer:
	var _bg: Color
	var _border: Color
	var _shadow: Color
	var _border_w: float
	var _shadow_off: Vector2
	var _lcars_cap_col: Color
	var _lcars_code: String
	var _pad_x: int
	var _pad_y: int

	func _init(
		bg: Color,
		border: Color,
		shadow: Color,
		border_w: float = 2.0,
		shadow_off: Vector2 = Vector2(4, 4),
		pad_x: int = 14,
		pad_y: int = 6,
		lcars_cap_col: Color = Color(0, 0, 0, 0),
		lcars_code: String = ""
	) -> void:
		_bg = bg
		_border = border
		_shadow = shadow
		_border_w = border_w
		_shadow_off = shadow_off
		_lcars_cap_col = lcars_cap_col
		_lcars_code = lcars_code
		_pad_x = pad_x
		_pad_y = pad_y
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_apply_margins()

	func _apply_margins() -> void:
		var extra_left := 0
		if _lcars_cap_col.a > 0.01:
			extra_left = 34 if not _lcars_code.is_empty() else 12
		add_theme_constant_override("margin_left", _pad_x + extra_left)
		add_theme_constant_override("margin_right", _pad_x)
		add_theme_constant_override("margin_top", _pad_y)
		add_theme_constant_override("margin_bottom", _pad_y)

	func add_content(c: Control) -> void:
		add_child(c)

	func set_colors(
		bg: Color,
		border: Color,
		shadow: Color,
		cap_col: Color = Color(0, 0, 0, 0),
		code: String = ""
	) -> void:
		_bg = bg
		_border = border
		_shadow = shadow
		if cap_col.a > 0.01:
			_lcars_cap_col = cap_col
		if not code.is_empty():
			_lcars_code = code
		_apply_margins()
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 4.0 or h < 4.0:
			return
		var dx := h * SKEW
		var pts := PackedVector2Array([
			Vector2(-dx * 0.5, 0.0),
			Vector2(w - dx * 0.5, 0.0),
			Vector2(w + dx * 0.5, h),
			Vector2(dx * 0.5, h),
		])
		var has_cap := _lcars_cap_col.a > 0.01
		var r_pill := minf(h * 0.5, 11.0)
		var pill_c1 := Vector2(-dx * 0.1 + 1.0, r_pill)
		var pill_c2 := Vector2(dx * 0.1 + 1.0, h - r_pill)

		if _shadow.a > 0.01:
			var sh_pts := PackedVector2Array()
			for p in pts:
				sh_pts.append(p + _shadow_off)
			draw_colored_polygon(sh_pts, _shadow)
			if has_cap:
				draw_circle(pill_c1 + _shadow_off, r_pill, _shadow)
				draw_circle(pill_c2 + _shadow_off, r_pill, _shadow)
				if h > r_pill * 2.0:
					draw_rect(Rect2(-r_pill + 1.0 + _shadow_off.x, r_pill + _shadow_off.y, r_pill * 2.0, h - r_pill * 2.0), _shadow)

		if has_cap and _border_w > 0.0:
			draw_circle(pill_c1, r_pill + _border_w, _border)
			draw_circle(pill_c2, r_pill + _border_w, _border)
			if h > r_pill * 2.0:
				draw_rect(Rect2(-r_pill + 1.0 - _border_w, r_pill, r_pill * 2.0 + _border_w * 2.0, h - r_pill * 2.0), _border)

		draw_colored_polygon(pts, _bg)

		if has_cap:
			var cap_w := 34.0 if not _lcars_code.is_empty() else 12.0
			var cap_pts := PackedVector2Array([
				Vector2(-dx * 0.5, 0.0),
				Vector2(cap_w - dx * 0.5, 0.0),
				Vector2(cap_w + dx * 0.5, h),
				Vector2(dx * 0.5, h),
			])
			draw_colored_polygon(cap_pts, _lcars_cap_col)
			# Rounded pill lobe extending smoothly from left cap edge
			draw_circle(pill_c1, r_pill, _lcars_cap_col)
			draw_circle(pill_c2, r_pill, _lcars_cap_col)
			if h > r_pill * 2.0:
				draw_rect(Rect2(-r_pill + 1.0, r_pill, r_pill * 2.0, h - r_pill * 2.0), _lcars_cap_col)
			draw_line(
				Vector2(cap_w - dx * 0.5, 0.0),
				Vector2(cap_w + dx * 0.5, h),
				COL_BLACK,
				2.0,
				true
			)
			if not _lcars_code.is_empty():
				var font := ThemeDB.fallback_font
				var tw := font.get_string_size(_lcars_code, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
				draw_string(
					font,
					Vector2((cap_w - tw) * 0.5, h * 0.5 + 3.5),
					_lcars_code,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					10,
					COL_BLACK
				)

		if _border_w > 0.0:
			for i in 4:
				if has_cap and i == 3:
					continue
				draw_line(pts[i], pts[(i + 1) % 4], _border, _border_w, true)


# ==============================================================================
# 2. LCARS TERMINAL SHELL (Starfleet L-Elbow + Stacked Spine Pills + JSR Chop)
# ==============================================================================

class LcarsTerminalShell extends Control:
	var title_label: Label
	var code_label: Label
	var status_label: Label
	var content_box: VBoxContainer
	var footer_box: HBoxContainer

	var _accent: Color = COL_CYAN
	var _serial: String = "SYS-01"

	const SPINE_W := 76.0
	const HEADER_H := 38.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(650, 440)
		_build_layout()

	func _build_layout() -> void:
		# Header row inside top L-elbow bar
		var hdr := HBoxContainer.new()
		hdr.set_anchors_preset(Control.PRESET_TOP_WIDE)
		hdr.offset_left = SPINE_W + 14.0
		hdr.offset_top = 4.0
		hdr.offset_right = -24.0
		hdr.offset_bottom = HEADER_H - 4.0
		hdr.add_theme_constant_override("separation", 10)
		hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(hdr)

		title_label = ShibuyaLcarsUI.make_label(18, COL_BLACK, true)
		title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hdr.add_child(title_label)

		code_label = ShibuyaLcarsUI.make_label(12, COL_BLACK, true)
		code_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hdr.add_child(code_label)

		# Inner content area right of left spine & below header
		var body := VBoxContainer.new()
		body.set_anchors_preset(Control.PRESET_FULL_RECT)
		body.offset_left = SPINE_W + 18.0
		body.offset_top = HEADER_H + 12.0
		body.offset_right = -18.0
		body.offset_bottom = -16.0
		body.add_theme_constant_override("separation", 10)
		add_child(body)

		status_label = ShibuyaLcarsUI.make_stroked_label(13, COL_CYAN_LIGHT, 2, Vector2(1, 1))
		status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(status_label)

		var sep := ColorRect.new()
		sep.custom_minimum_size = Vector2(0, 2)
		sep.color = COL_ZINC_700
		body.add_child(sep)

		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		body.add_child(scroll)

		content_box = VBoxContainer.new()
		content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content_box.add_theme_constant_override("separation", 8)
		scroll.add_child(content_box)

		footer_box = HBoxContainer.new()
		footer_box.add_theme_constant_override("separation", 10)
		footer_box.alignment = BoxContainer.ALIGNMENT_END
		body.add_child(footer_box)

	func set_theme_accent(accent: Color, code: String) -> void:
		_accent = accent
		_serial = code
		if code_label != null:
			code_label.text = "// " + code
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 120.0 or h < 120.0:
			return

		var chop := 18.0
		var body_poly := PackedVector2Array([
			Vector2(18.0, 0.0),
			Vector2(w, 0.0),
			Vector2(w - chop, HEADER_H),
			Vector2(w - chop, h),
			Vector2(18.0, h),
			Vector2(0.0, h - 18.0),
			Vector2(0.0, 18.0),
		])
		var sh_poly := PackedVector2Array()
		for p in body_poly:
			sh_poly.append(p + Vector2(6.0, 6.0))
		draw_colored_polygon(sh_poly, COL_YELLOW)
		draw_colored_polygon(body_poly, COL_NAVY_GLASS)

		# Top LCARS Elbow Bar (rounded top-left + skewed top-right endcap)
		var hdr_sb := StyleBoxFlat.new()
		hdr_sb.bg_color = _accent
		hdr_sb.border_color = COL_BLACK
		hdr_sb.set_border_width_all(2)
		hdr_sb.corner_radius_top_left = 20
		hdr_sb.corner_radius_bottom_right = 8
		draw_style_box(hdr_sb, Rect2(0.0, 0.0, w - chop * 0.5, HEADER_H))

		# Left LCARS Vertical Spine + Stacked Telemetry Blocks
		var spine_blocks := [
			{"h": 54.0, "col": COL_PEACH, "code": "01-SYS"},
			{"h": 48.0, "col": COL_LAVENDER, "code": "02-TRD"},
			{"h": 48.0, "col": COL_PINK, "code": "03-NAV"},
			{"h": 52.0, "col": COL_YELLOW, "code": _serial},
		]
		var cy := HEADER_H + 6.0
		var font := ThemeDB.fallback_font
		for blk in spine_blocks:
			var bh := float(blk["h"])
			if cy + bh > h - 28.0:
				break
			var sb := StyleBoxFlat.new()
			sb.bg_color = blk["col"]
			sb.border_color = COL_BLACK
			sb.set_border_width_all(2)
			sb.corner_radius_top_left = 10
			sb.corner_radius_bottom_left = 10
			draw_style_box(sb, Rect2(4.0, cy, SPINE_W - 8.0, bh))
			var txt := String(blk["code"])
			draw_string(font, Vector2(12.0, cy + bh - 8.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_BLACK)
			cy += bh + 5.0

		# Bottom-left LCARS footer elbow cap
		if cy < h - 12.0:
			var bot_sb := StyleBoxFlat.new()
			bot_sb.bg_color = _accent.darkened(0.15)
			bot_sb.border_color = COL_BLACK
			bot_sb.set_border_width_all(2)
			bot_sb.corner_radius_bottom_left = 18
			draw_style_box(bot_sb, Rect2(4.0, cy, SPINE_W - 8.0, h - cy - 4.0))

		# Crisp outer border frame
		for i in body_poly.size():
			draw_line(body_poly[i], body_poly[(i + 1) % body_poly.size()], COL_BLACK, 2.5, true)


# ==============================================================================
# 3. SEGMENTED BAR (Skewed Telemetry Meter with Prefix & Numeric Readout)
# ==============================================================================

class SegmentedBar extends Control:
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
		low_col: Color = COL_PINK,
		mid_col: Color = COL_YELLOW,
		high_col: Color = COL_CYAN
	) -> void:
		_prefix = prefix
		_seg_count = maxi(4, seg_count)
		_low_col = low_col
		_mid_col = mid_col
		_high_col = high_col
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(182, 18)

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
		if w < 40.0 or h < 10.0:
			return
		var font := ThemeDB.fallback_font
		var label_w := 38.0
		var val_w := 38.0
		draw_string_outline(font, Vector2(0.0, h - 4.0), _prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, COL_BLACK)
		draw_string(font, Vector2(0.0, h - 4.0), _prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_WHITE)

		var bx := label_w + 2.0
		var bw := maxf(32.0, w - label_w - val_w - 6.0)
		var bh := h - 4.0
		var by := 2.0
		var dx := bh * SKEW

		var frame := PackedVector2Array([
			Vector2(bx - dx * 0.5, by),
			Vector2(bx + bw - dx * 0.5, by),
			Vector2(bx + bw + dx * 0.5, by + bh),
			Vector2(bx + dx * 0.5, by + bh),
		])
		var sh := PackedVector2Array()
		for p in frame:
			sh.append(p + Vector2(2.0, 2.0))
		draw_colored_polygon(sh, COL_BLACK)
		draw_colored_polygon(frame, COL_BLACK)

		var pad := 2.5
		var in_w := bw - pad * 2.0
		var in_h := bh - pad * 2.0
		var idx := in_h * SKEW
		var ix := bx + pad
		var iy := by + pad

		var track := PackedVector2Array([
			Vector2(ix - idx * 0.5, iy),
			Vector2(ix + in_w - idx * 0.5, iy),
			Vector2(ix + in_w + idx * 0.5, iy + in_h),
			Vector2(ix + idx * 0.5, iy + in_h),
		])
		draw_colored_polygon(track, COL_ZINC_800)

		var active := roundi(_ratio * float(_seg_count))
		if _ratio > 0.01:
			active = maxi(1, active)
		var gap := 1.5
		var seg_w := (in_w - gap * float(_seg_count - 1)) / float(_seg_count)
		var fill_col := _low_col.lerp(_mid_col, clampf(_ratio * 2.0, 0.0, 1.0)) if _ratio < 0.5 else _mid_col.lerp(_high_col, clampf((_ratio - 0.5) * 2.0, 0.0, 1.0))

		for i in active:
			var sx := ix + float(i) * (seg_w + gap)
			var sp := PackedVector2Array([
				Vector2(sx - idx * 0.5, iy),
				Vector2(sx + seg_w - idx * 0.5, iy),
				Vector2(sx + seg_w + idx * 0.5, iy + in_h),
				Vector2(sx + idx * 0.5, iy + in_h),
			])
			draw_colored_polygon(sp, fill_col)

		var txt := _text_override if not _text_override.is_empty() else "%d%%" % roundi(_ratio * 100.0)
		draw_string_outline(font, Vector2(bx + bw + 5.0, h - 4.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, COL_BLACK)
		draw_string(font, Vector2(bx + bw + 5.0, h - 4.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, fill_col)


# ==============================================================================
# 4. GUIDE ARROW WIDGET (Crazy Taxi / JSR Target Arrow + Pink-Shadow Distance)
# ==============================================================================

class GuideArrowWidget extends Control:
	var _angle: float = 0.0
	var _dist_m: float = 0.0
	var _target_name: String = "TARGET"
	var _is_behind: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(140, 82)

	func set_data(angle_rad: float, dist_m: float, target_name: String, is_behind: bool = false) -> void:
		_angle = angle_rad
		_dist_m = dist_m
		_target_name = target_name.to_upper()
		_is_behind = is_behind
		queue_redraw()

	func _draw() -> void:
		var cx := size.x * 0.5
		var cy := 24.0
		var raw := PackedVector2Array([
			Vector2(0, -18), Vector2(20, 4), Vector2(9, 4), Vector2(9, 18),
			Vector2(-9, 18), Vector2(-9, 4), Vector2(-20, 4),
		])
		var cs := cos(_angle)
		var sn := sin(_angle)
		var pts := PackedVector2Array()
		var sh_pts := PackedVector2Array()
		for p in raw:
			var rp := Vector2(p.x * cs - p.y * sn, p.x * sn + p.y * cs) + Vector2(cx, cy)
			pts.append(rp)
			sh_pts.append(rp + Vector2(4, 4))
		# Head and shaft drawn apart: as one shape it fails to triangulate at some angles
		var col := COL_PINK if _is_behind else COL_YELLOW
		for part: Array in [[sh_pts, COL_BLACK], [pts, col]]:
			var q: PackedVector2Array = part[0]
			draw_colored_polygon(PackedVector2Array([q[0], q[1], q[6]]), part[1])
			draw_colored_polygon(PackedVector2Array([q[2], q[3], q[4], q[5]]), part[1])
		for i in pts.size():
			draw_line(pts[i], pts[(i + 1) % pts.size()], COL_BLACK, 2.8, true)

		var dist_str := ShibuyaLcarsUI.format_dist(_dist_m)
		var badge_str := "%s · %s" % [_target_name, dist_str]
		var font := ThemeDB.fallback_font
		var tw := font.get_string_size(badge_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var pw := tw + 16.0
		var ph := 19.0
		var px := cx - pw * 0.5
		var py := 48.0
		draw_rect(Rect2(px + 3.0, py + 3.0, pw, ph), COL_PINK)
		draw_rect(Rect2(px, py, pw, ph), COL_BLACK)
		draw_rect(Rect2(px, py, pw, ph), COL_BLACK, false, 2.0)
		draw_string(font, Vector2(px + 8.0, py + 13.5), badge_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_YELLOW)


# ==============================================================================
# 5. SPEEDO WIDGET (3-Gear Orbital Velocity Readout + Skewed 16-Seg Bar)
# ==============================================================================

class SpeedoWidget extends Control:
	var _speed_ms: float = 0.0
	var _max_speed: float = 550.0
	var _gear_name: String = "IMPULSE"
	var _gear_col: Color = COL_CYAN
	var _boosting: bool = false
	var _spool: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(246, 94)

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
		var spd_sz := 40
		var unit_str := "BOOST!" if _boosting else "M/S"
		if _speed_ms >= 10000.0 and not _boosting:
			unit_str = "KM/S"
			var kms := _speed_ms / 1000.0
			spd_str = "%.1f" % kms if kms < 1000.0 else ("%.1fK" % (kms / 1000.0) if kms < 1.0e6 else "%.2fM" % (kms / 1.0e6))
		var unit_col := COL_PINK if _boosting else COL_YELLOW
		var spd_w := font.get_string_size(spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1, spd_sz).x
		var unit_w := font.get_string_size(unit_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var x_unit := w - unit_w - 4.0
		var x_spd := x_unit - spd_w - 8.0
		var y_base := 46.0

		draw_string(font, Vector2(x_spd + 3.0, y_base + 3.0), spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1, spd_sz, COL_BLACK)
		draw_string_outline(font, Vector2(x_spd, y_base), spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1, spd_sz, 5, COL_BLACK)
		draw_string(font, Vector2(x_spd, y_base), spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1, spd_sz, COL_WHITE)

		draw_string(font, Vector2(x_unit + 2.0, y_base + 2.0), unit_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL_BLACK)
		draw_string_outline(font, Vector2(x_unit, y_base), unit_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, COL_BLACK)
		draw_string(font, Vector2(x_unit, y_base), unit_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, unit_col)

		# LCARS gear pill badge above unit
		var tag := _gear_name
		if _spool > 0.01 and _spool < 0.99:
			tag = "SPOOL %d%%" % roundi(_spool * 100.0)
		var tag_w := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 16.0
		var gx := w - tag_w - 4.0
		var gy := 2.0
		var pill := StyleBoxFlat.new()
		pill.bg_color = _gear_col
		pill.border_color = COL_BLACK
		pill.set_border_width_all(2)
		pill.corner_radius_top_left = 10
		pill.corner_radius_bottom_left = 10
		pill.corner_radius_top_right = 2
		pill.corner_radius_bottom_right = 2
		draw_style_box(pill, Rect2(gx, gy, tag_w, 18.0))
		draw_string(font, Vector2(gx + 8.0, gy + 13.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_BLACK)

		# Skewed Jet Black 16-Segment Throttle/Velocity Bar with LCARS left cap
		var bar_w := 214.0
		var bar_h := 22.0
		var bx := w - bar_w - 4.0
		var by := 58.0
		var dx := bar_h * SKEW
		var frame := PackedVector2Array([
			Vector2(bx - dx * 0.5, by),
			Vector2(bx + bar_w - dx * 0.5, by),
			Vector2(bx + bar_w + dx * 0.5, by + bar_h),
			Vector2(bx + dx * 0.5, by + bar_h),
		])
		var sh := PackedVector2Array()
		for p in frame:
			sh.append(p + Vector2(3.0, 3.0))
		draw_colored_polygon(sh, COL_BLACK)
		draw_colored_polygon(frame, COL_BLACK)

		# Left LCARS pill cap on bar
		var cap_w := 14.0
		var cap_poly := PackedVector2Array([
			Vector2(bx - dx * 0.5 + 2.0, by + 2.0),
			Vector2(bx + cap_w - dx * 0.5, by + 2.0),
			Vector2(bx + cap_w + dx * 0.5, by + bar_h - 2.0),
			Vector2(bx + dx * 0.5 + 2.0, by + bar_h - 2.0),
		])
		draw_colored_polygon(cap_poly, _gear_col)

		var pad := 4.0
		var ix := bx + cap_w + 3.0
		var iy := by + pad
		var in_w := bar_w - cap_w - 7.0
		var in_h := bar_h - pad * 2.0
		var idx := in_h * SKEW
		var track := PackedVector2Array([
			Vector2(ix - idx * 0.5, iy),
			Vector2(ix + in_w - idx * 0.5, iy),
			Vector2(ix + in_w + idx * 0.5, iy + in_h),
			Vector2(ix + idx * 0.5, iy + in_h),
		])
		draw_colored_polygon(track, COL_ZINC_800)

		var ratio := clampf(_speed_ms / _max_speed, 0.0, 1.0)
		var segs := 16
		var active := maxi(1 if _speed_ms > 2.0 else 0, roundi(ratio * float(segs)))
		var seg_gap := 2.0
		var seg_w := (in_w - seg_gap * float(segs - 1)) / float(segs)
		for i in active:
			var sx := ix + float(i) * (seg_w + seg_gap)
			var t := float(i) / float(segs - 1)
			var col := COL_CYAN.lerp(COL_YELLOW, clampf(t * 2.0, 0.0, 1.0)) if t < 0.5 else COL_YELLOW.lerp(COL_PINK, clampf((t - 0.5) * 2.0, 0.0, 1.0))
			var sp := PackedVector2Array([
				Vector2(sx - idx * 0.5, iy),
				Vector2(sx + seg_w - idx * 0.5, iy),
				Vector2(sx + seg_w + idx * 0.5, iy + in_h),
				Vector2(sx + idx * 0.5, iy + in_h),
			])
			draw_colored_polygon(sp, col)


# ==============================================================================
# 6. ORBITAL RADAR WIDGET (Pop-Art Station Footprint + Waypoints + Ship Chevron)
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
		custom_minimum_size = Vector2(194, 152)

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
		# Ship-local space: +X is right, -Z is forward (up on radar).
		var v := Vector2(rel.x, rel.z) * scale
		if v.length() > max_r:
			v = v.normalized() * max_r
		return center + v

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var footer_h := 20.0
		var map_h := h - footer_h
		var center := Vector2(w * 0.5, map_h * 0.5 + 4.0)
		var max_r := minf(w, map_h) * 0.41
		var scale := max_r / _range_m

		# Hard Acid Yellow offset shadow + Dark frame
		draw_rect(Rect2(Vector2(4, 4), size), COL_YELLOW)
		draw_rect(Rect2(Vector2.ZERO, size), COL_ZINC_900)

		# Radar rings & crosshairs
		draw_arc(center, max_r * 0.5, 0.0, TAU, 32, Color(0.24, 0.30, 0.42, 0.55), 1.0)
		draw_arc(center, max_r, 0.0, TAU, 36, Color(0.24, 0.30, 0.42, 0.70), 1.0)
		draw_line(Vector2(center.x - max_r, center.y), Vector2(center.x + max_r, center.y), Color(0.22, 0.26, 0.36, 0.45), 1.0)
		draw_line(Vector2(center.x, center.y - max_r), Vector2(center.x, center.y + max_r), Color(0.22, 0.26, 0.36, 0.45), 1.0)

		# O'Neill Station footprint projected onto ship's XZ plane (center-clamped to keep rectangle convex)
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
		draw_colored_polygon(st_poly, Color(0.18, 0.32, 0.58, 0.85))
		for i in 4:
			draw_line(st_poly[i], st_poly[(i + 1) % 4], COL_CYAN, 1.5, true)

		# Docking hub indicator
		var dk_pt := _to_radar(_dock_rel, center, scale, max_r)
		draw_circle(dk_pt, 4.0, COL_EMERALD)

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
				draw_dashed_line(center, rp, COL_YELLOW, 2.2, 5.0, true)
				draw_circle(rp, 5.5, COL_PINK)
				draw_circle(rp, 2.5, COL_YELLOW)
			else:
				draw_circle(rp, 2.8, COL_CYAN_LIGHT)

		# Cyan player ship chevron pointing UP (-Z forward)
		var tri := PackedVector2Array([
			center + Vector2(0.0, -8.5),
			center + Vector2(5.5, 6.0),
			center + Vector2(0.0, 2.5),
			center + Vector2(-5.5, 6.0),
		])
		draw_colored_polygon(tri, COL_CYAN)
		for i in tri.size():
			draw_line(tri[i], tri[(i + 1) % tri.size()], COL_BLACK, 1.8, true)

		# Header strip
		var font := ThemeDB.fallback_font
		draw_string(font, Vector2(7.0, 14.0), "RADAR // ORBIT", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_YELLOW)
		var tag_w := font.get_string_size(active_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 8.0
		draw_rect(Rect2(w - tag_w - 5.0, 4.0, tag_w, 13.0), COL_PINK)
		draw_string(font, Vector2(w - tag_w - 1.0, 14.0), active_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_WHITE)

		# White bottom telemetry bar
		draw_rect(Rect2(0.0, map_h, w, footer_h), COL_WHITE)
		draw_line(Vector2(0.0, map_h), Vector2(w, map_h), COL_BLACK, 2.0)
		var dist_str := ShibuyaLcarsUI.format_dist(active_dist)
		draw_string(font, Vector2(6.0, h - 5.5), dist_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_BLACK)
		var clr_str := "STN %s" % ShibuyaLcarsUI.format_dist(_station_rel.length())
		var clr_w := font.get_string_size(clr_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		draw_string(font, Vector2(w - clr_w - 6.0, h - 5.5), clr_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_PINK_DARK)

		draw_rect(Rect2(Vector2.ZERO, size), COL_BLACK, false, 3.0)


# ==============================================================================
# 7. FLIGHT RETICLE OVERLAY (Boresight, Prograde, Mouse Cursor, Target Lock)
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
	var mark_scale: float = 1.0  # set to the Control's own scale, so marks can be drawn larger than their camera's pixels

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

		# 1. Center Boresight Chevron
		var boresight_pts := PackedVector2Array([
			center + Vector2(-12.0, 5.0),
			center + Vector2(-4.0, 0.0),
			center + Vector2(0.0, 4.0),
			center + Vector2(4.0, 0.0),
			center + Vector2(12.0, 5.0),
		])
		for i in boresight_pts.size() - 1:
			draw_line(boresight_pts[i], boresight_pts[i + 1], COL_BLACK, 4.0, true)
			draw_line(boresight_pts[i], boresight_pts[i + 1], COL_CYAN, 2.0, true)

		# 2. Alcubierre Supercruise Spool Arc
		if _spool > 0.01:
			var arc_col := COL_YELLOW if _spool < 0.99 else COL_CYAN
			draw_arc(center, 28.0, -PI * 0.5, -PI * 0.5 + TAU * _spool, 32, COL_BLACK, 5.0, true)
			draw_arc(center, 28.0, -PI * 0.5, -PI * 0.5 + TAU * _spool, 32, arc_col, 2.5, true)

		# 3. Freelancer Virtual Mouse-Aim Steering Ring
		if _mouse_aim and not _docked:
			var aim_r := minf(sz.x, sz.y) * 0.24
			var cursor_p := center + _mouse_vec * aim_r
			draw_dashed_line(center, cursor_p, Color(COL_YELLOW, 0.72), 1.5, 4.0, true)
			draw_circle(cursor_p, 8.0, Color(COL_BLACK, 0.65))
			draw_arc(cursor_p, 8.0, 0.0, TAU, 16, COL_YELLOW, 2.0, true)

		if _cam == null or not is_instance_valid(_cam):
			return

		# 4. Prograde Velocity Marker
		if _vel.length() > 3.5:
			var pro_world := _cam.global_position + _vel.normalized() * 1000.0
			if not _cam.is_position_behind(pro_world):
				var pp := _cam.unproject_position(pro_world) / mark_scale
				if Rect2(Vector2.ZERO, sz).grow(20.0).has_point(pp):
					draw_arc(pp, 7.0, 0.0, TAU, 16, COL_BLACK, 3.6, true)
					draw_arc(pp, 7.0, 0.0, TAU, 16, COL_EMERALD, 1.8, true)
					draw_line(pp + Vector2(-12.0, 0.0), pp + Vector2(-7.0, 0.0), COL_EMERALD, 2.0, true)
					draw_line(pp + Vector2(7.0, 0.0), pp + Vector2(12.0, 0.0), COL_EMERALD, 2.0, true)
					draw_line(pp + Vector2(0.0, -12.0), pp + Vector2(0.0, -7.0), COL_EMERALD, 2.0, true)

		# 5. Active Target Diamond Bracket / Edge Clamp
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
			var margin := 42.0
			var clamped := Vector2(
				clampf(tp.x, margin, sz.x - margin),
				clampf(tp.y, margin, sz.y - margin)
			)
			var offscreen := behind or not Rect2(Vector2(margin, margin), sz - Vector2(margin * 2.0, margin * 2.0)).has_point(tp)
			var col := COL_PINK if offscreen else COL_YELLOW
			var r := 14.0 if not offscreen else 10.0
			var d_pts := PackedVector2Array([
				clamped + Vector2(0.0, -r),
				clamped + Vector2(r, 0.0),
				clamped + Vector2(0.0, r),
				clamped + Vector2(-r, 0.0),
			])
			for i in 4:
				draw_line(d_pts[i], d_pts[(i + 1) % 4], COL_BLACK, 3.8, true)
				draw_line(d_pts[i], d_pts[(i + 1) % 4], col, 2.0, true)

			var d_str := ShibuyaLcarsUI.format_dist(_target_dist)
			var tag := "%s [%s]" % [_target_name, d_str]
			if absf(_closing_ms) > 1.0 and not offscreen:
				tag += " " + ShibuyaLcarsUI.format_speed(_closing_ms, true)
			var lbl_pos := clamped + Vector2(r + 6.0, 4.0)
			if lbl_pos.x > sz.x - 150.0:
				var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				lbl_pos.x = clamped.x - r - tw - 6.0
			draw_string_outline(font, lbl_pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, COL_BLACK)
			draw_string(font, lbl_pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
