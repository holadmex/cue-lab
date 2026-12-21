extends RefCounted
class_name UI
## Shared look for menus and pop-ups (mockup option B "Depth 3D"): raised slabs, glass columns,
## mint "go" buttons, dark secondary buttons, round chips. All built in code, no theme files.

const TEXT := Color("#f3efe2")
const MUTED := Color("#b9c7bd")
const GOLD := Color("#e7c77d")
const GOLD_DARK := Color("#b8913e")
const PANEL := Color("#1d4a39")
const PANEL_DARK := Color("#123126")
const MINT := Color("#5fe3a4")
const MINT_DARK := Color("#2fb57a")

static var _bold: FontVariation

static func bold() -> Font:
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = ThemeDB.fallback_font
		_bold.variation_embolden = 0.9
	return _bold

## A phone font for a script the app font lacks (Chinese). Bold text gets it emboldened too: bold text otherwise
## drew Chinese thin (2026-12-16).
static func add_script_font(f: Font, heavy: Font = null) -> void:
	var base := ThemeDB.fallback_font
	var fb: Array[Font] = base.fallbacks
	fb.append(f)
	base.fallbacks = fb
	if heavy == null:
		heavy = FontVariation.new()
		heavy.base_font = f
		heavy.variation_embolden = bold().variation_embolden
	heavy.set_meta("script_font_of", f)
	var bf: Array[Font] = bold().fallbacks
	bf.append(heavy)
	bold().fallbacks = bf

## The app's own emoji and symbols (assets/fonts/, made by make_icon_fonts.py) behind every font, plain and bold, on
## every phone: iOS's emoji and symbol fonts cannot be loaded by the font engine and the app font has neither, so on
## iPhone REACT, the face-off cup, the streak badges and symbols like ✓ ▶ ↶ ⌂ drew blank (Friends Hangout
## 2026-12-21). The symbols come first, in the bold face for bold text. Neither changes text height.
## Android builds leave assets/fonts/ out and use the phone's own fonts, which work there.
const EMOJI_FONT := "res://assets/fonts/emoji.ttf"
const SYMBOL_FONTS := ["res://assets/fonts/symbols.ttf", "res://assets/fonts/symbols-bold.ttf"]
static var _emoji: Font = null
static var _symbols: Array = []   # [plain, bold]
static var _emoji_tried := false

static func ensure_emoji() -> void:
	if not _emoji_tried:
		_emoji_tried = true
		_emoji = load(EMOJI_FONT) if ResourceLoader.exists(EMOJI_FONT) else null
		if ResourceLoader.exists(SYMBOL_FONTS[0]) and ResourceLoader.exists(SYMBOL_FONTS[1]):
			_symbols = [load(SYMBOL_FONTS[0]), load(SYMBOL_FONTS[1])]
		if (_emoji == null or _symbols.size() != 2 or _symbols.has(null)) and OS.get_name() != "Android":
			push_warning("emoji: the app's emoji or symbol font is missing")
		if _symbols.has(null):
			_symbols = []
	for pair in [[ThemeDB.fallback_font, 0], [bold(), 1]]:
		var f: Font = pair[0]
		var fb: Array[Font] = f.fallbacks
		var add: Array[Font] = []
		if not _symbols.is_empty():
			add.append(_symbols[pair[1]])
		if _emoji != null:
			add.append(_emoji)
		var changed := false
		for x in add:
			if not fb.has(x):
				fb.append(x)
				changed = true
		if changed:
			f.fallbacks = fb

static func emoji_font() -> Font:
	return _emoji

## [plain, bold] symbol fonts, or [] when the build has none (Android).
static func symbol_fonts() -> Array:
	return _symbols

static func remove_script_font(f: Font) -> void:
	var keep: Array[Font] = []
	for x in ThemeDB.fallback_font.fallbacks:
		if x != f:
			keep.append(x)
	ThemeDB.fallback_font.fallbacks = keep
	var keep_bold: Array[Font] = []
	for x in bold().fallbacks:
		if not (x.has_meta("script_font_of") and x.get_meta("script_font_of") == f):   # (the emoji font has no such meta)
			keep_bold.append(x)
	bold().fallbacks = keep_bold

