extends Node
## COACH's simulation budgets (release probe 2026-12-17: "add tests for near-aim probes, direct-call paths, safety-to-pot
## fallback, cache hits and cancellation"; round 28). Every check counted where it ran, stopped at its budget, honest
## about a check cut short, answered once per plan from the cache, nothing more after a cancel, the same plan twice,
## and the safety-then-pot decisions on their own budgets. A seeded table: the same checks every run.
## godot --headless --path . res://tests/coach_budget.tscn
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

## Counts every simulation COACH asks the native simulator for; can cancel the plan inside its Nth follow-up check.
class CountingSim extends RefCounted:
	var inner: RefCounted
	var coach: RefCounted
	var calls := 0
	var follow := 0          # follow-up simulations: every caller but the plan's own strokes, sweeps and route checks
	var through := 0         # those that came through _follow_sim (where the budgets and prof count them)
	var stop_at := -1        # cancel (coach.stop) inside this follow-up simulation
	var at_stop := {}
	var first_reply := -1    # the follow-up count when the first reply check ran
	func simulate(o: Dictionary) -> Dictionary:
		calls += 1
		var st := get_stack()
		if first_reply < 0 and int(coach.prof.get("reply", 0)) > 0:
			first_reply = follow
		var r: Dictionary = inner.simulate(o)
		if st.size() > 1 and not (st[1].function in ["_sim", "_sweep", "_sim_from"]):
			follow += 1   # as coach_bench: a new follow-up check that skips _follow_sim is caught (second review R1)
			if st[1].function == "_follow_sim":
				through += 1
			if follow == stop_at:
				coach.stop = true
				at_stop = {"calls": calls, "cache": coach._leave_cache.size(), "in_leave": st.any(func(f): return f.function == "_verified_leave"),
					"in_reply": coach._reply_sims > 0}
		return r
	func eval_position(o: Dictionary):
		return inner.eval_position(o)

## The safety-then-pot decisions are rare on real tables (pot rates come in tenths and only exactly .2 reaches them):
## this COACH rates every pot .2 and sees every safety's leave as given (opp), with real physics for the rest.
class FallbackCoach extends Coach:
	var opp_seen := 0.0
	var replies := -1.0      # >= 0: the opponent's real reply checks replaced by this
	func _rate_of(t: Dictionary) -> float:
		await super(t)
		t.rate = .2
		return .2
	func _nn_eval(cf: Dictionary, end_objs: Array, my_ids: Array, opp_ids: Array = []) -> Dictionary:
		return {}
	func _ease(cue: Dictionary, ids: Array, balls: Array, snk: bool, only = null, opp := false) -> Dictionary:
		if opp:
			return {"e": opp_seen, "info": null}
		return super(cue, ids, balls, snk, only, opp)
	func _verified_leave_run(c: Dictionary, balls: Array, m: Dictionary, max_seeds := -1, limit := -1, reply := false, abort_above := 1.1) -> Dictionary:
		if reply and replies >= 0.0:
			return {"e": replies, "info": null}
		return await super(c, balls, m, max_seeds, limit, reply, abort_above)
	func _reply_pot(c: Dictionary, balls: Array, m: Dictionary, abort_above := 1.0, max_sims := -1) -> float:
		if replies >= 0.0:
			return replies
		return await super(c, balls, m, abort_above, max_sims)

func _table() -> Dictionary:
	# 8-ball, open table, the player to shoot: the 15 balls spread on a grid, so there are pots and leaves to check
	Phys.set_table_profile("eight")
	var rack: Dictionary = Rules.make_rack("eight")
	var objs := []
	var k := 0
	for b in rack.objects:
		var o: Dictionary = b.duplicate()
		var col := k % 5
		var row := k / 5
		o.x = Phys.W * (0.30 + 0.13 * col) + (row % 2) * Phys.W * 0.04
		o.y = Phys.H * (0.22 + 0.28 * row)
		o.active = true
		objs.append(o)
		k += 1
	return {"game": "eight", "cue": {"id": 0, "x": Phys.W * 0.15, "y": Phys.H * 0.5, "active": true}, "objects": objs}

