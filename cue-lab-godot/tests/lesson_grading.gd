extends Node
var fails := 0
func check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ") + text)
	if not ok: fails += 1
func ready_plan(g) -> bool:
	var deadline := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline:
		if g.lessons.now != null and not g.lessons.busy and not g.ai.busy and g.ai.plan != null:
			return g.ai.plan.kind == "pot"
		await get_tree().process_frame
	return false
func _ready() -> void:
	seed(12122026)
	App.launch = {"game":"empty", "mode":"practice", "level":"medium", "cue":"oak"}
	var g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(.5).timeout
	for game in ["eight"]:
		for kind in ["near_finish", "different_good_finish", "wrong_first", "scratch"]:
			var key := "contact"
			g.lessons.pick_game = game
			g.lessons.start(key)
			var ready := await ready_plan(g)
			check(ready, game + " " + key + " checked plan")
			if not ready: continue
			var p: Dictionary = g.ai.plan
			g.angle = p.aim; g.power = p.power; g.top = p.top; g.side = p.get("side",0.0)
			g._execute_shot()
			if kind == "near_finish":
				g.lessons.now.shot.plan.finish.x += 8.0
			elif kind == "different_good_finish":
				g.lessons.now.shot.plan.finish.x += 30.0
			elif kind == "wrong_first":
				var contact = Coach._first_cue(g.shot.events)
				contact.balls = [0,13]
			elif kind == "scratch":
				g.shot.end[0].active = false
			g._finish_shot()
			while g.lessons.busy: await get_tree().process_frame
			check(g.lessons.now.clean == (1 if kind in ["near_finish", "different_good_finish"] else 0), kind + " graded correctly")
			print("REVIEW ",g.lessons._text.text)
			g.lessons.stop()
	print("lesson review failures ", fails)
	get_tree().quit(1 if fails else 0)
