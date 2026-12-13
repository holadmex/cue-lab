extends PanelContainer
## AI COACH chat card: the menu's side drawer and the in-match side panel share it (user 2026-12-12: new layout).
## Ask box at the top so a phone keyboard (landscape, bottom half) never hides it; newest answer right under it,
## earlier ones below; topic chips at the bottom. Answers come from core/coach_knowledge.gd (offline, curated).
const KB = preload("res://core/coach_knowledge.gd")
const GAMES := ["eight", "uk", "nine", "snooker"]

signal closed

var game := "eight"
var input: LineEdit
var answer_label: Label          # the newest answer (tests read it)
var _log: VBoxContainer
var _scroll: ScrollContainer
var _topics: HFlowContainer
var _compact := false
var _asked := 0
var _last_q := ""
var _last_game := ""

## compact: the in-match panel (smaller type, no game picker: it answers for the game on the table).
func setup(start_game: String, compact := false) -> void:
	game = start_game if start_game in GAMES else "eight"
	_compact = compact
	var sb := UI.slab(Color("#173f31f2"), 34, 6, Color("#0b2219"))
	sb.set_border_width_all(2)
	sb.border_color = Color(UI.GOLD, 0.55)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	sb.shadow_size = 30
	sb.shadow_color = Color(0, 0, 0, 0.55)
	add_theme_stylebox_override("panel", sb)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12 if compact else 16)
	add_child(body)
	body.add_child(_header())
	if not compact:
		body.add_child(_game_tabs())
	body.add_child(_ask_row())
	_scroll = UI.round_scroll(ScrollContainer.new(), false)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = false
	_scroll.scroll_deadzone = 8
	body.add_child(_scroll)
	_log = VBoxContainer.new()
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.mouse_filter = Control.MOUSE_FILTER_PASS
	_log.add_theme_constant_override("separation", 12)
	_scroll.add_child(_log)
	_log.add_child(_bubble("Hi! Ask me about the rules, spin, position play or anything in the app.%s" % (" The shot clock keeps running." if compact else ""), false))
	var try := UI.label("Try asking", 18 if compact else 20, UI.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT)
	body.add_child(try)
	_topics = HFlowContainer.new()
	_topics.add_theme_constant_override("h_separation", 10)
	_topics.add_theme_constant_override("v_separation", 10)
	body.add_child(_topics)
	_fill_topics()

