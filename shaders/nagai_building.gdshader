shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Hiroshi Nagai building shader (ported from Netronaut's region_building.gdshader for O'Neill cylinder).
//   - Two tones: hard-edge light() band.
//   - Roof vertices pass UV.y < -0.5; wall vertices pass UV = (metres along wall, metres up from pad).
//   - UV2.x = kind (0 house, 1 apartments, 2 shops/konbini, 3 tower, 4 roof light, 5 accent sign, 6 solid trim/pool).
//   - UV2.y = building height in metres.
//   - COLOR.rgb = sRGB palette colour, COLOR.a = building hash id (0..1).

uniform float night = 0.0;
uniform vec3 sun_dir = vec3(0.4, 0.7, 0.5);
uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform vec3 night_wall : source_color = vec3(0.10, 0.12, 0.30);
uniform vec3 day_glass : source_color = vec3(0.10, 0.24, 0.30);
uniform vec3 night_glass : source_color = vec3(0.04, 0.05, 0.12);
uniform vec3 day_sky_top : source_color = vec3(0.10, 0.32, 0.76);
uniform vec3 day_sky_horizon : source_color = vec3(0.92, 0.86, 0.78);
uniform vec3 dusk_sky_horizon : source_color = vec3(0.85, 0.60, 0.80);
uniform vec3 warm_light : source_color = vec3(1.0, 0.78, 0.38);
uniform vec3 white_light : source_color = vec3(0.95, 0.94, 0.86);
uniform vec3 blue_light : source_color = vec3(0.56, 0.82, 1.0);
uniform vec3 roof_light : source_color = vec3(1.0, 0.18, 0.12);
uniform float light_strength = 2.4;
uniform float sun_strength = 0.90;
uniform float storey_m = 3.5;
uniform float bay_m = 3.0;
uniform float house_bay_m = 4.0;
uniform float cylinder_radial_light = 0.32;
uniform vec2 snap_resolution = vec2(640.0, 480.0);
uniform float snap_strength : hint_range(0.0, 1.0) = 0.0;
// 2000s Dreamcast/PS2 photo-sourced architectural textures (Screaming Brain Studios)
uniform sampler2D tex_brick : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_wall : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_roof_tile : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_roof_flat : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_photo_tex = false;

varying flat float roof;
varying flat float v_id;
varying flat float v_kind;
varying flat float v_height;
varying vec3 v_local_pos;
varying vec3 v_local_normal;

void vertex() {
	roof = UV.y < -0.5 ? 1.0 : 0.0;
	v_id = COLOR.a;
	v_kind = UV2.x;
	v_height = UV2.y;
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

float window_hash(ivec2 window, uint building, uint salt) {
	uint h = uint(window.x) * 73856093u ^ uint(window.y) * 19349663u ^ building * 83492791u ^ salt * 2654435761u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 0xffffu) / 65535.0;
}

float band(float t, float lo, float hi, float w) {
	return smoothstep(lo - w, lo + w, t) * (1.0 - smoothstep(hi - w, hi + w, t));
}

vec3 sky_mirror(vec3 world_n, vec3 world_v) {
	vec3 r = reflect(-world_v, world_n);
	vec3 s = normalize(sun_dir);
	float glow = exp(-pow(s.y / 0.25, 2.0)) * 0.45;
	vec3 horizon = mix(day_sky_horizon, dusk_sky_horizon, glow);
	vec3 sky = mix(horizon, day_sky_top, pow(clamp(abs(r.y) * 0.5 + 0.5, 0.0, 1.0), 0.75));
	float glint = smoothstep(0.955, 0.965, dot(r, s));
	return sky + vec3(1.0, 0.92, 0.72) * glint * 0.75;
}

