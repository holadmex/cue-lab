extends Node
## Coach planning time on fixed positions (seeded frames, Coach vs Professional) and the shot it chooses, so a
## speed-up can be checked for changed decisions. -- games=snooker,eight  plans=N  out=FILE (json of choices)

## Counts every simulation COACH makes, by the function that asked for it, outside COACH's own counters (round 20:
## every caller but the plan's own strokes, the safety sweep and the route checks is a follow-up check, so a new
## follow-up that skips _follow_sim is caught too; get_stack() on every simulation makes the timings a little slower).
## prof.leave showed 72 follow-up simulations where 264 ran; the nearby-aim checks were not in it).
class CountingSim extends RefCounted:
	var inner: RefCounted
	var follow := 0   # a leave's next shot and its nearby aims, the opponent's reply pots
	func simulate(o: Dictionary) -> Dictionary:
		var st := get_stack()
		if st.size() > 1 and not (st[1].function in ["_sim", "_sweep", "_sim_from"]):
			follow += 1
		return inner.simulate(o)
	func eval_position(o: Dictionary):
		return inner.eval_position(o)
func _ready() -> void:
	App.OFFLINE = true
	var games := ["snooker", "eight"]   # round 28: the 8-ball positions too (release probe: snooker only)
	var plans := 8
	var out := ""
	var cache := true
	var budget := -1
	var legacy := false   # the old unbounded follow-up checks (10 seeds, no budget)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("games="): games = Array(a.substr(6).split(","))
		if a.begins_with("plans="): plans = int(a.substr(6))
		if a.begins_with("out="): out = a.substr(4)
		if a == "cache=0": cache = false
		if a == "legacy": legacy = true
		if a.begins_with("budget="): budget = int(a.substr(7))
	var log := []
	var failures := 0
	for game in games:
		seed(4242)
		Phys.set_table_profile(game)
		var rack: Dictionary = Rules.make_rack(game)
		var state := {"game": game, "cue": rack.cue, "objects": rack.objects}
		var m: Dictionary = Rules.create_match("hard", game, "cpu")
		var times := []
		var keeps := 0
		var fouls := 0
		var guard := 0
		var rr := RandomNumberGenerator.new()
		rr.seed = 99   # the computer's choices too, so every run sees the same positions
		while times.size() < plans and m.get("winner") == null and guard < 80:
			guard += 1
			var planner := Planner.new(func(): return rr.randf())
			planner.clock = false   # the computer's turns without wall-clock limits: the same positions on any machine
			var shot: Dictionary
			if m.turn == "human" and not m.breaking and not m.get("ballInHand", false):
				var coach := Coach.new()
				coach.use_cache = cache
				if budget >= 0:
					coach.leave_budget = budget
				if legacy:
					coach.leave_seeds = 10
					coach.leave_budget = 1 << 30
				var counting := CountingSim.new()
				if coach.sim != null:
					counting.inner = coach.sim
					coach.sim = counting
				var t0 := Time.get_ticks_msec()
				var p: Dictionary = await coach.plan(state, m)
				var ms := Time.get_ticks_msec() - t0
				times.append(ms)
				# every follow-up simulation is counted, and none runs past its budget: the pot plan's follow-up budget plus
				# the pick's re-check allowance; the safety checks' reply budget (round 20)
				var leave := int(coach.prof.get("leave", 0))
				var reply := int(coach.prof.get("reply", 0))
				if counting.inner == null:
					print("FAIL no native simulator: the follow-up simulations cannot be counted outside COACH")
					failures += 1
				elif counting.follow != leave + reply:
					print("FAIL follow-up simulations counted %d (leave %d + reply %d), %d ran" % [leave + reply, leave, reply, counting.follow])
					failures += 1
				# the pot plan's own checks within the budget (only the pick's re-checks may go past it, by their allowance)
				var own := int(coach.prof.get("leave_pick", leave))
				if own > coach.leave_budget:
					print("FAIL follow-up checks before the re-checks ran past the budget: %d > %d" % [own, coach.leave_budget])
					failures += 1
				if leave > coach.leave_budget + coach.recheck_sims():
					print("FAIL follow-up checks ran past the budget: %d > %d + %d" % [leave, coach.leave_budget, coach.recheck_sims()])
					failures += 1
				if reply > Coach.REPLY_BUDGET:
					print("FAIL safety reply checks ran past their budget: %d > %d" % [reply, Coach.REPLY_BUDGET])
					failures += 1
				log.append({"game": game, "n": times.size(), "ms": ms, "kind": p.get("kind"), "id": p.get("id"), "pocket": p.get("pocket"),
					"aim": snappedf(float(p.get("aim", 0.0)), 0.01), "power": p.get("power"), "sims": p.get("sims")})
				print("BENCH %s #%d %d ms kind=%s id=%s pocket=%s sims=%s leave=%s reply=%s ran=%d prof=%s" % [game, times.size(), ms, p.get("kind"), p.get("id"), p.get("pocket"), p.get("sims"), coach.prof.get("leave", 0), coach.prof.get("reply", 0), counting.follow, str(coach.prof)])
				if p.has("aim"):
					shot = {"angle": p.aim, "power": p.power, "top": p.get("top", 0), "side": p.get("side", 0)}
				else:
					shot = await planner.computer_shot(state, m)
			else:
				shot = await planner.computer_shot(state, m)
			if shot.get("cue") != null: state.cue = shot.cue
			var result: Dictionary = Phys.simulate(state.merged(shot, true).merged({"record": false}, true))
			var mover: String = m.turn
			var next: Dictionary = Rules.resolve_shot(m, state.objects, result)
			if mover == "human" and log.size() and log[-1].get("n") == times.size() and not log[-1].has("kept"):
				log[-1].kept = next.get("turn") == "human" and not next.get("foul")
				log[-1].foul = next.get("foul") != null and next.get("foul") != false
				keeps += 1 if log[-1].kept else 0
				fouls += 1 if log[-1].foul else 0
			state.cue = result.end[0]
			state.objects = result.end.slice(1)
			if next.get("respot", []).size(): Rules.respot_colours(state.objects, next.respot, state.cue)
			if not state.cue.get("active", true):
				state.cue = {"x": Phys.W * .2, "y": Phys.H / 2, "id": 0, "active": true}
			next.pushChoice = false
			next.foulChoice = false
			if shot.get("planMiss", false): next.cpuMisses = int(next.get("cpuMisses", 0)) + 1
			m = next
		var s := times.duplicate(); s.sort()
		if s.size(): print("BENCH %s plans=%d median=%d ms max=%d ms total=%d ms kept=%d fouls=%d" % [game, s.size(), s[s.size() / 2], s[-1], s.reduce(func(a, b): return a + b, 0), keeps, fouls])
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string(JSON.stringify(log, " "))
	print("coach_bench failures ", failures)
	get_tree().quit(1 if failures else 0)
