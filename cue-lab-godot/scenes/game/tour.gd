extends Control
## First-play walkthroughs (handoff G, 2026-12-17): 8-ball, snooker and a COACH lesson. Each points at the real
## control (a spotlight, not a wall of text), waits for the real action where there is one, and can be skipped at
## any step. Runs only in Practice (no clock, no stake, no ad credit); progress is saved per walkthrough, so one
## being seen never hides another, and a restart picks it up at the same step. Replay from the menu's Guide.

const IDS := ["eight", "snooker", "coach"]

## [text, target, wait]. target: a HUD control (or "table", "lesson", "none"); wait: what the player does to move on
## ("aim", "shot", "spin_open", "spin_set") or "next" for the Next button.
const AIM := ["Drag anywhere on the table to aim. The line shows where the white goes.", "table", "aim"]
const SHOOT := ["Pull the power bar down, then let go to shoot.", "power", "shot"]
const BANK := ["BANK shows shots off a cushion: the ball bounces off a rail into the pocket.", "bank", "next"]
const COACH := ["Stuck? Tap COACH for your best shot: where to aim, how hard, and where the white ends up.", "coach", "next"]
const STEPS := {
	"eight": [AIM, SHOOT,
		["Tap SPIN to choose where the cue hits the white.", "spin", "spin_open"],
		["Drag the dot: low brings the white back, high makes it follow. Close the panel when you are done.", "spin_panel", "spin_set"],
		["GUIDE shows where the balls will go. Tap it to hide or show the lines.", "guide", "next"],
		BANK, COACH,
		["In a match, pot your group (solids or stripes), then the 8-ball to win. Pot the 8-ball early and you lose the frame.", "none", "next"]],
	"snooker": [AIM, SHOOT,
		["Pot a red (1 point), then any colour: yellow 2, green 3, brown 4, blue 5, pink 6, black 7. While reds are left, a potted colour goes back on its spot.", "none", "next"],
		["When the reds are gone, pot the colours in order: yellow, green, brown, blue, pink, black.", "none", "next"],
		["Fouls give your opponent at least 4 points: missing the ball you are on, hitting the wrong ball first, or potting the white.", "none", "next"],
		["Think about the next ball: SPIN and power decide where the white stops.", "spin", "next"],
		BANK, COACH],
	"coach": [
		["This is your lesson card. COACH has set up the drill and planned the shot.", "lesson", "next"],
		["Drag to aim along COACH's line. Green means your aim pots; gold is only an estimate.", "table", "aim"],
		["The gold mark on the power bar shows how hard COACH wants you to hit.", "power", "next"],
		["If the plan uses spin, SPIN shows it. Match it before you shoot.", "spin", "next"],
		["Now pull and release to play the shot.", "power", "shot"],
		["See where the white stopped and whether the next ball is open. Try the drill again or move on from the card.", "lesson", "next"]],
}
const TITLES := {"eight": "8-ball walkthrough", "snooker": "Snooker walkthrough", "coach": "COACH lesson walkthrough"}

var G: Node
var id := ""
var step := 0
var _start_angle := 0.0
var _start_shots := 0
var starts := 0   # how many times a walkthrough was started (tests: one lesson start, one walkthrough)
var _bubble: PanelContainer
var _text: Label
var _count: Label
var _title: Label
var _next: Button
var _skip: Button
var _saw_drag := false   # this step saw the finger aim (a lesson turning the stick itself is not the player)
var _saw_open := false   # this step saw the spin panel open
var _hole := Rect2()
var _avoid_key := ""

# ---------------------------------------------------------------- saved state (App.progress.tours)
## null: never seen; "offered": Quick Play offered it; "done": finished or skipped; an int: the step to resume at.
static func state(tour_id: String):
	var t = App.progress.get("tours")
	return t.get(tour_id) if t is Dictionary else null

static func set_state(tour_id: String, v) -> void:
	if not (App.progress.get("tours") is Dictionary):
		App.progress.tours = {}
	App.progress.tours[tour_id] = v
	App.save_progress()

static func pending(tour_id: String) -> bool:
	return not is_state(tour_id, "done")

