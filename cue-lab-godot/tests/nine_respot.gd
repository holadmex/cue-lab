extends Node
## Review 25 Dec §2: a legal 9-ball push-out potted the 9 and the game put it back 4.79 cm from the white (balls need
## 6.2 cm between centres): the free-place check left the white out. The exact shot from the review is replayed
## through the live game's placement (game.gd _respot_into), then occupied spots, a scratch, a foul and the 8-ball
## break 8; the harness path (Rules.respot_after) gives the very same places.

var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _sep(a: Dictionary, b: Dictionary) -> float:
	return Vector2(a.x - b.x, a.y - b.y).length()

func _no_overlap(cue: Dictionary, objects: Array) -> bool:
	var live := objects.filter(func(b): return b.get("active", true) != false)
	if cue.get("active", true) != false:
		live.append(cue)
	for i in live.size():
		for j in range(i + 1, live.size()):
			if _sep(live[i], live[j]) < 2 * Phys.R - 1e-3:
				return false
	return true

func _ready() -> void:
	App.OFFLINE = true
	preload("res://scenes/game/game.gd").no_intro = true
	App.launch = {"game": "nine", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	g.match_state.breaking = false
	g.match_state.placement = null
	g.match_state.pushOutAvailable = true
	g.match_state.pushOut = true
	g.match_state.turn = "human"
	g.match_state.ballInHand = false
	# the review's exact shot (evidence/review25/realnine25.log)
	var st := {"game": "nine", "cue": {"id": 0, "x": 125.52717590332, "y": 35.0680999755859, "active": true},
		"objects": [{"id": 1, "x": 100.0, "y": 30.0, "active": true}, {"id": 9, "x": 157.205764770508, "y": 59.8169937133789, "active": true}]}
	var shot := {"angle": 37.9987329189904, "power": 30, "top": -0.25, "side": 0.0, "record": false}
	var r: Dictionary = Phys.simulate(st.merged(shot, true))
	var nx: Dictionary = Rules.resolve_shot(g.match_state, st.objects, r)
	check(nx.get("foul") == null and nx.get("respot", []) == [9], "the push-out pots the 9: no foul, the 9 is respotted (%s, %s)" % [nx.get("foul"), nx.get("respot")])
	var white_before: Dictionary = r.end[0].duplicate()
	var end_copy: Array = r.end.duplicate(true)   # the game changes its balls in place
	g.objects = r.end.slice(1)
	g.cue = r.end[0]
	g._respot_into(nx)
	var nine: Dictionary = g.objects.filter(func(b): return int(b.id) == 9)[0]
	check(_sep(g.cue, nine) >= 2 * Phys.R, "the 9 comes back clear of the white (%.2f cm apart, %.2f needed; was 4.79)" % [_sep(g.cue, nine), 2 * Phys.R])
	check(is_equal_approx(g.cue.x, white_before.x) and is_equal_approx(g.cue.y, white_before.y), "the white stays where it stopped")
	# a second phone replays the same shot from scratch and respots on its own: the very same place, on the long
	# string (y = H/2) behind the foot spot, where the white is not
	var r2: Dictionary = Phys.simulate(st.merged(shot, true))
	var objs2: Array = r2.end.slice(1)
	var cue2: Dictionary = r2.end[0]
	Rules.respot_after(nx, objs2, cue2)
	var nine2: Dictionary = objs2.filter(func(b): return int(b.id) == 9)[0]
	check(nine2.x == nine.x and nine2.y == nine.y, "the other phone's own replay gives the same place (%.2f, %.2f vs %.2f, %.2f)" % [nine2.x, nine2.y, nine.x, nine.y])
	check(is_equal_approx(nine.y, Phys.H / 2) and nine.x > Phys.W * .68, "the 9 sits on the long string behind the foot spot (%.2f, %.2f)" % [nine.x, nine.y])
	check(end_copy.size() == r.end.size(), "the shot's end state has every ball")
	# a clear foot spot is used as before
	var spot := Vector2(Phys.W * .68, Phys.H / 2)
	var objs3 := [{"id": 9, "x": 0.0, "y": 0.0, "active": false}, {"id": 3, "x": 60.0, "y": 40.0, "active": true}]
	Rules.respot_after({"game": "nine", "respot": [9]}, objs3, {"id": 0, "x": 40.0, "y": 40.0, "active": true})
	check(is_equal_approx(objs3[0].x, spot.x) and is_equal_approx(objs3[0].y, spot.y) and objs3[0].active, "a free foot spot: the 9 goes on it")
	# an object ball on the spot, the white beside it, or a scratched white (in hand, off the table)
	for c in [[{"id": 3, "x": spot.x, "y": spot.y, "active": true}, {"id": 0, "x": 40.0, "y": 40.0, "active": true}, "a ball on the spot"],
			[{"id": 3, "x": 60.0, "y": 40.0, "active": true}, {"id": 0, "x": spot.x + 3.0, "y": spot.y, "active": true}, "the white beside the spot"],
			[{"id": 3, "x": 60.0, "y": 40.0, "active": true}, {"id": 0, "x": spot.x, "y": spot.y, "active": false}, "a scratched white (in hand)"]]:
		var o := [{"id": 9, "x": 0.0, "y": 0.0, "active": false}, c[0]]
		Rules.respot_after({"game": "nine", "respot": [9]}, o, c[1])
		var in_hand: bool = c[1].active == false
		var placed: bool = is_equal_approx(o[0].x, spot.x) if in_hand else o[0].x > spot.x
		check(_no_overlap(c[1], o) and o[0].active and is_equal_approx(o[0].y, spot.y) and placed, "%s: the 9 goes %s, no overlap (%.1f, %.1f)" % [c[2], "on the spot (the white is off the table)" if in_hand else "behind the spot on the long string", o[0].x, o[0].y])
	# 8-ball: the 8 potted on the break comes back the same way, clear of the white
	var o8 := [{"id": 8, "x": 0.0, "y": 0.0, "active": false}, {"id": 1, "x": 90.0, "y": 50.0, "active": true}]
	var c8 := {"id": 0, "x": spot.x - 2.0, "y": spot.y + 1.0, "active": true}
	Rules.respot_after({"game": "eight", "respotEight": true}, o8, c8)
	check(_no_overlap(c8, o8) and o8[0].active and is_equal_approx(o8[0].y, spot.y), "8-ball: the break's 8 respotted clear of the white (%.1f, %.1f)" % [o8[0].x, o8[0].y])
	# snooker still goes to its colour spots (the old harness sent every respot there)
	Phys.set_table_profile("snooker")
	var ob := [{"id": 21, "x": 0.0, "y": 0.0, "active": false}]
	Rules.respot_after({"game": "snooker", "respot": [21]}, ob, {"id": 0, "x": 60.0, "y": 80.0, "active": true})
	check(is_equal_approx(ob[0].x, Rules.snooker_spots()[21].x) and ob[0].active, "snooker: the black goes back on its spot")
	Phys.set_table_profile("eight")
	g.queue_free()
	print("nine_respot: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
