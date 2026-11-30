shader_type canvas_item;

uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 atmo_color : source_color = vec4(0.32, 0.68, 1.0, 1.0);
uniform float atmo_strength : hint_range(0.0, 1.5) = 0.0;
uniform float is_star : hint_range(0.0, 1.0) = 0.0;
uniform float spin_speed : hint_range(-2.0, 2.0) = 0.04;
uniform float axial_tilt : hint_range(-1.5, 1.5) = 0.15;
uniform float phase_offset : hint_range(0.0, 6.28318) = 0.0;

void fragment() {
	// Map UV [0,1] -> [-1,1]. For stars, the photosphere fills 0.76 of the quad so the corona glows smoothly to 1.0.
	float body_r = mix(0.94, 0.72, is_star);
	vec2 p = (UV * 2.0 - 1.0) / body_r;
	float r2 = dot(p, p);

	if (is_star > 0.5) {
		float dist = sqrt(r2);
		if (dist < 1.0) {
			float z = sqrt(max(0.0, 1.0 - r2));
			vec3 n = vec3(p.x, -p.y, z);
			float lon = atan(n.x, n.z) / 6.2831853 + 0.5 + TIME * spin_speed + phase_offset * 0.159;
			float lat = asin(clamp(n.y, -1.0, 1.0)) / 3.14159265 + 0.5;
			vec3 tex = texture(TEXTURE, vec2(fract(lon), clamp(lat, 0.002, 0.998))).rgb;
			// Solar limb darkening + hot core
			float limb = pow(clamp(z, 0.0, 1.0), 0.35);
			vec3 col = tex * tint_color.rgb * mix(0.85, 1.55, limb);
			// Hot bright rim transition
			float edge = smoothstep(0.96, 1.0, dist);
			col = mix(col, tint_color.rgb * 1.4, edge * 0.45);
			COLOR = vec4(col, 1.0);
		} else {
			// Soft radial corona glow around the star
			float corona = exp(-(dist - 1.0) * 5.2);
			float angle = atan(p.y, p.x);
			float rays = 0.88 + 0.12 * sin(angle * 7.0 + TIME * 0.7) * cos(angle * 5.0 - TIME * 0.4);
			float alpha = clamp(corona * rays * 0.92, 0.0, 1.0) * smoothstep(1.38, 1.0, dist);
			COLOR = vec4(tint_color.rgb * 1.35, alpha);
		}
	} else {
		if (r2 > 1.0) {
			// Faint outer atmospheric halo if present
			float dist = sqrt(r2);
			if (atmo_strength > 0.01 && dist < 1.07) {
				float halo = smoothstep(1.07, 1.0, dist) * atmo_strength * 0.45;
				COLOR = vec4(atmo_color.rgb, halo);
			} else {
				discard;
			}
		} else {
			float z = sqrt(max(0.0, 1.0 - r2));
			// Apply subtle axial tilt to normal for texture lookup
			float ct = cos(axial_tilt);
			float st = sin(axial_tilt);
			vec2 tp = vec2(p.x * ct - p.y * st, p.x * st + p.y * ct);
			vec3 n_tex = normalize(vec3(tp.x, -tp.y, z));
			float lon = atan(n_tex.x, n_tex.z) / 6.2831853 + 0.5 + TIME * spin_speed + phase_offset * 0.159;
			float lat = asin(clamp(n_tex.y, -1.0, 1.0)) / 3.14159265 + 0.5;
			vec3 albedo = texture(TEXTURE, vec2(fract(lon), clamp(lat, 0.002, 0.998))).rgb * tint_color.rgb;

			// Starlight coming from upper-left (star is to the left in the schematic)
			vec3 n = vec3(p.x, -p.y, z);
			vec3 light_dir = normalize(vec3(-0.74, 0.24, 0.62));
			float ndl = dot(n, light_dir);
			float diff = smoothstep(-0.18, 0.85, ndl);
			vec3 lit = albedo * mix(0.16, 1.18, diff);

			// Atmospheric Fresnel rim on sunlit limb
			float fresnel = pow(1.0 - clamp(z, 0.0, 1.0), 2.6);
			float sun_side = smoothstep(-0.25, 0.5, ndl);
			lit += atmo_color.rgb * fresnel * atmo_strength * mix(0.22, 1.15, sun_side);

			// Anti-aliased sphere edge
			float edge_aa = smoothstep(1.0, 0.965, sqrt(r2));
			COLOR = vec4(lit, edge_aa);
		}
	}
}
