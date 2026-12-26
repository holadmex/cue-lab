extends RefCounted
## COACH lessons in Practice (port of the coach build's lessons, cue-lab-coach dist/app.mjs, 9–10 Dec 2026).
## One skill at a time, on drills that set themselves up. A lesson is a set of steps (e.g. small → medium → long draw).
## COACH plans the drill with the lesson's own shapes and shows the gold marks; after each shot it says what happened:
## contact (thick/thin), spin, pace, where the white went, and the position on the next ball.
## The first run of each lesson is free; a replay takes one rewarded ad (memory: monetization, no coins).
## The drill is set up and graded with the game's own physics in time slices, so the screen never freezes.

const LT := preload("res://scenes/game/lesson_tables.gd")
const FREE_TRIES := 3
## The coach build's English demo ("no spin pots → this english misses → adjusted aim pots") needs its physics' squirt
## and strong throw. Godot's physics has no squirt and little throw, so its pre-checked tables fail here (tested
## 2026-12-12: up to 6 re-deals, ~10 s, mostly safeties). English steps are dealt fresh and COACH states the real
## aim change instead.
const THROW_DEMO := false
const GOLD := "#ffd76a"
const OKC := "#7be08f"
const BADC := "#ff9b8a"
const MUTED := "#b9c7bd"

const ORDER := ["contact", "stun", "follow", "draw", "side", "english", "pace", "bank", "position"]
const SUBS := {"contact": "GUIDE off", "stun": "stop shot", "follow": "follow", "draw": "draw", "side": "left · right",
	"english": "top/low + side · pockets", "pace": "soft · firm", "bank": "cushion", "position": "cushion · side"}

const LESSONS := {
	"contact": {"name": "Contact point", "tip": "GUIDE is off. Hit the gold dot on the ball. It is on the side away from the pocket.", "shapes": [[35, 0], [42, 0]], "guideOff": true, "phases": [
		{"name": "Full ball", "cut": [3, 12], "tip": "Almost straight, so hit the ball close to its middle."},
		{"name": "Half ball", "cut": [25, 34], "tip": "A half-ball cut: point the edge of the white at the middle of the ball."},
		{"name": "Thin cut", "cut": [40, 50], "tip": "45° and more: the contact point is near the edge. Aim fine — most misses here are too thick."}]},
	"stun": {"name": "Stop & stun", "tip": "Hit the white a little low, firm enough that it slides into the ball instead of rolling.", "phases": [
		{"name": "Stop shot", "cut": [0, 2], "d1": [18, 34], "solve": {"power": 40, "target": 0}, "tip": "Straight shot, hit a little low: the white stops dead where it hits the ball."},
		{"keep": true, "name": "Stun run-through", "cut": [0, 2], "d1": [18, 34], "solve": {"power": 40, "target": 12}, "tip": "Hit just below the middle: the white moves forward a little, then stops."},
		{"name": "The 90° rule", "cut": [22, 35], "d1": [18, 34], "shapes": [[44, -.45]], "rule90": true, "tip": "On a cut, a sliding hit sends the white off at a right angle to the ball's path."},
		{"name": "In a game", "game": true, "two": true, "shapes": [[40, -.4, 0], [46, -.3, -.5], [46, -.3, .5], [34, -.5, 0], [40, -.15, 0]], "tip": "A real table. COACH picks the hit that leaves the next ball easiest, and shows why."}]},
	"follow": {"name": "Follow", "tip": "Hit the white high and it rolls on after the ball. The higher you hit, the further it goes.", "phases": [
		{"name": "Small follow", "cut": [3, 9], "d1": [20, 30], "d2": [45, 70], "shapes": [[30, .5]], "sn": [[34, .4]], "tip": "Hit just above the middle: the white rolls on a little."},
		{"keep": true, "name": "Medium follow", "cut": [3, 9], "d1": [20, 30], "d2": [45, 70], "shapes": [[30, 1.0]], "sn": [[34, .9]], "tip": "Same power, hit higher: the white rolls further."},
		{"keep": true, "name": "Long follow", "cut": [3, 9], "d1": [20, 30], "d2": [45, 70], "shapes": [[30, 2.0]], "sn": [[34, 1.5]], "tip": "Same power, hit the top of the white: it rolls a long way."},
		{"name": "Follow on a cut", "cut": [18, 30], "shapes": [[40, .8]], "tip": "On a cut, hitting high makes the white roll further forward."},
		{"name": "In a game", "game": true, "two": true, "shapes": [[32, 1.0, 0], [32, 1.0, -.8], [32, 1.0, .8], [40, 1.5, 0], [36, 2.0, 0], [26, .5, 0], [40, 1.0, -.8], [40, 1.0, .8]], "tip": "A real table. COACH picks high, high-left or high-right to bring the white to the next ball."}]},
	"draw": {"name": "Draw", "tip": "Hit the white low and it comes back after the hit. The lower you hit, the more it comes back.", "phases": [
		{"name": "Small draw", "cut": [0, 4], "d1": [18, 30], "shapes": [[45, -.5]], "sn": [[52, -.6]], "tip": "Hit a little low: the white comes back a little."},
		{"keep": true, "name": "Medium draw", "cut": [0, 4], "d1": [18, 30], "shapes": [[45, -1]], "sn": [[52, -1]], "tip": "Same power, hit lower: the white comes back further."},
		{"keep": true, "name": "Long draw", "cut": [0, 4], "d1": [18, 30], "shapes": [[45, -2.0]], "sn": [[52, -1.6]], "tip": "Same power, hit the bottom of the white: it comes back a long way."},
		{"name": "Distance kills draw", "cut": [0, 4], "d1": [75, 95], "d2": [22, 40], "shapes": [[45, -2.0]], "sn": [[52, -1.6]], "tip": "Same low hit, but the white is far away. The spin wears off on the way, so it comes back less. Hit harder when the white is far."},
		{"name": "In a game", "game": true, "two": true, "shapes": [[45, -1, 0], [45, -1, -.6], [45, -1, .6], [38, -.5, 0], [38, -2, 0], [45, -1.9, -.6], [45, -1.9, .6], [52, -1.5, 0]], "tip": "A real table. COACH picks low, low-left or low-right to bring the white to the next ball, and shows the others."}]},
	"side": {"name": "Side spin", "tip": "Hitting the white left or right changes where it goes off a cushion. Half the ruler is plenty.", "phases": [
		{"name": "Left side", "cut": [20, 34], "shapes": [[40, 0, -1.0]], "tip": "Hit the white on the left: it bounces off the cushion more to the left."},
		{"name": "Right side", "cut": [20, 34], "shapes": [[40, 0, 1.0]], "tip": "Hit the white on the right: it bounces off the cushion more to the right."},
		{"name": "Side with draw", "cut": [20, 34], "shapes": [[52, -1.0, 1.0], [52, -1.0, -1.0]], "tip": "Hit low and to the side: the white comes back, then swings off the cushion."},
		{"name": "In a game", "game": true, "two": true, "shapes": [[40, 0, -1.0], [40, 0, 1.0], [40, 0, 0], [48, 1.0, -1.0], [48, 1.0, 1.0], [48, -1.0, -1.0], [48, -1.0, 1.0]], "tip": "A real table. Which side sends the white off the cushion to the next ball?"}]},
	"english": {"name": "Combo spin & aim", "tip": "Spin also moves the ball you hit a little off its line. Follow the gold marks: they show the corrected aim.", "phases": [
		{"name": "Top left", "series": "throw", "cut": [15, 30], "d1": [22, 40], "d2": [85, 125], "shapes": [[36, 1.0, -1.0]], "comp": 0, "tip": "Hit high and left: the white rolls on and swings left off the cushion."},
		{"name": "Top right", "series": "throw", "cut": [15, 30], "d1": [22, 40], "d2": [85, 125], "shapes": [[36, 1.0, 1.0]], "comp": 0, "tip": "Hit high and right: the white rolls on and swings right off the cushion."},
		{"name": "Low left", "series": "throw", "cut": [15, 30], "d1": [22, 40], "d2": [85, 125], "shapes": [[46, -1.0, -1.0]], "comp": 0, "tip": "Hit low and left: the white comes back, then swings left off the cushion."},
		{"name": "Low right", "series": "throw", "cut": [15, 30], "d1": [22, 40], "d2": [85, 125], "shapes": [[46, -1.0, 1.0]], "comp": 0, "tip": "Hit low and right: the white comes back, then swings right off the cushion."},
		{"name": "Pocket’s left side", "cut": [15, 30], "d1": [22, 40], "d2": [85, 125], "shapes": [[36, .4, 0]], "comp": -1, "tip": "Aim the ball at the LEFT side of the pocket. The white then goes somewhere different."},
		{"name": "Pocket’s right side", "cut": [15, 30], "d1": [22, 40], "d2": [85, 125], "shapes": [[36, .4, 0]], "comp": 1, "tip": "Same shot, aim at the RIGHT side of the pocket. A small aim change moves the white a lot."},
		{"name": "In a game", "game": true, "two": true, "shapes": [[36, 1.0, -1.0], [36, 1.0, 1.0], [46, -1.0, -1.0], [46, -1.0, 1.0], [40, 0, 0], [40, 1.0, 0], [46, -1.0, 0], [40, 2.0, 0], [46, -2.0, 0]], "tip": "A real table. COACH picks the best spin for the next ball and shows the others."}]},
	"pace": {"name": "Pace control", "tip": "Hit the white in the middle. Power alone decides how far it goes.", "phases": [
		{"name": "Soft", "cut": [15, 25], "d1": [20, 30], "d2": [40, 60], "shapes": [[22, 0]], "tip": "Soft: the white goes a short way."},
		{"keep": true, "name": "Medium", "cut": [15, 25], "d1": [20, 30], "d2": [40, 60], "shapes": [[32, 0]], "tip": "Medium: the white goes further."},
		{"keep": true, "name": "Firm", "cut": [15, 25], "d1": [20, 30], "d2": [40, 60], "shapes": [[46, 0]], "tip": "Firm: the white goes a long way, often off a cushion."}]},
	"bank": {"name": "Bank shot", "tip": "Bounce the ball off one cushion into the pocket. It comes off the cushion at about the same angle it went in.", "kind": "bank", "phases": [
		{"name": "Short bank", "bd1": [25, 40], "tip": "The white is close, so it is easy to hit the ball where you aim."},
		{"name": "Long bank", "bd1": [45, 60], "tip": "The white is further back. Same angle, but small aim mistakes grow."}]},
	"position": {"name": "Position", "tip": "Pot the ball and stop the white near the ring, ready for the next one.", "two": true, "cut": [0, 35], "phases": [
		{"name": "Stop near", "shapes": [[30, 0], [38, -.4], [30, .4]], "tip": "Little spin. Control the white mostly with power."},
		{"name": "Follow for position", "shapes": [[34, .8], [42, 1], [50, .8]], "tip": "Hit high to roll the white on to the next ball."},
		{"name": "Draw for position", "shapes": [[42, -.8], [50, -1], [58, -.8]], "tip": "Hit low to bring the white back for the next ball."},
		{"name": "Off the cushion", "rail": true, "series": "rail", "cut": [25, 42], "d1": [28, 45], "d2": [28, 55], "shapes": [[40, 0, 0]], "sn": [[50, 0, 0]], "tip": "Hit the middle of the white on a cut, and watch where it reaches the cushion."},
		{"keep": true, "name": "Cushion + left side", "rail": true, "cut": [25, 42], "d1": [28, 45], "d2": [28, 55], "shapes": [[40, 0, -.8]], "sn": [[50, 0, -.8]], "tip": "Same shot, hit on the LEFT: the white swings left off the cushion."},
		{"keep": true, "name": "Cushion + right side", "rail": true, "cut": [25, 42], "d1": [28, 45], "d2": [28, 55], "shapes": [[40, 0, .8]], "sn": [[50, 0, .8]], "tip": "Same shot, hit on the RIGHT: the white swings right off the cushion."},
		{"keep": true, "name": "Follow + left", "rail": true, "cut": [25, 42], "d1": [28, 45], "d2": [28, 55], "shapes": [[40, .8, -.8]], "sn": [[50, .8, -.8]], "tip": "Hit high and left: the white rolls into the cushion and swings left."},
		{"keep": true, "name": "Follow + right", "rail": true, "cut": [25, 42], "d1": [28, 45], "d2": [28, 55], "shapes": [[40, .8, .8]], "sn": [[50, .8, .8]], "tip": "Hit high and right: the white rolls into the cushion and swings right."},
		{"keep": true, "name": "Draw + left", "rail": true, "cut": [25, 42], "d1": [28, 45], "d2": [28, 55], "shapes": [[48, -.8, -.8]], "sn": [[58, -.8, -.8]], "tip": "Hit low and left: the white comes back into the cushion and swings left."},
		{"keep": true, "name": "Draw + right", "rail": true, "cut": [25, 42], "d1": [28, 45], "d2": [28, 55], "shapes": [[48, -.8, .8]], "sn": [[58, -.8, .8]], "tip": "Hit low and right: the white comes back into the cushion and swings right."},
		{"name": "Two-cushion position · left", "pair": true, "rail": true, "series": "pair", "cut": [20, 40], "d1": [28, 45], "d2": [60, 95], "shapes": [[36, .3, -.8]], "sn": [[46, .3, -.8]], "tip": "Pot into the corner. Hit on the LEFT so the white goes off two cushions and comes back for the middle-pocket ball."},
		{"keep": true, "name": "Two-cushion position · right", "pair": true, "rail": true, "cut": [20, 40], "d1": [28, 45], "d2": [60, 95], "shapes": [[36, .3, .8]], "sn": [[46, .3, .8]], "tip": "Same table, hit on the RIGHT. Set the spin and power COACH shows, then compare where the white stops."},
		{"keep": true, "name": "Two-cushion position · COACH picks", "pair": true, "why": true, "rail": true, "cut": [20, 40], "d1": [28, 45], "d2": [60, 95], "shapes": [[36, .3, -.8], [36, .3, .8], [36, .3, 0], [32, -.5, -.8], [32, -.5, .8], [44, .6, -.8], [44, .6, .8]], "sn": [[46, .3, -.8], [46, .3, .8], [46, .3, 0], [40, -.5, -.8], [40, -.5, .8], [54, .6, -.8], [54, .6, .8]], "tip": "Same table. COACH picks the two-cushion route that leaves the best shot at the middle pocket."}]}}

