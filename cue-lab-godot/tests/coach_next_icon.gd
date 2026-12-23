extends Node
## COACH's card shows "→ next ball" only for a next ball COACH really played through (owner's 1.1.3 phone shots,
## 23 Dec 2026: "10 → 14" while the 14 lay against the 8 and no stroke on the 10 left it pottable; the next visit had
## no pot at all). The owner's table, rebuilt from the screenshot, through the real COACH and the real card:
##  A. COACH's plan there routes 10 then 14 without a checked next stroke, and no stroke on the 10 frees the 14
##  B. the card shows the 10 alone (no arrow, no 14)
##  C. a plan whose next stroke was checked, or whose route check turned the "2" bright, still shows "10 → 14"
## godot --headless --path cue-lab-godot res://tests/coach_next_icon.tscn
var fails := 0
func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		fails += 1

## pixel positions on the owner's 2340x1080 screenshot (corner pockets at (380,188) and (1985,993))
const SHOT := {0: Vector2(1530, 710), 10: Vector2(1285, 392), 14: Vector2(1637, 253), 8: Vector2(1570, 276), 1: Vector2(1703, 333), 4: Vector2(988, 320), 7: Vector2(520, 350), 2: Vector2(525, 230)}
func tc(p: Vector2) -> Vector2:
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for q in Phys.pockets:
		mn = mn.min(Vector2(q.x, q.y))
		mx = mx.max(Vector2(q.x, q.y))
	return mn + (p - Vector2(380, 188)) / (Vector2(1985, 993) - Vector2(380, 188)) * (mx - mn)

func icons(g) -> Array:
	return g.hud.coach_balls_box.get_children().map(func(c): return "→" if c is Label else str(c.get("id") if c.get("id") != null else "ball"))

func _ready() -> void:
	App.OFFLINE = true
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	Phys.set_table_profile("eight")
	var objs := []
	for id in SHOT:
		if id != 0:
			var v := tc(SHOT[id])
			objs.append({"id": id, "x": v.x, "y": v.y, "active": true})
	var c := tc(SHOT[0])
	var st := {"game": "eight", "cue": {"id": 0, "x": c.x, "y": c.y, "active": true}, "objects": objs, "free_table": false}
	var m: Dictionary = Rules.create_match("medium", "eight", "cpu")
	m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
	m.groups = {"human": "stripes", "cpu": "solids"}
	var plan: Dictionary = await Coach.new().plan(st, m, true)
	var route: Array = plan.get("route", [])
	ok(plan.get("kind") == "pot" and int(plan.get("pot", -1)) == 10 and route.size() > 1 and int(route[1]) == 14 and not plan.get("next_checked", false),
		"A. the owner's table: COACH pots the 10 and routes the 14 next without a checked next stroke (kind %s pot %s route %s checked %s)" % [plan.get("kind"), plan.get("pot"), route, plan.get("next_checked")])
	var frees := 0
	for tp in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		for pw in [20.0, 30.0, 40.0, 55.0, 70.0]:
			var r: Dictionary = Phys.simulate(st.merged({"angle": plan.aim, "power": pw, "top": tp, "side": 0.0, "record": false}, true))
			var after := {"cue": r.end[0], "objects": r.end.slice(1).filter(func(o): return o.get("active", true) != false)}
			if r.end[0].get("active", true) != false and not Planner.shot_seeds(after, [14], false).is_empty():
				frees += 1
	ok(frees == 0, "A. no stroke on the 10 (25 tried) leaves a pot on the 14 (%d do)" % frees)
	# the real card
	get_tree().root.size = Vector2i(1920, 864)
	preload("res://scenes/game/game.gd").no_intro = true
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	g.faceoff_view = null
	g.match_state.turn = "human"
	g.match_state.breaking = false
	g.match_state.ballInHand = false
	g.match_state.placement = null
	g.match_state.groups = {"human": "stripes", "cpu": "solids"}
	g.objects = st.objects.duplicate(true)
	g.cue = st.cue.duplicate()
	g.ai.on = true
	g.ai.busy = false
	g.ai.plan_for = g.ai.key()
	g.ai.plan = plan.duplicate(true)
	g.ai.show()
	ok(g.hud.coach_balls_box.get_child_count() == 1, "B. the card shows the 10 alone, no promised next ball (icons %d)" % g.hud.coach_balls_box.get_child_count())
	var checked := plan.duplicate(true)
	checked.next_checked = true
	checked.next = {"id": 14, "pocket": 2}
	g.ai.plan = checked
	g.ai.show()
	var n1: int = g.hud.coach_balls_box.get_child_count()
	var bright := plan.duplicate(true)
	bright.route_checked = 2
	g.ai.plan = bright
	g.ai.show()
	var n2: int = g.hud.coach_balls_box.get_child_count()
	ok(n1 == 3 and n2 == 3, "C. a checked next stroke, or the route check's bright 2, still shows 10 → 14 (icons %d, %d)" % [n1, n2])
	g.cpu_job += 1
	g.queue_free()
	await get_tree().create_timer(0.3).timeout
	print("COACH_NEXT_ICON OK" if fails == 0 else "COACH_NEXT_ICON FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
