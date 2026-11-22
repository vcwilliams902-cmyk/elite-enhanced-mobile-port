shader_type spatial;
render_mode cull_disabled, unshaded;

// Hiroshi Nagai road paint lines (white edges, yellow medians) that turn neon at night.
// COLOR.a = 1.0 for edge lines, 0.5 for yellow centre medians; COLOR.rgb = night neon colour.

uniform float night = 0.0;
uniform vec3 day_edge : source_color = vec3(0.95, 0.95, 0.92);
uniform vec3 day_centre : source_color = vec3(0.98, 0.80, 0.22);

void vertex() {
	vec3 view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float dist = length(view_pos);
	if (view_pos.z < -0.10) {
		view_pos.z = min(view_pos.z + 0.03 + dist * 0.0012, -0.05);
	}
	POSITION = PROJECTION_MATRIX * vec4(view_pos, 1.0);
}

void fragment() {
	vec3 paint = COLOR.a > 0.75 ? day_edge : day_centre;
	vec3 col = mix(paint, COLOR.rgb, night);
	ALBEDO = col;
	EMISSION = COLOR.rgb * night * 1.4;
}
