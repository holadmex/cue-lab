extends Control
## End-of-frame card, ported from the app's #matchResult: dim radial backdrop, forest card with a brass
## edge, CONGRATULATIONS ribbon + trophy + the winner's avatar on a win, the opponent's avatar on a loss,
## "You win the frame!" / "<name> wins the frame", the level line, Play again (brass) and Home.
## On a win, party-popper confetti fires from both bottom corners then rains for ~5 s (app startConfetti).

const UI := preload("res://scenes/ui/ui.gd")
const AV := preload("res://core/avatars.gd")
const S := 2.25   # app CSS px -> viewport px
const BRASS := Color("#b39a68")
const BRASS_L := Color("#d9c498")
const CREAM := Color("#eae6db")
const TROPHY_SVG := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><defs><linearGradient id="tg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f3ead2"/><stop offset=".45" stop-color="#d9c498"/><stop offset="1" stop-color="#8f7746"/></linearGradient></defs><path d="M18 8h28v10c0 10-6 17-14 17S18 28 18 18Z" fill="url(#tg)"/><path d="M18 12H9c0 9 5 13 11 13M46 12h9c0 9-5 13-11 13" fill="none" stroke="#c5ab78" stroke-width="3.5"/><path d="M28 34h8v9h-8Z" fill="#b39a68"/><path d="M20 44h24l3 9H17Z" fill="url(#tg)"/><path d="M15 53h34v5H15Z" fill="#5b3a24"/><path d="M24 12l3 6M33 11v10" stroke="#ffffff88" stroke-width="2.5" stroke-linecap="round"/></svg>'
const CONFETTI := ["#d9c498", "#b39a68", "#eae6db", "#ffffff", "#5fd3a0", "#2f6b55", "#c5a35a", "#f3ead2"]

signal again
signal home

var won := false
var card: PanelContainer
var fx: Control
var trophy: TextureRect
var _parts: Array = []
var _t := 0.0
var _rained := 0
var _second := false
var line_label: Label

func set_line(t: String) -> void:
	line_label.text = t
	line_label.visible = t != ""

## info: {won, title, detail, avatar, reward?, line?, ribbon?, again_text?, no_home?, loss_ribbon?}
static func open(parent: Node, info: Dictionary) -> Control:
	var r: Control = load("res://scenes/game/result_card.gd").new()
	r.won = info.get("won", false)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(r)
	r._build(info)
	return r