const SCENES := [
	{"name": "Pot into the top right, next ball down at the bottom", "t": [.86, .2], "p": 2, "c": [.62, .42], "n": [.62, .86]},
	{"name": "Next ball back behind the white", "t": [.84, .24], "p": 2, "c": [.62, .42], "n": [.3, .64]},
	{"name": "Next ball further up the table", "t": [.3, .3], "p": 0, "c": [.52, .52], "n": [.16, .66]},
	{"name": "Middle pocket, next ball across the table", "t": [.5, .2], "p": 1, "c": [.42, .55], "n": [.78, .76]},
	{"name": "Bottom left, next ball up at the top", "t": [.15, .8], "p": 3, "c": [.4, .6], "n": [.46, .16]},
	{"name": "Bottom right, next ball near the middle", "t": [.85, .82], "p": 5, "c": [.6, .58], "n": [.4, .42]}]

var G: Node
var now = null              # the lesson being played (app lessonNow)
var starting := false       # new_game is being called by a lesson: don't end it
var pick_game := "eight"
var busy := false
var job := 0
var guide_was_off := false
var sim: RefCounted = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null
var _slice := 0
var _table_last := -1
var _feedback_due := false

func _init(game: Node) -> void:
	G = game

func active() -> bool:
	return now != null

# ---------------------------------------------------------------- small helpers
var W: float:
	get: return Phys.W
var H: float:
	get: return Phys.H
var R: float:
	get: return Phys.R
var K: float:
	get: return Phys.W / 224.0

class _Never extends RefCounted:
	signal never   # never emitted: a step that awaits it is let go, silently, with nothing after it run

## Every lesson search waits here between shots. Once the game is closing (Leave, Home, a new match) a search
## never comes back: the steps after it read the closed table ("objects" on a previously freed game in
## _add_next, leave_anytime test 2026-12-18), and none of them matters any more.
func _yield() -> void:
	if Time.get_ticks_msec() - _slice >= 8:
		await Engine.get_main_loop().process_frame
		_slice = Time.get_ticks_msec()
		if not is_instance_valid(G) or G._leaving:
			await _Never.new().never

func _run(o: Dictionary) -> Dictionary:
	o.game = G.game
	if not o.has("record"):
		o.record = false
	if not o.has("side"):
		o.side = 0.0
	var r: Dictionary = sim.simulate(o) if sim != null else Phys.simulate(o)
	await _yield()
	return r

static func _adiff(a: float, b: float) -> float:
	var d := fmod(a - b, 360.0)
	if d > 180:
		d -= 360
	if d < -180:
		d += 360
	return d

static func _pk(i: int) -> Array:
	return Guide._pocket(i)

static func _find(balls: Array, id: int):
	for b in balls:
		if int(b.id) == id:
			return b
	return null

static func _off(b) -> bool:
	return b != null and b.get("active", true) == false

static func _hyp(x: float, y: float) -> float:
	return sqrt(x * x + y * y)

static func _rnd_u(a: float, b: float) -> float:
	return a + randf() * (b - a)

func _rnd(r: Array) -> float:
	return (float(r[0]) + randf() * (float(r[1]) - float(r[0]))) * K

## The lesson card's text is BBCode built from sentences and values, which the label's own translation cannot
## match, so each sentence is translated where the card is put together (user 2026-12-18: lessons in every language).
## The card's labels and buttons then show the text as given. English: the text itself. Values go in named slots
## ({cm}), as on the COACH card, so a language can put them where its grammar wants them.
static func T(s: String, slots := {}) -> String:
	var out := str(TranslationServer.translate(s))
	return out.format(slots) if not slots.is_empty() else out

static func spin_words(t: float, s: float) -> String:
	var v := "high" if t > .9 else ("a little high" if t > .3 else ("low" if t < -.9 else ("a little low" if t < -.3 else "middle")))
	if absf(s) < 1e-6:
		return v
	var sd := "on the right" if s > 0 else "on the left"
	return sd if v == "middle" else v + " and " + sd.trim_prefix("on the ")

func _next_cut(w, b, only, balls: Array):
	var c := Coach.new()
	c.R = R
	c.W = W
	c.H = H
	return c.next_shot_cut(w, b, balls, only)

func _ghost_ang(lay: Dictionary, ids: Dictionary) -> float:
	var b = _find(lay.objects, int(ids.target))
	var p := _pk(int(lay.pocket))
	var l := _hyp(p[0] - b.x, p[1] - b.y)
	var gx: float = b.x - (p[0] - b.x) / l * 2 * R
	var gy: float = b.y - (p[1] - b.y) / l * 2 * R
	return rad_to_deg(atan2(gy - lay.cue.y, gx - lay.cue.x))

## The white keeps the same launch line with another side: Godot's physics has no squirt, so the stick angle is unchanged.
static func _same_line(ang: float, _top: float, _from: float, _t: float) -> float:
	return ang

# ---------------------------------------------------------------- storage
static func done_list() -> Array:
	var c := ConfigFile.new()
	c.load("user://lessons.cfg")
	return c.get_value("lessons", "done", [])

static func mark_done(id: String) -> void:
	var c := ConfigFile.new()
	c.load("user://lessons.cfg")
	var d: Array = c.get_value("lessons", "done", [])
	if not (id in d):
		d.append(id)
		c.set_value("lessons", "done", d)
		c.save("user://lessons.cfg")

# ---------------------------------------------------------------- picker and start
func open_picker() -> void:
	Shop.preload_rewarded()
	if G.modal != null:
		G._close_modal()
	var pop: Dictionary = UI.popup(G._modal_host(), "COACH lessons", 1240, G._close_modal)
	G.modal = pop
	var note_txt := "Every lesson is unlocked. Each step also checks where the white stops." if (App.OFFLINE or not Shop.enabled or Shop.has("coach") or Shop.has_all_pro()) else ("Your first lesson is free. Watch 1 ad to unlock each next lesson." if done_list().is_empty() else "Watch 1 ad to start each next lesson, or get AI COACH or Pro.")
	var note := UI.label(note_txt, 24, UI.MUTED, false)
	var games := HBoxContainer.new()
	games.alignment = BoxContainer.ALIGNMENT_CENTER
	games.add_theme_constant_override("separation", 16)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	var fill_grid := func():
		for c in grid.get_children():
			grid.remove_child(c)
			c.queue_free()
		var done := done_list()
		var free_all: bool = App.OFFLINE or not Shop.enabled or Shop.has("coach") or Shop.has_all_pro()
		var needs_ad: bool = (not free_all) and (not done.is_empty())
		for key in ORDER:
			var L: Dictionary = LESSONS[key]
			var d: bool = (pick_game + ":" + key) in done
			var sub_txt := str(SUBS[key])
			if d:
				sub_txt = "done ✓ · free replay" if free_all else "done ✓ · 1 ad to replay"
			elif needs_ad:
				sub_txt = str(SUBS[key]) + " · 1 ad"
			var b := _tile(L.name, sub_txt, d)
			var k: String = key
			b.pressed.connect(func():
				start(k, note))
			grid.add_child(b)
	var grp := ButtonGroup.new()
	for gk in ["eight", "snooker"]:
		var b := UI.chip("8-ball" if gk == "eight" else "Snooker", grp, 28)
		b.button_pressed = pick_game == gk
		var g_key: String = gk
		b.pressed.connect(func():
			if pick_game == g_key:
				return
			pick_game = g_key
			fill_grid.call())
		games.add_child(b)
	pop.box.add_child(games)
	fill_grid.call()
	var wrap := CenterContainer.new()
	wrap.add_child(grid)
	pop.box.add_child(wrap)
	pop.box.add_child(note)

static func _tile(title: String, sub: String, done := false) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(360, 104)
	var sb := UI.slab(Color("#1d4a39") if done else Color("#173f31"), 26, 5, Color("#0b2219"))
	var down := UI.slab(Color("#245a46"), 26, 2, UI.GOLD)
	for k in ["normal", "hover"]:
		b.add_theme_stylebox_override(k, sb)
	b.add_theme_stylebox_override("pressed", down)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := UI.label(title, 30)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var d := UI.label(sub, 23, UI.GOLD if done else UI.MUTED, false)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(t)
	v.add_child(d)
	b.add_child(v)
	return b

func start(key: String, note_lbl: Label = null) -> void:
	var L: Dictionary = LESSONS[key]
	var sn := pick_game == "snooker"
	var id := pick_game + ":" + key
	var go := func(paid: bool):
		if G.modal != null:
			G._close_modal()
		starting = true
		G.new_game("snooker" if sn else "eight", "practice")
		starting = false
		now = {"key": key, "id": id, "L": L, "ids": {"target": 1, "spare": 2, "second": 21} if sn else {"target": 3, "spare": 13, "second": 5},
			"drill": 0, "clean": 0, "tries": 0, "lay": null, "shot": null, "paid": paid, "followUp": false}
		_phase(0)
		if L.get("guideOff", false) and G.guide_on:
			G.hud.guide_button.button_pressed = false   # emits toggled → guide off
			guide_was_off = true
		else:
			_guide_back()
		if G.tour_view != null and G.tour_view.active() and G.tour_view.id != "coach":
			G.tour_view.stop()   # a lesson is not the 8-ball / snooker walkthrough's place; its step stays saved
		var ln = now
		await _drill(false, true)
		if now != null and now == ln and G.tour_view != null and not G.tour_view.active() and G.Tour.pending("coach"):
			G.tour_view.start("coach")   # first COACH lesson, once the drill is laid out: the lesson walkthrough
	var free_all: bool = App.OFFLINE or not Shop.enabled or Shop.has("coach") or Shop.has_all_pro()
	if not Net.is_online() and not free_all:
		var off_msg := "Offline lessons need Pro or AI COACH. Connect to the internet to play."
		if note_lbl != null and is_instance_valid(note_lbl):
			note_lbl.text = off_msg
			note_lbl.add_theme_color_override("font_color", UI.GOLD)
		else:
			G.hud.toast(off_msg)
		return
	if free_all or done_list().is_empty():
		go.call(free_all)
		G.hud.toast("%s: %s through all %d steps" % [L.name, "unlocked" if free_all else "free first lesson", L.phases.size()])
	else:
		var is_replay := id in done_list()
		Shop.rewarded_ad(
			func():
				if not is_instance_valid(G) or G._leaving:
					return false   # the ad ended after the lesson was left: nothing given
				go.call(true),
			func(note: String):
				if is_instance_valid(G) and not G._leaving:
					var msg := note if note != "" else ("Watch a short ad to replay this lesson" if is_replay else "Watch a short ad to start your next lesson")
					if note_lbl != null and is_instance_valid(note_lbl):
						note_lbl.text = msg
						note_lbl.add_theme_color_override("font_color", UI.GOLD)
					else:
						G.hud.toast(msg), Callable(), "lesson")

## End the lesson (a new rack, Practice mode, leaving): COACH off, GUIDE back, panel gone.
func stop(say := "") -> void:
	if now == null:
		return
	if G.tour_view != null and G.tour_view.active() and G.tour_view.id == "coach":
		G.tour_view.stop()   # the lesson walkthrough ends with the lesson (its step stays saved)
	job += 1
	busy = false
	now = null
	_guide_back()
	if G.ai != null and G.ai.on:
		G.ai.set_on(false)
	_hide_panel()
	if say != "":
		G.match_state.message = say
		G._sync_hud()

func _guide_back() -> void:
	if guide_was_off and not G.guide_on:
		G.hud.guide_button.button_pressed = true
	guide_was_off = false

func _phase(i: int) -> void:
	var ln: Dictionary = now
	ln.phase = i
	var P: Dictionary = ln.L.duplicate()
	P.erase("phases")
	P.merge(ln.L.phases[i], true)
	if G.game == "snooker" and P.has("sn"):
		P.shapes = P.sn
	ln.P = P
	ln.phaseTries = 0
	ln.thRetry = 0
	if not P.get("keep", false):
		ln.lay = null

