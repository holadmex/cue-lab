extends Node
## COACH after a shot that was not played as shown (handoff C 2026-12-18): it plans again from the table as it really
## is, never from the finish it predicted. Real shots on the game screen with the plan's stroke played exactly and
## with aim, power, draw/follow and side errors, a miss and a foul, in 8-ball and snooker (red -> colour -> respot).
## After every shot: the plan shown is for the table as it stands (same key), its ball is legal and on the table;
## when the turn passes, COACH shows nothing for the opponent's visit and plans again by itself when the turn comes
## back, from the table the opponent left (ball in hand included); when the "2" shown last shot is not the next ball
## after all, the card says why. Also: no return after the last COACH shot, after switching COACH off, or once the
## frame is over. Prints COACH_REPLAN_MATRIX OK.
var fails := 0
const HARDER := "is harder from where the white stopped."   # the white stopped off the finish shown
const NEUTRAL := "is harder than it looked from here."        # it stopped on it: COACH just sees the next ball better

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func game(launch: Dictionary) -> Node3D:
	for c in get_children():
		c.queue_free()
	await get_tree().process_frame
	preload("res://scenes/game/game.gd").no_intro = true
	App.launch = launch
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	g.bg_paused = false
	return g

## Only the listed balls on the table, the white at `cue`, the human to play an open table (no break).
func lay_out(g: Node3D, balls: Dictionary, cue: Vector2) -> void:
	# the computer fouled (on a slow machine its break can): "After foul" waits for the player and pauses the table, so
	# a stroke played under it would never roll (round 35's CI run and a snooker hang). The player takes the shot.
	if g.modal != null:
		g._close_modal()
	var m: Dictionary = g.match_state
	m.turn = "human"
	m.breaking = false
	m.ballInHand = false
	m.placement = null   # the opening "white behind the head string" belongs to the break only
	m.groups = null if g.game == "eight" else m.get("groups")
	m.erase("foul")
	m.winner = null
	for b in g.objects:
		var at = balls.get(int(b.id))
		b.active = at != null
		if at != null:
			b.x = at.x
			b.y = at.y
	g.cue = {"x": cue.x, "y": cue.y, "id": 0, "active": true}
	g._place_balls()
	g._sync_hud()

## COACH on with `credits` shots; `shown`: the route of the plan shown when the last shot was played.
func coach_on(g: Node3D, credits := 99, shown := [], finish = null) -> void:
	g.ai.credits = credits
	g.ai.armed = false
	g.ai.set_on(false)   # (clears the last plan's route)
	if not shown.is_empty():
		g.ai._shown_route = shown
		g.ai._shown_finish = finish
		g.ai._shown_seq = g.shots
	g.ai.set_on(true)

