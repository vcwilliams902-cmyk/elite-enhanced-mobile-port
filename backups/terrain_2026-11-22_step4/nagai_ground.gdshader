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
	vec3 col = COLOR.rgb;
	// Seamless cylindrical surface coordinates in metres: arc length around Z and axial Z.
	float angle = atan(local_pos.y, local_pos.x);
	vec2 surf_m = vec2(angle * radius_m, local_pos.z);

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