static func label(text: String, size: int, col := TEXT, is_bold := true, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if is_bold:
		l.add_theme_font_override("font", bold())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Text a person wrote (names, chat): shown as typed, never run through the translation ("Snow" stays "Snow").
static func raw(c: Control) -> Control:
	c.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	return c

## Shrinks a one-line label's font until the text it shows (translated: the box was sized for English) fits
## max_w, down to 60 % of its size (languages, 2026-12-16).
static func fit(l: Control, max_w: float) -> Control:   # a Label or a Button
	var size: int = l.get_theme_font_size("font_size")
	var font: Font = l.get_theme_font("font")
	var shown := l.tr(l.text)
	var smallest := int(size * .6)
	while size > smallest and font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_w:
		size -= 1
	l.add_theme_font_size_override("font_size", size)
	return l

## Rounded box with a lighter top edge and a darker "thickness" lip underneath (raised look).
static func slab(bg: Color, radius := 26, lip := 6, border := Color(1, 1, 1, 0.08)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_width_top = 2
	s.border_width_bottom = lip
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_color = border
	s.border_blend = false
	s.shadow_color = Color(0, 0, 0, 0.45)
	s.shadow_size = 14
	s.shadow_offset = Vector2(0, 8)
	s.anti_aliasing = true
	return s

static func _button_style(bg: Color, lip_col: Color, radius: int, pressed := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg.darkened(0.08) if pressed else bg
	s.set_corner_radius_all(radius)
	s.border_width_bottom = 2 if pressed else 7
	s.border_color = lip_col
	s.content_margin_left = 28
	s.content_margin_right = 28
	s.content_margin_top = 12 + (5 if pressed else 0)
	s.content_margin_bottom = 12
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 8
	s.shadow_offset = Vector2(0, 4)
	s.anti_aliasing = true
	return s

## kind: "go" (mint), "gold", "dark"
static func button(text: String, kind := "dark", size := 34, min_w := 0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", bold())
	b.add_theme_font_size_override("font_size", size)
	var bg := Color("#2f4a40")
	var lip := Color("#1a2b25")
	var fg := TEXT
	if kind == "go":
		bg = MINT
		lip = MINT_DARK.darkened(0.25)
		fg = Color("#0d2a1d")
	elif kind == "gold":
		bg = GOLD
		lip = GOLD_DARK.darkened(0.2)
		fg = Color("#2a1c06")
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, fg)
	b.add_theme_stylebox_override("normal", _button_style(bg, lip, 24))
	b.add_theme_stylebox_override("hover", _button_style(bg.lightened(0.06), lip, 24))
	b.add_theme_stylebox_override("pressed", _button_style(bg, lip, 24, true))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# disabled: same round shape, greyed (it fell back to the square theme box before)
	b.add_theme_stylebox_override("disabled", _button_style(Color("#2a3f37"), Color("#1a2b25"), 24))
	b.add_theme_color_override("font_disabled_color", Color(MUTED, 0.6))
	if min_w > 0:
		b.custom_minimum_size.x = min_w
	return b

## Toggle chip (game / level pickers). Chips in one ButtonGroup act like radio buttons.
static func chip(text: String, group: ButtonGroup, size := 28) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", bold())
	b.add_theme_font_size_override("font_size", size)
	var off := StyleBoxFlat.new()
	off.bg_color = Color("#0f2a20")
	off.set_corner_radius_all(30)
	off.border_width_bottom = 1
	off.border_width_top = 1
	off.border_width_left = 1
	off.border_width_right = 1
	off.border_color = Color(1, 1, 1, 0.12)
	off.content_margin_left = 26
	off.content_margin_right = 26
	off.content_margin_top = 10
	off.content_margin_bottom = 10
	var on := off.duplicate()
	on.bg_color = GOLD
	on.border_color = GOLD_DARK
	b.add_theme_stylebox_override("normal", off)
	b.add_theme_stylebox_override("hover", off)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_stylebox_override("disabled", off)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_pressed_color", Color("#2a1c06"))
	b.add_theme_color_override("font_hover_pressed_color", Color("#2a1c06"))
	return b

## Centred pop-up card over a dimmed backdrop. Returns {root, box} — add content to box (a VBoxContainer).
## The card closes itself when root is freed.
static func popup(parent: Node, title: String, width := 980, on_close := Callable()) -> Dictionary:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var close := func():
		if on_close.is_valid():
			on_close.call()
		else:
			root.queue_free()
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.06, 0.05, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	# tapping outside the card closes it, like the app's dialogs
	dim.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			close.call())
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = width
	var sb := slab(Color("#1f5141"), 46, 10, Color("#0e2a20"))
	sb.bg_color = Color("#215645")
	sb.content_margin_left = 56
	sb.content_margin_right = 56
	sb.content_margin_top = 44
	sb.content_margin_bottom = 46
	sb.shadow_size = 40
	sb.shadow_color = Color(0, 0, 0, 0.6)
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 26)
	card.add_child(box)
	# header: title in the middle, a round × close button on the right
	var head := HBoxContainer.new()
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(68, 0)
	head.add_child(pad)
	var t := label(title, 52)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := Button.new()
	x.text = "×"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(68, 68)
	x.add_theme_font_size_override("font_size", 44)
	x.add_theme_font_override("font", bold())
	x.add_theme_color_override("font_color", TEXT)
	for st in ["normal", "hover", "pressed"]:
		var xs := StyleBoxFlat.new()
		xs.bg_color = Color("#123528") if st != "pressed" else Color("#0d281e")
		xs.set_corner_radius_all(34)
		x.add_theme_stylebox_override(st, xs)
	x.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	x.pressed.connect(close)
	head.add_child(x)
	head.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	box.add_child(head)
	parent.add_child(root)
	# Pop in: scale from 92 % like the B mock's raised cards.
	card.pivot_offset = Vector2(width / 2.0, 200)
	card.scale = Vector2(0.92, 0.92)
	card.modulate.a = 0.0
	# a card taller than the screen (Settings on a phone once Language was added, 2026-12-16) is shrunk to fit.
	# The holder is shrunk, not the card: a container puts its card back to full size whenever it lays it out again
	# (on the phone: the Chinese font arriving), so a shrunk card grew back off the screen.
	var place := func():
		var vh := root.get_viewport_rect().size.y
		var room := vh - 16.0
		var k := minf(1.0, room / card.size.y) if card.size.y > room else 1.0
		center.pivot_offset.x = center.size.x / 2.0
		if k < 1.0:   # the point to shrink about that leaves the card in the middle of the screen
			center.pivot_offset.y = ((vh - card.size.y * k) / 2.0 - center.position.y - card.position.y * k) / (1.0 - k)
		center.scale = Vector2.ONE * k
	var tw := root.create_tween().set_parallel()
	tw.tween_property(card, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 1.0, 0.14)
	center.sort_children.connect(place)
	card.resized.connect(place)   # also fires on the first layout
	return {"root": root, "box": box}

## Divider between sections of a pop-up (user: rows must not run together).
static func divider() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, 0.28)
	r.custom_minimum_size = Vector2(0, 4)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

