extends Node
## Handoff D (2026-12-16 10:50 phone screenshot): pink and black left, Dmex 56 - George 35. The pink was about 3 degrees
## from straight into the near bottom-left corner; COACH chose a 50-degree cut to the top left. A simpler pot that
## loses only on the few strokes first tried now gets its own grid of strokes, and a wide cut counts as harder.
## Positions are an approximate rebuild from the screenshot (screen pixels mapped through the pocket corners).
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _ready() -> void:
	App.OFFLINE = true
	var t0 := Time.get_ticks_msec()
	await _snooker()
	await _other_games()
	print("coach_pocket_choice %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	print("coach_pocket_choice failures=%d" % fails)
	get_tree().quit(1 if fails else 0)

## screen pixels of the screenshot -> table units
func _at(game: String, sx: float, sy: float) -> Dictionary:
	Phys.set_table_profile(game)
	return {"x": (sx - 375.0) / (1990.0 - 375.0) * Phys.W, "y": (sy - 190.0) / (995.0 - 190.0) * Phys.H}

func _snooker() -> void:
	var cue: Dictionary = _at("snooker", 1430, 597).merged({"id": 0, "active": true})
	var pink: Dictionary = _at("snooker", 1195, 675).merged({"id": 20, "active": true})
	var black: Dictionary = _at("snooker", 1845, 594).merged({"id": 21, "active": true})
	var m := {"game": "snooker", "turn": "human", "breaker": "human", "phase": "clearance", "clearance": 20, "scores": {"human": 56, "cpu": 35},
		"ballInHand": false, "breaking": false, "groups": null, "breakScore": 22, "fouls": {"human": 0, "cpu": 0}, "difficulty": "hard"}
	var out := []
	# the screenshot itself (careful pass and quick plan), then the rebuilds 3 units off that chose the cut before
	for v in [[0.0, 0.0, true], [0.0, 0.0, false], [-3.0, 0.0, false], [3.0, -3.0, false], [0.0, -3.0, false], [-3.0, -3.0, false]]:
		var pk: Dictionary = pink.merged({"x": pink.x + v[0], "y": pink.y + v[1]}, true)
		var c := Coach.new()
		var p: Dictionary = await c.plan({"game": "snooker", "cue": cue, "objects": [pk, black]}, m, v[2])
		out.append("pink %+.0f,%+.0f %s: pocket %s, cut %.0f" % [v[0], v[1], "careful" if v[2] else "quick", p.get("pocket"), float(p.get("cut", -1))])
		if p.get("kind") != "pot" or int(p.get("pocket", -1)) != 3:
			out[-1] += " (WRONG: the near corner is about straight)"
	check(not out.any(func(x): return "WRONG" in x), "the simpler pink into the near corner: %s" % [out])
	# 3 down: the 50-degree cut leaves the black far better than any stroke of the straight pot. Kept, and the card says why.
	var pk3: Dictionary = pink.merged({"y": pink.y + 3.0}, true)
	var c3 := Coach.new()
	var p3: Dictionary = await c3.plan({"game": "snooker", "cue": cue, "objects": [pk3, black]}, m, false)
	check(p3.get("kind") == "pot" and int(p3.get("pocket", -1)) == 0 and p3.get("nn_tip") == "Better position than the easier pot",
		"a harder cut only for clearly better position, and said: pocket %s, note '%s'" % [p3.get("pocket"), p3.get("nn_tip")])

## Pool tables (8-ball, 9-ball, UK): the object ball mid-table, a 10-degree cut into the near bottom-left corner and
## a wide cut into the top-left one; the simpler pot is chosen (or, if not, the card says the harder one is for position).
func _other_games() -> void:
	var out := []
	for game in ["eight", "nine", "uk"]:
		Phys.set_table_profile(game)
		var W: float = Phys.W
		var H: float = Phys.H
		var o := Vector2(W * .5, H * .6)
		var to3 := (Vector2(0, H) - o).normalized()
		var cue_p := o - to3.rotated(deg_to_rad(10)) * 60.0
		var cue := {"id": 0, "x": cue_p.x, "y": cue_p.y, "active": true}
		var obj := {"id": 1, "x": o.x, "y": o.y, "active": true}
		var nxt := {"id": 9 if game == "nine" else 8, "x": W * .85, "y": H * .3, "active": true}
		var m := Rules.create_match("hard", game, "human")
		m.breaking = false
		m.ballInHand = false
		m.placement = null   # not the break: the white may be anywhere
		if game != "nine":
			m.groups = {"human": "solids", "cpu": "stripes"}
		var cc := Coach.new()
		var p: Dictionary = await cc.plan({"game": game, "cue": cue, "objects": [obj, nxt]}, m, false)
		out.append("%s: %s pocket %s cut %.0f note '%s'" % [game, p.get("kind"), p.get("pocket"), float(p.get("cut", -1)), p.get("nn_tip", "")])
		if p.get("kind") != "pot" or (int(p.get("pocket", -1)) != 3 and p.get("nn_tip") != "Better position than the easier pot"):
			out[-1] += " (WRONG)"
	check(not out.any(func(x): return "WRONG" in x), "pool tables, near-straight pot or a said reason: %s" % [out])
