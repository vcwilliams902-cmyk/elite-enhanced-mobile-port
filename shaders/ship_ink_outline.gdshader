shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, fog_disabled;

// Inverted-hull ink line (see ShipToon). The mesh carries normals averaged across hard edges, so the shell
// stays closed at corners. Width is in screen pixels and thins with distance so far ships are not ink blobs.

uniform vec4 ink_color : source_color = vec4(0.06, 0.06, 0.11, 1.0);
uniform float width_px = 2.8;
uniform float full_width_dist = 120.0;  // metres: nearer than this the line is full width
uniform float min_width_scale : hint_range(0.0, 1.0) = 0.45;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec3 vn = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
	vec2 dir = (PROJECTION_MATRIX * vec4(vn, 0.0)).xy;
	float len = length(dir);
	if (len > 1e-5 && clip.w > 0.0) {
		float w = width_px * clamp(full_width_dist / clip.w, min_width_scale, 1.0);
		clip.xy += (dir / len) * (w * 2.0 / VIEWPORT_SIZE) * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	ALBEDO = ink_color.rgb;
}
