extends Node
## COACH in real Quick Play frames on every board: the human side plays exactly what COACH suggests, the computer
## plays its own turns. Watch it windowed, or run headless in CI.
##   godot --path . res://tests/coach_live_play.tscn -- games=eight,nine,snooker,uk shots=40 speed=1 out=DIR
## Fails when a suggested shot pockets the white as shown, or when the shown plan changes after it settled.
var fails := 0
var out := ""
var log_lines: PackedStringArray = []

func say(s: String) -> void:
	print(s)
	log_lines.append(s)

func check(ok: bool, what: String) -> void:
	say(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _ready() -> void:
	var games := ["eight", "nine", "snooker", "uk"]
	var per_game := 4     # CI default; windowed: shots=40 speed=1 to watch whole frames
	var speed := 4.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("games="): games = Array(a.substr(6).split(","))
		if a.begins_with("shots="): per_game = int(a.substr(6))
		if a.begins_with("speed="): speed = float(a.substr(6))
		if a.begins_with("out="): out = a.substr(4)
	Engine.time_scale = speed
	App.OFFLINE = true
	var totals := {"shots": 0, "pots": 0, "scratch": 0, "flips": 0}
	for game in games:
		var r: Dictionary = await _play(game, per_game)
		for k in totals:
			totals[k] += int(r.get(k, 0))
	say("coach live play: %d coached shots, %d kept the table, %d scratched, %d plan changes after shown" % [totals.shots, totals.pots, totals.scratch, totals.flips])
	check(totals.shots > 0, "COACH coached at least one shot")
	if out != "":
		var f := FileAccess.open(out.path_join("coach_live_play.log"), FileAccess.WRITE)
		if f:
			f.store_string("\n".join(log_lines))
	say("coach live play check: %d FAIL" % fails)
	get_tree().quit(1 if fails else 0)

func _play(game: String, per_game: int) -> Dictionary:
	App.launch = {"game": game, "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	# the same rack and break every run (round 28: an unseeded 9-ball rack once made COACH's pot scratch, then passed on
	# reruns). Later turns still vary: the computer has its own clock-limited planner and COACH shows its quick plan if
	# the fine one takes over 3 s, so a scratch logs the whole table below to keep it as a fixed position.
	seed(2026 + ["eight", "nine", "snooker", "uk"].find(game))
	g.new_game(game, "cpu", "medium", "human")
	g.faceoff_view = null
	var res := {"shots": 0, "pots": 0, "scratch": 0, "flips": 0}
	var t_end := Time.get_ticks_msec() + 240000
	while res.shots < per_game and g.match_state.get("winner") == null and Time.get_ticks_msec() < t_end:
		await get_tree().process_frame
		if g.modal != null:
			if g.match_state.get("pushChoice", false) or g.match_state.get("foulChoice", false):
				g._rule_decision("play")
			else:
				g._close_modal()
			continue
		if g.playing or g.thinking or g.faceoff_view != null or not g._human_to_play():
			continue
		if g.match_state.get("breaking", false):
			_break(g)
			continue
		g.ai.credits = 99   # the run is about the advice, not the allowance
		if not g.ai.on:
			g.ai.press(true)
		# wait for the plan, then for the fine pass; any change of the shown shot after that is a flip
		var t0 := Time.get_ticks_msec()
		while (g.ai.plan == null or g.ai._polish != null) and Time.get_ticks_msec() - t0 < 45000 and g.ai.on:
			await get_tree().process_frame
		var p = g.ai.plan
		if p == null or not p.has("aim"):
			say("%s: no stroke from COACH (%s) — playing the computer's shot" % [game, "none" if p == null else p.get("kind")])
			await _computer_shot(g)
			continue
		var shown := _sig(p)
		var settled := Time.get_ticks_msec()
		for k in 30:   # half a second: the advice on screen must hold still
			await get_tree().process_frame
			if g.ai.plan == null or _sig(g.ai.plan) != shown:
				res.flips += 1
				check(false, "%s: the shown plan changed %d ms after it settled (%s -> %s)" % [game, Time.get_ticks_msec() - settled, shown, _sig(g.ai.plan) if g.ai.plan != null else "none"])
				p = g.ai.plan
				shown = _sig(p) if p != null else ""
				break
		if p == null or not p.has("aim"):
			continue
		g.angle = p.aim
		g.top = p.get("top", 0.0)
		g.side = p.get("side", 0.0)
		g.hud._set_spin(g.top, g.side)
		g.power = p.power
		g._redraw_guide()
		await get_tree().create_timer(0.6).timeout   # let a viewer see the coached aim
		if out != "" and DisplayServer.get_name() != "headless" and res.shots < 3:
			get_viewport().get_texture().get_image().save_png(out.path_join("coach_%s_%d.png" % [game, res.shots + 1]))
		var before: int = g._active().size()
		var turn_was: String = g.match_state.turn
		var table_was := JSON.stringify({"game": game, "cue": g.cue, "objects": g.objects, "match": g.match_state, "plan": p})
		g._execute_shot()
		res.shots += 1
		var white_in: bool = not g.shot.end[0].get("active", true)
		while g.playing:
			await get_tree().process_frame
		var kept: bool = g.match_state.get("turn") == turn_was and not g.match_state.get("foul")
		res.pots += 1 if kept else 0
		say("%s shot %d: %s ball %s pocket %s power %.0f top %.2f -> %s%s (%d → %d balls)" % [game, res.shots, p.get("kind"), str(p.get("id", p.get("pot"))), str(p.get("pocket")),
			float(p.power), float(p.get("top", 0.0)), "kept the table" if kept else "turn passed", " · WHITE POCKETED" if white_in else "", before, g._active().size()])
		if white_in:
			res.scratch += 1
			check(false, "%s: COACH's %s shot pocketed the white" % [game, p.get("kind")])
			say("SCRATCH TABLE " + table_was)   # a fixed position for a regression test
	say("%s: frame %s after %d coached shots" % [game, "won by " + str(g.match_state.winner) if g.match_state.get("winner") != null else "still on", res.shots])
	g.queue_free()
	await get_tree().process_frame
	return res

func _sig(p: Dictionary) -> String:
	return "%s/%s/%s/%.2f/%.0f/%.2f/%.2f" % [p.get("kind"), str(p.get("id", p.get("pot"))), str(p.get("pocket")), float(p.get("aim", 0.0)), float(p.get("power", 0.0)), float(p.get("top", 0.0)), float(p.get("side", 0.0))]

func _break(g: Node) -> void:
	var near = null
	for b in g._active():
		if near == null or Vector2(b.x - g.cue.x, b.y - g.cue.y).length() < Vector2(near.x - g.cue.x, near.y - g.cue.y).length():
			near = b
	g.angle = rad_to_deg(atan2(near.y - g.cue.y, near.x - g.cue.x)) + (1.5 if g.game == "snooker" else 0.0)
	g.top = 0.0; g.side = 0.0
	g.power = 45.0 if g.game == "snooker" else 90.0
	g._execute_shot()

func _computer_shot(g: Node) -> void:
	var st := {"game": g.game, "cue": g.cue.duplicate(), "objects": g.objects.duplicate(true)}
	var s: Dictionary = await Planner.new().computer_shot(st, g.match_state.duplicate(true))
	if g.playing or not g._human_to_play():
		return
	g.angle = s.angle; g.power = s.power; g.top = s.get("top", 0.0); g.side = s.get("side", 0.0)
	g._execute_shot()
	while g.playing:
		await get_tree().process_frame
