extends Control
## In-game HUD, same layout as the current app's play screen: top bar (title, status, counts, buttons),
## pull-and-release power bar on the left, SPIN / GUIDE / BANK on the right.
signal pull_started
signal pull_changed(f: float)     # 0..1 share of the pull length
signal pull_released
signal pull_cancelled
signal spin_changed(top: float, side: float)
signal guide_toggled(on: bool)
signal bank_toggled(on: bool)
signal undo_pressed
signal practice_pressed(game: String)
signal leave_pressed
signal tray_add(id: int)
signal tray_remove
signal tray_close
signal settings_pressed
signal nominate_pressed
signal push_out_pressed
signal tcp_pressed
signal tcp_closed
signal contact_changed(a: float)
signal use_contact_pressed
signal emote_pressed(i: int)
signal panel_opened(panel: Control)
signal practice_open
signal coach_toggled(on: bool)

const EMOTES := ["👍", "😀", "😢", "❤️", "😂", "🤣", "😮", "👏", "😡", "🙌", "🏃", "😎"]   # 12 balanced emojis (4×3)
const BallIcon := preload("res://scenes/game/ball_icon.gd")
const AV := preload("res://core/avatars.gd")
const FO := preload("res://core/faceoff.gd")
const MENU := preload("res://scenes/menu/menu.gd")

const GOLD := Color("#e7c77d")
const PANEL := Color("#10241b")
const EDGE := Color("#2c4a3b")
const TEXT := Color("#e9f2ec")
const DIM := Color("#9fb8ab")

var top_bar: PanelContainer
var title: Label
var subtitle: Label
var status_game: Label
var status_msg: Label
var potted: Label
var shots_label: Label
var power_bar: Control
var power_pct: Label
var _power_back: ColorRect
var _power_col: VBoxContainer
var spin_button: Button
var guide_button: Button
var bank_button: Button
var spin_panel: Control
var spin_pad: Control
var spin_ring: Control
var mini_spin: Control
var top_slider: HSlider
var side_slider: HSlider
var top_ruler_mark: Control
var side_ruler_mark: Control
var top_out: Label
var side_out: Label
var _syncing := false
var undo_button: Button
var tray: PanelContainer
var tray_remove_button: Button
var practice_button: Button
var toast_label: Label
var names_box: VBoxContainer
var match_box: HBoxContainer
var human_chip: PlayerChip
var cpu_chip: PlayerChip
var clock: ShotClock
var nominate_button: Button
var push_button: Button
var settings_button: Button
var tcp_button: Button
var rail_panel: PanelContainer
var _rail_back: ColorRect
var react_button: Button
var tcp_panel: PanelContainer
var tcp_pad: Control
var tcp_title: Label
var tcp_result: Label
var tcp_use: Button
var tcp_view := {}           # what the TCP pad shows: {ball, angle, arrows, review, game}
var emote_panel: PanelContainer
var _foul_until := 0.0
var pill_box: PanelContainer
var pill_wrap: CenterContainer
var match_gap: Control
var pill_ring: Control
var game_message := ""        # the rules' message; a toast takes its place while it shows (app: one message at a time)
var toast_text := ""
var miss_tag: PanelContainer
var miss_label: Label
var tray_room := 0.0
var tag_box: PanelContainer   # bank guide tag (Pull to 45 % …)
var tag_label: Label
var power_win = null
# COACH (coach.gd): rail button, plan card on the wooden rail, target marks on the power bar and spin ball.
var coach_button: Button
var coach_badge: Label   # app #coach data-credits: ×3 / PRO
var coach_card: PanelContainer
var coach_text: RichTextLabel
var coach_power := -1.0        # plan power (0..100), -1 when COACH shows none
var coach_band = null           # [lo, hi]: the pulls whose leave still holds (COACH's frame), null when none
var coach_power_ok := false
var coach_spin = null          # [top, side] of the plan, or null
var _coach_marks: Array = []   # label pool for words on the table (AIM HERE, WHITE STOPS HERE...)
var pot_left: PotRack          # potted balls beside the table (app #potRackLeft / #potRackRight)
var pot_right: PotRack           # [min, max] bank power window shown on the power bar          # Clear table: the strip under the table that holds the ball tray

var pull := 0.0
var _bar_pull := 0.0   # what the bar draws: the pull, then easing back to 0 after a release
var _cancel_snap := false
var _cancel_t := 0.0
var _cancel_from := 0.0
var _striking := false
var charging := false
var power_enabled := true
var cue_skin := "oak"
var _cancel_preview := false
var _strike_dur := 0.12
var _strike_t := 0.0
var _strike_from_pull := 0.0
var _flash_t := 0.0
var _pull_hist: Array = []   # [[ticks_ms, pull], ...] for 45 ms lift-off stabilizer
var _last_buzz_band := -1
var _was_coach_ok := false
var _charge_start := 0.0
var top := 0.0
var side := 0.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_top_bar()
	_build_power_bar()
	_build_right_column()
	_build_spin_panel()
	_build_tcp_panel()
	_build_emote_panel()
	pot_left = PotRack.new()
	pot_right = PotRack.new()
	for r in [pot_left, pot_right]:
		r.visible = false
		add_child(r)
		move_child(r, 1)
	# Why the aimed shot misses: a small tag beside the end of the aim line (app draw(), realMiss)
	miss_tag = PanelContainer.new()
	var ms := StyleBoxFlat.new()
	ms.bg_color = Color("#0b1410d9")
	ms.set_corner_radius_all(22)
	ms.content_margin_left = 16
	ms.content_margin_right = 16
	ms.content_margin_top = 4
	ms.content_margin_bottom = 4
	miss_tag.add_theme_stylebox_override("panel", ms)
	miss_label = _label("", 24, Color("#ff9b8a"))
	miss_tag.add_child(miss_label)
	miss_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	miss_tag.visible = false
	add_child(miss_tag)
	move_child(miss_tag, 1)
	tag_box = PanelContainer.new()
	tag_box.add_theme_stylebox_override("panel", ms.duplicate())
	tag_label = _label("", 26)
	tag_box.add_child(tag_label)
	tag_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_box.visible = false
	add_child(tag_box)
	move_child(tag_box, 1)

## Area of the screen left for the table (between the bars), in viewport pixels.
func table_rect() -> Rect2:
	var vp := get_viewport_rect().size
	var right_p := App.power_side == "right"
	var left_m := 210.0 if right_p else 230.0
	var right_m := 230.0 if right_p else 210.0
	return Rect2(Vector2(left_m, 96), Vector2(vp.x - left_m - right_m, vp.y - 96 - 8 - tray_room))

func _style(bg: Color, radius := 18, border := EDGE) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(2)
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

