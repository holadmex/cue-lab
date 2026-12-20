extends Node
## Round 39, "careful check" (owner 2026-12-19): COACH's card waits for the fine plan before it shows a shot. On the
## phone the fine pass was cut off after 3 s on every 8-ball plan (quick 1.5-2.0 s, cut off at 4.5-5.0 s), so the
## shot shown was the quick one. Slow phone frames are made here by sleeping in the frames of the fine pass: COACH
## thinks in 12 ms slices, one a frame. How many slices it needs depends on the machine (CI's runner did it in 1.4 s at
## a 20 ms sleep, round 40) and on the CPU's clock, which drops while the test sleeps (first review R40: 19.8 s on this
## laptop with a sleep set from a full-speed count). So a first run counts the frames at full speed, the sleep is set
## from that so the slowed frames alone take about HOLD_MS, and after HOLD_MS the fine pass runs on at full speed:
## over 3.5 s on a fast machine, well under FINE_CAP on a slow or busy one.
##   1. fine_wait_over: FINE_CAP s at most, and the wait ends with CLOCK_KEEP s left on the shot clock
##   2. Practice, slow frames: the fine pass takes over 3 s and the card waits for it (no shot shown before it is in)
##   3. Quick Play, the shot clock at 31 s: the card stops waiting at 25 s and shows the quick plan; the player keeps
##      25 s to play it
##   4. the shot clock is 45 s in every game
const AI := preload("res://scenes/game/coach_ai.gd")
var fails := 0
const HOLD_MS := 6000   # the fine pass's frames are slowed for this long at most