## Deal a drill (a new one, or the same table again), solve its shapes, then COACH plans it.
func _drill(same: bool, intro := false) -> void:
	var ln = now
	if ln == null:
		return
	job += 1
	var my := job
	busy = true
	if G.ai.on:
		G.ai.set_on(false)
	_show("[color=%s]%s[/color]" % [MUTED, T("Setting up the drill…")], [])
	_slice = Time.get_ticks_msec()
	var deals := 0
	while true:
		if not same or ln.lay == null:
			ln.drill += 1
			ln.lay = await _layout(ln.P, ln.ids)
			if my != job or now != ln:
				return
		ln.dshapes = await _solve(ln.P, ln.lay, ln.ids)
		if my != job or now != ln:
			return
		# Two balls together: a table where this side can't bring the white to the middle-pocket ball is dealt again
		if ln.P.get("pair", false) and not same and deals < 10 and ln.dshapes != null and not ln.dshapes.any(func(d): return d.size() > 3):
			deals += 1
			ln.drill -= 1
			continue
		break
	_lay(ln.lay)
	busy = false
	if intro or not ln.get("introShown", false):
		ln.introShown = true
	_intro()
	G.ai.set_on(true)

func _lay(lay: Dictionary) -> void:
	var ln: Dictionary = now
	G.cue = {"id": 0, "x": lay.cue.x, "y": lay.cue.y, "active": true}
	var objs := []
	for b in lay.objects:
		objs.append({"id": int(b.id), "x": b.x, "y": b.y, "active": true})
	if not ln.P.get("two", false) and ln.get("nextPos") != null and ln.get("nextKey") == "%d|%d" % [ln.phase, ln.drill]:
		objs.append({"id": int(ln.ids.second), "x": ln.nextPos.x, "y": ln.nextPos.y, "active": true})
	elif not ln.P.get("two", false):
		ln.nextPos = null
	G.objects = objs
	G.free_table = true
	G.editing = false
	G.hud.hide_tray()
	var m: Dictionary = G.match_state
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	m.turn = "human"
	m.winner = null
	m.foul = null
	m.message = "%s · %s (%d/%d) · drill %d" % [ln.L.name, ln.P.name, ln.phase + 1, ln.L.phases.size(), ln.drill]
	G.undo_state = null
	G.power = 0
	# point the stick at the ball to pot, so the drill starts close
	var t = _find(objs, int(ln.ids.target))
	if t != null:
		G.angle = rad_to_deg(atan2(t.y - G.cue.y, t.x - G.cue.x))
	G._place_balls()
	G._sync_hud()
	G._schedule()

func _intro() -> void:
	var ln: Dictionary = now
	var sc := ("[i]%s[/i] " % T(ln.lay.scene + ".")) if ln.lay != null and ln.lay.get("scene") else ""
	_show("[b]%s[/b]\n%s%s\n[font_size=24][color=%s]%s[/color][/font_size]" % [
		T(ln.P.name), sc, T(ln.P.tip), MUTED,
		T("Match the gold marks, then shoot. I’ll tell you what happened.")], _acts_basic())

func _acts_basic() -> Array:
	return [["New angle", "next"], ["All lessons", "pick"]]

# ---------------------------------------------------------------- layouts
func _scene(ids: Dictionary):
	for n in 60:
		var sc: Dictionary = SCENES[randi() % SCENES.size()]
		var P := func(a: Array) -> Dictionary:
			return {"x": clampf((a[0] + (randf() - .5) * .06) * W, R + 2, W - R - 2), "y": clampf((a[1] + (randf() - .5) * .06) * H, R + 2, H - R - 2)}
		var b: Dictionary = P.call(sc.t)
		var c: Dictionary = P.call(sc.c)
		var q: Dictionary = P.call(sc.n)
		if _hyp(b.x - c.x, b.y - c.y) < 6 * R or _hyp(q.x - c.x, q.y - c.y) < 6 * R or _hyp(q.x - b.x, q.y - b.y) < 6 * R:
			continue
		var objs := [{"id": ids.target, "x": b.x, "y": b.y}, {"id": ids.second, "x": q.x, "y": q.y}]
		var spare = null
		var bd := 0.0
		for xy in [[.06, .5], [.94, .5], [.5, .06], [.5, .94], [.25, .06], [.75, .94], [.25, .94], [.75, .06]]:
			var s := {"x": xy[0] * W, "y": xy[1] * H}
			var d := INF
			for o in [c, b, q]:
				d = minf(d, _hyp(o.x - s.x, o.y - s.y))
			if d > bd:
				bd = d
				spare = s
		objs.append({"id": ids.spare, "x": spare.x, "y": spare.y})
		return {"cue": c, "objects": objs, "pocket": sc.p, "scene": sc.name}
	return null

## A table checked in advance, in one of its four mirror images.
func _table(list, ids: Dictionary):
	if list == null or list.is_empty():
		return null
	var i: int = randi() % list.size()
	if list.size() > 1 and i == _table_last:
		i = (i + 1) % list.size()
	_table_last = i
	var t: Dictionary = list[i]
	var m := randi() % 4
	var mx := m & 1
	var my := m & 2
	var f := func(a: Array) -> Dictionary:
		return {"x": (1 - a[0] if mx else a[0]) * W, "y": (1 - a[1] if my else a[1]) * H}
	var pk := int(t.p)
	if mx:
		pk = [2, 1, 0, 5, 4, 3][pk]
	if my:
		pk = [3, 4, 5, 0, 1, 2][pk]
	var objs := [f.call(t.t).merged({"id": ids.target})]
	if t.has("s"):
		objs.append(f.call(t.s).merged({"id": ids.second}))
	objs.append(f.call(t.x).merged({"id": ids.spare}))
	var result := {"cue": f.call(t.c), "objects": objs, "pocket": pk}
	if t.has("solutions"):
		result.pair_shapes = t.solutions.map(func(q): return [q[0], q[1], -q[2] if bool(mx) != bool(my) else q[2], -q[3] if bool(mx) != bool(my) else q[3]])
	return result

func _inside(q: Dictionary, m: float) -> bool:
	return q.x > R + m and q.x < W - R - m and q.y > R + m and q.y < H - R - m

func _far_pockets(q: Dictionary, kk: float) -> bool:
	for i in 6:
		var p := _pk(i)
		if _hyp(p[0] - q.x, p[1] - q.y) <= kk * R:
			return false
	return true

static func _seg_d(q: Dictionary, a: Dictionary, b2: Dictionary) -> float:
	var vx: float = b2.x - a.x
	var vy: float = b2.y - a.y
	var l2 := vx * vx + vy * vy
	if l2 == 0:
		l2 = 1
	var t := clampf(((q.x - a.x) * vx + (q.y - a.y) * vy) / l2, 0, 1)
	return _hyp(a.x + vx * t - q.x, a.y + vy * t - q.y)

func _layout(L: Dictionary, ids: Dictionary) -> Dictionary:
	if L.get("game", false):
		var sc = _scene(ids)
		if sc != null:
			return sc
	var gk := "snooker" if G.game == "snooker" else "eight"
	var lib = null
	if L.get("pair", false):
		lib = LT.PAIR_TWO[gk]
	elif L.get("series") != null and now != null and (L.series != "throw" or THROW_DEMO):
		lib = LT.SERIES[gk].get("%s:%d" % [now.key, now.phase])
	var pt = _table(lib, ids)
	if pt != null:
		return pt
	var best_lay = null
	var fallback = null
	var judged := 0
	for n in 400:
		var pi: int = [0, 2, 3, 5][randi() % 4]
		var pp := _pk(pi)
		var px: float = pp[0]
		var py: float = pp[1]
		var b: Dictionary
		var cue_p: Dictionary
		if L.get("kind") == "bank":
			b = {"x": _rnd([60, 164]), "y": _rnd_u(H * .3, H * .7)}
			var far := {"x": px, "y": 2 * (H - R) - py} if py < H / 2 else {"x": px, "y": 2 * R - py}
			var ux: float = far.x - b.x
			var uy: float = far.y - b.y
			var ul := _hyp(ux, uy)
			var c := deg_to_rad(_rnd_u(-8, 8))
			var vx := (ux * cos(c) - uy * sin(c)) / ul
			var vy := (ux * sin(c) + uy * cos(c)) / ul
			var d1 := _rnd(L.get("bd1", [25, 55]))
			cue_p = {"x": b.x - vx * (2 * R + d1), "y": b.y - vy * (2 * R + d1)}
		else:
			var ix := W / 2 - px
			var iy := H / 2 - py
			var il := _hyp(ix, iy)
			var rot := _rnd_u(-.5, .5)
			var d2 := _rnd(L.get("d2", [22, 70]))
			var dx := (ix * cos(rot) - iy * sin(rot)) / il
			var dy := (ix * sin(rot) + iy * cos(rot)) / il
			b = {"x": px + dx * d2, "y": py + dy * d2}
			var ux := -dx
			var uy := -dy
			var cr: Array = L.get("cut", [0, 30])
			var c := deg_to_rad(_rnd_u(cr[0], cr[1]) * (-1 if randf() < .5 else 1))
			var vx := ux * cos(c) - uy * sin(c)
			var vy := ux * sin(c) + uy * cos(c)
			var g := {"x": b.x - ux * 2 * R, "y": b.y - uy * 2 * R}
			var d1 := _rnd(L.get("d1", [28, 75]))
			cue_p = {"x": g.x - vx * d1, "y": g.y - vy * d1}
			if L.get("rail", false):
				var dot := vx * ux + vy * uy
				var tx := vx - dot * ux
				var ty := vy - dot * uy
				var tl := _hyp(tx, ty)
				if tl == 0:
					tl = 1
				tx /= tl
				ty /= tl
				if absf(ty) < .35:
					continue
				var dr: float = (g.y - R) / -ty if ty < 0 else (H - R - g.y) / ty
				var hx: float = g.x + tx * dr
				if dr < 14 * K or dr > 75 * K or hx < R + 12 * K or hx > W - R - 12 * K:
					continue
		if not _inside(b, 3) or not _inside(cue_p, 3) or not _far_pockets(b, 4) or not _far_pockets(cue_p, 6):
			continue
		var objs := [{"id": ids.target, "x": b.x, "y": b.y}]
		if L.get("pair", false):
			# the next ball almost touching this one, clear of its path to the pocket and of the white's path
			var q = null
			for t in 60:
				var a := randf() * TAU
				var dd := 2 * R + _rnd_u(.3, 1.5) * R
				var cq := {"x": b.x + cos(a) * dd, "y": b.y + sin(a) * dd}
				if not _inside(cq, 2) or not _far_pockets(cq, 4):
					continue
				if _seg_d(cq, b, {"x": px, "y": py}) < 2.4 * R or _seg_d(cq, cue_p, b) < 2.4 * R:
					continue
				var mp := _pk(1 if cq.y < H / 2 else 4)
				var md := _hyp(mp[0] - cq.x, mp[1] - cq.y)
				if md < 22 * K or md > 70 * K or _seg_d(b, cq, {"x": mp[0], "y": mp[1]}) < 2.3 * R or absf(mp[1] - cq.y) < md * .55:
					continue
				q = cq
				break
			if q == null:
				continue
			objs.append({"id": ids.second, "x": q.x, "y": q.y})
		elif L.get("two", false):
			var q := {"x": _rnd_u(30 * K, W - 30 * K), "y": _rnd_u(20 * K, H - 20 * K)}
			if not _far_pockets(q, 5) or _hyp(q.x - b.x, q.y - b.y) < 12 * R or _hyp(q.x - cue_p.x, q.y - cue_p.y) < 10 * R:
				continue
			objs.append({"id": ids.second, "x": q.x, "y": q.y})
		# A spare ball, far from the shot, so the table is never cleared.
		var spare = null
		var bd := 0.0
		for xy in [[20 * K, H / 2], [W - 20 * K, H / 2], [W / 2, 18 * K], [W / 2, H - 18 * K], [60 * K, 18 * K], [W - 60 * K, H - 18 * K], [60 * K, H - 18 * K], [W - 60 * K, 18 * K]]:
			var d := _hyp(cue_p.x - xy[0], cue_p.y - xy[1])
			for o in objs:
				d = minf(d, _hyp(o.x - xy[0], o.y - xy[1]))
			if d > bd:
				bd = d
				spare = {"x": xy[0], "y": xy[1]}
		objs.append({"id": ids.spare, "x": spare.x, "y": spare.y})
		var lay := {"cue": cue_p, "objects": objs, "pocket": pi}
		# Demo tables are checked with the real physics before they are dealt.
		if L.get("series") != null and (L.series != "throw" or THROW_DEMO):
			judged += 1
			var cap := 12 if L.get("pair", false) else 30
			var sc: float = await _series_score(L, lay, ids)
			if sc < 0:
				if fallback == null:
					fallback = lay
				if judged >= cap:
					break
				continue
			if best_lay == null or sc > best_lay.sc:
				best_lay = {"sc": sc, "lay": lay}
			if judged >= cap or best_lay.sc >= 2:
				break
			continue
		return lay
	if best_lay != null:
		return best_lay.lay
	if fallback != null:
		return fallback
	return {"cue": {"x": 60 * K, "y": H / 2}, "objects": [{"id": ids.target, "x": 150 * K, "y": H * .36}, {"id": ids.spare, "x": 20 * K, "y": H / 2}], "pocket": 2}

func _pots_ok(r, ids: Dictionary) -> bool:
	if r == null:
		return false
	var t = _find(r.end, int(ids.target))
	return t != null and _off(t) and not _off(r.end[0])

