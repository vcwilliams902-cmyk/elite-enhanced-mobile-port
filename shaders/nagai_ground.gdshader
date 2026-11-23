shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Hiroshi Nagai cylinder terrain shader (ported from Netronaut's region_ground.gdshader).
// Hard 2-tone lighting, mown-lawn stripes on urban lots/yards, and crisp sand/scrub stipple on natural hills.

uniform float radius_m = 3560.0;
uniform float sun_strength = 0.88;
uniform float night = 0.0;
uniform vec3 shadow_tint : source_color = vec3(0.20, 0.30, 0.56);
uniform float cylinder_radial_light = 0.36;
uniform vec2 snap_resolution = vec2(640.0, 480.0);
uniform float snap_strength : hint_range(0.0, 1.0) = 0.0;
// Per-pixel land colour for the wild ground: height above the sea and steepness are worked out here, from
// local_pos, so the colour bands follow the real surface instead of one colour per mesh cell.
uniform float z0_m = -13200.0;
uniform float z1_m = 12200.0;
uniform float sea_m = 110.0;
// Land cover, one texel per quarter of a terrain cell (see StationCover). RGBA8:
//   r = land cover / 255: 0 bare, 1 wheat, 2 barley, 3 maize, 4 ploughed earth, 5 suburban gardens, 6 woodland
//   g = hedge bits / 255: 1 = line on the texel's left edge, 2 = line on its lower edge
//   b = field shade / 255
uniform sampler2D cover_tex : filter_nearest, repeat_disable;
// How wooded each terrain cell is, 0 to 1. Smoothed across cells, so a wood has a drawn edge and not a grid of squares.
uniform sampler2D wood_tex : filter_linear, repeat_enable, hint_default_black;
uniform bool has_cover = false;

varying vec3 local_pos;
varying vec3 local_normal;
varying float is_urban;

// Every noise here takes its position from local_pos (metres in the drum), never from the angle, so nothing steps where
// atan wraps at u = pi.
float hash3(ivec3 c) {
	uvec3 u = uvec3(c + ivec3(1 << 20));
	uint h = (u.x * 73856093u) ^ (u.y * 19349663u) ^ (u.z * 83492791u);
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 0xffffu) / 65535.0;
}

float value_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 w = f * f * (3.0 - 2.0 * f);
	float x00 = mix(hash3(ivec3(i)), hash3(ivec3(i) + ivec3(1, 0, 0)), w.x);
	float x10 = mix(hash3(ivec3(i) + ivec3(0, 1, 0)), hash3(ivec3(i) + ivec3(1, 1, 0)), w.x);
	float x01 = mix(hash3(ivec3(i) + ivec3(0, 0, 1)), hash3(ivec3(i) + ivec3(1, 0, 1)), w.x);
	float x11 = mix(hash3(ivec3(i) + ivec3(0, 1, 1)), hash3(ivec3(i) + ivec3(1, 1, 1)), w.x);
	return mix(mix(x00, x10, w.y), mix(x01, x11, w.y), w.z);
}

// Nagai palette, sRGB values; converted to linear for the shading.
vec3 lin(vec3 c) {
	return pow(c, vec3(2.2));
}

vec3 wild_colour(float h, float slope, vec3 P) {
	// Edges wander by a few metres, so the bands look painted rather than contoured
	float wob = (value_noise3(P / 55.0) - 0.5) * 14.0;
	float hh = h + wob;
	vec3 band;
	if (hh < sea_m - 12.0) {
		band = lin(vec3(0.08, 0.34, 0.48));
	} else if (hh < sea_m + 10.0) {
		band = lin(vec3(0.92, 0.85, 0.68));
	} else if (hh < sea_m + 75.0) {
		band = lin(vec3(0.28, 0.55, 0.30));
	} else if (hh < sea_m + 165.0) {
		band = lin(vec3(0.48, 0.54, 0.34));
	} else {
		band = lin(vec3(0.62, 0.54, 0.44));
	}
	// Rock comes in over a range of slopes, not one cut. The mesh normal is flat per triangle, so the noise hides the
	// triangle edges.
	float rock_t = smoothstep(18.0, 24.0, slope + (value_noise3(P / 40.0 + 7.0) - 0.5) * 6.0);
	return mix(band, lin(vec3(0.62, 0.54, 0.44)), rock_t);
}

