shader_type sky;

// Toward the sun, in sky space. Set by SpacePlayground: the sky turns as a whole when the station holds still,
// so the light direction cannot be read from the light itself.
uniform vec3 sun_dir = vec3(-0.40558, 0.642788, 0.649642);
// 0 where the Sun is drawn as a body in the scene. The glow round it stays.
uniform float sun_disc_on = 1.0;

// Dreamcast / Nagai orbital sky: deep cobalt-to-midnight space, crisp multi-layer starfield,
// subtle cerulean galactic ribbon, and radiant warm Sol disc along sun_dir.

float sky_hash(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float star_layer(vec3 dir, float scale, float threshold, float size_min) {
	vec3 gp = dir * scale;
	vec3 cell = floor(gp);
	vec3 f = fract(gp) - 0.5;
	float h = sky_hash(cell);
	if (h < threshold) {
		return 0.0;
	}
	vec3 jit = vec3(sky_hash(cell + 1.3), sky_hash(cell + 2.7), sky_hash(cell + 4.1)) - 0.5;
	float d = length(f - jit * 0.55);
	return 1.0 - smoothstep(size_min, size_min + 0.16, d);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 col = mix(vec3(0.015, 0.025, 0.085), vec3(0.05, 0.11, 0.28), smoothstep(-0.7, 0.85, dir.y));

	// Subtle stylized galactic dust band
	float band = exp(-pow(dot(dir, normalize(vec3(0.35, 0.72, -0.55))) * 3.8, 2.0));
	float band_noise = sin(dir.x * 7.0 + dir.z * 5.0) * 0.5 + 0.5;
	col += mix(vec3(0.06, 0.16, 0.42), vec3(0.18, 0.10, 0.34), band_noise) * band * 0.45;

	// Crisp multi-layer stars
	float s1 = star_layer(dir, 145.0, 0.972, 0.06);
	float s2 = star_layer(dir, 265.0, 0.968, 0.05);
	vec3 s_col1 = mix(vec3(0.74, 0.90, 1.0), vec3(1.0, 0.92, 0.76), sky_hash(floor(dir * 145.0) + 9.0));
	col += s_col1 * s1 * 1.15 + vec3(0.84, 0.92, 1.0) * s2 * 0.75;

	// Radiant Sol disc & Dreamcast flare
	vec3 sun_d = normalize(sun_dir);
	float sun_dot = max(0.0, dot(dir, sun_d));
	float sun_disc = smoothstep(0.9986, 0.9994, sun_dot);
	float sun_halo = pow(sun_dot, 24.0) * 0.45 + pow(sun_dot, 180.0) * 0.95;
	col += vec3(1.0, 0.92, 0.72) * sun_halo + vec3(1.0, 0.98, 0.90) * sun_disc * 2.2 * sun_disc_on;

	COLOR = col;
}