func _label(text: String, size: int, col := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

func _button(text: String, size := 28) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_stylebox_override("normal", _style(Color("#183326")))
	b.add_theme_stylebox_override("hover", _style(Color("#1f4031")))
	b.add_theme_stylebox_override("pressed", _style(Color("#2a5541"), 18, GOLD))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE
	return b

func _build_top_bar() -> void:
	top_bar = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0c1c15")
	sb.border_color = EDGE
	sb.border_width_bottom = 2
	sb.content_margin_left = 24
	sb.content_margin_right = 78   # generous clearance from rounded phone corners & notches
	top_bar.add_theme_stylebox_override("panel", sb)
	top_bar.position = Vector2.ZERO
	top_bar.custom_minimum_size = Vector2(get_viewport_rect().size.x, 88)
	get_viewport().size_changed.connect(func(): top_bar.custom_minimum_size.x = get_viewport_rect().size.x)
	add_child(top_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	top_bar.add_child(row)
	var names := VBoxContainer.new()
	names_box = names
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	title = _label("CUE LAB", 30)
	subtitle = _label("PRACTICE", 18, DIM)
	title.visible = false
	subtitle.visible = false
	var logo := TextureRect.new()
	logo.texture = load("res://assets/art/logo-round.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(70, 70)
	names.add_child(logo)
	names.add_child(title)
	names.add_child(subtitle)
	row.add_child(names)
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", _style(Color("#132a20"), 30))
	pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pr := HBoxContainer.new()
	pr.add_theme_constant_override("separation", 20)
	status_game = _label("8-BALL PRACTICE", 24, DIM)
	status_game.visible = false
	status_msg = _label("Your break", 25, GOLD)
	status_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_msg.max_lines_visible = 2
	status_msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pr.add_child(status_game)
	pr.add_child(status_msg)
	pill.add_child(pr)
	pill_box = pill
	pill_wrap = CenterContainer.new()
	pill_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pill.custom_minimum_size = Vector2(560, 60)
	pill_wrap.add_child(pill)
	row.add_child(pill_wrap)
	match_gap = Control.new()
	match_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match_gap.visible = false
	row.add_child(match_gap)
	# Quick Play: players either side of the shot clock (app #matchHUD)
	match_box = HBoxContainer.new()
	match_box.add_theme_constant_override("separation", 14)
	match_box.alignment = BoxContainer.ALIGNMENT_CENTER
	human_chip = PlayerChip.new()
	cpu_chip = PlayerChip.new()
	cpu_chip.right = true
	clock = ShotClock.new()
	clock.custom_minimum_size = Vector2(66, 66)
	var clock_wrap := CenterContainer.new()
	clock_wrap.add_child(clock)
	match_box.add_child(human_chip)
	match_box.add_child(clock_wrap)
	match_box.add_child(cpu_chip)
	match_box.visible = false
	add_child(match_box)
	potted = _label("0 / 15  POTTED", 26)
	shots_label = _label("0  SHOTS", 26)
	row.add_child(potted)
	row.add_child(shots_label)
	nominate_button = _button("Nominate ball", 24)
	nominate_button.pressed.connect(func(): nominate_pressed.emit())
	push_button = _button("Push out", 24)
	push_button.toggle_mode = true
	push_button.pressed.connect(func(): push_out_pressed.emit())
	for b in [nominate_button, push_button]:
		var gold := _style(Color("#d4b878"), 18, Color("#c5a35a"))
		b.add_theme_stylebox_override("normal", gold)
		b.add_theme_stylebox_override("hover", gold)
		b.add_theme_stylebox_override("pressed", _style(Color("#f0dca8"), 18, Color("#fff3cf")))
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(c, Color("#1e1404"))
		b.visible = false
		b.custom_minimum_size = Vector2(0, 64)
		row.add_child(b)
	var leave := _button("Leave")
	leave.pressed.connect(func(): leave_pressed.emit())
	var undo := _button("↶")
	undo.pressed.connect(func(): undo_pressed.emit())
	var practice := _button("Practice mode")
	practice.pressed.connect(func(): practice_open.emit())
	undo_button = undo
	practice_button = practice
	settings_button = _button("", 28)
	settings_button.custom_minimum_size = Vector2(68, 64)
	settings_button.add_theme_stylebox_override("normal", _style(Color("#1f4233"), 18, Color("#3a6e59")))
	var gear = MENU.Icon.new()
	gear.kind = "gear"
	gear.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gear.position = Vector2(7, 5)
	gear.size = Vector2(54, 54)
	settings_button.add_child(gear)
	settings_button.pressed.connect(func(): settings_pressed.emit())
	for b in [leave, undo, practice]:
		b.custom_minimum_size = Vector2(0, 64)
		row.add_child(b)
	row.add_child(settings_button)
	# Foul: a blinking ring round the message box (replaces the app's separate foul notice, user 2026-12-11)
	pill_ring = Control.new()
	pill_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill_ring.visible = false
	pill_ring.draw.connect(func():
		var st := StyleBoxFlat.new()
		st.draw_center = false
		st.set_corner_radius_all(38)
		st.set_border_width_all(5)
		st.border_color = Color("#ff8a5c")
		st.shadow_color = Color(1, 0.45, 0.3, 0.45)
		st.shadow_size = 12
		pill_ring.draw_style_box(st, Rect2(Vector2.ZERO, pill_ring.size)))
	add_child(pill_ring)
	get_viewport().size_changed.connect(_layout_match)

## Power bar: a cue drawn upright in a rounded slot; pull the finger down and release to shoot.
func _build_power_bar() -> void:
	# solid page colour behind the power column, so the cue stick slides under it (the app's table canvas ends here)
	_power_back = ColorRect.new()
	_power_back.color = Color8(13, 25, 22)
	_power_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_power_back.position = Vector2(0, 86)
	_power_back.size = Vector2(224, get_viewport_rect().size.y)
	get_viewport().size_changed.connect(func(): _power_back.size.y = get_viewport_rect().size.y; _place_rail())
	add_child(_power_back)
	_power_col = VBoxContainer.new()
	_power_col.position = Vector2(40, 104)
	_power_col.size = Vector2(150, get_viewport_rect().size.y - 120)
	_power_col.add_theme_constant_override("separation", 8)
	add_child(_power_col)
	var col := _power_col
	power_pct = _label("0%", 30, GOLD)
	power_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(power_pct)
	power_bar = Control.new()
	power_bar.custom_minimum_size = Vector2(150, 0)
	power_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	power_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	power_bar.draw.connect(_draw_power)
	power_bar.gui_input.connect(_power_input)
	col.add_child(power_bar)
	var hint := _label("Pull & release", 22, DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)

func set_cue_skin(skin: String) -> void:
	cue_skin = skin
	if power_bar != null:
		power_bar.queue_redraw()

func cancel_pull() -> void:
	var prev_pull := pull if charging else _bar_pull
	charging = false
	_cancel_preview = false
	pull = 0.0
	if prev_pull > 0.02:
		_cancel_snap = true
		_cancel_t = 0.0
		_cancel_from = prev_pull
		_bar_pull = prev_pull
	else:
		_cancel_snap = false
		_bar_pull = 0.0
	_pull_hist.clear()
	_last_buzz_band = -1
	_was_coach_ok = false
	set_power_text(0)
	if power_bar != null:
		power_bar.queue_redraw()

func set_power_enabled(en: bool) -> void:
	power_enabled = en
	if _power_col != null:
		_power_col.modulate.a = 1.0
	if not en and charging:
		cancel_pull()
		pull_cancelled.emit()

func trigger_strike(dur: float, from_pull: float) -> void:
	_cancel_snap = false
	_striking = true
	_strike_dur = maxf(0.06, dur)
	_strike_t = 0.0
	_strike_from_pull = clampf(from_pull, 0.0, 1.0)
	_bar_pull = _strike_from_pull
	_flash_t = 0.14
	if power_bar != null:
		power_bar.queue_redraw()

func _draw_power() -> void:
	var r := Rect2(Vector2(36, 4), Vector2(78, power_bar.size.y - 8))
	var slot := StyleBoxFlat.new()
	slot.bg_color = Color("#091410")
	slot.border_color = Color("#ff5a52") if _cancel_preview else Color("#5a7768")
	slot.set_border_width_all(5)
	slot.set_corner_radius_all(28)
	power_bar.draw_style_box(slot, r)
	var inner := r.grow(-12)
	var cur_pull := pull if charging else _bar_pull
	var travel := inner.size.y * 0.78
	var vib := (sin(Time.get_ticks_msec() * 0.045) * 1.4 * clampf((cur_pull - 0.78) / 0.22, 0.0, 1.0)) if (charging and not _cancel_preview and cur_pull > 0.78) else 0.0
	var drop := cur_pull * travel
	var top_y := clampf(inner.position.y + drop, inner.position.y - 6.0, inner.end.y - 8.0)
	var cx := inner.get_center().x + vib
	# Subtle emerald-champagne tension backing (no fire orange/red, no drawn cords — elastic feel is in recoil).
	if _cancel_preview and cur_pull > 0.008:
		var fill_c := clampf(drop, 0.0, inner.size.y)
		power_bar.draw_rect(Rect2(inner.position.x + 2, inner.position.y, inner.size.x - 4, fill_c), Color(0.85, 0.24, 0.24, 0.34))
	elif cur_pull > 0.008:
		var fill_h := clampf(drop, 0.0, inner.size.y)
		var tension_col := Color(0.17, 0.48, 0.36, 0.16).lerp(Color(0.90, 0.78, 0.49, 0.28), clampf(cur_pull, 0.0, 1.0))
		power_bar.draw_rect(Rect2(inner.position.x + 2, inner.position.y, inner.size.x - 4, fill_h), tension_col)
		power_bar.draw_line(Vector2(inner.position.x + 3, top_y), Vector2(inner.end.x - 3, top_y), Color(0.95, 0.92, 0.78, 0.45), 2.0)
	# Full-height horizontal fine scale ticks (bolder at 25 / 50 / 75 %)
	for i in 20:
		var f := float(i + 1) / 20.0
		var y := inner.position.y + travel * f
		var major := (i + 1) % 5 == 0
		var half_w := 20.0 if major else 11.0
		power_bar.draw_line(Vector2(cx - half_w, y), Vector2(cx + half_w, y), Color(1, 1, 1, 0.24 if major else 0.11), 2.5 if major else 1.5)
	if power_win != null:
		# same travel as the cue: share of the pull length (the app's pullShare)
		var lo: float = pow(Phys.power_to_speed(maxf(0, power_win[0])) / Phys.power_to_speed(100), 1 / 1.35)
		var hi: float = pow(Phys.power_to_speed(maxf(0, power_win[1])) / Phys.power_to_speed(100), 1 / 1.35)
		var y0 := inner.position.y + lo * travel
		var y1 := inner.position.y + hi * travel
		power_bar.draw_rect(Rect2(inner.position.x + 2, y0, inner.size.x - 4, maxf(9.0, y1 - y0)), Color(122 / 255.0, 241 / 255.0, 173 / 255.0, 0.3))
		power_bar.draw_line(Vector2(inner.position.x + 2, y0), Vector2(inner.end.x - 2, y0), Color("#7af1ad"), 2)
		power_bar.draw_line(Vector2(inner.position.x + 2, maxf(y1, y0 + 9)), Vector2(inner.end.x - 2, maxf(y1, y0 + 9)), Color("#7af1ad"), 2)
	if coach_power >= 0 and coach_band != null:
		# COACH's frame round its pace, like the spin's target ring: any pull inside it leaves the white where COACH
		# wants it (owner 2026-12-24). Gold until the pull is in it, then green
		var blo: float = pow(Phys.power_to_speed(maxf(0, float(coach_band[0]))) / Phys.power_to_speed(100), 1 / 1.35)
		var bhi: float = pow(Phys.power_to_speed(maxf(0, float(coach_band[1]))) / Phys.power_to_speed(100), 1 / 1.35)
		var by0 := inner.position.y + blo * travel
		var by1 := inner.position.y + bhi * travel
		if by1 - by0 < 8.0:   # a narrow frame is drawn 8 px tall round its own middle, not past its top end (F60-5)
			var bm := (by0 + by1) / 2.0
			by0 = bm - 4.0
			by1 = bm + 4.0
		var bc := Color("#7be08f") if coach_power_ok else Color("#ffd76a")
		power_bar.draw_rect(Rect2(r.position.x + 2, by0, r.size.x - 4, by1 - by0), Color(bc, .16))
		power_bar.draw_rect(Rect2(r.position.x + 2, by0, r.size.x - 4, by1 - by0), Color(bc, .85), false, 2.0)
	if coach_power >= 0:
		# COACH's pace: a notch across the slot at that pull, gold until the pull matches, then green
		var share: float = pow(Phys.power_to_speed(maxf(0, coach_power)) / Phys.power_to_speed(100), 1 / 1.35)
		var y := inner.position.y + share * travel
		var cc := Color("#7be08f") if coach_power_ok else Color("#ffd76a")
		power_bar.draw_line(Vector2(r.position.x + 4, y), Vector2(r.end.x - 4, y), cc, 4)
		var f := ThemeDB.fallback_font
		var pct_str := power_text(coach_power, coach_band)
		var sw := f.get_string_size(pct_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var txt_x := (r.position.x - 6.0 - sw) if App.power_side == "right" else (r.end.x + 6.0)
		power_bar.draw_string(f, Vector2(txt_x, y + 7), pct_str, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 20, cc)
	# Equipped 3D cue stick (Oak / Carbon / Diamond) with glossy 3D highlight & light rim so every skin pops clearly
	var shaft_col := Color("#d4a56a")
	var shaft_hi := Color("#f0d4a8")
	var butt_col := Color("#5a361d")
	var butt_hi := Color("#8a5c3b")
	var ring_col := Color("#e6c27a")
	var tip_col := Color("#4f9cc4")
	var rim_col := Color(1.0, 1.0, 1.0, 0.22)
	match cue_skin:
		"carbon":
			shaft_col = Color("#5e6773"); shaft_hi = Color("#9ea9b7")
			butt_col = Color("#242b33"); butt_hi = Color("#576371")
			ring_col = Color("#e64c4c"); tip_col = Color("#5aa6c8")
			rim_col = Color(0.84, 0.90, 0.96, 0.34)
		"diamond":
			shaft_col = Color("#f4fbff"); shaft_hi = Color("#ffffff")
			butt_col = Color("#253c6b"); butt_hi = Color("#5c82c7")
			ring_col = Color("#bfe8ff"); tip_col = Color("#8ad7ff")
			rim_col = Color(0.85, 0.95, 1.0, 0.34)
	var w := 14.0
	var length := inner.size.y * 0.60
	var max_y := inner.end.y
	var draw_seg := func(y_start: float, seg_h: float, rect_w: float, col_s: Color, hi_col: Color) -> void:
		var y0 := maxf(inner.position.y, y_start)
		var y1 := minf(max_y, y_start + seg_h)
		if y1 > y0:
			var h_seg := y1 - y0
			power_bar.draw_rect(Rect2(cx - rect_w * 0.5 - 1.0, y0, rect_w + 2.0, h_seg), rim_col)
			power_bar.draw_rect(Rect2(cx - rect_w * 0.5, y0, rect_w, h_seg), col_s)
			# Glossy cylindrical sheen stripe down the left-center
			power_bar.draw_rect(Rect2(cx - rect_w * 0.28, y0, maxf(2.5, rect_w * 0.24), h_seg), Color(hi_col.r, hi_col.g, hi_col.b, 0.58))
	draw_seg.call(top_y, 7.0, w - 1.0, tip_col, tip_col.lightened(0.35))
	draw_seg.call(top_y + 7.0, 16.0, w, Color("#efede5"), Color.WHITE)
	draw_seg.call(top_y + 23.0, length, w + 1.0, shaft_col, shaft_hi)
	draw_seg.call(top_y + 23.0 + length, 10.0, w + 3.0, ring_col, ring_col.lightened(0.35))
	draw_seg.call(top_y + 33.0 + length, inner.size.y * 0.45, w + 4.0, butt_col, butt_hi)
	if _flash_t > 0.0:
		var fa := clampf(_flash_t / 0.14, 0.0, 1.0)
		power_bar.draw_circle(Vector2(cx, inner.position.y + 8.0), 22.0 * (1.2 - fa * 0.3), Color(1.0, 0.94, 0.68, 0.62 * fa))

func _power_input(e: InputEvent) -> void:
	if not power_enabled:
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			charging = true
			_cancel_preview = false
			_charge_start = e.position.y
			pull = 0.0
			_pull_hist.clear()
			_last_buzz_band = 0
			_was_coach_ok = false
			pull_started.emit()
		elif charging:
			charging = false
			var off_bar: bool = (e.position.x < -56.0) if App.power_side == "right" else (e.position.x > power_bar.size.x + 56.0)
			if off_bar or pull < 0.0394:
				cancel_pull()
				App.buzz(10)
				pull_cancelled.emit()
			else:
				# 45 ms lift-off stabilizer: keep peak pull just before thumb lift so power doesn't dip 3-5 %
				var now_ms := Time.get_ticks_msec()
				var stab := pull
				if pull >= 0.06:
					for s in _pull_hist:
						if now_ms - int(s[0]) <= 45 and float(s[1]) > stab and float(s[1]) - pull < 0.08:
							stab = float(s[1])
				if not is_equal_approx(stab, pull):
					pull = stab
					pull_changed.emit(pull)
				_cancel_preview = false
				_bar_pull = pull
				App.buzz(int(lerpf(12.0, 32.0, pull)))
				pull_released.emit()
			pull = 0.0
			_pull_hist.clear()
		power_bar.queue_redraw()
		accept_event()
	elif e is InputEventMouseMotion and charging:
		var inner_end := power_bar.size.y - 24.0
		var usable := maxf((power_bar.size.y - 40.0) * 0.48, (inner_end - 16.0) - _charge_start)
		pull = clampf((e.position.y - _charge_start) / maxf(usable, 80.0), 0.0, 1.0)
		var off_bar: bool = (e.position.x < -56.0) if App.power_side == "right" else (e.position.x > power_bar.size.x + 56.0)
		_cancel_preview = off_bar
		var now_ms := Time.get_ticks_msec()
		_pull_hist.append([now_ms, pull])
		if _pull_hist.size() > 8:
			_pull_hist.pop_front()
		var band := int(floor(pull / 0.25))
		if band != _last_buzz_band and not off_bar:
			_last_buzz_band = band
			if band > 0:
				App.buzz(9)
		if coach_power_ok and not _was_coach_ok and not off_bar:
			App.buzz(14)
		_was_coach_ok = coach_power_ok
		if off_bar:
			power_pct.text = "Cancel"
			power_pct.add_theme_color_override("font_color", Color("#ff746d"))
		else:
			power_pct.add_theme_color_override("font_color", GOLD)
		pull_changed.emit(pull)
		power_bar.queue_redraw()
		accept_event()

func set_power_text(p: float) -> void:
	if _cancel_preview and charging:
		power_pct.text = "Cancel"
		power_pct.add_theme_color_override("font_color", Color("#ff746d"))
		return
	power_pct.add_theme_color_override("font_color", GOLD)
	power_pct.text = power_text(p, coach_band if coach_power >= 0 and p > 0 else null)

func _build_right_column() -> void:
	# Opaque page-colour backing behind the tool-rail column so the 3D cue stick slides cleanly underneath.
	_rail_back = ColorRect.new()
	_rail_back.color = Color8(13, 25, 22)
	_rail_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rail_back.position = Vector2(get_viewport_rect().size.x - 204.0, 86.0)
	_rail_back.size = Vector2(204.0, get_viewport_rect().size.y)
	add_child(_rail_back)
	# One glass column with a raised cell per tool, like the home menu's right column.
	rail_panel = PanelContainer.new()
	var sb := UI.slab(Color("#16372bdd"), 46, 5, Color("#0b2219"))
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	rail_panel.add_theme_stylebox_override("panel", sb)
	rail_panel.position = Vector2(get_viewport_rect().size.x - 184, 150)
	add_child(rail_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	rail_panel.add_child(col)
	spin_button = _rail_button("SPIN", "")
	mini_spin = Control.new()
	mini_spin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mini_spin.position = Vector2(46, 10)
	mini_spin.size = Vector2(44, 44)
	mini_spin.draw.connect(func(): _draw_ball_face(mini_spin, false))
	spin_button.add_child(mini_spin)
	spin_ring = Control.new()
	spin_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spin_ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	spin_ring.draw.connect(_draw_spin_frame_ring)
	spin_button.add_child(spin_ring)
	guide_button = _rail_button("GUIDE", "guide")
	bank_button = _rail_button("BANK", "bank")
	guide_button.toggle_mode = true
	guide_button.button_pressed = true
	bank_button.toggle_mode = true
	tcp_button = _rail_button("TCP", "tcp")
	tcp_button.toggle_mode = true
	tcp_button.visible = false
	tcp_button.pressed.connect(func(): tcp_pressed.emit())
	react_button = _rail_button("REACT", "react")
	react_button.pressed.connect(func():
		emote_panel.visible = not emote_panel.visible
		if emote_panel.visible:
			spin_panel.visible = false
			if tcp_panel.visible:
				tcp_panel.visible = false
			emote_panel.reset_size()
			var vp_e := get_viewport_rect().size
			var tr_e := table_rect()
			var ex := maxf(rail_panel.position.x + rail_panel.size.x + 20.0, tr_e.position.x + 8.0) if App.power_side == "right" else minf(rail_panel.position.x - emote_panel.size.x - 20.0, tr_e.end.x - emote_panel.size.x - 8.0)
			ex = clampf(ex, tr_e.position.x + 8.0, maxf(tr_e.position.x + 8.0, tr_e.end.x - emote_panel.size.x - 8.0))
			var ey := clampf(react_button.global_position.y + (react_button.size.y - emote_panel.size.y) * 0.5, 96.0, maxf(96.0, vp_e.y - emote_panel.size.y - 12.0))
			emote_panel.position = Vector2(ex, ey))
	react_button.visible = false
	coach_button = _rail_button("COACH", "coach")
	coach_button.toggle_mode = true
	coach_button.toggled.connect(func(on): coach_toggled.emit(on))
	coach_badge = UI.label("", 19, Color("#1b1205"), true)
	coach_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coach_badge.position = Vector2(84, 4)
	coach_badge.size = Vector2(46, 24)
	var bsb := UI.slab(GOLD, 12, 0, GOLD)
	coach_badge.add_theme_stylebox_override("normal", bsb)
	coach_badge.visible = false
	coach_button.add_child(coach_badge)
	for b in [spin_button, guide_button, bank_button, tcp_button, react_button, coach_button]:   # COACH at the bottom (user 2026-12-11)
		col.add_child(b)
	_place_rail()
	spin_button.pressed.connect(func():
		spin_panel.visible = not spin_panel.visible
		if spin_panel.visible:
			if tcp_panel.visible:
				tcp_panel.visible = false
			if emote_panel != null and emote_panel.visible:
				emote_panel.visible = false
			panel_opened.emit(spin_panel))
	guide_button.toggled.connect(func(on): guide_toggled.emit(on))
	bank_button.toggled.connect(func(on): bank_toggled.emit(on))

## A raised cell like the menu column: icon on top, name under it; gold edge while the tool is on.
func _rail_button(text: String, icon: String) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.toggle_mode = false
	b.custom_minimum_size = Vector2(136, 100)
	var cell := UI.slab(Color("#1f4a39"), 22, 4, Color("#0b2219"))
	cell.shadow_size = 6
	cell.shadow_offset = Vector2(0, 3)
	var on := UI.slab(Color("#2a5c48"), 22, 2, GOLD)
	on.set_border_width_all(3)
	on.shadow_size = 8
	on.shadow_color = Color(0.85, 0.72, 0.4, 0.35)
	b.add_theme_stylebox_override("normal", cell)
	b.add_theme_stylebox_override("hover", cell)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_stylebox_override("disabled", cell)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if icon != "":
		var ic := RailIcon.new()
		ic.kind = icon
		ic.position = Vector2(50, 12)
		ic.size = Vector2(36, 36)
		b.draw.connect(func():
			if ic.lit != b.button_pressed:
				ic.lit = b.button_pressed
				ic.queue_redraw())
		b.add_child(ic)
	var l := UI.label(text, 21)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.position = Vector2(0, 58)
	l.size = Vector2(136, 30)
	b.add_child(l)
	return b

class RailIcon extends Control:
	var kind := "guide"
	var lit := false
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var col := Color("#e7c77d") if lit else Color("#e9f2ec")
		var c := size / 2
		var r := minf(size.x, size.y) / 2 - 2
		match kind:
			"guide":
				# dotted aim ring with its centre
				for i in 12:
					var a := TAU * i / 12.0
					draw_arc(c, r, a, a + TAU / 24.0, 4, col, 3.0, true)
				draw_circle(c, 3.5, col)
			"bank":
				# a path off the cushion: down-up-down with the rail on top
				draw_line(Vector2(2, 4), Vector2(size.x - 2, 4), col, 3.0, true)
				draw_polyline(PackedVector2Array([Vector2(4, size.y - 4), Vector2(c.x, 7), Vector2(size.x - 4, size.y - 4)]), col, 3.0, true)
				draw_circle(Vector2(size.x - 4, size.y - 4), 3.5, col)
			"tcp":
				# two arrows meeting at a contact point on a ball edge
				draw_arc(Vector2(c.x + r * 0.55, c.y), r * 0.6, 0, TAU, 24, col, 2.5, true)
				draw_line(Vector2(2, c.y), Vector2(c.x - 1, c.y), col, 3.0, true)
				draw_colored_polygon(PackedVector2Array([Vector2(c.x + 1, c.y), Vector2(c.x - 8, c.y - 6), Vector2(c.x - 8, c.y + 6)]), col)
				draw_circle(Vector2(c.x + 1, c.y), 3.0, Color("#ff5a4f"))
			"coach":
				# AI sparkle: a four-point star with a small one beside it
				var star := func(o: Vector2, k: float):
					var pts := PackedVector2Array()
					for i in 8:
						var a := -PI / 2 + i * PI / 4
						var rr := k if i % 2 == 0 else k * 0.28
						pts.append(o + Vector2(cos(a), sin(a)) * rr)
					draw_colored_polygon(pts, col)
				star.call(c + Vector2(-2, 2), r * 0.95)
				star.call(c + Vector2(r * 0.72, -r * 0.62), r * 0.38)
			"react":
				draw_arc(c, r, 0, TAU, 32, col, 3.0, true)
				draw_circle(c + Vector2(-r * 0.35, -r * 0.25), 2.6, col)
				draw_circle(c + Vector2(r * 0.35, -r * 0.25), 2.6, col)
				draw_arc(c + Vector2(0, r * 0.05), r * 0.5, 0.35, PI - 0.35, 12, col, 2.6, true)


## Cue ball spin panel (app.mjs #spinPanel, final style.css): compact and see-through so the felt shows, docked
## where it hides least of the shot. Drag the dot on the ball face or use the two thin brass rulers (cm of tip
## offset); Centre ball resets; × closes.
func _build_spin_panel() -> void:
	spin_panel = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(12 / 255.0, 25 / 255.0, 37 / 255.0, 0.48)
	st.border_color = Color("#bfe1d56b")
	st.set_border_width_all(2)
	st.set_corner_radius_all(34)
	st.content_margin_left = 22
	st.content_margin_right = 22
	st.content_margin_top = 14
	st.content_margin_bottom = 18
	st.shadow_color = Color(0, 0, 0, 0.25)
	st.shadow_size = 14
	spin_panel.add_theme_stylebox_override("panel", st)
	spin_panel.custom_minimum_size = Vector2(657, 0)
	spin_panel.visible = false
	spin_panel.z_index = 30
	add_child(spin_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	spin_panel.add_child(v)
	var head := HBoxContainer.new()
	var ht := _label("Cue ball spin", 29)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(ht)
	var x := _button("×", 28)
	x.custom_minimum_size = Vector2(56, 50)
	x.pressed.connect(func(): spin_panel.visible = false; panel_opened.emit(spin_panel))
	head.add_child(x)
	v.add_child(head)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 27)
	v.add_child(body)
	spin_pad = Control.new()
	spin_pad.custom_minimum_size = Vector2(243, 243)
	spin_pad.mouse_filter = Control.MOUSE_FILTER_STOP
	spin_pad.draw.connect(func(): _draw_ball_face(spin_pad, true))
	spin_pad.gui_input.connect(_spin_input)
	body.add_child(spin_pad)
	var rulers := VBoxContainer.new()
	rulers.add_theme_constant_override("separation", 18)
	rulers.alignment = BoxContainer.ALIGNMENT_CENTER
	rulers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(rulers)
	var r1 := _ruler("Draw / follow", 0)
	top_slider = r1[0]
	top_out = r1[1]
	top_ruler_mark = r1[3]
	rulers.add_child(r1[2])
	var r2 := _ruler("Left / right side spin", 1)
	side_slider = r2[0]
	side_out = r2[1]
	side_ruler_mark = r2[3]
	rulers.add_child(r2[2])
	top_slider.value_changed.connect(func(val): if not _syncing: _set_spin(val, side))
	side_slider.value_changed.connect(func(val): if not _syncing: _set_spin(top, val))
	var centre := _button("Centre ball", 22)
	centre.custom_minimum_size = Vector2(0, 50)
	centre.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	centre.pressed.connect(func(): _set_spin(0, 0))
	rulers.add_child(centre)
	spin_panel.reset_size()
	spin_panel.position = Vector2(get_viewport_rect().size.x - 185 - spin_panel.size.x, 117)

## Precision spin ruler with finger-friendly track + live green/gold COACH target zone marker.
func _ruler(title: String, axis: int) -> Array:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_label(title, 23))
	var out := _label("0.00 cm", 23, GOLD)
	row.add_child(out)
	box.add_child(row)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(340, 50)
	var sl := HSlider.new()
	sl.min_value = -2
	sl.max_value = 2
	sl.step = 0.05
	sl.value = 0
	sl.set_anchors_preset(Control.PRESET_FULL_RECT)
	sl.focus_mode = Control.FOCUS_NONE
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#3a594d")
	track.set_corner_radius_all(5)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var fill := track.duplicate()
	fill.bg_color = Color("#c5a35a")
	sl.add_theme_stylebox_override("slider", track)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)
	var thumb := _thumb_texture()
	sl.add_theme_icon_override("grabber", thumb)
	sl.add_theme_icon_override("grabber_highlight", thumb)
	holder.add_child(sl)
	var mark := Control.new()
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.set_anchors_preset(Control.PRESET_FULL_RECT)
	mark.draw.connect(func(): _draw_spin_ruler(mark, axis))
	holder.add_child(mark)
	box.add_child(holder)
	return [sl, out, box, mark]

func _draw_spin_ruler(c: Control, axis: int) -> void:
	var pad := 18.0
	var w := maxf(1.0, c.size.x - pad * 2.0)
	var cy := c.size.y * 0.5
	# Subtle scale ticks at -2, -1, 0, +1, +2 cm
	for v in [-2.0, -1.0, 0.0, 1.0, 2.0]:
		var vf: float = float(v)
		var x: float = pad + ((vf + 2.0) / 4.0) * w
		var h: float = 10.0 if vf == 0.0 else 5.0
		c.draw_line(Vector2(x, cy - h), Vector2(x, cy + h), Color(1, 1, 1, 0.35 if vf == 0.0 else 0.2), 2.0 if vf == 0.0 else 1.5)
	if coach_spin == null:
		return
	var target: float = clampf(float(coach_spin[axis]), -2.0, 2.0)
	var cur: float = top if axis == 0 else side
	var ok: bool = Coach.spin_axis_ok(cur, target)   # the card's word too (F3, second review)
	var col := Color("#7be08f") if ok else Color("#ffd76a")
	# the band: 0.3 either side, cut to the card's word (low below -0.15, middle within it, high above 0.15)
	var lo := target - 0.3
	var hi := target + 0.3
	if target < -0.15:
		hi = minf(hi, -0.1501)
	elif target > 0.15:
		lo = maxf(lo, 0.1501)
	else:
		lo = maxf(lo, -0.15)
		hi = minf(hi, 0.15)
	var x0 := pad + ((clampf(lo, -2.0, 2.0) + 2.0) / 4.0) * w
	var x1 := pad + ((clampf(hi, -2.0, 2.0) + 2.0) / 4.0) * w
	var xt := pad + ((target + 2.0) / 4.0) * w
	# Green/gold target zone band + vertical marker pin on the ruler
	c.draw_rect(Rect2(Vector2(x0, cy - 11.0), Vector2(maxf(8.0, x1 - x0), 22.0)), Color(col, 0.35), true)
	c.draw_rect(Rect2(Vector2(x0, cy - 11.0), Vector2(maxf(8.0, x1 - x0), 22.0)), col, false, 2.5)
	c.draw_line(Vector2(xt, cy - 16.0), Vector2(xt, cy + 16.0), col, 3.5)
	c.draw_circle(Vector2(xt, cy - 16.0), 4.5, col)

## The SPIN button blinks while COACH has a plan and the player's spin is off it (the walkthroughs say so).
func spin_blinks() -> bool:
	return coach_spin != null and not (Coach.spin_axis_ok(top, float(coach_spin[0])) and Coach.spin_axis_ok(side, float(coach_spin[1])))

func _draw_spin_frame_ring() -> void:
	if coach_spin == null or spin_ring == null:
		return
	var ok: bool = not spin_blinks()
	if ok and absf(float(coach_spin[0])) <= 0.15 and absf(float(coach_spin[1])) <= 0.15:
		return   # don't glow green when COACH wants centre ball and player is already at centre
	var a := 1.0 if ok else 0.30 + 0.70 * absf(sin(Time.get_ticks_msec() / 1000.0 * PI * 1.6))
	var col := Color("#7be08f") if ok else Color("#ffd76a")
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col, 0.14 if ok else 0.16 * a)
	sb.border_color = Color(col, a)
	sb.set_border_width_all(5)
	sb.set_corner_radius_all(22)
	sb.shadow_color = Color(col, 0.45 * a)
	sb.shadow_size = 12
	spin_ring.draw_style_box(sb, Rect2(Vector2.ZERO, spin_ring.size))

static var _thumb: ImageTexture
## 36 px white thumb with a crisp brass ring for easy finger dragging.
static func _thumb_texture() -> ImageTexture:
	if _thumb != null:
		return _thumb
	var n := 36
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n / 2.0, n / 2.0)
	for y in n:
		for xx in n:
			var d := Vector2(xx + .5, y + .5).distance_to(c)
			var a := clampf(17.0 - d, 0, 1)
			var col := Color.WHITE if d < 12.0 else Color("#c5a35a")
			img.set_pixel(xx, y, Color(col, a))
	_thumb = ImageTexture.create_from_image(img)
	return _thumb

## The ball face (app drawSpin): shaded white ball, dashed cross, red dot where the tip hits.
func _draw_ball_face(c: Control, big: bool) -> void:
	var sz := minf(c.size.x, c.size.y)
	var m := c.size / 2
	var r := sz * 0.42 if big else sz * 0.46
	for i in 14:
		var k := float(i) / 13.0
		var col := Color("#9baebf").lerp(Color("#e6edf0"), clampf(k / 0.65, 0, 1)).lerp(Color.WHITE, clampf((k - 0.65) / 0.35, 0, 1))
		c.draw_circle(m + Vector2(-r * 0.3, -r * 0.4) * k, r * (1.0 - k * 0.85), col)
	if big:
		var dc := Color(0.506, 0.584, 0.659, 0.34)
		var n := 12
		for i in n:
			var a := -r + 2 * r * i / n
			c.draw_line(m + Vector2(a, 0), m + Vector2(a + r / n, 0), dc, 1.5)
			c.draw_line(m + Vector2(0, a), m + Vector2(0, a + r / n), dc, 1.5)
	var R: float = Phys.R
	if coach_spin != null and big:
		# COACH's spin: a ring where the tip should strike, red until the dot sits in it, then green
		var ok: bool = Coach.spin_axis_ok(top, float(coach_spin[0])) and Coach.spin_axis_ok(side, float(coach_spin[1]))   # the card's words (F3)
		var cp := m + Vector2(coach_spin[1] / R * r, -coach_spin[0] / R * r)
		var cr := sz * 0.085
		c.draw_arc(cp, cr, 0, TAU, 32, Color(1, 1, 1, 0.8), sz * 0.05, true)
		c.draw_arc(cp, cr, 0, TAU, 32, Color("#1f9e48") if ok else Color("#e0141e"), sz * 0.03, true)
	var p := m + Vector2(side / R * r, -top / R * r)
	var dr := sz * (0.035 if big else 0.09)
	c.draw_circle(p, dr + 2, Color.WHITE)
	c.draw_circle(p, dr, Color("#e44f43"))

func _spin_input(e: InputEvent) -> void:
	if (e is InputEventMouseButton and e.pressed) or (e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT):
		var m := spin_pad.size / 2
		var r := minf(spin_pad.size.x, spin_pad.size.y) * 0.42
		var R: float = Phys.R
		_set_spin((m.y - e.position.y) / r * R, (e.position.x - m.x) / r * R)
		accept_event()

func _set_spin(t: float, s: float) -> void:
	var length := sqrt(t * t + s * s)
	var f := 2.0 / length if length > 2 else 1.0
	top = roundf(t * f * 100) / 100
	side = roundf(s * f * 100) / 100
	_sync_spin_ui()
	spin_changed.emit(top, side)

func reset_spin() -> void:
	top = 0
	side = 0
	_sync_spin_ui()

func _sync_spin_ui() -> void:
	spin_pad.queue_redraw()
	mini_spin.queue_redraw()
	if spin_ring != null:
		spin_ring.queue_redraw()
	if top_ruler_mark != null:
		top_ruler_mark.queue_redraw()
	if side_ruler_mark != null:
		side_ruler_mark.queue_redraw()
	_syncing = true
	top_slider.value = top
	side_slider.value = side
	_syncing = false
	var top_ok: bool = coach_spin != null and Coach.spin_axis_ok(top, float(coach_spin[0]))
	var side_ok: bool = coach_spin != null and Coach.spin_axis_ok(side, float(coach_spin[1]))
	top_out.text = ("%.2f cm ✓" if top_ok else "%.2f cm") % top
	side_out.text = ("%.2f cm ✓" if side_ok else "%.2f cm") % side
	top_out.add_theme_color_override("font_color", Color("#7be08f") if top_ok else GOLD)
	side_out.add_theme_color_override("font_color", Color("#7be08f") if side_ok else GOLD)

## A short message: shown in the header pill in place of the game message until cleared (app: messages live in
## the header so nothing covers the table or its pockets).
func toast(text: String) -> void:
	toast_text = text
	_show_message()

func set_message(text: String) -> void:
	game_message = text
	_show_message()

func _show_message() -> void:
	var t := toast_text if toast_text != "" else game_message
	status_msg.text = t
	status_msg.add_theme_color_override("font_color", Color("#e9f5f1") if toast_text != "" else GOLD)

func show_miss(text: String, at: Vector2) -> void:
	miss_label.text = text
	miss_tag.reset_size()
	miss_tag.position = at - miss_tag.size / 2
	miss_tag.visible = true

func hide_miss() -> void:
	miss_tag.visible = false

func show_tag(text: String, col: Color, at: Vector2) -> void:
	tag_label.text = text
	tag_label.add_theme_color_override("font_color", col)
	tag_box.reset_size()
	tag_box.position = at - tag_box.size / 2
	tag_box.visible = true

func hide_tag() -> void:
	tag_box.visible = false

## Bank guide: the powers that bank the aimed ball in, as a green band on the power bar (app .power-win).
func set_power_window(w) -> void:
	if w == power_win:
		return
	power_win = w
	power_bar.queue_redraw()


# ---------------------------------------------------------------- Clear table tray (app.mjs creatorTray)
## Tap a ball to put it on the table, drag balls to place them, Remove takes the selected ball off.
func show_tray(on_table: Array) -> void:
	hide_tray()
	tray = PanelContainer.new()
	var sb := _style(Color("#132a20f0"), 34)
	sb.content_margin_left = 22
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	tray.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	tray.add_child(row)
	var hint := _label("Tap to add ·\ndrag to place", 19, GOLD)
	row.add_child(hint)
	for id in range(1, 16):
		var b := TrayBall.new()
		b.id = id
		b.used = on_table.has(id)
		b.custom_minimum_size = Vector2(60, 60)
		b.pressed_ball.connect(func(i): tray_add.emit(i))
		row.add_child(b)
	tray_remove_button = _button("Remove")
	tray_remove_button.disabled = true
	tray_remove_button.pressed.connect(func(): tray_remove.emit())
	row.add_child(tray_remove_button)
	var x := _button("×")
	x.pressed.connect(func(): tray_close.emit())
	row.add_child(x)
	add_child(tray)
	# its own strip under the table (app body.editing: grid row 3), so no pocket is covered
	tray_room = 100.0
	tray.reset_size()
	var vr := get_viewport_rect().size
	var left_t := 210.0 if App.power_side == "right" else 230.0
	tray.position = Vector2(left_t + (vr.x - 440.0 - tray.size.x) / 2.0, vr.y - 4 - tray_room + (tray_room - tray.size.y) / 2)

func hide_tray() -> void:
	if tray != null:
		tray.queue_free()
		tray = null
		tray_remove_button = null
	tray_room = 0.0

class TrayBall extends Control:
	signal pressed_ball(id: int)
	var id := 1
	var used := false
	const TABLE := preload("res://scenes/table/table3d.gd")
	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and not used:
			pressed_ball.emit(id)
	func _draw() -> void:
		var c := size / 2
		var r := minf(size.x, size.y) / 2 - 3
		var col: Color = TABLE.ball_colour(id, "eight")
		var a := 0.35 if used else 1.0
		if id > 8:
			draw_circle(c, r, Color(0.96, 0.95, 0.9, a))
			draw_rect(Rect2(c.x - r * 0.92, c.y - r * 0.5, r * 1.84, r), Color(col, a))
			draw_arc(c, r, 0, TAU, 32, Color(0.96, 0.95, 0.9, a), 2.0, true)
		else:
			draw_circle(c, r, Color(col, a))
			if id == 8:
				draw_arc(c, r, 0, TAU, 32, Color(1, 1, 1, 0.35 * a), 1.8, true)
		draw_circle(c, r * 0.45, Color(1, 1, 1, a))
		var f := ThemeDB.fallback_font
		var t := str(id)
		var ts := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 17)
		draw_string(f, c + Vector2(-ts.x / 2, ts.y * 0.32), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.1, 0.1, 0.1, a))


