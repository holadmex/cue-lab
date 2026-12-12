// Pool / snooker ball skin, matching cue-lab dist/ball-render.mjs albedo():
// pattern is evaluated in the ball's body frame (physics axes: x right, y down-screen, z into cloth),
// so setting the node's basis from the physics quaternion rolls the print exactly like the 2D game.
uniform vec3 base_colour : source_color = vec3(1.0);
uniform int kind = 0;          // 0 solid, 1 stripe, 2 cue (measle spots), 3 plain (snooker)
uniform int number = 0;        // 1..15, 0 = no number
uniform sampler2D numbers : hint_default_transparent, filter_linear_mipmap;
#ifdef POTTING
uniform float sink = 0.0;     // 0..1, app.mjs ballDraw sink
#endif

const vec3 IVORY = pow(vec3(248.0, 245.0, 233.0) / 255.0, vec3(2.2));  // sRGB -> linear
const vec3 INK = pow(vec3(20.0, 21.0, 25.0) / 255.0, vec3(2.2));  // sRGB -> linear
const vec3 SPOT = pow(vec3(212.0, 30.0, 36.0) / 255.0, vec3(2.2));  // sRGB -> linear
const vec3 RING = pow(vec3(214.0, 208.0, 190.0) / 255.0, vec3(2.2));  // sRGB -> linear
const float NUMBER_R = 0.43;
const float STRIPE = 0.52;

varying vec3 body;

void vertex() {
	// Godot model space -> physics body frame: (x, y, z)_phys = (X, Z, -Y)_godot
	body = vec3(VERTEX.x, VERTEX.z, -VERTEX.y);
}

void fragment() {
	vec3 b = normalize(body);
	float aa = clamp(0.7 * length(fwidth(b)), 0.0015, 0.08);
	vec3 c = IVORY;
	if (kind == 3) {
		c = base_colour;
	} else if (kind == 2) {
		vec3 a = abs(b);
		float m = max(a.x, max(a.y, a.z));
		float near = a.x == m ? length(b.yz) : (a.y == m ? length(b.xz) : length(b.xy));
		c = mix(c, SPOT, 1.0 - smoothstep(0.145 - aa, 0.145 + aa, near));
	} else {
		float colour = kind == 1 ? 1.0 - smoothstep(STRIPE - aa, STRIPE + aa, abs(b.y)) : 1.0;
		c = mix(c, base_colour, colour);
		float nz = sqrt(1.0 - NUMBER_R * NUMBER_R);
		float az = abs(b.z);
		float disc = smoothstep(nz - aa, nz + aa, az);
		if (disc > 0.0) {
			float edge = kind == 1 ? disc * (1.0 - smoothstep(nz + 0.018 - aa, nz + 0.018 + aa, az)) : 0.0;
			c = mix(c, IVORY, disc);
			c = mix(c, RING, edge * 0.5);
			if (number > 0) {
				float sx = b.z > 0.0 ? b.x : -b.x;
				vec2 f = vec2(sx / NUMBER_R * 0.5 + 0.5, -b.y / NUMBER_R * 0.5 + 0.5);
				if (f.x > 0.0 && f.x < 1.0 && f.y > 0.0 && f.y < 1.0) {
					vec2 cell = vec2(float(number % 4), float(number / 4));
					float ink = smoothstep(0.12, 0.55, texture(numbers, (cell + f) / 4.0).a) * disc;
					c = mix(c, INK, ink);
				}
			}
		}
	}
#ifdef POTTING
	// app.mjs ballDraw: ball at alpha (1 - sink), then a black disc at alpha (1 - sink)(.25 + .5 sink).
	// One blend_mix layer giving the same result: alpha = 1-(1-A)(1-B), colour scaled by A(1-B)/alpha.
	float A = 1.0 - sink;
	float B = A * (0.25 + 0.5 * sink);
	float a_all = 1.0 - (1.0 - A) * (1.0 - B);
	float k = a_all > 0.0 ? A * (1.0 - B) / a_all : 0.0;
	ALBEDO = c * k;
	ALPHA = a_all;
	ROUGHNESS = 0.12;
	SPECULAR = 0.6 * k;
	CLEARCOAT = k;
#else
	ALBEDO = c;
	ROUGHNESS = 0.12;
	SPECULAR = 0.6;
	CLEARCOAT = 1.0;
#endif
	CLEARCOAT_ROUGHNESS = 0.05;
}
