extends Node
## COACH frees a ball the 8 holds while other balls are still there to pot (owner 2026-12-23, his 1.1.3 phone shots:
## the 14 left last against the 8, "coach first ball shot guide should always make sure it never ends in such
## position to the last ball, it should have paved way for himself before getting to 14"). The breakout search used to
## wait until three or fewer of my balls were open, and freeing counted .4 until two: right for a ball the opponent's
## balls hold (normal play may move them), wrong for one the 8 holds (nobody moves the 8). Table 9 of the held-by-8
## A/B (tests/zz_held8_ab, seed 2312):
##  A. the 3 is held by the 8 alone, with more than BREAK_OPEN other solids open (the old gate skipped the search)
##  B. COACH's fine plan pots a ball and sends the white on to free the 3; played exactly, the 3 is free after it
##  C. without the rule (held_eight off) the first plan leaves the 3 held
##  D. played on with COACH's fine plans, the rack is cleared
## godot --headless --path cue-lab-godot res://tests/coach_held_eight.tscn
var fails := 0
func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		fails += 1

const T9 := {"cue":{"active":true,"id":0,"x":123.158432006836,"y":25.344596862793},"free_table":false,"game":"eight","objects":[{"active":true,"id":8,"x":63.3577499389648,"y":3.25500011444092},{"active":true,"id":3,"x":70.2603073120117,"y":4.66589832305908},{"active":true,"id":1,"x":163.122680664062,"y":67.6407318115234},{"active":true,"id":2,"x":81.1790008544922,"y":76.5312728881836},{"active":true,"id":4,"x":116.701263427734,"y":64.4603805541992},{"active":true,"id":5,"x":194.688995361328,"y":76.47802734375},{"active":true,"id":9,"x":162.36572265625,"y":7.67618560791016},{"active":true,"id":10,"x":186.250442504883,"y":96.4335784912109},{"active":true,"id":11,"x":88.5790481567383,"y":7.45840740203857},{"active":true,"id":12,"x":103.878700256348,"y":91.4271469116211}]}

func _m() -> Dictionary:
	var m: Dictionary = Rules.create_match("medium", "eight", "cpu")
	m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
	m.groups = {"human": "solids", "cpu": "stripes"}
	return m

func _play(state: Dictionary, s: Dictionary) -> Dictionary:
	return Phys.simulate(state.merged({"angle": float(s.aim), "power": float(s.power), "top": float(s.get("top", 0.0)), "side": float(s.get("side", 0.0)), "record": false}, true))

func _after(r: Dictionary) -> Dictionary:
	return {"game": "eight", "cue": r.end[0], "objects": r.end.slice(1).filter(func(o): return o.get("active", true) != false), "free_table": false}

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("eight")
	var st: Dictionary = T9.duplicate(true)
	var co := Coach.new()
	var p: Dictionary = await co.plan(st, _m(), true)
	var open_others: int = co._open_mine(st.objects)
	ok(co.held8 == [3] and open_others > Coach.BREAK_OPEN, "A. the 3 is held by the 8 alone, %d other solids open (search gate was %d)" % [open_others, Coach.BREAK_OPEN])
	var r := _play(st, p)
	var v: Dictionary = Rules.resolve_shot(_m(), st.objects, r)
	var chk := Coach.new()
	await chk.plan(_after(r), v, false)
	ok(p.get("kind") == "pot" and p.get("frees", false) and v.turn == "human" and v.get("foul") == null and not (3 in chk.stuck0),
		"B. COACH pots the %s and frees the 3 on the way (frees %s, turn %s, still stuck %s)" % [p.get("pot"), p.get("frees"), v.turn, chk.stuck0])
	var old := Coach.new()
	old.held_eight = false
	var po: Dictionary = await old.plan(st, _m(), true)
	var ro := _play(st, po)
	var chk2 := Coach.new()
	await chk2.plan(_after(ro), Rules.resolve_shot(_m(), st.objects, ro), false)
	ok(not po.get("frees", false) and 3 in chk2.stuck0, "C. without the rule the first plan (the %s) leaves the 3 held" % [po.get("pot")])
	var m := v
	var state := _after(r)
	var cleared := false
	for k in 10:
		var c := Coach.new()
		var pk: Dictionary = await c.plan(state, m, true)
		if pk.get("kind") != "pot":
			break
		var rr := _play(state, pk)
		var vv: Dictionary = Rules.resolve_shot(m, state.objects, rr)
		if vv.get("winner") == "human":
			cleared = true
			break
		if not rr.end[0].get("active", true) or vv.get("foul") or vv.get("winner") != null or vv.turn != "human":
			break
		state = _after(rr)
		m = vv
	ok(cleared, "D. played on with COACH's plans, the rack is cleared")
	print("COACH_HELD_EIGHT OK" if fails == 0 else "COACH_HELD_EIGHT FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