# ---------------------------------------------------------------- TCP: target contact point (app #measurePanel)
## Drag on the ball to choose where the white should touch it, then Aim here. A missed TCP shot in practice
## shows your point in red and the contact that really pots in green.
func _build_tcp_panel() -> void:
	tcp_panel = PanelContainer.new()
	var st := _style(Color(12 / 255.0, 25 / 255.0, 37 / 255.0, 0.48), 30, Color("#bfe1d56b"))   # see-through like the spin panel
	st.content_margin_left = 26
	st.content_margin_right = 20
	st.content_margin_top = 16
	st.content_margin_bottom = 18
	tcp_panel.add_theme_stylebox_override("panel", st)
	tcp_panel.visible = false
	tcp_panel.z_index = 30
	add_child(tcp_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	tcp_panel.add_child(v)
	var head := HBoxContainer.new()
	var ht := _label("Target contact point", 28)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(ht)
	var x := _button("×", 30)
	x.custom_minimum_size = Vector2(60, 60)
	x.pressed.connect(func(): tcp_closed.emit())
	head.add_child(x)
	v.add_child(head)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 24)
	v.add_child(body)
	tcp_pad = Control.new()
	tcp_pad.custom_minimum_size = Vector2(270, 270)
	tcp_pad.mouse_filter = Control.MOUSE_FILTER_STOP
	tcp_pad.draw.connect(_draw_tcp)
	tcp_pad.gui_input.connect(_tcp_input)
	body.add_child(tcp_pad)
	var side_box := VBoxContainer.new()
	side_box.add_theme_constant_override("separation", 12)
	side_box.alignment = BoxContainer.ALIGNMENT_CENTER
	side_box.custom_minimum_size = Vector2(330, 0)
	body.add_child(side_box)
	tcp_title = _label("Tap a ball on the table", 26, GOLD)
	side_box.add_child(tcp_title)
	tcp_result = _label("", 21, TEXT)
	tcp_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tcp_result.custom_minimum_size = Vector2(330, 0)
	side_box.add_child(tcp_result)
	tcp_use = _button("Aim here", 26)
	tcp_use.custom_minimum_size = Vector2(0, 64)
	tcp_use.pressed.connect(func(): use_contact_pressed.emit())
	side_box.add_child(tcp_use)
	var note := _label("Choose your contact point. Tap another ball to change the target.", 18, DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(330, 0)
	side_box.add_child(note)
	tcp_panel.reset_size()
	tcp_panel.position = Vector2(get_viewport_rect().size.x - 230 - tcp_panel.size.x, 150)

## view: {ball: {id, x, y} or null, angle, arrows: [6 angles], hot: pocket index or -1, correct: angle or null,
## review: bool, game, title, text, bad, use_text}
func show_tcp(view: Dictionary) -> void:
	tcp_view = view
	tcp_title.text = view.get("title", "Tap a ball on the table")
	tcp_result.text = view.get("text", "")
	tcp_result.add_theme_color_override("font_color", Color("#ff8a7a") if view.get("bad", false) else (Color("#9fe6b8") if view.get("review", false) else TEXT))
	tcp_use.text = view.get("use_text", "Aim here")
	tcp_pad.queue_redraw()

func _draw_tcp() -> void:
	var b = tcp_view.get("ball")
	if b == null:
		return
	var k := tcp_pad.size.x / 260.0
	var c := tcp_pad.size / 2
	var rr := 92.0 * k
	var arrows: Array = tcp_view.get("arrows", [])
	for i in arrows.size():
		var t: float = arrows[i]
		var hot: bool = tcp_view.get("hot", -1) == i
		var p := c + Vector2.from_angle(t) * (rr + 14 * k)
		var tri := PackedVector2Array([Vector2(10, 0), Vector2(-4, -8), Vector2(-4, 8)])
		var pts := PackedVector2Array()
		for q in tri:
			pts.append(p + (q * k).rotated(t))
		tcp_pad.draw_colored_polygon(pts, Color("#3ddc84") if hot else Color("#b39a68aa"))
	BallIcon.draw_ball(tcp_pad, c, rr, int(b.id), tcp_view.get("game", "eight"))
	var mark := func(a: float, col: Color, dashed: bool):
		var u := Vector2.from_angle(a)
		if dashed:
			tcp_pad.draw_dashed_line(c + u * rr, c - u * (rr + 4 * k), col, 4 * k, 10 * k)
		else:
			tcp_pad.draw_line(c + u * rr, c - u * (rr + 4 * k), col, 4 * k)
		tcp_pad.draw_circle(c + u * rr, 16 * k, Color.WHITE)
		tcp_pad.draw_circle(c + u * rr, 12 * k, col)
	if tcp_view.get("correct") != null:
		mark.call(float(tcp_view.correct), Color("#3ddc84"), false)
	mark.call(float(tcp_view.get("angle", 0.0)), Color("#ff5a4f") if tcp_view.get("review", false) else GOLD, true)

func _tcp_input(e: InputEvent) -> void:
	if tcp_view.get("ball") == null:
		return
	if (e is InputEventMouseButton and e.pressed) or (e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT):
		var d: Vector2 = e.position - tcp_pad.size / 2
		if d.length() > 4:
			contact_changed.emit(d.angle())
		accept_event()

# ---------------------------------------------------------------- React (app #emotePanel)
func _build_emote_panel() -> void:
	emote_panel = PanelContainer.new()
	# see-through like the spin panel so the table stays visible behind it
	emote_panel.add_theme_stylebox_override("panel", _style(Color(0.05, 0.1, 0.15, 0.45), 30, Color("#bfe1d56b")))
	var row := GridContainer.new()   # compact balanced 4×3 grid
	row.columns = 4
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 8)
	emote_panel.add_child(row)
	for i in EMOTES.size():
		var b := _button(EMOTES[i], 48)
		b.custom_minimum_size = Vector2(88, 88)
		b.add_theme_stylebox_override("normal", _style(Color(1, 1, 1, 0.08), 44))
		b.add_theme_stylebox_override("hover", _style(Color(1, 1, 1, 0.16), 44))
		b.add_theme_stylebox_override("pressed", _style(Color(1, 1, 1, 0.24), 44, GOLD))
		b.pressed.connect(func():
			emote_panel.visible = false
			emote_pressed.emit(i))
		row.add_child(b)
	emote_panel.visible = false
	emote_panel.z_index = 30
	add_child(emote_panel)