## The saved value is a word or a step number: compare without mixing types.
static func is_state(tour_id: String, word: String) -> bool:
	var s = state(tour_id)
	return s is String and s == word

## Replay from the Guide: start again at the first step.
static func replay(tour_id: String) -> void:
	set_state(tour_id, 0)

# ---------------------------------------------------------------- the overlay
func _init(game: Node) -> void:
	G = game

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # the real controls stay usable under the spotlight
	_bubble = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#0f2a1ef2")
	st.border_color = Color("#f2c14e")
	st.set_border_width_all(3)
	st.set_corner_radius_all(22)
	for side in ["left", "right"]:
		st.set("content_margin_" + side, 26)
	for side in ["top", "bottom"]:
		st.set("content_margin_" + side, 18)
	_bubble.add_theme_stylebox_override("panel", st)
	_bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_bubble.add_child(box)
	var head := HBoxContainer.new()
	_title = UI.label("", 22, Color("#f2c14e"), true, HORIZONTAL_ALIGNMENT_LEFT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count = UI.label("", 22, Color(1, 1, 1, .7), true, HORIZONTAL_ALIGNMENT_RIGHT)
	_count.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	head.add_child(_title)
	head.add_child(_count)
	box.add_child(head)
	_text = UI.label("", 28, Color.WHITE, false, HORIZONTAL_ALIGNMENT_LEFT)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(700, 0)
	box.add_child(_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_END
	_skip = _btn("Skip walkthrough", false)
	_skip.pressed.connect(skip)
	_next = _btn("Next", true)
	_next.pressed.connect(advance)
	row.add_child(_skip)
	row.add_child(_next)
	box.add_child(row)
	add_child(_bubble)
	visible = false

func _btn(t: String, main: bool) -> Button:
	var b := Button.new()
	b.text = t
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(150, 64)
	b.add_theme_font_size_override("font_size", 26)
	var s := StyleBoxFlat.new()
	s.bg_color = Color("#f2c14e") if main else Color("#ffffff22")
	s.set_corner_radius_all(18)
	s.content_margin_left = 22
	s.content_margin_right = 22
	for k in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(k, s)
	var fc := Color("#1b1406") if main else Color.WHITE
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(k, fc)
	return b

func active() -> bool:
	return id != ""

func start(tour_id: String) -> void:
	starts += 1
	var s = state(tour_id)
	id = tour_id
	step = int(s) if (s is int or s is float) else 0
	if step >= STEPS[id].size():
		step = 0
	if STEPS[id][step][2] == "spin_set" and step > 0:
		step -= 1   # back after a restart with the spin panel closed: open it again first
	_enter()

func _enter() -> void:
	var sd: Array = STEPS[id][step]
	set_state(id, step)   # restart mid-walkthrough: back at this step
	_start_angle = G.angle
	_start_shots = G.shots
	_saw_drag = false
	_saw_open = false
	_avoid_key = "-"   # place the bubble again for this step's text
	_title.text = TITLES[id]
	_count.text = "%d / %d" % [step + 1, STEPS[id].size()]
	_text.text = sd[0]
	_next.visible = sd[2] == "next"
	_next.text = "Done" if step == STEPS[id].size() - 1 else "Next"
	visible = true
	queue_redraw()

## Leave without finishing (Practice switched game): the step stays saved for next time.
func stop() -> void:
	id = ""
	visible = false

func advance() -> void:
	if not active():
		return
	step += 1
	if step >= STEPS[id].size():
		_end("Walkthrough done · replay it any time from Guide")
	else:
		_enter()

func skip() -> void:
	if active():
		_end("Walkthrough skipped · replay it any time from Guide")

func _end(note: String) -> void:
	set_state(id, "done")
	id = ""
	visible = false
	if G.hud != null:
		G.hud.toast(tr(note))

## Waiting on the player: the step moves on when they have really done it.
func _done_waiting() -> bool:
	var wait: String = STEPS[id][step][2]
	match wait:
		"aim":
			_saw_drag = _saw_drag or (G.drag is String and G.drag == "aim")
			return _saw_drag and absf(wrapf(G.angle - _start_angle, -180.0, 180.0)) > 6.0
		"shot":
			_start_shots = mini(_start_shots, G.shots)   # a new rack or an undo lowers the count
			return G.shots > _start_shots and not G.playing
		"spin_open":
			return G.hud.spin_panel.visible
		"spin_set":
			_saw_open = _saw_open or G.hud.spin_panel.visible
			return _saw_open and not G.hud.spin_panel.visible
	return false

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_avoid_key = "-"

func _process(_dt: float) -> void:
	if not active():
		return
	var blocked: bool = G.modal != null or G.faceoff_view != null or G.get("_result_popup") != null
	visible = not blocked
	if blocked:
		return
	if _done_waiting():
		advance()
		if not active():
			return
	var r := _target_rect()
	var key := str(_avoid_rects())
	if r != _hole or key != _avoid_key:
		_hole = r
		_avoid_key = str(_avoid_rects())
		_place_bubble()
		queue_redraw()

func _target_rect() -> Rect2:
	var t: String = STEPS[id][step][1]
	var h = G.hud
	var c: Control = null
	match t:
		"table":
			return h.table_rect().grow(-8)
		"power":
			c = h.power_bar
		"spin":
			c = h.spin_button
		"spin_panel":
			c = h.spin_panel if h.spin_panel.visible else h.spin_button
		"guide":
			c = h.guide_button
		"bank":
			c = h.bank_button
		"coach":
			c = h.coach_button
		"lesson":
			if G.lessons != null and G.lessons._card != null and G.lessons._card.visible:
				c = G.lessons._card
	if c == null or not c.is_visible_in_tree():
		return Rect2()
	return c.get_global_rect().grow(10)

## The bubble sits where it covers least: away from the spotlight (unless that is the whole table) and off COACH's
## card and the lesson card, inside the safe margins.
func _place_bubble() -> void:
	var vp := get_viewport_rect().size
	_bubble.reset_size()
	var sz := _bubble.get_combined_minimum_size()
	var avoid := _avoid_rects()
	var best := Vector2((vp.x - sz.x) / 2.0, vp.y - sz.y - 40.0)
	var best_cost := INF
	var top_y := 110.0
	var low_y := vp.y - sz.y - 40.0
	var mid_x := (vp.x - sz.x) / 2.0
	var left_x := 240.0
	var right_x := vp.x - sz.x - 230.0
	var spots := [Vector2(mid_x, low_y), Vector2(mid_x, top_y)]
	for k in 13:   # then along the bottom and the top, left to right
		var x := lerpf(left_x, maxf(left_x, right_x), k / 12.0)
		spots.append(Vector2(x, low_y))
		spots.append(Vector2(x, top_y))
	for p in spots:
		var r := Rect2(p, sz)
		var cost := 0.0
		for a in avoid:
			cost += r.intersection(a).get_area()
		if cost < best_cost - 1.0:
			best_cost = cost
			best = p
	_bubble.position = best

func _avoid_rects() -> Array:
	var out := []
	var vp := get_viewport_rect().size
	if _hole.size != Vector2.ZERO and _hole.get_area() < vp.x * vp.y * .4:
		out.append(_hole.grow(20))
	var cards := []
	if G.hud.get("coach_card") != null:
		cards.append(G.hud.coach_card)
	if G.lessons != null and G.lessons._card != null:
		cards.append(G.lessons._card)
	for c in cards:
		if c.is_visible_in_tree():
			out.append(c.get_global_rect().grow(12))
	return out

func _draw() -> void:
	if not active():
		return
	var vp := get_viewport_rect().size
	var dim := Color(0, 0, 0, .45)
	if _hole.size == Vector2.ZERO:
		draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, .25))
		return
	var h := _hole
	draw_rect(Rect2(0, 0, vp.x, h.position.y), dim)
	draw_rect(Rect2(0, h.end.y, vp.x, vp.y - h.end.y), dim)
	draw_rect(Rect2(0, h.position.y, h.position.x, h.size.y), dim)
	draw_rect(Rect2(h.end.x, h.position.y, vp.x - h.end.x, h.size.y), dim)
	draw_rect(h, Color("#f2c14e"), false, 4.0)
