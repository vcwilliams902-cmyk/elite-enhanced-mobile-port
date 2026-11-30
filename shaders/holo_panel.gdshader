shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Floating cockpit hologram (starter_cockpit_holo.gd): the panel's 2D page, drawn additively so its dark
// background vanishes and only the light of the readouts hangs in the air. power 0..1 unfolds it from a line.

uniform sampler2D page_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float power : hint_range(0.0, 1.0) = 1.0;
uniform vec3 tint : source_color = vec3(0.55, 0.92, 1.0);
uniform float aspect = 1.6;
uniform float glow = 1.35;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float open = smoothstep(0.2, 1.0, power);
	if (abs(p.y) > max(open, 0.01) || abs(p.x) > smoothstep(0.0, 0.35, power)) {
		discard;
	}
	vec2 uv = vec2(UV.x, 0.5 + (UV.y - 0.5) / max(open, 0.02));
	vec3 page = texture(page_tex, clamp(uv, vec2(0.0), vec2(1.0))).rgb;

	vec2 e = (1.0 - abs(p)) * vec2(aspect, 1.0) * 0.5;
	float edge = min(e.x, e.y);
	float frame = smoothstep(0.010, 0.004, edge);
	float corner = smoothstep(0.018, 0.010, edge) * step(e.x, 0.10) * step(e.y, 0.10);
	float wash = 0.05 * smoothstep(0.25, 0.0, edge);
	float scan = 0.82 + 0.18 * sin(UV.y * 260.0 - TIME * 4.0);
	float flicker = 0.96 + 0.04 * sin(TIME * 37.0) * sin(TIME * 11.0);
	float sweep = 0.10 * smoothstep(0.025, 0.0, abs(fract(TIME * 0.16) * 1.3 - 0.15 - UV.y));
	float line = (1.0 - open) * 1.5;

	vec3 col = page * glow * scan * flicker;
	col += tint * (frame * 0.55 + corner * 0.9 + wash + sweep * 0.5 + line);
	ALBEDO = col * smoothstep(0.0, 0.15, power);
}
