shader_type spatial;
render_mode unshaded;

// A planet lit from the Sun's true direction at that planet, so distant ones show their real phase.
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);  // world, from the planet to the Sun
uniform vec3 tint : source_color = vec3(1.0);
uniform float gain = 1.45;

varying vec3 v_n;

void vertex() {
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float lit = smoothstep(-0.06, 1.0, dot(normalize(v_n), sun_dir));
	vec3 night = vec3(0.10, 0.14, 0.30);  // the sky here is blue, so night sides are too
	ALBEDO = texture(tex, UV).rgb * tint * (night + vec3(1.0, 0.97, 0.91) * lit * gain);
}
