extends Node
## Fix brief 24 Dec §4: snookered() (the free-ball decision) counts only balls NOT on as obstructions (WPBSA Rules,
## Section 2, Rule 17). Two reds side by side, each hiding one edge of the other, are no snooker; a colour in the way
## is. Checked on snookered() itself and through resolve_shot after a foul (white left on the table, and in hand in
## the D), with a nominated free ball and in the colours clearance. Other games' rules are untouched (rules_match).

var fails := 0
var R := 0.0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _colours(skip := []) -> Array:
	var out := []
	var spots := Rules.snooker_spots()
	for id in [16, 17, 18, 19, 20, 21]:
		if not skip.has(id):
			out.append({"id": id, "x": float(spots[id].x), "y": float(spots[id].y), "active": true})
	return out

func _ball(id: int, x: float, y: float) -> Dictionary:
	return {"id": id, "x": x, "y": y, "active": true}

## The opponent missed everything (a foul); the white stops at cue. The match state the human then plays from.
func _after_miss(objects: Array, cue: Dictionary, phase := "red", clearance := 16, scratch := false) -> Dictionary:
	var m: Dictionary = Rules.create_match("medium", "snooker", "cpu")
	m.breaking = false
	m.ballInHand = false
	m.turn = "cpu"
	m.phase = phase
	m.clearance = clearance
	var start := {"x": 300.0, "y": 20.0}
	var events: Array = [{"type": "cue", "t": 0.0, "ball": 0, "speed": 300.0}]
	if scratch:
		events.append({"type": "scratch", "t": 1.0, "ball": 0})
	var end := [{"id": 0, "x": cue.x, "y": cue.y, "active": not scratch}] + objects.duplicate(true)
	var res := {"events": events, "end": end, "startCue": start, "angle": 180.0}
	return Rules.resolve_shot(m, [{"id": 0, "x": start.x, "y": start.y, "active": true}] + objects.duplicate(true), res)

func _ready() -> void:
	Phys.set_table_profile("snooker")
	R = Phys.R
	var cue := {"x": 30.0, "y": 50.0}
	var two_reds := [_ball(1, 100.0, 50.0 + 1.1 * R), _ball(2, 100.0, 50.0 - 1.1 * R)]

	# --- snookered() itself
	check(not Rules.snookered(cue, two_reds + _colours(), [1, 2]), "the brief's fixture: two reds side by side, nothing else in the way: not snookered")
	check(not Rules.snookered(cue, [_ball(1, 100.0, 50.0 - 1.1 * R)] + _colours(), [1]), "one red in the open: not snookered")
	var blue_between := _colours([19]) + [_ball(19, 65.0, 50.0)]
	check(Rules.snookered(cue, two_reds + blue_between, [1, 2]), "the blue between the white and both reds: snookered")
	check(Rules.snookered(cue, [_ball(1, 100.0, 50.0)] + blue_between, [1]), "the blue between the white and one red: snookered")
	# a red in a line behind another red: the front one is in view, so no snooker
	check(not Rules.snookered(cue, [_ball(1, 100.0, 50.0 - 1.1 * R), _ball(2, 130.0, 50.0 - 1.1 * R)] + _colours(), [1, 2]), "two reds in a line: the front one is on view")

	# --- through the referee: the free ball offered (or not) after the opponent's foul
	var m := _after_miss(two_reds + _colours(), cue)
	check(m.get("foul") != null and m.turn == "human", "setup: the opponent's miss is a foul, the human plays (%s)" % m.get("foul"))
	check(not m.get("freeBallAvailable", false), "two reds side by side after a foul: no free ball (was offered before the fix)")
	m = _after_miss(two_reds + blue_between, cue)
	check(m.get("freeBallAvailable", false), "the blue hiding both reds after a foul: a free ball")
	# a nominated free ball that then hides every red from the white is a foul; two reds alone never are
	var mf: Dictionary = Rules.create_match("medium", "snooker", "human")
	mf.breaking = false
	mf.ballInHand = false
	mf.phase = "red"
	mf.freeBall = 19
	var start := {"x": 30.0, "y": 50.0}
	var objs := two_reds + _colours([19]) + [_ball(19, 45.0, 60.0)]
	var end := [{"id": 0, "x": 30.0, "y": 50.0, "active": true}] + two_reds + _colours([19]) + [_ball(19, 65.0, 50.0)]
	var res := {"events": [{"type": "cue", "t": 0.0, "ball": 0, "speed": 100.0}, {"type": "contact", "t": 0.1, "balls": [0, 19]}],
		"end": end, "startCue": start, "angle": 18.0}
	var out: Dictionary = Rules.resolve_shot(mf, [{"id": 0, "x": 30.0, "y": 50.0, "active": true}] + objs, res)
	check(out.get("foul") == "Snookered behind nominated free ball", "the nominated free ball left between the white and both reds: a foul (%s)" % out.get("foul"))
	end = [{"id": 0, "x": 30.0, "y": 50.0, "active": true}] + two_reds + _colours([19]) + [_ball(19, 45.0, 80.0)]
	res.end = end
	out = Rules.resolve_shot(mf, [{"id": 0, "x": 30.0, "y": 50.0, "active": true}] + objs, res)
	check(out.get("foul") == null, "the free ball left out of the way (the two reds only beside each other): no foul (%s)" % out.get("foul"))

	# --- ball in hand in the D: a free ball only when no spot in the D sees a ball on
	m = _after_miss(two_reds + _colours(), cue, "red", 16, true)
	check(m.get("ballInHand", false) and not m.get("freeBallAvailable", false), "white potted, reds in view from the D: in hand, no free ball")
	var wall := []
	var H := Phys.H
	var y := 30.0
	while y < H - 30.0:   # a line of balls not on across the table hides every red from the whole D
		wall.append(_ball(100 + wall.size(), 90.0, y))
		y += 2 * R + 0.2
	var far_reds := [_ball(1, 200.0, H / 2.0), _ball(2, 220.0, H / 2.0)]
	m = _after_miss(far_reds + wall, cue, "red", 16, true)
	check(m.get("freeBallAvailable", false), "white potted and a wall of balls not on hides every red from the D: a free ball (%s)" % m.get("freeBallAvailable"))

	# --- the colours clearance: only the colour on counts, the others obstruct
	var green := _ball(17, 100.0, 50.0)
	var clear_colours := _colours([16, 17, 18, 19, 20, 21])
	m = _after_miss([green] + clear_colours + [_ball(18, 160.0, 90.0), _ball(19, 170.0, 90.0), _ball(20, 180.0, 90.0), _ball(21, 300.0, 89.0)], cue, "clear", 17)
	check(m.get("foul") != null and not m.get("freeBallAvailable", false), "clearance on the green in the open: no free ball (%s)" % m.get("foul"))
	m = _after_miss([green, _ball(18, 65.0, 50.0), _ball(19, 170.0, 90.0), _ball(20, 180.0, 90.0), _ball(21, 300.0, 89.0)], cue, "clear", 17)
	check(m.get("freeBallAvailable", false), "clearance on the green, the brown in the way: a free ball")
	check(Rules.snookered(cue, [green, _ball(18, 65.0, 50.0)], [17]) and not Rules.snookered(cue, [green, _ball(18, 65.0, 50.0)], [17, 18]), "a ball counts as an obstruction only while it is not on")
	Phys.set_table_profile("eight")
	print("snooker_free_ball: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
