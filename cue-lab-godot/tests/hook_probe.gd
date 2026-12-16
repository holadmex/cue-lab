extends Node
## Manual probe (handoff review item 1, 2026-12-15): for each saved hooked leave, is there a SOLID pot (the aimed
## ball alone drops over >= 0.5 deg of aim) whose centre stroke keeps the turn without leaving the player snookered?
## Every legal ball x pocket, power 15..90 x top -.8..+.8 x side -.6/0/.6, aim +-1.5 deg in .1 steps.
## godot --headless --path . res://tests/hook_probe.tscn
const HR := preload("res://tests/hook_replay.gd")
func _ready() -> void:
	App.OFFLINE = true
	var reps: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/hooked_leaves.json"))
	var hr = HR.new()
	for r in reps:
		if r.by != "coach": continue
		Phys.set_table_profile(r.game)
		var before: Dictionary = hr._ints(r.before)
		var st := {"game": r.game, "cue": before.cue, "objects": before.objects}
		var m: Dictionary = before.match
		var legal: Array = Rules.legal_targets(m, st.objects)
		var co := Coach.new()
		co.S = st
		for b in st.objects:
			if not b.get("active", true) or not (int(b.id) in legal): continue
			for pk in 6:
				var g = co._geom(st.cue, b, pk, st.objects)
				if g == null: continue
				var solid := 0
				var good := 0
				var best_e := 0.0
				var ex = null
				for pw in [15, 22, 30, 40, 50, 60, 75, 90]:
					for tp in [-.8, -.4, 0.0, .4, .8]:
						for sd in [-.6, 0.0, .6]:
							var ok_aims := []
							for da in range(-15, 16):
								var shot := {"angle": g.aim + da * .1, "power": pw, "top": tp, "side": sd}
								var res: Dictionary = co.sim.simulate(st.merged(shot, true).merged({"record": false}, true))
								var potted: Array = res.end.slice(1).filter(func(o): return not o.get("active", true) and st.objects.any(func(q): return int(q.id) == int(o.id) and q.get("active", true))).map(func(o): return int(o.id))
								var nx: Dictionary = Rules.resolve_shot(m, st.objects, res)
								if potted == [int(b.id)] and nx.get("winner") == null and nx.turn == m.turn and not nx.get("foul"):
									ok_aims.append(da)
							# longest run of neighbouring aims
							var run := 0
							var cur := 0
							var mid := 0
							for i in ok_aims.size():
								cur = cur + 1 if i > 0 and ok_aims[i] == ok_aims[i - 1] + 1 else 1
								if cur > run:
									run = cur
									mid = ok_aims[i] - (cur - 1) / 2
							if run < 5: continue
							solid += 1
							var shot := {"angle": g.aim + mid * .1, "power": pw, "top": tp, "side": sd}
							var res: Dictionary = co.sim.simulate(st.merged(shot, true).merged({"record": false}, true))
							var nx: Dictionary = Rules.resolve_shot(m, st.objects, res)
							var objs: Array = res.end.slice(1)
							var lt: Array = Rules.legal_targets(nx, objs)
							if not Rules.snookered(res.end[0], objs, lt):
								good += 1
								var e: float = co._ease(res.end[0], lt, objs, false).e
								if e > best_e:
									best_e = e
									ex = [pw, tp, sd, run]
					await get_tree().process_frame
				if solid > 0:
					print("   %s shot %d: %d@%d solid strokes %d, no hook %d, best next ease %.2f %s" % [r.game, r.shot_no, b.id, pk, solid, good, best_e, ex])
		print("PROBE %s shot %d done" % [r.game, r.shot_no])
	get_tree().quit(0)
