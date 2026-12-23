extends Node
## COACH's checked clearance route in practice (handoff F2, 2026-12-16). The test replays every claimed stroke on its
## own, in order, through the physics and the referee (an independent check, not Coach agreeing with itself):
## every ball counted in route_checked must drop in that order with no foul, a route that claims to clear must win
## the rack, and a long route claims at most the bounded checked depth. Prints COACH_ROUTE_CHECKED OK.
var fails := 0
var aim_fails := 0

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func _m(game: String, groups, solo := true) -> Dictionary:
	var m: Dictionary = Rules.create_match("medium", game, "human")
	return m.merged({"turn": "human", "breaking": false, "ballInHand": false, "placement": null, "groups": groups, "solo": solo}, true)

func _objs(list: Array) -> Array:
	return list.map(func(b): return {"id": b[0], "x": float(b[1]), "y": float(b[2]), "active": true})

func _sim(game: String, cue: Dictionary, objects: Array, c: Dictionary) -> Dictionary:
	var sim: RefCounted = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null
	var o := {"game": game, "cue": cue, "objects": objects, "angle": c.angle, "power": c.power, "top": c.get("top", 0.0), "side": c.get("side", 0.0), "record": false}
	return sim.simulate(o) if sim else Phys.simulate(o)

## Replays the plan's strokes: 1 (the plan), 2 (next_stroke) when checked, then route_strokes. Returns how many
## route balls dropped in order with the referee happy, and whether the rack was won.
func _replay(game: String, cue: Dictionary, objects: Array, m: Dictionary, plan: Dictionary) -> Dictionary:
	var route: Array = plan.route
	var checked := int(plan.route_checked)
	var strokes: Array = [{"angle": plan.aim, "power": plan.power, "top": plan.top, "side": plan.get("side", 0.0)}]
	if checked >= 2 and plan.get("next_stroke") is Dictionary:
		strokes.append(plan.next_stroke)
	strokes += plan.get("route_strokes", [])
	var done := 0
	var won := false
	var beam_from: int = strokes.size() - plan.get("route_strokes", []).size()
	for k in mini(checked, strokes.size()):
		var r := _sim(game, cue, objects, strokes[k])
		if k >= beam_from:
			# a route stroke is one a player can aim: a little either side drops the same ball too
			for da in [-.15, .15]:
				var r2 := _sim(game, cue, objects, (strokes[k] as Dictionary).merged({"angle": float(strokes[k].angle) + da}, true))
				var o2: Dictionary = Rules.resolve_shot(m, objects, r2.merged({"startCue": cue}, true))
				var b2 = null
				for b in r2.end:
					if int(b.id) == int(route[k]):
						b2 = b
				if b2 == null or b2.get("active", true) != false or o2.get("foul"):
					aim_fails += 1
					print("  stroke %d (ball %d) misses at %+.2f degrees" % [k + 1, int(route[k]), da])
		var out: Dictionary = Rules.resolve_shot(m, objects, r.merged({"startCue": cue}, true))
		var want := int(route[k])
		var ball = null
		for b in r.end:
			if int(b.id) == want:
				ball = b
		var dropped: bool = ball != null and ball.get("active", true) == false
		if not dropped or out.get("foul") or not r.end[0].get("active", true):
			print("  replay stops at %d (ball %d): dropped=%s foul=%s" % [k + 1, want, dropped, out.get("foul")])
			break
		done += 1
		if out.get("winner") == "human":
			won = true
			break
		if out.get("turn") != "human":
			break
		cue = r.end[0]
		objects = r.end.slice(1).map(func(b): return b.duplicate())
		if out.get("respot", []).size():
			Rules.respot_colours(objects, out.respot, cue)   # snooker: the colour goes back on its spot, as in the game
		m = out
	return {"done": done, "won": won, "strokes": strokes.size()}

