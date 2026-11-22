shader_type spatial;
render_mode cull_back, specular_disabled;

// Procedural hull plating for the O'Neill drum.
// The b5_oneill.glb drum has no UVs, so the plates are laid out in mesh-local space:
// the drum axis is local Y and the angle around it comes from X/Z.

uniform vec4 base_color : source_color = vec4(0.84, 0.88, 0.94, 1.0);
uniform float panel_count = 48.0;          // plates around the circumference (keep even)
uniform float panel_length = 4.0;          // plate length along the axis, in mesh units
uniform float seam_width : hint_range(0.005, 0.2) = 0.05;   // seam thickness as a fraction of a plate
uniform float seam_darkness : hint_range(0.0, 1.0) = 0.35;
uniform float tint_jitter : hint_range(0.0, 0.2) = 0.035;

varying vec3 v_local;

float plate_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	// 0..1 around the axis; computed per fragment so the wrap at +/-PI does not smear a triangle.
	float ang = atan(v_local.z, v_local.x) / TAU + 0.5;
	vec2 g = vec2(ang * panel_count, v_local.y / panel_length);
	vec2 cell = floor(g);
	vec2 d = abs(fract(g) - 0.5);   // 0 at plate centre, 0.5 on a seam
	float seam = max(smoothstep(0.5 - seam_width, 0.5, d.x), smoothstep(0.5 - seam_width, 0.5, d.y));

	float jitter = (plate_hash(vec2(mod(cell.x, panel_count), cell.y)) - 0.5) * 2.0 * tint_jitter;
	ALBEDO = base_color.rgb * (1.0 + jitter) * (1.0 - seam * seam_darkness);
	ROUGHNESS = 0.85;
	METALLIC = 0.0;
}
