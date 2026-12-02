shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

// Volumetric crossed-plane comet tail pointing away from the Sun.
// UV.x = 0 at the nucleus, 1 at the far tip. UV.y = 0..1 across width (0.5 is the core spine).
uniform vec3 dust_color : source_color = vec3(0.95, 0.92, 0.82);
uniform vec3 ion_color : source_color = vec3(0.35, 0.72, 1.0);
uniform float intensity = 0.85;

void fragment() {
	float along = clamp(UV.x, 0.0, 1.0);
	float across = abs(UV.y - 0.5) * 2.0;

	// Broad warm dust envelope that tapers out along the tail
	float dust_w = mix(0.32, 1.0, pow(along, 0.65));
	float dust = exp(-pow(across / max(dust_w, 0.05), 2.0) * 3.2) * pow(1.0 - along, 1.55);

	// Narrow bright blue ion spine straight down the center
	float ion_w = mix(0.10, 0.36, along);
	float ion = exp(-pow(across / max(ion_w, 0.03), 2.0) * 4.5) * pow(1.0 - along, 1.15);

	// Soft ramp right at the nucleus so there is no hard cut edge
	float head_fade = smoothstep(0.0, 0.06, along);

	vec3 col = (dust_color * dust * 0.75 + ion_color * ion * 1.15) * head_fade * intensity;
	float alpha = clamp((dust * 0.65 + ion * 0.85) * head_fade * intensity, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = alpha;
}
