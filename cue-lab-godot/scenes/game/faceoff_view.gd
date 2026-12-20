extends Control
## The pre-match face-off (handshake video) and the tournament trophy ceremony (port of the app's playOverlayVideo,
## prod 1.0.13). A dark arena curtain, the video, the mode line on top and the two players' badges below.
## Without the video file (an iPhone build from GitHub carries no videos) it shows the two characters facing each
## other for a moment instead. Back on the phone ends it; it never holds a match up for long (max_ms).

const FO := preload("res://core/faceoff.gd")
const GOLD := Color("#e7c77a")

var done := Callable()
var _over := false
var _video: VideoStreamPlayer
var _curtain: ColorRect
var _skip_hint: Control
var _shown := 0.0
var max_s := 5.6

## info: src, flip, mode, left_name, left_char, right_name, right_char, max_ms, ceremony
static func play(parent: Node, info: Dictionary, on_done: Callable) -> Control:
	var v: Control = load("res://scenes/game/faceoff_view.gd").new()
	v.done = on_done
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(v)
	v._build(info)
	return v

var shown := {}   # what this face-off shows (tests: the player's current character)
func _build(info: Dictionary) -> void:
	shown = info.duplicate()
	max_s = float(info.get("max_ms", 5600)) / 1000.0
	var ceremony: bool = info.get("ceremony", false)
	_curtain = ColorRect.new()
	_curtain.color = Color("#05100c")
	_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_curtain)
	var vp := get_viewport().get_visible_rect().size
	var src: String = info.get("src", "")
	var path := FO.resolve(src)
	if path == "" and src != "":
		FO.fetch([src])   # iPhone: not downloaded yet - the stills this time, the video next time
	if path != "":
		_video = VideoStreamPlayer.new()
		if path.begins_with("user://"):
			var st := VideoStreamTheora.new()
			st.file = path
			_video.stream = st
		else:
			_video.stream = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		_video.expand = true
		# slight overscan (1.09x) inside the clipped view crops the bottom-right corner watermark cleanly
		var w := maxf(vp.x, vp.y * 16.0 / 9.0) * 1.09
		var h := w * 9.0 / 16.0
		_video.size = Vector2(w, h)
		_video.position = (vp - _video.size) / 2
		if info.get("flip", false) and not ceremony:
			_video.pivot_offset = _video.size / 2
			_video.scale = Vector2(-1, 1)
		_video.volume_db = 0.0 if App.sound_on else -80.0
		_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_video.finished.connect(finish)
		add_child(_video)
		_video.play()
	else:
		_still(info, vp)
	# the mode line on top (app #foMode)
	# translated first, then in capitals (capitals first made a text no language has: "8-BALL · 1 ON 1")
	var mode := UI.raw(UI.label(upper(tr(str(info.get("mode", "")))), 30, GOLD))
	UI.fit(mode, 760 - 60)   # "Campeão do torneio · Cerimônia do troféu": smaller, inside the pill (second review)
	# as wide as its words (up to 760): a fixed 760 px bar lay over the players' heads, the clips filling a wide
	# phone screen put them right under it (Victor–Amara, user 2026-12-17)
	var pill := UI.shell(mode, Color(0, 0, 0, .55), 30, 30, 10)
	pill.name = "ModePill"
	add_child(pill)
	pill.size = pill.get_combined_minimum_size()
	pill.position = Vector2((vp.x - pill.size.x) / 2, 26)
	# the players' badges below (app #foNames)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 60)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_badge(str(info.get("left_name", "You")), str(info.get("left_char", "alex"))))
	if not ceremony:
		var vs := UI.label("VS", 44, GOLD)
		row.add_child(vs)
		row.add_child(_badge(str(info.get("right_name", "Opponent")), str(info.get("right_char", "marcus"))))
	row.size = Vector2(vp.x, 120)
	row.position = Vector2(0, vp.y - 150)
	add_child(row)
	# Subtle tap-to-skip pill (essential on iOS which has no hardware Back button)
	_skip_hint = UI.shell(UI.label("Tap to skip ›", 22, Color(1, 1, 1, 0.85)), Color(0, 0, 0, 0.45), 22, 18, 8)
	_skip_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skip_hint.modulate.a = 0.0
	add_child(_skip_hint)
	# right edge 20 px in from the screen's, however long the words are ("Toque para pular ›" ran off it)
	_skip_hint.reset_size()
	_skip_hint.position = Vector2(vp.x - 20 - _skip_hint.get_combined_minimum_size().x, 28)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.42)

