extends Node
## Gameplay feel (handoff 2026-12-16, items A-C): shot playback follows the clock, the computer's planning
## shares frames, the green aim check is about the shot as it is, touching balls.
## godot --headless --path . res://tests/gameplay_feel.tscn
var fails := 0
var g: Node3D

const NC := preload("res://core/net_check.gd")

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _ready() -> void:
	App.OFFLINE = true
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	await _playback_clock()
	await _planner_frames()
	await _coach_frames()
	await _green_check()
	await _green_pace()
	await _touching_safety()
	await _touching_plan()
	_push_foul()
	print("gameplay_feel failures=%d" % fails)
	get_tree().quit(1 if fails else 0)

## A: a slow frame moves the balls on by its own length (it was 1/30 s at most: slow motion on the phone)
func _playback_clock() -> void:
	g.new_game("snooker", "practice")
	await get_tree().create_timer(0.3).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
	g.set_process(false)
	g.angle = 0.0
	g.power = 40.0
	g._execute_shot()
	var t0: float = g.shot_t
	g._process(0.1)
	var step_slow: float = g.shot_t - t0
	t0 = g.shot_t
	g._process(0.7)   # a stall: not a big jump
	var step_stall: float = g.shot_t - t0
	t0 = g.shot_t
	g._notification(NOTIFICATION_APPLICATION_PAUSED)
	g._notification(NOTIFICATION_APPLICATION_RESUMED)
	g._notification(NOTIFICATION_APPLICATION_FOCUS_IN)   # Android sends both on the way back
	g._process(3.0)   # back from the background: not a jump at all
	var step_bg: float = g.shot_t - t0
	check(g.playing and absf(step_slow - 0.1) < 1e-6 and absf(step_stall - g.PLAY_STEP_MAX) < 1e-6 and step_bg <= 1.0 / 60.0 + 1e-6,
		"playback follows the clock: a 100 ms frame plays %.0f ms, a 700 ms stall %.0f ms, back from the background %.0f ms" % [step_slow * 1000, step_stall * 1000, step_bg * 1000])
	var steps := 0
	while g.playing and steps < 2000:
		g._process(0.05)
		steps += 1
	g.set_process(true)

## A: the computer's planning during playback looks at the clock after every simulation
func _planner_frames() -> void:
	App.character = "alex"   # a fresh profile opens the character picker first, which holds the table still
	g.new_game("snooker", "cpu", "pro", "human")
	await get_tree().create_timer(0.3).timeout
	var w0 := 0.0
	while g.faceoff_view != null and w0 < 5.0:
		if g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
		await get_tree().process_frame
		w0 += get_process_delta_time()
	await get_tree().process_frame
	g.angle = 0.0
	g.power = 22.0   # a soft break that leaves the table to the computer
	g._execute_shot()
	var waited := 0.0
	while (g.pre_plan == null or not g.pre_plan.done) and waited < 60.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var p: Planner = g.pre_planner
	check(p != null and g.pre_plan != null and g.pre_plan.done and p.checked > 20 and p.sims_between_checks <= 1,
		"the computer plans its next shot one simulation at a time (%d candidates, at most %d between looks at the clock)" % [p.checked if p else 0, p.sims_between_checks if p else -1])
	# once the shot has played, the computer's turn takes that plan over at a fresh plan's pace (slice 8, not 4)
	var slice_playing: int = p.slice_ms if p else -1
	waited = 0.0
	while p != null and p.slice_ms != 8 and waited < 30.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	check(p != null and slice_playing == 4 and p.slice_ms == 8,
		"the computer's planning shares frames at %d ms while the shot plays, %d ms once it is its turn" % [slice_playing, p.slice_ms if p else -1])

