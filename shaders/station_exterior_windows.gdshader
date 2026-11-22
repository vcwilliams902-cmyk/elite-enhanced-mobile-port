shader_type spatial;
render_mode cull_back, specular_disabled;

// Stylized Dreamcast / Nagai exterior window & O'Neill solarium skylight shader.
// window_mode == 0: Colossal O'Neill skylight valleys revealing glowing sunlit interior bands + mullions.
// window_mode == 1: Observation deck galleries & habitat porthole rows with deterministic lit cabins.

uniform int window_mode = 0;
uniform vec3 mullion_color : source_color = vec3(0.10, 0.14, 0.24);
uniform vec2 grid_scale = vec2(24.0, 12.0);
uniform float emissive_strength = 1.45;
uniform vec3 sun_dir = vec3(0.42, 0.64, -0.58);
uniform vec3 interior_glow_col : source_color = vec3(0.32, 0.86, 0.96);

float win_hash(ivec2 c, uint salt) {
	uvec2 u = uvec2(c + ivec2(1 << 18));
	uint h = (u.x * 73856093u) ^ (u.y * 19349663u) ^ (salt * 83492791u);
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 0xffffu) / 65535.0;
}

float band_mask(float t, float lo, float hi, float w) {
	return smoothstep(lo - w, lo + w, t) * (1.0 - smoothstep(hi - w, hi + w, t));
}

void vertex() {
	vec3 view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	view_pos.z = min(view_pos.z + 0.25 + length(view_pos) * 0.001, -0.1);
	POSITION = PROJECTION_MATRIX * vec4(view_pos, 1.0);
}

void fragment() {
	vec2 cell = UV * grid_scale;
	vec2 f = fract(cell);
	vec2 w = max(fwidth(cell), vec2(1e-4));
	float far = smoothstep(0.24, 0.60, max(w.x, w.y));

	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 wv = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 refl = reflect(-wv, wn);
	float glint = smoothstep(0.92, 0.975, dot(refl, normalize(sun_dir)));
	float fres = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.0);

	if (window_mode == 0) {
		// Giant O'Neill Solarium Skylight Strip: dark structural space-frame mullions + bright interior vista
		float pane_x = band_mask(f.x, 0.08, 0.92, w.x);
		float pane_y = band_mask(f.y, 0.08, 0.92, w.y);
		float pane = mix(pane_x * pane_y, 0.72, far);

		float sea_wave = sin(UV.x * 16.0 + UV.y * 9.0) * 0.5 + 0.5;
		float hill_wave = cos(UV.x * 22.0 - UV.y * 14.0) * 0.5 + 0.5;
		vec3 interior = mix(vec3(0.08, 0.48, 0.82), vec3(0.24, 0.72, 0.44), smoothstep(0.35, 0.72, sea_wave));
		interior = mix(interior, vec3(0.95, 0.86, 0.74), smoothstep(0.68, 0.92, hill_wave) * 0.65);
		interior = mix(interior, interior_glow_col, 0.28);

		vec3 glass_col = mix(mullion_color, interior, pane);
		ALBEDO = glass_col;
		vec3 em = interior * pane * (0.78 + 0.35 * fres) * emissive_strength;
		em += vec3(1.0, 0.95, 0.84) * glint * pane * 0.85;
		EMISSION = em;
	} else {
		// Habitat Observation Decks & Cabin Portholes
		float pane_x = band_mask(f.x, 0.14, 0.86, w.x);
		float pane_y = band_mask(f.y, 0.20, 0.80, w.y);
		float glass = mix(pane_x * pane_y, 0.44, far);

		ivec2 cid = ivec2(floor(cell));
		float pick = win_hash(cid, 1u);
		float lit = step(pick, 0.64);
		float tint = win_hash(cid, 2u);
		vec3 warm_col = vec3(1.0, 0.80, 0.40);
		vec3 cream_col = vec3(0.96, 0.95, 0.88);
		vec3 cyan_col = vec3(0.34, 0.90, 1.0);
		vec3 lamp = tint < 0.62 ? warm_col : (tint < 0.86 ? cream_col : cyan_col);

		vec3 unlit_glass = vec3(0.05, 0.12, 0.22);
		ALBEDO = mix(mullion_color, unlit_glass, glass);
		float lit_amt = mix(lit * glass, 0.44 * 0.64, far);
		vec3 em = lamp * lit_amt * emissive_strength;
		em += vec3(0.45, 0.82, 1.0) * fres * glass * 0.28;
		em += vec3(1.0, 0.95, 0.84) * glint * glass * 0.75;
		EMISSION = em;
	}
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}