func _badge(name: String, c: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	var t := FO.head(c)
	if t != null:
		var r := TextureRect.new()
		r.texture = t
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.custom_minimum_size = Vector2(84, 84)
		h.add_child(r)
	var shown := shown_name(name)
	if shown.begins_with("🏆 "):
		# the cup on its own, a gap from the name (the emoji font ate the space: "🏆Victor", user 2026-12-17)
		var cup := UI.raw(UI.label("🏆", 34))
		cup.name = "Cup"
		cup.custom_minimum_size.x = 34   # the emoji font reports the cup narrower than it draws it: room for all of it
		cup.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		h.add_child(cup)
		shown = shown.trim_prefix("🏆 ")
	var who := UI.raw(UI.label(shown, 34))
	who.name = "Who"
	h.add_child(who)
	return UI.shell(h, Color(0, 0, 0, .55), 46, 22, 8)

## A player's name as written; the stand-in words for a player without a name are in the app's language.
static func shown_name(name: String) -> String:
	var cup := "🏆 " if name.begins_with("🏆 ") else ""
	var who := name.trim_prefix(cup)
	return cup + (TranslationServer.translate(who) if who in ["You", "Opponent", "Player", "Champion"] else who)

## No video: the two characters facing each other (or the winner with the cup) on the dark arena.
func _still(info: Dictionary, vp: Vector2) -> void:
	max_s = minf(max_s, 3.0)
	var ceremony: bool = info.get("ceremony", false)
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 80)
	box.size = Vector2(vp.x, vp.y * .7)
	box.position = Vector2(0, vp.y * .12)
	add_child(box)
	var pics: Array = [FO.preview(str(info.get("left_char", "alex")))]
	pics.append(FO.trophy() if ceremony else FO.preview(str(info.get("right_char", "marcus"))))
	for i in pics.size():
		if pics[i] == null:
			continue
		var r := TextureRect.new()
		r.texture = pics[i]
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.custom_minimum_size = Vector2(vp.y * .42, vp.y * .7)
		r.flip_h = i == 1 and not ceremony   # facing each other
		box.add_child(r)
		# Unrecorded actor pairs still get a moving introduction with their own portraits.
		# Do not substitute a video featuring a different person.
		r.modulate.a = 0.0
		r.pivot_offset = r.custom_minimum_size / 2
		r.scale = Vector2(.88, .88)
		var intro := r.create_tween().set_parallel(true)
		intro.tween_property(r, "modulate:a", 1.0, .5)
		intro.tween_property(r, "scale", Vector2.ONE, 1.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _gui_input(event: InputEvent) -> void:
	if _over or _shown < 0.6:
		return
	if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		accept_event()
		finish()

func _process(dt: float) -> void:
	_shown += dt
	if _skip_hint != null and _shown >= 1.0 and _skip_hint.modulate.a < 1.0:
		_skip_hint.modulate.a = minf(1.0, _skip_hint.modulate.a + dt * 2.5)
	if not _over and _shown >= max_s:
		finish()

## The end (video over, time up, or Back): fade out, then the match starts.
func finish() -> void:
	if _over:
		return
	_over = true
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.42)
	tw.tween_callback(func():
		if _video != null:
			_video.stop()
			_video.stream = null
		var d := done
		done = Callable()
		queue_free()
		if d.is_valid():
			d.call())

## Capitals for the app's language: Turkish "i" is "İ" ("Final" is "FİNAL"), which to_upper() does not know.
static func upper(t: String) -> String:
	return (t.replace("i", "İ") if App.I18n.active == "tr" else t).to_upper()