## Floating emoji rising over the table from the sender's side (app showEmote: 4 copies, staggered).
func float_emote(i: int, from_cpu: bool) -> void:
	var vp := get_viewport_rect().size
	var x0 := vp.x * (0.62 if from_cpu else 0.38)
	for k in 4:
		# big but see-through: noticeable without hiding the balls underneath
		var l := _label(EMOTES[i], 128 if k == 0 else 88)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.position = Vector2(x0 + randf_range(-40, 40), vp.y - 140)
		l.modulate.a = 0.0
		add_child(l)
		var tw := l.create_tween()
		tw.tween_interval(k * 0.26)
		tw.tween_property(l, "modulate:a", 0.55, 0.15)
		tw.parallel().tween_property(l, "position", l.position + Vector2(randf_range(-30, 30), -vp.y * 0.55), 2.0).set_ease(Tween.EASE_OUT)
		tw.tween_property(l, "modulate:a", 0.0, 0.4)
		tw.tween_callback(l.queue_free)

# ---------------------------------------------------------------- match bar
## Quick Play: hides the practice counts and shows You / opponent either side of the shot clock.
## Quick Play: both players centred at the top with the clock between them (app #matchHUD); the message box
## keeps the left part of the bar.
func set_match_mode(on: bool) -> void:
	match_box.visible = on
	names_box.visible = not on
	potted.visible = not on
	shots_label.visible = not on
	react_button.visible = on
	match_gap.visible = on
	pill_wrap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if on else Control.SIZE_EXPAND_FILL
	_place_rail()
	_layout_match()

