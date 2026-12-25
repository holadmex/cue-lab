extends Node
## COACH's safeties must not hand the opponent an open pot. Whole frames, COACH against the hard computer on every
## board; after each safety COACH plays, COACH plans from the opponent's side: a pot it rates >= .6 is an open shot.
## A fixed number of COACH turns per board (not a time limit: second review R2-3 found the old 120 s cap never got past
## snooker on a busy machine), so every board's safeties and reply checks are exercised on any runner.
##   -- frames=N games=eight,nine,snooker,uk max_open=PCT plans=N (COACH turns per board)
func _ready() -> void:
	App.OFFLINE = true
	var frames := 3
	var games := ["snooker", "uk", "eight", "nine"]   # snooker first: it calls for the most safeties
	var max_open := 25   # % of safeties allowed to leave a makeable pot (some positions have no tight safety)
	var plans := 8   # COACH turns per board
	for a in OS.get_cmdline_user_args():
		if a.begins_with("frames="): frames = int(a.substr(7))
		if a.begins_with("games="): games = Array(a.substr(6).split(","))
		if a.begins_with("max_open="): max_open = int(a.substr(9))
		if a.begins_with("plans="): plans = int(a.substr(6))
	var safeties := 0
	var open := 0
	var fouls := 0
	var underrated := 0
	# Fixed leave (8-ball, opponent on solids): their only pot is the 1 off the top cushion, every direct line blocked.
	# COACH's estimate of the opponent's chances must see it (a 0 here once let a "safety" hand over a bank).
	Phys.set_table_profile("eight")
	var bcue := {"id": 0, "x": 139.19, "y": 91.92, "active": true}
	var bobjs := []
	for o in [[1, 143.68, 17.10], [9, 164.05, 101.13], [10, 213.99, 101.12], [11, 26.70, 51.72], [12, 206.41, 65.55], [13, 152.07, 11.98], [8, 168.0, 56.0]]:
		bobjs.append({"id": o[0], "x": o[1], "y": o[2], "active": true})
	var bm: Dictionary = Rules.create_match("hard", "eight", "human")
	bm.breaking = false
	bm.ballInHand = false
	bm.placement = null
	bm.turn = "cpu"
	bm.groups = {"human": "stripes", "cpu": "solids"}
	var bco := Coach.new()
	bco.S = {"game": "eight", "cue": bcue, "objects": bobjs}
	bco.M = bm
	bco.R = Phys.R
	bco.W = Phys.W
	bco.H = Phys.H
	var bank_est: float = await bco._reply_pot(bcue, bobjs, bm)
	print(("PASS" if bank_est >= .55 else "FAIL") + " the opponent's bank is counted in COACH's estimate (%.2f)" % bank_est)
	if bank_est < .55: underrated += 1
	for game in games:
		Phys.set_table_profile(game)
		var rr := RandomNumberGenerator.new()
		rr.seed = 5
		seed(77)
		var used := 0
		var game_safeties := safeties
		for f in frames:
			if used >= plans:
				break
			var rack: Dictionary = Rules.make_rack(game, func(): return rr.randf())
			var state := {"game": game, "cue": rack.cue, "objects": rack.objects}
			var m: Dictionary = Rules.create_match("hard", game, "cpu")
			# the opponent's strokes only set the boards up: the frames the safeties were reviewed on (round 53's
			# realistic pots sent the UK board elsewhere, and two safeties were left, under the three this needs)
			m.erase("realPots")
			var guard := 0
			while m.get("winner") == null and guard < 60 and used < plans:
				guard += 1
				var planner := Planner.new(func(): return rr.randf())
				var shot: Dictionary
				var plan := {}
				if m.turn == "human" and not m.breaking and not m.get("ballInHand", false):
					plan = await Coach.new().plan(state, m)
					used += 1
					shot = {"angle": plan.aim, "power": plan.power, "top": plan.get("top", 0.0), "side": plan.get("side", 0.0)} if plan.has("aim") else await planner.computer_shot(state, m)
				else:
					shot = await planner.computer_shot(state, m)
				if shot.get("cue") != null: state.cue = shot.cue
				var r: Dictionary = Phys.simulate(state.merged(shot, true).merged({"record": false}, true))
				var nx: Dictionary = Rules.resolve_shot(m, state.objects, r)
				if plan.get("kind") == "safety":
					safeties += 1
					if nx.get("foul"):
						fouls += 1
						print("FOUL %s frame %d: COACH's safety fouled: %s" % [game, f, nx.foul])
					elif nx.get("turn") == "cpu" and nx.get("winner") == null:
						var reply: Dictionary = await Coach.new().plan({"game": game, "cue": r.end[0], "objects": r.end.slice(1)}, nx.duplicate(true))
						if reply.get("kind") == "pot" and float(reply.get("rate", 0.0)) >= .6:
							open += 1
							# an open shot left is allowed when no tight safety exists, but COACH must have known (the card then
							# says "no fully safe shot"): its estimate may not be far below the shot it left (handoff 2026-12-15)
							if float(plan.get("opp", 0.0)) < float(reply.rate) - .25:
								underrated += 1
								print("UNDERRATED %s frame %d turn %d: COACH estimated %.2f, the opponent's %s rates %.2f" % [game, f, used, float(plan.get("opp", 0.0)), reply.get("mode"), float(reply.rate)])
							print("OPEN %s frame %d: safety on %s (est opp %.2f raw %.2f) left %s into pocket %s, rate %.2f, their shot %s, checked=%s" % [game, f, plan.get("id"), float(plan.get("opp", -1)), float(plan.get("raw_opp", -1)), reply.get("id"), reply.get("pocket"), float(reply.rate), reply.get("mode"), plan.get("checked")])
						else:
							print("TIGHT %s frame %d: safety on %s (est opp %.2f) -> opponent: %s" % [game, f, plan.get("id"), float(plan.get("opp", -1)), reply.get("kind")])
				state.cue = r.end[0]
				state.objects = r.end.slice(1)
				Rules.respot_after(nx, state.objects, state.cue)   # the game's own placement, every game
				if not state.cue.get("active", true):
					state.cue = {"x": Phys.W * .2, "y": Phys.H / 2, "id": 0, "active": true}
				nx.pushChoice = false
				nx.foulChoice = false
				m = nx
		print("%s: %d COACH turns, %d safeties" % [game, used, safeties - game_safeties])
	var pct := 100.0 * open / maxf(1, safeties)
	print("coach_safety safeties=%d open=%d (%.0f%%) fouls=%d underrated=%d" % [safeties, open, pct, fouls, underrated])
	var bad := fouls > 0 or underrated > 0 or pct > max_open or safeties < 3   # fewer than 3 safeties checked: the test proved nothing
	print("coach_safety failures %d" % (1 if bad else 0))
	get_tree().quit(1 if bad else 0)
