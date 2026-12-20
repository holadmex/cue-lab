extends Node
## The computer's ball in hand is placed in view (user 2026-12-17): after the human's foul the cue ball glides from
## where it lies to the computer's spot over several frames, the stroke then starts from that spot, and a cancelled
## turn stops the glide. Prints CPU_PLACE_GLIDE OK.
var fails := 0

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func game(launch: Dictionary) -> Node3D:
	for c in get_children():
		c.queue_free()
	await get_tree().process_frame
	preload("res://scenes/game/game.gd").no_intro = true
	App.launch = launch
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	g.bg_paused = false
	return g

## Frame by frame cue positions from the call until the shot is struck (or max_s seconds pass).
var arrived_ms := -1   # ms from the call until the ball first sat on the spot given to track (-1: never)
func track(g: Node3D, max_s: float, spot = null) -> Array:
	var seen: Array = [Vector2(g.cue.x, g.cue.y)]
	var t0 := Time.get_ticks_msec()
	arrived_ms = -1
	while Time.get_ticks_msec() - t0 < max_s * 1000:
		await get_tree().process_frame
		seen.append(Vector2(g.cue.x, g.cue.y))
		if spot != null and arrived_ms < 0 and seen[-1] == spot:
			arrived_ms = Time.get_ticks_msec() - t0
		if g.playing:
			break
	return seen

func glide_ok(seen: Array, from: Vector2, to: Vector2, label: String) -> void:
	var dist := from.distance_to(to)
	var max_step := 0.0
	var between := 0
	for i in range(1, seen.size()):
		max_step = maxf(max_step, (seen[i] as Vector2).distance_to(seen[i - 1]))
		var p: Vector2 = seen[i]
		if p.distance_to(from) > 1.0 and p.distance_to(to) > 1.0:
			between += 1
	print("%s: %.1f cm in %d frames, largest frame step %.1f cm, %d frames in between" % [label, dist, seen.size(), max_step, between])
	ok(between >= 10, label + ": the cue ball is seen on its way (%d in-between frames)" % between)
	ok(max_step < dist * .2, label + ": no jump (largest step %.1f of %.1f cm)" % [max_step, dist])
	ok((seen[-1] as Vector2).distance_to(to) < .01, label + ": it ends on the computer's spot")

