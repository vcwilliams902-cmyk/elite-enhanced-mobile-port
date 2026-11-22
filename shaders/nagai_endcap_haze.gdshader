shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never;

// Stylized Hiroshi Nagai atmospheric horizon haze for O'Neill cylinder endcaps.
// Replaces the flat grey bulkhead wall with a sunlit cobalt-to-coral sky glow.

uniform vec3 sky_horizon : source_color = vec3(0.64, 0.80, 0.96);
uniform vec3 sky_zenith : source_color = vec3(0.20, 0.50, 0.92);
uniform vec3 warm_band : source_color = vec3(0.96, 0.82, 0.80);
uniform float radius_m = 3560.0;
uniform float inner_hole_norm : hint_range(0.0, 0.9) = 0.0;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float r = length(local_pos.xy) / max(1.0, radius_m);
	if (r < inner_hole_norm) {
		discard;
	}
	float t_rad = clamp((r - inner_hole_norm) / max(0.01, 1.0 - inner_hole_norm), 0.0, 1.0);
	vec3 col = mix(sky_zenith, sky_horizon, smoothstep(0.0, 0.78, t_rad));
	col = mix(col, warm_band, smoothstep(0.68, 1.0, t_rad) * 0.24);
	ALBEDO = col;
	float hole_alpha = smoothstep(inner_hole_norm, inner_hole_norm + 0.06, r) * 0.92;
	ALPHA = mix(hole_alpha, 1.0, step(inner_hole_norm, 0.001));
}
