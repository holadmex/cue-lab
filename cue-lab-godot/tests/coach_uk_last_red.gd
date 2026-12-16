extends Node
## The user's phone position (screenshot, 16 Dec 2026, UK 8-ball vs Marcus): player on reds with ONE red left,
## one off the top cushion left of the middle pocket, the black mid-table. COACH said "No easy pot and no fully
## safe shot. Best try: hit the red" (a soft safety). Potting the red down the rail and then the black wins.
## Positions read from the screenshot (origin 470,232 px, 6.41 px per table unit).
## godot --headless --path . res://tests/coach_uk_last_red.tscn
const POS := {3: [101.87, 6.55], 8: [169.42, 48.52], 12: [103.43, 102.65]}
const CUE := [144.62, 26.68]

static func state() -> Dictionary:
	var objs := []
	for id in POS: objs.append({"id": id, "x": POS[id][0], "y": POS[id][1], "active": true})
	return {"game": "uk", "cue": {"id": 0, "x": CUE[0], "y": CUE[1], "active": true}, "objects": objs, "free_table": false}

static func match_state() -> Dictionary:
	var m: Dictionary = Rules.create_match("hard", "uk", "human")
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	m.turn = "human"
	m.groups = {"human": "solids", "cpu": "stripes"}
	return m

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("uk")
	var fails := 0
	# 1. The quick plan (what the card shows first) pots the red, here and at every spot a screenshot reading could
	#    be off by (+-0.6 table units for each ball): 4 of these 16 used to give a safety leaving the opponent 40-72%.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var safeties := 0
	var spots := [state()]
	for t in 16:
		var sj := state()
		for o in [sj.cue] + sj.objects:
			o.x += rng.randf_range(-.6, .6)
			o.y = maxf(Phys.R + .05, o.y + rng.randf_range(-.6, .6))
		spots.append(sj)
	var first := {}
	for i in spots.size():
		var pj: Dictionary = await Coach.new().plan(spots[i], match_state(), false)
		if i == 0: first = pj
		if pj.get("kind") != "pot" or int(pj.get("pot", -1)) != 3:
			safeties += 1
			print("   spot %d: COACH %s %s (opp %s)" % [i, pj.get("kind"), pj.get("id"), pj.get("opp")])
	print(("PASS" if safeties == 0 else "FAIL") + " the last red is potted, not played safe, at all %d spots (%d safeties)" % [spots.size(), safeties])
	if safeties: fails += 1
	# 2. The suggested stroke really pots the red (no foul), the card's next ball is the black, and from where the
	#    white really stops COACH's next plan pots the black and wins: a verified continuation, not just a promise.
	if first.get("kind") == "pot":
		var st := state()
		var m := match_state()
		var r: Dictionary = Phys.simulate(st.merged({"angle": first.aim, "power": first.power, "top": first.get("top", 0.0), "side": first.get("side", 0.0), "record": false}, true))
		var nx: Dictionary = Rules.resolve_shot(m, st.objects, r)
		var red_in: bool = not nx.get("foul") and nx.turn == "human" and r.end.slice(1).any(func(o): return int(o.id) == 3 and not o.get("active", true))
		print(("PASS" if red_in else "FAIL") + " COACH's exact stroke pots the red and keeps the turn")
		if not red_in: fails += 1
		var route: Array = first.get("route", [])
		var says_black: bool = route.size() > 1 and int(route[1]) == 8
		print(("PASS" if says_black else "FAIL") + " the card's next ball is the black (route %s)" % [route])
		if not says_black: fails += 1
		if red_in:
			var st2 := {"game": "uk", "cue": r.end[0], "objects": r.end.slice(1), "free_table": false}
			var p2: Dictionary = await Coach.new().plan(st2, nx, false)
			var won := false
			if p2.get("kind") == "pot" and int(p2.get("pot", -1)) == 8:
				var r2: Dictionary = Phys.simulate(st2.merged({"angle": p2.aim, "power": p2.power, "top": p2.get("top", 0.0), "side": p2.get("side", 0.0), "record": false}, true))
				won = Rules.resolve_shot(nx, st2.objects, r2).get("winner") == "human"
			print(("PASS" if won else "FAIL") + " then COACH's black from where the white stopped wins the frame (%s %s)" % [p2.get("kind"), p2.get("pot")])
			if not won: fails += 1
	print("coach_uk_last_red failures=%d" % fails)
	get_tree().quit(1 if fails else 0)
