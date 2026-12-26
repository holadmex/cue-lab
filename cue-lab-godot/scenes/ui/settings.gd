extends RefCounted
## Settings pop-up (app index.html #settingsDialog), shared by the home menu and the game screen:
## Change cue, Profile, Sound, Table size, Vibrate on your turn, Table colour.
## Online-only rows (Delete online account, Privacy choices) come with the online build.
## on_change(key) is called after a setting changes ("sound", "vibrate", "cloth", "size").

const SWATCH := {"ivory": "#e6f0f7", "baize": "#398c42", "blue": "#277eaf", "red": "#9a2a32"}

static func open(parent: Node, on_close: Callable, on_change: Callable, on_cue: Callable, snooker := false, on_profile := Callable()) -> Dictionary:
	var pop := UI.popup(parent, "Settings", 900, on_close)
	var box: VBoxContainer = pop.box
	box.add_theme_constant_override("separation", 12)
	# cue + profile (Privacy policy lives in the Guide: user 2026-12-11)
	var cue_b := UI.button("Change cue  ·  In use: " + App.CUES.get(App.launch.get("cue", "oak"), App.CUES.oak).name, "dark", 28)
	cue_b.pressed.connect(on_cue)
	var prof := UI.button("Profile", "dark", 28, 170)
	prof.name = "ProfileBtn"   # the walkthrough's character demo taps it
	prof.pressed.connect(on_profile)
	box.add_child(UI.row([cue_b, prof], 18))
	box.add_child(UI.divider())
	# sound / vibrate
	box.add_child(_toggle_row("Sound", App.sound_on, func(on): App.set_sound(on); on_change.call("sound")))
	box.add_child(UI.divider())
	box.add_child(_toggle_row("Vibrate on your turn", App.vibrate_on, func(on): App.set_vibrate(on); on_change.call("vibrate")))
	box.add_child(UI.divider())
	# usage statistics (core/metrics.gd): only in a build that has them; off stops them and clears this phone's data
	if Metrics.available():
		box.add_child(_toggle_row("Share usage statistics", Metrics.sharing(), func(on): Metrics.set_sharing(on); on_change.call("metrics")))
		box.add_child(UI.divider())
	# table size (pool games; snooker is always the full table)
	var sg := ButtonGroup.new()
	var full := UI.chip("Full", sg, 28)
	var med := UI.chip("Medium", sg, 28)
	full.name = "SizeFull"   # named: the walkthrough taps these in its demo
	med.name = "SizeMedium"
	(med if App.board_size == "medium" else full).button_pressed = true
	full.pressed.connect(func(): App.set_board_size("full"); on_change.call("size"))
	med.pressed.connect(func(): App.set_board_size("medium"); on_change.call("size"))
	var size_label := _name("Table size" + ("  (snooker: full)" if snooker else ""))
	box.add_child(_wide(UI.row([size_label, full, med], 16)))
	box.add_child(UI.divider())
	# power bar side (left / right-handed)
	var pg := ButtonGroup.new()
	var left_b := UI.chip("Left", pg, 28)
	var right_b := UI.chip("Right", pg, 28)
	(right_b if App.power_side == "right" else left_b).button_pressed = true
	left_b.pressed.connect(func(): App.set_power_side("left"); on_change.call("power_side"))
	right_b.pressed.connect(func(): App.set_power_side("right"); on_change.call("power_side"))
	box.add_child(_wide(UI.row([_name("Power bar"), left_b, right_b], 16)))
	box.add_child(UI.divider())
	# language (user 2026-12-16): the phone's language by default; each language listed in its own name
	# a button that opens every language at once as big buttons (user 2026-12-16: the drop-down list was tiny,
	# ran off the screen and could not scroll)
	# the name is translated here: with "  ›" added the whole text is no translation key ("Phone language" stayed English)
	var lang := UI.button(TranslationServer.translate(_lang_name(App.language)) + "  ›", "dark", 28, 380)
	lang.name = "Language"
	# the list sits inside Settings: Back or × on Settings takes it away too (second review: it was left behind)
	lang.pressed.connect(func(): _language_picker(pop.root, func(code: String):
		App.set_language(code)
		if is_instance_valid(lang):
			lang.text = TranslationServer.translate(_lang_name(code)) + "  ›"
		on_change.call("language")))
	box.add_child(_wide(UI.row([_name("Language"), lang], 16)))
	box.add_child(UI.divider())
	# table colour swatches
	var cg := ButtonGroup.new()
	var sw: Array = [_name("Table colour")]
	for id in ["ivory", "baize", "blue", "red"]:
		var b := _swatch(id, cg)
		b.name = "Cloth_" + id
		b.button_pressed = App.cloth == id
		b.pressed.connect(func(): App.set_cloth(id); on_change.call("cloth"))
		sw.append(b)
	box.add_child(_wide(UI.row(sw, 14)))
	box.add_child(UI.divider())
	if Shop.privacy_required():
		var priv := UI.button("Privacy choices", "dark", 28)
		priv.pressed.connect(Shop.show_privacy_options)
		box.add_child(UI.row([priv]))
		box.add_child(UI.divider())
	if App.LOCAL_BUILD and Shop.enabled:   # local Android test build only, never in a store build or on iPhone
		box.add_child(_toggle_row("Tester: unlock all cues", App.unlock_all, func(on): App.set_unlock_all(on); on_change.call("cue")))
		box.add_child(UI.divider())
	box.add_child(UI.label(App.version_label(), 20, UI.MUTED, false))
	var ok := UI.button("Done", "go", 32, 280)
	ok.pressed.connect(on_close)
	box.add_child(UI.row([ok]))
	return pop

