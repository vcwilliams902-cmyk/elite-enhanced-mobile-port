shader_type spatial;
render_mode cull_disabled, specular_disabled;

// StudioAvatar body shader: flat colour x baked vertex shading, crisp sun band, cool blue shadow ramp.
// Same lighting as the Elite Enhanced PS2 shader so kit characters sit in either game.

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform bool use_vertex_color = true;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
// Painted greyscale detail per part (seams, folds, AO). 0.8 is neutral, so the map can darken
// and lighten the palette tint; recolouring keeps working.
uniform bool use_detail = false;
uniform sampler2D detail_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
const float DETAIL_NEUTRAL = 0.8;

uniform float shadow_band_threshold : hint_range(-1.0, 1.0) = 0.08;
uniform float shadow_band_softness : hint_range(0.001, 0.85) = 0.16;
uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform float shadow_floor : hint_range(0.0, 1.0) = 0.26;
uniform float sun_strength : hint_range(0.0, 2.0) = 0.92;
uniform float sky_fill_amount : hint_range(0.0, 1.0) = 0.25;

// Push the surface out along its normal (metres). Garments use a few mm so the body under them
// stays covered when joints bend far (sitting), without changing their layer order.
uniform float grow = 0.0;

varying vec3 v_local_normal;

void vertex() {
	v_local_normal = NORMAL;
	VERTEX += NORMAL * grow;
}

void fragment() {
	vec3 vcol = use_vertex_color ? COLOR.rgb : vec3(1.0);
	float detail = use_detail ? texture(detail_tex, UV).r / DETAIL_NEUTRAL : 1.0;
	ALBEDO = albedo_color.rgb * vcol * detail;
	EMISSION = emission_color.rgb * emission_energy;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}

void light() {
	float band = smoothstep(shadow_band_threshold - shadow_band_softness, shadow_band_threshold + shadow_band_softness, dot(NORMAL, LIGHT));
	float sky = smoothstep(-0.30, 0.65, normalize(v_local_normal).y) * 0.30;
	float direct = band * ATTENUATION;
	float lit = clamp(direct + sky * sky_fill_amount * (1.0 - direct), 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(shadow_tint * shadow_floor, vec3(1.0), lit) * sun_strength;
}
