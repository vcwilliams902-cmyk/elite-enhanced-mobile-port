shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled;

// The point of light a far planet shows when its disc is smaller than a pixel. Sized by the node's scale.
uniform vec3 tint : source_color = vec3(1.0);
uniform float strength = 1.0;

void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float s = length(MODELVIEW_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * vec4(c + vec3(VERTEX.xy * s, 0.0), 1.0);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float core = exp(-r * r * 14.0) * 1.4;
	ALBEDO = tint * strength;
	ALPHA = clamp(core * (1.0 - smoothstep(0.7, 1.0, r)), 0.0, 1.0);
}
