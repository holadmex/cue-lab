extends Node
## Diagnostic, not a gate and not in CI (owner 26 Dec 2026): how often the computer misses on purpose, by board and
## level, over many fixed seeds, and how stable each shot that differs from the legacy JS is when its seed changes.
##   godot --headless --path . res://tests/planner_miss_stats.tscn [-- seeds=6 out=user://planner_miss_stats.json]
## Every table of tests/planner_cases.json is replayed at easy, medium and hard with seeds 1..N (a case's match state,
## so its miss budget, is kept). Per board and level: the share of shots that are a deliberate miss (planMiss), an
## in-off (inOff / cpuScratch) and a planned pot, each with a 95% Wilson interval. Then each case whose shot differs
## from the JS fixture is rerun with N other seeds: how often the ball and pocket stay the same.
## A deliberate miss is a Professional's budgeted one (planMiss) or an Easy/Medium one (offAim) (second review F67-1).
## Seeds are mixed per case, level and run (mix_seed): the planner's generator gives a first draw of seed x 7.8e-6,
## so small or neighbouring seeds all pick the same first target (second review F67-2).
const PM = preload("res://tests/planner_match.gd")

static func wilson(k: int, n: int) -> Vector2:
	if n == 0:
		return Vector2(0, 1)
	var z := 1.96
	var p := float(k) / n
	var den := 1.0 + z * z / n
	var mid := (p + z * z / (2 * n)) / den
	var half := z * sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
	return Vector2(maxf(0, mid - half), minf(1, mid + half))

## A seed spread over the generator's whole range, different for every case, level and run (always the same for
## the same three, so a run can be repeated).
static func mix_seed(case_i: int, level: String, run: int) -> int:
	var lv := ["easy", "medium", "hard", "rerun"].find(level) + 1
	var x := (case_i + 1) * 1000003 + lv * 7919 + (run + 1) * 104729
	return 1 + (x * 48271) % 2147483646

func _ready() -> void:
	var seeds := 6
	var out_path := "user://planner_miss_stats.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seeds="):
			seeds = maxi(1, int(a.trim_prefix("seeds=")))
		elif a.begins_with("out="):
			out_path = a.trim_prefix("out=")
	var cases: Array = PM.load_cases()
	var tally := {}
	for c in cases:
		for level in ["easy", "medium", "hard"]:
			var cc: Dictionary = c.duplicate(true)
			cc.match.difficulty = level
			if cc.match.game == "snooker" and level == "hard" and cc.match.get("proChanceAt") == null:
				cc.match.proChanceAt = [30, 50]   # as the JS generator set it
			var k: String = "%s/%s" % [cc.match.game, level]
			var t: Dictionary = tally.get(k, {"n": 0, "miss": 0, "inoff": 0, "pot": 0})
			for s in seeds:
				var out: Dictionary = await PM.shot(cc, mix_seed(cases.find(c), level, s))
				t.n += 1
				if out.get("planMiss", false) or out.get("offAim") != null:
					t.miss += 1
				elif out.get("inOff", false) or out.get("cpuScratch", false):
					t.inoff += 1
				elif out.get("ball") != null and out.get("pocket") != null:
					t.pot += 1
			tally[k] = t
	var rows := {}
	for k in tally:
		var t: Dictionary = tally[k]
		var r := {"shots": t.n}
		for f in ["miss", "inoff", "pot"]:
			var ci := wilson(int(t[f]), int(t.n))
			r[f] = {"rate": float(t[f]) / maxf(1, t.n), "ci95": [ci.x, ci.y]}
		rows[k] = r
		print("MISS %-14s shots %4d | deliberate miss %5.1f%% [%4.1f-%4.1f] | in-off %5.1f%% [%4.1f-%4.1f] | planned pot %5.1f%%" % [k, t.n,
			100 * r.miss.rate, 100 * r.miss.ci95[0], 100 * r.miss.ci95[1], 100 * r.inoff.rate, 100 * r.inoff.ci95[0], 100 * r.inoff.ci95[1], 100 * r.pot.rate])
	# the cases that differ from the JS fixture: does the selection hold when only the seed changes?
	var stability := []
	for i in cases.size():
		var c: Dictionary = cases[i]
		var base: Dictionary = await PM.shot(c, int(c.seed))
		if PM.diff(base, c.out).kind == "identical":
			continue
		var same := 0
		var picks := {}
		for s in seeds:
			var out: Dictionary = await PM.shot(c, mix_seed(i, "rerun", s))
			var key := "%s/%s%s" % [out.get("ball"), out.get("pocket"), " miss" if (out.get("planMiss", false) or out.get("offAim") != null) else (" in-off" if out.get("inOff", false) or out.get("cpuScratch", false) else "")]
			picks[key] = int(picks.get(key, 0)) + 1
			if out.get("ball") == base.get("ball") and out.get("pocket") == base.get("pocket"):
				same += 1
		stability.append({"case": i, "game": c.match.game, "level": c.match.difficulty, "seed": int(c.seed), "same_selection": same, "of": seeds, "picks": picks,
			"js": "%s/%s" % [c.out.ball, c.out.get("pocket")]})
		print("SEEDS case %d %s/%s seed %d: ball/pocket %s/%s kept in %d of %d other seeds; JS %s/%s; picks %s" % [i, c.match.game, c.match.difficulty, c.seed,
			base.get("ball"), base.get("pocket"), same, seeds, c.out.ball, c.out.get("pocket"), JSON.stringify(picks)])
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"seeds": seeds, "by_board_level": rows, "differing_cases": stability}, " "))
		f.close()
	print("PLANNER_MISS_STATS done (diagnostic) | report %s" % ProjectSettings.globalize_path(out_path))
	get_tree().quit(0)
