shader_type spatial;
render_mode specular_disabled;

// Anime cel look for ship hulls (see ShipToon). Lighting matches ps2_nagai: a cobalt shadow tint and a hard
// terminator, plus a softer half-tone band, a small hard specular dot and a thin rim light on the lit side.

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_texture = false;
uniform vec2 uv_scale = vec2(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal = false;
uniform float normal_depth : hint_range(0.0, 2.0) = 0.55;

uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform float shadow_floor : hint_range(0.0, 1.0) = 0.30;
uniform float sun_strength : hint_range(0.0, 2.0) = 0.95;
uniform float terminator : hint_range(-1.0, 1.0) = 0.02;   // where light turns to shadow
uniform float halftone_at : hint_range(-1.0, 1.0) = 0.50;  // where the bright top band starts
uniform float halftone_level : hint_range(0.0, 1.0) = 0.78; // brightness of the middle band
uniform float band_softness : hint_range(0.001, 0.3) = 0.025;

uniform float spec_size : hint_range(0.5, 1.0) = 0.965;
uniform float spec_strength : hint_range(0.0, 2.0) = 0.55;
uniform float metallic = 0.2;
uniform float rim_width : hint_range(0.0, 1.0) = 0.72;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.30;

void fragment() {
	vec4 tex = use_texture ? texture(albedo_tex, UV * uv_scale) : vec4(1.0);
	ALBEDO = albedo_color.rgb * tex.rgb;
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV * uv_scale).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}

void light() {
	float ndotl = dot(NORMAL, LIGHT);
	float lit = smoothstep(terminator - band_softness, terminator + band_softness, ndotl) * ATTENUATION;
	float top = smoothstep(halftone_at - band_softness, halftone_at + band_softness, ndotl) * ATTENUATION;
	float level = mix(lit * halftone_level, 1.0, top);
	vec3 shaded = mix(shadow_tint * shadow_floor, vec3(1.0), level);
	vec3 lc = LIGHT_COLOR / PI;
	DIFFUSE_LIGHT += lc * shaded * sun_strength;

	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = smoothstep(rim_width - band_softness, rim_width + band_softness, fres) * lit;
	DIFFUSE_LIGHT += lc * rim * rim_strength;

	vec3 h = normalize(LIGHT + VIEW);
	float spec = smoothstep(spec_size - 0.004, spec_size + 0.004, dot(NORMAL, h)) * lit;
	SPECULAR_LIGHT += LIGHT_COLOR * spec * spec_strength * (0.35 + metallic);
}
