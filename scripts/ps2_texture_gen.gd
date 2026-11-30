class_name PS2TextureGen
extends RefCounted

## Reusable procedural Dreamcast / Syd Mead texture generator.
## Produces mipmapped 128x128..256x256 ImageTextures with subtle surface grain,
## concrete grime/water streaks, vertical AO gradients, and civic stencil typography.

const FONT_5X7 := {
	"A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
	"B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
	"C": ["01111", "10000", "10000", "10000", "10000", "10000", "01111"],
	"D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
	"E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
	"F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
	"G": ["01111", "10000", "10000", "10111", "10001", "10001", "01111"],
	"H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
	"I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
	"J": ["00111", "00010", "00010", "00010", "10010", "10010", "01100"],
	"K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
	"L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
	"M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
	"N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
	"O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
	"P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
	"Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
	"R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
	"S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
	"T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
	"U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
	"V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
	"W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
	"X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
	"Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
	"Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
	"0": ["01110", "10011", "10101", "10101", "11001", "10001", "01110"],
	"1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
	"2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
	"3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
	"4": ["10001", "10001", "10001", "11111", "00001", "00001", "00001"],
	"5": ["11111", "10000", "10000", "11110", "00001", "00001", "11110"],
	"6": ["01111", "10000", "10000", "11110", "10001", "10001", "01110"],
	"7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
	"8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
	"9": ["01110", "10001", "10001", "01111", "00001", "00001", "11110"],
	"-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
	"+": ["00000", "00100", "00100", "11111", "00100", "00100", "00000"],
	"/": ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
	":": ["00000", "00100", "00100", "00000", "00100", "00100", "00000"],
	".": ["00000", "00000", "00000", "00000", "00000", "00100", "00100"],
	"!": ["00100", "00100", "00100", "00100", "00100", "00000", "00100"],
	" ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"],
}

const BAYER_4X4 := [
	 0.0 / 16.0,  8.0 / 16.0,  2.0 / 16.0, 10.0 / 16.0,
	12.0 / 16.0,  4.0 / 16.0, 14.0 / 16.0,  6.0 / 16.0,
	 3.0 / 16.0, 11.0 / 16.0,  1.0 / 16.0,  9.0 / 16.0,
	15.0 / 16.0,  7.0 / 16.0, 13.0 / 16.0,  5.0 / 16.0,
]


static func _bayer(x: int, y: int) -> float:
	return BAYER_4X4[(x & 3) + ((y & 3) << 2)] - 0.5


static func _hash_px(x: int, y: int, seed_val: int) -> float:
	var h: int = (x * 73856093) ^ (y * 19349663) ^ (seed_val * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xffff) / 65535.0


static func _make_tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _quantize_ps2(col: Color, x: int, y: int, levels: float = 64.0, dither_amt: float = 0.08) -> Color:
	var d := _bayer(x, y) * (dither_amt / levels)
	var r := floorf(clampf(col.r + d, 0.0, 1.0) * levels + 0.5) / levels
	var g := floorf(clampf(col.g + d, 0.0, 1.0) * levels + 0.5) / levels
	var b := floorf(clampf(col.b + d, 0.0, 1.0) * levels + 0.5) / levels
	return Color(r, g, b, col.a)


static func _draw_text(
	img: Image,
	text_str: String,
	start_x: int,
	start_y: int,
	px_scale: int,
	col: Color,
	shadow_col: Color = Color(0, 0, 0, 0)
) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var upper := text_str.to_upper()
	var char_w := 6 * px_scale
	for ci in upper.length():
		var glyph: Array = FONT_5X7.get(upper.substr(ci, 1), FONT_5X7[" "])
		for gy in 7:
			var row_s := String(glyph[gy])
			for gx in 5:
				if row_s.substr(gx, 1) != "1":
					continue
				for sy in px_scale:
					for sx in px_scale:
						var px := start_x + ci * char_w + gx * px_scale + sx
						var py := start_y + gy * px_scale + sy
						if shadow_col.a > 0.01 and px + px_scale < w and py + px_scale < h and px + px_scale >= 0 and py + px_scale >= 0:
							img.set_pixel(px + px_scale, py + px_scale, shadow_col)
						if px >= 0 and px < w and py >= 0 and py < h:
							img.set_pixel(px, py, col)


