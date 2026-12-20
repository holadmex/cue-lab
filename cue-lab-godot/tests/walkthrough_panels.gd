extends "res://tests/tour_flow.gd"
## Round 26 (user 2026-12-17): the walkthroughs say SPIN blinks while your spin is off COACH's shot, and how to clear
## panels to take a shot. These checks hold the game to what the words promise:
## - SPIN blinks only while COACH has a plan and the player's spin is off it;
## - COACH off hides its card and lines, and on again brings them back without spending a COACH shot;
## - the SPIN panel closes with ×; the lesson card's – shrinks it to the gold button, which brings it back;
## - the Panels step points at no button (a tap on COACH there, with COACH off, would spend a free COACH shot).

func _ready() -> void:
	get_tree().root.size = Vector2i(2340, 1080)
	App.OFFLINE = true
	App.character = "alex"
	var saved := _keep_saves()
	App.progress = Progress.fresh()
	for k in ["eight", "snooker", "coach"]:
		Tour().set_state(k, "done")
	await _coach_off_on()
	await _lesson_card()
	await _panels_step()
	_put_back(saved)
	print("WALKTHROUGH_PANELS %s" % ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)

func _wait_card(g: Node, sec: float) -> bool:
	var t_end := Time.get_ticks_msec() + int(sec * 1000)
	while Time.get_ticks_msec() < t_end:
		if g.ai.on and g.hud.coach_card.visible and g.hud.coach_spin != null:
			return true
		await _frames(2)
	return false

func _coach_off_on() -> void:
	var g: Node = await _open("eight", "practice")
	check(not g.tour_view.active(), "no walkthrough running for the COACH checks")
	check(not g.hud.spin_blinks(), "COACH off: SPIN does not blink")
	# the walkthrough's COACH table: a pot with draw, so COACH's plan has a spin target (the break has none)
	var d: Dictionary = Tour().DEMOS["eight"]["coach"]
	g.free_table = true
	g.cue = {"id": 0, "x": d.cue[0], "y": d.cue[1], "active": true}
	g.objects = d.balls.map(func(b): return {"id": int(b[0]), "x": b[1], "y": b[2], "active": true})
	g.match_state.ballInHand = false
	g.match_state.placement = null
	g.match_state.breaking = false
	g._place_balls()
	g._sync_hud()
	g.ai.credits = 1   # COACH is on for this shot (a free shot or an ad already paid for it)
	g.ai.press(true)
	var shown := await _wait_card(g, 60.0)
	check(shown, "COACH on: its card and spin target are shown")
	var plan_spin: Array = g.hud.coach_spin
	var left0: int = g.ai.left_today()
	# off COACH's spin: blinks; on it: steady
	g.hud.top = clampf(float(plan_spin[0]) + 0.6 * (-1.0 if float(plan_spin[0]) > 0.0 else 1.0), -1.0, 1.0)
	g.hud.side = float(plan_spin[1])
	check(g.hud.spin_blinks(), "spin off COACH's shot: SPIN blinks")
	g.hud.top = float(plan_spin[0])
	check(not g.hud.spin_blinks(), "spin matching COACH's shot: SPIN stops blinking")
	g.hud.top = clampf(float(plan_spin[0]) + 0.6 * (-1.0 if float(plan_spin[0]) > 0.0 else 1.0), -1.0, 1.0)
	# the SPIN panel closes with its ×
	g.hud.spin_panel.visible = true
	var x: Button = null
	for b in g.hud.spin_panel.find_children("*", "Button", true, false):
		if b.text == "×":
			x = b
	check(x != null, "the SPIN panel has a × button")
	if x != null:
		x.pressed.emit()
	check(not g.hud.spin_panel.visible, "× closes the SPIN panel")
	# tap COACH: off, card and lines gone, SPIN stops blinking
	g.hud.coach_button.button_pressed = false
	g.ai.press(false)
	await _frames(3)
	check(not g.ai.on and not g.hud.coach_card.visible and g.hud.coach_spin == null and not g.hud.spin_blinks(),
		"tapping COACH turns it off: card, lines and blinking gone")
	# tap again: back, and no COACH shot spent
	g.ai.press(true)
	check(await _wait_card(g, 60.0), "tapping COACH again brings its card back")
	check(g.ai.credits == 1 and g.ai.left_today() == left0,
		"COACH off and on again spends no COACH shot (%d, %d → %d)" % [g.ai.credits, left0, g.ai.left_today()])
	g.queue_free()
	await _frames(3)

