extends Node
## Clear table + drag-a-ball check: -- out=DIR
const Cap = preload("res://tests/capture.gd")
func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	App.launch = {"game": "empty", "mode": "practice", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	print("editing=", g.editing, " objects=", g.objects.size(), " status=", g.hud.status_game.text)
	g._tray_add(3)
	g._tray_add(11)
	print("after add objects=", g.objects.map(func(b): return [b.id, snappedf(b.x, .1), snappedf(b.y, .1)]))
	# drag ball 3 by touch: press on it, move, release
	var b3: Dictionary = g.objects[0]
	var from: Vector2 = g.cam.unproject_position(Vector3(b3.x, 0, b3.y))
	var to: Vector2 = g.cam.unproject_position(Vector3(Phys.W * 0.6, 0, Phys.H * 0.5))
	var ev := InputEventMouseButton.new(); ev.button_index = MOUSE_BUTTON_LEFT; ev.pressed = true; ev.position = from
	g._unhandled_input(ev)
	for i in 10:
		var mv := InputEventMouseMotion.new(); mv.position = from.lerp(to, (i + 1) / 10.0)
		g._unhandled_input(mv)
	ev = ev.duplicate(); ev.pressed = false; ev.position = to
	g._unhandled_input(ev)
	print("ball 3 now at ", snappedf(b3.x, .1), ",", snappedf(b3.y, .1), " target ", snappedf(Phys.W * 0.6, .1), ",", snappedf(Phys.H * 0.5, .1))
	await get_tree().create_timer(0.5).timeout
	if not await Cap.shot(self, out + "/practice.png"): return
	# normal practice rack: drag works there too
	g.new_game("eight", "practice")
	await get_tree().create_timer(0.3).timeout
	print("rack editing=", g.editing, " tray=", g.hud.tray != null, " status=", g.hud.status_game.text)
	get_tree().quit()
