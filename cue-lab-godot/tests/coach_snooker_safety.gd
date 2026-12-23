extends Node
## COACH's snooker safety does not split the pack (owner 2026-12-23, test build: right after the Professional's break,
## COACH said "Play safe: just hit the red and hide the white" at 32 power into the pack, "which will definitely open
## up the red"). The owner's table, rebuilt from the screenshot (2340x1080, corner pockets at (375,190), (1990,995)):
##  A. COACH shows a safety that hits a red first, with no foul, and still does at 0.2 deg either way
##  B. it moves at most two balls (more than 1 cm) and leaves the opponent no pot on a red (the old pick moved 7-9 reds)
##  C. the safety's opponent chance counts the balls it moves (Coach._spread_pen)
## godot --headless --path cue-lab-godot res://tests/coach_snooker_safety.tscn
var fails := 0
func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		fails += 1

const PX := {"tl": Vector2(375, 190), "br": Vector2(1990, 995)}
const REDS := [Vector2(1725,519),Vector2(1695,545),Vector2(1730,549),Vector2(1640,575),Vector2(1668,560),Vector2(1698,578),Vector2(1734,582),Vector2(1617,596),Vector2(1645,610),Vector2(1672,625),Vector2(1698,640),Vector2(1670,592),Vector2(1698,608),Vector2(1752,608),Vector2(1815,626)]
const COL := {0: Vector2(663,668), 17: Vector2(705,462), 18: Vector2(705,595), 16: Vector2(705,728), 19: Vector2(1182,595), 20: Vector2(1587,595), 21: Vector2(1845,594)}

func tc(p: Vector2) -> Vector2:
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for q in Phys.pockets:
		mn = mn.min(Vector2(q.x, q.y))
		mx = mx.max(Vector2(q.x, q.y))
	return mn + (p - PX.tl) / (PX.br - PX.tl) * (mx - mn)

func _play(st: Dictionary, p: Dictionary, da := 0.0) -> Dictionary:
	return Phys.simulate(st.merged({"angle": float(p.aim) + da, "power": float(p.power), "top": float(p.get("top", 0.0)), "side": float(p.get("side", 0.0)), "record": false}, true))

func _first(r: Dictionary) -> int:
	for e in r.events:
		if e.type == "contact" and 0 in e.balls:
			return int(e.balls[1] if int(e.balls[0]) == 0 else e.balls[0])
	return -1

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("snooker")
	var R: float = Phys.R
	var objs := []
	var id := 1
	for p in REDS:
		var v := tc(p)
		objs.append({"id": id, "x": v.x, "y": v.y, "active": true})
		id += 1
	for k in COL:
		if k != 0:
			var v := tc(COL[k])
			objs.append({"id": k, "x": v.x, "y": v.y, "active": true})
	for it in 30:   # pixel rounding: touching balls apart
		for a in objs:
			for b in objs:
				if a == b:
					continue
				var d := Vector2(b.x - a.x, b.y - a.y)
				if d.length() < 2 * R + .02:
					var push := d.normalized() * (2 * R + .02 - d.length()) / 2
					a.x -= push.x; a.y -= push.y; b.x += push.x; b.y += push.y
	var c := tc(COL[0])
	var st := {"game": "snooker", "cue": {"id": 0, "x": c.x, "y": c.y, "active": true}, "objects": objs, "free_table": false}
	var m: Dictionary = Rules.create_match("hard", "snooker", "cpu")
	m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"; m.phase = "red"
	var co := Coach.new()
	var p: Dictionary = await co.plan(st, m, false)
	var firm := true
	for da in [0.0, -.2, .2]:
		var q := _play(st, p, da)
		var v: Dictionary = Rules.resolve_shot(m, st.objects, q)
		if _first(q) < 1 or _first(q) > 15 or v.get("foul") or not q.end[0].get("active", true):
			firm = false
	ok(p.get("kind") == "safety" and firm, "A. COACH shows a safety that hits a red first with no foul, also 0.2 deg either way (%s, power %s)" % [p.get("kind"), p.get("power")])
	var r := _play(st, p)
	var moved := 0
	for o in r.end.slice(1):
		for o0 in objs:
			if int(o0.id) == int(o.id) and (o.get("active", true) == false or Vector2(o.x - o0.x, o.y - o0.y).length() > 1.0):
				moved += 1
	var v: Dictionary = Rules.resolve_shot(m, st.objects, r)
	var left: Array = r.end.slice(1).filter(func(o): return o.get("active", true) != false)
	var seeds := Planner.shot_seeds({"cue": r.end[0], "objects": left}, Rules.legal_targets(v, left, v.turn), false)
	ok(moved <= 2 and seeds.is_empty(), "B. it moves %d balls more than 1 cm and leaves the opponent %d pots" % [moved, seeds.size()])
	co.S = st
	co.snooker = true
	co.R = R
	var split := Phys.simulate(st.merged({"angle": rad_to_deg(atan2(objs[9].y - c.y, objs[9].x - c.x)), "power": 32.0, "top": -.6, "side": 0.0, "record": false}, true))
	ok(co._spread_pen(split.end) >= .16 and co._spread_pen(r.end) == 0.0, "C. a 32-power hit into the pack costs %.2f, the safety shown %.2f" % [co._spread_pen(split.end), co._spread_pen(r.end)])
	print("COACH_SNOOKER_SAFETY OK" if fails == 0 else "COACH_SNOOKER_SAFETY FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