void fragment() {
	vec3 wall = pow(COLOR.rgb, vec3(2.2));
	float id = v_id;
	float kind = v_kind;
	float height = v_height;
	uint building = uint(round(id * 65535.0));

	if (kind > 5.5) {
		// Solid trim, parapet, pool water, foundation plinth, or awning
		vec3 trim_col = wall;
		if (has_photo_tex) {
			vec2 tuv = vec2(atan(v_local_pos.y, v_local_pos.x) * 3560.0, v_local_pos.z) * 0.14;
			vec3 pt = texture(tex_wall, tuv).rgb;
			trim_col = mix(trim_col, trim_col * (0.55 + pt * 0.90), 0.45);
		}
		ALBEDO = mix(trim_col, night_wall * (0.5 + 0.5 * trim_col), 0.78 * night);
	} else if (kind > 4.5) {
		// Neon / Nagai fascia sign band
		vec3 neon_col = mix(wall, vec3(1.0, 0.97, 0.92), 0.22);
		ALBEDO = wall;
		EMISSION = neon_col * (0.35 + 1.6 * night);
	} else if (kind > 3.5) {
		// Blinking red tower roof light
		float blink = 0.55 + 0.45 * step(0.5, fract(TIME * 0.5 + id * 7.0));
		ALBEDO = roof_light * 0.4;
		EMISSION = roof_light * (0.8 + 2.2 * night) * blink;
	} else {
		vec3 body = mix(wall, night_wall * (0.6 + 0.4 * wall), 0.8 * night);
		if (roof > 0.5) {
			vec3 rcol = body * 0.88;
			if (has_photo_tex) {
				vec2 ruv = vec2(atan(v_local_pos.y, v_local_pos.x) * 3560.0, v_local_pos.z) * 0.22;
				if (kind < 0.5) {
					// Pitched house roof: SBS clay/shingle tile grain tinted by the house's roof palette
					vec3 rt = texture(tex_roof_tile, ruv).rgb;
					float lum = dot(rt, vec3(0.299, 0.587, 0.114));
					rcol = mix(rcol * (0.55 + lum * 0.95), rt * 0.85, 0.32);
				} else {
					// Flat commercial/tower roof: gritty industrial concrete/tar gravel
					vec3 rf = texture(tex_roof_flat, ruv * 0.65).rgb;
					rcol = mix(rcol, rcol * (0.45 + rf * 1.10), 0.65);
				}
			}
			ALBEDO = rcol;
		} else {
			float bay = kind < 0.5 ? house_bay_m : bay_m;
			vec2 cell = vec2(UV.x / bay, UV.y / storey_m);
			vec2 f = fract(cell);
			vec2 w = max(fwidth(cell), vec2(1e-4));
			float shopfront = (kind > 1.5 && kind < 2.5 && cell.y < 1.0) ? 1.0 : 0.0;
			vec2 lo = kind > 2.5 ? vec2(0.08, 0.18) : vec2(0.2, 0.28);
			vec2 hi = kind > 2.5 ? vec2(0.92, 0.86) : vec2(0.8, 0.8);
			if (shopfront > 0.5) {
				lo = vec2(0.04, 0.08);
				hi = vec2(0.96, 0.86);
			}
			float glass = band(f.x, lo.x, hi.x, w.x) * band(f.y, lo.y, hi.y, w.y);
			glass *= step(0.0, UV.y) * (1.0 - step(height - 0.6, UV.y));

			float far = smoothstep(0.25, 0.6, max(w.x, w.y));
			float share = (hi.x - lo.x) * (hi.y - lo.y);
			glass = mix(glass, share, far);

			vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
			vec3 wv = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
			vec3 mir = sky_mirror(wn, wv);
			float win_v = clamp((f.y - lo.y) / max(0.01, hi.y - lo.y), 0.0, 1.0);
			float win_depth = mix(0.65, 1.15, 1.0 - win_v);
			vec3 glass_col = mix(day_glass * 0.34 * win_depth, night_glass, night);

			float parapet = step(height - 0.6, UV.y);
			float band_pick = window_hash(ivec2(0, 0), building, 7u);
			float has_band = step(0.32, band_pick);
			float top_stripe = has_band * (1.0 - step(height - 0.6, UV.y)) * step(height - 1.35, UV.y);
			float mid_stripe = has_band * step(8.0, height) * step(3.15, UV.y) * (1.0 - step(3.85, UV.y));
			float stripe = max(top_stripe, mid_stripe);
			vec3 civic_col = band_pick < 0.49 ? vec3(0.82, 0.64, 0.24) : (band_pick < 0.66 ? vec3(0.86, 0.40, 0.16) : (band_pick < 0.83 ? vec3(0.14, 0.34, 0.72) : vec3(0.74, 0.18, 0.22)));

			vec3 wall_col = mix(body, body * 1.10, parapet);
			if (has_photo_tex) {
				// 2000s PS2/Dreamcast photo-sourced masonry/concrete wall texture (Sonic Adventure Station Square feel)
				vec2 wuv = UV * (kind < 0.5 ? 0.26 : 0.14);
				vec3 ptex = (kind < 0.5 || (kind > 1.5 && kind < 2.5))
					? texture(tex_brick, wuv).rgb
					: texture(tex_wall, wuv).rgb;
				float plum = dot(ptex, vec3(0.299, 0.587, 0.114));
				wall_col = mix(wall_col * (0.58 + plum * 0.84), ptex * wall_col * 1.55, 0.52);
			}
			float panel_tone = (window_hash(ivec2(floor(cell)), building, 11u) - 0.5) * 0.08 * (1.0 - far);
			float grit = (window_hash(ivec2(floor(UV * 6.0)), building, 13u) - 0.5) * 0.045 * (1.0 - far);
			wall_col = max(vec3(0.02), wall_col + vec3(panel_tone + grit));
			wall_col = mix(wall_col, civic_col, stripe * (1.0 - 0.75 * night));

			float seam_y = 1.0 - smoothstep(0.02, 0.07 + w.y, abs(f.y - 0.04));
			float seam_x = 1.0 - smoothstep(0.02, 0.07 + w.x, abs(f.x - 0.03));
			float drip_mask = step(lo.x, f.x) * (1.0 - step(hi.x, f.x)) * (1.0 - step(lo.y, f.y)) * smoothstep(lo.y - 0.24, lo.y, f.y);
			float drip_var = 0.5 + 0.5 * window_hash(ivec2(int(floor(UV.x * 2.5)), int(floor(cell.y))), building, 17u);
			float drip = drip_mask * drip_var * (1.0 - far);
			float ao_base = mix(0.46, 1.0, smoothstep(0.0, 5.5, UV.y));
			float vert_grad = mix(0.88, 1.05, clamp(UV.y / max(height, 1.0), 0.0, 1.0));
			wall_col *= ao_base * vert_grad * mix(1.0, 0.86, (1.0 - far) * max(seam_y * 0.85, seam_x * 0.45)) * mix(1.0, 0.86, drip);

			ALBEDO = mix(wall_col, glass_col, glass);

			ivec2 window = ivec2(floor(cell));
			float pick = window_hash(window, building, 1u);
			float lit_share = kind < 0.5 ? 0.35 : (kind < 1.5 ? 0.45 : (kind < 2.5 ? 0.55 : 0.48));
			if (shopfront > 0.5) {
				lit_share = 0.9;
			}
			float lit = step(pick, lit_share);
			float tint = window_hash(window, building, 2u);
			vec3 lamp = tint < 0.78 ? warm_light : (tint < 0.92 ? white_light : blue_light);
			float near_lit = lit * glass * mix(0.75, 1.15, 1.0 - win_v);
			float far_lit = share * lit_share;
			EMISSION = mir * (1.0 - night) * glass * 0.78 + lamp * mix(near_lit, far_lit, far) * (0.34 + 0.66 * night) * light_strength;
		}
	}
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	float dir_band = smoothstep(-0.08, 0.26, nl);
	// Radial central-spine illumination: kept subtle so shadow faces preserve deep cobalt weight
	vec3 radial_axis = normalize(-vec3(v_local_pos.x, v_local_pos.y, 0.0));
	float radial_band = smoothstep(-0.15, 0.35, dot(normalize(v_local_normal), radial_axis)) * 0.35;
	float direct = dir_band * ATTENUATION;
	float lit_factor = clamp(direct + radial_band * cylinder_radial_light * (1.0 - direct) * (1.0 - night), 0.0, 1.0);
	vec3 shaded = mix(shadow_tint * 0.45, vec3(1.0), lit_factor);
	DIFFUSE_LIGHT += (LIGHT_COLOR / PI) * shaded * sun_strength;
}
