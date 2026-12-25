extends Node
## Can COACH clear the table from the first ball to the last? Random spreads (some balls touching, as real tables
## have clusters); COACH plays every shot until it misses, fouls or the table is clear.
##   -- racks=N balls=K modes=clear,eight min_clear=PCT max_false=N out=FILE
## The promise kept: the proving stroke, played from where the white really stopped, pots the promised ball. In a
## match it also has no foul and keeps the turn (or wins); in free practice (m == null) there is no turn to keep, so
## the white must just stay on the table (fix brief 24 Dec §6: practice promises were never replayed and all counted
## as false, seed 31 modes=clear racks=2 showed two).
static func _kept(state: Dictionary, m, promised, stroke) -> bool:
	if stroke == null:
		return false
	var rp: Dictionary = Phys.simulate(state.merged(stroke, true).merged({"record": false}, true))
	var potted: bool = rp.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == int(promised))
	if m == null:
		return potted and rp.end[0].get("active", true)
	var vp: Dictionary = Rules.resolve_shot(m, state.objects, rp)
	return potted and not vp.get("foul") and (vp.get("winner") == m.turn or (vp.get("winner") == null and vp.turn == m.turn))

## The check itself is checked: a kept practice promise passes, a broken one (aimed off, the wrong ball, the white
## in) does not. Returns the number of controls that went the wrong way.
func _controls() -> int:
	Phys.set_table_profile("eight")
	var R: float = Phys.R
	var pk := Vector2(Phys.W, Phys.H)   # the bottom right corner pocket
	var ball := pk - Vector2(30, 15).normalized() * 30.0
	var cue := ball - (pk - ball).normalized() * 40.0
	var st := {"game": "eight", "cue": {"id": 0, "x": cue.x, "y": cue.y, "active": true}, "objects": [{"id": 3, "x": ball.x, "y": ball.y, "active": true}, {"id": 5, "x": 60.0, "y": 30.0, "active": true}], "free_table": true}
	var ang := rad_to_deg((ball - cue).angle())
	var good := {"angle": ang, "power": 25.0, "top": -0.6, "side": 0.0}
	var bad := 0
	var cases := [[good, 3, true, "a kept practice promise"], [good.merged({"angle": ang + 25.0}, true), 3, false, "the stroke aimed off"],
		[good, 5, false, "the wrong ball promised"]]
	for c in cases:
		var got := _kept(st, null, c[1], c[0])
		print("CONTROL %s: kept %s (want %s)" % [c[3], got, c[2]])
		if got != c[2]: bad += 1
	# a scratch: the white close behind the ball, followed through hard, goes in after it; the promise is not kept
	# even though the promised ball drops (first review R63-7: the control has to really scratch to count)
	var st2 := st.duplicate(true)
	st2.cue.x = ball.x - (pk - ball).normalized().x * 8.0
	st2.cue.y = ball.y - (pk - ball).normalized().y * 8.0
	var scr := {"angle": ang, "power": 70.0, "top": 1.0, "side": 0.0}
	var rs: Dictionary = Phys.simulate(st2.merged(scr, true).merged({"record": false}, true))
	var dropped: bool = rs.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == 3)
	var scratched: bool = not rs.end[0].get("active", true)
	var kept2 := _kept(st2, null, 3, scr)
	print("CONTROL a straight follow into the pocket: ball %s, white %s, kept %s" % ["in" if dropped else "out", "in" if scratched else "on", kept2])
	if not (dropped and scratched) or kept2: bad += 1
	return bad

