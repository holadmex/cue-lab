extends Node
## godot --path . res://tests/menu_shot.tscn -- out=DIR [open=quick]
func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var m: Control = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(m)
	await get_tree().create_timer(1.2).timeout
	if args.has("open"):
		m._open(args.open)
		await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/menu-%s.png" % [args.out, args.get("open", "home")])
	print("saved")
	get_tree().quit()