## Score a demo table (higher is better, < 0 = it does not show the lesson).
func _series_score(L: Dictionary, lay: Dictionary, ids: Dictionary) -> float:
	var sn: bool = G.game == "snooker"
	var ang := _ghost_ang(lay, ids)
	var run := func(o: Dictionary):
		return await _run({"cue": lay.cue, "objects": lay.objects, "angle": o.get("angle", ang), "power": o.power, "top": o.top, "side": o.get("side", 0.0)})
	if L.series == "rail":
		var worst := 99.0
		for tb in ([[0, 50], [.8, 50], [-.8, 58]] if sn else [[0, 40], [.8, 40], [-.8, 48]]):
			var t: float = tb[0]
			var got := -1.0
			for q in [tb[1], tb[1] + 8]:
				var o := {"angle": ang, "power": q, "top": t, "side": 0.0}
				var pl = await _rail(lay, o)
				if pl == null or not _pots_ok(await run.call(o), ids):
					continue
				if not _pots_ok(await run.call(o.merged({"side": -.8}, true)), ids) or not _pots_ok(await run.call(o.merged({"side": .8}, true)), ids):
					continue
				var l1 = await _rail(lay, o.merged({"side": -.8}, true))
				var r1 = await _rail(lay, o.merged({"side": .8}, true))
				if l1 == null or r1 == null:
					continue
				var tl := _turn(pl, l1, ang)
				var tr := _turn(pl, r1, ang)
				if tl >= 6 and tr <= -6:
					got = minf(tl, -tr)
					break
			if got < 0:
				return -1
			worst = minf(worst, got)
		return 1 + minf(1, worst / 12)
	if L.series == "throw":
		var sh: Array = L.shapes[0]
		var pw: float = sh[0]
		var t: float = sh[1]
		var sd: float = sh[2] if sh.size() > 2 else 0.0
		var pt := func(a: float) -> bool:
			return _pots_ok(await run.call({"power": pw, "top": t, "side": sd, "angle": a}), ids)
		var p0 := func(a: float) -> bool:
			return _pots_ok(await run.call({"power": pw, "top": 0.0, "side": 0.0, "angle": a}), ids)
		var lo = null
		var hi = null
		var d := 0.0
		while d <= 4 and lo == null:
			for a in [ang + d, ang - d]:
				if await p0.call(a):
					lo = a
					hi = a
					break
			d += .1
		if lo == null:
			return -1
		while hi - lo < 6 and await p0.call(hi + .05):
			hi += .05
		while hi - lo < 6 and await p0.call(lo - .05):
			lo -= .05
		var a0: float = (lo + hi) / 2
		if not await p0.call(a0) or await pt.call(a0):
			return -1
		d = .1
		while d <= 2:
			for sg in [1, -1]:
				var a: float = a0 + sg * d
				if await pt.call(a) and await pt.call(a - .06) and await pt.call(a + .06):
					return 1 + minf(1, d)
			d += .1
		return -1
	if L.series == "pair":
		var good := 0
		for sd in [-.8, .8]:
			if await _pair_best(lay, ids, [46 if sn else 36, .3, sd], ang) != null:
				good += 1
		return 2.0 if good == 2 else -1.0
	return 0.0

## The aim that pots with THIS spin and pace (side throws the ball off the ghost-ball line).
func _aim_win(lay: Dictionary, ids: Dictionary, o: Dictionary, ang: float):
	var pots := func(a: float) -> bool:
		var r := await _run({"cue": lay.cue, "objects": lay.objects, "angle": a, "power": o.power, "top": o.top, "side": o.get("side", 0.0)})
		var t = _find(r.end, int(ids.target))
		return t != null and _off(t) and not _off(r.end[0]) and (lay.get("pocket") == null or t.get("pocket") == null or int(t.pocket) == int(lay.pocket))
	if absf(o.get("side", 0.0)) < 1e-6 and await pots.call(ang):
		return ang
	var hit = null
	for k in 15:
		if hit != null:
			break
		for a in ([ang + k * .12, ang - k * .12] if k else [ang]):
			if await pots.call(a):
				hit = a
				break
	if hit == null:
		return null
	var lo: float = hit
	var hi: float = hit
	while hi - hit < 2 and await pots.call(hi + .12):
		hi += .12
	while hit - lo < 2 and await pots.call(lo - .12):
		lo -= .12
	return (lo + hi) / 2

## Two balls together: the pace (around the lesson's own) at which this spin leaves the easiest shot on the second
## ball into the MIDDLE pocket, judged with the real physics. null if no pace gives a cut of 30° or less.
func _pair_best(lay: Dictionary, ids: Dictionary, sh: Array, ang: float):
	var nb = _find(lay.objects, int(ids.second))
	if nb == null:
		return null
	var pw: float = sh[0]
	var t: float = sh[1]
	var sd: float = sh[2] if sh.size() > 2 else 0.0
	var mid := [1 if nb.y < H / 2 else 4]
	var a = await _aim_win(lay, ids, {"power": pw, "top": t, "side": sd}, ang)
	if a == null:
		return null
	var best = null
	var q := maxf(24, pw - 8)
	while q <= minf(70, pw + 16):
		var r := await _run({"cue": lay.cue, "objects": lay.objects, "angle": a, "power": q, "top": t, "side": sd})
		var w: Dictionary = r.end[0]
		var n2 = _find(r.end, int(ids.second))
		var tb = _find(r.end, int(ids.target))
		q += 4
		if tb == null or not _off(tb) or (lay.get("pocket") != null and tb.get("pocket") != null and int(tb.pocket) != int(lay.pocket)) or _off(w) or n2 == null or _off(n2):
			continue
		var c = _next_cut(w, n2, mid, r.end)
		var d := _hyp(w.x - n2.x, w.y - n2.y)
		if c == null or c.c > 30 or d > 75 * K or d < 6 * R:
			continue
		var sc: float = c.c + maxf(0, d / K - 35) * .4 + absf(q - 4 - pw) * .15
		if best == null or sc < best.sc:
			best = {"sc": sc, "q": q - 4, "cut": c.c, "d": d, "a": a}
	return best

func _rail_solve(P: Dictionary, lay: Dictionary, ids: Dictionary) -> Array:
	var ang := _ghost_ang(lay, ids)
	var out := []
	if P.get("pair", false):
		if lay.has("pair_shapes"):
			var sides: Array = P.shapes.map(func(sh): return signf(sh[2] if sh.size() > 2 else 0.0))
			for sh in lay.pair_shapes:
				if not (signf(sh[2]) in sides): continue
				var r := await _run(lay.merged({"angle": ang + sh[3], "power": sh[0], "top": sh[1], "side": sh[2]}, true))
				var next_ball = _find(r.end, int(ids.second))
				var original = _find(lay.objects, int(ids.second))
				var next_cut = _next_cut(r.end[0], next_ball, [1 if original.y < H / 2 else 4], r.end)
				if _pots_ok(r, ids) and cue_rail_count(r) == 2 and next_cut != null and next_cut.c <= 30 and _hyp(next_ball.x - original.x, next_ball.y - original.y) < .1:
					out.append([sh[0], sh[1], sh[2], ang + sh[3]])
			return out
		for sh in P.shapes:
			var b2 = await _pair_best(lay, ids, sh, ang)
			out.append([b2.q, sh[1], sh[2] if sh.size() > 2 else 0.0, b2.a] if b2 != null else sh)
		return out
	for sh in P.shapes:
		var pw: float = sh[0]
		var t: float = sh[1]
		var sd: float = sh[2] if sh.size() > 2 else 0.0
		var reach = null
		var found = null
		var q := pw
		while q <= minf(72, pw + 24):
			var a := _same_line(ang, t, 0, sd) if sd != 0 else ang
			var o := {"angle": a, "power": q, "top": t, "side": sd}
			var r = await _rail(lay, o)
			q += 4
			if r == null:
				continue
			var rr := await _run({"cue": lay.cue, "objects": lay.objects, "angle": a, "power": o.power, "top": t, "side": sd})
			var tb = _find(rr.end, int(ids.target))
			if not (tb != null and _off(tb) and not _off(rr.end[0]) and (tb.get("pocket") == null or int(tb.pocket) == int(lay.pocket))):
				continue
			if reach == null:
				reach = o.power
			if sd == 0:
				found = [o.power, t, sd, a]
				break
			var pl = await _rail(lay, o.merged({"side": 0.0}, true))
			if pl != null:
				var tv := _turn(pl, r, ang)
				if absf(tv) >= 6 and signf(tv) == (1.0 if sd < 0 else -1.0):
					found = [o.power, t, sd, a]
					break
		out.append(found if found != null else [reach if reach != null else pw, t, sd])
	return out

## Off the cushion: which cushion the white meets first after contact, and its heading once it has left it.
func _rail(st: Dictionary, o: Dictionary):
	var res := await _run({"cue": st.cue, "objects": st.objects, "angle": o.angle, "power": o.power, "top": o.top, "side": o.get("side", 0.0), "record": true})
	var c = Coach._first_cue(res.events)
	if c == null:
		return null
	var rl = null
	for e in res.events:
		if e.type == "rail" and int(e.ball) == 0 and not e.get("jaw", false) and e.t > c.t:
			rl = e
			break
	if rl == null:
		return null
	var fr: Array = res.frames.filter(func(f): return f.t >= rl.t)
	if fr.is_empty():
		return null
	var p0: Dictionary = fr[0].balls[0]
	var q: Dictionary = fr[-1].balls[0]
	for f in fr:
		var b: Dictionary = f.balls[0]
		if b.get("active", true) != false and _hyp(b.x - p0.x, b.y - p0.y) >= 8 * K:
			q = b
			break
	if _hyp(q.x - p0.x, q.y - p0.y) < 2:
		return null
	var bx: float = rl.get("bx", p0.x)
	var by: float = rl.get("by", p0.y)
	var side := "top" if by < H * .25 else ("bottom" if by > H * .75 else ("left" if bx < W / 2 else "right"))
	return {"side": side, "dir": rad_to_deg(atan2(q.y - p0.y, q.x - p0.x))}

## Signed turn (degrees) from the plain rebound to this one, as the player behind the white sees it: + = to the left.
static func _turn(plain: Dictionary, got: Dictionary, shot_ang: float) -> float:
	var d: float = got.dir - plain.dir
	while d > 180:
		d -= 360
	while d < -180:
		d += 360
	var u := deg_to_rad(shot_ang)
	var lx := sin(u)
	var ly := -cos(u)
	var g := deg_to_rad(got.dir)
	var q := deg_to_rad(plain.dir)
	var side := (cos(g) - cos(q)) * lx + (sin(g) - sin(q)) * ly
	return absf(d) * (1.0 if side >= 0 else -1.0)

## Angle between the white's and the object ball's paths just after contact (the 90° rule).
func _angle(st: Dictionary, o: Dictionary):
	var res := await _run({"cue": st.cue, "objects": st.objects, "angle": o.angle, "power": o.power, "top": o.top, "side": o.get("side", 0.0), "record": true})
	var c = Coach._first_cue(res.events)
	if c == null:
		return null
	var j := Coach._other(c)
	var f0 = null
	for f in res.frames:
		if f.t >= c.t:
			f0 = f
			break
	if f0 == null:
		return null
	var nx = null
	for e in res.events:
		if e.t > c.t + 1e-6 and (int(e.get("ball", -1)) == 0 or (e.has("balls") and 0 in e.balls.map(func(v): return int(v)))):
			nx = e
			break
	var fr: Array = res.frames.filter(func(f): return f.t >= c.t and (nx == null or f.t <= nx.t))
	var f1 = fr[-1] if fr.size() else res.frames[-1]
	for f in fr:
		if _hyp(f.balls[0].x - fr[0].balls[0].x, f.balls[0].y - fr[0].balls[0].y) >= 40 * K:
			f1 = f
			break
	var bi := -1
	for i in f0.balls.size():
		if int(f0.balls[i].id) == j:
			bi = i
	if bi < 0:
		return null
	var wx: float = f1.balls[0].x - f0.balls[0].x
	var wy: float = f1.balls[0].y - f0.balls[0].y
	var ox: float = f1.balls[bi].x - f0.balls[bi].x
	var oy: float = f1.balls[bi].y - f0.balls[bi].y
	var l := _hyp(wx, wy) * _hyp(ox, oy)
	if l < 1e-6:
		return null
	return rad_to_deg(acos(clampf((wx * ox + wy * oy) / l, -1, 1)))

## The white after contact: real path length (cushions included) and its first direction: back (−), forward (+) or stopped (0).
func _white(st: Dictionary, o: Dictionary):
	var res := await _run({"cue": st.cue, "objects": st.objects, "angle": o.angle, "power": o.power, "top": o.top, "side": o.get("side", 0.0), "record": true})
	return _white_after(res, o.angle)

