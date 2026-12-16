extends Node
## Replays the JS rules decisions (tests/rules_cases.json) through core/rules.gd and compares field by field.
## godot --headless --path . res://tests/rules_match.tscn
const INT_KEYS := ["id", "ball", "balls", "pocket", "freeBall", "nomination", "clearance", "respot", "ids", "proChanceAt", "missSequence", "dryRun"]

func ints(v, key := ""):
	if v is Dictionary:
		var d := {}
		for k in v:
			var nk = int(k) if (k is String and k.is_valid_int()) else k
			d[nk] = ints(v[k], k)
		return d
	if v is Array:
		var a := []
		for x in v: a.append(ints(x, key))
		return a
	if v is float and key in INT_KEYS and v == floorf(v): return int(v)
	return v

func same(a, b, path: String, out: Array) -> void:
	if a is String: a = a.replace("Scratch", "Cue ball foul")
	if b is String: b = b.replace("Scratch", "Cue ball foul")
	if a is Dictionary and b is Dictionary:
		for k in a.keys() + b.keys():
			# JS leaves some flags undefined (e.g. pushChoice = undefined && ...) where GDScript gives false: same meaning.
			if (a.get(k) == null or a.get(k) is bool and not a.get(k)) and (b.get(k) == null or b.get(k) is bool and not b.get(k)): continue
			same(a.get(k), b.get(k), path + "." + str(k), out)
	elif a is Array and b is Array:
		if a.size() != b.size(): out.append("%s size %d vs %d" % [path, a.size(), b.size()]); return
		for i in a.size(): same(a[i], b[i], "%s[%d]" % [path, i], out)
	elif (a is float or a is int) and (b is float or b is int):
		if absf(a - b) > 1e-6: out.append("%s %s vs %s" % [path, a, b])
	elif typeof(a) != typeof(b) or a != b:
		out.append("%s %s vs %s" % [path, a, b])

func _ready() -> void:
	var Rl = Rules
	var P = Phys
	var data = ints(JSON.parse_string(FileAccess.get_file_as_string("res://tests/rules_cases.json")))
	var bad := 0
	for i in data.steps.size():
		var s: Dictionary = data.steps[i]
		P.set_table_profile(s.match.game)
		var got = JSON.parse_string(JSON.stringify(Rl.resolve_shot(s.match, s.objects, s.result)))
		var diffs := []
		same(ints(got), s.out, "out", diffs)
		if diffs:
			bad += 1
			if bad <= 8: print("step %d (%s) foul=%s: %s" % [i, s.match.game, s.out.get("foul"), diffs.slice(0, 4)])
	var rbad := 0
	P.set_table_profile("snooker")
	for r in data.respots:
		var objs: Array = r.objects.duplicate(true)
		Rl.respot_colours(objs, r.ids, r.cue)
		var d := []; same(ints(JSON.parse_string(JSON.stringify(objs))), r.out, "respot", d)
		if d: rbad += 1; print(d.slice(0, 3))
	var sbad := 0
	for c in data.snooks:
		if Rl.snookered(c.cue, c.objects, c.ids) != c.out or Rl.in_d(c.cue) != c.inD: sbad += 1
	print("rules steps %d mismatches %d | respot %d mismatches %d | snookered %d mismatches %d" % [data.steps.size(), bad, data.respots.size(), rbad, data.snooks.size(), sbad])
	get_tree().quit(1 if bad + rbad + sbad else 0)
