shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Syd Mead / Dreamcast road, sidewalk, kerb, and viaduct shader with procedural surface detail & cobalt shadows.

uniform float radius_m = 3560.0;
uniform float sun_strength = 0.88;
uniform float night = 0.0;
uniform vec3 shadow_tint : source_color = vec3(0.18, 0.26, 0.52);
uniform float cylinder_radial_light = 0.35;
uniform vec2 snap_resolution = vec2(640.0, 480.0);
uniform float snap_strength : hint_range(0.0, 1.0) = 0.0;

varying vec3 local_pos;
varying vec3 local_normal;

float road_hash(ivec2 c) {
	uvec2 u = uvec2(c + ivec2(1 << 20));
	uint h = (u.x * 73856093u) ^ (u.y * 19349663u);
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 0xffffu) / 65535.0;
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	vec3 view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float dist = length(view_pos);
	if (view_pos.z < -0.10) {
		view_pos.z = min(view_pos.z + 0.015 + dist * 0.00045, -0.05);
	}
	vec4 clip_pos = PROJECTION_MATRIX * vec4(view_pos, 1.0);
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
	float luma = dot(col, vec3(0.299, 0.587, 0.114));

	float angle = atan(local_pos.y, local_pos.x);
	vec2 surf_m = vec2(angle * radius_m, local_pos.z);

	vec3 view_pos = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 world_pos = (MODEL_MATRIX * vec4(local_pos, 1.0)).xyz;
	float cam_dist = distance(world_pos, view_pos);
	float near_fade = 1.0 - smoothstep(260.0, 580.0, cam_dist);

	if (near_fade > 0.01) {
		if (luma < 0.16) {
			// Asphalt: aggregate grit, tire-wear wheel tracks, manhole covers & storm drain grates
			float grit = (road_hash(ivec2(floor(surf_m * 3.5))) - 0.5) * 0.14;
			float wear = (sin(surf_m.x * 0.85) * 0.5 + sin(surf_m.y * 0.85) * 0.5) * 0.05;
			float patch_var = (road_hash(ivec2(floor(surf_m * 0.15))) - 0.5) * 0.06;
			vec3 asp = col * (1.0 + grit + wear + patch_var);

			// Manhole covers every 28m
			vec2 cell_mh = fract(surf_m / 28.0) - 0.5;
			float mh_dist = length(cell_mh * 28.0);
			if (mh_dist < 0.45) {
				float rim = smoothstep(0.36, 0.45, mh_dist);
				asp = mix(col * 0.62, col * 0.42, rim);
			}

			// Periodic storm drain grates
			vec2 cell_dr = fract((surf_m + vec2(7.0, 3.5)) / 22.0) - 0.5;
			vec2 dr_m = abs(cell_dr * 22.0);
			if (dr_m.x < 0.55 && dr_m.y < 0.35) {
				float bars = step(0.45, fract(surf_m.x * 6.0));
				asp = mix(col * 0.38, col * 0.72, bars);
			}
			col = mix(col, asp, near_fade * 0.85);
		} else {
			// Sidewalk paving slabs, curb bevel highlight & fine concrete grain
			vec2 slab = fract(surf_m / 2.2);
			float seam = 1.0 - smoothstep(0.0, 0.055, min(min(slab.x, 1.0 - slab.x), min(slab.y, 1.0 - slab.y)));
			float bevel = smoothstep(0.05, 0.12, slab.x) * (1.0 - smoothstep(0.12, 0.18, slab.x));
			float grit = (road_hash(ivec2(floor(surf_m * 4.0))) - 0.5) * 0.05;
			vec3 sw = col * (1.0 + grit + bevel * 0.06) * mix(1.0, 0.78, seam);
			col = mix(col, sw, near_fade * 0.82);
		}
	}

	ALBEDO = mix(col, col * 0.28 + vec3(0.03, 0.04, 0.12), night * 0.8);
	ROUGHNESS = 0.92;
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	float dir_band = smoothstep(-0.10, 0.30, nl);
	vec3 radial_axis = normalize(-vec3(local_pos.x, local_pos.y, 0.0));
	float radial_band = smoothstep(-0.10, 0.25, dot(normalize(local_normal), radial_axis)) * 0.35;
	float direct = dir_band * ATTENUATION;
	float lit_factor = clamp(direct + radial_band * cylinder_radial_light * (1.0 - direct) * (1.0 - night), 0.0, 1.0);
	vec3 shaded = mix(shadow_tint * 0.48, vec3(1.0), lit_factor);
	DIFFUSE_LIGHT += (LIGHT_COLOR / PI) * shaded * sun_strength;
}
