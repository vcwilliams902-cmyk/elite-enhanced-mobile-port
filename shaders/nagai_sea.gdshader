shader_type spatial;
render_mode cull_disabled, unshaded;

// Hiroshi Nagai cylinder sea shader (adapted from Netronaut's region_sea.gdshader).
// Cobalt-cerulean base, shallow turquoise shoreline band, crisp animated foam edge, and broken-bar sun shimmer.

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

uniform float night = 0.0;
uniform vec3 sun_direction = vec3(0.4, 0.7, 0.5);
uniform vec2 snap_resolution = vec2(640.0, 480.0);
uniform float snap_strength : hint_range(0.0, 1.0) = 0.0;

uniform vec3 day_water_near : source_color = vec3(0.05, 0.38, 0.74);
uniform vec3 day_water_far : source_color = vec3(0.18, 0.56, 0.86);
uniform vec3 night_water_near : source_color = vec3(0.03, 0.06, 0.22);
uniform vec3 night_water_far : source_color = vec3(0.07, 0.12, 0.34);
uniform vec3 shallow_colour : source_color = vec3(0.14, 0.74, 0.82);
uniform vec3 foam_colour : source_color = vec3(0.90, 0.97, 1.0);

varying vec3 local_pos;
varying vec3 world_pos;

void vertex() {
	local_pos = VERTEX;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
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
	float cam_dist = length(world_pos - CAMERA_POSITION_WORLD);
	float far_t = smoothstep(220.0, 4600.0, cam_dist);
	vec3 water_day = mix(day_water_near, day_water_far, far_t);
	vec3 water_night = mix(night_water_near, night_water_far, far_t);
	vec3 col = mix(water_day, water_night, night);

	float shallow_fade = 1.0 - smoothstep(900.0, 3200.0, cam_dist);
	float shore_foam_fade = 1.0 - smoothstep(450.0, 1900.0, cam_dist);

	// Shoreline shallow turquoise band & smooth distance-faded foam edge from scene depth.
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	if (raw_depth > 0.0001 && shallow_fade > 0.01) {
		vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
		vec3 scene_view = upos.xyz / max(upos.w, 0.0001);
		float water_depth = (-scene_view.z) - (-VERTEX.z);
		if (water_depth >= 0.0 && water_depth < 14.0) {
			float shallow_t = (1.0 - smoothstep(0.6, 10.5, water_depth)) * shallow_fade;
			vec3 shallow = mix(shallow_colour, vec3(0.08, 0.30, 0.48), night);
			col = mix(col, shallow, shallow_t * 0.65);

			float foam_wave = sin(local_pos.x * 0.08 + TIME * 1.4) * 0.25 + sin(local_pos.z * 0.08 - TIME * 1.1) * 0.25;
			float foam_t = (1.0 - smoothstep(0.25, 1.85 + foam_wave, water_depth)) * shore_foam_fade;
			vec3 foam = mix(foam_colour, vec3(0.38, 0.78, 0.92), night);
			col = mix(col, foam, foam_t * 0.56);
		}
	}

	// Anti-aliased Dreamcast broken-bar wave lines across the sea, fading cleanly overhead.
	float angle = atan(local_pos.y, local_pos.x);
	float arc_m = angle * 3560.0;
	float wave_phase = local_pos.z * 0.022 + sin(arc_m * 0.008 + TIME * 0.5) * 0.6;
	float fw_wave = fwidth(wave_phase);
	float fw_dash = fwidth(arc_m * 0.004);
	float wave_aa = max(0.03, fw_wave * 1.25);
	float wave_line = smoothstep(0.84 - wave_aa, 0.90 + wave_aa, fract(wave_phase));
	float dash = smoothstep(0.32 - fw_dash, 0.38 + fw_dash, fract(arc_m * 0.004 + floor(wave_phase) * 0.37));
	float wave_fade = (1.0 - smoothstep(420.0, 2100.0, cam_dist)) * (1.0 - smoothstep(0.14, 0.38, fw_wave));
	vec3 wave_col = mix(vec3(0.84, 0.97, 1.0), vec3(0.22, 0.44, 0.72), night);
	col = mix(col, wave_col, wave_line * dash * wave_fade * 0.58);

	// Soft distance-faded sun shimmer along the curved water surface.
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - world_pos);
	vec3 normal_w = normalize((MODEL_MATRIX * vec4(-normalize(vec3(local_pos.x, local_pos.y, 0.0)), 0.0)).xyz);
	vec3 refl_dir = reflect(-view_dir, normal_w);
	float sun_align = max(0.0, dot(refl_dir, normalize(sun_direction)));
	float shimmer_band = smoothstep(0.91, 0.985, sun_align);
	float ripple_phase = local_pos.z * 0.14 + sin(local_pos.x * 0.06 + TIME * 0.9) * 0.35;
	float fw_rip = fwidth(ripple_phase);
	float ripple = smoothstep(0.45 - fw_rip, 0.58 + fw_rip, fract(ripple_phase));
	float rip_fade = 1.0 - smoothstep(800.0, 3400.0, cam_dist);
	col = mix(col, vec3(1.0, 0.96, 0.84), shimmer_band * mix(0.48, ripple, rip_fade) * (1.0 - night) * 0.82);

	// Subtle distance aerial horizon glow across the curved cylinder sea
	float haze_t = smoothstep(2800.0, 14500.0, cam_dist);
	vec3 sea_haze = mix(vec3(0.32, 0.66, 0.92), vec3(0.04, 0.08, 0.22), night);
	col = mix(col, sea_haze, haze_t * 0.28);

	ALBEDO = col;
}
