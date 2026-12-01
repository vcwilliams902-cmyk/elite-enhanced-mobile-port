shader_type spatial;
render_mode cull_disabled;

// StudioAvatar body shader: PSU / Persona 4 stylized anime lighting with per-material shading
// profiles (matte woven cloth, warm skin with SSS band, strand-broken hair angel-ring, subtle
// glossy leather/metal), crisp Fresnel rim, and baked vertex + detail shading.

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform bool use_vertex_color = true;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
// Painted greyscale detail per part (seams, folds, AO). 0.8 is neutral, so the map can darken
// and lighten the palette tint; recolouring keeps working.
uniform bool use_detail = false;
uniform sampler2D detail_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
const float DETAIL_NEUTRAL = 0.8;

// 0 = cloth/default, 1 = skin, 2 = hair, 3 = glossy/leather/metal/shoes
uniform int shading_mode = 0;
uniform float wrap_amount : hint_range(0.0, 1.0) = 0.42;
uniform float detail_strength : hint_range(0.0, 1.5) = 0.95;

uniform float shadow_band_threshold : hint_range(-1.0, 1.0) = 0.05;
uniform float shadow_band_softness : hint_range(0.001, 0.85) = 0.26;
uniform vec3 shadow_tint : source_color = vec3(0.40, 0.46, 0.70);
uniform float shadow_floor : hint_range(0.0, 1.0) = 0.38;
uniform float sun_strength : hint_range(0.0, 2.0) = 0.84;
uniform float sky_fill_amount : hint_range(0.0, 1.0) = 0.25;

uniform vec3 sss_tint : source_color = vec3(0.95, 0.38, 0.32);
uniform float sss_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 rim_color : source_color = vec3(0.80, 0.89, 1.0);
uniform float rim_strength : hint_range(0.0, 1.5) = 0.08;
uniform float rim_power : hint_range(1.0, 8.0) = 3.6;
uniform float spec_strength : hint_range(0.0, 1.5) = 0.0;
uniform float spec_shininess : hint_range(4.0, 128.0) = 20.0;
uniform float hair_band_shift : hint_range(-0.6, 0.6) = 0.16;

// Push the surface out along its normal (metres). Garments use a few mm so the body under them
// stays covered when joints bend far (sitting), without changing their layer order.
uniform float grow = 0.0;

varying vec3 v_local_normal;
varying vec3 v_view_up;
varying vec2 v_uv;

void vertex() {
	v_local_normal = NORMAL;
	v_view_up = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	v_uv = UV;
	VERTEX += NORMAL * grow;
}

void fragment() {
	vec3 vcol = use_vertex_color ? COLOR.rgb : vec3(1.0);
	float raw_detail = use_detail ? texture(detail_tex, UV).r / DETAIL_NEUTRAL : 1.0;
	float detail = mix(1.0, clamp(raw_detail, 0.45, 1.35), detail_strength);
	float weave = (shading_mode == 0) ? (1.0 + 0.025 * sin(UV.x * 420.0) * sin(UV.y * 420.0)) : 1.0;
	ALBEDO = albedo_color.rgb * vcol * detail * weave;
	EMISSION = emission_color.rgb * emission_energy;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float half_lambert = clamp((ndl + wrap_amount) / (1.0 + wrap_amount), 0.0, 1.0);
	float band = smoothstep(shadow_band_threshold - shadow_band_softness, shadow_band_threshold + shadow_band_softness, ndl);
	float direct_curve = mix(band, half_lambert, wrap_amount);
	float atten = (shading_mode == 1) ? mix(0.70, 1.0, ATTENUATION) : ATTENUATION;
	float direct = direct_curve * atten;
	float sky = smoothstep(-0.35, 0.70, normalize(v_local_normal).y) * 0.32;
	float lit = clamp(direct + sky * sky_fill_amount * (1.0 - direct), 0.0, 1.0);
	float sss_band = smoothstep(-0.32, 0.08, ndl) * (1.0 - smoothstep(0.08, 0.50, ndl));
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (mix(shadow_tint * shadow_floor, vec3(1.0), lit) + sss_tint * (sss_band * sss_strength * atten * 0.22)) * sun_strength;

	vec3 h = normalize(LIGHT + VIEW);
	float lit_gate = smoothstep(-0.15, 0.32, ndl) * atten;
	if (shading_mode == 2) {
		vec3 t_dir = normalize(v_view_up - NORMAL * dot(NORMAL, v_view_up) + vec3(0.0001));
		vec3 shifted_t = normalize(t_dir + NORMAL * hair_band_shift);
		float th = dot(shifted_t, h);
		float sin_th = sqrt(max(0.0, 1.0 - th * th));
		float h_spec = pow(sin_th, spec_shininess);
		float band_spec = mix(h_spec, smoothstep(0.45, 0.80, h_spec), 0.65);
		float hair_strand = use_detail ? clamp(texture(detail_tex, v_uv).r / DETAIL_NEUTRAL, 0.25, 1.25) : 1.0;
		band_spec *= smoothstep(0.35, 1.05, hair_strand);
		SPECULAR_LIGHT += LIGHT_COLOR * mix(ALBEDO, vec3(1.0), 0.45) * (band_spec * spec_strength * lit_gate);
	} else if (spec_strength > 0.001) {
		float ndh = max(0.0, dot(NORMAL, h));
		float sp = pow(ndh, spec_shininess);
		float sp_out = (shading_mode == 3) ? mix(sp, smoothstep(0.32, 0.64, sp), 0.50) : sp;
		SPECULAR_LIGHT += LIGHT_COLOR * mix(vec3(1.0), ALBEDO, 0.35) * (sp_out * spec_strength * lit_gate);
	}

	float fresnel = pow(clamp(1.0 - max(0.0, dot(NORMAL, VIEW)), 0.0, 1.0), rim_power);
	float rim_mask = smoothstep(-0.35, 0.45, ndl) * mix(0.35, 1.0, ATTENUATION);
	SPECULAR_LIGHT += LIGHT_COLOR * rim_color * (fresnel * rim_strength * rim_mask);
}
