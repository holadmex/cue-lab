extends "res://tests/coach_replan_matrix.gd"
## The COACH card keeps clear of what the shot needs to be seen (handoff D: captions away from pockets and aim
## markers): the pocket the ball goes into, the ball, the next ball and the white. The card is wider than the rail
## half it docks on, so the check is its real box on the screen. On every table where one of its four rail spots
## leaves all of them clear, the card shown does too. The draw table where it sat on the top middle pocket (round 37
## preview), seeded random 8-ball and snooker tables, in English and Thai (a taller, wider card).
## Prints COACH_CARD_CLEAR OK.

func keep_points(g: Node3D, p: Dictionary) -> Array:
	var pts := []
	if p.get("pocket") != null:
		var pk := Guide._pocket(int(p.pocket))
		pts.append(g.cam.unproject_position(Vector3(pk[0], 0, pk[1])))
	var ids := [int(p.id)]
	if p.get("pot") != null:
		ids.append(int(p.pot))
	if p.get("next") is Dictionary:
		ids.append(int(p.next.id))
	for b in g.objects:
		if b.get("active", true) != false and int(b.id) in ids:
			pts.append(g.cam.unproject_position(Vector3(b.x, 0, b.y)))
	pts.append(g.cam.unproject_position(Vector3(g.cue.x, 0, g.cue.y)))
	if p.get("kind") == "kick":   # HIT CUSHION HERE (second review)
		pts.append(g.cam.unproject_position(Vector3(p.path[1].x, 0, p.path[1].y)))
		return pts
	var R: float = Phys.R   # the AIM HERE ring, where draw() puts it: the white meets the ball (first review)
	var ob = g.objects.filter(func(b): return int(b.id) == int(p.id))[0]
	var c := Vector2(g.cue.x, g.cue.y)
	var dv := Vector2.from_angle(deg_to_rad(float(p.aim)))
	var rel := Vector2(ob.x, ob.y) - c
	var t := rel.dot(dv)
	var dd := rel.length_squared() - t * t
	if t > 0 and dd <= 4 * R * R:
		var gh := c + dv * (t - sqrt(4 * R * R - dd))
		pts.append(g.cam.unproject_position(Vector3(gh.x, 0, gh.y)))
	return pts

## The card's box when centred on a rail point: between the power bar (230 px) and the buttons (200 px from the right).
func box_at(g: Node3D, at: Vector2, size: Vector2) -> Rect2:
	var vp: Vector2 = g.hud.get_viewport_rect().size
	return Rect2(Vector2(clampf(at.x - size.x / 2, 230, vp.x - 200 - size.x), clampf(at.y - size.y / 2, 90, vp.y - size.y - 4)), size)

func covers(box: Rect2, pts: Array) -> int:
	return pts.filter(func(pt): return box.grow(14.0).has_point(pt)).size()

## A straight-in plan: the white sends `id` into `pocket`, the next ball named.
func plan_for(g: Node3D, id: int, pocket: int, next_id: int) -> Dictionary:
	var R: float = Phys.R
	var ob = g.objects.filter(func(b): return int(b.id) == id)[0]
	var pk := Guide._pocket(pocket)
	var to_pk := (Vector2(pk[0], pk[1]) - Vector2(ob.x, ob.y)).normalized()
	var ghost := Vector2(ob.x, ob.y) - to_pk * 2 * R
	var aim := rad_to_deg((ghost - Vector2(g.cue.x, g.cue.y)).angle())
	return {"kind": "pot", "id": id, "pot": id, "pocket": pocket, "cut": 0.0, "power": 50.0, "top": -1.0, "side": 0.0, "aim": aim,
		"route": [id, next_id], "next": {"id": next_id, "pocket": 0}, "next_checked": true, "white_clean": true, "from": g.cue.duplicate(),
		"finish": {"x": ghost.x, "y": ghost.y}}

## Shows the plan's card; returns "" when it is clear or no rail spot could be, else what it covers.
func check_table(g: Node3D, p: Dictionary, last := -2) -> String:
	g.ai.set_on(false)
	g.ai.on = true
	g.ai.busy = true   # first the small "thinking" card, so the plan's card is placed from a stale size (first review)
	g.ai.show()
	g.ai.busy = false
	if last != -2:   # the rail half the card sat on before this plan
		g.ai._dock_last = last
	g.ai.plan = p
	g.ai.plan_for = g.ai.key()
	g.angle = float(p.aim)
	g.ai.show()
	var pts := keep_points(g, p)
	var size: Vector2 = g.hud.coach_card.size
	var clear_spots := 0
	for s in [[Phys.W / 4, -8.0], [Phys.W * 3 / 4, -8.0], [Phys.W / 4, Phys.H + 8.0], [Phys.W * 3 / 4, Phys.H + 8.0]]:
		var box := box_at(g, g.cam.unproject_position(Vector3(s[0], 0, s[1])), size)
		if covers(box, pts) == 0:
			clear_spots += 1
	var shown: Rect2 = g.hud.coach_card.get_global_rect()
	if clear_spots > 0 and covers(shown, pts) > 0:
		return "covers %d of %s (card %s, %d clear spots)" % [covers(shown, pts), pts, shown, clear_spots]
	return ""

