extends Node
## COACH's gold line goes through the middle of the pocket as the real stroke plays it, not by the jaw (owner
## 2026-12-24: "the gold aim line pointing to the thick side of the pocket when it suppose to point to the thin side
## to pot the object ball easily and showing a green checklist which make the object ball to wiggle at the pocket
## hole"). The fine pass centred the line in the quick simulation's window; in the full one (the real stroke) it could
## sit 0.02 degrees from the edge of a 0.52 degree window (probe, seed 6161: 10 of 231 8-ball pots within 0.1 degrees
## of an edge). Two of those tables: the line now has room either side in the real stroke.
##   godot --headless --path cue-lab-godot res://tests/coach_aim_middle.tscn
var fails := 0
var g: Node3D
func check(ok: bool, what: String) -> bool:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
	return ok

const TABLES := [
	{"name": "table 118: the 3 into the top right, a strip of jaw 0.08 degrees from the old line", "cue": {"active": true, "id": 0, "x": 141.552734375, "y": 62.4725532531738}, "objects": [{"active": true, "id": 1, "x": 56.345817565918, "y": 77.1559753417969}, {"active": true, "id": 2, "x": 79.2304077148438, "y": 11.6316175460815}, {"active": true, "id": 3, "x": 190.306762695312, "y": 37.7751235961914}, {"active": true, "id": 9, "x": 188.179244995117, "y": 10.8842716217041}, {"active": true, "id": 10, "x": 73.44775390625, "y": 80.868034362793}, {"active": true, "id": 8, "x": 48.9604759216309, "y": 66.1228332519531}]},
	{"name": "table 130: the old line 0.02 degrees from the edge of a 0.52 degree window", "cue": {"active": true, "id": 0, "x": 60.5685005187988, "y": 67.9030151367188}, "objects": [{"active": true, "id": 1, "x": 31.6849899291992, "y": 62.0306739807129}, {"active": true, "id": 2, "x": 126.74698638916, "y": 78.2440414428711}, {"active": true, "id": 3, "x": 111.316665649414, "y": 101.513816833496}, {"active": true, "id": 9, "x": 184.191864013672, "y": 92.1870880126953}, {"active": true, "id": 10, "x": 174.778121948242, "y": 97.6782913208008}, {"active": true, "id": 8, "x": 109.626358032227, "y": 75.3886947631836}]},
]

## The stroke as the game plays it (game.gd: record, packed): does the ball drop and the white stay up?
func _drops(p: Dictionary, a: float) -> bool:
	g.angle = a
	var r: Dictionary = Phys.simulate(g._current(float(p.power), null, false).merged({"record": true, "top": float(p.top), "side": float(p.side)}, true))
	var b = Coach._find(r.end, int(p.pot))
	return b != null and b.get("active", true) == false and r.end[0].get("active", true) != false

func _ready() -> void:
	App.OFFLINE = true
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	g.new_game("eight", "practice")
	await get_tree().create_timer(0.3).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	g.set_process(false)
	Phys.set_table_profile("eight")
	for T in TABLES:
		var objs: Array = T.objects.duplicate(true)
		var cue: Dictionary = T.cue.duplicate()
		g.cue = cue
		g.objects = objs
		g.free_table = false
		var m: Dictionary = Rules.create_match("hard", "eight", "cpu")
		m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
		m.groups = {"human": "solids", "cpu": "stripes"}
		g.match_state = m
		var co := Coach.new()
		var p: Dictionary = await co.plan({"game": "eight", "cue": cue, "objects": objs, "free_table": false}, m, true)
		if not check(p.get("kind") == "pot" and p.get("pot") != null, "%s: COACH pots (%s %s)" % [T.name, p.get("kind"), p.get("pot")]):
			continue
		var a := float(p.aim)
		var ok := _drops(p, a)
		var lo := a
		var hi := a
		while ok and lo > a - 1.0 and _drops(p, lo - .02):
			lo -= .02
		while ok and hi < a + 1.0 and _drops(p, hi + .02):
			hi += .02
		var room := minf(a - lo, hi - a)
		check(ok and room >= .1, "%s: the line drops and has room either side in the real stroke (%.2f and %.2f degrees to the jaws, pot %s)" % [T.name, a - lo, hi - a, p.pot])
	print("COACH_AIM_MIDDLE OK" if fails == 0 else "COACH_AIM_MIDDLE FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
