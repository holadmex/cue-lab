extends Node
## Review 25 Dec §5: a partly blocked leave is a warning, not a failed continuation. The review's 9-ball frame flagged
## the leave after the 3 and the 5 as a hook, yet the saved stroke and fresh planning both potted the 4
## (handoffs evidence review25/nine/hooked_leaves.json, next25.log). A white walled in by other balls, where every
## stroke hits a wrong ball first, is a real hook (negative control); an open table is neither.
const LeaveCheck = preload("res://tests/leave_check.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _m(game: String) -> Dictionary:
	var m: Dictionary = Rules.create_match("hard", game, "human")
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	m.pushOutAvailable = false
	m.turn = "human"
	return m

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("nine")
	var cue := {"id": 0, "x": 165.00004141553694, "y": 71.46987325199419, "active": true}
	var objs := [{"id": 6, "x": 164.03763458491176, "y": 101.42609370406608, "active": true},
		{"id": 4, "x": 219.78991481486278, "y": 22.73955481909497, "active": true},
		{"id": 9, "x": 175.9193938532514, "y": 51.98205632878933, "active": true},
		{"id": 7, "x": 154.67405188937272, "y": 64.03165715473085, "active": true},
		{"id": 8, "x": 209.7266985983932, "y": 18.05035392869605, "active": true}]
	var m := _m("nine")
	check(Rules.blocked(cue, objs, Rules.legal_targets(m, objs)), "the review's leave has a ball in the way of the 4")
	var k: String = await LeaveCheck.kind(Planner.new(), "nine", cue, objs, m)
	check(k == "partial", "but the 4 still pots: a partly blocked leave, not a hook (%s)" % k)
	# negative control: the white walled in, the 1 far away; every stroke hits another ball first
	var R: float = Phys.R
	var c := Vector2(60, 60)
	var wall := []
	for i in 8:
		var p := c + Vector2(2 * R + 0.02, 0).rotated(TAU * i / 8.0)
		wall.append({"id": 2 + i, "x": p.x, "y": p.y, "active": true})
	var objs2 := [{"id": 1, "x": 200.0, "y": 80.0, "active": true}] + wall
	var k2: String = await LeaveCheck.kind(Planner.new(), "nine", {"id": 0, "x": c.x, "y": c.y, "active": true}, objs2, _m("nine"))
	check(k2 == "hook", "the white walled in: a real hook (%s)" % k2)
	var k3: String = await LeaveCheck.kind(Planner.new(), "nine", {"id": 0, "x": 60.0, "y": 60.0, "active": true}, [{"id": 1, "x": 120.0, "y": 60.0, "active": true}, {"id": 2, "x": 200.0, "y": 100.0, "active": true}], _m("nine"))
	check(k3 == "open", "nothing in the way: open (%s)" % k3)
	print("hook_partial: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
