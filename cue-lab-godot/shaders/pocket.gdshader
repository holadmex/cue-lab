// Pocket, unlit (design sheet "Original Pro"): pitch-black drop well with a soft rubber-wall gradient and a
// matte-black moulded rubber guide wrapped round the rail side of the hole. Sizes in app canvas px in the
// pocket's own mirrored frame (origin at the pocket point, +x/+y toward the table).
//   layer 0: well (disc under the hole)        layer 1: rubber guide (over the frame)
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

uniform int layer = 0;
uniform vec2 origin;
uniform vec2 flip = vec2(1.0);
uniform float S = 4.31;
uniform vec2 hole;
uniform float hr = 20.0;
uniform bool middle = false;
uniform float k = 0.56;                       // design px -> canvas px
uniform vec3 rub0 = vec3(0.169, 0.180, 0.192);  // rubber stops (sRGB)
uniform vec3 rub1 = vec3(0.102, 0.110, 0.118);
uniform vec3 rub2 = vec3(0.047, 0.051, 0.055);

varying vec2 world;

vec3 lin(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;   // OpenGL writes unshaded ALBEDO straight to the sRGB screen
#else
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
#endif
}
vec4 over(vec4 dst, vec3 c, float a) {
	return vec4(c * a + dst.rgb * (1.0 - a), a + dst.a * (1.0 - a));
}
float ang(vec2 v, float from) {
	return from + mod(atan(v.y, v.x) - from, 6.2831853);
}
float stroke_arc(vec2 d, float r0, float w, float from, float to, bool round_caps) {
	float r = length(d);
	if (ang(d, from) <= to) return clamp(w * 0.5 - abs(r - r0) + 0.5, 0.0, 1.0);
	if (!round_caps) return 0.0;
	vec2 a = r0 * vec2(cos(from), sin(from));
	vec2 b = r0 * vec2(cos(to), sin(to));
	return clamp(w * 0.5 - min(length(d - a), length(d - b)) + 0.5, 0.0, 1.0);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = (world - origin) * flip * S;
	vec2 d = p - hole;
	float r = length(d);
	float from = middle ? 3.14159265 * 0.96 : 3.14159265 * 0.65;
	float to = middle ? 3.14159265 * 2.04 : 3.14159265 * 1.85;
	vec4 acc = vec4(0.0);
	if (layer == 0) {
		if (r > hr + 1.0) discard;
		// Radial gradient: inner circle (r*.1) shifted .25 r toward the table, outer circle r at the centre.
		vec2 toward = middle ? vec2(0.0, 1.0) : vec2(1.0, 1.0);
		vec2 f = hole + toward * hr * 0.25;
		vec2 e = hole - f;
		vec2 q = p - f;
		float r0 = hr * 0.1, dr = hr - r0;
		float A = dot(e, e) - dr * dr;
		float B = dot(q, e) + r0 * dr;
		float C = dot(q, q) - r0 * r0;
		float t = clamp((B - sqrt(max(0.0, B * B - A * C))) / A, 0.0, 1.0);
		vec3 col = t < 0.66 ? mix(vec3(0.0), vec3(0.020, 0.024, 0.027), t / 0.66)
				: t < 0.9 ? mix(vec3(0.020, 0.024, 0.027), vec3(0.086, 0.094, 0.102), (t - 0.66) / 0.24)
				: mix(vec3(0.086, 0.094, 0.102), vec3(0.141, 0.153, 0.165), (t - 0.9) / 0.1);
		acc = vec4(col, 1.0);
		acc = over(acc, vec3(0.0), 0.9 * clamp(1.1 * k - abs(r - hr) + 0.5, 0.0, 1.0));   // dark lip edge
		acc.a = 1.0 - smoothstep(hr + 0.4, hr + 1.0, r);
	} else {
		float gw = 0.24 * hr;
		float cover = stroke_arc(d, hr + gw * 0.5, gw, from, to, true);
		if (cover > 0.0) {
			float t = clamp((r - (hr - 1.0)) / (gw + 1.0), 0.0, 1.0);
			vec3 col = t < 0.38 ? mix(rub2, rub0, t / 0.38) : t < 0.75 ? mix(rub0, rub1, (t - 0.38) / 0.37)
					: mix(rub1, vec3(0.031, 0.035, 0.039), (t - 0.75) / 0.25);
			acc = over(acc, col, cover);
		}
		float sheen = stroke_arc(d, hr + gw * 0.35, 1.6 * k, from + 0.12, to - 0.12, false);
		acc = over(acc, vec3(1.0), 0.22 * sheen);
		if (acc.a <= 0.001) discard;
		acc.rgb /= acc.a;
	}
	ALBEDO = lin(acc.rgb);
	ALPHA = acc.a;
}
