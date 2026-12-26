extends Node
## Soft and hard position by the table, not by a rule (user 2026-12-17: "he can play soft position too, there should
## be a balance ... depending on situations, not a static rule"). COACH replays its finalists as a person plays them
## (Coach.human_errors: the pull-back pace off a few %, the spin dot a little off), and the best soft stroke of a pot
## is always one of them, in the quick plan (what a phone shows when the polish is late) and the polished one.
## Two random 8-ball tables (seed 1217, the position benchmark's 36th and 19th):
##   table 35: replanned from each real leave with a person's errors (recheck 26 Dec §4), the soft 2 (pace 31, top +1)
##             ran out 91%, the follow 3 at pace 59 62% and the stun 3 at pace 33 65% (twice the hooked leaves): the
##             quick plan finds the soft 2; the polish prefers the 3, worse on pot rate, ease and zone, so the game
##             keeps the quick plan's stroke (coach_ai._polished);
##   table 18: only a hard stroke keeps the next ball (the polished plan finds the full screw at pace 21): no soft
##             stroke may be forced there;
##   table 30: the quick plan's lead is follow at pace 52; the same pot's soft stroke (screw at pace 40) holds up
##             better under a person's errors, and only the quick plan's finalist replays find it;
##   tables 24 and 27: the full screw that wins the pick knocked a ball needed next (the 8, the 3) by 9-10 cm, once
##             at the window's middle aim only: the kiss counts where the pot is chosen and where its aim is centred;
##   the polish pass reuses the quick pass's strokes (coach_ai hands them over): the same plan, fewer simulations.
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _tables(wanted: Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1217
	var R: float = Phys.R
	var out := {}
	for i in (wanted.max() + 1):
		var balls := []
		for id in [0, 1, 2, 3, 8, 9, 10, 11]:
			while true:
				var b := {"id": id, "x": rng.randf_range(10, 214), "y": rng.randf_range(10, 102), "active": true}
				if balls.all(func(o): return Vector2(o.x - b.x, o.y - b.y).length() > 3 * R):
					balls.append(b)
					break
		if i in wanted:
			out[i] = balls
	return out

func _m() -> Dictionary:
	return Rules.create_match("medium", "eight", "human").merged({"turn": "human", "breaking": false, "ballInHand": false, "placement": null,
		"groups": {"human": "solids", "cpu": "stripes"}, "solo": true}, true)

func _ready() -> void:
	Phys.set_table_profile("eight")
	# the error model: pace error grows with pace, the spin dot's does not (it stops at the panel's edge: no miscue)
	var soft_e: Vector3 = Coach.human_spread({"power": 30.0, "top": 0.0})
	var hard_e: Vector3 = Coach.human_spread({"power": 66.0, "top": -2.0})
	check(hard_e.x > soft_e.x and is_equal_approx(hard_e.y, soft_e.y), "human_spread: pace error grows with pace (%.3f -> %.3f), the spin dot's stays %.2f" % [soft_e.x, hard_e.x, soft_e.y])
	check(Coach.human_errors({"power": 40.0, "top": -1.0}).size() == 8 and Coach.human_errors({"power": 40.0, "top": -1.0, "side": .5}).size() == 10,
		"human_errors: 8 replays, 10 with side")
	check(Coach._effort({"power": 33.0, "top": 0.0}) <= Coach.SOFT_EFFORT and Coach._effort({"power": 64.0, "top": 2.0}) > Coach.SOFT_EFFORT,
		"_effort: a stun at 33 is soft, full follow at 64 is not")
	var tb := _tables([18, 24, 27, 30, 35])
	const CoachAI = preload("res://scenes/game/coach_ai.gd")
	for i in [35, 18]:
		var balls: Array = tb[i]
		var st := {"game": "eight", "cue": balls[0], "objects": balls.slice(1)}
		var by := {}
		for polish in [false, true]:
			var p: Dictionary = await Coach.new().plan(st, _m(), polish)
			by[polish] = p
			var what := "table %d, %s plan: pot %s pace %.0f top %+.1f side %+.1f (effort %.2f)" % [i, "polished" if polish else "quick", p.get("pot"), float(p.get("power", 0)), float(p.get("top", 0)), float(p.get("side", 0)), Coach._effort(p)]
			if i == 35 and not polish:
				check(p.get("kind") == "pot" and int(p.pot) == 2 and Coach._effort(p) <= Coach.SOFT_EFFORT, "soft where it holds up: " + what)
			elif i == 35:
				# what COACH shows: the polished plan, unless it is no better on any measure (coach_ai._polished)
				var shown: Dictionary = CoachAI._polished(by[false], p)
				check(shown.get("kind") == "pot" and int(shown.pot) == 2 and Coach._effort(shown) <= Coach.SOFT_EFFORT,
					"soft where it holds up, as shown: the quick plan's soft 2 kept over the polish's %s (rate %s/%s ease %.2f/%.2f zone %.2f/%.2f)" % [p.get("pot"),
					by[false].get("rate"), p.get("rate"), float(by[false].get("ease", 0)), float(p.get("ease", 0)), float(by[false].get("zone", 0)), float(p.get("zone", 0))])
			elif polish:
				check(p.get("kind") == "pot" and int(p.pot) == 3 and float(p.top) <= -1.5, "hard where only it pays: " + what)
				var shown18: Dictionary = CoachAI._polished(by[false], p)
				check(int(shown18.get("pot", -1)) == 3 and float(shown18.get("top", 0)) <= -1.5, "and it is what COACH shows (the polish is better there, it wins)")
			else:
				# the quick plan has fewer strokes (no screw at pace 21), but no soft stroke is forced on it either
				check(p.get("kind") == "pot" and int(p.pot) == 3 and Coach._effort(p) > Coach.SOFT_EFFORT, "no soft stroke forced where soft does not hold up: " + what)
	var b30: Array = tb[30]
	var q: Dictionary = await Coach.new().plan({"game": "eight", "cue": b30[0], "objects": b30.slice(1)}, _m(), false)
	check(q.get("kind") == "pot" and int(q.pot) == 3 and Coach._effort(q) <= Coach.SOFT_EFFORT,
		"table 30, quick plan replays its finalists: pot %s pace %.0f top %+.1f (effort %.2f)" % [q.get("pot"), float(q.get("power", 0)), float(q.get("top", 0)), Coach._effort(q)])
	for i in [24, 27]:
		var bk: Array = tb[i]
		var sk := {"game": "eight", "cue": bk[0], "objects": bk.slice(1)}
		var mk := _m()
		var pk: Dictionary = await Coach.new().plan(sk, mk, true)
		var hit := "no pot plan"
		if pk.get("kind") == "pot":
			var r: Dictionary = Phys.simulate(sk.merged({"angle": pk.aim, "power": pk.power, "top": pk.top, "side": pk.get("side", 0.0), "record": false}, true))
			var v: Dictionary = Rules.resolve_shot(mk, sk.objects, r)
			var rem: Array = r.end.filter(func(b): return int(b.id) != 0)
			var keep := 1.0 if v.get("winner") != null or v.get("turn") != "human" else Coach._kiss_keep(r.events, int(pk.pot), Rules.legal_targets(v, rem), "eight", float(pk.get("cluster", 0.0)), sk.objects, r.end)
			hit = "knocks a ball needed next" if keep < 1.0 else "no knock"
		check(hit == "no knock", "table %d, polished plan: pot %s pace %.0f top %+.2f side %+.2f: %s" % [i, pk.get("pot"), float(pk.get("power", 0)), float(pk.get("top", 0)), float(pk.get("side", 0)), hit])
	var quick_e := Coach.new()
	await quick_e.plan({"game": "eight", "cue": b30[0], "objects": b30.slice(1)}, _m(), false)
	var cold := Coach.new()
	var pc: Dictionary = await cold.plan({"game": "eight", "cue": b30[0], "objects": b30.slice(1)}, _m(), true)
	var warm := Coach.new()
	warm.warm_full = quick_e._full_cache
	var pw: Dictionary = await warm.plan({"game": "eight", "cue": b30[0], "objects": b30.slice(1)}, _m(), true)
	var same_plan: bool = pc.get("pot") == pw.get("pot") and is_equal_approx(float(pc.aim), float(pw.aim)) and is_equal_approx(float(pc.power), float(pw.power)) and is_equal_approx(float(pc.top), float(pw.top)) and is_equal_approx(float(pc.get("side", 0)), float(pw.get("side", 0)))
	check(same_plan and warm.sims < cold.sims, "polish with the quick pass's strokes: same plan %s, %d sims vs %d" % [same_plan, warm.sims, cold.sims])
	print("COACH_SOFT_HARD " + ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)