func _ready() -> void:
	# the game's own screen shape (headless otherwise runs square, and the top card then sits higher; second review)
	get_tree().root.size = Vector2i(1920, 864)
	get_tree().root.content_scale_size = Vector2i(1920, 864)
	await get_tree().process_frame
	var g := await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	await human_again(g)
	await get_tree().process_frame
	# 1. the round 37 preview table: the yellow 1 into the top middle pocket, the blue 2 next
	lay_out(g, {1: Vector2(112, 14), 2: Vector2(150, 92)}, Vector2(112, 40))
	var p := plan_for(g, 1, 1, 2)
	var why := check_table(g, p)
	ok(why == "", "the draw table: the card leaves the top middle pocket, the 1, the 2 and the white in view %s" % why)
	var pk := Guide._pocket(1)
	ok(not g.hud.coach_card.get_global_rect().grow(14.0).has_point(g.cam.unproject_position(Vector3(pk[0], 0, pk[1]))),
		"the draw table: not on the pocket the ball goes into")
	# a combo: the white hits the 2, which knocks the 1 into the top middle pocket; the 1 and that pocket stay in view
	lay_out(g, {1: Vector2(112, 14), 2: Vector2(112, 40), 3: Vector2(40, 100)}, Vector2(112, 80))
	var combo := plan_for(g, 1, 1, 3)
	combo.id = 2
	combo.mode = "combo"
	combo.aim = -90.0
	why = check_table(g, combo)
	ok(why == "", "a combo: the card leaves the potted ball and its pocket in view, as well as the ball struck %s" % why)
	# tables where only the white, the ball that drops or the AIM HERE ring decide it (second review, found at 1920x864)
	var exact := [
		["the AIM HERE ring", {1: Vector2(99.50, 10.16), 2: Vector2(85.44, 49.89), 3: Vector2(219.29, 86.35)}, Vector2(106.11, 68.78), 1, 0, 3, false, -1],
		["the ball that drops (a combo)", {1: Vector2(188.64, 4.23), 2: Vector2(79.73, 61.71), 3: Vector2(95.54, 77.59)}, Vector2(27.38, 70.61), 1, 4, 3, true, 1],
		["the white", {1: Vector2(23.73, 17.87), 2: Vector2(83.69, 92.82), 3: Vector2(150.48, 65.54)}, Vector2(80.59, 15.40), 1, 2, 3, false, 1],
	]
	for e in exact:
		for last in [-1, 0, 1, 2, 3]:   # wherever the card sat before
			lay_out(g, e[1], e[2])
			var pe := plan_for(g, e[3], e[4], e[5])
			if e[6]:
				pe.id = 2
				pe.mode = "combo"
				pe.aim = rad_to_deg((e[1][2] - e[2]).angle())
			var we := check_table(g, pe, last)
			if we != "":
				ok(false, "a table where %s decides it (card last on rail half %d): %s" % [e[0], last, we])
				break
		ok(true, "a table where %s decides it: kept in view from every earlier spot" % e[0])
	# a kick: the white off a cushion onto the 1; HIT CUSHION HERE stays in view
	lay_out(g, {1: Vector2(60, 60), 2: Vector2(180, 90)}, Vector2(150, 30))
	var kick := {"kind": "kick", "id": 1, "rails": 1, "tol": 0.3, "opp": 0.2, "aim": rad_to_deg((Vector2(105, 0) - Vector2(150, 30)).angle()), "power": 50.0, "top": 0.0, "side": 0.0,
		"path": [{"x": 150.0, "y": 30.0}, {"x": 105.0, "y": 0.0}, {"x": 60.0, "y": 60.0}], "finish": {"x": 70.0, "y": 70.0}}
	why = check_table(g, kick)
	ok(why == "", "a kick: the card leaves HIT CUSHION HERE, the ball and the white in view %s" % why)
	# the SPIN panel open: the card never sits on it, even when that hides the pocket or a ball
	lay_out(g, {1: Vector2(112, 14), 2: Vector2(150, 92)}, Vector2(112, 40))
	g.hud.spin_panel.visible = true
	var spin_bad := []
	for t in [[Vector2(112, 14), Vector2(150, 92), Vector2(112, 40), 1], [Vector2(200, 100), Vector2(30, 30), Vector2(150, 60), 5], [Vector2(20, 100), Vector2(200, 20), Vector2(60, 60), 3]]:
		lay_out(g, {1: t[0], 2: t[1]}, t[2])
		check_table(g, plan_for(g, 1, t[3], 2))
		if g.hud.coach_card.get_global_rect().intersects(g.hud.spin_panel.get_global_rect()):
			spin_bad.append(t)
	g.hud.spin_panel.visible = false
	ok(spin_bad.is_empty(), "with the SPIN panel open the card never covers it %s" % [spin_bad])
	# 2. seeded random tables, in English and Thai
	var I18n := preload("res://core/i18n.gd")
	var rng := RandomNumberGenerator.new()
	for game_id in ["eight", "snooker"]:
		if game_id == "snooker":
			g = await game({"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"})
			await human_again(g)
		var W: float = Phys.W
		var H: float = Phys.H
		var R: float = Phys.R
		rng.seed = 3701
		var bad := []
		var on_spin := []
		var tried := 0
		for lang in ["en", "th"]:
			I18n.apply(lang)
			for n in 150:
				var pos := []
				while pos.size() < 4:
					var v: Vector2 = Vector2(rng.randf_range(R, W - R), rng.randf_range(R, H - R))
					if pos.all(func(o): return o.distance_to(v) > 4 * R):
						pos.append(v)
				var ids: Array = [1, 2, 3] if game_id == "eight" else [1, 2, 19]
				lay_out(g, {ids[0]: pos[0], ids[1]: pos[1], ids[2]: pos[2]}, pos[3])
				if game_id == "snooker":
					g.match_state.phase = "red"
				var combo_now := n % 3 == 0   # every third table a combo: the white strikes the 2, the 1 drops
				var pocket := 0
				var best := 1e9
				for i in 6:
					var q := Guide._pocket(i)
					var dd: float = pos[0].distance_to(Vector2(q[0], q[1]))
					if dd < best:
						best = dd
						pocket = i
				if n % 2 == 0:   # any pocket now and then (a combo's ball, a long pot), not only the nearest
					pocket = rng.randi_range(0, 5)
				var p2 := plan_for(g, ids[0], pocket, ids[2])
				if combo_now:
					p2.id = ids[1]
					p2.mode = "combo"
					p2.aim = rad_to_deg((pos[1] - pos[3]).angle())
				if game_id == "eight" and n % 7 == 3:   # a kick off the top or bottom cushion (second review: HIT CUSHION HERE)
					var rail := Vector2(rng.randf_range(W * .1, W * .9), 0.0 if rng.randf() < .5 else H)
					p2 = {"kind": "kick", "id": ids[0], "rails": 1, "tol": 0.3, "opp": 0.2, "power": 50.0, "top": 0.0, "side": 0.0,
						"aim": rad_to_deg((rail - pos[3]).angle()), "path": [{"x": pos[3].x, "y": pos[3].y}, {"x": rail.x, "y": rail.y}, {"x": pos[0].x, "y": pos[0].y}],
						"finish": {"x": pos[0].x, "y": pos[0].y}}
				var spin_now := n % 5 == 0
				g.hud.spin_panel.visible = spin_now
				if spin_now:   # where the game docks it beside the aim (second review: it sat at its default spot)
					g.angle = float(p2.aim)
					g._dock_panel(g.hud.spin_panel)
				tried += 1
				var w := check_table(g, p2)
				if spin_now:
					if g.hud.coach_card.get_global_rect().intersects(g.hud.spin_panel.get_global_rect()):
						on_spin.append("%s %s #%d" % [game_id, lang, n])
				elif w != "":
					bad.append("%s %s #%d%s %s" % [game_id, lang, n, " combo" if combo_now else "", w])
			g.hud.spin_panel.visible = false
		I18n.apply("en")
		ok(bad.is_empty(), "%s: on %d tables (a third of them combos) the card leaves the pocket, the balls, the aim ring and the white in view whenever it can %s" % [game_id, tried, bad.slice(0, 2)])
		ok(on_spin.is_empty(), "%s: with the SPIN panel open (every fifth table) the card is never on it %s" % [game_id, on_spin.slice(0, 3)])
	print("COACH_CARD_CLEAR %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)
