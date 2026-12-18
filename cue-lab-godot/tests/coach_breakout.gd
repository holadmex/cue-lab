extends Node
## Handoff F2 (trapped-ball breakout), rack 9 of tests/coach_runout's break set: the 7 sits on the right cushion with
## the 13 above it and the 14 below, so no pocket can be reached from it, whatever solids are potted. COACH used to
## pot every easy solid and then play safety with the 7 still trapped. Now, while a solid is still there to come back
## to, it pots a ball and sends the white into the stripes to free the 7.
##   godot --headless --path . res://tests/coach_breakout.tscn
var fails := 0

const T0 := {6: [213.510477419324, 49.6056790366095], 10: [86.6764863915236, 94.5163186668178], 2: [213.553540533402, 21.3710340196831], 8: [174.630026167782, 32.1652811481554], 9: [188.395896189245, 24.0300347104828], 5: [203.13478812265, 22.2858701102264], 11: [197.11227828107, 39.0360235358174], 1: [178.150199128514, 100.596999152005], 3: [136.574009359504, 45.6532468773658], 12: [208.3916714323, 31.7621109918478], 13: [220.578146837432, 38.407936905688], 7: [219.450436722083, 46.3042139953446], 14: [220.423740628232, 104.251396295696]}
# the table two shots later (the 6 and the 2 potted by COACH's own strokes), where the breakout is played
const T2 := {10: [86.6764863915236, 94.5163186668178], 8: [123.367675690159, 93.9871828320172], 9: [188.395896189245, 24.0300347104828], 5: [174.177371936932, 47.5315844768649], 11: [197.11227828107, 39.0360235358174], 1: [178.150199128514, 100.596999152005], 3: [136.574009359504, 45.6532468773658], 12: [203.733799555035, 25.6760220801422], 13: [220.578146837432, 38.407936905688], 7: [219.450436722083, 46.3042139953446], 14: [220.423740628232, 104.251396295696]}
const CUE2 := [143.228080943785, 84.7325943704521]
# rack 26 of the same set, second shot: the 7 stuck (the 10, 14 and 6 round it), the breakout search runs but its
# strokes do not win. They must change nothing else: they once took the follow-up checks' budget and the pots polished
# for position, and COACH played a worse stroke on the 1 (and lost the rack).
const T26 := {15: [23.9950491343621, 55.2222227368154], 11: [220.104505451852, 11.5892822173796], 8: [174.717965143827, 32.3122994760611], 6: [214.16781558191, 28.036001390444], 10: [215.907710779241, 20.7608602115949], 1: [159.140360219937, 31.3011935225851], 12: [178.213729624576, 100.471799416356], 13: [98.6413309789158, 44.6243030740708], 7: [219.975326229196, 38.6911118895087], 14: [218.829497465068, 46.9011688091439], 2: [175.189435475591, 93.964714031669]}
const CUE26 := [137.440722216739, 42.7906482639639]
# a table from coach_runout's 8-ball break set (racks 0-19, found by a scratch sweep) where the breakout goes in front
# of three polished pots: the pick must still compare all three (Fable review R30-1: the third was dropped)
const T3P := {11: [196.348292256565, 81.4959667957092], 6: [47.6588255728876, 80.5565181695251], 10: [121.469072512288, 10.5640884066556], 9: [209.611619087701, 11.1211828441024], 8: [199.719442445262, 75.5655807391552], 13: [210.89127458484, 21.2199826686845], 7: [170.723476857496, 58.2975739592545], 15: [179.077917551433, 100.282406732894], 14: [97.7523661442795, 101.851897045385], 4: [180.792779461973, 23.5083399198955], 3: [217.778413206116, 41.3071815117889], 12: [219.86443268804, 48.9219702474489]}
const CUE3P := [188.824020253875, 29.4736442730433]
# Red & Yellow, break rack 7 of the 144-rack sweep: the 12 and the 3 hold the 5 on the right cushion. A breakout on
# the 6 wins; on its 45 stroke the aim window's middle no longer frees the 5, so re-centring must keep the checked aim
const TUK := {14: [26.3208648605044, 77.4536836902063], 3: [212.06571926035, 22.9858567431932], 8: [185.274238951047, 56.5277992946026], 10: [108.190328326455, 54.7010108766602], 15: [150.935678350559, 96.2608057864339], 7: [180.897219999009, 90.1413951325963], 6: [143.864003315837, 49.9859364907704], 13: [203.719642650063, 31.1914276013596], 12: [219.174850838365, 40.0382049181134], 5: [219.31118086218, 47.873562304519], 11: [216.995118823923, 73.3433236508488]}
const CUEUK := [157.204293723534, 18.8654301976204]

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

