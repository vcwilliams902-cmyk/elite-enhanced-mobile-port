shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled;

// Grounded 6th-gen PS2 contact / drop shadow disc tinted deep cobalt-charcoal.
// COLOR.a controls per-instance opacity; base_opacity scales standalone discs.

uniform float base_opacity : hint_range(0.0, 1.0) = 1.0;

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	vec3 view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (view_pos.z < -0.10) {
		view_pos.z = min(view_pos.z + 0.04, -0.05);
	}
	POSITION = PROJECTION_MATRIX * vec4(view_pos, 1.0);
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	if (r > 1.0) {
		discard;
	}
	float core = smoothstep(1.0, 0.30, r);
	ALBEDO = vec3(0.02, 0.04, 0.12);
	ALPHA = core * v_alpha * base_opacity;
}
