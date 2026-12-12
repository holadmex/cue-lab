// Soft contact shadow under a ball, same two layers as dist/ball-render.mjs paintShadow():
// tight ambient occlusion right under the ball + a softer cast shadow away from the lamp.
// Drawn on a quad lying on the cloth; UV (0..1) spans 3.2 R around the ball centre.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform float strength = 1.0;

float layer(vec2 p, vec2 c, vec2 scale, float r0, float r1, float a0, float amid) {
	float d = length((p - c) / scale);
	float t = clamp((d - r0) / (r1 - r0), 0.0, 1.0);
	// gradient stops 0 -> .68/.55 -> 1 as in the canvas version
	return d < r0 ? a0 : mix(mix(a0, amid, smoothstep(0.0, 0.6, t)), 0.0, smoothstep(0.6, 1.0, t));
}

void fragment() {
	vec2 p = (UV - 0.5) * 3.2;   // in ball radii, x right, y down-screen
	float ao = layer(p, vec2(0.06, 0.08), vec2(1.0), 0.12, 1.04, 0.52, 0.22);
	float cast = layer(p, vec2(0.24, 0.34), vec2(1.1, 0.92), 0.18, 1.22, 0.38, 0.18);
	float a = 1.0 - (1.0 - ao) * (1.0 - cast);
	ALBEDO = vec3(0.0);
	ALPHA = a * strength;
}
