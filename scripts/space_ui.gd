class_name SpaceUI
extends RefCounted

## 2kSpace UI toolkit: the Coalition Civic-Industrial look (docs/ui-style-guide.md).
## Charcoal and obsidian panels with a heavy coloured left anchor and clipped corners, three accents (amber primary,
## ceramic teal for systems and good news, signal vermilion for danger), Chakra Petch headers over IBM Plex Sans body
## text with tabular figures, slanted tags, and gamepad prompt pills. Screens use these constants and builders
## instead of their own colours, so every screen reads the same.

# Surfaces
const COL_BLACK := Color("#0d0e12")
const COL_BG_DARK := Color(0.086, 0.094, 0.114, 0.94)   # #16181D page / rail
const COL_BG_HUD := Color(0.086, 0.094, 0.114, 0.86)    # floating HUD cards over space
const COL_SURFACE := Color("#22262e")                    # panel obsidian
const COL_SURFACE_HI := Color("#2a2f39")                 # raised / focused
const COL_WELL := Color("#16181d")                       # inset stat wells
const COL_ROW_ALT := Color(0.165, 0.184, 0.224, 0.55)
const COL_BORDER := Color("#383e4a")                     # bevel
const COL_BORDER_HI := Color("#495162")
const COL_TRACK := Color("#16181d")
const COL_PIP_OFF := Color("#2a2f39")

# Text
const COL_TEXT := Color("#f1f3f5")
const COL_BODY := Color("#d0d5dd")
const COL_TEXT_DIM := Color("#9ba3b0")
const COL_INK := Color("#16181d")

# Accents. Green is the same ceramic teal: "good" always reads the same way.
const COL_AMBER := Color("#f5a623")      # primary: credits, buy, navigation, focus
const COL_AMBER_HI := Color("#ffb338")
const COL_CYAN := Color("#2ec4b6")       # systems, shields, sell, nominal
const COL_CYAN_HI := Color("#5fd9cd")
const COL_GREEN := Color("#2ec4b6")
const COL_CORAL := Color("#ee7a34")      # caution
const COL_RED := Color("#e63946")        # danger, damage, illegal, back
const COL_SILVER := Color("#c3c9d2")     # neutral controls
const COL_X_BLUE := Color("#6d8fd6")     # the X prompt

const CHAMFER := 14.0
const ANCHOR_PX := 5
const SKEW := 0.287          # tan(16 degrees): slanted tags
const MIN_BODY_PX := 14
const MIN_LABEL_PX := 11

const FONT_HEADER_FILE := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_BODY_FILE := "res://assets/fonts/IBMPlexSans-Variable.ttf"  # variable: weight set on its wght axis
const FONT_BODY_BOLD_FILE := FONT_BODY_FILE

static var _font_header: Font = null
static var _font_body: Font = null
static var _font_body_bold: Font = null
static var _theme: Theme = null


# ------------------------------------------------------------------ fonts

## Chakra Petch bold, with tabular figures and a little tracking. Falls back to the nearest installed face.
static func font_header() -> Font:
	if _font_header == null:
		_font_header = _make_font(FONT_HEADER_FILE, ["Chakra Petch", "Fira Sans Condensed", "DejaVu Sans Condensed"], 700, 1)
	return _font_header


## IBM Plex Sans, with tabular figures.
static func font_body() -> Font:
	if _font_body == null:
		_font_body = _make_font(FONT_BODY_FILE, ["IBM Plex Sans", "Fira Sans", "DejaVu Sans"], 400, 0)
	return _font_body


static func font_body_bold() -> Font:
	if _font_body_bold == null:
		_font_body_bold = _make_font(FONT_BODY_BOLD_FILE, ["IBM Plex Sans", "Fira Sans", "DejaVu Sans"], 600, 0)
	return _font_body_bold


static func _make_font(path: String, families: Array, weight: int, tracking: int) -> Font:
	var base: Font = null
	if ResourceLoader.exists(path):
		base = load(path) as Font
	if base == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(families)
		sf.font_weight = weight
		sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		base = sf
	var fv := FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = tracking
	var ts := TextServerManager.get_primary_interface()
	if ts != null:
		fv.opentype_features = {ts.name_to_tag("tnum"): 1}
		if base is FontFile:
			fv.variation_opentype = {ts.name_to_tag("wght"): weight}
	return fv


