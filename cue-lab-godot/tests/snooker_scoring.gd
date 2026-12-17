extends Node
## Snooker scoring choices (handoff E, 2026-12-16):
## - COACH takes the black after a red when its pot and leave are about as good as a lower colour's, and takes the
##   lower colour when the black is clearly harder.
## - Professional never plans a miss on a pot that wins the frame or puts it out of reach (opponent needs snookers),
##   and pots a winning or tied re-spotted black.
var fails := 0
var LAYS := [[3.0, 4.0, 21], [0.0, 0.0, 21], [6.0, -3.0, 21], [40.0, 0.0, 16], [52.0, 0.0, 16]]

func _check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)
	else:
		print("ok   ", what)

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("snooker")
	var W: float = Phys.W
	var H: float = Phys.H
	# points still on the table (generous: a colour owed after a red counts as a black)
	var full := []
	for id in range(1, 22):
		full.append({"id": id, "x": 0.0, "y": 0.0, "active": true})
	_check(Planner.points_on_table(full) == 15 * 8 + 27 and Planner.points_on_table(full, true) == 7 + 15 * 8 + 27, "points on a full table, with and without a colour owed")
	_check(Planner.points_on_table([{"id": 21, "x": 0, "y": 0}, {"id": 3, "x": 0, "y": 0, "active": false}]) == 7, "points with only the black")
	# a colour potted in the colour phase goes back on its spot: the physics end state shows it gone (review R13-1)
	var cols := []
	for id in range(16, 22):
		cols.append({"id": id, "x": 0.0, "y": 0.0, "active": id != 21})
	_check(Planner.points_on_table(cols, false, [21]) == 27 and Planner.points_on_table(cols) == 20, "a re-spotted black still counts")
	_check(Planner.points_on_table(cols, true, [21]) == 34, "a colour owed after a free ball played as a red counts")
	# COACH's colour bonus: only for a free choice of colour after a red, never a free ball or the clearance; an
	# unrated stroke's cut stands in for its pot rate (review R13-2/3)
	var cv := Coach.new()
	cv.snooker = true
	cv.M = {"phase": "colour", "scores": {"human": 20, "cpu": 20}, "turn": "human"}
	var full_v: float = cv._colour_value({"pot": 21, "rate": 1.0})
	_check(full_v > .1 and cv._colour_value({"pot": 16, "rate": 1.0}) == 0.0, "black worth more than yellow after a red")
	_check(absf(cv._colour_value({"pot": 21, "cut": 35.0}) - full_v * .25) < 1e-6, "an unrated 35 deg black counts at its cut")
	cv.M = {"phase": "colour", "freeBall": 21, "scores": {"human": 20, "cpu": 20}, "turn": "human"}
	_check(cv._colour_value({"pot": 21, "rate": 1.0}) == 0.0, "no colour bonus on a free ball")
	cv.M = {"phase": "clearance", "clearance": 20, "scores": {"human": 20, "cpu": 20}, "turn": "human"}
	_check(cv._colour_value({"pot": 21, "rate": 1.0}) == 0.0, "no colour bonus in the clearance")
	# an easier pot leaving only a hair worse did not lose on its leave (review R13-F1)
	var sel := {"pot": 21, "pocket": 2, "cut": 25.0, "rate": .9, "ease": .82}
	_check(Coach._easier_lost([{"pot": 16, "pocket": 5, "cut": 0.0, "rate": 1.0, "ease": .80}], sel) == null, "a straight yellow leaving .80 against .82 is not 'lost on its leave'")
	_check(Coach._easier_lost([{"pot": 16, "pocket": 5, "cut": 0.0, "rate": 1.0, "ease": .70}], sel) != null, "a straight yellow leaving .70 against .82 is")
	# --- COACH after a red: black vs yellow
	var cue := Vector2(W * .62, H * .5)
	var at := func(id: int, pocket: Vector2, rot: float, dist: float) -> Dictionary:
		var p := cue + (pocket - cue).normalized().rotated(deg_to_rad(rot)) * dist
		return {"id": id, "x": p.x, "y": p.y, "active": true}
	var reds := [{"id": 1, "x": W * .45, "y": H * .3, "active": true}, {"id": 2, "x": W * .4, "y": H * .7, "active": true}, {"id": 3, "x": W * .3, "y": H * .5, "active": true}]
	# [black rotation, yellow rotation, expected ball]; at 6/-3 the yellow leaves a little better (0.87 vs 0.84);
	# at 40 and 52 the black is an 80 % pot against a sure yellow and leaves no better: the yellow
	for lay in LAYS:
		var objs: Array = reds + [at.call(21, Vector2(W, 0), lay[0], H * .3), at.call(16, Vector2(W, H), lay[1], H * .3)]
		for sc in [[20, 20], [10, 40]]:
			var mc := {"game": "snooker", "turn": "human", "breaker": "human", "phase": "colour", "clearance": 16, "scores": {"human": sc[0], "cpu": sc[1]},
				"ballInHand": false, "breaking": false, "groups": null, "difficulty": "pro", "fouls": {"human": 0, "cpu": 0}}
			var co := Coach.new()
			var cp: Dictionary = await co.plan({"game": "snooker", "cue": {"id": 0, "x": cue.x, "y": cue.y, "active": true}, "objects": objs}, mc, false)
			_check(cp.get("kind") == "pot" and int(cp.get("pot", -1)) == lay[2], "COACH after a red, black %.0f / yellow %.0f deg, score %s: ball %s (want %d) log %s" % [lay[0], lay[1], sc, cp.get("pot"), lay[2], co.pick_log])
	# --- Professional endgame
	var place := func(ball: Vector2, pocket: Vector2, cut_deg: float, dist: float) -> Dictionary:
		var to := (pocket - ball).normalized()
		var c := ball - to * 2 * Phys.R - to.rotated(deg_to_rad(cut_deg)) * dist
		return {"id": 0, "x": c.x, "y": c.y, "active": true}
	var black_p := Vector2(W * .80, H * .62)
	var pink_p := Vector2(W * .55, H * .45)
	var pink_black := [{"id": 20, "x": pink_p.x, "y": pink_p.y, "active": true}, {"id": 21, "x": W * .91, "y": H * .5, "active": true}]
	var cases := [
		["only black, 3 behind (pot wins)", [{"id": 21, "x": black_p.x, "y": black_p.y, "active": true}], place.call(black_p, Vector2(W, H), 8.0, 50.0), {"human": 63, "cpu": 60}, 21, false],
		["only black, 40 deg winner", [{"id": 21, "x": black_p.x, "y": black_p.y, "active": true}], place.call(black_p, Vector2(W, H), 40.0, 70.0), {"human": 63, "cpu": 60}, 21, false],
		["tied re-spotted black", [{"id": 21, "x": black_p.x, "y": black_p.y, "active": true}], place.call(black_p, Vector2(W, H), 8.0, 50.0), {"human": 60, "cpu": 60}, 21, true],
		["pink+black, 20 ahead (opponent needs snookers after the pink)", pink_black, place.call(pink_p, Vector2(0, H), 6.0, 45.0), {"human": 40, "cpu": 60}, 20, false],
		["pink+black, 8 ahead (pink puts it out of reach)", pink_black, place.call(pink_p, Vector2(0, H), 6.0, 45.0), {"human": 50, "cpu": 58}, 20, false],
	]
	for cs in cases:
		var potted_n := 0
		var planned := 0
		for sd in 16:
			var r := RandomNumberGenerator.new()
			r.seed = 1000 + sd
			var p := Planner.new(func(): return r.randf())
			var m := {"game": "snooker", "turn": "cpu", "breaker": "human", "phase": "clearance", "clearance": cs[4], "scores": cs[3], "ballInHand": false,
				"breaking": false, "groups": null, "difficulty": "pro", "fouls": {"human": 0, "cpu": 0}, "cpuMisses": 0, "proChances": 2}
			if cs[5]:
				m.reSpottedBlack = true
			var shot: Dictionary = await p.computer_shot({"game": "snooker", "cue": cs[2], "objects": cs[1]}, m)
			var res: Dictionary = Phys.simulate({"game": "snooker", "cue": cs[2], "objects": cs[1], "angle": shot.angle, "power": shot.power, "top": shot.get("top", 0.0), "side": shot.get("side", 0.0), "record": false})
			if res.events.any(func(e): return e.type == "pot" and int(e.ball) == int(cs[4])):
				potted_n += 1
			if shot.has("missBy") or shot.get("planMiss", false):
				planned += 1
		_check(potted_n == 16 and planned == 0, "Professional, %s: potted %d/16, planned misses %d" % [cs[0], potted_n, planned])
	# colour phase after the last red: the colour potted goes back on its spot, so all six colours (27) are still
	# there and only a lead over 27 is out of reach
	var spots: Dictionary = Rules.snooker_spots()
	var on_spots := []
	for id in range(16, 21):
		on_spots.append({"id": id, "x": spots[id].x, "y": spots[id].y, "active": true})
	var blk := {"id": 21, "x": black_p.x, "y": black_p.y, "active": true}
	var cue_b: Dictionary = place.call(black_p, Vector2(W, H), 0.0, 50.0)
	for lead in [[50, 30], [55, 30], [60, 30]]:
		var r2 := RandomNumberGenerator.new()
		r2.seed = 77
		var p2 := Planner.new(func(): return r2.randf())
		var m2 := {"game": "snooker", "turn": "cpu", "breaker": "human", "phase": "colour", "clearance": 16, "scores": {"human": lead[1], "cpu": lead[0]}, "ballInHand": false,
			"breaking": false, "groups": null, "difficulty": "pro", "fouls": {"human": 0, "cpu": 0}, "cpuMisses": 0, "proChances": 2}
		var sh: Dictionary = await p2.computer_shot({"game": "snooker", "cue": cue_b, "objects": on_spots + [blk]}, m2)
		var v: int = int(sh.get("ball", 0)) - 14
		var want: bool = lead[0] + v - lead[1] > 27
		_check(sh.get("pots", false) and int(sh.get("ball", 0)) >= 16 and bool(sh.get("secures", false)) == want, "colour phase at %d-%d, pots ball %s: secures %s (want %s)" % [lead[0], lead[1], sh.get("ball"), sh.get("secures"), want])
	print("SNOOKER_SCORING ", "OK" if fails == 0 else "FAILED %d" % fails)
	get_tree().quit(1 if fails else 0)
