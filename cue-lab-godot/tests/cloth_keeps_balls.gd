extends Node
## Settings → Table colour in a game rebuilds the table (scenes/table/table3d.gd build frees every ball mesh):
## the balls must be back on the new cloth at once, where they were, not missing until the next shot moves them
## (user 2026-12-17, snooker: "the balls all disappear until i made a ghost shot").
## godot --headless --path . res://tests/cloth_keeps_balls.tscn
var fails := 0

func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

## ball id -> table position of every ball mesh showing on the table
func _shown(g: Node) -> Dictionary:
	var out := {}
	for id in g.table.balls.keys():
		var mi: Node3D = g.table.balls[id]
		if is_instance_valid(mi) and not mi.is_queued_for_deletion() and mi.is_visible_in_tree():
			out[id] = mi.global_position
	return out

## Round 27: a new colour while the balls roll. Offline, Settings pauses the shot; the balls stay where the shot
## has them (they used to jump back to where they were before the shot until Settings closed), then roll on.
func _mid_shot() -> void:
	for game in ["eight", "snooker"]:
		App.cloth = "baize"
		App.launch = {"game": game, "mode": "practice", "level": "medium", "cue": "oak"}
		var g = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(0.6).timeout
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
			g.faceoff_view.finish()
		g.tour_view.stop()
		await get_tree().create_timer(0.3).timeout
		var start := _shown(g)
		g.set_process(false)   # the test drives the clock
		g.angle = 0.0
		g.power = 90.0
		g._execute_shot()
		# a new colour during the cue's strike (shot_t < 0): the balls are still where they started
		g._apply_setting("cloth")
		await get_tree().process_frame
		_check(_same(start, _shown(g)), "%s, new colour during the strike (t %.2f): the balls stay at the start" % [game, g.shot_t])
		while g.playing and g.shot_t < 0.7:
			g._process(1.0 / 30.0)
		_check(g.playing, "%s: the break is still rolling at %.2f s" % [game, g.shot_t])
		var rolling := _shown(g)
		var moved := 0
		for id in rolling:
			if start.has(id) and rolling[id].distance_to(start[id]) > 0.01:
				moved += 1
		_check(moved >= 2, "%s: balls have moved from the start (%d)" % [game, moved])
		g._open_settings()
		_check(g._paused(), "%s: Settings pauses the shot offline" % game)
		App.cloth = "blue"
		g._apply_setting("cloth")
		await get_tree().process_frame
		var after := _shown(g)
		var same := after.size() == rolling.size()
		for id in rolling:
			same = same and after.has(id) and after[id].distance_to(rolling[id]) < 0.01
		_check(same, "%s, new colour mid-shot: the balls stay where the shot has them (%d/%d)" % [game, after.size(), rolling.size()])
		g._apply_setting("power_side")   # the other setting that rebuilds the view
		await get_tree().process_frame
		_check(_same(rolling, _shown(g)), "%s, left/right-handed mid-shot: the balls stay where the shot has them" % game)
		# Clear table's tray while the balls roll: nothing added or taken (the shot's end state would drop it)
		var n0: int = g.objects.size()
		g._tray_add(30)
		g.selected_ball = int(g.objects[0].id)
		g._tray_remove()
		_check(g.objects.size() == n0, "%s: the ball tray changes nothing while the balls roll (%d → %d)" % [game, n0, g.objects.size()])
		g.selected_ball = -1
		var t_paused: float = g.shot_t
		for i in 5:
			g._process(1.0 / 30.0)
		_check(is_equal_approx(g.shot_t, t_paused), "%s: the shot waits while Settings is open" % game)
		g._close_modal()
		g._process(1.0 / 30.0)
		var resumed := _shown(g)
		var on_from_pause := 0
		for id in rolling:
			if resumed.has(id) and resumed[id].distance_to(rolling[id]) > 0.001:
				on_from_pause += 1
		_check(on_from_pause >= 1 and g.shot_t > t_paused, "%s: Settings closed, the balls roll on from there (%d moving)" % [game, on_from_pause])
		# the last frame of the shot shows the balls where the shot ends (shot.end), on the new cloth
		var last := {}
		var guard := 0
		while g.playing and guard < 2000:
			last = _local(g)
			g._process(1.0 / 30.0)
			guard += 1
		var ends_ok := not last.is_empty()
		var shown_n := 0
		for e in g.shot.end:
			var id := int(e.id)
			if e.get("active", true) != false:
				shown_n += 1
				ends_ok = ends_ok and last.has(id) and last[id].distance_to(Vector2(float(e.x), float(e.y))) < 0.05
		_check(ends_ok and not g.playing, "%s: the shot's last frame shows all %d balls where the shot ends" % [game, shown_n])
		g.queue_free()
		await get_tree().process_frame