## The project-wide theme: body font everywhere, header font on buttons, the house scrollbars and panels.
static func build_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font_body()
	t.default_font_size = 15
	t.set_font("font", "Button", font_header())
	t.set_font_size("font_size", "Button", 14)
	t.set_color("font_color", "Label", COL_TEXT)
	t.set_stylebox("panel", "PanelContainer", make_panel_style(Color(0, 0, 0, 0), COL_SURFACE, 0))
	t.set_stylebox("panel", "TooltipPanel", make_panel_style(COL_AMBER, COL_SURFACE, 3))
	t.set_font("font", "TooltipLabel", font_body())
	var track := StyleBoxFlat.new()
	track.bg_color = COL_WELL
	track.content_margin_left = 3
	track.content_margin_right = 3
	var grab := StyleBoxFlat.new()
	grab.bg_color = COL_BORDER
	grab.set_corner_radius_all(3)
	var grab_hi := grab.duplicate() as StyleBoxFlat
	grab_hi.bg_color = COL_AMBER
	for sb_name in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sb_name, track)
		t.set_stylebox("grabber", sb_name, grab)
		t.set_stylebox("grabber_highlight", sb_name, grab_hi)
		t.set_stylebox("grabber_pressed", sb_name, grab_hi)
	var edit := StyleBoxFlat.new()
	edit.bg_color = COL_WELL
	edit.border_color = COL_BORDER
	edit.set_border_width_all(1)
	edit.set_corner_radius_all(3)
	edit.content_margin_left = 10
	edit.content_margin_right = 10
	t.set_stylebox("normal", "LineEdit", edit)
	var edit_focus := edit.duplicate() as StyleBoxFlat
	edit_focus.border_color = COL_AMBER
	edit_focus.set_border_width_all(2)
	t.set_stylebox("focus", "LineEdit", edit_focus)
	_theme = t
	return t


## Put the house look on the whole game: the theme on the root window, and the body font as the engine's fallback so
## every hand-drawn HUD widget (draw_string with ThemeDB.fallback_font) uses it too. Called once from GameState.
static func apply_global_theme(root: Window) -> void:
	ThemeDB.fallback_font = font_body()
	if root != null:
		root.theme = build_theme()


# ------------------------------------------------------------------ labels, tags, wells

## Upper-case labels are headers / small-caps labels in Chakra Petch (at least 11 px); sentence-case labels are body
## text in IBM Plex Sans (at least 14 px).
static func make_label(size: int, col: Color = COL_TEXT, uppercase: bool = false) -> Label:
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_override("font", font_header() if uppercase else font_body())
	lbl.add_theme_font_size_override("font_size", maxi(size, MIN_LABEL_PX if uppercase else MIN_BODY_PX))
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


## A slanted tag (16 degrees): filled accent with ink text. For tags, pips and badges, never body text.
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
	sb.skew = Vector2(SKEW, 0.0)
	sb.content_margin_left = pad_x + 4
	sb.content_margin_right = pad_x + 4
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	panel.add_theme_stylebox_override("panel", sb)

	var lbl := make_label(font_size, fg, true)
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(lbl)
	return panel


## Panel look as a StyleBox: obsidian fill, 1 px bevel, heavy left anchor in `accent` (anchor_px 0 for none),
## corners clipped top-left and bottom-right, a faint light line along the inner top edge and a soft drop shadow.
static func make_panel_style(accent: Color, bg: Color = COL_SURFACE, anchor_px: int = ANCHOR_PX, chamfer: int = int(CHAMFER)) -> PanelBox:
	var sb := PanelBox.new()
	sb.bg = bg
	sb.accent = accent
	sb.anchor_px = anchor_px if accent.a > 0.01 else 0
	sb.cut = float(chamfer)
	sb.content_margin_left = 12 + sb.anchor_px
	sb.content_margin_right = 12
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