func _match() -> Dictionary:
	var m: Dictionary = Rules.create_match("hard", "eight", "cpu")
	m.breaking = false
	m.turn = "human"
	m.ballInHand = false
	return m

func _counting(c: Coach) -> CountingSim:
	var counting := CountingSim.new()
	counting.inner = c.sim
	counting.coach = c
	c.sim = counting
	return counting

## A COACH that has planned the table once (its state set up), with the counting simulator and fresh counters:
## planned once, then reset for each part.
var _prepared: Array = []
func _ready_coach(state: Dictionary, m: Dictionary) -> Array:
	if _prepared.is_empty():
		var c0 := Coach.new()
		var counting0 := _counting(c0)
		await _fresh_plan(c0, state, m)
		_prepared = [c0, counting0]
	var c: Coach = _prepared[0]
	c.use_cache = true
	c._leave_sims = 0
	c._reply_sims = 0
	c._leave_cache = {}
	c.prof = {}
	_prepared[1].calls = 0
	return _prepared

## A plan from a clean start: the same random numbers and no sweeps from earlier plans (Coach._sweep_cache is shared).
func _fresh_plan(c: Coach, state: Dictionary, m: Dictionary) -> Dictionary:
	seed(2812)
	Coach._sweep_cache = {}
	return await c.plan(state, m)

func _ready() -> void:
	App.OFFLINE = true
	if not ClassDB.class_exists("CueSim"):
		check(false, "the native simulator is there (the counts need it)")
		get_tree().quit(1)
		return
	seed(2812)   # the rack's groups and the match: the same table every run
	var state := _table()
	var m := _match()
	await _cut_mid_check(state, m)
	await _honest_when_cut(state, m)
	await _reply_path(state, m)
	await _cache(state, m)
	await _cancel_exact(state, m)
	await _cancel_sliced(state, m)
	await _same_twice(state, m)
	await _small_budgets(state, m)
	await _fallback(state, m)
	print("coach_budget failures=%d" % fails)
	get_tree().quit(1 if fails else 0)

## A leave check called directly with a limit: it stops at exactly that many simulations, nearby-aim probes included,
## says it was cut, and every simulation it ran is in prof.leave and the follow-up budget's count.
func _cut_mid_check(state: Dictionary, m: Dictionary) -> void:
	var rc := await _ready_coach(state, m)
	var c: Coach = rc[0]
	var counting: CountingSim = rc[1]
	var full := await c._verified_leave_run(state.cue, state.objects, m)
	var whole: int = counting.calls
	check(whole > 7 and full.get("info") != null and int(c.prof.get("leave", 0)) == whole and c._leave_sims == whole and not full.get("cut", false),
		"a full leave check proves a next shot (so nearby aims ran): %d simulations, all counted (prof %s, budget count %d)" % [whole, c.prof.get("leave"), c._leave_sims])
	var bad := []
	for limit in range(1, whole):
		c._leave_sims = 0
		c.prof = {}
		counting.calls = 0
		var r := await c._verified_leave_run(state.cue, state.objects, m, -1, limit)
		if not (counting.calls == limit and int(c.prof.get("leave", 0)) == limit and c._leave_sims == limit and r.get("cut", false)):
			bad.append([limit, counting.calls, c.prof.get("leave"), r.get("cut", false)])
	check(bad.is_empty(), "every limit 1..%d: the check stops there, says it was cut, all counted %s" % [whole - 1, bad.slice(0, 3)])
	c._leave_sims = 0
	c.prof = {}
	counting.calls = 0
	var r0 := await c._verified_leave_run(state.cue, state.objects, m, -1, 0)
	check(counting.calls == 0 and c.prof.get("leave", 0) == 0 and r0.get("cut", false) and r0.get("info") == null,
		"a leave check with no budget left runs nothing and says it was cut (not a verified empty leave)")

