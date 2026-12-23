extends Node
## Round 49 (owner 2026-12-23): the aim aids say only what the shot will really do.
##  A. COACH's green needs room to spare: an aim that pots only exactly (a miss or scratch a hair away) stays gold.
##  B. The green uses the player's own spin, never COACH's in its place.
##  C. A paced snooker drag never shows the last aim's green for an aim that misses.
##  D. The white's finish ring: none before the pull (a full-power pace nobody chose); while pulling it follows the
##     pull from the last finished check instead of vanishing until the thumb stops.
##  E. The white's tangent line stops at the first ball in its way.
##  F. A pot that glances off another ball on its way in is COACH's "kiss", with its real path drawn.
## godot --headless --path cue-lab-godot res://tests/aim_honest.tscn

class FinishProbe:
	extends RefCounted
	var px := 1.0
	var rings := 0
	func ring(_at, _radius, _width, _colour) -> void:
		rings += 1

var fails := 0
var g: Node3D

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

## The code under test is looked up while running, so on code without it (the proof without the fix) each part
## fails by name instead of the whole script failing to load.
func _has(obj: Object, names: Array, part: String) -> bool:
	var missing := names.filter(func(n): return not obj.has_method(n))
	check(missing.is_empty(), "%s: the code has %s" % [part, names])
	return missing.is_empty()

func _ready() -> void:
	App.OFFLINE = true
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	await _margin_and_spin()
	await _paced_drag()
	_finish_ring()
	_white_line()
	await _kiss()
	print("aim_honest failures=%d" % fails)
	get_tree().quit(1 if fails else 0)

func _table(game: String) -> void:
	g.new_game(game, "practice")
	await get_tree().create_timer(0.3).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
	g.set_process(false)

func _pots(cue: Vector2, objs: Array, a: float, pw: float, top: float, pocket: int) -> bool:
	var r: Dictionary = Phys.simulate({"game": g.game, "cue": {"id": 0, "x": cue.x, "y": cue.y}, "objects": objs, "angle": a, "power": pw, "top": top, "side": 0.0, "record": false})
	return r.events.any(func(e): return e.type == "pot" and int(e.ball) == 1 and int(e.get("pocket", -1)) == pocket) and r.end[0].get("active", true) != false

func _verify(a: float, plan: Dictionary) -> bool:
	g.angle = a
	g.ai.plan = plan
	g.ai.plan_for = g.ai.key()
	g.ai._cache = {"k": ""}
	return g.ai.verified(plan)

