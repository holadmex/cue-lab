extends Node
## The gold line goes green when it is lined up (owner 2026-12-23: "there was an instance where the gold aim line never
## checks green with the gold when aligned, and it shows green when it was off the potting gold line"). COACH placed
## the line with its quick check; on these snooker tables (a plain pot and two banks) the full simulation's potting
## window had the line on or past its edge, so lined up exactly the green check failed and a hair off it passed. COACH
## now measures that window with the full simulation and puts the line inside it with room either side, the white's
## stop and next ball worked out from that line.
##   godot --headless --path cue-lab-godot res://tests/coach_green_line.tscn
var fails := 0
var g: Node3D
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

const CASES := [{"name": "snooker #21 direct", "cue": {"id": 0, "x": 49.5984230041504, "y": 128.871170043945, "active": true}, "objects": [{"id": 16, "x": 153.757354736328, "y": 80.2279891967773, "active": true}, {"id": 17, "x": 21.1363372802734, "y": 142.046478271484, "active": true}, {"id": 18, "x": 273.325531005859, "y": 45.9136581420898, "active": true}, {"id": 19, "x": 41.422191619873, "y": 132.874252319336, "active": true}, {"id": 20, "x": 331.600616455078, "y": 125.131469726562, "active": true}, {"id": 21, "x": 321.265167236328, "y": 113.039436340332, "active": true}, {"id": 1, "x": 92.2613067626953, "y": 150.004089355469, "active": true}, {"id": 2, "x": 95.7981185913086, "y": 66.4051742553711, "active": true}, {"id": 3, "x": 318.520355224609, "y": 84.3394088745117, "active": true}, {"id": 4, "x": 222.939422607422, "y": 78.5769958496094, "active": true}], "plan": {"aim": -17.9103085391988, "id": 4, "mode": "direct", "pocket": 5, "pot": 4, "power": 40.0, "side": 0.0, "top": -1.0, "width": 0.2}}, {"name": "snooker #28 bank", "cue": {"id": 0, "x": 15.5091638565063, "y": 165.239685058594, "active": true}, "objects": [{"id": 16, "x": 12.3676891326904, "y": 66.9853286743164, "active": true}, {"id": 17, "x": 247.498550415039, "y": 56.9534454345703, "active": true}, {"id": 18, "x": 42.5817222595215, "y": 24.9343376159668, "active": true}, {"id": 19, "x": 221.990097045898, "y": 114.831008911133, "active": true}, {"id": 20, "x": 89.4949188232422, "y": 165.926742553711, "active": true}, {"id": 21, "x": 143.721527099609, "y": 154.246490478516, "active": true}, {"id": 1, "x": 100.180229187012, "y": 42.1040840148926, "active": true}], "plan": {"aim": -54.8208687525709, "id": 1, "mode": "bank", "pocket": 4, "pot": 1, "power": 45.0, "side": 0.0, "top": -1.0, "width": 0.4}}, {"name": "snooker #9 bank", "cue": {"id": 0, "x": 269.946899414062, "y": 157.215576171875, "active": true}, "objects": [{"id": 16, "x": 52.7098999023438, "y": 118.931205749512, "active": true}, {"id": 17, "x": 334.967132568359, "y": 21.9000930786133, "active": true}, {"id": 18, "x": 162.734909057617, "y": 33.3755264282227, "active": true}, {"id": 19, "x": 74.8485641479492, "y": 49.0390243530273, "active": true}, {"id": 20, "x": 341.090698242188, "y": 81.3886184692383, "active": true}, {"id": 21, "x": 143.306854248047, "y": 42.0050315856934, "active": true}, {"id": 1, "x": 307.511566162109, "y": 32.0151405334473, "active": true}], "plan": {"aim": -73.1349923591283, "id": 1, "mode": "bank", "pocket": 5, "pot": 1, "power": 35.0, "side": 0.0, "top": 0.0, "width": 0.4}}]

func _green(p: Dictionary) -> bool:
	g.angle = float(p.aim)
	g.top = float(p.top)
	g.side = float(p.side)
	g.charging = false
	g.drag = null
	g.ai.plan = p
	g.ai.plan_for = g.ai.key()
	g.ai._cache = {"k": ""}
	return g.ai.verified(p)