## Cut short before any stroke potted, the leave is an estimate, never a verified one; out of budget, no check runs.
func _honest_when_cut(state: Dictionary, m: Dictionary) -> void:
	var rc := await _ready_coach(state, m)
	var c: Coach = rc[0]
	var counting: CountingSim = rc[1]
	c._leave_sims = c.leave_budget - 1   # room for one simulation: no stroke can pass its nearby-aim probes
	var v := await c._verified_leave(state.cue, state.objects, m)
	check(counting.calls == 1 and v.get("estimated", false), "cut after 1 simulation: the leave is marked an estimate (%d ran, %s)" % [counting.calls, v.keys()])
	c._leave_cache = {}
	counting.calls = 0
	c._leave_sims = c.leave_budget
	var v2 := await c._verified_leave(state.cue, state.objects, m)
	check(counting.calls == 0 and v2.get("estimated", false), "out of follow-up budget: no simulation, an estimate")

## The safety checks' reply runs count on their own budget, not the pot plan's follow-up budget, and stop at it.
func _reply_path(state: Dictionary, m: Dictionary) -> void:
	var rc := await _ready_coach(state, m)
	var c: Coach = rc[0]
	var counting: CountingSim = rc[1]
	var r := await c._verified_leave_run(state.cue, state.objects, m, 24, 10, true)
	check(counting.calls == 10 and int(c.prof.get("reply", 0)) == 10 and c._reply_sims == 10 and c.prof.get("leave", 0) == 0 and c._leave_sims == 0 and r.get("cut", false),
		"a reply check: counted in the reply budget only (%d ran, reply %s, leave %s)" % [counting.calls, c.prof.get("reply"), c.prof.get("leave")])
	c._reply_sims = 0
	c.prof = {}
	counting.calls = 0
	var rp := await c._reply_pot(state.cue, state.objects, m)
	var whole: int = counting.calls
	check(whole > 5 and int(c.prof.get("reply", 0)) == whole and c.prof.get("leave", 0) == 0,
		"the opponent's reply pots: every simulation in the reply count (%d ran, reply %s, %.2f)" % [whole, c.prof.get("reply"), rp])
	c._reply_sims = Coach.REPLY_BUDGET - 5
	c.prof = {}
	counting.calls = 0
	await c._reply_pot(state.cue, state.objects, m)
	check(counting.calls == 5 and c._reply_sims == Coach.REPLY_BUDGET, "5 left in the reply budget: the reply pots stop after 5 (%d ran)" % counting.calls)
	# cancelled anywhere in the reply pots (their straight, nearby-aim and cushion loops): not one simulation more
	var late := []
	for n in range(1, whole + 1, 3):
		c._reply_sims = 0
		c.prof = {}
		c.stop = false
		counting.calls = 0
		counting.follow = 0
		counting.stop_at = n
		counting.at_stop = {}
		await c._reply_pot(state.cue, state.objects, m)
		if counting.at_stop.is_empty() or counting.calls != int(counting.at_stop.calls):
			late.append([n, counting.calls - int(counting.at_stop.get("calls", 0))])
	c.stop = false
	counting.stop_at = -1
	check(late.is_empty(), "cancelled at every 3rd of the %d reply-pot simulations: nothing more simulated %s" % [whole, late.slice(0, 3)])

## The same leave asked twice in one plan is answered from the cache; with the cache off it is checked again.
func _cache(state: Dictionary, m: Dictionary) -> void:
	var rc := await _ready_coach(state, m)
	var c: Coach = rc[0]
	var counting: CountingSim = rc[1]
	var a := await c._verified_leave(state.cue, state.objects, m)
	var first: int = counting.calls
	var b := await c._verified_leave(state.cue, state.objects, m)
	check(first > 0 and counting.calls == first and c._leave_sims == first and a == b,
		"the same leave again: from the cache, no simulation, the same answer (%d, then %d)" % [first, counting.calls - first])
	c.use_cache = false
	c._leave_cache = {}
	c._leave_sims = 0
	counting.calls = 0
	await c._verified_leave(state.cue, state.objects, m)
	var once: int = counting.calls
	await c._verified_leave(state.cue, state.objects, m)
	check(once > 0 and counting.calls == 2 * once, "cache off: the same leave is checked again (%d, then %d)" % [once, counting.calls - once])
	# a whole plan with the cache off chooses the same shot
	var on := Coach.new()
	var off := Coach.new()
	off.use_cache = false
	var p_on: Dictionary = await _fresh_plan(on, state, m)
	_first_plan = [on, p_on]
	var p_off: Dictionary = await _fresh_plan(off, state, m)
	check(p_on.get("kind") == p_off.get("kind") and p_on.get("id") == p_off.get("id") and p_on.get("pocket") == p_off.get("pocket")
		and absf(float(p_on.get("aim", 0.0)) - float(p_off.get("aim", 0.0))) < 0.01 and int(p_off.get("sims", 0)) > int(p_on.get("sims", 0)),
		"cache off, the same shot with more simulations (%s %s/%s, %s sims with the cache, %s without)" % [p_on.get("kind"), p_on.get("id"), p_off.get("id"), p_on.get("sims"), p_off.get("sims")])