func ok(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		fails += 1

func lay(g: Node) -> void:
	# seven balls, two of them close to pockets: a pot plan with enough to weigh that the fine pass takes a while
	for id in [1, 2, 3, 4, 5, 6, 7]:
		g._tray_add(id)
	var at := [[200.0, 22.0], [150.0, 70.0], [100.0, 40.0], [60.0, 100.0], [180.0, 100.0], [215.0, 108.0], [130.0, 20.0]]
	for i in g.objects.size():
		g.objects[i].x = at[i][0]
		g.objects[i].y = at[i][1]
	g.cue = {"x": 110.0, "y": 75.0, "id": 0, "active": true}
	g.editing = false
	g.hud.hide_tray()
	g._place_balls()
	g._sync_hud()
	g._schedule()

func start(mode: String) -> Node:
	App.launch = {"game": "empty", "mode": "practice", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	lay(g)
	if mode == "cpu":
		g.mode = "cpu"
		g.match_state.breaking = false
		g.match_state.ballInHand = false
		g.match_state.turn = "human"
	await get_tree().create_timer(0.3).timeout
	return g

## COACH on, then frames until a plan shows: [ms to the plan, a shot shown while the fine pass still ran, ms of the
## fine pass alone (from the frame it started), the shot clock when the fine pass started]
## sleep_ms: slept in each frame of the fine pass during its first HOLD_MS (slow phone frames)
func coach_until_plan(g: Node, limit_ms: int, fine_clock := -1.0, sleep_ms := 0) -> Array:
	g.ai.credits = 99
	g.ai.set_on(true)
	var t0 := Time.get_ticks_msec()
	var early := false
	var t_fine := -1
	var clock_fine := -1.0
	var fine_frames := 0
	while g.ai.plan == null and Time.get_ticks_msec() - t0 < limit_ms:
		await get_tree().process_frame
		if g.ai._polish != null:
			fine_frames += 1
		if g.ai._polish != null and t_fine < 0:
			t_fine = Time.get_ticks_msec()
			if fine_clock > 0.0:
				g.clock_left = fine_clock   # the clock when the fine pass starts, whatever the quick pass took
			clock_fine = g.clock_left
		if g.ai._polish != null and g.ai.plan != null:
			early = true
		if sleep_ms > 0 and g.ai._polish != null and t_fine >= 0 and Time.get_ticks_msec() - t_fine < HOLD_MS:
			OS.delay_msec(sleep_ms)
	return [Time.get_ticks_msec() - t0, early, Time.get_ticks_msec() - t_fine if t_fine >= 0 else -1, clock_fine, fine_frames]

func _ready() -> void:
	App.OFFLINE = true
	# 1
	ok(not AI.fine_wait_over(0.0, 0.0) and not AI.fine_wait_over(AI.FINE_CAP - 0.1, 0.0), "no clock: the card waits up to FINE_CAP (%.0f s)" % AI.FINE_CAP)
	ok(AI.fine_wait_over(AI.FINE_CAP, 0.0) and AI.fine_wait_over(AI.FINE_CAP, 44.0), "never longer than FINE_CAP, clock or not")
	ok(not AI.fine_wait_over(4.0, 30.0) and not AI.fine_wait_over(10.0, AI.CLOCK_KEEP + 0.1), "with the clock above CLOCK_KEEP (%.0f s) the card keeps waiting past the old 3 s" % AI.CLOCK_KEEP)
	ok(AI.fine_wait_over(AI.FINE_FLOOR, AI.CLOCK_KEEP) and not AI.fine_wait_over(AI.FINE_FLOOR - 0.5, AI.CLOCK_KEEP) and not AI.fine_wait_over(0.0, 18.0),
		"the clock at CLOCK_KEEP: the wait ends after FINE_FLOOR (%.0f s), so COACH asked late still gets its careful look" % AI.FINE_FLOOR)
	ok(AI.fine_wait_over(0.0, AI.CLOCK_LAST) and AI.fine_wait_over(0.0, 4.0), "the clock at CLOCK_LAST (%.0f s): the wait ends at once" % AI.CLOCK_LAST)
	ok(AI.FINE_CAP >= 15.0 and AI.FINE_CAP <= 20.0 and AI.CLOCK_KEEP >= 20.0 and AI.CLOCK_KEEP < 45.0, "limits: cap %.0f s, the player keeps %.0f s of 45" % [AI.FINE_CAP, AI.CLOCK_KEEP])
	# calibration: the fine pass's frames at full speed, then a sleep that makes that many frames last HOLD_MS
	var g: Node = await start("practice")
	var r: Array = await coach_until_plan(g, 40000)
	var frames := maxi(1, int(r[4]))
	var sleep_ms := clampi(int(float(HOLD_MS) / frames), 30, 600)
	if int(r[2]) > 3500:
		sleep_ms = 0   # this machine is already as slow as the phone: sleeping on top could run past FINE_CAP (second review R40)
	print("calibration: fine pass %d frames, %d ms at full speed: sleep %d ms a frame" % [frames, int(r[2]), sleep_ms])
	g.queue_free()
	await get_tree().process_frame
	# 2
	g = await start("practice")
	r = await coach_until_plan(g, 40000, -1.0, sleep_ms)
	var fine_ms := int(r[2])
	print("practice: plan after %d ms, fine pass %d ms in %d frames, fine %s, kind %s" % [int(r[0]), fine_ms, int(r[4]), g.ai.fine_state, g.ai.plan.get("kind") if g.ai.plan != null else "none"])
	ok(g.ai.plan != null and g.ai.plan.get("kind") == "pot", "a pot plan shows")
	ok(fine_ms > 3500, "slow frames: the fine pass took longer than the old 3 s wait (%d ms)" % fine_ms)
	ok(g.ai.fine_state == "ready", "the card waited for the fine plan (%s)" % g.ai.fine_state)
	ok(not r[1], "no shot shown while the fine pass still ran")
	g.queue_free()
	await get_tree().process_frame
	# 3
	g = await start("cpu")
	g.clock_turn = "human"
	g.clock_left = 44.0
	# 1 s above CLOCK_KEEP when the fine pass starts: on these frames it takes well over FINE_FLOOR (part 2), so the
	# wait always ends on the clock (first review R39: seeding 31 s left it depend on how long the quick pass took)
	r = await coach_until_plan(g, 40000, AI.CLOCK_KEEP + 1.0, sleep_ms)
	print("quick play: plan after %d ms, fine pass started at %.1f s on the clock, %d frames, fine %s, clock %.1f s" % [int(r[0]), float(r[3]), int(r[4]), g.ai.fine_state, g.clock_left])
	ok(float(r[3]) > AI.CLOCK_KEEP, "(the fine pass started above %.0f s: at %.1f s)" % [AI.CLOCK_KEEP, float(r[3])])
	ok(g.ai.plan != null and g.ai.plan.get("kind") == "pot", "Quick Play: a pot plan shows")
	ok(g.ai.fine_state == "cut off", "the clock reached %.0f s: the card stopped waiting (%s)" % [AI.CLOCK_KEEP, g.ai.fine_state])
	ok(g.clock_left > AI.CLOCK_KEEP - AI.FINE_FLOOR - 1.5 and g.clock_left <= AI.CLOCK_KEEP, "the player keeps about %.0f s to play (%.1f s left)" % [AI.CLOCK_KEEP - AI.FINE_FLOOR, g.clock_left])
	# 4
	for game in ["eight", "nine", "uk", "snooker"]:
		g.game = game
		g.clock_left = 0.0
		g._run_clock(0.0)
		ok(is_equal_approx(g.clock_left, 45.0), "%s shot clock starts at 45 s (%.1f)" % [game, g.clock_left])
	g.game = "empty"
	g.queue_free()
	await get_tree().process_frame
	print("coach_careful failures ", fails)
	get_tree().quit(1 if fails else 0)
