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
	prof.pressed.connect(on_profile)
	box.add_child(UI.row([cue_b, prof], 18))
	box.add_child(UI.divider())
	# sound / vibrate
	box.add_child(_toggle_row("Sound", App.sound_on, func(on): App.set_sound(on); on_change.call("sound")))
	box.add_child(UI.divider())
	box.add_child(_toggle_row("Vibrate on your turn", App.vibrate_on, func(on): App.set_vibrate(on); on_change.call("vibrate")))
	box.add_child(UI.divider())
	# table size (pool games; snooker is always the full table)
	var sg := ButtonGroup.new()
	var full := UI.chip("Full", sg, 28)
	var med := UI.chip("Medium", sg, 28)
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
	# table colour swatches
	var cg := ButtonGroup.new()
	var sw: Array = [_name("Table colour")]
	for id in ["ivory", "baize", "blue", "red"]:
		var b := _swatch(id, cg)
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
	var l := UI.label(App.CLOTH_NAMES[id], 21, UI.MUTED, false)
	l.position = Vector2(0, 50)
	l.size = Vector2(104, 30)
	b.add_child(l)
	return b