## Watch: the viewer never shoots, so no SPIN / GUIDE / BANK column and no power bar (phone 2026-12-19, F9).
func set_watch(on: bool) -> void:
	rail_panel.visible = not on
	if _rail_back != null:
		_rail_back.visible = not on
	if _power_back != null:
		_power_back.visible = not on
	_power_col.visible = not on

func set_coach_badge(t: String) -> void:
	coach_badge.text = t
	coach_badge.visible = t != ""

## COACH shows where it helps (or, ask: an online friend game before the friend allowed it, to ask); BANK is in the
## column in every game and TCP never is (its contact point is in COACH Lessons, 15 Dec 2026). A pressed TCP is
## turned off first.
func set_coach_mode(coach_ok: bool, ask := false) -> void:
	if tcp_button.button_pressed:
		tcp_pressed.emit()
	tcp_button.visible = false
	coach_button.visible = coach_ok or ask
	bank_button.visible = true
	_place_rail()

func apply_handedness() -> void:
	_place_rail()

## The tool column (SPIN / GUIDE / BANK / TCP / REACT) sits centred opposite the power bar, below the header.
func _place_rail() -> void:
	if rail_panel == null:
		return
	rail_panel.reset_size()
	var vp := get_viewport_rect().size
	var right_power := App.power_side == "right"
	if _power_back != null:
		_power_back.position = Vector2(vp.x - 224.0 if right_power else 0.0, 86.0)
		_power_back.size.y = vp.y
	if _rail_back != null:
		_rail_back.position = Vector2(0.0 if right_power else vp.x - 204.0, 86.0)
		_rail_back.size.y = vp.y
	if _power_col != null:
		_power_col.position = Vector2(vp.x - 190.0 if right_power else 40.0, 104.0)
		_power_col.size.y = vp.y - 120.0
	rail_panel.position = Vector2(20.0 if right_power else vp.x - 184.0, maxf(96.0, (vp.y - rail_panel.size.y) / 2))