## "Phone language", else the language in its own name ("Español" is no key: never translated).
static func _lang_name(code: String) -> String:
	return "Phone language" if code == "auto" else App.I18n.LANGS.get(code, "English")

## Every language on one card, three to a row; the one in use is lit. Picking one closes the card.
static func _language_picker(parent: Node, picked: Callable) -> Dictionary:
	var pick := {}
	pick.merge(UI.popup(parent, "Language", 1040, func(): pick.root.queue_free()))
	pick.root.name = "LanguagePicker"
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	var g := ButtonGroup.new()
	for code in ["auto"] + App.I18n.LANGS.keys():
		var c := UI.chip(_lang_name(code), g, 30)
		c.name = "Lang_" + code
		if code == "th" and App.I18n.thai_font(true) != null:
			# "ไทย" in every language: the Thai font sits behind the app font only while the app is in Thai
			c.add_theme_font_override("font", App.I18n.thai_font(true))
		if code != "auto":
			c.language = App.I18n.TEXT_LANG.get(code, code)   # "简体中文" marked Chinese: the phone draws it, no font to load
		c.custom_minimum_size = Vector2(296, 76)
		UI.fit(c, 260)
		c.button_pressed = code == App.language
		c.pressed.connect(func():
			pick.root.queue_free()
			picked.call(code))
		grid.add_child(c)
	pick.box.add_child(grid)
	return pick

static func _wide(row: HBoxContainer) -> HBoxContainer:
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return row

static func _name(text: String) -> Label:
	var l := UI.label(text, 28, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT)
	l.custom_minimum_size.x = 330
	return l

static func _toggle_row(text: String, on_now: bool, set: Callable) -> HBoxContainer:
	var g := ButtonGroup.new()
	var on := UI.chip("On", g, 28)
	var off := UI.chip("Off", g, 28)
	(on if on_now else off).button_pressed = true
	on.pressed.connect(func(): set.call(true))
	off.pressed.connect(func(): set.call(false))
	return _wide(UI.row([_name(text), on, off], 16))

## A round colour swatch with its name under it; gold ring when chosen.
static func _swatch(id: String, g: ButtonGroup) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = g
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(104, 92)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var dot := Control.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.position = Vector2(30, 0)
	dot.size = Vector2(44, 44)
	dot.draw.connect(func():
		dot.draw_circle(Vector2(22, 22), 20, Color(SWATCH[id]))
		dot.draw_arc(Vector2(22, 22), 21, 0, TAU, 40, UI.GOLD if b.button_pressed else Color(1, 1, 1, 0.25), 4.0 if b.button_pressed else 1.5, true))
	b.toggled.connect(func(_on): dot.queue_redraw())
	b.add_child(dot)
	var l := UI.fit(UI.label(App.CLOTH_NAMES[id], 21, UI.MUTED, false), 100)
	l.position = Vector2(0, 50)
	l.size = Vector2(104, 30)
	b.add_child(l)
	return b
