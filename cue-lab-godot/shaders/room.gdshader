// The room under the table, seen from above: a lamp pool of warm light centred on the table that falls off to
// dark corners, a faint carpet weave, and a soft drop shadow round the frame so the table stands off the floor.
// Coordinates are table cm (x along the length, y across), taken from the world position.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec2 table_size = vec2(254.0, 127.0);
uniform float frame_w = 9.0;        // wood beyond the cloth (cm)
uniform float corner_r = 6.0;
uniform vec3 floor_lit = vec3(0.205, 0.285, 0.235);   // under the lamp
uniform vec3 floor_dark = vec3(0.051, 0.098, 0.086);   // corners of the room = the HUD page colour, so they blend
uniform vec2 hud_edge = vec2(0.0, 0.0);   // power column width / header height as screen-UV, faded into
uniform float hud_edge_other = 0.0;       // opposite tool-rail column width as screen-UV
uniform float hud_side = -1.0;            // -1.0 = left power column, +1.0 = right power column
uniform vec3 lamp_tint = vec3(0.235, 0.205, 0.140);   // warm lamp light

varying vec3 wpos;

vec3 to_linear(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;
#else
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
#endif
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float rbox(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = wpos.xz;
	vec2 c = table_size * 0.5;
	// lamp pool: an ellipse a bit larger than the table
	vec2 d = (p - c) / (table_size * vec2(0.80, 1.00));
	float pool = exp(-dot(d, d) * 1.3);
	vec3 col = mix(floor_dark, floor_lit, pool);
	col += lamp_tint * pow(pool, 2.0) * 0.30;
	// faint carpet weave
	vec2 g = floor(p * 1.4);
	float weave = hash(g) * 0.5 + 0.5 * step(0.5, fract((p.x + p.y) * 0.7));
	col *= 0.94 + 0.09 * weave;
	// drop shadow: the lamp sits over the table, so the shadow spreads evenly, a touch further towards the bottom
	vec2 half_size = c + vec2(frame_w);
	float sd = rbox(p - c - vec2(0.0, 1.2), half_size, corner_r);
	float shade = 1.0 - smoothstep(-1.0, 12.0, sd);
	col *= 1.0 - 0.85 * shade * shade;
	// blend into the solid HUD panels (both left/right columns and header on top) with no seam
	float left_e = hud_side < 0.0 ? hud_edge.x : hud_edge_other;
	float right_e = hud_side < 0.0 ? hud_edge_other : hud_edge.x;
	float k = smoothstep(left_e, left_e + 0.05, SCREEN_UV.x) * smoothstep(right_e, right_e + 0.05, 1.0 - SCREEN_UV.x) * smoothstep(hud_edge.y, hud_edge.y + 0.06, SCREEN_UV.y);
	col = mix(floor_dark * (1.0 - 0.85 * shade * shade), col, k);
	ALBEDO = to_linear(col);
}
