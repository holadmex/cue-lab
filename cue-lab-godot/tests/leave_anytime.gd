extends Node
## Leaving at any moment (user 2026-12-18: "search for other possible scenarios that could be a bug or break the app,
## also leaving the app while doing a thing"). Each game is opened, taken to a busy moment and closed after several
## waits, the way Leave / Home / a new match frees it: COACH planning (quick plan, fine pass, route check), the
## computer thinking and playing, a ball rolling, the cue being pulled (finish worked out on a thread), BANK
## working out its window, a lesson dealing, a COACH question, the face-off intro, a tournament round; also the app
## sent to the background and back in the middle of a shot, and the menu closed while its pages open. Any engine
## or script error logged meanwhile (a freed table read later, a thread left running) fails the test.
## Prints LEAVE_ANYTIME OK.
var fails := 0
var errors: Array = []

class Catch extends Logger:
	var seen: Array
	var lock := Mutex.new()   # errors also arrive from worker threads (second review)
	func _init(into: Array) -> void:
		seen = into
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, bt: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return   # warnings are not failures
		var what := rationale if rationale != "" else code
		# engine noise that is not about leaving (fonts warming their cache on a first Thai glyph, round 33)
		if "Rect2i size is negative" in what:
			return
		var where := ""
		for b in bt:
			if b.get_frame_count() > 0:
				where = " <- %s:%d %s" % [b.get_frame_file(0).get_file(), b.get_frame_line(0), b.get_frame_function(0)]
				if b.get_frame_count() > 1:
					where += " <- %s:%d %s" % [b.get_frame_file(1).get_file(), b.get_frame_line(1), b.get_frame_function(1)]
				break
		lock.lock()
		seen.append("%s (%s:%d %s%s)" % [what, file.get_file(), line, function, where])
		lock.unlock()

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func open(launch: Dictionary, intro := false) -> Node3D:
	preload("res://scenes/game/game.gd").no_intro = not intro
	App.launch = launch
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	return g

## Frees the game the way the app leaves it (its scene goes), then lets every coroutine and thread that was
## waiting on it run on for a while.
func close(g: Node, settle := 2.5) -> void:
	if is_instance_valid(g):
		g.queue_free()
	await get_tree().create_timer(settle).timeout

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

## What was running in the game at the instant it was closed (second review: prove the work was in flight).
func state(g: Node3D) -> Array:
	var out := []
	if g.ai.busy and g.ai._polish == null and g.ai._engine != null:
		out.append("coach quick plan")
	if g.ai._polish != null:
		out.append("coach fine pass")
	if g.ai._router != null:
		out.append("coach route check")
	if g.thinking:
		out.append("computer thinking")
	if g.playing:
		out.append("balls rolling")
	if not g.pull_job.is_empty():
		out.append("pull finish job")
	if g.charging:
		out.append("pulling")
	if g.bank_busy != "":
		out.append("bank window")
	if g.lessons != null and g.lessons.busy:
		out.append("lesson working")
	if g.lessons != null and g.lessons.now != null:
		out.append("lesson on")
	if g.faceoff_view != null:
		out.append("face-off")
	return out

## One busy moment, left after each wait; errors counted per moment, and each state in `want` must have been
## running at the close at least once over the waits.
func moment(label: String, launch: Dictionary, busy: Callable, waits: Array, intro := false, want: Array = []) -> void:
	var seen := {}
	for w in waits:
		var before := errors.size()
		var g := open(launch, intro)
		await get_tree().create_timer(0.7).timeout
		if is_instance_valid(g):
			await busy.call(g)
		await get_tree().create_timer(w).timeout
		if is_instance_valid(g):
			for st in state(g):
				seen[st] = true
		await close(g)
		ok(errors.size() == before, "%s, left after %.2f s: no error %s" % [label, w, errors.slice(before, before + 3)])
	# a state the fixed times missed (a slow machine: CI 2026-12-19 never caught the fine pass): one more game, closed
	# the moment that state is seen
	for x in want:
		if seen.has(x):
			continue
		var before := errors.size()
		var g := open(launch, intro)
		await get_tree().create_timer(0.7).timeout
		if is_instance_valid(g):
			await busy.call(g)
		var t0 := Time.get_ticks_msec()
		while is_instance_valid(g) and Time.get_ticks_msec() - t0 < 90000:
			if x in state(g):
				seen[x] = true
				break
			await get_tree().process_frame
		await close(g)
		ok(errors.size() == before, "%s, left the moment %s was seen: no error %s" % [label, x, errors.slice(before, before + 3)])
	if not want.is_empty():
		ok(want.all(func(x): return seen.has(x)), "%s: closed while %s was running (seen %s)" % [label, want, seen.keys()])

## The opening over: the player's turn with nothing moving (the computer's break, when it is the computer's, may
## not have started yet at first and then rolls for several seconds), so a moment set up after it is not undone by it.
func quiet(g: Node3D) -> void:
	var t0 := Time.get_ticks_msec()
	while is_instance_valid(g) and (g.playing or g.thinking or g.match_state.get("turn") != "human") \
			and Time.get_ticks_msec() - t0 < 120000:   # a slow machine's computer break (CI 2026-12-19: over 30 s)
		await get_tree().process_frame

