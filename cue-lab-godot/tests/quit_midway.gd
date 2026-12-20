extends Node
## Run by leave_anytime as its own process: opens an 8-ball match, starts some work (at=coach:SECONDS | cpu:SECONDS |
## roll:SECONDS) and quits the app that many seconds in, as closing the app does. leave_anytime checks it ends
## cleanly. Prints QUIT_MIDWAY quitting.
func _ready() -> void:
	var at := "coach:0.5"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("at="):
			at = a.substr(3)
	App.OFFLINE = true
	preload("res://scenes/game/game.gd").no_intro = true
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.7).timeout
	var m: Dictionary = g.match_state
	m.turn = "human"
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	var W: float = Phys.W
	var H: float = Phys.H
	var spots := [Vector2(W * .72, H * .25), Vector2(W * .55, H * .72), Vector2(W * .28, H * .3), Vector2(W * .83, H * .78), Vector2(W * .4, H * .5)]
	var i := 0
	for b in g.objects:
		b.active = i < spots.size()
		if i < spots.size():
			b.x = spots[i].x
			b.y = spots[i].y
		i += 1
	g.cue = {"x": W * .5, "y": H * .45, "id": 0, "active": true}
	g._place_balls()
	var what := at.get_slice(":", 0)
	if what == "coach":
		g.ai.credits = 99
		g.ai.set_on(true)
	elif what == "cpu":
		m.turn = "cpu"
		g._schedule()
	else:
		g.angle = 10.0
		g.power = 60.0
		g._execute_shot()
	await get_tree().create_timer(float(at.get_slice(":", 1))).timeout
	print("QUIT_MIDWAY quitting")
	get_tree().quit(0)
