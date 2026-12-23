extends Node
## Professional plays the pots a real player would (owner 2026-12-23: "professional computer fires some un imaginable
## shots e.g middle pocket shots ... the goal and essence of this is to simulate real world play"). Planner.unreal() costs a
## middle pocket entered flatter than REAL_SIDE_FROM degrees off square and a cut thinner than REAL_CUT_FROM; on by the
## match's realPots (Rules.create_match), so the recorded JS planner cases replay unchanged.
##  A. every new match carries realPots; unreal() is 0 for a square middle pot and a ball in the jaws, 1 for a flat
##     middle pot and for a hairline cut
##  B. five tables (found by a seeded sweep) where Professional without the rule pots into a middle pocket entered
##     55-82 deg off square: with it, it still pots, into a pocket entered at under 50 deg
## godot --headless --path cue-lab-godot res://tests/pro_real_pots.tscn
var fails := 0
func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		fails += 1

const TABLES := [{"cue": {"active": true, "id": 0, "x": 29.25, "y": 95.38}, "game": "eight", "objects": [{"active": true, "id": 6, "x": 198.29, "y": 39.42}, {"active": true, "id": 11, "x": 36.69, "y": 101.39}, {"active": true, "id": 5, "x": 166.77, "y": 82.03}, {"active": true, "id": 3, "x": 87.67, "y": 93.84}, {"active": true, "id": 8, "x": 132.07, "y": 27.48}]}, {"cue": {"active": true, "id": 0, "x": 10.79, "y": 95.16}, "game": "eight", "objects": [{"active": true, "id": 14, "x": 24.45, "y": 29.31}, {"active": true, "id": 1, "x": 166.95, "y": 35.22}, {"active": true, "id": 10, "x": 116.82, "y": 47.36}, {"active": true, "id": 11, "x": 57.56, "y": 24.72}, {"active": true, "id": 8, "x": 140.4, "y": 97.07}, {"active": true, "id": 2, "x": 108.38, "y": 18.39}]}, {"cue": {"active": true, "id": 0, "x": 166.39, "y": 98.23}, "game": "eight", "objects": [{"active": true, "id": 7, "x": 185.85, "y": 101.99}, {"active": true, "id": 11, "x": 114.0, "y": 91.46}, {"active": true, "id": 4, "x": 211.49, "y": 59.23}, {"active": true, "id": 5, "x": 180.19, "y": 60.34}, {"active": true, "id": 8, "x": 97.17, "y": 77.97}, {"active": true, "id": 15, "x": 138.79, "y": 98.14}, {"active": true, "id": 13, "x": 42.06, "y": 41.4}, {"active": true, "id": 2, "x": 69.08, "y": 81.66}]}, {"cue": {"active": true, "id": 0, "x": 47.98, "y": 23.17}, "game": "snooker", "objects": [{"active": true, "id": 16, "x": 212.6, "y": 84.72}, {"active": true, "id": 17, "x": 344.56, "y": 103.12}, {"active": true, "id": 18, "x": 262.03, "y": 16.94}, {"active": true, "id": 19, "x": 84.75, "y": 14.67}, {"active": true, "id": 20, "x": 170.45, "y": 54.48}, {"active": true, "id": 21, "x": 271.34, "y": 105.15}, {"active": true, "id": 1, "x": 334.83, "y": 133.28}, {"active": true, "id": 2, "x": 299.51, "y": 58.66}, {"active": true, "id": 8, "x": 122.5, "y": 38.24}]}, {"cue": {"active": true, "id": 0, "x": 278.19, "y": 143.15}, "game": "snooker", "objects": [{"active": true, "id": 16, "x": 177.4, "y": 12.09}, {"active": true, "id": 17, "x": 274.23, "y": 110.21}, {"active": true, "id": 18, "x": 257.91, "y": 159.91}, {"active": true, "id": 19, "x": 261.44, "y": 150.69}, {"active": true, "id": 20, "x": 204.38, "y": 114.23}, {"active": true, "id": 21, "x": 341.34, "y": 17.64}, {"active": true, "id": 1, "x": 41.73, "y": 148.42}, {"active": true, "id": 2, "x": 301.78, "y": 122.05}, {"active": true, "id": 3, "x": 32.06, "y": 18.73}, {"active": true, "id": 4, "x": 229.57, "y": 146.01}, {"active": true, "id": 8, "x": 97.0, "y": 82.68}]}]

