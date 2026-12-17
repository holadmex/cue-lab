extends "res://tests/tour_flow.gd"
## Walkthroughs, part two: snooker resume and demos, Quick Play's one mention, a new character in the next face-off,
## switching game mid-walkthrough, the COACH lesson walkthrough, and Guide's step list. Split from tour_flow so each
## run stays inside CI's 180 s per test.

func _ready() -> void:
	for a in OS.get_cmdline_user_args():   # windowed with shots=DIR: a screenshot per step, as in tour_flow
		if a.begins_with("shots="):
			shots_dir = a.substr(6)
	get_tree().root.size = Vector2i(2340, 1080)
	App.OFFLINE = true
	App.character = "alex"
	var saved := FileAccess.get_file_as_bytes("user://progress.json")
	App.progress = Progress.fresh()
	Tour().set_state("eight", "done")
	await _part_two()
	if saved.size() > 0:
		var f := FileAccess.open("user://progress.json", FileAccess.WRITE)
		f.store_buffer(saved)
		f.close()
	print("TOUR_MORE %s" % ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)
