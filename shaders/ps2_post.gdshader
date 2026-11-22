shader_type canvas_item;

// Reusable Dreamcast / PS2 framebuffer post-process:
// - Virtual widescreen 480p pixel grid (with optional pixel snap)
// - 4x4 Bayer ordered dithering + 16-bit/24-bit color quantization
// - Optional subtle CRT scanline modulation

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec2 target_resolution = vec2(854.0, 480.0);
uniform bool enable_pixel_snap = false;
uniform float dither_strength : hint_range(0.0, 1.0) = 0.35;
uniform float color_levels : hint_range(8.0, 64.0) = 32.0; // 32 = 15-bit/16-bit style channel
uniform float scanline_strength : hint_range(0.0, 0.3) = 0.04;

float bayer4x4(ivec2 p) {
	int idx = (p.x & 3) + ((p.y & 3) << 2);
	const float m[16] = float[16](
		 0.0 / 16.0,  8.0 / 16.0,  2.0 / 16.0, 10.0 / 16.0,
		12.0 / 16.0,  4.0 / 16.0, 14.0 / 16.0,  6.0 / 16.0,
		 3.0 / 16.0, 11.0 / 16.0,  1.0 / 16.0,  9.0 / 16.0,
		15.0 / 16.0,  7.0 / 16.0, 13.0 / 16.0,  5.0 / 16.0
	);
	return m[idx] - 0.5;
}

void fragment() {
	vec2 vpix = floor(SCREEN_UV * target_resolution);
	vec2 sample_uv = enable_pixel_snap ? ((vpix + 0.5) / target_resolution) : SCREEN_UV;
	vec3 col = texture(screen_tex, sample_uv).rgb;

	// Ordered Bayer dithering before channel quantization
	float dither = bayer4x4(ivec2(vpix)) * (dither_strength / color_levels);
	col = clamp(col + dither, 0.0, 1.0);
	col = floor(col * color_levels + 0.5) / color_levels;

	// Very subtle CRT scanline modulation on odd virtual scanlines
	float scan = 1.0 - scanline_strength * float(int(vpix.y) & 1);
	col *= scan;

	COLOR = vec4(col, 1.0);
}
