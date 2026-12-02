shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never;

// Stylized Dreamcast / Syd Mead drifting cloud & atmospheric horizon mist layer inside the O'Neill cylinder.
uniform vec3 cloud_color : source_color = vec3(1.0, 0.99, 0.96);
uniform vec3 shadow_color : source_color = vec3(0.76, 0.88, 0.98);
uniform float drift_speed = 0.005;

varying vec3 local_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	v += 0.55 * value_noise(p);
	v += 0.30 * value_noise(p * 2.1 + vec2(3.1, 1.7));
	v += 0.15 * value_noise(p * 4.3 + vec2(7.4, 2.9));
	return v;
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float angle = atan(local_pos.y, local_pos.x);
	vec2 uv_a = vec2(angle * 3.5 + TIME * drift_speed, local_pos.z * 0.00055 + TIME * drift_speed * 0.3);
	vec2 uv_b = vec2(angle * 2.2 - TIME * drift_speed * 0.6, local_pos.z * 0.00038 + 4.7);
	float n_main = fbm(uv_a * 3.0);
	float n_wisps = fbm(uv_b * 2.4);
	// Bold Skies-of-Arcadia / FFX painted anime cumulus puffs with crisp lit tops & cool undersides
	float mask = smoothstep(0.46, 0.60, n_main) * 0.92 + smoothstep(0.54, 0.70, n_wisps) * 0.42;
	float band = smoothstep(0.52, 0.64, n_main);
	float end_mist = smoothstep(8200.0, 12200.0, abs(local_pos.z)) * 0.22;
	vec3 lit_top = mix(shadow_color, cloud_color, clamp(band + end_mist * 0.6, 0.0, 1.0));
	ALBEDO = lit_top;
	ALPHA = clamp(mask * 0.46 + end_mist, 0.0, 0.68);
}
