extends Node
## Fix brief 24 Dec §8 / review 25 Dec §3 (handoffs evidence review25/choice25, route25): with few balls left COACH
## compares its first choices through to the 8 before committing. The phone reconstruction's 3, 8, 10 and 11 with
## the 2 and the white varied: from white (155, 91) and 2 (122, 68) COACH chose 2 then 3 and ended on a safety,
## while 3 first cleared 3 -> 2 -> 8. Each layout is played as the app does (COACH's plan, exact stroke, the shown
## route's next ball preferred); the trap layout must clear and no layout that cleared may stop clearing.
## No ball is forced: the 3 is never named to COACH.
var fails := 0
const LAYOUTS := [[155, 91, 122, 68], [154, 94, 131, 78], [171, 95, 113, 66], [160, 78, 128, 64], [162, 105, 122, 83], [140, 86, 103, 55],
	[137, 99, 119, 101], [157, 88, 146, 60], [136, 86, 98, 54], [159, 105, 127, 104], [160, 106, 186, 102], [157, 104, 134, 106]]
## layouts that cleared before the change (review 25 Dec choice25.log); [160, 106, 186, 102] was a safety at once
const CLEARED_BEFORE := [1, 2, 3, 4, 5, 6, 7, 8, 9, 11]

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func ball(id: int, x: float, y: float) -> Dictionary:
	return {"id": id, "active": true, "x": 112.0 + (x - 1182.0) / 7.2, "y": 56.0 + (y - 593.5) / 7.2}

var first_prof := {}

class Tight extends Coach:
	var cap := 55
	func recheck_sims() -> int:
		return cap

func _setup(pos: Array) -> Array:
	var m: Dictionary = Rules.create_match("hard", "eight", "human")
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	m.turn = "human"
	m.groups = {"human": "solids", "cpu": "stripes"}
	var state := {"game": "eight", "cue": {"id": 0, "active": true, "x": float(pos[0]), "y": float(pos[1])},
		"objects": [ball(3, 1571, 965), ball(8, 1430, 936), ball(10, 1656, 373), ball(11, 1952, 357), {"id": 2, "x": float(pos[2]), "y": float(pos[3]), "active": true}], "free_table": false}
	return [state, m]

func _play(pos: Array) -> Array:
	var m: Dictionary = Rules.create_match("hard", "eight", "human")
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	m.turn = "human"
	m.groups = {"human": "solids", "cpu": "stripes"}
	var state := {"game": "eight", "cue": {"id": 0, "active": true, "x": float(pos[0]), "y": float(pos[1])},
		"objects": [ball(3, 1571, 965), ball(8, 1430, 936), ball(10, 1656, 373), ball(11, 1952, 357), {"id": 2, "x": float(pos[2]), "y": float(pos[3]), "active": true}], "free_table": false}
	var seq := []
	var last := []
	for k in 4:
		if last.size() >= 2:
			state.prefer = last[1]
		var c = Coach.new()
		var pl: Dictionary = await c.plan(state, m)
		if k == 0:
			first_prof = c.prof
		if pl.get("kind") != "pot":
			return ["stopped", seq + [pl.get("kind")]]
		var r: Dictionary = Phys.simulate(state.merged({"angle": pl.aim, "power": pl.power, "top": pl.get("top", 0.0), "side": pl.get("side", 0.0), "record": false}, true))
		var n: Dictionary = Rules.resolve_shot(m, state.objects, r)
		seq.append(int(pl.pot))
		if n.get("winner") != null:
			return ["win" if n.winner == "human" else "loss", seq]
		if n.get("foul") or n.turn != "human":
			return ["lost turn", seq]
		state.cue = r.end[0]
		state.objects = r.end.slice(1)
		last = pl.get("route", [])
		m = n
	return ["stopped", seq]

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("eight")
	var wins := 0
	for i in LAYOUTS.size():
		var res: Array = await _play(LAYOUTS[i])
		print("LAYOUT %s: %s %s" % [LAYOUTS[i], res[0], res[1]])
		if res[0] == "win":
			wins += 1
		if i == 0:
			check(res[0] == "win", "the trap layout (white 155,91, 2 at 122,68) clears to the 8 (%s %s)" % res)
			# the small-ending pass is what found it: the 2 left no checked next shot, and the sweep's bank on the 3 was
			# compared (the line checks give the 3 no stroke: a 69 degree cut)
			check(3 in first_prof.get("endgame_options", []), "the trap's first plan compared the 3 in the small-ending pass (%s)" % [first_prof.get("endgame_options")])
			# the quick plan the player waits for runs no sweep for it (review R64-1)
			var su: Array = _setup(LAYOUTS[0])
			var q = Coach.new()
			await q.plan(su[0], su[1], false)
			check(not (3 in q.prof.get("endgame_options", [])), "the quick plan runs no extra sweep (%s, %d sims)" % [q.prof.get("endgame_options"), q.sims])
			# the leave diagnostic other benches hold to leave_budget is the first run's (review R64-3)
			check(first_prof.has("leave_pick") and int(first_prof.leave_pick) <= Coach.new().leave_budget, "leave_pick stays the first run's (%s, budget %d)" % [first_prof.get("leave_pick"), Coach.new().leave_budget])
			# re-checks run out: an option played unchecked keeps an estimated ease and must not count as checked on the
			# second run, or the 2 that leaves no next shot is kept over the 3 (review R64-2)
			for cap in [55, 60]:
				for pref in [-1, 2]:
					# with the 2 promised last shot too: an unchecked 2 keeps no promise bonus (review F64-2)
					var su2: Array = _setup(LAYOUTS[0])
					if pref >= 0:
						su2[0].prefer = pref
					var t = Tight.new()
					t.cap = cap
					var tp: Dictionary = await t.plan(su2[0], su2[1])
					check(int(tp.get("pot", -1)) == 3, "re-checks capped at %d, prefer %d: the 3 is still played (%s, %s)" % [cap, pref, tp.get("pot"), t.prof.get("endgame_options")])
		elif i in CLEARED_BEFORE:
			check(res[0] == "win", "layout %s still clears (%s %s)" % [LAYOUTS[i], res[0], res[1]])
	print("coach_endgame_choice: %d of %d cleared" % [wins, LAYOUTS.size()])
	print("coach_endgame_choice: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
