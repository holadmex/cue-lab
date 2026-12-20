extends PanelContainer
## AI COACH chat card (ChatGPT-style): chronological feed with newest messages appending at the bottom,
## compact single-row suggestion chips, and a sleek bottom composer pill.
## Answers come from core/coach_knowledge.gd (offline, curated).
const KB = preload("res://core/coach_knowledge.gd")
const GAMES := ["eight", "uk", "nine", "snooker"]

signal closed

var game := "eight"
var input: LineEdit
var answer_label: Label          # the newest answer (tests read it)
var _log: VBoxContainer
var _scroll: ScrollContainer
var _topics: BoxContainer
var _history_box: VBoxContainer   # the left column's past chats (menu chat only)
var _chats: Array = []            # saved chats: [{title, game, msgs: [[q, a], ...]}], newest first
var _current := -1                # index in _chats of the open chat (-1: not saved yet)
const HISTORY := "user://coach_chats.json"
## The suggested topics: saved in English and shown in the app's language (a typed question stays as typed)
const TOPICS := ["Backspin", "Side spin", "Position play", "8-ball rules", "UK rules", "Push out", "Snooker points", "Free ball", "Fouls",
	"Streaks", "Tournament", "Online play", "Restore purchases", "Cue Shop"]
const MAX_CHATS := 20
var _compact := false
var _asked := 0
var _last_q := ""
var _last_game := ""
var _kb_pad: Control

func _process(_dt: float) -> void:
	if _kb_pad == null or not is_instance_valid(_kb_pad):
		return
	var kb_h := float(DisplayServer.virtual_keyboard_get_height()) if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) else 0.0
	var scale := get_viewport().get_visible_rect().size.y / maxf(1.0, float(DisplayServer.window_get_size().y))
	var want := maxf(0.0, kb_h * scale - 24.0) if kb_h > 0.0 else 0.0
	if absf(_kb_pad.custom_minimum_size.y - want) > 1.0:
		_kb_pad.custom_minimum_size.y = want
		call_deferred("_scroll_bottom")

## compact: the in-match panel (smaller type, no game picker: it answers for the game on the table).
func setup(start_game: String, compact := false) -> void:
	game = start_game if start_game in GAMES else "eight"
	_compact = compact
	var sb := UI.slab(Color("#122e24f5"), 32, 6, Color("#091c15"))
	sb.set_border_width_all(2)
	sb.border_color = Color(UI.GOLD, 0.5)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	sb.shadow_size = 30
	sb.shadow_color = Color(0, 0, 0, 0.58)
	add_theme_stylebox_override("panel", sb)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10 if compact else 14)
	if compact:
		add_child(body)
	else:
		# ChatGPT-style (user 2026-12-15): suggestions and past chats in a column on the left, the chat on the right
		var split := HBoxContainer.new()
		split.add_theme_constant_override("separation", 20)
		add_child(split)
		split.add_child(_sidebar())
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		split.add_child(body)
	body.add_child(_header())
	if not compact:
		body.add_child(_game_tabs())
	_scroll = UI.round_scroll(ScrollContainer.new(), false)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = false
	_scroll.scroll_deadzone = 8
	body.add_child(_scroll)
	var log_gap := MarginContainer.new()
	log_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_gap.mouse_filter = Control.MOUSE_FILTER_PASS
	log_gap.add_theme_constant_override("margin_right", 18)
	_scroll.add_child(log_gap)
	_log = VBoxContainer.new()
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.mouse_filter = Control.MOUSE_FILTER_PASS
	_log.add_theme_constant_override("separation", 12)
	log_gap.add_child(_log)
	_welcome()
	if compact:
		# in a match: one scrollable row of suggestion pills right above the composer
		var chip_scroll := ScrollContainer.new()
		chip_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		chip_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		chip_scroll.custom_minimum_size.y = 54
		chip_scroll.scroll_deadzone = 8
		body.add_child(chip_scroll)
		_topics = HBoxContainer.new()
		_topics.mouse_filter = Control.MOUSE_FILTER_PASS
		_topics.add_theme_constant_override("separation", 8)
		chip_scroll.add_child(_topics)
	_fill_topics()
	# ChatGPT-style composer pill pinned cleanly at the bottom (lifts above mobile soft keyboard when open)
	body.add_child(_composer())
	_kb_pad = Control.new()
	_kb_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_kb_pad)