func _header() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var ic := ChatIcon.new()
	ic.custom_minimum_size = Vector2(52, 52) if not _compact else Vector2(42, 42)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UI.label("AI COACH", 30 if _compact else 36, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
	titles.add_child(UI.label("Offline help · rules, spin, position and the app", 17 if _compact else 20, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(titles)
	var x := Button.new()
	x.name = "CloseCoach"
	x.text = "×"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(56, 56)
	x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	x.add_theme_font_size_override("font_size", 36)
	x.add_theme_font_override("font", UI.bold())
	x.add_theme_color_override("font_color", UI.TEXT)
	for st in ["normal", "hover", "pressed"]:
		var xs := StyleBoxFlat.new()
		xs.bg_color = Color("#0f2a21") if st != "pressed" else Color("#0a1f18")
		xs.set_corner_radius_all(28)
		x.add_theme_stylebox_override(st, xs)
	x.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	x.pressed.connect(func(): closed.emit())
	row.add_child(x)
	return row

func _game_tabs() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "CoachHelpGame"
	row.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	for id in GAMES:
		var c := UI.chip(Rules.GAME_NAMES[id], group, 22)
		c.name = "Game_" + id
		c.button_pressed = id == game
		c.pressed.connect(func():
			game = id
			_fill_topics())
		row.add_child(c)
	return row

func _ask_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	input = UI.round_input(LineEdit.new())
	input.name = "CoachQuestion"
	input.placeholder_text = "Ask COACH a question…"
	input.max_length = 200
	input.custom_minimum_size.y = 60 if not _compact else 52
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.add_theme_font_size_override("font_size", 24 if _compact else 26)
	input.text_submitted.connect(func(_q): ask(input.text))
	row.add_child(input)
	var send := UI.button("Ask", "gold", 24 if _compact else 26, 110)
	send.name = "SubmitCoachQuestion"
	send.pressed.connect(func(): ask(input.text))
	row.add_child(send)
	return row

## Topic chips for the chosen game (and nothing about buying where there is no store).
func _fill_topics() -> void:
	for c in _topics.get_children():
		c.queue_free()
	var list := ["Backspin", "Side spin", "Position play"]
	list += {"eight": ["8-ball rules"], "uk": ["UK rules"], "nine": ["Push out"], "snooker": ["Snooker points", "Free ball"]}.get(game, [])
	list += ["Fouls", "Streaks", "Tournament"]
	if not _compact:
		list += ["Online play", "Restore purchases" if Shop.enabled else "Cue Shop"]
	for t in list:
		var b := UI.button(" " + t + " ", "dark", 19 if _compact else 21)
		b.pressed.connect(func(): ask(t))
		_topics.add_child(b)

func ask(question: String) -> void:
	var q := question.strip_edges()
	if q == "":
		return
	var norm := q.to_lower()
	if norm == _last_q and game == _last_game and answer_label != null:
		_scroll.scroll_vertical = 0
		input.text = ""
		input.release_focus()
		return
	_last_q = norm
	_last_game = game
	var text: String = KB.answer(q, game)
	if answer_label != null:
		answer_label.name = "CoachAnswerOld%d" % _asked
	_asked += 1
	var you := _bubble(q, true)
	var coach := _bubble(text, false)
	answer_label = coach.get_meta("text")
	answer_label.name = "CoachAnswer"
	# newest pair on top, right under the ask box
	_log.add_child(you)
	_log.add_child(coach)
	_log.move_child(you, 0)
	_log.move_child(coach, 1)
	_scroll.scroll_vertical = 0
	input.text = ""
	input.release_focus()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()

## One chat line: the player's question on the right (mint), COACH's answer on the left (dark, gold name).
func _bubble(text: String, mine: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var pad := Control.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.custom_minimum_size.x = 70
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#2f6b55") if mine else Color("#0f2a21")
	sb.set_corner_radius_all(22)
	if mine:
		sb.corner_radius_top_right = 6
	else:
		sb.corner_radius_top_left = 6
		sb.set_border_width_all(1)
		sb.border_color = Color(UI.GOLD, 0.35)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_theme_constant_override("separation", 2)
	card.add_child(col)
	if not mine:
		var tag := UI.label("COACH", 16 if _compact else 18, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(tag)
	var l := UI.label(text, 21 if _compact else 24, UI.TEXT, false, HORIZONTAL_ALIGNMENT_RIGHT if mine else HORIZONTAL_ALIGNMENT_LEFT)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 120
	col.add_child(l)
	row.set_meta("text", l)
	if mine:
		row.add_child(pad)
		row.add_child(card)
	else:
		row.add_child(card)
		row.add_child(pad)
	return row

## Speech bubble with three gold dots on a round dark badge.
class ChatIcon extends Control:
	func _draw() -> void:
		var s := size.x
		draw_circle(Vector2(s, s) / 2, s / 2, Color("#0f2a21"))
		draw_arc(Vector2(s, s) / 2, s / 2 - 1, 0, TAU, 40, Color(UI.GOLD, 0.6), 2, true)
		var col := UI.TEXT
		var pts := PackedVector2Array([Vector2(.24, .3), Vector2(.76, .3), Vector2(.76, .62), Vector2(.46, .62), Vector2(.32, .76), Vector2(.32, .62), Vector2(.24, .62), Vector2(.24, .3)])
		for i in pts.size():
			pts[i] *= s
		draw_polyline(pts, col, maxf(2, s * 0.05), true)
		for x in [.37, .5, .63]:
			draw_circle(Vector2(x, .46) * s, s * .04, UI.GOLD)
