shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Holographic screen over the bridge: the view along the ship's nose, drawn by bridge_station.gd into a viewport.
// power 0..1 opens it from a bright line.

uniform sampler2D view_tex : filter_linear, repeat_disable;  // linear HDR, so no source_color
uniform float power : hint_range(0.0, 1.0) = 0.0;
uniform vec3 holo_color : source_color = vec3(0.28, 0.90, 1.0);
uniform float aspect = 2.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float open = smoothstep(0.15, 1.0, power);
	float line = 1.0 - open;
	if (abs(p.y) > max(open, 0.012) || abs(p.x) > smoothstep(0.0, 0.3, power)) {
		discard;
	}
	vec2 uv = vec2(UV.x, 0.5 + (UV.y - 0.5) / max(open, 0.02));
	vec3 view = texture(view_tex, clamp(uv, vec2(0.0), vec2(1.0))).rgb;

	// Distance to the edge, in screen heights, for the frame and the soft border
	vec2 e = (1.0 - abs(p)) * vec2(aspect, 1.0) * 0.5;
	float edge = min(e.x, e.y);
	float frame = smoothstep(0.012, 0.006, edge) + 0.35 * smoothstep(0.06, 0.0, edge);
	// Heavier frame at the corners
	float corner = smoothstep(0.022, 0.016, edge) * step(e.x, 0.16) * step(e.y, 0.16);
	float scan = 0.97 + 0.03 * sin(UV.y * 420.0 + TIME * 3.0);
	float sweep = 0.05 * smoothstep(0.03, 0.0, abs(fract(TIME * 0.12) * 1.4 - 0.2 - UV.y));

	vec3 col = view * mix(vec3(1.0), vec3(0.88, 0.99, 1.05), 0.6) * scan;
	col = mix(col, holo_color, clamp(frame * 0.8 + corner, 0.0, 1.0));
	col += holo_color * (sweep + line * 0.9);
	ALBEDO = col;
	ALPHA = mix(0.95, 0.80, smoothstep(0.10, 0.0, edge)) * smoothstep(0.0, 0.12, power);
}
