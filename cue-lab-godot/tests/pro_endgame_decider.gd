extends Node
## Professional never trades a frame-deciding stroke away (handoff F1, 2026-12-16).
## The handoff's position: snooker clearance, black only, 60-60, the only pot a bank. Before the fix the bank
## preference swapped the winning bank for a safety on most seeds (151, 1, 3, 4 ...), and Watch mode's random miss
## missed it on every seed. Each stroke is judged by what it does: physics plus the referee, not the planner's flags.
var fails := 0
const WHITE := {"active": true, "id": 0, "x": 272.107849121094, "y": 48.0299377441406}
const SPOT := Vector2(110.191551208496, 144.253295898438)
## the winning bank the planner found with seed 2 before the fix (handoff F1)
const WIN := {"angle": 148.317415148288, "power": 55.0, "top": -1.0, "side": 1.0, "ball": 21, "rail": "left", "pocket": 5}

func _check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)
	else:
		print("ok   ", what)

func _m(extra: Dictionary) -> Dictionary:
	var m := {"ballInHand": false, "breaker": "human", "breaking": false, "clearance": 21, "cpuMisses": 0, "difficulty": "pro", "fouls": {"cpu": 0, "human": 0},
		"game": "snooker", "groups": null, "phase": "clearance", "proChances": 2, "scores": {"cpu": 60, "human": 60}, "turn": "cpu"}
	return m.merged(extra, true)

func _verdict(st: Dictionary, m: Dictionary, sh: Dictionary) -> Dictionary:
	if sh.get("cue") != null:   # ball in hand: the stroke is played from where the planner put the white
		st = st.merged({"cue": {"active": true, "id": 0, "x": sh.cue.x, "y": sh.cue.y}}, true)
	var res: Dictionary = Phys.simulate(st.merged({"angle": sh.angle, "power": sh.power, "top": sh.get("top", 0.0), "side": sh.get("side", 0.0), "record": false}, true))
	var v: Dictionary = Rules.resolve_shot(m.duplicate(true), st.objects, res)
	v["potted"] = res.events.filter(func(e): return e.type == "pot").map(func(e): return int(e.ball))
	return v

