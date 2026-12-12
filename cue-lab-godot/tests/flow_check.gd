extends Node
## Menu -> Quick Play (vs Professional) -> plays the break and the computer's reply, logging sounds and errors.
var shots := 0
func _ready() -> void:
	print("step menu")
	preload("res://scenes/game/game.gd").no_intro = true
	var m: Control = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(m)
	await get_tree().create_timer(1.0).timeout
	m._open("quick")
	await get_tree().create_timer(0.3).timeout
	App.launch.level = "pro"
	m.queue_free()
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	App.launch = {"game": "eight", "mode": "cpu", "level": "pro", "cue": "oak"}
	print("step game")
	add_child(g)
	print("step game ready")
	await get_tree().create_timer(1.0).timeout
	var played := [0]
	var orig := Sfx.play
	g.power = 100.0
	g._execute_shot()
	print("step shot")
	var t := 0.0
	while t < 40.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		if int(t) != int(t - get_process_delta_time()): print("t=", int(t), " playing=", g.playing, " thinking=", g.thinking, " turn=", g.match_state.get("turn"))
		if g.match_state.get("winner") != null:
			break
		if not g.playing and not g.thinking and g.cpu_anim == null and g.match_state.get("turn") == "human" and t > 6:
			break
	print("FLOW turn=", g.match_state.get("turn"), " msg=", g.match_state.get("message"), " sound_banks=", Sfx._ready_banks, " voices_busy=", Sfx._players.filter(func(p): return p.playing).size())
	get_tree().quit()