func _ready() -> void:
	App.OFFLINE = true
	var control_bad := _controls()
	if control_bad > 0:
		print("FAIL the promise check's own controls went the wrong way %d time(s)" % control_bad)
	var racks := 10
	var nballs := 7
	var modes := ["clear", "eight", "break"]
	var min_clear := 0
	var max_false := -1   # max_false=N: fail when more than N promised next shots turn out not to exist
	var false_promises := 0
	var lost_turns := 0   # COACH's pot plans that fouled or missed when played with the same physics
	var promises := 0
	var runout := true
	var weights := {}
	var only := []
	# coach_clearance.tscn (CI) sets its own arguments as metadata; the command line adds to them
	for a in Array(get_meta("args", [])) + Array(OS.get_cmdline_user_args()):
		if a.begins_with("only="): only = Array(a.substr(5).split(",")).map(func(v): return int(v))
		if a.begins_with("racks="): racks = int(a.substr(6))
		if a.begins_with("balls="): nballs = int(a.substr(6))
		if a.begins_with("modes="): modes = Array(a.substr(6).split(","))
		if a.begins_with("min_clear="): min_clear = int(a.substr(10))
		if a.begins_with("max_false="): max_false = int(a.substr(10))
		if a == "runout=0": runout = false
		if a.begins_with("wp="): weights.wp = float(a.substr(3))
		if a.begins_with("wo="): weights.wo = float(a.substr(3))
		if a.begins_with("ws="): weights.ws = float(a.substr(3))
	var total_clear := 0
	var plan_ms := []
	var total_racks := 0
	var total_potted := 0
	var total_balls := 0
	for mode in modes:
		Phys.set_table_profile("eight")
		var rng := RandomNumberGenerator.new()
		rng.seed = 31
		var cleared := 0
		var played := 0
		for i in racks:
			var state: Dictionary
			if mode == "break":
				# a real rack broken hard: Coach gets the table with the clusters a break leaves
				var rack: Dictionary = Rules.make_rack("eight", func(): return rng.randf())
				var apex = rack.objects[0]
				for o in rack.objects:
					if o.x < apex.x: apex = o
				var ang := rad_to_deg(atan2(apex.y - rack.cue.y, apex.x - rack.cue.x)) + rng.randf_range(-1.0, 1.0)
				var br: Dictionary = Phys.simulate({"game": "eight", "cue": rack.cue, "objects": rack.objects, "angle": ang, "power": 92.0, "top": 0.0, "side": 0.0, "record": false})
				var cue_b: Dictionary = br.end[0]
				if not cue_b.get("active", true):
					cue_b = {"x": Phys.W * .2, "y": Phys.H / 2, "id": 0, "active": true}
				var left_objs: Array = br.end.slice(1).filter(func(o): return o.get("active", true))
				if not left_objs.any(func(o): return int(o.id) == 8):
					continue   # the 8 went in on the break: not a clearance test
				state = {"game": "eight", "cue": cue_b, "objects": left_objs, "free_table": false}
			else:
				var objs := _spread(rng, nballs, mode)
				var placed: Array = objs.map(func(o): return Vector2(o.x, o.y))
				var cp := _spot(rng, placed)
				state = {"game": "eight", "cue": {"x": cp.x, "y": cp.y, "id": 0, "active": true}, "objects": objs, "free_table": mode == "clear"}
			if only.size() and not (i in only):
				continue   # table still made above, so the random numbers (and rack numbers) stay the same
			played += 1
			var m = null
			if mode == "eight" or mode == "break":
				m = Rules.create_match("hard", "eight", "human")
				m.breaking = false
				m.ballInHand = false
				m.placement = null
				m.turn = "human"
				m.groups = {"human": "solids", "cpu": "stripes"}
			var mine := func(st): return st.objects.filter(func(o): return o.get("active", true) and (mode == "clear" or int(o.id) <= 8)).size()
			var start: int = mine.call(state)
			var why := ""
			var promised = null   # the next ball the last plan showed as checked ("next you play")
			var promised_stroke = null   # and the stroke that proved it
			for k in 20:
				if mine.call(state) == 0 or (m != null and m.get("winner") != null):
					break
				var coach := Coach.new()
				coach.runout = runout
				for wk in weights: coach.set("w_" + wk.substr(1), weights[wk])
				var t_plan := Time.get_ticks_msec()
				var plan: Dictionary = await coach.plan(state, m)
				plan_ms.append(Time.get_ticks_msec() - t_plan)
				if promised != null:
					promises += 1
					# review R3 (2026-12-16): the promise is the ball, not "some pot": the stroke that proved it, played from
					# where the white really stopped, must pot that ball with no foul and keep the turn (or win)
					var kept := _kept(state, m, promised, promised_stroke)
					if not kept:
						false_promises += 1
						print("FALSE PROMISE %s #%d shot %d: the last plan promised the %s; its proving stroke %s does not pot it from the real leave (COACH now: %s)" % [mode, i, k, promised, promised_stroke, plan.get("kind")])
				var shown_next: bool = plan.get("kind") == "pot" and plan.get("next") != null and plan.get("next_checked", false) and not plan.get("win", false)
				promised = plan.next.id if shown_next else null
				promised_stroke = plan.get("next_stroke") if shown_next else null
				if plan.get("kind") != "pot" or not plan.has("aim"):
					why = "COACH played %s%s" % [plan.get("kind"), (", best pot rate %.2f" % float(plan.bestPot.rate)) if plan.get("bestPot") != null else ", no pot at all"]
					if OS.get_cmdline_user_args().has("brute") and m != null and coach.sim != null:
						why += " | " + await _brute(coach, state, m)
					break
				var shot := {"angle": plan.aim, "power": plan.power, "top": plan.get("top", 0.0), "side": plan.get("side", 0.0)}
				if OS.get_cmdline_user_args().has("shots") and coach.sim != null:
					var rn0: Dictionary = coach.sim.simulate(state.merged(shot, true).merged({"record": false}, true))
					var rg0: Dictionary = Phys.simulate(state.merged(shot, true).merged({"record": false}, true))
					print("  SIMS native white %.3f,%.3f  gdscript white %.3f,%.3f" % [rn0.end[0].x, rn0.end[0].y, rg0.end[0].x, rg0.end[0].y])
				if OS.get_cmdline_user_args().has("shots"):
					print("  SHOT #%d.%d pot %s@%s rate %s ease %s power %s top %s side %s next %s" % [i, k, plan.get("pot"), plan.get("pocket"), plan.get("rate"), snappedf(float(plan.get("ease", 0.0)), .01), plan.power, plan.get("top"), plan.get("side"), plan.get("next")])
				var r: Dictionary = Phys.simulate(state.merged(shot, true).merged({"record": false}, true))
				var potted: bool = r.end.slice(1).any(func(o): return int(o.id) == int(plan.get("pot", plan.get("id", -1))) and not o.get("active", true))
				if not potted and OS.get_cmdline_user_args().has("debug"):
					var rn: Dictionary = coach.sim.simulate(state.merged(shot, true).merged({"record": false}, true)) if coach.sim != null else {}
					print("DBG exact miss %s #%d: kind=%s mode=%s pot=%s pocket=%s rate=%s width=%s power=%s top=%s native_pots=%s gd_pots=%s first_hit_gd=%s" % [mode, i, plan.get("kind"), plan.get("mode"), plan.get("pot"), plan.get("pocket"), plan.get("rate"), plan.get("width"), plan.power, plan.get("top"),
						rn.get("events", []).filter(func(ev): return ev.type == "pot").map(func(ev): return [ev.ball, ev.get("pocket")]),
						r.events.filter(func(ev): return ev.type == "pot").map(func(ev): return [ev.ball, ev.get("pocket")]), Coach._first_cue(r.events)])
				if not r.end[0].get("active", true):
					why = "white went in"
					break
				if m != null:
					var nx: Dictionary = Rules.resolve_shot(m, state.objects, r)
					if nx.get("winner") != null and nx.winner != "human":
						why = "lost on the 8"
						break
					if nx.get("foul") or (nx.get("winner") == null and nx.turn != "human"):
						why = "missed %s" % plan.get("pot", plan.get("id"))
						lost_turns += 1   # COACH's own pot lost the turn: counted (round 5 review F5-3)
						break
					m = nx
				elif not potted:
					why = "missed %s" % plan.get("pot", plan.get("id"))
					state.objects = r.end.slice(1)
					break
				state.cue = r.end[0]
				state.objects = r.end.slice(1)
			var left: int = mine.call(state)
			var done: bool = left == 0 or (m != null and m.get("winner") == "human")
			cleared += 1 if done else 0
			total_potted += start - left
			total_balls += start
			print("RUN %s #%d: %s, potted %d of %d %s" % [mode, i, "CLEARED" if done else "stopped", start - left, start, "" if done else "(" + why + ")"])
		print("RUNOUT %s cleared %d of %d" % [mode, cleared, played])
		total_clear += cleared
		total_racks += played
	var pct := 100.0 * total_clear / maxf(1, total_racks)
	plan_ms.sort()
	if plan_ms.size():
		print("coach_runout plan time: median %d ms, slowest %d ms over %d plans" % [plan_ms[plan_ms.size() / 2], plan_ms[-1], plan_ms.size()])
	print("coach_runout cleared=%d/%d (%.0f%%) potted=%d/%d promised next shots %d, false %d" % [total_clear, total_racks, pct, total_potted, total_balls, promises, false_promises])
	print("coach_runout lost turns on COACH's own pots: %d" % lost_turns)
	# with max_false set (CI), a pot plan that loses the turn also fails: the plan said it pots
	get_tree().quit(1 if control_bad > 0 or pct < min_clear or (max_false >= 0 and (false_promises > max_false or lost_turns > 0)) else 0)

