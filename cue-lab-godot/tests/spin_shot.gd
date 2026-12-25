extends Node
## Opens the spin panel with some spin set and saves a screenshot. -- out=DIR
const Cap = preload("res://tests/capture.gd")
func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	App.launch = {"game": "eight", "mode": "practice", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	g.hud.spin_panel.visible = true
	g.hud._set_spin(1.0, -0.6)
	print("game top/side=", g.top, "/", g.side, " sliders=", g.hud.top_slider.value, "/", g.hud.side_slider.value)
	await get_tree().create_timer(0.4).timeout
	if not await Cap.shot(self, out + "/spin.png"): return
	get_tree().quit()
