extends Node
## Coach planning time on fixed positions (seeded frames, Coach vs Professional) and the shot it chooses, so a
## speed-up can be checked for changed decisions. -- games=snooker,eight  plans=N  out=FILE (json of choices)
func _ready() -> void:
	App.OFFLINE = true
	var games := ["snooker"]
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
			var shot: Dictionary
			if m.turn == "human" and not m.breaking and not m.get("ballInHand", false):
				var coach := Coach.new()
				coach.use_cache = cache
				if budget >= 0:
					coach.leave_budget = budget
				if legacy:
					coach.leave_seeds = 10
					coach.leave_budget = 1 << 30
				var t0 := Time.get_ticks_msec()
				var p: Dictionary = await coach.plan(state, m)
				var ms := Time.get_ticks_msec() - t0
				times.append(ms)
				# the follow-up checks stay inside their budget (one check may finish past it: up to 3 strokes x seeds)
				if int(coach.prof.get("leave", 0)) > coach.leave_budget + coach.leave_seeds * 3:
					print("FAIL follow-up checks ran past the budget: ", coach.prof.get("leave", 0))
					failures += 1
				log.append({"game": game, "n": times.size(), "ms": ms, "kind": p.get("kind"), "id": p.get("id"), "pocket": p.get("pocket"),
					"aim": snappedf(float(p.get("aim", 0.0)), 0.01), "power": p.get("power"), "sims": p.get("sims")})
				print("BENCH %s #%d %d ms kind=%s id=%s pocket=%s sims=%s leave=%s prof=%s" % [game, times.size(), ms, p.get("kind"), p.get("id"), p.get("pocket"), p.get("sims"), coach.prof.get("leave", 0), str(coach.prof)])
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