func _case(name: String, game: String, cue: Array, balls: Array, groups, expect_clear, fine := true, m0 = null) -> Dictionary:
	Phys.set_table_profile(game)
	var objects := _objs(balls)
	var c0 := {"id": 0, "x": float(cue[0]), "y": float(cue[1]), "active": true}
	var m: Dictionary = m0 if m0 != null else _m(game, groups)
	var p := Coach.new()
	var t0 := Time.get_ticks_msec()
	var plan: Dictionary = await p.plan({"game": game, "cue": c0, "objects": objects}, m, fine)
	if plan.get("kind") != "pot":
		ok(false, "%s: COACH plays a pot (got %s)" % [name, plan.get("kind")])
		return plan
	# the plan alone never waits for the route check: past the 1 and a checked 2 it is an estimate
	ok(int(plan.get("route_checked", 0)) <= 2 and not plan.get("route_clears", false) and plan.get("route_strokes", []).is_empty(),
		"%s: the plan itself claims no checked route (%d)" % [name, int(plan.get("route_checked", 0))])
	plan.pre_route = plan.get("route", []).duplicate()   # what the card numbers before the check comes back
	var cr := Coach.new()
	plan.merge(await cr.check_route({"game": game, "cue": c0, "objects": objects}, m, plan), true)
	var ms := Time.get_ticks_msec() - t0
	ok(int(plan.get("route_sims", 0)) <= Coach.route_budget(game) + 4, "%s: the route check stays inside its budget (%d of %d sims)" % [name, int(plan.get("route_sims", 0)), Coach.route_budget(game)])
	var rep := _replay(game, c0, objects, m, plan)
	print("%s: route %s, checked %d, clears %s, replayed %d, won %s, %d + %d sims, %d ms" % [name, str(plan.route), int(plan.route_checked), plan.get("route_clears"), rep.done, rep.won, p.sims, int(plan.get("route_sims", 0)), ms])
	ok(int(plan.route_checked) <= plan.route.size(), name + ": never more checked balls than balls in the route")
	ok(rep.done == int(plan.route_checked), name + ": every checked ball drops in order on replay (%d of %d)" % [rep.done, int(plan.route_checked)])
	if plan.get("route_clears", false):
		ok(rep.won and int(plan.route_checked) == plan.route.size(), name + ": a route that claims to clear wins the rack on replay")
	if expect_clear != null:
		ok(bool(plan.get("route_clears", false)) == expect_clear, name + ": clears = %s" % expect_clear)
	return plan