func _white_after(res: Dictionary, ang: float):
	var c = Coach._first_cue(res.events)
	if c == null:
		return null
	var fr: Array = res.frames.filter(func(f): return f.t >= c.t)
	if fr.is_empty():
		return null
	var len := 0.0
	for i in range(1, fr.size()):
		var a: Dictionary = fr[i - 1].balls[0]
		var b: Dictionary = fr[i].balls[0]
		if b.get("active", true) == false:
			break
		len += _hyp(b.x - a.x, b.y - a.y)
	if _off(res.end[0]):
		return {"inn": true, "v": 0.0}
	var u := deg_to_rad(ang)
	var p0: Dictionary = fr[0].balls[0]
	var far := minf(10 * K, len * .5)
	var q: Dictionary = fr[-1].balls[0]
	for f in fr:
		var b: Dictionary = f.balls[0]
		if _hyp(b.x - p0.x, b.y - p0.y) >= far and b.get("active", true) != false:
			q = b
			break
	var d: float = (q.x - p0.x) * cos(u) + (q.y - p0.y) * sin(u)
	var pp := absf(-(q.x - p0.x) * sin(u) + (q.y - p0.y) * cos(u))
	var cm := len / K
	var across := cm >= 15 and pp > absf(d) * 1.2
	var v: float = 0.0 if cm < 4 else (cm if across else (-cm if d < 0 else cm))
	return {"inn": false, "v": v, "across": across}

## Where the white went, in the app's language ("White came back 12 cm"); lead "White " starts the sentence with it.
static func _travel(w, lead := "") -> String:
	if w == null:
		return ""
	if w.inn:
		return T(lead + "went in the pocket")
	var cm := {"cm": roundi(absf(w.v))}
	if w.get("across", false):
		return T(lead + "travelled {cm} cm", cm)
	if w.v < 0:
		return T(lead + "came back {cm} cm", cm)
	if w.v > 0:
		return T(lead + "ran on {cm} cm", cm)
	return T(lead + "stopped dead")

const OFF_CUSHION := {"top": "Off the top cushion", "bottom": "Off the bottom cushion", "left": "Off the left cushion", "right": "Off the right cushion"}

static func travel_words(w) -> String:
	if w == null:
		return ""
	if w.inn:
		return "went in the pocket"
	if w.get("across", false):
		return "travelled %d cm" % roundi(w.v)
	if w.v < 0:
		return "came back %d cm" % roundi(-w.v)
	if w.v > 0:
		return "ran on %d cm" % roundi(w.v)
	return "stopped dead"

## Stop shot / stun run-through: the tip height that gives the target on this exact drill; cushion steps: their pace.
func _solve(P: Dictionary, lay: Dictionary, ids: Dictionary):
	if P.get("rail", false) and lay.get("pocket") != null:
		return await _rail_solve(P, lay, ids)
	if P.get("solve") == null or lay.get("pocket") == null:
		return null
	var ang := _ghost_ang(lay, ids)
	var best := INF
	var tips := []
	var t := .3
	while t >= -1.2:
		var w = await _white(lay, {"angle": ang, "power": P.solve.power, "top": t})
		if w != null and not w.inn:
			var e := absf(w.v - float(P.solve.target))
			if e < best - 1e-9:
				best = e
				tips = []
			if absf(e - best) < 1e-9:
				tips.append(snappedf(t, .01))
		t -= .025
	# the middle of an equally good stopping range, not its fragile roll-through edge
	return [[P.solve.power, tips[tips.size() / 2]]] if tips.size() else null

## What COACH is told about the lesson (app coachRequest lesson field).
func coach_state():
	if now == null:
		return null
	var ln: Dictionary = now
	if ln.followUp:
		return {"target": ln.ids.target}
	var pockets = null
	if ln.P.get("pair", false):
		var nb = _find(G.objects, int(ln.ids.second))
		if nb != null:
			pockets = [1 if nb.y < H / 2 else 4]
	var throw: bool = (ln.P.get("series") == "throw" and THROW_DEMO) or ln.P.get("pair", false)
	return {"kind": ln.P.get("kind"), "target": ln.ids.target, "second": ln.ids.second if (ln.P.get("two", false) or ln.P.get("pair", false)) else null,
		"pockets": pockets, "pocket": ln.lay.pocket if throw and ln.lay != null else null,
		"shapes": ln.dshapes if ln.get("dshapes") != null else ln.P.get("shapes")}

# ---------------------------------------------------------------- after COACH has a plan (app coachShow hooks)
## Returns true when the drill is being dealt again (the plan is then not shown).
func on_plan() -> bool:
	var ln = now
	if ln == null or busy:
		return false
	_slice = Time.get_ticks_msec()
	if await _redeal():
		return true
	await _pair_pin()
	if await _compensate():
		return true
	if await _tight_redeal():
		return true
	await _add_next()
	return now != ln

func _plan():
	return G.ai.plan

func _set_plan(p: Dictionary) -> void:
	G.ai.plan = p
	G.ai._cache = {"k": ""}

func _current() -> Dictionary:
	return {"cue": G.cue.duplicate(), "objects": G.objects.duplicate(true)}

## A drill COACH can't teach as intended (no bank found, only a safety) is quietly dealt again.
func _redeal() -> bool:
	var ln: Dictionary = now
	var p = _plan()
	if ln.followUp or p == null:
		return false
	var bad: bool = p.kind != "pot" or (ln.L.get("kind") == "bank" and p.get("mode") != "bank") or ((ln.P.get("series") == "throw" or ln.P.get("pair", false)) and p.get("mode") != "direct")
	if not bad and ln.P.get("rail", false) and not ln.P.get("keep", false):
		bad = await _rail(_current(), {"angle": p.aim, "power": p.power, "top": p.top, "side": p.get("side", 0.0)}) == null
	if not bad:
		ln.retry = 0
		return false
	if ln.get("retry", 0) >= 8:
		return false
	ln.retry = ln.get("retry", 0) + 1
	ln.drill -= 1
	_drill.call_deferred(false)
	return true

## Two balls together / cushion steps: COACH plays the exact aim the table was checked with.
func _pair_pin() -> void:
	var ln: Dictionary = now
	var p = _plan()
	if ln.followUp or not (ln.P.get("pair", false) or ln.P.get("rail", false)) or p == null or p.kind != "pot" or ln.get("dshapes") == null:
		return
	var m = null
	for d in ln.dshapes:
		if d.size() > 3 and absf(d[0] - p.power) < .5 and absf(d[1] - p.top) < .05 and absf(d[2] - p.get("side", 0.0)) < .05:
			m = d
			break
	if m == null:
		return
	var r := await _run({"cue": G.cue.duplicate(), "objects": G.objects.duplicate(true), "angle": m[3], "power": p.power, "top": p.top, "side": p.get("side", 0.0)})
	var t = _find(r.end, int(p.pot))
	if t == null or not _off(t) or _off(r.end[0]) or (p.get("pocket") != null and t.get("pocket") != null and int(t.pocket) != int(p.pocket)):
		return
	# the frame was measured at the old aim: the pull keeps the plain +-3 (first review R60-5)
	_set_plan(p.merged({"aim": m[3], "finish": {"x": r.end[0].x, "y": r.end[0].y}, "pw_band": null}, true))

## "In a game" steps: each choice with its own aim, and what it leaves on the next ball.
func _why() -> void:
	var ln: Dictionary = now
	var p = _plan()
	if ln.followUp or not (ln.P.get("game", false) or ln.P.get("why", false)) or p == null or p.kind != "pot":
		return
	var st := _current()
	if _find(G.objects, int(ln.ids.second)) == null:
		return
	var pots_at := func(a: float, o: Dictionary) -> bool:
		var e: Array = (await _run({"cue": st.cue, "objects": st.objects, "angle": a, "power": o.power, "top": o.top, "side": o.side})).end
		var x = _find(e, int(p.pot))
		return x != null and _off(x) and not _off(e[0])
	var rows := []
	var shapes: Array = ln.dshapes if ln.get("dshapes") != null else ln.P.shapes
	for sh in shapes:
		var pw: float = sh[0]
		var t: float = sh[1]
		var sd: float = sh[2] if sh.size() > 2 else 0.0
		var o := {"power": pw, "top": t, "side": sd}
		var aim: float = p.aim
		if not await pots_at.call(aim, o):
			var ok := []
			for k in range(-25, 26):
				var a: float = p.aim + k * .12
				if await pots_at.call(a, o):
					ok.append(a)
			if ok.size():
				aim = (ok[0] + ok[-1]) / 2
		var r := await _run({"cue": st.cue, "objects": st.objects, "angle": aim, "power": pw, "top": t, "side": sd})
		var w: Dictionary = r.end[0]
		var tb = _find(r.end, int(p.pot))
		var txt := ""
		var cut := 999.0
		if tb == null or not _off(tb):
			txt = T("misses the pot")
		elif _off(w):
			txt = T("white goes in")
		else:
			var nbb = _find(r.end, int(ln.ids.second))
			var c = _next_cut(w, nbb, [1 if nbb.y < H / 2 else 4] if ln.P.get("pair", false) else null, r.end) if nbb != null else null
			if c != null:
				cut = c.c
				txt = T("next ball: {cut}° cut, {cm} cm away", {"cut": roundi(c.c), "cm": roundi(_hyp(w.x - nbb.x, w.y - nbb.y) / K)})
			else:
				txt = T("no pot on the next ball")
		var mine: bool = absf(pw - p.power) < .5 and absf(t - p.top) < .05 and absf(sd - p.get("side", 0.0)) < .05
		# Arabic reads right to left: the arrow points on to the result (second review R32B-1)
		var h := "%s · %s %s %s" % [T(spin_words(t, sd)), T("{pct}%", {"pct": roundi(pw)}), "←" if App.I18n.rtl() else "→", txt]
		rows.append({"mine": mine, "cut": cut, "h": ("[b][color=%s]✓ %s[/color][/b]" % [OKC, h]) if mine else h})
	rows.sort_custom(func(a, b): return a.mine and not b.mine if a.mine != b.mine else a.cut < b.cut)
	_note("[b]%s[/b] %s\n%s" % [T("Why {spin}?", {"spin": T(spin_words(p.top, p.get("side", 0.0)))}), T("Each choice, aimed so it pots:"), "\n".join(rows.slice(0, 5).map(func(x): return "[font_size=21]" + x.h + "[/font_size]"))])

func _obj_dir(st: Dictionary, id: int, o: Dictionary):
	var res := await _run({"cue": st.cue, "objects": st.objects, "angle": o.angle, "power": o.power, "top": o.top, "side": o.side, "record": true})
	var c = null
	for e in res.events:
		if e.type == "contact" and 0 in e.balls.map(func(v): return int(v)) and id in e.balls.map(func(v): return int(v)):
			c = e
			break
	if c == null:
		return null
	var f0 = null
	var f1 = null
	for f in res.frames:
		if f0 == null and f.t >= c.t:
			f0 = f
		if f.t >= c.t + .1:
			f1 = f
			break
	if f0 == null or f1 == null:
		return null
	var i := -1
	for k in f0.balls.size():
		if int(f0.balls[k].id) == id:
			i = k
	var dx: float = f1.balls[i].x - f0.balls[i].x
	var dy: float = f1.balls[i].y - f0.balls[i].y
	return null if _hyp(dx, dy) < .3 else rad_to_deg(atan2(dy, dx))

func _aim_for(st: Dictionary, id: int, want: float, base: float, o: Dictionary):
	var best = null
	var a := base - 2   # Godot's throw is small (≤ ~0.5°): ±2° is plenty and halves the work on a phone
	while a <= base + 2:
		var d = await _obj_dir(st, id, o.merged({"angle": a}, true))
		if d != null:
			var e := absf(_adiff(d, want))
			if best == null or e < best.e:
				best = {"a": a, "e": e}
		a += .2
	if best == null:
		return null
	var c0: float = best.a
	a = c0 - .2
	while a <= c0 + .2:
		var d = await _obj_dir(st, id, o.merged({"angle": a}, true))
		if d != null:
			var e := absf(_adiff(d, want))
			if e < best.e:
				best = {"a": a, "e": e}
		a += .02
	return best.a if best.e < 1 else null

