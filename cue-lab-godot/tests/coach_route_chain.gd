extends Node
## COACH's "next ball" comes true (owner 2026-12-23 on ChatGPT's QA review: "check the next pot, not just a kept turn";
## owner 2026-12-23: "coach should be able to also have a plan ahead ... at the end of coach 3x uses, it recommended
## a new guide different from the previous one"). On each game, COACH's own shots are played in a chain from broken
## racks and mid-frame snooker tables, each exactly as the card says:
##  A. the ball COACH names goes into the pocket it names (first contact, planned and actual pot are logged apart:
##     a combination's first contact is another ball);
##  B. the white stops where COACH's finish ring showed;
##  C. when COACH says the next ball is checked, the stroke it checked pots that ball from where the white really stopped;
##  D. the next card names the promised ball (the game passes the shown "2" on, as coach_ai does), on most shots,
##     and changes it only for a reason: the promised ball cannot be made now, or it would leave no next shot (a
##     near-tie never flips the plan: the route chain found 0.78 against 0.80 and 1.03 against 1.04 flips);
##  E. and that promised ball then really goes in, on most shots.
## Prints COACH_ROUTE_CHAIN OK.
const RACKS := 2
const SHOTS := 4
var fails := 0

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func _play(state: Dictionary, s: Dictionary) -> Dictionary:
	return Phys.simulate(state.merged({"angle": float(s.get("aim", s.get("angle", 0.0))), "power": float(s.power), "top": float(s.get("top", 0.0)), "side": float(s.get("side", 0.0)), "record": false}, true))

func _pots(r: Dictionary) -> Array:
	return r.events.filter(func(e): return e.type == "pot" and int(e.ball) != 0).map(func(e): return [int(e.ball), int(e.pocket)])

func _first(r: Dictionary) -> int:
	for e in r.events:
		if e.type == "contact" and 0 in e.balls:
			return int(e.balls[1] if int(e.balls[0]) == 0 else e.balls[0])
	return -1

## A broken pool rack (the break played from the head string) or a mid-frame snooker table, and its match.
func _table(game: String, rng: RandomNumberGenerator) -> Array:
	Phys.set_table_profile(game)
	var m = Rules.create_match("hard", game, "human")
	m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
	if game == "snooker":
		var rack: Dictionary = Rules.make_rack("snooker")
		var R: float = Phys.R
		var objs: Array = []
		var nred := rng.randi_range(4, 8)
		for o in rack.objects:
			var id := int(o.id)
			if id <= 15 and id > nred:
				continue
			var b: Dictionary = o.duplicate()
			if id <= 15:
				for t in 200:
					var p := Vector2(rng.randf_range(4 * R, Phys.W - 4 * R), rng.randf_range(4 * R, Phys.H - 4 * R))
					if objs.all(func(q): return p.distance_to(Vector2(q.x, q.y)) > 3.0 * R):
						b.x = p.x; b.y = p.y; break
			objs.append(b)
		var cp := Vector2()
		for t in 200:
			cp = Vector2(rng.randf_range(4 * R, Phys.W - 4 * R), rng.randf_range(4 * R, Phys.H - 4 * R))
			if objs.all(func(q): return cp.distance_to(Vector2(q.x, q.y)) > 3.0 * R):
				break
		m.phase = "red"
		return [{"game": game, "cue": {"id": 0, "x": cp.x, "y": cp.y, "active": true}, "objects": objs, "free_table": false}, m]
	var rack: Dictionary = Rules.make_rack(game, func(): return rng.randf())
	var apex = rack.objects[0]
	for o in rack.objects:
		if o.x < apex.x: apex = o
	var ang := rad_to_deg(atan2(apex.y - rack.cue.y, apex.x - rack.cue.x)) + rng.randf_range(-1.0, 1.0)
	var br: Dictionary = Phys.simulate({"game": game, "cue": rack.cue, "objects": rack.objects, "angle": ang, "power": 92.0, "top": 0.0, "side": 0.0, "record": false})
	var cue_b: Dictionary = br.end[0]
	if not cue_b.get("active", true):
		cue_b = {"x": Phys.W * .2, "y": Phys.H / 2, "id": 0, "active": true}
	if game == "eight" or game == "uk":
		m.groups = {"human": "solids", "cpu": "stripes"}
	return [{"game": game, "cue": cue_b, "objects": br.end.slice(1).filter(func(o): return o.get("active", true)), "free_table": false}, m]

