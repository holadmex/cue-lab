extends Node

## A stand-in ad plugin: numbers its ads and reports their end the way CueLabStore does.
class AdPlugin:
	var seq := 0
	var showing := false
	func showAd(_kind: String) -> bool:
		if showing:
			return false
		seq += 1
		showing = true
		return true
	func preloadAd(_kind: String) -> void:
		pass
	func adSeq() -> int:
		return seq
	func adBusy() -> bool:
		return showing
	func finish(result: String) -> void:
		showing = false
		if result != "failed":
			Shop._on_native("ad_shown", JSON.stringify({"kind": "rewarded", "seq": seq, "result": "shown"}))
		Shop._on_native("ad_finished", JSON.stringify({"kind": "rewarded", "seq": seq, "result": result}))
## Round 39: the phone pass of 19 Dec 2026 (APK 371148e on the Samsung test phone). Each block is one finding; each
## check failed on that build.
##   F1  a walkthrough demo's "+5" / "Foul: …" stayed in the header on the player's restored table
##   F12 a new rack kept the old table's "Setup restored…" note
##   F3  the card said "Hit the white low" while SPIN ticked a centred white as matching (0.3 either way)
##   F4  snooker: "Pot the red. Pot a red first."
##   F5  the COACH reward ad ate 11 s of the shot clock
##   F7  "▸ Tap the blinking SPIN and set it: hit the white low and left." repeated the line above it
##   F8  snooker Practice: COACH numbers the 1 and the 2 only (owner)
##   F9  Watch showed SPIN / GUIDE / BANK and the power bar;  F10  its result said "Play again"
##   F11 "No bank at this aim" sat on a ball
##   F15 a red "Scratch" on COACH's green line, from a preview at a power nobody chose
##   F16 the lesson card opened over the white and its ball, with COACH's card showing too
##   F17 Oak's "Free" among the owned cues;  F18 the grey "Remove ads" price;  F19 "David (Mature Man)"
##   F20 a one-word question in a chat bubble the width of the chat;  F21 the clock answer had no length
##   Rules in Arabic sat on the left;  Turkish COACH cards began with a small letter
const AI := preload("res://scenes/game/coach_ai.gd")
const Tour := preload("res://scenes/game/tour.gd")
var fails := 0

