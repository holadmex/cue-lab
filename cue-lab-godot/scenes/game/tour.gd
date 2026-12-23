extends Control
## First-play walkthroughs (handoff G, 2026-12-17): 8-ball, snooker and a COACH lesson. Each points at the real
## control (a spotlight, not a wall of text), waits for the real action where there is one, and can be skipped at
## any step. Runs only in Practice (no clock, no stake, no ad credit); progress is saved per walkthrough, so one
## being seen never hides another, and a restart picks it up at the same step. Replay from the menu's Guide.

const IDS := ["eight", "snooker", "coach"]

## [text, target, wait, demo]. target: a HUD control (or "table", "lesson", "none"); wait: what the player does to move
## on ("aim", "shot", "spin_open", "spin_set") or "next" for the Next button; demo (optional): a shot the walkthrough
## plays for real on a small set-up (DEMOS), then puts the player's table back (user 2026-12-16: "don't just show").
const AIM := ["Drag anywhere on the table to aim. The line shows where the white goes.", "table", "aim"]
const SHOOT := ["Pull the power bar down, then let go to shoot.", "power", "shot"]
const BANK := ["BANK shows shots off a cushion: the ball bounces off a rail into the pocket.", "bank", "next", "bank"]
const COACH := ["Stuck? Tap COACH for your best shot. Watch: it pots the first ball with draw (low spin), so the white comes back for the next one.", "coach", "next", "coach"]
## user 2026-12-17: "tell them to minimize stuff or cancel some panel so they can take their shot". It points at no
## button: the COACH demo before it leaves COACH off, and a tap on COACH then would spend a free COACH shot.
const PANELS := ["Panel in the way of your shot? Close the SPIN panel or the COACH card with ×: the card comes back with your next shot. With COACH on, tap COACH to turn it off: its card and lines go. Tap it again to bring them back.", "none", "next"]
const CLOTH := ["Tap the gear button to change the table: colour (green, blue, red or snow) and size (full or medium).", "settings", "next", "cloth"]
const CLOTH_SN := ["Tap the gear button to change the table colour: green, blue, red or snow. Snooker is always the full-size table.", "settings", "next", "cloth"]
const CHARACTER := ["Your face-off character: tap the gear, then Profile, then Edit profile. Your next match shows the new one.", "settings", "next", "character"]
const HAND := ["Ball in hand: before the break, drag the white anywhere behind the line. After your opponent's foul, you may place it anywhere on the table.", "table", "next", "hand"]
const HAND_SN := ["Ball in hand: before the break, place the white anywhere in the D. If the white goes in (a foul), your opponent places it in the D.", "table", "next", "hand"]
const STEPS := {
	"eight": [HAND, AIM, SHOOT,
		["Tap SPIN to choose where the cue hits the white. With COACH on, SPIN blinks when your spin does not match COACH's shot: tap it and set it.", "spin", "spin_open"],
		["Drag the dot: low brings the white back, high makes it follow. Then close the panel with × so you can see the table and take your shot.", "spin_panel", "spin_set"],
		["GUIDE shows where the balls will go. Tap it to hide or show the lines.", "guide", "next"],
		BANK, COACH, PANELS, CLOTH, CHARACTER,
		["In a match, pot your group (solids or stripes), then the 8-ball to win. Pot the 8-ball early and you lose the frame.", "none", "next"]],
	"snooker": [HAND_SN, AIM, SHOOT,
		["Pot a red (1 point), then any colour: yellow 2, green 3, brown 4, blue 5, pink 6, black 7. While reds are left, a potted colour goes back on its spot.", "table", "next", "values"],
		["When the reds are gone, pot the colours in order: yellow, green, brown, blue, pink, black.", "none", "next"],
		["Fouls give your opponent at least 4 points: missing the ball you are on, hitting the wrong ball first, potting the white, or potting two colours in one shot.", "table", "next", "twocolours"],
		["Think about the next ball: SPIN and power decide where the white stops. With COACH on, SPIN blinks until your spin matches its shot: tap it and set it before you shoot.", "spin", "next"],
		BANK, COACH, PANELS, CLOTH_SN, CHARACTER],
	"coach": [
		["This is your lesson card. COACH has set up the drill and planned the shot.", "lesson", "next"],
		["Drag to aim along COACH's line. Green means your aim pots; gold is only an estimate.", "table", "aim"],
		["The gold mark on the power bar shows how hard COACH wants you to hit.", "power", "next"],
		["When SPIN blinks, your spin does not match COACH's plan yet: tap it, move the dot onto COACH's ring until the ring turns green, then close the panel with ×.", "spin", "next"],
		["Too many panels? The lesson card shrinks into the gold button when you aim, or tap – to shrink it, and × closes the SPIN panel. Tap the gold button or SPIN to bring them back.", "lesson", "next"],
		["Now pull and release to play the shot.", "power", "shot"],
		["See where the white stopped and whether the next ball is open. Try the drill again or move on from the card.", "lesson", "next"]],
}
## The demo set-ups, in table units (Phys.W x Phys.H), found by simulating the shots (each pots on the real physics;
## tests/tour_flow plays them). shots: [angle, power, top]; coach: COACH plans and plays that many shots itself, here
## a straight pot with draw (the SPIN panel opens to show it: the walkthrough's one draw shot, user 2026-12-16) that leaves the white on a short, gentle cut into a top pocket (8-ball: ball 2 is a
## hard cut from the start, so the draw is what makes it).
const DEMOS := {
	"eight": {
		"bank": {"cue": [150.08, 44.8], "balls": [[1, 140.0, 86.24]], "shots": [[103.67, 45.0, 0.0]]},
		# ball 2 where COACH's own choice is a medium draw (half the spin ruler) that brings the white back for a gentle
		# cut on the 2 into the top middle pocket, played plain (2026-12-17: with every spin on the ruler, the old spot
		# made full follow best; dead straight, the second pot needed a little draw so the white would not follow in)
		"coach": {"cue": [184.4, 72.4], "balls": [[1, 202.8, 90.8], [2, 136.0, 28.0]], "coach": 2},
		"cloth": {}, "character": {}, "hand": {}},
	"snooker": {
		"bank": {"cue": [199.86, 80.01], "balls": [[1, 196.3, 142.24]], "shots": [[92.98, 45.0, 0.0]]},
		"coach": {"cue": [294.0, 114.9], "balls": [[1, 323.2, 144.1], [2, 205.0, 40.0]], "coach": 2},
		# the real snooker rules and score: a red (+1), then a colour (+its value), all six colours on their spots
		"values": {"cue": [294.0, 114.9], "balls": [[1, 323.2, 144.1]], "spots": true, "coach": 2, "rules": "red"},
		# a red was just potted, a colour is on: yellow and green both go in (white draws back off one into the other)
		"twocolours": {"cue": [178.45, 106.68], "balls": [[16, 178.45, 4.85], [17, 178.45, 172.95]], "shots": [[-90.0, 80.0, -1.0]], "rules": "colour"},
		"cloth": {}, "character": {}, "hand": {}},
}
## A short name for each step (Guide › Walkthroughs lists them: go straight to one for a second look).
const TOPICS := {
	"eight": ["Ball in hand", "Aim", "Shoot", "Spin", "Spin", "GUIDE", "BANK", "COACH", "Panels", "Table", "Character", "Rules"],
	"snooker": ["Ball in hand", "Aim", "Shoot", "Points", "Colour order", "Fouls", "Spin", "BANK", "COACH", "Panels", "Table", "Character"],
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
var _back: Button
var _again: Button
var _last_angle := 0.0
var _swung := 0.0         # degrees the player has turned the stick by dragging, this step
var _saw_drag := false   # this step saw the finger aim (a lesson turning the stick itself is not the player)
var _saw_open := false   # this step saw the spin panel open
var _hole := Rect2()
var _avoid_key := ""
var demoing := false     # a demo shot is being played
var _demo_area := []     # table points the demo uses: the box keeps off them
var demo_shots := []     # what the last demo played: [{"pots": [...], "top": t}] (tests)
var spin_shown := false  # a demo with spin opened the SPIN panel to show it (tests)
var spin_opens := 0      # how many demo shots opened it: one draw shot is shown, not two (tests)
var _demo_tid := ""      # the walkthrough the running demo belongs to (Skip ends it at the next beat)
var _cloth_back := []    # [colour, size] to put back if the table demo is cut short (the taps save as they go)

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
	st.bg_color = Color("#0f2a1e99")   # see-through: the table shows under it (user 2026-12-16)
	st.border_color = Color("#f2c14e")
	st.set_border_width_all(3)
	st.set_corner_radius_all(22)
	for side in ["left", "right"]:
		st.set("content_margin_" + side, 26)
	for side in ["top", "bottom"]:
		st.set("content_margin_" + side, 18)
	_bubble.add_theme_stylebox_override("panel", st)
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE   # only its buttons take touches: aiming and shooting go through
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
	_text.custom_minimum_size = Vector2(600, 0)   # narrow enough to sit beside a shot down the middle
	box.add_child(_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	_back = _btn("‹ Back", false)
	_back.pressed.connect(back)
	_again = _btn("Watch again", false)
	_again.pressed.connect(watch_again)
	_skip = _btn("Skip walkthrough", false)
	_skip.pressed.connect(skip)
	_next = _btn("Next", true)
	_next.pressed.connect(advance)
	row.add_child(_back)
	row.add_child(_again)
	row.add_child(_skip)
	row.add_child(_next)
	box.add_child(row)
	add_child(_bubble)
	for c in [box, head, row, _title, _count, _text]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE   # touches on the box reach the table; Next and Skip still work
	visible = false

func _btn(t: String, main: bool) -> Button:
	var b := Button.new()
	b.text = t
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(104, 60)
	b.add_theme_font_size_override("font_size", 24)
	var s := StyleBoxFlat.new()
	s.bg_color = Color("#f2c14e") if main else Color("#ffffff22")
	s.set_corner_radius_all(18)
	s.content_margin_left = 16
	s.content_margin_right = 16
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
	_last_angle = G.angle
	_swung = 0.0
	_start_shots = G.shots
	_saw_drag = false
	_saw_open = false
	_avoid_key = "-"   # place the bubble again for this step's text
	_title.text = TITLES[id]
	_count.text = "%d / %d" % [step + 1, STEPS[id].size()]
	_text.text = sd[0]
	_next.visible = sd[2] == "next"
	_next.text = "Done" if step == STEPS[id].size() - 1 else "Next"
	_back.visible = step > 0
	_again.visible = false
	visible = true
	queue_redraw()
	if sd.size() > 3 and DEMOS.has(id) and not demoing:
		_next.visible = false   # Next once the demo has played
		_demo.call_deferred(sd[3])

# ---------------------------------------------------------------- demos: the shot played for real
## Lay out the demo, play its shots (or let COACH plan and play them), then put the player's table back exactly
## as it was. Input is blocked meanwhile (G.demo), and the demo counts nowhere: not as a shot, not as a cleared table.
func _demo(kind: String) -> void:
	var tid := id
	var at := step
	var d: Dictionary = DEMOS[tid][kind]
	await get_tree().create_timer(0.8).timeout   # read the line first
	# balls still rolling from the player's shot, a pull still held (or a demo still ending): wait, the step still
	# gets its demo and Next
	while is_instance_valid(G) and id == tid and step == at and (G.playing or G.demo or G.charging):
		await get_tree().process_frame
	if not is_instance_valid(G) or id != tid or step != at:
		return
	demoing = true
	_demo_tid = tid
	_next.visible = false
	_again.visible = false
	_back.visible = false
	demo_shots = []
	spin_shown = false
	spin_opens = 0
	_demo_area = []
	if kind == "cloth":
		await _cloth_demo(tid, at)
		return
	if kind == "character":
		await _character_demo(tid, at)
		return
	if kind == "hand":
		await _hand_demo(tid, at)
		return
	var coach_was: bool = G.ai != null and G.ai.on   # the player's COACH: off for the demo, back on after
	if coach_was:
		G.ai.set_on(false)
	var save := {"cue": G.cue.duplicate(), "objects": G.objects.duplicate(true), "match": G.match_state.duplicate(true), "shots": G.shots,
		"free": G.free_table, "undo": G.undo_state, "angle": G.angle, "top": G.top, "side": G.side}
	var act: String = G.activity_id
	G.demo = true
	G.hud.hide_miss()   # a warning about the player's own aim is not about the demo table
	var real: bool = d.has("rules")   # played under the game's rules, with the score (else a free table)
	G.free_table = not real
	G.cue = {"id": 0, "x": d.cue[0], "y": d.cue[1], "active": true}
	G.objects = d.balls.map(func(b): return {"id": int(b[0]), "x": b[1], "y": b[2], "active": true})
	if d.get("spots", false):
		var sp: Dictionary = Rules.snooker_spots()
		for k in sp:
			G.objects.append({"id": int(k), "x": sp[k].x, "y": sp[k].y, "active": true})
	_demo_area = [Vector2(G.cue.x, G.cue.y)]
	for b in G.objects:
		if not d.get("spots", false) or int(b.id) <= 15:
			_demo_area.append(Vector2(b.x, b.y))
	if real:
		G.match_state.phase = d.rules
		G.match_state.nomination = null
		G.match_state.freeBall = null
		G.match_state.clearance = null
		G.match_state.breaking = false
		G.match_state.foul = null
	G.match_state.ballInHand = false
	G.match_state.placement = null
	G.match_state.turn = "human"
	G._place_balls()
	G._sync_hud()
	if kind == "coach":
		await _coach_live(int(d.coach), act)
		if is_instance_valid(G) and G.ai.on and G.activity_id == act:
			G.ai.set_on(false)   # done: it would only plan the emptied demo table ("No pot here")
	elif d.has("coach"):
		for i in int(d.coach):
			G.hud.toast(tr("COACH is thinking…"))
			var st := {"game": G.game, "cue": G.cue.duplicate(), "objects": G.objects.duplicate(true), "free_table": not real}
			var p: Dictionary = await preload("res://core/coach.gd").new().plan(st, G.match_state.duplicate(true) if real else null, true)
			G.hud.toast("")
			if not _live(act) or not p.has("aim"):
				break
			# SPIN opens for the first shot only: the draw that brings the white back is the one being taught
			await _demo_shot(float(p.aim), float(p.power), float(p.get("top", 0.0)), float(p.get("side", 0.0)), act, i == 0)
	else:
		for sh in d.shots:
			await _demo_shot(float(sh[0]), float(sh[1]), float(sh[2]), 0.0, act, true)
	if _live(act):
		await get_tree().create_timer(1.2).timeout   # see where the white stopped
	if is_instance_valid(G) and G.ai.on and G.activity_id == act:
		G.ai.set_on(false)   # (the demo's COACH, cut short: it planned the demo table; a new rack's COACH stays)
	if is_instance_valid(G) and G.activity_id == act:   # a new rack meanwhile keeps the new rack
		G.cue = save.cue
		G.objects = save.objects
		G.match_state = save.match
		G.shots = save.shots
		G.free_table = save.free
		G.undo_state = save.undo
		G.angle = save.angle
		G.power = 0
		G.top = save.top
		G.side = save.side
		G.hud._set_spin(save.top, save.side)
		G.hud.toast("")   # the demo's "+5" or "Foul: …" is not about the player's table (phone 2026-12-19, F1)
		G._place_balls()
		G._sync_hud()
		G._schedule()
		if coach_was:
			G.ai.set_on(true)   # COACH back on the player's table (a demo shot used none of their COACH shots)
		G.demo = false
		G._sync_hud()
	elif is_instance_valid(G):
		G.demo = false
	demoing = false
	if id == tid and step == at:
		_next.visible = true
		_again.visible = true
		_back.visible = step > 0

## The real Settings panel opens and the demo taps the other table colours, then (pool) Medium and Full, then
## the player's own colour and size again, and closes it (user 2026-12-16: "show the settings panel").
var cloths_shown := []
var sizes_shown := []
var settings_opened := false
func _cloth_demo(tid: String, at: int) -> void:
	cloths_shown = []
	sizes_shown = []
	settings_opened = false
	var mine: String = App.cloth
	var my_size: String = App.board_size
	if G.modal == null:
		G._open_settings()
		var r0 = G.modal.get("root") if G.modal is Dictionary else null
		settings_opened = r0 != null   # (a panel the player had open stays theirs: the demo neither uses nor closes it)
	var root = G.modal.get("root") if settings_opened else null
	_cloth_back = [mine, my_size]
	var tap := func(n: String) -> bool:
		var btn: Button = root.find_child(n, true, false) if root != null and is_instance_valid(root) else null
		if btn == null:
			return false
		btn.button_pressed = true
		btn.pressed.emit()
		return true
	await get_tree().create_timer(1.2).timeout
	for c in ["baize", "blue", "red", "ivory"]:
		if c == mine:
			continue
		if not is_instance_valid(G) or id != tid or not tap.call("Cloth_" + c):
			break
		cloths_shown.append(c)
		await get_tree().create_timer(1.1).timeout
	if is_instance_valid(G) and G.game != "snooker":
		for sz in (["medium", "full"] if my_size == "full" else ["full", "medium"]):
			if not is_instance_valid(G) or id != tid or not tap.call("SizeMedium" if sz == "medium" else "SizeFull"):
				break
			sizes_shown.append(sz)
			await get_tree().create_timer(1.3).timeout
	# the player's own table again (saved as it was), then Settings closes
	if is_instance_valid(G):
		tap.call("Cloth_" + mine)
		if G.game != "snooker":
			tap.call("SizeMedium" if my_size == "medium" else "SizeFull")
		App.set_cloth(mine)
		App.set_board_size(my_size)
		_cloth_back = []
		await get_tree().create_timer(0.8).timeout
		if settings_opened and G.modal != null:
			G._close_modal()
		G.table.build(G.game, App.cloth)
		G._place_balls()
		G._frame()
	demoing = false
	if id == tid and step == at:
		_next.visible = true
		_again.visible = true
		_back.visible = step > 0

## Settings › Profile › Edit profile, the other characters tapped one by one, then the player's own again and
## Cancel: nothing is saved. (Saving there changes the very next face-off: tests/tour_flow.)
var chars_shown := []
var character_path := []
func _character_demo(tid: String, at: int) -> void:
	chars_shown = []
	character_path = []
	var mine: String = App.character if App.character != "" else "alex"
	var tap := func(n: String) -> bool:
		var root = G.modal.get("root") if is_instance_valid(G) and G.modal is Dictionary else null
		var btn: Button = root.find_child(n, true, false) if root != null and is_instance_valid(root) else null
		if btn == null:
			return false
		if btn.toggle_mode:
			btn.button_pressed = true
		btn.pressed.emit()
		character_path.append(n)
		return true
	var opened := false
	if G.modal == null:
		G._open_settings()
		opened = true
	await get_tree().create_timer(1.0).timeout
	if opened and id == tid and tap.call("ProfileBtn"):
		await get_tree().create_timer(1.0).timeout
		if id == tid and tap.call("EditProfile"):
			await get_tree().create_timer(1.0).timeout
			for c in preload("res://core/faceoff.gd").CHARS:
				if c == mine or chars_shown.size() >= 3:
					continue
				if id != tid or not tap.call("Char_" + c):
					break
				chars_shown.append(c)
				await get_tree().create_timer(1.0).timeout
			tap.call("Char_" + mine)
			await get_tree().create_timer(0.6).timeout
			tap.call("ProfileCancel")
			await get_tree().create_timer(0.6).timeout
	if opened and is_instance_valid(G) and G.modal != null:
		G._close_modal()
	demoing = false
	if id == tid and step == at:
		_next.visible = true
		_again.visible = true
		_back.visible = step > 0

## Ball in hand, moved for real: around the break zone (behind the line, or the D), then (pool) after a foul,
## anywhere on the table. The zone is drawn as in a match; the white goes back where it was.
var hand_points := []    # [placement, x, y] the white visited (tests)
func _hand_demo(tid: String, at: int) -> void:
	hand_points = []
	var save := {"cue": G.cue.duplicate(), "match": G.match_state.duplicate(true)}
	var act: String = G.activity_id
	var coach_was: bool = G.ai.on   # off while the white moves (it would replan at every stop), back on after
	if coach_was:
		G.ai.set_on(false)
	G.demo = true
	var W: float = Phys.W
	var H: float = Phys.H
	var legs := []
	if G.game == "snooker":
		var cx := 73.7
		var cy := H / 2
		legs.append(["D", [Vector2(cx - 22, cy - 14), Vector2(cx - 8, cy + 22), Vector2(cx - 2, cy - 6), Vector2(cx - 14, cy + 4)]])
	else:
		legs.append(["head", [Vector2(W * 0.10, H * 0.25), Vector2(W * 0.20, H * 0.78), Vector2(W * 0.23, H * 0.5)]])
		legs.append([null, [Vector2(W * 0.42, H * 0.22), Vector2(W * 0.58, H * 0.74), Vector2(W * 0.50, H * 0.40)]])
	_demo_area = [Vector2(G.cue.x, G.cue.y)]
	for leg in legs:
		_demo_area.append_array(leg[1])
	for leg in legs:
		if not _live(act):
			break   # a new rack: it keeps its own ball-in-hand state
		G.match_state.ballInHand = true
		G.match_state.placement = leg[0]
		G.match_state.turn = "human"
		G._schedule()
		await get_tree().create_timer(0.6).timeout
		for target in leg[1]:
			var from := Vector2(G.cue.x, G.cue.y)
			var t := 0.0
			while t < 1.0:
				if not _live(act):
					break
				t = minf(1.0, t + get_process_delta_time() / 0.9)
				var q := from.lerp(target, ease(t, -2.0))
				G.cue.x = q.x
				G.cue.y = q.y
				G.table.set_ball(G.cue)
				G._schedule()
				await get_tree().process_frame
			if not _live(act):
				break
			hand_points.append([leg[0], G.cue.x, G.cue.y])
			await get_tree().create_timer(0.35).timeout
		await get_tree().create_timer(0.5).timeout
	if is_instance_valid(G) and G.activity_id == act:
		G.cue = save.cue
		G.match_state = save.match
		G.table.set_ball(G.cue)
		G._sync_hud()
		G._schedule()
		if coach_was:
			G.ai.set_on(true)
		G.demo = false
		G._sync_hud()
	elif is_instance_valid(G):
		G.demo = false
	demoing = false
	if id == tid and step == at:
		_next.visible = true
		_again.visible = true
		_back.visible = step > 0

## The COACH demo is COACH itself, as the player sees it (user 2026-12-16: "click COACH, show its message and the
## SPIN panel for the draw"): the button goes on, the card thinks and then shows the shot with the 1 and 2 on the
## balls, SPIN opens with the dot where COACH wants it, the shot is played, and COACH plans the next ball the same
## way. It is free: no COACH shot or free shot of the day is used (coach_ai: G.demo).
var coach_seen := []   # per shot: [button on, card shown, plan kind] (tests)
func _coach_live(shots: int, act: String) -> void:
	coach_seen = []
	for i in shots:
		if not _live(act):
			return
		if i == 0:
			await get_tree().create_timer(0.6).timeout
			G.ai.set_on(true)   # the tap on COACH
		var t_end := Time.get_ticks_msec() + 25000
		while _live(act) and G.ai.on and (G.playing or G.ai.busy or G.ai.plan == null or G.ai.plan_for != G.ai.key()) \
				and Time.get_ticks_msec() < t_end:
			await get_tree().process_frame
		if not _live(act) or not G.ai.on or G.ai.plan == null or not G.ai.plan.has("aim"):
			return
		var p: Dictionary = G.ai.plan.duplicate(true)
		await get_tree().create_timer(2.4).timeout   # read COACH's card: where to aim, how hard, the spin, the 1 and 2
		if not _live(act):
			return
		coach_seen.append([G.hud.coach_button.button_pressed, G.hud.coach_card != null and G.hud.coach_card.visible, str(p.get("kind"))])
		# SPIN opens for the first shot only: the draw that brings the white back is the one being taught
		await _demo_shot(float(p.aim), float(p.power), float(p.get("top", 0.0)), float(p.get("side", 0.0)), act, i == 0)

## The demo goes on while its table and its walkthrough are still there (a new rack or Skip ends it at the next beat).
func _live(act: String) -> bool:
	return is_instance_valid(G) and G.activity_id == act and id == _demo_tid

func _demo_shot(angle: float, power: float, top: float, side: float, act: String, show_spin: bool) -> void:
	if not _live(act):
		return
	G.angle = angle
	G.top = top
	G.side = side
	G.hud._set_spin(top, side)
	G.power = power   # the guide shows this shot at its own power, not the idle full-power preview
	G._preview(false)
	var spun: bool = absf(top) > .05 or absf(side) > .05
	if spun and show_spin and not G.hud.spin_panel.visible:
		G.hud.spin_button.pressed.emit()   # the SPIN panel opens with the dot where the shot hits the white
		G.hud._set_spin(top, side)
		G._dock_panel(G.hud.spin_panel)
	var opened: bool = spun and show_spin and G.hud.spin_panel.visible
	spin_shown = spin_shown or opened
	spin_opens += 1 if opened else 0
	await get_tree().create_timer(2.2 if opened else 1.4).timeout   # the aim, the guide line and the spin dot, before the stroke
	if not _live(act):   # a new rack or Skip meanwhile: no demo shot
		if is_instance_valid(G):
			G.hud.spin_panel.visible = false
		return
	if G.hud.spin_panel.visible:
		G.hud.spin_panel.visible = false
		await get_tree().create_timer(0.3).timeout
	# the shot as planned: the SPIN panel was open and live, a drag on it must not change the demo shot
	G.angle = angle
	G.hud._set_spin(top, side)
	G.top = top
	G.side = side
	G.power = power
	var before: int = int(G.match_state.get("scores", {}).get("human", 0)) if G.match_state.get("scores") is Dictionary else 0
	var played := [G.top, G.side]   # what the stroke really used (tests: a drag on SPIN must not change it)
	G._execute_shot()
	while is_instance_valid(G) and G.playing:
		await get_tree().process_frame
	if is_instance_valid(G) and G.shot != null:
		var after: int = int(G.match_state.get("scores", {}).get("human", 0)) if G.match_state.get("scores") is Dictionary else 0
		var foul = G.match_state.get("foul") if not G.free_table else null
		demo_shots.append({"pots": G.shot.events.filter(func(e): return e.type == "pot").map(func(e): return int(e.ball)),
			"scratch": G.shot.events.any(func(e): return e.type == "scratch"), "top": top, "played": played, "end": [G.cue.x, G.cue.y],
			"points": after - before, "foul": foul})
		if foul != null:
			G.hud.toast(tr("Foul: %s") % tr(str(foul)))
		elif after > before:
			G.hud.toast("+%d" % (after - before))

## Leave without finishing (Practice switched game): the step stays saved for next time.
func stop() -> void:
	id = ""
	visible = false

## The demo on this step once more.
func watch_again() -> void:
	if not active() or demoing or STEPS[id][step].size() < 4:
		return
	_next.visible = false
	_again.visible = false
	_back.visible = false
	_demo(STEPS[id][step][3])

## One step back, for a second look (a demo there plays again).
func back() -> void:
	if not active() or step == 0 or demoing:
		return
	step -= 1
	if STEPS[id][step][2] == "spin_set" and step > 0:
		step -= 1   # the spin panel step needs it opened first
	_enter()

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
			# how far the player has swung the stick, not where it ends: on the break it may end back on the rack
			# (it used to need to end 6° off its start, so a break had to be aimed away from the rack)
			var turn := absf(wrapf(G.angle - _last_angle, -180.0, 180.0))
			_last_angle = G.angle
			if G.drag is String and G.drag == "aim":
				_saw_drag = true
				_swung += turn
			return _saw_drag and _swung > 6.0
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
	elif what == NOTIFICATION_EXIT_TREE and not _cloth_back.is_empty():
		# the table demo cut short (Practice left mid-demo): its taps saved a colour or size the player never chose
		App.set_cloth(_cloth_back[0])
		App.set_board_size(_cloth_back[1])
		_cloth_back = []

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
	# COACH's card and the SPIN panel up in a demo: the box keeps its title, count and buttons and steps out of
	# their way (the card is the explanation then; three panels do not fit beside a phone table)
	var compact: bool = demoing and (G.hud.spin_panel.visible or (G.hud.get("coach_card") != null and G.hud.coach_card.visible))
	if _text.visible == compact:
		_text.visible = not compact
		_avoid_key = "-"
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
		"settings":
			c = h.settings_button
		"lesson":
			if G.lessons != null and G.lessons._card != null and G.lessons._card.visible:
				c = G.lessons._card
			elif G.lessons != null and G.lessons._pill != null and G.lessons._pill.visible:
				c = G.lessons._pill   # shrunk while aiming: the gold button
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
	var right_p := App.power_side == "right"
	var left_x := 210.0 if right_p else 240.0
	var right_x := vp.x - sz.x - (240.0 if right_p else 230.0)
	var spots := [Vector2(mid_x, low_y), Vector2(mid_x, top_y), Vector2(left_x, (vp.y - sz.y) / 2.0), Vector2(right_x, (vp.y - sz.y) / 2.0)]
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
	if G.hud.spin_panel.visible:
		out.append(G.hud.spin_panel.get_global_rect().grow(16))   # the SPIN panel and the box never overlap
	if demoing and not _demo_area.is_empty():
		# the balls and the white's path in the demo: the box moves off the shot (user 2026-12-16)
		var tr_rect: Rect2 = G.hud.table_rect()
		var a := Rect2(_to_screen(_demo_area[0], tr_rect), Vector2.ZERO)
		for q in _demo_area:
			a = a.expand(_to_screen(q, tr_rect))
		out.append(a.grow(60))
	return out

func _to_screen(q: Vector2, tr_rect: Rect2) -> Vector2:
	return tr_rect.position + Vector2(q.x / Phys.W * tr_rect.size.x, q.y / Phys.H * tr_rect.size.y)

func _draw() -> void:
	if not active():
		return
	var vp := get_viewport_rect().size
	var dim := Color(0, 0, 0, .18)   # a light shade: the table stays in view and in play
	if _hole.size == Vector2.ZERO:
		draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, .08))
		return
	var h := _hole
	draw_rect(Rect2(0, 0, vp.x, h.position.y), dim)
	draw_rect(Rect2(0, h.end.y, vp.x, vp.y - h.end.y), dim)
	draw_rect(Rect2(0, h.position.y, h.position.x, h.size.y), dim)
	draw_rect(Rect2(h.end.x, h.position.y, vp.x - h.end.x, h.size.y), dim)
	draw_rect(h, Color("#f2c14e"), false, 4.0)
