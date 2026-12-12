extends Control
## Loading screen: the pool-room art with a bar that fills while the menu scene loads in the
## background and the sound banks finish building, then hands over to the menu.

const MENU := "res://scenes/menu/menu.tscn"
const BG := Color8(13, 25, 22)
var _shown := 0.0      # bar position (eased towards the real progress)
var _t := 0.0
var _bar: Control
var _done := false
const DIM := 0.75  # splash.png bakes in the same factor

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	RenderingServer.set_default_clear_color(BG)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.size = get_viewport_rect().size
	add_child(bg)
	# the pool-room picture as the loading art (user 2026-12-11), balls set to a real snooker layout;
	# splash.png is this same frame with an empty bar, so the start is one image
	var art := TextureRect.new()
	art.texture = preload("res://assets/art/loading.jpg")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.size = get_viewport_rect().size
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.modulate = Color(DIM, DIM, DIM)   # dimmed a bit behind the bar (user 2026-12-11)
	add_child(art)
	_bar = Control.new()
	_bar.size = Vector2(380, 12)
	_bar.draw.connect(_draw_bar)
	add_child(_bar)
	_layout()
	get_viewport().size_changed.connect(_layout)
	ResourceLoader.load_threaded_request(MENU)

# no logo on the loading screen; the bar sits in the centre (user 2026-12-11, matches splash.png)
func _layout() -> void:
	var v := get_viewport_rect().size
	_bar.position = (v - _bar.size) / 2

func _draw_bar() -> void:
	var s := _bar.size
	_bar.draw_style_box(_pill(Color(0, 0, 0, 0.45)), Rect2(Vector2.ZERO, s))
	if _shown > 0.001:
		_bar.draw_style_box(_pill(UI.GOLD), Rect2(Vector2.ZERO, Vector2(maxf(s.y, s.x * _shown), s.y)))

func _pill(c: Color) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = c
	b.set_corner_radius_all(6)
	b.anti_aliasing = true
	return b

func _process(dt: float) -> void:
	if _done:
		return
	_t += dt
	var p := []
	var status := ResourceLoader.load_threaded_get_status(MENU, p)
	var scene_part: float = 1.0 if status == ResourceLoader.THREAD_LOAD_LOADED else (p[0] if p.size() > 0 else 0.0)
	var sound_part := 1.0 if Sfx._ready_banks else minf(0.95, _t / 1.6)
	var target := 0.65 * scene_part + 0.35 * sound_part
	_shown = move_toward(_shown, target, dt * 1.6)
	_bar.queue_redraw()
	if status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		_done = true
		get_tree().change_scene_to_file(MENU)
	elif status == ResourceLoader.THREAD_LOAD_LOADED and Sfx._ready_banks and _shown >= 0.999 and _t > 0.5:
		_done = true
		get_tree().change_scene_to_packed(ResourceLoader.load_threaded_get(MENU))
