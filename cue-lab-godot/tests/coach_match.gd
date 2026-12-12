extends Node
## Replays tests/coach_cases.json through core/coach.gd and compares every field of the plan with the JS.
## godot --headless --path . res://tests/coach_match.tscn
const INT_KEYS := ["id", "ball", "balls", "pocket", "freeBall", "nomination", "clearance", "respot", "proChanceAt", "missSequence", "dryRun", "pot", "hit", "route", "sims", "rails", "by"]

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

func diff(a, b, path: String, out: Array) -> void:
	if out.size() > 6:
		return
	if (a is float or a is int) and (b is float or b is int):
		if absf(float(a) - float(b)) > 1e-7:
			out.append("%s %s vs %s" % [path, a, b])
		return
	if b is Dictionary:
		if not (a is Dictionary):
			out.append("%s %s vs %s" % [path, a, b]); return
		for k in b:
			diff(a.get(k), b[k], path + "." + str(k), out)
		for k in a:
			if not b.has(k) and a[k] != null and not (a[k] is bool and a[k] == false):
				out.append("%s.%s extra %s" % [path, k, a[k]])
		return
	if b is Array:
		if not (a is Array) or a.size() != b.size():
			out.append("%s %s vs %s" % [path, a, b]); return
		for i in b.size():
			diff(a[i], b[i], "%s[%d]" % [path, i], out)
		return
	if a != b:
		out.append("%s %s vs %s" % [path, a, b])

func _ready() -> void:
	var data = ints(JSON.parse_string(FileAccess.get_file_as_string("res://tests/coach_cases.json")))
	var bad := 0
	var total := 0.0
	for i in data.cases.size():
		var c: Dictionary = data.cases[i]
		var t0 := Time.get_ticks_usec()
		var out: Dictionary = await Coach.new().plan(c.state, c.match, c.polish)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		total += ms
		var errs := []
		diff(ints(JSON.parse_string(JSON.stringify(out))), c.out, "plan", errs)
		print("case %d %s %s %s: %s  (%.0f ms, JS %.0f)" % [i, c.game + ("" if c.match else "(free)"), c.out.kind, "polish" if c.polish else "quick", "OK" if errs.is_empty() else str(errs), ms, c.ms])
		if errs:
			bad += 1
	print("coach cases %d mismatches %d | Godot avg %.0f ms (JS %.0f ms)" % [data.cases.size(), bad, total / data.cases.size(), data.cases.reduce(func(a, c): return a + c.ms, 0.0) / data.cases.size()])
	get_tree().quit(1 if bad else 0)
