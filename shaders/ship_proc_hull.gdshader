shader_type spatial;
render_mode cull_back, specular_disabled;

// Procedural armor-plating + anime space cel-lighting for .ship hulls.
// Plates are projected in mesh-local space so lofted hulls, wings, and cones
// get crisp panel seams without UV unwrapping or stretching.

uniform float panel_scale : hint_range(0.2, 4.0) = 0.62;
uniform float seam_width : hint_range(0.005, 0.15) = 0.036;
uniform float seam_darkness : hint_range(0.0, 1.0) = 0.44;
uniform float tint_jitter : hint_range(0.0, 0.2) = 0.055;

uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform float shadow_floor : hint_range(0.0, 1.0) = 0.30;
uniform float sun_strength : hint_range(0.0, 2.0) = 0.82;
uniform float terminator : hint_range(-1.0, 1.0) = 0.02;
uniform float halftone_at : hint_range(-1.0, 1.0) = 0.48;
uniform float halftone_level : hint_range(0.0, 1.0) = 0.78;
uniform float band_softness : hint_range(0.001, 0.3) = 0.14;  // was 0.025 (hard anime bands); soft satin now

uniform float spec_size : hint_range(0.5, 1.0) = 0.965;
uniform float spec_strength : hint_range(0.0, 2.0) = 0.50;
uniform float metallic = 0.22;
uniform float rim_width : hint_range(0.0, 1.0) = 0.72;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.32;

varying vec3 v_local;
varying vec3 v_local_norm;
varying vec4 v_color;

float plate_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	v_local = VERTEX;
	v_local_norm = NORMAL;
	v_color = COLOR;
}

// One projection's plate pattern: x = colour multiplier, y = seam mask, z = sub-panel seam mask.
vec3 plate_pattern(vec2 uv_p, float face_id) {
	vec2 g = uv_p * vec2(panel_scale, panel_scale * 0.75);
	vec2 cell = floor(g);
	vec2 d = abs(fract(g) - 0.5);
	float seam = max(smoothstep(0.5 - seam_width, 0.5, d.x), smoothstep(0.5 - seam_width, 0.5, d.y));

	vec2 g2 = uv_p * vec2(panel_scale * 2.5, panel_scale * 2.0);
	vec2 cell2 = floor(g2);
	vec2 d2 = abs(fract(g2) - 0.5);
	float sub_seam = max(smoothstep(0.47, 0.5, d2.x), smoothstep(0.47, 0.5, d2.y));

	float h1 = plate_hash(cell + vec2(face_id, face_id * 0.37));
	float h2 = plate_hash(cell2 + vec2(face_id * 1.7, 9.0));
	float jitter = (h1 - 0.5) * 2.0 * tint_jitter;
	float sub_jit = (h2 - 0.5) * 0.04;
	float dark_plate = step(0.89, plate_hash(cell + vec2(19.0, 7.0))) * 0.13;
	return vec3(1.0 + jitter + sub_jit - dark_plate, seam, sub_seam);
}

void fragment() {
	// Smooth triplanar blend between the three plate projections (was a hard switch at 45 deg, which popped).
	vec3 an = abs(normalize(v_local_norm));
	vec3 w = pow(an, vec3(6.0));
	w /= max(w.x + w.y + w.z, 0.0001);

	vec3 py = plate_pattern(v_local.xz, 13.0);
	vec3 px = plate_pattern(v_local.zy, 37.0);
	vec3 pz = plate_pattern(v_local.xy, 71.0);
	float mod_ = py.x * w.y + px.x * w.x + pz.x * w.z;
	float seam = py.y * w.y + px.y * w.x + pz.y * w.z;
	float sub_seam = py.z * w.y + px.z * w.x + pz.z * w.z;

	vec3 col = v_color.rgb * mod_;
	col *= (1.0 - seam * seam_darkness) * (1.0 - sub_seam * 0.14);

	ALBEDO = col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}

void light() {
	float ndotl = dot(NORMAL, LIGHT);
	float lit = smoothstep(terminator - band_softness, terminator + band_softness, ndotl) * ATTENUATION;
	float top = smoothstep(halftone_at - band_softness, halftone_at + band_softness, ndotl) * ATTENUATION;
	float level = mix(lit * halftone_level, 1.0, top);
	vec3 shaded = mix(shadow_tint * shadow_floor, vec3(1.0), level);
	vec3 lc = LIGHT_COLOR / PI;
	DIFFUSE_LIGHT += lc * shaded * sun_strength;

	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = smoothstep(rim_width - band_softness, rim_width + band_softness, fres) * lit;
	DIFFUSE_LIGHT += lc * rim * rim_strength;

	vec3 h = normalize(LIGHT + VIEW);
	float spec = smoothstep(spec_size - 0.004, spec_size + 0.004, dot(NORMAL, h)) * lit;
	SPECULAR_LIGHT += LIGHT_COLOR * spec * spec_strength * (0.35 + metallic);
}
