shader_type spatial;
render_mode cull_back, specular_disabled;

// Procedural hull plating for the O'Neill drum.
// The b5_oneill.glb drum has no UVs, so the plates are laid out in mesh-local space:
// the drum axis is local Y and the angle around it comes from X/Z.

uniform vec4 base_color : source_color = vec4(0.84, 0.88, 0.94, 1.0);
uniform float panel_count = 48.0;          // plates around the circumference (keep even)
uniform float panel_length = 4.0;          // plate length along the axis, in mesh units
uniform float seam_width : hint_range(0.005, 0.2) = 0.05;   // seam thickness as a fraction of a plate
uniform float seam_darkness : hint_range(0.0, 1.0) = 0.35;
uniform float tint_jitter : hint_range(0.0, 0.2) = 0.035;
uniform sampler2D hull_metal_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_metal_tex = false;

varying vec3 v_local;

float plate_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	// 0..1 around the axis; computed per fragment so the wrap at +/-PI does not smear a triangle.
	float ang = atan(v_local.z, v_local.x) / TAU + 0.5;
	vec2 g = vec2(ang * panel_count, v_local.y / panel_length);
	vec2 cell = floor(g);
	vec2 d = abs(fract(g) - 0.5);   // 0 at plate centre, 0.5 on a seam
	float seam = max(smoothstep(0.5 - seam_width, 0.5, d.x), smoothstep(0.5 - seam_width, 0.5, d.y));

	// Secondary Aztec sub-panel layer for Gundam/Macross/B5 megastructure scale
	vec2 g2 = vec2(ang * panel_count * 3.0, v_local.y / (panel_length * 0.35));
	vec2 cell2 = floor(g2);
	vec2 d2 = abs(fract(g2) - 0.5);
	float sub_seam = max(smoothstep(0.46, 0.5, d2.x), smoothstep(0.46, 0.5, d2.y));

	float jitter = (plate_hash(vec2(mod(cell.x, panel_count), cell.y)) - 0.5) * 2.0 * tint_jitter;
	float sub_jit = (plate_hash(vec2(mod(cell2.x, panel_count * 3.0), cell2.y)) - 0.5) * 0.045;
	// Occasional dark maintenance/radiator plate accents
	float dark_plate = step(0.88, plate_hash(vec2(mod(cell.x, panel_count) + 19.0, cell.y + 7.0))) * 0.14;
	vec3 col = base_color.rgb * (1.0 + jitter + sub_jit - dark_plate) * (1.0 - seam * seam_darkness) * (1.0 - sub_seam * 0.14);
	if (has_metal_tex) {
		vec3 mt = texture(hull_metal_tex, g * 0.5).rgb;
		float mlum = dot(mt, vec3(0.299, 0.587, 0.114));
		col *= mix(0.76, 1.18, mlum);
	}
	ALBEDO = col;
	ROUGHNESS = 0.72;
	METALLIC = 0.12;
}

// Crisp anime cel-shaded space sunlight + cobalt shadow terminator + rim glint
void light() {
	float ndl = dot(NORMAL, LIGHT);
	float band = smoothstep(-0.04, 0.16, ndl);
	float spec_rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0) * smoothstep(-0.1, 0.35, ndl);
	vec3 shaded = mix(vec3(0.08, 0.14, 0.30), vec3(1.06, 1.04, 1.00), band * ATTENUATION);
	DIFFUSE_LIGHT += (LIGHT_COLOR / PI) * shaded * 0.95 + vec3(0.45, 0.65, 0.95) * spec_rim * 0.28;
}
