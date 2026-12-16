extends SubViewportContainer
## A small live 3D object that "pops out" of a menu tile (mockup B): pool balls with the real table ball
## shader, a gold trophy, or a cue. Own transparent world, slow idle turn.

var kind := "eight"          # eight | nine_five | trophy | three | cue
var _pivot: Node3D
var _t := 0.0
const TABLE := preload("res://scenes/table/table3d.gd")

static var _env: Environment

## One environment (and one small sky cubemap) shared by every prop: five separate skies cost ~100 MB of GPU memory.
static func _shared_env() -> Environment:
	if _env != null:
		return _env
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.9, 0.92, 0.88)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.85, 0.82, 0.72)
	sm.sky_horizon_color = Color(0.3, 0.32, 0.28)
	sm.ground_bottom_color = Color(0.05, 0.08, 0.06)
	sky.sky_material = sm
	e.sky = sky
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env = e
	return e

func setup(k: String, px: Vector2) -> void:
	kind = k
	stretch = true
	custom_minimum_size = px
	size = px
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.size = Vector2i(px)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = _shared_env()
	vp.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, -35, 0)
	key.light_energy = 1.5
	vp.add_child(key)
	var cam := Camera3D.new()
	cam.fov = 30
	var eye := Vector3(0, 0.6, 7.2)
	cam.transform = Transform3D(Basis.looking_at(Vector3(0, 0.15, 0) - eye), eye)
	vp.add_child(cam)
	_pivot = Node3D.new()
	vp.add_child(_pivot)
	match kind:
		"eight":
			_pivot.add_child(_ball(8, "eight", Vector3.ZERO, 1.45))
		"nine_five":
			_pivot.add_child(_ball(9, "eight", Vector3(-0.85, 0.05, 0), 1.0))
			_pivot.add_child(_ball(5, "eight", Vector3(0.95, -0.05, 0.2), 1.0))
		"three":
			# cue ball and the 3 side by side, not overlapping, so both read whole
			_pivot.add_child(_ball(0, "eight", Vector3(-1.02, -0.08, 0), 0.92))
			_pivot.add_child(_ball(3, "eight", Vector3(0.98, 0.08, 0), 1.02))
		"trophy":
			_trophy()
		"cue":
			_cue()
		"bag":
			_bag()

func _ball(id: int, game: String, pos: Vector3, r: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = r
	m.height = 2 * r
	m.radial_segments = 32
	m.rings = 16
	mi.mesh = m
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/ball.gdshader")
	mat.set_shader_parameter("numbers", preload("res://assets/ball_numbers.png"))
	mat.set_shader_parameter("base_colour", TABLE.ball_colour(id, game))
	var k := 2 if id == 0 else (1 if id > 8 else 0)
	mat.set_shader_parameter("kind", k)
	mat.set_shader_parameter("number", id if k <= 1 else 0)
	mi.material_override = mat
	mi.position = pos
	# Number facing the camera, tilted a touch like the mock.
	mi.rotation_degrees = Vector3(-90 + 18, -20, 0)
	return mi

func _gold(rough := 0.28) -> StandardMaterial3D:
	var g := StandardMaterial3D.new()
	g.albedo_color = Color("#f0c463")
	g.metallic = 0.55
	g.roughness = rough + 0.08
	g.metallic_specular = 0.8
	return g

func _trophy() -> void:
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("#1c1a17")
	dark.roughness = 0.4
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.5, 0.55, 1.1)
	base.mesh = bm
	base.material_override = dark
	base.position = Vector3(0, -1.25, 0)
	_pivot.add_child(base)
	var plate := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.7, 0.2, 0.02)
	plate.mesh = pm
	plate.material_override = _gold(0.4)
	plate.position = Vector3(0, -1.25, 0.56)
	_pivot.add_child(plate)
	var parts := [[0.42, 0.5, 0.18, -0.9], [0.12, 0.16, 0.6, -0.5], [0.95, 0.38, 1.05, 0.35]]
	for p in parts:
		var c := CylinderMesh.new()
		c.top_radius = p[0]
		c.bottom_radius = p[1]
		c.height = p[2]
		c.radial_segments = 40
		var mi := MeshInstance3D.new()
		mi.mesh = c
		mi.material_override = _gold()
		mi.position = Vector3(0, p[3], 0)
		_pivot.add_child(mi)
	for sx in [-1, 1]:
		var h := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 0.22
		t.outer_radius = 0.34
		h.mesh = t
		h.material_override = _gold()
		h.position = Vector3(sx * 0.95, 0.45, 0)
		h.rotation_degrees = Vector3(90, 0, 0)
		_pivot.add_child(h)

## Store: a cream shopping bag with a gold handle and a gold band.
func _bag() -> void:
	var paper := StandardMaterial3D.new()
	paper.albedo_color = Color("#f3dcae")
	paper.roughness = 0.55
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.75, 1.6, 0.8)
	body.mesh = bm
	body.material_override = paper
	body.position = Vector3(0, -0.35, 0)
	_pivot.add_child(body)
	var band := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(1.78, 0.2, 0.83)
	band.mesh = bb
	band.material_override = _gold()
	band.position = Vector3(0, 0.12, 0)
	_pivot.add_child(band)
	for z in [-0.18, 0.18]:
		var h := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.42
		tm.outer_radius = 0.52
		h.mesh = tm
		h.material_override = _gold()
		h.rotation_degrees = Vector3(90, 0, 0)
		h.position = Vector3(0, 0.45, z)
		_pivot.add_child(h)
	_pivot.rotation_degrees = Vector3(8, -24, 0)

func _cue() -> void:
	var parts := [[0.06, 0.06, 0.12, "#3a7bd5"], [0.065, 0.065, 0.25, "#efe9dc"], [0.07, 0.13, 3.3, "#e3c48e"], [0.135, 0.14, 0.12, "#d6dde4"], [0.14, 0.2, 2.2, "#2a2d33"]]
	var x := 0.0
	var holder := Node3D.new()
	holder.rotation_degrees = Vector3(0, 0, 18)
	holder.position = Vector3(2.9, 0, 0)
	_pivot.add_child(holder)
	for p in parts:
		var c := CylinderMesh.new()
		c.top_radius = p[0]
		c.bottom_radius = p[1]
		c.height = p[2]
		c.radial_segments = 24
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(p[3])
		mat.roughness = 0.3
		mat.clearcoat_enabled = true
		var mi := MeshInstance3D.new()
		mi.mesh = c
		mi.material_override = mat
		mi.rotation_degrees = Vector3(0, 0, 90)
		mi.position = Vector3(-(x + p[2] / 2), 0, 0)
		holder.add_child(mi)
		x += p[2]

func _process(dt: float) -> void:
	_t += dt
	if _pivot == null:
		return
	match kind:
		"trophy":
			_pivot.rotation.y = sin(_t * 0.7) * 0.5
		"cue":
			_pivot.rotation.x = sin(_t * 0.9) * 0.25
		"bag":
			_pivot.rotation.y = deg_to_rad(-24) + sin(_t * 0.7) * 0.35
		_:
			for c in _pivot.get_children():
				c.rotate_object_local(Vector3.UP, dt * 0.6)
	_pivot.position.y = sin(_t * 1.6) * 0.06
