extends SceneTree
## Runs the JS reference shots through native CueSim and compares (godot --headless -s tests/physics_match.gd).
func _init() -> void:
	if not ClassDB.class_exists("CueSim"):
		print("CueSim not loaded"); quit(2); return
	var P = ClassDB.instantiate("CueSim")
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://tests/physics_cases.json"))
	var worst := 0.0
	var bad := 0
	var t0 := Time.get_ticks_usec()
	for i in data.cases.size():
		var c: Dictionary = data.cases[i]
		var want: Dictionary = data.results[i]
		var objs: Array = []
		for o in c.objects:
			o.id = int(o.id)
			objs.append(o)
		var r: Dictionary = P.simulate({"game": c.game, "cue": c.cue, "objects": objs, "angle": c.angle, "power": c.power, "top": c.top, "side": c.side, "record": false})
		var err := 0.0
		var same_events: bool = r.events.size() == want.events.size()
		for k in r.end.size():
			var e: Dictionary = r.end[k]
			var w: Array = want.end[k]
			if e.active != w[1] or (e.pocket if e.pocket != null else -1) != int(w[4]):
				same_events = false
			err = max(err, Vector2(e.x - w[2], e.y - w[3]).length())
		if same_events:
			for k in r.events.size():
				if r.events[k].type != want.events[k][0] or abs(r.events[k].t - want.events[k][1]) > 1e-4:
					same_events = false
					break
		worst = max(worst, err)
		if err > 0.01 or not same_events:
			bad += 1
			print("case %d differs: max pos err %.5f cm, events %d vs %d, same=%s" % [i, err, r.events.size(), want.events.size(), same_events])
	print("cases %d  mismatches %d  worst end-position error %.6f cm  time %d ms" % [data.cases.size(), bad, worst, (Time.get_ticks_usec() - t0) / 1000])
	quit(1 if bad else 0)
