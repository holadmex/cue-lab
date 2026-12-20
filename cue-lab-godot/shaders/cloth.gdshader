// Cloth bed and cushion tops painted exactly like dist/app.mjs paintTable(), unlit, so the board seen
// straight from above has the app's colours: diagonal 3-stop felt gradient, overhead lamp glow,
// 8 px shadow under each cushion, and the 128 px cloth-noise tile. Cushions use the same gradient at
// shade(.8). UV is table position / (W, H); the app canvas is 965.2 px across the cloth.
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec3 c0 = vec3(0.2235, 0.549, 0.2588);   // sRGB 0..1, palette[0..2]
uniform vec3 c1 = vec3(0.196, 0.486, 0.2196);
uniform vec3 c2 = vec3(0.145, 0.388, 0.1765);
uniform vec2 size_px = vec2(965.2, 482.6);       // TW, TH in app canvas px
uniform bool cushion = false;
// Cushion bevel (two planes, seen from above): from the cloth outward, a dark sloping face, a crisp white
// nose highlight, then the lit flat top, and a dark seam where the top meets the wood. Distances are to the
// nearest physics nose / jaw segment, so the bevel follows every jaw into the pockets.
uniform vec4 segs[80];            // table cm: (x1, y1, x2, y2)
uniform int nseg = 0;
uniform float px_per_cm = 4.31;
uniform float face_px = 4.7;
uniform float cush_px = 18.0;
uniform vec3 top_nose = vec3(0.255, 0.624, 0.298);   // #419f4c, sRGB
uniform vec3 top_seam = vec3(0.192, 0.518, 0.231);   // #31843b
uniform vec3 face_top = vec3(0.106, 0.329, 0.133);   // #1b5422
uniform vec3 face_cloth = vec3(0.071, 0.243, 0.094); // #123e18
uniform vec2 hole_pos[6];
uniform float hole_r[6];
uniform int nholes = 0;

vec3 to_linear(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;   // OpenGL writes unshaded ALBEDO straight to the sRGB screen
#else
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
#endif
}
vec3 shade8(vec3 c) {
	return min(vec3(1.0), round(c * 255.0 * 0.8) / 255.0);
}
float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 p = UV * size_px;
	vec2 T = size_px;
	float t = clamp(dot(p, T) / dot(T, T), 0.0, 1.0);
	vec3 a = c0, b = c1, c = c2;
	// The bed is felt everywhere it shows (playing area and the pocket throats); cushions use shade(.8).
	bool bed = !cushion;
	bool inside = p.x >= 0.0 && p.y >= 0.0 && p.x <= T.x && p.y <= T.y;
	if (!bed) {
		a = shade8(a); b = shade8(b); c = shade8(c);
	}
	vec3 col = t < 0.5 ? mix(a, b, t / 0.5) : mix(b, c, (t - 0.5) / 0.5);
	if (cushion && nseg > 0) {
		vec2 q = p / px_per_cm;
		float d = 1e9;
		for (int i = 0; i < nseg; i++) {
			vec2 s0 = segs[i].xy, s1 = segs[i].zw;
			vec2 e = s1 - s0;
			float h = clamp(dot(q - s0, e) / max(dot(e, e), 1e-9), 0.0, 1.0);
			d = min(d, length(q - s0 - e * h));
		}
		d *= px_per_cm;
		if (d < face_px) {
			col = mix(face_cloth, face_top, d / face_px);
		} else {
			float u = clamp((cush_px - d) / max(cush_px - face_px, 1.0), 0.0, 1.0);   // 0 at the seam, 1 at the nose
			col = u < 0.75 ? mix(top_seam, top_nose, u / 0.75) : top_nose;
		}
		col = mix(col, vec3(1.0), 0.40 * clamp(1.05 - abs(d - face_px) * 1.9, 0.0, 1.0));   // nose highlight
		col = mix(col, vec3(0.0), 0.48 * clamp(1.0 - abs(d - cush_px) + 0.0, 0.0, 1.0));   // seam against the wood
	}
	if (bed) {
		// Lamp: radial gradient centre, r0 = TH * .1, r1 = TW * .62.
		float r0 = T.y * 0.1, r1 = T.x * 0.62;
		float s = clamp((length(p - T * 0.5) - r0) / (r1 - r0), 0.0, 1.0);
		vec4 lamp = s < 0.6 ? mix(vec4(1.0, 1.0, 0.941, 0.11), vec4(1.0, 1.0, 0.941, 0.02), s / 0.6)
				: mix(vec4(1.0, 1.0, 0.941, 0.02), vec4(0.0, 0.0, 0.0, 0.12), (s - 0.6) / 0.4);
		col = mix(col, lamp.rgb, lamp.a);
		// Soft inner cushion shadow, 8 px: .32 at the nose, .11 at 4 px, 0 at 8 px (each cushion separately).
		for (int k = 0; k < 4 && inside; k++) {
			float d = k == 0 ? p.y : k == 1 ? T.y - p.y : k == 2 ? p.x : T.x - p.x;
			if (d < 8.0) {
				float sa = d < 4.0 ? mix(0.32, 0.11, d / 4.0) : mix(0.11, 0.0, (d - 4.0) / 4.0);
				col *= 1.0 - sa;
			}
		}
		// Grounded ambient occlusion darkening inside the curved pocket throats
		if (nholes > 0) {
			vec2 q = p / px_per_cm;
			float ao = 0.0;
			for (int i = 0; i < nholes; i++) {
				float dh = length(q - hole_pos[i]) - hole_r[i];
				if (dh < 4.2) {
					ao = max(ao, 1.0 - smoothstep(-0.3, 4.2, dh));
				}
			}
			col *= 1.0 - 0.42 * ao * ao;
		}
	}
	// Cloth noise: per pixel black or white at alpha 0..13/255.
	vec2 cell = floor(mod(p, 128.0));
	float v = hash(cell) > 0.5 ? 1.0 : 0.0;
	float na = floor(hash(cell + 17.0) * 14.0) / 255.0;
	col = mix(col, vec3(v), na);
	ALBEDO = to_linear(col);
}
