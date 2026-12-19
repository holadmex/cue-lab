extends Node
## Phone 2026-12-19 (F13): 9-ball Practice just after the break. The 9 sat between the 1 and the top-right corner
## along the right cushion, so the 1 knocks the 9 in and wins the frame; COACH said "No easy pot. Play safe". The real
## shots found it, but the sweep kept only pots of the ball on (the 1). In 9-ball any ball potted off a legal first hit
## counts, the 9 too. Positions read off the phone screenshot (evidence phone-2026-12-19-full/F13_nine_combo.png),
## with the 9 moved by up to 0.6 either way.
var fails := 0

func ok(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		fails += 1

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("nine")
	var lay := {1: [219.9, 24.9], 9: [219.9, 13.2], 4: [209.8, 12.0], 2: [190.7, 36.9], 5: [153.4, 47.0], 3: [146.8, 56.2], 7: [88.3, 55.5], 6: [22.8, 102.5], 8: [180.6, 103.2]}
	var cue := {"id": 0, "x": 192.7, "y": 95.3, "active": true}
	for d in [[0.0, 0.0], [-0.6, 0.0], [0.0, 0.6], [-0.6, -0.6]]:
		var objs := []
		for id in lay:
			objs.append({"id": id, "x": lay[id][0] + (d[0] if id == 9 else 0.0), "y": lay[id][1] + (d[1] if id == 9 else 0.0), "active": true})
		var m: Dictionary = Rules.create_match("hard", "nine", "human")
		m.breaking = false
		m.ballInHand = false
		m.placement = null
		m.turn = "human"
		var st := {"game": "nine", "cue": cue.duplicate(), "objects": objs, "free_table": false}
		var p: Dictionary = await Coach.new().plan(st, m, true)
		var label := "9 moved %s" % str(d)
		ok(p.get("kind") == "pot" and int(p.get("pot", -1)) == 9 and int(p.get("id", -1)) == 1, "%s: COACH plays the 1 into the 9 to win (kind=%s id=%s pot=%s pocket=%s rate=%s)" % [label, p.get("kind"), p.get("id"), p.get("pot"), p.get("pocket"), p.get("rate")])
		if p.has("aim"):
			var r: Dictionary = Phys.simulate(st.merged({"angle": p.aim, "power": p.power, "top": p.get("top", 0.0), "side": p.get("side", 0.0), "record": false}, true))
			var out: Dictionary = Rules.resolve_shot(m, objs, r)
			ok(out.get("winner") == "human" and not out.get("foul"), "%s: its stroke wins the frame (winner %s, foul %s)" % [label, out.get("winner"), out.get("foul")])
	# 8-ball keeps its rule: a ball of the other group potted off your own is no pot for you
	Phys.set_table_profile("eight")
	var m8: Dictionary = Rules.create_match("hard", "eight", "human")
	m8.breaking = false
	m8.ballInHand = false
	m8.placement = null
	m8.turn = "human"
	m8.groups = {"human": "solids", "cpu": "stripes"}
	var objs8 := [{"id": 1, "x": 219.9, "y": 24.9, "active": true}, {"id": 9, "x": 219.9, "y": 13.2, "active": true}, {"id": 3, "x": 60.0, "y": 80.0, "active": true}, {"id": 8, "x": 112.0, "y": 60.0, "active": true}]
	var p8: Dictionary = await Coach.new().plan({"game": "eight", "cue": cue.duplicate(), "objects": objs8, "free_table": false}, m8, true)
	ok(int(p8.get("pot", -1)) != 9, "8-ball: no plan to pot the opponent's 9 off your 1 (kind=%s pot=%s)" % [p8.get("kind"), p8.get("pot")])
	print("coach_nine_combo failures ", fails)
	get_tree().quit(1 if fails else 0)
