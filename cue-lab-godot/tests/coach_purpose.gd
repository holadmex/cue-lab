extends "res://tests/coach_replan_matrix.gd"
## COACH says the spin and what it is for, in a few plain words (handoff D, 2026-12-18): "Draw: hit the white low …
## to bring it back for the blue 2.", "Follow: … to roll it on for …", "… so it stops for …". Only where COACH's own
## simulation of the stroke shows the white doing it and the next ball was checked from that finish; otherwise the
## plain stroke line stays, and "so it comes back / rolls on" only where the white does. Real tables on the game
## screen, the stroke then played exactly to see the white really does what the card said; every language.
## Prints COACH_PURPOSE OK.
const BACK := "to bring it back for the"
const ON := "to roll it on for the"
const STOP := "so it stops for the"

func card(g: Node3D) -> String:
	return g.hud.coach_text.get_parsed_text()

## The card's stroke line agrees with what white_motion says the simulated white does.
func card_agrees(g: Node3D, label: String) -> String:
	var p: Dictionary = g.ai.plan
	var m: String = g.ai.white_motion(p)
	var t := card(g)
	var route: Array = p.get("route", [])
	var next_ok: bool = p.get("mode") != "combo" and route.size() > 1 and p.get("next_checked", false) and p.get("next") != null and int(p.next.id) == int(route[1])
	var says := "back" if BACK in t else ("on" if ON in t else ("stop" if STOP in t else ""))
	if next_ok and m != "":
		ok(says == m and not ("Next you play" in t) and g.ai._ball(int(route[1])) in t,
			"%s: the card gives the spin and its purpose for the %s (%s) in one line: %s" % [label, g.ai._ball(int(route[1])), m, t.replace("\n", " / ")])
	else:
		ok(says == "", "%s: no purpose claimed without a checked next ball and a simulated white that does it (motion %s, next %s): %s" % [label, m, next_ok, t.replace("\n", " / ")])
		ok(not ("so it comes back" in t) or m == "back", "%s: \"so it comes back\" only when the simulated white does" % label)
		ok(not ("so it rolls on" in t) or m == "on", "%s: \"so it rolls on\" only when the simulated white does" % label)
	return says

## The plan's stroke exactly as COACH simulated it (play() in the matrix test clamps spin to ±1; COACH may use ±2).
func play_exact(g: Node3D, p: Dictionary) -> void:
	g.angle = float(p.aim)
	g.power = float(p.power)
	g.top = float(p.get("top", 0.0))
	g.side = float(p.get("side", 0.0))
	g._execute_shot()
	var t0 := Time.get_ticks_msec()
	while g.playing and Time.get_ticks_msec() - t0 < 90000:
		await get_tree().process_frame
	ok(not g.playing, "the exact stroke stops rolling (paused %s: background %s, pop-up %s, face-off %s; shot %.1f s long)" % [g._paused(), g.bg_paused, g.modal, g.faceoff_view,
		float(g.shot.get("duration", -1.0)) if g.shot != null else -1.0])
	for i in 3:
		await get_tree().process_frame

