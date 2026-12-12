// Frame hardware, unlit: graphite mitred corner plates (pool) or cream leather pocket hoods (snooker).
// A linear gradient of up to 4 stops between g0 and g1, in canvas px of the pocket's mirrored frame.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec2 origin;
uniform vec2 flip = vec2(1.0);
uniform float S = 4.31;
uniform vec2 g0;
uniform vec2 g1;
uniform vec4 stops = vec4(0.0, 0.55, 1.0, 1.0);
uniform vec3 c0;
uniform vec3 c1;
uniform vec3 c2;
uniform vec3 c3;
uniform int n = 3;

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
	float t = clamp(dot(p - g0, g) / dot(g, g), 0.0, 1.0);
	vec3 col = t < stops.y ? mix(c0, c1, (t - stops.x) / (stops.y - stops.x))
			: (t < stops.z || n == 3) ? mix(c1, c2, clamp((t - stops.y) / (stops.z - stops.y), 0.0, 1.0))
			: mix(c2, c3, (t - stops.z) / (stops.w - stops.z));
	ALBEDO = lin(col);
}