func _ready() -> void:
	var solids := {"human": "solids", "cpu": "stripes"}
	# 1. small 8-ball endgame, two solids and the 8, open: checked all the way, the replay wins the rack
	var a := await _case("eight endgame", "eight", [60, 56], [[2, 100, 40], [5, 150, 75], [8, 185, 40], [11, 130, 100], [14, 60, 95]], solids, true)
	ok(int(a.get("route_checked", 0)) > 2, "eight endgame: more than the 1 and 2 are checked shots (%d)" % int(a.get("route_checked", 0)))
	# the quick plan (what the card shows when the fine plan is late, as on a phone): the check still finds the 5
	var aq := await _case("eight endgame, quick plan", "eight", [60, 56], [[2, 100, 40], [5, 150, 75], [8, 185, 40], [11, 130, 100], [14, 60, 95]], solids, null, false)
	ok(int(aq.get("route_checked", 0)) >= 2 and int(aq.route[1]) == 5, "quick plan: the route check verifies the next ball (%d checked)" % int(aq.get("route_checked", 0)))
	# 2. 9-ball, three balls: lowest first, checked through the 9
	var n := await _case("nine endgame", "nine", [60, 56], [[3, 110, 40], [6, 160, 78], [9, 190, 35]], null, true)
	ok(n.get("route", []).slice(0, 3) == [3, 6, 9], "nine endgame: lowest ball first (%s)" % str(n.get("route")))
	# 3. a solid boxed in by stripes on the rail: no open pot for it, so the route cannot be claimed to clear
	# the 4 frozen on the middle of the far end cushion, stripes frozen either side of it on the cushion and in front
	var b := await _case("boxed solid", "eight", [60, 56], [[2, 100, 40], [4, 220.9, 56], [10, 220.9, 49.8], [12, 220.9, 62.2], [13, 214.7, 56], [8, 150, 30]], solids, false)
	ok(int(b.get("route_checked", 0)) < b.get("route", []).size(), "boxed solid: the boxed ball stays an estimate")
	ok(int(b.get("route_sims", 0)) > 0, "boxed solid: the route check ran and refused it (%d sims), not skipped" % int(b.get("route_sims", 0)))
	# 4. a big rack: only a bounded checked depth is claimed, and every claimed ball replays
	var big := await _case("seven solids", "eight", [40, 56],
		[[1, 80, 30], [2, 120, 85], [3, 160, 25], [4, 190, 90], [5, 60, 100], [6, 200, 50], [7, 140, 55], [8, 110, 20],
		 [9, 95, 60], [10, 175, 70], [11, 130, 105], [12, 210, 20], [13, 70, 70], [14, 150, 100], [15, 185, 35]], solids, false)
	ok(int(big.get("route_checked", 0)) > 2, "seven solids: the check goes past the 1 and 2 (%d)" % int(big.get("route_checked", 0)))
	ok(int(big.get("route_checked", 0)) <= 2 + Coach.ROUTE_DEPTH, "seven solids: at most %d checked (%d)" % [2 + Coach.ROUTE_DEPTH, int(big.get("route_checked", 0))])
	# 4b. the ball before the black (user 2026-12-17, the preview: draw, or draw with side, keeps the white behind the
	# black). The plan's own pick left no checked pot on the 8; COACH now plays a position whose pot on the 8 is checked.
	var fc := {"id": 0, "x": 83.5646614001161, "y": 73.2979565083632, "active": true}
	var fo := _objs([[5, 150, 75], [8, 185, 40], [11, 130, 100], [14, 60, 95]])
	var fm := _m("eight", solids)
	var fp := Coach.new()
	var fplan: Dictionary = await fp.plan({"game": "eight", "cue": fc, "objects": fo}, fm, true)
	print("before the black: power %.0f top %.2f side %.2f next %s checked %s  %s" % [fplan.power, fplan.top, fplan.get("side", 0.0), fplan.get("next"), fplan.get("next_checked"), str(fp.pick_log)])
	ok(fplan.get("pot") == 5 and fplan.get("next_checked", false) and int(fplan.next.id) == 8, "before the black: the 5 is played for a checked pot on the 8")
	var r1 := _sim("eight", fc, fo, {"angle": fplan.aim, "power": fplan.power, "top": fplan.top, "side": fplan.get("side", 0.0)})
	var o1: Dictionary = Rules.resolve_shot(fm, fo, r1.merged({"startCue": fc}, true))
	var won8 := false
	if fplan.get("next_stroke") is Dictionary and o1.get("turn") == "human" and not o1.get("foul"):
		var r2 := _sim("eight", r1.end[0], r1.end.slice(1), fplan.next_stroke)
		won8 = Rules.resolve_shot(o1, r1.end.slice(1), r2.merged({"startCue": r1.end[0]}, true)).get("winner") == "human"
	ok(won8, "before the black: replayed, the 5 then the 8 win the rack")
	# 4c. the same table, as the user watched it (2026-12-17): the white must not run into the black (a kiss is luck,
	# not position), draw past medium (the ruler runs to 2 cm) holds it behind the black, and the black left is the
	# short one into the near corner, not the length of the table
	var kissed := Coach._kissed(r1.events, 5, [8], "eight")
	var black_e: Dictionary = fp._ease(r1.end[0], [8], r1.end.slice(1), false)
	print("before the black, leave: white %.0f,%.0f kiss %s, black %s ease %.2f" % [r1.end[0].x, r1.end[0].y, kissed, black_e.info, black_e.e])
	ok(not kissed, "before the black: the white stays off the black")
	ok(fplan.top <= -1.5, "before the black: draw past medium (%.2f cm)" % fplan.top)
	ok(black_e.info != null and int(black_e.info.pocket) == 2 and r1.end[0].x < 185.0, "before the black: the white stops behind the black for the near corner (%s)" % str(black_e.info))
	var qp: Dictionary = await Coach.new().plan({"game": "eight", "cue": fc, "objects": fo}, fm, false)
	var rq := _sim("eight", fc, fo, {"angle": qp.aim, "power": qp.power, "top": qp.top, "side": qp.get("side", 0.0)})
	ok(qp.get("pot") == 5 and not Coach._kissed(rq.events, 5, [8], "eight") and qp.top <= -1.5, "before the black, quick plan: full draw, the white stays off the black (%.0f, %.2f)" % [qp.power, qp.top])
	# the kiss check itself: a second contact with the next ball counts, a double kiss on the first ball does not
	var ev := [{"type": "contact", "balls": [0, 5]}, {"type": "contact", "balls": [0, 5]}, {"type": "pot", "ball": 5}]
	ok(not Coach._kissed(ev, 5, [8], "eight"), "kiss check: a double kiss on the potted ball is no kiss")
	ok(Coach._kissed(ev + [{"type": "contact", "balls": [8, 0]}], 5, [8], "eight"), "kiss check: the white into the black after the pot is a kiss")
	ok(not Coach._kissed([{"type": "contact", "balls": [0, 8]}], 8, [8], "eight"), "kiss check: hitting the black first is the shot, not a kiss")
	# a split of my own cluster touches my balls on purpose: not a kiss; the 8 still is; snooker never (review R19b-1)
	var into3 := ev + [{"type": "contact", "balls": [0, 3]}]
	ok(is_equal_approx(Coach._kiss_keep(into3, 5, [3, 8], "eight", 0.0), Coach.KISS_KEEP), "kiss keep: the white into my next ball costs the leave")
	ok(is_equal_approx(Coach._kiss_keep(into3, 5, [3, 8], "eight", .16), 1.0), "kiss keep: the same contact splitting my cluster costs nothing")
	ok(is_equal_approx(Coach._kiss_keep(ev + [{"type": "contact", "balls": [0, 8]}], 5, [3, 8], "eight", .16), Coach.KISS_KEEP), "kiss keep: a split that runs into the 8 still costs")
	ok(is_equal_approx(Coach._kiss_keep(into3, 5, [3.0, 8.0], "eight", 0.0), Coach.KISS_KEEP), "kiss keep: ids read as floats still count")
	ok(is_equal_approx(Coach._kiss_keep(into3, 5, [3, 8], "snooker", 0.0), 1.0), "kiss keep: snooker has no kiss cost")
	# a touch that barely moves the next ball is position, not luck; a knock that sends it away (or in) is not
	var st0 := [{"id": 3, "x": 100.0, "y": 50.0, "active": true}, {"id": 8, "x": 150.0, "y": 50.0, "active": true}]
	var brushed := [{"id": 3, "x": 102.0, "y": 51.0, "active": true}, {"id": 8, "x": 150.0, "y": 50.0, "active": true}]
	var knocked := [{"id": 3, "x": 130.0, "y": 80.0, "active": true}, {"id": 8, "x": 150.0, "y": 50.0, "active": true}]
	ok(is_equal_approx(Coach._kiss_keep(into3, 5, [3, 8], "eight", 0.0, st0, brushed), 1.0), "kiss keep: brushing the next ball 2 cm costs nothing")
	ok(is_equal_approx(Coach._kiss_keep(into3, 5, [3, 8], "eight", 0.0, st0, knocked), Coach.KISS_KEEP), "kiss keep: knocking it 40 cm costs the leave")
	# 5. a match (1-on-1, tournament, online; user 2026-12-17: the route in every mode): checked with the match's
	# own referee to the 8, as in practice
	var mt := await _case("eight endgame, match", "eight", [60, 56], [[2, 100, 40], [5, 150, 75], [8, 185, 40], [11, 130, 100], [14, 60, 95]], solids, true, true, _m("eight", solids, false))
	ok(mt.get("pre_route", []).size() == 3, "match play: the plan itself numbers the whole order before the check (%s)" % str(mt.get("pre_route")))
	ok(int(mt.get("route_checked", 0)) > 2 and mt.get("route", []).slice(-1) == [8], "match play: the route is checked past the 1 and 2, the 8 last (%s, %d)" % [str(mt.get("route")), int(mt.get("route_checked", 0))])
	# 5c. snooker, two reds left (user 2026-12-17): red and colour in turn, each colour back on its spot, and every
	# checked pot replays through the referee with the respots
	var spots: Dictionary = Rules.snooker_spots()
	var colours := []
	for id in [16, 17, 18, 19, 20, 21]:
		colours.append([id, spots[id].x, spots[id].y])
	var sm := _m("snooker", null, false).merged({"phase": "red", "scores": {"human": 20, "cpu": 30}}, true)
	var sk := await _case("snooker two reds", "snooker", [292, 52], [[1, 330, 30], [2, 330, 150]] + colours, null, null, true, sm)
	var sr: Array = sk.get("route", [])
	var alt := true
	for k in mini(4, sr.size()):
		if (int(sr[k]) <= 15) != (k % 2 == 0):
			alt = false
	ok(sr.size() >= 4 and alt, "snooker two reds: red, colour, red, colour (%s)" % str(sr))
	ok(sk.get("pre_route", []).size() == 2 * 2 + 6, "snooker two reds: the plan itself numbers the order to the black before the check (%s)" % str(sk.get("pre_route")))
	ok(int(sk.get("route_checked", 0)) >= 3, "snooker two reds: the check goes past the 1 and 2 (%d)" % int(sk.get("route_checked", 0)))
	ok(sr.size() == 2 * 2 + 6, "snooker two reds: two reds or fewer, the order runs to the black (%d numbers)" % sr.size())
	ok(sr.slice(-6) == [16, 17, 18, 19, 20, 21], "snooker two reds: then the colours yellow to black (%s)" % str(sr.slice(-6)))
	# 5c2. snooker, fifteen reds spread (review R24-S1, S4): the check keeps to the snooker budget, every checked pot
	# replays, and the order shows at most 8 numbers
	var reds15 := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 2412
	while reds15.size() < 15:
		var q := Vector2(rng.randf_range(120, 340), rng.randf_range(15, 163))
		if reds15.all(func(r): return q.distance_to(Vector2(r[1], r[2])) > 8.0) and colours.all(func(cc): return q.distance_to(Vector2(cc[1], cc[2])) > 8.0):
			reds15.append([reds15.size() + 1, q.x, q.y])
	var sf := await _case("snooker fifteen reds", "snooker", [60, 70], reds15 + colours, null, null, true, _m("snooker", null, false).merged({"phase": "red"}, true))
	ok(sf.get("route", []).size() <= Coach.SNOOKER_SHOWN, "snooker fifteen reds: at most %d numbers (%s)" % [Coach.SNOOKER_SHOWN, str(sf.get("route"))])
	# 5d. snooker, the colours (blue, pink, black): in order, checked to the black, the frame won on replay
	var cm := _m("snooker", null, false).merged({"phase": "clearance", "clearance": 19, "scores": {"human": 40, "cpu": 30}}, true)
	var cl := await _case("snooker colours", "snooker", [178.45, 130], [[19, spots[19].x, spots[19].y], [20, spots[20].x, spots[20].y], [21, spots[21].x, spots[21].y]], null, null, true, cm)
	ok(cl.get("route", []) == [19, 20, 21], "snooker colours: blue, pink, black (%s)" % str(cl.get("route")))
	# 5e. the estimate's phases (review R24-F1, F5): a colour after a red goes back on its spot and the reds go on;
	# a free ball in the colours scores as the ball on (yellow), goes back on its spot, and yellow is still next
	var est_c: Array = await _est_order(_m("snooker", null, false).merged({"phase": "colour"}, true), [[1, 120, 60]] + colours, 21, [300, 120])
	ok(est_c.size() == 1 + 2 + 6 and est_c[1] == 1 and est_c.slice(-6) == [16, 17, 18, 19, 20, 21], "snooker estimate from the colour phase: black, the red, a colour, then yellow to black (%s)" % str(est_c))
	var est_f: Array = await _est_order(_m("snooker", null, false).merged({"phase": "clearance", "clearance": 16, "freeBall": 20}, true), colours, 20, [250, 120])
	ok(est_f == [20, 16, 17, 18, 19, 20, 21], "snooker estimate, a free ball on the pink: then yellow to black, the pink back on its spot (%s)" % str(est_f))
	var est_r: Array = await _est_order(_m("snooker", null, false), [[1, 120, 60], [2, 200, 40], [3, 250, 140], [4, 300, 60]] + colours, 1, [100, 80])
	ok(est_r.size() == Coach.SNOOKER_SHOWN and est_r.size() <= 8, "snooker estimate with reds left: at most 8 numbers, so the black is not buried in them (%s)" % str(est_r))
	Phys.set_table_profile("eight")
	# 5b. a free table (no referee) in 9-ball: the checked part goes lowest first, the 9 last (review R19-O5)
	var fst := {"game": "nine", "free_table": true, "cue": {"id": 0, "x": 60.0, "y": 56.0, "active": true}, "objects": _objs([[3, 110, 40], [6, 160, 78], [9, 190, 35]])}
	var fpl: Dictionary = await Coach.new().plan(fst, null, true)
	if fpl.get("kind") == "pot":
		fpl.merge(await Coach.new().check_route(fst, null, fpl), true)
	var fck: Array = fpl.get("route", []).slice(0, int(fpl.get("route_checked", 0)))
	var sorted_ck := fck.duplicate()
	sorted_ck.sort()
	# and the plan plays position the way the route is numbered: on the lowest ball left, not the 9 (review R19b)
	ok(fpl.get("next") is Dictionary and int(fpl.next.id) == 6, "free table nine: the plan sets up the 6 after the 3 (%s)" % str(fpl.get("next")))
	print("free table nine: route %s, checked %d" % [str(fpl.get("route")), int(fpl.get("route_checked", 0))])
	ok(fck.size() >= 2 and fck == sorted_ck and (not fpl.get("route_clears", false) or int(fck[-1]) == 9), "free table nine: the checked balls go lowest first (%s)" % str(fck))
	# 6. in the game: COACH shows its advice first, then the checked numbers turn bright on the table
	var kept := _keep_saves()
	await _in_game("practice")
	await _in_game("cpu")   # 1-on-1 against the computer (user 2026-12-17: the route in every mode)
	_put_back(kept)
	ok(aim_fails == 0, "every checked route stroke still drops 0.15 degrees either side (%d misses)" % aim_fails)
	print("COACH_ROUTE_CHECKED " + ("OK" if fails == 0 else "FAILED (%d)" % fails))
	get_tree().quit(1 if fails else 0)