static func row(children: Array, sep := 18) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", sep)
	for c in children:
		h.add_child(c)
	return h

## A raised card around content (friend rows, side panels): user 2026-12-11 "wrap friend with a row shell".
static func shell(content: Control, bg := Color("#173f31"), radius := 22, pad_x := 22, pad_y := 12) -> PanelContainer:
	var p := PanelContainer.new()
	var s := slab(bg, radius, 4, Color(0, 0, 0, 0.25))
	s.shadow_size = 6
	s.shadow_offset = Vector2(0, 3)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	p.add_theme_stylebox_override("panel", s)
	p.add_child(content)
	return p

## Small round status dot.
static func dot(col: Color, d := 18) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(d, d)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.set_corner_radius_all(d / 2)
	p.add_theme_stylebox_override("panel", s)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

## Rounded text box used everywhere in the app (user 2026-12-11: round edges across the app, no square inputs).
static func round_input(e: LineEdit, radius := 32) -> LineEdit:
	for st in ["normal", "focus", "read_only"]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color("#0f2a21")
		s.set_corner_radius_all(radius)
		s.set_border_width_all(2)
		s.border_color = MINT if st == "focus" else Color(1, 1, 1, 0.14)
		s.content_margin_left = 28
		s.content_margin_right = 28
		s.content_margin_top = 8
		s.content_margin_bottom = 8
		s.anti_aliasing = true
		e.add_theme_stylebox_override(st, s)
	e.add_theme_color_override("font_color", TEXT)
	e.add_theme_color_override("font_placeholder_color", Color(MUTED, 0.75))
	e.add_theme_color_override("caret_color", MINT)
	touch_menu(e)
	return e

