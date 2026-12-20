// 3D Sculpted Pocket Liner & Molded Rubber Hood:
//   layer 0: 3D tapered cylindrical pocket bucket + concave base + glossy curved ball-return chute track
//   layer 1: 3D raised curved molded rubber hood with rich dark depth and crescent specular crown
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_opaque, shadows_disabled;

uniform int layer = 0;
uniform vec2 origin;
uniform vec2 flip = vec2(1.0);
uniform float S = 4.31;
uniform vec2 hole;
uniform float hr = 20.0;
uniform bool middle = false;
uniform float k = 0.56;                       // design px -> canvas px
uniform vec3 rub0 = vec3(0.169, 0.180, 0.192);  // molded rubber mid (sRGB)
uniform vec3 rub1 = vec3(0.102, 0.110, 0.118);  // molded rubber dark
uniform vec3 rub2 = vec3(0.047, 0.051, 0.055);  // molded rubber shadow

varying vec2 world;
varying float world_y;
varying vec3 world_nrm;

vec3 lin(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;   // OpenGL writes unshaded ALBEDO straight to the sRGB screen
#else
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
#endif
}

void vertex() {
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	world = wp.xz;
	world_y = wp.y;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = (world - origin) * flip * S;
	vec2 d = p - hole;
	vec2 toward = normalize(middle ? vec2(0.0, 1.0) : vec2(1.0, 1.0));
	vec2 side_v = vec2(-toward.y, toward.x);

	vec3 col = vec3(0.02);
	if (layer == 0) {
		// Depth factor: 1.0 at cloth rim (y=0), 0.0 at bottom floor (y=-6.2)
		float h_t = clamp((world_y + 6.2) / 6.2, 0.0, 1.0);
		float r_norm = clamp(length(d) / max(hr, 1.0), 0.0, 1.2);
		float facing_light = clamp(dot(normalize(d + vec2(1e-4)), -toward) * 0.5 + 0.5, 0.0, 1.0);

		// Deep tapered polymer liner wall
		vec3 base_dark = vec3(0.015, 0.017, 0.020);
		vec3 wall_mid = vec3(0.11, 0.12, 0.135);
		vec3 wall_sheen = vec3(0.24, 0.255, 0.275);
		float wall_grad = smoothstep(0.05, 0.92, h_t);
		col = mix(base_dark, wall_mid, wall_grad * (0.35 + 0.65 * facing_light));
		// Curved specular reflection band along the inner back wall
		float inner_gloss = pow(facing_light, 5.0) * smoothstep(0.15, 0.65, h_t) * (1.0 - smoothstep(0.82, 1.0, h_t));
		col = mix(col, wall_sheen, inner_gloss * 0.72);
		// Crisp dark shadow rim right below the cloth edge
		float lip = smoothstep(0.86, 1.0, h_t);
		col = mix(col, vec3(0.008, 0.009, 0.010), lip * 0.65);

		// Bottom floor: curved ball-return chute channel with metallic-grey centre rib (matching UK pocket close-up)
		if (world_y < -5.85) {
			float along = dot(d, -toward) / max(hr, 1.0);
			float across = dot(d, side_v) / max(hr, 1.0);
			float rb_u = across * 3.8;
			float re_u = (abs(across) - 0.18) * 14.0;
			float rail_band = exp(-(rb_u * rb_u)) * smoothstep(-0.85, 0.85, along);
			float rib_edge = exp(-(re_u * re_u)) * smoothstep(-0.7, 0.75, along);
			float sheen_floor = smoothstep(-0.6, 0.9, along) * (1.0 - clamp(r_norm * 0.85, 0.0, 1.0));
			vec3 chute = mix(vec3(0.03, 0.033, 0.036), vec3(0.22, 0.23, 0.24), sheen_floor * 0.55);
			chute = mix(chute, vec3(0.32, 0.33, 0.34), rail_band * 0.62);
			chute = mix(chute, vec3(0.46, 0.47, 0.49), rib_edge * 0.48);
			// Dark recess at the far drop entrance
			float drop_hole = smoothstep(0.28, 0.82, along);
			col = mix(chute, vec3(0.012, 0.013, 0.015), drop_hole * 0.55);
		}
	} else {
		// 3D curved molded rubber pocket hood with overhead soft lamp shading + crescent specular highlight
		vec3 n = normalize(world_nrm);
		vec3 light_dir = normalize(vec3(0.32, 0.88, 0.35));
		vec3 view_dir = vec3(0.0, 1.0, 0.0);
		vec3 half_v = normalize(light_dir + view_dir);
		float diff = clamp(dot(n, light_dir), 0.0, 1.0);
		float spec = pow(clamp(dot(n, half_v), 0.0, 1.0), 28.0);
		float up = clamp(n.y, 0.0, 1.0);
		vec3 base = mix(rub2, rub0, smoothstep(0.1, 0.85, up) * 0.7 + diff * 0.35);
		// Deep rubber base skirt darkening
		base = mix(rub2 * 0.65, base, smoothstep(0.18, 0.72, up));
		// Subtle cool rubber crescent highlight along the rounded top crown
		float crown_arc = clamp(dot(normalize(d + vec2(1e-4)), -toward) * 0.5 + 0.5, 0.0, 1.0);
		col = base + vec3(0.32, 0.34, 0.36) * spec * (0.45 + 0.55 * crown_arc);
		col = mix(col, vec3(0.015, 0.017, 0.020), (1.0 - up) * 0.45);
	}
	ALBEDO = lin(clamp(col, 0.0, 1.0));
}
