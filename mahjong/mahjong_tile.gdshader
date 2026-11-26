shader_type spatial;
render_mode cull_back, specular_disabled;

// Face of a mahjong tile drawn from a MultiMesh. Each instance picks its atlas cell with
// INSTANCE_CUSTOM: xy = top-left UV of the cell (tile_atlas.json), z = highlight 0..1.
// The mesh's face UV runs 0..1 over the flat top, so it maps straight into one cell.
// Lighting is the same banded sun / cobalt shadow as ps2_nagai.gdshader.

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 cell_size = vec2(0.125, 0.1640625);
uniform vec4 highlight_color : source_color = vec4(1.0, 0.86, 0.38, 1.0);

uniform float shadow_band_threshold : hint_range(-1.0, 1.0) = 0.08;
uniform float shadow_band_softness : hint_range(0.001, 0.85) = 0.16;
uniform vec3 shadow_tint : source_color = vec3(0.20, 0.28, 0.56);
uniform float shadow_floor : hint_range(0.0, 1.0) = 0.26;
uniform float sun_strength : hint_range(0.0, 2.0) = 0.92;
uniform float cylinder_radial_light : hint_range(0.0, 1.0) = 0.25;

// Readability. The faces are near-white ivory, so the lounge's sun plus the table lamp drove
// them past 1.0 and the filmic tonemap flattened the pale pips into the background.
// face_light_cap: the summed direct light a face can take (1.0 = ivory renders just at white).
// ink_depth: gamma on the atlas colour; ivory barely moves, the coloured ink gets deeper.
// face_tone: overall albedo of the face, a touch under white so ambient never clips it either.
uniform float face_light_cap : hint_range(0.3, 2.0) = 1.0;
uniform float ink_depth : hint_range(1.0, 3.0) = 1.7;
uniform float face_tone : hint_range(0.5, 1.0) = 0.95;

varying vec2 v_cell;
varying float v_glow;
varying vec3 v_local_normal;

void vertex() {
	v_cell = INSTANCE_CUSTOM.xy;
	v_glow = INSTANCE_CUSTOM.z;
	v_local_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	// keep a hair inside the cell so filtering never reaches the neighbour
	vec2 uv = v_cell + clamp(UV, vec2(0.004), vec2(0.996)) * cell_size;
	vec3 c = pow(texture(atlas, uv).rgb, vec3(ink_depth)) * COLOR.rgb * face_tone;
	ALBEDO = mix(c, c * highlight_color.rgb, v_glow * 0.45);
	EMISSION = highlight_color.rgb * v_glow * 0.22;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}

void light() {
	float ndotl = dot(NORMAL, LIGHT);
	float dir_band = smoothstep(shadow_band_threshold - shadow_band_softness, shadow_band_threshold + shadow_band_softness, ndotl);
	float sky_fill = smoothstep(-0.30, 0.65, normalize(v_local_normal).y) * 0.30;
	float direct = dir_band * ATTENUATION;
	float lit_factor = clamp(direct + sky_fill * cylinder_radial_light * (1.0 - direct), 0.0, 1.0);
	vec3 shaded = mix(shadow_tint * shadow_floor, vec3(1.0), lit_factor);
	// light() runs once per light and adds up, so clamping the running sum caps all of them
	// together; the shadow side keeps its cobalt tint, only the glare is taken off the top.
	DIFFUSE_LIGHT = min(DIFFUSE_LIGHT + LIGHT_COLOR / PI * shaded * sun_strength, vec3(face_light_cap));
}
