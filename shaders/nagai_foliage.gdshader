shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Hiroshi Nagai foliage shader for MultiMesh palms and garden mounds/trees.
// COLOR.r: 0 trunk, 0.5 palm skirt, 1 crown.
// COLOR.g: baked canopy AO (0 interior, 1 outer tip).
// INSTANCE_CUSTOM.x: tint index (0..7).

uniform vec3 sun_dir = vec3(0.4, 0.7, 0.5);
uniform float night = 0.0;
uniform vec3 shadow_tint : source_color = vec3(0.16, 0.26, 0.50);
uniform vec3 night_body : source_color = vec3(0.04, 0.05, 0.14);
uniform vec3 trunk_colour : source_color = vec3(0.50, 0.42, 0.36);
uniform vec3 skirt_colour : source_color = vec3(0.62, 0.50, 0.32);
uniform float sun_strength = 0.88;
uniform float cylinder_radial_light = 0.35;
uniform vec2 snap_resolution = vec2(640.0, 480.0);
uniform float snap_strength : hint_range(0.0, 1.0) = 0.0;

const vec3 TINTS[8] = vec3[8](
	vec3(0.08, 0.30, 0.18),   // 0 deep green
	vec3(0.20, 0.62, 0.30),   // 1 mid green
	vec3(0.48, 0.58, 0.62),   // 2 lavender green
	vec3(0.06, 0.20, 0.15),   // 3 near-black palm green
	vec3(0.78, 0.66, 0.40),   // 4 straw
	vec3(0.30, 0.42, 0.22),   // 5 olive
	vec3(0.62, 0.50, 0.80),   // 6 jacaranda lavender
	vec3(0.70, 0.20, 0.20)    // 7 maple red
);

varying flat float v_part;
varying float v_ao;
varying flat vec3 v_tint;
varying vec3 v_world_normal;
varying vec3 v_local_pos;

float foliage_hash(ivec2 c) {
	uvec2 u = uvec2(c + ivec2(1 << 20));
	uint h = (u.x * 73856093u) ^ (u.y * 19349663u);
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 0xffffu) / 65535.0;
}

void vertex() {
	v_part = COLOR.r;
	v_ao = COLOR.g;
	v_tint = TINTS[clamp(int(INSTANCE_CUSTOM.x + 0.5), 0, 7)];
	v_world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	v_local_pos = VERTEX;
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
	vec3 base = v_part < 0.25 ? trunk_colour : (v_part < 0.75 ? skirt_colour : pow(v_tint, vec3(2.2)));
	float ao_band = v_ao < 0.38 ? 0.72 : (v_ao < 0.72 ? 0.86 : 1.0);
	base *= ao_band;

	bool crown = v_part > 0.75;
	if (crown && !FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec3 n = normalize(v_world_normal) * ((FRONT_FACING || crown) ? 1.0 : -1.0);
	bool lit = dot(n, normalize(sun_dir)) > 0.0;
	float dab = foliage_hash(ivec2(floor(v_local_pos.xz * 4.5 + v_local_pos.y * 3.0)));
	float strength = v_part < 0.75 ? 0.11 : 0.22;
	if (lit && dab > 0.72) {
		base *= 1.0 + strength;
	} else if (!lit && dab < 0.28) {
		base *= 1.0 - strength * 1.5;
	}

	ALBEDO = mix(base, night_body * (0.6 + 0.4 * base), 0.85 * night);
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	float dir_band = smoothstep(-0.10, 0.32, nl);
	vec3 world_pos_approx = (MODEL_MATRIX * vec4(v_local_pos, 1.0)).xyz;
	vec3 radial_axis = normalize(-vec3(world_pos_approx.x, world_pos_approx.y, 0.0));
	float radial_band = smoothstep(-0.20, 0.35, dot(normalize(v_world_normal), radial_axis)) * 0.35;
	float direct = dir_band * ATTENUATION;
	float lit_factor = clamp(direct + radial_band * cylinder_radial_light * (1.0 - direct) * (1.0 - night), 0.0, 1.0);
	vec3 shaded = mix(shadow_tint * 0.48, vec3(1.0), lit_factor);
	DIFFUSE_LIGHT += (LIGHT_COLOR / PI) * shaded * sun_strength;
}
