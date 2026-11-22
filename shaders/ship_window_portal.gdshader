shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// A window in the ship's interior, looking out of the real ship. ship_windows.gd draws what is outside with a
// second camera that stands where the player would be in the hull and has the same lens, so the picture lines up
// with the screen and each pane only has to show its own piece of it.

uniform sampler2D outside_tex : filter_linear, repeat_disable;  // linear HDR, so no source_color
uniform float outside_on = 0.0;
uniform vec3 glass_tint : source_color = vec3(0.18, 0.64, 0.90);
uniform float fresnel_strength : hint_range(0.0, 1.0) = 0.34;
uniform float glint_strength : hint_range(0.0, 1.0) = 0.10;

varying vec3 v_pos;

void vertex() {
	v_pos = VERTEX;
}

void fragment() {
	vec3 outside = texture(outside_tex, SCREEN_UV).rgb * outside_on;
	float facing = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fres = pow(1.0 - facing, 2.6);
	// Two soft diagonal bands of room light on the pane, sliding slightly as the player moves
	vec3 to_eye = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float d = v_pos.y * 0.9 + (v_pos.x + v_pos.z) * 0.55 + (to_eye.x + to_eye.z) * 0.7;
	float band = smoothstep(0.80, 0.97, sin(d * 2.1)) + 0.6 * smoothstep(0.90, 0.99, sin(d * 2.1 + 0.9));
	vec3 col = outside * mix(vec3(1.0), vec3(0.90, 0.97, 1.0), 0.6);
	col = mix(col, glass_tint * 0.55, fres * fresnel_strength);
	col += vec3(0.70, 0.88, 1.0) * band * glint_strength * (0.15 + 0.85 * fres);
	ALBEDO = col;
}
