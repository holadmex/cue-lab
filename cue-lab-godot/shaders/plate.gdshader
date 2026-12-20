// Frame hardware: brushed satin metallic pocket plates with subtle diamond-knurled wing grip texture
// and bright inner pocket collar bevel (pool corner/side castings & snooker brass castings).
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec2 origin;
uniform vec2 flip = vec2(1.0);
uniform float S = 4.31;
uniform vec2 hole = vec2(0.0);
uniform float hr = 20.0;
uniform vec2 g0;
uniform vec2 g1;
uniform vec4 stops = vec4(0.0, 0.55, 1.0, 1.0);
uniform vec3 c0;
uniform vec3 c1;
uniform vec3 c2;
uniform vec3 c3;
uniform int n = 3;
uniform float knurl_strength = 0.08;
uniform float sheen_strength = 0.18;

varying vec2 world;

vec3 lin(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;   // OpenGL writes unshaded ALBEDO straight to the sRGB screen
#else
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
#endif
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
void fragment() {
	vec2 p = (world - origin) * flip * S;
	vec2 g = g1 - g0;
	float t = clamp(dot(p - g0, g) / max(dot(g, g), 1e-4), 0.0, 1.0);
	vec3 col = t < stops.y ? mix(c0, c1, (t - stops.x) / max(stops.y - stops.x, 1e-4))
			: (t < stops.z || n == 3) ? mix(c1, c2, clamp((t - stops.y) / max(stops.z - stops.y, 1e-4), 0.0, 1.0))
			: mix(c2, c3, (t - stops.z) / max(stops.w - stops.z, 1e-4));

	// Directional brushed metal micro-lines + subtle specular ribbon
	float brush = sin((p.x * 0.65 - p.y * 0.65) * 2.1) * 0.5 + sin((p.x * 0.25 + p.y * 0.9) * 3.4) * 0.5;
	col *= 1.0 + brush * 0.032;
	float r_u = (t - 0.34) * 4.2;
	float ribbon = exp(-(r_u * r_u));
	col += vec3(sheen_strength * ribbon);

	// Procedural diamond-knurled wing texture away from the inner pocket collar (inspired by UK pocket casting)
	float r_hole = length(p - hole);
	float wing_mask = smoothstep(hr * 1.18, hr * 1.48, r_hole);
	if (knurl_strength > 0.001 && wing_mask > 0.01) {
		float d1 = abs(fract((p.x + p.y) * 0.19) - 0.5) * 2.0;
		float d2 = abs(fract((p.x - p.y) * 0.19) - 0.5) * 2.0;
		float ridge = smoothstep(0.18, 0.85, min(d1, d2));
		float diamond = mix(0.84, 1.16, ridge);
		// Slight metallic facet sparkle along diagonal ridges
		col *= mix(1.0, diamond, knurl_strength * wing_mask * 4.2);
	}

	// Crisp raised metallic inner collar bevel hugging the pocket opening
	float c_u = (r_hole - (hr * 1.12)) / 2.2;
	float collar = exp(-(c_u * c_u));
	col = mix(col, min(vec3(1.0), col * 1.25 + vec3(0.16)), collar * 0.65);

	ALBEDO = lin(clamp(col, 0.0, 1.0));
}