## The house panel, drawn by hand because StyleBoxFlat has one border colour and the anchor must differ from the bevel.
class PanelBox extends StyleBox:
	var bg := COL_SURFACE
	var border := COL_BORDER
	var accent := COL_AMBER
	var anchor_px := ANCHOR_PX
	var cut := CHAMFER
	var shadow := true

	func _draw(ci: RID, rect: Rect2) -> void:
		var w := rect.size.x
		var h := rect.size.y
		if w < 2.0 or h < 2.0:
			return
		var c := minf(cut, minf(w, h) * 0.3)
		var o := rect.position
		var pts := PackedVector2Array([
			o + Vector2(c, 0), o + Vector2(w, 0), o + Vector2(w, h - c),
			o + Vector2(w - c, h), o + Vector2(0, h), o + Vector2(0, c)])
		if shadow:
			var sh := PackedVector2Array()
			for pt in pts:
				sh.append(pt + Vector2(0, 4))
			RenderingServer.canvas_item_add_polygon(ci, sh, PackedColorArray([Color(0, 0, 0, 0.35)]))
		RenderingServer.canvas_item_add_polygon(ci, pts, PackedColorArray([bg]))
		# inner top highlight
		RenderingServer.canvas_item_add_line(ci, o + Vector2(c + 1, 1.5), o + Vector2(w - 1, 1.5), Color(1, 1, 1, 0.06), 1.0)
		var loop := pts.duplicate()
		loop.append(pts[0])
		RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([border]), 1.0, true)
		if anchor_px > 0:
			var a := minf(float(anchor_px), c)
			RenderingServer.canvas_item_add_rect(ci, Rect2(o + Vector2(0, c), Vector2(a, h - c)), accent)
			RenderingServer.canvas_item_add_polygon(ci, PackedVector2Array([
				o + Vector2(0, c), o + Vector2(a, c - a), o + Vector2(a, c)]), PackedColorArray([accent]))


## A PanelContainer in the house panel style, ready for content.
static func make_panel(accent: Color = COL_AMBER, bg: Color = COL_SURFACE) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", make_panel_style(accent, bg))
	return p


## An inset stat well: small dim label over a header-font value. The value Label is in meta "value".
static func make_stat_well(label: String, value: String, value_col: Color = COL_TEXT, accent: Color = Color(0, 0, 0, 0), value_px: int = 18) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_WELL
	sb.border_color = COL_BORDER
	sb.set_border_width_all(1)
	if accent.a > 0.01:
		sb.border_width_left = 4
		sb.border_color = accent
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 10 + (4 if accent.a > 0.01 else 0)
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	var l := make_label(11, COL_TEXT_DIM, true)
	l.text = label
	v.add_child(l)
	var val := make_label(value_px, value_col, true)
	val.text = value
	v.add_child(val)
	p.set_meta("value", val)
	return p


## Section header: header-font text in the accent over a hairline.
static func make_section_header(text: String, accent: Color = COL_AMBER, size: int = 13) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := make_label(size, accent, true)
	l.text = text
	v.add_child(l)
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(0, 1)
	line.color = COL_BORDER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(line)
	return v


const PROMPT_COLORS := {"A": COL_CYAN, "B": COL_RED, "X": COL_X_BLUE, "Y": COL_AMBER}


## A gamepad prompt pill: a round key cap (A teal, B vermilion, X blue, Y amber, LB / RB grey) and its action.
## Clicking it runs `action` (when given), so the mouse can use the same prompts.
## Keyboard stand-ins for the gamepad keys (the bindings in GameInput / station_menu): A = Enter, B = Esc,
## Y = L (launch), LB / RB = Q / E (tabs). Used only while no gamepad is connected.
const KEY_GLYPHS := {"A": "ENTER", "B": "ESC", "Y": "L", "LB": "Q", "RB": "E"}


## True when a gamepad is connected, so prompts should show face buttons.
static func gamepad_connected() -> bool:
	return not Input.get_connected_joypads().is_empty()