func entry(state: Dictionary, sh: Dictionary) -> float:
	if sh.get("pocket") == null or sh.has("rail") or sh.has("contact"):
		return 0.0
	var p := Vector2(Phys.pockets[int(sh.pocket)].x, Phys.pockets[int(sh.pocket)].y)
	if absf(p.x - Phys.W / 2) > 1:
		return 0.0
	for o in state.objects:
		if int(o.id) == int(sh.ball):
			return rad_to_deg(acos(absf((p - Vector2(o.x, o.y)).normalized().y)))
	return 0.0

func choose(state: Dictionary, m: Dictionary, real: bool) -> Dictionary:
	var mm := m.duplicate(true)
	if not real:
		mm.erase("realPots")
	var s := {"s": 777}
	var p := Planner.new(func(): s.s = (s.s * 16807) % 2147483647; return s.s / 2147483647.0)
	p.clock = false
	return await p.choose_shot(state, mm)

func _ready() -> void:
	App.OFFLINE = true
	var all_on := true
	for g in ["eight", "uk", "nine", "snooker"]:
		for lv in ["easy", "medium", "hard"]:
			all_on = all_on and Rules.create_match(lv, g, "cpu").get("realPots", false)
	Phys.set_table_profile("eight")
	var R: float = Phys.R
	var mid := Vector2(Phys.pockets[1].x, Phys.pockets[1].y)
	var sq := Planner.unreal({"cue": {"x": mid.x, "y": 60.0}, "objects": [{"id": 1, "x": mid.x, "y": 30.0}]}, {"ball": 1, "pocket": 1})
	var flat_b := mid + Vector2(cos(deg_to_rad(-25.0)), -sin(deg_to_rad(-25.0))) * 40.0   # 65 deg off square
	var flat_dir := (mid - flat_b).normalized()
	var flat := Planner.unreal({"cue": {"x": flat_b.x - flat_dir.x * 40.0, "y": flat_b.y - flat_dir.y * 40.0}, "objects": [{"id": 1, "x": flat_b.x, "y": flat_b.y}]}, {"ball": 1, "pocket": 1})
	var corner := Vector2(Phys.pockets[0].x, Phys.pockets[0].y)
	var b := Vector2(60.0, 60.0)
	var to := (corner - b).normalized()
	var ghost := b - to * 2 * R
	var thin_cue := ghost + to.rotated(deg_to_rad(86.0)) * -50.0   # the white comes in 86 deg off the pot line
	var thin := Planner.unreal({"cue": {"x": thin_cue.x, "y": thin_cue.y}, "objects": [{"id": 1, "x": b.x, "y": b.y}]}, {"ball": 1, "pocket": 0})
	# a ball hanging in the middle pocket's jaws (5 cm along the cushion from the pocket point) drops from any side: no
	# cost (review R53-1: it read as a 55 deg flat pot, and Medium then missed the tap-in two times in three)
	var jaw_b := Vector2(mid.x + 5.0, R + 0.4)
	var jaw := Planner.unreal({"cue": {"x": jaw_b.x + 30.0, "y": jaw_b.y + 20.0}, "objects": [{"id": 1, "x": jaw_b.x, "y": jaw_b.y}]}, {"ball": 1, "pocket": 1})
	ok(all_on and sq == 0.0 and flat == 1.0 and thin == 1.0 and jaw == 0.0, "A. every match carries realPots %s; square middle %.2f, flat middle %.2f, hairline cut %.2f, ball in the jaws %.2f" % [all_on, sq, flat, thin, jaw])
	for i in TABLES.size():
		var st: Dictionary = TABLES[i]
		var game: String = st.game
		Phys.set_table_profile(game)
		var m: Dictionary = Rules.create_match("hard", game, "cpu")
		m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "cpu"; m.proChances = 0
		if game == "eight":
			m.groups = {"human": "solids", "cpu": "stripes"}
		if game == "snooker":
			m.phase = "red"
			m.erase("proFlaw")
		var off := await choose(st, m, false)
		var on := await choose(st, m, true)
		var e_off := entry(st, off)
		var e_on := entry(st, on)
		ok(off.get("pots", false) and e_off > 55.0 and on.get("pots", false) and e_on < 50.0,
			"B. %s table %d: without the rule the %s into pocket %s at %.0f deg off square; with it the %s into pocket %s at %.0f deg (pots %s)" % [game, i, off.get("ball"), off.get("pocket"), e_off, on.get("ball"), on.get("pocket"), e_on, on.get("pots")])
	print("PRO_REAL_POTS OK" if fails == 0 else "PRO_REAL_POTS FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