func _ready() -> void:
	App.OFFLINE = true
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	g.new_game("snooker", "practice")
	await get_tree().create_timer(0.3).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	g.set_process(false)
	Phys.set_table_profile("snooker")
	for c in CASES:
		var objs: Array = c.objects.duplicate(true)
		var cue: Dictionary = c.cue.duplicate()
		g.cue = cue
		g.objects = objs
		g.free_table = false
		var m: Dictionary = Rules.create_match("hard", "snooker", "cpu")
		m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"; m.phase = "red"
		g.match_state = m
		g.ai.on = true
		var co := Coach.new()
		var shown: Dictionary = await co.plan({"game": "snooker", "cue": cue, "objects": objs, "free_table": false}, m, true)   # COACH's own plan here
		if shown.get("kind") == "pot" and shown.get("pot") != null:
			check(_green(shown), "%s: the line of COACH's plan here goes green lined up (pot %s, %s)" % [c.name, shown.pot, shown.get("mode")])
		var r0: Dictionary = await co._full({"angle": c.plan.aim, "power": c.plan.power, "top": c.plan.top, "side": c.plan.side})
		var old: Dictionary = (c.plan as Dictionary).merged({"kind": "pot", "hit": c.plan.id, "finish": {"x": r0.end[0].x, "y": r0.end[0].y}}, true)
		check(not _green(old), "%s: the line COACH used to show (aim %.3f) does not go green lined up" % [c.name, float(old.aim)])
		# the stroke centred again the way COACH places every pot line (its window, its white, its next ball)
		var now: Dictionary = await co._recentre(old)
		var moved := float(now.aim) - float(old.aim)
		check(_green(now.merged({"kind": "pot"}, true)), "%s: COACH's line now goes green lined up (moved %.3f deg, window %.3f)" % [c.name, moved, float(now.get("width", 0.0))])
		check(absf(moved) <= .25, "%s: the line stays where the pot is (moved %.3f deg)" % [c.name, moved])
		var rw: Dictionary = await co._full({"angle": now.aim, "power": now.power, "top": now.top, "side": now.side})
		check(now.get("finish") is Dictionary and Vector2(rw.end[0].x - now.finish.x, rw.end[0].y - now.finish.y).length() < .01, "%s: the white's stop shown is the moved line's own" % c.name)
	# the line moving: on the bank table (#28) a line put 0.04 deg off has no room on one side; COACH moves it inside the
	# window (with the room both sides) and keeps it only when it may not move (a route's own checked stroke)
	var c28: Dictionary = CASES[1]
	g.cue = c28.cue.duplicate(); g.objects = c28.objects.duplicate(true)
	var m28: Dictionary = Rules.create_match("hard", "snooker", "cpu")
	m28.breaking = false; m28.ballInHand = false; m28.placement = null; m28.turn = "human"; m28.phase = "red"
	g.match_state = m28
	var co28 := Coach.new()
	await co28.plan({"game": "snooker", "cue": g.cue, "objects": g.objects, "free_table": false}, m28, false)
	var t28: Dictionary = (c28.plan as Dictionary).merged({"kind": "pot", "hit": c28.plan.id, "finish": null}, true)
	var sh := {"power": t28.power, "top": t28.top, "side": t28.side}
	var moved_n := 0
	for off: float in [.04, -.04, .06, -.06]:
		var line: float = float(t28.aim) + off
		var at_line: Dictionary = t28.merged({"aim": line, "width": 0.08}, true)
		if _green(at_line):
			continue   # this side has room already
		var gw: Dictionary = await co28._green_window(t28, sh, line, true)
		if gw.is_empty():
			continue
		moved_n += 1
		check(absf(float(gw.aim) - line) > 1e-6 and absf(float(gw.aim) - line) <= .2 + 1e-6, "snooker #28 bank, line %+.2f off: COACH moves it inside the window (by %.3f deg)" % [off, float(gw.aim) - line])
		check(_green(t28.merged({"aim": gw.aim, "width": gw.width}, true)), "snooker #28 bank, line %+.2f off: the moved line goes green lined up" % off)
		check((await co28._green_window(t28, sh, line, false)).is_empty(), "snooker #28 bank, line %+.2f off: a line that may not move is left as it is" % off)
	check(moved_n >= 1, "the line was moved on %d of the off-centre lines tried" % moved_n)
	# the lessons' aim tolerance stays the quick window's (second review F56-1): an easy straight pot into the corner
	Phys.set_table_profile("eight")
	var easy := {"game": "eight", "free_table": true, "cue": {"id": 0, "x": Phys.W * .5, "y": Phys.H * .5, "active": true},
		"objects": [{"id": 1, "x": Phys.W * .3, "y": Phys.H * .3, "active": true}]}
	var me: Dictionary = Rules.create_match("hard", "eight", "cpu")
	me.breaking = false; me.ballInHand = false; me.placement = null; me.turn = "human"
	var pe: Dictionary = await Coach.new().plan(easy, me, false)
	check(pe.get("kind") == "pot" and float(pe.get("tol", 0.0)) > .2, "an easy straight pot keeps a wide aim tolerance for the lessons (tol %s, width %s)" % [pe.get("tol"), pe.get("width")])
	print("COACH_GREEN_LINE OK" if fails == 0 else "COACH_GREEN_LINE FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