## Cancelled (stop, as COACH's button off or a new turn does) inside the Nth follow-up simulation of a plan: not one
## simulation more, and the leave being checked is not kept in the cache. No clock: the stop lands at an exact point.
func _cancel_exact(state: Dictionary, m: Dictionary) -> void:
	var in_leave := 0
	for n in [1, 2, 3, 5, 8, 13, 21, 34]:
		var c := Coach.new()
		var counting := _counting(c)
		counting.stop_at = n
		await _fresh_plan(c, state, m)
		if counting.at_stop.is_empty():
			check(false, "cancel at follow-up simulation %d: the plan got that far (%d)" % [n, counting.follow])
			continue
		var more: int = counting.calls - int(counting.at_stop.calls)
		var cached: int = c._leave_cache.size() - int(counting.at_stop.cache)
		in_leave += 1 if counting.at_stop.in_leave else 0
		check(more == 0 and cached == 0, "cancel inside follow-up simulation %d (%s): nothing simulated after it (%d), nothing cached (%d)"
			% [n, "a leave check" if counting.at_stop.in_leave else "a pick re-check", more, cached])
	check(in_leave >= 1, "the cancels landed inside leave checks (%d of 8): the cache rule was tested" % in_leave)

func _plan_into(c: Coach, state: Dictionary, m: Dictionary, out: Dictionary) -> void:
	out.p = await _fresh_plan(c, state, m)

## As in the game, in time slices: a cancel between frames ends the plan at once.
func _cancel_sliced(state: Dictionary, m: Dictionary) -> void:
	var c := Coach.new()
	c.slice_ms = 8
	var counting := _counting(c)
	var out := {}
	_plan_into(c, state, m, out)
	var guard := 0
	while not out.has("p") and int(c.prof.get("leave", 0)) < 12 and guard < 3000:
		await get_tree().process_frame
		guard += 1
	check(not out.has("p") and int(c.prof.get("leave", 0)) >= 12, "a sliced plan is in its leave checks when cancelled (%s)" % c.prof.get("leave"))
	c.stop = true
	var at_stop: int = counting.calls
	guard = 0
	while not out.has("p") and guard < 10:
		await get_tree().process_frame
		guard += 1
	check(out.has("p") and counting.calls == at_stop, "a cancelled sliced plan ends within a frame or two (%d), nothing more simulated (%d)" % [guard, counting.calls - at_stop])

## The same table planned twice from a clean start: the same shot and the same simulations.
var _first_plan: Array = []
func _same_twice(state: Dictionary, m: Dictionary) -> void:
	var a: Coach = _first_plan[0]
	var pa: Dictionary = _first_plan[1]
	var b := Coach.new()
	var pb: Dictionary = await _fresh_plan(b, state, m)
	check(pa.get("kind") == pb.get("kind") and pa.get("id") == pb.get("id") and pa.get("pocket") == pb.get("pocket")
		and absf(float(pa.get("aim", 0.0)) - float(pb.get("aim", 0.0))) < 0.001 and pa.get("power") == pb.get("power")
		and pa.get("sims") == pb.get("sims") and a.prof.get("leave") == b.prof.get("leave") and a.prof.get("reply") == b.prof.get("reply"),
		"the same table twice: the same plan and simulations (%s %s, %s/%s sims)" % [pa.get("kind"), pa.get("id"), pa.get("sims"), pb.get("sims")])