## A and B
func _margin_and_spin() -> void:
	await _table("eight")
	var R: float = Phys.R
	var pk := Guide._pocket(5)
	var ball := {"id": 1, "x": pk[0] - 14 * R * signf(pk[0] - Phys.W / 2), "y": pk[1] - 9 * R * signf(pk[1] - Phys.H / 2), "active": true}
	var to_pk := Vector2(pk[0] - ball.x, pk[1] - ball.y).normalized()
	var ghost := Vector2(ball.x, ball.y) - to_pk * 2 * R
	var cue_p: Vector2 = ghost + to_pk.rotated(deg_to_rad(40)) * -Phys.W * .45
	cue_p = Vector2(clampf(cue_p.x, 3 * R, Phys.W - 3 * R), clampf(cue_p.y, 3 * R, Phys.H - 3 * R))
	g.cue = {"id": 0, "x": cue_p.x, "y": cue_p.y, "active": true}
	g.objects = [ball]
	g.free_table = true
	g.top = 0.0
	g.side = 0.0
	g.charging = false
	g.drag = null
	g.ai.on = true
	var centre := rad_to_deg((ghost - cue_p).angle())
	var potting := []
	for i in range(-200, 201):
		var a := centre + i * 0.005
		if _pots(cue_p, g.objects, a, 40.0, 0.0, 5):
			potting.append(a)
	var edge := INF   # pots, but a miss or a scratch 0.03 degrees away
	var solid := INF  # pots with 0.1 degree to spare either side
	for a in potting:
		var lo_ok := _pots(cue_p, g.objects, a - 0.03, 40.0, 0.0, 5)
		var hi_ok := _pots(cue_p, g.objects, a + 0.03, 40.0, 0.0, 5)
		if edge == INF and (not lo_ok or not hi_ok):
			edge = a
		if solid == INF and _pots(cue_p, g.objects, a - 0.1, 40.0, 0.0, 5) and _pots(cue_p, g.objects, a + 0.1, 40.0, 0.0, 5) and absf(a - centre) < 1.0:
			solid = a
	check(edge != INF and solid != INF, "setup: a cut with a jaw edge (%s) and a solid middle (%s)" % [edge, solid])
	if edge == INF or solid == INF:
		return
	var plan := {"kind": "pot", "mode": "direct", "id": 1, "pot": 1, "pocket": 5, "aim": solid, "power": 40.0, "top": 0.0, "side": 0.0}
	check(_verify(solid, plan), "A: a pot with room to spare is green")
	check(not _verify(edge, plan), "A: a pot that only drops exactly (a miss a hair away) stays gold")
	g.charging = true
	g.power = 40.0
	check(_verify(solid, plan), "A: pulling at a pace with room to spare keeps it green")
	# G (first review R49-1): the next frame of the pull (the power a tenth on) reuses the softer/firmer tries, so a
	# frame costs the shot and its two aim tries, not five sims
	var n0: int = g.ai.verify_sims
	g.power = 40.1
	var still: bool = g.ai.verified(plan)
	check(still and g.ai.verify_sims - n0 <= 1, "G: the next frame of a pull runs %d sim (the tries are reused) and stays green" % [g.ai.verify_sims - n0])
	# a full memo starts again without losing the try it has just run (second review R49-1)
	var memo := {"_for": g.ai.plan_for}
	for i in 170:
		memo["x%d" % i] = true
	g.ai._margin_memo = memo
	g.power = 40.7
	check(g.ai.verified(plan), "G: a green aim stays green when the tries' memo fills up")
	g.charging = false
	# G (R49-3): a plan COACH found only a narrow window for needs only a quarter of that window either side
	# the paced redraw is asked for once, not every frame (second review R49-2)
	g.ai.stale = true
	var first: bool = g.ai.pace_over()
	check(first and not g.ai.pace_over(), "G: a paced answer due again redraws the guide once")
	check(is_equal_approx(g.ai.aim_margin({"width": 0.08}), 0.02) and is_equal_approx(g.ai.aim_margin({"width": 2.0}), g.ai.AIM_MARGIN) and is_equal_approx(g.ai.aim_margin({}), g.ai.AIM_MARGIN),
		"G: the green's hair either side is a quarter of a narrow pot window, else AIM_MARGIN")

	# B: a straight pot where the player's follow sends the white in after the ball; COACH's screw stops it
	var straight := rad_to_deg((Vector2(ball.x, ball.y) - to_pk * 2 * R - (Vector2(ball.x, ball.y) - to_pk * 12 * R)).angle())
	var cue_s: Vector2 = Vector2(ball.x, ball.y) - to_pk * 12 * R
	g.cue = {"id": 0, "x": cue_s.x, "y": cue_s.y, "active": true}
	var pw := 55.0
	var follow_scratches := not _pots(cue_s, g.objects, straight, pw, 1.0, 5)
	var screw_pots := _pots(cue_s, g.objects, straight, pw, -0.8, 5)
	check(follow_scratches and screw_pots, "setup B: full follow scratches (%s), COACH's screw pots (%s)" % [follow_scratches, screw_pots])
	var plan_b := {"kind": "pot", "mode": "direct", "id": 1, "pot": 1, "pocket": 5, "aim": straight, "power": pw, "top": -0.8, "side": 0.0}
	g.top = 1.0
	check(not _verify(straight, plan_b), "B: with the player's own follow (a scratch) the aim stays gold, not green on COACH's spin")
	g.top = -0.8
	check(_verify(straight, plan_b), "B: with COACH's screw set the same aim goes green")
	g.top = 0.0