func _lesson_card() -> void:
	var g: Node = await _open("eight", "practice")
	g.lessons.pick_game = "eight"
	g.lessons.start(g.lessons.LESSONS.keys()[0])
	var t_end := Time.get_ticks_msec() + 30000
	# the card shows "Setting up the drill…" at once and opens itself again when the drill is ready: wait for that
	while Time.get_ticks_msec() < t_end and not (not g.lessons.busy and g.ai.on and g.lessons._card != null and is_instance_valid(g.lessons._card) and g.lessons._card.visible):
		await _frames(2)
	await _frames(10)
	check(g.lessons._card != null and g.lessons._card.visible and g.lessons._min_btn.text == "–", "the lesson card is up, with its – button")
	g.lessons._min_btn.pressed.emit()
	await _frames(3)
	check(not g.lessons._card.visible and g.lessons._pill.visible and g.lessons._pill.get_theme_stylebox("normal").bg_color == UI.GOLD,
		"– shrinks the lesson card into the gold button")
	g.lessons._pill.pressed.emit()
	await _frames(3)
	check(g.lessons._card.visible and not g.lessons._pill.visible, "the gold button brings the lesson card back")
	# user 2026-12-17: aiming shrinks the card by itself (it sits over the middle of the table); a plain tap does not
	var tr: Rect2 = g.hud.table_rect()
	# a corner of the cloth off the card (round 39: the card opens beside the middle when the middle covers a ball)
	var at := tr.position + Vector2(tr.size.x * 0.06, tr.size.y * 0.1)
	for f in [Vector2(0.06, 0.1), Vector2(0.94, 0.1), Vector2(0.06, 0.9), Vector2(0.94, 0.9)]:
		if not g.lessons._card.get_global_rect().has_point(tr.position + tr.size * f):
			at = tr.position + tr.size * f
			break
	check(not g.lessons._card.get_global_rect().has_point(at), "the touch starts on the cloth, off the card (%s)" % at)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	g._unhandled_input(press)
	var lift := InputEventMouseButton.new()
	lift.button_index = MOUSE_BUTTON_LEFT
	lift.pressed = false
	lift.position = at
	g._unhandled_input(lift)
	await _frames(3)
	check(g.lessons._card.visible, "a tap on the table (no aiming) leaves the lesson card open")
	g._unhandled_input(press)
	var move := InputEventMouseMotion.new()
	move.position = at + Vector2(30, 18)
	g._unhandled_input(move)
	await _frames(3)
	check(not g.lessons._card.visible and g.lessons._pill.visible, "aiming shrinks the lesson card into the gold button")
	# the lesson walkthrough's card steps then point at the gold button (they found nothing to point at)
	var tv = g.tour_view
	var id0: String = tv.id
	var step0: int = tv.step
	tv.id = "coach"
	tv.step = 0   # "This is your lesson card…"
	var r: Rect2 = tv._target_rect()
	tv.id = id0
	tv.step = step0
	check(r.size != Vector2.ZERO and r.has_point(g.lessons._pill.get_global_rect().get_center()), "the walkthrough's lesson-card step points at the gold button (%s)" % r)
	lift.position = move.position
	g._unhandled_input(lift)
	g.lessons._pill.pressed.emit()
	await _frames(3)
	check(g.lessons._card.visible, "the gold button opens it again")
	# Android sends no move events for a small fine-aim nudge (under the touch slop): only the lift says where
	# the finger went, and that nudge is aiming too
	press.position = at
	g._unhandled_input(press)
	lift.position = at + Vector2(12, 0)
	g._unhandled_input(lift)
	await _frames(3)
	check(not g.lessons._card.visible and g.lessons._pill.visible, "a small nudge (only a lift, no move events) shrinks the card too")
	# COACH's notes (the throw turn, why this spin) can arrive after the card shrank: the gold button shows a red dot
	check(not g.lessons._pill_dot.visible, "no red dot on the gold button before anything new arrives")
	g.lessons._note("ZZ note while shrunk")
	await _frames(2)
	check(g.lessons._pill_dot.visible, "a COACH note that arrives while the card is shrunk puts a red dot on the gold button")
	g.lessons._pill.pressed.emit()
	await _frames(3)
	check(g.lessons._card.visible and not g.lessons._pill_dot.visible and "ZZ note while shrunk" in g.lessons._text.text,
		"opening the card shows the note and clears the dot")
	g.lessons._note("ZZ note while open")
	g.lessons._set_minimized(true)
	await _frames(2)
	check(not g.lessons._pill_dot.visible, "a note read while the card was open leaves no dot when it shrinks")
	g.lessons._set_minimized(false)
	await _frames(2)
	# after a shot the card holds its result, and its Next step / Finish buttons are the way on: aiming over it
	# still shrinks it, and the gold button shows a red dot so the result is not lost
	var t_plan := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < t_plan and not (g.ai.plan != null and g.ai.plan.has("aim") and not g.ai.busy):
		await _frames(2)
	var pl: Dictionary = g.ai.plan
	g.angle = pl.aim; g.power = pl.power; g.top = pl.top; g.side = pl.get("side", 0.0)
	g._execute_shot()
	g._finish_shot()
	var t_res := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < t_res and g.lessons.busy:
		await _frames(2)
	await _frames(3)
	check(g.lessons._card.visible and g.lessons._acts.get_child_count() > 0 and not g.lessons._pill_dot.visible, "the shot's result card is up, with its buttons")
	press.position = at
	g._unhandled_input(press)
	move.position = at + Vector2(30, 18)
	g._unhandled_input(move)
	lift.position = move.position
	g._unhandled_input(lift)
	await _frames(3)
	check(not g.lessons._card.visible and g.lessons._pill_dot.visible, "aiming over a result card shrinks it with a red dot on the gold button")
	g.lessons._pill.pressed.emit()
	await _frames(3)
	check(g.lessons._card.visible and not g.lessons._pill_dot.visible, "the gold button brings the result back and clears the dot")
	g.lessons._act("again")   # ↺ Retry: the drill card again, no longer a result
	var t_re := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < t_re and (g.lessons.busy or not g.lessons._card.visible):
		await _frames(2)
	await _frames(3)
	g._unhandled_input(press)
	g._unhandled_input(move)
	g._unhandled_input(lift)
	await _frames(3)
	check(not g.lessons._card.visible and not g.lessons._pill_dot.visible, "after Retry, aiming shrinks the drill card with no red dot")
	g.lessons.stop("")
	g.queue_free()
	await _frames(3)

func _panels_step() -> void:
	for k in ["eight", "snooker"]:
		var at: int = Tour().TOPICS[k].find("Panels")
		Tour().set_state(k, at)
		var g: Node = await _open(k, "practice")
		var tv = g.tour_view
		var t_end := Time.get_ticks_msec() + 20000
		while Time.get_ticks_msec() < t_end and not (tv.active() and tv.step == at and tv._next.visible):
			await _frames(2)
		check(tv.active() and tv.step == at and tv._next.visible, "%s: the Panels step shows, with Next" % k)
		var r: Rect2 = tv._target_rect()
		check(r.size == Vector2.ZERO or not r.intersects(g.hud.coach_button.get_global_rect()),
			"%s: the Panels step does not point at COACH (%s)" % [k, r])
		tv.advance()
		await _frames(3)
		check(tv.step == at + 1 and Tour().TOPICS[k][tv.step] == "Table", "%s: Next goes on to the table step" % k)
		g.queue_free()
		await _frames(3)
		Tour().set_state(k, "done")
