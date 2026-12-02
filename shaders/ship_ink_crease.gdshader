shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, fog_disabled, shadows_disabled;

// Ink lines along a ship's hard edges (see ShipToon). Each edge is a ribbon of four corners: VERTEX is this end,
// CUSTOM0.xyz the other end and CUSTOM0.w which side (+1 / -1). The ribbon is widened in screen pixels and pulled
// a little towards the camera so it sits on top of the hull it traces.

uniform vec4 ink_color : source_color = vec4(0.07, 0.07, 0.14, 1.0);
uniform float width_px = 1.6;
uniform float full_width_dist = 90.0;
uniform float min_width_scale : hint_range(0.0, 1.0) = 0.55;
uniform float fade_start = 260.0;  // metres: crease lines fade out past this, the outline is enough
uniform float fade_end = 420.0;
uniform float pull = 0.004;        // share of the view distance the line is moved towards the camera

varying float v_fade;

void vertex() {
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 vo = MODELVIEW_MATRIX * vec4(CUSTOM0.xyz, 1.0);
	vp.xyz *= (1.0 - pull);
	vo.xyz *= (1.0 - pull);
	vec4 cp = PROJECTION_MATRIX * vp;
	vec4 co = PROJECTION_MATRIX * vo;
	float dist = -vp.z;
	v_fade = 1.0 - smoothstep(fade_start, fade_end, dist);
	if (cp.w > 0.0 && co.w > 0.0) {
		vec2 sp = cp.xy / cp.w * VIEWPORT_SIZE;
		vec2 so = co.xy / co.w * VIEWPORT_SIZE;
		vec2 d = so - sp;
		if (length(d) > 1e-4) {
			vec2 perp = normalize(vec2(-d.y, d.x));
			float w = width_px * clamp(full_width_dist / max(dist, 0.01), min_width_scale, 1.0) * v_fade;
			cp.xy += perp * CUSTOM0.w * w / VIEWPORT_SIZE * cp.w;
		}
	}
	POSITION = cp;
}

void fragment() {
	if (v_fade < 0.02) {
		discard;
	}
	ALBEDO = ink_color.rgb;
}
