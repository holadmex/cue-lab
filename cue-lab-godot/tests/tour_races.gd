extends "res://tests/tour_flow.gd"
## The walkthrough demos against the player's own input and timing: Next while a shot rolls, pull/COACH/Undo/SPIN
## during a demo, Skip mid-demo, a new rack mid-demo, the cloth and spin put back. Split from tour_flow so each run
## stays inside CI's 180 s per test.

func _ready() -> void:
	for a in OS.get_cmdline_user_args():   # windowed with shots=DIR: a screenshot per step, as in tour_flow
		if a.begins_with("shots="):
			shots_dir = a.substr(6)
	get_tree().root.size = Vector2i(2340, 1080)
	App.OFFLINE = true
	App.character = "alex"
	var saved := _keep_saves()
	App.progress = Progress.fresh()
	await _demo_races()
	_put_back(saved)
	print("TOUR_RACES %s" % ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)
