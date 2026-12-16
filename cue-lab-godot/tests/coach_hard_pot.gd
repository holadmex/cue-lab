extends Node
## The user's table (phone, 16 Dec 2026, 8-ball practice): all stripes down, on the 8, only thin cuts to the corners.
## Coach said "No easy pot and no fully safe shot. Best try: hit the black 8" — a safety that still left the opponent
## ~84%. With no real safety, Coach must go for its best pot (even a hard one) and say so in plain words.
## godot --headless --path . res://tests/coach_hard_pot.tscn
func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("eight")
	var pos := {8: [198.3, 61.3], 1: [218.4, 16.1], 6: [208.9, 24.2], 7: [68.2, 89.5], 5: [197.3, 104.5]}
	var objs := []
	for id in pos: objs.append({"id": id, "x": pos[id][0], "y": pos[id][1], "active": true})
	var state := {"game": "eight", "cue": {"id": 0, "x": 87.1, "y": 62.1, "active": true}, "objects": objs, "free_table": false}
	var m: Dictionary = Rules.create_match("hard", "eight", "human")
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	m.turn = "human"
	m.groups = {"human": "stripes", "cpu": "solids"}
	var fails := 0
	var plan: Dictionary = await Coach.new().plan(state, m)
	var ok: bool = plan.get("kind") == "pot" and int(plan.get("pot", -1)) == 8 and plan.get("hard", false)
	print(("PASS" if ok else "FAIL") + " on the 8 with no real safety: Coach goes for the pot (kind=%s pot=%s pocket=%s rate=%s hard=%s)" % [plan.get("kind"), plan.get("pot"), plan.get("pocket"), plan.get("rate"), plan.get("hard")])
	if not ok: fails += 1
	if ok:
		var r: Dictionary = Phys.simulate(state.merged({"angle": plan.aim, "power": plan.power, "top": plan.get("top", 0.0), "side": plan.get("side", 0.0), "record": false}, true))
		var won: bool = Rules.resolve_shot(m, state.objects, r).get("winner") == "human"
		print(("PASS" if won else "FAIL") + " the exact shot Coach suggests pots the 8 and wins")
		if not won: fails += 1
	print("coach_hard_pot failures=%d" % fails)
	get_tree().quit(1 if fails else 0)