## Waits for a finished plan made for the table as it is now.
func plan_ready(g: Node3D, max_s := 40.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < max_s * 1000.0:
		await get_tree().process_frame
		if g.ai.on and not g.ai.busy and g.ai.plan != null and g.ai._polish == null and g.ai.plan_for == g.ai.key() and not g.playing:
			return true
	return false

## Plays a stroke as the controls would and waits until the balls stop and the referee has ruled.
func play(g: Node3D, angle: float, power: float, top: float, side: float) -> void:
	g.angle = angle
	g.power = clampf(power, 3.0, 100.0)
	g.top = clampf(top, -1.0, 1.0)
	g.side = clampf(side, -1.0, 1.0)
	g._execute_shot()
	var t0 := Time.get_ticks_msec()
	while g.playing:
		await get_tree().process_frame
		if Time.get_ticks_msec() - t0 > 90000:   # a shot never ending is a failure said by name, not a hung run
			ok(false, "a shot still rolling after 90 s (paused %s: background %s, pop-up %s, face-off %s)" % [g._paused(), g.bg_paused, g.modal, g.faceoff_view])
			break
	for i in 3:
		await get_tree().process_frame

## Waits until the human is to play again (the computer's visit over) or the frame is over.
func human_again(g: Node3D, max_s := 240.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < max_s * 1000.0:
		await get_tree().process_frame
		if g.match_state.get("winner") != null:
			return false
		if g.match_state.get("turn") == "human" and not g.playing and not g.thinking:
			return true
	return false

func legal_now(g: Node3D) -> Array:
	return Rules.legal_targets(g.match_state, g.objects, "human")

func on_table(g: Node3D, id: int) -> bool:
	return g.objects.any(func(b): return int(b.id) == id and b.get("active", true) != false)

## The plan on screen is for this table: its key, a legal ball still on the table, its card up.
func check_plan(g: Node3D, label: String) -> void:
	var p: Dictionary = g.ai.plan
	ok(g.ai.plan_for == g.ai.key(), "%s: the plan is for the table as it stands" % label)
	if p.get("kind") in ["pot", "kick", "safety"]:
		var target := int(p.get("pot", p.id)) if p.kind == "pot" else int(p.id)
		ok(on_table(g, int(p.id)) and on_table(g, target) and int(p.id) in legal_now(g),
			"%s: COACH's ball (%s %d, pot %d) is on the table and legal %s" % [label, p.kind, int(p.id), target, legal_now(g)])
		var route: Array = p.get("route", [])
		ok(route.all(func(id): return on_table(g, int(id))), "%s: every ball of the route %s is on the table" % [label, route])
	ok(g.hud.coach_card.visible and not ("thinking" in g.hud.coach_text.text), "%s: the COACH card is up with the plan" % label)

## One coached shot from the same layout with `err` applied to the plan's stroke, then what COACH does next.
func one_case(g: Node3D, balls: Dictionary, cue: Vector2, label: String, err: Dictionary) -> Dictionary:
	lay_out(g, balls, cue)
	coach_on(g)
	if not await plan_ready(g):
		ok(false, "%s: a plan arrives" % label)
		return {}
	var p: Dictionary = g.ai.plan.duplicate(true)
	check_plan(g, label + " (before)")
	var route: Array = p.get("route", []).duplicate()
	var base_side := float(p.get("side", 0.0))
	await play(g, float(p.get("aim", 0.0)) + float(err.get("aim", 0.0)), float(p.get("power", 40.0)) * float(err.get("power", 1.0)),
		float(p.get("top", 0.0)) + float(err.get("top", 0.0)), (-base_side if absf(base_side) > .2 else .6) if err.get("wrong_side", false) else base_side)
	var potted: bool = p.get("kind") == "pot" and not on_table(g, int(p.get("pot", p.id)))
	if OS.get_environment("REPLAN_DEBUG") != "":
		print("DBG %s kind=" % p.get("kind") + "%s plan aim=%.3f power=%.2f top=%.2f side=%.2f pot=%s pocket=%s | shot aim=%.3f power=%.2f top=%.2f side=%.2f | events %s | foul %s turn %s" % [label, float(p.get("aim", 0)), float(p.get("power", 0)), float(p.get("top", 0)), float(p.get("side", 0)), p.get("pot"), p.get("pocket"),
			g.shot.get("aim", 0.0), g.power, g.top, g.side, g.shot.events.filter(func(e): return e.type in ["pot", "scratch", "contact"]).map(func(e): return [e.type, e.get("ball", e.get("balls")), e.get("pocket")]).slice(0, 6), g.match_state.get("foul"), g.match_state.get("turn")])
	var res := {"plan": p, "potted": potted}
	if g.match_state.get("winner") != null:
		ok(not g.ai.on and not g.ai.armed, "%s: the frame is over: COACH is off and does not come back" % label)
		return res
	if g.match_state.get("turn") == "human":
		ok(await plan_ready(g), "%s: COACH plans again for the next shot (potted %s)" % [label, potted])
		if g.ai.plan == null:
			return res
		check_plan(g, label + " (after)")
		var np: Dictionary = g.ai.plan
		var old2 := int(route[1]) if route.size() > 1 else -1
		var kept_two: bool = old2 >= 0 and potted and on_table(g, old2) and not g.match_state.get("ballInHand", false)
		var moved: bool = kept_two and np.get("kind") == "pot" and int(np.get("pot", np.id)) != old2 and int(np.id) != old2 and old2 in legal_now(g)
		var card: String = g.hud.coach_text.text
		if moved:
			var off_finish: bool = p.get("finish") is Dictionary and Vector2(g.cue.x - p.finish.x, g.cue.y - p.finish.y).length() > Phys.R * 2.0
			ok(int(np.get("changed_from", -1)) == old2 and (HARDER if off_finish else NEUTRAL) in card,
				"%s: the shown \"2\" (%d) is not the next ball: the card says why, the white %s the finish shown (%s)" % [label, old2, "off" if off_finish else "on", card.replace("\n", " / ")])
		else:
			ok(not np.has("changed_from") and not (HARDER in card) and not (NEUTRAL in card), "%s: no change of ball explained when there is none (next %s, shown 2 %d)" % [label, np.get("pot", np.get("id")), old2])
		res.moved = moved
		return res
	# the turn passed: nothing for the opponent's visit, and back by itself on the next turn
	ok(not g.ai.on and g.ai.armed and g.ai.plan == null, "%s: the turn passed: no advice during the computer's visit, COACH waits for the next turn" % label)
	var after_miss: Array = g.objects.duplicate(true)
	var back := await human_again(g)
	if not back:
		if g.match_state.get("winner") == null:   # not a win: the visit outlasted the wait (a slow machine), said as such
			ok(false, "%s: the computer's visit was still going after 240 s" % label)
			return res
		for i in 3:   # the game's next frames see the win (its own frame ended on the last ball stopping)
			await get_tree().process_frame
		ok(not g.ai.on and not g.ai.armed, "%s: the computer won the frame: COACH stays off and is not waiting" % label)
		return res
	ok(await plan_ready(g), "%s: the turn is back: COACH plans again by itself (ball in hand %s)" % [label, g.match_state.get("ballInHand", false)])
	if g.ai.plan != null:
		check_plan(g, label + " (turn back)")
		var cpu_moved := false
		for b in after_miss:
			var now = g.objects.filter(func(o): return int(o.id) == int(b.id))
			if now.size() and (absf(float(now[0].x) - float(b.x)) > .01 or absf(float(now[0].y) - float(b.y)) > .01 or now[0].get("active", true) != b.get("active", true)):
				cpu_moved = true
		res.cpu_moved = cpu_moved
	res.turn_back = true
	return res

func _ready() -> void:
	seed(35)
	var W: float = Phys.W
	var H: float = Phys.H
	# 1. 8-ball, open table: a spread layout with several pots and a "2"
	var g := await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	var eight := {1: Vector2(W * .72, H * .25), 3: Vector2(W * .55, H * .72), 5: Vector2(W * .28, H * .3), 10: Vector2(W * .83, H * .78),
		12: Vector2(W * .4, H * .5), 8: Vector2(W * .9, H * .5), 14: Vector2(W * .15, H * .8)}
	var start := Vector2(W * .5, H * .45)
	var errs := [["exact", {}], ["aim +0.5 deg", {"aim": .5}], ["aim -0.5 deg", {"aim": -.5}], ["aim +2 deg", {"aim": 2.0}],
		["power x0.75", {"power": .75}], ["power x1.3", {"power": 1.3}], ["more follow", {"top": .5}], ["more draw", {"top": -.5}],
		["wrong side", {"wrong_side": true}], ["missed every ball (foul)", {"aim": 180.0}]]
	var seen := {"turn_back": 0, "kept": 0, "cpu_moved": 0, "bih": 0}
	for e in errs:
		if OS.get_environment("REPLAN_ONLY") != "" and not (e[0] in OS.get_environment("REPLAN_ONLY").split(",")):
			continue
		if OS.get_environment("REPLAN_LOOP") != "" and not (e[0] in OS.get_environment("REPLAN_LOOP").split(",")):
			continue   # (a shorter matrix for planted-mistake runs; the rest of the test unchanged)
		var r := await one_case(g, eight, start, "8-ball " + e[0], e[1])
		if r.get("turn_back", false):
			seen.turn_back += 1
			if g.match_state.get("ballInHand", false):
				seen.bih += 1
		if r.get("cpu_moved", false):
			seen.cpu_moved += 1
		if r.get("potted", false):
			seen.kept += 1
	if OS.get_environment("REPLAN_ONLY") != "":
		get_tree().quit(0)
		return
	if OS.get_environment("REPLAN_LOOP") == "":
		ok(seen.kept >= 3 and seen.turn_back >= 2 and seen.cpu_moved >= 1, "8-ball: the matrix covered pots kept and turns lost and won back after the computer moved balls %s" % [seen])
	# 2. the "2" shown last shot can no longer be potted from where the white stopped: COACH picks another and says why
	# (the "1" of the last plan went in; its "2", the 9, sits on the far short cushion behind three balls)
	var R: float = Phys.R
	lay_out(g, {5: Vector2(W * .3, H * .2), 12: Vector2(W * .2, H * .75), 9: Vector2(W - R * 1.2, H * .5),
		2: Vector2(W - R * 3.6, H * .5), 4: Vector2(W - R * 3.2, H * .5 - R * 2.3), 6: Vector2(W - R * 3.2, H * .5 + R * 2.3)}, Vector2(W * .45, H * .5))
	coach_on(g, 99, [1, 9], {"x": W * .8, "y": H * .3})   # the white was to stop far from where it is
	ok(await plan_ready(g), "changed 2: a plan arrives")
	if g.ai.plan != null:
		var np: Dictionary = g.ai.plan
		ok(np.get("kind") == "pot" and int(np.get("pot", -1)) != 9 and int(np.get("changed_from", -1)) == 9 and HARDER in g.hud.coach_text.text,
			"changed 2: the 9 cannot be played, COACH picks the %s and the card says the 9 is harder from here (%s)" % [np.get("pot"), g.hud.coach_text.text.replace("\n", " / ")])
		# the reason in every language
		var I18n := preload("res://core/i18n.gd")
		var untranslated := []
		for lang in I18n.LANGS:
			if lang == "en":
				continue
			I18n.apply(lang)
			g.ai.show()
			var want := str(I18n.strings(lang).get("The {ball} is harder from where the white stopped.", "")).replace("{ball}", g.ai._ball(9))
			if want == "" or not (want in g.hud.coach_text.text) or HARDER in g.hud.coach_text.text:
				untranslated.append(lang)
		I18n.apply("en")
		g.ai.show()
		ok(untranslated.is_empty(), "changed 2: the reason reads in every language %s" % [untranslated])
	# the white stopped on the finish shown, yet the "2" lost out: no blame on the white
	lay_out(g, {5: Vector2(W * .3, H * .2), 12: Vector2(W * .2, H * .75), 9: Vector2(W - R * 1.2, H * .5),
		2: Vector2(W - R * 3.6, H * .5), 4: Vector2(W - R * 3.2, H * .5 - R * 2.3), 6: Vector2(W - R * 3.2, H * .5 + R * 2.3)}, Vector2(W * .45, H * .5))
	coach_on(g, 99, [1, 9], {"x": W * .45 + 1.0, "y": H * .5})
	if await plan_ready(g):
		var card_n: String = g.hud.coach_text.text
		ok(int(g.ai.plan.get("changed_from", -1)) == 9 and NEUTRAL in card_n and not (HARDER in card_n),
			"white on the finish shown: the card says the 9 is harder than it looked, not that the white stopped wrong (%s)" % card_n.replace("\n", " / "))
	# a "2" no longer legal (the player's group is the solids now): nothing to explain
	lay_out(g, {5: Vector2(W * .3, H * .2), 12: Vector2(W * .2, H * .75), 9: Vector2(W - R * 1.2, H * .5)}, Vector2(W * .45, H * .5))
	g.match_state.groups = {"human": "solids", "cpu": "stripes"}
	coach_on(g, 99, [1, 9], {"x": W * .8, "y": H * .3})
	if await plan_ready(g):
		ok(not g.ai.plan.has("changed_from") and not (HARDER in g.hud.coach_text.text), "the shown 2 is not a legal ball now: no change explained (pot %s)" % g.ai.plan.get("pot"))
	g.match_state.groups = null
	# waiting for the next turn shows on the COACH button, and one tap stops it coming back
	lay_out(g, eight, start)
	coach_on(g)
	if await plan_ready(g):
		g.ai.set_on(false)
		g.ai.armed = true
		g.match_state.foulChoice = true   # the after-foul choice is up: COACH waits for it
		for i in 20:
			await get_tree().process_frame
		ok(not g.ai.on and g.ai.armed and g.hud.coach_button.button_pressed, "after-foul choice up: COACH waits (button shows it is coming back)")
		g.match_state.foulChoice = false
		g.modal = Control.new()   # any pop-up over the table
		for i in 20:
			await get_tree().process_frame
		ok(not g.ai.on and g.ai.armed, "a pop-up over the table: COACH waits")
		g.modal.free()
		g.modal = null
		g.hud.coach_button.button_pressed = false   # the player taps it off before the turn is theirs to plan
		for i in 20:
			await get_tree().process_frame
		ok(not g.ai.on and not g.ai.armed and not g.hud.coach_button.button_pressed, "tapped off while waiting: COACH does not come back")
		g.ai.armed = true
		for i in 20:
			await get_tree().process_frame
		ok(g.ai.on, "nothing over the table: COACH starts by itself")
	# the shown "2" played anyway, as the first ball of a combo (the 3 knocks the 2 into the corner): not a change of
	# ball, nothing to explain (first review R35; Opus)
	var R3: float = Phys.R
	lay_out(g, {2: Vector2(R3 * 3.2, R3 * 1.05), 3: Vector2(R3 * 5.25, R3 * 1.05)}, Vector2(W * .45, R3 * 1.3))
	coach_on(g, 99, [1, 3])
	ok(await plan_ready(g), "combo off the 2: a plan arrives")
	if g.ai.plan != null:
		var cp: Dictionary = g.ai.plan
		ok(cp.get("mode") == "combo" and int(cp.id) == 3 and int(cp.get("pot", -1)) == 2, "combo off the 2: COACH plays the 3 into the 2 (%s %s off %s)" % [cp.get("mode"), cp.get("pot"), cp.get("id")])
		ok(not cp.has("changed_from") and not (HARDER in g.hud.coach_text.text) and not (NEUTRAL in g.hud.coach_text.text),
			"combo off the 2: the 2 is still played, no change explained (%s)" % g.hud.coach_text.text.left(120).replace("\n", " / "))
	# ...and the same "2" still the best ball: kept, nothing to explain
	# (the 9 straight into the corner from the white)
	lay_out(g, {9: Vector2(W * .8, H * .2), 12: Vector2(W * .2, H * .8)}, Vector2(W * .6, H * .4))
	coach_on(g, 99, [1, 9])
	ok(await plan_ready(g), "kept 2: a plan arrives")
	if g.ai.plan != null:
		var np2: Dictionary = g.ai.plan
		ok(int(np2.get("pot", -1)) == 9 and not np2.has("changed_from") and not (HARDER in g.hud.coach_text.text),
			"kept 2: the 9 is still the ball, no change explained (pot %s)" % np2.get("pot"))
	# a walkthrough demo passing the turn on its own table: COACH does not wait to come back (second review R35)
	lay_out(g, eight, start)
	coach_on(g)
	if await plan_ready(g):
		g.demo = true
		g.match_state.turn = "cpu"
		for i in 3:
			await get_tree().process_frame
		ok(not g.ai.on and not g.ai.armed, "a walkthrough demo passes the turn: COACH does not wait to come back")
		g.match_state.turn = "human"
		g.demo = false
		for i in 3:
			await get_tree().process_frame
		ok(not g.ai.on, "...and the player's own table after the demo: COACH stays off")
	# the turn comes back with ball in hand (the computer fouled): COACH starts by itself and plans for it
	lay_out(g, eight, start)
	g.match_state.ballInHand = true
	g.ai.credits = 99
	g.ai.set_on(false)
	g.ai.armed = true
	ok(await plan_ready(g), "ball in hand on the turn back: COACH starts by itself and plans")
	if g.ai.plan != null:
		check_plan(g, "ball in hand on the turn back")
		ok(g.ai.key() == g.ai.plan_for and g.match_state.ballInHand, "ball in hand on the turn back: the plan is for the ball-in-hand table")
	# 3. no return after the last COACH shot, after switching COACH off, or once the frame is over
	lay_out(g, eight, start)
	coach_on(g, 1)
	if await plan_ready(g):
		var p: Dictionary = g.ai.plan
		await play(g, float(p.aim) + 180.0, float(p.power), 0.0, 0.0)
		ok(not g.ai.on and not g.ai.armed and g.ai.credits == 0, "last COACH shot missed: COACH does not come back on its own (no shots left)")
	lay_out(g, eight, start)
	coach_on(g)
	if await plan_ready(g):
		g.ai.press(false)
		var p2: Dictionary = {"aim": g.angle}
		await play(g, float(p2.aim) + 180.0, 40.0, 0.0, 0.0)
		ok(not g.ai.on and not g.ai.armed, "switched off by the player, then missed: COACH stays off")
	lay_out(g, eight, start)
	coach_on(g)
	if await plan_ready(g):
		g.match_state.winner = "cpu"
		await get_tree().process_frame
		await get_tree().process_frame
		ok(not g.ai.on and not g.ai.armed, "the frame ended on the player's turn: COACH is off and not waiting to come back")
		g.match_state.winner = null
	# Clear Table (no referee, no rules to ask whether the "2" is legal): COACH takes another ball, nothing to explain,
	# and the explanation never reads rules that are not there (first review R35)
	g = await game({"game": "empty", "mode": "practice", "level": "medium", "cue": "oak"})
	for id in [1, 9]:
		g._tray_add(id)
	for b in g.objects:
		var at: Vector2 = {1: Vector2(W - Phys.R * 2.2, Phys.R * 2.2), 9: Vector2(W * .5, H * .5)}[int(b.id)]
		b.x = at.x
		b.y = at.y
	g.cue = {"x": W * .78, "y": H * .25, "id": 0, "active": true}
	g._place_balls()
	coach_on(g, 99, [5, 9])
	ok(g.free_table and await plan_ready(g), "Clear Table: a plan arrives")
	if g.ai.plan != null:
		var fp: Dictionary = g.ai.plan
		ok(int(fp.get("pot", fp.get("id", -1))) == 1 and not fp.has("changed_from") and not (HARDER in g.hud.coach_text.text) and not (NEUTRAL in g.hud.coach_text.text),
			"Clear Table: the hanging 1 planned, no change of ball explained (pot %s)" % fp.get("pot"))
	# UK Red & Yellow: the shown "2" was a red, COACH now picks another red: the same name, nothing to explain
	g = await game({"game": "uk", "mode": "cpu", "level": "medium", "cue": "oak"})
	await human_again(g)
	var R2: float = Phys.R
	lay_out(g, {2: Vector2(W * .3, H * .2), 12: Vector2(W * .2, H * .75), 5: Vector2(W - R2 * 1.2, H * .5),
		3: Vector2(W - R2 * 3.6, H * .5), 4: Vector2(W - R2 * 3.2, H * .5 - R2 * 2.3), 6: Vector2(W - R2 * 3.2, H * .5 + R2 * 2.3)}, Vector2(W * .45, H * .5))
	coach_on(g, 99, [1, 5], {"x": W * .8, "y": H * .3})
	if await plan_ready(g):
		var pu := int(g.ai.plan.get("pot", -1))
		ok(not g.ai.plan.has("changed_from") or g.ai.ball_name(pu) != g.ai.ball_name(5),
			"UK: a red for a red: no \"the red is harder\" (pot %d %s, card %s)" % [pu, g.ai.ball_name(pu), g.hud.coach_text.text.replace("\n", " / ")])
		ok(not (g.ai.ball_name(pu) == "red" and (HARDER in g.hud.coach_text.text or NEUTRAL in g.hud.coach_text.text)), "UK: the card never says the red is harder when it pots a red")
	# leaving the game while COACH's fine pass still runs: every search stops, nothing reads the closed table
	lay_out(g, {2: Vector2(W * .3, H * .2), 12: Vector2(W * .2, H * .75), 9: Vector2(W * .6, H * .3)}, Vector2(W * .45, H * .5))
	coach_on(g)
	var t_wait := Time.get_ticks_msec()
	while g.ai._polish == null and Time.get_ticks_msec() - t_wait < 15000:
		await get_tree().process_frame
	var old_ai = g.ai
	var old_polish = old_ai._polish
	if old_polish == null:
		ok(false, "leaving mid-plan: the fine pass was not seen running")
	else:
		g = await game({"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"})
		await get_tree().create_timer(1.0).timeout
		ok(old_polish.stop and not old_ai.on and old_ai._polish == null, "left the game mid-plan: COACH's fine pass stopped with it")
	# 4. snooker: red -> colour -> the colour back on its spot -> red, a plan for each real table
	if g.game != "snooker":
		g = await game({"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"})
	await human_again(g)   # the computer breaks this frame: its break played out before the table is laid out
	var spots: Dictionary = Rules.snooker_spots()
	var sn := {}
	for id in spots:
		sn[int(id)] = Vector2(spots[id].x, spots[id].y)
	sn[1] = Vector2(W * .62, H * .3)
	sn[2] = Vector2(W * .55, H * .74)
	sn[3] = Vector2(W * .8, H * .58)
	var steps := []
	lay_out(g, sn, Vector2(W * .4, H * .5))
	g.match_state.phase = "red"
	coach_on(g)
	for step in 3:
		if not await plan_ready(g):
			ok(false, "snooker step %d: a plan arrives" % step)
			break
		var phase: String = str(g.match_state.phase)
		var p: Dictionary = g.ai.plan
		check_plan(g, "snooker %s" % phase)
		if p.get("kind") == "pot":
			var pot := int(p.get("pot", p.id))
			ok((pot <= 15) == (phase == "red"), "snooker %s: COACH pots a %s (%d)" % [phase, "red" if phase == "red" else "colour", pot])
		await play(g, float(p.get("aim", 0.0)), float(p.get("power", 40.0)), float(p.get("top", 0.0)), float(p.get("side", 0.0)))
		steps.append([phase, g.match_state.get("turn")])
		if g.match_state.get("turn") != "human":
			break
		if phase == "colour" and p.get("kind") == "pot":
			var cid := int(p.get("pot", p.id))
			var spot_ok: bool = on_table(g, cid) and Vector2(g.objects.filter(func(b): return int(b.id) == cid)[0].x, g.objects.filter(func(b): return int(b.id) == cid)[0].y).distance_to(sn[cid]) < 1.0
			ok(spot_ok, "snooker: the potted colour %d is back on its spot while reds remain" % cid)
	ok(steps.size() >= 2 and steps[0][0] == "red" and steps[1][0] == "colour", "snooker: COACH planned the red, then the colour, from the real tables %s" % [steps])
	print("COACH_REPLAN_MATRIX %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)
