extends RefCounted
class_name Stage
## Lighting, environment and camera for a table scene (shared by the game and the preview).

## Adds environment + lights under parent. Returns nothing; the camera is made by frame_camera().
static func light(parent: Node, W: float, H: float) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#0d1a14")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.9, 0.85)
	e.ambient_light_energy = 0.35
	# Linear: unlit table paint (cloth, cushions) shows the app's exact sRGB colours.
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	# Reflections: a soft light-box sky so the glossy balls pick up a highlight.
	var sky := Sky.new()
	# 64 px reflection map: the balls look the same as at the default 256, and it saves ~18 MB of GPU memory.
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.55, 0.54, 0.5)
	sm.sky_horizon_color = Color(0.12, 0.16, 0.13)
	sm.ground_bottom_color = Color(0.02, 0.04, 0.03)
	sm.ground_horizon_color = Color(0.12, 0.16, 0.13)
	sm.sky_curve = 0.6
	sky.sky_material = sm
	e.sky = sky
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.environment = e
	parent.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-58, -32, 0)
	key.light_energy = 1.6
	key.shadow_enabled = false  # contact shadows are painted per ball (cheaper on phones)
	parent.add_child(key)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(W / 2, 160, H / 2)
	lamp.omni_range = 420
	lamp.light_energy = 0.9
	parent.add_child(lamp)

## Straight top-down with a real perspective camera (user picked option B, 2026-12-11): the board still faces
## the player square-on and plays like the flat 2D game, but the cushions and frame show their inner sides,
## so the table has depth. The whole frame fits inside `rect` (viewport pixels), centred there.
const FOV := 28.0

static func frame_camera(cam: Camera3D, viewport: Vector2, rect: Rect2, W: float, H: float, frame_w: float, _tilt_deg := 0.0) -> void:
	var span_w := W + 2 * frame_w
	var span_h := H + 2 * frame_w
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.fov = FOV
	# world units per screen pixel on the cloth, chosen so the frame fits the rect (4 % spare for the raised wood)
	var world_per_px := maxf(span_w / rect.size.x, span_h / rect.size.y) * 1.04
	var d := viewport.y * world_per_px / (2.0 * tan(deg_to_rad(FOV) / 2.0))
	cam.near = 1
	cam.far = d + 500
	cam.position = Vector3(W / 2, d, H / 2)
	cam.look_at(Vector3(W / 2, 0, H / 2), Vector3(0, 0, -1))
	# Screen up = table top (y = 0), screen right = table x, as in the 2D app.
	var off := rect.get_center() - viewport / 2
	cam.h_offset = -off.x * world_per_px
	cam.v_offset = off.y * world_per_px
