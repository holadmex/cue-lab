extends Node
## Snooker, the white touching a red of the pack (owner 2026-12-24, phone: COACH said "Bounce the white off 1 cushion
## to hit the red" at medium power, which splits the pack). Played into, a touching ball is a push stroke; played away
## from, it counts as hit (Rules of Snooker). COACH now rolls the white gently away and the pack stays together.
##   godot --headless --path cue-lab-godot res://tests/coach_touch_away.tscn
class DrawRecorder:
	extends RefCounted
	var px := .1
	var lines := []
	func line(points, _colour, _width, _dashed=false, _y=0, _clipped=false): lines.append(points)
	func ring(_a = null, _b = null, _c = null, _d = null, _e = null, _f = null): pass
	func disc(_a = null, _b = null, _c = null, _d = null): pass
	func begin(_w = null): pass
	func finish(): pass
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

static func table(corner: int) -> Dictionary:
	var rack: Dictionary = Rules.make_rack("snooker")
	var objs: Array = rack.objects.duplicate(true)
	var reds: Array = objs.filter(func(o): return int(o.id) < 16)
	var cx := 0.0
	var cy := 0.0
	for r in reds:
		cx += r.x
		cy += r.y
	cx /= reds.size()
	cy /= reds.size()
	# the red at the pack's back corner (towards the black, one side), the white touching it from outside the pack
	var pick: Dictionary = reds[0]
	var best := -INF
	for r in reds:
		var sc: float = r.x + (r.y if corner == 1 else -r.y) * 1.2
		if sc > best:
			best = sc
			pick = r
	var out := Vector2(pick.x - cx, pick.y - cy).normalized().rotated(deg_to_rad(-25.0 if corner == 0 else 25.0))
	var cue := Vector2(pick.x, pick.y) + out * 2.0 * Phys.R
	return {"game": "snooker", "free_table": false, "cue": {"id": 0, "x": cue.x, "y": cue.y, "active": true}, "objects": objs, "touch": int(pick.id)}

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("snooker")
	var R: float = Phys.R
	for corner in [0, 1]:
		var st: Dictionary = table(corner)
		var objs: Array = st.objects
		var live_near := objs.filter(func(o): return absf(Vector2(o.x - st.cue.x, o.y - st.cue.y).length() - 2 * R) < 0.025)
		var m: Dictionary = Rules.create_match("hard", "snooker", "cpu")
		m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"; m.phase = "red"
		check(live_near.size() >= 1 and Rules.touching_on(Rules.snooker_targets(m, objs), objs, st.cue, rad_to_deg(atan2(st.cue.y - live_near[0].y, st.cue.x - live_near[0].x))) != null,
			"table %d: the white touches a red of the pack (red %d)" % [corner, st.touch])
		var co := Coach.new()
		var p: Dictionary = await co.plan(st, m, true)
		var r: Dictionary = Phys.simulate({"game": "snooker", "cue": st.cue, "objects": objs, "angle": float(p.get("aim", 0.0)), "power": float(p.get("power", 30.0)), "top": float(p.get("top", 0.0)), "side": float(p.get("side", 0.0)), "record": false})
		var out: Dictionary = Rules.resolve_shot(m, objs, r)
		var moved := 0
		for o in objs:
			if int(o.id) >= 16:
				continue
			for e in r.end:
				if int(e.id) == int(o.id) and (e.get("active", true) == false or Vector2(e.x - o.x, e.y - o.y).length() > R):
					moved += 1
		print("table %d: %s id %s away %s power %s -> %d reds moved a ball's width, foul %s" % [corner, p.get("kind"), p.get("id"), p.get("away"), p.get("power"), moved, out.get("foul")])
		check(out.get("foul") == null, "table %d: COACH's stroke is no foul (%s)" % [corner, out.get("foul")])
		check(p.get("kind") == "safety" and p.get("away", false), "table %d: COACH rolls the white away from the touching red (%s, away %s)" % [corner, p.get("kind"), p.get("away")])
		check(moved <= 2, "table %d: the pack stays together (%d reds moved more than a ball's width)" % [corner, moved])
		check(float(p.get("power", 100.0)) <= 30.0, "table %d: a gentle stroke (power %s)" % [corner, p.get("power")])
		# the escape COACH falls back on when it has no safety (the kick it showed here before): soft enough to leave
		# the pack as it is, like the Professional's
		var k = await co._find_kick()
		var km := 0
		if k != null:
			var rk: Dictionary = Phys.simulate({"game": "snooker", "cue": st.cue, "objects": objs, "angle": float(k.aim), "power": float(k.power), "top": 0.0, "side": 0.0, "record": false})
			for o in objs:
				if int(o.id) >= 16:
					continue
				for e in rk.end:
					if int(e.id) == int(o.id) and (e.get("active", true) == false or Vector2(e.x - o.x, e.y - o.y).length() > R):
						km += 1
		check(k != null and km <= 3, "table %d: COACH's kick here keeps the pack together (power %s, %d reds moved)" % [corner, k.power if k != null else null, km])
	# on the table: the play-away has a gold line from the white (second review F57-1: its aim points away from the
	# red, so the line that runs to the ball's ghost was never drawn and COACH showed no line at all)
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	App.character = "alex"
	App.launch = {"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	if g.faceoff_view != null and is_instance_valid(g.faceoff_view):
		g.faceoff_view.queue_free()
	g.faceoff_view = null
	await get_tree().process_frame
	var st0: Dictionary = table(0)
	g.cue = st0.cue
	g.objects = st0.objects
	var m0: Dictionary = g.match_state
	m0.breaking = false; m0.ballInHand = false; m0.placement = null; m0.turn = "human"; m0.phase = "red"; m0.free_table = false
	var co0 := Coach.new()
	var pa: Dictionary = await co0.plan({"game": "snooker", "free_table": false, "cue": st0.cue, "objects": st0.objects}, m0, true)
	check(pa.get("away", false), "the drawn table's plan is a play-away (%s)" % pa.get("kind"))
	g.ai.on = true
	g.ai.busy = false
	g.ai.plan = pa
	g.ai.plan_for = g.ai.key()
	g.angle = float(pa.get("aim", 0.0))
	var rec := DrawRecorder.new()
	g.ai.draw(rec, true)
	var from_white := rec.lines.filter(func(l): return l.size() >= 2 and Vector2(l[0][0], l[0][1]).distance_to(Vector2(st0.cue.x, st0.cue.y)) < 0.01 and Vector2(l[-1][0], l[-1][1]).distance_to(Vector2(st0.cue.x, st0.cue.y)) > 2.0 * R)
	check(from_white.size() >= 1, "the play-away shows a line from the white along its stroke (%d lines, %d from the white)" % [rec.lines.size(), from_white.size()])
	var off := 0
	var last = null
	for l in from_white:
		for q in l:
			if q[0] < 0.0 or q[1] < 0.0 or q[0] > Phys.W or q[1] > Phys.H:
				off += 1
		last = l[-1]
	var fin: Dictionary = pa.get("finish", {}) if pa.get("finish") is Dictionary else {}
	check(not from_white.is_empty() and off == 0 and not fin.is_empty() and Vector2(last[0], last[1]).distance_to(Vector2(fin.x, fin.y)) < 2.0 * R,
		"the line follows the white on the cloth, off the cushion, to where it stops (%d points off the table; ends %s, the white stops at %s)" % [off, last, fin])
	print("COACH_TOUCH_AWAY OK" if fails == 0 else "COACH_TOUCH_AWAY FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
