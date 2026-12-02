shader_type spatial;
render_mode cull_disabled;

// PSU / Persona 4 anime face: composites the transparent feature layers from face_layers/ over
// warm skin colour on the planar 0.20 m face patch, with jewel-graded irises and soft wrap skin
// lighting that minimizes lumpy normal steps across the cheek/brow/nose.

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

uniform vec3 shadow_tint : source_color = vec3(0.92, 0.68, 0.66);
uniform float shadow_floor : hint_range(0.0, 1.0) = 0.54;
uniform float sun_strength : hint_range(0.0, 2.0) = 0.74;
uniform vec3 sss_tint : source_color = vec3(0.96, 0.40, 0.34);
uniform float sss_strength : hint_range(0.0, 1.0) = 0.16;
uniform vec3 rim_color : source_color = vec3(0.86, 0.92, 1.0);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.08;
uniform float rim_power : hint_range(1.0, 8.0) = 3.6;
uniform float cheek_warmth : hint_range(0.0, 0.5) = 0.07;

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
	vec3 upper_shadow = c * vec3(0.28, 0.30, 0.40);
	vec3 mid_saturated = min(c * 1.15, vec3(1.0));
	vec3 lower_crescent = mix(c, vec3(1.0, 0.98, 0.94), 0.70);
	if (t < 0.42) {
		return mix(upper_shadow, c, t / 0.42);
	}
	if (t < 0.76) {
		return mix(c, mid_saturated, (t - 0.42) / 0.34);
	}
	return mix(mid_saturated, lower_crescent, (t - 0.76) / 0.24);
}

vec3 over(vec3 dst, vec4 src) {
	return mix(dst, src.rgb, src.a);
}

void fragment() {
	vec2 uv = UV;
	vec3 col = skin_color.rgb;
	float brow_shade = smoothstep(0.30, 0.12, uv.y) * 0.10;
	float chin_shade = smoothstep(0.92, 1.06, uv.y) * 0.14;
	col = mix(col, col * shadow_tint, clamp(brow_shade + chin_shade, 0.0, 0.24));
	vec2 c_l = (uv - vec2(0.27, 0.64)) / vec2(0.11, 0.065);
	vec2 c_r = (uv - vec2(0.73, 0.64)) / vec2(0.11, 0.065);
	float blush_mask = max(
		smoothstep(1.0, 0.0, dot(c_l, c_l)),
		smoothstep(1.0, 0.0, dot(c_r, c_r))
	);
	col = mix(col, skin_color.rgb * vec3(1.04, 0.86, 0.84), blush_mask * cheek_warmth);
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
	float ndl = dot(NORMAL, LIGHT);
	float wrap = clamp((ndl + 0.78) / 1.78, 0.0, 1.0);
	float band = smoothstep(-0.38, 0.48, ndl);
	float direct_curve = mix(band, wrap, 0.72);
	float atten = mix(0.70, 1.0, ATTENUATION);
	float direct = direct_curve * atten;
	float sky = smoothstep(-0.35, 0.70, normalize(v_local_normal).y) * 0.28;
	float lit = clamp(direct + sky * 0.28 * (1.0 - direct), 0.0, 1.0);
	float sss_band = smoothstep(-0.32, 0.08, ndl) * (1.0 - smoothstep(0.08, 0.50, ndl));
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (mix(shadow_tint * shadow_floor, vec3(1.0), lit) + sss_tint * (sss_band * sss_strength * atten * 0.22)) * sun_strength;

	float fresnel = pow(clamp(1.0 - max(0.0, dot(NORMAL, VIEW)), 0.0, 1.0), rim_power);
	float rim_mask = smoothstep(-0.35, 0.45, ndl) * atten;
	SPECULAR_LIGHT += LIGHT_COLOR * rim_color * (fresnel * rim_strength * rim_mask);
}
