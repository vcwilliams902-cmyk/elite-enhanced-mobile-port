shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;

// Transparent Dreamcast Fresnel glass for HeroShip's Bridge Canopy & Living/Quarters viewports.

uniform vec3 tint_color : source_color = vec3(0.16, 0.56, 0.78);
uniform float base_alpha : hint_range(0.0, 1.0) = 0.14;
uniform float fresnel_alpha : hint_range(0.0, 1.0) = 0.48;
uniform float glint_strength : hint_range(0.0, 2.0) = 0.55;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float fres = pow(1.0 - clamp(abs(dot(n, v)), 0.0, 1.0), 2.2);
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 wv = normalize((INV_VIEW_MATRIX * vec4(v, 0.0)).xyz);
	vec3 r = reflect(-wv, wn);
	float glint = smoothstep(0.91, 0.97, dot(r, normalize(vec3(0.42, 0.64, -0.58))));
	vec3 col = tint_color + vec3(0.55, 0.85, 1.0) * fres * 0.45;
	ALBEDO = col;
	EMISSION = col * (0.28 + fres * 0.55) + vec3(1.0, 0.96, 0.86) * glint * glint_strength;
	ALPHA = clamp(base_alpha + fres * fresnel_alpha + glint * 0.25, 0.04, 0.82);
}