## English & aim: the aim that sends the ball to the chosen side of the pocket with this spin, and how far that is
## from the plain contact point. Returns true when the drill is being dealt again.
func _compensate() -> bool:
	await _why()
	var ln: Dictionary = now
	var p = _plan()
	if ln.followUp or ln.P.get("comp") == null or p == null or p.kind != "pot" or p.get("mode") != "direct":
		return false
	var b = _find(G._active(), int(p.id))
	if b == null:
		return false
	var st := _current()
	var pp := _pk(int(p.pocket))
	var l := _hyp(pp[0] - b.x, pp[1] - b.y)
	var dx: float = (pp[0] - b.x) / l
	var dy: float = (pp[1] - b.y) / l
	var comp: float = ln.P.comp
	var off := comp * .45 * R
	var tx: float = pp[0] + dy * off
	var ty: float = pp[1] - dx * off
	var want_c := rad_to_deg(atan2(pp[1] - b.y, pp[0] - b.x))
	var want := rad_to_deg(atan2(ty - b.y, tx - b.x))
	var o := {"power": p.power, "top": p.top, "side": p.get("side", 0.0)}
	var pots := func(a: float) -> bool:
		var r := await _run({"cue": st.cue, "objects": st.objects, "angle": a, "power": o.power, "top": o.top, "side": o.side})
		var t = _find(r.end, int(p.pot))
		return t != null and _off(t) and (t.get("pocket") == null or int(t.pocket) == int(p.pocket)) and not _off(r.end[0])
	var aim_s = await _aim_for(st, int(p.id), want, p.aim, o)
	var aim0r = await _aim_for(st, int(p.id), want_c, p.aim, o if comp != 0 else o.merged({"top": 0.0, "side": 0.0}, true))
	if aim_s != null and not (await pots.call(aim_s) and await pots.call(aim_s - .05) and await pots.call(aim_s + .05)):
		aim_s = null
	var aim0 = aim0r
	var throw: bool = ln.P.get("series") == "throw" and THROW_DEMO
	if throw:
		# both aims are the centres of their real pot windows (no spin / this english), as the tables were checked
		var win := func(from, oo: Dictionary):
			if from == null:
				return null
			var ok := func(a: float) -> bool:
				var r := await _run({"cue": st.cue, "objects": st.objects, "angle": a, "power": oo.power, "top": oo.top, "side": oo.side})
				var t = _find(r.end, int(p.pot))
				return t != null and _off(t) and t.get("pocket") != null and int(t.pocket) == int(p.pocket) and not _off(r.end[0])
			var hit = null
			for k in 26:
				if hit != null:
					break
				for a in ([from + k * .1, from - k * .1] if k else [from]):
					if await ok.call(a):
						hit = a
						break
			if hit == null:
				return null
			var lo: float = hit
			var hi: float = hit
			while hi - hit < 3 and await ok.call(hi + .05):
				hi += .05
			while hit - lo < 3 and await ok.call(lo - .05):
				lo -= .05
			return (lo + hi) / 2
		aim0 = await win.call(aim0r if aim0r != null else p.aim, o.merged({"top": 0.0, "side": 0.0}, true))
		aim_s = await win.call(p.aim, o)
		if aim_s != null and not (await pots.call(aim_s) and await pots.call(aim_s - .05) and await pots.call(aim_s + .05)):
			aim_s = null
	# This table can't show 'no spin pots → english misses → adjusted aim pots': deal another (max 6).
	if throw and (aim_s == null or aim0 == null or await pots.call(aim0)) and ln.get("thRetry", 0) < 6:
		ln.thRetry = ln.get("thRetry", 0) + 1
		ln.drill -= 1
		_drill.call_deferred(false)
		return true
	if aim_s == null or aim0 == null:
		_set_plan(p.merged({"compDone": true}, true))
		if comp != 0:
			# the button is "New angle" (it said "New drill", a button that does not exist)
			_note(T("From here the left side of the pocket is too tight. Follow the gold marks (middle of the pocket), or tap New angle.") if comp < 0
				else T("From here the right side of the pocket is too tight. Follow the gold marks (middle of the pocket), or tap New angle."))
		else:
			_note(T("Hitting the white {spin}, keep to the gold marks. COACH checked it still goes in.", {"spin": T(spin_words(p.top, p.get("side", 0.0)))}))
		return false
	var fin = p.get("finish")
	var e: Dictionary = (await _run({"cue": st.cue, "objects": st.objects, "angle": aim_s, "power": o.power, "top": o.top, "side": o.side})).end[0]
	fin = null if _off(e) else {"x": e.x, "y": e.y}
	var centre := rad_to_deg(atan2(b.y - G.cue.y, b.x - G.cue.x))
	var diff := absf(_adiff(aim_s, aim0))
	var thin := absf(_adiff(aim_s, centre)) > absf(_adiff(aim0, centre))
	_set_plan(p.merged({"aim": aim_s, "finish": fin, "compDone": true, "comp": {"diff": diff, "thin": thin}, "pw_band": null}, true))
	var what := (T("To use the pocket’s left side") if comp < 0 else T("To use the pocket’s right side")) if comp != 0 else T("Hitting the white {spin}", {"spin": T(spin_words(p.top, p.get("side", 0.0)))})
	if throw and not await pots.call(aim0):   # (English only: THROW_DEMO is off, so this note is never shown)
		_note("With no spin this goes in. [b]1.[/b] Set SPIN to %s: the spin pushes the ball off its line, so [color=%s][b]it misses[/b][/color]. [b]2.[/b] Turn the cue [b]%.1f°[/b] to hit [b]%s of the ball[/b] until the marks turn [color=%s][b]green[/b][/color], then shoot." % [spin_words(p.top, p.get("side", 0.0)), BADC, diff, "less" if thin else "more", OKC])
		return false
	var said := {"what": what, "deg": "%.1f" % diff}
	_note(T("{what}: the contact point hardly moves here ({deg}°).", said) if diff < .1 else (T("{what}: aim [b]{deg}° thinner[/b] than the plain contact point — the gold marks already show it.", said) if thin
		else T("{what}: aim [b]{deg}° thicker[/b] than the plain contact point — the gold marks already show it.", said)))
	return false

## A lesson pot must still drop with a normal finger's slip (±0.1° aim, ±2 % pace), the same test as the green marks.
func _tight_redeal() -> bool:
	var ln: Dictionary = now
	var p = _plan()
	if ln.followUp or p == null or p.kind != "pot" or p.get("pot") == null or (ln.P.get("comp") != null and ln.P.comp != 0) or is_same(ln.get("tightFor"), p):
		return false
	var st := _current()
	var ok := true
	for q in [[0, 0], [.1, 0], [-.1, 0], [0, 2], [0, -2]]:
		var r := await _run({"cue": st.cue, "objects": st.objects, "angle": p.aim + q[0], "power": maxf(1, p.power + q[1]), "top": p.top, "side": p.get("side", 0.0)})
		var b = _find(r.end, int(p.pot))
		var fc = Coach._first_cue(r.events)
		if b == null or not _off(b) or (p.get("id") != null and (fc == null or not (int(p.id) in fc.balls.map(func(v): return int(v))))) or _off(r.end[0]) or (p.get("pocket") != null and b.get("pocket") != null and int(b.pocket) != int(p.pocket)):
			ok = false
			break
	if ok:
		ln.tight = 0
		ln.tightFor = p
		return false
	if ln.get("tight", 0) >= 6:
		return false
	ln.tight = ln.get("tight", 0) + 1
	ln.drill -= 1
	_drill.call_deferred(false)
	return true

## Position in every lesson: a next ball 28–55 cm past the white's planned stop, in line with a pocket — hit the
## finish and you are straight on it. Checked by re-playing the plan with the ball there.
func _add_next() -> void:
	var ln: Dictionary = now
	var p = _plan()
	if ln.followUp or ln.P.get("two", false) or p == null or p.kind != "pot" or p.get("nextDone", false) or p.get("finish") == null:
		return
	_set_plan(p.merged({"nextDone": true}, true))
	p = _plan()
	if G.objects.any(func(o): return int(o.id) == int(ln.ids.second) and o.get("active", true) != false):
		return
	var w: Dictionary = p.finish
	var tb = _find(G.objects, int(p.pot))
	var best = null
	for i in 6:
		var pp := _pk(i)
		var L := _hyp(pp[0] - w.x, pp[1] - w.y)
		for d in [40, 30, 52, 28]:
			var dd: float = d * K
			if L - dd < 9 * R:
				continue
			var N := {"x": w.x + (pp[0] - w.x) / L * dd, "y": w.y + (pp[1] - w.y) / L * dd}
			if N.x < R + 3 or N.x > W - R - 3 or N.y < R + 3 or N.y > H - R - 3:
				continue
			if not _far_pockets(N, 5):
				continue
			if G.objects.any(func(o): return o.get("active", true) != false and _hyp(o.x - N.x, o.y - N.y) < 4 * R) or _hyp(G.cue.x - N.x, G.cue.y - N.y) < 6 * R:
				continue
			if tb != null:
				var q := _pk(int(p.pocket))
				var vx: float = q[0] - tb.x
				var vy: float = q[1] - tb.y
				var l2 := vx * vx + vy * vy
				var t := clampf(((N.x - tb.x) * vx + (N.y - tb.y) * vy) / l2, 0, 1)
				if _hyp(tb.x + vx * t - N.x, tb.y + vy * t - N.y) < 3 * R:
					continue
			var objs: Array = G.objects.duplicate(true)
			objs.append({"id": int(ln.ids.second), "x": N.x, "y": N.y, "active": true})
			var r := await _run({"cue": G.cue.duplicate(), "objects": objs, "angle": p.aim, "power": p.power, "top": p.top, "side": p.get("side", 0.0)})
			var t2 = _find(r.end, int(p.pot))
			var e: Dictionary = r.end[0]
			var nb = _find(r.end, int(ln.ids.second))
			if t2 == null or not _off(t2) or _off(e) or nb == null or _off(nb) or _hyp(e.x - w.x, e.y - w.y) > 3 or _hyp(nb.x - N.x, nb.y - N.y) > .5:
				continue
			var sc: float = absf(d - 40) + (6 if i == int(p.pocket) else 0)
			if best == null or sc < best.sc:
				best = {"sc": sc, "N": N}
	if best == null or now != ln:
		return
	G.objects.append({"id": int(ln.ids.second), "x": best.N.x, "y": best.N.y, "active": true})
	ln.nextPos = best.N
	ln.nextKey = "%d|%d" % [ln.phase, ln.drill]
	G.ai.plan_for = G.ai.key()   # the plan stays valid: it was re-checked with this ball on the table
	G._place_balls()
	G._sync_hud()
	G._schedule()

# ---------------------------------------------------------------- after the shot
## Called at the strike (app executeShot wrapper): remembers the shot and COACH's plan for the grading.
func shot_start() -> void:
	if now == null or busy:
		return
	_set_minimized(true)
	var p = G.ai.plan
	if not G.ai.on or p == null or not p.has("aim"):
		now.shot = null
		return
	var tb = _find(G._active(), int(p.id)) if p.get("id") != null else null
	now.shot = {"angle": G.angle, "top": G.top, "side": G.side, "power": G.power, "plan": p, "cue0": {"x": G.cue.x, "y": G.cue.y},
		"tgt0": {"x": tb.x, "y": tb.y} if tb != null else null, "start": _current(), "match": G.match_state.duplicate(true), "free": G.free_table}

## Called once the balls have stopped (end of game._finish_shot).
func shot_done(end: Array) -> void:
	if now == null or now.get("shot") == null:
		return
	G.ai.set_on(false)
	_feedback(end)

