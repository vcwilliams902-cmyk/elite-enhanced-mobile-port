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
// Land cover, one texel per quarter of a terrain cell (see StationCover): R = code / 255.
// 0 bare land, 1 wheat, 2 barley, 3 maize, 4 ploughed earth, 6 woodland.
uniform sampler2D cover_tex : filter_nearest, repeat_disable;
uniform bool has_cover = false;

varying vec3 local_pos;
varying vec3 local_normal;
varying float is_urban;

float ground_hash(ivec2 c) {
	uvec2 u = uvec2(c + ivec2(1 << 20));
	uint h = (u.x * 73856093u) ^ (u.y * 19349663u);
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 0xffffu) / 65535.0;
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 w = f * f * (3.0 - 2.0 * f);
	float a = ground_hash(ivec2(i));
	float b = ground_hash(ivec2(i + vec2(1.0, 0.0)));
	float c = ground_hash(ivec2(i + vec2(0.0, 1.0)));
	float d = ground_hash(ivec2(i + vec2(1.0, 1.0)));
	return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

// Nagai palette, sRGB values; converted to linear for the shading.
vec3 lin(vec3 c) {
	return pow(c, vec3(2.2));
}

vec3 wild_colour(float h, float slope, vec2 surf_m) {
	// Edges wander by a few metres, so the bands look painted rather than contoured
	float wob = (value_noise(surf_m / 55.0) - 0.5) * 14.0;
	float hh = h + wob;
	if (slope + (value_noise(surf_m / 40.0 + 7.0) - 0.5) * 4.0 > 20.0) {
		return lin(vec3(0.62, 0.54, 0.44));  // steep ground is rock
	}
	if (hh < sea_m - 12.0) return lin(vec3(0.08, 0.34, 0.48));
	if (hh < sea_m + 10.0) return lin(vec3(0.92, 0.85, 0.68));
	if (hh < sea_m + 75.0) return lin(vec3(0.28, 0.55, 0.30));
	if (hh < sea_m + 165.0) return lin(vec3(0.48, 0.54, 0.34));
	return lin(vec3(0.62, 0.54, 0.44));
}

vec3 crop_colour(int code, vec2 surf_m) {
	// Rows run round the ring, at fixed steps along the axis, so they line up with the ring grid
	float row = step(0.5, fract(surf_m.y / 6.5));
	float dab = value_noise(surf_m / 3.0);
	if (code == 6) {
		return lin(vec3(0.12, 0.38, 0.20)) * (0.88 + 0.24 * dab);
	}
	vec3 c = lin(vec3(0.87, 0.75, 0.38));
	if (code == 2) c = lin(vec3(0.66, 0.72, 0.34));
	if (code == 3) c = lin(vec3(0.26, 0.52, 0.20));
	if (code == 4) c = lin(vec3(0.48, 0.36, 0.24));
	return c * mix(0.90, 1.06, row) * (0.94 + 0.12 * dab);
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
	// Seamless cylindrical surface coordinates in metres: arc length around Z and axial Z.
	float angle = atan(local_pos.y, local_pos.x);
	vec2 surf_m = vec2(angle * radius_m, local_pos.z);
	vec3 col = COLOR.rgb;
	if (is_urban < 0.5) {
		float h = radius_m - length(local_pos.xy);
		vec3 outward = normalize(vec3(local_pos.xy, 0.0));
		float slope = degrees(acos(clamp(abs(dot(normalize(local_normal), outward)), 0.0, 1.0)));
		col = wild_colour(h, slope, surf_m);
		if (has_cover) {
			ivec2 sz = textureSize(cover_tex, 0);
			float u01 = fract(angle / 6.283185307 + 1.0);
			float t = clamp((local_pos.z - z0_m) / (z1_m - z0_m), 0.0, 0.99999);
			int code = int(texelFetch(cover_tex, ivec2(clamp(int(u01 * float(sz.x)), 0, sz.x - 1), clamp(int(t * float(sz.y)), 0, sz.y - 1)), 0).r * 255.0 + 0.5);
			if (code != 0 && h >= sea_m - 4.0) {
				col = crop_colour(code, surf_m);
			}
		}
	}

	vec3 view_pos = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 world_pos = (MODEL_MATRIX * vec4(local_pos, 1.0)).xyz;
	float cam_dist = distance(world_pos, view_pos);
	float near_fade = 1.0 - smoothstep(220.0, 520.0, cam_dist);

	if (near_fade > 0.01) {
		if (is_urban > 0.5) {
			// Town lawns & yards: crisp Nagai mown-lawn stripes + fine grass dabs.
			float stripe = step(0.5, fract((surf_m.x + surf_m.y * 0.25) * 0.22));
			float dab = ground_hash(ivec2(floor(surf_m * 1.8)));
			vec3 lawn_mod = mix(col * 0.93, col * 1.07, stripe);
			if (dab < 0.20) {
				lawn_mod *= 0.90;
			} else if (dab > 0.86) {
				lawn_mod *= 1.08;
			}
			col = mix(col, lawn_mod, near_fade * 0.85);
		} else {
			// Natural coast, foothills & mountains: fine sand/scrub/rock stipple.
			float fine = ground_hash(ivec2(floor(surf_m * 1.6)));
			float coarse = ground_hash(ivec2(floor(surf_m * 0.45)));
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
		ivec2 cell = ivec2(floor(surf_m / 6.0));
		float h = ground_hash(cell);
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