## Round 40 (user 2026-12-19: the balls went missing after a colour change "while i was playing with a friend today on
## friend hangout"): a friend game runs on the same code, but Settings does not pause it, and the friend's shot is
## replayed on this phone. A new colour while aiming, during our shot, during the friend's shot and once all is still
## keeps every ball on the table showing, where the shot has it. 8-ball, 9-ball and snooker.
func _friend_game() -> void:
	for game in ["eight", "nine", "snooker"]:
		App.cloth = "baize"
		App.launch = {"game": game, "mode": "online", "level": "medium", "cue": "oak", "online": {"role": "host", "frame": 0}}
		var g = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(0.6).timeout
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
			g.faceoff_view.finish()
		if g.tour_view != null:
			g.tour_view.stop()
		await get_tree().create_timer(0.3).timeout
		_check(g.mode == "online" and g.match_state.get("turn") == "human", "%s friend game: our turn (%s, %s)" % [game, g.mode, g.match_state.get("turn")])
		g.set_process(false)   # the test drives the clock
		# aiming on our turn
		var before := _shown(g)
		g._open_settings()
		App.cloth = "blue"
		g._apply_setting("cloth")
		await get_tree().process_frame
		_check(before.size() == _on_table(g) and _same(before, _shown(g)), "%s friend game, new colour while aiming: all %d balls showing where they were" % [game, before.size()])
		g._close_modal()
		# our shot rolling: online, Settings does not pause it
		g.angle = 0.0
		g.power = 90.0
		g._execute_shot()
		while g.playing and g.shot_t < 0.6:
			g._process(1.0 / 30.0)
		g._open_settings()
		_check(g.playing and not g._paused(), "%s friend game: our shot rolls on with Settings open" % game)
		var rolling := _shown(g)
		App.cloth = "red"
		g._apply_setting("cloth")
		await get_tree().process_frame
		_check(_same(rolling, _shown(g)), "%s friend game, new colour during our shot: all %d balls where the shot has them" % [game, rolling.size()])
		var guard := 0
		while g.playing and guard < 2000:
			g._process(1.0 / 30.0)
			guard += 1
		g._close_modal()
		await get_tree().process_frame
		_check(not g.playing and _shown(g).size() == _on_table(g), "%s friend game, after our shot: %d balls showing, %d on the table" % [game, _shown(g).size(), _on_table(g)])
		# the friend's shot, replayed here as it arrives (remote_shot), with Settings already open: online the modal
		# does not hold it back (first review R40)
		g._open_settings()
		g.match_state.turn = "cpu"
		g.awaiting_state = 0
		# as the friend's "shot" message arrives: the game's own online queue plays it (second review R40)
		g.on_queue.append({"kind": "shot", "n": Net.last_remote + 1, "angle": PI * 0.9, "power": 70.0, "top": 0.0, "side": 0.0})
		g._process(1.0 / 30.0)
		_check(g.playing and g.remote_shot, "%s friend game: the friend's shot plays from the online queue with Settings open" % game)
		while g.playing and g.shot_t < 0.5:
			g._process(1.0 / 30.0)
		var theirs := _shown(g)
		App.cloth = "ivory"
		g._apply_setting("cloth")
		await get_tree().process_frame
		_check(g.playing and _same(theirs, _shown(g)), "%s friend game, new colour during the friend's shot: all %d balls where the shot has them" % [game, theirs.size()])
		guard = 0
		while g.playing and guard < 2000:
			g._process(1.0 / 30.0)
			guard += 1
		g._close_modal()
		await get_tree().process_frame
		# all still: a new colour once more
		var still := _shown(g)
		App.cloth = "baize"
		g._apply_setting("cloth")
		await get_tree().process_frame
		_check(still.size() == _on_table(g) and _same(still, _shown(g)), "%s friend game, new colour with the balls still: all %d showing where they were" % [game, still.size()])
		g.queue_free()
		await get_tree().process_frame

func _on_table(g: Node) -> int:
	return 1 + g.objects.filter(func(b): return b.get("active", true) != false).size()

func _same(a: Dictionary, b: Dictionary) -> bool:
	var ok := a.size() == b.size() and a.size() > 0
	for id in a:
		ok = ok and b.has(id) and b[id].distance_to(a[id]) < 0.01
	return ok

## ball id -> table position (Phys units, x and y) of every ball mesh showing
func _local(g: Node) -> Dictionary:
	var out := {}
	for id in g.table.balls.keys():
		var mi: Node3D = g.table.balls[id]
		if is_instance_valid(mi) and not mi.is_queued_for_deletion() and mi.is_visible_in_tree():
			out[id] = Vector2(mi.position.x, mi.position.z)
	return out

func _ready() -> void:
	App.OFFLINE = true
	var cloth0 := App.cloth
	preload("res://scenes/game/game.gd").no_intro = true
	for game in ["snooker", "eight"]:
		App.cloth = "baize"
		App.launch = {"game": game, "mode": "cpu", "level": "medium", "cue": "oak"}
		var g = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(0.6).timeout
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
			g.faceoff_view.finish()
		await get_tree().create_timer(0.3).timeout
		g._open_settings()   # as in play: Settings open pauses the table (the computer's break waits)
		await get_tree().process_frame
		g.objects[3].active = false   # a ball already potted stays off the new cloth
		g._place_balls()
		await get_tree().process_frame
		var before := _shown(g)
		var on_table: int = 1 + g.objects.filter(func(b): return b.get("active", true) != false).size()
		for c in ["blue", "red", "ivory"]:
			App.cloth = c   # what Settings' colour buttons do, without saving the player's choice
			g._apply_setting("cloth")
			await get_tree().process_frame
			var after := _shown(g)
			var same := after.size() == before.size()
			for id in before:
				same = same and after.has(id) and after[id].distance_to(before[id]) < 0.01
			var edge = g.table.room_mat.get_shader_parameter("hud_edge")   # null until _frame sets it
			_check(edge is Vector2 and edge.x > 0.0 and edge.y > 0.0, "%s, table colour %s: the floor fades into the side panels (hud_edge %s)" % [game, c, edge])
			_check(before.size() == on_table and same and not after.has(int(g.objects[3].id)),
				"%s, table colour %s: all %d balls on the table still showing where they were, the potted one not (%d showing)" % [game, c, before.size(), after.size()])
		g._close_modal()
		g.queue_free()
		await get_tree().process_frame
	await _mid_shot()
	await _friend_game()
	App.cloth = cloth0
	print("cloth_keeps_balls failures=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)