## A COACH table: lays it out, turns COACH on, checks the card, and when it gives a draw or follow line plays the
## stroke exactly to see the white really goes that way, clean, with the named next ball still there.
func real_table(g: Node3D, label: String, balls: Dictionary, cue: Vector2, seen: Dictionary, phase := "") -> void:
	var R: float = Phys.R
	lay_out(g, balls, cue)
	if phase != "":
		g.match_state.phase = phase
	coach_on(g)
	if not await plan_ready(g):
		ok(false, "%s: a plan arrives" % label)
		return
	var says := card_agrees(g, label)
	seen[says] = true
	var p: Dictionary = g.ai.plan.duplicate(true)
	ok(p.get("kind") != "pot" or (p.has("white_clean") and p.get("from") is Dictionary and Vector2(p.from.x, p.from.y).distance_to(Vector2(g.cue.x, g.cue.y)) < 0.01),
		"%s: the pot plan says where the white starts and whether its simulated path is clean" % label)
	if p.get("kind") == "pot" and says == "":   # no line: the stroke still played, to check the clean flag against the table
		await play_exact(g, p)
		ok(g.shot != null and bool(p.white_clean) == preload("res://core/coach.gd")._white_clean(g.shot.events),
			"%s: COACH's clean-white flag (%s) is what the white did when played" % [label, p.white_clean])
		await human_again(g)
	elif says == "stop":   # second review: the stop line played too
		var ob = g.objects.filter(func(b): return int(b.id) == int(p.id))[0]
		var c := Vector2(g.cue.x, g.cue.y)
		var d := Vector2.from_angle(deg_to_rad(float(p.aim)))
		var rel := Vector2(ob.x, ob.y) - c
		var gh := c + d * (rel.dot(d) - sqrt(maxf(0.0, 4 * R * R - pow(rel.cross(d), 2))))
		await play_exact(g, p)
		var off := Vector2(g.cue.x, g.cue.y).distance_to(gh)
		ok(off < 2.5 * R, "%s: played exactly, the white really stops by the contact (%.1f away, a ball is %.1f)" % [label, off, 2 * R])
		ok(g.shot != null and p.white_clean and preload("res://core/coach.gd")._white_clean(g.shot.events), "%s: played exactly, the white touched no cushion and no second ball" % label)
		ok(on_table(g, int(p.route[1])), "%s: the ball the line names (%d) is still on the table to play" % [label, int(p.route[1])])
		await human_again(g)
	elif says in ["back", "on"]:
		var ob = g.objects.filter(func(b): return int(b.id) == int(p.id))[0]
		var c := Vector2(g.cue.x, g.cue.y)
		var d := Vector2.from_angle(deg_to_rad(float(p.aim)))
		var rel := Vector2(ob.x, ob.y) - c
		var gh := c + d * (rel.dot(d) - sqrt(maxf(0.0, 4 * R * R - pow(rel.cross(d), 2))))
		await play_exact(g, p)
		var past := (Vector2(g.cue.x, g.cue.y) - gh).dot(d)
		ok((past < -R) if says == "back" else (past > R), "%s: played exactly, the white really goes %s (%.1f from the contact along the line)" % [label, says, past])
		ok(g.shot != null and p.white_clean and preload("res://core/coach.gd")._white_clean(g.shot.events), "%s: played exactly, the white touched no cushion and no second ball" % label)
		ok(on_table(g, int(p.route[1])), "%s: the ball the line names (%d) is still on the table to play" % [label, int(p.route[1])])
		await human_again(g)

## Every literal piece of a translated template (the words between its {slots}) is on the card.
func pieces_shown(tmpl: String, t: String) -> bool:
	for piece in RegEx.create_from_string("\\{[a-z]+\\}").sub(tmpl, "\u0001", true).split("\u0001"):
		if piece.strip_edges() != "" and not (piece.strip_edges() in t):
			return false
	return true

