extends Node
## Captures the loading screen part-way through, then lets it hand over to the menu. -- out=DIR
const Cap = preload("res://tests/capture.gd")
func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	var b: Control = load("res://scenes/boot/boot.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(0.35).timeout
	if not await Cap.shot(self, out + "/boot.png"): return
	print("bar=", snappedf(b._shown, 0.01))
	await get_tree().create_timer(3.0).timeout
	print("now=", get_tree().current_scene.name)
	get_tree().quit()
