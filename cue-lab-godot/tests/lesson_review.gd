extends Node
class DrawRecorder:
	extends RefCounted
	var px := .1
	var colours := []
	func line(_points, colour, _width, _dashed=false, _y=0, _clipped=false): colours.append(colour)
	func ring(_point, _radius, _width, _colour): pass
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
		for key in ["contact", "stun", "follow", "draw", "side", "english", "pace", "bank", "position"]:
			g.lessons.pick_game = game
			g.lessons.start(key)
			var ready := await ready_plan(g)
			check(ready, game + " " + key + " checked plan")
			if not ready: continue
			var p: Dictionary = g.ai.plan
			g.angle = p.aim; g.power = p.power; g.top = p.top; g.side = p.get("side",0.0)
			if key == "bank":
				var rec := DrawRecorder.new()
				var pred: Dictionary = Phys.simulate(g._current(p.power))
				g._draw_bank(rec, {"hit":{"id":p.id}}, pred)
				check(not rec.colours.is_empty() and rec.colours[0] == Color("#7af1ad"), game + " aligned bank path is green")
			g._execute_shot()
			g._finish_shot()
			while g.lessons.busy: await get_tree().process_frame
			check(g.lessons.now.clean == 1, game + " " + key + " exact recommended shot earns credit")
			print("REVIEW ",g.lessons._text.text)
			g.lessons.stop()
	print("lesson review failures ", fails)
	get_tree().quit(1 if fails else 0)
