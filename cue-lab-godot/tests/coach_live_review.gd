extends Node
## COACH on the real game screen: plan arrives, marks gold → green as aim/spin/pull match, then the shot pots.
## godot --path . res://tests/coach_game_check.tscn -- out=DIR   (windowed: it takes screenshots)
var out := "user://"
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func shot(g: Node, name: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	print("STATE ", name)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	App.launch = {"game": "empty", "mode": "practice", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	# a simple layout: ball 3 a cut into the top-right pocket, ball 6 for position
	g._tray_add(3)
	g._tray_add(6)
	g.objects[0].x = 180.0; g.objects[0].y = 30.0
	g.objects[1].x = 120.0; g.objects[1].y = 80.0
	g.cue = {"x": 120.0, "y": 50.0, "id": 0, "active": true}
	g.editing = false
	g.hud.hide_tray()
	g._place_balls()
	g._sync_hud()
	g._schedule()
	await get_tree().create_timer(0.3).timeout
	check(g.hud.coach_button.visible, "COACH button shows in practice")
	g.ai.credits = 1   # one coached shot, independent of the saved free-shots-today count
	g.hud.coach_button.button_pressed = true
	var t0 := Time.get_ticks_msec()
	while (g.ai.plan == null or g.ai._polish != null) and Time.get_ticks_msec() - t0 < 20000:
		await get_tree().process_frame
	var p = g.ai.plan
	check(p != null and p.kind == "pot", "plan arrives: %s" % [str(p.kind) + " ball " + str(p.get("id")) + " pocket " + str(p.get("pocket")) + " power " + str(p.get("power")) + " top " + str(p.get("top")) if p != null else "none"])
	if p == null:
		print("coach game check: %d FAIL" % fails)
		get_tree().quit(1)
		return
	print("plan time %d ms, card: %s" % [Time.get_ticks_msec() - t0, g.hud.coach_text.text])
	var card: String = g.hud.coach_text.text
	check("Pot the" in card and "Hit the white" in card, "the card says what to pot and how to hit the white in plain words")
	check(not ("Draw" in card or "Follow" in card or "next:" in card or "Defensive" in card or "Reading table" in card), "no jargon on the card")
	g.angle = p.aim + 4.0
	g._redraw_guide()
	await shot(g, "coach_1_off_aim")
	var s = g.ai.status()
	check(not s.aim, "aim 4° off: not green")
	g.angle = p.aim
	g._redraw_guide()
	s = g.ai.status()
	check(s.aim, "aim on plan: green")
	check(not s.spin or (absf(p.top) <= .3 and absf(p.side) <= .3), "spin not matched yet (unless centre ball)")
	await shot(g, "coach_2_aim")
	g.hud._set_spin(p.top, p.get("side", 0.0))
	g.top = p.top; g.side = p.get("side", 0.0)
	g._redraw_guide()
	s = g.ai.status()
	check(s.spin, "spin matched")
	g.charging = true
	g.power = p.power
	g._redraw_guide()
	s = g.ai.status()
	check(s.power, "pull matched")
	await shot(g, "coach_3_all_green")
	var cue_before: Dictionary = g.cue.duplicate()
	g.cue.x += 15
	check(not g.ai.status().aim, "moved cue invalidates old green advice immediately")
	g.cue = cue_before
	var safe_plan: Dictionary = p.duplicate(true)
	safe_plan.kind = "safety"
	g.angle = p.aim + 180
	safe_plan.aim = g.angle
	check(not g.ai.verified(safe_plan), "safety advice cannot turn green for an actual miss")
	g.angle = p.aim
	g.mode = "cpu"
	g.match_state.breaking = false
	g.match_state.turn = "human"
	g.clock_turn = "human"
	g.clock_left = 30.0
	var credits_before: int = g.ai.credits
	g.ai.assistance.open()
	g.ai.assistance.input.text = "How does backspin work?"
	g.ai.assistance.submit_question()
	check("below centre" in g.ai.assistance.answer_label.text, "offline question answered in the game UI")
	check(g.ai.credits == credits_before, "offline questions do not consume shot credits")
	g._run_clock(.75)
	check(absf(g.clock_left - 29.25) < .001, "COACH does not pause the shot clock")
	# shot clock per game: snooker 45 s (user 2026-12-16), the pool games 45 s too since COACH waits for its careful
	# plan (owner 2026-12-19; 40 s before)
	var game_was: String = g.game
	for gc in [["snooker", 45.0], ["eight", 45.0], ["nine", 45.0], ["uk", 45.0]]:
		g.game = gc[0]
		g.clock_left = 0.0
		g._run_clock(0.0)
		check(absf(g.clock_left - float(gc[1])) < .001, "%s shot clock starts at %d s (got %.1f)" % [gc[0], int(gc[1]), g.clock_left])
	g.game = game_was
	g.clock_left = 29.25
	check(not g._input_blocked(), "COACH does not block shot controls")
	g.ai.assistance.close_help()
	check(not g.ai.assistance.panel.visible, "help closes")
	g.charging = false
	# play it: the plan pots
	g._execute_shot()
	check(g.hud.coach_power < 0 and g.hud.coach_spin == null, "coach marks clear at strike")
	while g.playing:
		await get_tree().process_frame
	var potted: bool = g.objects.filter(func(b): return int(b.id) == int(p.pot) and b.get("active", true) == false).size() == 1
	check(potted, "the coached shot pots ball %s" % p.pot)
	check(g.ai.credits == 0 and not g.ai.on, "the last COACH shot switches COACH off")
	check(g.ai.assistance.review_panel == null or not g.ai.assistance.review_panel.visible, "no COACH words after the shot")
	g.ai.shot_finished(g.shot, g.match_state)
	check(g.ai.pending_review == null, "review consumed once; no opponent-shot carryover")
	var w: Dictionary = g.cue
	print("white finished %.1f,%.1f plan %.1f,%.1f" % [w.x, w.y, p.finish.x, p.finish.y])
	check(Vector2(w.x - p.finish.x, w.y - p.finish.y).length() < 4 * Phys.R, "white stops near COACH's ring")
	await get_tree().create_timer(1.5).timeout
	await shot(g, "coach_4_next")
	print("next card: ", g.hud.coach_text.text)
	print("coach game check: %d FAIL" % fails)
	get_tree().quit(1 if fails else 0)
