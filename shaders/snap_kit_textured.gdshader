shader_type spatial;

uniform sampler2D palette_tex : source_color, filter_nearest_mipmap;
uniform sampler2D grain_tex : source_color, filter_nearest_mipmap;
uniform float grain_scale = 0.72;
uniform float grain_strength = 0.34;
uniform float roughness_val = 0.62;
uniform float metallic_val = 0.14;
uniform vec3 tint = vec3(1.0, 1.0, 1.0);

varying vec3 loc_pos;
varying vec3 loc_nrm;

void vertex() {
	loc_pos = VERTEX;
	loc_nrm = NORMAL;
}

void fragment() {
	vec3 base_col = texture(palette_tex, UV).rgb * tint;
	vec3 w = pow(abs(normalize(loc_nrm)), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);

	vec3 gx = texture(grain_tex, loc_pos.zy * grain_scale).rgb;
	vec3 gy = texture(grain_tex, loc_pos.xz * grain_scale).rgb;
	vec3 gz = texture(grain_tex, loc_pos.xy * grain_scale).rgb;
	vec3 grain = gx * w.x + gy * w.y + gz * w.z;

	float luma = dot(grain, vec3(0.299, 0.587, 0.114));
	ALBEDO = base_col * mix(1.0, clamp(luma * 1.35 + 0.18, 0.55, 1.22), grain_strength);
	ROUGHNESS = roughness_val;
	METALLIC = metallic_val;
}