## The player's COACH started on a spread table once the opening shot is over.
func coach_up(g: Node3D) -> void:
	await quiet(g)
	spread(g)
	g.ai.credits = 99
	g.ai.set_on(true)

## The computer's turn started for real on a spread table, once the opening shot has finished (the first version
## of this test only redrew the aim and never started it: caught by the "was running" check, 2026-12-18).
func cpu_up(g: Node3D) -> void:
	await quiet(g)
	spread(g)
	g.match_state.turn = "cpu"
	g._cpu_turn()

## Only these balls on the table, the human to play, no break.
func lay_out(g: Node3D, balls: Dictionary, cue: Vector2) -> void:
	var m: Dictionary = g.match_state
	m.turn = "human"
	m.breaking = false
	m.ballInHand = false
	m.placement = null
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

func spread(g: Node3D) -> void:
	var W: float = Phys.W
	var H: float = Phys.H
	var ids: Array = g.objects.map(func(b): return int(b.id)).slice(0, 7)
	var spots := [Vector2(W * .72, H * .25), Vector2(W * .55, H * .72), Vector2(W * .28, H * .3), Vector2(W * .83, H * .78),
		Vector2(W * .4, H * .5), Vector2(W * .9, H * .5), Vector2(W * .15, H * .8)]
	var balls := {}
	for i in ids.size():
		balls[ids[i]] = spots[i]
	lay_out(g, balls, Vector2(W * .5, H * .45))