## Left column: New chat, the suggested questions, and the saved chats (tap one to open it again).
func _sidebar() -> PanelContainer:
	var side := PanelContainer.new()
	side.name = "CoachSidebar"
	side.custom_minimum_size.x = 340
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0b2119")
	sb.set_corner_radius_all(22)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	side.add_theme_stylebox_override("panel", sb)
	var scroll := UI.round_scroll(ScrollContainer.new(), false)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 8
	side.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)
	var nw := _side_button("+  New chat", true)
	nw.name = "NewChat"
	nw.pressed.connect(_reset_chat)
	col.add_child(nw)
	col.add_child(_side_title("Suggested"))
	_topics = VBoxContainer.new()
	_topics.name = "CoachTopics"
	_topics.mouse_filter = Control.MOUSE_FILTER_PASS
	_topics.add_theme_constant_override("separation", 6)
	col.add_child(_topics)
	col.add_child(_side_title("Your chats"))
	_history_box = VBoxContainer.new()
	_history_box.name = "CoachHistory"
	_history_box.mouse_filter = Control.MOUSE_FILTER_PASS
	_history_box.add_theme_constant_override("separation", 6)
	col.add_child(_history_box)
	_load_history()
	_fill_history()
	return side

func _side_title(t: String) -> Label:
	var l := UI.label(t, 21, UI.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT)
	l.custom_minimum_size.y = 40
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return l

func _side_button(t: String, strong := false, raw := false) -> Button:
	var b := Button.new()
	if raw:
		UI.raw(b)   # before the text: the player's words are not looked up as a translation
	b.text = t
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.clip_text = true
	b.custom_minimum_size = Vector2(0, 54)
	b.add_theme_font_override("font", UI.bold() if strong else ThemeDB.fallback_font)
	b.add_theme_font_size_override("font_size", 23)
	b.add_theme_color_override("font_color", UI.GOLD if strong else UI.TEXT)
	b.add_theme_color_override("font_hover_color", UI.TEXT)
	for st in ["normal", "hover", "pressed"]:
		var x := StyleBoxFlat.new()
		x.bg_color = Color("#16382c") if st == "normal" and strong else (Color("#1d4636") if st != "normal" else Color(0, 0, 0, 0))
		x.set_corner_radius_all(14)
		x.content_margin_left = 14
		x.content_margin_right = 10
		b.add_theme_stylebox_override(st, x)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

func _load_history() -> void:
	_chats = []
	if not FileAccess.file_exists(HISTORY):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(HISTORY))
	if data is Array:
		for c in data:
			if c is Dictionary and c.get("msgs") is Array and str(c.get("title", "")) != "":
				_chats.append(c)
	_chats = _chats.slice(0, MAX_CHATS)

func _save_history() -> void:
	var f := FileAccess.open(HISTORY, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_chats.slice(0, MAX_CHATS)))

## A saved question as the player sees it: a suggested topic in the app's language, a typed one as typed.
func _said(q: String) -> String:
	return tr(q) if q in TOPICS else q

func _fill_history() -> void:
	if _history_box == null:
		return
	for c in _history_box.get_children():
		_history_box.remove_child(c)   # out now, so the new rows keep their names (DeleteChat_0, ClearChats)
		c.queue_free()
	if _chats.is_empty():
		var none := UI.label("Your questions will show here.", 21, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_history_box.add_child(none)
		return
	for i in _chats.size():
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_theme_constant_override("separation", 4)
		var b := _side_button(("● " if i == _current else "") + _said(str(_chats[i].title)), false, true)
		b.tooltip_text = _said(str(_chats[i].title))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_open_chat.bind(i))
		row.add_child(b)
		var del := _side_button("✕")
		del.name = "DeleteChat_%d" % i
		del.tooltip_text = "Delete this chat"
		del.alignment = HORIZONTAL_ALIGNMENT_CENTER
		del.custom_minimum_size.x = 54
		del.clip_text = false
		del.add_theme_color_override("font_color", UI.MUTED)
		# two taps: the first asks ("Delete"), the second deletes, so a stray tap loses nothing
		del.pressed.connect(func():
			if del.text != "Delete":
				del.text = "Delete"
				del.custom_minimum_size.x = 110
				del.add_theme_color_override("font_color", Color("#ff8a80"))
			else:
				_delete_chat(i))
		row.add_child(del)
		_history_box.add_child(row)
	var clear := _side_button("Clear all chats")
	clear.name = "ClearChats"
	clear.add_theme_color_override("font_color", UI.MUTED)
	clear.pressed.connect(func():
		if clear.text != "Tap again to clear all":
			clear.text = "Tap again to clear all"
			clear.add_theme_color_override("font_color", Color("#ff8a80"))
		else:
			_clear_chats())
	_history_box.add_child(clear)