vec3 crop_colour(int code, float shade, vec3 P) {
	// Rows run round the ring, at fixed steps along the axis, so they line up with the ring grid
	float row = step(0.5, fract(P.z / 6.5));
	float dab = value_noise3(P / 3.0);
	vec3 c;
	if (code == 6) {
		// Crowns of two sizes, light on top and dark between
		float crown = value_noise3(P / 11.0);
		c = lin(vec3(0.12, 0.38, 0.20)) * (0.70 + 0.42 * crown + 0.24 * dab);
	} else if (code == 5) {
		// Suburban gardens: mown lawn with a little dry grass
		c = lin(vec3(0.36, 0.50, 0.26)) * (0.85 + 0.3 * dab);
	} else {
		c = lin(vec3(0.87, 0.75, 0.38));
		if (code == 2) c = lin(vec3(0.66, 0.72, 0.34));
		if (code == 3) c = lin(vec3(0.26, 0.52, 0.20));
		if (code == 4) c = lin(vec3(0.48, 0.36, 0.24));
		c *= mix(0.90, 1.06, row) * (0.94 + 0.12 * dab);
	}
	return c * (0.9 + 0.2 * shade);
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	is_urban = 1.0 - COLOR.a;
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
	vec3 P = local_pos;
	vec3 col = COLOR.rgb;
	float angle = atan(local_pos.y, local_pos.x);
	if (is_urban < 0.5) {
		float h = radius_m - length(local_pos.xy);
		vec3 outward = normalize(vec3(local_pos.xy, 0.0));
		float slope = degrees(acos(clamp(abs(dot(normalize(local_normal), outward)), 0.0, 1.0)));
		col = wild_colour(h, slope, P);
		if (has_cover) {
			ivec2 sz = textureSize(cover_tex, 0);
			float u01 = fract(angle / 6.283185307 + 1.0);
			float t = clamp((local_pos.z - z0_m) / (z1_m - z0_m), 0.0, 0.99999);
			float tx = u01 * float(sz.x);
			float ty = t * float(sz.y);
			ivec2 texel = ivec2(clamp(int(tx), 0, sz.x - 1), clamp(int(ty), 0, sz.y - 1));
			vec4 cv = texelFetch(cover_tex, texel, 0);
			int code = int(cv.r * 255.0 + 0.5);
			int hedge = int(cv.g * 255.0 + 0.5);
			float shade = cv.b * 255.0;
			if (code == 0 || code == 6) {
				// The texture repeats round the ring, so it joins at u = 0. Keep its two ends along the axis apart.
				float half_row = 0.5 / float(textureSize(wood_tex, 0).y);
				float wood = textureLod(wood_tex, vec2(u01, clamp(t, half_row, 1.0 - half_row)), 0.0).r;
				if (wood > 0.22 && wood < 0.80) {
					wood += (value_noise3(P / 34.0) - 0.5) * 0.46 + (value_noise3(P / 9.0) - 0.5) * 0.16;
				}
				code = wood > 0.5 ? 6 : 0;
			}
			if (code != 0 && h >= sea_m - 4.0) {
				col = crop_colour(code, shade / 255.0, P);
			}
			// Hedges: thin lines on the field edges, a little wider in the texel's own frame than a metre would be
			float fx = fract(tx);
			float fy = fract(ty);
			bool on_left = (hedge & 1) != 0 && fx < 0.16;
			bool on_lower = (hedge & 2) != 0 && fy < 0.10;
			if ((on_left || on_lower) && h >= sea_m - 4.0) {
				vec3 hedge_col = lin(vec3(0.20, 0.34, 0.14)) * (0.85 + 0.3 * value_noise3(P / 2.0));
				col = mix(col, hedge_col, 0.85);
			}
		}
	}

	vec3 view_pos = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 world_pos = (MODEL_MATRIX * vec4(local_pos, 1.0)).xyz;
	float cam_dist = distance(world_pos, view_pos);
	float near_fade = 1.0 - smoothstep(220.0, 520.0, cam_dist);

	if (near_fade > 0.01) {
		if (is_urban > 0.5) {
			// Town lawns & yards: crisp Nagai mown-lawn stripes + fine grass dabs. The stripe count is a whole number
			// round the ring, so the pattern closes without a seam.
			float ring_stripes = floor(0.22 * radius_m * 6.283185307 + 0.5);
			float stripe = step(0.5, fract(angle * ring_stripes / 6.283185307 + local_pos.z * 0.055));
			float dab = hash3(ivec3(floor(P * 1.8)));
			vec3 lawn_mod = mix(col * 0.93, col * 1.07, stripe);
			if (dab < 0.20) {
				lawn_mod *= 0.90;
			} else if (dab > 0.86) {
				lawn_mod *= 1.08;
			}
			col = mix(col, lawn_mod, near_fade * 0.85);
		} else {
			// Natural coast, foothills & mountains: fine sand/scrub/rock stipple.
			float fine = hash3(ivec3(floor(P * 1.6)));
			float coarse = hash3(ivec3(floor(P * 0.45)));
			vec3 nat_mod = col;
			if (fine < 0.22) {
				nat_mod *= 0.88;
			} else if (fine > 0.80) {
				nat_mod *= 1.10;
			}
			if (coarse < 0.16) {
				nat_mod *= 0.86;
			}
			col = mix(col, nat_mod, near_fade * 0.80);
		}
	}

	// Far stipple across natural hills for painter's-dab texture from high altitude.
	float stipple_fade = smoothstep(450.0, 1100.0, cam_dist);
	if (is_urban < 0.5 && stipple_fade > 0.01) {
		float h = hash3(ivec3(floor(P / 6.0)));
		vec3 dab = h < 0.24 ? col * 0.78 : (h > 0.82 ? col * 1.14 : col);
		col = mix(col, dab, stipple_fade * 0.75);
	}

	vec3 night_tint = vec3(0.05, 0.08, 0.20);
	ALBEDO = mix(col, col * 0.25 + night_tint * 0.5, night * 0.8);
	ROUGHNESS = 1.0;
}

// Hard 2-tone Nagai light band + subtle radial spine fill + cobalt shadow tint.
void light() {
	float nl = dot(NORMAL, LIGHT);
	float dir_band = smoothstep(-0.10, 0.30, nl);
	vec3 radial_axis = normalize(-vec3(local_pos.x, local_pos.y, 0.0));
	float radial_band = smoothstep(-0.10, 0.25, dot(normalize(local_normal), radial_axis)) * 0.35;
	float direct = dir_band * ATTENUATION;
	float lit_factor = clamp(direct + radial_band * cylinder_radial_light * (1.0 - direct) * (1.0 - night), 0.0, 1.0);
	vec3 shaded = mix(shadow_tint * 0.50, vec3(1.0), lit_factor);
	DIFFUSE_LIGHT += (LIGHT_COLOR / PI) * shaded * sun_strength;
}
