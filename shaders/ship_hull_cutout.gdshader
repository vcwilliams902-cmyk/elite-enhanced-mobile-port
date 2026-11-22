shader_type spatial;
render_mode cull_back, specular_disabled;

// Single-sided Dreamcast/Nagai hull shader with local-space cutouts for HeroShip's
// Floor 2 rear airlock doorway and Floor 3/4 panoramic viewport openings.

uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform bool use_vertex_color = false;
uniform bool alpha_over_albedo = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_texture = false;
uniform vec2 uv_scale = vec2(1.0, 1.0);

uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
uniform float emission_from_tex : hint_range(0.0, 1.0) = 0.0;

uniform vec2 snap_resolution = vec2(640.0, 480.0);
uniform float snap_strength : hint_range(0.0, 1.0) = 0.0;

uniform float shadow_band_threshold : hint_range(-1.0, 1.0) = 0.08;
uniform float shadow_band_softness : hint_range(0.001, 0.85) = 0.16;
uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform float sun_strength : hint_range(0.0, 2.0) = 0.92;
uniform float cylinder_radial_light : hint_range(0.0, 1.0) = 0.25;
uniform float glass_reflectivity : hint_range(0.0, 1.0) = 0.0;
uniform bool enable_cutouts = true;
uniform bool cut_bridge_spine = false;

varying vec3 v_local_pos;
varying vec3 v_local_normal;

void vertex() {
	v_local_pos = VERTEX;
	v_local_normal = NORMAL;
	vec4 clip_pos = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (snap_strength > 0.001 && abs(clip_pos.w) > 0.0001) {
		vec2 grid = snap_resolution * 0.5;
		vec2 ndc = clip_pos.xy / clip_pos.w;
		vec2 snapped_ndc = floor(ndc * grid + 0.5) / grid;
		clip_pos.xy = mix(ndc, snapped_ndc, snap_strength) * clip_pos.w;
	}
	POSITION = clip_pos;
}

void fragment() {
	if (enable_cutouts) {
		// 1. Floor 2 Rear Airlock Doorway (mates cleanly with 3.4m boarding gangway)
		bool airlock_hole = v_local_pos.z > 3.8 && abs(v_local_pos.x) < 1.65 && v_local_pos.y > 3.55 && v_local_pos.y < 6.45;
		// 2. Floor 3 Living Space Panoramic Side Windows (Port & Starboard)
		bool living_win = abs(v_local_pos.x) > 3.4 && v_local_pos.y > 8.10 && v_local_pos.y < 9.75 && v_local_pos.z > -2.5 && v_local_pos.z < 1.1;
		// 3. Floor 4 Crew Quarters Side Viewports (Port & Starboard)
		bool quarters_win = abs(v_local_pos.x) > 2.7 && v_local_pos.y > 11.70 && v_local_pos.y < 12.90 && v_local_pos.z > -2.0 && v_local_pos.z < 0.7;
		// 4. Floor 5 Bridge Panoramic Canopy Opening (lets players see in & out through HeroShip_Bridge_Canopy)
		bool bridge_win = v_local_pos.z < -2.1 && abs(v_local_pos.x) < 2.25 && v_local_pos.y > 14.75 && v_local_pos.y < 18.0;
		// 5. Cut out the section of HeroShip_Dorsal_Spine that passes through Floor 5 Bridge glass
		bool spine_hole = cut_bridge_spine && v_local_pos.y > 14.2 && v_local_pos.y < 18.6 && v_local_pos.z < -1.2;
		if (airlock_hole || living_win || quarters_win || bridge_win || spine_hole) {
			discard;
		}
	}

	vec4 tex = use_texture ? texture(albedo_tex, UV * uv_scale) : vec4(1.0);
	vec3 vcol = use_vertex_color ? COLOR.rgb : vec3(1.0);
	vec3 base_col = alpha_over_albedo
		? mix(albedo_color.rgb, tex.rgb, tex.a) * vcol
		: albedo_color.rgb * vcol * tex.rgb;
	ALBEDO = base_col;
	vec3 tex_em = mix(vec3(1.0), tex.rgb, emission_from_tex);
	vec3 em = emission_color.rgb * tex_em * emission_energy;
	if (glass_reflectivity > 0.01) {
		vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec3 wv = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
		vec3 r = reflect(-wv, wn);
		float sky_t = clamp(abs(r.y) * 0.75 + 0.25, 0.0, 1.0);
		vec3 horizon_col = vec3(0.95, 0.88, 0.78);
		vec3 zenith_col = vec3(0.10, 0.34, 0.78);
		vec3 sky_col = mix(horizon_col, zenith_col, sky_t);
		float cloud_streak = smoothstep(0.42, 0.78, sin(r.x * 5.0 + r.z * 3.0 + TIME * 0.14) * 0.5 + 0.5);
		sky_col = mix(sky_col, vec3(0.98, 0.99, 1.0), cloud_streak * 0.26 * (1.0 - sky_t));
		float glint = smoothstep(0.92, 0.97, dot(r, normalize(vec3(0.40, 0.65, -0.55))));
		sky_col += vec3(1.0, 0.94, 0.80) * glint * 0.65;
		float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
		em += sky_col * mix(0.24, 0.82, fres) * glass_reflectivity;
	}
	EMISSION = em;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}

void light() {
	float ndotl = dot(NORMAL, LIGHT);
	float dir_band = smoothstep(
		shadow_band_threshold - shadow_band_softness,
		shadow_band_threshold + shadow_band_softness,
		ndotl
	);
	float sky_fill = smoothstep(-0.30, 0.65, normalize(v_local_normal).y) * 0.30;
	float direct = dir_band * ATTENUATION;
	float lit_factor = clamp(direct + sky_fill * cylinder_radial_light * (1.0 - direct), 0.0, 1.0);
	vec3 lit = LIGHT_COLOR / PI;
	vec3 shaded = mix(shadow_tint * 0.48, vec3(1.0), lit_factor);
	DIFFUSE_LIGHT += lit * shaded * sun_strength;
}
