shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Mii-style face: composites the transparent feature layers from face_layers/ over the skin colour
// on the planar 0.20 m face patch. Mirrors gen_face_layers.compose() exactly.

uniform vec4 skin_color : source_color = vec4(0.949, 0.812, 0.710, 1.0);
uniform vec4 eye_color : source_color = vec4(0.204, 0.439, 0.816, 1.0);
uniform vec4 brow_color : source_color = vec4(0.16, 0.11, 0.09, 1.0);
uniform bool use_vertex_color = true;

uniform sampler2D eye_base : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D eye_iris : hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D eye_top : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D brows : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D nose : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D mouth : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D detail_0 : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D detail_1 : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D detail_2 : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D detail_3 : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform vec4 detail_tint_0 : source_color = vec4(1.0);
uniform vec4 detail_tint_1 : source_color = vec4(1.0);
uniform vec4 detail_tint_2 : source_color = vec4(1.0);
uniform vec4 detail_tint_3 : source_color = vec4(1.0);

// micro-offsets in face pixels (256 px = the whole patch)
uniform float eye_spacing = 0.0;  // + moves both eyes outward
uniform float eye_offset_y = 0.0;  // + moves eyes and brows down
uniform float mouth_offset_y = 0.0;

uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform float shadow_floor : hint_range(0.0, 1.0) = 0.26;
uniform float sun_strength : hint_range(0.0, 2.0) = 0.92;

varying vec3 v_local_normal;

void vertex() {
	v_local_normal = NORMAL;
}

vec4 eyes_sample(sampler2D t, vec2 uv) {
	bool left = uv.x < 0.5;
	vec2 s = uv + vec2(left ? eye_spacing : -eye_spacing, -eye_offset_y) / 256.0;
	if ((left && s.x > 0.5) || (!left && s.x < 0.5)) {
		return vec4(0.0);
	}
	return texture(t, s);
}

vec3 iris_ramp(vec3 c, float t) {
	vec3 dark = c * 0.45;
	vec3 bright = c + (vec3(1.0) - c) * 0.55;
	return t < 0.5 ? mix(dark, c, t * 2.0) : mix(c, bright, t * 2.0 - 1.0);
}

vec3 over(vec3 dst, vec4 src) {
	return mix(dst, src.rgb, src.a);
}

void fragment() {
	vec2 uv = UV;
	vec3 col = skin_color.rgb;
	col = over(col, eyes_sample(eye_base, uv));
	vec4 ir = eyes_sample(eye_iris, uv);
	col = mix(col, iris_ramp(eye_color.rgb, ir.r), ir.a);
	col = over(col, eyes_sample(eye_top, uv));
	vec4 b = eyes_sample(brows, uv);
	col = mix(col, b.rgb * brow_color.rgb, b.a);
	col = over(col, texture(nose, uv));
	col = over(col, texture(mouth, uv + vec2(0.0, -mouth_offset_y / 256.0)));
	vec4 d;
	d = texture(detail_0, uv); col = mix(col, d.rgb * detail_tint_0.rgb, d.a * detail_tint_0.a);
	d = texture(detail_1, uv); col = mix(col, d.rgb * detail_tint_1.rgb, d.a * detail_tint_1.a);
	d = texture(detail_2, uv); col = mix(col, d.rgb * detail_tint_2.rgb, d.a * detail_tint_2.a);
	d = texture(detail_3, uv); col = mix(col, d.rgb * detail_tint_3.rgb, d.a * detail_tint_3.a);
	ALBEDO = col * (use_vertex_color ? COLOR.rgb : vec3(1.0));
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}

void light() {
	float band = smoothstep(-0.08, 0.24, dot(NORMAL, LIGHT));
	float sky = smoothstep(-0.30, 0.65, normalize(v_local_normal).y) * 0.30;
	float direct = band * ATTENUATION;
	float lit = clamp(direct + sky * 0.25 * (1.0 - direct), 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(shadow_tint * shadow_floor, vec3(1.0), lit) * sun_strength;
}
