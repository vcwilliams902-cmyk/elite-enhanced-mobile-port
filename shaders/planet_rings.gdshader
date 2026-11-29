shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// Planetary rings. Built in units of the planet's radius, so the planet's shadow is a unit cylinder.
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic;
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);
uniform vec3 tint : source_color = vec3(1.0);
uniform float alpha_scale = 1.0;

varying vec3 v_p;

void vertex() {
	v_p = (MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz / length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	vec4 c = texture(tex, UV);
	float t = dot(v_p, sun_dir);
	float shadow = t < 0.0 ? 1.0 - smoothstep(0.97, 1.02, length(v_p - sun_dir * t)) : 0.0;
	ALBEDO = c.rgb * tint * mix(1.25, 0.05, shadow);
	ALPHA = c.a * alpha_scale;
}
