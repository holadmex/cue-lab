extends Node
## Full frames, Coach (human side) against Professional. Hooked leaves = the player kept the table and left
## themselves with no legal next pot (the planner's next stroke, played through the referee, fails); each one is split
## Coach / CPU and saved (state before, match, shot) for replay. A leave with a ball in the way of part of a target
## but a next pot that still goes in is counted apart as "partly blocked", not as a hook.
## Plan time per call is logged so dense snooker latency is visible. -- out=DIR (default user://)
const LeaveCheck = preload("res://tests/leave_check.gd")
var errors := 0
func _ready() -> void:
	App.OFFLINE = true
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	var repros := []
	seed(15122026)
	for game in ["eight", "uk", "nine", "snooker"]:
		Phys.set_table_profile(game)
		var rack: Dictionary = Rules.make_rack(game)
		var state := {"game":game, "cue":rack.cue, "objects":rack.objects}
		var m: Dictionary = Rules.create_match("hard", game, "human")
		var count := 0
		var fouls := 0
		var coaches := 0
		# by = who planned: coach (human side, Coach aim), human (human side, planner: breaks, ball in hand,
		# Coach had no aim), cpu (Professional)
		var hooks := {"coach": 0, "human": 0, "cpu": 0}   # no legal next pot from the leave (replayed)
		var partial := {"coach": 0, "human": 0, "cpu": 0}   # part of a target blocked, but the next pot still goes in
		var plan_ms := {"coach": [], "human": [], "cpu": []}
		while m.get("winner") == null and count < 100:
			var planner := Planner.new()
			planner.slice_ms = 8
			var shot: Dictionary
			var by := "human" if m.turn == "human" else "cpu"
			var before := {"cue": state.cue.duplicate(true), "objects": state.objects.duplicate(true), "match": m.duplicate(true)}
			var have := false
			if m.turn == "human" and not m.breaking and not m.get("ballInHand", false):
				var coach := Coach.new()
				coach.slice_ms = 8
				var t0 := Time.get_ticks_msec()
				var p: Dictionary = await coach.plan(state, m)
				plan_ms.coach.append(Time.get_ticks_msec() - t0)
				if p.has("aim"):
					shot = {"angle":p.aim, "power":p.power, "top":p.get("top",0), "side":p.get("side",0)}
					coaches += 1
					by = "coach"
					have = true
			if not have:
				var t1 := Time.get_ticks_msec()
				shot = await planner.computer_shot(state,m)
				plan_ms[by].append(Time.get_ticks_msec() - t1)
			if shot.get("cue") != null: state.cue = shot.cue
			var result: Dictionary = Phys.simulate(state.merged(shot,true).merged({"record":false},true))
			var mover: String = m.turn
			var next: Dictionary = Rules.resolve_shot(m,state.objects,result)
			fouls += 1 if next.get("foul") else 0
			state.cue = result.end[0]
			state.objects = result.end.slice(1)
			Rules.respot_after(next, state.objects, state.cue)   # the game's own placement (review 25 Dec §2: a 9-ball respot went to the snooker colour routine)
			if next.get("winner") == null and next.turn == mover and not next.get("foul"):
				# a ball in the way of part of a target is a warning; a hook is a leave with no legal next pot
				# (review 25 Dec §5: after the 3 and the 5 the leave was flagged, yet the 4 potted on replay)
				var lk: String = await LeaveCheck.kind(planner, game, state.cue, state.objects, next)
				if lk == "partial":
					partial[by] += 1
				elif lk == "hook":
					hooks[by] += 1
					repros.append({"game": game, "shot_no": count, "by": by, "mover": mover, "before": before,
						"shot": shot, "after": {"cue": state.cue, "objects": state.objects, "turn": next.turn}})
			next.pushChoice = false
			next.foulChoice = false
			if shot.get("planMiss",false): next.cpuMisses = int(next.get("cpuMisses",0)) + 1
			m = next
			count += 1
			if count % 10 == 0: print("GAMEPLAY ",game," shots=",count," remaining=",state.objects.filter(func(b):return b.get("active",true)).size()," fouls=",fouls," hooks=",hooks)
		var stat := func(a: Array) -> String:
			if a.is_empty(): return "-"
			var b := a.duplicate(); b.sort()
			return "median %d ms, max %d ms" % [b[b.size() / 2], b[-1]]
		print("GAMEPLAY RESULT ",game," shots=",count," winner=",m.get("winner")," coached=",coaches," fouls=",fouls,
			" hooks coach=",hooks.coach," human-planner=",hooks.human," cpu=",hooks.cpu,
			" partly blocked (next pot still made) coach=",partial.coach," human-planner=",partial.human," cpu=",partial.cpu,
			" | plan coach ",stat.call(plan_ms.coach)," | plan human ",stat.call(plan_ms.human)," | plan cpu ",stat.call(plan_ms.cpu))
	var f := FileAccess.open(out.path_join("hooked_leaves.json"), FileAccess.WRITE)
	if f != null and f.store_string(JSON.stringify(repros, " ", true, true)):
		print("GAMEPLAY saved ", repros.size(), " hooked-leave repro(s) to ", out.path_join("hooked_leaves.json"))
	else:
		push_error("could not write " + out.path_join("hooked_leaves.json"))
		errors += 1
	get_tree().quit(errors)