func _layout_match() -> void:
	_place_rail()
	if not match_box.visible:
		pill_box.custom_minimum_size.x = 560
		return
	match_box.reset_size()
	var vw := get_viewport_rect().size.x
	match_box.position = Vector2((vw - match_box.size.x) / 2, (88 - match_box.size.y) / 2)
	# the message box fills the space left of the players
	pill_box.custom_minimum_size.x = maxf(260, match_box.position.x - 24 - 30)

## Foul: no separate notice; the message box at the top left shows it and blinks a ring round itself for 5 s.
func show_foul(_text: String) -> void:
	_foul_until = Time.get_ticks_msec() / 1000.0 + 5.0
	pill_ring.visible = true

func hide_foul() -> void:
	_foul_until = 0.0
	pill_ring.visible = false

func _process(_dt: float) -> void:
	if charging and not _cancel_preview and pull > 0.78 and power_bar != null:
		power_bar.queue_redraw()
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - _dt)
		if power_bar != null:
			power_bar.queue_redraw()
	if not charging and _cancel_snap:
		_cancel_t += _dt
		var pc := clampf(_cancel_t / 0.22, 0.0, 1.0)
		_bar_pull = _cancel_from * exp(-6.5 * pc) * cos(11.0 * pc)
		if pc >= 1.0:
			_cancel_snap = false
			_bar_pull = 0.0
		power_bar.queue_redraw()
	elif not charging and _striking:
		# Crisp damped elastic string snap-back on release (tiny overshoot then settle).
		_strike_t += _dt
		var p := clampf(_strike_t / maxf(_strike_dur, 0.06), 0.0, 1.0)
		if p < 1.0:
			_bar_pull = lerpf(_strike_from_pull, 0.0, pow(p, 2.4))
		else:
			var over := clampf((_strike_t - _strike_dur) / 0.12, 0.0, 1.0)
			_bar_pull = -0.022 * _strike_from_pull * sin(over * PI) * (1.0 - over)
			if over >= 1.0:
				_striking = false
				_bar_pull = 0.0
		power_bar.queue_redraw()
	if coach_spin != null and spin_ring != null:
		spin_ring.queue_redraw()   # blinking frame around the whole SPIN button
	if pill_ring.visible:
		var now := Time.get_ticks_msec() / 1000.0
		if now > _foul_until:
			pill_ring.visible = false
		else:
			pill_ring.position = pill_box.global_position - Vector2(8, 8)
			pill_ring.size = pill_box.size + Vector2(16, 16)
			pill_ring.modulate.a = 0.35 + 0.65 * absf(sin(now * PI * 1.6))
			pill_ring.queue_redraw()

