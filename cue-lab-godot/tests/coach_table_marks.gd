extends Node
## What COACH draws on the table, from the owner's phone screenshots of 2026-12-24:
##  - UK 8-ball, the white snookered behind a red: COACH plays the Professional's safety off a cushion to the yellow.
##    The table showed the ring on the yellow and no line ("why did you take out the guide line to find a ball with
##    the rail"). Now the white's path, off the cushion, to the yellow, with HIT CUSHION HERE and AIM HERE.
##  - Snooker, the pink at the corner: the route's later pinks ("3 & 10") sat on the cushion beside the pink where it
##    lies now. Potted at 1, it is back on its spot by 3: those numbers go on the pink spot.
##   godot --headless --path cue-lab-godot res://tests/coach_table_marks.tscn
class DrawRecorder:
	extends RefCounted
	var px := .1
	var lines := []
	func line(points, _colour, _width, _dashed=false, _y=0, _clipped=false): lines.append(points)
	func ring(_a = null, _b = null, _c = null, _d = null, _e = null, _f = null): pass
	func disc(_a = null, _b = null, _c = null, _d = null, _e = null, _f = null): pass
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _game(game: String, cue: Array, balls: Array, m_set: Callable) -> Node3D:
	App.launch = {"game": game, "mode": "cpu", "level": "hard", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	if g.faceoff_view != null and is_instance_valid(g.faceoff_view):
		g.faceoff_view.queue_free()
	g.faceoff_view = null
	g.thinking = false
	Phys.set_table_profile(game)
	var objs := []
	for b in balls:
		objs.append({"id": b[0], "x": b[1], "y": b[2], "active": true})
	g.cue = {"id": 0, "x": cue[0], "y": cue[1], "active": true}
	g.objects = objs
	g.free_table = false
	var m: Dictionary = Rules.create_match("hard", game, "cpu")
	m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
	m_set.call(m)
	g.match_state = m
	g._place_balls()
	return g

func _labels(g) -> Array:
	var out := []
	for l in g.hud._coach_marks:
		if l.visible and l.text != "":
			out.append([l.text, l.get_global_rect().get_center()])
	return out

func _ready() -> void:
	App.OFFLINE = true
	for t in ["eight", "snooker", "coach", "uk"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	App.character = "alex"
	get_tree().root.size = Vector2i(1920, 864)
	get_tree().root.content_scale_size = Vector2i(1920, 864)
	# UK 8-ball, read off the screenshot (10:53): the yellow (12) behind the red (3) from the white
	var g: Node3D = await _game("uk", [190.1, 41.2], [[3, 141.2, 37.6], [8, 169.4, 50.9], [12, 23.7, 24.2]], func(m): m.groups = {"human": "stripes", "cpu": "solids"})
	var R: float = Phys.R
	var plan := {"kind": "safety", "id": 12, "aim": -164.083769675338, "power": 40.0, "top": 0.0, "side": 0.0, "pro": true, "away": false, "tol": .5, "opp": .02, "nn_tip": "Hides white", "finish": {"x": 179.14, "y": 49.32}}
	g.ai.on = true; g.ai.busy = false; g.ai.plan = plan; g.ai.plan_for = g.ai.key()
	g.angle = float(plan.aim)
	var rec := DrawRecorder.new()
	g.ai.draw(rec, true)
	await get_tree().process_frame
	var yb := Vector2(23.7, 24.2)
	var to_ball := rec.lines.filter(func(l): return l.size() >= 3 and Vector2(l[0][0], l[0][1]).distance_to(Vector2(190.1, 41.2)) < .5 and Vector2(l[-1][0], l[-1][1]).distance_to(yb) < 2 * R + .6)
	check(to_ball.size() == 1, "UK, snookered: a line runs from the white off the cushion to the yellow (%d lines: %s)" % [rec.lines.size(), rec.lines.map(func(l): return [l.size(), l[-1]])])
	var words: Array = _labels(g).map(func(x): return x[0])
	check("HIT CUSHION HERE" in words and "AIM HERE" in words, "UK, snookered: HIT CUSHION HERE and AIM HERE are on the table (%s)" % [words])
	g.queue_free()
	await get_tree().process_frame
	# the same table on the owner's phone screen (2340x1080): the card docks before the table is drawn, and sat on the
	# HIT CUSHION HERE ring (second review F59-1). Card and rings must not overlap
	get_tree().root.size = Vector2i(2340, 1080)
	get_tree().root.content_scale_size = Vector2i(2340, 1080)
	g = await _game("uk", [190.1, 41.2], [[3, 141.2, 37.6], [8, 169.4, 50.9], [12, 23.7, 24.2]], func(m): m.groups = {"human": "stripes", "cpu": "solids"})
	g.ai.on = true; g.ai.busy = false; g.ai.plan = plan.duplicate(true); g.ai.plan_for = g.ai.key()
	g.ai._fb_cache = {"k": "", "path": [], "ghost": null}
	g.angle = float(plan.aim)
	g.ai.show()
	await get_tree().process_frame
	g.ai.draw(DrawRecorder.new(), true)
	await get_tree().process_frame
	await get_tree().process_frame
	var card_r: Rect2 = g.hud.coach_card.get_global_rect()
	var rings := []
	for l in g.hud._coach_marks:
		if l.visible and l.text in ["HIT CUSHION HERE", "AIM HERE"]:
			rings.append([l.text, l.get_global_rect()])
	var hit := rings.filter(func(x): return x[1].intersects(card_r))
	check(g.hud.coach_card.visible and rings.size() == 2 and hit.is_empty(), "UK, phone screen: the COACH card covers neither HIT CUSHION HERE nor AIM HERE (card %s, rings %s)" % [card_r, rings])
	g.queue_free()
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1920, 864)
	get_tree().root.content_scale_size = Vector2i(1920, 864)
	# Snooker, read off the screenshot (12:00): on a colour, the pink at the corner pocket; the route pots it 1st, 3rd, 10th
	g = await _game("snooker", [175.1, 56.3], [[20, 12.79, 4.04], [1, 224.4, 18.1], [2, 249.4, 20.5], [18, 186.2, 40.2], [17, 73.2, 60.1], [16, 73.2, 118.6], [19, 191.1, 88.8], [21, 325.9, 89.2]], func(m): m.phase = "colour")
	R = Phys.R
	var sp := {"kind": "pot", "id": 20, "pot": 20, "pocket": 0, "aim": -161.334678495867, "power": 52.0, "top": .3, "side": 0.0, "mode": "direct", "tol": .45, "width": .24,
		"route": [20, 2, 20, 1, 19, 16, 17, 18, 19, 20, 21], "route_checked": 1}
	g.ai.on = true; g.ai.busy = false; g.ai.plan = sp; g.ai.plan_for = g.ai.key()
	g.angle = float(sp.aim)
	g.ai.draw(DrawRecorder.new(), true)
	await get_tree().process_frame
	var labs := _labels(g)
	var spot: Dictionary = Rules.snooker_spots()[20]
	var at_spot: Vector2 = g.cam.unproject_position(Vector3(spot.x, R, spot.y))
	var at_ball: Vector2 = g.cam.unproject_position(Vector3(12.79, R, 4.04))
	var later := labs.filter(func(x): return x[0] == "3 & 10")
	check(later.size() == 1 and later[0][1].distance_to(at_spot) < 70.0 and later[0][1].distance_to(at_ball) > 120.0,
		"snooker: the pink's later numbers \"3 & 10\" sit on the pink spot, not by the pink at the pocket (%s; spot %s, ball %s)" % [labs, at_spot, at_ball])
	var first := labs.filter(func(x): return x[0] == "1")
	check(first.size() == 1 and first[0][1].distance_to(at_ball) < 70.0, "snooker: the gold 1 stays beside the pink to pot now (%s)" % [first])
	var blue := labs.filter(func(x): return x[0] in ["5", "9", "5 & 9"])
	check(blue.size() == 2, "snooker: the blue's 5 (where it lies) and 9 (back on its spot) are separate labels (%s)" % [blue])
	# a colour still on its spot keeps one label for all its numbers (round 54's "2 & 4"; first review R59-1): the black
	# on its spot, a red and the black twice
	var sp2 := sp.merged({"route": [20, 21, 1, 21], "route_checked": 4}, true)
	g.ai.plan = sp2
	g.ai.plan_for = g.ai.key()
	g.objects = g.objects.map(func(b): return b.merged({"x": Rules.snooker_spots()[21].x, "y": Rules.snooker_spots()[21].y}, true) if int(b.id) == 21 else b)
	g.ai.plan_for = g.ai.key()
	g.ai.draw(DrawRecorder.new(), true)
	await get_tree().process_frame
	var blk := _labels(g).filter(func(x): return x[0] in ["2", "4", "2 & 4"])
	check(blk.size() == 1 and blk[0][0] == "2 & 4", "snooker: the black on its spot carries one \"2 & 4\" (%s)" % [blk])
	# a red on the pink spot: the pink would go back elsewhere, so its later numbers stay beside it (second review F59-3)
	g.ai.plan = sp
	g.objects = g.objects.map(func(b): return b.merged({"x": spot.x, "y": spot.y}, true) if int(b.id) == 1 else (b.merged({"x": 325.9, "y": 89.2}, true) if int(b.id) == 21 else b))
	g.ai.plan_for = g.ai.key()
	g.ai.draw(DrawRecorder.new(), true)
	await get_tree().process_frame
	var pk := _labels(g).filter(func(x): return x[0] == "3 & 10")
	check(pk.size() == 1 and pk[0][1].distance_to(at_ball) < 120.0, "snooker: a red on the pink spot keeps \"3 & 10\" by the pink (%s)" % [pk])
	print("COACH_TABLE_MARKS OK" if fails == 0 else "COACH_TABLE_MARKS FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