## A Coach for the checks outside a plan: the table's size and ball as plan() sets them.
func _coach(group: Array) -> Coach:
	var c := Coach.new()
	c.R = Phys.R
	c.W = Phys.W
	c.H = Phys.H
	c.group = group
	return c

func _objs(t: Dictionary, without := []) -> Array:
	var out := []
	for id in t:
		if not (int(id) in without):
			out.append({"id": int(id), "x": t[id][0], "y": t[id][1], "active": true})
	return out

func _match() -> Dictionary:
	var m: Dictionary = Rules.create_match("hard", "eight", "human")
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	m.turn = "human"
	m.groups = {"human": "solids", "cpu": "stripes"}
	return m

func _sim(state: Dictionary, s: Dictionary) -> Dictionary:
	return Phys.simulate(state.merged({"angle": s.aim, "power": s.power, "top": s.get("top", 0.0), "side": s.get("side", 0.0), "record": false}, true))

## Every breakout stroke valued for freeing, re-centred as the final pick does it: one that frees as developed must
## still free (review R30: the window's middle once sent the white away and left the ball held). freed as developed.
func _recentre_check(coach: Coach, state: Dictionary) -> Dictionary:
	var lost := []
	var n := 0
	for x in coach.break_log.filter(func(x): return float(x.get("freed_dev", 0.0)) > 0):
		var x2: Dictionary = x.merged({"freed": float(x.freed_dev)}, true)
		if coach._freed_value(_sim(state, x2).end) <= 0:
			continue
		n += 1
		var rc: Dictionary = await coach._recentre(x2)
		if coach._freed_value(_sim(state, rc).end) <= 0:
			lost.append("%s@%s pw%s aim %.2f -> %.2f" % [x.pot, x.pocket, x.power, x.aim, rc.aim])
	return {"lost": lost, "n": n}