## K of my balls (clear: any; eight: solids + the 8 + a few stripes in the way), some in small clusters.
func _spread(rng: RandomNumberGenerator, k: int, mode: String) -> Array:
	var R: float = Phys.R
	var ids: Array = range(1, k + 1) if mode == "clear" else range(1, k) + [8] + [9, 10, 11]
	if mode == "eight":
		ids = range(1, 8).slice(0, k - 1) + [8, 9, 10, 11]
	var out := []
	var placed := []
	var n := 0
	while n < ids.size():
		var size := mini(rng.randi_range(1, 3), ids.size() - n)   # a cluster of 1-3 touching balls
		var p := _spot(rng, placed)
		for c in size:
			var q := p + Vector2(2.02 * R * c, 0).rotated(rng.randf_range(-0.6, 0.6) * c)
			q.x = clampf(q.x, 2 * R, Phys.W - 2 * R); q.y = clampf(q.y, 2 * R, Phys.H - 2 * R)
			out.append({"id": int(ids[n]), "x": q.x, "y": q.y, "active": true})
			placed.append(q)
			n += 1
	return out

func _spot(rng: RandomNumberGenerator, placed: Array) -> Vector2:
	var R: float = Phys.R
	for t in 300:
		var p := Vector2(rng.randf_range(4 * R, Phys.W - 4 * R), rng.randf_range(4 * R, Phys.H - 4 * R))
		if placed.all(func(q): return p.distance_to(q) > 5 * R):
			return p
	return Vector2(Phys.W / 2, Phys.H / 2)


