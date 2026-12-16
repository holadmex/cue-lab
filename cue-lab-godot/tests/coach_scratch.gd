extends Node
## COACH must never suggest a stroke that pockets the white: random practice (free table) and match positions,
## each suggested stroke is played as given and at ±10 % power. -- n=N games=eight,nine,snooker
func _ready() -> void:
	App.OFFLINE = true
	var n := 30
	var games := ["eight", "nine", "snooker"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("n="): n = int(a.substr(2))
		if a.begins_with("games="): games = Array(a.substr(6).split(","))
	var fails := 0
	var near := 0
	var total := 0
	for game in games:
		Phys.set_table_profile(game)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for i in n:
			var rack: Dictionary = Rules.make_rack(game)
			var objs: Array = []
			var keep := rng.randi_range(2, 7)
			var placed: Array = []
			for o in rack.objects:
				if objs.size() >= keep and not (game == "eight" and int(o.id) == 8):
					continue
				var p := _spot(rng, placed)
				var b: Dictionary = o.duplicate()
				b.x = p.x; b.y = p.y
				objs.append(b); placed.append(p)
			var cp := _spot(rng, placed)
			var free := i % 2 == 0
			var state := {"game": game, "cue": {"x": cp.x, "y": cp.y, "id": 0, "active": true}, "objects": objs, "free_table": free}
			var m = null
			if not free:
				m = Rules.create_match("hard", game, "cpu")
				m.breaking = false
				m.ballInHand = false
				m.placement = null
				m.turn = "human"
			var coach := Coach.new()
			var plan: Dictionary = await coach.plan(state, m)
			if not plan.has("aim"):
				continue
			total += 1
			for k in [1.0, 0.9, 1.1]:
				var shot := {"angle": plan.aim, "power": minf(100.0, float(plan.power) * k), "top": plan.get("top", 0.0), "side": plan.get("side", 0.0)}
				var r: Dictionary = Phys.simulate(state.merged(shot, true).merged({"record": false}, true))
				if not r.end[0].get("active", true):
					if k == 1.0:
						fails += 1
						print("FAIL %s #%d %s %s scratches as suggested: kind=%s id=%s pocket=%s power=%s top=%s" % [game, i, "practice" if free else "match", JSON.stringify(state), plan.get("kind"), plan.get("id"), plan.get("pocket"), plan.power, plan.get("top")])
					else:
						near += 1
						print("NEAR %s #%d %s x%.1f scratches: kind=%s id=%s power=%s top=%s" % [game, i, "practice" if free else "match", k, plan.get("kind"), plan.get("id"), plan.power, plan.get("top")])
	print("coach_scratch plans=%d scratch=%d near(±10%% power)=%d" % [total, fails, near])
	get_tree().quit(1 if fails else 0)

func _spot(rng: RandomNumberGenerator, placed: Array) -> Vector2:
	var R: float = Phys.R
	for t in 200:
		var p := Vector2(rng.randf_range(4 * R, Phys.W - 4 * R), rng.randf_range(4 * R, Phys.H - 4 * R))
		if placed.all(func(q): return p.distance_to(q) > 2.5 * R):
			return p
	return Vector2(Phys.W / 2, Phys.H / 2)
