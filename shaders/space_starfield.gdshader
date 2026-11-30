shader_type sky;

// Toward the sun, in sky space. Set by SpacePlayground: the sky turns as a whole when the station holds still,
// so the light direction cannot be read from the light itself.
uniform vec3 sun_dir = vec3(-0.25053, 0.39704, 0.88295);
// 0 where the Sun is drawn as a body in the scene. The glow round it stays.
uniform float sun_disc_on = 1.0;

// Deep-space Nagai / Dreamcast orbital sky:
// - Velvet midnight-cobalt void (no bright linear-blue wash)
// - Organic FBM Milky Way nebula band with dark dust rift
// - Cubemap-projected 2D Voronoi pinpoint stars (no voxel-grid artifacts or pole pinching)
// - Tight radiant solar corona along sun_dir

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float value_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);

	float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm3(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * value_noise3(p);
		p = p * 2.04 + vec3(17.1, 31.7, 13.3);
		a *= 0.5;
	}
	return v;
}

// Project unit direction onto a cubemap face (face_id in 0..5, uv in -1..1).
// Eliminates pole pinching and 3D-voxel slicing artifacts.
void cube_project(vec3 d, out vec2 uv, out float face_id) {
	vec3 ad = abs(d);
	if (ad.x >= ad.y && ad.x >= ad.z) {
		uv = d.yz / ad.x;
		face_id = d.x > 0.0 ? 0.0 : 1.0;
	} else if (ad.y >= ad.x && ad.y >= ad.z) {
		uv = d.xz / ad.y;
		face_id = d.y > 0.0 ? 2.0 : 3.0;
	} else {
		uv = d.xy / ad.z;
		face_id = d.z > 0.0 ? 4.0 : 5.0;
	}
}

// Spectral star tint from a 0..1 seed (O/B blue-white -> A/F white -> G/K warm gold -> M soft amber).
vec3 star_tint(float s) {
	if (s < 0.25) {
		return mix(vec3(0.68, 0.82, 1.0), vec3(0.88, 0.94, 1.0), s / 0.25);
	} else if (s < 0.70) {
		return mix(vec3(0.88, 0.94, 1.0), vec3(1.0, 0.97, 0.90), (s - 0.25) / 0.45);
	}
	return mix(vec3(1.0, 0.95, 0.82), vec3(1.0, 0.78, 0.56), (s - 0.70) / 0.30);
}

// Crisp 2D Voronoi starfield on the projected cube face (checks 3x3 cells so stars never clip at borders).
vec3 star_field(vec2 uv, float face_id, float grid, float density, float core_r, float halo_amt, float seed_off) {
	// Tangent-plane warp compensation: stretches cells slightly less at cube corners so stars stay round.
	vec2 p = atan(uv) * (grid * 0.63661977);
	vec2 base = floor(p);
	vec2 f = fract(p);

	vec3 acc = vec3(0.0);
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			vec2 cell = base + vec2(float(dx), float(dy));
			vec2 key = cell + vec2(face_id * 173.0 + seed_off, face_id * 97.0 - seed_off);
			float h = hash12(key);
			if (h < density) {
				continue;
			}
			vec2 jit = hash22(key + 19.7) * 0.72 + 0.14;
			vec2 diff = vec2(float(dx), float(dy)) + jit - f;
			float d = length(diff);

			float mag = pow((h - density) / (1.0 - density), 1.6);
			float r = core_r * mix(0.65, 1.35, mag);
			float core = smoothstep(r, r * 0.18, d);
			float halo = halo_amt * exp(-d / max(r * 2.4, 0.001)) * mag;
			vec3 tint = star_tint(hash12(key + 53.1));
			acc += tint * (core * mix(0.45, 1.5, mag) + halo);
		}
	}
	return acc;
}

void sky() {
	vec3 dir = normalize(EYEDIR);

	// Deep velvet space void with subtle Nagai midnight-indigo depth
	vec3 col = mix(vec3(0.0025, 0.004, 0.011), vec3(0.006, 0.011, 0.024), smoothstep(-0.85, 0.85, dir.y));

	// Organic tilted Milky Way / galactic nebula ribbon with dark dust rift
	vec3 gal_n = normalize(vec3(0.32, 0.76, -0.56));
	float gal_lat = dot(dir, gal_n);
	float band = exp(-pow(gal_lat * 3.9, 2.0));
	float broad = exp(-pow(gal_lat * 1.7, 2.0));

	float neb1 = fbm3(dir * 3.8 + vec3(1.2, -0.7, 2.4));
	float neb2 = fbm3(dir * 7.5 + vec3(-3.1, 4.2, 1.9));
	// Dark dust lane cutting through the middle of the galactic plane
	float rift = exp(-pow((gal_lat + (neb2 - 0.5) * 0.14) * 14.0, 2.0)) * smoothstep(0.38, 0.72, neb1);

	vec3 mw_cool = vec3(0.014, 0.030, 0.068);
	vec3 mw_warm = vec3(0.032, 0.022, 0.044);
	vec3 mw = mix(mw_cool, mw_warm, smoothstep(0.35, 0.72, neb2));
	col += mw * (band * (0.55 + 0.85 * neb1) + broad * 0.18 * neb2) * (1.0 - rift * 0.72);

	// Cubemap-projected pinpoint star layers (crisp in every direction)
	vec2 cuv;
	float face_id;
	cube_project(dir, cuv, face_id);

	// 1. Dense fine star dust (extra rich inside the Milky Way band)
	float dust_dens = mix(0.935, 0.84, band * (1.0 - rift * 0.7));
	col += star_field(cuv, face_id, 130.0, dust_dens, 0.055, 0.0, 11.0) * 0.55;
	// 2. Crisp midfield stars with spectral tints
	col += star_field(cuv, face_id, 68.0, 0.945, 0.048, 0.06, 37.0) * 0.95;
	// 3. Sparse hero bright stars with delicate micro-glow
	col += star_field(cuv, face_id, 28.0, 0.968, 0.036, 0.22, 83.0) * 1.45;

	// Tight solar corona & optional skybox disc along sun_dir
	vec3 sun_d = normalize(sun_dir);
	float sun_dot = max(0.0, dot(dir, sun_d));
	float sun_disc = smoothstep(0.9988, 0.9995, sun_dot);
	float sun_halo = pow(sun_dot, 96.0) * 0.22 + pow(sun_dot, 512.0) * 0.65;
	col += vec3(1.0, 0.92, 0.74) * sun_halo + vec3(1.0, 0.98, 0.92) * sun_disc * 2.2 * sun_disc_on;

	COLOR = col;
}