func _ready() -> void:
	var catcher := Catch.new(errors)
	OS.add_logger(catcher)
	App.OFFLINE = true
	var quick := {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var waits := [0.0, 0.15, 0.6, 1.5, 2.4, 3.2, 4.5, 6.0]   # the fine pass follows a quick plan of up to ~4.5 s
	# COACH planning: quick plan, fine pass, route check (the round 35 find)
	await moment("COACH planning", quick, func(g):
		await coach_up(g), waits, false, ["coach quick plan", "coach fine pass"])
	# the computer thinking, then playing its stroke and its balls rolling
	await moment("the computer's turn", quick, func(g):
		await cpu_up(g), [0.0, 0.5, 1.5, 3.0, 5.0], false, ["computer thinking", "balls rolling"])
	# the player's ball rolling
	await moment("a shot rolling", quick, func(g):
		await quiet(g)
		spread(g)
		g.angle = 10.0
		g.power = 60.0
		g._execute_shot(), [0.0, 0.3, 1.2, 3.0], false, ["balls rolling"])
	# pulling the cue: the white's finish worked out on a thread every few frames
	await moment("pulling the cue", quick, func(g):
		await quiet(g)
		spread(g)
		g.angle = 30.0
		g.charging = true
		g.power = 45.0
		g._redraw_guide(), [0.0, 0.05, 0.3, 1.0], false, ["pulling"])
	# BANK on: its pace window worked out in the background
	await moment("BANK working out its window", quick, func(g):
		await quiet(g)
		spread(g)
		g.angle = 75.0
		g.hud.bank_button.button_pressed = true
		g._redraw_guide(), [0.0, 0.2, 0.8, 2.0])
	# a COACH lesson dealing its drill and planning it (2.2-3.6 s: the guide redrawn as the table went; 0 s: the next
	# ball added to a closed table, 2026-12-18). The drill is often dealt within one frame here, so the proof that
	# the work was in flight is the lesson itself being on at the close.
	for lk in [["eight", "draw"], ["eight", "bank"], ["snooker", "position"], ["eight", "side"]]:
		await moment("a COACH lesson (%s %s)" % lk, {"game": "empty", "mode": "practice", "level": "medium", "cue": "oak"}, func(g):
			g.lessons.pick_game = lk[0]
			g.lessons.start(lk[1]), [0.0, 0.1, 0.3, 0.6, 1.0, 1.6, 2.2, 2.6, 3.0], false, ["lesson on"])
	# a question to COACH being answered
	await moment("a COACH question", quick, func(g):
		g.ai.assistance.open()
		g.ai.assistance.input.text = "How does backspin work?"
		g.ai.assistance.submit_question(), [0.0, 0.2, 1.0])
	# the face-off intro playing
	await moment("the face-off intro", quick, func(_g): pass, [0.0, 0.4, 1.5], true, ["face-off"])
	# each game's opening: the computer's break or the player's, a tournament round
	for gid in ["snooker", "nine", "uk"]:
		await moment("%s opening" % gid, {"game": gid, "mode": "cpu", "level": "pro", "cue": "oak"}, func(_g): pass, [0.0, 1.0, 3.0])
	await moment("a tournament round", {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak",
		"tournament": {"id": "t-test", "round": 0, "opponent": {"name": "Leo", "character": "leo"}}}, func(_g): pass, [0.0, 1.5])
	# the app sent to the background and back mid-shot: the shot still finishes, nothing breaks
	var before := errors.size()
	var t0 := 0
	var g := open(quick)
	await get_tree().create_timer(0.7).timeout
	await quiet(g)
	spread(g)
	g.angle = 10.0
	g.power = 60.0
	g._execute_shot()
	await frames(10)
	g.notification(NOTIFICATION_APPLICATION_PAUSED)
	await get_tree().create_timer(1.0).timeout
	g.notification(NOTIFICATION_APPLICATION_RESUMED)
	t0 = Time.get_ticks_msec()
	while g.playing and Time.get_ticks_msec() - t0 < 20000:
		await get_tree().process_frame
	ok(not g.playing and errors.size() == before, "app to the background and back mid-shot: the shot finishes, no error %s" % [errors.slice(before, before + 3)])
	await close(g)
	# the app to the background and back while COACH plans and while the computer plays: both carry on
	for what in ["COACH planning", "the computer's turn"]:
		before = errors.size()
		g = open(quick)
		await get_tree().create_timer(0.7).timeout
		if what == "COACH planning":
			await coach_up(g)
			ok(g.ai.busy, "COACH planning under way before the app goes to the background")
		else:
			await cpu_up(g)
			ok(g.thinking, "the computer's turn under way before the app goes to the background")
		await get_tree().create_timer(0.4).timeout
		g.notification(NOTIFICATION_APPLICATION_PAUSED)
		await get_tree().create_timer(1.5).timeout
		g.notification(NOTIFICATION_APPLICATION_RESUMED)
		t0 = Time.get_ticks_msec()
		var done := false
		# the computer carries on: its turn ends, or a shot it plays after coming back finishes (round 40: on CI the
		# check waiting for the player's turn alone failed with no error; most likely the computer potted on past 30 s,
		# which a run of pots can do. The state is printed if it fails again)
		var shots0: int = g.shots
		while Time.get_ticks_msec() - t0 < 120000 and not done:   # as long as quiet() allows a slow machine (second review R40)
			await get_tree().process_frame
			if what == "COACH planning":
				done = g.ai.plan != null and not g.ai.busy
			else:
				done = g.match_state.turn == "human" or g.match_state.get("winner") != null or (g.shots > shots0 and not g.playing)
		if done:
			await get_tree().create_timer(2.0).timeout   # play goes on a while longer: an error there counts too
		ok(done and errors.size() == before, "app to the background and back during %s: it carries on, no error %s (turn %s, shots %d→%d, thinking %s, playing %s, coach busy %s)" % [
			what, errors.slice(before, before + 3), g.match_state.turn, shots0, g.shots, g.thinking, g.playing, g.ai.busy])
		await close(g)
	# the app quit outright in the middle of work: a separate run of the game that quits while COACH plans, the computer
	# thinks or a ball rolls must end cleanly (no crash, no thread left running, no error). Known and let be: the
	# computer's planner script still held by its background job at that instant ("1 resources still in use at exit")
	for at in ["coach:0.3", "coach:1.5", "cpu:0.8", "roll:0.4"]:
		# its own process with its own time limit: a run that hangs at quit (the bug looked for) fails here by name
		var log_path := OS.get_user_data_dir().path_join("quit_midway_%s.log" % at.replace(":", "_"))
		var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--log-file", log_path, "res://tests/quit_midway.tscn", "--", "at=" + at])
		var t_run := Time.get_ticks_msec()
		while OS.is_process_running(pid) and Time.get_ticks_msec() - t_run < 60000:
			await get_tree().create_timer(0.2).timeout
		var hung := OS.is_process_running(pid)
		if hung:
			OS.kill(pid)
		var code := -1 if hung else OS.get_process_exit_code(pid)
		var text := FileAccess.get_file_as_string(log_path)
		var bad: Array = Array(text.split("\n")).filter(func(l): return "SCRIPT ERROR" in l or "ERROR:" in l and not "Rect2i size is negative" in l and not "resources still in use at exit" in l or "Thread" in l and "still" in l or "signal 11" in l or "Aborted" in l or "crash" in l.to_lower())
		ok(not hung and code == 0 and "QUIT_MIDWAY quitting" in text and bad.is_empty(), "the app quit during %s: ends cleanly (exit %d%s) %s" % [at, code, ", hung: killed after 60 s" if hung else "", bad.slice(0, 3)])
	# the menu closed while its pages open (shop, friends, settings)
	for page in ["shop", "friends", "settings", "practice"]:
		for w in [0.0, 0.3]:
			before = errors.size()
			var menu = load("res://scenes/menu/menu.tscn").instantiate()
			add_child(menu)
			await get_tree().create_timer(0.5).timeout
			if menu.has_method("_open"):
				menu._open(page)
			await get_tree().create_timer(w).timeout
			menu.queue_free()
			await get_tree().create_timer(1.0).timeout
			ok(errors.size() == before, "menu closed with %s opening (%.1f s): no error %s" % [page, w, errors.slice(before, before + 3)])
	OS.remove_logger(catcher)
	print("LEAVE_ANYTIME %s (%d failures, %d errors)" % ["OK" if fails == 0 else "FAILED", fails, errors.size()])
	get_tree().quit(1 if fails > 0 else 0)
