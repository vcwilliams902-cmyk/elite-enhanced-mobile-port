shader_type sky;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
		f.z
	);
}

float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise3(p);
		p *= 2.05;
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	// Deep obsidian space base
	vec3 col = vec3(0.012, 0.014, 0.022);

	// Galactic plane dust band along the horizon (slightly tilted)
	float band_lat = d.y + d.x * 0.06;
	float band = exp(-band_lat * band_lat * 42.0);
	float broad_glow = exp(-band_lat * band_lat * 8.5);
	float n_dust = fbm(d * 6.5 + vec3(1.3, 0.4, 2.7));
	float n_rift = fbm(d * 14.0 + vec3(4.1, 2.2, 0.8));

	// Warm amber-brown Milky Way glow + dark central dust rift (Elite Dangerous style)
	vec3 mw_warm = vec3(0.42, 0.25, 0.14);
	vec3 mw_core = vec3(0.68, 0.48, 0.30);
	float core_dir = pow(max(0.0, dot(normalize(vec3(d.x, 0.0, d.z)), normalize(vec3(0.35, 0.0, -0.94)))), 2.5);
	vec3 mw_col = mix(mw_warm, mw_core, core_dir * 0.65);

	float rift_mask = smoothstep(0.38, 0.68, n_rift) * exp(-band_lat * band_lat * 180.0);
	float mw_intensity = (band * (0.45 + 0.85 * n_dust) + broad_glow * 0.14 * n_dust) * (1.0 - rift_mask * 0.62);
	col += mw_col * mw_intensity * 0.58;

	// Subtle distant background pinpoint stars
	vec3 cell = floor(d * 210.0);
	float s_h = hash31(cell);
	if (s_h > 0.992) {
		float bright = (s_h - 0.992) / 0.008;
		col += vec3(0.85, 0.90, 1.0) * bright * (0.25 + 0.55 * band);
	}

	COLOR = col;
}