func _ready() -> void:
	# 1. 8-ball: the computer has ball in hand after the human's scratch; a far spot is reached in view
	var g := await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	var m: Dictionary = g.match_state
	m.turn = "cpu"
	m.breaking = false
	m.ballInHand = true
	m.placement = null
	m.foul = "Scratch"
	g.cue = {"x": 40.0, "y": 20.0, "id": 0, "active": true}
	g.table.set_ball(g.cue)
	var to := Vector2(200.0, 100.0)
	var plan := {"cue": {"x": to.x, "y": to.y}, "angle": 180.0, "power": 20.0, "top": 0.0, "side": 0.0}
	g.cpu_job += 1
	g.thinking = true
	g._cpu_ready(g.cpu_job, plan)
	ok(Vector2(g.cue.x, g.cue.y).distance_to(Vector2(40, 20)) < .01, "eight: the cue ball has not jumped at the call")
	var seen: Array = await track(g, 10.0, to)
	glide_ok(seen.slice(0, seen.find(to) + 1 if seen.find(to) >= 0 else seen.size()), Vector2(40, 20), to, "eight")
	ok(g.playing and Vector2(g.start_cue.x, g.start_cue.y).distance_to(to) < .01, "eight: the stroke is played from the spot")
	ok(arrived_ms >= 800, "eight: the glide itself takes real time, not a frame count (%d ms to the spot)" % arrived_ms)
	# 2. a turn cancelled mid-glide (leave / restart) stops the ball where it is
	g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g.match_state.ballInHand = true
	g.cue = {"x": 40.0, "y": 20.0, "id": 0, "active": true}
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, plan)
	var t_mid := Time.get_ticks_msec()
	while Vector2(g.cue.x, g.cue.y).distance_to(Vector2(40, 20)) <= 2.0 and Time.get_ticks_msec() - t_mid < 2000:
		await get_tree().process_frame
	var mid := Vector2(g.cue.x, g.cue.y)
	ok(mid.distance_to(Vector2(40, 20)) > 2.0 and mid.distance_to(to) > 2.0, "mid-glide: the ball is on its way (%.1f, %.1f)" % [mid.x, mid.y])
	g.bg_paused = true
	await get_tree().create_timer(0.3).timeout
	ok(Vector2(g.cue.x, g.cue.y) == mid, "paused (app in the background): the ball waits")
	ok(g._input_blocked(), "mid-glide: the player cannot touch the table")
	g.bg_paused = false
	await get_tree().create_timer(0.1).timeout
	g.cpu_job += 1
	var stopped := Vector2(g.cue.x, g.cue.y)
	ok(stopped != mid, "resumed: the glide goes on after the pause")
	for i in 90:
		await get_tree().process_frame
	ok(Vector2(g.cue.x, g.cue.y) == stopped and not g.playing, "cancelled: the ball stays put and no stroke is played")
	# 3. snooker: from the D spot to another D spot, the whole way inside view
	g = await game({"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"})
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g.match_state.ballInHand = true
	var d0 := Vector2(g.cue.x, g.cue.y)
	var d1 := d0
	for c in [Vector2(-6, 20), Vector2(-4, 14), Vector2(-2, 10), Vector2(0, 8), Vector2(0, -8)]:
		if d1 == d0 and Rules.in_d({"x": d0.x + c.x, "y": d0.y + c.y}):
			d1 = d0 + c
	ok(Rules.in_d({"x": d1.x, "y": d1.y}), "snooker: the computer's spot is in the D")
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, {"cue": {"x": d1.x, "y": d1.y}, "angle": 0.0, "power": 15.0, "top": 0.0, "side": 0.0})
	seen = await track(g, 10.0)
	glide_ok(seen.slice(0, seen.find(d1) + 1 if seen.find(d1) >= 0 else seen.size()), d0, d1, "snooker")
	# 4. the computer's spot is where the ball already lies: straight to the stroke
	g = await game({"game": "nine", "mode": "cpu", "level": "medium", "cue": "oak"})
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g.match_state.ballInHand = true
	var here := Vector2(g.cue.x, g.cue.y)
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, {"cue": {"x": here.x, "y": here.y}, "angle": 0.0, "power": 15.0, "top": 0.0, "side": 0.0})
	ok(g.hud.status_msg.text == "Opponent's shot" and Vector2(g.cue.x, g.cue.y) == here, "same spot: the stroke starts at once (" + g.hud.status_msg.text + ")")
	g.cpu_job += 1
	# 5. a ball right on the straight path: the cue ball bows round it, never through it, and still lands on the spot
	g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g.match_state.ballInHand = true
	g.objects = [{"id": 3, "x": 120.0, "y": 60.0, "active": true}, {"id": 12, "x": 140.0, "y": 72.0, "active": true}]
	g._place_balls()
	g.cue = {"x": 40.0, "y": 20.0, "id": 0, "active": true}
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, plan)
	seen = await track(g, 10.0)
	var closest := 1e9
	for v in seen.slice(0, seen.find(to) + 1 if seen.find(to) >= 0 else seen.size()):
		for b in g.objects:
			closest = minf(closest, (v as Vector2).distance_to(Vector2(b.x, b.y)))
	ok(closest >= 2 * Phys.R, "in the way: the cue ball never passes through a ball (closest %.1f cm, touching %.1f)" % [closest, 2 * Phys.R])
	ok(seen.find(to) >= 0, "in the way: it still lands on the computer's spot")
	g.cpu_job += 1
	# 6. a ball just off the line near the start (review R18-O1: the old 32 samples stepped over it)
	g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g.match_state.ballInHand = true
	var dir := (to - Vector2(40, 20)).normalized()
	var off := Vector2(40, 20) + dir * 11.94 + dir.orthogonal() * 5.3
	g.objects = [{"id": 6, "x": off.x, "y": off.y, "active": true}]
	g._place_balls()
	g.cue = {"x": 40.0, "y": 20.0, "id": 0, "active": true}
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, plan)
	seen = await track(g, 10.0)
	closest = 1e9
	for v in seen.slice(0, seen.find(to) + 1 if seen.find(to) >= 0 else seen.size()):
		closest = minf(closest, (v as Vector2).distance_to(off))
	ok(closest >= 2 * Phys.R, "near the end: the cue ball never clips a ball beside its line (closest %.1f cm, touching %.1f)" % [closest, 2 * Phys.R])
	g.cpu_job += 1
	# 6b. the cue ball resting against a ball on its way, and a ball just beside the spot (review R18-F1)
	for kind in ["touching the start", "beside the spot"]:
		g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
		g.match_state.turn = "cpu"
		g.match_state.breaking = false
		g.match_state.ballInHand = true
		var at: Vector2 = Vector2(40, 20) + dir * (2 * Phys.R + .05) if kind == "touching the start" else to - dir * (2 * Phys.R + .6) + dir.orthogonal() * 1.0
		g.objects = [{"id": 7, "x": at.x, "y": at.y, "active": true}]
		g._place_balls()
		g.cue = {"x": 40.0, "y": 20.0, "id": 0, "active": true}
		g.cpu_job += 1
		g._cpu_ready(g.cpu_job, plan)
		seen = await track(g, 10.0)
		closest = 1e9
		for v in seen.slice(0, seen.find(to) + 1 if seen.find(to) >= 0 else seen.size()):
			closest = minf(closest, (v as Vector2).distance_to(at))
		ok(closest >= 2 * Phys.R - .01 and seen.find(to) >= 0, "%s: the cue ball goes round the ball, never into it (closest %.2f cm, touching %.2f)" % [kind, closest, 2 * Phys.R])
		g.cpu_job += 1
	# 7. the real chain: the player scratches, the computer plans its own spot and the ball travels there in view
	g = await game({"game": "nine", "mode": "cpu", "level": "hard", "cue": "oak"})
	g.new_game("nine", "cpu", "hard", "human")   # the player is at the table (the computer may have won the lag)
	await get_tree().create_timer(0.3).timeout
	g.match_state.breaking = false
	g.match_state.placement = null
	g.match_state.ballInHand = false
	g.objects = [{"id": 1, "x": 215.0, "y": 40.0, "active": true}, {"id": 9, "x": 225.0, "y": 100.0, "active": true}, {"id": 6, "x": 120.0, "y": 105.0, "active": true}]
	g._place_balls()
	g.cue = {"x": 18.0, "y": 18.0, "id": 0, "active": true}
	g.angle = 225.0
	g.power = 22.0
	g._execute_shot()
	var path: Array = []
	var said := ""
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 30000:
		await get_tree().process_frame
		if g.match_state.get("turn") == "cpu" and not g.playing:
			path.append(Vector2(g.cue.x, g.cue.y))
			if said == "" and path.size() > 1 and path[-1] != path[-2]:
				said = g.hud.game_message
		if g.match_state.get("turn") == "cpu" and g.playing:
			break
	var span := 0.0
	var jump := 0.0
	for i in range(1, path.size()):
		jump = maxf(jump, (path[i] as Vector2).distance_to(path[i - 1]))
	if path.size() > 1:
		span = (path[0] as Vector2).distance_to(path[-1])
	print("real chain: %d frames on the computer's turn, %.1f cm travelled, largest step %.1f cm (turn %s, playing %s, %d ms, %s)" % [path.size(), span, jump, g.match_state.get("turn"), g.playing, Time.get_ticks_msec() - t1, g.match_state.get("message")])
	ok(g.playing and span > 20.0, "real chain: after the scratch the computer moved the ball %.1f cm and played" % span)
	ok(said == "Opponent's shot", "real chain: while the ball moves the game message is the opponent's shot, not thinking (" + said + ")")
	ok(jump < span * .2, "real chain: it travelled in view (largest step %.1f of %.1f cm)" % [jump, span])
	g.cpu_job += 1
	print("CPU_PLACE_GLIDE " + ("OK" if fails == 0 else "FAILED (%d)" % fails))
	get_tree().quit(1 if fails else 0)
