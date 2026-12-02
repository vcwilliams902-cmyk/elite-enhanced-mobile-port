shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

// Starport plaza sky (starport_plaza_hub.gd): an inside-out gradient dome, warm haze at the horizon to deep blue
// overhead, replacing the flat sky void behind the concourse.

uniform vec3 horizon_col : source_color = vec3(0.56, 0.40, 0.28);
uniform vec3 zenith_col : source_color = vec3(0.03, 0.06, 0.15);

varying vec3 v_dir;

void vertex() {
	v_dir = normalize(VERTEX);
}

void fragment() {
	float h = clamp(v_dir.y, 0.0, 1.0);
	ALBEDO = mix(horizon_col, zenith_col, smoothstep(0.0, 0.55, h));
}