static func make_stucco_wall_texture(
	base_col: Color,
	plinth_col: Color,
	tile_w: int = 32,
	tile_h: int = 16,
	size: int = 128,
	seed_val: int = 11
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var v_norm := float(y) / float(size)
		var ao := lerpf(0.78, 1.0, smoothstep(0.0, 0.14, v_norm)) * lerpf(1.0, 0.56, smoothstep(0.72, 1.0, v_norm))
		var seam_drip := lerpf(0.92, 1.0, smoothstep(0.0, 6.0, float(y % tile_h)))
		for x in size:
			var panel_shift := (_hash_px(x / tile_w, y / tile_h, seed_val + 13) - 0.5) * 0.055
			var col := plinth_col if v_norm > 0.86 else Color(base_col.r + panel_shift, base_col.g + panel_shift, base_col.b + panel_shift, 1.0)
			if x % tile_w == 0 or y % tile_h == 0:
				col = col.darkened(0.16)
			var streak_noise := _hash_px(x / 2, y / tile_h, seed_val + 23)
			var drip := lerpf(1.0, seam_drip, streak_noise)
			var grit := (_hash_px(x, y, seed_val) - 0.5) * 0.045
			col = Color(col.r * ao * drip + grit, col.g * ao * drip + grit, col.b * ao * drip + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_facade_tile_texture(
	base_col: Color,
	grout_col: Color,
	plinth_col: Color,
	band_col: Color,
	size: int = 128,
	seed_val: int = 11
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var row_h := 8
	var tile_w := 16
	for y in size:
		var v_norm := float(y) / float(size)
		var row_idx := y / row_h
		var row_off := (tile_w / 2) if (row_idx & 1) == 1 else 0
		var ao := lerpf(0.78, 1.0, smoothstep(0.0, 0.14, v_norm)) * lerpf(1.0, 0.56, smoothstep(0.72, 1.0, v_norm))
		var band_drip := lerpf(0.88, 1.0, smoothstep(0.22, 0.30, v_norm)) if v_norm > 0.22 else 1.0
		for x in size:
			var col := base_col
			if v_norm > 0.84:
				col = plinth_col
			elif v_norm >= 0.16 and v_norm <= 0.22:
				col = band_col
			else:
				var tx := (x + row_off) / tile_w
				var var_h := (_hash_px(tx, row_idx, seed_val) - 0.5) * 0.075
				col = Color(base_col.r + var_h, base_col.g + var_h, base_col.b + var_h, 1.0)
				if (y % row_h) == 0 or ((x + row_off) % tile_w) == 0:
					col = grout_col
			var streak := lerpf(1.0, band_drip, _hash_px(x / 2, 0, seed_val + 19))
			var grit := (_hash_px(x, y, seed_val + 7) - 0.5) * 0.038
			col = Color(col.r * ao * streak + grit, col.g * ao * streak + grit, col.b * ao * streak + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_upper_window_texture(
	wall_col: Color,
	frame_col: Color,
	glass_col: Color,
	glow_col: Color,
	size: int = 128,
	cols: int = 2,
	rows: int = 2,
	seed_val: int = 23
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var cell_w := size / maxi(1, cols)
	var cell_h := size / maxi(1, rows)
	for y in size:
		var cy := y / cell_h
		var ly := y % cell_h
		for x in size:
			var cx := x / cell_w
			var lx := x % cell_w
			var panel_var := (_hash_px(cx, cy, seed_val + 17) - 0.5) * 0.05
			var col := Color(wall_col.r + panel_var, wall_col.g + panel_var, wall_col.b + panel_var, 1.0)
			if ly < 4 or ly >= cell_h - 4:
				col = col.darkened(0.12)
			var wx0 := 7
			var wx1 := cell_w - 7
			var wy0 := 8
			var wy1 := cell_h - 14
			if lx >= wx0 - 2 and lx < wx1 + 2 and ly >= wy0 - 2 and ly < wy1 + 2:
				col = frame_col
				if lx >= wx0 and lx < wx1 and ly >= wy0 and ly < wy1:
					var mid_x := (wx0 + wx1) / 2
					var mid_y := wy0 + (wy1 - wy0) / 2
					if abs(lx - mid_x) <= 1 or abs(ly - mid_y) <= 1:
						col = frame_col.lightened(0.12)
					else:
						var pane_id := _hash_px(cx * 2 + (1 if lx > mid_x else 0), cy * 2 + (1 if ly > mid_y else 0), seed_val)
						var win_v := float(ly - wy0) / float(maxi(1, wy1 - wy0))
						var depth_grad := lerpf(0.62, 1.12, win_v)
						var is_lit := pane_id > 0.72
						var base_g := glow_col if is_lit else glass_col
						base_g = Color(base_g.r * depth_grad, base_g.g * depth_grad, base_g.b * depth_grad, 1.0)
						if ly < mid_y and (ly % 4) == 0:
							base_g = base_g.darkened(0.16)
						var diag := (lx - wx0) + (ly - wy0)
						if diag >= 8 and diag <= 15:
							base_g = base_g.lerp(Color(0.84, 0.94, 1.0), 0.42 if not is_lit else 0.20)
						elif diag >= 19 and diag <= 22:
							base_g = base_g.lerp(Color(0.84, 0.94, 1.0), 0.24 if not is_lit else 0.12)
						col = base_g
			elif lx >= wx0 + 4 and lx < wx1 - 4 and ly >= wy1 + 4 and ly < cell_h - 5:
				col = frame_col.darkened(0.15) if (ly % 2) == 0 else wall_col.darkened(0.24)
			elif lx >= wx0 and lx < wx1 and ly >= wy1 + 2:
				# Subtle vertical water-stain streaks directly under window sills
				var sill_drip := lerpf(0.86, 1.0, float(ly - wy1 - 2) / 10.0)
				var streak := _hash_px(lx / 2, cy, seed_val + 41)
				col = col.darkened((1.0 - sill_drip) * streak * 0.85)
			var grit := (_hash_px(x, y, seed_val + 3) - 0.5) * 0.036
			col = Color(col.r + grit, col.g + grit, col.b + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_shopfront_glass_texture(
	frame_col: Color,
	glass_col: Color,
	interior_col: Color,
	accent_col: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var v := float(y) / float(size)
		var ceiling_shade := lerpf(0.62, 1.08, v)
		for x in size:
			var col := Color(glass_col.r * ceiling_shade, glass_col.g * ceiling_shade, glass_col.b * ceiling_shade, 1.0)
			if x < 5 or x >= size - 5 or y < 6 or y >= size - 10 or (x % 42) < 3:
				col = frame_col
			elif y >= size - 22 and y < size - 10:
				col = accent_col if y < size - 18 else frame_col.darkened(0.18)
			else:
				var diag := (x + y) % 96
				if diag >= 26 and diag <= 36:
					col = col.lerp(Color(0.92, 0.98, 1.0), 0.62)
				elif diag >= 40 and diag <= 44:
					col = col.lerp(Color(0.92, 0.98, 1.0), 0.38)
				elif v > 0.44:
					col = col.lerp(interior_col, 0.46 if (y % 14) < 8 else 0.18)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_plaza_paving_texture(
	stone_a: Color,
	stone_b: Color,
	grout_col: Color,
	_accent_col: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var cell := 32
	for y in size:
		for x in size:
			var lx := x % cell
			var ly := y % cell
			var cx := x / cell
			var cy := y / cell
			var tile_hash := (_hash_px(cx, cy, 41) - 0.5) * 0.05
			var base := stone_a if ((cx + cy) & 1) == 0 else stone_b
			base = Color(base.r + tile_hash, base.g + tile_hash, base.b + tile_hash, 1.0)
			var col := base
			if lx < 2 or ly < 2:
				col = grout_col
			elif lx == 2 or ly == 2:
				col = base.lightened(0.10)
			elif lx == cell - 1 or ly == cell - 1:
				col = base.darkened(0.10)
			var grit := (_hash_px(x, y, 73) - 0.5) * 0.024
			col = Color(col.r + grit, col.g + grit, col.b + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_asphalt_street_texture(
	base_col: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var mh_cx := 92
	var mh_cy := 42
	for y in size:
		var track_wear := (sin(float(y) * TAU * 2.0 / float(size)) * 0.5 + 0.5) * 0.035
		for x in size:
			var n := (_hash_px(x, y, 97) - 0.5) * 0.06
			var patch := (_hash_px(x / 16, y / 16, 103) - 0.5) * 0.03
			var col := Color(base_col.r + n + patch - track_wear, base_col.g + n + patch - track_wear, base_col.b + n + patch - track_wear, 1.0)
			# Subtle circular manhole cover
			var dx := float(x - mh_cx)
			var dy := float(y - mh_cy)
			var dist := sqrt(dx * dx + dy * dy)
			if dist < 8.5:
				if dist > 6.8:
					col = base_col.darkened(0.32)
				else:
					col = base_col.lightened(0.10 if ((x + y) & 2) == 0 else -0.08)
			# Curbside storm drain grate near top edge
			elif x >= 16 and x < 34 and y >= 6 and y < 16:
				col = base_col.darkened(0.38 if (x % 3) == 0 else 0.14)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_shutter_corrugated_texture(
	metal_col: Color,
	dark_col: Color,
	stripe_col: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var v := float(y) / float(size)
		var rib := y % 6
		for x in size:
			var col := metal_col
			if rib == 0:
				col = dark_col
			elif rib == 1:
				col = metal_col.lightened(0.08)
			if x < 6 or x >= size - 6 or abs(x - 64) <= 1:
				col = dark_col
			elif v >= 0.72 and v <= 0.84:
				var diag := ((x + y) / 10) & 1
				col = stripe_col if diag == 0 else dark_col
			var grit := (_hash_px(x, y, 59) - 0.5) * 0.03
			col = Color(col.r + grit, col.g + grit, col.b + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_awning_stripe_texture(
	col_a: Color,
	col_b: Color,
	trim_col: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var shade := lerpf(1.04, 0.84, float(y) / float(size))
		for x in size:
			var col := col_a if ((x / 16) & 1) == 0 else col_b
			if y >= size - 16:
				col = trim_col
			elif y >= size - 20:
				col = col.darkened(0.25)
			col = Color(col.r * shade, col.g * shade, col.b * shade, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_billboard_graphic_texture(
	title: String,
	subtitle: String,
	bg_col: Color,
	accent_a: Color,
	accent_b: Color,
	width: int = 256,
	height: int = 128,
	seed_val: int = 1
) -> ImageTexture:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		for x in width:
			var col := bg_col
			if x < 4 or x >= width - 4 or y < 4 or y >= height - 4:
				col = accent_a
			elif (x + y * 2) < 92:
				col = accent_a
			elif (x + y * 2) < 108:
				col = accent_b
			elif x > width - 58 and y > 14 and y < height - 14:
				var chk := (((x / 8) + (y / 8)) & 1) == 0
				col = accent_b if chk else bg_col.lightened(0.14)
			elif y >= height - 28 and y < height - 6:
				col = accent_b if ((seed_val & 1) == 0) else accent_a
			img.set_pixel(x, y, _quantize_ps2(col, x, y))

	var title_u := title.to_upper()
	var t_scale := 3 if title_u.length() <= 11 else 2
	var t_w := title_u.length() * 6 * t_scale
	var tx := maxi(16, (width - 44 - t_w) / 2 + 10)
	var ty := 24 if t_scale == 3 else 28
	_draw_text(img, title_u, tx, ty, t_scale, Color(0.98, 0.98, 0.99), Color(0.05, 0.06, 0.14))

	if not subtitle.is_empty():
		var sub_u := subtitle.to_upper()
		var s_scale := 2 if sub_u.length() <= 18 else 1
		var sx := maxi(14, (width - sub_u.length() * 6 * s_scale) / 2)
		var sy := height - 22 if s_scale == 2 else height - 19
		_draw_text(img, sub_u, sx, sy, s_scale, Color(0.06, 0.08, 0.16))
	return _make_tex(img)


static func make_vending_machine_texture(body_col: Color, accent_col: Color, size: int = 128) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var glass_bg := Color(0.88, 0.95, 1.0)
	var can_cols := [
		Color(0.95, 0.25, 0.25),
		Color(0.20, 0.72, 0.96),
		Color(0.98, 0.80, 0.20),
		Color(0.25, 0.86, 0.52),
	]
	for y in size:
		for x in size:
			var col := body_col
			if x < 6 or x >= size - 6 or y < 6 or y >= size - 6:
				col = body_col.darkened(0.24)
			elif y >= 10 and y < 74 and x >= 14 and x < size - 14:
				col = glass_bg
				var row_y := (y - 10) % 20
				if row_y >= 17:
					col = Color(0.25, 0.30, 0.42)
				elif row_y >= 4 and row_y < 15:
					var slot := (x - 14) / 12
					var lx := (x - 14) % 12
					if lx >= 2 and lx < 9:
						col = can_cols[(slot + (y / 20)) % can_cols.size()]
			elif y >= 78 and y < 90 and x >= 14 and x < size - 14:
				col = accent_col
			elif y >= 98 and y < 118 and x >= 18 and x < size - 24:
				col = Color(0.10, 0.12, 0.18)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_poster_wall_texture(
	bg_col: Color,
	accent_a: Color,
	accent_b: Color,
	accent_c: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var col := bg_col
			if (y % 32) == 0 or (x % 64) == 0:
				col = bg_col.darkened(0.14)
			if y >= 18 and y < 104:
				if x >= 10 and x < 42:
					col = Color(0.96, 0.96, 0.94) if (x == 10 or x == 41 or y == 18 or y == 103) else (accent_a if y < 58 else Color(0.12, 0.16, 0.34))
				elif x >= 48 and x < 80:
					col = Color(0.96, 0.96, 0.94) if (x == 48 or x == 79 or y == 18 or y == 103) else (accent_b if (y % 12) < 6 else Color(0.95, 0.95, 0.92))
				elif x >= 86 and x < 118:
					col = Color(0.96, 0.96, 0.94) if (x == 86 or x == 117 or y == 18 or y == 103) else (accent_c if ((x + y) % 16) < 8 else Color(0.18, 0.22, 0.40))
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_shelves_texture(rack_col: Color, shelf_col: Color, size: int = 128) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var item_cols := [
		Color(0.96, 0.42, 0.22),
		Color(0.24, 0.78, 0.92),
		Color(0.95, 0.84, 0.26),
		Color(0.92, 0.46, 0.72),
		Color(0.32, 0.84, 0.56),
	]
	for y in size:
		for x in size:
			var col := rack_col
			var row := y / 26
			var ly := y % 26
			if ly >= 22:
				col = shelf_col
			elif ly >= 6 and ly < 22:
				var blk := x / 14
				var lx := x % 14
				if lx >= 2 and lx < 12:
					col = item_cols[(blk + row * 2) % item_cols.size()]
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_sidewalk_texture(base_col: Color, seam_col: Color, size: int = 128, step: int = 32) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var is_seam := (x % step == 0) or (y % step == 0)
			var col := seam_col if is_seam else base_col
			var grit := (_hash_px(x, y, 29) - 0.5) * 0.05
			col = Color(col.r + grit, col.g + grit, col.b + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_floor_checker_texture(
	col_a: Color,
	col_b: Color,
	seam_col: Color,
	size: int = 128,
	cell: int = 32
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var col := seam_col
			if x % cell != 0 and y % cell != 0:
				var chk := ((x / cell) + (y / cell)) & 1
				col = col_a if chk == 0 else col_b
			var grit := (_hash_px(x, y, 47) - 0.5) * 0.03
			col = Color(col.r + grit, col.g + grit, col.b + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_sign_texture(
	title: String,
	bg_col: Color,
	text_col: Color,
	top_stripe: Color,
	mid_stripe: Color,
	bot_stripe: Color,
	width: int = 256,
	height: int = 64
) -> ImageTexture:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	var upper := title.to_upper()
	var px_scale := 3 if upper.length() <= 12 else 2
	var char_w := 6 * px_scale
	var start_x := maxi(4, (width - upper.length() * char_w) / 2)
	var start_y := 22 if px_scale == 3 else 25

	for y in height:
		for x in width:
			var col := bg_col
			if y < 8:
				col = top_stripe
			elif y < 14:
				col = mid_stripe
			elif y >= height - 10:
				col = bot_stripe
			img.set_pixel(x, y, _quantize_ps2(col, x, y))

	_draw_text(img, upper, start_x, start_y, px_scale, text_col, Color(0.05, 0.06, 0.14))
	return _make_tex(img)


static func make_lcars_panel_texture(
	accent_a: Color = Color(0.91, 0.64, 0.22),
	accent_b: Color = Color(0.22, 0.74, 0.97),
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var bg := Color(0.05, 0.07, 0.11)
	var grid_col := Color(0.14, 0.20, 0.30)
	var cx := float(size) * 0.72
	var cy := float(size) * 0.42
	var ring_r := float(size) * 0.20
	for y in size:
		for x in size:
			var col := bg
			# Crisp 1px tactical hairline border + thin top accent rule
			if x == 1 or x == size - 2 or y == 1 or y == size - 2:
				col = grid_col
			elif y >= 3 and y <= 6 and x >= 4 and x < size - 4:
				col = accent_a if x < int(size * 0.28) else grid_col
			elif y == 10 and x >= 4 and x < size - 4:
				col = grid_col
			# Left half: straight horizontal telemetry bars
			elif x >= 8 and x < int(size * 0.46) and y >= 18 and y < int(size * 0.68):
				var row := (y - 18) / 10
				if (y - 18) % 10 < 6:
					var fill_w := int((0.35 + 0.60 * _hash_px(row, 3, 91)) * float(size) * 0.38)
					if (x - 8) < fill_w:
						col = accent_a if row % 2 == 0 else accent_b
					else:
						col = Color(0.10, 0.14, 0.22)
			# Right half: circular tactical scanner ring
			elif x >= int(size * 0.48) and y >= 14 and y < int(size * 0.70):
				var dx := float(x) - cx
				var dy := float(y) - cy
				var dist := sqrt(dx * dx + dy * dy)
				if absf(dist - ring_r) < 1.8:
					col = accent_b
				elif absf(dist - ring_r * 0.5) < 1.0:
					col = grid_col
				elif dist < 3.2:
					col = accent_a
				elif absf(dx) < 0.7 and dist < ring_r:
					col = grid_col
				elif absf(dy) < 0.7 and dist < ring_r:
					col = grid_col
			# Horizontal divider & bottom compact tactical keys
			elif y == int(size * 0.74) and x >= 6 and x < size - 6:
				col = grid_col
			elif y >= int(size * 0.80) and y < size - 6 and x >= 8 and x < size - 8:
				var k_idx := (x - 8) / 20
				if (x - 8) % 20 < 15 and (y - int(size * 0.80)) < 10:
					col = accent_a if k_idx % 3 == 0 else (accent_b if k_idx % 3 == 1 else Color(0.20, 0.28, 0.40))
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_civic_band_wall_texture(
	base_col: Color,
	band_a: Color,
	band_b: Color,
	stencil_text: String,
	size: int = 256,
	seed_val: int = 19
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var panel_w := 32
	var panel_h := 32
	for y in size:
		var v := float(y) / float(size)
		var ao := lerpf(0.84, 1.0, smoothstep(0.0, 0.12, v)) * lerpf(1.0, 0.56, smoothstep(0.70, 1.0, v))
		for x in size:
			var pv := (_hash_px(x / panel_w, y / panel_h, seed_val) - 0.5) * 0.055
			var col := Color(base_col.r + pv, base_col.g + pv, base_col.b + pv, 1.0)
			if x % panel_w == 0 or y % panel_h == 0:
				col = col.darkened(0.14)
			if v >= 0.16 and v < 0.23:
				col = band_a
			elif v >= 0.23 and v < 0.27:
				col = band_b
			elif v >= 0.85:
				col = base_col.darkened(0.26)
			var grit := (_hash_px(x, y, seed_val + 7) - 0.5) * 0.032
			col = Color(col.r * ao + grit, col.g * ao + grit, col.b * ao + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))

	var txt := stencil_text.to_upper()
	if not txt.is_empty():
		var px_scale := 2 if txt.length() <= 14 else 1
		var tx := maxi(8, (size - txt.length() * 6 * px_scale) / 2)
		var ty := int(float(size) * 0.34)
		_draw_text(img, txt, tx, ty, px_scale, band_a.darkened(0.22), Color(1.0, 1.0, 1.0, 0.35))
	return _make_tex(img)


static func make_landing_pad_texture(
	base_col: Color,
	ring_col: Color,
	accent_col: Color,
	label_text: String = "PAD 00",
	size: int = 256
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	var step := 32
	for y in size:
		for x in size:
			var dx := float(x) - half
			var dy := float(y) - half
			var r := sqrt(dx * dx + dy * dy) / half
			var col := base_col
			if (x % step == 0) or (y % step == 0):
				col = base_col.darkened(0.18)
			if r >= 0.86 and r < 0.94:
				var ang := atan2(dy, dx)
				var hazard := (int(floor((ang + PI) * 12.0 / PI)) & 1) == 0
				col = accent_col if hazard else base_col.darkened(0.45)
			elif r >= 0.58 and r < 0.63:
				col = ring_col
			elif r >= 0.22 and r < 0.26:
				col = accent_col
			elif (absf(dx) < 3.0 or absf(dy) < 3.0) and r > 0.28 and r < 0.82:
				col = ring_col
			var grit := (_hash_px(x, y, 131) - 0.5) * 0.04
			col = Color(col.r + grit, col.g + grit, col.b + grit, 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))

	var txt := label_text.to_upper()
	if not txt.is_empty():
		var px_scale := 3
		var tx := maxi(8, (size - txt.length() * 6 * px_scale) / 2)
		var ty := int(float(size) * 0.72)
		_draw_text(img, txt, tx, ty, px_scale, ring_col, Color(0.08, 0.10, 0.16))
	return _make_tex(img)


static func make_tng_padded_wall_texture(
	base_col: Color,
	seam_col: Color,
	highlight_col: Color,
	pleat_w: int = 16,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var v := float(y) / float(size)
		var vert_shade := lerpf(1.06, 0.88, v)
		var top_bottom_border := (y < 4) or (y >= size - 4)
		for x in size:
			var px := x % pleat_w
			var t_pleat := float(px) / float(pleat_w)
			# Rounded pillow/pleat cushion profile across each vertical strip
			var cushion := sin(t_pleat * PI)
			var col := base_col.lerp(highlight_col, cushion * 0.28)
			if px == 0 or px == pleat_w - 1 or top_bottom_border:
				col = seam_col
			elif px == 1:
				col = col.lightened(0.08)
			# Subtle fabric weave grain
			var weave := (((x + y) & 1) * 2 - 1) * 0.015 + (_hash_px(x, y, 303) - 0.5) * 0.025
			col = Color(
				clampf(col.r * vert_shade + weave, 0.0, 1.0),
				clampf(col.g * vert_shade + weave, 0.0, 1.0),
				clampf(col.b * vert_shade + weave, 0.0, 1.0),
				1.0
			)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_tng_Lockers_wall_texture(
	base_col: Color,
	recess_col: Color,
	accent_cyan: Color,
	size: int = 256
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var cell_w := 64
	var cell_h := 64
	for y in size:
		var cy := y % cell_h
		var v := float(y) / float(size)
		var ao := lerpf(1.04, 0.86, v)
		for x in size:
			var cx := x % cell_w
			var col := base_col
			# Outer panel seam
			if cx == 0 or cy == 0 or cx == cell_w - 1 or cy == cell_h - 1:
				col = recess_col.darkened(0.22)
			# Recessed Star Trek cabinet / storage locker bezel (reference 4)
			elif cx >= 6 and cx < cell_w - 6 and cy >= 8 and cy < cell_h - 12:
				if cx == 6 or cy == 8:
					col = recess_col.darkened(0.18)
				elif cx == cell_w - 7 or cy == cell_h - 13:
					col = base_col.lightened(0.10)
				else:
					col = base_col.lerp(recess_col, 0.22)
			# Small cyan status badge / latch under each locker panel
			if cy >= cell_h - 8 and cy < cell_h - 5 and cx >= 10 and cx < 24:
				col = accent_cyan
			var grit := (_hash_px(x, y, 409) - 0.5) * 0.022
			col = Color(
				clampf(col.r * ao + grit, 0.0, 1.0),
				clampf(col.g * ao + grit, 0.0, 1.0),
				clampf(col.b * ao + grit, 0.0, 1.0),
				1.0
			)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_tng_wood_grain_texture(
	base_col: Color,
	dark_grain: Color,
	light_grain: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var u := float(x) / float(size)
			var v := float(y) / float(size)
			var wave := sin(v * 28.0 + sin(u * 6.0 + v * 4.0) * 1.8) * 0.5 + 0.5
			var streak := (_hash_px(x / 4, y, 503) - 0.5) * 0.18
			var fine := (_hash_px(x, y / 2, 509) - 0.5) * 0.06
			var col := base_col.lerp(dark_grain, clampf(wave * 0.55 + streak, 0.0, 1.0))
			col = col.lerp(light_grain, clampf((1.0 - wave) * 0.25 + fine, 0.0, 1.0))
			# Subtle plank bevel every 32px
			if y % 32 == 0:
				col = dark_grain.darkened(0.25)
			elif y % 32 == 1:
				col = light_grain.lightened(0.08)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_tng_carpet_texture(
	base_col: Color,
	trim_col: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var col := base_col
			# Subtle woven commercial starship carpet loop pile + tonal border ribbing
			var loop := (((x & 1) ^ (y & 1)) * 2 - 1) * 0.022
			var tuft := (_hash_px(x, y, 607) - 0.5) * 0.045
			var rib := sin(float(x + y) * 0.35) * 0.015
			if x < 3 or x >= size - 3 or y < 3 or y >= size - 3:
				col = trim_col
			col = Color(
				clampf(col.r + loop + tuft + rib, 0.0, 1.0),
				clampf(col.g + loop + tuft + rib, 0.0, 1.0),
				clampf(col.b + loop + tuft + rib, 0.0, 1.0),
				1.0
			)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)


static func make_tng_door_panel_texture(
	frame_col: Color,
	panel_col: Color,
	glow_col: Color,
	size: int = 128
) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half: int = size / 2
	for y in size:
		for x in size:
			var col := panel_col
			var dx: int = absi(x - half)
			var dy: int = absi(y - half)
			var diag_diff: float = absf(float(dx) - float(dy) * 0.75)
			# Outer frame and Star Trek diagonal X-rib bracing (like reference 4 door!)
			var on_border: bool = x < 10 or x >= size - 10 or y < 10 or y >= size - 10
			var on_mid_bar: bool = dy < 5
			var on_diag: bool = diag_diff < 5.0
			if on_border or on_mid_bar or on_diag:
				col = frame_col
				if x == 10 or y == 10 or (diag_diff >= 4.0 and diag_diff < 5.0):
					col = frame_col.lightened(0.14)
			# Vertical glowing seam light strip near center edge
			if dx < 3 and y >= 22 and y < size - 22:
				col = glow_col
			var grit: float = (_hash_px(x, y, 701) - 0.5) * 0.025
			col = Color(clampf(col.r + grit, 0.0, 1.0), clampf(col.g + grit, 0.0, 1.0), clampf(col.b + grit, 0.0, 1.0), 1.0)
			img.set_pixel(x, y, _quantize_ps2(col, x, y))
	return _make_tex(img)