## Hold a finger on a text box: its Copy / Paste / Cut / Select all menu (user 2026-12-12: couldn't highlight and
## copy in the friend search). Godot draws its own text boxes, so Android's menu never appears; this is Godot's.
static func touch_menu(e: LineEdit) -> void:
	var st := {"down": false, "at": Vector2.ZERO, "id": 0}
	# One row above the box, like Android's copy/paste bar (a list below it hid behind the keyboard).
	var bar := PopupPanel.new()
	var mp := StyleBoxFlat.new()
	mp.bg_color = Color("#173f31")
	mp.set_corner_radius_all(18)
	mp.set_border_width_all(2)
	mp.border_color = Color(1, 1, 1, 0.18)
	mp.set_content_margin_all(8)
	bar.add_theme_stylebox_override("panel", mp)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	bar.add_child(row)
	for it in [["Paste", LineEdit.MENU_PASTE], ["Copy", LineEdit.MENU_COPY], ["Select all", LineEdit.MENU_SELECT_ALL], ["Cut", LineEdit.MENU_CUT]]:
		var b := Button.new()
		b.text = it[0]
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 64)
		b.add_theme_font_size_override("font_size", 30)
		b.add_theme_color_override("font_color", TEXT)
		var id: int = it[1]
		b.pressed.connect(func():
			bar.hide()
			e.grab_focus()
			e.menu_option(id)
			if id == LineEdit.MENU_SELECT_ALL:   # keep going: Copy / Cut next
				_show_touch_bar(e, bar))
		row.add_child(b)
	e.add_child(bar)
	e.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			st.down = ev.pressed
			st.at = ev.position
			st.id += 1
			if ev.pressed:
				var id: int = st.id
				e.get_tree().create_timer(0.5).timeout.connect(func():
					if is_instance_valid(e) and st.down and st.id == id:
						st.down = false
						_show_touch_bar(e, bar))
		elif ev is InputEventMouseMotion and st.down and ev.position.distance_to(st.at) > 24:
			st.down = false)   # a drag selects text instead

static func _show_touch_bar(e: LineEdit, bar: PopupPanel) -> void:
	bar.reset_size()
	var r := e.get_global_rect()
	var sz := Vector2(bar.get_contents_minimum_size())
	var x := clampf(r.position.x + 20, 10, e.get_viewport_rect().size.x - sz.x - 10)
	var y := r.position.y - sz.y - 12
	if y < 6:
		y = r.end.y + 12
	bar.popup(Rect2i(Vector2i(Vector2(x, y)), Vector2i(sz)))

## Visible rounded scroll bar for lists (user 2026-12-11: "add a scroll to your friend").
static func round_scroll(sc: ScrollContainer, always := true) -> ScrollContainer:
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS if always else ScrollContainer.SCROLL_MODE_AUTO
	var bar := sc.get_v_scroll_bar()
	bar.custom_minimum_size.x = 14
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0, 0, 0, 0.28)
	track.set_corner_radius_all(7)
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(MINT, 0.85)
	grab.set_corner_radius_all(7)
	var grab_hi := grab.duplicate()
	grab_hi.bg_color = MINT
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("grabber", grab)
	bar.add_theme_stylebox_override("grabber_highlight", grab_hi)
	bar.add_theme_stylebox_override("grabber_pressed", grab_hi)
	sc.add_theme_constant_override("scrollbar_v_separation", 12)
	return sc
