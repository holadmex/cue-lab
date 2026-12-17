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

func _m(game: String, groups) -> Dictionary:
	var m: Dictionary = Rules.create_match("medium", game, "human")
	return m.merged({"turn": "human", "breaking": false, "ballInHand": false, "placement": null, "groups": groups, "solo": true}, true)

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
		objects = r.end.slice(1)
		m = out
	return {"done": done, "won": won, "strokes": strokes.size()}

func _case(name: String, game: String, cue: Array, balls: Array, groups, expect_clear, fine := true) -> Dictionary:
	var objects := _objs(balls)
	var c0 := {"id": 0, "x": float(cue[0]), "y": float(cue[1]), "active": true}
	var m := _m(game, groups)
	var p := Coach.new()
	var t0 := Time.get_ticks_msec()
	var plan: Dictionary = await p.plan({"game": game, "cue": c0, "objects": objects}, m, fine)
	if plan.get("kind") != "pot":
		ok(false, "%s: COACH plays a pot (got %s)" % [name, plan.get("kind")])
		return plan
	# the plan alone never waits for the route check: past the 1 and a checked 2 it is an estimate
	ok(int(plan.get("route_checked", 0)) <= 2 and not plan.get("route_clears", false) and plan.get("route_strokes", []).is_empty(),
		"%s: the plan itself claims no checked route (%d)" % [name, int(plan.get("route_checked", 0))])
	var cr := Coach.new()
	plan.merge(await cr.check_route({"game": game, "cue": c0, "objects": objects}, m, plan), true)
	var ms := Time.get_ticks_msec() - t0
	ok(int(plan.get("route_sims", 0)) <= Coach.ROUTE_BUDGET + 4, "%s: the route check stays inside its budget (%d sims)" % [name, int(plan.get("route_sims", 0))])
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
	# 5. a match (not practice): nothing to check, the 1 and 2 stay as the plan made them
	var mm: Dictionary = _m("eight", solids)
	mm.solo = false
	var st5 := {"game": "eight", "cue": {"id": 0, "x": 60.0, "y": 56.0, "active": true}, "objects": _objs([[2, 100, 40], [5, 150, 75], [8, 185, 40]])}
	var pm: Dictionary = await Coach.new().plan(st5, mm, true)
	ok((await Coach.new().check_route(st5, mm, pm)).is_empty(), "match play: no route check (only 1 and 2 are shown)")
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
	await _in_game()
	_put_back(kept)
	ok(aim_fails == 0, "every checked route stroke still drops 0.15 degrees either side (%d misses)" % aim_fails)
	print("COACH_ROUTE_CHECKED " + ("OK" if fails == 0 else "FAILED (%d)" % fails))
	get_tree().quit(1 if fails else 0)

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

func _in_game() -> void:
	App.OFFLINE = true
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	App.launch = {"game": "eight", "mode": "practice", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(1.0).timeout
	g.faceoff_view = null
	g.bg_paused = false
	g.match_state.breaking = false
	g.match_state.ballInHand = false
	g.match_state.placement = null
	g.match_state.groups = {"human": "solids", "cpu": "stripes"}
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
	print("in game: advice shown after %d ms (route then %s), route %s checked %d, %d bright numbers" % [shown_at, "estimated" if dim_first else "already checked", str(p.get("route") if p else null), int(p.get("route_checked", 0)) if p else -1, bright])
	ok(p != null and int(p.get("route_checked", 0)) == p.get("route", []).size() and p.get("route_clears", false), "in game: the route is checked to the 8")
	ok(p != null and bright == p.get("route", []).size(), "in game: every checked number is bright on the table (%d)" % bright)
	g.queue_free()
