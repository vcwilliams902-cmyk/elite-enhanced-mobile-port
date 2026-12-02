shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Elite: Dangerous-style canopy glass: crystal-clear center, subtle Fresnel rim,
// sun-reactive procedural micro-scratches, corner dust/frost, and faint bottom dash reflection.

uniform vec4 glass_tint : source_color = vec4(0.52, 0.78, 0.94, 1.0);
uniform vec4 dash_glow_color : source_color = vec4(0.96, 0.65, 0.14, 1.0);
uniform vec3 sun_dir_local = vec3(0.4, 0.5, -0.76);
uniform float sun_glare_strength : hint_range(0.0, 2.0) = 0.85;
uniform float scratch_intensity : hint_range(0.0, 1.0) = 0.42;
uniform float frost_amount : hint_range(0.0, 1.0) = 0.18;
uniform float boost_amount : hint_range(0.0, 1.0) = 0.0;
uniform float shield_hit_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec2 shield_hit_uv = vec2(0.5, 0.5);
uniform float hit_time = 0.0;
uniform float hull_damage_amount : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Fine anisotropic scratch field (two crossed diagonal bands)
float scratch_field(vec2 uv) {
	vec2 p1 = vec2(uv.x * 26.0 + uv.y * 14.0, uv.y * 4.5);
	vec2 p2 = vec2(uv.x * 18.0 - uv.y * 22.0, uv.x * 3.8);
	float s1 = smoothstep(0.84, 0.98, noise2d(p1 * vec2(1.0, 9.0)));
	float s2 = smoothstep(0.86, 0.99, noise2d(p2 * vec2(1.0, 8.0)));
	float fine = noise2d(uv * 110.0) * 0.35;
	return clamp((s1 * 0.65 + s2 * 0.55) * (0.6 + fine), 0.0, 1.0);
}

void fragment() {
	vec2 uv = UV;
	vec2 centered = uv * 2.0 - 1.0;
	float edge_r = length(centered * vec2(0.92, 1.08));
	float edge_mask = smoothstep(0.45, 1.18, edge_r);

	// Fresnel glass sheen (keeps dead center clean)
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(1.0 - clamp(ndv, 0.0, 1.0), 2.6);

	// Sun glare direction alignment in cockpit-local space
	vec3 view_dir = normalize(vec3(centered.x * 0.75, -centered.y * 0.48, -1.0));
	float sun_dot = max(dot(view_dir, normalize(sun_dir_local)), 0.0);
	float sun_cone = pow(sun_dot, 5.0) * sun_glare_strength;
	float sun_core = pow(sun_dot, 22.0) * sun_glare_strength;

	// Micro-scratches & corner condensation light up primarily under sun glare or near frame edges
	float scratches = scratch_field(uv) * scratch_intensity;
	float smudge = noise2d(uv * 9.0) * noise2d(uv * 21.0 + 3.7);
	float corner_frost = smoothstep(0.62, 1.12, edge_r) * (0.45 + 0.55 * smudge) * frost_amount;

	// Faint bottom-edge reflection of the warm amber/cyan instrument console
	float dash_band = smoothstep(0.42, 0.0, uv.y) * (0.35 + 0.65 * noise2d(vec2(uv.x * 14.0, uv.y * 4.0)));
	vec3 dash_refl = dash_glow_color.rgb * dash_band * 0.14;

	// Shield-impact expanding ripple ring across the canopy glass
	float hit_d = length((uv - shield_hit_uv) * vec2(1.45, 1.0));
	float ring_r = (1.0 - shield_hit_amount) * 1.15;
	float ring_band = exp(-pow((hit_d - ring_r) * 11.0, 2.0));
	float hex_shimmer = 0.65 + 0.35 * sin(uv.x * 90.0 + hit_time * 12.0) * sin(uv.y * 72.0 - hit_time * 9.0);
	float shield_ripple = shield_hit_amount * (ring_band * 0.85 + edge_mask * 0.35) * hex_shimmer;
	vec3 shield_col = vec3(0.22, 0.86, 1.0) * shield_ripple;

	// Low-hull perimeter stress cracks (kept strictly outside center reticle)
	float crack_mask = smoothstep(0.58, 1.05, edge_r) * hull_damage_amount;
	float crack_n = abs(noise2d(uv * 16.0 + vec2(3.1, 1.7)) - 0.5) * 2.0;
	float crack_line = (1.0 - smoothstep(0.0, 0.045, crack_n)) * crack_mask;
	vec3 crack_col = vec3(0.95, 0.88, 0.82) * crack_line * 0.75;

	// Combine subtle reflections (dead center stays crystal clear)
	vec3 sun_col = vec3(1.0, 0.93, 0.80);
	vec3 col = glass_tint.rgb * (fresnel * 0.20 + edge_mask * 0.05);
	col += sun_col * scratches * (0.03 + sun_cone * 0.72);
	col += sun_col * (sun_core * 0.16 + smudge * sun_cone * 0.12);
	col += vec3(0.75, 0.88, 0.98) * corner_frost * (0.32 + boost_amount * 0.45);
	col += dash_refl + shield_col + crack_col;

	float alpha = clamp(
		fresnel * 0.09 +
		edge_mask * 0.04 +
		scratches * (0.02 + sun_cone * 0.36) +
		corner_frost * (0.24 + boost_amount * 0.18) +
		dash_band * 0.08 +
		sun_core * 0.07 +
		shield_ripple * 0.42 +
		crack_line * 0.38,
		0.0,
		0.62
	);

	ALBEDO = col;
	ALPHA = alpha;
}