func _plays(st: Dictionary, m: Dictionary, seeds: Array) -> Array:
	var out := []
	for sd in seeds:
		var r := RandomNumberGenerator.new()
		r.seed = sd
		var p := Planner.new(func(): return r.randf())
		p.clock = false   # the time budgets off: the same choice on any machine (review R17-O6)
		var sh: Dictionary = await p.computer_shot(st, m)
		out.append([sd, sh, _verdict(st, m, sh), p.sims_between_checks])
	return out

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("snooker")
	var black := {"game": "snooker", "cue": WHITE, "objects": [{"active": true, "id": 21, "x": SPOT.x, "y": SPOT.y}]}
	_check(_verdict(black, _m({}), WIN).get("winner") == "cpu", "fixture: the seed-2 bank really wins the frame")

	# 1. the handoff's black: bank preference and random pick (plain), a miss already used, the opener stage (dryRun 3)
	# and Watch mode's random miss. The guard sits after every late stage (bank swap, foul fallback, both openers, the
	# safety fallback) and before the miss budget, so one guard covers them all; its mutations are in the round notes.
	# (the opener stage case also passed before the fix: it is kept so that stage stays covered)
	for cs in [["60-60", {}, [151, 1, 2, 3, 4]], ["a miss already used", {"cpuMisses": 1}, [151, 1, 3]],
			["opener stage", {"dryRun": 3}, [151, 1, 3]], ["Watch mode", {"watch": true}, [151, 1, 2, 3, 4, 5, 6]]]:
		var m := _m(cs[1])
		var bad := []
		var run := 0
		for row in await _plays(black, m, cs[2]):
			if row[2].get("winner") != "cpu" or row[1].has("missBy") or row[1].get("planMiss", false):
				bad.append(row[0])
			run = maxi(run, row[3])
		_check(bad.is_empty(), "the black, %s: Professional wins the frame on every seed (lost on seeds %s)" % [cs[0], bad])
		# the re-check is part of the search: one simulation per look at the clock, like the rest (review R17-O2)
		_check(run <= 1, "the black, %s: at most one simulation between looks at the clock (%d)" % [cs[0], run])

	# 2. pink then black: the black off its spot blocks the pink's direct pot, so the pink's pot is a bank (left
	# cushion, pocket 5). At 60-55 the pink puts the frame out of reach (66-55, 7 left): it is always played, then the
	# black from wherever the white stops is never deliberately missed.
	var pink := {"game": "snooker", "cue": WHITE, "objects": [{"active": true, "id": 20, "x": SPOT.x, "y": SPOT.y}, {"active": true, "id": 21, "x": 300.0, "y": 120.0}]}
	var m_sec := _m({"clearance": 20, "scores": {"cpu": 60, "human": 55}})
	var bad_p := []
	var after = null
	for row in await _plays(pink, m_sec, [151, 1, 2, 3, 4]):
		if not row[1].has("rail") or row[2].get("foul") != null or row[2].potted != [20] or row[1].has("missBy") or row[1].get("planMiss", false):
			bad_p.append(row[0])
		after = row
	_check(bad_p.is_empty(), "pink bank that secures the frame at 60-55: potted on every seed (failed on %s)" % [bad_p])
	if after != null and after[2].potted == [20]:
		var res: Dictionary = Phys.simulate(pink.merged({"angle": after[1].angle, "power": after[1].power, "top": after[1].get("top", 0.0), "side": after[1].get("side", 0.0), "record": false}, true))
		var cue2: Dictionary = res.end[0]
		var blk2: Array = res.end.filter(func(b): return int(b.id) == 21)
		var next := {"game": "snooker", "cue": {"active": true, "id": 0, "x": cue2.x, "y": cue2.y}, "objects": [{"active": true, "id": 21, "x": blk2[0].x, "y": blk2[0].y}]}
		var m2 := _m({"scores": {"cpu": 66, "human": 55}})
		var bad_b := []
		for row in await _plays(next, m2, [151, 1, 3]):
			if row[1].has("missBy") or row[1].get("planMiss", false) or row[2].get("winner") != "cpu":
				bad_b.append(row[0])
		_check(bad_b.is_empty(), "then the black at 66-55: Professional wins the frame, no planned miss (failed on %s)" % [bad_b])
	# the same bank at 60-60 decides nothing (66-60 with 7 left): a safety stays a fair choice, so the bank preference
	# still turns some seeds into a safety, and every stroke is legal
	var m_open := _m({"clearance": 20})
	var safeties := 0
	var fouls := 0
	for row in await _plays(pink, m_open, [151, 1, 2, 3, 4]):
		if row[2].get("foul") != null:
			fouls += 1
		elif row[2].potted.is_empty() and row[2].get("turn") == "human":
			safeties += 1
	_check(fouls == 0 and safeties >= 1, "pink bank at 60-60 (not deciding): a safety is still played on some seeds (%d/5), no fouls (%d)" % [safeties, fouls])

	# 3. a ranked stroke's flags are only a claim: one that says it wins but does not is passed over for one that does
	var p := Planner.new(func(): return .5)
	p.clock = false
	var fake := WIN.merged({"angle": WIN.angle + 25.0, "wins": true, "score": 100500.0}, true)
	var safety := {"angle": 10.0, "power": 20.0, "top": 0.0, "side": 0.0, "ball": 21, "pots": false, "wins": false, "secures": false, "score": 300.0}
	var kept: Dictionary = await p._keep_decider(black, _m({}), safety, [fake, WIN.merged({"wins": true, "score": 100100.0}, true), safety])
	_check(_verdict(black, _m({}), fake).get("winner") != "cpu", "fixture: the false claim does not win the frame for the computer")
	_check(is_equal_approx(kept.angle, WIN.angle) and _verdict(black, _m({}), kept).get("winner") == "cpu", "a false 'wins' claim is checked and passed over for the real win")
	# 4. no stroke decides the frame: the chosen stroke (here a safety) is kept as it is
	var same: Dictionary = await p._keep_decider(black, _m({}), safety, [safety])
	_check(same == safety, "nothing decides the frame: the safety is kept unchanged")

	# 5. a stroke whose own claim does not hold up is played as what it is: no 'wins' flag left on it
	var lone: Dictionary = await p._keep_decider(black, _m({}), fake, [])
	_check(not lone.get("wins", true) and not lone.get("secures", true), "a chosen stroke with a false 'wins' claim loses the flag")

	# 6. a foul on the last black ends the frame for the higher score, but it is never chosen as the "win": leading
	# 70-50 with the white touching (or nearly) the black, Professional plays a legal stroke (review R17-O1)
	for lay in [[Vector2(281.96, 75.55), Vector2(280.08, 81.98)], [Vector2(295.31, 126.27), Vector2(295.86, 119.54)], [Vector2(101.77, 119.66), Vector2(95.92, 122.98)]]:
		var st := {"game": "snooker", "cue": {"active": true, "id": 0, "x": lay[0].x, "y": lay[0].y}, "objects": [{"active": true, "id": 21, "x": lay[1].x, "y": lay[1].y}]}
		var mf := _m({"scores": {"cpu": 70, "human": 50}})
		var fouled := []
		for row in await _plays(st, mf, [151, 1, 3]):
			if row[2].get("foul") != null:
				fouled.append("%d:%s" % [row[0], row[2].foul])
		_check(fouled.is_empty(), "70-50, white by the black at %s: never a foul that ends the frame (%s)" % [lay[0], fouled])
	var touch := {"game": "snooker", "cue": {"active": true, "id": 0, "x": 281.96, "y": 75.55}, "objects": [{"active": true, "id": 21, "x": 280.08, "y": 81.98}]}
	var miss_black := {"angle": 180.0, "power": 20.0, "top": 0.0, "side": 0.0, "ball": 21, "wins": true, "score": 97500.0}
	_check(_verdict(touch, _m({"scores": {"cpu": 70, "human": 50}}), miss_black).get("foul") != null, "fixture: missing the black is a foul that still ends the frame")
	var kf: Dictionary = await p._keep_decider(touch, _m({"scores": {"cpu": 70, "human": 50}}), safety, [miss_black, safety])
	_check(not kf.get("wins", false) and kf.angle == safety.angle, "a foul claiming 'wins' is never picked")

	# 7. regression guard only (passes before the fix too, a direct pot): the re-spotted black (tied, ball in hand in
	# the D, the black on its spot): Professional pots it
	var spots: Dictionary = Rules.snooker_spots()
	var respot := {"game": "snooker", "cue": WHITE, "objects": [{"active": true, "id": 21, "x": spots[21].x, "y": spots[21].y}]}
	var bad_r := []
	for row in await _plays(respot, _m({"scores": {"cpu": 67, "human": 67}, "ballInHand": true, "reSpottedBlack": true, "respot": [21]}), [151, 1, 3]):
		if row[2].get("foul") != null or not row[2].potted.has(21):
			bad_r.append(row[0])
	_check(bad_r.is_empty(), "re-spotted black from the D at 67-67: potted on every seed (failed on %s)" % [bad_r])

	# 9. 9-ball (review R17-F1): the ranking rates a pool win it did not aim at (a 9 potted by luck) low on purpose, so
	# the guard must not lift such a fluke above the ranked pot; an aimed win (a bank of the 1 that also drops the 9)
	# is kept. Positions from a fixed generator (seed 4242) as in the review's probe; planner seed 7.
	Phys.set_table_profile("pool")
	var nines := _nine_positions(51)
	for i in [1, 2, 12, 33]:
		var row: Array = (await _plays(nines[i][0], nines[i][1], [7]))[0]
		_check(not (row[2].get("winner") == "cpu" and not row[1].get("aimed", false)), "9-ball position %d: no unaimed fluke win promoted over the ranked pot (ball %s, aimed %s, winner %s)" % [i, row[1].get("ball"), row[1].get("aimed"), row[2].get("winner")])
	for i in [35, 38, 50]:
		var row: Array = (await _plays(nines[i][0], nines[i][1], [7]))[0]
		_check(row[2].get("winner") == "cpu" and row[1].get("aimed", false), "9-ball position %d: the aimed winning bank is played (winner %s)" % [i, row[2].get("winner")])
	Phys.set_table_profile("snooker")

	# 8. regression guard only (passes before the fix too, a direct pot): 8-ball, only the 8 left for the computer
	Phys.set_table_profile("pool")
	var eight := {"game": "eight", "cue": {"active": true, "id": 0, "x": 150.0, "y": 40.0}, "objects": [{"active": true, "id": 8, "x": 60.0, "y": 80.0}, {"active": true, "id": 1, "x": 180.0, "y": 90.0}]}
	var m8: Dictionary = Rules.create_match("pro", "eight", "human").merged({"turn": "cpu", "breaking": false, "ballInHand": false,
		"placement": null, "groups": {"human": "solids", "cpu": "stripes"}, "cpuMisses": 0, "proChances": 1}, true)
	var bad_8 := []
	for row in await _plays(eight, m8, [151, 1, 3]):
		if row[2].get("winner") != "cpu":
			bad_8.append("%d: ball %s pocket %s potted %s foul %s winner %s msg %s" % [row[0], row[1].get("ball"), row[1].get("pocket"), row[2].potted, row[2].get("foul"), row[2].get("winner"), row[2].get("message")])
	_check(bad_8.is_empty(), "8-ball, the computer on the 8: wins on every seed (failed on %s)" % [bad_8])
	# 10. The last solid before the black (round 19 probe, 2026-12-17): the Professional pots the 5 without running the
	# white into the 8. Before the fix it kissed the black on seeds 1, 3 and 4 here (clock off; the round 19 probe,
	# clock on, on 1, 2 and 3): a kiss leave scored as well as a clean one. 4 kisses in 40 broken racks, 1 after
	var last := {"game": "eight", "cue": {"active": true, "id": 0, "x": 83.5646614001161, "y": 73.2979565083632},
		"objects": [[5, 150, 75], [8, 185, 40], [11, 130, 100], [14, 60, 95]].map(func(b): return {"active": true, "id": b[0], "x": float(b[1]), "y": float(b[2])})}
	var ml: Dictionary = Rules.create_match("pro", "eight", "human").merged({"turn": "cpu", "breaking": false, "ballInHand": false,
		"placement": null, "groups": {"human": "stripes", "cpu": "solids"}, "cpuMisses": 0, "proChances": 0}, true)
	var kissed := []
	var no_pot := []
	for row in await _plays(last, ml, [1, 2, 3, 4, 5, 6]):
		var sh: Dictionary = row[1]
		var res: Dictionary = Phys.simulate(last.merged({"angle": sh.angle, "power": sh.power, "top": sh.get("top", 0.0), "side": sh.get("side", 0.0), "record": false}, true))
		if Coach._kissed(res.events, 5, [8], "eight"):
			kissed.append("%d: power %.0f top %.2f side %.2f" % [row[0], sh.power, sh.get("top", 0.0), sh.get("side", 0.0)])
		if not (5 in row[2].potted) or row[2].get("turn") != "cpu" or row[2].get("foul") != null:
			no_pot.append("%d: potted %s turn %s" % [row[0], row[2].potted, row[2].get("turn")])
	_check(no_pot.is_empty(), "8-ball, the last solid: the Professional pots it and keeps the table on every seed (%s)" % [no_pot])
	_check(kissed.is_empty(), "8-ball, the last solid: it never gets position by kissing the black (kissed on %s)" % [kissed])
	# the same leave scored directly: with only the 8 next a touch on it costs KISS_COST in 8-ball and Red & Yellow,
	# and nothing in 9-ball, where the 8 can be the next ball too (Opus review R31-1)
	var sc := Planner.new(func(): return .5)
	var leave_end := [{"active": true, "id": 0, "x": 160.0, "y": 60.0}, {"active": true, "id": 8, "x": 186.0, "y": 41.0}, {"active": true, "id": 9, "x": 60.0, "y": 30.0}]
	var kiss_leave := {"end": leave_end, "events": [{"type": "contact", "balls": [0, 7]}, {"type": "contact", "balls": [0, 8]}]}
	var clean_leave := {"end": leave_end, "events": [{"type": "contact", "balls": [0, 7]}]}
	var after8: Dictionary = ml.merged({"turn": "cpu"}, true)
	var after9: Dictionary = Rules.create_match("pro", "nine", "human").merged({"turn": "cpu", "breaking": false, "ballInHand": false, "placement": null}, true)
	var d8: float = sc._position_score(after8, clean_leave, "cpu") - sc._position_score(after8, kiss_leave, "cpu")
	var d9: float = sc._position_score(after9, clean_leave, "cpu") - sc._position_score(after9, kiss_leave, "cpu")
	var afteruk: Dictionary = ml.merged({"game": "uk", "turn": "cpu"}, true)
	var duk: float = sc._position_score(afteruk, clean_leave, "cpu") - sc._position_score(afteruk, kiss_leave, "cpu")
	_check(is_equal_approx(d8, Planner.KISS_COST) and is_equal_approx(duk, Planner.KISS_COST) and is_equal_approx(d9, 0.0) and Rules.legal_targets(after9, leave_end.slice(1), "cpu") == [8],
		"a touch on the 8 costs %.0f with only the 8 next in 8-ball, %.0f in Red & Yellow, %.0f in 9-ball with the 8 next (Fable review R31)" % [d8, duk, d9])
	Phys.set_table_profile("snooker")

	print("PRO_ENDGAME_DECIDER ", "OK" if fails == 0 else "FAILED %d" % fails)
	get_tree().quit(1 if fails else 0)