func _feedback(end: Array) -> void:
	var ln: Dictionary = now
	var sh: Dictionary = ln.shot
	ln.shot = null
	var p: Dictionary = sh.plan
	busy = true
	_show("[color=%s]%s[/color]" % [MUTED, T("COACH is checking your shot…")], [])
	_slice = Time.get_ticks_msec()
	var potted := _off(_find(end, int(p.pot))) if p.get("pot") != null else false
	var white: Dictionary = end[0]
	var white_in := _off(white)
	ln.tries += 1
	ln.phaseTries += 1
	var parts := []
	var verdict: Dictionary = {} if sh.get("free", false) else Rules.resolve_shot(sh.get("match", G.before_match), sh.start.objects, G.shot.merged({"startCue": sh.cue0}, true))
	var contact = Coach._first_cue(G.shot.events)
	var wrong_first: bool = contact == null or not (int(p.id) in contact.balls.map(func(v): return int(v)))
	var foul: bool = (not not verdict.get("foul")) or white_in or wrong_first
	if foul:
		parts.append("✗ " + (T("Hit the lesson ball first") if wrong_first else T(str(verdict.get("message", "Scratch")))))
	var d := _adiff(sh.angle, p.aim)
	var tol := maxf(p.get("tol", .2), .2)
	var aim_tol := tol if (ln.P.get("comp") != null and float(ln.P.comp) != 0.0) else maxf(tol, 2.5)
	var aim_ok := false
	if wrong_first:
		pass # The foul line above explains the actual first contact.
	elif potted and absf(d) <= aim_tol:
		aim_ok = true
	elif absf(d) < .05:
		parts.append("✗ " + T("Missed on COACH’s aim: match both spin and pace"))
	elif sh.tgt0 != null:
		var centre := rad_to_deg(atan2(sh.tgt0.y - sh.cue0.y, sh.tgt0.x - sh.cue0.x))
		var thick := absf(_adiff(sh.angle, centre)) < absf(_adiff(p.aim, centre))
		parts.append("✗ %s · %.1f°" % [T("Too thick" if thick else "Too thin"), absf(d)])
	var pside: float = p.get("side", 0.0)
	var spin_ok := absf(sh.top - p.top) <= .32 and absf(sh.side - pside) <= .32
	if absf(p.top) >= .25 and (signf(sh.top) != signf(p.top) or absf(sh.top) < .15):
		spin_ok = false
	if absf(pside) >= .25 and (signf(sh.side) != signf(pside) or absf(sh.side) < .15):
		spin_ok = false
	var pace_tol := 8.0 if ln.key == "pace" else 10.0
	var pace_ok := absf(sh.power - p.power) <= pace_tol
	if aim_ok and spin_ok and pace_ok:
		parts.append("✓ " + T("Aim, spin & pace spot on"))
	else:
		if aim_ok:
			parts.append("✓ " + T("Contact spot on"))
		if not spin_ok:
			parts.append("✗ " + T("Spin: hit the white {want} (you hit it {got})", {"want": T(spin_words(p.top, pside)), "got": T(spin_words(sh.top, sh.side))}))
		if not pace_ok:
			parts.append("✗ " + T("{what}: {got} ({try})", {"what": T("Too soft" if sh.power < p.power else "Too hard"), "got": T("{pct}%", {"pct": roundi(sh.power)}), "try": T("try {pct}%", {"pct": roundi(p.power)})}))
		if spin_ok and pace_ok and not aim_ok:
			parts.append("✓ " + T("Spin & pace right"))
	var fam = ln.key if not ln.followUp and ln.key in ["draw", "follow", "stun", "pace"] else null
	var st: Dictionary = sh.start
	var shot_o := {"angle": sh.angle, "power": sh.power, "top": sh.top, "side": sh.side}
	var plan_o := {"angle": p.aim, "power": p.power, "top": p.top, "side": pside}
	if white_in:
		pass # Already reported once as a cue-ball foul.
	elif not ln.followUp and ln.P.get("rule90", false):
		var got = await _angle(st, shot_o)
		var want = await _angle(st, plan_o)
		if got != null and want != null:
			var ok_a: bool = absf(got - want) <= 8
			parts.append(("✓ " if ok_a else "✗ ") + T("The white left at {got}° to the object ball · target {want}°", {"got": roundi(got), "want": roundi(want)}))
			if not ok_a:
				parts.append(_small(T("The white rolled forward too much. Hit a little lower." if got < want else "The white came back too much. Hit a little higher.")))
	elif not ln.followUp and ln.P.get("rail", false) and not ln.P.get("pair", false):
		var plain = await _rail(st, shot_o.merged({"side": 0.0}, true))
		var got = await _rail(st, shot_o)
		var want = await _rail(st, plan_o)
		var want_plain = await _rail(st, plan_o.merged({"side": 0.0}, true))
		var lr := func(t: float) -> String:
			return T("straight off (no swing)") if absf(t) < 3 else T("{deg}° to the left" if t > 0 else "{deg}° to the right", {"deg": roundi(absf(t))})
		if got == null:
			parts.append("✗ " + T("The white did not reach a cushion: a little more pace"))
		else:
			var gt := _turn(plain, got, sh.angle) if plain != null and absf(sh.side) > 1e-6 else 0.0
			var wt := _turn(want_plain, want, p.aim) if want != null and want_plain != null and absf(pside) > 1e-6 else 0.0
			var ok_s: bool = signf(roundf(gt / 3)) == signf(roundf(wt / 3)) and absf(gt - wt) <= 12
			# the joins are in the language too (second review R32B-4: Chinese "：" and "（目标…）" without a space)
			var turn: String = T("{main} (target: {what})", {"main": lr.call(gt), "what": lr.call(wt)}) if absf(pside) > 1e-6 and not ok_s else lr.call(gt)
			parts.append(("✓ " if ok_s else "✗ ") + T("{side}: {turn}", {"side": T(OFF_CUSHION.get(got.side, "Off the cushion")), "turn": turn}))
			if not ok_s:
				parts.append(_small(T("To swing more left, hit further LEFT." if wt > 0 else ("To swing more right, hit further RIGHT." if wt < 0 else "Hit the middle (no left or right)."))))
	elif fam != null and sh.tgt0 != null:
		var got = await _white(st, shot_o)
		var want = await _white(st, plan_o)
		if got != null and want != null and not want.inn:
			var ok_d: bool = absf(got.v - want.v) <= maxf(10.0, absf(want.v) * .25)
			if ln.key == "stun" and absf(want.v) <= 2.0 and absf(got.v) > 6.0:
				ok_d = false
			if ln.key == "draw" and want.v <= -4.0 and got.v > -2.0:
				ok_d = false
			var went := _travel(got, "White ")
			parts.append(("✓ " if ok_d else "✗ ") + (T("{main} (target: {what})", {"main": went, "what": _travel(want)}) if not ok_d else went))
			if not ok_d:
				var tip := ""
				if ln.key == "draw":
					tip = T("To bring it back more, hit lower or harder." if got.v > want.v else "To bring it back less, hit higher or softer.")
				elif ln.key == "stun":
					tip = T("It rolled too far. Hit a little lower." if got.v > want.v else "It came back. Hit closer to the middle.")
				elif got.v < want.v:
					tip = T("Not far enough. Hit higher or harder." if ln.key == "follow" else "Not far enough. Hit a bit harder.")
				else:
					tip = T("Too far: less high or softer." if ln.key == "follow" else "Too far: softer.")
				parts.append(_small(tip))
	elif p.get("finish") != null:
		var off := _hyp(white.x - p.finish.x, white.y - p.finish.y)
		if off <= finish_tolerance(p, K):
			parts.append("✓ " + T("White finished in the target zone"))
		else:
			parts.append(T("The white stopped {cm} cm from the ring", {"cm": roundi(off / K)}))
	if not ln.followUp and ln.P.get("pair", false):
		var rails := cue_rail_count(G.shot)
		parts.append(("✓ " + T("Two-cushion route")) if rails == 2 else "✗ " + T("Use 2 cushions (used {n})", {"n": rails}))
	var nb = _find(end, int(ln.ids.second))
	if nb != null and not _off(nb) and not white_in and not ln.followUp:
		var pair: bool = ln.P.get("pair", false)
		var c = _next_cut(white, nb, [1 if nb.y < H / 2 else 4] if pair else null, end)
		var dcm := roundi(_hyp(white.x - nb.x, white.y - nb.y) / K)
		# Compare with the shot we actually recommended, on its resulting layout.
		var recommended := await _run(st.merged(plan_o, true))
		var expected_ball = _find(recommended.end, int(ln.ids.second))
		var expected = _next_cut(recommended.end[0], expected_ball, [1 if expected_ball.y < H / 2 else 4] if pair and expected_ball != null else null, recommended.end) if expected_ball != null and not _off(expected_ball) else null
		var acceptable := c != null and position_matches(c, expected, 30.0 if pair else 25.0)
		if c != null:
			parts.append(("✓ " if acceptable else "✗ ") + T("Position: {cut}° cut on the next ball into the middle pocket, {cm} cm away" if pair else "Position: {cut}° cut on the next ball, {cm} cm away", {"cut": roundi(c.c), "cm": dcm})
				+ ((" — " + T("straight in")) if c.c <= 10 else ""))
		else:
			parts.append("✗ " + T("Position: no pot on the next ball into the middle pocket from there" if pair else "Position: no pot on the next ball from there"))
		# Pro Neural Coach augmentation for Practice Lessons: evaluate resting multi-shot leave quality
		var nn_sim = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null
		if nn_sim != null and nn_sim.has_method("eval_position"):
			var end_objs := end.filter(func(b): return int(b.id) != 0 and not _off(b))
			var nn_res: Dictionary = nn_sim.eval_position({"game": G.game, "cue": white, "objects": end_objs, "legal": [int(ln.ids.second)], "opp": [], "money": 8 if G.game in ["eight", "uk"] else (9 if G.game == "nine" else -1)})
			var pct := roundi(clampf(float(nn_res.get("leave", 0.0)) * 100.0, 0.0, 100.0))
			var ntip := Coach._nn_tip_for(nn_res, false, 0.0)
			if pct > 0:
				# the tip in the COACH card's own plain words, already in every language ("Good angle" is a code)
				var plain: String = G.ai._plain_tip(ntip)
				parts.append(_small("✦ " + T("Coach leave rating: {pct}%", {"pct": pct}) + ((" · " + T(plain)) if plain != "" else "")))
	if now != ln:
		return
	busy = false
	var clean := potted and not foul and not parts.any(func(t): return str(t).begins_with("✗"))
	if clean:
		ln.clean += 1
	var last: bool = ln.phase >= ln.L.phases.size() - 1
	var more: bool = ln.paid or ln.phaseTries < FREE_TRIES
	var acts := []
	if potted and not foul and not ln.followUp and nb != null and not _off(nb):
		acts.append(["Next ball ›", "nextball"])
	if more:
		acts.append(["↺ Retry", "again"])
		acts.append(["New angle", "next"])
	acts.append(["Finish ✓", "finish"] if last else ["Next step ›", "phase"])
	acts.append(["Lessons", "pick"])
	var lines := parts.map(func(t): return _colour_line(str(t)))
	var head := "Foul" if foul else ("✓ Great shot!" if clean else ("Potted. Nearly there!" if potted else "Missed"))
	_show("[b]%s[/b]  [color=%s]%s[/color]\n%s%s" % [T(head), MUTED, T("({clean}/{tries} clean)", {"clean": ln.clean, "tries": ln.tries}), "\n".join(lines), "" if more else "\n[font_size=19][color=%s]%s[/color][/font_size]" % [MUTED, T("Free tries for this step used")]], acts)
	_result_up = true
	G.match_state.message = "%s · %s · %s" % [ln.L.name, ln.P.name, head.trim_suffix(".").trim_suffix("!")]
	G._sync_hud()

## The marker is a target area, not an exact-coordinate exam. A distant finish is
## coaching advice; the separate next-ball check still rejects blocked/bad position.
static func cue_rail_count(result: Dictionary) -> int:
	var contact = Coach._first_cue(result.events)
	if contact == null: return 0
	return result.events.filter(func(e): return e.type == "rail" and int(e.ball) == 0 and not e.get("jaw", false) and e.t > contact.t).size()

static func finish_tolerance(p: Dictionary, scale: float) -> float:
	var spread: float = float(p.get("spread") if p.get("spread") != null else 0.0)
	return maxf(12.0 * scale, minf(18.0 * scale, spread))

static func position_matches(actual: Dictionary, expected, limit: float) -> bool:
	return float(actual.c) <= maxf(limit, float(expected.c) + 5.0 if expected != null else limit)

static func _small(t: String) -> String:
	return "[font_size=23][color=%s]%s[/color][/font_size]" % [MUTED, t]

static func _colour_line(t: String) -> String:
	if t.begins_with("✓"):
		return "[color=%s]%s[/color]" % [OKC, t]
	if t.begins_with("✗"):
		return "[color=%s]%s[/color]" % [BADC, t]
	return t

## The ladder: the same shot with other tip heights (or paces), from the physics.
func _ladder(sh: Dictionary, fam: String) -> String:
	var st: Dictionary = sh.start
	var rows := []
	if fam == "pace":
		for x in [[22, "soft"], [32, "medium"], [46, "firm"]]:
			rows.append({"l": "%s (%d%%)" % [x[1], x[0]], "pw": x[0], "t": sh.top})
	elif fam == "stun":
		for x in [[0.0, "centre"], [-.3, "a little low"], [-.6, "half low"]]:
			rows.append({"l": x[1], "pw": sh.power, "t": x[0]})
	else:
		var ts: Array = [-.6, -1.0, -1.6] if fam == "draw" else [.4, .9, 1.5]
		for i in 3:
			rows.append({"l": ["a little", "half", "full"][i] + (" low" if ts[i] < 0 else " high"), "pw": sh.power, "t": ts[i]})
	var out := []
	for r in rows:
		out.append("%s → %s" % [r.l, travel_words(await _white(st, {"angle": sh.angle, "power": r.pw, "top": r.t, "side": sh.side}))])
	return _small("Same shot with %s: %s" % ["a middle hit" if fam == "pace" else "%d%% power" % roundi(sh.power), " · ".join(out)])

func _side_ladder(sh: Dictionary) -> String:
	var st: Dictionary = sh.start
	var fin := func(t: float):
		var e: Dictionary = (await _run({"cue": st.cue, "objects": st.objects, "angle": sh.angle, "power": sh.power, "top": sh.top, "side": t})).end[0]
		return null if _off(e) else e
	var c = await fin.call(0.0)
	var l = await fin.call(-.8)
	var r = await fin.call(.8)
	if c == null:
		return _small("With %d%% power and no side, the white would go in. The side spin keeps it on the table." % roundi(sh.power))
	var f := func(e, n: String) -> String:
		return ("hit on the %s, the white stops %d cm away" % [n, roundi(_hyp(e.x - c.x, e.y - c.y) / K)]) if e != null else "hit on the %s, the white goes in" % n
	return _small("Same shot with %d%% power: %s · %s" % [roundi(sh.power), f.call(l, "left"), f.call(r, "right")])

func _act(act: String) -> void:
	var ln = now
	if ln == null or busy and act != "stop" and act != "pick":
		return
	if act == "pick":
		open_picker()
		return
	if act == "nextball":
		ln.followUp = true
		ln.mainIds = ln.ids
		ln.ids = ln.ids.merged({"target": ln.ids.second}, true)
		G.match_state.message = "%s · %s · now the next ball" % [ln.L.name, ln.P.name]
		G._sync_hud()
		_show("[b]%s[/b]\n%s" % [T("Now the next ball"), T("COACH plans it from where your white stopped.")], _acts_basic())
		G.ai.set_on(true)
		return
	if ln.followUp:
		ln.followUp = false
		ln.ids = ln.mainIds
	if act == "stop" or act == "finish":
		if act == "finish":
			mark_done(ln.id)
			Metrics.lesson_done(str(ln.id))
		var say := "%s lesson %s · %d/%d clean" % [ln.L.name, "complete" if act == "finish" else "ended", ln.clean, ln.tries]
		var paid: bool = ln.paid
		stop(say)
		if act == "finish" and not paid:
			G.hud.toast("Lesson done! Watch an ad to unlock the next one, or get AI COACH or Pro.")
		return
	if act == "phase":
		_phase(ln.phase + 1)
		_drill(ln.lay != null, true)
		return
	_drill(act == "again")

# ---------------------------------------------------------------- the lesson card (bottom-left dock + compact pill)
## Anchored cleanly in the bottom-left; minimizes into a compact pill that stays out of the way and pops back up on tap.
var _layer: CanvasLayer
var _card: PanelContainer
const BallIcon := preload("res://scenes/game/ball_icon.gd")

