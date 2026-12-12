// Frame wood, unlit: the same gradient across every rail (light outer edge, body, darker by the cushion), faint satin grain lines, and a soft sheen line just inside the outer edge.
// Positions in app canvas px (UV * size_px); the cloth is (0, 0)..size_px, the frame reaches frame_px beyond.
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec2 size_px = vec2(965.2, 482.6);
uniform float frame_px = 34.0;
uniform float corner_px = 23.0;   // outer corner radius
uniform vec3 w0 = vec3(0.388, 0.235, 0.133);   // sRGB stops at 0, .08, .5, .92, 1
uniform vec3 w1 = vec3(0.286, 0.165, 0.090);
uniform vec3 w2 = vec3(0.208, 0.114, 0.059);
uniform vec3 w3 = vec3(0.275, 0.157, 0.082);
uniform vec3 w4 = vec3(0.129, 0.067, 0.031);

vec3 lin(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;   // OpenGL writes unshaded ALBEDO straight to the sRGB screen
#else
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
#endif
}
float hash(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

void fragment() {
	vec2 p = UV * size_px;
	vec2 T = size_px;
	float F = frame_px;
	// Same wood on all four rails: the shade goes across each rail (light outer edge -> body -> slightly
	// darker by the cushion), not down the whole frame, so the top and bottom rails match.
	vec2 cc = clamp(p, vec2(-F + corner_px), T + vec2(F - corner_px));
	float s = clamp((corner_px - length(p - cc)) / F, 0.0, 1.0);   // 0 at the outer edge, 1 at the cloth
	vec3 col = s < 0.1 ? mix(w0, w1, s / 0.1) : s < 0.6 ? mix(w1, w2, (s - 0.1) / 0.5) : mix(w2, w3, (s - 0.6) / 0.4);
	// Grain: thin dark wavy lines across the frame (canvas: 55 lines, alpha .14, 1..2.8 px).
	float y = p.y + 1.4 * sin(p.x * 0.0164 + floor(p.y / 7.0));
	float row = floor(y / 2.6);
	float on = step(0.82, hash(row)) * (0.55 + 0.45 * hash(row + 7.0));
	col = mix(col, vec3(0.063, 0.024, 0.016), 0.14 * on);
	// Sheen: rgba(255,235,210,.22), 1.3 px wide, 1.1 px inside the rounded outer edge.
	vec2 c = clamp(p, vec2(-F + corner_px), T + vec2(F - corner_px));
	float dist_out = corner_px - length(p - c);   // distance inside the rounded outer edge
	col = mix(col, vec3(1.0, 0.922, 0.824), 0.22 * clamp(1.0 - abs(dist_out - 1.1) / 0.65, 0.0, 1.0));
	ALBEDO = lin(col);
}
