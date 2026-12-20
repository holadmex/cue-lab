extends Node
## First-play walkthroughs (handoff G): started only in Practice, separate per game / COACH lesson, wait for the real
## action, skippable, resumed at the saved step after a restart, never in Quick Play (a one-line mention instead),
## and never touching anything but their own record. Windowed with shots=DIR it saves a screenshot per step.
var fails := 0
var shots_dir := ""

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

## The save files these tests write (progress, and the profile: Profile › Save sets a name and a character). CI runs
## every test on one save, so they go back exactly as they were, or away if there were none (CI round 17: the
## name "Dmex" left by the face-off check showed up untranslated on i18n_check's new-player profile screen).
const KEPT := ["user://progress.json", "user://profile.cfg"]
func _keep_saves() -> Dictionary:
	var out := {}
	for path in KEPT:
		out[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	return out

func _put_back(kept: Dictionary) -> void:
	for path in kept:
		if kept[path] == null:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(kept[path])
			f.close()
	check(kept.keys().all(func(path): return (not FileAccess.file_exists(path)) if kept[path] == null else FileAccess.get_file_as_bytes(path) == kept[path]),
		"the save files are back as they were before the test")

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("shots="):
			shots_dir = a.substr(6)
	get_tree().root.size = Vector2i(2340, 1080)   # the phone's shape (headless starts square)
	App.OFFLINE = true
	App.character = "alex"
	var saved := _keep_saves()   # the test writes progress and the profile; the real ones go back at the end
	App.progress = Progress.fresh()
	var before := App.progress.duplicate(true)
	# --- 8-ball Practice, first time: the walkthrough starts at step one
	var g: Node = await _open("eight", "practice")
	var tv = g.tour_view
	check(tv.active() and tv.id == "eight" and tv.step == 0, "8-ball Practice starts the 8-ball walkthrough")
	await _snap(g, "eight_0")
	var stops := []
	for c in tv._bubble.find_children("*", "Control", true, false) + [tv._bubble, tv]:
		if c.mouse_filter != Control.MOUSE_FILTER_IGNORE and not (c is Button):
			stops.append(c.name)
	var bg: Color = tv._bubble.get_theme_stylebox("panel").bg_color
	check(stops.is_empty() and bg.a <= 0.7, "the walkthrough box is see-through and only its buttons take touches %s alpha %.2f" % [stops, bg.a])
	# step 1: ball in hand, moved for real (break zone, then anywhere after a foul)
	await _demo_check(g, "eight")
	tv.advance()
	await _frames(3)
	check(tv.step == 1, "aim step waits for the player")
	g.angle += 12.0
	await _frames(2)
	check(tv.step == 1, "the stick turning by itself (a lesson laying out) is not the player aiming")
	g.drag = "aim"
	await _frames(1)
	g.drag = null
	await _frames(2)
	check(tv.step == 1, "a touch without turning the stick is not aiming yet")
	var rack_angle: float = g.angle
	g.drag = "aim"
	for i in 8:
		g.angle += 1.0
		await _frames(1)
	for i in 8:
		g.angle -= 1.0
		await _frames(1)
	g.drag = null
	await _frames(2)
	check(tv.step == 2 and is_equal_approx(g.angle, rack_angle), "aiming away and back onto the rack moves on (the break stays straight)")
	await _snap(g, "eight_1")
	check(not tv._next.visible, "no Next on a do-it step")
	tv._start_shots = 2   # two shots taken while learning to aim, then a new rack: the count starts again at 0
	g.shots = 0
	await _frames(1)
	g.shots += 1
	g.playing = true
	check(not tv._done_waiting(), "still waiting while the balls roll")
	g.playing = false
	await _frames(2)
	check(tv.step == 3 and str(Tour().state("eight")) == "3", "a finished shot moves on after a new rack, and the step is saved")
	g._result_popup = RefCounted.new()
	await _frames(1)
	check(not tv.visible, "the walkthrough hides under the result card")
	g._result_popup = null
	await _frames(1)
	await _snap(g, "eight_2")
	g.hud.spin_panel.visible = true
	await _frames(2)
	check(tv.step == 4, "opening SPIN moves on")
	await _snap(g, "eight_3")
	g.top = -.5
	await _frames(2)
	check(tv.step == 4, "the spin step waits for the panel to close")
	g.hud.spin_panel.visible = false
	await _frames(2)
	check(tv.step == 5, "closing the spin panel moves on")
	var texts := []
	var looked_back := false
	while tv.active():
		texts.append(tv._text.text)
		await _snap(g, "eight_%d" % tv.step)
		await _demo_check(g, "eight")
		check(tv._next.visible, "Next shown on step %d" % tv.step)
		if Tour().STEPS.eight[tv.step].size() > 3 and Tour().STEPS.eight[tv.step][3] == "bank" and not looked_back:
			looked_back = true
			check(tv._again.visible and tv._back.visible, "after a demo: Watch again and Back are there")
			tv._again.pressed.emit()
			await _frames(2)
			check(not tv._next.visible, "Watch again plays the demo again")
			var tw := Time.get_ticks_msec() + 60000
			tv.demo_shots = []
			while not tv.demoing and Time.get_ticks_msec() < tw:
				await _frames(1)
			while tv.demoing and Time.get_ticks_msec() < tw:
				await _frames(1)
			check(tv.demo_shots.size() == 1 and tv.demo_shots[0].pots == [1] and tv._next.visible, "the second look pots the same way")
			var at: int = tv.step
			tv._back.pressed.emit()
			await _frames(2)
			check(tv.step == at - 1, "Back goes to the step before")
			await _demo_check(g, "eight")   # (GUIDE: no demo)
			tv.advance()
			await _frames(1)
			await _demo_check(g, "eight")   # BANK again
		tv.advance()
		await _frames(1)
	check(texts.any(func(t): return "BANK" in t) and texts.any(func(t): return "COACH" in t), "the 8-ball walkthrough teaches BANK and COACH")
	for k in ["eight", "snooker"]:
		var draws: Array = Tour().STEPS[k].filter(func(x): return x.size() > 3 and not Tour().DEMOS[k][x[3]].has("rules") and Tour().DEMOS[k][x[3]].get("shots", []).any(func(q): return float(q[2]) < -0.3))
		check(draws.is_empty() and Tour().STEPS[k].any(func(x): return x.size() > 3 and x[3] == "coach"),
			"%s: one draw shot in the walkthrough, COACH's (it sets up the next ball) %s" % [k, draws.map(func(x): return x[3])])
	check(Tour().is_state("eight", "done") and Tour().state("snooker") == null and Tour().state("coach") == null, "finishing 8-ball leaves snooker and COACH unseen")
	var after := App.progress.duplicate(true)
	after.erase("tours")
	check(after == before, "a walkthrough changes nothing else in the record (no rewards, streaks or titles)")
	g.queue_free()
	await _frames(2)
	# --- a second 8-ball Practice: no walkthrough
	g = await _open("eight", "practice")
	check(not g.tour_view.active(), "a finished walkthrough does not come back by itself")
	g.queue_free()
	await _frames(2)
	# --- a restart at the spin step (panel closed) opens SPIN again first
	Tour().set_state("eight", 4)
	g = await _open("eight", "practice")
	check(g.tour_view.step == 3, "resuming at the spin step goes back to opening SPIN")
	g.queue_free()
	await _frames(2)
	Tour().set_state("eight", "done")
	# the snooker walkthrough, Quick Play, game switching, the COACH lesson and Guide run in tour_more, and the demo
	# race checks in tour_races (same script, own runs: CI allows 180 s per test)
	# --- the saved record: cleaned, nothing else changed
	var dirty := {"tours": {"eight": "done", "snooker": 4, "coach": "bogus", "nine": 2, "x": 1}}
	dirty.merge(Progress.fresh())
	var clean: Dictionary = Progress.clean(dirty)
	check(clean.get("tours") == {"eight": "done", "snooker": 4}, "tours cleaned on load")
	check(Progress.clean(Progress.fresh()).get("tours") == null, "no tours key until one is seen")
	# --- every walkthrough line has a translation
	var lines := ["Skip walkthrough", "Next", "Done", "Walkthroughs", "COACH lesson", "Walkthrough done · replay it any time from Guide",
		"Walkthrough skipped · replay it any time from Guide", "New to %s? Practice has a short walkthrough · replay it from Guide"]
	for k in Tour().STEPS:
		lines.append(Tour().TITLES[k])
		for sd in Tour().STEPS[k]:
			lines.append(sd[0])
	for lang in App.I18n.LANGS:   # every language the app offers (round 33)
		if lang == "en":
			continue
		var strs: Dictionary = App.I18n.strings(lang)
		var missing := lines.filter(func(l): return not strs.has(l) or str(strs[l]).strip_edges() == "")
		check(missing.is_empty(), "%s has every walkthrough line %s" % [lang, missing.slice(0, 2)])
	_put_back(saved)
	print("TOUR_FLOW %s" % ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)

## Part two (run by tour_more): the snooker walkthrough, Quick Play, switching game, the COACH lesson, Guide.
func _part_two() -> void:
	var g: Node
	var tv
	# --- snooker: restart mid-walkthrough resumes at the saved step, then skip
	Tour().set_state("snooker", 3)
	g = await _open("snooker", "practice")
	tv = g.tour_view
	check(tv.active() and tv.id == "snooker" and tv.step == 3, "snooker resumes at the saved step after a restart")
	var all_sn: Array = Tour().STEPS.snooker.map(func(sd): return sd[0])
	check(all_sn.any(func(t): return "BANK" in t) and all_sn.any(func(t): return "COACH" in t) and all_sn.any(func(t): return "black 7" in t), "the snooker walkthrough teaches values, BANK and COACH")
	# the snooker demos (draw, BANK, COACH) play for real too
	tv.step = 0
	tv._enter()
	while tv.active():
		await _demo_check(g, "snooker")
		if tv.step == Tour().STEPS.snooker.size() - 1:
			break
		tv.advance()
		await _frames(1)
	tv.skip()
	check(not tv.active() and Tour().is_state("snooker", "done"), "Skip ends it and remembers")
	g.queue_free()
	await _frames(2)
	# --- Quick Play: never interrupts a match; a mention once after the face-off
	App.progress = Progress.fresh()
	g = await _open("eight", "cpu")
	check(not g.tour_view.active(), "Quick Play does not start a walkthrough")
	check(Tour().is_state("eight", "offered") and g._tour_offer == "", "Quick Play mentions it once")
	check(g.hud.toast_text.contains("walkthrough"), "the mention is a toast")
	g.queue_free()
	await _frames(2)
	# a character saved in Profile is the one in the very next match's face-off, and the face-off ends by itself
	App.profile_name = "Dmex"
	App.character = "alex"
	g = await _open("eight", "cpu")
	g._open_profile(true)
	await _frames(2)
	var proot: Control = g.modal.root
	var sofia: Button = proot.find_child("Char_sofia", true, false)
	sofia.button_pressed = true
	sofia.pressed.emit()
	(proot.find_child("ProfileSave", true, false) as Button).pressed.emit()
	await _frames(2)
	g._close_modal()
	check(App.character == "sofia", "Profile › Save keeps the new face-off character")
	g.new_game("eight", "cpu")
	await _frames(3)
	var fv = g.faceoff_view
	check(fv != null and fv.has_method("finish") and fv.shown.get("left_char") == "sofia" or (fv != null and fv.has_method("finish") and fv.shown.get("right_char") == "sofia" and fv.shown.get("right_name") == "Dmex"),
		"the next match's face-off shows the new character (%s)" % [fv.shown if fv != null and fv.has_method("finish") else fv])
	var f_end := Time.get_ticks_msec() + 12000
	while g.faceoff_view != null and Time.get_ticks_msec() < f_end:
		await _frames(2)
	check(g.faceoff_view == null, "the face-off ends by itself and the match goes on (not stuck)")
	g.queue_free()
	await _frames(2)
	App.character = "alex"
	g = await _open("eight", "practice")
	check(g.tour_view.active(), "after the mention, the first Practice still runs it")
	# --- Practice switching to Clear table / 9-ball: the 8-ball walkthrough pauses, its step kept
	g.tour_view.advance()
	g.new_game("empty", "practice")
	await _frames(2)
	check(g.free_table and not g.tour_view.active() and str(Tour().state("eight")) == "1", "Clear table stops the 8-ball walkthrough and keeps the step")
	g.new_game("eight", "practice")
	await _frames(2)
	check(g.tour_view.active() and g.tour_view.step == 1, "back to 8-ball: it resumes")
	g.new_game("nine", "practice")
	await _frames(2)
	check(not g.tour_view.active() and str(Tour().state("eight")) == "1", "switching game stops it and keeps the step")
	g.queue_free()
	await _frames(2)
	# --- a COACH lesson starting 8-ball does not start the 8-ball walkthrough; the lesson one runs
	App.progress = Progress.fresh()
	g = await _open("eight", "practice")
	g.tour_view.stop()
	g.lessons.starting = true
	g.new_game("eight", "practice")
	g.lessons.starting = false
	check(not g.tour_view.active(), "a lesson's new rack does not start the 8-ball walkthrough")
	# a real first lesson: the lesson walkthrough starts and points at the lesson card
	g.lessons.pick_game = "eight"
	var starts0: int = g.tour_view.starts
	g.lessons.start(g.lessons.LESSONS.keys()[1])   # tapped, then another lesson picked while the drill is set up
	g.lessons.start(g.lessons.LESSONS.keys()[0])
	var t_end := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < t_end and not (g.tour_view.active() and g.tour_view._target_rect().size != Vector2.ZERO):
		await _frames(2)
	check(g.tour_view.id == "coach" and g.tour_view.step == 0 and g.tour_view._target_rect().size != Vector2.ZERO, "the first COACH lesson starts its walkthrough on the lesson card")
	await _snap(g, "coach_0")
	await _frames(30)
	check(g.tour_view.starts - starts0 == 1 and g.lessons.now.key == g.lessons.LESSONS.keys()[0], "two lesson taps start the lesson walkthrough once, for the lesson on screen (%d)" % (g.tour_view.starts - starts0))
	g.tour_view.advance()
	await _frames(2)
	await _snap(g, "coach_1")
	# COACH's card where the bubble would go first (bottom centre): the bubble moves off it
	var cc: Control = g.hud.coach_card
	var vps := get_viewport().get_visible_rect().size
	cc.visible = true
	cc.size = Vector2(640, 90)
	cc.global_position = Vector2(vps.x / 2 - 320, vps.y - 150)
	await _frames(3)
	check(not g.tour_view._bubble.get_global_rect().intersects(cc.get_global_rect()), "the walkthrough bubble does not cover COACH's card")
	var all_c: Array = Tour().STEPS.coach.map(func(sd): return sd[0])
	g.lessons.stop("")
	await _frames(2)
	check(not g.tour_view.active() and str(Tour().state("coach")) == "1", "ending the lesson ends its walkthrough, step kept")
	check(g.tour_view.id == "" and all_c.any(func(t): return "Green" in t and "gold" in t), "the COACH lesson walkthrough explains green and gold")
	g.queue_free()
	await _frames(2)
	# --- every step has a name, and Guide lists them: a step opens Practice right at it
	for k in ["eight", "snooker"]:
		check(Tour().TOPICS[k].size() == Tour().STEPS[k].size(), "%s: a name for every step" % k)
	var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await _frames(3)
	menu._guide()
	await _frames(3)
	var f8: Node = menu.find_child("Steps_eight", true, false)
	var fs: Node = menu.find_child("Steps_snooker", true, false)
	var bank_b: Node = menu.find_child("Step_eight_6", true, false)
	check(f8 != null and fs != null and bank_b != null and f8.get_child_count() == 1 + 11 and fs.get_child_count() == 1 + 12,
		"Guide lists the steps of each walkthrough (%s, %s)" % [f8.get_child_count() if f8 else -1, fs.get_child_count() if fs else -1])
	menu.queue_free()
	await _frames(2)
	Tour().set_state("eight", 6)
	g = await _open("eight", "practice")
	check(g.tour_view.active() and g.tour_view.step == 6 and "BANK" in g.tour_view._text.text, "a step picked in Guide opens Practice at that step (BANK)")
	g.queue_free()
	await _frames(2)

## A demo step: the demo plays on its own set-up, pots what it shows, then the player's table is back as it was.
func _demo_check(g: Node, game: String) -> void:
	var tv = g.tour_view
	var sd: Array = Tour().STEPS[game][tv.step]
	if sd.size() < 4:
		return
	var kind: String = sd[3]
	var before := {"cue": g.cue.duplicate(), "objects": g.objects.duplicate(true), "shots": g.shots, "free": g.free_table}
	var coach_credits: int = g.ai.credits
	var coach_free: int = preload("res://scenes/game/coach_ai.gd").left_today()
	check(not tv._next.visible, "%s %s demo: no Next until it has played" % [game, kind])
	var t_end := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < t_end and not tv.demoing:
		await _frames(1)
	if kind == "hand":
		var c0: Dictionary = g.cue.duplicate()
		var m0: Dictionary = g.match_state.duplicate(true)
		check(g.demo, "%s ball-in-hand demo: the player's input waits" % game)
		while Time.get_ticks_msec() < t_end and tv.demoing:
			await _frames(1)
		var pts: Array = tv.hand_points
		var zone_ok := pts.size() >= 3
		var anywhere := false
		for q in pts:
			if q[0] == "head" and q[1] > Phys.W / 4 + 0.01:
				zone_ok = false
			if q[0] == "D" and not Rules.in_d({"x": q[1], "y": q[2]}):
				zone_ok = false
			if q[0] == null and q[1] > Phys.W / 4:
				anywhere = true
		check(zone_ok and (anywhere or game == "snooker"), "%s ball-in-hand demo moves the white in the break zone%s %s" % [game, "" if game == "snooker" else " and anywhere after a foul", pts])
		check(g.cue == c0 and g.match_state == m0 and not g.demo and tv._next.visible, "%s ball-in-hand demo: the white is back where it was, Next shown" % game)
		return
	if kind == "character":
		var ch: String = App.character
		while Time.get_ticks_msec() < t_end and tv.demoing:
			await _frames(1)
		var path: Array = tv.character_path
		check(path.slice(0, 2) == ["ProfileBtn", "EditProfile"] and tv.chars_shown.size() == 3 and not (ch in tv.chars_shown) and path[-1] == "ProfileCancel",
			"%s character demo: Settings › Profile › Edit, three other characters tapped, then Cancel %s" % [game, path])
		check(App.character == ch and g.modal == null and tv._next.visible, "%s character demo: the player's character is unchanged, panels closed, Next shown" % game)
		return
	if kind == "cloth":
		var cl: String = App.cloth
		var sz: String = App.board_size
		while Time.get_ticks_msec() < t_end and tv.demoing:
			await _frames(1)
		check(tv.cloths_shown.size() == 3 and not (cl in tv.cloths_shown) and tv.sizes_shown.size() == (0 if game == "snooker" else 2),
			"%s table demo shows the other colours %s and the sizes %s" % [game, tv.cloths_shown, tv.sizes_shown])
		check(tv.settings_opened and g.modal == null, "%s table demo opens the real Settings panel, then closes it" % game)
		check(App.cloth == cl and App.board_size == sz and g.table.cloth == cl, "%s table demo: the player's own colour and size are back, nothing saved" % game)
		check(tv._next.visible, "%s table demo: Next once it has played" % game)
		return
	check(g.demo and g._input_blocked(), "%s %s demo: the player's input waits" % [game, kind])
	await _frames(6)
	if tv.demoing and not tv._demo_area.is_empty() and tv._bubble.visible:
		var area: Rect2 = tv._avoid_rects()[-1]
		check(not tv._bubble.get_global_rect().intersects(area.grow(-40)), "%s %s demo: the walkthrough box is off the shot" % [game, kind])
	var panel_overlap := false
	var prun := 0
	var panel_seen := false
	var scratch_tag := false
	var card_overlap := []   # frames in a row the card overlaps (the box takes a frame to move off a new card)
	var run := 0
	var empty_plan := false
	while Time.get_ticks_msec() < t_end and tv.demoing:
		await _frames(1)
		var card: Control = g.hud.coach_card
		var hit := ""
		if card != null and card.visible:
			for o: Control in [g.hud.spin_panel, tv._bubble]:
				if o.visible and card.get_global_rect().intersects(o.get_global_rect()):
					hit = "SPIN" if o == g.hud.spin_panel else "box"
		run = run + 1 if hit != "" else 0
		if run > 3:
			card_overlap.append([hit, card.get_global_rect(), tv._bubble.get_global_rect(), g.hud.spin_panel.visible])
		# COACH asked to plan the emptied demo table (its card then says "No pot here")
		empty_plan = empty_plan or (g.ai.on and g._active().is_empty() and g.ai.plan_for == g.ai.key())
		if g.hud.spin_panel.visible and tv._bubble.visible:
			panel_seen = true
			# (a panel that just opened or moved: the box moves off it on the next frame or two)
			prun = prun + 1 if tv._bubble.get_global_rect().intersects(g.hud.spin_panel.get_global_rect()) else 0
			if prun > 3 and not panel_overlap:
				panel_overlap = true
				print("OVERLAP spin=", g.hud.spin_panel.get_global_rect(), " box=", tv._bubble.get_global_rect(), " vp=", tv.get_viewport_rect().size)
		scratch_tag = scratch_tag or (g.hud.miss_tag.visible and g.hud.miss_label.text == "Scratch")
	var sh: Array = tv.demo_shots
	if panel_seen:
		check(not panel_overlap, "%s %s demo: the SPIN panel and the walkthrough box do not overlap" % [game, kind])
	if not sh.any(func(x): return x.scratch):
		check(not scratch_tag, "%s %s demo: no Scratch warning for a shot that keeps the white on the table" % [game, kind])
	match kind:
		"values":
			var colour_ok: bool = sh.size() == 2 and sh[1].pots.size() == 1 and int(sh[1].pots[0]) >= 16 and sh[1].points == int(sh[1].pots[0]) - 14
			check(sh.size() == 2 and sh[0].pots == [1] and sh[0].points == 1 and sh[0].foul == null and colour_ok and sh[1].foul == null,
				"snooker values demo: a red (+1), then a colour (+its value) under the real rules %s" % [sh])
		"twocolours":
			check(sh.size() == 1 and sh[0].pots.has(16) and sh[0].pots.has(17) and str(sh[0].foul) == "Multiple colours potted",
				"snooker foul demo: two colours in one shot is called a foul %s" % [sh])
		"bank":
			check(sh.size() == 1 and sh[0].pots == [1] and not sh[0].scratch, "%s BANK demo pots the ball off the cushion %s" % [game, sh])
		"coach":
			check(tv.coach_seen.size() == 2 and tv.coach_seen.all(func(c): return c[0] and c[1] and c[2] == "pot"),
				"%s COACH demo is COACH itself: the button on and its card showing the shot, for both shots %s" % [game, tv.coach_seen])
			check(card_overlap.is_empty(), "%s COACH demo: COACH's card covers neither the SPIN panel nor the walkthrough box %s" % [game, card_overlap.slice(0, 1)])
			check(not empty_plan, "%s COACH demo: COACH is off once the shots are played (no plan on the emptied table)" % game)
			# plain: no draw and no side either (review R19-O8)
			check(sh.size() == 2 and absf(float(sh[1].top)) <= 0.15 and absf(float(sh[1].played[1])) <= 0.15, "%s COACH demo: one draw shot; the second ball is played plain (no draw, no side) %s" % [game, sh.map(func(x): return x.played)])
			check(not preload("res://scenes/game/coach_ai.gd").unlimited(), "(the test machine has no COACH Pro: the free checks mean something)")
			check(not g.ai.on and g.ai.credits == coach_credits and preload("res://scenes/game/coach_ai.gd").left_today() == coach_free, "%s COACH demo is free and leaves COACH off as it was" % game)
			check(tv.spin_opens == 1, "%s COACH demo: SPIN opens for the draw shot only, not for the second shot (%d)" % [game, tv.spin_opens])
			var c0: Array = Tour().DEMOS[game].coach.cue
			var back: bool = sh.size() == 2 and Vector2(sh[0].end[0], sh[0].end[1]).distance_to(Vector2(c0[0], c0[1])) > 12.0
			check(tv.spin_shown and panel_seen, "%s COACH demo opens SPIN with the dot low before the draw shot" % game)
			check(back, "%s COACH demo: the draw brings the white back %s" % [game, sh])
			check(sh.size() == 2 and sh[0].pots == [1] and sh[0].top < -0.1 and sh[1].pots == [2] and not sh[0].scratch and not sh[1].scratch,
				"%s COACH demo: COACH pots ball 1 with draw for position, then pots ball 2 %s" % [game, sh])
	check(g.cue == before.cue and g.objects == before.objects and g.shots == before.shots and g.free_table == before.free and not g.demo and g.match_state.get("winner") == null,
		"%s %s demo: the player's table is back as it was, nothing won or counted" % [game, kind])
	check(tv._next.visible, "%s %s demo: Next once it has played" % [game, kind])
	check(tv._text.visible, "%s %s demo: the walkthrough line is back in full after the demo" % [game, kind])

## The player's own moves while a demo plays (Opus review, round 16): none of them reaches the demo or the table.
func _demo_races() -> void:
	# Next tapped while the player's shot still rolls: the BANK demo waits for the balls, then plays, then Next
	Tour().set_state("eight", 5)
	var g: Node = await _open("eight", "practice")
	var tv = g.tour_view
	g.power = 70.0
	g._execute_shot()
	tv.advance()
	await _wait_s(1.2)
	check(g.playing and not tv.demoing and not tv._next.visible, "BANK demo waits while the player's shot still rolls")
	var t_end := Time.get_ticks_msec() + 60000
	while not tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(tv.demoing, "BANK demo starts once the balls stop")
	# the power bar and COACH do nothing during a demo
	g._on_pull_started()
	check(not g.charging, "a pull on the power bar during a demo does not start a shot")
	g.ai.press(true)
	check(not g.ai.on, "COACH does not switch on (or charge) during a demo")
	while tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(tv._next.visible and tv.demo_shots.size() == 1, "BANK demo played after the wait, Next shown")
	g.queue_free()
	await _frames(2)
	# the player's spin comes back after a demo
	Tour().set_state("eight", 6)
	g = await _open("eight", "practice")
	tv = g.tour_view
	g.top = 0.4
	g.side = -0.2
	t_end = Time.get_ticks_msec() + 60000
	while not tv._next.visible and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(is_equal_approx(g.top, 0.4) and is_equal_approx(g.side, -0.2), "the player's spin is back after a demo (%s, %s)" % [g.top, g.side])
	# a new rack during the demo: no demo shot lands on it
	tv.watch_again()
	while not tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	await _wait_s(0.3)
	g.activity_id = "a new rack"
	var rolled := false
	while tv.demoing and Time.get_ticks_msec() < t_end:
		rolled = rolled or g.playing
		await _frames(1)
	check(not rolled and tv.demo_shots.is_empty() and not g.demo and tv._next.visible, "a new rack during a demo: no demo shot is played on it, Next shown")
	g.queue_free()
	await _frames(2)
	# a new rack during the ball-in-hand demo keeps its own ball-in-hand state
	Tour().set_state("eight", 0)
	g = await _open("eight", "practice")
	tv = g.tour_view
	t_end = Time.get_ticks_msec() + 60000
	while not tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	await _wait_s(0.3)
	g.activity_id = "another rack"
	g.match_state.ballInHand = false
	g.match_state.placement = "head"
	while tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(g.match_state.ballInHand == false and g.match_state.placement == "head", "a new rack during the ball-in-hand demo keeps its own state")
	g.queue_free()
	await _frames(2)
	# Practice left in the middle of the table demo: the player's colour and size are back
	var mine: String = App.cloth
	var my_size: String = App.board_size
	Tour().set_state("eight", Tour().TOPICS["eight"].find("Table"))
	g = await _open("eight", "practice")
	tv = g.tour_view
	t_end = Time.get_ticks_msec() + 30000
	while tv.cloths_shown.size() < 1 and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(App.cloth != mine, "the table demo has changed the colour on screen")
	g.queue_free()
	await _frames(3)
	check(App.cloth == mine and App.board_size == my_size, "leaving mid-way through the table demo puts the player's colour and size back")
	await _wait_s(1.5)
	# a drag on the SPIN panel while the demo shows it does not change the demo shot
	Tour().set_state("eight", 7)
	g = await _open("eight", "practice")
	tv = g.tour_view
	t_end = Time.get_ticks_msec() + 90000
	while not g.hud.spin_panel.visible and Time.get_ticks_msec() < t_end:
		await _frames(1)
	g.hud._set_spin(0.6, 0.0)   # what the dot does under a finger
	while not tv._next.visible and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(tv.demo_shots.size() == 2 and is_equal_approx(float(tv.demo_shots[0].played[0]), float(tv.demo_shots[0].top)) and float(tv.demo_shots[0].played[0]) < -0.1 and tv.demo_shots[1].pots == [2], "a drag on SPIN during the demo: the draw is still played as COACH planned %s" % [tv.demo_shots])
	g.queue_free()
	await _frames(2)
	# Skip during a demo: it stops at the next beat and the player's table is back
	Tour().set_state("eight", 6)
	g = await _open("eight", "practice")
	tv = g.tour_view
	var cue0: Dictionary = g.cue.duplicate()
	t_end = Time.get_ticks_msec() + 30000
	while not tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	await _wait_s(0.3)
	tv.skip()
	await _wait_s(2.0)
	check(not g.demo and not tv.demoing and tv.demo_shots.is_empty() and g.cue == cue0 and not g._input_blocked(), "Skip during a demo: no demo shot, the player's table and input are back at once")
	g.ai.press(true)
	await _frames(2)
	check(g.ai.on, "after Skip, COACH answers the button again")
	g.ai.set_on(false)
	g.queue_free()
	await _frames(2)
	# a pull held when a demo is due: the demo waits for the release
	Tour().set_state("eight", 6)
	g = await _open("eight", "practice")
	tv = g.tour_view
	g._on_pull_started()
	await _wait_s(1.5)
	check(g.charging and not tv.demoing, "a pull held: the demo waits instead of starting under the player's finger")
	g._on_pull_cancelled()
	t_end = Time.get_ticks_msec() + 30000
	while not tv._next.visible and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(tv.demo_shots.size() == 1, "the demo plays once the pull is let go")
	# Undo during a demo does nothing (the demo puts the table back itself)
	g.undo_state = {"cue": {"id": 0, "x": 20.0, "y": 20.0, "active": true}, "objects": [], "match": g.match_state.duplicate(true), "shots": 0}
	tv.watch_again()
	while not tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	g._undo()
	check(g.objects.size() == 1 and g.cue.x != 20.0, "Undo during a demo does nothing to the demo table")
	g.queue_free()
	await _frames(2)
	# the ball-in-hand demo with the player's COACH on: off while the white moves, back on after, nothing used
	Tour().set_state("eight", 0)
	g = await _open("eight", "practice")
	tv = g.tour_view
	g.ai.credits = 3
	g.ai.set_on(true)
	t_end = Time.get_ticks_msec() + 60000
	while not tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	await _wait_s(0.5)
	check(not g.ai.on, "COACH is off while the ball-in-hand demo moves the white")
	while not tv._next.visible and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(g.ai.on and g.ai.credits == 3, "COACH is back on after the ball-in-hand demo, with all 3 shots")
	g.queue_free()
	await _frames(2)
	# COACH that the player had on: off for the demo (which uses none of their COACH shots), back on after
	Tour().set_state("eight", 7)
	g = await _open("eight", "practice")
	tv = g.tour_view
	g.ai.credits = 3
	g.ai.set_on(true)
	t_end = Time.get_ticks_msec() + 90000
	while not tv.demoing and Time.get_ticks_msec() < t_end:
		await _frames(1)
	while not tv._next.visible and Time.get_ticks_msec() < t_end:
		await _frames(1)
	check(g.ai.on and g.ai.credits == 3 and tv.coach_seen.size() == 2, "the player's COACH is back on after the COACH demo, with all 3 shots (%s, %d)" % [g.ai.on, g.ai.credits])
	g.queue_free()
	await _frames(2)
	# a panel the player had open is theirs: the table and character demos neither use nor close it
	for at in [Tour().TOPICS["eight"].find("Table"), Tour().TOPICS["eight"].find("Character")]:
		Tour().set_state("eight", at)
		g = await _open("eight", "practice")
		tv = g.tour_view
		g._open_settings()
		var mine_modal = g.modal
		t_end = Time.get_ticks_msec() + 30000
		while not tv._next.visible and Time.get_ticks_msec() < t_end:
			await _frames(1)
		check(g.modal == mine_modal and App.cloth == mine and tv.cloths_shown.is_empty() and tv.chars_shown.is_empty(),
			"step %d demo leaves the player's open panel alone" % at)
		g._close_modal()
		g.queue_free()
		await _frames(2)

func _wait_s(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func Tour():
	return preload("res://scenes/game/tour.gd")

func _open(game: String, mode: String) -> Node:
	App.launch = {"game": game, "mode": mode, "level": "medium", "cue": "oak"}
	var g: Node = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await _frames(3)
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	var t_end := Time.get_ticks_msec() + 8000
	while g.faceoff_view != null and Time.get_ticks_msec() < t_end:
		await _frames(1)
	await _frames(2)
	return g

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _snap(g: Node, name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await _frames(4)
	get_viewport().get_texture().get_image().save_png(shots_dir.path_join("tour_%s.png" % name))