## 9-ball layouts from a fixed generator: the 9 plus 2-4 of the 1-4, white and balls apart (review R17-F1 probe).
func _nine_positions(n: int) -> Array:
	var W: float = Phys.W
	var H: float = Phys.H
	var R: float = Phys.R
	var gen := RandomNumberGenerator.new()
	gen.seed = 4242
	var out := []
	for i in n:
		var ids := [9]
		var nb: int = 2 + gen.randi() % 3
		var pool_ids := [1, 2, 3, 4, 5, 6, 7, 8]
		for k in nb:
			ids.append(pool_ids[k + gen.randi() % 2 * 0])
		var pts := []
		for id in [0] + ids:
			var q := Vector2.ZERO
			for tries in 200:
				q = Vector2(gen.randf_range(4 * R, W - 4 * R), gen.randf_range(4 * R, H - 4 * R))
				var okp := true
				for o in pts:
					if o.distance_to(q) < 2.4 * R:
						okp = false
				if okp:
					break
			pts.append(q)
		var balls := []
		for k in ids.size():
			balls.append({"active": true, "id": ids[k], "x": pts[k + 1].x, "y": pts[k + 1].y})
		var st := {"game": "nine", "cue": {"active": true, "id": 0, "x": pts[0].x, "y": pts[0].y}, "objects": balls}
		var m: Dictionary = Rules.create_match("pro", "nine", "human").merged({"turn": "cpu", "breaking": false, "ballInHand": false, "placement": null, "cpuMisses": 0, "proChances": 1, "pushOutAvailable": false}, true)
		out.append([st, m])
	return out