var _pill: Button
var _title_lbl: Label
var _ball_strip: HBoxContainer
var _text: RichTextLabel
var _scroll: ScrollContainer
var _acts: HFlowContainer
var _min_btn: Button
var _body: VBoxContainer
var _notes := []
var _base := ""
var _minimized := false
var _unread := false   # a note came in while the card was shrunk: the gold button shows a red dot until it opens
var _pill_dot: Control
var _result_up := false   # the card holds a shot's result (Next step / Finish live on it)
const CARD_W := 660

func _ui() -> void:
	if _layer != null and is_instance_valid(_layer):
		return
	_layer = CanvasLayer.new()
	_layer.layer = 8
	G.add_child(_layer)
	_card = PanelContainer.new()
	var sb := UI.slab(Color(0.04, 0.13, 0.10, 0.62), 28, 3, Color(0.03, 0.09, 0.07, 0.50))
	sb.content_margin_left = 30
	sb.content_margin_right = 30
	sb.content_margin_top = 20
	sb.content_margin_bottom = 24
	sb.border_color = Color(UI.GOLD, .72)
	sb.set_border_width_all(2)
	sb.shadow_size = 16
	sb.shadow_color = Color(0, 0, 0, 0.34)
	_card.add_theme_stylebox_override("panel", sb)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.custom_minimum_size.x = CARD_W
	_layer.add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_title_lbl = UI.label("✦ " + T("COACH LESSON"), 28, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT)
	_title_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # built from translated pieces (T)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title_lbl)
	_ball_strip = HBoxContainer.new()
	_ball_strip.add_theme_constant_override("separation", 6)
	_ball_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_ball_strip)
	_min_btn = UI.button("–", "dark", 28)
	_min_btn.custom_minimum_size = Vector2(58, 52)
	_min_btn.pressed.connect(func(): _set_minimized(true))
	head.add_child(_min_btn)
	v.add_child(head)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 16)
	v.add_child(_body)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.scroll_deadzone = 8
	_body.add_child(_scroll)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # built from translated pieces (T)
	_text.fit_content = true
	_text.scroll_active = false
	_text.custom_minimum_size = Vector2(CARD_W - 72, 0)
	_text.add_theme_font_size_override("normal_font_size", 27)
	_text.add_theme_font_size_override("bold_font_size", 30)
	_text.add_theme_constant_override("line_separation", 6)
	_text.add_theme_font_override("bold_font", UI.bold())
	_text.mouse_filter = Control.MOUSE_FILTER_PASS
	_text.resized.connect(func(): _place.call_deferred())
	_scroll.add_child(_text)
	_acts = HFlowContainer.new()
	_acts.alignment = FlowContainer.ALIGNMENT_CENTER
	_acts.add_theme_constant_override("h_separation", 12)
	_acts.add_theme_constant_override("v_separation", 12)
	_body.add_child(_acts)
	# Circular gold message-bubble FAB tucked at the bottom of the tool rail column when minimized
	_pill = Button.new()
	_pill.name = "LessonFab"
	_pill.text = ""
	_pill.tooltip_text = "Open COACH lesson"
	_pill.focus_mode = Control.FOCUS_NONE
	_pill.custom_minimum_size = Vector2(78, 78)
	_pill.size = Vector2(78, 78)
	for st in ["normal", "hover", "pressed"]:
		var fsb := StyleBoxFlat.new()
		fsb.bg_color = UI.GOLD if st != "pressed" else UI.GOLD_DARK
		fsb.set_corner_radius_all(39)
		fsb.set_border_width_all(3)
		fsb.border_color = Color("#0b2219")
		fsb.shadow_size = 12
		fsb.shadow_color = Color(0, 0, 0, 0.5)
		fsb.anti_aliasing = true
		_pill.add_theme_stylebox_override(st, fsb)
	_pill.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var msg_ic := Control.new()
	msg_ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	msg_ic.set_anchors_preset(Control.PRESET_FULL_RECT)
	msg_ic.draw.connect(func():
		var s := msg_ic.size.x
		var ink := Color("#241704")
		var pts := PackedVector2Array([
			Vector2(0.24, 0.28) * s, Vector2(0.76, 0.28) * s, Vector2(0.76, 0.62) * s,
			Vector2(0.47, 0.62) * s, Vector2(0.32, 0.76) * s, Vector2(0.32, 0.62) * s,
			Vector2(0.24, 0.62) * s, Vector2(0.24, 0.28) * s])
		msg_ic.draw_polyline(pts, ink, 3.6, true)
		for x in [0.37, 0.50, 0.63]:
			msg_ic.draw_circle(Vector2(x * s, 0.45 * s), 3.4, ink))
	_pill.add_child(msg_ic)
	var dot := Control.new()
	dot.name = "NewNote"
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.position = Vector2(54, 2)
	dot.size = Vector2(22, 22)
	dot.draw.connect(func():
		dot.draw_circle(Vector2(11, 11), 11.0, Color("#0b2219"))
		dot.draw_circle(Vector2(11, 11), 8.5, Color("#e5484d")))
	dot.visible = false
	_pill.add_child(dot)
	_pill_dot = dot
	_pill.visible = false
	_pill.pressed.connect(func(): _set_minimized(false))
	_layer.add_child(_pill)

func _pill_text() -> String:
	return ""

## The player has started aiming: the card (over the middle of the table) shrinks to the gold button, so the
## table and the aim line are clear (user 2026-12-17). It opens again with the result of the shot.
func shrink_for_aim() -> void:
	if _card != null and is_instance_valid(_card) and _card.visible:
		if _result_up:
			_unread = true   # a shot's result and its Next step / Finish wait behind the gold button: say so
		_set_minimized(true)

func _set_minimized(m: bool) -> void:
	_minimized = m
	if not m:
		_unread = false
	if _card != null and is_instance_valid(_card):
		_card.visible = not m
	if is_instance_valid(G) and G.hud != null:
		G.hud.hold_coach_card(not m and _card != null and is_instance_valid(_card))   # one card at a time (F16)
	if _pill != null and is_instance_valid(_pill):
		_pill.text = _pill_text()
		_pill.visible = m
	_show_dot()
	_place.call_deferred()

func _show(bb: String, acts: Array) -> void:
	_ui()
	_result_up = false
	_base = bb
	_notes = []
	_text.text = bb
	if _title_lbl != null and now != null:
		_title_lbl.text = "✦ %s · %d/%d" % [_upper(T(now.L.name)), int(now.phase) + 1, now.L.phases.size()]
	if _ball_strip != null and is_instance_valid(_ball_strip):
		for c in _ball_strip.get_children():
			_ball_strip.remove_child(c)
			c.queue_free()
		if now != null and now.has("ids"):
			var ids: Dictionary = now.ids
			var show_ids: Array = []
			if ids.has("target"):
				show_ids.append(int(ids.target))
			if ids.has("second"):
				show_ids.append(int(ids.second))
			for idx in show_ids.size():
				if idx == 1:
					_ball_strip.add_child(UI.label("→", 22, UI.GOLD, true))
				var bid: int = show_ids[idx]
				var gname: String = G.game
				var dot := Control.new()
				dot.custom_minimum_size = Vector2(32, 32)
				dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
				dot.draw.connect(func():
					dot.draw_circle(Vector2(16, 16), 15.5, Color(1, 1, 1, 0.35))
					BallIcon.draw_ball(dot, Vector2(16, 16), 14.0, bid, gname))
				_ball_strip.add_child(dot)
	for c in _acts.get_children():
		_acts.remove_child(c)
		c.queue_free()
	var has_nextball := acts.any(func(a): return a[1] == "nextball")
	for a in acts:
		var style := "dark"
		if a[1] == "nextball":
			style = "gold"
		elif a[1] == "phase" or a[1] == "finish":
			style = "dark" if has_nextball else "gold"
		var b := UI.button("  " + T(a[0]) + "  ", style, 24)
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		b.custom_minimum_size = Vector2(150, 62)
		var act: String = a[1]
		b.pressed.connect(func(): _act(act))
		_acts.add_child(b)
	_acts.visible = not acts.is_empty()
	_set_minimized(false)

## The card's title in capitals; Turkish keeps the dot on its capital İ ("i".to_upper() gives a dotless I).
static func _upper(t: String) -> String:
	return (t.replace("i", "İ") if App.I18n.active == "tr" else t).to_upper()

func _note(bb: String) -> void:
	_ui()
	_notes.append(bb)
	_text.text = _base + "\n\n" + "\n\n".join(_notes)
	# COACH's notes (why this spin, how much to turn for throw) come after its plan, often once the player has
	# started aiming and the card has shrunk: the gold button then says there is something new to read
	if _minimized and _pill != null and is_instance_valid(_pill) and _pill.visible:
		_unread = true
		_show_dot()
	_place.call_deferred()

func _show_dot() -> void:
	if _pill_dot != null and is_instance_valid(_pill_dot):
		_pill_dot.visible = _unread
		_pill_dot.queue_redraw()

## COACH's card was redrawn (a new plan): keep bottom-left dock positioned cleanly.
func replace() -> void:
	if _card != null and is_instance_valid(_card) and (_card.visible or (_pill != null and _pill.visible)):
		_place()

func _place() -> void:
	if _card == null or not is_instance_valid(_card) or not is_instance_valid(G) or G.get_viewport() == null:
		return
	var vp: Vector2 = G.get_viewport().get_visible_rect().size
	var cap := vp.y * .48 - (_acts.size.y if _acts.visible else 0.0)
	_scroll.custom_minimum_size.y = minf(_text.get_content_height() + 8.0, maxf(160.0, cap))
	_card.reset_size()
	var sz := _card.size
	# Centred on screen when expanded (easy to read & tap with big thumbs), moved up or down when the middle would
	# cover the white or the lesson's balls (phone 2026-12-19, F16: it opened over the white and the target ball)
	_card.position = _card_spot(vp, sz)
	if _pill != null and is_instance_valid(_pill):
		_pill.size = Vector2(78, 78)
		var rail = G.hud.rail_panel
		var cx: float = (rail.position.x + rail.size.x * 0.5) if (rail != null and is_instance_valid(rail)) else (97.0 if App.power_side == "right" else vp.x - 107.0)
		var py: float = minf(vp.y - 96.0, (rail.position.y + rail.size.y + 16.0) if (rail != null and is_instance_valid(rail)) else (vp.y - 96.0))
		py = maxf(py, vp.y - 96.0)
		_pill.position = Vector2(cx - 39.0, py)

func _card_spot(vp: Vector2, sz: Vector2) -> Vector2:
	var pts := []
	if G.cam != null:
		for b in [G.cue] + G.objects:
			if b.get("active", true) != false:
				pts.append(G.cam.unproject_position(Vector3(b.x, Phys.R, b.y)))
		if now != null and now.get("lay") is Dictionary and now.lay.get("pocket") != null:
			var pk := Guide._pocket(int(now.lay.pocket))
			pts.append(G.cam.unproject_position(Vector3(pk[0], Phys.R, pk[1])))
		if G.ai != null and G.ai.last_ghost != null:
			var gh: Array = G.ai.last_ghost
			pts.append(G.cam.unproject_position(Vector3(float(gh[0]), Phys.R, float(gh[1]))))
		if G.ai != null and G.ai.plan != null and G.ai.plan.get("finish") is Dictionary:
			var fn: Dictionary = G.ai.plan.finish
			pts.append(G.cam.unproject_position(Vector3(float(fn.x), Phys.R, float(fn.y))))
	return card_spot_for(vp, sz, pts)

## Picks the edge/corner spot with zero overlap against pts, preferring top/bottom/side edges over dead-center.
## When every spot overlaps at least one point, picks the one with the fewest overlaps (never dumping dead-center).
static func card_spot_for(vp: Vector2, sz: Vector2, pts: Array) -> Vector2:
	var cx := (vp.x - sz.x) * 0.5
	var right_p := App.power_side == "right"
	var left_m := 200.0 if right_p else 230.0
	var right_m := 230.0 if right_p else 200.0
	var ys := [96.0, vp.y - sz.y - 12.0, (vp.y - sz.y) * 0.5]
	var xs := [minf(cx, left_m), maxf(cx, vp.x - sz.x - right_m), cx]
	var spots := []
	for y in ys:
		for x in xs:
			if y >= 96.0 and y + sz.y <= vp.y - 4.0 and not spots.has(Vector2(x, y)):
				spots.append(Vector2(x, y))
	if spots.is_empty():
		return Vector2(cx, 96.0)
	var best_p: Vector2 = spots[0]
	var best_hits := 1 << 20
	var best_idx := 0
	for i in spots.size():
		var p: Vector2 = spots[i]
		var r := Rect2(p, sz).grow(18.0)
		var hits := 0
		for q in pts:
			if r.has_point(q):
				hits += 1
		if hits == 0:
			return p
		if hits < best_hits or (hits == best_hits and i < best_idx):
			best_hits = hits
			best_p = p
			best_idx = i
	return best_p

func _hide_panel() -> void:
	if is_instance_valid(G) and G.hud != null:
		G.hud.hold_coach_card(false)
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	_layer = null
	_card = null
	_pill = null
	_pill_dot = null
	_unread = false
	_result_up = false