func _ready() -> void:
	App.OFFLINE = true
	var t: Dictionary = {"shots": 0, "pot_ok": 0, "finish": 0, "finish_ok": 0, "checked": 0, "checked_ok": 0, "promised": 0, "named": 0, "potted": 0, "why": {}}
	var bad := []
	for game in ["eight", "uk", "nine", "snooker"]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1223
		var racks := 0
		var tries := 0
		while racks < RACKS and tries < 12:
			tries += 1
			var tm := _table(game, rng)
			var state: Dictionary = tm[0]
			var m: Dictionary = tm[1]
			var promise = null   # the ball the last card said comes next
			var route: Array = []
			var shots := 0
			for k in SHOTS:
				# the game passes the shown "2" on once the "1" is down (coach_ai: S.prefer)
				if route.size() > 1 and state.objects.any(func(o): return o.get("active", true) != false and int(o.id) == int(route[1])):
					state.prefer = int(route[1])
				else:
					state.erase("prefer")
				var co := Coach.new()
				var p: Dictionary = await co.plan(state, m)
				if p.get("kind") != "pot":
					break
				var still: bool = promise != null and state.objects.any(func(o): return o.get("active", true) != false and int(o.id) == int(promise)) and int(promise) in Rules.legal_targets(m, state.objects, "human")
				if still:
					t.promised += 1
					t.named += 1 if int(p.pot) == int(promise) else 0
					if int(p.pot) != int(promise):
						t.why[str(p.get("prefer_why"))] = t.why.get(str(p.get("prefer_why")), 0) + 1
					if int(p.pot) != int(promise) and OS.has_environment("CHAIN_DEBUG"):
						print("   CHANGED prefer=%s route=%s promise=%s pot=%s rate=%s log=%s" % [state.get("prefer"), route, promise, p.pot, p.get("rate"), co.pick_log])
				var r := _play(state, p)
				var pots := _pots(r)
				var first := _first(r)
				var potted_it: bool = pots.any(func(x): return x[0] == int(p.pot) and (p.get("pocket") == null or x[1] == int(p.pocket)))
				t.shots += 1
				shots += 1
				t.pot_ok += 1 if potted_it else 0
				if still and int(p.pot) == int(promise):
					t.potted += 1 if potted_it else 0
				print("%s rack %d shot %d: first contact %s, planned %s into %s, actual %s, promised %s" % [game, racks, k, first, p.pot, p.get("pocket"), pots, promise])
				if not potted_it:
					bad.append("%s r%d s%d pot" % [game, racks, k])
				if p.get("finish") is Dictionary and r.end[0].get("active", true) != false:
					t.finish += 1
					var d := Vector2(float(r.end[0].x) - float(p.finish.x), float(r.end[0].y) - float(p.finish.y)).length()
					if d <= 0.5:
						t.finish_ok += 1
					else:
						bad.append("%s r%d s%d finish %.2f cm off" % [game, racks, k, d])
				var nx: Dictionary = Rules.resolve_shot(m, state.objects, r)
				if not r.end[0].get("active", true) or nx.get("foul") or nx.get("winner") != null or nx.turn != "human":
					break
				var after := {"game": game, "cue": r.end[0], "objects": r.end.slice(1).filter(func(o): return o.get("active", true) != false), "free_table": false}
				if game == "snooker" and nx.get("respot", []).size() > 0:
					var all_objs: Array = r.end.slice(1)
					Rules.respot_colours(all_objs, nx.respot, r.end[0])
					after.objects = all_objs.filter(func(o): return o.get("active", true) != false)
				# C. the checked next stroke, from where the white really stopped
				if p.get("next_checked", false) and p.get("next") is Dictionary and p.get("next_stroke") is Dictionary:
					t.checked += 1
					var r2 := _play(after, p.next_stroke)
					if _pots(r2).any(func(x): return x[0] == int(p.next.id)):
						t.checked_ok += 1
					else:
						bad.append("%s r%d s%d checked next %s does not pot" % [game, racks, k, p.next.id])
				promise = int(p.next.id) if p.get("next") is Dictionary else null
				route = p.get("route", [])
				m = nx
				state = after
			if shots >= 2:
				racks += 1
	print("route chain: %s; %s" % [t, bad])
	ok(t.shots >= 20, "COACH's chains played %d coached shots on 8-ball, UK, 9-ball and snooker" % t.shots)
	ok(t.pot_ok == t.shots, "A. the ball COACH names goes into the pocket it names (%d of %d)" % [t.pot_ok, t.shots])
	ok(t.finish_ok == t.finish, "B. the white stops where the finish ring showed, within 0.5 cm (%d of %d)" % [t.finish_ok, t.finish])
	ok(t.checked >= 5 and t.checked_ok == t.checked, "C. a checked next ball is potted by its checked stroke from the real leave (%d of %d)" % [t.checked_ok, t.checked])
	ok(t.promised >= 8 and float(t.named) / maxf(1, t.promised) >= .75, "D. the next card names the promised ball (%d of %d)" % [t.named, t.promised])
	ok(t.why.keys().all(func(k): return k in ["unmakeable", "stuck"]), "D. a promised ball is dropped only when it cannot be made or would leave no next shot %s" % [t.why])
	ok(t.named > 0 and float(t.potted) / maxf(1, t.named) >= .8, "E. the promised ball then goes in (%d of %d)" % [t.potted, t.named])
	print("COACH_ROUTE_CHAIN OK" if fails == 0 else "COACH_ROUTE_CHAIN FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
