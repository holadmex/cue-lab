extends Node
## Professional plays the pots a real player would (owner 2026-12-23: "professional computer fires some un imaginable
## shots e.g middle pocket shots ... the goal and essence of this is to simulate real world play"). Planner.unreal() costs a
## middle pocket entered flatter than REAL_SIDE_FROM degrees off square and a cut thinner than REAL_CUT_FROM; on by the
## match's realPots (Rules.create_match), so the recorded JS planner cases replay unchanged.
##  A. every new match carries realPots; unreal() is 0 for a square middle pot and a ball in the jaws, 1 for a flat
##     middle pot and for a hairline cut
##  C. snooker: a second red going in with the one aimed at earns nothing (two tables where it was sought)
##  B. five tables (found by a seeded sweep) where Professional without the rule pots into a middle pocket entered
##     55-82 deg off square: with it, it still pots, into a pocket entered at under 50 deg
## godot --headless --path cue-lab-godot res://tests/pro_real_pots.tscn
var fails := 0
func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		fails += 1

const TABLES := [{"cue": {"active": true, "id": 0, "x": 29.25, "y": 95.38}, "game": "eight", "objects": [{"active": true, "id": 6, "x": 198.29, "y": 39.42}, {"active": true, "id": 11, "x": 36.69, "y": 101.39}, {"active": true, "id": 5, "x": 166.77, "y": 82.03}, {"active": true, "id": 3, "x": 87.67, "y": 93.84}, {"active": true, "id": 8, "x": 132.07, "y": 27.48}]}, {"cue": {"active": true, "id": 0, "x": 10.79, "y": 95.16}, "game": "eight", "objects": [{"active": true, "id": 14, "x": 24.45, "y": 29.31}, {"active": true, "id": 1, "x": 166.95, "y": 35.22}, {"active": true, "id": 10, "x": 116.82, "y": 47.36}, {"active": true, "id": 11, "x": 57.56, "y": 24.72}, {"active": true, "id": 8, "x": 140.4, "y": 97.07}, {"active": true, "id": 2, "x": 108.38, "y": 18.39}]}, {"cue": {"active": true, "id": 0, "x": 166.39, "y": 98.23}, "game": "eight", "objects": [{"active": true, "id": 7, "x": 185.85, "y": 101.99}, {"active": true, "id": 11, "x": 114.0, "y": 91.46}, {"active": true, "id": 4, "x": 211.49, "y": 59.23}, {"active": true, "id": 5, "x": 180.19, "y": 60.34}, {"active": true, "id": 8, "x": 97.17, "y": 77.97}, {"active": true, "id": 15, "x": 138.79, "y": 98.14}, {"active": true, "id": 13, "x": 42.06, "y": 41.4}, {"active": true, "id": 2, "x": 69.08, "y": 81.66}]}, {"cue": {"active": true, "id": 0, "x": 47.98, "y": 23.17}, "game": "snooker", "objects": [{"active": true, "id": 16, "x": 212.6, "y": 84.72}, {"active": true, "id": 17, "x": 344.56, "y": 103.12}, {"active": true, "id": 18, "x": 262.03, "y": 16.94}, {"active": true, "id": 19, "x": 84.75, "y": 14.67}, {"active": true, "id": 20, "x": 170.45, "y": 54.48}, {"active": true, "id": 21, "x": 271.34, "y": 105.15}, {"active": true, "id": 1, "x": 334.83, "y": 133.28}, {"active": true, "id": 2, "x": 299.51, "y": 58.66}, {"active": true, "id": 8, "x": 122.5, "y": 38.24}]}, {"cue": {"active": true, "id": 0, "x": 278.19, "y": 143.15}, "game": "snooker", "objects": [{"active": true, "id": 16, "x": 177.4, "y": 12.09}, {"active": true, "id": 17, "x": 274.23, "y": 110.21}, {"active": true, "id": 18, "x": 257.91, "y": 159.91}, {"active": true, "id": 19, "x": 261.44, "y": 150.69}, {"active": true, "id": 20, "x": 204.38, "y": 114.23}, {"active": true, "id": 21, "x": 341.34, "y": 17.64}, {"active": true, "id": 1, "x": 41.73, "y": 148.42}, {"active": true, "id": 2, "x": 301.78, "y": 122.05}, {"active": true, "id": 3, "x": 32.06, "y": 18.73}, {"active": true, "id": 4, "x": 229.57, "y": 146.01}, {"active": true, "id": 8, "x": 97.0, "y": 82.68}]}]

