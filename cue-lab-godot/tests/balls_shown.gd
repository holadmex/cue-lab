extends Node
## Round 41 (owner 2026-12-19): in a Friends Hangout 8-ball game the balls were missing on both phones from the start
## of the first frame until the friend's break, with nothing touched. The cause was not found (the phone's log had
## rolled over), so the game now checks twice a second, with the balls still, that every ball on the table shows,
## writes what it found to the log and puts them back (game.gd _check_balls_shown).
##   1. a friend game's opening table: every ball shows and nothing is restored (no false alarm), also after 1.5 s
##   2. every ball mesh hidden at the opening: back within a second, counted once
##   3. a ball's mesh gone altogether: made again and shown; a mesh freed but still listed, one out of place and one
##      squashed to nothing: all put right (first review)
##   4. a potted ball stays hidden; Practice with the white dragged about: nothing restored
##   5. while a shot plays the check leaves the drawing to the shot (a ball hidden mid-shot is not counted)
## godot --headless --path . res://tests/balls_shown.tscn
var fails := 0

func ok(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		fails += 1

func shown(g: Node) -> Array:
	var out := []
	for id in g.table.balls.keys():
		var mi = g.table.balls[id]
		if is_instance_valid(mi) and not mi.is_queued_for_deletion() and mi.is_visible_in_tree():
			out.append(int(id))
	out.sort()
	return out

func on_table(g: Node) -> Array:
	var out := [0] if g.cue.get("active", true) != false else []
	for b in g.objects:
		if b.get("active", true) != false:
			out.append(int(b.id))
	out.sort()
	return out

func open(game: String, mode: String) -> Node:
	App.launch = {"game": game, "mode": mode, "level": "medium", "cue": "oak", "online": {"role": "guest", "frame": 0}}
	var g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	if g.tour_view != null:
		g.tour_view.stop()
	await get_tree().create_timer(0.3).timeout
	return g

func _ready() -> void:
	App.OFFLINE = true
	for game in ["eight", "nine", "snooker"]:
		var g: Node = await open(game, "online")
		# 1
		ok(g.mode == "online" and g.match_state.get("turn") == "cpu", "%s friend game as the guest: the friend breaks (%s)" % [game, g.match_state.get("turn")])
		ok(shown(g) == on_table(g) and g.balls_restored == 0, "%s: the opening table shows all %d balls, nothing restored (%d)" % [game, on_table(g).size(), g.balls_restored])
		await get_tree().create_timer(1.5).timeout
		ok(shown(g) == on_table(g) and g.balls_restored == 0, "%s: 1.5 s on, still all showing and no false alarm (%d)" % [game, g.balls_restored])
		# 2
		for id in g.table.balls.keys():
			g.table.balls[id].visible = false
			g.table.shadows[id].visible = false
		ok(shown(g).is_empty(), "%s: (every ball mesh hidden)" % game)
		await get_tree().create_timer(1.1).timeout
		ok(shown(g) == on_table(g) and g.balls_restored == 1, "%s: within a second all %d balls are back, counted once (%d)" % [game, shown(g).size(), g.balls_restored])
		# 3
		var gone: int = int(g.objects[2].id)
		g.table.balls[gone].queue_free()
		g.table.balls.erase(gone)
		g.table.shadows[gone].queue_free()
		g.table.shadows.erase(gone)
		await get_tree().create_timer(1.1).timeout
		ok(gone in shown(g) and shown(g) == on_table(g) and g.balls_restored == 2, "%s: ball %d's mesh gone altogether: made again and shown (%d)" % [game, gone, g.balls_restored])
		ok(g._balls_first_ok, "%s: the first check of a friend game wrote its ok line" % game)
		# first review R41, each on its own: a mesh freed but still listed (a typed read of it aborts set_ball), a
		# visible ball in the wrong place, a ball squashed to nothing, and the table itself hidden (seen, not mendable)
		var freed: int = int(g.objects[3].id)
		g.table.balls[freed].free()
		await get_tree().create_timer(1.1).timeout
		ok(freed in shown(g) and shown(g) == on_table(g) and g.balls_restored == 3, "%s: a freed mesh still listed: made again (%d)" % [game, g.balls_restored])
		var no_shadow: int = int(g.objects[6].id)
		g.table.shadows[no_shadow].free()   # second review R41: a freed shadow also stopped the redraw
		g.table.balls[no_shadow].visible = false
		await get_tree().create_timer(1.1).timeout
		ok(no_shadow in shown(g) and shown(g) == on_table(g) and g.balls_restored == 4, "%s: a ball whose shadow was freed: made again (%d)" % [game, g.balls_restored])
		g.balls_restored = 3
		var moved: int = int(g.objects[4].id)
		g.table.balls[moved].position.x += 20.0
		await get_tree().create_timer(1.1).timeout
		ok(absf(g.table.balls[moved].position.x - float(g.objects[4].x)) < 0.01 and g.balls_restored == 4, "%s: a ball drawn out of place: put back (%d)" % [game, g.balls_restored])
		var flat: int = int(g.objects[5].id)
		g.table.balls[flat].basis = Basis().scaled(Vector3(0.0001, 0.0001, 0.0001))
		await get_tree().create_timer(1.1).timeout
		ok(absf(g.table.balls[flat].basis.determinant()) > 0.5 and g.balls_restored == 5, "%s: a ball squashed to nothing: drawn again (%d)" % [game, g.balls_restored])
		await get_tree().create_timer(1.1).timeout
		ok(g.balls_restored == 5, "%s: all put right, so no more restores (%d)" % [game, g.balls_restored])
		g.table.visible = false
		await get_tree().create_timer(0.7).timeout
		ok(g.balls_restored > 5, "%s: the table hidden: the check sees it (%d)" % [game, g.balls_restored])
		g.table.visible = true
		g.queue_free()
		await get_tree().process_frame
	# 4
	var p: Node = await open("eight", "practice")
	p.objects[4].active = false
	p._place_balls()
	await get_tree().create_timer(1.1).timeout
	ok(not (int(p.objects[4].id) in shown(p)) and p.balls_restored == 0, "practice: a potted ball stays hidden, nothing restored (%d)" % p.balls_restored)
	for i in 30:
		p.cue.x = 40.0 + i
		p.table.set_ball(p.cue)
		await get_tree().process_frame
	ok(p.balls_restored == 0 and 0 in shown(p), "practice: the white dragged about, nothing restored (%d)" % p.balls_restored)
	# a frame won mid-shot (a friend left): the balls stay as they stopped behind the result, nothing restored
	p.match_state.winner = "human"
	for id in p.table.balls.keys():
		p.table.balls[id].visible = false
	await get_tree().create_timer(1.1).timeout
	ok(p.balls_restored == 0, "practice: with the frame over the check leaves the table alone (%d)" % p.balls_restored)
	p.match_state.winner = null
	p._place_balls()
	# 5
	p.angle = 0.0
	p.power = 80.0
	p._execute_shot()
	var guard := 0
	while p.playing and p.shot_t < 0.2 and guard < 400:
		await get_tree().process_frame
		guard += 1
	var before: int = p.balls_restored
	var t_mid := Time.get_ticks_msec()
	while p.playing and Time.get_ticks_msec() - t_mid < 1200:   # over two of the check's half-second turns
		# a ball dropping into a pocket is hidden mid-shot while its record still says it is on the table: the shot
		# draws the balls each frame, so the check must not count that (or log a false alarm)
		for id in p.table.balls.keys():
			p.table.balls[id].visible = false
		await get_tree().process_frame
	ok(Time.get_ticks_msec() - t_mid >= 1200 and p.balls_restored == before, "practice: while the shot plays the check stays out, balls hidden mid-shot not counted (%d)" % p.balls_restored)
	p.queue_free()
	await get_tree().process_frame
	ok(App.log_path() == "", "desktop: no log file outside Android (%s)" % App.log_path())
	print("balls_shown failures ", fails)
	get_tree().quit(1 if fails else 0)
