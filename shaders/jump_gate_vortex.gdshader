shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_opaque;

uniform sampler2D vortex_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(0.35, 0.88, 1.0, 1.0);
uniform float vortex_angle = 0.0;
uniform float emission_energy = 1.65;

vec2 rotate_uv(vec2 uv, float ang) {
	vec2 d = uv - vec2(0.5);
	float c = cos(ang);
	float s = sin(ang);
	return vec2(d.x * c - d.y * s, d.x * s + d.y * c) + vec2(0.5);
}

void fragment() {
	vec2 uv1 = rotate_uv(UV, vortex_angle);
	vec2 uv2 = rotate_uv(UV, -vortex_angle * 0.55);
	vec4 tex1 = texture(vortex_tex, uv1);
	vec4 tex2 = texture(vortex_tex, uv2);
	vec3 col = mix(tex1.rgb, tex2.rgb, 0.30);
	float r = length(UV - vec2(0.5)) * 2.0;
	float core_glow = smoothstep(0.95, 0.10, r) * 0.35;
	vec3 final_col = (col * tint.rgb + tint.rgb * core_glow) * emission_energy;
	ALBEDO = final_col;
	ALPHA = clamp(max(tex1.a, tex2.a) * 0.92 + core_glow, 0.25, 0.96);
}
