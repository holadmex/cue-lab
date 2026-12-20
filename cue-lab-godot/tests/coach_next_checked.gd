extends Node
## The "next you play" ball COACH shows must come from the simulation, not a geometric guess (second review R2-1,
## 2026-12-16: once the follow-up budget ran out, 9 of 10 shown next balls were estimates).
## Quick play (not practice) on broken 8-ball racks, COACH's own strokes played out:
##  1. every shown "2" is marked simulation-checked;
##  2. most pot plans that do not win still show a checked "2" (an empty card is no answer either);
##  3. after COACH's stroke (which must stay legal and keep the turn), the stroke that proved the "2", played from
##     where the white really stops, pots that very ball legally (review R3: not just "some pot exists").
## godot --headless --path . res://tests/coach_next_checked.tscn
func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("eight")
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var pots := 0
	var shown := 0
	var unchecked := 0
	var broken := 0
	var bad_first := 0
	for i in 6:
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
		for k in 4:
			var plan: Dictionary = await Coach.new().plan(state, m, false)
			if plan.get("kind") != "pot":
				break
			var route: Array = plan.get("route", [])
			# the "2" shown as a checked shot: bright on the table (route_checked >= 2). Since every mode numbers the whole
			# order (user 2026-12-17), a 2 past the checked part is drawn dim as an estimate and promises nothing.
			var bright2: bool = route.size() > 1 and int(plan.get("route_checked", 1)) >= 2
			if not plan.get("win", false):
				pots += 1
				if bright2:
					shown += 1
					var nx_id = plan.get("next", {}).get("id") if plan.get("next") is Dictionary else null
					if not plan.get("next_checked", false) or nx_id == null or int(nx_id) != int(route[1]):
						unchecked += 1
						print("   rack %d shot %d: '2' = %s shown bright without its simulation check" % [i, k, route[1]])
			var r: Dictionary = Phys.simulate(state.merged({"angle": plan.aim, "power": plan.power, "top": plan.get("top", 0.0), "side": plan.get("side", 0.0), "record": false}, true))
			var nx: Dictionary = Rules.resolve_shot(m, state.objects, r)
			if nx.get("winner") == "human":
				break
			# review R3: COACH's own stroke is played by the same physics: it must stay legal and keep the turn
			if nx.get("foul") or nx.get("winner") != null or nx.turn != "human":
				bad_first += 1
				print("   rack %d shot %d: COACH's stroke did not keep the turn (foul=%s)" % [i, k, nx.get("foul")])
				break
			var after := {"game": "eight", "cue": r.end[0], "objects": r.end.slice(1).filter(func(o): return o.get("active", true)), "free_table": false}
			if bright2:
				# the promise itself: the stroke that proved the shown "2", played from where the white really stopped,
				# must pot THAT ball legally and keep the turn (or win)
				var ns = plan.get("next_stroke")
				var kept_promise := false
				if ns != null:
					var r2: Dictionary = Phys.simulate(after.merged({"angle": ns.angle, "power": ns.power, "top": ns.get("top", 0.0), "side": ns.get("side", 0.0), "record": false}, true))
					var v2: Dictionary = Rules.resolve_shot(nx, after.objects, r2)
					var potted: bool = r2.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == int(route[1]))
					kept_promise = potted and not v2.get("foul") and (v2.get("winner") == "human" or (v2.get("winner") == null and v2.turn == "human"))
				if not kept_promise:
					broken += 1
					print("   rack %d shot %d: the shown '2' (%s) was not potted by its proving stroke (%s)" % [i, k, route[1], ns])
			state = after
			m = nx
	var share := 100.0 * shown / maxf(1, pots)
	var fails := 0
	print(("PASS" if unchecked == 0 else "FAIL") + " every shown next ball was checked by simulation (%d of %d unchecked)" % [unchecked, shown])
	if unchecked: fails += 1
	print(("PASS" if pots >= 10 and share >= 60.0 else "FAIL") + " pot plans show a checked next ball: %d of %d (%.0f%%, need 60%%)" % [shown, pots, share])
	if pots < 10 or share < 60.0: fails += 1
	print(("PASS" if broken == 0 else "FAIL") + " every shown next ball is potted by the stroke that proved it, from the real leave (%d broken of %d)" % [broken, shown])
	if broken: fails += 1
	print(("PASS" if bad_first == 0 else "FAIL") + " every COACH stroke stayed legal and kept the turn (%d did not)" % bad_first)
	if bad_first: fails += 1
	print("coach_next_checked failures=%d" % fails)
	get_tree().quit(1 if fails else 0)
