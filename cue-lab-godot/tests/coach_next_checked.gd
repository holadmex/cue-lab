extends Node
## The "next you play" ball COACH shows must come from the simulation, not a geometric guess (second review R2-1,
## 2026-12-16: once the follow-up budget ran out, 9 of 10 shown next balls were estimates).
## Quick play (not practice) on broken 8-ball racks, COACH's own strokes played out:
##  1. every shown "2" is marked simulation-checked;
##  2. most pot plans that do not win still show a checked "2" (an empty card is no answer either);
##  3. after the stroke, a fresh COACH plan from where the white really stops pots a ball (no false promise).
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
			if not plan.get("win", false):
				pots += 1
				if route.size() > 1:
					shown += 1
					if not plan.get("next_checked", false):
						unchecked += 1
						print("   rack %d shot %d: '2' = %s shown without a simulation check" % [i, k, route[1]])
			var r: Dictionary = Phys.simulate(state.merged({"angle": plan.aim, "power": plan.power, "top": plan.get("top", 0.0), "side": plan.get("side", 0.0), "record": false}, true))
			var nx: Dictionary = Rules.resolve_shot(m, state.objects, r)
			if nx.get("foul") or nx.get("winner") != null or nx.turn != "human":
				break
			state = {"game": "eight", "cue": r.end[0], "objects": r.end.slice(1).filter(func(o): return o.get("active", true)), "free_table": false}
			m = nx
			if route.size() > 1:
				var p2: Dictionary = await Coach.new().plan(state, m, false)
				if p2.get("kind") != "pot":
					broken += 1
					print("   rack %d shot %d: '2' = %s promised, then COACH found no pot (%s)" % [i, k, route[1], p2.get("kind")])
	var share := 100.0 * shown / maxf(1, pots)
	var fails := 0
	print(("PASS" if unchecked == 0 else "FAIL") + " every shown next ball was checked by simulation (%d of %d unchecked)" % [unchecked, shown])
	if unchecked: fails += 1
	print(("PASS" if pots >= 10 and share >= 60.0 else "FAIL") + " pot plans show a checked next ball: %d of %d (%.0f%%, need 60%%)" % [shown, pots, share])
	if pots < 10 or share < 60.0: fails += 1
	print(("PASS" if broken == 0 else "FAIL") + " no shown next ball turned out to have no pot (%d)" % broken)
	if broken: fails += 1
	print("coach_next_checked failures=%d" % fails)
	get_tree().quit(1 if fails else 0)
