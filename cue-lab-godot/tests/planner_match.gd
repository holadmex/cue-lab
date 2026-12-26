extends Node
## Replays tests/planner_cases.json (48 computer shots chosen by the legacy JS planner, seeded, no time limits)
## through core/planner.gd.
##   godot --headless --path . res://tests/planner_match.tscn [-- out=user://planner_report.json]
##
## Mandatory (the exit code): the fixtures load whole, every shot Godot chooses is a valid stroke (a finite aim, pace
## and spin in range, an object ball that is on the table, a white placed on the cloth), and the same case with the
## same seed gives the same shot twice (the computer's play is reproducible).
##
## Diagnostic only, never the exit code (owner 26 Dec 2026): how each shot differs from the legacy JS one in aim,
## pace, spin and shot selection (ball, pocket, contact, white placement, deliberate miss / in-off). Godot added the
## computer's realistic in-offs and miss budgets after the port, so its random draws branch differently: recheck 26
## Dec §4 found the same ball and pocket in 16 of the 17 differing cases, 8 better and 8 worse by the stroke's result.
## The report is printed (DIAG lines) and written as JSON. Miss rates by board and level over many seeds, and a
## fixed-seed rerun of each differing case: tests/planner_miss_stats.tscn.
const INT_KEYS := ["id", "ball", "balls", "pocket", "freeBall", "nomination", "clearance", "respot", "proChanceAt", "missSequence", "dryRun", "cpuMisses", "cpuLost"]
const EXPECTED_CASES := 48

var fails := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL " + what)
		fails += 1

static func ints(v, key := ""):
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

static func load_cases() -> Array:
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://tests/planner_cases.json"))
	if not (raw is Dictionary and raw.get("cases") is Array):
		return []
	return ints(raw.cases)

## The planner's shot for one case with this seed (the JS generator's random sequence).
static func shot(c: Dictionary, seed: int) -> Dictionary:
	Phys.set_table_profile(c.match.game)
	var st := {"s": seed}
	var p := Planner.new(func(): st.s = (st.s * 16807) % 2147483647; return st.s / 2147483647.0)
	p.clock = false
	return await p.computer_shot(c.state.duplicate(true), c.match.duplicate(true))

static func wrap_deg(a: float) -> float:
	return fposmod(a + 180.0, 360.0) - 180.0

## Why a stroke is not one the game can play ("" when it is).
static func invalid(out: Dictionary, c: Dictionary) -> String:
	for k in ["angle", "power", "top", "side"]:
		var v = out.get(k)
		if not (v is float or v is int) or is_nan(float(v)) or is_inf(float(v)):
			return "%s is %s" % [k, v]
	if float(out.power) < 1.0 or float(out.power) > 100.0:
		return "pace %s outside 1-100" % out.power
	if absf(float(out.top)) > 2.0 or absf(float(out.side)) > 2.0:
		return "spin %s/%s outside the dot's range" % [out.top, out.side]
	var ball = out.get("ball")
	if ball != null and not c.state.objects.any(func(b): return int(b.id) == int(ball) and b.get("active", true)):
		return "object ball %s is not on the table" % ball
	var cue = out.get("cue")
	if cue != null and (float(cue.x) < 0 or float(cue.x) > Phys.W or float(cue.y) < 0 or float(cue.y) > Phys.H):
		return "white placed off the cloth (%s)" % cue
	return ""