func _build(info: Dictionary) -> void:
	# radial backdrop: #234b3dcc at 50% 38% -> #0b1613f2 at 72%
	var g := Gradient.new()
	g.set_color(0, Color("#234b3dcc"))
	g.set_color(1, Color("#0b1613f2"))
	g.set_offset(1, 0.72)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.38)
	gt.fill_to = Vector2(1.0, 0.38)
	gt.width = 256
	gt.height = 128
	var bg := TextureRect.new()
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	# confetti layer: above the backdrop, behind the card (app canvas under .result-card z-index 1)
	fx = Control.new()
	fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx.draw.connect(_draw_fx)
	add_child(fx)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	card = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#1c3b31")
	st.set_corner_radius_all(int(26 * S))
	st.set_border_width_all(4)
	st.border_color = BRASS if won else Color(1, 1, 1, 0.13)
	st.shadow_color = Color(BRASS, 0.3) if won else Color(0, 0, 0, 0.7)
	st.shadow_size = 50 if won else 40
	st.content_margin_left = 18 * S
	st.content_margin_right = 18 * S
	st.content_margin_top = 14 * S
	st.content_margin_bottom = 14 * S
	st.anti_aliasing = true
	card.add_theme_stylebox_override("panel", st)
	card.custom_minimum_size.x = 440 * S
	center.add_child(card)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", int(6 * S))
	card.add_child(box)

	if won or str(info.get("loss_ribbon", "")) != "":   # ribbon (hidden on a loss, like the app's .lost .result-ribbon; a tournament exit shows ELIMINATED)
		var rib := PanelContainer.new()
		var rs := StyleBoxFlat.new()
		rs.bg_color = BRASS_L if won else Color("#6b2a2a")
		rs.set_corner_radius_all(60)
		rs.content_margin_left = 18 * S
		rs.content_margin_right = 18 * S
		rs.content_margin_top = 5 * S
		rs.content_margin_bottom = 5 * S
		rs.shadow_color = Color(BRASS, 0.35)
		rs.shadow_size = 12
		rib.add_theme_stylebox_override("panel", rs)
		rib.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var rt := tr(str(info.get("ribbon", "CONGRATULATIONS")) if won else str(info.loss_ribbon))
		var ascii_only := true
		for ch_i in rt.length():
			if rt.unicode_at(ch_i) > 127:
				ascii_only = false
				break
		var rl := UI.label(" ".join(rt.split("")) if ascii_only else rt, int(12 * S), Color("#1e1404") if won else CREAM)
		rib.add_child(rl)
		box.add_child(rib)

	var hero := HBoxContainer.new()
	hero.alignment = BoxContainer.ALIGNMENT_CENTER
	hero.add_theme_constant_override("separation", int(10 * S))
	hero.custom_minimum_size.y = 74 * S
	box.add_child(hero)
	if won:
		var img := Image.new()
		img.load_svg_from_string(TROPHY_SVG, 62 * S / 64.0)
		trophy = TextureRect.new()
		trophy.texture = ImageTexture.create_from_image(img)
		trophy.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		trophy.custom_minimum_size = Vector2(62, 62) * S
		trophy.pivot_offset = Vector2(31, 62) * S
		hero.add_child(trophy)
		var tw := trophy.create_tween().set_loops()
		tw.tween_property(trophy, "scale", Vector2(1.06, 1.06), 0.8).set_trans(Tween.TRANS_SINE)
		tw.tween_property(trophy, "scale", Vector2.ONE, 0.8).set_trans(Tween.TRANS_SINE)
	var FO := preload("res://core/faceoff.gd")
	var av := _Avatar.new()
	var head_t: Texture2D = FO.head(str(info.get("char_id", ""))) if str(info.get("char_id", "")) != "" else null
	av.tex = head_t if head_t != null else AV.texture(str(info.get("avatar", "p0")), int(58 * S))
	av.ring = BRASS if won else Color(1, 1, 1, 0.27)
	av.custom_minimum_size = Vector2(58, 58) * S
	av.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not won:
		av.modulate = Color(0.9, 0.9, 0.9)
	hero.add_child(av)

	var title := UI.label(str(info.get("title", "Frame over")), int(26 * S), BRASS_L if won else Color("#f4faf8"))
	box.add_child(title)
	var detail := UI.label(str(info.get("detail", "")), int(12 * S), Color("#a9bdb3"), false)
	box.add_child(detail)
	# online: head to head with this friend, and a line for rematch / "left the game" news (app resultReward / resultLine)
	if str(info.get("reward", "")) != "":
		box.add_child(UI.label(str(info.reward), int(12 * S), BRASS_L, false))
	line_label = UI.label(str(info.get("line", "")), int(12 * S), CREAM, false)
	line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line_label.custom_minimum_size.x = 400 * S
	line_label.visible = line_label.text != ""
	box.add_child(line_label)

	var play := UI.button(str(info.get("again_text", "Play again")), "gold", int(15 * S), int(120 * S))
	var homeb := UI.button("Home", "dark", int(15 * S), int(120 * S))
	var hs := StyleBoxFlat.new()
	hs.bg_color = Color(CREAM, 0.1)
	hs.set_corner_radius_all(60)
	hs.set_border_width_all(2)
	hs.border_color = Color(BRASS, 0.33)
	hs.content_margin_top = 12
	hs.content_margin_bottom = 12
	for k in ["normal", "hover", "pressed"]:
		homeb.add_theme_stylebox_override(k, hs)
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		homeb.add_theme_color_override(k, CREAM)
	play.pressed.connect(func(): again.emit())
	homeb.pressed.connect(func(): home.emit())
	var row := UI.row([play] if info.get("no_home", false) else [play, homeb], int(10 * S))
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)

	# card pops in (app resultIn), backdrop fades (resFadeIn)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.32)
	card.pivot_offset = card.get_combined_minimum_size() / 2
	card.scale = Vector2(0.85, 0.85)
	card.create_tween().tween_property(card, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if won:
		_fire(1.0)
	set_process(won)

func _draw_fx() -> void:
	# confetti
	var fade := 1.0 if _t < 6.2 else maxf(0.0, (7.5 - _t) / 1.3)
	for p in _parts:
		var col: Color = Color(p.col, fade)
		fx.draw_set_transform(p.pos, p.rot)
		if p.ribbon:
			var pts := PackedVector2Array()
			for s in 15:
				pts.append(Vector2(sin(s * 0.9 + p.life * 8) * 4, s * 2.2 - 15) * 1.6)
			fx.draw_polyline(pts, col, 4.0)
		else:
			var h: float = p.h * absf(cos(p.life * 7 + p.phase))
			fx.draw_rect(Rect2(-p.w / 2, -h / 2, p.w, h), col)
	fx.draw_set_transform(Vector2.ZERO)

func _piece(pos: Vector2, vel: Vector2, i: int) -> Dictionary:
	return {pos = pos, vel = vel, rot = randf() * 6, vr = (randf() - 0.5) * 12,
		w = (5 + randf() * 6) * 1.8, h = (8 + randf() * 8) * 1.8, col = Color(CONFETTI[i % CONFETTI.size()]),
		ribbon = randf() < 0.22, phase = randf() * 6, life = 0.0}

func _fire(k: float) -> void:
	var w := get_viewport_rect().size.x
	var h := get_viewport_rect().size.y
	for side in [[0.0, -PI / 3.1], [w, -PI + PI / 3.1]]:
		for i in int(round(90 * k)):
			var a: float = side[1] + (randf() - 0.5) * 0.9
			var v := h * (1.9 + randf() * 1.3)
			_parts.append(_piece(Vector2(side[0], h), Vector2(cos(a), sin(a)) * v, i))

func _process(delta: float) -> void:
	var dt := minf(0.05, delta)
	_t += dt
	var w := size.x
	var h := size.y
	var gravity := h * 1.6
	var terminal := h * 0.28
	if not _second and _t > 0.65:
		_second = true
		_fire(0.7)
	if _t < 5.2:
		var due := int(_t * 38)
		while _rained < due:
			_parts.append(_piece(Vector2(randf() * w, -12 - randf() * 20), Vector2((randf() - 0.5) * w * 0.05, terminal * (0.4 + randf() * 0.5)), _rained))
			_rained += 1
	for i in range(_parts.size() - 1, -1, -1):
		var p: Dictionary = _parts[i]
		p.life += dt
		p.vel.y += gravity * dt
		p.vel.x *= 1 - 1.5 * dt
		if p.vel.y > terminal:
			p.vel.y += (terminal - p.vel.y) * minf(1, 4 * dt)
		p.pos += Vector2(p.vel.x * dt + sin(p.life * 5 + p.phase) * h * 0.06 * dt, p.vel.y * dt)
		p.rot += p.vr * dt
		if p.pos.y > h + 30:
			_parts.remove_at(i)
	if _t > 7.5:
		_parts.clear()
		set_process(false)
	fx.queue_redraw()

class _Avatar extends Control:
	var tex: Texture2D
	var ring := Color.WHITE
	func _draw() -> void:
		var r := size.x / 2
		var c := size / 2
		if ring.a > 0.5:
			draw_circle(c, r + 14, Color(ring, 0.25))
		draw_circle(c, r + 9, ring)
		if tex:
			draw_texture_rect(tex, Rect2(Vector2.ZERO, size), false)