## Every angle (quarter degree) at 5 powers, no spin: how many strokes pot a legal ball and keep the turn,
## and how many of those still work 0.25 degrees either side (a shot a player can actually hit).
func _brute(coach, state: Dictionary, m: Dictionary) -> String:
	var n := 1440
	var powers := [15.0, 25.0, 40.0, 60.0, 85.0]
	var hits := {}   # "pi:i" -> Array of "ball@pocket" potted (legal, no foul, turn kept)
	var sims := 0
	for pi in powers.size():
		for i in n:
			var a := 360.0 * i / n   # degrees, like Coach
			var r: Dictionary = coach.sim.simulate(state.merged({"angle": a, "power": powers[pi], "top": 0.0, "side": 0.0, "record": false}, true))
			sims += 1
			var out: Dictionary = Rules.resolve_shot(m, state.objects, r)
			if not out.get("foul") and out.get("turn") == m.turn and (out.get("winner") == null or out.winner == m.turn):
				var ps := []
				for ev in r.get("events", []):
					if ev.get("type") == "pot" and int(ev.get("ball", 0)) != 0: ps.append("%d@%s" % [int(ev.ball), str(ev.get("pocket"))])
				if ps.size(): hits["%d:%d" % [pi, i]] = ps
			if sims % 400 == 0: await get_tree().process_frame
	# aimable: the same ball in the same pocket for 5 quarter-degree steps in a row (a 1 degree window)
	var aimable := {}
	for k in hits:
		var pi := int(k.split(":")[0])
		var i := int(k.split(":")[1])
		for pair in hits[k]:
			var run := true
			for d in [-2, -1, 1, 2]:
				var kk := "%d:%d" % [pi, (i + d + n) % n]
				if not hits.has(kk) or not (pair in hits[kk]):
					run = false
					break
			if run and not aimable.has(pair):
				aimable[pair] = "angle %.2f power %d" % [360.0 * i / n, powers[pi]]
	return "brute: %d strokes pot something; aimable pots (1 degree window): %s" % [hits.size(), str(aimable) if aimable.size() else "none"]