## How Godot's shot differs from the JS one (an in-off is cpuScratch in Godot, inOff in JS).
static func diff(out: Dictionary, w: Dictionary) -> Dictionary:
	var g_inoff := bool(out.get("inOff", false)) or bool(out.get("cpuScratch", false))
	var d := {
		"aim_deg": wrap_deg(float(out.get("angle", 0.0)) - float(w.angle)),
		"power": float(out.get("power", 0.0)) - float(w.power),
		"top": float(out.get("top", 0.0)) - float(w.top),
		"side": float(out.get("side", 0.0)) - float(w.side),
		"same_ball": out.get("ball") == w.ball,
		"same_pocket": out.get("pocket") == w.get("pocket"),
		"same_contact": out.get("contact") == w.get("contact"),
		"same_white": (out.get("cue") == null) == (w.cue == null) and (out.get("cue") == null or Vector2(float(out.cue.x) - float(w.cue.x), float(out.cue.y) - float(w.cue.y)).length() < 1e-6),
		"godot_miss": bool(out.get("planMiss", false)), "js_miss": bool(w.planMiss),
		"godot_inoff": g_inoff, "js_inoff": bool(w.inOff),
		"godot_off_aim": out.get("offAim"),   # an Easy/Medium miss on purpose (the JS fixtures do not flag theirs)
	}
	if out.get("offAim") != null:
		d.aim_left_deg = wrap_deg(d.aim_deg - float(out.offAim))   # ~0: the same aim as JS before the deliberate offset
	var stroke_same: bool = absf(d.aim_deg) < 1e-6 and absf(d.power) < 1e-6 and absf(d.top) < 1e-6 and absf(d.side) < 1e-6
	if stroke_same and d.same_ball and d.same_white and d.godot_miss == d.js_miss and d.godot_inoff == d.js_inoff:
		d.kind = "identical"
	elif d.godot_miss or d.js_miss or d.godot_inoff or d.js_inoff:
		d.kind = "deliberate miss / in-off differs"
	elif out.get("offAim") != null:
		d.kind = "Easy/Medium deliberate miss (aims off on purpose)"
	elif d.same_ball and d.same_pocket and d.same_white:
		d.kind = "same selection, stroke differs"
	else:
		d.kind = "different selection"
	return d

func _ready() -> void:
	var out_path := "user://planner_report.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out_path = a.trim_prefix("out=")
	var cases: Array = load_cases()
	check(cases.size() == EXPECTED_CASES, "the fixtures load whole: %d of %d cases" % [cases.size(), EXPECTED_CASES])
	var report := []
	var kinds := {}
	var total_ms := 0.0
	for i in cases.size():
		var c: Dictionary = cases[i]
		var t0 := Time.get_ticks_usec()
		var out: Dictionary = await shot(c, int(c.seed))
		total_ms += (Time.get_ticks_usec() - t0) / 1000.0
		var why := invalid(out, c)
		check(why == "", "case %d %s/%s seed %d: not a valid stroke: %s" % [i, c.match.game, c.match.difficulty, c.seed, why])
		var again: Dictionary = await shot(c, int(c.seed))
		var same := true
		for k in ["angle", "power", "top", "side", "ball", "pocket", "contact", "planMiss", "inOff", "cpuScratch", "checked"]:
			if out.get(k) != again.get(k):
				same = false
		check(same and str(out.get("cue")) == str(again.get("cue")), "case %d %s/%s seed %d: the same seed gives the same shot" % [i, c.match.game, c.match.difficulty, c.seed])
		var d := diff(out, c.out)
		kinds[d.kind] = int(kinds.get(d.kind, 0)) + 1
		report.append({"case": i, "game": c.match.game, "level": c.match.difficulty, "seed": int(c.seed), "diff": d,
			"godot": {"angle": out.get("angle"), "power": out.get("power"), "top": out.get("top"), "side": out.get("side"), "ball": out.get("ball"),
				"pocket": out.get("pocket"), "contact": out.get("contact"), "planMiss": out.get("planMiss", false), "inOff": out.get("inOff", false), "cpuScratch": out.get("cpuScratch", false)},
			"js": c.out})
		if d.kind != "identical":
			print("DIAG case %d %s/%s seed %d: %s | aim %+.3f° pace %+.1f top %+.2f side %+.2f | ball %s/%s pocket %s/%s | miss %s/%s in-off %s/%s (Godot/JS)" % [
				i, c.match.game, c.match.difficulty, c.seed, d.kind, d.aim_deg, d.power, d.top, d.side, out.get("ball"), c.out.ball,
				out.get("pocket"), c.out.get("pocket"), d.godot_miss, d.js_miss, d.godot_inoff, d.js_inoff])
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"cases": report, "kinds": kinds}, " "))
		f.close()
	print("DIAG planner vs legacy JS (not a pass/fail gate): %s | report %s" % [JSON.stringify(kinds), ProjectSettings.globalize_path(out_path)])
	print("planner cases %d, %d mandatory failures | Godot avg %.0f ms per shot, no time limits" % [cases.size(), fails, total_ms / maxf(1, cases.size())])
	print("PLANNER_MATCH %s" % ("OK" if fails == 0 else "FAILED"))
	get_tree().quit(1 if fails else 0)
