shader_type spatial;
render_mode unshaded, cull_back;

// Ship interior v4: PS2-style baked vertex lighting.
// tools/build_v4_lounge_blender.py bakes each room's light in Cycles into a per-corner vertex colour, stored
// divided by `light_scale` so it fits glTF's 0..1 colours. Surface = tiling texture x light x light_scale.
// Shadows never go below a cobalt floor (art direction: tinted shadows, nothing pure black).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float light_scale = 3.0;
uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform float shadow_floor : hint_range(0.0, 0.5) = 0.07;
// Set if the importer hands vertex colours over sRGB-encoded instead of linear.
uniform bool vertex_color_srgb = false;

void fragment() {
	vec3 c = COLOR.rgb;
	if (vertex_color_srgb) {
		c = pow(c, vec3(2.2));
	}
	vec3 light = max(c * light_scale, shadow_tint * shadow_floor);
	ALBEDO = texture(albedo_tex, UV).rgb * light;
}
