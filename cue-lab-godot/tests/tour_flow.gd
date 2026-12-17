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

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("shots="):
			shots_dir = a.substr(6)
	get_tree().root.size = Vector2i(2340, 1080)   # the phone's shape (headless starts square)
	App.OFFLINE = true
	App.character = "alex"
	var saved := FileAccess.get_file_as_bytes("user://progress.json")   # the test writes progress; put the real one back
	App.progress = Progress.fresh()
	var before := App.progress.duplicate(true)
	# --- 8-ball Practice, first time: the walkthrough starts at step one
	var g: Node = await _open("eight", "practice")
	var tv = g.tour_view
	check(tv.active() and tv.id == "eight" and tv.step == 0, "8-ball Practice starts the 8-ball walkthrough")
	await _snap(g, "eight_0")
	await _frames(3)
	check(tv.step == 0, "aim step waits for the player")
	g.angle += 12.0
	await _frames(2)
	check(tv.step == 0, "the stick turning by itself (a lesson laying out) is not the player aiming")
	g.drag = "aim"
	await _frames(1)
	g.drag = null
	await _frames(2)
	check(tv.step == 1, "aiming with the finger moves on")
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
	check(tv.step == 2 and str(Tour().state("eight")) == "2", "a finished shot moves on after a new rack, and the step is saved")
	g._result_popup = RefCounted.new()
	await _frames(1)
	check(not tv.visible, "the walkthrough hides under the result card")
	g._result_popup = null
	await _frames(1)
	await _snap(g, "eight_2")
	g.hud.spin_panel.visible = true
	await _frames(2)
	check(tv.step == 3, "opening SPIN moves on")
	await _snap(g, "eight_3")
	g.top = -.5
	await _frames(2)
	check(tv.step == 3, "the spin step waits for the panel to close")
	g.hud.spin_panel.visible = false
	await _frames(2)
	check(tv.step == 4, "closing the spin panel moves on")
	var texts := []
	while tv.active():
		texts.append(tv._text.text)
		await _snap(g, "eight_%d" % tv.step)
		check(tv._next.visible, "Next shown on step %d" % tv.step)
		tv.advance()
		await _frames(1)
	check(texts.any(func(t): return "BANK" in t) and texts.any(func(t): return "COACH" in t), "the 8-ball walkthrough teaches BANK and COACH")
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
	Tour().set_state("eight", 3)
	g = await _open("eight", "practice")
	check(g.tour_view.step == 2, "resuming at the spin step goes back to opening SPIN")
	g.queue_free()
	await _frames(2)
	Tour().set_state("eight", "done")
	# --- snooker: restart mid-walkthrough resumes at the saved step, then skip
	Tour().set_state("snooker", 3)
	g = await _open("snooker", "practice")
	tv = g.tour_view
	check(tv.active() and tv.id == "snooker" and tv.step == 3, "snooker resumes at the saved step after a restart")
	var all_sn: Array = Tour().STEPS.snooker.map(func(sd): return sd[0])
	check(all_sn.any(func(t): return "BANK" in t) and all_sn.any(func(t): return "COACH" in t) and all_sn.any(func(t): return "black 7" in t), "the snooker walkthrough teaches values, BANK and COACH")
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
	for lang in ["pt", "es", "ar", "tr", "id", "it", "zh", "zh_Hant"]:
		var strs: Dictionary = App.I18n.strings(lang)
		var missing := lines.filter(func(l): return not strs.has(l) or str(strs[l]).strip_edges() == "")
		check(missing.is_empty(), "%s has every walkthrough line %s" % [lang, missing.slice(0, 2)])
	if saved.size() > 0:
		var f := FileAccess.open("user://progress.json", FileAccess.WRITE)
		f.store_buffer(saved)
		f.close()
	print("TOUR_FLOW %s" % ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)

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