func _ready() -> void:
	var W: float = Phys.W
	var H: float = Phys.H
	var R: float = Phys.R
	var g := await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	await human_again(g)
	# 1. white_motion on the plan's own finish: behind the contact, past it, by it, and a cut (no line to speak of)
	lay_out(g, {1: Vector2(112, 14), 2: Vector2(150, 92)}, Vector2(112, 40))
	var ghost := Vector2(112, 14 + 2 * R)
	var base := {"kind": "pot", "id": 1, "pot": 1, "aim": -90.0, "cut": 0.0, "white_clean": true}
	ok(g.ai.white_motion(base.merged({"top": -1.0, "finish": {"x": 112.0, "y": ghost.y + 8 * R}})) == "back", "a low hit, the white finishing well behind the contact: back")
	ok(g.ai.white_motion(base.merged({"top": -1.0, "finish": {"x": 112.0 + R * .5, "y": ghost.y + R}})) == "stop", "the white finishing by the contact: it stopped")
	ok(g.ai.white_motion(base.merged({"top": 1.0, "finish": {"x": 112.0, "y": ghost.y + 8 * R}})) == "", "a high hit with the white finishing behind: no claim (the spin did not do it)")
	ok(g.ai.white_motion(base.merged({"top": -1.0, "cut": 40.0, "finish": {"x": 112.0, "y": ghost.y + 8 * R}}, true)) == "", "a 40 degree cut: no claim about back or on")
	var back := base.merged({"top": -1.0, "finish": {"x": 112.0, "y": ghost.y + 8 * R}})
	ok(g.ai.white_motion(back.merged({"white_clean": false}, true)) == "", "the simulated white touched a cushion or a second ball: no claim")
	var unsaid := back.duplicate()
	unsaid.erase("white_clean")
	ok(g.ai.white_motion(unsaid) == "", "a plan that does not say whether the white's path was clean: no claim (second review)")
	ok(g.ai.white_motion(base.merged({"top": -1.0, "finish": {"x": 112.0 + 10 * R, "y": ghost.y + 2 * R}})) == "", "a low hit, the white going mostly sideways: no \"bring it back\" (second review)")
	ok(g.ai.white_motion(base.merged({"top": 0.0, "finish": {"x": 112.0, "y": ghost.y + 3 * R}})) == "", "a centre hit, the white 3 balls' width from the contact: not \"stops\" (second review)")
	# moved since the plan was made: the plan's own start counts
	g.cue = {"x": 150.0, "y": 40.0, "id": 0, "active": true}   # and off the line: the contact point would move with it
	ok(g.ai.white_motion(base.merged({"top": -1.0, "from": {"x": 112.0, "y": 40.0}, "finish": {"x": 112.0 + R * .5, "y": ghost.y + R}})) == "stop",
		"the white's start is the plan's own, not where the white is now")
	g.cue = {"x": 112.0, "y": 40.0, "id": 0, "active": true}
	ok(g.ai.white_motion(base.merged({"top": 1.0, "finish": {"x": 112.0 + 7 * R, "y": ghost.y - 3 * R}})) == "", "a high hit, the white going mostly sideways: no \"roll it on\"")
	var C = preload("res://core/coach.gd")
	var hit1 := {"type": "contact", "balls": [0, 1]}
	ok(C._white_clean([hit1]) and not C._white_clean([]) and not C._white_clean([hit1, {"type": "rail", "ball": 0}])
		and not C._white_clean([{"type": "rail", "ball": 0}, hit1]) and not C._white_clean([hit1, {"type": "contact", "balls": [2, 0]}])
		and not C._white_clean([hit1, {"type": "scratch", "ball": 0}]) and C._white_clean([hit1, {"type": "rail", "ball": 1}, {"type": "contact", "balls": [1, 2]}]),
		"the clean-white test: one contact, then no white cushion, second white contact or scratch (other balls may)")
	lay_out(g, {1: Vector2(112, 50), 2: Vector2(70, 14)}, Vector2(112, 85))
	ok(g.ai.white_motion({"kind": "pot", "id": 1, "pot": 1, "aim": -90.0, "cut": 0.0, "white_clean": true, "top": 1.0, "finish": {"x": 112.0, "y": 50.0 - 2 * R - 6 * R}}) == "on",
		"a high hit, the white finishing well past the contact along the line: on")
	# 2. real tables: draw, follow, stop, and a follow whose next ball was not checked
	var seen := {}
	var lays := [
		["draw", {1: Vector2(112, 14), 2: Vector2(150, 92)}, Vector2(112, 40)],
		["draw 2", {1: Vector2(112, 14), 2: Vector2(80, 24)}, Vector2(112, 30)],
		["follow", {1: Vector2(112, 50), 2: Vector2(70, 14)}, Vector2(112, 85)],
		["stop", {1: Vector2(40, 40), 2: Vector2(30, 70)}, Vector2(60, 60)],
		["follow, next not checked", {1: Vector2(190, 20), 2: Vector2(214, 60)}, Vector2(150, 60)],
		["a cut", {1: Vector2(190, 90), 2: Vector2(160, 100)}, Vector2(170, 70)],
	]
	for L in lays:
		await real_table(g, L[0], L[1], L[2], seen)
	ok(seen.has("back") and seen.has("on") and seen.has("stop"), "the real tables gave a draw, a follow and a stop purpose line %s" % [seen.keys()])
	# 3. every language, every purpose line: hand-made plans (as i18n_check's) on tables where each one holds
	var I18n := preload("res://core/i18n.gd")
	var hand := [
		["back", {1: Vector2(112, 14), 2: Vector2(150, 92)}, Vector2(112, 40), {"aim": -90.0, "top": -1.0, "power": 80.0, "finish": {"x": 112.0, "y": ghost.y + 8 * R}}],
		["stop", {1: Vector2(112, 14), 2: Vector2(150, 92)}, Vector2(112, 40), {"aim": -90.0, "top": -0.4, "finish": {"x": 112.0 + R * .5, "y": ghost.y + R}}],
		["on", {1: Vector2(112, 50), 2: Vector2(70, 14)}, Vector2(112, 85), {"aim": -90.0, "top": 1.0, "finish": {"x": 112.0, "y": 50.0 - 8 * R}}],
	]
	var bad := []
	for hcase in hand:
		lay_out(g, hcase[1], hcase[2])
		g.ai.set_on(false)
		g.ai.on = true
		g.ai.busy = false
		var plan := {"kind": "pot", "id": 1, "pot": 1, "cut": 0.0, "power": 60.0, "side": 0.0, "route": [1, 2], "next": {"id": 2},
			"next_checked": true, "white_clean": true, "from": g.cue.duplicate()}.merged(hcase[3], true)
		g.ai.plan = plan
		g.ai.show()
		ok(g.ai.white_motion(plan) == hcase[0] and card_agrees(g, "hand-made %s" % hcase[0]) == hcase[0], "hand-made %s plan: the English card gives the %s line" % [hcase[0], hcase[0]])
		var en_line := ({"back": BACK, "on": ON, "stop": STOP} as Dictionary)[hcase[0]] as String
		for lang in I18n.LANGS:
			if lang == "en":
				continue
			I18n.apply(lang)
			g.ai.show()
			var tmpl := str(I18n.strings(lang).get(g.ai.PURPOSE[hcase[0]], ""))
			var t := card(g)
			var line: String = t.split("\n")[1] if t.count("\n") >= 1 else t
			var cut_at := maxi(line.find(": "), line.find("："))
			var after := line.substr(cut_at + (2 if line.find(": ") == cut_at else 1), 1) if cut_at >= 0 else line.substr(0, 1)
			var cased := after.to_upper() != after.to_lower()
			var case_ok := (not cased) or ((after == after.to_lower()) if hcase[0] != "stop" else (after == after.to_upper()))
			if tmpl == "" or not pieces_shown(tmpl, t) or en_line in t or not (g.ai._ball(2) in t) or not case_ok:
				bad.append("%s %s: %s" % [lang, hcase[0], t.replace("\n", " / ")])
		I18n.apply("en")
	ok(bad.is_empty(), "the draw, follow and stop lines read in every language %s" % [bad.slice(0, 3)])
	# the next ball not checked from the finish, or a different ball next: the stroke line only, never a purpose
	lay_out(g, hand[0][1], hand[0][2])
	for other in [{"next_checked": false}, {"next": {"id": 5}}, {"mode": "combo"}]:
		g.ai.plan = {"kind": "pot", "id": 1, "pot": 1, "cut": 0.0, "power": 60.0, "side": 0.0, "route": [1, 2], "next": {"id": 2},
			"next_checked": true, "white_clean": true, "from": g.cue.duplicate()}.merged(hand[0][3], true).merged(other, true)
		g.ai.show()
		ok(card_agrees(g, "hand-made back, %s" % [other]) == "" and g.ai.white_motion(g.ai.plan) == "back", "hand-made back, %s: no purpose line" % [other])
	# 4. snooker: a red with the colours on their spots, the card and the white agree there too
	g = await game({"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"})
	await human_again(g)
	# as when the computer's break fouls on a slow machine: the player's "After foul" choice is open over the table
	g.match_state.foulChoice = true
	g._open_rule_choice()
	ok(g.modal != null and g._paused(), "the computer fouled: the player's choice is open and the table waits")
	var spots: Dictionary = Rules.snooker_spots()
	var sn := {}
	for id in spots:
		sn[int(id)] = Vector2(spots[id].x, spots[id].y)
	sn[1] = Vector2(Phys.W * .62, Phys.H * .3)
	await real_table(g, "snooker red", sn, Vector2(Phys.W * .4, Phys.H * .5), seen, "red")
	print("COACH_PURPOSE %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)
