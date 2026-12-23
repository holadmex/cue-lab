extends Node
## COACH keeps to the plan it shows (user 2026-12-15): the ball labelled "2" on the table becomes the next shot's
## "1" once the "1" goes in, unless another ball is clearly better. Plays COACH's own shots on broken racks.
## A breakout (round 30: a pot that frees a ball trapped for good) only wins when it beats the shown 2 at the pick, so
## it is counted apart, and at most 2 of them.
## godot --headless --path . res://tests/coach_plan_follow.tscn [nopref]
func _ready() -> void:
	var use_pref: bool = not OS.get_cmdline_user_args().has("nopref")
	Phys.set_table_profile("eight")
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var pairs := 0
	var kept := 0
	var breakouts := 0
	for i in 8:
		var rack: Dictionary = Rules.make_rack("eight", func(): return rng.randf())
		var apex = rack.objects[0]
		for o in rack.objects:
			if o.x < apex.x: apex = o
		var ang := rad_to_deg(atan2(apex.y - rack.cue.y, apex.x - rack.cue.x)) + rng.randf_range(-1.0, 1.0)
		var br: Dictionary = Phys.simulate({"game": "eight", "cue": rack.cue, "objects": rack.objects, "angle": ang, "power": 92.0, "top": 0.0, "side": 0.0, "record": false})
		var cue_b: Dictionary = br.end[0]
		if not cue_b.get("active", true):
			cue_b = {"x": Phys.W * .2, "y": Phys.H / 2, "id": 0, "active": true}
		var state := {"game": "eight", "cue": cue_b, "objects": br.end.slice(1).filter(func(o): return o.get("active", true)), "free_table": false}
		if not state.objects.any(func(o): return int(o.id) == 8):
			continue
		var m = Rules.create_match("hard", "eight", "human")
		m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
		m.groups = {"human": "solids", "cpu": "stripes"}
		var last: Array = []
		for k in 8:
			if use_pref and last.size() > 1 and not state.objects.any(func(o): return o.get("active", true) and int(o.id) == int(last[0])) and state.objects.any(func(o): return o.get("active", true) and int(o.id) == int(last[1])):
				state.prefer = int(last[1])
			else:
				state.erase("prefer")
			var co := Coach.new()
			var p: Dictionary = await co.plan(state, m)
			if p.get("kind") != "pot":
				break
			if last.size() > 1 and int(last[1]) != 8 and state.objects.any(func(o): return o.get("active", true) and int(o.id) == int(last[1])):
				if p.get("frees", false) and int(p.pot) != int(last[1]):
					breakouts += 1
					print("rack %d shot %d: shown 2 = %s, next 1 = %s, a breakout (frees a trapped ball)" % [i, k, last[1], p.pot])
				else:
					pairs += 1
					kept += 1 if int(p.pot) == int(last[1]) else 0
					print("rack %d shot %d: shown 2 = %s, next 1 = %s %s" % [i, k, last[1], p.pot, "KEPT" if int(p.pot) == int(last[1]) else "changed"])
				if int(p.pot) != int(last[1]) and OS.get_cmdline_user_args().has("debug"):
					print("   prefer=%s log=%s" % [state.get("prefer"), co.pick_log])
			var r: Dictionary = Phys.simulate(state.merged({"angle": p.aim, "power": p.power, "top": p.get("top", 0.0), "side": p.get("side", 0.0), "record": false}, true))
			var nx: Dictionary = Rules.resolve_shot(m, state.objects, r)
			if not r.end[0].get("active", true) or nx.get("foul") or nx.get("winner") != null or nx.turn != "human":
				break
			m = nx
			last = p.get("route", [])
			state.cue = r.end[0]
			state.objects = r.end.slice(1)
	var rate := float(kept) / maxf(1, pairs)
	# 80%: over five rack seeds (31-35) the kept share is 83-84% on average, 66-93% per seed, and one changed shot moves
	# this seed's figure by 3 points (round 56: the gold line moved into the full simulation's window took seed 31 from
	# 27 to 26 of 31 by a different path through rack 5, the five-seed total staying 84%)
	var ok: bool = pairs >= 8 and rate >= .80 and breakouts <= 2
	print("%s the shown 2 became the next 1 in %d of %d shots (%.0f%%), %d breakouts apart" % ["PASS" if ok else "FAIL", kept, pairs, rate * 100, breakouts])
	get_tree().quit(0 if ok else 1)