func ok(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		fails += 1

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func open(game: String, mode: String, watch := false) -> Node:
	App.launch = {"game": game, "mode": mode, "level": "medium", "cue": "oak"}
	if watch:
		App.launch.watch = true
	var g: Node = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await frames(3)
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	var t_end := Time.get_ticks_msec() + 8000
	while g.faceoff_view != null and Time.get_ticks_msec() < t_end:
		await frames(1)
	await frames(2)
	return g

func close(g: Node) -> void:
	g.queue_free()
	await frames(3)

## Clear table with the given balls [[id, x, y], ...] and the white at w.
func lay(g: Node, balls: Array, w: Vector2) -> void:
	for b in balls:
		g._tray_add(int(b[0]))
	for i in g.objects.size():
		g.objects[i].x = balls[i][1]
		g.objects[i].y = balls[i][2]
	g.cue = {"x": w.x, "y": w.y, "id": 0, "active": true}
	g.editing = false
	g.hud.hide_tray()
	g._place_balls()
	g._sync_hud()
	g._schedule()

func coach_plan(g: Node, limit_ms := 30000) -> void:
	g.ai.credits = 99
	g.ai.set_on(true)
	var t0 := Time.get_ticks_msec()
	while (g.ai.plan == null or g.ai.busy) and Time.get_ticks_msec() - t0 < limit_ms:
		await frames(1)

func buttons_with(root: Node, text: String) -> Array:
	return root.find_children("*", "Button", true, false).filter(func(b): return b.text == text and b.is_visible_in_tree())

func _ready() -> void:
	App.OFFLINE = true
	var keep_lang: String = App.I18n.active
	await f1_demo_toast()
	await f12_f9_f10_f17()
	await f3_f4_f7_f15()
	await f5_ad_clock()
	await f8_snooker_route()
	await f11_tag_spot()
	await f16_lesson_card()
	await f18_f19_rules_store()
	await f20_f21_chat()
	await turkish_capital()
	App.I18n.apply(keep_lang)
	print("phone_fixes failures ", fails)
	get_tree().quit(1 if fails else 0)

# ---------------------------------------------------------------- F1
func f1_demo_toast() -> void:
	var at := -1
	for i in Tour.STEPS["snooker"].size():
		if Tour.STEPS["snooker"][i].size() > 3 and Tour.STEPS["snooker"][i][3] == "values":
			at = i
	var keep = Tour.state("snooker")
	Tour.set_state("snooker", at)
	var g := await open("snooker", "practice")
	var tv = g.tour_view
	var saw := ""
	var t_end := Time.get_ticks_msec() + 90000
	while not (tv._next.visible and not tv.demoing) and Time.get_ticks_msec() < t_end:
		await frames(1)
		if tv.demoing and (g.hud.toast_text.begins_with("+") or g.hud.toast_text.begins_with("Foul")):
			saw = g.hud.toast_text
	await frames(3)
	ok(tv.demo_shots.size() >= 1 and saw != "", "F1 setup: the snooker points demo played and its toast showed (%s, %d shots)" % [saw, tv.demo_shots.size()])
	ok(g.hud.toast_text == "" and not g.hud.status_msg.text.begins_with("+") and not g.hud.status_msg.text.begins_with("Foul"),
		"F1: back on the player's table the header no longer shows the demo's '%s' (shows '%s')" % [saw, g.hud.status_msg.text])
	tv.skip()
	Tour.set_state("snooker", keep)
	await close(g)

# ---------------------------------------------------------------- F12, F9, F10, F17
func f12_f9_f10_f17() -> void:
	var g := await open("eight", "practice")
	g.hud.toast("Setup restored. Adjust your shot and try again.")
	g.new_game("nine", "practice")
	await frames(2)
	ok(g.hud.toast_text == "", "F12: a new rack clears the last table's note (toast '%s')" % g.hud.toast_text)
	ok(g.hud.rail_panel.visible and g.hud._power_col.visible, "F9: Practice keeps SPIN / GUIDE / BANK and the power bar")
	await close(g)
	var w := await open("eight", "cpu", true)
	ok(w.watching and not w.hud.rail_panel.visible and not w.hud._power_col.visible, "F9: Watch hides the SPIN / GUIDE / BANK column and the power bar")
	w.match_state.winner = "human"
	w._show_watch_result()
	await frames(3)
	ok(buttons_with(w, "Watch again").size() == 1 and buttons_with(w, "Play again").is_empty(), "F10: the Watch result says 'Watch again'")
	await close(w)
	var q := await open("eight", "cpu")
	ok(q.hud.rail_panel.visible and q.hud._power_col.visible, "F9: Quick Play after Watch has its controls back")
	await close(q)
	var menu_script = load("res://scenes/menu/menu.gd")
	var m = menu_script.new()
	var keep_cue = App.launch.get("cue", "oak")
	App.launch.cue = "maple" if App.CUES.has("maple") else App.CUES.keys().filter(func(k): return k != "oak")[0]
	ok(m._cue_status("oak") == "Owned", "F17: Oak reads 'Owned' like the other cues the player has (got '%s')" % m._cue_status("oak"))
	App.launch.cue = keep_cue
	m.free()

# ---------------------------------------------------------------- F3, F4, F7, F15
func f3_f4_f7_f15() -> void:
	ok(not Coach.spin_axis_ok(0.0, -0.2) and not Coach.spin_axis_ok(0.0, 0.2) and not Coach.spin_axis_ok(0.1, -0.16),
		"F3: a centred white is not COACH's 'low' (-0.2) or 'high' (0.2)")
	ok(Coach.spin_axis_ok(-0.2, -0.2) and Coach.spin_axis_ok(-0.4, -0.2) and Coach.spin_axis_ok(0.0, 0.1) and Coach.spin_axis_ok(0.3, 0.55),
		"F3: close and in the same word still matches")
	var g := await open("eight", "practice")
	g.hud.set_coach_targets(40.0, false, [-0.2, 0.0])
	g.hud._set_spin(0.0, 0.0)
	ok(not g.hud.top_out.text.ends_with("✓") and g.hud.spin_blinks(), "F3: SPIN neither ticks nor stops blinking for a centred white against COACH's low (%s)" % g.hud.top_out.text)
	g.hud._set_spin(-0.25, 0.0)
	ok(g.hud.top_out.text.ends_with("✓") and not g.hud.spin_blinks(), "F3: ... and does both once the white is hit low (%s)" % g.hud.top_out.text)
	g.hud._set_spin(0.0, 0.0)
	# COACH's own check (status), against a plan with low: centred is not it, low is
	g.ai.on = true
	g.ai.busy = false
	g.ai.plan = {"kind": "pot", "id": 1, "pot": 1, "aim": g.angle, "tol": .2, "top": -0.2, "side": 0.0, "power": 40.0, "cut": 10.0}
	g.top = 0.0
	g.side = 0.0
	var st0 = g.ai.status()
	g.top = -0.25
	var st1 = g.ai.status()
	g.top = 0.0
	ok(st0 != null and not st0.spin and st1 != null and st1.spin, "F3: COACH's status() agrees: centred is not its low, -0.25 is")
	g.ai.plan = {"kind": "pot", "id": 1, "pot": 1, "aim": g.angle, "tol": .2, "top": 0.1, "side": 0.0, "power": 40.0, "cut": 10.0}
	g.top = 0.3
	g.hud._set_spin(0.3, 0.0)
	g.ai.show()
	ok("▸ Tap the blinking SPIN and set it." in g.hud.coach_text.text, "F3: a 'middle' plan with the white hit high: SPIN blinks and the card says to set it")
	g.top = 0.0
	g.hud._set_spin(0.0, 0.0)
	# F7 on a real plan with spin: the card says where to hit once
	g.ai.on = true
	g.ai.plan = {"kind": "pot", "id": 1, "pot": 1, "aim": g.angle, "tol": .2, "top": -0.6, "side": 0.3, "power": 60.0, "cut": 10.0}
	g.ai.busy = false
	g.ai.show()
	var card: String = g.hud.coach_text.text
	ok(card.count("low and right") == 1 and "▸ Tap the blinking SPIN and set it.[/color]" in card,
		"F7: the SPIN prompt no longer repeats 'low and right' (%s)" % card.replace("\n", " | "))
	g.ai.on = false
	g.ai.plan = null
	await close(g)
	# F4: snooker, a red on
	var s := await open("snooker", "practice")
	s.free_table = false
	s.match_state.phase = "red"
	s.ai.on = true
	s.ai.busy = false
	s.ai.plan = {"kind": "pot", "id": 1, "pot": 1, "aim": s.angle, "tol": .2, "top": 0.0, "side": 0.0, "power": 40.0, "cut": 10.0}
	s.ai.show()
	var red_card: String = s.hud.coach_text.text
	s.match_state.phase = "colour"
	s.ai.plan = {"kind": "pot", "id": 16, "pot": 16, "aim": s.angle, "tol": .2, "top": 0.0, "side": 0.0, "power": 40.0, "cut": 10.0}
	s.ai.show()
	var colour_card: String = s.hud.coach_text.text
	ok(not "Pot a red first." in red_card and "Pot the [b]red[/b]." in red_card, "F4: a red's card says it once (%s)" % red_card.replace("\n", " | "))
	ok("You can pot any colour." in colour_card, "F4: a colour's card still says any colour will do")
	s.ai.on = false
	s.ai.plan = null
	await close(s)
	# F15: COACH's verified line, then the guide's own preview says the white goes in at another power
	var c := await open("empty", "practice")
	lay(c, [[1, 196.0, 22.0]], Vector2(150.0, 66.0))
	await frames(2)
	await coach_plan(c)
	var p = c.ai.plan
	ok(p != null and p.get("kind") == "pot", "F15 setup: COACH plans a pot (%s)" % (p.get("kind") if p != null else "none"))
	if p != null and p.has("aim"):
		c.angle = float(p.aim)
		c.top = float(p.get("top", 0.0))
		c.side = float(p.get("side", 0.0))
		c.hud._set_spin(c.top, c.side)
		c.power = 0.0
		c.charging = false
		await frames(4)
		var st = c.ai.status()
		ok(st != null and st.aim, "F15 setup: the player is on COACH's line (green)")
		var end := {"x": c.cue.x + 40.0, "y": c.cue.y, "hit": {"x": 0.0, "y": 0.0}}
		c.hud.hide_miss()
		c._finish_mark(null, {"active": false}, 1.0, end, null)
		ok(not c.hud.miss_tag.visible, "F15: no 'Scratch' on COACH's green line from the preview before the pull")
		c.angle = float(p.aim) + 25.0
		await frames(2)
		c._finish_mark(null, {"active": false}, 1.0, end, null)
		ok(c.hud.miss_tag.visible and c.hud.miss_label.text == "Scratch", "F15: off COACH's line the warning still shows")
		c.hud.hide_miss()
		c.angle = float(p.aim)
		c.charging = true
		c._finish_mark(null, {"active": false}, 1.0, end, null)
		ok(c.hud.miss_tag.visible, "F15: during the pull (the real power) the warning still shows")
		c.charging = false
	c.ai.set_on(false)
	await close(c)

# ---------------------------------------------------------------- F5
func f5_ad_clock() -> void:
	var g := await open("empty", "practice")
	lay(g, [[1, 60.0, 30.0], [2, 160.0, 80.0]], Vector2(110.0, 56.0))
	g.mode = "cpu"
	g.match_state.breaking = false
	g.match_state.ballInHand = false
	g.match_state.turn = "human"
	await frames(5)
	var c0: float = g.clock_left
	ok(c0 > 40.0, "F5 setup: Quick Play clock running (%.1f s)" % c0)
	# the reward ad is up (on the phone the app is paused behind it; here frames still run), shown through the real
	# Shop.rewarded_ad with a stand-in plugin, so the clock follows the ad request itself (fix brief 24 Dec §1)
	var keep_native = Shop.native
	var keep_enabled: bool = Shop.enabled
	var keep_offline: bool = App.OFFLINE
	var ads := AdPlugin.new()
	Shop.native = ads
	Shop.enabled = true
	App.OFFLINE = false
	Shop.rewarded_ad(func(): pass, func(_m): pass)
	ok(ads.seq == 1 and Shop.ad_up(), "F5: COACH's reward ad opens (ad %d, up %s)" % [ads.seq, Shop.ad_up()])
	await get_tree().create_timer(1.0).timeout
	ok(absf(g.clock_left - c0) < 0.1, "F5: no clock while our ad is up (%.2f -> %.2f)" % [c0, g.clock_left])
	# the ad closes after 8 s, then the resume frame arrives with all of that time in it
	Shop.ad_open_at = Time.get_ticks_msec() - 8000
	ads.finish("earned")
	var c1: float = g.clock_left
	g._process(8.0)
	ok(c1 - g.clock_left < 0.3, "F5: the resume frame's 8 s away on the ad do not come off the clock (%.2f -> %.2f)" % [c1, g.clock_left])
	# the resume frame first, then the close report
	Shop.rewarded_ad(func(): pass, func(_m): pass)
	Shop.ad_open_at = Time.get_ticks_msec() - 6000
	var c2: float = g.clock_left
	g._process(6.0)
	ads.finish("closed")
	await frames(2)
	ok(c2 - g.clock_left < 0.3, "F5: the same when the close report comes after that frame (%.2f -> %.2f)" % [c2, g.clock_left])
	# time away without an ad still counts, and an ad that never reports closing stops holding the clock
	var c3: float = g.clock_left
	g._process(3.0)
	ok(c3 - g.clock_left > 2.9, "F5: time away without an ad still counts (%.2f -> %.2f)" % [c3, g.clock_left])
	Shop.rewarded_ad(func(): pass, func(_m): pass)
	Shop.ad_open_at = Time.get_ticks_msec() - Shop.AD_HOLD_MAX_MS - 1000
	var c4: float = g.clock_left
	await get_tree().create_timer(0.5).timeout
	ok(c4 - g.clock_left > 0.3, "F5: an ad that never closes stops holding the clock after %d s" % (Shop.AD_HOLD_MAX_MS / 1000))
	ads.finish("closed")
	Shop.native = keep_native
	Shop.enabled = keep_enabled
	App.OFFLINE = keep_offline
	# a new rack: ads before it (the menu's) are no credit for its clock
	Shop.ad_ms += 50000
	g.new_game("eight", "cpu")
	ok(g._ad_ms_seen == Shop.ad_ms and g._ad_credit == 0.0, "F5: a new game starts its ad count from now")
	await close(g)

# ---------------------------------------------------------------- F8
func f8_snooker_route() -> void:
	var g := await open("snooker", "practice")
	ok(g.ai._state().get("short_route", false), "F8: snooker Practice asks COACH for the 1 and the 2 only")
	await close(g)
	var q := await open("snooker", "cpu")
	ok(not q.ai._state().get("short_route", false), "F8: snooker Quick Play keeps the whole route")
	await close(q)
	var e := await open("eight", "practice")
	ok(not e.ai._state().get("short_route", false), "F8: 8-ball Practice keeps the whole route")
	await close(e)
	# on a table with an easy clearance: the whole route has more than 2, the snooker Practice one at most 2
	Phys.set_table_profile("snooker")
	var sp: Dictionary = Rules.snooker_spots()
	var objs := [{"id": 1, "x": 330.0, "y": 160.0, "active": true}, {"id": 2, "x": 30.0, "y": 160.0, "active": true}, {"id": 3, "x": 178.45, "y": 160.0, "active": true}]
	for k in sp:
		objs.append({"id": int(k), "x": sp[k].x, "y": sp[k].y, "active": true})
	var m: Dictionary = Rules.create_match("hard", "snooker", "human")
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	m.turn = "human"
	m.solo = true
	var base := {"game": "snooker", "cue": {"id": 0, "x": 300.0, "y": 130.0, "active": true}, "objects": objs, "free_table": false}
	var whole: Dictionary = await Coach.new().plan(base.duplicate(true), m.duplicate(true), true)
	var short: Dictionary = await Coach.new().plan(base.merged({"short_route": true}, true), m.duplicate(true), true)
	ok(whole.get("route", []).size() > 2, "F8 setup: the whole route numbers more than 2 balls here (%s)" % [whole.get("route")])
	ok(short.get("kind") == "pot" and short.get("route", []).size() <= 2 and short.get("route", []).size() >= 1, "F8: snooker Practice numbers at most 2 (%s)" % [short.get("route")])
	var more: Dictionary = await Coach.new().check_route(base.merged({"short_route": true}, true), m.duplicate(true), short)
	ok(more.is_empty(), "F8: and COACH does not go on to check a longer route behind the card")

# ---------------------------------------------------------------- F11
func f11_tag_spot() -> void:
	var g := await open("eight", "practice")
	var b: Dictionary = g.objects[0]
	b.x = 112.0
	b.y = 56.0
	b.active = true
	var p: Vector2 = g.cam.unproject_position(Vector3(b.x, Phys.R, b.y))
	var rpx: float = (g.cam.unproject_position(Vector3(Phys.R, Phys.R, 0)) - g.cam.unproject_position(Vector3(0, Phys.R, 0))).length()
	var tl: Vector2 = g.cam.unproject_position(Vector3(0, Phys.R, 0))
	var br: Vector2 = g.cam.unproject_position(Vector3(Phys.W, Phys.R, Phys.H))
	var size := Vector2(300, 44)
	var at: Vector2 = g._tag_spot(p, size, rpx, tl, br) if g.has_method("_tag_spot") else p
	ok(not Rect2(at - size / 2, size).grow(rpx).has_point(p), "F11: the bank tag moves off the ball it would cover (%s -> %s)" % [p, at])
	ok(at.x > tl.x and at.x < br.x and at.y > tl.y and at.y < br.y, "F11: ... and stays on the table")
	await close(g)

# ---------------------------------------------------------------- F16
func f16_lesson_card() -> void:
	var g := await open("eight", "practice")
	g.hud.show_coach_card("[b]x[/b]", Vector2(600, 200))
	var L = g.lessons
	L.now = {"ids": {"target": 1}, "L": {"name": "Bank shot drill", "phases": [{}]}, "phase": 0}
	var vp: Vector2 = g.get_viewport().get_visible_rect().size
	# the white and the target at the middle of the screen, where the card used to open: the table point seen there
	var mid := Vector2(Phys.W / 2, Phys.H / 2)
	var best := 1e9
	for ix in 41:
		for iy in 21:
			var tp := Vector2(Phys.W * (0.1 + 0.8 * ix / 40.0), Phys.H * (0.1 + 0.8 * iy / 20.0))
			var d: float = g.cam.unproject_position(Vector3(tp.x, Phys.R, tp.y)).distance_to(vp / 2)
			if d < best:
				best = d
				mid = tp
	g.cue = {"id": 0, "x": mid.x - 8.0, "y": mid.y, "active": true}
	g.objects[0].id = 1
	g.objects[0].x = mid.x + 8.0
	g.objects[0].y = mid.y
	g.objects[0].active = true
	L._show("Bank shot drill 1: play off the cushion.", [])
	await frames(3)
	ok(not g.hud.coach_card.visible, "F16: one card at a time: COACH's card waits while the lesson card is open")
	var r := Rect2(L._card.position, L._card.size)
	var pts := [g.cam.unproject_position(Vector3(g.cue.x, Phys.R, g.cue.y)), g.cam.unproject_position(Vector3(g.objects[0].x, Phys.R, g.objects[0].y))]
	var covers: bool = pts.any(func(q): return r.has_point(q))
	var old_r := Rect2((vp - L._card.size) / 2, L._card.size)   # where it opened before
	ok(pts.all(func(q): return old_r.has_point(q)), "F16 setup: the balls sit where the centred card opened (%s, %s)" % [old_r, pts])
	ok(not covers, "F16: the lesson card does not open over the white and its ball (card %s, balls %s)" % [r, pts])
	# the phone's Bank shot drill (2026-12-19): 2340x1080, card 1140x408, the white low in the middle, the target above
	# it, the next ball on the left: every spot over the middle covers one
	var phone_vp := Vector2(2340, 1080)
	var phone_sz := Vector2(1140, 408)
	var phone_pts := [Vector2(1692, 644), Vector2(1466, 448), Vector2(514, 594)]
	var ps: Vector2 = L.card_spot_for(phone_vp, phone_sz, phone_pts)
	var pr := Rect2(ps, phone_sz)
	ok(not phone_pts.any(func(q): return pr.has_point(q)) and ps.y >= 96.0 and pr.end.y <= phone_vp.y - 4.0 and ps.x >= 220.0 and pr.end.x <= phone_vp.x - 190.0,
		"F16: on the phone's drill layout the card opens clear of the white and both balls (%s)" % pr)
	var tall := Vector2(940.0, vp.y - 150.0)   # centred it would start at 75, over the header
	var tp: Vector2 = L._card_spot(vp, tall)
	ok(tp.y >= 96.0 and tp.y + tall.y <= vp.y - 4.0, "F16: a tall lesson card stays below the header and on screen (top %.0f)" % tp.y)
	L.shrink_for_aim()
	await frames(2)
	ok(g.hud.coach_card.visible, "F16: COACH's card comes back when the lesson card shrinks")
	g.hud.hide_coach_card()
	L._set_minimized(false)
	L._set_minimized(true)
	ok(not g.hud.coach_card.visible, "F16: a COACH card that was taken away does not come back with it")
	L.now = null
	L._hide_panel()
	await close(g)

# ---------------------------------------------------------------- F18, F19, Arabic Rules
func f18_f19_rules_store() -> void:
	var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await frames(5)
	menu._store()
	await frames(3)
	var price := Shop.price_of("remove_ads")
	var btns := buttons_with(menu, price)
	var dark: Color = (UI.button("x", "dark").get_theme_stylebox("normal") as StyleBoxFlat).bg_color
	var col = (btns[0].get_theme_stylebox("normal") as StyleBoxFlat).bg_color if btns.size() > 0 else dark
	ok(btns.size() >= 1 and col != dark, "F18: the Remove ads price is not the grey button (%s, %d found)" % [col, btns.size()])
	menu._close()
	await frames(2)
	var keep_char: String = App.character
	App.character = "david"
	menu._profile(false)
	await frames(3)
	var labels: Array = menu.find_children("*", "Label", true, false).map(func(l): return str(l.text))
	ok(labels.has("Character: David") and not labels.any(func(t): return "Mature Man" in t), "F19: the profile shows the character's name only")
	App.character = keep_char
	menu._close()
	await frames(2)
	for lang in ["ar", "en"]:
		App.I18n.apply(lang)
		menu._rules()
		await frames(3)
		var rl: Array = menu._popup.box.find_children("*", "Label", true, false).filter(func(l): return l.autowrap_mode != TextServer.AUTOWRAP_OFF and l.is_visible_in_tree())
		var want := HORIZONTAL_ALIGNMENT_RIGHT if lang == "ar" else HORIZONTAL_ALIGNMENT_LEFT
		ok(rl.size() > 2 and rl.all(func(l): return l.horizontal_alignment == want), "Rules in %s: the text starts at the %s" % [lang, "right" if lang == "ar" else "left"])
		menu._close()
		await frames(2)
	App.I18n.apply("en")
	menu.queue_free()
	await frames(3)

# ---------------------------------------------------------------- F20, F21
func f20_f21_chat() -> void:
	var cc = load("res://scenes/ui/coach_chat.gd").new()
	var host := VBoxContainer.new()
	host.size = Vector2(1000, 400)
	add_child(host)
	cc._log = host
	var row: HBoxContainer = cc._bubble("Backspin", true)
	host.add_child(row)
	await frames(3)
	var card: Control = row.get_child(1)
	ok(card.size.x < 400.0 and card.position.x > 500.0, "F20: a one-word question gets a bubble its own size, on the right (%.0f wide at %.0f)" % [card.size.x, card.position.x])
	var long_row: HBoxContainer = cc._bubble("How do I get the white to come back after it hits the ball when the ball is far away from the pocket?", true)
	host.add_child(long_row)
	await frames(3)
	ok(long_row.get_child(1).size.x <= 1000.0 - 76.0 + 1.0, "F20: a long question still fits the chat (%.0f)" % long_row.get_child(1).size.x)
	# before the chat has a size: its scroll box's width, so a long first question still fits
	var narrow := VBoxContainer.new()
	add_child(narrow)
	cc._log = narrow
	cc._scroll = ScrollContainer.new()
	cc._scroll.size = Vector2(420, 300)
	var early: HBoxContainer = cc._bubble("How do I get the white to come back after it hits the ball when the ball is far away?", true)
	var lbl: Label = early.get_child(1).get_child(0).get_child(0)
	ok(lbl.custom_minimum_size.x <= 420.0 - 76.0 - 36.0, "F20: before the chat is laid out a long question is no wider than the chat (%.0f)" % lbl.custom_minimum_size.x)
	early.free()
	cc._scroll.free()
	narrow.queue_free()
	host.queue_free()
	cc.free()
	var ans: String = preload("res://core/coach_knowledge.gd").answer("how long is the shot clock", "eight", "en")
	var secs := "%d" % int(load("res://scenes/game/game.gd").SHOT_TIME)
	ok(secs in ans, "F21: the clock answer gives its length, %s s (%s)" % [secs, ans])
	for lang in ["es", "ar", "zh", "th"]:
		var d: Dictionary = App.I18n.strings(lang)
		var t := str(d.get(preload("res://core/coach_knowledge.gd").ENTRIES.filter(func(e): return "clock" in e[0])[0][1], ""))
		ok(secs in t, "F21: ... in %s too (%s)" % [lang, t])

# ---------------------------------------------------------------- Turkish capital
func turkish_capital() -> void:
	ok(AI.cap_first("[b]sarı 1[/b] topunu sok.") == "[b]Sarı 1[/b] topunu sok.", "Turkish: the card's first word gets its capital inside the bold")
	App.I18n.apply("tr")
	ok(AI.cap_first("[b]iki[/b]") == "[b]İki[/b]", "Turkish: i becomes İ")
	var g := await open("eight", "practice")
	g.ai.on = true
	g.ai.busy = false
	g.ai.plan = {"kind": "pot", "id": 1, "pot": 1, "aim": g.angle, "tol": .2, "top": 0.0, "side": 0.0, "power": 40.0, "cut": 10.0}
	g.ai.show()
	var t: String = g.hud.coach_text.text
	var first := t.replace("[color=#ffd76a]✦[/color] ", "").replace("[b]", "")
	ok(first.length() > 0 and first[0] == first[0].to_upper() and first[0] != first[0].to_lower(), "Turkish: the COACH card starts with a capital (%s)" % t.left(60))
	g.ai.on = false
	g.ai.plan = null
	App.I18n.apply("en")
	await close(g)
