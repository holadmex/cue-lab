extends Node
## COACH's last resort stays a shot a real player takes on (owner 2026-12-23: "hope definition of hard is not playing
## unimaginable shot"; "Should COACH keep going for a realistic pot when every safety still leaves the opponent a
## good chance" - "I want this"). On the 8 with every safety leaving the opponent a chance, COACH used to go for a 77
## degree cut on the 8 (the Professional's realism rules it out); now it keeps to the Professional's limits. The
## 16 Dec table (coach_hard_pot) still gets its realistic pot on the 8.
##   godot --headless --path cue-lab-godot res://tests/coach_hard_real.tscn
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("eight")
	var state := {"game": "eight", "free_table": false, "cue": {"id": 0, "x": 101.822715759277, "y": 49.3301582336426, "active": true}, "objects": [
		{"id": 8, "x": 165.825302124023, "y": 73.539909362793, "active": true},
		{"id": 9, "x": 187.775848388672, "y": 93.910888671875, "active": true},
		{"id": 10, "x": 48.0830345153809, "y": 43.3179626464844, "active": true}]}
	var m: Dictionary = Rules.create_match("hard", "eight", "cpu")
	m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
	m.groups = {"human": "solids", "cpu": "stripes"}
	var unreal := func(p: Dictionary) -> float:
		if p.get("kind") != "pot" or p.get("pot") == null or p.get("pocket") == null or str(p.get("mode", "direct")) != "direct":
			return 0.0
		return Planner.unreal(state, {"ball": int(p.pot), "pocket": int(p.pocket)})
	var old := Coach.new()
	old.real_hard = false
	var p0: Dictionary = await old.plan(state, m, false)
	check(p0.get("hard", false) and unreal.call(p0) > 0.0, "the table: without the limit COACH's last resort is a cut the Professional would not play (pot %s, cut %.0f, unreal %.2f)" % [p0.get("pot"), float(p0.get("cut", 0.0)), unreal.call(p0)])
	var p1: Dictionary = await Coach.new().plan(state, m, false)
	check(unreal.call(p1) <= 0.0 and p1.get("kind") in ["pot", "safety", "kick"], "COACH shows a realistic shot instead (%s, pot %s, cut %s)" % [p1.get("kind"), p1.get("pot"), p1.get("cut")])
	print("COACH_HARD_REAL OK" if fails == 0 else "COACH_HARD_REAL FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
