extends Node
## Saves the home menu as out=DIR/menu.png (needs a display).
func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	add_child(load("res://scenes/menu/menu.tscn").instantiate())
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png(out + "/menu.png")
	get_tree().quit()