## The label to show for a gamepad key: the keyboard key on desktop, the pad key when a gamepad is connected.
static func glyph(pad_key: String) -> String:
	if gamepad_connected() or not KEY_GLYPHS.has(pad_key):
		return pad_key
	return String(KEY_GLYPHS[pad_key])


static func make_prompt(pad_key: String, text: String, action: Callable = Callable()) -> PanelContainer:
	var key := glyph(pad_key)           # what the cap says
	var col_key := pad_key               # what the cap is coloured by (the pad button's colour)
	var pill := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_SURFACE
	sb.border_color = COL_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 6
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	pill.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 7)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(h)
	var cap := PanelContainer.new()
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var round := key.length() == 1
	var csb := StyleBoxFlat.new()
	csb.bg_color = PROMPT_COLORS.get(col_key, COL_BORDER_HI)
	csb.set_corner_radius_all(11 if round else 4)
	csb.content_margin_left = 0 if round else 5
	csb.content_margin_right = 0 if round else 5
	cap.add_theme_stylebox_override("panel", csb)
	cap.custom_minimum_size = Vector2(22, 22)
	var kl := make_label(12, COL_TEXT if col_key == "B" or not round else COL_INK, true)
	kl.text = key
	kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.add_child(kl)
	h.add_child(cap)
	var tl := make_label(12, COL_TEXT, true)
	tl.text = text
	tl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(tl)
	if action.is_valid():
		pill.mouse_filter = Control.MOUSE_FILTER_STOP
		pill.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		pill.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				action.call())
		pill.mouse_entered.connect(func() -> void: sb.border_color = COL_AMBER)
		pill.mouse_exited.connect(func() -> void: sb.border_color = COL_BORDER)
	else:
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pill


## Segmented bar for HUDs and wells: `segments` flat cells, `ratio` of them lit in `col`.
class SegmentBar extends Control:
	var ratio := 1.0
	var col := COL_CYAN
	var segments := 5
	var skewed := false  # slanted pips (fuel)

	func _init(p_col: Color = COL_CYAN, p_segments: int = 5, p_skewed: bool = false) -> void:
		col = p_col
		segments = p_segments
		skewed = p_skewed
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(120, 8)

	func set_ratio(r: float) -> void:
		r = clampf(r, 0.0, 1.0)
		if absf(r - ratio) > 0.001:
			ratio = r
			queue_redraw()

	func _draw() -> void:
		var gap := 4.0 if skewed else 3.0
		var w := (size.x - gap * float(segments - 1)) / float(segments)
		var lit := ratio * float(segments)
		for i in segments:
			var x := float(i) * (w + gap)
			var fill := clampf(lit - float(i), 0.0, 1.0)
			var c := col if fill >= 0.999 else (Color(col, 0.4) if fill > 0.0 else COL_PIP_OFF)
			if skewed:
				var k := size.y * SKEW
				draw_colored_polygon(PackedVector2Array([Vector2(x + k, 0), Vector2(x + w, 0), Vector2(x + w - k, size.y), Vector2(x, size.y)]), c)
			else:
				draw_rect(Rect2(x, 0, w, size.y), c)


# ------------------------------------------------------------------ buttons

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
	sb.corner_detail = 1
	sb.corner_radius_top_left = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 12 + left_bar_px
	sb.content_margin_right = 14
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	return sb