## C
func _paced_drag() -> void:
	await _table("snooker")
	var R: float = Phys.R
	var pk := Guide._pocket(0)
	var ball := {"id": 1, "x": pk[0] + 10 * R, "y": pk[1] + 10 * R, "active": true}
	var to_pk := Vector2(pk[0] - ball.x, pk[1] - ball.y).normalized()
	var cue_p: Vector2 = Vector2(ball.x, ball.y) - to_pk * 14 * R
	g.cue = {"id": 0, "x": cue_p.x, "y": cue_p.y, "active": true}
	g.objects = [ball]
	g.free_table = true
	g.top = 0.0
	g.side = 0.0
	g.charging = false
	g.ai.on = true
	var a0 := rad_to_deg((Vector2(ball.x, ball.y) - to_pk * 2 * R - cue_p).angle())
	var plan := {"kind": "pot", "mode": "direct", "id": 1, "pot": 1, "pocket": 0, "aim": a0, "power": 30.0, "top": 0.0, "side": 0.0}
	g.drag = null
	var green0 := _verify(a0, plan)
	check(green0, "setup C: the straight pot is green")
	g.drag = "aim"
	g.ai._verify_ms = Time.get_ticks_msec()   # a check has just run: the next aim is paced
	g.angle = a0 + 3.0
	g.ai.plan_for = g.ai.key()
	var paced: bool = g.ai.verified(plan)
	check(not paced and g.ai.stale, "C: a paced drag 3 degrees off (a miss) shows gold, not the last aim's green")
	g.angle = a0 + 0.02
	g.ai.plan_for = g.ai.key()
	check(g.ai.verified(plan), "C: a paced aim inside the checked hair keeps its green")
	# a snooker pull is paced too (first review R49-1): inside the checked power keeps green, a pull past it is gold
	g.drag = null
	g.charging = true
	g.power = 30.0
	g.angle = a0
	g.ai.plan_for = g.ai.key()
	g.ai._cache = {"k": ""}
	check(g.ai.verified(plan), "C: pulling the straight pot at 30 is green")
	g.ai._verify_ms = Time.get_ticks_msec()
	var n0: int = g.ai.verify_sims
	g.power = 31.0
	check(g.ai.verified(plan) and g.ai.verify_sims == n0, "C: a paced pull 1 point on keeps its green without a new check")
	g.ai._verify_ms = Time.get_ticks_msec()
	g.power = 34.0
	check(not g.ai.verified(plan) and g.ai.stale, "C: a paced pull 4 points on shows gold until it is checked")
	# the plan replaced (the fine pass) while paced: the old plan's green is not held
	g.power = 30.5
	g.ai._verify_ms = Time.get_ticks_msec()
	var other := plan.duplicate()
	other.aim = a0 + 0.3
	check(not g.ai.verified(other), "C: a new plan never shows the last plan's green")
	g.charging = false
	g.power = 0.0
	g.drag = null

## D
func _finish_ring() -> void:
	if not _has(g, ["_pull_aim_key"], "D"):
		return
	var marks := FinishProbe.new()
	var end := {"x": g.cue.x + 1.0, "y": g.cue.y, "hit": null}
	g.charging = false
	g.power = 0.0
	g.last_full = {"finish_key": g._full_key(), "end": [g.cue.duplicate()]}
	g._draw_live_finish(marks, end, null)
	check(marks.rings == 0, "D: no finish ring before the pull (the preview runs at a full power nobody chose)")
	g.charging = true
	g.power = 30.0
	g.pull_finish = {"key": g._pull_key(), "aim": g._pull_aim_key(), "white": g.cue.duplicate(), "events": []}
	g.power = 31.5   # the thumb has moved on; the next check is not back yet
	g._draw_live_finish(marks, end, null)
	check(marks.rings == 1, "D: while pulling the ring stays on the last finished check instead of vanishing")
	g.power = 1.0   # slid back into the cancel zone: a release now plays nothing (second review R49-4)
	marks.rings = 0
	g._draw_live_finish(marks, end, null)
	check(marks.rings == 0, "D: no finish ring once the pull is back below power 2")
	g.power = 31.5
	marks.rings = 0
	g.angle += 2.0   # a different aim: that finish belongs to another shot
	marks.rings = 0
	g._draw_live_finish(marks, end, null)
	check(marks.rings == 0, "D: a finish from another aim is never shown")
	g.charging = false
	g.pull_finish = null
	g.power = 0.0

## E
func _white_line() -> void:
	if not _has(g, ["_clip_white_ray"], "E"):
		return
	var R: float = Phys.R
	g.objects = [{"id": 1, "x": 100.0, "y": 50.0, "active": true}, {"id": 2, "x": 100.0 + 20 * R, "y": 50.0 + 0.5 * R, "active": true}]
	var a := [100.0, 50.0 - 2 * R]
	var b := [100.0 + 40 * R, 50.0 - 2 * R]   # 2.5 R from ball 2: clear of it
	var e: Array = g.call("_clip_white_ray", [100.0, 50.0], [100.0 + 40 * R, 50.0], 1)
	var d := Vector2(e[0] - (100.0 + 20 * R), e[1] - (50.0 + 0.5 * R)).length()
	check(e[0] < 100.0 + 20 * R and absf(d - 2 * R) < 0.01, "E: the white's line stops where it would touch the next ball (%.3f from it, 2R = %.3f)" % [d, 2 * R])
	var e2: Array = g._clip_white_ray(a, b, 1)
	check(absf(e2[0] - b[0]) < 1e-6, "E: a ball clear of the line does not cut it short")