class PlayerChip extends Control:
	var who := "You"
	var avatar := "p0"
	var char_id := ""
	var _head_char := ""
	var _head_tex: Texture2D = null
	var balls: Array = []     # ball ids to show, or empty with text
	var text := ""
	var game := "eight"
	var active := false
	var first_on := false     # 9-ball: ring the lowest ball
	var right := false
	## Drawn text skips the automatic translation: "You" and the group line are translated here, a name is not.
	func shown_name() -> String:
		return tr(who) if who == "You" else who
	func shown_text() -> String:
		return tr(text)
	func _init() -> void:
		custom_minimum_size = Vector2(280, 72)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(22)
		sb.set_border_width_all(3 if active else 2)
		sb.bg_color = Color("#3a2e0e") if active else Color("#132820cc")
		sb.border_color = Color("#d9c291") if active else Color("#3c6254")
		if active:
			sb.shadow_color = Color("#ceb07180")
			sb.shadow_size = 12
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var f := ThemeDB.fallback_font
		var ax := size.x - 38.0 if right else 38.0
		var ac := Vector2(ax, size.y / 2)
		draw_circle(ac, 25, Color("#d9c291") if active else Color("#3c6254"))
		if _head_char != char_id:
			_head_char = char_id
			_head_tex = FO.head(char_id) if char_id != "" else null
		if _head_tex != null:
			draw_texture_rect(_head_tex, Rect2(ac - Vector2(22, 22), Vector2(44, 44)), false)
		else:
			draw_texture_rect(AV.texture(avatar, 96), Rect2(ac - Vector2(22, 22), Vector2(44, 44)), false)
		var x0 := 74.0
		var x1 := size.x - 74.0
		var name_col := Color("#e1cfa8") if active else Color("#ebf6f2")
		var display_name := shown_name()
		while display_name.length() > 1 and f.get_string_size(display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x > x1 - x0:
			display_name = display_name.trim_suffix("…").left(display_name.trim_suffix("…").length() - 1) + "…"
		var nsz := f.get_string_size(display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
		draw_string(f, Vector2(x1 - nsz.x if right else x0, 30), display_name, HORIZONTAL_ALIGNMENT_LEFT, x1 - x0, 24, name_col)
		if balls.is_empty():
			var shown := shown_text()
			var tsz := f.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 19)
			draw_string(f, Vector2(x1 - tsz.x if right else x0, 58), shown, HORIZONTAL_ALIGNMENT_LEFT, x1 - x0, 19, Color("#a5c2b7"))
			return
		var r := 11.0
		var step := minf(25.0, (x1 - x0) / maxf(1, balls.size()))
		for i in balls.size():
			var cx := (x1 - r - i * step) if right else (x0 + r + i * step)
			var id: int = balls[balls.size() - 1 - i] if right else balls[i]
			if first_on and id == balls[0]:
				draw_arc(Vector2(cx, 52), r + 3, 0, TAU, 24, Color("#dfcca2"), 2.5, true)
			BallIcon.draw_ball(self, Vector2(cx, 52), r, id, game)


class ShotClock extends Control:
	var remaining := 45
	var total := 45
	var share := 1.0
	var urgent := false
	var point := 0      # -1 your turn (arrow left), 1 opponent (arrow right)
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size / 2
		var r := minf(size.x, size.y) / 2 - 4
		draw_circle(c, r, Color("#fbf7ea") if urgent else Color("#10241b"))
		draw_arc(c, r, 0, TAU, 48, Color("#2f4a40"), 6, true)
		if share > 0:
			draw_arc(c, r, -PI / 2, -PI / 2 + TAU * share, 48, Color("#e5383b") if urgent else Color("#8bbaa9"), 6, true)
		var f := ThemeDB.fallback_font
		var t := str(remaining)
		var ts := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 28)
		draw_string(f, c + Vector2(-ts.x / 2, 10), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color("#b3001b") if urgent else Color("#edfcf7"))
		if point != 0:
			var x := c.x + point * (r + 9)
			var tri := PackedVector2Array([Vector2(x + point * 7, c.y), Vector2(x - point * 2, c.y - 8), Vector2(x - point * 2, c.y + 8)])
			draw_colored_polygon(tri, Color("#d9c291"))

## A column of potted balls (app .pot-rack: 17 px wide, 15 px balls, dark see-through backing).
class PotRack extends Control:
	var balls: Array = []
	var game := "eight"
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func set_balls(ids: Array, g: String, centre: Vector2) -> void:
		balls = ids
		game = g
		visible = not ids.is_empty()
		size = Vector2(40, 12 + ids.size() * 40)
		position = centre - size / 2
		queue_redraw()
	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#0d1e1899")
		sb.set_corner_radius_all(20)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		for i in balls.size():
			BallIcon.draw_ball(self, Vector2(20, 26 + i * 40), 16, int(balls[i]), game)


class CoachBallDot extends Control:
	var ball_id := -1
	var game_id := "eight"
	func _init(id: int, g: String, diam := 28.0) -> void:
		ball_id = id
		game_id = g
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(diam, diam)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
	func _draw() -> void:
		if ball_id >= 0:
			var r := minf(size.x, size.y) * 0.48
			# Subtle rim so dark/black balls pop crisply against the dark emerald card
			draw_circle(size * 0.5, r + 1.5, Color(1, 1, 1, 0.35))
			BallIcon.draw_ball(self, size * 0.5, r, ball_id, game_id)

var coach_balls_box: HBoxContainer

var _coach_card_at := Vector2.ZERO

# ---------------------------------------------------------------- COACH card and marks
func _build_coach_card() -> void:
	coach_card = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.13, 0.10, 0.62)
	sb.set_corner_radius_all(26)
	sb.border_color = Color("#e7c77d")
	sb.set_border_width_all(2)
	sb.content_margin_left = 18
	sb.content_margin_right = 6   # the x at the right edge brings its own room
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	coach_card.add_theme_stylebox_override("panel", sb)
	coach_card.mouse_filter = Control.MOUSE_FILTER_PASS
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	coach_card.add_child(h)
	coach_text = RichTextLabel.new()
	coach_text.bbcode_enabled = true
	coach_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # COACH translates its own sentences
	coach_text.fit_content = true
	coach_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	coach_text.scroll_active = false
	coach_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coach_text.add_theme_font_size_override("normal_font_size", 24)
	coach_text.add_theme_font_size_override("bold_font_size", 24)
	coach_text.add_theme_font_override("bold_font", UI.bold())
	coach_text.add_theme_color_override("default_color", TEXT)
	coach_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(coach_text)
	coach_balls_box = HBoxContainer.new()
	coach_balls_box.add_theme_constant_override("separation", 6)
	coach_balls_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(coach_balls_box)
	# The player can close the card for this shot (owner 2026-12-23: "cancel, minimize is not necessary"): the guide
	# stays on the table and the card comes back with the next shot's plan. Only this button takes the touch, the rest
	# of the card still lets an aim start under it as before.
	# In the card's top right corner, where every dialog has its close (owner 2026-12-24: "the x should be at the top
	# right not middle as you have it on the card").
	coach_close_btn = Button.new()
	coach_close_btn.text = "×"
	coach_close_btn.flat = true
	coach_close_btn.focus_mode = Control.FOCUS_NONE
	coach_close_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	coach_close_btn.custom_minimum_size = Vector2(COACH_X, COACH_X)   # narrow: a wider card found no clear rail spot on crowded tables
	for st in ["normal", "hover", "pressed", "focus"]:
		var e := StyleBoxEmpty.new()
		coach_close_btn.add_theme_stylebox_override(st, e)
	coach_close_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	coach_close_btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	coach_close_btn.add_theme_font_size_override("font_size", 32)
	coach_close_btn.add_theme_font_override("font", UI.bold())
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		coach_close_btn.add_theme_color_override(st, Color("#e7c77d"))
	coach_close_btn.pressed.connect(close_coach_card)
	h.add_child(coach_close_btn)
	coach_card.visible = false
	add_child(coach_card)
	coach_card.resized.connect(_reclamp_coach_card)
	coach_text.resized.connect(_reclamp_coach_card)
	coach_text.finished.connect(func(): _reclamp_coach_card.call_deferred())
	coach_text.minimum_size_changed.connect(func(): _reclamp_coach_card.call_deferred())

