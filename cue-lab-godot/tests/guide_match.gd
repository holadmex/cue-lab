extends Node
## Runs tests/guide_cases.json through the native physics + core/guide.gd and compares with the JS guide.
## godot --headless --path . res://tests/guide_match.tscn
const TOL := 1e-6

func pts(a) -> Array:
	if a == null: return []
	var o := []
	for p in a: o.append([float(p[0]), float(p[1])])
	return o

func same(a, b) -> bool:
	var x := pts(a)
	var y := pts(b)
	if x.size() != y.size(): return false
	for i in x.size():
		if absf(x[i][0] - y[i][0]) > TOL or absf(x[i][1] - y[i][1]) > TOL: return false
	return true

func _ready() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://tests/guide_cases.json"))
	Phys.set_table_profile("eight")
	var bad := 0
	var sim_us := 0
	var t0 := Time.get_ticks_usec()
	for i in data.cases.size():
		var c: Dictionary = data.cases[i]
		var inp: Dictionary = c.input
		var objs: Array = []
		for o in inp.objects:
			o.id = int(o.id)
			objs.append(o)
		var cue: Dictionary = inp.cue
		cue.id = 0
		var opts := {"game": "eight", "cue": cue, "objects": objs, "angle": inp.angle, "power": inp.power, "top": inp.top, "side": inp.side, "track": true, "packed": true}
		if inp.live: opts.until = Guide.guide_until(inp.L, inp.LW, inp.bank)
		var ts := Time.get_ticks_usec()
		var result: Dictionary = Phys.simulate(opts)
		sim_us += Time.get_ticks_usec() - ts
		result.aim = inp.angle
		var end := Guide.aim_hit_at(cue, inp.angle, objs, result)
		var want: Dictionary = c.out
		var errs := []
		var hid = int(end.hit.id) if end.hit != null else null
		var whid = int(want.end.hit) if want.end.hit != null else null
		if hid != whid or absf(end.x - want.end.x) + absf(end.y - want.end.y) > TOL or bool(end.get("none", false)) != want.end.none:
			errs.append("end %s,%s hit %s vs %s,%s hit %s" % [end.x, end.y, hid, want.end.x, want.end.y, whid])
		elif end.hit != null:
			var obj := Guide.object_guide_line(result, end.hit, end, inp.L)
			if not same(obj.points, want.obj): errs.append("obj %s vs %s" % [obj.points, want.obj])
			var w = Guide.cue_deflection_line(result, end, end.hit, inp.angle, inp.LW)
			if not same(w, want.white): errs.append("white %s vs %s" % [w, want.white])
			var bk := Guide.straight_bank_path(result, int(end.hit.id))
			if not same(bk, want.bank): errs.append("bank %s vs %s" % [bk, want.bank])
			var br = Guide.contact_bridge(end)
			if not same([br.from, br.to] if br != null else null, want.bridge): errs.append("bridge")
		if errs:
			bad += 1
			if bad <= 6: print("case %d: %s" % [i, errs])
	var total := Time.get_ticks_usec() - t0
	print("guide cases %d mismatches %d | per aim: physics %.2f ms, guide %.2f ms" % [data.cases.size(), bad, sim_us / 1000.0 / data.cases.size(), (total - sim_us) / 1000.0 / data.cases.size()])
	get_tree().quit(1 if bad else 0)
