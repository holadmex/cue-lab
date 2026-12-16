extends Node3D
## Table preview / check scene. Racks the balls for a game, optionally plays a break with the
## native physics, and can save screenshots:
##   godot --path . res://scenes/table/preview.tscn -- game=eight shots=/tmp/out tilt=12
var table: Node3D
var cam: Camera3D
var frames: Array = []
var t := 0.0
var args := {}
var shot_times := [0.0, 0.35, 0.9, 2.0, 99.0]
var shot_i := 0
var playing := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var game: String = args.get("game", "eight")
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#0d1a14")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.9, 0.85)
	e.ambient_light_energy = 0.35
	# Reflections: a bright light-box sky so the glossy balls pick up a crisp highlight.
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
	if not args.has("nosky"): e.sky = sky
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = false
	env.environment = e
	add_child(env)
	table = Node3D.new()
	table.set_script(load("res://scenes/table/table3d.gd"))
	add_child(table)
	table.build(game, args.get("cloth", "baize"))
	var W: float = Phys.W
	var H: float = Phys.H
	# Overhead light box: key light slightly toward the player + soft fill.
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(float(args.get("pitch", "-58")), -32, 0)
	key.light_energy = 1.6
	key.shadow_enabled = false  # contact shadows are painted per ball (cheaper on phones)
	key.shadow_opacity = 0.85
	key.shadow_blur = 1.5
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 700
	add_child(key)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(W / 2, 160, H / 2)
	lamp.omni_range = 420
	lamp.light_energy = 0.9
	add_child(lamp)
	cam = Camera3D.new()
	add_child(cam)
	_frame_camera(float(args.get("tilt", "12")))
	var rack: Dictionary = Rules.make_rack(game)
	var cue: Dictionary = rack.cue
	cue.id = 0
	var objs: Array = rack.objects
	table.set_ball(cue)
	for o in objs:
		table.set_ball(o)
	if args.has("break"):
		var target := Vector2(W * (0.68 if game != "snooker" else 0.75), H / 2)
		var ang := rad_to_deg(atan2(target.y - cue.y, target.x - cue.x))
		var t0 := Time.get_ticks_usec()
		var r: Dictionary = Phys.simulate({"game": game, "cue": cue, "objects": objs, "angle": ang, "power": 92, "top": 0.1, "side": 0.0, "record": true})
		print("break simulated in %d us, %d frames, %d events, %.2f s" % [Time.get_ticks_usec() - t0, r.frames.size(), r.events.size(), r.duration])
		frames = r.frames
		playing = true

## Fits the whole table (with frame) on a landscape phone screen, looking down with a slight tilt.
func _frame_camera(tilt_deg: float) -> void:
	var W: float = Phys.W
	var H: float = Phys.H
	var span_w: float = W + 2 * table.frame_w + 4
	var span_h: float = H + 2 * table.frame_w + 4
	cam.fov = 32
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / vp.y
	var half_v := deg_to_rad(cam.fov / 2)
	var dist_h := (span_h / 2) / tan(half_v)
	var dist_w := (span_w / 2) / (tan(half_v) * aspect)
	var dist := maxf(dist_h, dist_w) * 1.1 * float(args.get("zoom", "1"))
	var tilt := deg_to_rad(tilt_deg)
	cam.position = Vector3(W / 2, dist * cos(tilt), H / 2 + dist * sin(tilt))
	var focus := Vector3(W / 2, 0, H / 2 + span_h * 0.035)
	if args.has("zoom"):
		focus = Vector3(W * 0.7, 0, H / 2)
		cam.position += focus - Vector3(W / 2, 0, H / 2)
	cam.look_at(focus, Vector3(0, 0, -1) if tilt_deg == 0 else Vector3.UP)

func _process(dt: float) -> void:
	if playing:
		t += dt if not args.has("shots") else 1.0 / 30.0
		var f = _frame_at(t)
		if f:
			for b in f.balls:
				var s: Dictionary = b.duplicate()
				if b.active == false and b.potTime != null and t - b.potTime < 0.35:
					s.sink = (t - b.potTime) / 0.35 * 3.0 * Phys.R
				table.set_ball(s)
	if args.has("shots"):
		if t >= shot_times[shot_i] or (not playing and Engine.get_process_frames() > 3):
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			var path := "%s/%s-%d.png" % [args.shots, args.get("game", "eight"), shot_i]
			img.save_png(path)
			print("saved ", path)
			shot_i += 1
			if not playing or shot_i >= shot_times.size() - 1:
				get_tree().quit()

func _frame_at(time: float):
	if frames.is_empty():
		return null
	for i in range(frames.size() - 1, -1, -1):
		if frames[i].t <= time:
			return frames[i]
	return frames[0]