## House button. At rest: obsidian with a bevel and an accent left edge. Focused or hovered: raised, with a 2 px
## accent border and a thick accent edge, so the controller's focus reads from across a room. Primary: solid accent
## with ink text. Disabled: flat grey with dim text (write the reason on the button).
static func style_button(btn: Button, accent: Color = COL_AMBER, is_primary: bool = false) -> void:
	var rest_sb: StyleBoxFlat
	var focus_sb: StyleBoxFlat
	if is_primary:
		rest_sb = _make_btn_style(accent, accent.darkened(0.25), 4, 1)
		focus_sb = _make_btn_style(accent.lightened(0.12), COL_TEXT, 6, 2)
	else:
		rest_sb = _make_btn_style(COL_SURFACE, COL_BORDER, 4, 1)
		rest_sb.border_color = accent.lerp(COL_BORDER, 0.45)
		focus_sb = _make_btn_style(COL_SURFACE_HI, accent, 6, 2)
	var pressed_sb := _make_btn_style(accent.darkened(0.15), accent, 6, 2)
	var dis_sb := _make_btn_style(Color("#2b3038"), Color("#2b3038"), 4, 1)

	btn.add_theme_stylebox_override("normal", rest_sb)
	btn.add_theme_stylebox_override("hover", focus_sb)
	btn.add_theme_stylebox_override("focus", focus_sb)
	btn.add_theme_stylebox_override("pressed", pressed_sb)
	btn.add_theme_stylebox_override("hover_pressed", pressed_sb)
	btn.add_theme_stylebox_override("disabled", dis_sb)

	btn.add_theme_font_override("font", font_header())
	btn.add_theme_font_size_override("font_size", 14)
	var ink := COL_INK if is_primary else COL_TEXT
	btn.add_theme_color_override("font_color", ink)
	btn.add_theme_color_override("font_hover_color", ink)
	btn.add_theme_color_override("font_focus_color", ink)
	btn.add_theme_color_override("font_hover_pressed_color", COL_INK)
	btn.add_theme_color_override("font_pressed_color", COL_INK)
	btn.add_theme_color_override("font_disabled_color", Color(COL_TEXT_DIM, 0.75))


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
		Vector2(cut, 0.0),
		Vector2(w, 0.0),
		Vector2(w, h - cut),
		Vector2(w - cut, h),
		Vector2(0.0, h),
		Vector2(0.0, cut),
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
		var extra_left := ANCHOR_PX + 2 if _accent.a > 0.01 else 0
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
		var box := SpaceUI.make_panel_style(_accent, _bg, ANCHOR_PX, int(_chamfer))
		box.border = _border
		box.shadow = false
		box.draw(get_canvas_item(), Rect2(Vector2.ZERO, size))
		# Optional compact department tag along top strip
		if not _tag.is_empty():
			draw_string(
				SpaceUI.font_header(),
				Vector2(12.0, 13.0),
				_tag.to_upper(),
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				11,
				_accent if _accent.a > 0.01 else COL_TEXT_DIM
			)
			draw_line(Vector2(10.0, 17.0), Vector2(w - 8.0, 17.0), Color(_border, 0.8), 1.0)


# ==============================================================================
# 2. TERMINAL SHELL (X4-Style Command Window + Color-Coded Department Header)
# ==============================================================================

