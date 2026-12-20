extends RefCounted
## Nonmodal offline help and match feedback. No tree pause, entitlement writes or network calls.
var G: Node
var ask_button: Button
var panel   # scenes/ui/coach_chat.gd
var input: LineEdit
var answer_label: Label
var review_panel: PanelContainer
var review_label: Label
var generation := 0

func _init(game: Node) -> void:
	G = game
	# A gold "CHAT" pill tucked beside the COACH button during Friends Hangout (online) for offline Coach Q&A.
	var ask := Button.new()
	ask.name = "AskCoach"
	ask.text = "CHAT"
	ask.tooltip_text = "Chat with COACH · offline help"
	ask.focus_mode = Control.FOCUS_NONE
	ask.custom_minimum_size = Vector2(78, 42)
	ask.size = ask.custom_minimum_size
	ask.position = Vector2(-64, 30)
	ask.add_theme_font_override("font", UI.bold())
	ask.add_theme_font_size_override("font_size", 20)
	for st in ["font_color", "font_hover_color", "font_pressed_color"]:
		ask.add_theme_color_override(st, Color("#2a1c06"))
	for st in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = UI.GOLD if st != "pressed" else UI.GOLD_DARK
		sb.set_corner_radius_all(21)
		sb.set_border_width_all(3)
		sb.border_color = Color("#0b2219")
		sb.shadow_size = 6
		sb.shadow_color = Color(0, 0, 0, 0.4)
		sb.anti_aliasing = true
		ask.add_theme_stylebox_override(st, sb)
	ask.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	ask_button = ask
	G.hud.coach_button.add_child(ask)
	ask.pressed.connect(func(): close_help() if panel != null and panel.visible else open())
	sync_visibility()

func sync_visibility() -> void:
	if ask_button != null and is_instance_valid(ask_button):
		# Friends Hangout uses the COACH shot guide only — never show AI COACH chat pill inside online friend matches.
		ask_button.visible = false
		if G.mode == "online" and panel != null and panel.visible:
			close_help()

## The chat card sits clear of both the power bar and tool column; closes overlapping HUD panels cleanly.
func open() -> void:
	if G.mode == "online":
		return
	if G.hud != null:
		G.hud.spin_panel.visible = false
		G.hud.emote_panel.visible = false
		if G.hud.tcp_panel.visible:
			G.hud.tcp_panel.visible = false
	if review_panel != null:
		review_panel.hide()
	var vp: Vector2 = G.hud.get_viewport_rect().size
	if panel != null and panel.game != G.game:
		panel.queue_free()
		panel = null
		input = null
	if panel == null:
		panel = preload("res://scenes/ui/coach_chat.gd").new()
		panel.name = "CoachChat"
		panel.setup(G.game, true)
		panel.closed.connect(close_help)
		G.hud.add_child(panel)
		input = panel.input
	var w := minf(640.0, vp.x - 440.0)
	panel.custom_minimum_size = Vector2(w, vp.y - 150)
	panel.size = panel.custom_minimum_size
	var x := 210.0 if App.power_side != "right" else maxf(200.0, vp.x - 240.0 - w)
	panel.position = Vector2(x, 120)
	panel.show()

func submit_question() -> void:
	panel.ask(input.text)
	answer_label = panel.answer_label

func close_help() -> void:
	if panel != null: panel.hide()
	if input != null: input.release_focus()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): DisplayServer.virtual_keyboard_hide()

func _box() -> PanelContainer:
	var box := PanelContainer.new()
	var sb := UI.slab(Color(0.04, 0.13, 0.10, 0.62), 20, 2, Color(UI.GOLD, 0.72))
	sb.content_margin_left = 24
	sb.content_margin_right = 20
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	sb.shadow_size = 12
	sb.shadow_color = Color(0, 0, 0, 0.30)
	box.add_theme_stylebox_override("panel", sb)
	G.hud.add_child(box)
	return box

func reset() -> void:
	generation += 1
	close_help()
	if review_panel != null: review_panel.hide()

func show_review(text: String) -> void:
	generation += 1
	var token := generation
	if review_panel == null:
		review_panel = _box()
		var row := HBoxContainer.new()
		review_panel.add_child(row)
		review_label = UI.label("", 26, Color.WHITE)
		review_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		review_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(review_label)
		var close := UI.button("×", "dark", 24)
		row.add_child(close)
		close.pressed.connect(func(): review_panel.hide())
	review_panel.custom_minimum_size.x = minf(1080, G.hud.get_viewport_rect().size.x - 360)
	review_panel.position = Vector2((G.hud.get_viewport_rect().size.x - review_panel.custom_minimum_size.x) / 2, 100)
	review_label.text = "COACH · " + text
	review_panel.show()
	G.get_tree().create_timer(8.0).timeout.connect(func():
		if is_instance_valid(review_panel) and generation == token: review_panel.hide())