## Small follow-up budgets: the plan's own checks stay inside them, the pick's re-checks inside their allowance, and a
## next ball is called checked only with the stroke that proved it.
func _small_budgets(state: Dictionary, m: Dictionary) -> void:
	for lb in [0, 12]:
		var c := Coach.new()
		var counting := _counting(c)
		c.leave_budget = lb
		var p: Dictionary = await _fresh_plan(c, state, m)
		var leave := int(c.prof.get("leave", 0))
		var own := int(c.prof.get("leave_pick", leave))
		var honest: bool = not p.get("next_checked", false) or p.get("next_stroke") is Dictionary
		check(p.has("aim") and own <= lb and leave <= lb + c.recheck_sims() and counting.follow == leave + int(c.prof.get("reply", 0)) and honest,
			"follow-up budget %d: own checks %d, all %d (allowance %d), every one counted (%d), next ball checked=%s with its stroke=%s"
			% [lb, own, leave, lb + c.recheck_sims(), counting.follow, p.get("next_checked", false), p.get("next_stroke") is Dictionary])

## Safety, then pot: a loose safety is not played over a makeable pot; with no real safety the best pot is played and
## says so; a tight safety is played. The reply checks stay on their own budget throughout.
func _fallback(state: Dictionary, m: Dictionary) -> void:
	var cases := [
		["loose safety (the opponent sees .9): the .2 pot instead", .9, -1.0, "pot", false],
		["no real safety (reply pots .9): the hard pot, marked", .3, .9, "pot", true],
		["a tight safety (nothing for the opponent): the safety", 0.0, 0.0, "safety", false],
		["a fair safety (the opponent sees .3, no reply pots): the safety, not the .2 pot", .3, 0.0, "safety", false],
	]
	for cs in cases:
		var c := FallbackCoach.new()
		var counting := _counting(c)
		c.opp_seen = cs[1]
		c.replies = cs[2]
		var p: Dictionary = await _fresh_plan(c, state, m)
		var reply := int(c.prof.get("reply", 0))
		var ok: bool = p.get("kind") == cs[3] and p.get("hard", false) == cs[4] and reply <= Coach.REPLY_BUDGET \
			and counting.follow == int(c.prof.get("leave", 0)) + reply and (cs[3] != "safety" or p.get("checked", false))
		check(ok, "%s (%s, hard %s, reply %d, leave %s, counted %d)" % [cs[0], p.get("kind"), p.get("hard", false), reply, c.prof.get("leave", 0), counting.follow])
	# a safety looking fair (.3) with the real reply checks: they ran, on the reply budget, all counted
	var c2 := FallbackCoach.new()
	var counting2 := _counting(c2)
	c2.opp_seen = .3
	var p2: Dictionary = await _fresh_plan(c2, state, m)
	var reply2 := int(c2.prof.get("reply", 0))
	check(reply2 > 0 and reply2 <= Coach.REPLY_BUDGET and counting2.follow == int(c2.prof.get("leave", 0)) + reply2 and p2.get("kind") in ["pot", "safety"],
		"the safety reply checks with real physics: %d on the reply budget, all counted, then %s%s" % [reply2, p2.get("kind"), " (hard)" if p2.get("hard", false) else ""])
	# cancelled inside the first safety's reply checks: nothing more, and that safety does not come back marked checked
	var leave2: int = counting2.first_reply
	for k in [1, 4, 12]:
		var c3 := FallbackCoach.new()
		var counting3 := _counting(c3)
		c3.opp_seen = .3
		counting3.stop_at = leave2 + k
		var p3: Dictionary = await _fresh_plan(c3, state, m)
		var more: int = counting3.calls - int(counting3.at_stop.get("calls", -1000))
		check(not counting3.at_stop.is_empty() and counting3.at_stop.in_reply and more == 0 and p3.get("kind") == "safety" and not p3.get("checked", true),
			"cancel inside the reply checks (follow-up %d): nothing simulated after it (%d), no safety marked checked (%s, checked %s)"
			% [leave2 + k, more, p3.get("kind"), p3.get("checked", false)])