## C: the white touching a ball. Snooker: playing away from a touching ball on counts as hitting it, so a safety
## that does it is legal and can go green; a touching ball not on is not hit. 8-ball (WPA): playing away is no hit.
func _touching_safety() -> void:
	g.new_game("snooker", "practice")
	await get_tree().create_timer(0.3).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
	g.set_process(false)
	var R: float = Phys.R
	var cases := []
	for c in [["snooker", 1, "red", 180.0, true], ["snooker", 20, "red", 180.0, false], ["eight", 1, "", 180.0, false], ["snooker", 1, "red", 0.0, false], ["snooker", 20, "red", 180.0, true, true]]:   # last: free practice, any ball
		var id: int = c[1]
		var ball := {"id": id, "x": 150.0, "y": 80.0, "active": true}
		var other := {"id": 21 if c[0] == "snooker" else 9, "x": 40.0, "y": 20.0, "active": true}
		g.game = c[0]
		g.cue = {"id": 0, "x": 150.0 - 2 * R, "y": 80.0, "active": true}   # touching, on its left; played away = left
		g.objects = [ball, other]
		g.match_state = {"game": c[0], "turn": "human", "phase": c[2], "scores": {"human": 0, "cpu": 0}, "ballInHand": false, "groups": {"human": "solids", "cpu": "stripes"} if c[0] == "eight" else null}
		g.free_table = c.size() > 5
		g.angle = c[3]
		g.power = 18.0
		g.charging = false
		g.top = 0.0
		g.side = 0.0
		g.ai._cache = {"k": ""}
		g.ai.plan_for = g.ai.key()
		var ok: bool = g.ai.verified({"kind": "safety", "id": id, "aim": c[3], "power": 18.0, "top": 0.0, "side": 0.0})
		cases.append("%s%s ball %d %s: %s" % [c[0], " free" if g.free_table else "", id, "may go green" if c[4] else "stays gold", "green" if ok else "gold"])
		if ok != c[4]:
			cases[-1] += " (WRONG)"
	g.free_table = false
	g.set_process(true)
	check(not cases.any(func(x): return x.ends_with("(WRONG)")), "touching balls: %s" % [cases])

## C: the snooker referee calls a push stroke (the white shot into a ball it touches) a foul; playing away or
## exactly side-on is not one. The foul goes over the network under its own code (owner decision 2026-12-17).
func _push_foul() -> void:
	Phys.simulate({"game": "snooker", "cue": {"id": 0, "x": 50.0, "y": 50.0, "active": true}, "objects": [], "angle": 0.0, "power": 1.0, "top": 0.0, "side": 0.0, "record": false})   # snooker table size
	var R: float = Phys.R
	var red := {"id": 1, "x": 150.0, "y": 80.0, "active": true}
	var black := {"id": 21, "x": 60.0, "y": 30.0, "active": true}
	var cue := {"id": 0, "x": 150.0 - 2 * R, "y": 80.0, "active": true}   # touching the red, on its left
	var m := {"game": "snooker", "turn": "human", "breaker": "human", "phase": "red", "scores": {"human": 0, "cpu": 0}, "ballInHand": false, "breaking": false, "groups": null}
	var out := []
	for c in [[0.0, "Push stroke"], [180.0, null], [90.0, null], [30.0, "Push stroke"]]:
		var r: Dictionary = Phys.simulate({"game": "snooker", "cue": cue, "objects": [red, black], "angle": c[0], "power": 18.0, "top": 0.0, "side": 0.0, "record": false})
		var v: Dictionary = Rules.resolve_shot(m, [red, black], r.merged({"startCue": cue}, true))
		out.append("%d deg: %s" % [int(c[0]), v.get("foul")])
		if v.get("foul") != c[1]:
			out[-1] += " (WRONG)"
	for lang in App.I18n.LANGS:   # the foul is shown in every language (all of them, round 33)
		if lang == "en":
			continue
		var tx = JSON.parse_string(FileAccess.get_file_as_string("res://locale/%s.json" % lang))
		if not (tx is Dictionary and str(tx.get("Push stroke", "")) != ""):
			out.append("%s: no translation (WRONG)" % lang)
	# white touching a red behind it and the black in front, shot into the black: the black is the ball hit
	# (wrong ball, 7 away), not the red played away from (that gave a 4-point push, review 2026-12-17)
	var black2 := {"id": 21, "x": 150.0 - 4 * R, "y": 80.0, "active": true}
	var r2: Dictionary = Phys.simulate({"game": "snooker", "cue": cue, "objects": [red, black2], "angle": 180.0, "power": 18.0, "top": 0.0, "side": 0.0, "record": false})
	var v2: Dictionary = Rules.resolve_shot(m, [red, black2], r2.merged({"startCue": cue}, true))
	out.append("into the black, red behind: %s, %d away" % [v2.get("foul"), int(v2.scores.cpu)])
	if v2.get("foul") != "Wrong ball first" or int(v2.scores.cpu) != 7:
		out[-1] += " (WRONG)"
	# online before both phones have said they call it: no push foul (an older phone does not), then the
	# other phone's "rules:push" or its answer turns it on
	var r0: Dictionary = Phys.simulate({"game": "snooker", "cue": cue, "objects": [red, black], "angle": 0.0, "power": 18.0, "top": 0.0, "side": 0.0, "record": false})
	var v0: Dictionary = Rules.resolve_shot(m.merged({"noPush": true}, true), [red, black], r0.merged({"startCue": cue}, true))
	out.append("not agreed yet: %s" % v0.get("foul"))
	if v0.get("foul") != null:
		out[-1] += " (WRONG)"
	var keep_mode: String = g.mode
	g.mode = "online"
	# Leo online: "char:alex" then "char:leo" (for older phones); the relay may swap them, Leo must win either way
	for order in [["alex", "leo"], ["leo", "alex"]]:
		g.peer_char = ""
		for i in 2:
			g._on_net({"t": "move", "d": {"kind": "choice", "call": "char:" + order[i], "n": i + 1}})
		out.append("friend sends %s then %s: shown as %s" % [order[0], order[1], g.peer_char])
		if g.peer_char != "leo":
			out[-1] += " (WRONG)"
	g.peer_char = ""
	g._on_net({"t": "move", "d": {"kind": "choice", "call": "char:alex", "n": 1}})
	if g.peer_char != "alex":
		out.append("a friend who is Alex shown as %s (WRONG)" % g.peer_char)
	var seq_l: int = Net.seq
	var keep_c: String = App.character
	App.character = "leo"
	for cm in g.FO.char_messages(App.character):
		Net.send_move({"kind": "choice", "call": cm})
	App.character = keep_c
	if Net.seq - seq_l != 2:
		out.append("Leo sent %d char messages (WRONG)" % (Net.seq - seq_l))
	for call in ["rules:push", "rules:push-ok"]:
		Net.push_rule = false
		g.match_state["noPush"] = true
		g.before_match = {"noPush": true}   # a shot in play: it ends from this copy
		var seq0: int = Net.seq
		g._on_net({"t": "move", "d": {"kind": "choice", "call": call, "n": 1}})
		var sent: int = Net.seq - seq0
		var ok: bool = not g.match_state.has("noPush") and not g.before_match.has("noPush") and Net.push_rule and sent == (1 if call == "rules:push" else 0)
		out.append("%s: agreed %s, in-play copy too %s, kept for a reconnect %s, answers sent %d" % [call, not g.match_state.has("noPush"), not g.before_match.has("noPush"), Net.push_rule, sent])
		if not ok:
			out[-1] += " (WRONG)"
	Net.push_rule = false
	g.before_match = {}
	g.mode = keep_mode
	var wire = NC.encode_foul("Push stroke")
	check(not out.any(func(x): return x.ends_with("(WRONG)")) and wire == "push_stroke" and NC.decode_foul(wire) == "Push stroke",
		"snooker push stroke: %s; on the wire %s" % [out, wire])

