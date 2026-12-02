shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

uniform vec4 bubble_color : source_color = vec4(0.3, 0.85, 0.4, 1.0);
uniform float fill_alpha : hint_range(0.0, 0.5) = 0.055;
uniform float rim_alpha : hint_range(0.0, 1.0) = 0.32;
uniform float rim_power : hint_range(1.0, 6.0) = 2.6;

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, rim_power);
	float a = clamp(fill_alpha + fresnel * rim_alpha, 0.0, 0.65);
	ALBEDO = bubble_color.rgb * mix(0.85, 1.45, fresnel);
	ALPHA = a;
}