class TerminalShell extends Control:
	var title_label: Label
	var subtitle_label: Label
	var code_label: Label          # text of the slanted context badge beside the title
	var code_badge: PanelContainer
	var rail_right: HBoxContainer   # right end of the top rail (credits block and the like)
	var status_label: Label
	var content_box: VBoxContainer
	var footer_box: HBoxContainer   # the bottom rail: telemetry left, prompt pills right

	var _accent: Color = COL_AMBER
	var _serial: String = "SYS-01"

	const HEADER_H := 64.0
	const FOOTER_H := 52.0
	const CUT := 14.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(880, 520)
		_build_layout()

	func _build_layout() -> void:
		# Top rail: title + slanted badge over a subtitle, and a slot on the right
		var hdr := HBoxContainer.new()
		hdr.set_anchors_preset(Control.PRESET_TOP_WIDE)
		hdr.offset_left = 24.0
		hdr.offset_top = 6.0
		hdr.offset_right = -18.0
		hdr.offset_bottom = HEADER_H - 6.0
		hdr.add_theme_constant_override("separation", 12)
		hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(hdr)

		var titles := VBoxContainer.new()
		titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		titles.alignment = BoxContainer.ALIGNMENT_CENTER
		titles.add_theme_constant_override("separation", 0)
		titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hdr.add_child(titles)
		var trow := HBoxContainer.new()
		trow.add_theme_constant_override("separation", 10)
		trow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		titles.add_child(trow)
		title_label = SpaceUI.make_label(20, COL_TEXT, true)
		title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		trow.add_child(title_label)
		code_badge = SpaceUI.make_badge(_serial, _accent, COL_INK, 11)
		code_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		code_label = code_badge.get_child(0) as Label
		trow.add_child(code_badge)
		subtitle_label = SpaceUI.make_label(12, COL_TEXT_DIM, true)
		subtitle_label.clip_text = true
		titles.add_child(subtitle_label)

		rail_right = HBoxContainer.new()
		rail_right.add_theme_constant_override("separation", 10)
		rail_right.alignment = BoxContainer.ALIGNMENT_END
		rail_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hdr.add_child(rail_right)

		# Body between the rails
		var body := VBoxContainer.new()
		body.set_anchors_preset(Control.PRESET_FULL_RECT)
		body.offset_left = 20.0
		body.offset_top = HEADER_H + 12.0
		body.offset_right = -20.0
		body.offset_bottom = -10.0
		body.add_theme_constant_override("separation", 10)
		add_child(body)

		status_label = SpaceUI.make_label(13, COL_TEXT_DIM, true)
		status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(status_label)

		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		body.add_child(scroll)

		content_box = VBoxContainer.new()
		content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content_box.add_theme_constant_override("separation", 8)
		scroll.add_child(content_box)

		footer_box = HBoxContainer.new()
		footer_box.custom_minimum_size = Vector2(0, FOOTER_H - 14.0)
		footer_box.add_theme_constant_override("separation", 10)
		footer_box.alignment = BoxContainer.ALIGNMENT_END
		body.add_child(footer_box)

	func set_theme_accent(accent: Color, code: String) -> void:
		_accent = accent
		_serial = code
		if code_label != null:
			code_label.text = code
		if code_badge != null:
			(code_badge.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = accent
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 120.0 or h < 120.0:
			return
		var c := CUT
		var poly := PackedVector2Array([
			Vector2(c, 0.0), Vector2(w, 0.0), Vector2(w, h - c), Vector2(w - c, h), Vector2(0.0, h), Vector2(0.0, c)])
		var sh_poly := PackedVector2Array()
		for p in poly:
			sh_poly.append(p + Vector2(0.0, 10.0))
		draw_colored_polygon(sh_poly, Color(0.0, 0.0, 0.0, 0.5))
		draw_colored_polygon(poly, COL_BG_DARK)

		# Top rail band and its 2 px bevel rule
		draw_colored_polygon(PackedVector2Array([
			Vector2(c, 0.0), Vector2(w, 0.0), Vector2(w, HEADER_H), Vector2(0.0, HEADER_H), Vector2(0.0, c)]), Color(COL_SURFACE, 0.9))
		draw_line(Vector2(0.0, HEADER_H), Vector2(w, HEADER_H), COL_BORDER, 2.0)
		# Heavy accent anchor down the rail's left edge
		draw_colored_polygon(PackedVector2Array([
			Vector2(0.0, c), Vector2(ANCHOR_PX, c - ANCHOR_PX), Vector2(ANCHOR_PX, HEADER_H), Vector2(0.0, HEADER_H)]), _accent)
		# Bottom rail rule
		var fy := h - FOOTER_H
		draw_colored_polygon(PackedVector2Array([
			Vector2(0.0, fy), Vector2(w, fy), Vector2(w, h - c), Vector2(w - c, h), Vector2(0.0, h)]), Color(COL_SURFACE, 0.55))
		draw_line(Vector2(0.0, fy), Vector2(w, fy), COL_BORDER, 2.0)
		# Bevel outline and the inner top highlight
		var loop := poly.duplicate()
		loop.append(poly[0])
		draw_polyline(loop, COL_BORDER_HI, 1.5, true)
		draw_line(Vector2(c + 1.0, 1.5), Vector2(w - 1.0, 1.5), Color(1, 1, 1, 0.07), 1.0)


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
			var c := fill_col if i < active else COL_PIP_OFF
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
				draw_rect(Rect2(sx, iy, seg_w, in_h), COL_PIP_OFF)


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
		draw_colored_polygon(st_poly, Color(COL_CYAN, 0.22))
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
