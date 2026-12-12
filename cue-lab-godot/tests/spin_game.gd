extends Node
## In the real game: spin set on the HUD pad must reach the shot (draw back / follow through).
func _ready() -> void:
	App.launch = {"game": "eight", "mode": "practice", "level": "easy", "cue": "oak"}
	var g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().process_frame
	for spin in [[0.0, 0.0], [-3.1, 0.0], [3.1, 0.0]]:
		g.new_game("eight", "practice", "easy")
		await get_tree().process_frame
		g.cue = {"x": 60.0, "y": 56.0, "id": 0, "active": true}
		for b in g.objects:
			b.active = false
		g.objects[0].active = true
		g.objects[0].x = 110.0
		g.objects[0].y = 56.0
		g.angle = 0.0
		g.hud._set_spin(spin[0], spin[1])
		await get_tree().process_frame
		g.power = 45.0
		print("SPIN_SET top=%s side=%s" % [g.top, g.side])
		g._execute_shot()
		print("SPIN_END ", spin, " white x=%.2f y=%.2f" % [g.shot.end[0].x, g.shot.end[0].y])
		while g.playing:
			await get_tree().process_frame
	get_tree().quit()
