extends Node
## Replays tests/planner_cases.json through core/planner.gd (no time limits, same random sequence as the JS).
## godot --headless --path . res://tests/planner_match.tscn
const INT_KEYS := ["id", "ball", "balls", "pocket", "freeBall", "nomination", "clearance", "respot", "proChanceAt", "missSequence", "dryRun", "cpuMisses", "cpuLost"]

func ints(v, key := ""):
	if v is Dictionary:
		var d := {}
		for k in v: d[k] = ints(v[k], k)
		return d
	if v is Array:
		var a := []
		for x in v: a.append(ints(x, key))
		return a
	if v is float and key in INT_KEYS and v == floorf(v): return int(v)
	return v

func _ready() -> void:
	var data = ints(JSON.parse_string(FileAccess.get_file_as_string("res://tests/planner_cases.json")))
	var bad := 0
	var total_ms := 0.0
	for i in data.cases.size():
		var c: Dictionary = data.cases[i]
		Phys.set_table_profile(c.match.game)
		var st := {"s": int(c.seed)}
		var p := Planner.new(func(): st.s = (st.s * 16807) % 2147483647; return st.s / 2147483647.0)
		p.clock = false
		var t0 := Time.get_ticks_usec()
		var out: Dictionary = await p.computer_shot(c.state, c.match)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		total_ms += ms
		var w: Dictionary = c.out
		var errs := []
		for k in ["angle", "power", "top", "side"]:
			if absf(float(out.get(k, 0.0)) - float(w[k])) > 1e-6: errs.append("%s %s vs %s" % [k, out.get(k), w[k]])
		if int(out.get("checked", -1)) != int(w.checked): errs.append("checked %s vs %s" % [out.get("checked"), w.checked])
		if (out.get("ball") if out.get("ball") != null else null) != w.ball: errs.append("ball %s vs %s" % [out.get("ball"), w.ball])
		if bool(out.get("planMiss", false)) != w.planMiss or bool(out.get("inOff", false)) != w.inOff: errs.append("miss flags")
		var oc = out.get("cue")
		if (oc == null) != (w.cue == null) or (oc != null and (absf(oc.x - w.cue.x) > 1e-9 or absf(oc.y - w.cue.y) > 1e-9)): errs.append("cue %s vs %s" % [oc, w.cue])
		if errs:
			bad += 1
			print("case %d %s/%s: %s" % [i, c.match.game, c.match.difficulty, errs])
	print("planner cases %d mismatches %d | Godot avg %.0f ms per shot (JS %.0f ms), no time limits" % [data.cases.size(), bad, total_ms / data.cases.size(), data.cases.reduce(func(a, c): return a + c.ms, 0.0) / data.cases.size()])
	get_tree().quit(1 if bad else 0)
