extends Node
## A ball against the cushion: COACH's green before the pull promised a pot that rattled in the jaws when the pull
## was a point or two off COACH's pace (owner 2026-12-24: "coach gold line guide which is close to the rail to pot on
## green check is misleading, the ball always end up giggling the pocket and never enters"). Probe: 5 of 52 such
## 8-ball pots missed 1-2 power points either side, none of 100 off the rail. Now, for a ball against the cushion:
##  - the green before the pull needs the pot to drop 2 points softer and firmer too (coach_ai.RAIL_PACE)
##  - COACH picks a pace that has that room when there is one near its own
##  - every green COACH's plan shows here drops in the real stroke at every half point within 2 of that pace (a
##    rail pot can drop at 28 and 30 and rattle at 29: second review F57-2)
##  - its check (up to 7 sims) is paced while the aim moves, in pool as in snooker; never while pulling (R58-1), in
##    snooker too
##   godot --headless --path cue-lab-godot res://tests/coach_rail_green.tscn
var fails := 0
var g: Node3D
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

const CASES := [{"name": "8-ball, the 4 frozen to the cushion, a ball firmer rattles in the jaws", "game": "eight", "cue": {"id": 0, "x": 198.42561340332, "y": 31.6884880065918, "active": true}, "objects": [{"id": 4, "x": 220.479461669922, "y": 81.4746780395508, "active": true}, {"id": 15, "x": 133.06721496582, "y": 98.3831787109375, "active": true}, {"id": 6, "x": 97.9970703125, "y": 85.9635543823242, "active": true}, {"id": 3, "x": 42.0325393676758, "y": 102.093536376953, "active": true}, {"id": 8, "x": 168.058227539062, "y": 61.2032623291016, "active": true}], "plan": {"aim": 62.5458870395125, "id": 4, "mode": "direct", "pocket": 5, "pot": 4, "power": 27.0, "side": 0.0, "top": 2.0, "width": 0.240000000000038}}, {"name": "8-ball, the 6 on the cushion, a point softer stops short", "game": "eight", "cue": {"id": 0, "x": 14.8778781890869, "y": 22.1004981994629, "active": true}, "objects": [{"id": 6, "x": 62.2916412353516, "y": 3.17178463935852, "active": true}, {"id": 13, "x": 105.383697509766, "y": 24.688159942627, "active": true}, {"id": 3, "x": 127.168098449707, "y": 26.2133331298828, "active": true}, {"id": 4, "x": 160.121765136719, "y": 25.5877685546875, "active": true}, {"id": 8, "x": 200.628402709961, "y": 40.0666389465332, "active": true}], "plan": {"aim": -24.5180707839095, "id": 6, "mode": "direct", "pocket": 2, "pot": 6, "power": 21.0, "side": -1.0, "top": 0.0, "width": 0.0799999999999983}}, {"name": "snooker, a red on the cushion, a point firmer rattles in the jaws", "game": "snooker", "cue": {"id": 0, "x": 69.7138366699219, "y": 139.366256713867, "active": true}, "objects": [{"id": 1, "x": 3.75234198570251, "y": 43.8970909118652, "active": true}, {"id": 2, "x": 137.242065429688, "y": 114.972053527832, "active": true}, {"id": 3, "x": 129.468948364258, "y": 135.850769042969, "active": true}, {"id": 16, "x": 92.3161544799805, "y": 139.687423706055, "active": true}, {"id": 17, "x": 256.866821289062, "y": 156.724090576172, "active": true}], "plan": {"aim": -126.974318293495, "id": 1, "mode": "direct", "pocket": 0, "pot": 1, "power": 52.0, "side": 0.0, "top": -1.1, "width": 0.259999999999948}}, {"name": "8-ball, the 2 on the cushion, a bank that dropped at 28 and 30 and rattled at 29 (second review F57-2)", "game": "eight", "cue": {"id": 0, "x": 79.2941131591797, "y": 38.110179901123, "active": true}, "objects": [{"id": 2, "x": 72.0584716796875, "y": 108.631363382578, "active": true}, {"id": 8, "x": 17.1449165344238, "y": 17.2309417724609, "active": true}, {"id": 12, "x": 54.0858993530273, "y": 59.8504447937012, "active": true}], "pot": 2}]

