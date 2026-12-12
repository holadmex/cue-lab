extends Node
## Cue-ball control: draw / follow / side end positions must match the app's physics (node reference in the log).
func _ready() -> void:
	Phys.set_table_profile("eight") if Phys.has_method("set_table_profile") else null
	var out := []
	for ts in [[0, 0], [-1, 0], [1, 0], [0, 1], [-1, 1]]:
		var r: Dictionary = Phys.simulate({"cue": {"x": 60.0, "y": 56.0, "id": 0, "active": true}, "angle": 0.0, "power": 45.0, "top": float(ts[0]), "side": float(ts[1]),
			"objects": [{"x": 110.0, "y": 56.0, "id": 1, "active": true}], "game": "eight", "record": false})
		out.append([ts[0], ts[1], "%.2f" % r.end[0].x, "%.2f" % r.end[0].y])
	print("SPIN ", JSON.stringify(out))
	get_tree().quit()