## F (the referee's events of a shot: white -> 1, 1 glances off the 9, 1 drops in pocket 0)
func _kiss() -> void:
	var ev := [
		{"type": "contact", "t": 0.20, "balls": [0, 1], "x": 50.0, "y": 50.0, "pos": {0: [47.0, 50.0], 1: [53.0, 50.0]}},
		{"type": "contact", "t": 0.55, "balls": [1, 9], "x": 30.0, "y": 31.0, "pos": {1: [31.5, 32.0], 9: [28.5, 30.0]}},
		{"type": "pot", "t": 0.90, "ball": 1, "pocket": 0},
		{"type": "contact", "t": 1.20, "balls": [0, 9], "x": 20.0, "y": 20.0, "pos": {}},
	]
	var K = Coach.new()
	if not _has(K, ["_kiss_of", "_kiss_path"], "F"):
		return
	var k = K._kiss_of(ev, 1)
	check(k != null and int(k.other) == 9 and absf(float(k.at.x) - 31.5) < 1e-6, "F: a pot that glances off the 9 is a kiss off the 9, at the 1's own spot (%s)" % [k])
	var plain := [ev[0], ev[2], ev[3]]
	check(K._kiss_of(plain, 1) == null, "F: a plain pot (the white touching the 9 afterwards) is no kiss")
	var late := [ev[0], {"type": "pot", "t": 0.4, "ball": 1, "pocket": 0}, ev[1]]
	check(K._kiss_of(late, 1) == null, "F: a contact after the ball has dropped is no kiss")
	# a red pushed against the ball it was already touching (the side of the pack) is no kiss (first review R49-4)
	var push := [{"type": "contact", "t": 0.10, "balls": [0, 1], "x": 52.0, "y": 50.0, "pos": {0: [49.0, 50.0], 1: [53.0, 50.0]}},
		{"type": "contact", "t": 0.101, "balls": [1, 9], "x": 54.0, "y": 50.0, "pos": {1: [53.05, 50.0], 9: [56.4, 50.0]}},
		{"type": "pot", "t": 0.90, "ball": 1, "pocket": 0}]
	check(K._kiss_of(push, 1) == null, "F: a push against a touching ball is no kiss")
	# ball ids read back from JSON as floats still find the ball's own spot
	var fl := [{"type": "contact", "t": 0.10, "balls": [0.0, 1.0], "x": 52.0, "y": 50.0, "pos": {0.0: [49.0, 50.0], 1.0: [53.0, 50.0]}},
		{"type": "contact", "t": 0.55, "balls": [1.0, 9.0], "x": 30.0, "y": 31.0, "pos": {1.0: [31.5, 32.0], 9.0: [28.5, 30.0]}},
		{"type": "pot", "t": 0.90, "ball": 1.0, "pocket": 0}]
	var kf = K._kiss_of(fl, 1)
	check(kf != null and absf(float(kf.at.x) - 31.5) < 1e-6, "F: float ball ids find the kiss at the ball's own spot (%s)" % [kf])
	var eng = K
	eng.S = {"game": "eight", "cue": {"id": 0, "x": 47.0, "y": 50.0, "active": true}, "objects": [{"id": 1, "x": 53.0, "y": 50.0, "active": true}, {"id": 9, "x": 28.5, "y": 30.0, "active": true}]}
	eng.live = eng.S.objects
	var kp = eng._kiss_path(ev, {"pot": 1, "pocket": 0})
	check(kp != null and kp.path.size() == 3 and int(kp.other) == 9, "F: the kiss has its own drawn path (ball, kiss, pocket): %s" % [kp])
	# the card's aim window for a kiss is the wide one of banks and combinations, and it says what the shot is
	g.ai.on = true
	g.ai.plan = {"kind": "pot", "mode": "kiss", "kiss_ball": 9, "id": 1, "pot": 1, "pocket": 0, "aim": 10.0, "power": 30.0, "top": 0.0, "side": 0.0, "objPath": kp.path if kp != null else null}
	var txt: String = g.ai._t("Pot the [b]{ball}[/b] off the [b]{other}[/b] (a kiss: follow the line).", {"ball": "1", "other": "9"})
	check(txt != "" and "9" in txt, "F: the kiss line has its text")
