shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled;

// Dreamcast / PSO-style additive billboard glow halo for beacons, streetlamps, and ship thrusters.
// COLOR.rgb = halo tint, COLOR.a = intensity multiplier.
// INSTANCE_CUSTOM.x = pulse speed (0 = steady), INSTANCE_CUSTOM.y = phase offset.

varying vec4 v_color;
varying vec4 v_custom;

void vertex() {
	v_color = COLOR;
	v_custom = INSTANCE_CUSTOM;
	vec3 view_center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float sx = length(MODELVIEW_MATRIX[0].xyz);
	float sy = length(MODELVIEW_MATRIX[1].xyz);
	vec3 view_pos = view_center + vec3(VERTEX.x * sx, VERTEX.y * sy, 0.0);
	POSITION = PROJECTION_MATRIX * vec4(view_pos, 1.0);
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	float radial = smoothstep(1.0, 0.0, r);
	float halo = pow(radial, 2.2) * 0.55 + exp(-r * r * 12.0) * 0.80 * radial;
	float pulse = v_custom.x > 0.01 ? (0.45 + 0.55 * sin(TIME * v_custom.x + v_custom.y)) : 1.0;
	ALBEDO = v_color.rgb * v_color.a * pulse;
	ALPHA = clamp(halo, 0.0, 1.0);
}
