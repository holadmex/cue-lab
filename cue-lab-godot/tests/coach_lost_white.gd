extends Node
## Fix brief 24 Dec §6 (coach_soft_hard seed 1217 table 18): since round 60 the quick plan (what a phone shows when the
## polish is late) picked a stun-screw at pace 26 that drops the white on 3 of COACH's own 8 replays of a person's
## stroke (Coach.human_errors: pace and spin a little off) - about a quarter of real strokes (independent probe: 25 %
## scratches over 400 seeded errors, against 0 % for the round-19 choice). COACH now counts the replays that lose the
## white in its pick (human_lost). The polished plan's full screw at pace 21 is kept.
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _lost(st: Dictionary, p: Dictionary) -> int:
	var n := 0
	for q in Coach.human_errors(p):
		var tip := Vector2(float(p.get("side", 0.0)) + q[2], float(p.top) + q[1]).limit_length(2.0)
		var r: Dictionary = Phys.simulate(st.merged({"angle": p.aim, "power": float(p.power) * q[0], "top": tip.y, "side": tip.x, "record": false}, true))
		if not r.end[0].get("active", true):
			n += 1
	return n

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("eight")
	var sh = load("res://tests/coach_soft_hard.gd").new()   # its seeded tables (not run: no _ready outside the tree)
	var balls: Array = sh._tables([18])[18]
	var m: Dictionary = sh._m()
	sh.free()
	var st := {"game": "eight", "cue": balls[0], "objects": balls.slice(1)}
	for polish in [false, true]:
		var p: Dictionary = await Coach.new().plan(st, m.duplicate(true), polish)
		var lost := _lost(st, p) if p.get("kind") == "pot" else -1
		var what := "table 18, %s plan: pot %s pace %.0f top %+.1f side %+.1f" % ["polished" if polish else "quick", p.get("pot"), float(p.get("power", 0)), float(p.get("top", 0)), float(p.get("side", 0))]
		check(p.get("kind") == "pot" and int(p.pot) == 3, what + ": still pots the 3")
		check(lost >= 0 and lost < 2, what + ": the white stays up on a person's stroke (%d of %d replays lose it)" % [lost, Coach.human_errors(p).size()])
	# the control: with the miss-hit checks off, the quick plan is the stun-screw that loses the white (so the pass
	# above is the human_lost count's doing, not a changed table; second review F63)
	var off := Coach.new()
	off.err_check = false
	var po: Dictionary = await off.plan(st, m.duplicate(true), false)
	var lo := _lost(st, po) if po.get("kind") == "pot" else -1
	check(lo >= 2, "control, miss-hit checks off: the quick plan loses the white on %d replays (pot %s pace %.0f top %+.1f)" % [lo, po.get("pot"), float(po.get("power", 0)), float(po.get("top", 0))])
	print("coach_lost_white: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