var _reclamping_coach_card := false

func coach_card_eff_size() -> Vector2:
	if coach_card == null:
		return Vector2(520.0, 76.0)
	var min_sz := coach_card.get_combined_minimum_size()
	var text_h := float(coach_text.get_content_height()) + 18.0 if coach_text != null else 0.0
	return Vector2(min_sz.x, maxf(min_sz.y, text_h))

func _reclamp_coach_card() -> void:
	if _reclamping_coach_card or coach_card == null or not coach_card.visible:
		return
	_reclamping_coach_card = true
	var sz := coach_card_eff_size()
	if coach_card.size.distance_squared_to(sz) > 0.25:
		coach_card.size = sz
	coach_card.position = card_box_at(_coach_card_at, sz).position
	_reclamping_coach_card = false

## The plan card: bbcode text, optional target/next ball icons, centred on a rail point (screen px).
## closable: the × in the top right corner that closes the card for this shot (not while COACH is still thinking: owner 2026-12-24,
## "take out the x in coach is thinking, its not needed there").
func show_coach_card(bb: String, at: Vector2, ok := false, ball_ids: Array = [], game_id := "eight", closable := true) -> void:
	if coach_card == null:
		_build_coach_card()
	coach_close_btn.visible = closable
	var csb: StyleBoxFlat = coach_card.get_theme_stylebox("panel")
	csb.content_margin_right = 6 if closable else 18   # the x brings its own room; without it the text is centred (F57-3)
	_coach_card_at = at
	coach_text.text = bb
	for c in coach_balls_box.get_children():
		coach_balls_box.remove_child(c)
		c.queue_free()
	coach_balls_box.visible = not ball_ids.is_empty()
	for i in ball_ids.size():
		if i == 1:
			var arr := UI.label("→", 22, Color("#e7c77d"), true)
			arr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			coach_balls_box.add_child(arr)
		coach_balls_box.add_child(CoachBallDot.new(int(ball_ids[i]), game_id, 30.0))
	var sb: StyleBoxFlat = coach_card.get_theme_stylebox("panel")
	sb.border_color = Color("#7be08f") if ok else Color("#e7c77d")
	coach_card_on = true
	coach_card.visible = not coach_card_held and not coach_card_closed
	# one line per sentence; a sentence longer than the lane between the power bar and the buttons wraps
	# (Indonesian safety advice ran under the power bar)
	var vp := get_viewport_rect().size
	var right_p := App.power_side == "right"
	var left_m := 200.0 if right_p else 230.0
	var right_m := 230.0 if right_p else 200.0
	coach_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	coach_text.custom_minimum_size.x = 0
	coach_card.reset_size()
	var lane := minf(640.0, vp.x - left_m - right_m)
	if coach_card.size.x > lane:
		var balls_w := coach_balls_box.get_combined_minimum_size().x if coach_balls_box.visible else 0.0
		var overhead := ((balls_w + 52.0) if coach_balls_box.visible else 40.0) + (coach_close_btn.get_combined_minimum_size().x + 10.0 if coach_close_btn.visible else 0.0)
		coach_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		coach_text.custom_minimum_size.x = maxf(220.0, lane - overhead)
		coach_card.reset_size()
	place_coach_card(at)
	_reclamp_coach_card.call_deferred()

## The card centred on a rail point (screen px), kept between the power bar and the buttons.
func place_coach_card(at: Vector2) -> void:
	_coach_card_at = at
	var sz := coach_card_eff_size()
	coach_card.size = sz
	coach_card.position = card_box_at(at, sz).position

## Where the card of this size sits when centred on `at` (screen px): the same clamp place_coach_card uses.
func card_box_at(at: Vector2, size: Vector2) -> Rect2:
	var vp := get_viewport_rect().size
	var right_p := App.power_side == "right"
	var left_m := 200.0 if right_p else 230.0
	var right_m := 230.0 if right_p else 200.0
	var max_x := maxf(left_m, vp.x - right_m - size.x)
	var max_y := maxf(90.0, vp.y - size.y - 24.0)
	return Rect2(Vector2(clampf(at.x - size.x / 2, left_m, max_x), clampf(at.y - size.y / 2, 90.0, max_y)), size)

func set_coach_ok(ok: bool) -> void:
	if coach_card != null and coach_card.visible:
		var sb: StyleBoxFlat = coach_card.get_theme_stylebox("panel")
		sb.border_color = Color("#7be08f") if ok else Color("#e7c77d")

var coach_close_btn: Button
const COACH_X := 38.0   # the close button's box on the COACH card (its top right corner)
var coach_card_closed := false   # closed by the player for this shot; COACH opens it again with the next shot's plan
func close_coach_card() -> void:
	coach_card_closed = true
	if coach_card != null:
		coach_card.visible = false
func reopen_coach_card() -> void:
	coach_card_closed = false

func hide_coach_card() -> void:
	coach_card_on = false
	if coach_card != null:
		coach_card.visible = false

## A lesson's own card is open in the middle of the screen: COACH's card waits behind it, so only one card shows at a
## time (phone 2026-12-19, F16). It comes back with the plan it holds once the lesson card shrinks.
var coach_card_on := false     # COACH has a card to show
var coach_card_held := false   # ... and a lesson card is open over the table
func hold_coach_card(held: bool) -> void:
	coach_card_held = held
	if coach_card != null:
		coach_card.visible = coach_card_on and not held and not coach_card_closed
		if coach_card.visible:
			_reclamp_coach_card()
			_reclamp_coach_card.call_deferred()

## Words on the table: [[text, screen position, colour], ...]; the rest of the pool hides.
func coach_marks(list: Array) -> void:
	while _coach_marks.size() < list.size():
		var l := UI.label("", 21, Color.WHITE)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 6)
		add_child(l)
		move_child(l, 0)
		_coach_marks.append(l)
	for i in _coach_marks.size():
		var l: Label = _coach_marks[i]
		if i >= list.size():
			l.visible = false
			continue
		l.text = list[i][0]
		l.add_theme_color_override("font_color", list[i][2])
		l.add_theme_font_size_override("font_size", int(list[i][3]) if list[i].size() > 3 else 21)
		l.visible = true
		l.reset_size()
		l.position = list[i][1] - l.size / 2

## Fix brief 24 Dec §5: a COACH frame narrower than FINE_BAND points shows the pull and COACH's pace in tenths, so a
## 40.3% pull outside a 40.0–40.2 frame no longer reads "40%" while it stays gold. Wider frames keep whole numbers.
const FINE_BAND := 3.0
static func fine_band(band) -> bool:
	return band is Array and band.size() == 2 and float(band[1]) - float(band[0]) < FINE_BAND
## Near a frame end (within half a point) whole numbers would read the same green and gold (first review R63-2: a
## frame 40..45 with COACH's pace on its end, a 39.6 pull read "40%" and stayed gold)
const FINE_NEAR := 0.5
static func fine_at(p: float, band) -> bool:
	if not (band is Array and band.size() == 2):
		return false
	return fine_band(band) or absf(p - float(band[0])) <= FINE_NEAR + 1e-6 or absf(p - float(band[1])) <= FINE_NEAR + 1e-6   # 39.5 too (F63-3)
## "40%" or, for a narrow frame or near its ends, "40.3%". Pulls are made 0.1 apart (game.gd pull_power), so the
## tenth is exact.
static func power_text(p: float, band = null) -> String:
	return ("%.1f%%" % snappedf(p, 0.1)) if fine_at(p, band) else ("%d%%" % roundi(p))
## The pace to show: a pull the bar can make (a 0.1 step) inside the frame, the nearest to COACH's own pace, so the
## number shown always turns the bar green (a pace of 40.04 in a frame 40.02..40.2 shows 40.1, not 40.0).
static func attainable(pw: float, band = null) -> float:
	var v := snappedf(pw, 0.1)
	if not (band is Array and band.size() == 2):
		return v
	var lo := ceilf(float(band[0]) * 10.0 - 1e-2) / 10.0
	var hi := floorf(float(band[1]) * 10.0 + 1e-2) / 10.0
	return clampf(v, lo, hi) if lo <= hi else v

func set_coach_targets(pw: float, pw_ok: bool, spin, band = null) -> void:
	coach_band = band if pw >= 0 and band is Array and band.size() == 2 else null
	coach_power = attainable(pw, coach_band) if pw >= 0 else pw
	coach_power_ok = pw_ok
	coach_spin = spin
	power_bar.queue_redraw()
	if spin_pad != null:
		spin_pad.queue_redraw()
	if mini_spin != null:
		mini_spin.queue_redraw()
	if spin_ring != null:
		spin_ring.queue_redraw()
	if top_ruler_mark != null:
		top_ruler_mark.queue_redraw()
	if side_ruler_mark != null:
		side_ruler_mark.queue_redraw()
	_sync_spin_ui()
