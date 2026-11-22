class_name PS2MaterialLib
extends RefCounted

const SHADER := preload("res://shaders/ps2_nagai.gdshader")
const SHADER_CULL_BACK := preload("res://shaders/ps2_nagai_cull_back.gdshader")


static func make_material(
	color: Color,
	tex: Texture2D = null,
	uv_scale: Vector2 = Vector2.ONE,
	emission: Color = Color.BLACK,
	emission_energy: float = 0.0,
	shadow_tint: Color = Color(0.20, 0.28, 0.56),
	use_vertex_color: bool = false,
	emission_from_tex: float = 0.0,
	glass_reflectivity: float = 0.0,
	alpha_over_albedo: bool = false,
	single_sided: bool = false,
	depth_bias: float = 0.0
) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER_CULL_BACK if single_sided else SHADER
	mat.set_shader_parameter("albedo_color", color)
	mat.set_shader_parameter("use_vertex_color", use_vertex_color)
	mat.set_shader_parameter("alpha_over_albedo", alpha_over_albedo)
	if tex != null:
		mat.set_shader_parameter("albedo_tex", tex)
		mat.set_shader_parameter("use_texture", true)
	else:
		mat.set_shader_parameter("use_texture", false)
	mat.set_shader_parameter("uv_scale", uv_scale)
	mat.set_shader_parameter("emission_color", emission)
	mat.set_shader_parameter("emission_energy", emission_energy)
	mat.set_shader_parameter("emission_from_tex", emission_from_tex)
	mat.set_shader_parameter("shadow_tint", shadow_tint)
	mat.set_shader_parameter("glass_reflectivity", glass_reflectivity)
	mat.set_shader_parameter("depth_bias", depth_bias)
	return mat


static func _make_tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func make_grid_texture(base: Color, line: Color, size: int = 128, step: int = 32) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(base)
	for y in size:
		for x in size:
			if x % step == 0 or y % step == 0:
				img.set_pixel(x, y, line)
	return _make_tex(img)


static func make_panel_texture(base: Color, seam: Color, rivet: Color, size: int = 128) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(base)
	for y in size:
		for x in size:
			if x == 0 or y == 0 or x == size - 1 or y == size - 1 or x == 64 or y == 64:
				img.set_pixel(x, y, seam)
			elif (x % 64 == 6 or x % 64 == 58) and (y % 64 == 6 or y % 64 == 58):
				img.set_pixel(x, y, rivet)
	return _make_tex(img)


static func make_crate_texture(base: Color, stripe: Color, size: int = 128) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(base)
	for y in size:
		for x in size:
			var border := x < 6 or x >= size - 6 or y < 6 or y >= size - 6
			var diag := ((x + y) / 16) % 2 == 0 and (y < 18 or y >= size - 18)
			if border or diag:
				img.set_pixel(x, y, stripe)
	return _make_tex(img)


static func make_water_texture(base: Color, shimmer: Color, size: int = 128) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(base)
	for y in size:
		for x in size:
			if (y % 16 == 0 and ((x + y * 2) % 32) < 12) or (y % 24 == 8 and ((x * 2 + y) % 48) < 10):
				img.set_pixel(x, y, shimmer)
	return _make_tex(img)