## C: with the white touching a red in snooker, COACH's own suggestion can be played and go green: no push stroke
## into the touching ball, and its shot passes the same check the player's aim gets.
func _touching_plan() -> void:
	var R: float = Phys.R
	var out := []
	for layout in [[150.0, 80.0, 20.0, 30.0], [60.0, 120.0, 240.0, 40.0], [200.0, 40.0, 80.0, 110.0]]:
		var red := {"id": 1, "x": layout[0], "y": layout[1], "active": true}
		var cue := {"id": 0, "x": layout[0] - 2 * R, "y": layout[1], "active": true}
		var objs := [red, {"id": 2, "x": layout[2], "y": layout[3], "active": true}, {"id": 21, "x": Phys.W * .9, "y": Phys.H / 2, "active": true},
			{"id": 20, "x": Phys.W * .75, "y": Phys.H / 2, "active": true}]
		var m := {"game": "snooker", "turn": "human", "phase": "red", "scores": {"human": 0, "cpu": 0}, "ballInHand": false}
		var plan: Dictionary = await Coach.new().plan({"game": "snooker", "cue": cue, "objects": objs}, m)
		g.game = "snooker"
		g.cue = cue
		g.objects = objs
		g.match_state = m
		g.free_table = false
		g.angle = float(plan.get("aim", 0.0))
		g.power = float(plan.get("power", 20.0))
		g.charging = false
		g.top = float(plan.get("top", 0.0))
		g.side = float(plan.get("side", 0.0))
		g.ai._cache = {"k": ""}
		g.ai.plan_for = g.ai.key()
		var into: bool = Rules.touching_on([1], objs, cue, g.angle + 180.0) != null
		var ok: bool = plan.has("aim") and g.ai.verified(plan)
		out.append("%s %s aim %.1f%s: %s" % [plan.get("kind"), plan.get("id"), g.angle, " INTO THE TOUCHING RED" if into else "", "green" if ok else "never green"])
	check(not out.any(func(x): return "INTO" in x or x.ends_with("never green")), "COACH with the white touching a red: %s" % [out])

