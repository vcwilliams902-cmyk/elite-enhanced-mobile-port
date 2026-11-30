shader_type spatial;
render_mode unshaded;

// A planet lit from the Sun's true direction at that planet, so distant ones show their real phase.
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);  // world, from the planet to the Sun
uniform vec3 tint : source_color = vec3(1.0);
uniform float gain = 1.45;
uniform vec3 atmo_color : source_color = vec3(0.32, 0.64, 1.0);
uniform float atmo_strength = 0.0;
// Astrobiology foliage remap: shifts green vegetation to match host star spectral class (A/F/G/K/M)
// while leaving blue oceans, ochre deserts, polar ice, and white clouds untouched.
uniform vec3 foliage_color : source_color = vec3(0.11, 0.26, 0.11);
uniform float foliage_strength = 0.0;
uniform float uv_offset = 0.0;
uniform float uv_flip_y = 0.0;

varying vec3 v_n;

void vertex() {
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(v_n);
	float ndl = dot(n, sun_dir);
	float lit = smoothstep(-0.06, 1.0, ndl);
	vec3 night = vec3(0.10, 0.14, 0.30);  // the sky here is blue, so night sides are too
	vec2 p_uv = vec2(fract(UV.x + uv_offset), mix(UV.y, 1.0 - UV.y, uv_flip_y));
	vec3 surf = texture(tex, p_uv).rgb;
	if (foliage_strength > 0.001) {
		// Isolate chlorophyll-green vegetation (g exceeds both r and b) without touching ocean, desert, or snow.
		float green_excess = surf.g - max(surf.r * 0.96, surf.b * 1.12);
		float veg_mask = smoothstep(0.015, 0.11, green_excess) * (1.0 - smoothstep(0.65, 0.88, min(surf.r, min(surf.g, surf.b))));
		float lum = max(0.08, dot(surf, vec3(0.299, 0.587, 0.114)));
		float ref_lum = max(0.08, dot(foliage_color, vec3(0.299, 0.587, 0.114)));
		vec3 remapped = foliage_color * clamp(lum / ref_lum, 0.45, 1.65);
		surf = mix(surf, remapped, veg_mask * foliage_strength);
	}
	vec3 col = surf * tint * (night + vec3(1.0, 0.97, 0.91) * lit * gain);
	if (atmo_strength > 0.001) {
		// Orbital Fresnel limb scatter on the sunlit hemisphere + subtle warm sunset glow at the terminator.
		float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.2);
		float day_mask = smoothstep(-0.18, 0.38, ndl);
		float term_band = exp(-pow((ndl + 0.02) / 0.14, 2.0)) * fresnel;
		col += atmo_color * fresnel * day_mask * atmo_strength * 0.85;
		col += vec3(0.95, 0.42, 0.18) * term_band * atmo_strength * 0.28;
	}
	ALBEDO = col;
}
