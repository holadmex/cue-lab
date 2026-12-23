extends Node
## Snooker Professional's chances vary by frame (owner 2026-12-23: "Snooker professional should have a near miss,
## snookering himself against next ball, this should be done interchangebale in different matches"). Each frame
## draws how its one or two chances come: a narrow miss, or a pot that leaves the white snookered (on every ball it
## may play next, with no pot on any, or hidden from the ball it planned to play next). A self-snooker is a real
## legal pot that keeps the table, so it spends none of the frame's chances (one is counted when the table really
## passes, review R52-1); at most two a frame, then the chances come as misses. Given only when Professional leads
## like the miss, never in Watch, and never once the budget is used. Prints PRO_SELF_HOOK OK.
var fails := 0

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

## Mid-frame snooker tables, the same every run: 2-7 reds anywhere, the colours on their spots, the white anywhere.
func tables(n: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var R: float = Phys.R
	var out := []
	for i in n:
		var rack: Dictionary = Rules.make_rack("snooker")
		var objs: Array = []
		var nred := rng.randi_range(2, 7)
		for o in rack.objects:
			var id := int(o.id)
			if id <= 15 and id > nred:
				continue
			var b: Dictionary = o.duplicate()
			if id <= 15:
				for t in 200:
					var p := Vector2(rng.randf_range(3 * R, Phys.W - 3 * R), rng.randf_range(3 * R, Phys.H - 3 * R))
					if objs.all(func(q): return p.distance_to(Vector2(q.x, q.y)) > 2.4 * R):
						b.x = p.x; b.y = p.y; break
			objs.append(b)
		var cp := Vector2()
		for t in 200:
			cp = Vector2(rng.randf_range(3 * R, Phys.W - 3 * R), rng.randf_range(3 * R, Phys.H - 3 * R))
			if objs.all(func(q): return cp.distance_to(Vector2(q.x, q.y)) > 2.4 * R):
				break
		out.append({"game": "snooker", "cue": {"id": 0, "x": cp.x, "y": cp.y, "active": true}, "objects": objs})
	return out

func frame(flaw: String, extra := {}) -> Dictionary:
	var m = Rules.create_match("pro", "snooker", "cpu")
	m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "cpu"; m.phase = "red"
	m.scores = {"cpu": 50, "human": 10}; m.proChances = 2; m.cpuMisses = 0; m.proFlaw = flaw
	return m.merged(extra, true)

## The planner's stroke with its chance draw always taken (a random source of 0): the same choice on any machine.
func play(st: Dictionary, m: Dictionary) -> Dictionary:
	var p := Planner.new(func(): return 0.0)
	p.clock = false
	return await p.choose_shot(st, m.duplicate(true))

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("snooker")
	# A. the kind of chance is drawn per frame: both come up; pool frames have none
	var kinds := {}
	for i in 400:
		var mm = Rules.create_match("pro", "snooker", "cpu")
		kinds[str(mm.get("proFlaw", "none"))] = kinds.get(str(mm.get("proFlaw", "none")), 0) + 1
	ok(kinds.get("hook", 0) >= 140 and kinds.get("miss", 0) >= 140, "snooker Professional frames draw a near miss or a self-snooker, both often (%s of 400)" % [kinds])
	ok(not Rules.create_match("pro", "eight", "cpu").has("proFlaw") and not Rules.create_match("medium", "snooker", "cpu").has("proFlaw"), "only snooker Professional frames draw one")
	var tbl := tables(8)
	# B. a self-snooker frame: the chance is a real pot that leaves the white snookered or hidden from its next ball
	var hooks := 0
	var bad := []
	var planned_pw := {}   # the stroke it plays with no chance to give (cpuMisses at its budget)
	for i in tbl.size():
		var clean := await play(tbl[i], frame("hook", {"cpuMisses": 2}))
		if clean.get("pots", false) and clean.get("ball") != null:
			planned_pw[i] = [float(clean.power), int(clean.ball)]
	for i in tbl.size():
		var st: Dictionary = tbl[i]
		var m := frame("hook")
		var sh := await play(st, m)
		if not sh.get("planHook", false):
			continue
		hooks += 1
		var res: Dictionary = Phys.simulate(st.merged({"angle": sh.angle, "power": sh.power, "top": sh.get("top", 0.0), "side": sh.get("side", 0.0), "record": false}, true))
		var v: Dictionary = Rules.resolve_shot(m.duplicate(true), st.objects, res)
		var potted: Array = res.events.filter(func(e): return e.type == "pot").map(func(e): return int(e.ball))
		var objs: Array = res.end.slice(1)
		if v.get("respot", []).size() > 0:
			Rules.respot_colours(objs, v.respot, res.end[0])
		objs = objs.filter(func(b): return b.get("active", true) != false)
		var ids: Array = Rules.legal_targets(v, objs)
		var kind := str(sh.get("hookKind", ""))
		var left_bad: bool = (kind == "snookered" and Rules.snookered(res.end[0], objs, ids)) \
			or (kind == "no_pot" and Planner.shot_seeds({"cue": res.end[0], "objects": objs}, ids, false).is_empty()) \
			or (kind == "hidden" and int(sh.get("hiddenFrom", -1)) in ids and Rules.snookered(res.end[0], objs, [int(sh.hiddenFrom)]))
		# a misjudged pace or spin of the planned pot, not a different shot: within 25 of its pace (review R52-3)
		var near: bool = absf(float(sh.power) - float(planned_pw[i][0])) <= 25.0 if planned_pw.has(i) and int(planned_pw[i][1]) == int(sh.ball) else true
		if not (int(sh.ball) in potted and v.get("foul") == null and v.get("turn") == "cpu" and res.end[0].get("active", true) != false and left_bad and not sh.get("planMiss", false) and near):
			bad.append([i, kind, potted, v.get("foul"), v.get("turn"), sh.power])
	ok(hooks >= 5, "self-snooker frames: Professional takes its chance as a self-snooker on most tables (%d of %d)" % [hooks, tbl.size()])
	ok(bad.is_empty(), "every self-snooker pots its ball legally, keeps the table and leaves the white as it says %s" % [bad])
	# C. a near-miss frame never self-snookers, and still gives its chances as misses
	var c_hook := 0
	var c_miss := 0
	for st in tbl.slice(0, 5):
		var sh := await play(st, frame("miss"))
		c_hook += 1 if sh.get("planHook", false) else 0
		c_miss += 1 if (sh.get("planMiss", false) or sh.get("cpuScratch", false)) else 0
	ok(c_hook == 0 and c_miss >= 3, "near-miss frames: chances come as misses, never self-snookers (%d misses, %d self-snookers of 5)" % [c_miss, c_hook])
	# D. the same gates as the miss: not when behind, not in Watch, not once its chances are used
	var gated := []
	for cs in [["behind 10-50", {"scores": {"cpu": 10, "human": 50}}], ["Watch", {"watch": true}], ["chances used", {"cpuMisses": 2}]]:
		for st in tbl.slice(0, 3):
			var sh := await play(st, frame("hook", cs[1]))
			if sh.get("planHook", false) or sh.get("planMiss", false):
				gated.append(cs[0])
	ok(gated.is_empty(), "no self-snooker or planned miss when behind, in Watch or with the chances used %s" % [gated])
	# two self-snookers in a frame: the frame's chances then come as misses
	var after_two := []
	for st in tbl.slice(0, 4):
		var sh := await play(st, frame("hook", {"cpuHooks": 2}))
		after_two.append("hook" if sh.get("planHook", false) else ("miss" if (sh.get("planMiss", false) or sh.get("cpuScratch", false)) else "clean"))
	ok(not after_two.has("hook") and after_two.count("miss") >= 2, "after two self-snookers the frame's chances come as misses %s" % [after_two])
	# E. the game counts a self-snooker against the frame's chances
	preload("res://scenes/game/game.gd").no_intro = true
	App.launch = {"game": "snooker", "mode": "cpu", "level": "pro", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	g.match_state.cpuMisses = 0
	g._cpu_ready(g.cpu_job, {"angle": 0.0, "power": 10.0, "top": 0.0, "side": 0.0, "planHook": true})
	ok(int(g.match_state.get("cpuHooks", 0)) == 1 and int(g.match_state.get("cpuMisses", 0)) == 0, "the game counts the self-snooker, and spends none of the frame's chances on it (hooks %d, misses %d)" % [int(g.match_state.get("cpuHooks", 0)), int(g.match_state.get("cpuMisses", 0))])
	g.cpu_job += 1   # drop the game's own plan, still being worked out, so nothing is left running at exit
	g.queue_free()
	await get_tree().create_timer(0.3).timeout   # its coroutines wind down before the quit (no leaks reported at exit)
	print("PRO_SELF_HOOK OK" if fails == 0 else "PRO_SELF_HOOK FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