## B: the green aim check is about the exact shot. A long cut with a narrow window: green only inside it, the same
## when dragging and after letting go, and a green AIM HERE ring sits on the player's own line.
func _green_check() -> void:
	g.new_game("eight", "practice")
	await get_tree().create_timer(0.3).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
	g.set_process(false)
	var R: float = Phys.R
	var pk := Guide._pocket(5)   # a corner
	var ball := {"id": 1, "x": pk[0] - 14 * R * signf(pk[0] - Phys.W / 2), "y": pk[1] - 9 * R * signf(pk[1] - Phys.H / 2), "active": true}
	var to_pk := Vector2(pk[0] - ball.x, pk[1] - ball.y).normalized()
	var ghost := Vector2(ball.x, ball.y) - to_pk * 2 * R
	var cue_p := ghost + to_pk.rotated(deg_to_rad(52)) * -Phys.W * .55   # a long cut of about 52 degrees
	cue_p = Vector2(clampf(cue_p.x, 3 * R, Phys.W - 3 * R), clampf(cue_p.y, 3 * R, Phys.H - 3 * R))
	g.game = "eight"
	g.cue = {"id": 0, "x": cue_p.x, "y": cue_p.y, "active": true}
	g.objects = [ball]
	g.match_state = {"game": "eight", "turn": "human", "phase": "open", "groups": null, "ballInHand": false, "scores": {}}
	g.free_table = true
	g.top = 0.0
	g.side = 0.0
	g.charging = false
	var centre := rad_to_deg((ghost - cue_p).angle())
	var pots := func(a: float) -> bool:
		var r: Dictionary = Phys.simulate({"game": "eight", "cue": g.cue, "objects": g.objects, "angle": a, "power": 40.0, "top": 0.0, "side": 0.0, "record": false})
		return r.events.any(func(e): return e.type == "pot" and int(e.ball) == 1 and int(e.get("pocket", -1)) == 5) and r.end[0].get("active", true) != false
	var lo := INF
	var hi := -INF
	var step := 0.005
	var potting := []
	for i in range(-160, 161):
		var a := centre + i * step
		if pots.call(a):
			potting.append(a)
			lo = minf(lo, a)
			hi = maxf(hi, a)
	# an aim with room to spare (it also pots a hair either side, AIM_MARGIN): the middle of the longest such run
	# (round 49: a pot balanced on the jaw, or next to a scratch, is no longer green)
	var safe := func(a: float) -> bool: return pots.call(a) and pots.call(a - 0.05) and pots.call(a + 0.05)
	var runs := []
	var cur := []
	for a in potting:
		if safe.call(a) and (cur.is_empty() or a - cur[-1] < step * 1.5):
			cur.append(a)
		else:
			if cur.size() > 0: runs.append(cur)
			cur = [a] if safe.call(a) else []
	if cur.size() > 0: runs.append(cur)
	runs.sort_custom(func(x, y): return x.size() > y.size())
	var mid: float = runs[0][runs[0].size() / 2] if runs.size() else centre
	var off_line: float = runs[0][0] if runs.size() else lo   # another aim with room to spare, off COACH's own line
	var plan := {"kind": "pot", "id": 1, "pot": 1, "pocket": 5, "aim": mid, "power": 40.0, "top": 0.0, "side": 0.0, "mode": "direct"}
	g.ai.on = true
	g.ai.plan = plan
	var at := func(a: float, dragging: bool) -> bool:
		g.angle = a
		g.drag = "aim" if dragging else null
		g.ai.plan_for = g.ai.key()
		return g.ai.verified(plan)
	g.ai._cache = {"k": ""}
	var in_mid: bool = at.call(mid, true)
	var outside: bool = at.call(hi + 0.06, true)   # moved past the window's edge within the same moment
	var edge := hi   # an aim that pots with a miss 0.04 degrees away: gold (no room to spare), the same dragging or not
	for a in potting:
		if not pots.call(a + 0.04) or not pots.call(a - 0.04):
			edge = a
			break
	g.ai._cache = {"k": ""}
	var edge_drag: bool = at.call(edge, true)
	var edge_up: bool = at.call(edge, false)   # the finger lifts on the same aim
	check(lo < hi and hi - lo < 0.6 and in_mid and not outside and edge_drag == edge_up and not edge_up,
		"green only for a shot that pots with room to spare: window %.3f degrees; middle %s, just past the edge %s, on the jaw %s dragging / %s let go" % [hi - lo, in_mid, outside, edge_drag, edge_up])
	# green on a line other than COACH's: the AIM HERE ring follows the player's line
	g.drag = null
	g.angle = off_line
	g.ai.plan_for = g.ai.key()
	g.ai._cache = {"k": ""}
	g.guide_mesh.begin(Phys.W)
	g.ai.draw(g.guide_mesh, true)
	g.guide_mesh.finish()
	var a2 := deg_to_rad(off_line)
	var fx: float = ball.x - cue_p.x
	var fy: float = ball.y - cue_p.y
	var t := fx * cos(a2) + fy * sin(a2)
	var own := cue_p + Vector2(cos(a2), sin(a2)) * (t - sqrt(4 * R * R - (fx * fx + fy * fy - t * t)))
	var shown = g.ai.last_ghost
	check(g.ai.status() != null and g.ai.status().aim and shown != null and Vector2(shown[0], shown[1]).distance_to(own) < 0.01,
		"a green AIM HERE ring is on the player's own line (%.3f off it)" % (Vector2(shown[0], shown[1]).distance_to(own) if shown != null else -1.0))
	g.ai.on = false
	g.ai.plan = null
	g.drag = null
	g.set_process(true)

