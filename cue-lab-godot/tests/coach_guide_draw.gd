extends Node
## COACH's guide must show even when the stick points at no ball (phone, 16 Dec 2026: the white was dragged against
## the cushion in practice, the stick pointed into the cushion, and the gold path / AIM HERE never appeared).
## Also: COACH shows one shot (the practice 1 / 2 options were dropped) and numbers its plan on the table (2026-12-15).
## godot --headless --path . res://tests/coach_guide_draw.tscn
func _ready() -> void:
	App.OFFLINE = true
	get_tree().root.size = Vector2i(1920, 864)   # phone shape (headless defaults to a square window)
	# a returning player: the first-play walkthrough (its demos lock COACH) is tests/tour_flow's job
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	App.launch = {"game": "eight", "mode": "practice", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(1.0).timeout
	g.faceoff_view = null
	g.match_state.breaking = false
	g.match_state.ballInHand = false
	g.match_state.placement = null
	var k := 0
	for b in g._active():   # an open spread so COACH has a pot
		b.x = 120 + (k % 5) * 18
		b.y = 20 + int(k / 5) * 30
		g.table.set_ball(b)
		k += 1
	g.cue.x = Phys.R + .15   # against the left cushion (as when the white is dragged to a cushion)
	g.cue.y = 100.0
	g.table.set_ball(g.cue)
	g.ai.credits = 99
	g.ai.press(true)
	var t0 := Time.get_ticks_msec()
	while (g.ai.plan == null or g.ai._polish != null or g.ai.busy) and Time.get_ticks_msec() - t0 < 30000:
		await get_tree().process_frame
	var fails := 0
	var has_plan: bool = g.ai.plan != null and g.ai.plan.has("aim")
	print(("PASS" if has_plan else "FAIL") + " COACH has a shot to show")
	if not has_plan: fails += 1
	# one shot only (user 2026-12-15): the practice 1 / 2 options are gone from the plan, the card and the table
	var one: bool = has_plan and not g.ai.plan.has("alts")
	print(("PASS" if one else "FAIL") + " COACH gives one shot, no 1 / 2 options")
	if not one: fails += 1
	var btns: Array = g.hud.coach_card.find_children("*", "Button", true, false).filter(func(x): return x.text in ["1", "2"])
	var clean: bool = btns.is_empty()
	print(("PASS" if clean else "FAIL") + " no 1 / 2 option buttons on the card")
	if not clean: fails += 1
	# COACH's plan numbered on the table (user 2026-12-15): practice pool = every ball in clearance order,
	# gold 1 on the ball to pot now; quick play the same (user 2026-12-17)
	var route: Array = g.ai.plan.get("route", [])
	var first := int(route[0]) if route.size() else -1
	var grp: Array = g._active().filter(func(b): return int(b.id) != 0 and int(b.id) != 8 and (int(b.id) < 8) == (first < 8)).map(func(b): return int(b.id))
	var full: bool = route.size() == grp.size() + 1 and first == int(g.ai.plan.pot) and int(route[-1]) == 8 and grp.all(func(i): return i in route)
	print(("PASS" if full else "FAIL") + " practice: COACH orders all %d balls of its group, then the 8 (%s)" % [grp.size(), route])
	if not full: fails += 1
	g.angle = 0.0
	g._redraw_guide()
	var nums := {}
	for l in g.hud._coach_marks:
		if l.visible and l.text.is_valid_int():
			nums[int(l.text)] = l
	var all_n: bool = route.size() > 2 and range(1, route.size() + 1).all(func(n): return nums.has(n))
	print(("PASS" if all_n else "FAIL") + " practice: numbers 1 to %d on the table" % route.size())
	if not all_n: fails += 1
	if all_n:
		var cam: Camera3D = g.cam
		var placed := true
		for ri in route.size():
			var b = g._active().filter(func(x): return int(x.id) == int(route[ri]))[0]
			var bp: Vector2 = cam.unproject_position(Vector3(b.x, Phys.R, b.y))
			var c: Vector2 = nums[ri + 1].position + nums[ri + 1].size / 2
			var rp: float = (cam.unproject_position(Vector3(b.x + Phys.R, Phys.R, b.y)) - bp).length()
			if c.distance_to(bp) > rp + 40:
				placed = false
		var gold: bool = nums[1].get_theme_color("font_color").is_equal_approx(g.ai.GOLD) and not nums[2].get_theme_color("font_color").is_equal_approx(g.ai.GOLD)
		print(("PASS" if placed and gold else "FAIL") + " each number beside its ball, 1 in gold")
		if not (placed and gold): fails += 1
		# review R2 (2026-12-16): only 1 and a simulation-checked 2 are shots COACH has simulated; the rest of the
		# order is an estimate and must not look like the checked numbers
		var rc := int(g.ai.plan.get("route_checked", 0))
		var nxt = g.ai.plan.get("next")
		var rc_ok: bool = rc == (2 if g.ai.plan.get("next_checked", false) and nxt != null and int(nxt.id) == int(route[1]) else 1)
		var styled := true
		for n in nums:
			var est: bool = nums[n].get_theme_color("font_color").a < .9 and nums[n].get_theme_font_size("font_size") < 21
			if est != (n > rc):
				styled = false
		print(("PASS" if rc_ok and styled else "FAIL") + " numbers 1..%d (simulated) full, %d..%d (estimated order) dimmer and smaller" % [rc, rc + 1, route.size()])
		if not (rc_ok and styled): fails += 1
	if OS.get_environment("SHOT") != "":   # windowed run: SHOT=/path/to.png
		await get_tree().create_timer(.5).timeout
		get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT"))
	g.mode = "cpu"
	g._redraw_guide()
	# quick play numbers the whole order as practice does (user 2026-12-17: the route in every mode; 1 and 2 before)
	var qn: Array = g.hud._coach_marks.filter(func(l): return l.visible and l.text.is_valid_int()).map(func(l): return int(l.text))
	qn.sort()
	var all_q: bool = qn == range(1, route.size() + 1)
	print(("PASS" if all_q else "FAIL") + " quick play: numbers 1 to %d too (%s)" % [route.size(), qn])
	if not all_q: fails += 1
	g.mode = "practice"
	g.angle = 180.0   # pointing into that cushion: the stick hits no ball
	var none: bool = g._aim_hit().get("none", false)
	print(("PASS" if none else "FAIL") + " the stick points at no ball")
	if not none: fails += 1
	var before: int = g.ai.drawn
	g._redraw_guide()
	var ok: bool = g.ai.drawn > before
	print(("PASS" if ok else "FAIL") + " COACH's guide is drawn anyway")
	if not ok: fails += 1
	# SPIN must not cover COACH's pocket or target ball. Phone, 16 Dec 2026 (practice, g2): white at (177, 66), green 6
	# at (156, 50), COACH said "pot the green 6" into the top-left pocket, stick aimed right at the cushion, and the
	# opened SPIN panel sat over that pocket and the gold path.
	var covered := []
	var keep: Dictionary = g.ai.plan
	var six = null
	var n := 0
	for b in g._active():
		if int(b.id) == 6:
			six = b
			b.x = 156.0
			b.y = 50.0
		else:
			b.x = 60.0 + (n % 8) * 18
			b.y = 100.0 - int(n / 8) * 10
			n += 1
		g.table.set_ball(b)
	g.cue.x = 177.0
	g.cue.y = 66.0
	g.table.set_ball(g.cue)
	for pi in 6:   # whichever pocket COACH names
		g.ai.plan = keep.merged({"kind": "pot", "pot": 6, "pocket": pi}, true)
		var pk: Array = Guide._pocket(pi)
		for ang in [0.0, 90.0, 180.0, 270.0]:
			g.angle = ang
			g._redraw_guide()
			g.hud.spin_panel.visible = true
			g._dock_panel(g.hud.spin_panel)
			var rect: Rect2 = g.hud.spin_panel.get_global_rect()
			for p in [Vector3(pk[0], 0, pk[1]), Vector3(six.x, Phys.R, six.y)]:
				if rect.has_point(g.cam.unproject_position(p)):
					covered.append("pocket %d, stick %d" % [pi, ang])
			g.hud.spin_panel.visible = false
	g.ai.plan = keep
	var uncovered: bool = covered.is_empty()
	print(("PASS" if uncovered else "FAIL") + " SPIN panel leaves COACH's pocket and ball in view (covered: %s)" % [covered])
	if not uncovered: fails += 1
	print("coach_guide_draw failures=%d" % fails)
	get_tree().quit(1 if fails else 0)