func _ready() -> void:
	App.OFFLINE = true
	Phys.set_table_profile("eight")
	# 1. Stuck for good: only the stripes and the 8 count (the solids will be potted). The 13 and the 14 hold the 7.
	var c := _coach([1, 2, 3, 5, 6, 7])
	# (the 2 is too here: the 12 sits where the white must strike it for the corner, and the middle pocket is too flat)
	check(7 in c._stuck(_objs(T0)), "the 7 is stuck for good (stuck: %s)" % [c._stuck(_objs(T0))])
	check(not (7 in c._stuck(_objs(T0, [13]))), "with the 13 gone the 7 has a pocket again")
	check(7 in c._stuck(_objs(T0, [2, 3, 5, 6, 1])), "potting the other solids does not free it")
	var tied_by_mine := []   # tied up on this table, but only by my own balls: potting them frees it, no breakout needed
	for id in c.group:
		if c._tied_up(_objs(T0), [id]) > 0 and not (id in c._stuck(_objs(T0))):
			tied_by_mine.append(id)
	check(tied_by_mine.size() > 0, "a ball held only by my own balls is tied up but not stuck (%s)" % [tied_by_mine])
	check(c._tied_up(_objs(T0), c.group) > 1, "other solids are tied up only by solids: not stuck (tied %d)" % c._tied_up(_objs(T0), c.group))
	# 2. What freeing it is worth: in full with two or fewer other solids left (now or never), less while there are more
	# (the stripes may yet be moved off its lines in normal play)
	c.stuck0 = [7]
	var end2 := [{"id": 0, "x": 100.0, "y": 50.0, "active": true}] + _objs(T2, [13, 2, 6, 5])   # solids 1, 3 + the 7
	check(is_equal_approx(c._freed_value(end2), c.w_b), "freeing the 7 with 2 other solids left is worth w_b (%.3f)" % c._freed_value(end2))
	var end3 := [{"id": 0, "x": 100.0, "y": 50.0, "active": true}] + _objs(T2, [13, 2, 6])   # solids 1, 3, 5 + the 7
	check(is_equal_approx(c._freed_value(end3), c.w_b * .4), "with 3 other solids left it is worth less (%.3f)" % c._freed_value(end3))
	check(c._freed_value([{"id": 0, "x": 100.0, "y": 50.0, "active": true}] + _objs(T2)) == 0.0, "a table where the 7 is still held is worth nothing")
	# 3. On the table where it matters, COACH's plan frees the 7 and keeps the turn: replayed with the same physics
	var state := {"game": "eight", "cue": {"id": 0, "x": CUE2[0], "y": CUE2[1], "active": true}, "objects": _objs(T2), "free_table": false}
	var m := _match()
	var coach := Coach.new()
	var plan: Dictionary = await coach.plan(state, m)
	check(int(coach.prof.get("breakout", 0)) > 0, "the breakout search ran (%d simulations, budget %d)" % [int(coach.prof.get("breakout", 0)), Coach.BREAK_BUDGET])
	check(int(coach.prof.get("breakout", 0)) <= Coach.BREAK_BUDGET, "and kept to its budget")
	# the game's card waits a second longer for this fine plan (owner 2026-12-18: the search costs 0.5-0.8 s and the
	# 3 s wait was cutting the fine plan off): only where the search runs
	var AI := preload("res://scenes/game/coach_ai.gd")
	check(coach.break_gate and is_equal_approx(AI.polish_wait(coach), AI.POLISH_WAIT + 1.0) and is_equal_approx(AI.polish_wait(Coach.new()), AI.POLISH_WAIT),
		"the card waits %.1f s for a breakout plan, %.1f s for any other" % [AI.polish_wait(coach), AI.polish_wait(Coach.new())])
	check(int(coach.prof.get("breakout_plain_options", 0)) >= mini(3, int(coach.prof.get("breakout_polished", 0))),
		"beside the breakout the final pick still compares the polished pots, up to three (%s of %s)" % [coach.prof.get("breakout_plain_options"), coach.prof.get("breakout_polished")])
	check(plan.get("kind") == "pot" and plan.has("aim"), "COACH goes for a pot (kind=%s pot=%s@%s power=%s top=%s)" % [plan.get("kind"), plan.get("pot"), plan.get("pocket"), plan.get("power"), plan.get("top")])
	if plan.has("aim"):
		var r: Dictionary = Phys.simulate(state.merged({"angle": plan.aim, "power": plan.power, "top": plan.get("top", 0.0), "side": plan.get("side", 0.0), "record": false}, true))
		var v: Dictionary = Rules.resolve_shot(m, state.objects, r)
		check(not v.get("foul") and v.get("winner") == null and v.turn == "human", "the stroke pots legally and keeps the turn")
		var after := _coach([1, 3, 5, 7])
		var end_objs: Array = r.end.slice(1)
		check(not (7 in after._stuck(end_objs)), "and frees the 7 (7 at %s, 13 at %s, 14 at %s)" % [_at(end_objs, 7), _at(end_objs, 13), _at(end_objs, 14)])
		var solids_left := end_objs.filter(func(o): return o.get("active", true) and int(o.id) < 7).size()
		check(solids_left >= 1, "with a solid still there to come back to (%d)" % solids_left)
		# every breakout stroke that carries a value for freeing leaves a next ball (the insurance): one that frees the
		# 7 and leaves nothing is worth nothing for it
		var valued: Array = coach.break_log.filter(func(x): return float(x.get("freed_dev", 0.0)) > 0)
		check(valued.size() > 0 and valued.all(func(x): return float(x.ease) >= .2),
			"breakout strokes valued for freeing all leave a next ball (%s)" % [coach.break_log.map(func(x): return "%s@%s pw%s ease %.2f freed %.3f" % [x.pot, x.pocket, x.power, x.ease, x.freed_dev])])
		var unvalued: Array = coach.break_log.filter(func(x): return float(x.get("freed_dev", 0.0)) == 0)
		check(unvalued.all(func(x): return float(x.ease) < .2), "and the ones not valued are the ones that leave none")
		# re-centring a breakout's aim keeps the freeing (the window's middle can send the white elsewhere)
		var rc9: Dictionary = await _recentre_check(coach, state)
		check(rc9.lost.is_empty(), "re-centring a breakout's aim never loses the freeing (%d strokes, lost %s)" % [rc9.n, rc9.lost])
		# a breakout spreads balls by chance: it is worth only as often as a person's stroke (pace and tip a little
		# off) still pots and frees the 7, so the exact stroke cannot win on one lucky run
		var t := {"id": plan.pot, "hit": plan.pot, "pot": plan.pot, "pocket": plan.pocket, "mode": "direct", "aim": plan.aim, "power": plan.power,
			"top": plan.get("top", 0.0), "side": plan.get("side", 0.0), "finish": r.end[0], "score": 1.0, "cluster": 0.0, "freed": coach.w_b}
		await coach._robust(t)
		var replays := Coach.human_errors(t).size()
		# the score held .18 of freeing's worth (.4 after the checked-leave rerank, then .45 in _robust): that part
		# is scaled, the rest of the score is the replays' zone as for any stroke
		var want: float = 1.0 * .45 + float(t.zone) * .55 - .18 * (coach.w_b - float(t.freed))
		check(is_equal_approx(float(t.score), want), "the score loses only the scaled-away part (%.4f, want %.4f)" % [t.score, want])
		check(t.has("free_rate") and is_equal_approx(t.freed, coach.w_b * t.free_rate), "the replays scale what freeing is worth (%s of %d replays free it: %.3f)" % [t.get("free_rate"), replays, t.freed])
	# 4. A breakout search that does not win changes nothing: the same stroke with the search on and off, and the
	# pots' own follow-up checks keep their whole budget (the breakout's are counted apart)
	var st26 := {"game": "eight", "cue": {"id": 0, "x": CUE26[0], "y": CUE26[1], "active": true}, "objects": _objs(T26), "free_table": false}
	var on := Coach.new()
	var p_on: Dictionary = await on.plan(st26, _match())
	var off := Coach.new()
	off.break_on = false
	var p_off: Dictionary = await off.plan(st26, _match())
	var same := func(k): return str(p_on.get(k)) == str(p_off.get(k))
	check(int(on.prof.get("breakout", 0)) > 0 and int(off.prof.get("breakout", 0)) == 0, "rack 26: the search ran with it on (%d simulations) and not with it off" % int(on.prof.get("breakout", 0)))
	check(on.break_gate and not off.break_gate, "rack 26: the longer wait only with the search on")
	check(p_on.get("frees", false) or ["kind", "pot", "pocket", "aim", "power", "top", "side"].all(same),
		"rack 26: unless a breakout wins, the same stroke with the search on and off (on %s@%s %s/%s/%s, off %s@%s %s/%s/%s)" % [p_on.get("pot"), p_on.get("pocket"), p_on.get("power"), p_on.get("top"), p_on.get("side"), p_off.get("pot"), p_off.get("pocket"), p_off.get("power"), p_off.get("top"), p_off.get("side")])
	# (here the breakout's best does reach the final pick, where its leave is checked in full and it loses: those
	# re-checks come after leave_pick)
	check(int(on.prof.get("breakout_leave", 0)) > 0 and int(on.prof.get("breakout_leave", 0)) <= Coach.BREAK_LEAVE and on.prof.get("leave_pick") == off.prof.get("leave_pick"),
		"rack 26: the breakout's follow-up checks are its own (%s of %d); the pots' checks up to the pick are as without it (%s and %s)" % [on.prof.get("breakout_leave"), Coach.BREAK_LEAVE, on.prof.get("leave_pick"), off.prof.get("leave_pick")])
	check(int(on.prof.get("breakout_plain_options", 0)) >= mini(3, int(on.prof.get("breakout_polished", 0))),
		"rack 26: beside the breakout the pick compares the polished pots, up to three (%s of %s)" % [on.prof.get("breakout_plain_options"), on.prof.get("breakout_polished")])
	check(int(on.prof.get("breakout_pick", 0)) > 0 and not p_on.get("frees", false),
		"rack 26: the breakout reached the final pick and lost there on its checked leave (%s weighed; %s)" % [on.prof.get("breakout_pick"), on.pick_log])
	var c3 := Coach.new()
	await c3.plan({"game": "eight", "cue": {"id": 0, "x": CUE3P[0], "y": CUE3P[1], "active": true}, "objects": _objs(T3P), "free_table": false}, _match())
	check(int(c3.prof.get("breakout_polished", 0)) >= 3 and int(c3.prof.get("breakout_plain_options", 0)) >= 3,
		"a breakout in front of three polished pots: the pick compares all three beside it (%s of %s)" % [c3.prof.get("breakout_plain_options"), c3.prof.get("breakout_polished")])
	# the same re-centring check on the other two tables' breakout strokes
	var rc26: Dictionary = await _recentre_check(on, st26)
	var rc3: Dictionary = await _recentre_check(c3, {"game": "eight", "cue": {"id": 0, "x": CUE3P[0], "y": CUE3P[1], "active": true}, "objects": _objs(T3P), "free_table": false})
	check(rc26.n + rc3.n > 0 and rc26.lost.is_empty() and rc3.lost.is_empty(),
		"racks 26 and the three-pots table: re-centring never loses the freeing (%d strokes, lost %s %s)" % [rc26.n + rc3.n, rc26.lost, rc3.lost])
	# at the final pick freeing counts only with a next ball (leave over .3), as split does
	var pb := Coach.new()
	check(is_equal_approx(pb._pick_bonus({"split": .1, "freed": .25}, .5), .35) and pb._pick_bonus({"split": .1, "freed": .25}, .3) == 0.0
		and is_equal_approx(pb._pick_bonus({"freed": .2}, .9), .2),
		"the final pick adds freeing beside split, only with a next ball (%.3f, %.3f)" % [pb._pick_bonus({"split": .1, "freed": .25}, .5), pb._pick_bonus({"split": .1, "freed": .25}, .3)])
	# a breakout weighed below the polished best goes no further (only a winner reaches the final pick)
	var low := Coach.new()
	low.w_b = .005
	await low.plan(st26, _match())
	check(int(low.prof.get("breakout", 0)) > 0 and int(low.prof.get("breakout_pick", 0)) == 0, "rack 26 with freeing worth almost nothing: the search ran (%d) and no breakout reached the pick (%s)" % [int(low.prof.get("breakout", 0)), low.prof.get("breakout_pick", 0)])
	# 5. Only where it can matter (review R30-3: the search cost a quarter more simulations). Each table below passes
	# every other condition (a stuck ball, a pot to play), so only the condition named stops the search.
	# Four solids still open (the rack-9 table and a 4 in open space): freeing is worth little yet, no search
	var objs4: Array = _objs(T2) + [{"id": 4, "x": 60.0, "y": 56.0, "active": true}]
	var four := Coach.new()
	var p4: Dictionary = await four.plan({"game": "eight", "cue": {"id": 0, "x": CUE2[0], "y": CUE2[1], "active": true}, "objects": objs4, "free_table": false}, _match())
	check(int(four.prof.get("breakout", 0)) == 0 and four.stuck0 == [7] and four._open_mine(objs4) == 4 and p4.get("kind") == "pot",
		"four other solids open: no breakout search (stuck %s, open %d, %s)" % [four.stuck0, four._open_mine(objs4), p4.get("kind")])
	# An open table, where a ball freed now may become the opponent's. Every ball but the 8 is mine there, so only the
	# 8 can hold one: the 2 on the top cushion with the 8 against it, the 10 and the 5 to pot.
	var open_objs := [{"id": 2, "x": 20.0, "y": Phys.R, "active": true}, {"id": 8, "x": 20.0 + 2 * Phys.R, "y": Phys.R, "active": true},
		{"id": 10, "x": 150.0, "y": 60.0, "active": true}, {"id": 5, "x": 180.0, "y": 85.0, "active": true}]
	var open_m := _match()
	open_m.groups = null
	var open_c := Coach.new()
	var po: Dictionary = await open_c.plan({"game": "eight", "cue": {"id": 0, "x": 120.0, "y": 70.0, "active": true}, "objects": open_objs, "free_table": false}, open_m)
	check(int(open_c.prof.get("breakout", 0)) == 0 and open_c.stuck0 == [2] and open_c._open_mine(open_objs) <= Coach.BREAK_OPEN and po.get("kind") == "pot",
		"an open table: no breakout search (stuck %s, open %d, %s)" % [open_c.stuck0, open_c._open_mine(open_objs), po.get("kind")])
	# 6. Nothing stuck for good (the 13 and the 14 gone): no breakout search, the plan as before
	var plain := coach   # the rack-9 Coach again: its breakout flag from that plan must not carry over
	await plain.plan({"game": "eight", "cue": {"id": 0, "x": CUE2[0], "y": CUE2[1], "active": true}, "objects": _objs(T2, [13, 14]), "free_table": false}, _match())
	check(int(plain.prof.get("breakout", 0)) == 0, "no stuck ball: no breakout search")
	var AI2 := preload("res://scenes/game/coach_ai.gd")
	check([four, open_c, plain].all(func(x): return not x.break_gate and is_equal_approx(AI2.polish_wait(x), AI2.POLISH_WAIT)),
		"no search, no longer wait (four open %s, open table %s, nothing stuck %s)" % [four.break_gate, open_c.break_gate, plain.break_gate])
	# 7. Red & Yellow (the same rules in code): the search runs there too, and re-centring keeps the freeing on a table
	# where the window's middle loses it (the guard in _recentre; the 8-ball tables never needed it)
	Phys.set_table_profile("uk")
	var st_uk := {"game": "uk", "cue": {"id": 0, "x": CUEUK[0], "y": CUEUK[1], "active": true}, "objects": _objs(TUK), "free_table": false}
	var m_uk: Dictionary = Rules.create_match("hard", "uk", "human")
	m_uk.breaking = false
	m_uk.ballInHand = false
	m_uk.placement = null
	m_uk.turn = "human"
	m_uk.groups = {"human": "solids", "cpu": "stripes"}
	var uk := Coach.new()
	await uk.plan(st_uk, m_uk)
	check(int(uk.prof.get("breakout", 0)) > 0 and uk.stuck0 == [5], "red & yellow: the breakout search ran (%d simulations, stuck %s)" % [int(uk.prof.get("breakout", 0)), uk.stuck0])
	var rcuk: Dictionary = await _recentre_check(uk, st_uk)
	check(rcuk.n >= 2 and rcuk.lost.is_empty(), "red & yellow: re-centring never loses the freeing (%d strokes, lost %s)" % [rcuk.n, rcuk.lost])
	Phys.set_table_profile("eight")
	print("coach_breakout failures=%d" % fails)
	get_tree().quit(1 if fails else 0)

func _at(objs: Array, id: int) -> String:
	for o in objs:
		if int(o.id) == id:
			return "%.1f,%.1f%s" % [o.x, o.y, "" if o.get("active", true) else " (potted)"]
	return "?"