## A/B: in snooker the green check while dragging runs at the aim preview's pace (a 22-ball shot every frame was
## 8-16 ms on the phone, review 2026-12-16), and letting go always gives the answer for the aim held
func _green_pace() -> void:
	g.new_game("snooker", "practice")
	await get_tree().create_timer(0.3).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
	g.set_process(false)
	g.free_table = true
	g.charging = false
	var red: Dictionary = g.objects.filter(func(b): return int(b.id) <= 15)[0]
	var a0 := rad_to_deg(Vector2(red.x - g.cue.x, red.y - g.cue.y).angle())
	var plan := {"kind": "pot", "id": int(red.id), "pot": int(red.id), "pocket": 0, "aim": a0, "power": 40.0, "top": 0.0, "side": 0.0, "mode": "direct"}
	g.ai.on = true
	g.ai.plan = plan
	g.ai._cache = {"k": ""}
	g.ai._verify_ms = -100000
	g.drag = "aim"
	g.angle = a0
	g.ai.plan_for = g.ai.key()
	var n0: int = g.ai.verify_sims
	g.ai.verified(plan)
	var first: int = g.ai.verify_sims - n0
	for i in 5:   # five more frames of dragging within the same 28 ms (the clock held there: no flaky timing)
		g.ai._verify_ms = Time.get_ticks_msec()
		g.angle = a0 + 0.2 * (i + 1)
		g.ai.plan_for = g.ai.key()
		g.ai.verified(plan)
	var dragging: int = g.ai.verify_sims - n0
	var stale_shown: bool = g.ai.stale
	# the finger stays down and still: once the pace allows, the game's own frame redraws the check for this aim
	g.ai._verify_ms = -100000
	g.dirty = false
	g.full_due = 0.0
	g.drag = "aim"
	g._process(1.0 / 60.0)
	var held: int = g.ai.verify_sims - n0
	var held_key: String = g.ai._cache.k
	g.drag = null   # let go on the same aim
	g.ai.verified(plan)
	var after_up: int = g.ai.verify_sims - n0
	check(first == 1 and dragging == 1 and stale_shown and held == 2 and not g.ai.stale and after_up == 2 and held_key.contains("%.4f" % g.angle),
		"snooker green check while dragging: %d simulation for 6 frames in 28 ms; finger still: worked out again on the next frame (%d); let go: same answer, no new check (%d)" % [dragging, held, after_up])
	g.ai.on = false
	g.ai.plan = null
	g.free_table = false
	g.set_process(true)

## A: COACH thinking while the player aims looks at the clock after every simulation (its leave check ran up to 15
## in a row, 215 ms on a laptop, 80-110 ms frames on the phone)
func _coach_frames() -> void:
	var worst := 0
	var sims := 0
	g.queue_free()   # a fresh table: the match before may have left a pop-up open
	await get_tree().process_frame
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	for game in ["snooker", "eight"]:
		g.new_game(game, "practice")
		await get_tree().create_timer(0.3).timeout
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
		g.set_process(false)
		g.angle = 0.0
		g.power = 70.0
		g._execute_shot()
		var steps := 0
		while g.playing and steps < 2000:
			g._process(0.05)
			steps += 1
		g.set_process(true)
		for polish in [false, true]:
			var c := Coach.new()
			await c.plan({"game": game, "cue": g.cue, "objects": g.objects}, g.match_state.duplicate(true), polish)
			worst = maxi(worst, c.sims_between_checks)
			sims += c.sims
	check(sims > 200 and worst <= 1 and not g.playing, "COACH plans one simulation at a time (%d simulations, at most %d between looks at the clock)" % [sims, worst])
