extends Node
## Replays saved hooked leaves (tests/gameplay_dec15 out=DIR/hooked_leaves.json) through the current Coach:
## does its shot from the same position still leave itself snookered? It must not (2026-12-16). -- in=FILE
const INT_KEYS := ["id", "ball", "balls", "pocket", "freeBall", "nomination", "clearance", "respot", "ids", "proChanceAt", "missSequence", "dryRun", "cpuMisses", "cpuLost", "proChances"]
## JSON gives every number back as a float: ball ids and the like must be ints again.
func _ints(v, key := ""):
	if v is Dictionary:
		var o := {}
		for k in v: o[k] = _ints(v[k], k)
		return o
	if v is Array:
		return v.map(func(x): return _ints(x, key))
	if v is float and key in INT_KEYS and v == floorf(v):
		return int(v)
	return v

func _ready() -> void:
	App.OFFLINE = true
	var path := "res://tests/fixtures/hooked_leaves.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("in="): path = a.substr(3)
	var reps: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var hooked := 0
	var n := 0
	var fails := 0
	for r in reps:
		if r.by != "coach": continue
		n += 1
		Phys.set_table_profile(r.game)
		var before: Dictionary = _ints(r.before)
		var st := {"game": r.game, "cue": before.cue, "objects": before.objects}
		var m: Dictionary = before.match
		var coach := Coach.new()
		var p: Dictionary = await coach.plan(st, m)
		var shot := {"angle": p.get("aim", 0.0), "power": p.get("power", 40.0), "top": p.get("top", 0.0), "side": p.get("side", 0.0)}
		var res: Dictionary = Phys.simulate(st.merged(shot, true).merged({"record": false}, true))
		var nx: Dictionary = Rules.resolve_shot(m, st.objects, res)
		var objs: Array = res.end.slice(1)
		var keep: bool = nx.get("winner") == null and nx.turn == m.turn and not nx.get("foul")
		var hook: bool = keep and Rules.snookered(res.end[0], objs, Rules.legal_targets(nx, objs))
		hooked += 1 if hook else 0
		# the card must not promise position the white won't have, and a poor leave must make COACH try other paces
		if hook and float(p.get("ease", 0.0)) >= .3:
			fails += 1
			print("FAIL %s shot %d: the leave is hooked but COACH rated it %.2f" % [r.game, r.shot_no, float(p.get("ease", 0.0))])
		if float(p.get("ease", 1.0)) < .3 and not coach.pick_log.any(func(x): return x is Array and x.size() and str(x[0]) == "widen"):
			fails += 1
			print("FAIL %s shot %d: poor leave but no other pace compared" % [r.game, r.shot_no])
		# review R1 (2026-12-16): UK shot 2 kept a leader whose estimated leave the real check reduced to nothing, though
		# other compared strokes had better leaves. After the check COACH must compare again: a kept turn shows a checked next.
		if keep and p.get("kind") == "pot" and not p.get("win", false) and not p.get("next_checked", false):
			fails += 1
			print("FAIL %s shot %d: COACH kept a shot with no checked next ball (next=%s ease=%s)" % [r.game, r.shot_no, p.get("next"), p.get("ease")])
		print("   compared ", coach.pick_log)
		print("   plan rate=%s ease=%s zone=%s next=%s finish=%s nn=%s" % [p.get("rate"), p.get("ease"), p.get("zone"), p.get("next"), p.get("finish"), p.get("nn_leave")])
		print("REPLAY %s shot %d: coach %s id=%s pocket=%s -> kept=%s hooked=%s (was hooked)" % [r.game, r.shot_no, p.get("kind"), p.get("id"), p.get("pocket"), keep, hook])
	print("REPLAY coach hooked %d of %d" % [hooked, n])
	# a better stroke or ball exists in both saved positions (tests/hook_probe.gd): COACH must find it now
	if hooked > 0:
		fails += 1
		print("FAIL COACH still leaves itself hooked in %d of %d saved positions" % [hooked, n])
	if n == 0:
		fails += 1
		print("FAIL no saved hooked leaves to replay")
	print("hook_replay failures %d" % fails)
	get_tree().quit(1 if fails else 0)
