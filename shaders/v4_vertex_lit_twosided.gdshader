shader_type spatial;
render_mode unshaded, cull_disabled;

// Two-sided variant of v4_vertex_lit for StarterShip_Interior_Lit so inward-facing cabin shells
// never disappear due to face winding.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float light_scale = 3.0;
uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform float shadow_floor : hint_range(0.0, 0.5) = 0.07;
uniform bool vertex_color_srgb = false;

void fragment() {
	vec3 c = COLOR.rgb;
	if (vertex_color_srgb) {
		c = pow(c, vec3(2.2));
	}
	vec3 light = max(c * light_scale, shadow_tint * shadow_floor);
	ALBEDO = texture(albedo_tex, UV).rgb * light;
}