## snooker tables (a broken pack, seeded sweep) where Professional without the rule chose a stroke that pots two or
## more balls (21 of 40 such tables did), and the planner seed it was chosen with
const MULTI := [{"seed": 9, "state": {"cue": {"active": true, "id": 0, "x": 193.720779418945, "y": 29.5382995605469}, "game": "snooker", "objects": [{"active": true, "id": 16, "x": 73.7, "y": 118.1}, {"active": true, "id": 17, "x": 73.7, "y": 59.7}, {"active": true, "id": 18, "x": 73.7, "y": 88.9}, {"active": true, "id": 19, "x": 178.45, "y": 88.9}, {"active": true, "id": 20, "x": 267.675, "y": 88.9}, {"active": true, "id": 21, "x": 324.5, "y": 88.9}, {"active": true, "id": 1, "x": 232.899124145508, "y": 159.098175048828}, {"active": true, "id": 2, "x": 210.594055175781, "y": 25.6570167541504}, {"active": true, "id": 3, "x": 310.889831542969, "y": 66.6519088745117}, {"active": true, "id": 4, "x": 264.005249023438, "y": 68.9896392822266}, {"active": true, "id": 5, "x": 324.652893066406, "y": 136.481201171875}, {"active": true, "id": 6, "x": 258.987182617188, "y": 106.077362060547}, {"active": true, "id": 7, "x": 243.47932434082, "y": 36.859691619873}, {"active": true, "id": 8, "x": 319.005645751953, "y": 56.1187591552734}, {"active": true, "id": 9, "x": 240.063201904297, "y": 121.971260070801}, {"active": true, "id": 10, "x": 343.266693115234, "y": 37.150318145752}, {"active": true, "id": 11, "x": 295.142974853516, "y": 87.1750411987305}, {"active": true, "id": 12, "x": 236.111038208008, "y": 144.903671264648}, {"active": true, "id": 13, "x": 211.060485839844, "y": 137.828033447266}, {"active": true, "id": 14, "x": 242.377807617188, "y": 19.8659820556641}, {"active": true, "id": 15, "x": 291.524108886719, "y": 80.7878341674805}]}}, {"seed": 11, "state": {"cue": {"active": true, "id": 0, "x": 181.660675048828, "y": 40.0933265686035}, "game": "snooker", "objects": [{"active": true, "id": 16, "x": 73.7, "y": 118.1}, {"active": true, "id": 17, "x": 73.7, "y": 59.7}, {"active": true, "id": 18, "x": 73.7, "y": 88.9}, {"active": true, "id": 19, "x": 178.45, "y": 88.9}, {"active": true, "id": 20, "x": 267.675, "y": 88.9}, {"active": true, "id": 21, "x": 324.5, "y": 88.9}, {"active": true, "id": 1, "x": 244.298400878906, "y": 108.753074645996}, {"active": true, "id": 2, "x": 336.444213867188, "y": 21.9346466064453}, {"active": true, "id": 3, "x": 309.057189941406, "y": 83.7818756103516}, {"active": true, "id": 4, "x": 299.852386474609, "y": 47.3537254333496}, {"active": true, "id": 5, "x": 248.924346923828, "y": 152.473434448242}, {"active": true, "id": 6, "x": 220.207244873047, "y": 76.995979309082}, {"active": true, "id": 7, "x": 325.537628173828, "y": 42.6978416442871}, {"active": true, "id": 8, "x": 281.71435546875, "y": 20.7626476287842}, {"active": true, "id": 9, "x": 334.220520019531, "y": 112.187980651855}, {"active": true, "id": 10, "x": 224.373840332031, "y": 96.4435501098633}, {"active": true, "id": 11, "x": 268.057739257812, "y": 107.975975036621}, {"active": true, "id": 12, "x": 328.699676513672, "y": 140.795654296875}, {"active": true, "id": 13, "x": 212.24739074707, "y": 142.956634521484}, {"active": true, "id": 14, "x": 289.204193115234, "y": 56.6877708435059}, {"active": true, "id": 15, "x": 290.002319335938, "y": 167.440338134766}]}}]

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
	# C. snooker: one red at a time (owner 2026-12-23: "computer has an habit of putting mutilple red at once")
	Phys.set_table_profile("snooker")
	for t in MULTI:
		var st: Dictionary = t.state
		var m: Dictionary = Rules.create_match("hard", "snooker", "cpu")
		m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "cpu"; m.proChances = 0; m.phase = "red"
		m.erase("proFlaw")
		var counts := []
		for real in [false, true]:
			var mm := m.duplicate(true)
			if not real:
				mm.erase("realPots")
			var sd := {"s": int(t.seed)}
			var pl := Planner.new(func(): sd.s = (sd.s * 16807) % 2147483647; return sd.s / 2147483647.0)
			pl.clock = false
			var sh: Dictionary = await pl.choose_shot(st, mm)
			var r: Dictionary = Phys.simulate(st.merged({"angle": sh.angle, "power": sh.power, "top": sh.get("top", 0.0), "side": sh.get("side", 0.0), "record": false}, true))
			counts.append(r.events.filter(func(e): return e.type == "pot" and int(e.ball) != 0).size())
		ok(counts[0] >= 2 and counts[1] == 1, "C. snooker table (seed %d): without the rule the stroke pots %d balls, with it %d" % [int(t.seed), counts[0], counts[1]])
	print("PRO_REAL_POTS OK" if fails == 0 else "PRO_REAL_POTS FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
