extends RefCounted
## Character picker (app openCharacterPicker, prod 1.0.13): seven characters, a big preview, "Use <name>".
## The player chooses who they are in the face-off; it is never guessed from their name. Editable under Profile.

const FO := preload("res://core/faceoff.gd")

## on_done(c): the chosen character id, or "" when closed without choosing.
static func open(parent: Node, on_done: Callable) -> Dictionary:
	var st := {"pick": App.character if App.character != "" else "alex", "closed": false}
	var finish := func(c: String):
		if st.closed:
			return
		st.closed = true
		st.pop.root.queue_free()
		on_done.call(c)
	var pop := UI.popup(parent, "Choose your character", 1500, func(): finish.call(""))
	st.pop = pop
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 34)
	pop.box.add_child(body)
	var grid := GridContainer.new()
	grid.columns = 4   # 7 characters: two rows
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	body.add_child(grid)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 14)
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(side)
	var big := TextureRect.new()
	big.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	big.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	big.custom_minimum_size = Vector2(330, 470)
	side.add_child(big)
	var role := UI.label("", 26, UI.MUTED, false)
	side.add_child(role)
	var use := UI.button("Use", "go", 30, 330)
	side.add_child(use)
	var cards := {}
	var refresh := func():
		var m: Dictionary = FO.META[st.pick]
		big.texture = FO.preview(st.pick)
		role.text = "%s · %s" % [m.name, m.role]
		use.text = "Use " + m.name
		for c in cards:
			cards[c].set_pressed_no_signal(c == st.pick)
	for c in FO.CHARS:
		var m: Dictionary = FO.META[c]
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(260, 220)
		b.add_theme_stylebox_override("normal", UI.slab(Color("#173f31"), 24, 4, Color("#0b2219")))
		b.add_theme_stylebox_override("hover", UI.slab(Color("#173f31"), 24, 4, Color("#0b2219")))
		b.add_theme_stylebox_override("pressed", UI.slab(Color("#245a46"), 24, 4, UI.GOLD))
		b.add_theme_stylebox_override("hover_pressed", UI.slab(Color("#245a46"), 24, 4, UI.GOLD))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var v := VBoxContainer.new()
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var img := TextureRect.new()
		img.texture = FO.head(c)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		img.custom_minimum_size = Vector2(0, 120)
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(img)
		# the name as written, "✓ Yours" in the language (the label is not translated as a whole)
		var n: Label = UI.raw(UI.label(m.name + ("  " + TranslationServer.translate("✓ Yours") if c == App.character else ""), 26))
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(n)
		var r := UI.label(m.role, 20, UI.MUTED, false)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(r)
		b.add_child(v)
		b.pressed.connect(func():
			st.pick = c
			refresh.call())
		cards[c] = b
		grid.add_child(b)
	use.pressed.connect(func():
		App.set_character(st.pick)
		finish.call(st.pick))
	refresh.call()
	return pop