## COACH's estimated snooker order alone (no stroke: the ball is taken as potted where it lies).
func _est_order(m: Dictionary, balls: Array, first: int, cue: Array) -> Array:
	Phys.set_table_profile("snooker")
	var c := Coach.new()
	var c0 := {"id": 0, "x": float(cue[0]), "y": float(cue[1]), "active": true}
	c.S = {"game": "snooker", "cue": c0, "objects": _objs(balls)}
	c.M = m
	c.snooker = true
	c.me = "human"
	c.R = Phys.R
	c.W = Phys.W
	c.H = Phys.H
	c.live = c.S.objects.filter(func(b): return Coach._on(b))
	return await c._snooker_order({"pot": first, "id": first, "finish": c0}, [first])

## The game writes progress (the walkthroughs marked done); CI runs every test on one save, so it goes back after.
func _keep_saves() -> Dictionary:
	var out := {}
	for path in ["user://progress.json", "user://profile.cfg"]:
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
	ok(kept.keys().all(func(path): return (not FileAccess.file_exists(path)) if kept[path] == null else FileAccess.get_file_as_bytes(path) == kept[path]), "the save files are back as they were")

func _in_game(mode: String) -> void:
	App.OFFLINE = true
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	App.launch = {"game": "eight", "mode": mode, "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(1.0).timeout
	g.faceoff_view = null
	g.bg_paused = false
	g.match_state.breaking = false
	g.match_state.ballInHand = false
	g.match_state.placement = null
	g.match_state.groups = {"human": "solids", "cpu": "stripes"}
	g.match_state.turn = "human"
	g.objects = _objs([[2, 100, 40], [5, 150, 75], [8, 185, 40], [11, 130, 100], [14, 60, 95]])
	g.cue = {"id": 0, "x": 60.0, "y": 56.0, "active": true}
	g._place_balls()
	g.ai.credits = 99
	g.ai.press(true)
	var t0 := Time.get_ticks_msec()
	var shown_at := -1
	var dim_first := false
	while Time.get_ticks_msec() - t0 < 30000:
		await get_tree().process_frame
		var p = g.ai.plan
		if p == null or g.ai.busy:
			continue
		if shown_at < 0:
			shown_at = Time.get_ticks_msec() - t0
			dim_first = int(p.get("route_checked", 0)) < p.get("route", []).size()
		if int(p.get("route_checked", 0)) >= p.get("route", []).size():
			break
	var p = g.ai.plan
	await get_tree().create_timer(0.3).timeout
	var bright := 0
	for l in g.hud._coach_marks:
		if l.visible and l.text.is_valid_int() and (l as Label).get_theme_color("font_color") != g.ai.ESTIMATED:
			bright += 1
	print("in game (" + mode + "): advice shown after %d ms (route then %s), route %s checked %d, %d bright numbers" % [shown_at, "estimated" if dim_first else "already checked", str(p.get("route") if p else null), int(p.get("route_checked", 0)) if p else -1, bright])
	ok(p != null and int(p.get("route_checked", 0)) == p.get("route", []).size() and p.get("route_clears", false), "in game (" + mode + "): the route is checked to the 8")
	ok(p != null and bright == p.get("route", []).size(), "in game (" + mode + "): every checked number is bright on the table (%d)" % bright)
	# a ball the order comes back to (a snooker colour on its spot): one label with its numbers, and a checked
	# number never shares a label with an estimated one (user 2026-12-17: the route in every mode and snooker)
	if p != null:
		g.ai.plan = p.merged({"route": [2, 5, 8, 5, 8, 2], "route_checked": 4}, true)
		g._redraw_guide()
		var texts: Array = g.hud._coach_marks.filter(func(l): return l.visible).map(func(l): return l.text)
		var est: Array = g.hud._coach_marks.filter(func(l): return l.visible and (l as Label).get_theme_color("font_color") == g.ai.ESTIMATED).map(func(l): return l.text)
		var golds: Array = g.hud._coach_marks.filter(func(l): return l.visible and l.text.left(1).is_valid_int() and (l as Label).get_theme_color("font_color") == g.ai.GOLD).map(func(l): return l.text)
		print(mode + ", in game, repeated balls: %s (estimated %s, gold %s)" % [str(texts), str(est), str(golds)])
		ok("2 & 4" in texts and "3" in texts and "5" in texts and "6" in texts and est.has("5") and est.has("6") and not est.has("2 & 4") and not est.has("3"),
			"in game (" + mode + "): a repeated ball carries its numbers in one label, checked and estimated apart")
		ok(golds == ["1"], "in game (" + mode + "): only the 1 is gold, a later visit to the same ball is not (%s)" % str(golds))
		# the ball potted now comes back within the checked part (a snooker colour): its 3 is white, apart from the gold 1
		g.ai.plan = p.merged({"route": [2, 5, 2, 8], "route_checked": 3}, true)
		g._redraw_guide()
		var g2: Array = g.hud._coach_marks.filter(func(l): return l.visible and l.text.left(1).is_valid_int() and (l as Label).get_theme_color("font_color") == g.ai.GOLD).map(func(l): return l.text)
		var t2: Array = g.hud._coach_marks.filter(func(l): return l.visible).map(func(l): return l.text)
		ok(g2 == ["1"] and "3" in t2, "in game (" + mode + "): the gold 1 stands alone, the same ball's checked 3 is its own white label (%s, %s)" % [str(g2), str(t2)])
		g.ai.plan = p
	g.queue_free()