func _green(p: Dictionary, pw: float, charging := false) -> bool:
	g.angle = float(p.aim)
	g.top = float(p.top)
	g.side = float(p.side)
	g.charging = charging
	g.power = pw
	g.drag = null
	g.ai.plan = p
	g.ai.plan_for = g.ai.key()
	g.ai._cache = {"k": ""}
	g.ai._margin_memo = {}
	return g.ai.verified(p)

static func _near_rail(objects: Array, id: int) -> bool:
	for b in objects:
		if int(b.id) == id:
			return minf(minf(float(b.x), Phys.W - float(b.x)), minf(float(b.y), Phys.H - float(b.y))) - Phys.R <= 0.3 * Phys.R
	return false

## The stroke as the game plays it (game.gd: record, packed): does the ball drop and the white stay up?
func _drops(p: Dictionary, pw: float) -> bool:
	g.angle = float(p.aim)
	var r: Dictionary = Phys.simulate(g._current(pw, null, false).merged({"record": true, "top": float(p.top), "side": float(p.side)}, true))
	var b = Coach._find(r.end, int(p.pot))
	return b != null and b.get("active", true) == false and r.end[0].get("active", true) != false

func _ready() -> void:
	App.OFFLINE = true
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	for c in CASES:
		g.new_game(c.game, "practice")
		await get_tree().create_timer(0.3).timeout
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
			g.faceoff_view.finish()
		g.set_process(false)
		Phys.set_table_profile(c.game)
		var objs: Array = c.objects.duplicate(true)
		var cue: Dictionary = c.cue.duplicate()
		g.cue = cue
		g.objects = objs
		g.free_table = false
		var m: Dictionary = Rules.create_match("hard", c.game, "cpu")
		m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
		if c.game == "eight":
			m.groups = {"human": "solids", "cpu": "stripes"}
		else:
			m.phase = "red"
		g.match_state = m
		g.ai.on = true
		check(_near_rail(objs, int(c.plan.pot) if c.has("plan") else int(c.pot)), "%s: the ball is against the cushion" % c.name)
		var co := Coach.new()
		var shown: Dictionary = await co.plan({"game": c.game, "cue": cue, "objects": objs, "free_table": false}, m, true)
		if shown.get("kind") == "pot" and shown.get("pot") != null and _green(shown, float(shown.power)):
			var miss := []
			for k in range(-4, 5):
				if not _drops(shown, float(shown.power) + k * 0.5):
					miss.append(k * 0.5)
			check(miss.is_empty(), "%s: COACH's own line here is green before the pull and drops at every half point within 2 of its pace %.0f (pot %s; misses at %s)" % [c.name, float(shown.power), shown.pot, miss])
			if c.game != "snooker":
				# its check costs up to 7 sims, so in pool too it is paced while the aim moves: right after a check, an
				# aim 3 degrees off is gold without a new check, one inside the checked hair keeps its green
				g.drag = "aim"
				g.ai._verify_ms = Time.get_ticks_msec()
				var n0: int = g.ai.verify_sims
				g.angle = float(shown.aim) + 3.0
				var off3: bool = g.ai.verified(shown)
				var stale3: bool = g.ai.stale
				g.angle = float(shown.aim) + 0.005
				var near: bool = g.ai.verified(shown)
				check(not off3 and stale3 and near and g.ai.verify_sims == n0,
					"%s: dragging the aim, the rail pot's check is paced (3 degrees off gold %s, a hair off green %s, %d new sims)" % [c.name, not off3, near, g.ai.verify_sims - n0])
				g.drag = null
				# pulling, every frame is a fresh check: a held green could cover a pace between the checked ones where
				# the ball rattles, the pace the stroke is then played at (first review R58-1)
				_green(shown, float(shown.power), true)
				g.ai._verify_ms = Time.get_ticks_msec()
				var n1: int = g.ai.verify_sims
				g.power = float(shown.power) + 0.7
				var pulled: bool = g.ai.verified(shown)
				check(g.ai.verify_sims > n1 and not g.ai.stale and (not pulled or _drops(shown, g.power)),
					"%s: pulling, a pace 0.7 on is checked afresh, not held (%d new sims, green %s)" % [c.name, g.ai.verify_sims - n1, pulled])
				# the same with the aim drag still set: a finger lift swallowed by the "Leave this match?" pop-up leaves it
				# (second review F58-1)
				g.drag = "aim"
				g.ai._verify_ms = Time.get_ticks_msec()
				var n2: int = g.ai.verify_sims
				g.power = float(shown.power) - 0.7
				var pulled2: bool = g.ai.verified(shown)
				check(g.ai.verify_sims > n2 and not g.ai.stale and (not pulled2 or _drops(shown, g.power)),
					"%s: pulling with the aim drag left set, a pace 0.7 off is checked afresh too (%d new sims, green %s)" % [c.name, g.ai.verify_sims - n2, pulled2])
				g.drag = null
				g.charging = false
		else:
			print("INFO %s: COACH's plan here: %s pot %s, not green before the pull" % [c.name, shown.get("kind"), shown.get("pot")])
		if not c.has("plan"):
			continue
		var old: Dictionary = (c.plan as Dictionary).merged({"kind": "pot", "hit": c.plan.id, "finish": null}, true)
		var pw0 := float(old.power)
		var off := []
		for dp in [-2.0, -1.0, 1.0, 2.0]:
			if not _drops(old, pw0 + dp):
				off.append(dp)
		check(_drops(old, pw0) and off.size() > 0, "%s: the old line drops at COACH's pace %.0f, not at %s" % [c.name, pw0, off])
		check(not _green(old, pw0), "%s: before the pull that line is no longer green" % c.name)
		# pulling a rail pot is never paced, snooker included (2026-12-24 probe: held pull greens on a red against the
		# cushion covered paces the stroke misses): right after a check, a pace 0.7 on is checked afresh
		_green(old, pw0, true)
		g.drag = null
		g.ai._verify_ms = Time.get_ticks_msec()
		var n3: int = g.ai.verify_sims
		g.power = pw0 + 0.7
		var g3: bool = g.ai.verified(old)
		check(g.ai.verify_sims > n3 and not g.ai.stale and (not g3 or _drops(old, g.power)),
			"%s: pulling the old line, a pace 0.7 on is checked afresh, not held (%d new sims, green %s)" % [c.name, g.ai.verify_sims - n3, g3])
		# and with the aim drag left set (a pop-up swallowed the finger lift: first review R59-2)
		g.drag = "aim"
		g.ai._verify_ms = Time.get_ticks_msec()
		var n4: int = g.ai.verify_sims
		g.power = pw0 - 0.7
		var g4: bool = g.ai.verified(old)
		check(g.ai.verify_sims > n4 and not g.ai.stale and (not g4 or _drops(old, g.power)),
			"%s: pulling the old line with the aim drag left set, a pace 0.7 off is checked afresh too (%d new sims, green %s)" % [c.name, g.ai.verify_sims - n4, g4])
		g.drag = null
		g.charging = false
		var now: Dictionary = await co._recentre(old)
		var pn := float(now.power)
		if _green(now.merged({"kind": "pot"}, true), pn):
			var miss2 := []
			for k in range(-4, 5):
				if not _drops(now, pn + k * 0.5):
					miss2.append(k * 0.5)
			check(miss2.is_empty(), "%s: centred again, its green drops at every half point within 2 of %.0f (misses at %s)" % [c.name, pn, miss2])
		else:
			print("INFO %s: no pace near COACH's has room; the line stays gold until the pull (power %.0f)" % [c.name, pn])
	print("COACH_RAIL_GREEN OK" if fails == 0 else "COACH_RAIL_GREEN FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)