## Delete one saved chat; if it is the open one, start a fresh chat.
func _delete_chat(i: int) -> void:
	if i < 0 or i >= _chats.size():
		return
	_chats.remove_at(i)
	_save_history()
	if i == _current:
		_reset_chat()   # refills the list
		return
	if i < _current:
		_current -= 1
	_fill_history()

## Delete every saved chat and start fresh.
func _clear_chats() -> void:
	_chats = []
	_save_history()
	_reset_chat()

## Open a saved chat again: its messages come back in order.
func _open_chat(i: int) -> void:
	if i < 0 or i >= _chats.size():
		return
	var c: Dictionary = _chats[i]
	for n in _log.get_children():
		n.queue_free()
	_welcome()
	game = str(c.get("game", game)) if str(c.get("game", "")) in GAMES else game
	var tab = find_child("Game_" + game, true, false)
	if tab is BaseButton:
		tab.set_pressed_no_signal(true)
	for m in c.msgs:
		if m is Array and m.size() == 2:
			_log.add_child(_bubble(_said(str(m[0])), true))
			var a := _bubble(str(m[1]), false)
			_log.add_child(a)
			answer_label = a.get_meta("text")
	_current = i
	_last_q = ""
	_fill_topics()
	_fill_history()
	_scroll_bottom()

## Keep the open chat (the first question is its title) at the top of the list.
func _remember(q: String, a: String) -> void:
	if _history_box == null:
		return
	if _current < 0:
		_chats.push_front({"title": q.left(48), "game": game, "msgs": []})
		_current = 0
	elif _current > 0:
		var c = _chats.pop_at(_current)
		_chats.push_front(c)
		_current = 0
	_chats[0].msgs.append([q, a])
	_chats[0].game = game
	_chats = _chats.slice(0, MAX_CHATS)
	_save_history()
	_fill_history()

func _welcome() -> void:
	_log.add_child(_bubble("Hi! I'm your AI COACH. Ask me anything about rules, spin, bank shots, position play, or the app.%s" % (" The shot clock keeps running." if _compact else ""), false))

func _reset_chat() -> void:
	for c in _log.get_children():
		c.queue_free()
	answer_label = null
	_last_q = ""
	_last_game = ""
	_current = -1
	_welcome()
	_fill_history()
	_scroll_bottom()

