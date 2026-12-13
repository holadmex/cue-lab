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
	for game in ["eight", "snooker"]:
		for phase in range(13):
			var key := "position:%d" % phase
			g.lessons.pick_game = game
			if phase == 0:
				g.lessons.start("position")
			else:
				g.lessons._act("phase")
			var ready := await ready_plan(g)
			check(ready, game + " " + key + " checked plan")
			if not ready: continue
			var clean_before: int = g.lessons.now.clean
			var p: Dictionary = g.ai.plan
			g.angle = p.aim; g.power = p.power; g.top = p.top; g.side = p.get("side",0.0)
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://qa"))
			var _qf := FileAccess.open("res://qa/position-%s-%d.json" % [game,phase],FileAccess.WRITE)
			if _qf != null:
				_qf.store_string(JSON.stringify({"plan":p,"state":g.lessons._current(),"shapes":g.lessons.now.dshapes,"layout":g.lessons.now.lay}))
			g._execute_shot()
			g._finish_shot()
			while g.lessons.busy: await get_tree().process_frame
			check(g.lessons.now.clean == clean_before + 1, game + " " + key + " exact recommended shot earns credit")
			print("REVIEW ",g.lessons._text.text)
		g.lessons.stop()
	print("lesson review failures ", fails)
	get_tree().quit(1 if fails else 0)
