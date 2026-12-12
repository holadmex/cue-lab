// A ball dropping into a pocket (app.mjs ballDraw POT_ANIM): drawn over the table like the 2D canvas
// ball, shrinking, fading and darkening as it sinks.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx, blend_mix, depth_test_disabled, depth_draw_never;
#define POTTING
#include "res://shaders/ball.gdshaderinc"