func _header() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var ic := ChatIcon.new()
	ic.custom_minimum_size = Vector2(46, 46) if not _compact else Vector2(38, 38)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UI.label("✦ AI COACH", 30 if _compact else 38, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
	titles.add_child(UI.label("Offline assistant · rules, spin, banks & position", 20 if _compact else 24, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(titles)
	if _compact:
		var clr := UI.button("New", "dark", 22, 92)
		clr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		clr.pressed.connect(_reset_chat)
		row.add_child(clr)
	var x := Button.new()
	x.name = "CloseCoach"
	x.text = "×"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(52, 52)
	x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	x.add_theme_font_size_override("font_size", 34)
	x.add_theme_font_override("font", UI.bold())
	x.add_theme_color_override("font_color", UI.TEXT)
	for st in ["normal", "hover", "pressed"]:
		var xs := StyleBoxFlat.new()
		xs.bg_color = Color("#0c241c") if st != "pressed" else Color("#081913")
		xs.set_corner_radius_all(26)
		x.add_theme_stylebox_override(st, xs)
	x.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	x.pressed.connect(func(): closed.emit())
	row.add_child(x)
	return row

func _game_tabs() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "CoachHelpGame"
	row.add_theme_constant_override("separation", 8)
	var group := ButtonGroup.new()
	for id in GAMES:
		var c := UI.chip(App.GAME_NAMES[id], group, 24)
		c.name = "Game_" + id
		c.button_pressed = id == game
		c.pressed.connect(func():
			game = id
			_fill_topics())
		row.add_child(c)
	return row

func _composer() -> PanelContainer:
	var shell := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0a1e17")
	sb.set_corner_radius_all(30)
	sb.set_border_width_all(2)
	sb.border_color = Color(UI.GOLD, 0.35)
	sb.content_margin_left = 18
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	shell.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	shell.add_child(row)
	input = LineEdit.new()
	input.name = "CoachQuestion"
	input.placeholder_text = "Message AI COACH…"
	input.max_length = 200
	input.custom_minimum_size.y = 56 if not _compact else 48
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.add_theme_font_size_override("font_size", 25 if _compact else 27)
	input.add_theme_color_override("font_color", UI.TEXT)
	input.add_theme_color_override("font_placeholder_color", UI.MUTED)
	for st in ["normal", "focus", "read_only"]:
		input.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	input.text_submitted.connect(func(_q): ask(input.text))
	row.add_child(input)
	var send := UI.button("↑", "gold", 26 if _compact else 28, 52)
	send.name = "SubmitCoachQuestion"
	send.custom_minimum_size = Vector2(52, 52) if not _compact else Vector2(46, 46)
	send.pressed.connect(func(): ask(input.text))
	row.add_child(send)
	return shell

## Topic chips for the chosen game (and nothing about buying where there is no store).
func _fill_topics() -> void:
	for c in _topics.get_children():
		c.queue_free()
	var list := ["Backspin", "Side spin", "Position play"]
	list += {"eight": ["8-ball rules"], "uk": ["UK rules"], "nine": ["Push out"], "snooker": ["Snooker points", "Free ball"]}.get(game, [])
	list += ["Fouls", "Streaks", "Tournament"]
	if not _compact:
		list += ["Online play", "Restore purchases" if Shop.iap_enabled else "Cue Shop"]
	for t in list:
		var b: Button = UI.button(" " + t + " ", "dark", 22) if _compact else _side_button(t)
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		b.pressed.connect(func(): ask(t, tr(t)))   # the player's bubble shows the topic in the app's language
		_topics.add_child(b)

func _scroll_bottom() -> void:
	if not is_instance_valid(_scroll):
		return
	await get_tree().process_frame
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)

func ask(question: String, shown := "") -> void:
	var q := question.strip_edges()
	if q == "":
		return
	var norm := q.to_lower()
	if norm == _last_q and game == _last_game and answer_label != null:
		call_deferred("_scroll_bottom")
		input.text = ""
		input.release_focus()
		return
	_last_q = norm
	_last_game = game
	var text: String = KB.answer(q, game)
	if answer_label != null:
		answer_label.name = "CoachAnswerOld%d" % _asked
	_asked += 1
	var said := shown if shown != "" else q
	var you := _bubble(said, true)
	var coach := _bubble(text, false)
	answer_label = coach.get_meta("text")
	answer_label.name = "CoachAnswer"
	# Chronological ChatGPT order: append user prompt then COACH reply at the bottom, and auto-scroll down.
	_log.add_child(you)
	_log.add_child(coach)
	_remember(q if shown != "" else said, text)   # a topic is kept in English, so it follows a new language
	call_deferred("_scroll_bottom")
	input.text = ""
	input.release_focus()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()

## One chat message: user pill on the right, COACH answer cleanly on the left.
func _bubble(text: String, mine: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var pad := Control.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.custom_minimum_size.x = 76 if mine else 32
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#245b47") if mine else Color("#0c241c")
	sb.set_corner_radius_all(22)
	if mine:
		sb.corner_radius_bottom_right = 6
	else:
		sb.corner_radius_bottom_left = 6
		sb.set_border_width_all(1)
		sb.border_color = Color(UI.GOLD, 0.28)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_theme_constant_override("separation", 3)
	card.add_child(col)
	if not mine:
		var tag := UI.label("✦ COACH", 19 if _compact else 21, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(tag)
	var l := UI.label("" if mine else text, 25 if _compact else 27, UI.TEXT, false, HORIZONTAL_ALIGNMENT_RIGHT if mine else HORIZONTAL_ALIGNMENT_LEFT)
	if mine:
		UI.raw(l)   # what the player typed stays as typed (raw before the text, so it is not looked up)
		l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 120
	if mine:
		# the player's bubble as wide as what they typed, up to the chat's width ("Backspin" had a bar across the
		# whole chat: phone 2026-12-19, F20); the space on its left stays empty
		var fs := l.get_theme_font_size("font_size")
		var w := l.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var wide: float = _log.size.x if _log != null and _log.size.x > 0 else (_scroll.size.x - 42.0 if _scroll != null and _scroll.size.x > 0 else 560.0)
		var room: float = wide - 76 - 36 - 8   # before the chat is laid out: its scroll box, else a narrow guess
		l.custom_minimum_size.x = clampf(ceilf(w) + 4, 60.0, maxf(room, 120.0))
		card.size_flags_horizontal = Control.SIZE_SHRINK_END
		pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
